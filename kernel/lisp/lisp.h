/* The Lisp runtime: what a Lisp object is, and the substrate's part in
 * making, reading, printing and evaluating one.
 *
 * A Lisp value is one 64-bit word, and its lowest bits say what it is:
 *
 *   ...0   a fixnum: the integer is the other 63 bits
 *   .001   a cons
 *   .011   a symbol
 *   .101   any other object in the heap, whose first word says which
 *   .111   an immediate: a character, a single float, or a marker
 *
 * The three in the middle are addresses in the heap (heap.c), which are
 * multiples of 8, with the tag added. A number is an integer or a float. An
 * integer that 63 bits do not hold is an object in the heap, a bignum, as
 * long as it has to be (integer.c). A single float is the 32 bits that
 * IEEE 754 gives it, in the upper half of its word, and lies nowhere, like
 * a character; a double float has 64 and is an object in the heap (float.c
 * does the sums of both). Every object in the heap begins with
 * a header word, conses included: its type in the lowest byte, a byte that
 * the collector marks in, and a length in the other 48 bits, the characters
 * of a string or the items of a vector. With a header on everything the
 * heap can be walked from one end to the other, which is what the
 * collector's sweep does, and what is done with a heap that was saved
 * (image.c); the price is a third word in every cons.
 *
 * NIL is the symbol at the very start of the heap, so its word is a
 * constant, and the empty list is that same word. */
#pragma once
#include "kernel.h"

typedef uint64_t lisp;

#define LISP_TAG_MASK      7ULL
#define LISP_TAG_CONS      1ULL
#define LISP_TAG_SYMBOL    3ULL
#define LISP_TAG_OBJECT    5ULL
#define LISP_TAG_IMMEDIATE 7ULL

#define LISP_CHARACTER 0x07ULL /* the lowest byte of a character; its code point is in the bits above */
#define LISP_SINGLE    0x87ULL /* the lowest byte of a single float; its bits are the upper half of the word */
#define LISP_UNBOUND   0x0fULL /* in a symbol's value or function: there is none */
#define LISP_FREED     0x00007deaddeaddedULL /* what the collector fills freed memory with: as a value, the
                                                address of an object where nothing is mapped */
#define LISP_NIL       (VM_HEAP_BASE | LISP_TAG_SYMBOL)

#define LISP_FIXNUM_MAX (((int64_t)1 << 62) - 1) /* and the least is -LISP_FIXNUM_MAX - 1 */
#define LISP_CODE_LIMIT 0x110000u                /* characters are Unicode code points */

/* What the first word of an object in the heap says it is. Zero is not a
 * type, so memory that was never an object does not pass for one. */
enum lisp_type {
    LISP_CONS = 1,
    LISP_SYMBOL,
    LISP_STRING,
    LISP_VECTOR,
    LISP_PACKAGE,
    LISP_FUNCTION,
    LISP_STRUCTURE,
    LISP_CONDITION,
    LISP_THREAD,
    LISP_LOCK,
    LISP_EVENT,
    LISP_NATIVE, /* code for the processor, which lies outside the heap: this is what holds on to it (native.c) */
    LISP_DOUBLE, /* a double float */
    LISP_BIGNUM, /* an integer that is no fixnum */
    LISP_RATIO,  /* one integer over another */
    LISP_COMPLEX, /* a number with a real part and an imaginary one */
    LISP_FREE, /* no object: memory that the collector found unused, as long as its length says */
    LISP_TYPES
};

struct lisp_cons {
    lisp header, car, cdr;
};

/* A symbol has no length, and keeps its flags where the length would be. */
#define LISP_SPECIAL  1u /* every binding of it is dynamic: DEFVAR and its kin said so */
#define LISP_CONSTANT 2u /* its value cannot be changed: T, NIL, the keywords, DEFCONSTANT */
#define LISP_SYMBOL_MACRO 4u /* it stands for a form wherever nothing binds it: DEFINE-SYMBOL-MACRO */
#define LISP_DECLARATION 8u /* a declaration of this name is passed over without a word: one of the standard's, the
                               name of a type, one that PROCLAIM made a declaration, or one that was warned of */

struct lisp_symbol {
    lisp header;
    lisp name;     /* a string */
    lisp package;  /* the one it lives in, or NIL */
    lisp value;    /* LISP_UNBOUND until it has one */
    lisp function; /* the same; otherwise a function, whatever its kind */
    lisp plist;
};

struct lisp_string {
    lisp header;      /* the length is in characters */
    uint32_t chars[]; /* code points, two to a word */
};

struct lisp_vector {
    lisp header;
    lisp items[];
};

struct lisp_package {
    lisp header;
    lisp name;      /* a string */
    lisp nicknames; /* a list of strings */
    lisp uses;      /* a list of packages: their external symbols can be had here by name */
    lisp internal;  /* its own symbols, in two tables (symbol.c): the ones it keeps */
    lisp external;  /* and the ones it offers to the packages that use it */
    lisp shadowing; /* a list of its own symbols that SHADOW or SHADOWING-IMPORT put there: each hides the
                       symbols of its name that the package would take from the packages it uses */
};

/* Whatever can be the function of a symbol. Which of the five it is sits
 * where the length would be. */
enum lisp_function_kind {
    LISP_PRIMITIVE, /* a function written in C: code is its place in lisp_primitives */
    LISP_SPECIAL_OPERATOR, /* IF, LET and the like: code is its place in the evaluator's table */
    LISP_CLOSURE,   /* a function written in Lisp: code is (lambda-list . body) */
    LISP_MACRO,     /* the same, called with the subforms of a form to make the form to evaluate instead; or, made by
                       compiled code, code is a function that is given the form itself */
    LISP_COMPILED,  /* a function written in Lisp that the compiler has been over: code is what it made (vm.c) */
};

/* The functions that the heap holds, counted (lisp_heap_functions). */
struct lisp_functions {
    uint64_t in_c;     /* functions in C, and the special forms */
    uint64_t compiled; /* functions that the machine runs the code of, */
    uint64_t macros;   /* and macros whose function is one of those */
    uint64_t walked;   /* functions and macros whose forms the evaluator walks */
    uint64_t native;   /* of the compiled ones, those that the processor runs the code of itself */
};

struct lisp_function {
    lisp header;
    lisp name; /* a symbol, (SETF symbol) for a function that SETF writes with, or NIL for a LAMBDA */
    lisp code; /* a fixnum for the two kinds in C, never an address: an image has to outlive the kernel that saved it */
    lisp env;  /* the environment a closure or a macro was made in (eval.c); of a compiled function, the values it
                  closes over, in a vector, or NIL */
    lisp entry; /* 0, or where the processor goes on when code for the processor calls this function: an address in
                   the region of such code (native.c), which is the same on every boot, and even, so a fixnum to
                   the collector */
    lisp structure; /* 0, or a structure that the function carries: what else it is than something to call. A
                       generic function is a function that carries its methods and the rest of what it keeps
                       (lisp/clos.lisp). To %TYPE-OF such a function is of that structure's type, and where
                       the printer leaves the structure to Lisp it leaves the function to Lisp too. A call
                       does not look here */
};

/* The code of a compiled function: a vector with these items, which the
 * compiler makes (lisp/compiler.lisp) and the machine in vm.c runs. */
enum lisp_code {
    LISP_CODE_INSTRUCTIONS, /* a vector of fixnums, an instruction each */
    LISP_CODE_CONSTANTS,    /* a vector of what the instructions name */
    LISP_CODE_NAME,         /* a symbol, (SETF symbol), or NIL for a LAMBDA */
    LISP_CODE_LAMBDA_LIST,  /* as it was written: for the printer */
    LISP_CODE_REQUIRED,     /* how many parameters have to get an argument, */
    LISP_CODE_OPTIONAL,     /* and how many more can */
    LISP_CODE_REST,         /* T when the arguments after those are wanted as a list */
    LISP_CODE_KEYS,         /* NIL, or a vector of the keywords that the function takes */
    LISP_CODE_ALLOW,        /* T when it takes any other keyword too */
    LISP_CODE_LOCALS,       /* how many local variables a call has, the parameters among them, */
    LISP_CODE_DEPTH,        /* how many more words of stack its instructions use, */
    LISP_CODE_CLOSED,       /* and how many values a function of this code closes over */
    LISP_CODE_NATIVE,       /* NIL, or what holds the code for the processor that was made of the instructions */
    LISP_CODE_VARIABLES,    /* NIL, or a vector of an item for each local variable and then for each closed-over
                               value: the name of the variable there, (name) when it is kept in a cell, or NIL for
                               one that has no name (issue #456) */
    LISP_CODE_ITEMS
};

/* Code for the processor, as the heap has it: the code itself is in a
 * region of its own, where memory can be run (native.c), and this object
 * is what the collector sees of it. When nothing holds the object any
 * more, the code is freed with it. Its words are an address and two small
 * numbers, fixnums all three to the collector. */
struct lisp_native {
    lisp header;
    lisp address; /* where the code begins, a multiple of 16 */
    lisp bytes;   /* how long it is, a fixnum */
    lisp hidden;  /* a fixnum: the words that a call of it keeps between its local variables and its stack, for
                     the records in force and the bindings that it began with (vm.c). None, when it makes neither */
};

struct lisp_structure {
    lisp header; /* the length is the number of slots */
    lisp type;   /* (name slot...), as DEFSTRUCT wrote it down: shared by every structure of the type */
    lisp slots[];
};

/* What ERROR and SIGNAL pass to a HANDLER-CASE. */
struct lisp_condition {
    lisp header;
    lisp type;    /* a symbol: DEFINE-CONDITION gave it its parents and its slots (lisp/boot.lisp) */
    lisp message; /* what it says to a person, a string, or NIL when it has nothing to say but its slots */
    lisp slots;   /* the names of its slots and their values, in turn */
};

/* A thread of the Lisp world, as Lisp holds it (thread.c). Three of these
 * objects have a word that is no Lisp value but an address in the kernel's
 * own memory: what the thread is to the substrate while it runs, and the
 * first of the threads that wait, here for this one to finish. An address
 * there is a multiple of eight, so to the collector it is a fixnum, and it
 * passes it by. */
enum lisp_thread_state { LISP_RUNNING, LISP_FINISHED, LISP_FAILED, LISP_STOPPED };

struct lisp_thread {
    lisp header;
    lisp name;     /* a string, or NIL */
    lisp function; /* what it calls; NIL once it has */
    lisp state;    /* an enum lisp_thread_state, as a fixnum */
    lisp result;   /* FINISHED: a list of the values of the function. FAILED: the condition that nothing handled */
    lisp context;  /* an address, while it runs */
    lisp waiting;  /* an address: the threads in JOIN-THREAD */
};

/* A lock that one Lisp thread at a time can hold, and an event that
 * counts how often it was signalled and not yet waited for. */
struct lisp_lock {
    lisp header;
    lisp name;    /* a string, or NIL */
    lisp owner;   /* a thread, or NIL when it is free */
    lisp waiting; /* an address: the threads in ACQUIRE-LOCK, in order of arrival */
};

struct lisp_event {
    lisp header;
    lisp name;    /* a string, or NIL */
    lisp count;   /* a fixnum */
    lisp waiting; /* an address: the threads in WAIT-EVENT, in order of arrival */
};

/* A double float: a header and the 64 bits of the number as IEEE 754 lays
 * them out. Like the characters of a string they are no Lisp value, and
 * the collector does not look at them. Two of these with the same bits are
 * the same number and are two objects: EQL says so, and EQ does not. */
struct lisp_double {
    lisp header;
    uint64_t bits;
};

/* An integer that is no fixnum: its size, which is the integer without its
 * sign, as pieces of thirty-two bits, the lowest first. Like the bits of a
 * double float they are no Lisp values, and the collector does not look at
 * them. The highest piece is not zero, and the size is one that no fixnum
 * has: an integer has one form only (integer.c). */
struct lisp_bignum {
    lisp header;      /* the length is twice the count of the pieces, and one more for an integer below zero */
    uint32_t piece[]; /* two to a word */
};

/* A ratio: a numerator over a denominator, two integers that have no
 * divisor in common. The denominator is 2 or more and the sign is the
 * numerator's, so a rational number has one form only (rational.c). */
struct lisp_ratio {
    lisp header;
    lisp numerator, denominator;
};

/* A complex number: a real part and an imaginary one, two real numbers of
 * one kind. They are two rationals, of which the imaginary one is not
 * zero, since such a number is the rational that its real part is; or two
 * single floats; or two double ones (builtin.c, Complex numbers). */
struct lisp_complex {
    lisp header;
    lisp real, imaginary;
};

static inline lisp lisp_header(enum lisp_type type, uint64_t length)
{
    return length << 16 | type;
}

static inline uint64_t lisp_length(lisp header)
{
    return header >> 16;
}

static inline int lisp_is_fixnum(lisp x)
{
    return !(x & 1);
}

static inline lisp lisp_fixnum(int64_t n)
{
    return (lisp)n << 1;
}

static inline int64_t lisp_fixnum_value(lisp x)
{
    return (int64_t)x >> 1;
}

static inline int lisp_is_character(lisp x)
{
    return (x & 0xff) == LISP_CHARACTER;
}

static inline lisp lisp_character(uint32_t code)
{
    return (lisp)code << 8 | LISP_CHARACTER;
}

static inline uint32_t lisp_character_code(lisp x)
{
    return (uint32_t)(x >> 8);
}

static inline int lisp_is_single(lisp x)
{
    return (x & 0xff) == LISP_SINGLE;
}

static inline lisp lisp_single(uint32_t bits)
{
    return (lisp)bits << 32 | LISP_SINGLE;
}

static inline uint32_t lisp_single_bits(lisp x)
{
    return (uint32_t)(x >> 32);
}

static inline int lisp_is_cons(lisp x)
{
    return (x & LISP_TAG_MASK) == LISP_TAG_CONS;
}

static inline int lisp_is_symbol(lisp x)
{
    return (x & LISP_TAG_MASK) == LISP_TAG_SYMBOL;
}

/* Where in the heap x is. Only for a cons, a symbol or another object: the
 * caller has looked at the tag. */
static inline void *lisp_object(lisp x)
{
    return (void *)(uintptr_t)(x & ~LISP_TAG_MASK);
}

/* Is x an object of this type? For the types that have no tag of their own. */
static inline int lisp_is(lisp x, enum lisp_type type)
{
    return (x & LISP_TAG_MASK) == LISP_TAG_OBJECT && (*(lisp *)lisp_object(x) & 0xff) == (lisp)type;
}

static inline struct lisp_cons *lisp_as_cons(lisp x)
{
    return lisp_object(x);
}

static inline struct lisp_symbol *lisp_as_symbol(lisp x)
{
    return lisp_object(x);
}

static inline struct lisp_string *lisp_as_string(lisp x)
{
    return lisp_object(x);
}

static inline struct lisp_vector *lisp_as_vector(lisp x)
{
    return lisp_object(x);
}

static inline struct lisp_package *lisp_as_package(lisp x)
{
    return lisp_object(x);
}

static inline struct lisp_function *lisp_as_function(lisp x)
{
    return lisp_object(x);
}

static inline struct lisp_structure *lisp_as_structure(lisp x)
{
    return lisp_object(x);
}

static inline struct lisp_condition *lisp_as_condition(lisp x)
{
    return lisp_object(x);
}

static inline struct lisp_thread *lisp_as_thread(lisp x)
{
    return lisp_object(x);
}

static inline struct lisp_lock *lisp_as_lock(lisp x)
{
    return lisp_object(x);
}

static inline struct lisp_event *lisp_as_event(lisp x)
{
    return lisp_object(x);
}

static inline struct lisp_native *lisp_as_native(lisp x)
{
    return lisp_object(x);
}

static inline struct lisp_double *lisp_as_double(lisp x)
{
    return lisp_object(x);
}

static inline struct lisp_bignum *lisp_as_bignum(lisp x)
{
    return lisp_object(x);
}

static inline struct lisp_ratio *lisp_as_ratio(lisp x)
{
    return lisp_object(x);
}

static inline struct lisp_complex *lisp_as_complex(lisp x)
{
    return lisp_object(x);
}

static inline int lisp_is_float(lisp x)
{
    return lisp_is_single(x) || lisp_is(x, LISP_DOUBLE);
}

static inline int lisp_is_integer(lisp x)
{
    return lisp_is_fixnum(x) || lisp_is(x, LISP_BIGNUM);
}

/* A rational number: an integer or a ratio. */
static inline int lisp_is_rational(lisp x)
{
    return lisp_is_integer(x) || lisp_is(x, LISP_RATIO);
}

/* A real number: a rational or a float. A number is one of those or a complex number. */
static inline int lisp_is_real(lisp x)
{
    return lisp_is_rational(x) || lisp_is_float(x);
}

int lisp_integer_same(lisp a, lisp b); /* integer.c: are two bignums the same integer? */
int lisp_ratio_same(lisp a, lisp b);   /* rational.c: are two ratios the same number? */
int lisp_complex_same(lisp a, lisp b); /* builtin.c: are the parts of two complex numbers EQL, each to each? */

/* EQL: the same object, or two numbers of one kind that are the same number and are two objects: two double
 * floats of the same bits, two bignums of the same pieces, two ratios of the same parts, two complex numbers
 * of parts that are EQL. */
static inline int lisp_eql(lisp a, lisp b)
{
    return a == b || (lisp_is(a, LISP_DOUBLE) && lisp_is(b, LISP_DOUBLE) && lisp_as_double(a)->bits == lisp_as_double(b)->bits) ||
           (lisp_is(a, LISP_BIGNUM) && lisp_is(b, LISP_BIGNUM) && lisp_integer_same(a, b)) ||
           (lisp_is(a, LISP_RATIO) && lisp_is(b, LISP_RATIO) && lisp_ratio_same(a, b)) ||
           (lisp_is(a, LISP_COMPLEX) && lisp_is(b, LISP_COMPLEX) && lisp_complex_same(a, b));
}

static inline unsigned lisp_symbol_flags(lisp symbol)
{
    return (unsigned)lisp_length(lisp_as_symbol(symbol)->header);
}

static inline void lisp_symbol_flag(lisp symbol, unsigned flags)
{
    lisp_as_symbol(symbol)->header |= (lisp)flags << 16;
}

static inline enum lisp_function_kind lisp_function_kind(lisp function)
{
    return (enum lisp_function_kind)lisp_length(lisp_as_function(function)->header);
}

/* The structure that x carries, or 0: for a function that carries none, and for what is no function. */
static inline lisp lisp_carried(lisp x)
{
    return lisp_is(x, LISP_FUNCTION) && lisp_is(lisp_as_function(x)->structure, LISP_STRUCTURE)
               ? lisp_as_function(x)->structure
               : 0;
}

/* Where interrupts come from that a Lisp thread can wait for (thread.c):
 * the timer, the serial port, and then the devices that send messages, in
 * the order they asked (kernel/interrupt.c). */
enum lisp_interrupt {
    LISP_INTERRUPT_TIMER,
    LISP_INTERRUPT_SERIAL,
    LISP_INTERRUPT_MESSAGE,
    LISP_INTERRUPTS = LISP_INTERRUPT_MESSAGE + INTERRUPT_SOURCES
};

/* What the substrate itself holds on to in the Lisp world. The collector
 * starts from here, and from what the evaluator keeps (eval.c): every
 * word of this is a Lisp value. An image is these and the heap
 * (image.c). */
struct lisp_roots {
    lisp t, quote, function;
    lisp quasiquote, unquote, splice; /* what the reader makes of ` , and ,@ */
    lisp package;               /* the symbol *PACKAGE*, whose value is the package that names are read in */
    lisp features;              /* the symbol *FEATURES*, whose value #+ and #- look in: keywords */
    lisp packages;              /* a list of every package there is */
    lisp keyword, common_lisp, user;
    lisp clara;                 /* the package CLARA: what the substrate offers that Common Lisp has no name for */
    lisp unsafe;                /* the package CLARA.UNSAFE: memory by its address, I/O ports, interrupts */
    lisp interrupts[LISP_INTERRUPTS]; /* the event each source of interrupts signals, once Lisp has asked for it */
};
extern struct lisp_roots lisp_roots;

/* heap.c: where objects live, the making of the plain ones, and the
 * collector, which frees the ones that nothing can reach any more. Making
 * an object never collects: that happens at the evaluator's safe points
 * only, so C may keep an object in a variable from one of those to the
 * next. */
struct lisp_heap {
    uint64_t size;        /* bytes, from the first object to the end of the last */
    uint64_t free;        /* of those, the bytes in free blocks */
    uint64_t collections; /* so far */
};
void     lisp_heap_init(void);
void    *lisp_alloc(enum lisp_type type, uint64_t length); /* a new object, all zeroes after its header */
uint64_t lisp_object_words(lisp header);                   /* how long the object under that header is */
lisp     lisp_object_at(uint64_t address);                 /* the object that begins at that address, or 0 (CLARA:OBJECT-AT) */
int      lisp_heap_room(uint64_t words);                   /* can an object that long be made, and memory be left over? */
uint64_t lisp_heap_census(uint64_t count[LISP_TYPES]);     /* walk the heap, count by type; bytes in use */
void     lisp_heap_functions(struct lisp_functions *count); /* how many functions of each kind are in the heap */
void     lisp_heap_compiled(void (*each)(struct lisp_function *f, void *with), void *with); /* every function in the
                                                               heap that the compiler made, one after the other */
void     lisp_heap_state(struct lisp_heap *state);
uint64_t lisp_collect(void);                               /* free what is not in use; how many bytes that was */
void     lisp_reach(lisp x);                               /* from the collector's helpers: x is in use */
int      lisp_heap_safe_point(void);                       /* collect if it is time; 0 when the heap is full even so,
                                                              -1 when a thread away in a sum keeps it from collecting */
int      lisp_collecting_every(void);                      /* is every nth safe point to collect? */
void     lisp_collect_if_full(void);                       /* collect, if the last time left the heap full */
void     lisp_heap_hold(int by);                           /* 1: a thread is away in a sum and nothing is collected; -1: back */
int      lisp_collect_between(void);                       /* between two forms of a top level: collect if much was made */
uint64_t lisp_collect_every(uint64_t n);                   /* at every nth safe point; 0: when it is time. What it was */
int      lisp_heap_restore(const void *from, uint64_t bytes); /* for an image: an empty heap becomes a copy of those bytes */
void     lisp_heap_empty(void);                            /* and empty again */
lisp     lisp_cons(lisp car, lisp cdr);
void     lisp_shorten(void *object, uint64_t length);      /* an object that was just made is that long after all:
                                                              what it gives up is free at the next collection */
void     lisp_give_back(void *object);                     /* an object that was just made, and that nothing else
                                                              has seen, is free again at once */
lisp     lisp_make_string(const uint32_t *chars, uint64_t length); /* chars may be NULL, to fill it in later */
lisp     lisp_make_vector(uint64_t length);                /* of fixnum zeroes */

/* An array, as C reads one (builtin.c has what an array is). A simple vector and a simple string are their own
 * storage. Any other array is a header beside its storage, and the storage may be another array's. */
enum lisp_array_kind { LISP_ARRAY_T, LISP_ARRAY_CHARACTER, LISP_ARRAY_BIT, LISP_ARRAY_NIL };
struct lisp_array {
    lisp storage;              /* a simple vector, or a simple string for an array of characters */
    uint64_t first;            /* where the array's first element is in it: not 0 for a displaced array */
    uint64_t total;            /* how many elements the array has, */
    uint64_t active;           /* and how many count where a vector is a sequence: up to its fill pointer */
    lisp dimensions;           /* a list of fixnums, or 0 for a simple vector or string, whose length is its one */
    unsigned rank;             /* how many dimensions */
    enum lisp_array_kind kind; /* what an element can be */
    int simple;                /* it has no fill pointer, cannot grow and shares no other array's elements */
    int text;                  /* its elements lie in a simple string: an array of characters, or a vector of the
                                  element type NIL, which is a kind of string that holds nothing (issue #613) */
};
int      lisp_array(lisp x, struct lisp_array *a);         /* builtin.c: is it an array? and if so, all of the above */
lisp     lisp_array_element(const struct lisp_array *a, uint64_t i); /* its ith element, counted row by row */
int      lisp_string_chars(lisp x, const uint32_t **chars, uint64_t *length); /* is it a string, simple or not? and
                                                              if so, the characters that count of it */
lisp     lisp_plain(lisp x);                               /* x as a function that reads strings wants it: for a
                                                              string that is no simple one, a simple string with
                                                              the characters that count; anything else as it is */
lisp     lisp_make_array(lisp storage, lisp dimensions, enum lisp_array_kind kind); /* a header for new storage */
lisp     lisp_make_condition(lisp type, lisp message, lisp slots);
lisp     lisp_double(uint64_t bits);                       /* a double float of those bits */

/* symbol.c: symbols, and the packages that find them by name. A name here
 * is characters and how many, as the reader has them. */
enum lisp_access { LISP_ABSENT, LISP_INTERNAL, LISP_EXTERNAL, LISP_INHERITED };
void lisp_symbols_init(void);
lisp lisp_make_symbol(const uint32_t *name, uint64_t length); /* in no package */
lisp lisp_make_package(const char *name, const char *nickname, lisp uses); /* ASCII names; nickname may be NULL */
lisp lisp_new_package(lisp name, lisp nicknames, lisp uses);  /* the same from a string, a list of strings, a list of packages */
lisp lisp_find_package(const uint32_t *name, uint64_t length); /* by name or nickname; 0 when there is none */
enum lisp_access lisp_find_symbol(lisp package, const uint32_t *name, uint64_t length, lisp *symbol);
lisp lisp_intern(lisp package, const uint32_t *name, uint64_t length); /* the symbol of that name there, made if need be */
lisp lisp_symbol_in(lisp package, const char *name, int external); /* the same for a name in C, external if asked */
int  lisp_export(lisp package, lisp symbol); /* one of the package's own becomes external; 0 when it is not one */
void lisp_unexport(lisp package, lisp symbol); /* an external symbol of the package's becomes internal again */
void lisp_import(lisp package, lisp symbol); /* a symbol becomes one of the package's own, which has none of that name */
void lisp_unintern(lisp package, lisp symbol); /* one of the package's own symbols leaves it */
void lisp_disown(lisp package); /* the symbols with their home in the package have none from now on */
lisp lisp_intern_own(lisp package, const uint32_t *name, uint64_t length); /* the package's own symbol of that name,
                                                made if need be: never one that it takes from a package it uses */
lisp lisp_current_package(void);

/* read.c: text into objects. The text is UTF-8 and all of it is in memory:
 * the reader never waits for more, it says that the text stopped short. */
#define LISP_DEPTH     64  /* how deep lists may nest for the reader to read them and the printer to print them */
#define LISP_TOKEN_MAX 255 /* characters of a token that the reader keeps in itself: a longer one goes on in the heap */

/* What a readtable does with the letters of a name that nothing escaped
 * (READTABLE-CASE): the reader as it makes a symbol of a token, and the
 * printer as it writes one. lisp_letters is what the readtable in
 * *READTABLE* says. */
enum lisp_letters { LISP_UPCASE, LISP_DOWNCASE, LISP_PRESERVE, LISP_INVERT };
enum lisp_letters lisp_letters(void);

enum lisp_read_status {
    LISP_READ_OK,    /* a form */
    LISP_READ_END,   /* nothing was left but blanks and comments */
    LISP_READ_SHORT, /* the text ended in the middle of a form */
    LISP_READ_ERROR,
};

struct lisp_reader {
    const uint8_t *text, *end;
    const uint8_t *at;    /* how far it has been read */
    enum lisp_read_status status;
    const char *error;    /* SHORT or ERROR: what was wrong, in words */
    const uint8_t *where; /* and the place. After a form: where it began */
    unsigned depth;       /* how many lists are open around what is being read */
    unsigned backquotes;  /* and how many backquotes that no comma has answered yet */
    unsigned suppress;    /* inside a form that #+ or #- leaves out: tokens are passed over, not made sense of */
    unsigned passing;     /* 1 in a reader that passes over all it reads, as *READ-SUPPRESS* asks: set after lisp_reader_init */
    enum lisp_letters letters; /* what the readtable does with the letters of a name: asked at the start of every lisp_read */
    unsigned base;        /* the base that an integer is read in, 2 to 36 (*READ-BASE*): asked then too */
    uint32_t *token;      /* the characters of the token in hand: `few`, or a string in the heap for a token of more
                             characters than that (issue #520) */
    uint32_t few[LISP_TOKEN_MAX];
    /* For #. and #S, which have Lisp run in the middle of a read, and for #n= and #n# (read.c): */
    const uint8_t *from;  /* where the form began that is being read */
    unsigned lists;       /* how many lists it is in the middle of, one inside the other, */
    lisp held[LISP_DEPTH]; /* and each of them as far as it has come */
    lisp labels;          /* what #n= has named in the form */
    lisp aside;           /* the package that the text is read in, while the feature of a #+ or a #- is read in KEYWORD */
    unsigned open;        /* how many of those objects are still being read */
    unsigned handing;     /* inside what a #. or a #S hands to Lisp */
    int dry;              /* this reader has Lisp run for nothing (LISP_DRY_...): 0 in one that reads as READ does */
    int whole;            /* the text of the form that is being read has been seen to be all there */
    unsigned passed;      /* how many forms a dry reader has passed in the form that Lisp would have run for */
    lisp given;           /* a cons of whoever comes back with a text when more of it is there, or NIL (again, read.c) */
    lisp again;           /* what is left in it from the read before this one */
    /* For a macro character whose function reads with the form around it (read_by_lisp, %READ; issue #611): */
    lisp seed_labels;     /* the labels of that form, which this read begins with, or NIL: set after lisp_reader_init */
    unsigned seed_backquotes; /* and how many backquotes were open around the character: set then too */
    /* For a readtable that says something of single characters (SET-MACRO-CHARACTER and the rest, read.c): */
    lisp table;           /* its table, or NIL for the standard meaning of every character: asked at the start of every lisp_read */
    lisp source;          /* the Lisp string that the text is the bytes of, or NIL: set after lisp_reader_init */
    lisp string;          /* the string that the function of a macro character reads on from: the source, or one made for the form */
    const uint8_t *origin; /* and the place in the text where that string begins */
};

/* A reader that has Lisp run for nothing: a form after #. and the list
 * after #S stand in what it reads as they are written. The reader has one
 * of its own, to see whether the text of a form is all there before
 * anything of it is evaluated (whole, read.c). The other is for whoever
 * wants the forms of a text and nothing of it run: r->dry is set after
 * lisp_reader_init. So is r->given, for a text that is being typed, before
 * the one lisp_read that it is for. */
enum { LISP_DRY_WHOLE = 1, LISP_DRY_WRITTEN };

void lisp_reader_init(struct lisp_reader *r, const void *text, size_t size);
enum lisp_read_status lisp_read(struct lisp_reader *r, lisp *form); /* the next form of the text */
void lisp_read_blank(struct lisp_reader *r); /* past the one blank character that READ takes along with a form */
lisp lisp_reader_table(void);                /* what the readtable in *READTABLE* says of single characters, or NIL */
int lisp_constituent_under(lisp table, uint32_t c); /* under such a table, the character is one of a name */
void lisp_reader_where(const struct lisp_reader *r, unsigned *line, unsigned *column); /* r->where, both from 1 */
lisp lisp_string_from_utf8(const void *text, size_t size); /* as far as it is UTF-8 */
size_t lisp_utf8_length(const void *text, size_t size);   /* which is this many of its bytes */

/* What the characters of a token spell when none of them was escaped
 * (CLHS 2.3.1), and whether they could spell a number to another Lisp
 * (CLHS 2.3.1.1), which is what the printer asks: a symbol whose name
 * looks like a number, or nearly, has to be printed between bars. */
enum lisp_number { LISP_NO_NUMBER, LISP_AN_INTEGER, LISP_A_RATIO, LISP_A_FLOAT };
enum lisp_number lisp_number_syntax(const uint32_t *s, uint64_t length);
int lisp_potential_number(const uint32_t *s, uint64_t length, unsigned base); /* where the letters below the base
                                                                                 are digits (*READ-BASE*) */

/* float.c: floating-point numbers. A float is its bits there, 32 or 64 of
 * them in a word, and `wide` says which: nothing is made in the heap. What
 * can go wrong with a sum is said in what it returns, and the result is
 * written only when nothing did. */
enum lisp_float_error {
    LISP_FLOAT_FINE,
    LISP_FLOAT_OVERFLOW,         /* the result is further from zero than any float of the format */
    LISP_FLOAT_DIVISION_BY_ZERO,
    LISP_FLOAT_INVALID,          /* zero divided by zero */
};
enum lisp_rounding { LISP_ROUND_DOWN, LISP_ROUND_TO_ZERO, LISP_ROUND_UP, LISP_ROUND_NEAREST }; /* FLOOR, TRUNCATE, CEILING, ROUND */
#define LISP_FLOAT_TEXT 32 /* characters that are room enough for any float as text */
uint64_t lisp_float_of_integer(int wide, int64_t n);    /* the nearest float to an integer */
uint64_t lisp_float_widen(uint32_t single);             /* a single float as the double float that it also is */
enum lisp_float_error lisp_float_narrow(uint64_t wide, uint32_t *single); /* and the nearest single one to a double */
enum lisp_float_error lisp_float_add(int wide, uint64_t a, uint64_t b, uint64_t *sum);
enum lisp_float_error lisp_float_subtract(int wide, uint64_t a, uint64_t b, uint64_t *difference);
enum lisp_float_error lisp_float_multiply(int wide, uint64_t a, uint64_t b, uint64_t *product);
enum lisp_float_error lisp_float_divide(int wide, uint64_t a, uint64_t b, uint64_t *quotient);
int      lisp_float_compare(int wide, uint64_t a, uint64_t b); /* below zero, zero or above it, as a is to b */
int      lisp_float_compare_integer(int wide, uint64_t a, int64_t n); /* the same against an integer, exactly */
uint64_t lisp_float_whole(int wide, uint64_t a, enum lisp_rounding how); /* without what follows its point */
int      lisp_float_integer(int wide, uint64_t a, int64_t *n); /* such a float as an integer; 0 when it is no fixnum */
unsigned lisp_float_text(int wide, uint64_t bits, int usual, char *text); /* as the printer writes it, where `usual`
                                           is the kind that has no letter; how many characters */
int      lisp_float_usual(void); /* the kind that *READ-DEFAULT-FLOAT-FORMAT* names: true for a double float (read.c) */
enum { LISP_FLOAT_PLACES = 400, /* how far from the point the digits of a float can be asked to stop, */
       LISP_FLOAT_DIGITS = 40 }; /* and room for its digits, which are no more than the 17 that say a double float */
unsigned lisp_float_digits(int wide, uint64_t bits, int cut, int position, int relative, char *digits, unsigned room,
                           int *power); /* the digits of a float above zero, the fewest that read back as it, or with
                                           `cut` as far as a place: 0.digits times ten to *power; how many there are */
enum lisp_float_error lisp_float_read(const uint32_t *token, uint64_t length, int usual, int *wide, uint64_t *bits);
                                        /* a token that lisp_number_syntax called a float; `usual` is the kind
                                           that it is with an E or with no letter */
/* The functions whose answer is no fraction, each of a double float and as the nearest double float. */
enum lisp_float_function {
    LISP_FLOAT_ROOT, /* the square root, of a float that is not below zero */
    LISP_FLOAT_EXP,  /* e to that power */
    LISP_FLOAT_LOG,  /* the natural logarithm, and the one to the base 2: of a float that is not below zero */
    LISP_FLOAT_LOG2,
    LISP_FLOAT_LOG1P, /* the natural logarithm of 1 + x, of an x that is not below -1 */
    LISP_FLOAT_SINE,
    LISP_FLOAT_COSINE,
    LISP_FLOAT_TANGENT,
    LISP_FLOAT_ARCSINE,    /* the angles whose sine and whose cosine a float from -1 to 1 is, */
    LISP_FLOAT_ARCCOSINE,
    LISP_FLOAT_ARCTANGENT, /* and the one whose tangent any float is */
    LISP_FLOAT_SINH,       /* the hyperbolic sine, cosine and tangent */
    LISP_FLOAT_COSH,
    LISP_FLOAT_TANH,
    LISP_FLOAT_ASINH,      /* the numbers whose hyperbolic sine a float is, */
    LISP_FLOAT_ACOSH,      /* whose hyperbolic cosine a float that is 1 or more is, */
    LISP_FLOAT_ATANH       /* and whose hyperbolic tangent a float from -1 to 1 is */
};
enum lisp_float_error lisp_float_function(enum lisp_float_function which, uint64_t a, uint64_t *result);
enum lisp_float_error lisp_float_power(uint64_t x, uint64_t y, uint64_t *result); /* x to the power y, two double floats */
enum lisp_float_error lisp_float_arctangent(uint64_t y, uint64_t x, uint64_t *result); /* the angle of the point
                                                    (x, y), two double floats, as `atan2` of C has it */
enum lisp_float_error lisp_float_hypotenuse(uint64_t x, uint64_t y, uint64_t *result); /* the root of x^2 + y^2 */

/* A float put together and taken apart, for whoever has a number that is no float and no fixnum (integer.c):
 * the float nearest to fraction * 2^exponent, where the lowest bit of the fraction is set when any bit below
 * it went missing, and 0 when that is too large for the kind; and the fraction of a float, with its highest
 * bit set, or 0 for a zero, and the power of two that its lowest bit is worth. */
int  lisp_float_pack(int wide, int negative, uint64_t fraction, int exponent, uint64_t *bits);
void lisp_float_unpack(int wide, uint64_t bits, int *negative, uint64_t *fraction, int *exponent);
int  lisp_float_decode(int wide, uint64_t bits, int *negative, uint64_t *whole, int *exponent); /* a float as a whole
                                                    number of as many bits as its kind keeps, which is what is
                                                    returned, times a power of two; a zero is 0 times 2^0 */

/* integer.c: integers of any length. Each takes integers, fixnums or bignums, and gives the integer that the
 * sum comes to, a fixnum where it is one; after failing it gives NIL, which is no integer, and the error is
 * under way. */
lisp lisp_integer(int64_t n);                    /* the integer that a word holds with a sign, */
lisp lisp_integer_unsigned(uint64_t n);          /* and without one */
int  lisp_integer_sign(lisp a);                  /* -1, 0 or 1 */
int  lisp_integer_compare(lisp a, lisp b);       /* below zero, zero or above it, as a is to b */
lisp lisp_integer_add(lisp a, lisp b);
lisp lisp_integer_subtract(lisp a, lisp b);
lisp lisp_integer_negate(lisp a);
lisp lisp_integer_multiply(lisp a, lisp b);
int  lisp_integer_divide(lisp a, lisp b, int down, lisp *quotient, lisp *remainder); /* toward zero, or down as
                                                    FLOOR does; either may be NULL; 0 after failing */
lisp lisp_integer_gcd(lisp a, lisp b);           /* the greatest integer that divides both */
lisp lisp_integer_shift(lisp a, int64_t by);     /* ASH */
lisp lisp_integer_bits(char how, lisp a, lisp b); /* LOGAND, LOGIOR and LOGXOR: '&', '|' and '^' */
uint64_t lisp_integer_length(lisp a);            /* INTEGER-LENGTH */
lisp lisp_integer_root(lisp a);                  /* ISQRT, of an integer that is not below zero */
int  lisp_integer_float(int wide, lisp a, uint64_t *bits); /* the nearest float; 0 when it is too large for one */
lisp lisp_integer_of_float(int wide, uint64_t bits); /* the integer that a float is which is a whole number */
int  lisp_integer_compare_float(lisp a, int wide, uint64_t bits); /* as the numbers that they are */
lisp lisp_integer_read(const uint8_t *digits, uint64_t length, unsigned base, int negative); /* what digits spell */
lisp lisp_integer_digits(lisp a, unsigned base); /* the digits of its size, as a string */
int  lisp_integer_put(lisp a, unsigned base, void (*put)(void *to, char c), void *to); /* the same, written out */
uint64_t lisp_integer_hash(lisp a);              /* a number that is the same for the same integer */
int  lisp_integer_word(lisp a, uint64_t *word);  /* as 64 bits, a negative one as its two's complement; 0 when longer */
uint64_t lisp_integer_twos(lisp a);              /* how many times 2 divides an integer that is not zero */

/* rational.c: ratios. Each takes rationals, integers or ratios, and gives the rational that the sum comes to, an
 * integer where it is one; after failing it gives NIL, and the error is under way. */
lisp lisp_rational(lisp numerator, lisp denominator); /* one integer over another that is not zero */
lisp lisp_rational_add(lisp a, lisp b);
lisp lisp_rational_subtract(lisp a, lisp b);
lisp lisp_rational_multiply(lisp a, lisp b);
lisp lisp_rational_divide(lisp a, lisp b);       /* a division by zero is the error that it is */
int  lisp_rational_compare(lisp a, lisp b);      /* below zero, zero or above it, as a is to b; 0 after failing */
int  lisp_rational_divide_whole(lisp a, lisp b, int down, lisp *quotient, lisp *remainder); /* FLOOR and TRUNCATE:
                                                    an integer and a rational; either may be NULL; 0 after failing */
int  lisp_ratio_float(int wide, lisp a, uint64_t *bits); /* the nearest float; 0 when it is too large for one */
int  lisp_ratio_double(lisp a, uint64_t *bits);  /* the double float that is the same number; 0 when there is none */
lisp lisp_rational_of_float(int wide, uint64_t bits); /* RATIONAL: the rational that a float is */
lisp lisp_rational_simplest(int wide, uint64_t bits); /* RATIONALIZE: the simplest one that it stands for */
uint64_t lisp_ratio_hash(lisp a);                /* a number that is the same for the same ratio */

/* builtin.c: the complex number of two real numbers, as COMPLEX makes it: the rational that the first is when
 * both are rational and the second is zero; NIL after failing, which a rational does that is too large for the
 * kind of float that the other part is. */
lisp lisp_complex(lisp real, lisp imaginary);

/* The characters that have names, for #\Space and the like. The printer
 * uses the first name a code has, the reader takes any, in either case.
 * The list ends with a NULL name. */
struct lisp_character_name {
    uint32_t code;
    const char *name;
};
extern const struct lisp_character_name lisp_character_names[];

/* The names of the 94 standard characters that ink shows, ! first (read.c), and the character of such a name. */
#define LISP_GRAPHIC_NAMES 94
extern const char *const lisp_graphic_names[LISP_GRAPHIC_NAMES];
int64_t lisp_graphic_named(const uint32_t *text, uint64_t length);

/* print.c: an object as text. It comes out in UTF-8, a byte at a time.
 * lisp_print writes what the reader would read back as the same object,
 * where there is such a text; lisp_princ writes it for a person: a string
 * without its quotes, a character as itself, a symbol by its name alone.
 * Both write as the standard's values of the printer's variables have it,
 * whatever the variables are bound to: they are the substrate's own
 * words, in what an error of its says for one. */
void lisp_print(lisp x, void (*put)(void *to, char c), void *to);
void lisp_princ(lisp x, void (*put)(void *to, char c), void *to);

/* How an object is written: what the nine variables of the printer say
 * that are here, *PRINT-ESCAPE* and the others (CLHS 22.1.1.1).
 * lisp_print_how asks them once for a piece of writing, which the printer
 * goes through more than once, and a value that is none of its variable's
 * counts as the standard's. lisp_print_plainly is the standard's values,
 * to be read back or not. lisp_print_bind binds the nine to what is said
 * here, for Lisp that runs in the middle of a piece of writing: 0 after
 * failing. lisp_print_pretty says whether *PRINT-PRETTY* is true, which
 * the printer itself does nothing about: the text is the pretty printer's
 * then (lisp/pprint.lisp), and whoever was asked for it hands the object
 * on. The variable is asked and bound with the nine, so that what is
 * written plainly is written on one line. */
enum lisp_print_case { LISP_PRINT_UPCASE, LISP_PRINT_DOWNCASE, LISP_PRINT_CAPITALIZE };
struct lisp_print_how {
    int escape;       /* *PRINT-ESCAPE*: for the reader, with quotes, bars and packages */
    int readably;     /* *PRINT-READABLY*: only what reads back, and all of it */
    unsigned base;    /* *PRINT-BASE*: 2 to 36 */
    int radix;        /* *PRINT-RADIX*: an integer says which base it is in */
    enum lisp_print_case letters; /* *PRINT-CASE* */
    int gensym;       /* *PRINT-GENSYM*: #: before a symbol in no package */
    int array;        /* *PRINT-ARRAY*: the elements of a vector or an array that is no string */
    int64_t level;    /* *PRINT-LEVEL*: how deep, or -1 for NIL */
    int64_t length;   /* *PRINT-LENGTH*: how many of each, or -1 for NIL */
    int pretty;       /* *PRINT-PRETTY*, a tenth, which the printer here does nothing about (lisp_print_pretty) */
    int circle;       /* *PRINT-CIRCLE*: what an object holds twice is written once, behind #n=, and is #n# after that */
    lisp shared;      /* the table of the piece of writing that this is a part of (lisp_circle_record), or 0 */
    uint32_t call;    /* which call of the printer this is, of all that write the piece, */
    uint32_t round;   /* and which of its rounds: the caller numbers each (lisp_circle_next) */
};
void lisp_print_how(struct lisp_print_how *how);
void lisp_print_plainly(struct lisp_print_how *how, int escape);
int  lisp_print_bind(const struct lisp_print_how *how);
int  lisp_print_pretty(void);

/* The printer for a caller that says how, and that can ask Lisp what a
 * structure looks like which Lisp is to write, an instance of a class for
 * one (print.c says which those are), or a function that carries one.
 * Both words of `ask` are places on the value stack, and one of them is
 * NULL: `found` collects such objects as the printer comes to them, the
 * last first, each with a number before it that says how the printer was
 * writing when it came to it (LISP_FOUND_...), and nothing is written for
 * them; `texts` is the list of what Lisp said of them, in the order in
 * which the printer comes to them, and it takes one off for each. With no
 * `ask` nobody can be asked.
 *
 * What comes back is 0, or with *PRINT-READABLY* the first object that the
 * printer has no text for which reads back: the caller's to refuse, since
 * the printer fails nothing. */
struct lisp_printing {
    lisp *found;
    lisp *texts;
    int first; /* with both: the printer stops at the first object that has no text yet, and notes that one */
};
#define LISP_FOUND_ESCAPE   1u       /* in the number before a found object: *PRINT-ESCAPE*, */
#define LISP_FOUND_READABLY 2u       /* *PRINT-READABLY* */
#define LISP_FOUND_RADIX    4u       /* and *PRINT-RADIX* as the printer had them there, */
#define LISP_FOUND_BASE(n)  ((unsigned)((n) >> 3) & 63u) /* *PRINT-BASE*, */
#define LISP_FOUND_LEVEL(n) ((unsigned)((n) >> 9))       /* and how deep the object is in what is written */
lisp lisp_print_as(lisp x, const struct lisp_print_how *how, void (*put)(void *to, char c), void *to,
                   struct lisp_printing *ask);

/* One table of labels for a piece of writing (print.c, "A piece of
 * writing"): the record that the variable %CIRCLE holds while the piece
 * is written, which every call of the printer inside it notes in and
 * asks. lisp_circle_record makes one for the round that notes, 0 with no
 * room. lisp_circle_write begins the round that writes. lisp_circle_next
 * gives the next number of a call, or of a round with ROUND.
 * lisp_circle_in_order says whether the round that writes has a label to
 * give: a caller then asks Lisp for one text at a time. lisp_circle_met
 * and lisp_circle_rest are what Lisp asks of an object that it writes
 * part by part (lisp/pprint.lisp). lisp_print_parts says whether an
 * object can hold something twice. */
lisp     lisp_circle_symbol(void);
lisp     lisp_circle_record(void);
void     lisp_circle_write(lisp record);
uint32_t lisp_circle_next(lisp record, int round);
int      lisp_circle_in_order(lisp record);
lisp     lisp_circle_met(lisp record, lisp x);
lisp     lisp_circle_rest(lisp record, lisp x);
int      lisp_print_parts(lisp x);

/* eval.c: the evaluator. A form may give several values or none: what
 * lisp_eval and lisp_apply return is the first, or NIL, and lisp_values
 * says how many there are and, unless there is exactly one, holds them.
 * Either can come back in the middle of a non-local exit, an error among
 * them: lisp_unwinding says so, the value means nothing then, and the
 * caller's part is to return in turn.
 *
 * An error is a condition. lisp_fail makes one of the type ERROR out of
 * words, and lisp_fail_as one of the type named, in COMMON-LISP, with a
 * slot if slot is not NULL; the innermost HANDLER-CASE that asks for such
 * a type takes it, and with none it goes to the top level. */
#define LISP_VALUES_MAX 20
struct lisp_multiple {
    unsigned count;
    lisp value[LISP_VALUES_MAX];
};

/* A non-local exit that is under way (eval.h says what the words are). The
 * collector looks at every lisp here whether or not an exit is under way,
 * so each of them is a Lisp value at all times. */
struct handler;
struct unwind {
    lisp to;     /* 0, or where control is on its way to: a BLOCK or TAGS frame, the tag of a block or a tagbody of
                    compiled code, THROWING, HANDLING, FAILING, STOPPING, SIGNALLING */
    lisp tag;    /* GO: the place in the body, or which of the tags it is. THROW: the tag. HANDLING, FAILING and
                    SIGNALLING: the condition */
    lisp clause; /* HANDLING: the clause that takes the condition, */
    struct handler *handler; /* and the HANDLER-CASE it belongs to */
};

/* One entry from C into code for the processor (issue #759). lisp_native_enter
 * (entry.S) keeps this record at the top of the processor's stack for as long
 * as the call runs. The call that C entered lies right below the record, and
 * below that call lie the calls that the code makes itself, NATIVE_FRAME bytes
 * each (machine.h). */
struct lisp_entry {
    struct lisp_entry *outer; /* the entry before this one, or NULL */
};

/* The words of the running thread that code for the processor reads and
 * writes itself, side by side, so that one register reaches them all, and
 * after them the functions of the kernel that such code calls (native.c,
 * vm.c). The kernel is somewhere else in memory on every boot, and code
 * that a saved world holds must not know where: it is handed the address
 * of this when it is entered, and finds everything from there. So the
 * order of these words is part of what an image is (FORMAT, image.c), and
 * lisp/native.lisp is told where each is (NATIVE-LAYOUT).
 *
 * The rest of the runtime knows the words by the names that they had when
 * each was a variable of its own. */
struct lisp_machine {
    lisp *sp;                    /* g_sp: the top of the value stack */
    struct unwind unwind;        /* g_unwind */
    volatile int attention;      /* lisp_attention */
    unsigned bound;              /* g_bound: how many special variables are bound */
    struct lisp_multiple values; /* lisp_values */
    uint64_t original;           /* g_original (vm.c): which functions in C still have the names that the
                                    instructions for them go by */
    lisp *stack_end;             /* where the value stack is full */
    uintptr_t c_limit;           /* the lowest address that the thread's own stack may reach while it evaluates */
    lisp t;                      /* the symbol T */
    /* What code for the processor calls: the first is its own way of calling a function (entry.S), the others are
       functions in C, which take up to three arguments and give a word back. */
    void (*call)(void);
    uint64_t (*step)(lisp *locals, uint64_t word);
    uint64_t (*unwinding)(lisp *locals);
    uint64_t (*safe_point)(lisp *locals);
    uint64_t (*arguments)(lisp function, uint64_t argc, lisp *caller);
    uint64_t (*finish)(lisp *locals);
    uint64_t (*stack_full)(void);
    /* And three that make an object for it, which is all that they do: nothing of the value stack is theirs. */
    lisp (*cons)(lisp car, lisp cdr);
    lisp (*cell)(lisp value);
    lisp (*closure)(lisp code, uint64_t count, const lisp *top);
    /* Where a call ends that an exit passes through: whether the exit is for it (issue #458). */
    uint64_t (*leaving)(lisp *locals);
    /* The last entry from C into code for the processor (lisp_native_enter, entry.S). The code itself never
       reads this word, so NATIVE-LAYOUT does not name it (issue #759). */
    struct lisp_entry *entered;
};
extern struct lisp_machine lisp_machine;
#define lisp_values lisp_machine.values

void lisp_eval_init(const struct boot_file *files); /* the files that LOAD can find */
int  lisp_boot_file(const char *name);              /* is there one of that name among them? */
const struct boot_file *lisp_boot_file_named(const char *name); /* the one of that name, or NULL */
const struct boot_file *lisp_boot_file_of(lisp name); /* the one of that name, a string, or NULL */
void lisp_eval_start(void);                 /* for a thread that has just been given the runtime: how deep it may go */
lisp lisp_eval(lisp form, lisp env);        /* env is NIL outside every binding */
lisp lisp_compiler(void);                   /* the function that compiles a form and runs it, or NIL: no compiler yet */
void lisp_set_function(lisp symbol, lisp function); /* the one way to give a symbol a function: the machine that runs
                                               compiled code has to hear of it (vm.c) */
void lisp_vm_init(void);                    /* vm.c: the functions in C that the machine has instructions for */
lisp lisp_eval_form(lisp form);             /* EVAL and LOAD: compiled and run when there is a compiler, walked if not */
lisp lisp_apply(lisp function, unsigned argc, lisp *argv); /* the arguments have to be on the value stack */
int  lisp_evaluate(lisp form);              /* at the top level. 1: lisp_values has the values, the only one too. 0: the
                                               condition that nothing handled */
int  lisp_call(lisp function, unsigned argc, const lisp *argv); /* the same for a function and its arguments,
                                               at the bottom of a thread; -1 when the thread was told to stop */
/* A special variable bound from C, around Lisp that C has run in the
 * middle of its work. lisp_bound says how many bindings are in force,
 * lisp_bind makes one more, which fails when there are too many, and
 * lisp_unbind undoes them down to as many as there were. */
unsigned lisp_bound(void);
void lisp_bind(lisp symbol, lisp value);
void lisp_unbind(unsigned to);
/* Not zero when a thread that comes to a safe point has something to look
 * at there: it is time to collect, another thread wants the runtime, this
 * one was told to stop, Ctrl-C was typed, an interrupt came in. Whoever
 * brings one of those about says so here, and the safe point itself is a
 * look at this and nothing more for as long as nobody has (eval.h). */
#define lisp_attention lisp_machine.attention
int  lisp_safe_point(void);                 /* for C that has waited: the evaluator's safe point. 0: return, an exit is
                                               under way */
int  lisp_break_point(int ask);             /* for a long sum in C: was the thread told to stop, or Ctrl-C typed?
                                               0: return, an exit is under way. ASK 1 where the sum put its objects
                                               on the value stack, so Ctrl-C may call Lisp (CONTINUE); 0 otherwise.
                                               A thread that waits gets a turn (lisp_thread_turn) */
int  lisp_unwinding(void);
lisp lisp_fail(const char *control, ...);   /* an error: ~S and ~A take a lisp, ~X an integer for hexadecimal, ~Z a C
                                               string. Returns NIL, to be returned */
lisp lisp_fail_as(const char *type, const char *slot, lisp value, const char *control, ...);
void lisp_dividing(lisp a, lisp b);         /* the two numbers that the function in C which is running divides */
lisp lisp_division_by_zero(void);           /* a DIVISION-BY-ZERO that keeps that function and those numbers */
lisp lisp_type_error(lisp datum, lisp expected, const char *control, ...); /* a TYPE-ERROR: what was given, and the
                                               type that was wanted, which it is not of */
lisp lisp_type(const char *text, ...);      /* the type that a text names: "LIST", "(INTEGER 0)", "(OR STRING NULL)".
                                               A # is the next of the int64_t that follow: "(INTEGER 0 (#))" */
lisp lisp_wants(const char *what, const char *type, lisp x); /* the TYPE-ERROR of a primitive that was given x: what it
                                               wants in words, and as the text of a type, or NULL where Common Lisp has
                                               no name for it (the condition then names NIL, which nothing is of) */
lisp lisp_wants_type(const char *what, lisp type, lisp x); /* the same with a type that was worked out */
lisp lisp_wants_end(lisp list, lisp end);   /* and for a list that ends with something other than NIL */
lisp lisp_error(lisp condition);            /* a condition from C that somebody has to handle: to the handler that
                                               takes it, and with none to the top level. Returns NIL */
lisp lisp_signal(lisp condition, int error); /* SIGNAL and ERROR as Lisp calls them: the handlers are asked now, the
                                               functions of HANDLER-BIND among them, and when all of them decline an
                                               error goes the way of lisp_unhandled. Returns NIL */
lisp lisp_unhandled(lisp condition);        /* a condition that nobody took: to INVOKE-DEBUGGER when that has
                                               anything to do, and to the top level. Returns NIL */
lisp lisp_to_top_level(lisp condition);     /* and that last way alone. Returns NIL */
unsigned lisp_handler_depth(void);          /* how many HANDLER-CASEs are in force */
void lisp_eval_roots(void);                 /* for the collector: lisp_reach for everything the evaluator holds */
lisp lisp_macroexpand_1(lisp form, lisp env, int *expanded); /* env: an environment, or NIL */
int lisp_expands(lisp f);
lisp lisp_expand(lisp f, lisp form, lisp env);
lisp lisp_make_macro(lisp name, lisp function);
lisp lisp_macro_function(lisp macro);
lisp lisp_make_environment(lisp functions, lisp variables); /* what a macro gets after &ENVIRONMENT (eval.c) */
int lisp_is_environment(lisp x);
lisp lisp_environment(lisp env);            /* the environment that a frame of the evaluator's comes to */
lisp lisp_macro_in(lisp name, lisp env);    /* the macro that a symbol names there, or NIL */
int lisp_local_in(lisp name, lisp env);     /* has a function or a macro of FLET, LABELS or MACROLET the name there? */
lisp lisp_setf_symbol(lisp name, int make); /* the symbol in which the function (SETF name) lives, for a name
                                               that is such a list: made if there is none yet and `make` says so,
                                               NIL if not; 0 when the name is no such list */
int lisp_is_declare(lisp symbol);           /* is that the symbol DECLARE? */
lisp lisp_setf_symbol_of(lisp reader, int make); /* the same for the symbol that follows SETF there */
lisp lisp_load(lisp name);                  /* evaluate the forms of the boot file of that name */
void lisp_load_text(const void *text, size_t size, lisp name, int between); /* and of a text in UTF-8; the name is
                                               for what an error says, a string that the caller holds; with
                                               BETWEEN the collector has its turn after each form (issue #671) */
int  lisp_out_of_stack(void);               /* for C that calls itself: fails, and says 1, when it must go no deeper */
lisp *lisp_stack(void);                     /* the top of the value stack */
int  lisp_push(lisp x);                     /* 0 after failing, when the stack is full */
void lisp_stack_drop(lisp *to);             /* back to where lisp_stack said */

/* What the evaluator keeps for a thread while another has the runtime:
 * its two stacks, and the few words that say where it is. eval.c knows
 * what is in one; thread.c gives each thread the memory for it. */
struct lisp_evaluator;
uint64_t lisp_evaluator_bytes(void);                    /* how much memory one takes, stacks included */
void lisp_evaluator_new(struct lisp_evaluator *e);      /* in that much memory: empty stacks */
void lisp_evaluator_out(struct lisp_evaluator *e);      /* the running thread's state goes into e, and its bindings with it */
void lisp_evaluator_in(const struct lisp_evaluator *e); /* and comes back */
void lisp_evaluator_reach(const struct lisp_evaluator *e); /* for the collector: what a thread that is not running holds */
void lisp_bindings_out(void);                           /* the running thread's bindings are undone: a variable is what it
                                                           is outside them */
void lisp_bindings_in(void);                            /* and done again */
int  lisp_function_rebind(lisp function);               /* for an image: a function in C gets its place in this kernel's
                                                           table, by its name; 0 when no row has that name */

/* thread.c: the threads of the Lisp world. One of them at a time has the
 * runtime, and it gives it up only at a safe point or to wait. */
enum lisp_turn { LISP_GO_ON, LISP_STOP, LISP_BREAK };
struct thread *lisp_first_thread(void (*main)(void));   /* the thread that the Lisp world starts on: it runs main */
enum lisp_turn lisp_thread_told(int may_stop);          /* told to stop, or Ctrl-C: and nothing else is done */
enum lisp_turn lisp_thread_safe_point(int may_stop);    /* from the evaluator's safe point: let another thread have its
                                                           turn, and say whether this one is to stop, or was interrupted */
void lisp_thread_turn(void);                            /* from a long sum in C: another thread has its turn, and nothing
                                                           is collected until this one is back */
enum lisp_turn lisp_thread_pass(int may_stop);          /* from a safe point that may not collect yet: give the turn up */
void lisp_thread_roots(void);                           /* for the collector: what the other threads hold */
void lisp_interrupt(enum lisp_interrupt source);        /* from its handler: the event of that source is signalled */

/* unsafe.c: the package CLARA.UNSAFE */
void lisp_unsafe_init(const struct framebuffer *fb);    /* the screen, for a driver in Lisp to draw on */

/* vm.c: the machine that compiled code runs on */
void lisp_compiled_watched(unsigned points);            /* for the self-test: a collection before each of the next so
                                                           many safe points that compiled code comes to */
void lisp_native_watched(unsigned points);              /* the same for the safe points of code for the processor */
int  lisp_compiled_watching(void);                      /* is the self-test still waiting for some of either? */
void lisp_native_counts(uint64_t *entered, uint64_t *stepped, uint64_t *slow); /* how often the processor has
                                                           been sent into code of its own, and how often that code
                                                           left an instruction, and a call of a function in Lisp,
                                                           to C */

/* native.c: code for the processor, the region of memory that it lies in,
 * and how the heap holds on to it */
struct lisp_code_state {
    uint64_t size;   /* bytes, from the first piece of code to the end of the last */
    uint64_t free;   /* of those, the bytes that hold none any more */
    uint64_t pieces; /* how many functions' code there is */
    uint64_t made;   /* and how many were ever made, on this boot */
};
void     lisp_native_init(void);                        /* what code for the processor calls is put where it finds it */
uint64_t lisp_native_entry(lisp code);                  /* where a function of that code is entered by such code, or 0 */
void     lisp_code_free(lisp address);                  /* from the collector: nothing holds that code any more */
void     lisp_code_state(struct lisp_code_state *state);
uint64_t lisp_code_bytes(void);                         /* for an image: how many bytes the code takes, as it lies, */
void     lisp_code_save(void *to);                      /* those bytes, */
int      lisp_code_restore(const void *from, uint64_t bytes); /* and an empty region made a copy of them; 0: no memory */
void     lisp_code_empty(void);                         /* and empty again */
int      lisp_code_holds(uint64_t address);             /* is that an address in code that is there? */

/* image.c: the heap as a file, and a file as the heap */
int  lisp_image_load(const struct boot_file *file);     /* 1: the heap and the roots are what that file holds. 0: they
                                                           are as they were, and the boot report says why */

/* builtin.c: the functions written in C */
#define LISP_MANY 255 /* for max: any number of arguments */
struct lisp_primitive {
    const char *name; /* in COMMON-LISP, or in the package named before a colon: external, or internal when it
                         begins with % */
    lisp (*fn)(unsigned argc, lisp *argv);
    uint8_t min, max; /* how many arguments it takes */
};
#define LISP_PRIMITIVE(name) lisp name(unsigned argc, lisp *argv)
LISP_PRIMITIVE(lisp_p_make_thread);
LISP_PRIMITIVE(lisp_p_current_thread);
LISP_PRIMITIVE(lisp_p_threadp);
LISP_PRIMITIVE(lisp_p_thread_name);
LISP_PRIMITIVE(lisp_p_thread_alive_p);
LISP_PRIMITIVE(lisp_p_all_threads);
LISP_PRIMITIVE(lisp_p_join_thread);
LISP_PRIMITIVE(lisp_p_destroy_thread);
LISP_PRIMITIVE(lisp_p_interrupt_thread);
LISP_PRIMITIVE(lisp_p_thread_yield);
LISP_PRIMITIVE(lisp_p_sleep);
LISP_PRIMITIVE(lisp_p_make_lock);
LISP_PRIMITIVE(lisp_p_acquire_lock);
LISP_PRIMITIVE(lisp_p_release_lock);
LISP_PRIMITIVE(lisp_p_make_event);
LISP_PRIMITIVE(lisp_p_signal_event);
LISP_PRIMITIVE(lisp_p_wait_event);
LISP_PRIMITIVE(lisp_p_interrupt_event);
LISP_PRIMITIVE(lisp_p_message_interrupt);
LISP_PRIMITIVE(lisp_p_serial_break);
LISP_PRIMITIVE(lisp_p_memory_8);
LISP_PRIMITIVE(lisp_p_memory_16);
LISP_PRIMITIVE(lisp_p_memory_32);
LISP_PRIMITIVE(lisp_p_memory_64);
LISP_PRIMITIVE(lisp_p_set_memory_8);
LISP_PRIMITIVE(lisp_p_set_memory_16);
LISP_PRIMITIVE(lisp_p_set_memory_32);
LISP_PRIMITIVE(lisp_p_set_memory_64);
LISP_PRIMITIVE(lisp_p_fill_memory_32);
LISP_PRIMITIVE(lisp_p_copy_memory);
LISP_PRIMITIVE(lisp_p_expand_bits_32);
LISP_PRIMITIVE(lisp_p_fill_rectangle_32);
LISP_PRIMITIVE(lisp_p_copy_rectangle_32);
LISP_PRIMITIVE(lisp_p_blend_shades_32);
LISP_PRIMITIVE(lisp_p_system_file);
LISP_PRIMITIVE(lisp_p_allocate_memory);
LISP_PRIMITIVE(lisp_p_free_memory);
LISP_PRIMITIVE(lisp_p_port_8);
LISP_PRIMITIVE(lisp_p_port_16);
LISP_PRIMITIVE(lisp_p_port_32);
LISP_PRIMITIVE(lisp_p_set_port_8);
LISP_PRIMITIVE(lisp_p_set_port_16);
LISP_PRIMITIVE(lisp_p_set_port_32);
LISP_PRIMITIVE(lisp_p_framebuffer);
LISP_PRIMITIVE(lisp_p_serial_device);
LISP_PRIMITIVE(lisp_p_serial_byte);
LISP_PRIMITIVE(lisp_p_take_screen);
LISP_PRIMITIVE(lisp_p_give_screen);
LISP_PRIMITIVE(lisp_p_map_memory);
LISP_PRIMITIVE(lisp_p_pci_configuration);
LISP_PRIMITIVE(lisp_p_keyboard_break);
LISP_PRIMITIVE(lisp_p_sha_512);
LISP_PRIMITIVE(lisp_p_ed25519);
LISP_PRIMITIVE(lisp_p_digest);
LISP_PRIMITIVE(lisp_p_hmac);
LISP_PRIMITIVE(lisp_p_aes_128_gcm_seal);
LISP_PRIMITIVE(lisp_p_aes_128_gcm_open);
LISP_PRIMITIVE(lisp_p_x25519);
LISP_PRIMITIVE(lisp_p_power_mod);
LISP_PRIMITIVE(lisp_p_ecdsa);
LISP_PRIMITIVE(lisp_p_internet_sum);
LISP_PRIMITIVE(lisp_p_start_state);
LISP_PRIMITIVE(lisp_p_power_off);
LISP_PRIMITIVE(lisp_p_reset);
LISP_PRIMITIVE(lisp_p_power_button);
LISP_PRIMITIVE(lisp_p_memory_string);
LISP_PRIMITIVE(lisp_p_string_bytes);
LISP_PRIMITIVE(lisp_p_string_memory);
LISP_PRIMITIVE(lisp_p_note_console);
LISP_PRIMITIVE(lisp_p_console_noted);
LISP_PRIMITIVE(lisp_p_heap_image);
LISP_PRIMITIVE(lisp_p_make_compiled_function);
LISP_PRIMITIVE(lisp_p_compiled_function_code);
LISP_PRIMITIVE(lisp_p_compiled_function_p);
LISP_PRIMITIVE(lisp_p_function_lambda_expression);
LISP_PRIMITIVE(lisp_p_variable_kind);
LISP_PRIMITIVE(lisp_p_mark_symbol_macro);
LISP_PRIMITIVE(lisp_p_mark_declaration);
LISP_PRIMITIVE(lisp_p_known_declaration);
LISP_PRIMITIVE(lisp_p_backtrace);
LISP_PRIMITIVE(lisp_p_call_places);
LISP_PRIMITIVE(lisp_p_call_variables);
LISP_PRIMITIVE(lisp_p_call_variable);
LISP_PRIMITIVE(lisp_p_set_call_variable);
LISP_PRIMITIVE(lisp_p_leave_call);
LISP_PRIMITIVE(lisp_p_step);
LISP_PRIMITIVE(lisp_p_native_layout);
LISP_PRIMITIVE(lisp_p_install_native_code);
LISP_PRIMITIVE(lisp_p_native_code_bytes);
LISP_PRIMITIVE(lisp_p_native_function);
LISP_PRIMITIVE(lisp_p_untranslated_code);
LISP_PRIMITIVE(lisp_p_native_functions);
extern const struct lisp_primitive lisp_primitives[];
extern const unsigned lisp_primitive_count;

/* lisp.c */
void lisp_init(struct boot_info *bi); /* the world: an image of it, if the boot volume had one, and otherwise empty */
void lisp_selftest(void);
void lisp_run(void); /* unless the world is an image's, load boot.lisp, check the evaluator, and load the console, the
                        drivers and the REPL; then start them, and listen until the input ends */
unsigned lisp_eval_texts(void); /* the evaluator's part of the self-test, again: how many texts it evaluated */
