/* The evaluator: a form and an environment in, values out.
 *
 * It is an interpreter that walks the forms as the reader made them. A
 * symbol is a variable, a list is a call, a macro call or one of the
 * special forms in the table below, and anything else is its own value.
 *
 * An environment is a chain of frames, each a vector in the heap: the
 * frame outside it, what kind it is, then its contents. A frame of
 * variables or of local functions holds names and values in pairs; a BLOCK
 * and a TAGBODY each have one, which is what RETURN-FROM and GO look for.
 * A closure keeps the chain it was made in. A special variable is never in
 * a frame: its value is in the symbol, binding it puts the old value on a
 * stack of bindings, and whatever bound it puts the old value back.
 *
 * Every Lisp thread has a value stack and a stack of bindings of its own
 * (thread.c). One thread at a time evaluates, and what is in the variables
 * below is that thread's. When it makes way for another, its state goes
 * into its struct lisp_evaluator and the other's comes out of the other's;
 * and since a special variable has its value in the symbol, the bindings
 * go along: every binding of the thread that leaves is undone, and every
 * one of the thread that arrives is done again. A symbol holds the value
 * that the running thread sees, and a thread that has bound nothing sees
 * the value that was there before anybody did.
 *
 * A non-local exit is not a jump. RETURN-FROM, GO, THROW and an error set
 * g_unwind and return, and every piece of C on the way out sees that it is
 * set, undoes what it did, and returns in turn, until the BLOCK, the
 * TAGBODY, the CATCH or the HANDLER-CASE that it is meant for clears it.
 * So there is no setjmp here, nothing to keep in step with the exception
 * entry of two architectures, and UNWIND-PROTECT is a few lines: it is on
 * the way out like everything else.
 *
 * An error is a condition, an object that says what went wrong. Signalling
 * one looks for the innermost HANDLER-CASE with a clause for its type, and
 * leaves for it the way a THROW leaves for its CATCH. With no such clause
 * an error goes all the way to the top level, which prints it. A function
 * that HANDLER-BIND bound to the type is asked on the way, in its turn: it
 * is called where the condition was signalled, with nothing left yet, and
 * what it does about the condition it does by leaving (Conditions, below).
 *
 * The collector (heap.c) runs at safe points only, and the evaluator comes
 * to one at every call and every GO. Whatever it holds then has to be
 * findable, so it keeps its objects on a stack of its own, the value
 * stack, not in C variables: the arguments of a call while they are
 * evaluated, every function it calls and every frame it makes, for as long
 * as it evaluates in it, and the values that wait for a body to finish. A
 * C variable may hold an object only from one call of the evaluator to
 * the next. Forms are not pushed: a form is part of the body of a function
 * that is being called, which is on the stack, or of the cell that
 * lisp_eval pushes. lisp_eval_roots is the list of all that the collector
 * starts from here.
 *
 * A macro call is expanded once: the expansion takes the call's place in
 * the list that holds it, so the next time round the evaluator finds the
 * expansion there. The call itself is left as it was, for whoever else
 * holds it, a quoted copy in an error message for one. Two threads can
 * come to one call at once, since expanding it has safe points, and each
 * makes an expansion of its own: the one that is done first puts its own
 * in the call's place, and the other evaluates what it finds there. Were
 * the place taken a second time, the first expansion would be nobody's
 * while the thread that made it is in the middle of it. */
#include "eval.h"

enum {
    MARGIN = 48 * 1024, /* of the thread's stack that the evaluator leaves alone: the reader, the printer and an
                           interrupt on x86_64 run on what is left */
};

/* What a frame of an environment holds: its second item. */
enum { VARIABLES, FUNCTIONS, BLOCK, TAGS, SYMBOL_MACROS };

/* The running thread's words that code for the processor reads and writes
 * too (lisp.h): the top of the value stack, the exit that is under way,
 * the values of the last form, how many special variables are bound, and
 * the word that a safe point looks at, which begins as "look". */
struct lisp_machine lisp_machine = { .attention = 1 };
#define g_c_limit lisp_machine.c_limit /* the lowest address the thread's own stack may reach while it evaluates */

/* The running thread's, all of them; eval.h says what each is. */
lisp *g_stack;
static struct binding *g_bindings; /* BINDINGS of them */
struct handler *g_handlers;
struct catch *g_catches;
const struct lisp_primitive *g_primitive;
unsigned g_cleaning;
lisp *g_call;
int g_step_mode;    /* the debugger's step for the running thread (issue #740, eval.h) */
lisp g_step_frame;
lisp g_step_from;
struct lisp_out g_out; /* the return address that a step out changed (issue #759, eval.h) */
int g_reserve;      /* a handler of a stack that is full is running in the reserve, once (issue #434) */
static int g_overflow; /* the STORAGE-CONDITION being made is a stack that is full, not a heap (issue #434) */

/* All of the above for a thread that is not running, and the memory of its
 * two stacks right after. */
struct lisp_evaluator {
    lisp *stack, *sp, *call;
    struct binding *bindings;
    unsigned bound;
    struct handler *handlers;
    struct unwind unwind;
    struct catch *catches;
    uintptr_t c_limit;
    const struct lisp_primitive *primitive;
    unsigned cleaning;
    struct lisp_multiple values;
    int step_mode;    /* the debugger's step for this thread (issue #740) */
    lisp step_frame, step_from;
    struct lisp_out out;        /* the return address that a step out changed (issue #759) */
    struct lisp_entry *entered; /* this thread's last entry into code for the processor (issue #759) */
    int reserve;      /* the reserve of a full stack is out for this thread (issue #434) */
};
static const struct boot_file *g_files;
struct known S;

static lisp eval_car(lisp cell, lisp env);
static lisp progn(lisp body, lisp env);

/* A function that is kept out of its callers, for what is seldom done: the
 * evaluator calls itself for every form inside a form, and what such a
 * function needs on the stack is not to be paid for at every level. */
#define COLD __attribute__((noinline))

/* A form that is not what it should be must not take the kernel down, so
 * the evaluator never follows a pointer it has not looked at: the CAR and
 * the CDR of anything but a cons are NIL here. */
static inline lisp car(lisp x)
{
    return lisp_is_cons(x) ? lisp_as_cons(x)->car : LISP_NIL;
}

static inline lisp cdr(lisp x)
{
    return lisp_is_cons(x) ? lisp_as_cons(x)->cdr : LISP_NIL;
}

int lisp_unwinding(void)
{
    return g_unwind.to != 0;
}

/* Errors. What went wrong is said in a string, made the way FORMAT would:
 * ~S prints a Lisp object, ~A prints one for a person, ~X an integer in
 * hexadecimal, as addresses are written, and ~Z is a C string. It is at
 * most 255 bytes long. */
struct buffer {
    char text[256];
    size_t length;
};

static void buffer_put(void *to, char c)
{
    struct buffer *b = to;

    if (b->length < sizeof b->text - 1)
        b->text[b->length++] = c;
}

static lisp message(const char *control, va_list ap)
{
    struct buffer b;

    b.length = 0;
    for (; *control; control++) {
        if (*control != '~') {
            buffer_put(&b, *control);
            continue;
        }
        switch (*++control) {
        case 'S':
            lisp_print(va_arg(ap, lisp), buffer_put, &b);
            break;
        case 'A':
            lisp_princ(va_arg(ap, lisp), buffer_put, &b);
            break;
        case 'X': {
            uint64_t n = (uint64_t)lisp_fixnum_value(va_arg(ap, lisp));
            int shift = 60;

            buffer_put(&b, '#');
            buffer_put(&b, 'x');
            while (shift && !(n >> shift))
                shift -= 4;
            for (; shift >= 0; shift -= 4)
                buffer_put(&b, "0123456789abcdef"[n >> shift & 15]);
            break;
        }
        case 'Z':
            for (const char *s = va_arg(ap, const char *); *s; s++)
                buffer_put(&b, *s);
            break;
        }
    }
    return lisp_string_from_utf8(b.text, b.length);
}

static lisp text(const char *control, ...)
{
    va_list ap;
    lisp string;

    va_start(ap, control);
    string = message(control, ap);
    va_end(ap);
    return string;
}

/* What a symbol has under an indicator on its property list, or NIL. */
lisp property(lisp symbol, lisp indicator)
{
    for (lisp p = lisp_as_symbol(symbol)->plist; lisp_is_cons(p); p = cdr(lisp_as_cons(p)->cdr))
        if (lisp_as_cons(p)->car == indicator)
            return car(lisp_as_cons(p)->cdr);
    return LISP_NIL;
}

/* A function that SETF writes with has a name of two words, (SETF reader), and no symbol's function is called
 * that. It lives in a symbol of its own, in no package, whose name says (SETF READER): the reader keeps that
 * symbol under %SETF on its property list, where SETF looks for it (lisp/boot.lisp, Places), and the symbol keeps
 * the reader under %SETF-OF, for an error to say whose it is. This makes the symbol when the reader has none yet
 * and `make` says so, and gives NIL otherwise. */
lisp lisp_setf_symbol_of(lisp reader, int make)
{
    static const char setf[] = "(SETF ";
    const struct lisp_string *of = lisp_as_string(lisp_as_symbol(reader)->name);
    uint64_t length = lisp_length(of->header);
    lisp symbol = property(reader, S.setf_symbol);
    uint32_t *chars;

    if (lisp_is_symbol(symbol) && symbol != LISP_NIL)
        return symbol;
    if (!make)
        return LISP_NIL;
    symbol = lisp_make_symbol(NULL, length + sizeof setf);
    chars = lisp_as_string(lisp_as_symbol(symbol)->name)->chars;
    for (unsigned i = 0; i < sizeof setf - 1; i++)
        chars[i] = (uint8_t)setf[i];
    memcpy(chars + sizeof setf - 1, of->chars, length * sizeof *chars);
    chars[length + sizeof setf - 1] = ')';
    lisp_as_symbol(symbol)->plist = lisp_cons(S.setf_of, lisp_cons(reader, LISP_NIL));
    lisp_as_symbol(reader)->plist = lisp_cons(S.setf_symbol, lisp_cons(symbol, lisp_as_symbol(reader)->plist));
    return symbol;
}

/* The same for what stands where a function is named: 0 unless that is (SETF reader), a list of those two and
 * nothing more, with a symbol for the reader. NIL is a symbol like the others here: FLET and LABELS can make a
 * function (SETF NIL), and DEFUN refuses the name by itself (define, below). */
lisp lisp_setf_symbol(lisp name, int make)
{
    lisp reader = car(cdr(name));

    if (car(name) != S.setf || !lisp_is_cons(cdr(name)) || cdr(cdr(name)) != LISP_NIL || !lisp_is_symbol(reader))
        return 0;
    return lisp_setf_symbol_of(reader, make);
}

/* FBOUNDP asks (builtin.c): the row that the evaluator has for DECLARE is no function. */
int lisp_is_declare(lisp symbol)
{
    return symbol == S.declare;
}

/* A class stands for its name in a clause of HANDLER-CASE: (find-class 'error) is the type ERROR there. The
 * object system keeps the name first in the structure of a class (lisp/clos.lisp). */
static lisp clause_name(lisp type)
{
    if (lisp_is(type, LISP_STRUCTURE) && lisp_length(lisp_as_structure(type)->header) &&
        car(lisp_as_structure(type)->type) == lisp_symbol_in(lisp_roots.common_lisp, "CLASS", 1))
        return lisp_as_structure(type)->slots[0];
    return type;
}

/* Is a condition of that type one of this type too? DEFINE-CONDITION
 * (lisp/boot.lisp) leaves the parents of a type under %CONDITION on the
 * property list of its name, in the CAR of what it puts there. Every
 * condition is one of the type T. */
static int is_a(lisp type, lisp of, unsigned depth)
{
    if (type == of || of == lisp_roots.t)
        return 1;
    if (!lisp_is_symbol(type) || depth == 16)
        return 0;
    for (lisp parents = car(property(type, S.condition)); lisp_is_cons(parents); parents = lisp_as_cons(parents)->cdr)
        if (is_a(lisp_as_cons(parents)->car, of, depth + 1))
            return 1;
    return 0;
}

/* What a clause of HANDLER-CASE can be for. The name of a type of
 * condition, T or NIL, and an OR, an AND or a NOT of such types, one
 * inside the other as deep as a type's parents go, C decides itself,
 * without a call (covers below): so it finds the clause for a condition
 * where no Lisp can be called, with a stack or a heap that is full. Any
 * other type that TYPEP knows is for a clause too (issue #464): SATISFIES,
 * MEMBER and EQL, the name of a type that is no type of condition, and a
 * name that DEFTYPE gave. TYPEP decides that one, and a condition for a
 * stack or a heap that is full passes such a clause over.
 *
 * clause_well_formed: could this be a type that a clause is for? A symbol
 * is, and so is an OR, an AND or a NOT whose parts are, and any other list
 * that begins with a symbol, which is a type for TYPEP to say. What is
 * refused is a NOT of other than one part, an OR or an AND that is no
 * proper list, a nesting deeper than a type's parents reach, and a list
 * that begins with no symbol. */
static int clause_well_formed(lisp type, unsigned depth)
{
    lisp rest;

    type = clause_name(type);
    rest = cdr(type);
    if (!lisp_is_cons(type))
        return lisp_is_symbol(type);
    if (depth == 16)
        return 0;
    if (lisp_as_cons(type)->car == S.not)
        return lisp_is_cons(rest) && lisp_as_cons(rest)->cdr == LISP_NIL &&
               clause_well_formed(lisp_as_cons(rest)->car, depth + 1);
    if (lisp_as_cons(type)->car == S.or || lisp_as_cons(type)->car == S.and) {
        for (; lisp_is_cons(rest); rest = lisp_as_cons(rest)->cdr)
            if (!clause_well_formed(lisp_as_cons(rest)->car, depth + 1))
                return 0;
        return rest == LISP_NIL;
    }
    return lisp_is_symbol(lisp_as_cons(type)->car);
}

/* Whoever begins a HANDLER-CASE asks about each of its clauses, the
 * evaluator and compiled code (vm.c): 0, with the error under way, for a
 * clause that is for no type at all. */
int clause_type(lisp type)
{
    if (clause_well_formed(type, 0))
        return 1;
    lisp_fail("HANDLER-CASE has a clause for ~S, which is not the name of a type, nor an OR, an AND or a NOT of types",
              type);
    return 0;
}

/* Is a condition of the type TYPE one that a clause for OF takes? 1 yes, 0
 * no, and -1 when only TYPEP can say, for a type that C does not decide
 * itself (issue #464). An OR is -1 when no part is a yes and one is a
 * maybe; an AND is -1 when no part is a no and one is a maybe. */
static int covers(lisp of, lisp type, unsigned depth)
{
    lisp rest;
    int unknown = 0, r;

    of = clause_name(of);
    rest = cdr(of);
    if (!lisp_is_cons(of)) {
        if (of == lisp_roots.t)
            return 1;
        if (of == LISP_NIL)
            return 0;
        if (lisp_is_symbol(of) && property(of, S.condition) != LISP_NIL)
            return is_a(type, of, 0);
        return -1; /* a symbol that is no type of condition: TYPEP knows */
    }
    if (depth == 16)
        return -1;
    if (lisp_as_cons(of)->car == S.not) {
        r = covers(car(rest), type, depth + 1);
        return r < 0 ? -1 : !r;
    }
    if (lisp_as_cons(of)->car == S.or) {
        for (; lisp_is_cons(rest); rest = lisp_as_cons(rest)->cdr)
            if ((r = covers(lisp_as_cons(rest)->car, type, depth + 1)) == 1)
                return 1;
            else if (r < 0)
                unknown = 1;
        return unknown ? -1 : 0;
    }
    if (lisp_as_cons(of)->car == S.and) {
        for (; lisp_is_cons(rest); rest = lisp_as_cons(rest)->cdr)
            if ((r = covers(lisp_as_cons(rest)->car, type, depth + 1)) == 0)
                return 0;
            else if (r < 0)
                unknown = 1;
        return unknown ? -1 : 1;
    }
    return -1; /* (satisfies ...), (member ...) and the like: TYPEP knows */
}

/* Ask TYPEP whether the condition is of the type of a clause that C does
 * not decide itself (issue #464). Only where Lisp can run: offer passes
 * such a clause over for a stack or a heap that is full. A bad type that
 * TYPEP refuses counts as a no. */
static int clause_typep(lisp condition, lisp type)
{
    lisp *base = g_sp, f = lisp_as_symbol(lisp_symbol_in(lisp_roots.common_lisp, "TYPEP", 1))->function, value;

    if (!lisp_is(f, LISP_FUNCTION) || g_sp + 2 > lisp_machine.stack_end)
        return 0;
    *g_sp++ = condition;
    *g_sp++ = type;
    value = lisp_apply(f, 2, base);
    g_sp = base;
    if (g_unwind.to) {
        g_unwind.to = 0;
        g_unwind.tag = LISP_NIL;
        return 0;
    }
    return value != LISP_NIL;
}

/* Conditions. Two kinds of handler can be in force for one. A HANDLER-CASE
 * with a clause for its type takes it: control leaves for the clause, as a
 * THROW leaves for its CATCH. A function that HANDLER-BIND bound to its
 * type is called where the condition was signalled, before anything is
 * left, and takes the condition by leaving, with a RETURN-FROM, a GO or a
 * THROW of its own, which is what invoking a restart comes to
 * (lisp/boot.lisp). A function that returns has declined, and the next
 * handler is asked.
 *
 * The HANDLER-CASEs in force are g_handlers. What HANDLER-BIND bound is a
 * list, the value of %*HANDLERS*, the newest first. Each item is a
 * cluster, (depth (type . function)...): the bindings of one HANDLER-BIND
 * in their order, and how many HANDLER-CASEs were in force when it was
 * evaluated. That count is what puts the two kinds in one order: the
 * HANDLER-CASEs beyond it were made inside the cluster, and are asked
 * before it.
 *
 * A function is called with the handlers that were in force when it was
 * bound and no others, so that a condition which it signals itself does
 * not come back to it: %*HANDLERS* is bound to the clusters after its own,
 * and g_handlers is cut back to the HANDLER-CASEs outside its cluster.
 *
 * The list is Lisp's, and anybody can put anything there: it is looked at
 * before it is followed, like a form. */
enum { ASK, CALL, FRAMES };       /* how offer is to go about it */
enum { NOBODY, TAKEN, WANTED };   /* and what it says */

/* The clause of a HANDLER-CASE that is for a condition of the type, or NIL.
 * A clause that C does not decide itself (covers gives -1) is for TYPEP to
 * say (issue #464): CALL asks it, FRAMES passes it over, for a stack or a
 * heap that is full has no room for the call, and ASK cannot run Lisp
 * either, so it stops and says WANTED, that the decision waits for when
 * Lisp can run (*unknown). */
static lisp clause_for(const struct handler *h, lisp condition, lisp type, int mode, int *unknown)
{
    for (lisp c = h->clauses; lisp_is_cons(c); c = lisp_as_cons(c)->cdr) {
        lisp of = car(lisp_as_cons(c)->car);
        int r;

        if (of == S.no_error)
            continue;
        r = covers(of, type, 0);
        if (r == 1)
            return lisp_as_cons(c)->car;
        if (r == 0)
            continue;
        if (mode == CALL) {
            if (clause_typep(condition, of))
                return lisp_as_cons(c)->car;
            continue;
        }
        if (mode == FRAMES)
            continue;
        *unknown = 1;
        return LISP_NIL;
    }
    return LISP_NIL;
}

unsigned lisp_handler_depth(void)
{
    unsigned n = 0;

    for (const struct handler *h = g_handlers; h; h = h->outer)
        n++;
    return n;
}

/* The handlers are gone through for a condition, the innermost first.
 * CALL: every function that HANDLER-BIND bound to its type is called in
 * its turn, until one leaves or a HANDLER-CASE takes the condition, each
 * of which is TAKEN, with the exit under way; NOBODY when the last one has
 * returned. This calls Lisp, so it is for where Lisp can be called. ASK:
 * nothing is called. A HANDLER-CASE that comes before every such function
 * takes the condition; WANTED says that a function comes first. FRAMES:
 * the same with the HANDLER-CASEs alone. */
static int offer(lisp condition, int mode)
{
    lisp type = lisp_as_condition(condition)->type, entries = LISP_NIL, clause;
    lisp *base = g_sp;
    struct handler *all = g_handlers, *h = all;
    unsigned n = lisp_handler_depth(), bound = g_bound;

    if (mode != FRAMES)
        entries = lisp_as_symbol(S.handlers)->value;
    /* What is held while a function is called: the condition, the clusters from the one that is being gone
     * through, what is left of its bindings, and the function with its argument. */
    for (unsigned i = 0; mode == CALL && i < 5; i++)
        if (!lisp_push(i ? LISP_NIL : condition)) {
            g_sp = base;
            return TAKEN; /* the stack is full, and that is what is under way now */
        }
    for (;; entries = lisp_as_cons(entries)->cdr) {
        lisp depth = lisp_is_cons(entries) ? car(lisp_as_cons(entries)->car) : LISP_NIL;
        unsigned inside = lisp_is_fixnum(depth) && lisp_fixnum_value(depth) > 0 ? (unsigned)lisp_fixnum_value(depth) : 0;

        for (; h && n > inside; h = h->outer, n--) {
            int unknown = 0;

            if ((clause = clause_for(h, condition, type, mode, &unknown)) != LISP_NIL) {
                g_unwind.to = HANDLING;
                g_unwind.tag = condition;
                g_unwind.clause = clause;
                g_unwind.handler = h;
                g_sp = base;
                return TAKEN;
            }
            if (unknown) {
                /* A HANDLER-CASE clause that only TYPEP decides, where Lisp cannot run now: whether it or an
                 * outer handler takes the condition waits for when Lisp can (lisp_error, lisp_handle). */
                g_sp = base;
                return WANTED;
            }
        }
        if (!lisp_is_cons(entries))
            break;
        for (lisp b = cdr(lisp_as_cons(entries)->car); lisp_is_cons(b); b = lisp_as_cons(b)->cdr) {
            if (!is_a(type, car(lisp_as_cons(b)->car), 0))
                continue;
            if (mode == ASK)
                return WANTED;
            base[1] = entries;
            base[2] = b;
            base[3] = cdr(lisp_as_cons(b)->car);
            base[4] = condition;
            g_handlers = h;
            bind_special(S.handlers, lisp_as_cons(entries)->cdr);
            if (!g_unwind.to)
                lisp_apply(base[3], 1, base + 4);
            if (g_unwind.to == SIGNALLING)
                lisp_handle(); /* a condition of the function's own, among the handlers that it was called with */
            unbind(bound);
            g_handlers = all;
            if (g_unwind.to) {
                g_sp = base;
                return TAKEN;
            }
        }
    }
    g_sp = base;
    return NOBODY;
}

/* Would INVOKE-DEBUGGER (lisp/boot.lisp) do anything for a condition but
 * let it go to the top level? It would with a function in *DEBUGGER-HOOK*,
 * and with a restart in force, which is where it looks for an ABORT, and
 * where the debugger stops (lisp/repl.lisp): that one wants the ABORT
 * of a REPL around it. */
static int debugger_wanted(void)
{
    lisp debugger = lisp_as_symbol(S.invoke_debugger)->function, hook = lisp_as_symbol(S.debugger_hook)->value;

    return lisp_is(debugger, LISP_FUNCTION) && lisp_function_kind(debugger) != LISP_MACRO &&
           lisp_function_kind(debugger) != LISP_SPECIAL_OPERATOR &&
           ((hook != LISP_NIL && hook != LISP_UNBOUND) || lisp_is_cons(lisp_as_symbol(S.restarts)->value));
}

/* A condition that nothing handled, and that no debugger stopped for, has
 * every caller return, up to the top level, which says what the condition
 * says. */
lisp lisp_to_top_level(lisp condition)
{
    g_unwind.to = FAILING;
    g_unwind.tag = condition;
    return LISP_NIL;
}

/* A condition that somebody had to handle, and nobody did. It is handed
 * to INVOKE-DEBUGGER when that has something to do, which does not come
 * back, and goes to the top level otherwise. */
lisp lisp_unhandled(lisp condition)
{
    lisp *base = g_sp;

    if (debugger_wanted() && lisp_push(lisp_as_symbol(S.invoke_debugger)->function) && lisp_push(condition)) {
        lisp_apply(base[0], 1, base + 1);
        if (g_unwind.to == SIGNALLING)
            lisp_handle();
        condition = base[1];
    }
    g_sp = base;
    return g_unwind.to ? LISP_NIL : lisp_to_top_level(condition);
}

/* Is *BREAK-ON-SIGNALS* a type that something can be of? NIL, which it is
 * from the start, is the type of nothing. */
static int breaks_on_signals(void)
{
    lisp type = lisp_as_symbol(S.break_on_signals)->value;

    return type != LISP_NIL && type != LISP_UNBOUND && lisp_is(lisp_as_symbol(S.break_on_signal)->function, LISP_FUNCTION);
}

/* A condition of the type in *BREAK-ON-SIGNALS* stops the program before
 * any handler is asked: %BREAK-ON-SIGNAL (lisp/boot.lisp) looks at the
 * type and calls BREAK. The condition when the program goes on from
 * there, and 0 when it left. */
static lisp break_first(lisp condition)
{
    lisp *base = g_sp;

    if (!breaks_on_signals())
        return condition;
    if (lisp_push(lisp_as_symbol(S.break_on_signal)->function) && lisp_push(condition)) {
        lisp_apply(base[0], 1, base + 1);
        if (g_unwind.to == SIGNALLING)
            lisp_handle();
        condition = base[1];
    }
    g_sp = base;
    return g_unwind.to ? 0 : condition;
}

/* SIGNAL and ERROR, as Lisp calls them (builtin.c): the handlers are asked
 * here and now, and a function of HANDLER-BIND's that returns has the
 * caller go on, which is how a warning is muffled or not. For an error
 * that nobody took, see above. Returns NIL. */
lisp lisp_signal(lisp condition, int error)
{
    if (!(condition = break_first(condition)))
        return LISP_NIL;
    if (offer(condition, CALL) == NOBODY && error)
        lisp_unhandled(condition);
    return LISP_NIL;
}

/* A reserve for a function of HANDLER-BIND's when the stack is full (issue
 * #434). The value stack keeps STACK_RESERVE words past the limit it holds
 * a program to, and the thread's own stack keeps half of MARGIN: enough for
 * a function that leaves or declines, not enough for a program to go on in.
 * take_reserve gives it out once, drop_reserve takes it back once the stack
 * has come back below the limit (attend). While it is out a second full
 * stack gets the HANDLER-CASEs alone, as a full stack always did. */
static void take_reserve(void)
{
    g_reserve = 1;
    lisp_machine.stack_end = g_stack + STACK_SLOTS + STACK_RESERVE;
    g_c_limit = (uintptr_t)thread_stack_guard() + PAGE_SIZE + MARGIN / 2;
}

static void drop_reserve(void)
{
    g_reserve = 0;
    lisp_machine.stack_end = g_stack + STACK_SLOTS;
    g_c_limit = (uintptr_t)thread_stack_guard() + PAGE_SIZE + MARGIN;
}

/* A condition that somebody has to handle, from C: when nobody does, every
 * caller returns, up to the top level. What is returned is NIL, so that a
 * function can say return lisp_error(...).
 *
 * Whoever calls this is in the middle of something, with objects in
 * variables that the collector knows nothing of, so no function in Lisp
 * can be called from here. When a function of HANDLER-BIND's is the first
 * to be asked, or INVOKE-DEBUGGER has something to do, the exit under way
 * is SIGNALLING, and every caller returns as for any other, up to the
 * first that would undo something: a binding, a block, a CATCH, a
 * HANDLER-CASE, an UNWIND-PROTECT. That one calls lisp_handle first. For
 * compiled code it is the machine, at the one place where it looks at an
 * exit (vm.c); the evaluator does it on its way out of the form that the
 * condition came up in (eval_car); and whatever binds or cleans up in C
 * does it for itself, as lisp_load_text and the top level do below.
 *
 * So the function is called a little later than the condition was
 * signalled, with everything still as it was then, and cannot have the
 * computation go on from there: what C has given up it has given up. It
 * leaves, or it declines.
 *
 * A heap that is full, and a list of bindings that is full, get the
 * HANDLER-CASEs alone: there is nothing to call a function with. A stack
 * that is full gives a function of HANDLER-BIND's a reserve, once (issue
 * #434, take_reserve): it is offered like any other condition, and the
 * reserve is taken when a function wants it, so lisp_handle can call it.
 * While the reserve is out a second full stack gets the HANDLER-CASEs
 * alone as well. */
lisp lisp_error(lisp condition)
{
    int full = is_a(lisp_as_condition(condition)->type, S.storage_condition, 0);
    int overflow = g_overflow;

    g_overflow = 0;
    if (!full && breaks_on_signals()) {
        /* BREAK comes before any handler, a HANDLER-CASE too, and is Lisp: the callers return to where
         * lisp_handle can call it. */
        g_unwind.to = SIGNALLING;
        g_unwind.tag = condition;
        return LISP_NIL;
    }
    switch (offer(condition, !full || (overflow && !g_reserve) ? ASK : FRAMES)) {
    case NOBODY:
        if (full || !debugger_wanted())
            return lisp_to_top_level(condition);
        /* fall through */
    case WANTED:
        if (full && overflow && !g_reserve)
            take_reserve(); /* the HANDLER-BIND function runs in it, where lisp_handle calls it */
        g_unwind.to = SIGNALLING;
        g_unwind.tag = condition;
        break;
    }
    return LISP_NIL;
}

/* The exit under way is SIGNALLING, and whoever calls this has everything
 * that it holds where the collector finds it, as at a safe point: the
 * handlers are asked, the functions among them called. What comes of it is
 * an exit like any other, to a HANDLER-CASE, to wherever a function went,
 * or to the top level. Returns NIL. */
COLD lisp lisp_handle(void)
{
    lisp condition = g_unwind.tag;

    g_unwind.to = 0;
    g_unwind.tag = LISP_NIL;
    return lisp_signal(condition, 1);
}

/* The exit that a condition began is over: a HANDLER-CASE has taken the
 * condition, or it has come out at a top level. When the condition says
 * that something was full, the collector runs, here: what the computation
 * held is garbage from here on, and until it is freed the heap refuses
 * whatever is long, a string of a hundred characters and the line that
 * ROOM prints (issue #491). Before this the next collection came when a
 * quarter of the room that was left had been used. The exit itself comes
 * to safe points of its own, in the cleanup of an UNWIND-PROTECT, where
 * the computation still holds what it held: so this is done when the exit
 * is over, and not when the condition is made.
 *
 * It is done here and not at the next safe point, because a clause that
 * is a constant comes to none, and neither does compiled code that calls
 * functions in C only: what was made before the collection lay at the very
 * end of the full heap, the values of the form that the REPL keeps in
 * /, and held the heap that long. Whoever calls is where a safe point can
 * be: the condition and all else that it holds is where the collector
 * finds it. The evaluator's HANDLER-CASE, the machine's (vm.c) and the top
 * level call. */
COLD void lisp_exit_over(lisp condition)
{
    if (lisp_is(condition, LISP_CONDITION) && is_a(lisp_as_condition(condition)->type, S.storage_condition, 0))
        lisp_collect();
}

/* A condition of the type named, with its words. It gets a value for the
 * slot of that name unless slot is NULL, and the type that was wanted, in
 * the slot EXPECTED-TYPE, when expected points at one. */
static lisp fail(const char *type, const char *slot, lisp value, const lisp *expected, const char *control, va_list ap)
{
    lisp cl = lisp_roots.common_lisp, home = cl, text, slots = LISP_NIL;

    if (g_unwind.to)
        return LISP_NIL; /* the first thing to go wrong is the one that is reported */
    if (!memcmp(type, "CLARA:", 6)) {
        home = lisp_roots.clara; /* a type that Common Lisp has no name for */
        type += 6;
    }
    text = message(control, ap);
    if (expected)
        slots = lisp_cons(lisp_symbol_in(cl, "EXPECTED-TYPE", 0), lisp_cons(*expected, LISP_NIL));
    if (slot)
        slots = lisp_cons(lisp_symbol_in(cl, slot, 0), lisp_cons(value, slots));
    return lisp_error(lisp_make_condition(lisp_symbol_in(home, type, 1), text, slots));
}

/* An error that says what went wrong and no more than that. */
lisp lisp_fail(const char *control, ...)
{
    va_list ap;
    lisp value;

    va_start(ap, control);
    value = fail("ERROR", NULL, 0, NULL, control, ap);
    va_end(ap);
    return value;
}

/* A condition of the type that has this name in COMMON-LISP, or in CLARA
 * when the name says CLARA: first, with a value for the slot of that name
 * unless slot is NULL: for what a program may want to tell apart from
 * other errors. */
lisp lisp_fail_as(const char *type, const char *slot, lisp value, const char *control, ...)
{
    va_list ap;

    va_start(ap, control);
    value = fail(type, slot, value, NULL, control, ap);
    va_end(ap);
    return value;
}

/* A DIVISION-BY-ZERO keeps the function that divided and the two numbers that it had, for
 * ARITHMETIC-ERROR-OPERATION and ARITHMETIC-ERROR-OPERANDS. The functions in C that divide say which two those
 * are before they begin (lisp_dividing): the ones that the program gave, where the code that finds the zero
 * may have other numbers in its hands, the parts of a ratio or a float's bits. A division by zero that comes
 * up in any other function has neither, and both readers give NIL, as they do for every other arithmetic
 * error. */
static struct division {
    const struct lisp_primitive *by; /* the function that said so, which has to be the one that fails */
    lisp a, b;
} g_division;

void lisp_dividing(lisp a, lisp b)
{
    g_division.by = g_primitive;
    g_division.a = a;
    g_division.b = b;
}

COLD lisp lisp_division_by_zero(void)
{
    lisp cl = lisp_roots.common_lisp, slots = LISP_NIL;

    if (g_unwind.to)
        return LISP_NIL; /* the first thing to go wrong is the one that is reported */
    if (g_primitive && g_division.by == g_primitive) { /* every function that says so has its name in COMMON-LISP */
        slots = lisp_cons(lisp_symbol_in(cl, "OPERANDS", 0),
                          lisp_cons(lisp_cons(g_division.a, lisp_cons(g_division.b, LISP_NIL)), LISP_NIL));
        slots = lisp_cons(lisp_symbol_in(cl, "OPERATION", 0), lisp_cons(lisp_symbol_in(cl, g_primitive->name, 1), slots));
    }
    g_division.by = NULL;
    return lisp_error(lisp_make_condition(lisp_symbol_in(cl, "DIVISION-BY-ZERO", 1),
                                          lisp_string_from_utf8("division by zero", 16), slots));
}

/* A TYPE-ERROR: the object that a function got, and the type that it
 * wanted. A handler asks the condition for both, with TYPE-ERROR-DATUM and
 * TYPE-ERROR-EXPECTED-TYPE, and counts on the object not being of the
 * type. */
lisp lisp_type_error(lisp datum, lisp expected, const char *control, ...)
{
    va_list ap;
    lisp value;

    va_start(ap, control);
    value = fail("TYPE-ERROR", "DATUM", datum, &expected, control, ap);
    va_end(ap);
    return value;
}

/* The type that a text of this kernel names. A word is a symbol of
 * COMMON-LISP, or of CLARA when it begins with CLARA:. A word that begins
 * with a colon is a keyword, digits are an integer, and parentheses make
 * a list: "LIST", "(INTEGER 0)", "(OR STRING NULL)", "(MEMBER :TIMER
 * :SERIAL)". A # is the next of the integers that follow the text, each
 * an int64_t: "(INTEGER 0 (#))" for the places of something that long.
 * Nothing here looks for a mistake in a text. */
static lisp type_from(const char **text, va_list *numbers)
{
    const char *at = *text;
    lisp value = LISP_NIL, tail = LISP_NIL;
    char word[40] = { 0 };
    unsigned length = 0;

    while (*at == ' ')
        at++;
    if (*at == '(') {
        for (at++; *at && *at != ')';) {
            lisp item = lisp_cons(type_from(&at, numbers), LISP_NIL);

            if (tail == LISP_NIL)
                value = item;
            else
                lisp_as_cons(tail)->cdr = item;
            tail = item;
            while (*at == ' ')
                at++;
        }
        *text = *at ? at + 1 : at;
        return value;
    }
    while (*at && *at != ' ' && *at != '(' && *at != ')' && length < sizeof word - 1)
        word[length++] = *at++;
    word[length] = 0;
    *text = at;
    if ((word[0] >= '0' && word[0] <= '9') || (word[0] == '-' && word[1] >= '0' && word[1] <= '9')) {
        int64_t n = 0;

        for (unsigned i = word[0] == '-'; i < length; i++)
            n = n * 10 + (word[i] - '0');
        return lisp_fixnum(word[0] == '-' ? -n : n);
    }
    if (word[0] == '#')
        return lisp_fixnum(va_arg(*numbers, int64_t));
    if (word[0] == ':')
        return lisp_symbol_in(lisp_roots.keyword, word + 1, 1);
    if (!memcmp(word, "CLARA:", 6))
        return lisp_symbol_in(lisp_roots.clara, word + 6, 1);
    return lisp_symbol_in(lisp_roots.common_lisp, word, 0);
}

lisp lisp_type(const char *text, ...)
{
    va_list ap;
    lisp type;

    va_start(ap, text);
    type = type_from(&text, &ap);
    va_end(ap);
    return type;
}

/* The refusal of a function in C: it wants something, and X is not that.
 * The type is what the words stand for. */
lisp lisp_wants_type(const char *what, lisp type, lisp x)
{
    return lisp_type_error(x, type, "~Z wants ~Z, and ~S is not one", g_primitive->name, what, x);
}

/* The same with the type in a text, as lisp_type reads it. The text is
 * NULL where Common Lisp has no name for what is wanted: the condition
 * then names the type NIL, which nothing is of. */
lisp lisp_wants(const char *what, const char *type, lisp x)
{
    return lisp_wants_type(what, type ? lisp_type(type) : LISP_NIL, x);
}

/* The refusal of a list that ends with something other than NIL: that
 * end is the object which is no list. */
lisp lisp_wants_end(lisp list, lisp end)
{
    return lisp_type_error(end, lisp_type("LIST"), "~Z wants a list that ends with NIL, and ~S ends with ~S",
                           g_primitive->name, list, end);
}

/* The errors that the evaluator tells apart for a program. They are
 * functions of their own, kept out of the functions that call them (COLD,
 * above). */

COLD lisp unbound_variable(lisp symbol)
{
    return lisp_fail_as("UNBOUND-VARIABLE", "NAME", symbol, "the variable ~S has no value", symbol);
}

/* The symbol of a function (SETF name) is said as that name, which is what was written. */
COLD lisp undefined_function(lisp symbol)
{
    lisp reader = property(symbol, S.setf_of);

    if (reader != LISP_NIL)
        symbol = lisp_cons(S.setf, lisp_cons(reader, LISP_NIL));
    return lisp_fail_as("UNDEFINED-FUNCTION", "NAME", symbol, "the function ~S is not defined", symbol);
}

COLD lisp program_error(const char *control, ...)
{
    va_list ap;
    lisp value;

    va_start(ap, control);
    value = fail("PROGRAM-ERROR", NULL, 0, NULL, control, ap);
    va_end(ap);
    return value;
}

/* DEFVAR, DEFPARAMETER and DEFCONSTANT refuse a name that DEFINE-SYMBOL-MACRO gave a form: the name would
 * mean two things. */
COLD lisp is_symbol_macro(lisp symbol)
{
    return lisp_fail("~S is a symbol macro, and cannot be made a variable or a constant", symbol);
}

/* (%mark-symbol-macro symbol): the symbol stands for the form under its property %SYMBOL-MACRO from here on,
 * wherever nothing binds it. DEFINE-SYMBOL-MACRO has put the property there (lisp/boot.lisp). */
LISP_PRIMITIVE(lisp_p_mark_symbol_macro)
{
    (void)argc;
    if (!lisp_is_symbol(argv[0]) || special(argv[0]) || !lisp_is_cons(property(argv[0], S.global_symbol_macro)))
        return program_error("~S cannot be a symbol macro", argv[0]);
    lisp_symbol_flag(argv[0], LISP_SYMBOL_MACRO);
    return argv[0];
}

/* (%mark-declaration symbol): from here on a declaration of that name is passed over without a word, and
 * (%known-declaration symbol) asks whether one is (issue #623). lisp/boot.lisp marks the name of a type, a
 * name that (PROCLAIM '(DECLARATION name)) gave, and a name that it has warned of. */
LISP_PRIMITIVE(lisp_p_mark_declaration)
{
    (void)argc;
    if (lisp_is_symbol(argv[0]))
        lisp_symbol_flag(argv[0], LISP_DECLARATION);
    return argv[0];
}

LISP_PRIMITIVE(lisp_p_known_declaration)
{
    (void)argc;
    return lisp_is_symbol(argv[0]) && (lisp_symbol_flags(argv[0]) & LISP_DECLARATION) ? lisp_roots.t : LISP_NIL;
}

/* A declaration that is none of the standard's, no type and no name that PROCLAIM was given: %UNKNOWN-DECLARATION
 * of lisp/boot.lisp is told, once that is there, and warns of it. Seldom, so it is kept out of its caller. */
static COLD void unknown_declaration(lisp declaration)
{
    lisp *base = g_sp;

    if (lisp_as_symbol(S.unknown_declaration)->function == LISP_UNBOUND || !lisp_push(declaration))
        return;
    lisp_apply(S.unknown_declaration, 1, base);
    g_sp = base;
}

/* The text of a definition (issue #569). A DEFVAR, a DEFPARAMETER and a DEFCONSTANT can have one after the
 * value, and a DEFMACRO at the head of its body. %DEFINED-TEXT of lisp/boot.lisp is told, once that is there:
 * the name, what the name is defined as, and the text. DOCUMENTATION keeps it (lisp/clos.lisp). A macro tells
 * also that it has no text, so that the text of a definition before this one goes. */
static COLD void defined_text(lisp name, lisp kind, lisp text)
{
    lisp *base = g_sp;

    if (g_unwind.to || lisp_as_symbol(S.defined_text)->function == LISP_UNBOUND)
        return;
    if (lisp_push(name) && lisp_push(kind) && lisp_push(text))
        lisp_apply(S.defined_text, 3, base);
    g_sp = base;
    lisp_values.count = 1;
}

/* The string that documents a body, or NIL: the first of its forms that is no declaration, when a form
 * follows it. A string that is the last form is the value of the body. */
static lisp body_text(lisp body)
{
    for (; lisp_is_cons(body); body = lisp_as_cons(body)->cdr) {
        lisp form = lisp_as_cons(body)->car;

        if (lisp_is(form, LISP_STRING))
            return lisp_is_cons(lisp_as_cons(body)->cdr) ? form : LISP_NIL;
        if (car(form) != S.declare || !lisp_is_cons(form))
            break;
    }
    return LISP_NIL;
}

COLD lisp control_error(const char *control, ...)
{
    va_list ap;
    lisp value;

    va_start(ap, control);
    value = fail("CONTROL-ERROR", NULL, 0, NULL, control, ap);
    va_end(ap);
    return value;
}

/* The stack is full, of values or of calls: not an error in the program's
 * reasoning, so no handler for errors takes it, as under any Common Lisp. A
 * function of HANDLER-BIND's is offered it all the same, in a reserve
 * (issue #434, lisp_error): g_overflow tells a full stack from a full heap,
 * which comes by another way and has no reserve. */
COLD lisp stack_is_full(void)
{
    g_overflow = 1;
    return lisp_fail_as("STORAGE-CONDITION", NULL, 0,
                        "the stack is full: the forms are nested too deep, or a function calls itself without end");
}

/* The memory one thread's evaluator takes: the struct, the value stack
 * and the stack of bindings, one after the other. */
uint64_t lisp_evaluator_bytes(void)
{
    return sizeof(struct lisp_evaluator) + (STACK_SLOTS + STACK_RESERVE + STACK_SPARE) * sizeof(lisp) +
           BINDINGS * sizeof(struct binding);
}

/* e is the start of that much memory. The struct begins as zeroes: fixnum
 * zeroes to the collector, which takes its words for Lisp values. */
void lisp_evaluator_new(struct lisp_evaluator *e)
{
    memset(e, 0, sizeof *e);
    e->stack = e->sp = (lisp *)(e + 1);
    e->bindings = (struct binding *)(e->stack + STACK_SLOTS + STACK_RESERVE + STACK_SPARE);
    e->values.count = 1;
}

/* A special variable and what one of its bindings put away change places:
 * that undoes the binding, and done again it puts the binding back. */
static void exchange(struct binding *b)
{
    lisp value = lisp_as_symbol(b->symbol)->value;

    lisp_as_symbol(b->symbol)->value = b->value;
    b->value = value;
}

/* The running thread makes way: what the evaluator holds for it goes into
 * e, and its bindings are undone, the newest first, so that the symbols
 * hold what they held before this thread bound them. The thread is at a
 * safe point. */
/* Every binding of the running thread is undone, the newest first, and
 * done again, the oldest first: for a thread that makes way and comes
 * back, and for an image, which is to hold what a variable is outside
 * every binding (image.c). */
void lisp_bindings_out(void)
{
    for (unsigned i = g_bound; i--;)
        exchange(&g_bindings[i]);
}

void lisp_bindings_in(void)
{
    for (unsigned i = 0; i < g_bound; i++)
        exchange(&g_bindings[i]);
}

void lisp_evaluator_out(struct lisp_evaluator *e)
{
    lisp_bindings_out();
    e->sp = g_sp;
    e->call = g_call;
    e->bound = g_bound;
    e->handlers = g_handlers;
    e->unwind = g_unwind;
    e->catches = g_catches;
    e->c_limit = g_c_limit;
    e->primitive = g_primitive;
    e->cleaning = g_cleaning;
    e->values = lisp_values;
    e->step_mode = g_step_mode;
    e->step_frame = g_step_frame;
    e->step_from = g_step_from;
    e->out = g_out;
    e->entered = lisp_machine.entered;
    e->reserve = g_reserve;
}

/* And a thread takes its place: its bindings are done again, the oldest
 * first. */
void lisp_evaluator_in(const struct lisp_evaluator *e)
{
    g_stack = e->stack;
    g_reserve = e->reserve;
    lisp_machine.stack_end = g_stack + STACK_SLOTS + (g_reserve ? STACK_RESERVE : 0);
    g_sp = e->sp;
    g_call = e->call;
    g_bindings = e->bindings;
    g_bound = e->bound;
    g_handlers = e->handlers;
    g_unwind = e->unwind;
    g_catches = e->catches;
    g_c_limit = e->c_limit;
    g_primitive = e->primitive;
    g_cleaning = e->cleaning;
    lisp_values = e->values;
    g_step_mode = e->step_mode;
    g_step_frame = e->step_frame;
    g_step_from = e->step_from;
    g_out = e->out;
    lisp_machine.entered = e->entered;
    lisp_bindings_in();
}

/* What a thread holds: the value stack as far as it is in use, the special
 * variables that are bound, each with the value that its binding keeps,
 * and the words that stay: the values of the last form, and the exit that
 * is under way or was. */
static void reach(const lisp *stack, const lisp *sp, const struct binding *bindings, unsigned bound,
                  const struct lisp_multiple *values, const struct unwind *unwind)
{
    for (const lisp *p = stack; p < sp; p++)
        lisp_reach(*p);
    for (unsigned i = 0; i < bound; i++) {
        lisp_reach(bindings[i].symbol);
        lisp_reach(bindings[i].value);
    }
    for (unsigned i = 0; i < LISP_VALUES_MAX; i++)
        lisp_reach(values->value[i]);
    lisp_reach(unwind->to);
    lisp_reach(unwind->tag);
    lisp_reach(unwind->clause);
}

/* For the collector: everything the evaluator holds for the thread that is
 * running, which is the one that collects, */
void lisp_eval_roots(void)
{
    reach(g_stack, g_sp, g_bindings, g_bound, &lisp_values, &g_unwind);
}

/* and for a thread that is not: it stands at a safe point. */
void lisp_evaluator_reach(const struct lisp_evaluator *e)
{
    reach(e->stack, e->sp, e->bindings, e->bound, &e->values, &e->unwind);
}

/* A safe point of the evaluator's: every object it holds is where
 * lisp_eval_roots finds it. So this is where another thread gets its turn,
 * where the collector runs, when it is time, and where a computation can
 * be stopped: by DESTROY-THREAD, by Ctrl-C on the serial port, and by a
 * heap that is full even after collecting. Says 0 when the evaluation is
 * not to go on. In the middle of a cleanup of UNWIND-PROTECT a thread is
 * neither stopped nor interrupted: what the cleanup is there to give back,
 * a lock for one, would stay taken. It is stopped at the first safe point
 * after the cleanup.
 *
 * This is the part of it that is a call (safe_point, eval.h): it is come
 * to when lisp_attention says that there is something to look at. The
 * word is cleared before anything is looked at, so that what comes up
 * meanwhile is not lost, and whatever is still to be looked at when this
 * returns, a thread that waits for its turn, a stop that could not be
 * acted on yet, sets it again (thread.c, heap.c). So does a thread that
 * is stopped or interrupted here while every safe point is to collect or
 * the self-test watches: it goes on, in a handler or a cleanup, and the
 * safe points after this one count as they did before it (#443). */
/* Ctrl-C, at a safe point where the thread can call Lisp and come back
 * to it as it was (issue #725). CLARA::%INTERRUPTED (lisp/boot.lisp)
 * signals the condition inside a RESTART-CASE with CONTINUE, so the
 * handlers and the debugger have it here, with all of the computation
 * still in force. What a call of Lisp changes and the safe point has to
 * find as it was goes on the value stack first, where the collector sees
 * it: the values of the last form, and the numbers of a division. The
 * function in C that was called last is no object. A safe point keeps
 * everything else that it holds on the value stack already, or where a
 * function in C that is called keeps it (lisp_native_safe_point, vm.c).
 *
 * 1: CONTINUE was invoked, and the computation goes on. 0: the condition
 * led to an exit, which is under way. -1: there is no such function yet,
 * or no room for it on the stack, and nothing was done. */
static COLD int interrupted(void)
{
    lisp *base = g_sp, f = lisp_as_symbol(lisp_symbol_in(lisp_roots.clara, "%INTERRUPTED", 0))->function, value;
    const struct lisp_primitive *primitive = g_primitive;
    struct division division = g_division;
    unsigned n = lisp_values.count;

    if (!lisp_is(f, LISP_FUNCTION) || g_sp + n + 4 > g_stack + STACK_SLOTS)
        return -1;
    memcpy(g_sp, lisp_values.value, n * sizeof(lisp));
    g_sp += n;
    *g_sp++ = division.a;
    *g_sp++ = division.b;
    *g_sp++ = f;
    *g_sp = lisp_make_condition(lisp_symbol_in(lisp_roots.clara, "KEYBOARD-INTERRUPT", 1),
                                text("interrupted from the keyboard"), LISP_NIL);
    g_sp++;
    value = lisp_apply(f, 1, g_sp - 1);
    g_sp = base;
    g_primitive = primitive;
    g_division = division;
    lisp_values.count = n;
    memcpy(lisp_values.value, base, n * sizeof(lisp));
    if (g_unwind.to)
        return 0;
    return value != LISP_NIL ? 1 : -1;
}

/* The step reached a safe point that stops it (issue #740): the debugger
 * has it again, with all of the computation still in force, as Ctrl-C does
 * (interrupted, above). CLARA::%STEPPED (lisp/boot.lisp) shows where the
 * step stopped and reads the serial port and the keyboard, inside a
 * RESTART-CASE with CONTINUE, so the thread can step on or go on. OUT says
 * whether this is a step out, for which VALUES, the values that the frame
 * returned, are shown. The values of the last form, the numbers of a
 * division and the function in C that was called last are kept across the
 * call and put back, as for Ctrl-C. 1: the step went on. 0: a restart led
 * to an exit, which is under way. -1: there is no such function, or no room
 * for the call. */
static COLD int stepped(int out, int shown)
{
    lisp *base = g_sp, f = lisp_as_symbol(lisp_symbol_in(lisp_roots.clara, "%STEPPED", 0))->function, value, values = LISP_NIL;
    const struct lisp_primitive *primitive = g_primitive;
    struct division division = g_division;
    unsigned n = lisp_values.count;

    if (!lisp_is(f, LISP_FUNCTION) || g_sp + n + 5 > g_stack + STACK_SLOTS)
        return -1;
    memcpy(g_sp, lisp_values.value, n * sizeof(lisp));
    g_sp += n;
    /* The values that the frame returned, as a list for the debugger to show (issue #755): making it never
     * collects, and each value is on the value stack already, so none is lost. SHOWN is false where these
     * are not the frame's values: at the safe point that stops a step, and at the first safe point after
     * an exit passed through the frame of a step out. */
    if (shown)
        for (unsigned i = n; i-- > 0;)
            values = lisp_cons(base[i], values);
    *g_sp++ = division.a;
    *g_sp++ = division.b;
    *g_sp++ = out ? lisp_roots.t : LISP_NIL;
    *g_sp++ = values;
    *g_sp++ = shown ? lisp_roots.t : LISP_NIL;
    value = lisp_apply(f, 3, g_sp - 3);
    g_sp = base;
    g_primitive = primitive;
    g_division = division;
    lisp_values.count = n;
    memcpy(lisp_values.value, base, n * sizeof(lisp));
    if (g_unwind.to)
        return 0;
    return value != LISP_NIL ? 1 : -1;
}

/* The machine (vm.c) comes here where the frame of a step out returns, with
 * the values that it returned in lisp_values (issue #755): the debugger has
 * it again, as it does at the safe point that stops a step, and shows the
 * values. VALUE is the first of them. A call that returns one value says
 * only the count in lisp_values, so the first value goes in here: the
 * debugger shows it, and the collector finds it while the debugger runs
 * (issue #759). 1 to go on, 0 when a restart led to an exit, -1 for no room
 * or no such function. */
int lisp_step_out(lisp value)
{
    if (lisp_values.count)
        lisp_values.value[0] = value;
    return stepped(1, 1);
}

/* What a thread was told, acted on: 0 when it is on its way out, stopped
 * or interrupted from the keyboard. ASK says whether Ctrl-C may call Lisp
 * here (interrupted, above). */
static int told(enum lisp_turn turn, int ask)
{
    switch (turn) {
    case LISP_STOP:
        if (!g_unwind.to) {
            g_unwind.to = STOPPING;
            g_unwind.tag = LISP_NIL;
        }
        break;
    case LISP_BREAK:
        if (ask && !g_unwind.to) {
            int went = interrupted();

            if (went > 0) {
                if (lisp_collecting_every() || lisp_compiled_watching())
                    lisp_attention = 1;
                return 1;
            }
            if (!went)
                break;
        }
        lisp_fail_as("CLARA:KEYBOARD-INTERRUPT", NULL, 0, "interrupted from the keyboard");
        break;
    case LISP_GO_ON:
        return 1;
    }
    if (lisp_collecting_every() || lisp_compiled_watching())
        lisp_attention = 1;
    return 0;
}

COLD int attend(void)
{
    int room;

    lisp_attention = 0;
    /* The reserve of a full stack (issue #434) goes back once the stack is below the limit again and no exit
     * is under way: so it is out while the handler runs it (the handler holds the stack above the limit), and
     * in again by the time a program goes on. A second full stack before then gets the HANDLER-CASEs alone. */
    if (g_reserve && !g_unwind.to && g_sp <= g_stack + STACK_SLOTS)
        drop_reserve();
    thread_safe_point();
    if (!told(lisp_thread_safe_point(!g_cleaning), 1))
        return 0;
    /* A collection cannot wait any longer, and a thread is away in the middle of a long sum
     * (lisp_break_point): this one gives its turn up until that thread is back. It is at a safe point and
     * holds everything on the value stack, where the collector finds it, so a Ctrl-C here may call Lisp and
     * the debugger offers CONTINUE too (issue #753). On its own it makes nothing while it waits: the sum
     * holds a collection off (lisp_heap_hold), and the sum thread has its turn as this one gives it up. */
    while ((room = lisp_heap_safe_point()) < 0)
        if (!told(lisp_thread_pass(!g_cleaning), 1))
            return 0;
    if (!room)
        lisp_fail_as("STORAGE-CONDITION", NULL, 0,
                     "the heap is full: what the collector could free is not enough to go on");
    if (lisp_compiled_watching())
        lisp_attention = 1; /* the self-test wants the next safe point of compiled code looked at as well */
    /* The debugger's step (issue #740): when a thread steps and this safe point stops the step, the debugger
     * has it again, as Ctrl-C does. It is not stopped in the middle of a cleanup. The mode is cleared first,
     * so that the thread goes on unless the debugger steps it again (CLARA::%STEP, which sets it anew). */
    if (g_step_mode && !g_cleaning && !g_unwind.to && lisp_step_here()) {
        int out = g_step_mode == 3;

        g_step_mode = 0;
        if (stepped(out, 0) == 0)
            return 0; /* a restart led to an exit, which is under way */
    }
    if (g_step_mode)
        lisp_attention = 1; /* each safe point is looked at until the step stops */
    return !g_unwind.to;
}

/* For a function in C that has waited (thread.c): other threads have had
 * the runtime meanwhile, and this one may have been told to stop. */
int lisp_safe_point(void)
{
    return attend();
}

/* For a sum in C that takes long (integer.c, Julio's issue #518): the part
 * of a safe point that such a sum can come to. Another thread gets its
 * turn when it waits for one and a tick has gone by (lisp_thread_turn,
 * thread.c; issue #533). Then the thread is stopped, or interrupted from
 * the keyboard as it is at a safe point, and not in the middle of a
 * cleanup. ASK says whether the keyboard interrupt may call Lisp here, so
 * the debugger offers CONTINUE: the long product, the long division, the
 * reader and the printer pass 1, because they put their integers and their
 * result on the value stack first, where the collector finds them
 * (lisp_integer_multiply, lisp_integer_divide, lisp_integer_read,
 * digits_of; issues #742 and #753). A collection is then safe: no object
 * moves, so the pieces that the sum reads stay where they are. The sum
 * still holds every other thread off a collection while it is away
 * (lisp_heap_hold); a thread that waits for one in attend is at a safe
 * point and holds everything on the value stack, so it offers CONTINUE too
 * (issue #753). A thread that is on its way out leaves the
 * word set, and the next long sum on that way gives up at its first row:
 * the printer goes through an object twice, once for the length of the
 * text, and the second time would take as long as the first was going to.
 *
 * What the evaluator keeps for the thread is put away and brought back
 * with the runtime. The two numbers of a division are the one thing here
 * that is every thread's (g_division), and another thread may divide
 * meanwhile: they are kept across the turn. */
int lisp_break_point(int ask)
{
    if (!g_unwind.to) {
        struct division kept = g_division;

        lisp_thread_turn();
        g_division = kept;
    }
    if (!g_unwind.to && told(lisp_thread_told(!g_cleaning), ask))
        return 1;
    lisp_attention = 1;
    return 0;
}

/* The value stack. lisp_push looks whether there is room; the evaluator's
 * own few pushes between two checks do not, and STACK_SPARE is for them. */
lisp *lisp_stack(void)
{
    return g_sp;
}

void lisp_stack_drop(lisp *to)
{
    g_sp = to;
}

int lisp_push(lisp x)
{
    if (g_sp >= lisp_machine.stack_end) {
        stack_is_full();
        return 0;
    }
    *g_sp++ = x;
    return 1;
}

/* The evaluator calls itself in C for every form inside a form, and so do
 * a few of the functions in C, on a stack that ends at a guard page. The
 * address of a local variable says how far down it has come. */
int lisp_out_of_stack(void)
{
    char here;

    if ((uintptr_t)&here >= g_c_limit && g_sp < lisp_machine.stack_end)
        return 0;
    stack_is_full();
    return 1;
}

/* Special variables. */
void bind_special(lisp symbol, lisp value)
{
    if (g_bound == BINDINGS) {
        lisp_fail_as("STORAGE-CONDITION", NULL, 0, "too many special variables are bound at once: more than ~A",
                     lisp_fixnum(BINDINGS));
        return;
    }
    g_bindings[g_bound].symbol = symbol;
    g_bindings[g_bound++].value = lisp_as_symbol(symbol)->value;
    lisp_as_symbol(symbol)->value = value;
}

void unbind(unsigned to)
{
    while (g_bound > to) {
        g_bound--;
        lisp_as_symbol(g_bindings[g_bound].symbol)->value = g_bindings[g_bound].value;
    }
}

/* The same for the rest of the runtime, which has lisp.h and not the
 * stack of bindings: the printer binds its variables around the Lisp that
 * it asks (builtin.c). */
unsigned lisp_bound(void)
{
    return g_bound;
}

void lisp_bind(lisp symbol, lisp value)
{
    bind_special(symbol, value);
}

void lisp_unbind(unsigned to)
{
    unbind(to);
}

/* Environments. */
static lisp make_frame(lisp parent, int kind, uint64_t pairs)
{
    lisp frame = lisp_make_vector(2 + 2 * pairs);

    lisp_as_vector(frame)->items[0] = parent;
    lisp_as_vector(frame)->items[1] = lisp_fixnum(kind);
    return frame;
}

/* Where the nearest frame of that kind keeps what the name stands for, or
 * NULL when no frame has the name. */
static lisp *lookup(lisp env, int kind, lisp name)
{
    for (; env != LISP_NIL; env = lisp_as_vector(env)->items[0]) {
        struct lisp_vector *frame = lisp_as_vector(env);

        if (frame->items[1] != lisp_fixnum(kind))
            continue;
        for (uint64_t i = 2; i < lisp_length(frame->header); i += 2)
            if (frame->items[i] == name)
                return &frame->items[i + 1];
    }
    return NULL;
}

/* The same for the name of a variable, which SYMBOL-MACROLET can have
 * given a form to stand for. When the nearest frame with the name is one
 * of those, what is kept there is a cons with the form in its CAR, for
 * eval_car, and the address that comes back says so by its lowest bit,
 * which no address of a word has: is_form and form_cell take it apart.
 * That costs the evaluator no word of its frame, of which every form
 * inside a form has one. */
static lisp *lookup_variable(lisp env, lisp name)
{
    for (; env != LISP_NIL; env = lisp_as_vector(env)->items[0]) {
        struct lisp_vector *frame = lisp_as_vector(env);
        lisp kind = frame->items[1];

        if (kind != lisp_fixnum(VARIABLES) && kind != lisp_fixnum(SYMBOL_MACROS))
            continue;
        for (uint64_t i = 2; i < lisp_length(frame->header); i += 2)
            if (frame->items[i] == name) {
                /* A name that a declaration made special here has no value in the frame: it
                 * means the dynamic variable, as a name that no frame has does. */
                if (frame->items[i + 1] == LISP_UNBOUND)
                    return NULL;
                return (lisp *)((uintptr_t)&frame->items[i + 1] | (kind == lisp_fixnum(SYMBOL_MACROS)));
            }
    }
    return NULL;
}

static inline int is_form(const lisp *found)
{
    return (uintptr_t)found & 1;
}

/* A name that DEFINE-SYMBOL-MACRO gave a form (lisp/boot.lisp) keeps under %SYMBOL-MACRO a cons of the form as
 * it was written, which MACROEXPAND-1 and the compiler get, and a list of one copy of it, which the evaluator
 * evaluates: eval_car puts the expansion of a macro call where the call was, and what a program asks
 * MACROEXPAND-1 for is the form as it was written. The flag LISP_SYMBOL_MACRO says that the property is there,
 * so a name that is no symbol macro costs the look at one bit. This gives the cons, or 0 for a name that has
 * none: a program can take a property away, and the name means the variable again. */
static lisp symbol_macro_of(lisp symbol)
{
    lisp kept;

    if (!symbol_macro(symbol) || special(symbol))
        return 0;
    kept = property(symbol, S.global_symbol_macro);
    return lisp_is_cons(kept) && lisp_is_cons(lisp_as_cons(kept)->cdr) ? kept : 0;
}

static inline lisp form_cell(const lisp *found)
{
    return *(const lisp *)((uintptr_t)found & ~(uintptr_t)1);
}

/* (DECLARE (SPECIAL name...)) at the start of a body makes each name a
 * dynamic variable for that body. The form that the body belongs to binds
 * such a name dynamically, and the body's forms read and set the dynamic
 * variable, whatever is bound around them.
 *
 * special_declarations gives the body back when its declarations say
 * SPECIAL of anything, and 0 when they do not, which is nearly always: a
 * form that binds asks once, and hands the answer to bind_variable. */
static lisp special_declarations(lisp body)
{
    for (lisp b = body; lisp_is_cons(b); b = lisp_as_cons(b)->cdr) {
        lisp form = lisp_as_cons(b)->car;

        if (lisp_is(form, LISP_STRING) && lisp_is_cons(lisp_as_cons(b)->cdr))
            continue;
        if (car(form) != S.declare || !lisp_is_cons(form))
            return 0;
        for (lisp d = lisp_as_cons(form)->cdr; lisp_is_cons(d); d = lisp_as_cons(d)->cdr)
            if (car(lisp_as_cons(d)->car) == S.special)
                return body;
    }
    return 0;
}

static int declared_special(lisp body, lisp symbol)
{
    for (; lisp_is_cons(body); body = lisp_as_cons(body)->cdr) {
        lisp form = lisp_as_cons(body)->car;

        if (lisp_is(form, LISP_STRING) && lisp_is_cons(lisp_as_cons(body)->cdr))
            continue;
        if (car(form) != S.declare || !lisp_is_cons(form))
            return 0;
        for (lisp d = lisp_as_cons(form)->cdr; lisp_is_cons(d); d = lisp_as_cons(d)->cdr)
            if (car(lisp_as_cons(d)->car) == S.special)
                for (lisp n = cdr(lisp_as_cons(d)->car); lisp_is_cons(n); n = lisp_as_cons(n)->cdr)
                    if (lisp_as_cons(n)->car == symbol)
                        return 1;
    }
    return 0;
}

/* A variable gets its value. A special one is bound there and then, and
 * so is one that the declarations of the body say SPECIAL of (declared:
 * what special_declarations gave), which leaves its name on the value
 * stack with no value, so that the forms after it take the name for the
 * dynamic variable (lookup_variable). Any other waits on the value stack,
 * name and value, for flush to put it in a frame with the ones around it. */
static void bind_variable(lisp symbol, lisp value, lisp declared)
{
    if (!lisp_is_symbol(symbol) || constant(symbol))
        lisp_fail("~S cannot be the name of a variable", symbol);
    else if (special(symbol))
        bind_special(symbol, value);
    else if (declared && declared_special(declared, symbol)) {
        bind_special(symbol, value);
        if (!g_unwind.to && lisp_push(symbol))
            lisp_push(LISP_UNBOUND);
    } else if (lisp_push(symbol))
        lisp_push(value);
}

/* The variables that wait on the stack from pairs up become a frame on
 * top of the environment in *e, which is a slot of the stack too. */
static void flush(lisp *e, lisp *pairs)
{
    uint64_t n = (uint64_t)(g_sp - pairs) / 2;

    if (n && !g_unwind.to) {
        lisp frame = make_frame(*e, VARIABLES, n);

        memcpy(lisp_as_vector(frame)->items + 2, pairs, 2 * n * sizeof(lisp));
        *e = frame;
    }
    g_sp = pairs;
}

lisp make_function(enum lisp_function_kind kind, lisp name, lisp code, lisp env)
{
    struct lisp_function *f = lisp_alloc(LISP_FUNCTION, kind);

    f->name = name;
    f->code = code;
    f->env = env;
    if (kind == LISP_COMPILED)
        f->entry = (lisp)lisp_native_entry(code); /* where the processor runs it itself, if there is such code */
    return (lisp)(uintptr_t)f | LISP_TAG_OBJECT;
}

/* Lambda lists: parameters to arguments.
 *
 *   required parameters
 *   &optional name, (name default), (name default supplied-p)
 *   &rest name, and &body, which is the same
 *   &key name, (name default supplied-p), ((keyword name) default supplied-p), &allow-other-keys
 *   &aux name, (name value)
 *
 * and in a macro's lambda list also &whole name, a list in the place of a
 * name, for an argument that is a list and is taken apart in the same
 * way, and a dot before the last name instead of &rest. At the top of a
 * macro's lambda list, and nowhere else, &environment name takes the
 * environment that the macro's form stands in.
 *
 * The arguments are argc words at argv, on the value stack; whole is the
 * form of a macro's call, the list that is taken apart, or NIL for a
 * function, and the list that the arguments were spread from is made of
 * it here: one argument fewer keeps the nine of this function in the
 * registers, and the frame of apply_closure sixteen bytes smaller, which
 * every call of a walked function has on the stack. A default is evaluated
 * where the parameters before it can be seen: the ones that wait become a
 * frame first. So do they when a list is taken apart, which uses the top
 * of the stack for its own arguments.
 *
 * macro says what kind of list it is: a function's (PLAIN), a list that is
 * taken apart (APART), or the top of a macro's lambda list (MACRO), where
 * argv[-1] is the environment of the macro's form (expand). A parameter
 * after &ENVIRONMENT is bound before the others, wherever it stands, so
 * that a default before it can ask the environment: the list is ASKED
 * then, and BOUND once the loop has passed that parameter, after which
 * another is refused. declared is what special_declarations made of the
 * body that the variables are for. */
enum { PLAIN, APART, MACRO, ASKED, BOUND };

static void bind(lisp f, lisp list, unsigned argc, lisp *argv, lisp *e, int macro, lisp whole, lisp declared);

static lisp nthcdr(lisp list, unsigned n)
{
    while (n--)
        list = cdr(list);
    return list;
}

static void bind_parameter(lisp f, lisp parameter, lisp value, lisp *e, lisp *pairs, int macro, lisp declared)
{
    lisp *argv;
    unsigned argc = 0;

    if (macro && parameter == LISP_NIL) { /* () where a list is taken apart is the empty pattern (issue #516): it
                                             binds nothing, and what stands in its place has to be the empty list */
        if (value != LISP_NIL)
            program_error("~S got too many arguments", f);
        return;
    }
    if (!macro || lisp_is_symbol(parameter)) {
        bind_variable(parameter, value, declared);
        return;
    }
    flush(e, pairs);
    if (!lisp_push(value)) /* the list itself, which a parameter after &REST or a dot takes the rest of */
        return;
    argv = g_sp;
    for (lisp v = value; lisp_is_cons(v); v = lisp_as_cons(v)->cdr, argc++)
        if (!lisp_push(lisp_as_cons(v)->car))
            return;
    bind(f, parameter, argc, argv, e, APART, value, declared);
    g_sp = pairs;
}

static void bind(lisp f, lisp list, unsigned argc, lisp *argv, lisp *e, int macro, lisp whole, lisp declared)
{
    enum { REQUIRED, OPTIONAL, REST, KEY, AUX } mode = REQUIRED;
    lisp *pairs = g_sp, parameter, variable, value, supplied, keyword;
    lisp source = macro == APART ? whole : whole == LISP_NIL ? 0 : cdr(whole);
    unsigned i = 0, first = 0, k;
    uint64_t known = 0; /* the keyword arguments that some parameter asked for: a bit for each */
    int rest = 0, keys = 0, allow = 0;

    if (macro == MACRO)
        for (lisp l = list; lisp_is_cons(l); l = lisp_as_cons(l)->cdr)
            if (lisp_as_cons(l)->car == S.environment) {
                bind_variable(car(lisp_as_cons(l)->cdr), lisp_environment(argv[-1]), declared);
                macro = ASKED;
                break;
            }
    for (; lisp_is_cons(list) && !g_unwind.to; list = lisp_as_cons(list)->cdr) {
        parameter = lisp_as_cons(list)->car;
        if (parameter == S.optional)
            mode = OPTIONAL;
        else if (parameter == S.rest || parameter == S.body)
            mode = REST;
        else if (parameter == S.key) {
            mode = KEY;
            keys = 1;
            first = i;
            if ((argc - i) & 1)
                program_error("~S got an odd number of keyword arguments", f);
            else if (argc - i > 128)
                program_error("~S got more than 64 keyword arguments", f);
            for (k = i; k + 1 < argc; k += 2)
                if (argv[k] == S.allow) { /* the first one that the call says counts, as for every keyword */
                    if (argv[k + 1] != LISP_NIL)
                        allow = 1;
                    break;
                }
        } else if (parameter == S.allow_other_keys)
            allow = 1;
        else if (parameter == S.aux)
            mode = AUX;
        else if (parameter == S.whole && macro) {
            list = lisp_as_cons(list)->cdr;
            bind_variable(car(list), whole, declared);
        } else if (parameter == S.environment && macro == ASKED) {
            macro = BOUND;
            list = lisp_as_cons(list)->cdr;
        } else if (parameter == S.environment)
            lisp_fail(macro == BOUND ? "&ENVIRONMENT twice in a macro's lambda list"
                                     : "&ENVIRONMENT belongs at the top of a macro's lambda list, and this is another place");
        else {
            variable = mode != REQUIRED && mode != REST && lisp_is_cons(parameter) ? lisp_as_cons(parameter)->car
                                                                                    : parameter;
            supplied = lisp_roots.t;
            switch (mode) {
            case REQUIRED:
                if (i == argc) {
                    program_error("~S got too few arguments", f);
                    return;
                }
                value = argv[i++];
                break;
            case REST:
                value = LISP_NIL;
                if (source)
                    value = nthcdr(source, i);
                else
                    for (k = argc; k > i; k--)
                        value = lisp_cons(argv[k - 1], value);
                rest = 1;
                break;
            case OPTIONAL:
                if (i < argc) {
                    value = argv[i++];
                    break;
                }
                goto missing;
            case KEY:
                if (lisp_is_cons(variable)) {
                    keyword = lisp_as_cons(variable)->car;
                    variable = car(lisp_as_cons(variable)->cdr);
                } else if (lisp_is_symbol(variable)) {
                    const struct lisp_string *name = lisp_as_string(lisp_as_symbol(variable)->name);

                    keyword = lisp_intern(lisp_roots.keyword, name->chars, lisp_length(name->header));
                } else {
                    lisp_fail("~S cannot be the name of a variable", variable);
                    return;
                }
                value = LISP_UNBOUND;
                for (k = first; k + 1 < argc; k += 2)
                    if (argv[k] == keyword) {
                        known |= 1ULL << ((k - first) / 2);
                        if (value == LISP_UNBOUND)
                            value = argv[k + 1];
                    }
                if (value != LISP_UNBOUND)
                    break;
                goto missing;
            default:
            missing:
                supplied = LISP_NIL;
                value = LISP_NIL;
                if (lisp_is_cons(parameter) && lisp_is_cons(lisp_as_cons(parameter)->cdr)) {
                    flush(e, pairs);
                    value = eval_car(lisp_as_cons(parameter)->cdr, *e);
                    if (g_unwind.to)
                        return;
                }
            }
            bind_parameter(f, variable, value, e, pairs, macro, declared);
            if ((mode == OPTIONAL || mode == KEY) && car(cdr(cdr(parameter))) != LISP_NIL)
                bind_variable(car(cdr(cdr(parameter))), supplied, declared);
        }
    }
    if (g_unwind.to)
        return;
    if (list != LISP_NIL) {
        if (!macro || !lisp_is_symbol(list)) {
            lisp_fail("the lambda list of ~S ends in ~S", f, list);
            return;
        }
        bind_variable(list, nthcdr(source, i), declared);
        rest = 1;
    }
    if (!rest && !keys && i < argc)
        program_error("~S got too many arguments", f);
    if (keys && !allow)
        for (k = first; k + 1 < argc; k += 2)
            if (!(known >> ((k - first) / 2) & 1) && argv[k] != S.allow) {
                program_error("~S does not take the keyword argument ~S", f, argv[k]);
                break;
            }
    flush(e, pairs);
}

/* What a body begins with and is not a form: declarations, which are
 * looked at and passed over, and a string before them or before the rest
 * of the body, which is documentation. One declaration changes what the
 * forms mean, SPECIAL: every name that it gives goes into a frame on top
 * of the environment in *e, a slot of the stack, with no value, and the
 * body's forms take such a name for the dynamic variable. What comes back
 * is the body from its first form on. */
static lisp declarations(lisp body, lisp *e)
{
    lisp *pairs = g_sp;

    for (;; body = lisp_as_cons(body)->cdr) {
        lisp form = car(body);

        if (lisp_is(form, LISP_STRING) && lisp_is_cons(cdr(body)))
            continue;
        if (car(form) != S.declare || !lisp_is_cons(form))
            break;
        for (lisp d = cdr(form); lisp_is_cons(d); d = lisp_as_cons(d)->cdr) {
            lisp which = car(lisp_as_cons(d)->car);

            if (which != S.special) {
                /* a name that says nothing here and is not known to say nothing gets a warning, once
                   (issue #623); a list in its place is a type */
                if (lisp_is_symbol(which) ? !(lisp_symbol_flags(which) & LISP_DECLARATION) : !lisp_is_cons(which)) {
                    unknown_declaration(lisp_as_cons(d)->car);
                    if (g_unwind.to) {
                        g_sp = pairs;
                        return LISP_NIL;
                    }
                }
                continue;
            }
            for (lisp n = cdr(lisp_as_cons(d)->car); lisp_is_cons(n); n = lisp_as_cons(n)->cdr) {
                lisp name = lisp_as_cons(n)->car;

                if (!lisp_is_symbol(name) || constant(name)) {
                    lisp_fail("~S cannot be the name of a variable", name);
                    g_sp = pairs;
                    return LISP_NIL;
                }
                if (!special(name) && (!lisp_push(name) || !lisp_push(LISP_UNBOUND))) {
                    g_sp = pairs;
                    return LISP_NIL;
                }
            }
        }
    }
    flush(e, pairs);
    return body;
}

/* The forms of a body with a name that RETURN-FROM can leave them by. */
static lisp block(lisp name, lisp body, lisp env)
{
    lisp frame = make_frame(env, BLOCK, 1), value;
    struct lisp_vector *v = lisp_as_vector(frame);

    v->items[2] = name;
    v->items[3] = lisp_roots.t; /* until it has been left */
    *g_sp++ = frame;
    value = progn(body, frame);
    v->items[3] = LISP_NIL;
    if (g_unwind.to == frame) {
        g_unwind.to = 0;
        value = lisp_values.count ? lisp_values.value[0] : LISP_NIL;
    }
    g_sp--;
    return value;
}

/* A function written in Lisp, or a macro's, called. The parameters go into
 * a frame on top of the environment the function was made in, and a
 * function with a name has a block of that name around its body, which
 * for (SETF reader) is the reader. */
static lisp apply_closure(lisp f, unsigned argc, lisp *argv, lisp whole)
{
    const struct lisp_function *fn = lisp_as_function(f);
    lisp *base = g_sp, value = LISP_NIL, body;
    unsigned bound = g_bound;

    *g_sp++ = f;       /* in use for as long as its body is evaluated, whatever its name comes to mean meanwhile */
    *g_sp++ = fn->env; /* base[1]: the environment of the body, once the parameters have a frame on top of it */
    bind(f, car(fn->code), argc, argv, base + 1, lisp_function_kind(f) == LISP_MACRO ? MACRO : PLAIN, whole,
         special_declarations(cdr(fn->code)));
    if (!g_unwind.to) {
        body = declarations(cdr(fn->code), base + 1);
        if (!g_unwind.to)
            value = fn->name == LISP_NIL ? progn(body, base[1])
                                         : block(lisp_is_cons(fn->name) ? car(cdr(fn->name)) : fn->name, body,
                                                 base[1]);
    }
    unbind(bound);
    g_sp = base;
    return value;
}

/* Environments as Lisp sees them. A macro can ask where its form stands
 * (&ENVIRONMENT), and hand that on to MACROEXPAND-1, MACROEXPAND and
 * MACRO-FUNCTION, which then see the macros of MACROLET and the names of
 * SYMBOL-MACROLET around the form. What it gets is an environment: a
 * structure of two lists, as the compiler keeps them (lisp/compiler.lisp).
 *
 *   functions  (name :MACRO . function) for a macro of MACROLET, and
 *              (name . anything else) for a function of FLET or LABELS
 *   variables  (name :SYMBOL-MACRO . form) for a name of SYMBOL-MACROLET,
 *              and (name . anything else) for a variable
 *
 * The first entry with a name is the one in sight. The function of a
 * macro is one of a form and an environment, or a macro that the evaluator
 * made. Lisp cannot change an environment: nothing reads or writes the two
 * slots but this file. */
static lisp environment_type(void)
{
    lisp name = S.an_environment, key = S.structure, type = property(name, key);

    if (!lisp_is_cons(type)) { /* the first environment of this world: DEFSTRUCT's own list for it comes later */
        type = lisp_cons(name, lisp_cons(lisp_symbol_in(lisp_roots.common_lisp, "FUNCTIONS", 0),
                                         lisp_cons(lisp_symbol_in(lisp_roots.common_lisp, "VARIABLES", 0), LISP_NIL)));
        lisp_as_symbol(name)->plist = lisp_cons(key, lisp_cons(type, lisp_as_symbol(name)->plist));
    }
    return type;
}

lisp lisp_make_environment(lisp functions, lisp variables)
{
    lisp type = environment_type();
    struct lisp_structure *s = lisp_alloc(LISP_STRUCTURE, 2);

    s->type = type;
    s->slots[0] = functions;
    s->slots[1] = variables;
    return (lisp)(uintptr_t)s | LISP_TAG_OBJECT;
}

int lisp_is_environment(lisp x)
{
    return lisp_is(x, LISP_STRUCTURE) && lisp_length(lisp_as_structure(x)->header) == 2 &&
           car(lisp_as_structure(x)->type) == S.an_environment;
}

/* The environment that the evaluator's own frames come to: what a macro
 * of a walked form is given. NIL is the environment with nothing in it,
 * and an environment is given back as it is. */
lisp lisp_environment(lisp env)
{
    lisp functions = LISP_NIL, variables = LISP_NIL, *function = &functions, *variable = &variables;

    if (!lisp_is(env, LISP_VECTOR))
        return env;
    for (; lisp_is(env, LISP_VECTOR); env = lisp_as_vector(env)->items[0]) {
        const struct lisp_vector *frame = lisp_as_vector(env);
        lisp kind = frame->items[1], **to, held;

        if (kind == lisp_fixnum(FUNCTIONS))
            to = &function;
        else if (kind == lisp_fixnum(VARIABLES) || kind == lisp_fixnum(SYMBOL_MACROS))
            to = &variable;
        else
            continue;
        for (uint64_t i = 2; i < lisp_length(frame->header); i += 2) {
            if (!lisp_is_symbol(frame->items[i])) /* the place that a special variable of a LET left empty */
                continue;
            held = frame->items[i + 1];
            if (kind == lisp_fixnum(SYMBOL_MACROS))
                held = lisp_cons(S.symbol_macro, car(held));
            else if (kind == lisp_fixnum(FUNCTIONS) && lisp_is(held, LISP_FUNCTION) && lisp_function_kind(held) == LISP_MACRO)
                held = lisp_cons(S.macro, held);
            else
                held = lisp_roots.t;
            **to = lisp_cons(lisp_cons(frame->items[i], held), LISP_NIL);
            *to = &lisp_as_cons(**to)->cdr;
        }
    }
    return lisp_make_environment(functions, variables);
}

/* What a name has in a list of an environment: the CDR of its first entry
 * there, or 0 when the list has none. */
static lisp in_sight(lisp list, lisp name)
{
    for (; lisp_is_cons(list); list = lisp_as_cons(list)->cdr)
        if (car(lisp_as_cons(list)->car) == name && lisp_is_cons(lisp_as_cons(list)->car))
            return lisp_as_cons(lisp_as_cons(list)->car)->cdr;
    return 0;
}

/* What a macro makes of a form: its function, called with the subforms of
 * the form as they stand. env is where the form stands: a frame of the
 * evaluator's, an environment, or NIL. */
static lisp expand(lisp macro, lisp form, lisp env)
{
    lisp *base = g_sp, value = LISP_NIL;
    unsigned argc = 0;

    *g_sp++ = macro;
    if (lisp_is(lisp_as_function(macro)->code, LISP_FUNCTION)) {
        /* A macro whose code is a function. One that (SETF MACRO-FUNCTION) made of a function
         * (lisp_make_macro), which every macro of the compiler's is (DEFMACRO, vm.c), has T where
         * the other has no environment: its function takes the form and an environment, as the
         * standard has it. One that a compiler before 0.0.156 made, in a world that was saved,
         * takes the whole form and nothing else. */
        *g_sp++ = form;
        *g_sp++ = LISP_NIL;
        if (lisp_as_function(macro)->env == lisp_roots.t) {
            g_sp[-1] = lisp_environment(env);
            value = lisp_apply(lisp_as_function(macro)->code, 2, base + 1);
        } else
            value = lisp_apply(lisp_as_function(macro)->code, 1, base + 1);
        goto out;
    }
    *g_sp++ = env; /* base[1]: for a parameter after &ENVIRONMENT (bind) */
    for (lisp a = cdr(form); lisp_is_cons(a); a = lisp_as_cons(a)->cdr, argc++)
        if (!lisp_push(lisp_as_cons(a)->car))
            goto out;
    value = apply_closure(macro, argc, base + 2, form);
out:
    g_sp = base;
    return value;
}

/* *MACROEXPAND-HOOK*. Every expansion goes through the function that the variable holds, which gets the
 * function that expands, the form and the environment: the evaluator's expansions and MACROEXPAND-1's here,
 * and the compiler's through MACROEXPAND-1 and by itself (lisp/compiler.lisp). The variable holds FUNCALL to
 * begin with, the symbol, and while it holds that or the function of FUNCALL nothing is called but what
 * expands, so an expansion pays the look at one variable. Any other hook is called by %HOOKED-EXPANSION of
 * lisp/boot.lisp, which makes the function that the hook gets of `what`: a macro, a special form that expands,
 * the function of a macro of MACROLET's that the compiler made, or for a name that stands for a form a list of
 * that form. */
static int hooked(void)
{
    lisp hook = lisp_as_symbol(S.macroexpand_hook)->value;

    return hook != S.funcall && hook != lisp_as_symbol(S.funcall)->function;
}

static lisp through_hook(lisp what, lisp form, lisp env)
{
    lisp *base = g_sp, value;

    *g_sp++ = what;
    *g_sp++ = form;
    *g_sp++ = LISP_NIL;
    g_sp[-1] = lisp_environment(env);
    value = lisp_apply(S.hooked_expansion, 3, base);
    g_sp = base;
    lisp_values.count = 1;
    return value;
}

/* The same for a name that stands for the form `expansion`: what the hook makes of it, or the form itself. */
static lisp symbol_through_hook(lisp symbol, lisp expansion, lisp env)
{
    lisp *base = g_sp, value;

    if (!hooked())
        return expansion;
    *g_sp++ = expansion;
    value = through_hook(lisp_cons(expansion, LISP_NIL), symbol, env);
    g_sp = base;
    return value;
}

/* The value of such a name while a hook hears of every expansion: the form that the hook gave, evaluated. */
static lisp eval_hooked_symbol(lisp symbol, lisp expansion, lisp env)
{
    lisp *base = g_sp, value = symbol_through_hook(symbol, expansion, env);

    if (g_unwind.to)
        return LISP_NIL;
    *g_sp++ = value;
    g_sp[-1] = lisp_cons(value, LISP_NIL);
    value = eval_car(*base, env);
    g_sp = base;
    return value;
}

/* MACROEXPAND-1: what the macro that a form calls makes of it, or the form
 * that a name of SYMBOL-MACROLET or of DEFINE-SYMBOL-MACRO stands for. env
 * is an environment, or NIL for a form that stands outside every MACROLET
 * and SYMBOL-MACROLET and inside no binding of a variable. The
 * nine special forms that the standard calls macros expand too
 * (lisp_expand, below the table of them). */
lisp lisp_macroexpand_1(lisp form, lisp env, int *expanded)
{
    const struct lisp_structure *e = lisp_is_environment(env) ? lisp_as_structure(env) : NULL;
    lisp f, local;

    *expanded = 0;
    if (lisp_is_symbol(form)) {
        local = e ? in_sight(e->slots[1], form) : 0;
        if (!local && (f = symbol_macro_of(form))) { /* nothing around the form binds the name */
            *expanded = 1;
            return symbol_through_hook(form, lisp_as_cons(f)->car, env);
        }
        if (!local || car(local) != S.symbol_macro || !lisp_is_cons(local))
            return form;
        *expanded = 1;
        return symbol_through_hook(form, lisp_as_cons(local)->cdr, env);
    }
    if (!lisp_is_symbol(car(form)) || !lisp_is_cons(form))
        return form;
    local = e ? in_sight(e->slots[0], lisp_as_cons(form)->car) : 0;
    if (local) {
        lisp *base = g_sp, value;

        if (car(local) != S.macro || !lisp_is_cons(local))
            return form; /* a function of FLET or LABELS */
        f = lisp_as_cons(local)->cdr;
        *expanded = 1;
        if (hooked())
            return through_hook(f, form, env);
        if (lisp_is(f, LISP_FUNCTION) && lisp_function_kind(f) == LISP_MACRO)
            return expand(f, form, env);
        *g_sp++ = f;
        *g_sp++ = form;
        *g_sp++ = env;
        value = lisp_apply(f, 2, base + 1);
        g_sp = base;
        return value;
    }
    f = lisp_as_symbol(lisp_as_cons(form)->car)->function;
    if (!lisp_expands(f))
        return form;
    *expanded = 1;
    return hooked() ? through_hook(f, form, env) : lisp_expand(f, form, env);
}

/* The macro that a name stands for where env says, for MACRO-FUNCTION: a
 * macro, a special form that expands, the function of a macro of
 * MACROLET's that the compiler made, or NIL. */
lisp lisp_macro_in(lisp name, lisp env)
{
    lisp local = lisp_is_environment(env) ? in_sight(lisp_as_structure(env)->slots[0], name) : 0, f;

    if (local)
        return car(local) == S.macro && lisp_is_cons(local)
                   ? lisp_as_cons(local)->cdr
                   : LISP_NIL;
    f = lisp_as_symbol(name)->function;
    return lisp_expands(f) ? f : LISP_NIL;
}

/* Whether a function of FLET or LABELS, or a macro of MACROLET, has the
 * name where env says. What SETF knows of a name is about the function
 * that the name has everywhere, and a local one hides that. */
int lisp_local_in(lisp name, lisp env)
{
    return lisp_is_environment(env) && in_sight(lisp_as_structure(env)->slots[0], name) != 0;
}

/* The forms of a body, one after the other: the values of the last. */
static lisp progn(lisp body, lisp env)
{
    lisp value = LISP_NIL;

    lisp_values.count = 1;
    for (; lisp_is_cons(body); body = lisp_as_cons(body)->cdr) {
        value = eval_car(body, env);
        if (g_unwind.to)
            return LISP_NIL;
    }
    return value;
}

/* The special forms. Each gets the form without its operator, and the
 * environment; eval_car has counted the subforms. */
static lisp sf_quote(lisp args, lisp env)
{
    (void)env;
    return car(args);
}

static lisp sf_function(lisp args, lisp env)
{
    lisp name = car(args), *local, f;

    if (car(name) == S.lambda && lisp_is_cons(name))
        return make_function(LISP_CLOSURE, LISP_NIL, cdr(name), env);
    if (!lisp_is_symbol(name) && !(name = lisp_setf_symbol(name, 1))) /* (SETF reader) is its symbol from here on */
        return lisp_fail("~S is not the name of a function", car(args));
    local = lookup(env, FUNCTIONS, name);
    f = local ? *local : lisp_as_symbol(name)->function;
    if (f == LISP_UNBOUND)
        return undefined_function(name);
    if (lisp_function_kind(f) == LISP_SPECIAL_OPERATOR || lisp_function_kind(f) == LISP_MACRO)
        return lisp_fail("~S is a macro or a special operator, not a function", name);
    return f;
}

static lisp sf_lambda(lisp args, lisp env)
{
    return make_function(LISP_CLOSURE, LISP_NIL, args, env);
}

static lisp sf_if(lisp args, lisp env)
{
    lisp test = eval_car(args, env);

    if (g_unwind.to)
        return LISP_NIL;
    args = cdr(args);
    if (test == LISP_NIL)
        args = cdr(args);
    if (!lisp_is_cons(args)) {
        lisp_values.count = 1;
        return LISP_NIL;
    }
    return eval_car(args, env);
}

/* LET and LET*. In LET the values are all computed before any variable is
 * bound; in LET* each variable is there for the value of the next, in a
 * frame of its own. */
static lisp let(lisp args, lisp env, int in_turn)
{
    lisp *base = g_sp, value = LISP_NIL, body, declared = special_declarations(cdr(args));
    unsigned bound = g_bound;

    *g_sp++ = env;
    for (lisp b = car(args); lisp_is_cons(b); b = lisp_as_cons(b)->cdr) {
        lisp binding = lisp_as_cons(b)->car, variable = lisp_is_cons(binding) ? lisp_as_cons(binding)->car : binding;

        if (!lisp_is_symbol(variable) || constant(variable)) {
            lisp_fail("~S cannot be the name of a variable", variable);
            goto out;
        }
        value = lisp_is_cons(cdr(binding)) ? eval_car(lisp_as_cons(binding)->cdr, *base) : LISP_NIL;
        if (g_unwind.to)
            goto out;
        if (in_turn) {
            bind_variable(variable, value, declared);
            flush(base, base + 1);
        } else if (!lisp_push(variable) || !lisp_push(value))
            goto out;
    }
    if (!in_turn) {
        /* Now the special ones are bound, and leave their places in the frame empty. One that
         * the body's declarations made special keeps its name there, with no value. */
        for (lisp *p = base + 1; p < g_sp; p += 2)
            if (special(p[0])) {
                bind_special(p[0], p[1]);
                p[0] = p[1] = 0;
            } else if (declared && declared_special(declared, p[0])) {
                bind_special(p[0], p[1]);
                p[1] = LISP_UNBOUND;
            }
        flush(base, base + 1);
    }
    body = declarations(cdr(args), base);
    if (!g_unwind.to)
        value = progn(body, *base);
out:
    unbind(bound);
    g_sp = base;
    return value;
}

static lisp sf_let(lisp args, lisp env)
{
    return let(args, env, 0);
}

static lisp sf_let_star(lisp args, lisp env)
{
    return let(args, env, 1);
}

static lisp sf_setq(lisp args, lisp env)
{
    lisp value = LISP_NIL;

    for (; lisp_is_cons(args); args = cdr(lisp_as_cons(args)->cdr)) {
        lisp symbol = lisp_as_cons(args)->car, *local, kept;

        if (!lisp_is_cons(lisp_as_cons(args)->cdr))
            return lisp_fail("SETQ has no value for ~S", symbol);
        if (!lisp_is_symbol(symbol) || constant(symbol))
            return lisp_fail("~S cannot be set: it is not a variable", symbol);
        local = special(symbol) ? NULL : lookup_variable(env, symbol);
        kept = local ? 0 : symbol_macro_of(symbol);
        if (is_form(local) || kept) {
            /* The name stands for a form, and setting it is (SETF form value). */
            lisp *base = g_sp;
            lisp place = kept ? lisp_as_cons(kept)->car : lisp_as_cons(form_cell(local))->car;
            lisp form = lisp_as_cons(lisp_as_cons(args)->cdr)->car;

            place = symbol_through_hook(symbol, place, env);
            if (g_unwind.to)
                return LISP_NIL;
            *g_sp++ = place;
            if (!lisp_push(lisp_cons(lisp_cons(S.setf, lisp_cons(place, lisp_cons(form, LISP_NIL))), LISP_NIL))) {
                g_sp = base;
                return LISP_NIL;
            }
            value = eval_car(base[1], env);
            g_sp = base;
            if (g_unwind.to)
                return LISP_NIL;
            continue;
        }
        value = eval_car(lisp_as_cons(args)->cdr, env);
        if (g_unwind.to)
            return LISP_NIL;
        if (local)
            *local = value;
        else
            lisp_as_symbol(symbol)->value = value;
    }
    return value;
}

static lisp sf_block(lisp args, lisp env)
{
    if (!lisp_is_symbol(car(args)))
        return lisp_fail("~S cannot be the name of a block", car(args));
    return block(car(args), cdr(args), env);
}

static lisp sf_return_from(lisp args, lisp env)
{
    lisp name = car(args), frame = env, value = LISP_NIL;

    for (; frame != LISP_NIL; frame = lisp_as_vector(frame)->items[0])
        if (lisp_as_vector(frame)->items[1] == lisp_fixnum(BLOCK) && lisp_as_vector(frame)->items[2] == name)
            break;
    if (frame == LISP_NIL)
        return control_error("RETURN-FROM ~S, and no block of that name is in sight", name);
    lisp_values.count = 1;
    if (lisp_is_cons(cdr(args)))
        value = eval_car(cdr(args), env);
    if (g_unwind.to)
        return LISP_NIL;
    if (lisp_as_vector(frame)->items[3] == LISP_NIL)
        return control_error("RETURN-FROM ~S, a block that has been left already", name);
    settle(value);
    g_unwind.to = frame;
    return LISP_NIL;
}

/* A body in which a symbol or an integer is a tag, a place to GO to, and
 * everything else is a form. */
static lisp sf_tagbody(lisp args, lisp env)
{
    lisp frame = make_frame(env, TAGS, 1);
    struct lisp_vector *v = lisp_as_vector(frame);

    v->items[2] = args;
    v->items[3] = lisp_roots.t;
    *g_sp++ = frame;
    for (lisp at = args; lisp_is_cons(at); at = lisp_as_cons(at)->cdr) {
        if (!lisp_is_cons(lisp_as_cons(at)->car))
            continue;
        eval_car(at, frame);
        if (g_unwind.to == frame) {
            /* A GO to one of these tags: on from there. */
            at = g_unwind.tag;
            g_unwind.to = 0;
            g_unwind.tag = LISP_NIL;
        } else if (g_unwind.to)
            break;
    }
    v->items[3] = LISP_NIL;
    g_sp--;
    return LISP_NIL;
}

static lisp sf_go(lisp args, lisp env)
{
    lisp tag = car(args);

    if (!safe_point())
        return LISP_NIL;
    for (; env != LISP_NIL; env = lisp_as_vector(env)->items[0]) {
        const struct lisp_vector *v = lisp_as_vector(env);

        if (v->items[1] != lisp_fixnum(TAGS))
            continue;
        for (lisp at = v->items[2]; lisp_is_cons(at); at = lisp_as_cons(at)->cdr)
            if (lisp_eql(lisp_as_cons(at)->car, tag) && !lisp_is_cons(tag)) { /* EQL: a tag can be a long integer */
                if (v->items[3] == LISP_NIL)
                    return control_error("GO to ~S, in a TAGBODY that has been left already", tag);
                g_unwind.to = env;
                g_unwind.tag = at;
                return LISP_NIL;
            }
    }
    return control_error("GO to ~S, and no TAGBODY in sight has that tag", tag);
}

static lisp sf_catch(lisp args, lisp env)
{
    struct catch here = { g_catches, g_sp };
    lisp value = eval_car(args, env);

    if (g_unwind.to)
        return LISP_NIL;
    *g_sp++ = value;
    g_catches = &here;
    value = progn(cdr(args), env);
    g_catches = here.outer;
    if (g_unwind.to == THROWING && g_unwind.tag == *here.tag) {
        g_unwind.to = 0;
        g_unwind.tag = LISP_NIL;
        value = lisp_values.count ? lisp_values.value[0] : LISP_NIL;
    }
    g_sp--;
    return value;
}

static lisp sf_throw(lisp args, lisp env)
{
    lisp tag = eval_car(args, env), value;
    const struct catch *c = g_catches;

    if (g_unwind.to)
        return LISP_NIL;
    *g_sp++ = tag;
    value = eval_car(cdr(args), env);
    g_sp--;
    if (g_unwind.to)
        return LISP_NIL;
    while (c && *c->tag != tag)
        c = c->outer;
    if (!c)
        return control_error("THROW to ~S, and no CATCH is waiting for it", tag);
    settle(value);
    g_unwind.to = THROWING;
    g_unwind.tag = tag;
    return LISP_NIL;
}

/* FLET, LABELS and MACROLET: a frame of functions. Those of LABELS are
 * made inside the frame, and can call one another. A function (SETF
 * reader) is in the frame under the symbol that such a function lives in,
 * which is what SETF calls and what FUNCTION looks for. */
/* A place that SETF writes in a way of its own never calls a function (SETF name), and a definition of one is
 * refused (issue #277), here as in the compiler and in the object system. %OWN-PLACE-P says which names have
 * such a place (lisp/boot.lisp), when it is there. True when the name is refused: the error is signalled. */
static int place_of_its_own(lisp name)
{
    lisp reader, answer, *base = g_sp;

    if (!lisp_is_cons(name) || !lisp_is(lisp_as_symbol(S.own_place)->function, LISP_FUNCTION))
        return 0;
    reader = car(cdr(name));
    if (!lisp_push(lisp_as_symbol(S.own_place)->function) || !lisp_push(reader)) {
        g_sp = base;
        return 1;
    }
    answer = lisp_apply(base[0], 1, base + 1);
    g_sp = base;
    if (g_unwind.to)
        return 1;
    if (answer == LISP_NIL)
        return 0;
    program_error("~S cannot be defined: SETF writes the place (~S ...) in a way of its own, and never calls such a"
                  " function", name, reader);
    return 1;
}

static lisp local_functions(lisp args, lisp env, enum lisp_function_kind kind, int inside)
{
    lisp frame, value = LISP_NIL, body;
    uint64_t n = 0, i = 2;

    for (lisp d = car(args); lisp_is_cons(d); d = lisp_as_cons(d)->cdr)
        n++;
    frame = make_frame(env, FUNCTIONS, n);
    *g_sp++ = frame;
    for (lisp d = car(args); lisp_is_cons(d); d = lisp_as_cons(d)->cdr, i += 2) {
        lisp definition = lisp_as_cons(d)->car, name = car(definition);
        lisp symbol = lisp_is_symbol(name) ? name : kind == LISP_MACRO ? 0 : lisp_setf_symbol(name, 1);

        if (!symbol) { /* NIL is a name here, as every symbol is: (flet ((nil () 'a)) (nil)) */
            lisp_fail("~S cannot be the name of a function", name);
            goto out;
        }
        if (kind != LISP_MACRO && place_of_its_own(name))
            goto out;
        lisp_as_vector(frame)->items[i] = symbol;
        lisp_as_vector(frame)->items[i + 1] = make_function(kind, name, cdr(definition), inside ? frame : env);
    }
    body = declarations(cdr(args), g_sp - 1);
    if (!g_unwind.to)
        value = progn(body, g_sp[-1]);
out:
    g_sp--;
    return value;
}

static lisp sf_flet(lisp args, lisp env)
{
    return local_functions(args, env, LISP_CLOSURE, 0);
}

static lisp sf_labels(lisp args, lisp env)
{
    return local_functions(args, env, LISP_CLOSURE, 1);
}

static lisp sf_macrolet(lisp args, lisp env)
{
    return local_functions(args, env, LISP_MACRO, 0);
}

/* (symbol-macrolet ((name form)...) body...): in the body each name stands
 * for its form, where it is evaluated and where it is set, until something
 * binds the name as a variable. The form is kept in a cons of its own, so
 * that the evaluator has a place for what a macro makes of it. */
static lisp sf_symbol_macrolet(lisp args, lisp env)
{
    lisp frame, value = LISP_NIL, body;
    uint64_t n = 0, i = 2;

    for (lisp d = car(args); lisp_is_cons(d); d = lisp_as_cons(d)->cdr)
        n++;
    frame = make_frame(env, SYMBOL_MACROS, n);
    *g_sp++ = frame;
    for (lisp d = car(args); lisp_is_cons(d); d = lisp_as_cons(d)->cdr, i += 2) {
        lisp definition = lisp_as_cons(d)->car, name = car(definition);

        if (!lisp_is_symbol(name) || constant(name) || special(name)) {
            program_error("~S cannot be the name of a symbol macro", name);
            goto out;
        }
        if (declared_special(cdr(args), name)) {
            program_error("~S cannot be the name of a symbol macro and a special variable of the same body", name);
            goto out;
        }
        lisp_as_vector(frame)->items[i] = name;
        lisp_as_vector(frame)->items[i + 1] = lisp_cons(car(cdr(definition)), LISP_NIL);
    }
    body = declarations(cdr(args), g_sp - 1);
    if (!g_unwind.to)
        value = progn(body, g_sp[-1]);
out:
    g_sp--;
    return value;
}

/* (multiple-value-call function form...): the function gets every value
 * of every form. */
static lisp sf_multiple_value_call(lisp args, lisp env)
{
    lisp *base = g_sp, value = eval_car(args, env);

    if (g_unwind.to)
        return LISP_NIL;
    *g_sp++ = value;
    for (args = cdr(args); lisp_is_cons(args); args = lisp_as_cons(args)->cdr) {
        value = eval_car(args, env);
        if (g_unwind.to)
            goto out;
        settle(value);
        for (unsigned i = 0, n = lisp_values.count; i < n; i++)
            if (!lisp_push(lisp_values.value[i]))
                goto out;
    }
    value = lisp_apply(*base, (unsigned)(g_sp - base - 1), base + 1);
out:
    g_sp = base;
    return value;
}

/* The values of the first form, kept while the others are evaluated. */
static lisp sf_multiple_value_prog1(lisp args, lisp env)
{
    lisp *base = g_sp, value = eval_car(args, env);
    unsigned n = lisp_values.count;

    if (g_unwind.to)
        return LISP_NIL;
    settle(value);
    memcpy(base, lisp_values.value, n * sizeof(lisp));
    g_sp += n;
    progn(cdr(args), env);
    if (!g_unwind.to) {
        lisp_values.count = n;
        memcpy(lisp_values.value, base, n * sizeof(lisp));
        value = n ? base[0] : LISP_NIL;
    }
    g_sp = base;
    return value;
}

/* (multiple-value-bind (variable...) form body...) */
static lisp sf_multiple_value_bind(lisp args, lisp env)
{
    lisp *base = g_sp, value, body, declared = special_declarations(cdr(cdr(args)));
    unsigned bound = g_bound, i = 0;

    *g_sp++ = env;
    value = eval_car(cdr(args), env);
    if (g_unwind.to)
        goto out;
    settle(value);
    for (lisp v = car(args); lisp_is_cons(v) && !g_unwind.to; v = lisp_as_cons(v)->cdr, i++)
        bind_variable(lisp_as_cons(v)->car, i < lisp_values.count ? lisp_values.value[i] : LISP_NIL, declared);
    flush(base, base + 1);
    body = declarations(cdr(cdr(args)), base);
    if (!g_unwind.to)
        value = progn(body, *base);
out:
    unbind(bound);
    g_sp = base;
    return value;
}

/* (destructuring-bind lambda-list form body...): the list that the form
 * gives is taken apart the way the arguments of a macro are, lists within
 * it included, and the body sees the variables of the lambda list. */
static lisp sf_destructuring_bind(lisp args, lisp env)
{
    lisp *base = g_sp, value, body;
    unsigned bound = g_bound, argc = 0;

    *g_sp++ = env; /* base[0]: the environment of the body, once the variables have a frame on top of it */
    value = eval_car(cdr(args), env);
    if (g_unwind.to || !lisp_push(value)) /* base[1]: the list itself, which a variable after &REST or a dot takes the rest of */
        goto out;
    for (lisp v = value; lisp_is_cons(v); v = lisp_as_cons(v)->cdr, argc++)
        if (!lisp_push(lisp_as_cons(v)->car))
            goto out;
    bind(S.destructuring_bind, car(args), argc, base + 2, base, APART, base[1], special_declarations(cdr(cdr(args))));
    value = LISP_NIL;
    if (!g_unwind.to) {
        body = declarations(cdr(cdr(args)), base);
        if (!g_unwind.to)
            value = progn(body, *base);
    }
out:
    unbind(bound);
    g_sp = base;
    return value;
}

/* There is no compiler, so the one time that counts is :EXECUTE, or EVAL
 * as it was once called. */
static lisp sf_eval_when(lisp args, lisp env)
{
    for (lisp when = car(args); lisp_is_cons(when); when = lisp_as_cons(when)->cdr)
        if (lisp_as_cons(when)->car == S.execute || lisp_as_cons(when)->car == S.eval)
            return progn(cdr(args), env);
    lisp_values.count = 1;
    return LISP_NIL;
}

static lisp sf_locally(lisp args, lisp env)
{
    lisp body, value = LISP_NIL;

    *g_sp++ = env; /* where the names that the declarations make special get a frame */
    body = declarations(args, g_sp - 1);
    if (!g_unwind.to)
        value = progn(body, g_sp[-1]);
    g_sp--;
    return value;
}

static lisp sf_the(lisp args, lisp env)
{
    return eval_car(cdr(args), env);
}

static lisp sf_declare(lisp args, lisp env)
{
    (void)args;
    (void)env;
    return lisp_fail("a DECLARE where a form has to be: it belongs at the start of a body");
}

/* DEFUN and DEFMACRO. A function can be (SETF reader), the one that SETF writes a place with: it is the
 * function of the symbol that the reader keeps for it, and has the name as it was written. */
static lisp define(lisp args, lisp env, enum lisp_function_kind kind)
{
    lisp name = car(args), old;
    lisp symbol = lisp_is_symbol(name) ? name : kind == LISP_MACRO ? 0 : car(cdr(name)) == LISP_NIL ? 0 : lisp_setf_symbol(name, 1);

    if (!symbol || symbol == LISP_NIL)
        return lisp_fail("~S cannot be the name of a function", name);
    if (kind != LISP_MACRO && place_of_its_own(name))
        return LISP_NIL;
    old = lisp_as_symbol(symbol)->function;
    if (old != LISP_UNBOUND && lisp_function_kind(old) == LISP_SPECIAL_OPERATOR)
        return lisp_fail("~S is a special operator, and stays one", name);
    lisp_set_function(symbol, make_function(kind, name, cdr(args), env));
    /* A name that is traced keeps its trace (issue #577): %RETRACED puts a watcher around the new
     * function (lisp/boot.lisp), as the form that the compiler makes of a DEFUN has it do. */
    if (kind == LISP_CLOSURE) {
        lisp traced = lisp_as_symbol(S.traced)->value;

        if (traced != LISP_NIL && traced != LISP_UNBOUND && lisp_is(lisp_as_symbol(S.retraced)->function, LISP_FUNCTION)) {
            lisp *base = g_sp;

            if (lisp_push(lisp_as_symbol(S.retraced)->function) && lisp_push(name))
                lisp_apply(base[0], 1, base + 1);
            g_sp = base;
            if (g_unwind.to)
                return LISP_NIL;
        }
    }
    return name;
}

static lisp sf_defun(lisp args, lisp env)
{
    return define(args, env, LISP_CLOSURE);
}

static lisp sf_defmacro(lisp args, lisp env)
{
    lisp name = define(args, env, LISP_MACRO);

    defined_text(name, lisp_roots.function, body_text(cdr(cdr(args))));
    return name;
}

/* DEFVAR and DEFPARAMETER: the variable is special from here on, and
 * DEFVAR leaves a value it already has alone. */
static lisp define_variable(lisp args, lisp env, int always)
{
    lisp name = car(args), value;

    if (!lisp_is_symbol(name) || constant(name))
        return lisp_fail("~S cannot be made a variable", name);
    if (symbol_macro(name))
        return is_symbol_macro(name);
    lisp_symbol_flag(name, LISP_SPECIAL);
    if (lisp_is_cons(cdr(args)) && (always || lisp_as_symbol(name)->value == LISP_UNBOUND)) {
        value = eval_car(cdr(args), env);
        if (g_unwind.to)
            return LISP_NIL;
        lisp_as_symbol(name)->value = value;
    }
    if (lisp_is(car(cdr(cdr(args))), LISP_STRING))
        defined_text(name, S.variable, car(cdr(cdr(args))));
    return name;
}

static lisp sf_defvar(lisp args, lisp env)
{
    return define_variable(args, env, 0);
}

static lisp sf_defparameter(lisp args, lisp env)
{
    return define_variable(args, env, 1);
}

static lisp sf_defconstant(lisp args, lisp env)
{
    lisp name = car(args), value;

    if (!lisp_is_symbol(name))
        return lisp_fail("~S cannot be made a constant", name);
    if (symbol_macro(name))
        return is_symbol_macro(name);
    value = eval_car(cdr(args), env);
    if (g_unwind.to)
        return LISP_NIL;
    if (constant(name)) {
        if (!lisp_eql(lisp_as_symbol(name)->value, value)) /* a constant that is a double float is another object when its form is evaluated again */
            return lisp_fail("~S is a constant already, and its value is ~S", name, lisp_as_symbol(name)->value);
        return name;
    }
    lisp_as_symbol(name)->value = value;
    lisp_symbol_flag(name, LISP_SPECIAL | LISP_CONSTANT);
    if (lisp_is(car(cdr(cdr(args))), LISP_STRING))
        defined_text(name, S.variable, car(cdr(cdr(args))));
    return name;
}

/* Backquote. The reader makes (QUASIQUOTE x) of `x, (UNQUOTE x) of ,x and
 * (UNQUOTE-SPLICING x) of ,@x, and this builds what the backquoted form
 * stands for: a copy of it in which every ,x is the value of x and the
 * items of the value of every ,@x take its place. Inside another
 * backquote a comma belongs to that one, and stays. What is built so far
 * waits on the stack, its first cons and its last. */
static lisp quasi(lisp x, unsigned depth, lisp env)
{
    lisp *base = g_sp, value = LISP_NIL, first = x;

    if (!lisp_is_cons(x))
        return x;
    if (lisp_out_of_stack())
        return LISP_NIL;
    if (lisp_as_cons(x)->car == lisp_roots.unquote || lisp_as_cons(x)->car == lisp_roots.splice) {
        if (depth == 1) {
            if (lisp_as_cons(x)->car == lisp_roots.splice)
                return lisp_fail(",@ with no list around it to put the items in");
            return eval_car(cdr(x), env);
        }
        depth--;
    } else if (lisp_as_cons(x)->car == lisp_roots.quasiquote)
        depth++;
    *g_sp++ = LISP_NIL; /* base[0]: the first cons */
    *g_sp++ = LISP_NIL; /* base[1]: the last */
    for (; lisp_is_cons(x); x = lisp_as_cons(x)->cdr) {
        lisp item = lisp_as_cons(x)->car, list = LISP_NIL;
        int splice = depth == 1 && lisp_is_cons(item) && lisp_as_cons(item)->car == lisp_roots.splice;

        if (item == lisp_roots.unquote && x != first && depth == 1) {
            /* (a . ,b) is read as (a unquote b): the rest of the list is the value of b. */
            x = eval_car(cdr(x), env);
            break;
        }
        if (splice)
            list = eval_car(cdr(item), env);
        else
            item = quasi(item, depth, env);
        if (g_unwind.to)
            goto out;
        do {
            lisp c;

            if (splice) {
                if (!lisp_is_cons(list))
                    break;
                item = lisp_as_cons(list)->car;
                list = lisp_as_cons(list)->cdr;
            }
            c = lisp_cons(item, LISP_NIL);
            if (base[0] == LISP_NIL)
                base[0] = c;
            else
                lisp_as_cons(base[1])->cdr = c;
            base[1] = c;
        } while (splice);
    }
    if (g_unwind.to)
        goto out;
    if (base[0] == LISP_NIL)
        base[0] = x;
    else
        lisp_as_cons(base[1])->cdr = x;
    value = base[0];
out:
    g_sp = base;
    return value;
}

static lisp sf_quasiquote(lisp args, lisp env)
{
    return quasi(car(args), 1, env);
}

/* (unwind-protect form cleanup...): the cleanup forms are evaluated
 * whichever way control leaves the form, and then it goes on the way it
 * was going. The values of the form, or the exit that is under way and
 * the values it carries, wait on the stack meanwhile. A cleanup form that
 * leaves by itself goes where it wants, and the first exit is forgotten. */
static lisp sf_unwind_protect(lisp args, lisp env)
{
    lisp *base = g_sp, value = eval_car(args, env);
    struct unwind exit = g_unwind;
    unsigned n;

    if (!exit.to)
        settle(value);
    n = lisp_values.count;
    memcpy(base, lisp_values.value, n * sizeof(lisp));
    g_sp += n;
    *g_sp++ = exit.to;
    *g_sp++ = exit.tag;
    g_unwind.to = 0;
    g_cleaning++;
    progn(cdr(args), env);
    g_cleaning--;
    if (!g_unwind.to) {
        g_unwind = exit;
        lisp_values.count = n;
        memcpy(lisp_values.value, base, n * sizeof(lisp));
        value = n ? base[0] : LISP_NIL;
    }
    g_sp = base;
    return value;
}

/* (handler-case form (type ([variable]) form...)...): the values of the
 * form, unless a condition is signalled meanwhile that one of the clauses
 * has the type for (covers). Then control leaves the form for the
 * first such clause, and the values are those of its forms, with the
 * variable, if it names one, bound to the condition. A clause (:no-error lambda-list
 * form...) is for when the form comes to its end: its forms, with the
 * values of the form for arguments. */
static lisp sf_handler_case(lisp args, lisp env)
{
    struct handler here = { g_handlers, cdr(args) };
    lisp *base = g_sp, value, clause, no_error = LISP_NIL, body;
    unsigned bound = g_bound;

    for (lisp c = here.clauses; lisp_is_cons(c); c = lisp_as_cons(c)->cdr) {
        lisp type = car(lisp_as_cons(c)->car);

        if (type == S.no_error) {
            no_error = lisp_as_cons(c)->car;
        } else {
            /* After its type a clause has a list of one variable or of none, and then forms (issue
             * #465): what else stands there was passed over, and a second variable was never bound. */
            lisp rest = cdr(lisp_as_cons(c)->car), list = car(rest);

            if (!clause_type(type))
                return LISP_NIL;
            if (!lisp_is_cons(rest) ||
                !(list == LISP_NIL ||
                  (lisp_is_cons(list) && cdr(list) == LISP_NIL && lisp_is_symbol(car(list)) && car(list) != LISP_NIL)))
                return program_error("HANDLER-CASE has the clause ~S: after its type a clause has a list of one variable"
                                     " or of none, and then forms",
                                     lisp_as_cons(c)->car);
        }
    }
    g_handlers = &here;
    value = eval_car(args, env);
    g_handlers = here.outer;
    if (g_unwind.to == HANDLING && g_unwind.handler == &here) {
        lisp condition = g_unwind.tag;

        /* The exit is over, and nothing of it is kept: the collector looks at these, and a clause
         * that stayed here would hold on to the function it is part of, and to all that its
         * symbols lead to, for as long as no other condition is taken. The clause itself hangs
         * from the form that is being evaluated. */
        clause = g_unwind.clause;
        g_unwind.to = 0;
        g_unwind.tag = g_unwind.clause = LISP_NIL;
        g_unwind.handler = NULL;
        *g_sp++ = env;
        *g_sp++ = condition; /* for as long as the collector may run */
        lisp_exit_over(condition);
        g_sp--;
        if (lisp_is_cons(car(cdr(clause)))) {
            bind_variable(car(car(cdr(clause))), condition, special_declarations(cdr(cdr(clause))));
            flush(base, base + 1);
        }
        body = declarations(cdr(cdr(clause)), base);
        value = g_unwind.to ? LISP_NIL : progn(body, *base);
        unbind(bound);
    } else if (!g_unwind.to && no_error != LISP_NIL) {
        settle(value);
        *g_sp++ = make_function(LISP_CLOSURE, LISP_NIL, cdr(no_error), env);
        for (unsigned i = 0, n = lisp_values.count; i < n; i++)
            *g_sp++ = lisp_values.value[i];
        value = lisp_apply(*base, (unsigned)(g_sp - base - 1), base + 1);
    }
    g_sp = base;
    return value;
}

/* What MACRO-FUNCTION has for a special form that the standard calls a
 * macro. Nine are: the standard lets a macro be a special form where it
 * has the definition of a macro as well. LAMBDA's is the one the standard
 * writes down, (FUNCTION form). The eight others have a second name, the
 * name after a %, which is a row of its own at the end of the table and
 * the same special form: the definition makes of (DEFUN ...) the form
 * (%DEFUN ...), and that one is no macro to anybody. */
enum { AS_ITSELF, AS_TWIN, AS_FUNCTION };

static const struct special {
    const char *name;
    lisp (*fn)(lisp args, lisp env);
    uint8_t min, max; /* how many subforms it takes */
    uint8_t values;   /* it passes on the values of a form in it, however many there are */
    uint8_t macro;    /* what its form expands to, when the standard calls it a macro */
} specials[] = {
    { "QUOTE", sf_quote, 1, 1, 0, AS_ITSELF },
    { "FUNCTION", sf_function, 1, 1, 0, AS_ITSELF },
    { "LAMBDA", sf_lambda, 1, LISP_MANY, 0, AS_FUNCTION },
    { "IF", sf_if, 2, 3, 1, AS_ITSELF },
    { "PROGN", progn, 0, LISP_MANY, 1, AS_ITSELF },
    { "LET", sf_let, 1, LISP_MANY, 1, AS_ITSELF },
    { "LET*", sf_let_star, 1, LISP_MANY, 1, AS_ITSELF },
    { "SETQ", sf_setq, 0, LISP_MANY, 0, AS_ITSELF },
    { "BLOCK", sf_block, 1, LISP_MANY, 1, AS_ITSELF },
    { "RETURN-FROM", sf_return_from, 1, 2, 1, AS_ITSELF },
    { "TAGBODY", sf_tagbody, 0, LISP_MANY, 0, AS_ITSELF },
    { "GO", sf_go, 1, 1, 0, AS_ITSELF },
    { "CATCH", sf_catch, 1, LISP_MANY, 1, AS_ITSELF },
    { "THROW", sf_throw, 2, 2, 1, AS_ITSELF },
    { "FLET", sf_flet, 1, LISP_MANY, 1, AS_ITSELF },
    { "LABELS", sf_labels, 1, LISP_MANY, 1, AS_ITSELF },
    { "MACROLET", sf_macrolet, 1, LISP_MANY, 1, AS_ITSELF },
    { "SYMBOL-MACROLET", sf_symbol_macrolet, 1, LISP_MANY, 1, AS_ITSELF },
    { "MULTIPLE-VALUE-CALL", sf_multiple_value_call, 1, LISP_MANY, 1, AS_ITSELF },
    { "MULTIPLE-VALUE-PROG1", sf_multiple_value_prog1, 1, LISP_MANY, 1, AS_ITSELF },
    { "MULTIPLE-VALUE-BIND", sf_multiple_value_bind, 2, LISP_MANY, 1, AS_TWIN },
    { "DESTRUCTURING-BIND", sf_destructuring_bind, 2, LISP_MANY, 1, AS_TWIN },
    { "EVAL-WHEN", sf_eval_when, 1, LISP_MANY, 1, AS_ITSELF },
    { "LOCALLY", sf_locally, 0, LISP_MANY, 1, AS_ITSELF },
    { "THE", sf_the, 2, 2, 1, AS_ITSELF },
    { "DECLARE", sf_declare, 0, LISP_MANY, 0, AS_ITSELF },
    { "DEFUN", sf_defun, 2, LISP_MANY, 0, AS_TWIN },
    { "DEFMACRO", sf_defmacro, 2, LISP_MANY, 0, AS_TWIN },
    { "DEFVAR", sf_defvar, 1, 3, 0, AS_TWIN },
    { "DEFPARAMETER", sf_defparameter, 2, 3, 0, AS_TWIN },
    { "DEFCONSTANT", sf_defconstant, 2, 3, 0, AS_TWIN },
    { "QUASIQUOTE", sf_quasiquote, 1, 1, 0, AS_ITSELF },
    { "UNWIND-PROTECT", sf_unwind_protect, 1, LISP_MANY, 1, AS_ITSELF },
    { "HANDLER-CASE", sf_handler_case, 1, LISP_MANY, 1, AS_TWIN },
    { "%MULTIPLE-VALUE-BIND", sf_multiple_value_bind, 2, LISP_MANY, 1, AS_ITSELF },
    { "%DESTRUCTURING-BIND", sf_destructuring_bind, 2, LISP_MANY, 1, AS_ITSELF },
    { "%DEFUN", sf_defun, 2, LISP_MANY, 0, AS_ITSELF },
    { "%DEFMACRO", sf_defmacro, 2, LISP_MANY, 0, AS_ITSELF },
    { "%DEFVAR", sf_defvar, 1, 3, 0, AS_ITSELF },
    { "%DEFPARAMETER", sf_defparameter, 2, 3, 0, AS_ITSELF },
    { "%DEFCONSTANT", sf_defconstant, 2, 3, 0, AS_ITSELF },
    { "%HANDLER-CASE", sf_handler_case, 1, LISP_MANY, 1, AS_ITSELF },
};

/* The second name of a special form that has one: its own after a %,
 * internal in COMMON-LISP, where lisp_eval_init put it. */
static lisp twin_of(const struct special *s)
{
    char name[32] = "%";
    unsigned n = 0;

    while (s->name[n] && n < sizeof name - 2) {
        name[n + 1] = s->name[n];
        n++;
    }
    name[n + 1] = 0;
    return lisp_symbol_in(lisp_roots.common_lisp, name, 0);
}

/* Whether a function is one that makes another form of a form: a macro,
 * or one of the nine special forms above. */
int lisp_expands(lisp f)
{
    if (!lisp_is(f, LISP_FUNCTION))
        return 0;
    if (lisp_function_kind(f) == LISP_MACRO)
        return 1;
    return lisp_function_kind(f) == LISP_SPECIAL_OPERATOR &&
           specials[lisp_fixnum_value(lisp_as_function(f)->code)].macro != AS_ITSELF;
}

/* What such a function makes of a form, which is what MACROEXPAND-1 gives
 * and what the function of MACRO-FUNCTION does (lisp/boot.lisp). */
lisp lisp_expand(lisp f, lisp form, lisp env)
{
    const struct special *s;

    if (lisp_function_kind(f) == LISP_MACRO)
        return expand(f, form, env);
    s = &specials[lisp_fixnum_value(lisp_as_function(f)->code)];
    if (s->macro == AS_FUNCTION)
        return lisp_cons(lisp_symbol_in(lisp_roots.common_lisp, "FUNCTION", 1), lisp_cons(form, LISP_NIL));
    return lisp_cons(twin_of(s), cdr(form));
}

/* A macro of that name which a function expands, given a form and an
 * environment: what (SETF MACRO-FUNCTION) makes of the function it is
 * given (expand, above). And the function that such a macro was made of,
 * or NIL for a macro that was made another way. */
lisp lisp_make_macro(lisp name, lisp function)
{
    return make_function(LISP_MACRO, name, function, lisp_roots.t);
}

lisp lisp_macro_function(lisp macro)
{
    const struct lisp_function *f = lisp_as_function(macro);

    return lisp_function_kind(macro) == LISP_MACRO && lisp_is(f->code, LISP_FUNCTION) && f->env == lisp_roots.t
               ? f->code
               : LISP_NIL;
}

/* What a form comes to when the evaluator leaves it with an exit under
 * way. A condition that came up in the form and waits for the handlers of
 * HANDLER-BIND (lisp_error) has them called here, before anything outside
 * the form is undone: no form is left with such a condition under way.
 *
 * It is a function of its own, and so is each of the three after it, which
 * eval_car leaves by: that function has a frame on the stack for every form
 * inside a form, and whatever it does itself after a call that failed
 * costs every one of those frames two words. With the test for the
 * condition written into it, a function called itself 3108 deep where it
 * had 3455. */
static COLD lisp left(lisp value)
{
    return g_unwind.to == SIGNALLING ? lisp_handle() : value;
}

static COLD lisp no_value(lisp symbol)
{
    return left(unbound_variable(symbol));
}

static COLD lisp no_function(lisp symbol)
{
    return left(undefined_function(symbol));
}

static COLD lisp no_form(lisp operator, lisp form)
{
    return left(lisp_fail("~S is not the name of a function, so ~S is not a form", operator, form));
}

static COLD lisp wrong_parts(lisp form, lisp operator)
{
    return left(program_error("~S has the wrong number of parts for ~S", form, operator));
}

/* A call: the function, then each argument as it is evaluated, on the
 * value stack, and from there to the function. It is part of eval_car and
 * not a function of its own, because every level of a call that Lisp
 * makes would pay for its frame. */
static inline __attribute__((always_inline)) lisp call(lisp f, lisp args, lisp env)
{
    lisp *base = g_sp, value = LISP_NIL;

    *g_sp++ = f;
    for (; lisp_is_cons(args); args = lisp_as_cons(args)->cdr) {
        value = eval_car(args, env);
        if (g_unwind.to || !lisp_push(value))
            goto out;
    }
    value = lisp_apply(f, (unsigned)(g_sp - base - 1), base + 1);
out:
    g_sp = base;
    return g_unwind.to ? left(value) : value;
}

/* The value of the form in the CAR of a cons. The evaluator is given the
 * cons and not the form so that it can put the expansion of a macro call
 * where the call was. */
static lisp eval_car(lisp cell, lisp env)
{
    lisp form = lisp_as_cons(cell)->car, operator, f, *local;
    const struct special *s;
    unsigned n = 0, most;

    lisp_values.count = 1;
    if (lisp_is_symbol(form)) {
        local = special(form) ? NULL : lookup_variable(env, form);
        if (is_form(local)) /* the form that SYMBOL-MACROLET gave the name */
            return hooked() ? eval_hooked_symbol(form, lisp_as_cons(form_cell(local))->car, env) : eval_car(form_cell(local), env);
        if (!local && (f = symbol_macro_of(form))) /* the form that DEFINE-SYMBOL-MACRO gave it */
            return hooked() ? eval_hooked_symbol(form, lisp_as_cons(f)->car, env) : eval_car(lisp_as_cons(f)->cdr, env);
        f = local ? *local : lisp_as_symbol(form)->value;
        return f == LISP_UNBOUND ? no_value(form) : f;
    }
    if (!lisp_is_cons(form))
        return form;
    if (lisp_out_of_stack())
        return LISP_NIL;
    operator = lisp_as_cons(form)->car;
    if (lisp_is_symbol(operator)) {
        local = lookup(env, FUNCTIONS, operator);
        f = local ? *local : lisp_as_symbol(operator)->function;
        if (f == LISP_UNBOUND)
            return no_function(operator);
    } else if (car(operator) == S.lambda && lisp_is_cons(operator))
        f = make_function(LISP_CLOSURE, LISP_NIL, lisp_as_cons(operator)->cdr, env);
    else
        return no_form(operator, form);
    switch (lisp_function_kind(f)) {
    case LISP_SPECIAL_OPERATOR:
        s = &specials[lisp_fixnum_value(lisp_as_function(f)->code)];
        most = s->max == LISP_MANY ? s->min : s->max + 1u;
        for (lisp a = lisp_as_cons(form)->cdr; lisp_is_cons(a) && n < most; a = lisp_as_cons(a)->cdr)
            n++;
        if (n < s->min || n > s->max)
            return wrong_parts(form, operator);
        f = s->fn(lisp_as_cons(form)->cdr, env);
        /* Not on the way out of it: a RETURN-FROM that passes through, out
         * of a loop for one, has its own values in hand. */
        if (g_unwind.to)
            return left(f);
        if (!s->values)
            lisp_values.count = 1;
        return f;
    case LISP_MACRO:
        /* The call is on the stack while it is expanded: once another thread has put its
         * expansion in the cell, nothing else holds the call, and its address is what the cell
         * is held against below. */
        *g_sp++ = form;
        f = hooked() ? through_hook(f, form, env) : expand(f, form, env);
        g_sp--;
        if (g_unwind.to)
            return left(LISP_NIL);
        if (lisp_as_cons(cell)->car == form)
            lisp_as_cons(cell)->car = f;
        return eval_car(cell, env);
    default:
        return call(f, lisp_as_cons(form)->cdr, env);
    }
}

static lisp wrong_count(const struct lisp_primitive *p, unsigned argc)
{
    if (p->max == LISP_MANY)
        return program_error("the number of arguments ~Z takes is ~A or more, not ~A", p->name, lisp_fixnum(p->min),
                             lisp_fixnum(argc));
    if (p->min == p->max)
        return program_error("the number of arguments ~Z takes is ~A, not ~A", p->name, lisp_fixnum(p->min),
                             lisp_fixnum(argc));
    return program_error("the number of arguments ~Z takes is ~A to ~A, not ~A", p->name, lisp_fixnum(p->min),
                         lisp_fixnum(p->max), lisp_fixnum(argc));
}

/* A function, or the symbol that names one, called with arguments that are
 * on the value stack. This is a safe point: everything that is in use is
 * on that stack, or can be reached from it. */
lisp lisp_apply(lisp f, unsigned argc, lisp *argv)
{
    const struct lisp_primitive *p;
    lisp name = LISP_NIL;
    int named = 0;

    if (!safe_point())
        return LISP_NIL;
    if (lisp_is_symbol(f)) {
        if (lisp_as_symbol(f)->function == LISP_UNBOUND)
            return undefined_function(f);
        name = f;
        named = 1;
        f = lisp_as_symbol(f)->function;
    }
    /* A TYPE-ERROR: a function or the name of one can be called, and nothing else (issue #492). */
    if (!lisp_is(f, LISP_FUNCTION))
        return lisp_type_error(f, lisp_type("(OR FUNCTION SYMBOL)"), "~S is not a function", f);
    switch (lisp_function_kind(f)) {
    case LISP_PRIMITIVE:
        p = &lisp_primitives[lisp_fixnum_value(lisp_as_function(f)->code)];
        if (argc < p->min || (argc > p->max && p->max != LISP_MANY))
            return wrong_count(p, argc);
        lisp_values.count = 1;
        g_primitive = p;
        return p->fn(argc, argv);
    case LISP_CLOSURE:
        return apply_closure(f, argc, argv, LISP_NIL);
    case LISP_COMPILED:
        return lisp_call_compiled(f, argc, argv);
    default:
        /* A macro or a special operator. Its name names no function, which is an UNDEFINED-FUNCTION with the
         * name (CLHS, FUNCALL). The object itself is of the type FUNCTION for TYPEP, so a call of it stays an
         * error of no special type. */
        if (named)
            return lisp_fail_as("UNDEFINED-FUNCTION", "NAME", name,
                                "~S is not a function, and cannot be called like one", f);
        return lisp_fail("~S is not a function, and cannot be called like one", f);
    }
}

/* The value of a form that nothing else holds: it goes on the stack in a
 * cons of its own, which is also where a macro call at its top is
 * replaced. */
lisp lisp_eval(lisp form, lisp env)
{
    lisp *base = g_sp, value;

    *g_sp++ = env;
    *g_sp++ = lisp_cons(form, LISP_NIL);
    value = eval_car(base[1], env);
    g_sp = base;
    return value;
}

/* The function that evaluates a form by compiling it and running what that
 * made, once a compiler has said that it is there: the third of what
 * CLARA:PROVIDE-COMPILER keeps (lisp/boot.lisp). NIL until then. */
lisp lisp_compiler(void)
{
    return car(cdr(cdr(lisp_as_symbol(S.compiler)->value)));
}

/* A form that somebody wants the value of: EVAL, and every form of a text
 * that LOAD reads. With a compiler there it is compiled and then run, so
 * that whatever is typed or loaded from then on is the machine's (vm.c).
 * Until then the evaluator walks it, as it goes on walking the forms that
 * the substrate itself has evaluated (lisp_evaluate). */
lisp lisp_eval_form(lisp form)
{
    lisp *base = g_sp, evaluate = lisp_compiler(), value;

    if (evaluate == LISP_NIL)
        return lisp_eval(form, LISP_NIL);
    *g_sp++ = evaluate;
    *g_sp++ = form;
    value = lisp_apply(evaluate, 1, base + 1);
    g_sp = base;
    return value;
}

/* LOAD: the forms of a text, evaluated one after the other. *PACKAGE* is
 * bound meanwhile, so that an IN-PACKAGE in the text ends with it, and so
 * is *READTABLE* once it has a value, so that a text which sets it to a
 * readtable of its own reads itself by that one and nobody after it does.
 * An error says where in the text it was, and of which file: its name is
 * a string that the caller holds.
 *
 * With BETWEEN, the collector has its turn after each form, as it has in
 * the REPL (lisp_collect_between, heap.c, issue #671): the text is a
 * file of a disk. Nothing of the form before is held here, and the reader
 * holds nothing between two forms. The system's own files load without
 * it, so that the making of a world takes the time that it took. */
void lisp_load_text(const void *data, size_t size, lisp name, int between)
{
    struct lisp_reader r;
    unsigned bound = g_bound, line, column;
    lisp form, table = lisp_symbol_in(lisp_roots.common_lisp, "*READTABLE*", 1);

    bind_special(lisp_roots.package, lisp_current_package());
    if (lisp_as_symbol(table)->value != LISP_UNBOUND)
        bind_special(table, lisp_as_symbol(table)->value);
    lisp_reader_init(&r, data, size);
    while (!g_unwind.to) {
        enum lisp_read_status status = lisp_read(&r, &form);

        if (status == LISP_READ_END)
            break;
        lisp_reader_where(&r, &line, &column);
        if (!g_unwind.to && status != LISP_READ_OK) {
            lisp_fail("~Z, at line ~A, column ~A of ~A", r.error, lisp_fixnum(line), lisp_fixnum(column), name);
            if (g_unwind.to == SIGNALLING)
                lisp_handle();
            break;
        }
        if (!g_unwind.to) /* or a form after #. was evaluated as the text was read, and did not come back */
            lisp_eval_form(form);
        if (g_unwind.to == SIGNALLING)
            lisp_handle(); /* before *PACKAGE* is what it was */
        /* A condition on its way out of the text, to a handler or to the top level: what it says
         * from here on says where it was, since whoever prints it is outside the text. */
        if (g_unwind.to == FAILING || g_unwind.to == HANDLING)
            lisp_as_condition(g_unwind.tag)->message =
                text("~A, in the form at line ~A of ~A", g_unwind.tag, lisp_fixnum(line), name);
        if (between && !g_unwind.to) {
            form = LISP_NIL;
            lisp_collect_between();
        }
    }
    unbind(bound);
}

/* The files that the boot handoff read from the boot volume's \clara
 * directory, before the kernel could read a disk: the Lisp world begins
 * with them, and LOAD (lisp/boot.lisp) comes back to them for a name that
 * no file system has. A name finds one whatever the case of its letters. */
static uint32_t fold(uint32_t c)
{
    return c >= 'a' && c <= 'z' ? c - ('a' - 'A') : c;
}

/* The file of that name that the handoff read from \clara, or NULL. */
const struct boot_file *lisp_boot_file_named(const char *name)
{
    for (const struct boot_file *f = g_files; f; f = f->next) {
        uint64_t i = 0;

        while (name[i] && fold((uint8_t)name[i]) == fold((uint8_t)f->name[i]))
            i++;
        if (!name[i] && !f->name[i])
            return f;
    }
    return NULL;
}

/* Did the handoff read a file of that name from \clara? */
int lisp_boot_file(const char *name)
{
    return lisp_boot_file_named(name) != NULL;
}

/* The file of that name among them, the name a string of Lisp's, or NULL. */
const struct boot_file *lisp_boot_file_of(lisp name)
{
    const struct lisp_string *s = lisp_as_string(name);

    for (const struct boot_file *f = g_files; f; f = f->next) {
        uint64_t i = 0;

        while (i < lisp_length(s->header) && f->name[i] && fold(s->chars[i]) == fold((uint8_t)f->name[i]))
            i++;
        if (i == lisp_length(s->header) && !f->name[i])
            return f;
    }
    return NULL;
}

lisp lisp_load(lisp name)
{
    const struct boot_file *f = g_files;
    const struct lisp_string *s = lisp_as_string(name);
    lisp *base = g_sp;
    uint64_t i, skip;

    if (!lisp_is(name, LISP_STRING))
        return lisp_fail("LOAD wants the name of a file, in a string, and ~S is not one", name);
    /* The files that the handoff read are those of \clara, so a name that says so is one of them too. */
    for (skip = 0; skip < 7 && skip < lisp_length(s->header) && fold(s->chars[skip]) == fold((uint8_t)"/clara/"[skip]); skip++)
        ;
    if (skip < 7)
        skip = 0;
    for (; f; f = f->next) {
        for (i = 0; skip + i < lisp_length(s->header) && f->name[i] &&
                    fold(s->chars[skip + i]) == fold((uint8_t)f->name[i]);
             i++)
            ;
        if (skip + i == lisp_length(s->header) && !f->name[i])
            break;
    }
    if (!f)
        return lisp_fail("LOAD finds no file ~S: no disk has it, and \\clara had none of that name at boot", name);
    *g_sp++ = lisp_string_from_utf8(f->name, strlen(f->name)); /* its name as the volume has it */
    lisp_load_text(f->data, f->size, *base, 0);
    g_sp = base;
    return lisp_roots.t;
}

/* A form or a function at the top level of a thread, where a condition
 * that nothing handles ends up. Returns 1 with the values in lisp_values,
 * all of them, 0 with the condition as the one value, and -1 when the
 * thread was told to stop and has come all the way out. The evaluator's
 * stacks have to be where they were: every piece of it gives back what it
 * took, on every way out.
 *
 * It may be entered with an exit under way: a condition that came up where
 * there was no top level, in a form after #. while a text was read. Then
 * nothing is evaluated, and the condition comes out here like one of the
 * form's own (tools/host/ansi.c reads its texts so). */
static int top_level(lisp form, lisp function, unsigned argc, const lisp *argv)
{
    lisp *base = g_sp, *outer = g_call, value = LISP_NIL;
    unsigned bound = g_bound, inside;
    struct catch *catches = g_catches;
    struct handler *handlers = g_handlers;

    /* A top level inside another, which is what the self-test's texts are when they are evaluated
     * again from the prompt, begins with no handler, no restart and no catch in sight: what goes
     * wrong in it ends here, and not in a HANDLER-CASE of whoever is outside, or by way of a
     * function that somebody outside bound with HANDLER-BIND or a restart of his, which would leave
     * through here. It begins in no call either: the calls that led to it are not its own. */
    g_catches = NULL;
    g_handlers = NULL;
    g_call = NULL;
    bind_special(S.handlers, LISP_NIL);
    bind_special(S.restarts, LISP_NIL);
    inside = g_bound;
    if (g_unwind.to)
        ; /* no room for the two bindings */
    else if (function) {
        *g_sp++ = function;
        memcpy(g_sp, argv, argc * sizeof(lisp));
        g_sp += argc;
        value = lisp_apply(function, argc, base + 1);
        g_sp = base;
    } else
        value = lisp_eval(form, LISP_NIL);
    if (g_unwind.to == SIGNALLING)
        lisp_handle(); /* of a function in C that was called from here, or of the safe point before it */
    if (g_sp != base || g_bound != inside || g_catches || g_handlers)
        panic("lisp: the evaluator left %lld values on its stack, %d bindings, and the catches and handlers %s",
              (long long)(g_sp - base), (int)(g_bound - inside), !g_catches && !g_handlers ? "as they were" : "changed");
    if (g_call)
        panic("lisp: a call that is over is still the one that the evaluator takes itself to be in");
    unbind(bound);
    g_catches = catches;
    g_handlers = handlers;
    g_call = outer;
    if (!g_unwind.to) {
        settle(value);
        return 1;
    }
    if (g_unwind.to == STOPPING) {
        g_unwind.to = 0;
        return -1;
    }
    if (g_unwind.to != FAILING)
        panic("lisp: a non-local exit came out at the top level");
    lisp_values.count = 1;
    lisp_values.value[0] = g_unwind.tag;
    g_unwind.to = 0;
    g_unwind.tag = LISP_NIL;
    lisp_exit_over(lisp_values.value[0]);
    lisp_collect_if_full(); /* what was being evaluated holds nothing any more */
    return 0;
}

int lisp_evaluate(lisp form)
{
    int went = top_level(form, 0, 0, NULL);

    if (went < 0)
        panic("lisp: the thread that reads from the console was told to stop");
    return went;
}

/* A few arguments at most: they go on the value stack without a look at
 * how much room it has. */
int lisp_call(lisp function, unsigned argc, const lisp *argv)
{
    return top_level(LISP_NIL, function, argc, argv);
}

/* The package that the name of a function in C is in: COMMON-LISP, unless
 * the name says another first, which is then taken off it. */
static lisp home_of(const char **name)
{
    if (!memcmp(*name, "CLARA:", 6)) {
        *name += 6;
        return lisp_roots.clara;
    }
    if (!memcmp(*name, "CLARA.UNSAFE:", 13)) {
        *name += 13;
        return lisp_roots.unsafe;
    }
    return lisp_roots.common_lisp;
}

static int named(lisp symbol, const char *name)
{
    const struct lisp_string *s = lisp_as_string(lisp_as_symbol(symbol)->name);
    uint64_t length = strlen(name);

    if (lisp_length(s->header) != length)
        return 0;
    for (uint64_t i = 0; i < length; i++)
        if (s->chars[i] != (uint8_t)name[i])
            return 0;
    return 1;
}

/* For an image (image.c). A special form and a function in C are in the
 * heap as their place in a table, and the image may come from a kernel
 * whose tables had other rows. What stays is the name, so the function
 * gets its place by that: the symbol it was made for is the one that a
 * row of this kernel's table names. Says 0 when no row does. */
int lisp_function_rebind(lisp function)
{
    struct lisp_function *f = lisp_as_function(function);
    lisp package;

    if (lisp_function_kind(function) != LISP_SPECIAL_OPERATOR && lisp_function_kind(function) != LISP_PRIMITIVE)
        return 1;
    if (!lisp_is_symbol(f->name) || !lisp_is(lisp_as_symbol(f->name)->name, LISP_STRING))
        return 0;
    package = lisp_as_symbol(f->name)->package;
    if (lisp_function_kind(function) == LISP_SPECIAL_OPERATOR) {
        for (unsigned i = 0; i < sizeof specials / sizeof specials[0]; i++)
            if (package == lisp_roots.common_lisp && named(f->name, specials[i].name)) {
                f->code = lisp_fixnum(i);
                return 1;
            }
        return 0;
    }
    for (unsigned i = 0; i < lisp_primitive_count; i++) {
        const char *name = lisp_primitives[i].name;

        if (package == home_of(&name) && named(f->name, name)) {
            f->code = lisp_fixnum(i);
            return 1;
        }
    }
    return 0;
}

/* The symbols of the special forms and of the functions in C, each with
 * its function. The names are the language's own, external in
 * COMMON-LISP, apart from the ones that begin with a %, which are the
 * substrate's and stay internal there. In a world that is an image's the
 * symbols are there already, and so are their functions: a symbol gets
 * one here only when it has none, which is what a kernel with a new
 * function finds in the image of an older one. */
void lisp_eval_init(const struct boot_file *files)
{
    lisp cl = lisp_roots.common_lisp, symbol;
    unsigned named = 0; /* the special forms, without the second names that eight of them have */

    g_files = files;
    S.declare = lisp_symbol_in(cl, "DECLARE", 1);
    S.special = lisp_symbol_in(cl, "SPECIAL", 1);
    S.optional = lisp_symbol_in(cl, "&OPTIONAL", 1);
    S.rest = lisp_symbol_in(cl, "&REST", 1);
    S.body = lisp_symbol_in(cl, "&BODY", 1);
    S.key = lisp_symbol_in(cl, "&KEY", 1);
    S.allow_other_keys = lisp_symbol_in(cl, "&ALLOW-OTHER-KEYS", 1);
    S.aux = lisp_symbol_in(cl, "&AUX", 1);
    S.whole = lisp_symbol_in(cl, "&WHOLE", 1);
    S.environment = lisp_symbol_in(cl, "&ENVIRONMENT", 1);
    S.destructuring_bind = lisp_symbol_in(cl, "DESTRUCTURING-BIND", 1);
    S.execute = lisp_symbol_in(lisp_roots.keyword, "EXECUTE", 1);
    S.allow = lisp_symbol_in(lisp_roots.keyword, "ALLOW-OTHER-KEYS", 1);
    S.no_error = lisp_symbol_in(lisp_roots.keyword, "NO-ERROR", 1);
    S.macro = lisp_symbol_in(lisp_roots.keyword, "MACRO", 1);
    S.symbol_macro = lisp_symbol_in(lisp_roots.keyword, "SYMBOL-MACRO", 1);
    S.an_environment = lisp_symbol_in(cl, "%ENVIRONMENT", 0);
    S.structure = lisp_symbol_in(cl, "%STRUCTURE", 0);
    S.global_symbol_macro = lisp_symbol_in(cl, "%SYMBOL-MACRO", 0);
    /* The variable that every expansion goes by, special from the start and FUNCALL outside every binding. */
    S.funcall = lisp_symbol_in(cl, "FUNCALL", 1);
    S.hooked_expansion = lisp_symbol_in(cl, "%HOOKED-EXPANSION", 0);
    S.unknown_declaration = lisp_symbol_in(cl, "%UNKNOWN-DECLARATION", 0);
    S.defined_text = lisp_symbol_in(cl, "%DEFINED-TEXT", 0);
    S.variable = lisp_symbol_in(cl, "VARIABLE", 1);
    {
        /* the declarations of the standard: nothing is said of one that does nothing here */
        static const char *const known[] = { "SPECIAL", "IGNORE",   "IGNORABLE", "TYPE",           "FTYPE",
                                             "INLINE",  "NOTINLINE", "OPTIMIZE",  "DYNAMIC-EXTENT", "DECLARATION" };

        for (unsigned i = 0; i < sizeof known / sizeof known[0]; i++)
            lisp_symbol_flag(lisp_symbol_in(cl, known[i], 1), LISP_DECLARATION);
    }
    S.macroexpand_hook = lisp_symbol_in(cl, "*MACROEXPAND-HOOK*", 1);
    if (lisp_as_symbol(S.macroexpand_hook)->value == LISP_UNBOUND)
        lisp_as_symbol(S.macroexpand_hook)->value = S.funcall;
    lisp_symbol_flag(S.macroexpand_hook, LISP_SPECIAL);
    S.or = lisp_symbol_in(cl, "OR", 1);
    S.and = lisp_symbol_in(cl, "AND", 1);
    S.not = lisp_symbol_in(cl, "NOT", 1);
    S.condition = lisp_symbol_in(cl, "%CONDITION", 0);
    S.compiler = lisp_symbol_in(cl, "%COMPILER", 0);
    S.setf = lisp_symbol_in(cl, "SETF", 1);
    S.setf_symbol = lisp_symbol_in(cl, "%SETF", 0);
    S.setf_of = lisp_symbol_in(cl, "%SETF-OF", 0);
    S.storage_condition = lisp_symbol_in(cl, "STORAGE-CONDITION", 1);
    S.invoke_debugger = lisp_symbol_in(cl, "INVOKE-DEBUGGER", 1);
    /* Four variables that the substrate reads, special from the start and NIL outside every binding: what
     * HANDLER-BIND bound, the restarts in force (lisp/boot.lisp), the function that stands in for a
     * debugger, and the type of the conditions that BREAK is called for. */
    S.handlers = lisp_symbol_in(cl, "%*HANDLERS*", 0);
    S.restarts = lisp_symbol_in(cl, "%*RESTARTS*", 0);
    S.debugger_hook = lisp_symbol_in(cl, "*DEBUGGER-HOOK*", 1);
    S.break_on_signals = lisp_symbol_in(cl, "*BREAK-ON-SIGNALS*", 1);
    S.break_on_signal = lisp_symbol_in(cl, "%BREAK-ON-SIGNAL", 0);
    S.traced = lisp_symbol_in(cl, "%TRACED", 0);
    S.retraced = lisp_symbol_in(cl, "%RETRACED", 0);
    S.own_place = lisp_symbol_in(cl, "%OWN-PLACE-P", 0);
    for (unsigned i = 0; i < 4; i++) {
        symbol = i == 0 ? S.handlers : i == 1 ? S.restarts : i == 2 ? S.debugger_hook : S.break_on_signals;
        if (lisp_as_symbol(symbol)->value == LISP_UNBOUND)
            lisp_as_symbol(symbol)->value = LISP_NIL;
        lisp_symbol_flag(symbol, LISP_SPECIAL);
    }
    for (unsigned i = 0; i < sizeof specials / sizeof specials[0]; i++) {
        symbol = lisp_symbol_in(cl, specials[i].name, specials[i].name[0] != '%' && specials[i].fn != sf_quasiquote);
        named += specials[i].name[0] != '%';
        if (lisp_as_symbol(symbol)->function == LISP_UNBOUND)
            lisp_as_symbol(symbol)->function = make_function(LISP_SPECIAL_OPERATOR, symbol, lisp_fixnum(i), LISP_NIL);
    }
    for (unsigned i = 0; i < lisp_primitive_count; i++) {
        const char *name = lisp_primitives[i].name;
        lisp package = home_of(&name);

        symbol = lisp_symbol_in(package, name, name[0] != '%');
        if (lisp_as_symbol(symbol)->function == LISP_UNBOUND)
            lisp_as_symbol(symbol)->function = make_function(LISP_PRIMITIVE, symbol, lisp_fixnum(i), LISP_NIL);
    }
    S.lambda = lisp_symbol_in(cl, "LAMBDA", 1);
    S.eval = lisp_symbol_in(cl, "EVAL", 1);
    /* What GET-INTERNAL-REAL-TIME counts in: the timer's ticks. */
    symbol = lisp_symbol_in(cl, "INTERNAL-TIME-UNITS-PER-SECOND", 1);
    lisp_as_symbol(symbol)->value = lisp_fixnum(TIMER_HZ);
    lisp_symbol_flag(symbol, LISP_SPECIAL | LISP_CONSTANT);
    lisp_native_init();
    lisp_vm_init();
    kprintf("lisp: an evaluator with %u special forms and %u functions in C\n", named, lisp_primitive_count);
}

/* For a thread that has the runtime for the first time: the depth it can
 * go to is measured on its own stack. */
void lisp_eval_start(void)
{
    g_c_limit = (uintptr_t)thread_stack_guard() + PAGE_SIZE + MARGIN;
}
