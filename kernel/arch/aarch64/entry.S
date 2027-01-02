/* AArch64: where the processor enters the kernel when it takes an exception
 * (Arm ARM, section D1.3), and the probes that the fault self-test provokes
 * exceptions with.
 *
 * The processor has two stack pointers at EL1. The kernel proper runs on
 * SP_EL0. An exception switches to SP_EL1, so a handler always has a stack
 * to run on, even when the exception is the first stack overflowing. */
#include "arch.h"
#include "lisp/machine.h"

    .text

/* The vector table: sixteen entries of 128 bytes, four kinds of exception
 * (synchronous, IRQ, FIQ, SError) from each of four places. An entry makes
 * room for a struct frame, frees two registers, notes its own number, and
 * leaves the rest to exception_entry. */
    .macro vector number
    .balign 128
    sub sp, sp, #FRAME_SIZE
    stp x0, x1, [sp]
    mov x0, #\number
    b exception_entry
    .endm

    .globl exception_vectors
    .balign 2048
exception_vectors:
    vector 0    /* from the kernel proper, on SP_EL0 */
    vector 1
    vector 2
    vector 3
    vector 4    /* from an exception handler, on SP_EL1 */
    vector 5
    vector 6
    vector 7
    vector 8    /* from EL0 in 64-bit state: there is no such code */
    vector 9
    vector 10
    vector 11
    vector 12   /* from EL0 in 32-bit state: nor such */
    vector 13
    vector 14
    vector 15

/* Complete the frame (arch.h), hand its address to C, and resume with
 * whatever the frame holds afterwards. */
    .balign 128
exception_entry:
    stp x2, x3, [sp, #16]
    stp x4, x5, [sp, #32]
    stp x6, x7, [sp, #48]
    stp x8, x9, [sp, #64]
    stp x10, x11, [sp, #80]
    stp x12, x13, [sp, #96]
    stp x14, x15, [sp, #112]
    stp x16, x17, [sp, #128]
    stp x18, x19, [sp, #144]
    stp x20, x21, [sp, #160]
    stp x22, x23, [sp, #176]
    stp x24, x25, [sp, #192]
    stp x26, x27, [sp, #208]
    stp x28, x29, [sp, #224]
    mrs x1, sp_el0
    mrs x2, elr_el1
    mrs x3, spsr_el1
    stp x30, x1, [sp, #240]
    stp x2, x3, [sp, #256]
    stp x0, xzr, [sp, #272]
    mov x0, sp
    mov x29, xzr                    /* no frame above this one for a debugger to follow */
    bl exception_dispatch
    ldp x2, x3, [sp, #256]
    ldp x30, x1, [sp, #240]
    msr spsr_el1, x3
    msr elr_el1, x2
    msr sp_el0, x1
    ldp x28, x29, [sp, #224]
    ldp x26, x27, [sp, #208]
    ldp x24, x25, [sp, #192]
    ldp x22, x23, [sp, #176]
    ldp x20, x21, [sp, #160]
    ldp x18, x19, [sp, #144]
    ldp x16, x17, [sp, #128]
    ldp x14, x15, [sp, #112]
    ldp x12, x13, [sp, #96]
    ldp x10, x11, [sp, #80]
    ldp x8, x9, [sp, #64]
    ldp x6, x7, [sp, #48]
    ldp x4, x5, [sp, #32]
    ldp x2, x3, [sp, #16]
    ldp x0, x1, [sp]
    add sp, sp, #FRAME_SIZE
    eret

/* The probes: each tries one access that the page tables may refuse and
 * returns 0 when it went through. When it faults, the handler restores the
 * stack pointer and the return address noted here and resumes at
 * probe_failed, which returns 1 to the probe's caller. */
    .macro probe_start
    adrp x9, probe_return
    add x9, x9, :lo12:probe_return
    mov x10, sp
    stp x10, x30, [x9]
    .endm

    .globl arch_probe_read          /* int arch_probe_read(uint64_t addr) */
arch_probe_read:
    probe_start
    ldrb w9, [x0]
    mov x0, #0
    ret

    .globl arch_probe_write         /* int arch_probe_write(uint64_t addr, uint8_t value) */
arch_probe_write:
    probe_start
    strb w1, [x0]
    mov x0, #0
    ret

    .globl arch_probe_exec          /* int arch_probe_exec(uint64_t addr): call it */
arch_probe_exec:
    probe_start
    stp x29, x30, [sp, #-16]!
    blr x0
    ldp x29, x30, [sp], #16
    mov x0, #0
    ret

    .globl arch_probe_push          /* int arch_probe_push(uint64_t sp): push with the stack pointer there */
arch_probe_push:
    probe_start
    mov sp, x0
    str x1, [sp, #-16]!
    mov sp, x10
    mov x0, #0
    ret

    .globl arch_probe_nothing       /* void arch_probe_nothing(void): code that is safe to call */
arch_probe_nothing:
    ret

    .globl probe_failed
probe_failed:
    mov x0, #1
    ret

/* Code for the processor (kernel/lisp/native.c, lisp/native.lisp): what the
 * Lisp world makes of its functions, and what the two routines here stand
 * between C and. Such code keeps five registers for itself, which a
 * function in C leaves as it found them:
 *
 *   x19  the address of lisp_machine: everything of the kernel's is reached from it
 *   x20  the top of the value stack, while the code runs; lisp_machine has it across a call into C
 *   x21  the local variables of the call that is running
 *   x22  the constants of its function
 *   x23  NIL
 *
 * and passes what it has in hand in x0 to x3. A function of such code is
 * entered with itself in x0. It returns its first value there, with the
 * value stack cut back to where the function stood on it. */

/* lisp lisp_native_enter(const void *code, lisp *locals, lisp function, struct lisp_machine *machine, lisp nil)
 * From C into such code: a call whose local variables are made already
 * (lisp_call_compiled).
 *
 * The lowest word that this keeps on the stack is a record of the entry
 * (struct lisp_entry, lisp.h): it says where the record of the entry
 * before this one is. The machine has the newest record. The calls that
 * the entered code makes itself lie right below the record, so the
 * debugger finds the return address of each of them (issue #759). x24
 * keeps the older record for the way out: the code never uses x24. */
    .globl lisp_native_enter
lisp_native_enter:
    sub sp, sp, #80
    stp x29, x30, [sp, #16]
    stp x19, x20, [sp, #32]
    stp x21, x22, [sp, #48]
    stp x23, x24, [sp, #64]
    ldr x24, [x3, #MACHINE_ENTERED]
    str x24, [sp]
    mov x10, sp
    str x10, [x3, #MACHINE_ENTERED]
    mov x9, x0
    mov x21, x1
    mov x0, x2
    mov x19, x3
    mov x23, x4
    ldr x20, [x19, #MACHINE_SP]
    blr x9
    .globl lisp_native_entered
lisp_native_entered:                /* the entered call returns here */
    str x24, [x19, #MACHINE_ENTERED]
    ldp x23, x24, [sp, #64]
    ldp x21, x22, [sp, #48]
    ldp x19, x20, [sp, #32]
    ldp x29, x30, [sp, #16]
    add sp, sp, #80
    ret

/* A call of such code returns here when the debugger steps out of it
 * (issue #759). The debugger wrote this address over the return address
 * that the call kept (lisp_p_step, vm.c). The call has returned as each
 * call does: its first value is in x0, and the value stack is cut back.
 * C shows the values and says where the call returns to
 * (lisp_native_returned). A call that nobody steps out of never comes
 * here, so it pays nothing. */
    .globl lisp_native_out
lisp_native_out:
    stp x29, x30, [sp, #-32]!
    str x0, [sp, #16]
    str x20, [x19, #MACHINE_SP]
    add x0, sp, #16                 /* C can change the value: NIL when an exit is under way */
    bl lisp_native_returned
    mov x30, x0
    ldr x20, [x19, #MACHINE_SP]
    ldr x0, [sp, #16]
    ldr x29, [sp], #32
    ret

/* How such code calls a function: the function, or the symbol that names
 * it, and after it x1 arguments are on top of the value stack. When what
 * is called is such code too, and no safe point has anything to look at,
 * this goes straight on into it, and it returns to whoever called this.
 * Everything else is C's to sort out: another kind of function, something
 * that is no function, a safe point (lisp_native_slow_call, which is told
 * how many arguments there are and whose call this is, by its local
 * variables). */
    .globl lisp_native_call
lisp_native_call:
    sub x9, x20, x1, lsl #3         /* the first argument */
    ldur x0, [x9, #-8]
    and x10, x0, #7
    cmp x10, #TAG_SYMBOL
    b.ne 1f
    ldur x0, [x0, #SYMBOL_FUNCTION]
    and x10, x0, #7
1:  cmp x10, #TAG_OBJECT
    b.ne 2f
    ldurb w10, [x0, #OBJECT_TYPE]
    cmp w10, #TYPE_FUNCTION
    b.ne 2f
    ldur x10, [x0, #FUNCTION_ENTRY]
    cbz x10, 2f
    ldr w11, [x19, #MACHINE_ATTENTION]
    cbnz w11, 2f
    stur x0, [x9, #-8]              /* the function itself, in use for as long as it runs */
    br x10
2:  stp x29, x30, [sp, #-16]!
    str x20, [x19, #MACHINE_SP]
    mov x0, x1
    mov x1, x21
    bl lisp_native_slow_call
    ldr x20, [x19, #MACHINE_SP]
    ldp x29, x30, [sp], #16
    ret

    .bss
    .globl probe_return
    .balign 8
probe_return:
    .quad 0, 0
