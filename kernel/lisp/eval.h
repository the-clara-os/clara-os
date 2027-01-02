/* What the evaluator keeps for the thread that is running, for the two
 * files that run Lisp: eval.c, which walks the forms as the reader made
 * them, and vm.c, which runs what the compiler made of them. Nothing else
 * includes this: the rest of the runtime has lisp.h.
 *
 * Both keep what they hold on the value stack, bind special variables on
 * the stack of bindings, and leave by returning: whichever of them is on
 * the way of a non-local exit sees g_unwind.to, undoes what it did, and
 * returns in turn. So a function of either kind can call one of the other,
 * and an exit, a condition or a THROW passes through both. */
#pragma once
#include "lisp.h"
#include "machine.h"

enum {
    STACK_SLOTS = 65536,   /* of the value stack */
    STACK_RESERVE = 4096,  /* past its end, a reserve for a handler of a stack that is full (issue #434) */
    STACK_SPARE = 64,      /* past that, for the pushes that are not checked: a few between two checks */
    BINDINGS = 8192,       /* special variables bound at one time */
};

/* What g_unwind.to is when it is not a frame of the evaluator's or a tag of
 * compiled code's: immediates, like LISP_UNBOUND. */
#define THROWING 0x17ULL
#define FAILING  0x1fULL /* a condition that no HANDLER-CASE takes, on its way to the top level */
#define HANDLING 0x27ULL /* a condition on its way to the HANDLER-CASE that takes it */
#define STOPPING 0x2fULL /* the thread was told to stop: all the way out, past every handler */
#define SIGNALLING 0x37ULL /* a condition that a handler of HANDLER-BIND is to be called for, or INVOKE-DEBUGGER,
                              before anything is left: lisp_handle makes one of the others of it (eval.c) */
#define LEAVING 0x3fULL    /* the debugger leaves a call (issue #458): g_unwind.tag is (place . again), the place of
                              the call's local variables, and NIL or the function and the arguments to call again.
                              Only that call takes it, and no record but the cleanup of UNWIND-PROTECT (vm.c) */

struct binding {
    lisp symbol, value; /* a special variable, and the value it had before it was bound */
};

/* A HANDLER-CASE that is being evaluated. The evaluator has one in a
 * variable of the C function that evaluates the form, and compiled code
 * has one in two words of the value stack: both are in this list, the
 * innermost first. */
struct handler {
    struct handler *outer;
    lisp clauses; /* each begins with the type it is for: (type ([variable]) form...) to the evaluator, (type . n) in
                     compiled code */
};

/* The exit that is under way is a struct unwind, which lisp.h has: code
 * for the processor looks at it too. */

/* A CATCH that is waiting, in the same two ways as a handler. */
struct catch {
    struct catch *outer;
    lisp *tag; /* on the value stack */
};

/* Three of these are words of lisp_machine, where code for the processor
 * finds them (lisp.h). */
#define g_sp     lisp_machine.sp
#define g_bound  lisp_machine.bound
#define g_unwind lisp_machine.unwind
extern lisp *g_stack; /* STACK_SLOTS + STACK_SPARE words: the running thread's */
extern struct handler *g_handlers;
extern struct catch *g_catches;
extern unsigned g_cleaning; /* the cleanups of UNWIND-PROTECT that the thread is in the middle of: none is cut short */
extern const struct lisp_primitive *g_primitive; /* the function in C that was called last: an error names it */

/* The calls of compiled functions that the thread is in the middle of, the
 * innermost first: where its local variables are, or NULL when it is in
 * none. A call is so many words of the value stack, one after the other:
 * the function; its local variables, the parameters first; the local
 * variables of the call that it came from, or 0 (this is how the calls are
 * followed, for whoever asks what led to where the thread is, vm.c); the
 * two words of LISP_NATIVE_HIDDEN, when the processor runs it and it has
 * them; and what its instructions push.
 *
 * It is right whenever C runs. Code for the processor does not keep it: a
 * function of that kind that is called by another puts the caller's local
 * variables into its own call by itself, from the register that has them,
 * and whichever function in C such code calls is told whose call it is,
 * unless it is one that calls nothing and only makes an object. Whatever
 * makes a call in C puts back what was here when the call is over. */
extern lisp *g_call;

/* The debugger steps from one safe point to the next (issue #740). A thread
 * that steps asks for attention (lisp_attention), and the next safe point of
 * the kind it wants comes back to the debugger. g_step_mode is 0 for a thread
 * that does not step, 1 to stop at the next safe point (STEP, into a call), 2
 * to stop at the next one of the frame g_step_frame or above it (NEXT, over the
 * calls), and 3 to stop once that frame has returned (OUT). g_step_frame is the
 * place of that frame, the same fixnum that CLARA:BACKTRACE's places are, and
 * means nothing for mode 1. Both are a thread's own: lisp_evaluator keeps them. */
extern int g_step_mode;
extern lisp g_step_frame;
extern lisp g_step_from; /* the frame from which the step was armed: the debugger's own, which the step does
                            not fire in. The step fires once that frame is gone, so after the debugger has
                            left by its CONTINUE and the computation goes on. */
int lisp_step_here(void); /* vm.c: does the current safe point stop the step? */
int lisp_step_out(lisp value); /* the frame of a step out returned VALUE first: the debugger shows its values
                                  (issue #755) */

/* A step out of a call of code for the processor (issue #759). Such a call
 * returns through its own code, with no look by the machine. So the debugger
 * writes the address of lisp_native_out (entry.S) over the return address
 * that the call keeps on the processor's stack (lisp_p_step, vm.c). SLOT is
 * the word that it changed, or NULL when it changed none. TO is the address
 * that the word had. CALLER is the call that made the call, which is the
 * innermost again once the call has returned. All three are a thread's own:
 * lisp_evaluator keeps them. */
struct lisp_out {
    uint64_t *slot;
    uint64_t to;
    lisp *caller;
};
extern struct lisp_out g_out;

/* Symbols the evaluator knows by sight: all in COMMON-LISP or KEYWORD, so
 * the packages hold them. */
struct known {
    lisp lambda, declare, special, optional, rest, body, key, allow_other_keys, aux, whole, environment;
    lisp execute, eval, allow, no_error, condition, destructuring_bind, compiler, setf, setf_symbol, setf_of;
    lisp handlers, restarts, debugger_hook, invoke_debugger, storage_condition, or, and, not;
    lisp break_on_signals, break_on_signal; /* *BREAK-ON-SIGNALS* and the function that looks at it */
    lisp macro, symbol_macro, an_environment, structure; /* :MACRO, :SYMBOL-MACRO, and the names %ENVIRONMENT and
                                                            %STRUCTURE: what an environment is made of */
    lisp global_symbol_macro;                            /* %SYMBOL-MACRO, under which a name of DEFINE-SYMBOL-MACRO's
                                                            keeps its form */
    lisp macroexpand_hook, funcall, hooked_expansion;    /* *MACROEXPAND-HOOK*, FUNCALL and %HOOKED-EXPANSION */
    lisp unknown_declaration;                            /* %UNKNOWN-DECLARATION, which warns of one (issue #623) */
    lisp defined_text, variable;                         /* %DEFINED-TEXT, which keeps the text of a definition, and
                                                            VARIABLE, the kind of three of them (issue #569) */
    lisp traced, retraced;                               /* %TRACED, the names that TRACE watches, and %RETRACED,
                                                            which keeps the trace of one at its DEFUN (issue #577) */
    lisp own_place;                                      /* %OWN-PLACE-P: a place that SETF writes in a way of its
                                                            own, and no function (SETF name) (issue #277) */
};
extern struct known S;

int  attend(void);                          /* the safe point, when there is something to look at */
void bind_special(lisp symbol, lisp value);
void unbind(unsigned to);                   /* back to that many bindings */
lisp make_function(enum lisp_function_kind kind, lisp name, lisp code, lisp env);
lisp property(lisp symbol, lisp indicator); /* what a symbol has under an indicator on its property list, or NIL */
int  clause_type(lisp type);                /* can a clause of HANDLER-CASE be for that? 0 with the error under way */
lisp unbound_variable(lisp symbol);         /* the errors that a program can tell apart: each returns NIL */
lisp undefined_function(lisp symbol);
lisp program_error(const char *control, ...);
lisp is_symbol_macro(lisp symbol);
lisp control_error(const char *control, ...);
lisp stack_is_full(void);
lisp lisp_handle(void);                     /* g_unwind.to is SIGNALLING: the handlers are called. Returns NIL */
void lisp_exit_over(lisp condition);        /* a HANDLER-CASE or a top level has it: after a full heap, collect */

/* The values of the form that was evaluated last, all in lisp_values: with
 * one value, only the count is sure to be there until this is called. */
static inline void settle(lisp value)
{
    if (lisp_values.count == 1)
        lisp_values.value[0] = value;
}

static inline int special(lisp symbol)
{
    return lisp_symbol_flags(symbol) & LISP_SPECIAL;
}

static inline int constant(lisp symbol)
{
    return lisp_symbol_flags(symbol) & LISP_CONSTANT;
}

/* A name that DEFINE-SYMBOL-MACRO gave a form. It is never special. */
static inline int symbol_macro(lisp symbol)
{
    return lisp_symbol_flags(symbol) & LISP_SYMBOL_MACRO;
}

/* A safe point: every object that the thread holds is where the collector
 * finds it. Says 0 when an exit is under way and the evaluation is not to
 * go on. Most of the time nobody wants anything of the thread, and this is
 * a look at a word and no call. */
static inline int safe_point(void)
{
    return __builtin_expect(lisp_attention, 0) ? attend() : !g_unwind.to;
}

/* vm.c: compiled code, called. The arguments are on the value stack. */
lisp lisp_call_compiled(lisp function, unsigned argc, lisp *argv);

/* A call of code for the processor keeps so many words between its local
 * variables, with the word after them that says where the call came from
 * (g_call, above), and its stack, when its instructions make records or
 * bind special variables: the innermost record in force, and how many
 * special variables were bound when it began. The machine of vm.c has both
 * in variables of its own. */
#define LISP_NATIVE_HIDDEN 2

/* vm.c: what code for the processor calls, by way of lisp_machine. Each
 * says 0 for "go on", or the address in that code to go on at. */
uint64_t lisp_native_step(lisp *locals, uint64_t word);    /* one instruction of the machine's, done by the machine */
uint64_t lisp_native_unwinding(lisp *locals);              /* an exit is under way: which record takes it, if any */
uint64_t lisp_native_safe_point(lisp *locals);             /* there is something to look at */
uint64_t lisp_native_arguments(lisp function, uint64_t argc, lisp *caller); /* the arguments are not simply the
                                                              parameters; CALLER is the call that this one is made in */
uint64_t lisp_native_finish(lisp *locals);                 /* the function returns with records in force, or bindings */
uint64_t lisp_native_stack_full(void);
uint64_t lisp_native_leave(lisp *locals);                  /* the call ends on the way of an exit: is the exit for
                                                              it? Its first value then, or NIL */
lisp     lisp_native_cell(lisp value);                     /* the three that make an object: a cell, */
lisp     lisp_native_closure(lisp code, uint64_t count, const lisp *top); /* a function that closes over values, */
                                                           /* and lisp_cons */
lisp     lisp_native_slow_call(uint64_t argc, lisp *locals); /* from lisp_native_call: any call that it cannot do alone */

/* arch/<arch>/entry.S: the way into code for the processor from C, and the
 * way that such code calls a function. */
lisp lisp_native_enter(const void *code, lisp *locals, lisp function, struct lisp_machine *machine, lisp nil);
void lisp_native_call(void);
void lisp_native_entered(void);            /* no function: the place in lisp_native_enter that the entered call
                                              returns to */
void lisp_native_out(void);                /* no function in C either: a call that the debugger steps out of returns
                                              here (issue #759) */
uint64_t lisp_native_returned(lisp *value); /* vm.c, from lisp_native_out: the call has returned VALUE. Says where
                                              the call returns to */
