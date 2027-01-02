/* The machine that compiled code runs on.
 *
 * The compiler is Lisp (lisp/compiler.lisp). What it makes of a LAMBDA is
 * code: a vector that holds the instructions, the constants they name, and
 * what the function takes (enum lisp_code, lisp.h). A compiled function is
 * a function of the kind LISP_COMPILED, whose code is that vector and whose
 * environment is the values it closes over, in a vector, or NIL.
 *
 * An instruction is one word, a fixnum: which operation in its lowest
 * eight bits, an operand in the 24 above them and another in the bits
 * above those. The operations work on a stack, and that stack is the
 * evaluator's value stack (eval.c): a call of a compiled function takes
 * the function itself, then its local variables, the parameters first,
 * then what the instructions push and pop, all in one stretch of it.
 * Nothing that the function holds is anywhere else, so the collector finds
 * it all where it looks already, and a safe point is what it is in the
 * evaluator: every call, and every jump backwards.
 *
 * A variable that no function inside this one uses lives in its slot. One
 * that an inner function uses is handed to that function when it is made,
 * in its vector of closed-over values: the value itself when the variable
 * is never set, and otherwise a cell that both hold, a vector of one item.
 * Which of the three a variable is the compiler knows, and says with the
 * instruction it chooses.
 *
 * Leaving is done the evaluator's way, by returning: RETURN-FROM, GO and
 * THROW that cannot be a jump inside the function set g_unwind and so does
 * an error, in a function that was called from here or in an instruction.
 * What the function has in force at that moment is on the stack as
 * records, six words each, the innermost first: a block or a tagbody that
 * something inside may leave for, a CATCH, a HANDLER-CASE, an
 * UNWIND-PROTECT, a cleanup that is under way. The way out goes through
 * them one by one. A record that the exit is meant for takes it: the stack
 * is cut back to the record, the bindings to what they were when it was
 * made, and the instructions go on at the place it names. The record of an
 * UNWIND-PROTECT puts the exit and its values on the stack and runs the
 * cleanup, whose last instruction takes the exit up again. With no record
 * left the function returns, and its caller has the exit to look at. */
#include "eval.h"

enum {
    RECORD = 6,    /* words of a record */
    PASSED_COUNT = 16, /* the word of a call that says what was passed: how many positional arguments, in these bits, */
    PASSED_KEYS = 45,  /* and a bit above them for each of the first so many keyword parameters, set when it got one */
    NESTED = 64,   /* functions inside functions, as deep as code is looked into */
    SMALL = 0xffff /* the most that a function has of parameters, of local variables, of stack */
};

/* A record on the value stack:
 *   [0] the record outside it, of this call; an address, or 0
 *   [1] its kind, and above the lowest eight bits the instruction to go on at
 *   [2] how many special variables were bound when it was made
 *   [3] what it is known by: the tag of a block or of a tagbody, a cons whose CAR is NIL once it has been left; the
 *       tag of a CATCH; the clauses of a HANDLER-CASE
 *   [4] [5] for a CATCH a struct catch, for a HANDLER-CASE a struct handler: what THROW and a condition look for
 * Addresses are multiples of eight, so the collector takes them for fixnums. */
enum { R_BLOCK = 1, R_TAGBODY, R_CATCH, R_HANDLER, R_PROTECT, R_CLEANING };

/* What an operand of an instruction is, for looking at code before it runs. */
enum { NONE, COUNT, CONSTANT, SYMBOL, CLAUSES, CODE, LOCAL, CLOSED, TARGET, KIND };

/* The operations, in the order of their numbers: lisp/compiler.lisp has the
 * same list, and lisp/host/tests.lisp holds the two against each other.
 * What each does to the stack is said where it is done, below. */
enum {
    OP_CONST, OP_LOCAL, OP_SET_LOCAL, OP_CLOSED, OP_CELL, OP_CELL_REF, OP_CELL_SET, OP_SPECIAL, OP_SET_SPECIAL,
    OP_BIND, OP_UNBIND, OP_FUNCTION, OP_CLOSURE, OP_CALL, OP_RETURN, OP_RETURN_ONE, OP_ONE, OP_DROP, OP_NIP, OP_DUP,
    OP_JUMP, OP_JUMP_IF_NIL, OP_JUMP_IF_TRUE, OP_JUMP_IF_SUPPLIED, OP_SUPPLIED, OP_VALUES_PUSH, OP_VALUES_CALL,
    OP_VALUES_SPREAD, OP_VALUES_SAVE, OP_VALUES_RESTORE, OP_BLOCK, OP_TAGBODY, OP_CATCH, OP_HANDLER, OP_PROTECT,
    OP_UNLINK, OP_RETURN_TO, OP_GO_TO, OP_THROW, OP_CLEANUP, OP_CLEANUP_END, OP_DISPATCH, OP_FSET, OP_DEFMACRO,
    OP_DEFVAR, OP_DEFCONSTANT, OP_FAIL,
    /* and the ones that stand for a function in C, each under that function's name (g_known) */
    OP_CAR, OP_CDR, OP_CONS, OP_NOT, OP_NULL, OP_CONSP, OP_ATOM, OP_EQ, OP_ADD, OP_SUBTRACT, OP_MULTIPLY, OP_ADD_ONE,
    OP_SUBTRACT_ONE, OP_LESS, OP_GREATER, OP_AT_MOST, OP_AT_LEAST, OP_SAME, OP_AREF, OP_SVREF, OPERATIONS
};

static const struct operation {
    const char *name;
    uint8_t a, b; /* what its two operands are */
} operations[OPERATIONS] = {
    { "CONST", CONSTANT, NONE },
    { "LOCAL", LOCAL, NONE },
    { "SET-LOCAL", LOCAL, NONE },
    { "CLOSED", CLOSED, NONE },
    { "CELL", NONE, NONE },
    { "CELL-REF", NONE, NONE },
    { "CELL-SET", NONE, NONE },
    { "SPECIAL", SYMBOL, NONE },
    { "SET-SPECIAL", SYMBOL, NONE },
    { "BIND", SYMBOL, NONE },
    { "UNBIND", COUNT, NONE },
    { "FUNCTION", SYMBOL, NONE },
    { "CLOSURE", CODE, COUNT },
    { "CALL", COUNT, NONE },
    { "RETURN", NONE, NONE },
    { "RETURN-ONE", NONE, NONE },
    { "ONE", NONE, NONE },
    { "DROP", COUNT, NONE },
    { "NIP", COUNT, NONE },
    { "DUP", NONE, NONE },
    { "JUMP", TARGET, NONE },
    { "JUMP-IF-NIL", TARGET, NONE },
    { "JUMP-IF-TRUE", TARGET, NONE },
    { "JUMP-IF-SUPPLIED", TARGET, LOCAL },
    { "SUPPLIED", LOCAL, NONE },
    { "VALUES-PUSH", LOCAL, NONE },
    { "VALUES-CALL", LOCAL, NONE },
    { "VALUES-SPREAD", COUNT, NONE },
    { "VALUES-SAVE", NONE, NONE },
    { "VALUES-RESTORE", NONE, NONE },
    { "BLOCK", TARGET, LOCAL },
    { "TAGBODY", TARGET, LOCAL },
    { "CATCH", TARGET, NONE },
    { "HANDLER", TARGET, CLAUSES },
    { "PROTECT", TARGET, NONE },
    { "UNLINK", COUNT, NONE },
    { "RETURN-TO", CONSTANT, NONE },
    { "GO-TO", COUNT, CONSTANT },
    { "THROW", NONE, NONE },
    { "CLEANUP", NONE, NONE },
    { "CLEANUP-END", NONE, NONE },
    { "DISPATCH", COUNT, NONE },
    { "FSET", SYMBOL, NONE },
    { "DEFMACRO", SYMBOL, NONE },
    { "DEFVAR", SYMBOL, NONE },
    { "DEFCONSTANT", SYMBOL, NONE },
    { "FAIL", KIND, CONSTANT },
    { "CAR", NONE, NONE },
    { "CDR", NONE, NONE },
    { "CONS", NONE, NONE },
    { "NOT", NONE, NONE },
    { "NULL", NONE, NONE },
    { "CONSP", NONE, NONE },
    { "ATOM", NONE, NONE },
    { "EQ", NONE, NONE },
    { "+", NONE, NONE },
    { "-", NONE, NONE },
    { "*", NONE, NONE },
    { "1+", NONE, NONE },
    { "1-", NONE, NONE },
    { "<", NONE, NONE },
    { ">", NONE, NONE },
    { "<=", NONE, NONE },
    { ">=", NONE, NONE },
    { "=", NONE, NONE },
    { "AREF", NONE, NONE },
    { "SVREF", NONE, NONE },
};

/* The functions in C that have an instruction of their own, the commonest
 * ones: the instructions from OP_CAR on, each under the name of its
 * function. Such an instruction does what the function does with the
 * arguments that it usually gets, and no call is made. With any others, a
 * CAR of what is no list, a sum that is too large, it calls the function,
 * which says what is wrong in its own words. And it calls whatever the
 * name means when the name has been given another function since: a
 * function that is defined again is the one that is called, whoever calls
 * it. A bit of g_original says for each of them whether its symbol still
 * has the function in C that the instruction stands for, and
 * lisp_set_function, the one place where a symbol is given a function,
 * keeps the bits right. */
enum { KNOWN = OPERATIONS - OP_CAR };

static struct {
    lisp symbol; /* in COMMON-LISP, which holds it */
    lisp code;   /* what its function in C has for code: the row of lisp_primitives */
} g_known[KNOWN];
#define g_original lisp_machine.original /* where code for the processor looks at it too (lisp.h) */

#define ORIGINAL(operation) (g_original >> ((operation) - OP_CAR) & 1)

static void look(unsigned k)
{
    lisp f = lisp_as_symbol(g_known[k].symbol)->function;

    if (f != LISP_UNBOUND && lisp_function_kind(f) == LISP_PRIMITIVE && lisp_as_function(f)->code == g_known[k].code)
        g_original |= 1ULL << k;
    else
        g_original &= ~(1ULL << k);
}

/* A symbol gets a function: from DEFUN and DEFMACRO, walked or compiled,
 * and from (SETF SYMBOL-FUNCTION). Nothing else writes that word of a
 * symbol once the evaluator has its functions (lisp_eval_init). */
void lisp_set_function(lisp symbol, lisp function)
{
    lisp_as_symbol(symbol)->function = function;
    for (unsigned k = 0; k < KNOWN; k++)
        if (g_known[k].symbol == symbol)
            look(k);
}

static int same_name(const char *a, const char *b)
{
    while (*a && *a == *b)
        a++, b++;
    return *a == *b;
}

/* Once the symbols have their functions, in a new world and in one that
 * came as an image, where a name may have been given another function
 * before the world was saved. */
void lisp_vm_init(void)
{
    for (unsigned k = 0; k < KNOWN; k++) {
        const char *name = operations[OP_CAR + k].name;
        unsigned i = 0;

        while (i < lisp_primitive_count && !same_name(lisp_primitives[i].name, name))
            i++;
        if (i == lisp_primitive_count)
            panic("lisp: the machine has an instruction for %s, and no function in C has that name", name);
        g_known[k].symbol = lisp_symbol_in(lisp_roots.common_lisp, name, 1);
        g_known[k].code = lisp_fixnum(i);
        look(k);
    }
    lisp_machine.t = lisp_roots.t;
}

/* The types of the errors that FAIL makes, by its first operand. */
static const char *const failures[] = { "ERROR", "PROGRAM-ERROR", "CONTROL-ERROR" };

static unsigned g_watched; /* the self-test wants a collection at so many more safe points of compiled code, */
static unsigned g_watched_native; /* and at so many more of code for the processor, */
static unsigned g_watch_made; /* which is so many again whenever a function has been made of what the compiler made */
static uint64_t g_entered; /* how often C has sent the processor into code of its own, */
static uint64_t g_stepped; /* how often such code has left an instruction to the machine, */
static uint64_t g_slow;    /* and how often a call to C: what it is quick for not doing */

static inline unsigned small(lisp x)
{
    return (unsigned)lisp_fixnum_value(x);
}

/* For the self-test (lisp.c): the collector runs before each of the next
 * so many safe points that the machine itself comes to, a call of a
 * function in Lisp and a jump backwards. Whatever the machine holds and has
 * not on the stack by then is gone when it looks again. A number, and not
 * all of them for good, because a text that goes round a loop, or calls
 * itself until the stack is full, shows nothing the thousandth time that
 * it did not show the first. */
void lisp_compiled_watched(unsigned points)
{
    g_watched = points;
    if (points)
        lisp_attention = 1; /* code for the processor comes to its safe points by looking at that word */
}

/* The same for the safe points that code for the processor comes to. What
 * compiles and translates a text is such code as well, and would have used
 * the collections up before the text ran: so they begin when a function is
 * made of what the compiler made (lisp_p_make_compiled_function), which is
 * the last thing that happens to a form before it is run, and begin again
 * with every function that is made that way from then on. */
void lisp_native_watched(unsigned points)
{
    g_watch_made = points;
    g_watched_native = 0;
}

int lisp_compiled_watching(void)
{
    return g_watched || g_watched_native;
}

void lisp_native_counts(uint64_t *entered, uint64_t *stepped, uint64_t *slow)
{
    *entered = g_entered;
    *stepped = g_stepped;
    *slow = g_slow;
}

static inline void watched_native(void)
{
    if (g_watched_native) {
        g_watched_native--;
        lisp_collect();
    }
}

static inline void watched(void)
{
    if (g_watched) {
        g_watched--;
        lisp_collect();
    }
}

/* A function, or the symbol that names one, called with arguments that are
 * on the stack: its first value. A function in C is called from here,
 * without the safe point that lisp_apply is: it does not last, and the next
 * call of a function in Lisp, or the next turn of a loop, is one. A
 * compiled function is called from here as well, behind its safe point.
 * Any other, and whatever is wrong with the call, is lisp_apply's. */
static inline lisp call(lisp f, unsigned argc, lisp *argv)
{
    lisp function = lisp_is_symbol(f) ? lisp_as_symbol(f)->function : f;

    if (lisp_is(function, LISP_FUNCTION)) {
        if (lisp_function_kind(function) == LISP_PRIMITIVE) {
            const struct lisp_primitive *p = &lisp_primitives[lisp_fixnum_value(lisp_as_function(function)->code)];

            if (argc >= p->min && (argc <= p->max || p->max == LISP_MANY)) {
                lisp_values.count = 1;
                g_primitive = p;
                return p->fn(argc, argv);
            }
        } else if (lisp_function_kind(function) == LISP_COMPILED) {
            watched();
            return safe_point() ? lisp_call_compiled(function, argc, argv) : LISP_NIL;
        }
    }
    watched();
    return lisp_apply(f, argc, argv);
}

/* A record is made, on top of the stack: the innermost of this call. */
static lisp *record(lisp *outer, unsigned kind, unsigned pad, lisp tag)
{
    lisp *r = g_sp;

    r[0] = (lisp)(uintptr_t)outer;
    r[1] = lisp_fixnum((int64_t)(kind | (uint64_t)pad << 8));
    r[2] = lisp_fixnum(g_bound);
    r[3] = tag;
    g_sp += RECORD;
    return r;
}

/* A record is no longer in force, whichever way control went past it: what
 * it stood for is undone. Returns the record outside it. Its words stay
 * where they are, for whoever cuts the stack back. */
static lisp *retire(lisp *r)
{
    switch (small(r[1]) & 0xff) {
    case R_BLOCK:
    case R_TAGBODY:
        lisp_as_cons(r[3])->car = LISP_NIL; /* a RETURN-FROM or a GO that comes for it from now on is told so */
        break;
    case R_CATCH:
        g_catches = ((struct catch *)&r[4])->outer;
        break;
    case R_HANDLER:
        g_handlers = ((struct handler *)&r[4])->outer;
        break;
    case R_CLEANING:
        g_cleaning--;
        break;
    }
    return (lisp *)(uintptr_t)r[0];
}

/* The cleanup of an UNWIND-PROTECT begins. What it must not lose goes on
 * the stack: the values of the form that was protected, or the ones that
 * the exit under way carries, and that exit; then a record that says a
 * cleanup is being done. From here to CLEANUP-END the thread is neither
 * stopped nor interrupted (g_cleaning, eval.c). The compiler has counted
 * these words into the stack that the function needs. */
static lisp *cleanup(lisp *outer)
{
    unsigned n = lisp_values.count;
    lisp *r;

    memcpy(g_sp, lisp_values.value, n * sizeof(lisp));
    g_sp += n;
    *g_sp++ = lisp_fixnum(n);
    *g_sp++ = g_unwind.to;
    *g_sp++ = g_unwind.tag;
    *g_sp++ = g_unwind.clause;
    *g_sp++ = (lisp)(uintptr_t)g_unwind.handler;
    g_unwind.to = 0;
    r = record(outer, R_CLEANING, 0, LISP_NIL);
    r[4] = r[5] = 0;
    g_cleaning++;
    return r;
}

/* The arguments of a call go into its first local variables: the required
 * parameters, the optional ones, a list of the rest if the function asked
 * for one, and the keyword parameters in the order of the code's list of
 * keywords. A parameter that got no argument is LISP_UNBOUND, for the
 * instructions to put the value of its default there, and the variables
 * that are no parameters are NIL. Says 0 when the arguments are not what
 * the function takes, with the error made.
 *
 * A function with &OPTIONAL or &KEY has one variable more right after its
 * parameters, which the compiler leaves to this (issue #457): which of
 * them the caller passed, as a fixnum (passed, below). A function of
 * required parameters alone has no such word, and its call stays as it
 * was.
 *
 * ARGV may be the local variables themselves: code for the processor is
 * called with its arguments where its variables are. The arguments after
 * the positional ones are then in the way of what is put there, and go to
 * SPARE first, where the caller has seen to the room for them. */
static int arguments(lisp f, const lisp *code, unsigned argc, const lisp *argv, lisp *locals, lisp *spare)
{
    unsigned required = small(code[LISP_CODE_REQUIRED]), positional = required + small(code[LISP_CODE_OPTIONAL]);
    unsigned variables = small(code[LISP_CODE_LOCALS]), extra, i, j, k, n;
    uint64_t passed = 0; /* the keyword parameters that got an argument, as bits of the word below */
    const lisp *more;

    if (argc < required) {
        program_error("~S got too few arguments", f);
        return 0;
    }
    if (argc > positional && code[LISP_CODE_REST] == LISP_NIL && code[LISP_CODE_KEYS] == LISP_NIL) {
        program_error("~S got too many arguments", f);
        return 0;
    }
    if (positional == required && code[LISP_CODE_REST] == LISP_NIL && code[LISP_CODE_KEYS] == LISP_NIL) {
        /* required parameters alone, and ARGC is their number: no word of what was passed, and nothing more
           to do than the lines below, so that such a call costs what it did before the word (issue #457) */
        for (i = 0; i < argc; i++)
            locals[i] = argv[i];
        for (; i < variables; i++)
            locals[i] = LISP_NIL;
        return 1;
    }
    more = argv + positional;
    extra = argc > positional ? argc - positional : 0;
    if (argv == locals && extra) {
        memmove(spare, more, extra * sizeof(lisp));
        more = spare;
    }
    for (i = 0; i < positional; i++)
        locals[i] = i < argc ? argv[i] : LISP_UNBOUND;
    if (code[LISP_CODE_REST] != LISP_NIL) {
        lisp list = LISP_NIL;

        for (k = extra; k--;)
            list = lisp_cons(more[k], list);
        locals[i++] = list;
    }
    if (code[LISP_CODE_KEYS] != LISP_NIL) {
        const struct lisp_vector *keys = lisp_as_vector(code[LISP_CODE_KEYS]);
        int allow = code[LISP_CODE_ALLOW] != LISP_NIL;

        n = (unsigned)lisp_length(keys->header);
        if (extra & 1) {
            program_error("~S got an odd number of keyword arguments", f);
            return 0;
        }
        for (k = 0; k < extra; k += 2)
            if (more[k] == S.allow) { /* the first one that the call says counts, as for every keyword */
                if (more[k + 1] != LISP_NIL)
                    allow = 1;
                break;
            }
        for (j = 0; j < n; j++) {
            for (k = 0; k < extra && more[k] != keys->items[j]; k += 2)
                ;
            locals[i + j] = k < extra ? more[k + 1] : LISP_UNBOUND;
            if (k < extra && j < PASSED_KEYS)
                passed |= (uint64_t)1 << (PASSED_COUNT + j);
        }
        for (k = 0; k < extra && !allow; k += 2) {
            for (j = 0; j < n && keys->items[j] != more[k]; j++)
                ;
            if (j == n && more[k] != S.allow) {
                program_error("~S does not take the keyword argument ~S", f, more[k]);
                return 0;
            }
        }
        i += n;
    }
    if (positional > required || code[LISP_CODE_KEYS] != LISP_NIL)
        locals[i++] = lisp_fixnum((int64_t)(passed | (argc < positional ? argc : positional)));
    for (; i < variables; i++)
        locals[i] = LISP_NIL;
    return 1;
}

static lisp left(lisp *base, unsigned bound);

/* What the machine is asked for. CALL: a compiled function is called, with
 * arguments that are on the value stack, and this is the call from its
 * first instruction to its return. The other two are for a call that code
 * for the processor is in the middle of (lisp/native.lisp), whose local
 * variables are at ARGV. STEP: one instruction, GIVEN, which that code
 * leaves to the machine, as it does with all but the plainest. UNWIND: an
 * exit is under way, and the records of the call are gone through for one
 * that takes it. Both say where the code is to go on: 0 for its next
 * instruction, or an address in it, the place that a record names or the
 * place where the call ends (NATIVE_LEAVE, machine.h).
 *
 * So the instructions are written once, here, whoever runs the function,
 * and the two cannot come to mean different things. Such a call keeps its
 * records and its count of bindings in two words of the value stack
 * after its local variables and the word that says where the call came
 * from, where this finds them and leaves them (LISP_NATIVE_HIDDEN, eval.h),
 * and the place that one of its records names is counted in bytes from the
 * beginning of its code.
 *
 * A call that begins here says where it came from, in the word after its
 * local variables, and is the innermost for as long as it lasts (g_call,
 * eval.h). */
enum { CALL, STEP, UNWIND };

static inline __attribute__((always_inline)) uint64_t machine(lisp f, unsigned argc, lisp *argv, const int mode,
                                                              uint64_t given)
{
    lisp *base = mode == CALL ? g_sp : argv - 1, *locals = base + 1;
    const struct lisp_function *fn = lisp_as_function(mode == CALL ? f : base[0]);
    const lisp *code = lisp_as_vector(fn->code)->items;
    const lisp *instructions = lisp_as_vector(code[LISP_CODE_INSTRUCTIONS])->items;
    const lisp *constants = lisp_as_vector(code[LISP_CODE_CONSTANTS])->items;
    const lisp *closed = fn->env == LISP_NIL ? NULL : lisp_as_vector(fn->env)->items;
    unsigned variables = small(code[LISP_CODE_LOCALS]), depth = small(code[LISP_CODE_DEPTH]);
    unsigned hidden = fn->entry ? small(lisp_as_native(code[LISP_CODE_NATIVE])->hidden) : 0;
    unsigned bound = g_bound, i, a, b, n;
    lisp *records = NULL, *link = locals + variables, *state = link + 1, *r, *args, value = LISP_NIL, other, tag, symbol;
    uint64_t pc = 0, word, block = fn->entry ? (uint64_t)fn->entry - NATIVE_FAST : 0;
    int stepped = 0, landed = 0;
    int64_t sum;
    struct unwind exit;

    if (mode == CALL) {
        if (lisp_out_of_stack())
            return LISP_NIL;
        if (state + hidden + depth > g_stack + STACK_SLOTS)
            return stack_is_full();
        if (!arguments(f, code, argc, argv, locals, NULL))
            return LISP_NIL;
        base[0] = f; /* in use for as long as it runs, whatever its name comes to mean meanwhile */
        *link = (lisp)(uintptr_t)g_call;
        g_call = locals;
        g_sp = state;
        if (fn->entry) {
            /* The processor runs it. This is the way in for everybody who is not such code himself:
             * the evaluator, a function in C, the machine below. */
            if (hidden) {
                state[0] = 0;
                state[1] = lisp_fixnum(g_bound);
                g_sp += LISP_NATIVE_HIDDEN;
            }
            g_entered++;
            value = lisp_native_enter((const void *)(uintptr_t)block, locals, f, &lisp_machine, LISP_NIL);
            g_call = (lisp *)(uintptr_t)*link;
            g_sp = base;
            return value;
        }
    } else if (hidden) {
        records = (lisp *)(uintptr_t)state[0];
        bound = small(state[1]);
    }

    for (;;) {
        if (mode != CALL) {
            if (stepped) {
                if (hidden)
                    state[0] = (lisp)(uintptr_t)records;
                return landed ? block + pc : 0;
            }
            stepped = 1;
            if (mode == UNWIND)
                goto unwind;
            word = given;
        } else
            word = (uint64_t)lisp_fixnum_value(instructions[pc++]);
        a = (unsigned)(word >> 8) & 0xffffff;
        b = (unsigned)(word >> 32);
        switch (word & 0xff) {
        case OP_CONST: /* -> the constant a */
            *g_sp++ = constants[a];
            break;
        case OP_LOCAL: /* -> what the local variable a holds */
            *g_sp++ = locals[a];
            break;
        case OP_SET_LOCAL: /* value -> */
            locals[a] = *--g_sp;
            break;
        case OP_CLOSED: /* -> the closed-over value a */
            *g_sp++ = closed[a];
            break;
        case OP_CELL: /* value -> a cell that holds it */
            value = lisp_make_vector(1);
            lisp_as_vector(value)->items[0] = g_sp[-1];
            g_sp[-1] = value;
            break;
        case OP_CELL_REF: /* cell -> what it holds */
            g_sp[-1] = lisp_as_vector(g_sp[-1])->items[0];
            break;
        case OP_CELL_SET: /* value cell -> */
            g_sp -= 2;
            lisp_as_vector(g_sp[1])->items[0] = g_sp[0];
            break;
        case OP_SPECIAL: /* -> the value of the symbol a */
            value = lisp_as_symbol(constants[a])->value;
            if (value == LISP_UNBOUND) {
                unbound_variable(constants[a]);
                goto unwind;
            }
            *g_sp++ = value;
            break;
        case OP_SET_SPECIAL: /* value -> */
            lisp_as_symbol(constants[a])->value = *--g_sp;
            break;
        case OP_BIND: /* value -> ; the symbol a is bound to it */
            bind_special(constants[a], *--g_sp);
            if (g_unwind.to)
                goto unwind;
            break;
        case OP_UNBIND: /* the a newest bindings are undone */
            unbind(g_bound - a);
            break;
        case OP_FUNCTION: /* -> the function that the symbol a names */
            symbol = constants[a];
            value = lisp_as_symbol(symbol)->function;
            if (value == LISP_UNBOUND) {
                undefined_function(symbol);
                goto unwind;
            }
            if (lisp_function_kind(value) == LISP_SPECIAL_OPERATOR || lisp_function_kind(value) == LISP_MACRO) {
                lisp_fail("~S is a macro or a special operator, not a function", symbol);
                goto unwind;
            }
            *g_sp++ = value;
            break;
        case OP_CLOSURE: /* b values -> a function of the code a that closes over them */
            value = LISP_NIL;
            if (b) {
                value = lisp_make_vector(b);
                g_sp -= b;
                memcpy(lisp_as_vector(value)->items, g_sp, b * sizeof(lisp));
            }
            value = make_function(LISP_COMPILED, lisp_as_vector(constants[a])->items[LISP_CODE_NAME], constants[a],
                                  value);
            *g_sp++ = value;
            break;
        case OP_CALL: /* function, a arguments -> its first value; the others are in lisp_values */
            args = g_sp - a;
            value = call(args[-1], a, args);
            g_sp = args - 1;
            if (g_unwind.to)
                goto unwind;
            *g_sp++ = value;
            break;
        case OP_RETURN: /* value -> ; the function returns it, and the values that lisp_values has */
            value = *--g_sp;
            goto leave;
        case OP_RETURN_ONE: /* value -> ; the function returns it, the one value */
            value = *--g_sp;
            lisp_values.count = 1;
            goto leave;
        case OP_ONE: /* what is on top is all the values there are */
            lisp_values.count = 1;
            break;
        case OP_DROP: /* a values -> */
            g_sp -= a;
            break;
        case OP_NIP: /* a values, value -> value */
            g_sp -= a;
            g_sp[-1] = g_sp[a - 1];
            break;
        case OP_DUP: /* value -> value value */
            g_sp[0] = g_sp[-1];
            g_sp++;
            break;
        case OP_JUMP: /* on at a; backwards is a safe point, so that a loop can be stopped and others get their turn */
            if (a < pc) {
                watched();
                if (!safe_point())
                    goto unwind;
            }
            pc = a;
            break;
        case OP_JUMP_IF_NIL: /* value -> */
            if (*--g_sp == LISP_NIL)
                pc = a;
            break;
        case OP_JUMP_IF_TRUE: /* value -> */
            if (*--g_sp != LISP_NIL)
                pc = a;
            break;
        case OP_JUMP_IF_SUPPLIED: /* on at a when the parameter in the local variable b got an argument */
            if (locals[b] != LISP_UNBOUND)
                pc = a;
            break;
        case OP_SUPPLIED: /* -> T when the parameter in the local variable a got an argument */
            *g_sp++ = locals[a] != LISP_UNBOUND ? lisp_roots.t : LISP_NIL;
            break;
        case OP_VALUES_PUSH: /* first value -> every value of the form; the local variable a counts them */
            n = lisp_values.count;
            if (n != 1) {
                if (g_sp + n + depth > g_stack + STACK_SLOTS) {
                    stack_is_full();
                    goto unwind;
                }
                g_sp--;
                memcpy(g_sp, lisp_values.value, n * sizeof(lisp));
                g_sp += n;
            }
            locals[a] += lisp_fixnum(n);
            break;
        case OP_VALUES_CALL: /* function, as many arguments as the local variable a counted -> its first value */
            n = small(locals[a]);
            args = g_sp - n;
            value = call(args[-1], n, args);
            g_sp = args - 1;
            if (g_unwind.to)
                goto unwind;
            *g_sp++ = value;
            break;
        case OP_VALUES_SPREAD: /* first value -> a values of the form: NIL for the ones it did not give */
            value = *--g_sp;
            n = lisp_values.count;
            settle(value);
            for (i = 0; i < a; i++)
                *g_sp++ = i < n ? lisp_values.value[i] : LISP_NIL;
            break;
        case OP_VALUES_SAVE: /* first value -> every value of the form, and how many they are */
            value = *--g_sp;
            n = lisp_values.count;
            settle(value);
            memcpy(g_sp, lisp_values.value, n * sizeof(lisp));
            g_sp += n;
            *g_sp++ = lisp_fixnum(n);
            break;
        case OP_VALUES_RESTORE: /* values, how many -> the first; lisp_values has them again */
            n = small(*--g_sp);
            g_sp -= n;
            lisp_values.count = n;
            memcpy(lisp_values.value, g_sp, n * sizeof(lisp));
            *g_sp++ = n ? lisp_values.value[0] : LISP_NIL;
            break;
        case OP_BLOCK: /* -> a record: a block that can be left from anywhere, with its tag in the local variable b */
        case OP_TAGBODY: /* the same for a tagbody */
            tag = lisp_cons(lisp_roots.t, LISP_NIL);
            locals[b] = tag;
            records = record(records, (word & 0xff) == OP_BLOCK ? R_BLOCK : R_TAGBODY, a, tag);
            records[4] = records[5] = 0;
            break;
        case OP_CATCH: { /* tag -> a record: a CATCH for it */
            struct catch *c;

            tag = *--g_sp;
            records = record(records, R_CATCH, a, tag);
            c = (struct catch *)&records[4];
            c->outer = g_catches;
            c->tag = &records[3];
            g_catches = c;
            break;
        }
        case OP_HANDLER: { /* -> a record: a HANDLER-CASE with the clauses b, each (type . which) */
            struct handler *h;

            for (lisp c = constants[b]; lisp_is_cons(c); c = lisp_as_cons(c)->cdr) {
                lisp type = lisp_is_cons(lisp_as_cons(c)->car) ? lisp_as_cons(lisp_as_cons(c)->car)->car : LISP_NIL;

                if (!clause_type(type))
                    goto unwind;
            }
            records = record(records, R_HANDLER, a, constants[b]);
            h = (struct handler *)&records[4];
            h->outer = g_handlers;
            h->clauses = constants[b];
            g_handlers = h;
            break;
        }
        case OP_PROTECT: /* -> a record: an UNWIND-PROTECT whose cleanup begins at a */
            records = record(records, R_PROTECT, a, LISP_NIL);
            records[4] = records[5] = 0;
            break;
        case OP_UNLINK: /* the a innermost records are no longer in force; their words stay on the stack */
            while (a--)
                records = retire(records);
            break;
        case OP_RETURN_TO: /* tag, value -> ; control leaves for the block of that tag, whose name is the constant a */
            value = *--g_sp;
            tag = *--g_sp;
            if (lisp_as_cons(tag)->car == LISP_NIL) {
                control_error("RETURN-FROM ~S, a block that has been left already", constants[a]);
                goto unwind;
            }
            settle(value);
            g_unwind.to = tag;
            goto unwind;
        case OP_GO_TO: /* tag -> ; control leaves for the a-th tag of the tagbody of that tag; the constant b is its name */
            tag = *--g_sp; /* the function that is running holds it too, in a variable or in what it closes over */
            watched();
            if (!safe_point())
                goto unwind;
            if (lisp_as_cons(tag)->car == LISP_NIL) {
                control_error("GO to ~S, in a TAGBODY that has been left already", constants[b]);
                goto unwind;
            }
            g_unwind.to = tag;
            g_unwind.tag = lisp_fixnum(a);
            goto unwind;
        case OP_THROW: { /* tag, value -> ; control leaves for the CATCH of that tag */
            const struct catch *c = g_catches;

            value = *--g_sp;
            tag = *--g_sp;
            while (c && *c->tag != tag)
                c = c->outer;
            if (!c) {
                control_error("THROW to ~S, and no CATCH is waiting for it", tag);
                goto unwind;
            }
            settle(value);
            g_unwind.to = THROWING;
            g_unwind.tag = tag;
            goto unwind;
        }
        case OP_CLEANUP: /* the record of an UNWIND-PROTECT, first value of its form -> what cleanup() keeps */
            value = *--g_sp;
            settle(value);
            r = records;
            records = retire(r);
            g_sp = r;
            records = cleanup(records);
            break;
        case OP_CLEANUP_END: /* what cleanup() kept -> the first value of the form, or the exit goes on */
            r = records;
            records = retire(r);
            g_sp = r;
            exit.handler = (struct handler *)(uintptr_t)*--g_sp;
            exit.clause = *--g_sp;
            exit.tag = *--g_sp;
            exit.to = *--g_sp;
            n = small(*--g_sp);
            g_sp -= n;
            g_unwind = exit;
            lisp_values.count = n;
            memcpy(lisp_values.value, g_sp, n * sizeof(lisp));
            if (exit.to)
                goto unwind;
            *g_sp++ = n ? lisp_values.value[0] : LISP_NIL;
            break;
        case OP_DISPATCH: /* which -> ; on at that one of the a jumps that follow */
            n = small(*--g_sp);
            if (n >= a) {
                lisp_fail("compiled code was sent to the ~Ath of ~A places", lisp_fixnum(n), lisp_fixnum(a));
                goto unwind;
            }
            pc += n;
            break;
        case OP_FSET: /* function -> the symbol a, whose function it is from now on: DEFUN */
            symbol = constants[a];
            value = lisp_as_symbol(symbol)->function;
            if (value != LISP_UNBOUND && lisp_function_kind(value) == LISP_SPECIAL_OPERATOR) {
                lisp_fail("~S is a special operator, and stays one", symbol);
                goto unwind;
            }
            lisp_set_function(symbol, g_sp[-1]);
            g_sp[-1] = symbol;
            break;
        case OP_DEFMACRO: /* function -> the symbol a, a macro from now on: the function is given a form that calls
                             the macro, whole, and the environment that the form stands in, and makes the form to
                             evaluate in its place */
            symbol = constants[a];
            value = lisp_as_symbol(symbol)->function;
            if (value != LISP_UNBOUND && lisp_function_kind(value) == LISP_SPECIAL_OPERATOR) {
                lisp_fail("~S is a special operator, and stays one", symbol);
                goto unwind;
            }
            lisp_set_function(symbol, lisp_make_macro(symbol, g_sp[-1]));
            g_sp[-1] = symbol;
            break;
        case OP_DEFVAR: /* -> T when the symbol a has no value yet; it is a special variable from here on */
            symbol = constants[a];
            if (constant(symbol)) {
                lisp_fail("~S cannot be made a variable", symbol);
                goto unwind;
            }
            if (symbol_macro(symbol)) {
                is_symbol_macro(symbol);
                goto unwind;
            }
            lisp_symbol_flag(symbol, LISP_SPECIAL);
            *g_sp++ = lisp_as_symbol(symbol)->value == LISP_UNBOUND ? lisp_roots.t : LISP_NIL;
            break;
        case OP_DEFCONSTANT: /* value -> the symbol a, a constant with that value */
            symbol = constants[a];
            value = g_sp[-1];
            if (symbol_macro(symbol)) {
                is_symbol_macro(symbol);
                goto unwind;
            }
            if (constant(symbol)) {
                if (!lisp_eql(lisp_as_symbol(symbol)->value, value)) {
                    lisp_fail("~S is a constant already, and its value is ~S", symbol, lisp_as_symbol(symbol)->value);
                    goto unwind;
                }
            } else {
                lisp_as_symbol(symbol)->value = value;
                lisp_symbol_flag(symbol, LISP_SPECIAL | LISP_CONSTANT);
            }
            g_sp[-1] = symbol;
            break;
        case OP_FAIL: /* an error of the type a that says the constant b: a form that is not what it should be */
            lisp_fail_as(failures[a], NULL, 0, "~A", constants[b]);
            goto unwind;

        /* The instructions that stand for a function in C, of one argument and of two: argument... ->
         * the value. Each says which arguments it takes and what it gives for them; the function itself
         * (builtin.c) does the same with those and is not called. */
#define ONE(operation, takes, gives) \
        case operation: \
            value = g_sp[-1]; \
            if (ORIGINAL(operation) && (takes)) { \
                g_sp[-1] = (gives); \
                lisp_values.count = 1; \
                break; \
            } \
            n = 1; \
            goto known;
#define TWO(operation, takes, gives) \
        case operation: \
            value = g_sp[-2]; \
            other = g_sp[-1]; \
            if (ORIGINAL(operation) && (takes)) { \
                g_sp--; \
                g_sp[-1] = (gives); \
                lisp_values.count = 1; \
                break; \
            } \
            n = 2; \
            goto known;
#define TRUTH(test) ((test) ? lisp_roots.t : LISP_NIL)
#define INTEGERS (lisp_is_fixnum(value) && lisp_is_fixnum(other))
#define INSIDE (lisp_is(value, LISP_VECTOR) && lisp_is_fixnum(other) && \
                (uint64_t)lisp_fixnum_value(other) < lisp_length(lisp_as_vector(value)->header))
        ONE(OP_CAR, lisp_is_cons(value) || value == LISP_NIL, value == LISP_NIL ? LISP_NIL : lisp_as_cons(value)->car)
        ONE(OP_CDR, lisp_is_cons(value) || value == LISP_NIL, value == LISP_NIL ? LISP_NIL : lisp_as_cons(value)->cdr)
        TWO(OP_CONS, 1, lisp_cons(value, other))
        ONE(OP_NOT, 1, TRUTH(value == LISP_NIL))
        ONE(OP_NULL, 1, TRUTH(value == LISP_NIL))
        ONE(OP_CONSP, 1, TRUTH(lisp_is_cons(value)))
        ONE(OP_ATOM, 1, TRUTH(!lisp_is_cons(value)))
        TWO(OP_EQ, 1, TRUTH(value == other))
        TWO(OP_ADD, INTEGERS && !__builtin_add_overflow((int64_t)value, (int64_t)other, &sum), (lisp)sum)
        TWO(OP_SUBTRACT, INTEGERS && !__builtin_sub_overflow((int64_t)value, (int64_t)other, &sum), (lisp)sum)
        TWO(OP_MULTIPLY, INTEGERS && !__builtin_mul_overflow((int64_t)value, lisp_fixnum_value(other), &sum), (lisp)sum)
        ONE(OP_ADD_ONE, lisp_is_fixnum(value) && !__builtin_add_overflow((int64_t)value, (int64_t)lisp_fixnum(1), &sum),
            (lisp)sum)
        ONE(OP_SUBTRACT_ONE,
            lisp_is_fixnum(value) && !__builtin_sub_overflow((int64_t)value, (int64_t)lisp_fixnum(1), &sum), (lisp)sum)
        TWO(OP_LESS, INTEGERS, TRUTH((int64_t)value < (int64_t)other))
        TWO(OP_GREATER, INTEGERS, TRUTH((int64_t)value > (int64_t)other))
        TWO(OP_AT_MOST, INTEGERS, TRUTH((int64_t)value <= (int64_t)other))
        TWO(OP_AT_LEAST, INTEGERS, TRUTH((int64_t)value >= (int64_t)other))
        TWO(OP_SAME, INTEGERS, TRUTH(value == other))
        TWO(OP_AREF, INSIDE, lisp_as_vector(value)->items[lisp_fixnum_value(other)])
        TWO(OP_SVREF, INSIDE, lisp_as_vector(value)->items[lisp_fixnum_value(other)])
        known:
            /* The name has been given another function since, or the arguments are not the usual ones:
             * the function of the name is called, like any other. */
            args = g_sp - n;
            value = call(g_known[(word & 0xff) - OP_CAR].symbol, n, args);
            g_sp = args;
            if (g_unwind.to)
                goto unwind;
            *g_sp++ = value;
            break;
        }
        continue;

    unwind:
        /* An exit is under way, and g_unwind says where to. A condition that waits for the functions of
         * HANDLER-BIND has them called first, here, with everything of this call still in force
         * (lisp_error, eval.c): what the call holds is on the stack, and what comes of it is an exit
         * like any other. It passes the records of this call, the innermost first, until one takes it. */
        if (g_unwind.to == SIGNALLING) {
            watched();
            lisp_handle();
        }
        while (records) {
            unsigned kind, pad;

            r = records;
            kind = small(r[1]) & 0xff;
            pad = small(r[1]) >> 8;
            if (kind == R_TAGBODY && g_unwind.to == r[3]) {
                /* A GO to one of its tags: the tagbody is not left, and its record stays. */
                value = g_unwind.tag;
                g_unwind.to = 0;
                g_unwind.tag = LISP_NIL;
                unbind(small(r[2]));
                g_sp = r + RECORD;
                *g_sp++ = value; /* which tag, for DISPATCH */
                pc = pad;
                landed = 1;
                break;
            }
            records = retire(r);
            if (kind == R_CLEANING)
                continue; /* an exit out of a cleanup: the one that the cleanup interrupted is forgotten */
            if (kind == R_PROTECT) {
                unbind(small(r[2]));
                g_sp = r;
                records = cleanup(records);
                pc = pad;
                landed = 1;
                break;
            }
            if (kind == R_BLOCK && g_unwind.to == r[3]) {
                value = lisp_values.count ? lisp_values.value[0] : LISP_NIL;
                g_unwind.to = 0;
            } else if (kind == R_CATCH && g_unwind.to == THROWING && g_unwind.tag == r[3]) {
                g_unwind.to = 0;
                g_unwind.tag = LISP_NIL;
                value = lisp_values.count ? lisp_values.value[0] : LISP_NIL;
            } else if (kind == R_HANDLER && g_unwind.to == HANDLING && g_unwind.handler == (struct handler *)&r[4]) {
                g_unwind.to = 0;
                unbind(small(r[2]));
                g_sp = r;
                *g_sp++ = g_unwind.tag; /* the condition, and under DISPATCH's eyes which clause takes it */
                *g_sp++ = lisp_as_cons(g_unwind.clause)->cdr;
                g_unwind.tag = g_unwind.clause = LISP_NIL; /* nothing of an exit that is over is held on to */
                g_unwind.handler = NULL;
                lisp_exit_over(g_sp[-2]); /* after a full heap the collector runs: all of this call is on the stack */
                pc = pad;
                landed = 1;
                break;
            } else
                continue;
            unbind(small(r[2]));
            g_sp = r;
            *g_sp++ = value;
            pc = pad;
            landed = 1;
            break;
        }
        if (!g_unwind.to)
            continue;
        if (mode == CALL && g_unwind.to == LEAVING)
            return left(base, bound); /* the records are retired already: none took the exit */
        value = LISP_NIL;
    leave:
        while (records)
            records = retire(records);
        unbind(bound);
        if (mode != CALL)
            return block + NATIVE_LEAVE; /* the code gives the stack back itself, and says NIL */
        g_call = (lisp *)(uintptr_t)*link;
        g_sp = base;
        /* The frame of a step out has returned (issue #755): the debugger has it again, in the caller, and
         * shows the values that the frame returned, which are in lisp_values here. Only this frame comes
         * back, so a plain return costs no more than the test of g_step_mode, which a thread that does not
         * step out never passes. The step is cleared, so the safe point in the caller does not stop again. A
         * frame of processor code does not reach this return: it comes to lisp_native_returned (issue #759).
         * An exit (g_unwind.to) is no return of the frame's values, and does not come here. */
        if (!g_unwind.to && g_step_mode == 3 && (lisp)(uintptr_t)locals == g_step_frame && !g_cleaning) {
            g_step_mode = 0;
            if (lisp_step_out(value) == 0)
                return LISP_NIL; /* a restart led to an exit, which is under way */
        }
        return value;
    }
}

lisp lisp_call_compiled(lisp f, unsigned argc, lisp *argv)
{
    return machine(f, argc, argv, CALL, 0);
}

/* The same machine for code for the processor: the instructions that it
 * does not do itself, and the records. One copy of it serves both, which
 * is why the mode is no constant here. Whatever is called from here is
 * called in the call whose local variables these are (g_call, eval.h). */
static uint64_t native(lisp *locals, int mode, uint64_t word)
{
    g_call = locals;
    return machine(0, 0, locals, mode, word);
}

uint64_t lisp_native_step(lisp *locals, uint64_t word)
{
    g_stepped++;
    return native(locals, STEP, word);
}

uint64_t lisp_native_unwinding(lisp *locals)
{
    return native(locals, UNWIND, 0);
}

/* A safe point of code for the processor, when there is something to look
 * at: a jump backwards. (A call that finds the word set goes the long way,
 * through lisp_native_slow_call, and comes to its safe point there.) */
uint64_t lisp_native_safe_point(lisp *locals)
{
    g_call = locals;
    watched_native();
    return safe_point() ? 0 : native(locals, UNWIND, 0);
}

/* Code for the processor returns from a function that made records or
 * bound special variables: whatever of either is still there is undone,
 * as the machine does when it leaves. */
uint64_t lisp_native_finish(lisp *locals)
{
    const lisp *code = lisp_as_vector(lisp_as_function(locals[-1])->code)->items;
    lisp *state = locals + small(code[LISP_CODE_LOCALS]) + 1;

    for (lisp *records = (lisp *)(uintptr_t)state[0]; records;)
        records = retire(records);
    unbind(small(state[1]));
    return 0;
}

uint64_t lisp_native_stack_full(void)
{
    stack_is_full();
    return 0;
}

/* What code for the processor calls where the machine has CELL and CLOSURE
 * (and lisp_cons for CONS): the object is made, and that is all. Nothing
 * here looks at the value stack or comes to a safe point, so the code
 * calls these as it stands, with what it has in its registers. */
lisp lisp_native_cell(lisp value)
{
    lisp cell = lisp_make_vector(1);

    lisp_as_vector(cell)->items[0] = value;
    return cell;
}

/* A function of CODE that closes over the COUNT values under TOP, which
 * the code takes off the stack itself afterwards. */
lisp lisp_native_closure(lisp code, uint64_t count, const lisp *top)
{
    lisp closed = LISP_NIL;

    if (count) {
        closed = lisp_make_vector(count);
        memcpy(lisp_as_vector(closed)->items, top - count, count * sizeof(lisp));
    }
    return make_function(LISP_COMPILED, lisp_as_vector(code)->items[LISP_CODE_NAME], code, closed);
}

/* Code for the processor was called by other such code, with ARGC
 * arguments on top of the value stack and itself, F, under them, and it
 * cannot take them as they lie: the count is wrong, or its lambda list has
 * more to it than required parameters. The arguments become the local
 * variables where they are, with the rest of the call's words after them.
 * Says 0 when the call can go on, and otherwise where it ends, with the
 * error made.
 *
 * CALLER is the call that this one is made in, its local variables. It is
 * where this call says that it came from; and when the arguments are not
 * what the function takes, the functions that HANDLER-BIND bound are
 * called here, while the call that got them wrong is still the innermost
 * and can be looked at (lisp_error, eval.c): there is nothing of this call
 * yet to be in the way, and what the caller holds is under its arguments. */
uint64_t lisp_native_arguments(lisp f, uint64_t argc, lisp *caller)
{
    const struct lisp_function *fn = lisp_as_function(f);
    const lisp *code = lisp_as_vector(fn->code)->items;
    unsigned hidden = small(lisp_as_native(code[LISP_CODE_NATIVE])->hidden);
    lisp *locals = g_sp - argc, *link = locals + small(code[LISP_CODE_LOCALS]), *state = link + 1;
    uint64_t leave = (uint64_t)fn->entry - NATIVE_FAST + NATIVE_LEAVE;

    g_call = caller;
    if (lisp_out_of_stack())
        return leave;
    if (state + hidden + small(code[LISP_CODE_DEPTH]) + argc > g_stack + STACK_SLOTS) {
        stack_is_full();
        return leave;
    }
    if (!arguments(f, code, (unsigned)argc, locals, locals, state + hidden)) {
        if (g_unwind.to == SIGNALLING) {
            watched_native();
            lisp_handle();
        }
        return leave;
    }
    *link = (lisp)(uintptr_t)caller;
    if (hidden) {
        state[0] = 0;
        state[1] = lisp_fixnum(g_bound);
    }
    g_sp = state + hidden;
    return 0;
}

/* The call that lisp_native_call (entry.S) does not do alone: the function
 * is none that the processor runs, it is no function at all, or a safe
 * point has something to look at. The function and its ARGC arguments are
 * on top of the value stack, and go from it. LOCALS are the local
 * variables of the call that is making this one.
 *
 * A condition that came up in a function in C, and that waits for the
 * functions of HANDLER-BIND, has them called here and not where the code
 * comes to look at the exit: a function that makes no record does not look
 * at all and is simply over (lisp/native.lisp), and its call would be gone
 * by the time somebody asks what led to the condition. What the code holds
 * is on the stack under the arguments, as at any call. */
lisp lisp_native_slow_call(uint64_t argc, lisp *locals)
{
    lisp *args = g_sp - argc, f = args[-1], function = lisp_is_symbol(f) ? lisp_as_symbol(f)->function : f, value;

    g_call = locals;
    /* A call of anything but a function in C is a safe point, here as for the machine. */
    if (!lisp_is(function, LISP_FUNCTION) || lisp_function_kind(function) != LISP_PRIMITIVE) {
        watched_native();
        g_slow++;
    }
    value = call(f, (unsigned)argc, args);
    if (g_unwind.to == SIGNALLING) {
        watched_native();
        value = lisp_handle();
    }
    g_sp = args - 1;
    return value;
}

/* One more element at the end of a list that is being made: *END is its
 * last cons, before and after. */
static void append(lisp *end, lisp value)
{
    lisp cell = lisp_cons(value, LISP_NIL);

    lisp_as_cons(*end)->cdr = cell;
    *end = cell;
}

/* An item of what the compiler wrote down of the variables of a function
 * (LISP_CODE_VARIABLES, lisp.h): the name, (name) for a variable that it
 * keeps in a cell, and (name . T) for one that a function inside keeps a
 * copy of (issue #727). The name is NIL for a place that no variable of a
 * name has. */
static lisp name_in(lisp item)
{
    return lisp_is_cons(item) ? lisp_as_cons(item)->car : item;
}

static int in_cell(lisp item)
{
    return lisp_is_cons(item) && lisp_as_cons(item)->cdr == LISP_NIL;
}

/* Whether the call has made the cell of its local variable I, which the
 * compiler keeps in one (issue #726). The parameters get their cells one
 * after the other, from the first one on, and the default of an optional
 * or keyword parameter is worked out while that parameter is still
 * LISP_UNBOUND (arguments, above). So a parameter after one that is still
 * LISP_UNBOUND holds its argument as it is, which can be a vector of one
 * element as well. Each other variable gets its cell where it is bound. */
static int cell_made(const lisp *locals, const lisp *code, unsigned i)
{
    unsigned parameters = small(code[LISP_CODE_REQUIRED]) + small(code[LISP_CODE_OPTIONAL]) +
                          (code[LISP_CODE_REST] != LISP_NIL);

    if (code[LISP_CODE_KEYS] != LISP_NIL)
        parameters += (unsigned)lisp_length(lisp_as_vector(code[LISP_CODE_KEYS])->header);
    for (unsigned j = 0; j < i && i < parameters; j++)
        if (locals[j] == LISP_UNBOUND)
            return 0;
    return 1;
}

/* What local variable I of a call holds, as a backtrace shows it: what is
 * in its cell, for a variable that a function inside the call sets, which
 * the compiler keeps in a cell (LISP_CODE_VARIABLES, lisp.h). A parameter
 * whose cell is not made yet is shown as it is (cell_made). */
static lisp opened(const lisp *locals, const lisp *code, unsigned i)
{
    lisp names = code[LISP_CODE_VARIABLES], value = locals[i];

    if (names != LISP_NIL && i < lisp_length(lisp_as_vector(names)->header) &&
        in_cell(lisp_as_vector(names)->items[i]) && lisp_is(value, LISP_VECTOR) &&
        lisp_length(lisp_as_vector(value)->header) == 1 && cell_made(locals, code, i))
        return lisp_as_vector(value)->items[0];
    return value;
}

/* (clara:backtrace): the calls that the thread is in the middle of, the
 * innermost first, which is the call that this was called in. Each is a
 * list of the function and its arguments as they are now: what its
 * parameters hold, which is what it was given unless it has changed them
 * since. A call shows the parameters that its caller passed, as the call
 * was written (issue #457): the word after the parameters says which
 * (arguments, above). A parameter that has no value yet ends the
 * positional ones all the same; of a parameter for the rest, the elements
 * are shown, which are the keywords too when the function takes both; and
 * a keyword's parameter is shown behind its keyword when the call passed
 * it. Past the first PASSED_KEYS keywords, and where that word is not a
 * fixnum, a parameter is shown once it has a value, which may be its
 * default. What a call has besides parameters is not shown.
 *
 * The calls are the ones of compiled functions, each of which says where
 * it came from (g_call, eval.h). A function in C is no call here, and
 * neither is one that the evaluator walks, of which a world that is loaded
 * has none. A call lies above the one that it came from, so the way is
 * down the stack and ends; a list that a function has put into its
 * parameter for the rest need not end, and is followed no further than a
 * stack has words. Nothing here comes to a safe point. */
LISP_PRIMITIVE(lisp_p_backtrace)
{
    lisp calls = lisp_cons(LISP_NIL, LISP_NIL), last = calls;

    (void)argc;
    (void)argv;
    for (const lisp *locals = g_call, *next; locals; locals = next) {
        const lisp *code = lisp_as_vector(lisp_as_function(locals[-1])->code)->items;
        unsigned positional = small(code[LISP_CODE_REQUIRED]) + small(code[LISP_CODE_OPTIONAL]), i, keyed = 0;
        lisp shown = lisp_cons(locals[-1], LISP_NIL), end = shown, word;
        uint64_t passed = positional, keys_passed = ~(uint64_t)0;

        if (code[LISP_CODE_KEYS] != LISP_NIL)
            keyed = (unsigned)lisp_length(lisp_as_vector(code[LISP_CODE_KEYS])->header);
        if (code[LISP_CODE_OPTIONAL] != lisp_fixnum(0) || code[LISP_CODE_KEYS] != LISP_NIL) {
            word = locals[positional + (code[LISP_CODE_REST] != LISP_NIL) + keyed];
            if (lisp_is_fixnum(word) && lisp_fixnum_value(word) >= 0) {
                passed = (uint64_t)lisp_fixnum_value(word) & (((uint64_t)1 << PASSED_COUNT) - 1);
                keys_passed = (uint64_t)lisp_fixnum_value(word) >> PASSED_COUNT;
            }
        }
        for (i = 0; i < positional && i < passed && locals[i] != LISP_UNBOUND; i++)
            append(&end, opened(locals, code, i));
        if (code[LISP_CODE_REST] != LISP_NIL) {
            lisp rest = opened(locals, code, positional);

            for (i = 0; i < STACK_SLOTS && lisp_is_cons(rest); i++, rest = lisp_as_cons(rest)->cdr)
                append(&end, lisp_as_cons(rest)->car);
        } else if (code[LISP_CODE_KEYS] != LISP_NIL) {
            const struct lisp_vector *keys = lisp_as_vector(code[LISP_CODE_KEYS]);

            for (i = 0; i < lisp_length(keys->header); i++)
                if (locals[positional + i] != LISP_UNBOUND && (i >= PASSED_KEYS || keys_passed >> i & 1)) {
                    append(&end, keys->items[i]);
                    append(&end, opened(locals, code, positional + i));
                }
        }
        append(&last, shown);
        next = (const lisp *)(uintptr_t)locals[small(code[LISP_CODE_LOCALS])];
        if (next && (next >= locals || next <= g_stack))
            panic("lisp: a call on the value stack says that it came from a call that is not under it");
    }
    return lisp_as_cons(calls)->cdr;
}

/* The calls by their places, for a debugger that looks at their variables
 * (issue #456). A place is where the local variables of a call lie on the
 * value stack, a multiple of eight, which a program holds as a fixnum: the
 * same call as CLARA:BACKTRACE lists in the same order. Each function here
 * takes such a place and looks for it among the calls that the thread is
 * in the middle of, so a place of a call that is over, or of another
 * thread's, is refused and reads or writes nothing. */
static const lisp *call_at(lisp place)
{
    for (const lisp *locals = g_call; locals;) {
        const lisp *code = lisp_as_vector(lisp_as_function(locals[-1])->code)->items;

        if ((lisp)(uintptr_t)locals == place)
            return locals;
        locals = (const lisp *)(uintptr_t)locals[small(code[LISP_CODE_LOCALS])];
    }
    lisp_fail("~S is the place of no call that this thread is in", place);
    return NULL;
}

/* Whether the call at the place FRAME is one that the thread is in the
 * middle of, at or below the innermost call: the debugger's step is over the
 * calls that such a frame makes, and stops once it has returned (issue
 * #740). Calls lie on the value stack above the ones they came from, so the
 * way is down the chain from the innermost, as in CLARA:BACKTRACE. */
static int step_inside(lisp frame)
{
    for (const lisp *locals = g_call; locals;) {
        const lisp *code;

        if ((lisp)(uintptr_t)locals == frame)
            return 1;
        code = lisp_as_vector(lisp_as_function(locals[-1])->code)->items;
        locals = (const lisp *)(uintptr_t)locals[small(code[LISP_CODE_LOCALS])];
    }
    return 0;
}

/* Whether the innermost call is one of the functions that bring a thread
 * back from the debugger: BREAK and %GIVE-UP, and %STEPPED and %INTERRUPTED,
 * which the substrate calls for a step and for Ctrl-C. A step must not stop
 * in these while they return from the debugger by their CONTINUE, or it
 * would step the resume itself and never reach the computation (issue #740).
 * CLARA:BACKTRACE leaves the same functions out (`calls`, lisp/repl.lisp). */
static int step_resuming(void)
{
    lisp fn = g_call ? g_call[-1] : LISP_NIL, sym;

    if (!lisp_is(fn, LISP_FUNCTION))
        return 0;
    sym = lisp_symbol_in(lisp_roots.common_lisp, "BREAK", 0);
    if (sym && lisp_as_symbol(sym)->function == fn)
        return 1;
    sym = lisp_symbol_in(lisp_roots.common_lisp, "%GIVE-UP", 0);
    if (sym && lisp_as_symbol(sym)->function == fn)
        return 1;
    sym = lisp_symbol_in(lisp_roots.clara, "%STEPPED", 0);
    if (sym && lisp_as_symbol(sym)->function == fn)
        return 1;
    sym = lisp_symbol_in(lisp_roots.clara, "%INTERRUPTED", 0);
    if (sym && lisp_as_symbol(sym)->function == fn)
        return 1;
    return 0;
}

/* Does this safe point stop the thread's step (issue #740)? Mode 1 (STEP)
 * stops at the next safe point, whatever the call: so the step goes into a
 * function that the frame calls. Mode 2 (NEXT) stops at the next safe point
 * of the frame g_step_frame, or once that frame has returned, so it goes
 * over the calls that the frame makes. Mode 3 (OUT) stops only once the
 * frame has returned. The safe points are a call of a function in Lisp and
 * a jump backwards, for the machine and for code for the processor alike. */
int lisp_step_here(void)
{
    if (!g_step_mode)
        return 0;
    /* Not while the frame that armed the step is still there: that is the debugger's own, and its CONTINUE
     * passes through safe points of its own (the call of INVOKE-RESTART) before the computation goes on. The
     * step fires once that frame is gone, so after the debugger has left and the computation goes on again. */
    if (step_inside(g_step_from))
        return 0;
    /* Nor while a function that brings the thread back from the debugger returns by its CONTINUE: the step
     * would step the resume itself (issue #740). It fires at the first safe point of the computation after. */
    if (step_resuming())
        return 0;
    switch (g_step_mode) {
    case 1:
        return 1;
    case 2:
        return (lisp)(uintptr_t)g_call == g_step_frame || !step_inside(g_step_frame);
    case 3:
        return !step_inside(g_step_frame);
    }
    return 0;
}

/* (%step mode place): the running thread steps (issue #740). MODE is 0 to
 * step no more, 1 to stop at the next safe point, 2 to stop at the next one
 * of the call at PLACE or above it, and 3 to stop once that call has
 * returned. The frame that calls this is the debugger's own, kept so the
 * step does not fire in it (g_step_from, lisp_step_here). The next safe
 * point is looked at (lisp_attention). */
static void step_out_of(lisp frame);
static void step_out_no_more(void);

LISP_PRIMITIVE(lisp_p_step)
{
    (void)argc;
    step_out_no_more(); /* the step before this one is over: the call that it changed returns as it did */
    g_step_mode = (int)lisp_fixnum_value(argv[0]);
    g_step_frame = argv[1];
    g_step_from = (lisp)(uintptr_t)g_call;
    if (g_step_mode == 3)
        step_out_of(g_step_frame); /* a call of code for the processor says when it returns (issue #759) */
    if (g_step_mode)
        lisp_attention = 1;
    return LISP_NIL;
}

/* (%call-places): the places of the calls, the innermost first. */
LISP_PRIMITIVE(lisp_p_call_places)
{
    lisp places = lisp_cons(LISP_NIL, LISP_NIL), last = places;

    (void)argc;
    (void)argv;
    for (const lisp *locals = g_call; locals;) {
        const lisp *code = lisp_as_vector(lisp_as_function(locals[-1])->code)->items;

        append(&last, (lisp)(uintptr_t)locals);
        locals = (const lisp *)(uintptr_t)locals[small(code[LISP_CODE_LOCALS])];
    }
    return lisp_as_cons(places)->cdr;
}

/* What the compiler wrote down of the variables of a call: a vector with
 * an item for each local variable and then for each value that the
 * function closes over, as far as the last one with a name (name_in,
 * above; LISP_CODE_VARIABLES, lisp.h). */
static lisp names_of(const lisp *locals)
{
    return lisp_as_vector(lisp_as_function(locals[-1])->code)->items[LISP_CODE_VARIABLES];
}

/* (%call-variables place): the variables of that call, each as (name .
 * number), in the order of their numbers: the local variables first, and
 * the values that its function closes over after them. */
LISP_PRIMITIVE(lisp_p_call_variables)
{
    const lisp *locals = call_at(argv[0]);
    lisp found = lisp_cons(LISP_NIL, LISP_NIL), last = found, names;

    (void)argc;
    if (!locals)
        return LISP_NIL;
    names = names_of(locals);
    for (uint64_t i = 0; names != LISP_NIL && i < lisp_length(lisp_as_vector(names)->header); i++) {
        lisp name = name_in(lisp_as_vector(names)->items[i]);

        if (name != LISP_NIL)
            append(&last, lisp_cons(name, lisp_fixnum((int64_t)i)));
    }
    return lisp_as_cons(found)->cdr;
}

/* The word that holds the variable of that number in the call at PLACE:
 * in its local variables, among the values that its function closes over,
 * or in the cell that one of those holds. NULL, with the error made, when
 * there is no such variable, or when WRITING and a function keeps a copy
 * of the value that a write would not reach: the function of the call,
 * or a function that the call makes (issue #727). A variable that is to
 * be kept in a cell, and whose cell is not made yet, is its word as it
 * is (cell_made). */
static lisp *variable_at(lisp place, lisp number, int writing)
{
    const lisp *locals = call_at(place), *code;
    lisp names, name, *word;
    uint64_t i, variables;

    if (!locals)
        return NULL;
    names = names_of(locals);
    if (!lisp_is_fixnum(number) || lisp_fixnum_value(number) < 0 || names == LISP_NIL ||
        (uint64_t)lisp_fixnum_value(number) >= lisp_length(lisp_as_vector(names)->header) ||
        name_in(lisp_as_vector(names)->items[lisp_fixnum_value(number)]) == LISP_NIL) {
        lisp_fail("the call at ~S has no variable of the number ~S", place, number);
        return NULL;
    }
    i = (uint64_t)lisp_fixnum_value(number);
    name = lisp_as_vector(names)->items[i];
    code = lisp_as_vector(lisp_as_function(locals[-1])->code)->items;
    variables = small(code[LISP_CODE_LOCALS]);
    if (i < variables) {
        word = (lisp *)&locals[i];
        if (writing && lisp_is_cons(name) && !in_cell(name)) {
            lisp_fail("~S cannot be set here: a function inside the call can have a copy of it", name_in(name));
            return NULL;
        }
    } else {
        lisp closed = lisp_as_function(locals[-1])->env;

        if (closed == LISP_NIL || i - variables >= lisp_length(lisp_as_vector(closed)->header)) {
            lisp_fail("the call at ~S has no variable of the number ~S", place, number);
            return NULL;
        }
        word = &lisp_as_vector(closed)->items[i - variables];
        if (writing && !in_cell(name)) {
            lisp_fail("~S cannot be set here: the function has a copy of it, and the call that made the function has "
                      "the variable",
                      name_in(name));
            return NULL;
        }
    }
    if (in_cell(name) && lisp_is(*word, LISP_VECTOR) && lisp_length(lisp_as_vector(*word)->header) == 1 &&
        (i >= variables || cell_made(locals, code, (unsigned)i)))
        word = &lisp_as_vector(*word)->items[0];
    return word;
}

/* (%call-variable place number): what that variable holds, and T; or NIL
 * and NIL when it has no value yet, an optional parameter whose default
 * is still to be worked out. */
LISP_PRIMITIVE(lisp_p_call_variable)
{
    lisp *word = variable_at(argv[0], argv[1], 0);

    (void)argc;
    if (!word)
        return LISP_NIL;
    lisp_values.count = 2;
    lisp_values.value[0] = *word == LISP_UNBOUND ? LISP_NIL : *word;
    lisp_values.value[1] = *word == LISP_UNBOUND ? LISP_NIL : lisp_roots.t;
    return lisp_values.value[0];
}

/* (%set-call-variable place number value): the variable holds VALUE from
 * now on, which is returned. */
LISP_PRIMITIVE(lisp_p_set_call_variable)
{
    lisp *word = variable_at(argv[0], argv[1], 1);

    (void)argc;
    if (!word)
        return LISP_NIL;
    *word = argv[2];
    return argv[2];
}

/* Code, looked at before it is made a function: whether the machine can run
 * it without reading or writing where it should not. Says NULL when it is
 * in order and otherwise what is wrong. What is looked at is where every
 * operand points; that the stack is used the way the instructions assume
 * is the compiler's word, which is why the function that makes a function
 * of code is in CLARA.UNSAFE. */
static const char *check(lisp code, unsigned nesting)
{
    const struct lisp_vector *v = lisp_as_vector(code), *instructions, *constants;
    uint64_t count, known, variables, closed, words[] = { LISP_CODE_REQUIRED, LISP_CODE_OPTIONAL, LISP_CODE_LOCALS,
                                                          LISP_CODE_DEPTH, LISP_CODE_CLOSED };
    uint64_t parameters;

    if (nesting == NESTED)
        return "its functions are nested too deep";
    if (!lisp_is(code, LISP_VECTOR) || lisp_length(v->header) != LISP_CODE_ITEMS)
        return "it is not a vector of the items that code has";
    if (!lisp_is(v->items[LISP_CODE_INSTRUCTIONS], LISP_VECTOR) || !lisp_is(v->items[LISP_CODE_CONSTANTS], LISP_VECTOR))
        return "its instructions or its constants are not a vector";
    if (!lisp_is_symbol(v->items[LISP_CODE_NAME]) && !lisp_setf_symbol(v->items[LISP_CODE_NAME], 0))
        return "its name is not a symbol or (SETF symbol)";
    for (unsigned i = 0; i < sizeof words / sizeof words[0]; i++)
        if (!lisp_is_fixnum(v->items[words[i]]) || v->items[words[i]] > lisp_fixnum(SMALL))
            return "it has a count that is not a small number";
    instructions = lisp_as_vector(v->items[LISP_CODE_INSTRUCTIONS]);
    constants = lisp_as_vector(v->items[LISP_CODE_CONSTANTS]);
    count = lisp_length(instructions->header);
    known = lisp_length(constants->header);
    variables = small(v->items[LISP_CODE_LOCALS]);
    closed = small(v->items[LISP_CODE_CLOSED]);
    parameters = small(v->items[LISP_CODE_REQUIRED]) + small(v->items[LISP_CODE_OPTIONAL]) +
                 (v->items[LISP_CODE_REST] != LISP_NIL);
    if (v->items[LISP_CODE_KEYS] != LISP_NIL) {
        const struct lisp_vector *keys = lisp_as_vector(v->items[LISP_CODE_KEYS]);

        if (!lisp_is(v->items[LISP_CODE_KEYS], LISP_VECTOR))
            return "its keywords are not a vector";
        for (uint64_t i = 0; i < lisp_length(keys->header); i++)
            if (!lisp_is_symbol(keys->items[i]))
                return "one of its keywords is not a symbol";
        parameters += lisp_length(keys->header);
    }
    if (v->items[LISP_CODE_OPTIONAL] != lisp_fixnum(0) || v->items[LISP_CODE_KEYS] != LISP_NIL)
        parameters++; /* the word that says which of them a call passed (arguments, above) */
    if (parameters > variables)
        return "it has more parameters than local variables";
    if (v->items[LISP_CODE_VARIABLES] != LISP_NIL) {
        const struct lisp_vector *names = lisp_as_vector(v->items[LISP_CODE_VARIABLES]);

        /* What reads a variable by its number looks at where it is as well (variable_at), so a vector of
         * another length does no harm. */
        if (!lisp_is(v->items[LISP_CODE_VARIABLES], LISP_VECTOR))
            return "the names of its variables are not a vector";
        for (uint64_t i = 0; i < lisp_length(names->header); i++) {
            lisp name = names->items[i];

            if (lisp_is_cons(name) ? !lisp_is_symbol(lisp_as_cons(name)->car) : !lisp_is_symbol(name))
                return "one of the names of its variables is not a symbol";
        }
    }
    if (!count || count > 0xffffff || known > 0xffffff)
        return "it has no instructions, or too many of them or of constants";
    for (uint64_t pc = 0; pc < count; pc++) {
        uint64_t word = (uint64_t)lisp_fixnum_value(instructions->items[pc]), operand[2] = { word >> 8 & 0xffffff, word >> 32 };
        uint8_t kinds[2];

        if (!lisp_is_fixnum(instructions->items[pc]) || (int64_t)instructions->items[pc] < 0 || (word & 0xff) >= OPERATIONS)
            return "one of its instructions is none that the machine has";
        kinds[0] = operations[word & 0xff].a;
        kinds[1] = operations[word & 0xff].b;
        for (unsigned i = 0; i < 2; i++) {
            uint64_t x = operand[i];
            lisp c = x < known ? constants->items[x] : 0;

            switch (kinds[i]) {
            case CONSTANT:
            case SYMBOL:
            case CLAUSES:
            case CODE:
                if (x >= known)
                    return "an instruction names a constant that is not there";
                if (kinds[i] == SYMBOL && !lisp_is_symbol(c))
                    return "an instruction wants a symbol, and its constant is not one";
                if (kinds[i] == CODE) {
                    const char *wrong = check(c, nesting + 1);

                    if (wrong)
                        return wrong;
                    if (lisp_as_vector(c)->items[LISP_CODE_CLOSED] != lisp_fixnum((int64_t)operand[1]))
                        return "a function inside it is not given the values that it closes over";
                }
                for (; kinds[i] == CLAUSES && c != LISP_NIL; c = lisp_as_cons(c)->cdr)
                    if (!lisp_is_cons(c) || !lisp_is_cons(lisp_as_cons(c)->car) ||
                        !lisp_is_fixnum(lisp_as_cons(lisp_as_cons(c)->car)->cdr))
                        return "the clauses of a HANDLER-CASE are not a list of types with their places";
                break;
            case LOCAL:
                if (x >= variables)
                    return "an instruction names a local variable that is not there";
                break;
            case CLOSED:
                if (x >= closed)
                    return "an instruction names a closed-over value that is not there";
                break;
            case TARGET:
                if (x >= count)
                    return "an instruction jumps past the end";
                break;
            case KIND:
                if (x >= sizeof failures / sizeof failures[0])
                    return "an instruction fails in a way that there is no type for";
                break;
            }
        }
        if ((word & 0xff) == OP_DISPATCH && pc + operand[0] >= count)
            return "an instruction jumps past the end";
        if (pc + 1 == count && (word & 0xff) != OP_RETURN && (word & 0xff) != OP_RETURN_ONE && (word & 0xff) != OP_JUMP &&
            (word & 0xff) != OP_FAIL && (word & 0xff) != OP_RETURN_TO && (word & 0xff) != OP_GO_TO && (word & 0xff) != OP_THROW)
            return "its last instruction lets the machine run on past the end";
    }
    return NULL;
}

/* (clara.unsafe:make-compiled-function code): a function of code that the
 * compiler made, which closes over nothing. */
LISP_PRIMITIVE(lisp_p_make_compiled_function)
{
    const char *wrong = check(argv[0], 0);

    (void)argc;
    if (!wrong && lisp_as_vector(argv[0])->items[LISP_CODE_CLOSED] != lisp_fixnum(0))
        wrong = "it closes over values, and here are none";
    if (wrong)
        return lisp_fail("the machine cannot run that code: ~Z", wrong);
    if (g_watch_made) {
        g_watched_native = g_watch_made; /* the self-test: what is made here is about to be run */
        lisp_attention = 1;
    }
    return make_function(LISP_COMPILED, lisp_as_vector(argv[0])->items[LISP_CODE_NAME], argv[0], LISP_NIL);
}

/* (clara.unsafe:compiled-function-code function): the code of a compiled
 * function, for whoever lists it, or NIL for a function of another kind. */
LISP_PRIMITIVE(lisp_p_compiled_function_code)
{
    (void)argc;
    if (!lisp_is(argv[0], LISP_FUNCTION))
        return lisp_wants("a function", "FUNCTION", argv[0]);
    return lisp_function_kind(argv[0]) == LISP_COMPILED ? lisp_as_function(argv[0])->code : LISP_NIL;
}

/* (compiled-function-p object): a function that the evaluator does not
 * walk the forms of, one in C or one that the compiler made. */
LISP_PRIMITIVE(lisp_p_compiled_function_p)
{
    (void)argc;
    return lisp_is(argv[0], LISP_FUNCTION) &&
                   (lisp_function_kind(argv[0]) == LISP_COMPILED || lisp_function_kind(argv[0]) == LISP_PRIMITIVE)
               ? lisp_roots.t
               : LISP_NIL;
}

/* (function-lambda-expression function): the LAMBDA form that a function
 * of the evaluator's was made of, or NIL for any other; whether it was
 * made where variables or local functions were in sight, which it holds on
 * to; and its name. The form is the function's own, not a copy. */
LISP_PRIMITIVE(lisp_p_function_lambda_expression)
{
    const struct lisp_function *f = lisp_as_function(argv[0]);
    int walked;

    (void)argc;
    if (!lisp_is(argv[0], LISP_FUNCTION) || lisp_function_kind(argv[0]) == LISP_SPECIAL_OPERATOR)
        return lisp_wants("a function", lisp_is(argv[0], LISP_FUNCTION) ? NULL : "FUNCTION", argv[0]);
    walked = lisp_function_kind(argv[0]) == LISP_CLOSURE;
    lisp_values.count = 3;
    lisp_values.value[0] = walked ? lisp_cons(S.lambda, f->code) : LISP_NIL;
    lisp_values.value[1] = walked ? (f->env != LISP_NIL ? lisp_roots.t : LISP_NIL)
                                  : lisp_function_kind(argv[0]) == LISP_COMPILED && f->env != LISP_NIL ? lisp_roots.t
                                                                                                       : LISP_NIL;
    lisp_values.value[2] = f->name;
    return lisp_values.value[0];
}

/* (clara:variable-kind symbol): :CONSTANT for a symbol whose value cannot
 * be changed, :SPECIAL for one that DEFVAR and its kin have made a special
 * variable, and NIL for any other, which is what a compiler has to know of
 * a name before it binds it. */
LISP_PRIMITIVE(lisp_p_variable_kind)
{
    (void)argc;
    if (!lisp_is_symbol(argv[0]))
        return lisp_wants("a symbol", "SYMBOL", argv[0]);
    if (constant(argv[0]))
        return lisp_symbol_in(lisp_roots.keyword, "CONSTANT", 1);
    return special(argv[0]) ? lisp_symbol_in(lisp_roots.keyword, "SPECIAL", 1) : LISP_NIL;
}

/* Leaving a call at the debugger (issue #458). These come last in the
 * file, so that the functions above stay where they were in the kernel. */

/* The debugger's exit has come to the call that it leaves (issue #458):
 * what the call made and bound is undone, and it is no longer the
 * innermost call (g_call). BASE is the word under its local variables,
 * the top of the value stack when the call began. The values of the exit
 * are the call's values, in lisp_values; or the function is called again,
 * where the call was, and its values are the call's. */
static __attribute__((noinline, cold)) lisp arrived(lisp *base)
{
    lisp again = lisp_as_cons(g_unwind.tag)->cdr, value;
    unsigned argc = 0;

    g_unwind.to = 0;
    g_unwind.tag = LISP_NIL;
    if (again == LISP_NIL)
        return lisp_values.count ? lisp_values.value[0] : LISP_NIL;
    g_sp = base;
    for (; lisp_is_cons(again); again = lisp_as_cons(again)->cdr) {
        if (g_sp >= g_stack + STACK_SLOTS) {
            g_sp = base;
            return stack_is_full();
        }
        *g_sp++ = lisp_as_cons(again)->car;
        argc++;
    }
    value = lisp_apply(base[0], argc - 1, base + 1);
    g_sp = base;
    return value;
}

/* The machine leaves a call on the way of the debugger's exit, with its
 * records retired, and none took the exit: the call ends as at the end of
 * machine (below), and when the exit is for this call, it is over here.
 * Out of line, so that the machine's own loop stays as it was. */
static __attribute__((noinline, cold)) lisp left(lisp *base, unsigned bound)
{
    lisp *locals = base + 1;
    const lisp *code = lisp_as_vector(lisp_as_function(base[0])->code)->items;

    unbind(bound);
    g_call = (lisp *)(uintptr_t)locals[small(code[LISP_CODE_LOCALS])];
    g_sp = base;
    return lisp_as_cons(g_unwind.tag)->car == (lisp)(uintptr_t)locals ? arrived(base) : LISP_NIL;
}

/* Code for the processor comes to where its call ends on the way of an
 * exit (NATIVE_LEAVE, machine.h), with the records of the call retired
 * and its bindings undone. Is it the debugger's exit for this call? Then
 * the exit is over there, and this says the first value of the call: the
 * code returns it. Otherwise NIL, as before, and the exit goes on. The
 * code takes the value stack back to the call's beginning itself. */
uint64_t lisp_native_leave(lisp *locals)
{
    const lisp *code;

    if (g_unwind.to != LEAVING || lisp_as_cons(g_unwind.tag)->car != (lisp)(uintptr_t)locals)
        return LISP_NIL;
    code = lisp_as_vector(lisp_as_function(locals[-1])->code)->items;
    g_call = (lisp *)(uintptr_t)locals[small(code[LISP_CODE_LOCALS])];
    return arrived(locals - 1);
}

/* (%leave-call place values again): the debugger leaves the call at
 * PLACE (issue #458). The exit undoes what the calls inside it made and
 * bound, as any exit does, and the call returns VALUES, a list. When AGAIN
 * is a list of a function and arguments, the function is called with them
 * where the call was, and the call returns what that returns. Returns NIL,
 * with the exit under way. */
LISP_PRIMITIVE(lisp_p_leave_call)
{
    unsigned n = 0;

    (void)argc;
    if (!call_at(argv[0]))
        return LISP_NIL;
    for (lisp v = argv[1]; lisp_is_cons(v); v = lisp_as_cons(v)->cdr)
        if (++n > LISP_VALUES_MAX)
            return lisp_fail("a call returns ~A values at most", lisp_fixnum(LISP_VALUES_MAX));
    if (argv[2] != LISP_NIL && !lisp_is_cons(argv[2]))
        return lisp_fail("~S is no list of a function and its arguments", argv[2]);
    n = 0;
    for (lisp v = argv[1]; lisp_is_cons(v); v = lisp_as_cons(v)->cdr)
        lisp_values.value[n++] = lisp_as_cons(v)->car;
    g_unwind.tag = lisp_cons(argv[0], argv[2]);
    g_unwind.to = LEAVING;
    lisp_values.count = n;
    return LISP_NIL;
}

/* The step out of a call of code for the processor (issue #759).
 *
 * Such a call returns through its own code and tells nobody. A test there
 * costs each plain return 7%, so there is none. The debugger changes one
 * word in its place: the return address that the call keeps on the
 * processor's stack. The call then returns to lisp_native_out (entry.S),
 * which comes to lisp_native_returned below. No other call pays for this.
 *
 * return_slot finds the word. C enters code for the processor in one place,
 * lisp_native_enter, which keeps a record of each entry at the top of the
 * processor's stack (struct lisp_entry, lisp.h). The call that C entered
 * lies right below the record. A call that this code makes itself lies
 * right below its caller. Each call keeps NATIVE_FRAME bytes there
 * (machine.h), and among them the local variables of its caller. The call
 * that C entered keeps its own, which lisp_native_enter gave it. So the way
 * from a call to the call that C entered counts the calls between the two,
 * and the count says where the word lies.
 *
 * FRAME is the place of the call. *CALLER becomes the call that made it.
 * NULL: the machine runs the call, or the words on the stack are not the
 * words of such a call. Then nothing changes, and the step stops at the
 * next safe point in the caller, with no values. */
static const lisp *entered_call(const struct lisp_entry *entry)
{
    return *(const lisp *const *)((uintptr_t)entry - NATIVE_FRAME + NATIVE_CALLER);
}

static __attribute__((noinline, cold)) uint64_t *return_slot(const lisp *frame, lisp **caller)
{
    const struct lisp_entry *entry = lisp_machine.entered;
    const lisp *entered;
    const lisp *locals = frame, *code;
    const struct lisp_function *fn;
    const struct lisp_native *native;
    uint64_t *slot, kept;
    unsigned depth = 0;

    /* The entry that the call came from is the newest one at the call or under it on the value stack. */
    while (entry && entered_call(entry) > frame)
        entry = entry->outer;
    if (!entry)
        return NULL;
    entered = entered_call(entry);
    /* From the call to the call that C entered: other code for the processor made each call on the way. */
    for (;; depth++) {
        if (!locals || locals < entered || !lisp_is(locals[-1], LISP_FUNCTION))
            return NULL;
        fn = lisp_as_function(locals[-1]);
        if (!fn->entry)
            return NULL; /* the machine runs this call */
        if (locals == entered)
            break;
        code = lisp_as_vector(fn->code)->items;
        locals = (const lisp *)(uintptr_t)locals[small(code[LISP_CODE_LOCALS])];
    }
    slot = (uint64_t *)((uintptr_t)entry - NATIVE_FRAME * (depth + 1) + NATIVE_RETURN);
    kept = *(const uint64_t *)((uintptr_t)entry - NATIVE_FRAME * (depth + 1) + NATIVE_CALLER);
    code = lisp_as_vector(lisp_as_function(frame[-1])->code)->items;
    *caller = (lisp *)(uintptr_t)frame[small(code[LISP_CODE_LOCALS])];
    /* The words of the call say the same, or nothing is written. The call that C entered returns into
     * lisp_native_enter, which gave it its own local variables for the caller's. Each other call returns
     * into the code of its caller and keeps the local variables of that caller. */
    if (!depth)
        return *slot == (uint64_t)(uintptr_t)lisp_native_entered && kept == (uint64_t)(uintptr_t)frame ? slot : NULL;
    if (kept != (uint64_t)(uintptr_t)*caller)
        return NULL;
    code = lisp_as_vector(lisp_as_function((*caller)[-1])->code)->items;
    if (!lisp_is(code[LISP_CODE_NATIVE], LISP_NATIVE))
        return NULL;
    native = lisp_as_native(code[LISP_CODE_NATIVE]);
    if (*slot < (uint64_t)native->address || *slot >= (uint64_t)native->address + small(native->bytes))
        return NULL;
    return slot;
}

/* The debugger steps out of the call at the place FRAME (lisp_p_step): when
 * that call is code for the processor, it returns to lisp_native_out. */
static __attribute__((noinline, cold)) void step_out_of(lisp frame)
{
    lisp *caller = NULL;
    uint64_t *slot = step_inside(frame) ? return_slot((const lisp *)(uintptr_t)frame, &caller) : NULL;

    if (!slot)
        return;
    g_out.slot = slot;
    g_out.to = *slot;
    g_out.caller = caller;
    *slot = (uint64_t)(uintptr_t)lisp_native_out;
}

/* A new step begins, or none: the call that the step before it changed
 * returns as it did before. That call is still there, because it has not
 * come to lisp_native_returned. */
static __attribute__((noinline, cold)) void step_out_no_more(void)
{
    if (g_out.slot)
        *g_out.slot = g_out.to;
    g_out.slot = NULL;
}

/* From lisp_native_out (entry.S): the call that the debugger stepped out of
 * has returned. *VALUE is its first value, and lisp_values has the count and
 * the other values. The debugger has the thread again, in the caller, and
 * shows the values, as it does for a call of the machine (`leave:` above,
 * issue #755). An exit that passes through the call comes here too, and
 * returns no values: the step then stops at the next safe point, as before.
 * Says where the call returns to. */
__attribute__((noinline, cold)) uint64_t lisp_native_returned(lisp *value)
{
    uint64_t to = g_out.to;

    g_out.slot = NULL;
    /* The call that C entered has returned, so the record of that entry is over: the words below it are
     * the words of no call now, and the debugger must not read them (return_slot). lisp_native_enter
     * lets go of the record again after this, which changes nothing. */
    if (to == (uint64_t)(uintptr_t)lisp_native_entered)
        lisp_machine.entered = lisp_machine.entered->outer;
    if (g_step_mode == 3 && !g_unwind.to && !g_cleaning) {
        g_call = g_out.caller;
        g_step_mode = 0;
        if (lisp_step_out(*value) == 0)
            *value = LISP_NIL; /* a restart led to an exit, which is under way */
    }
    return to;
}
