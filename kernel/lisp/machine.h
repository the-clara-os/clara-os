/* What entry.S has to know of the Lisp runtime, for the two routines there
 * that stand between C and code for the processor: where a few words lie.
 * Numbers and nothing else, so that the assembler can read this too;
 * native.c holds each of them against the struct that it is taken from. */
#pragma once

#define MACHINE_SP        0   /* struct lisp_machine: the top of the value stack, */
#define MACHINE_ATTENTION 40  /* and the word that says a safe point has something to look at */
#define MACHINE_ENTERED   336 /* and the record of the last entry from C into code for the processor */

/* From the tagged address of an object: */
#define OBJECT_TYPE       (-5) /* the lowest byte of its header, which says what it is */
#define SYMBOL_FUNCTION   29  /* a symbol's function */
#define FUNCTION_ENTRY    27  /* a function's entry for code of the processor's, or 0 */
#define TAG_SYMBOL        3
#define TAG_OBJECT        5
#define TYPE_FUNCTION     6   /* LISP_FUNCTION */

/* Code for the processor begins the same way on both architectures, in
 * as many bytes (lisp/native.lisp): at the code's first byte it is
 * entered from C, with the call's local variables made already; */
#define NATIVE_LEAVE      12  /* here a call ends that an exit is passing through; */
#define NATIVE_FAST       20  /* and here it is entered by other code for the processor, with the arguments
                                 where they were pushed. This is the address that a function keeps. */

/* A call of code for the processor keeps a few words on the processor's own
 * stack ((:save), lisp/arm64.lisp and lisp/x86-64.lisp). The debugger finds
 * the return address of a call with these numbers (issue #759, vm.c). */
#if defined(__aarch64__)
#define NATIVE_FRAME      32  /* the bytes that one call keeps there */
#define NATIVE_RETURN     8   /* from the lowest of them: where the call returns to, */
#define NATIVE_CALLER     16  /* and the local variables of the call that made it */
#else
#define NATIVE_FRAME      64
#define NATIVE_RETURN     56
#define NATIVE_CALLER     48
#endif
