/* Time, so far, is a count of ticks. The architecture programs a timer to
 * interrupt TIMER_HZ times a second (kernel/arch/<arch>/interrupt.c), and
 * each interrupt calls timer_tick. The tick is also what wakes the threads
 * that sleep, moves the processor from one thread to the next, and looks
 * at the serial port for what has been typed. A Lisp thread can wait for
 * it, like for any interrupt (lisp/thread.c). */
#include "kernel.h"
#include "lisp/lisp.h"

static volatile uint64_t g_ticks;
static uint64_t g_clock, g_clock_ticks; /* what time it was, in seconds since 1970 began, and at which tick that was */
static int g_device;      /* the machine has a clock of its own, and the time goes by it (arch/<arch>/clock.c) */
static int64_t g_ahead;   /* how many seconds the firmware's time is ahead of that clock's count */
static uint64_t g_looked; /* the tick at which that clock was last read */

void timer_tick(void)
{
    g_ticks++;
    console_tick();
    thread_tick(g_ticks);
    lisp_interrupt(LISP_INTERRUPT_TIMER);
}

uint64_t timer_ticks(void)
{
    return g_ticks;
}

/* The time of day is what the firmware's clock said as the machine was
 * taken, and the seconds since: by the machine's own clock when the kernel
 * has a driver for it, and by the ticks. A day is counted from the first
 * of March of a year that could be divided by 400, where the leap days
 * fall at the ends of the years, of the fours of years and of the
 * centuries; and 719468 such days had gone by when 1970 began. */
uint64_t timer_seconds(unsigned year, unsigned month, unsigned day, unsigned hour, unsigned minute, unsigned second)
{
    uint64_t years = year - (month <= 2), months = month > 2 ? month - 3 : month + 9, days;

    days = years / 400 * 146097 + years % 400 * 365 + years % 400 / 4 - years % 400 / 100 + (153 * months + 2) / 5 + day - 1 - 719468;
    return days * 86400 + hour * 3600 + minute * 60 + second;
}

void timer_set_clock(const struct boot_clock *clock)
{
    if (!clock->known)
        return;
    g_clock = (uint64_t)((int64_t)timer_seconds(clock->year, clock->month, clock->day, clock->hour, clock->minute,
                                                clock->second) + clock->behind * 60);
    g_clock_ticks = g_ticks;
}

/* What time it is by the ticks, in whole seconds. */
static uint64_t counted(void)
{
    return g_clock + (g_ticks - g_clock_ticks) / TIMER_HZ;
}

/* The ticks stop while the machine stands still: QEMU counts none for a
 * machine that it has paused, and the time was behind by the length of
 * each pause until the machine was started again (issue #207). The
 * machine's own clock goes on, so the time is held against it here.
 *
 * That clock says whole seconds: the second that it says has begun, and
 * the next has not. A time by the ticks that is before that second moves
 * up to its start. A time by the ticks that is after that second moves
 * back to its last tick, which no reading has shown yet under QEMU, where
 * the ticks and the clock are both the host's. The time by the ticks
 * stays when it is in that second. So the time is less than a second from
 * the clock's after each look, and the look costs one read of a register
 * on AArch64 and some twenty on x86_64.
 *
 * Interrupts are off for the look: a tick between the read and the
 * arithmetic would make the time a tick wrong, and two threads would read
 * the PC's clock through each other. */
static void look(void)
{
    uint64_t count, now;
    int on = arch_interrupts_off();

    g_looked = g_ticks;
    if (arch_clock_read(&count)) {
        count = (uint64_t)((int64_t)count + g_ahead);
        now = counted();
        if (now < count) {
            g_clock = count;
            g_clock_ticks = g_ticks;
        } else if (now > count) {
            g_clock = count;
            g_clock_ticks = g_ticks - (TIMER_HZ - 1);
        }
    }
    if (on)
        arch_interrupts_on();
}

/* The firmware said what time it is, and the machine's own clock counts
 * the seconds from then on. The two are one clock on each machine that
 * was looked at: the firmware reads the same device. The kernel does not
 * count the time between the firmware's reading and its first tick, and
 * the firmware can know of a time zone that the device does not. So the
 * difference between the time by the ticks and the device's count is
 * taken to the nearest quarter of an hour, which is what a time zone is
 * made of, and the device's count and that difference are the time. The
 * second and a part that the handoff left the time behind by go with it.
 *
 * A machine whose firmware said no time has no time, as before: the
 * device's count alone is not taken for one. */
void timer_find_clock(const struct boot_info *bi)
{
    uint64_t count;
    int64_t ahead;

    arch_clock_init(bi);
    if (!g_clock || !arch_clock_read(&count))
        return;
    ahead = (int64_t)counted() - (int64_t)count;
    g_ahead = (ahead < 0 ? ahead - 450 : ahead + 450) / 900 * 900;
    g_device = 1;
    look();
    if (g_ahead)
        kprintf("clock: the time goes on by that clock, read again when the time is asked for; the firmware's time is "
                "%llu minutes %s its count\n", (uint64_t)(g_ahead < 0 ? -g_ahead : g_ahead) / 60,
                g_ahead < 0 ? "behind" : "ahead of");
    else
        kprintf("clock: the time goes on by that clock, read again when the time is asked for\n");
}

/* The machine's own clock is read when somebody asks what time it is, and
 * a second after the last look at the earliest. A machine that stood still
 * has the right time at the first ask after it. */
uint64_t timer_clock(void)
{
    if (g_device && g_ticks - g_looked >= TIMER_HZ)
        look();
    return g_clock ? counted() : 0;
}

/* Let interrupts in and sleep until a few ticks have gone by. Nothing here
 * measures how long that takes, so it passes on a machine of any speed; a
 * timer that never interrupts leaves the boot waiting here for good, and
 * the boot test fails on its timeout. Interrupts stay on afterwards.
 *
 * This runs before thread_init, with no other thread to hand the
 * processor to, and waits the way the idle thread does. A tick that
 * arrives between the look at the count and arch_wait is slept through,
 * which costs one tick here; after thread_init there is thread_sleep,
 * where that cannot happen. */
void timer_selftest(void)
{
    enum { TICKS = 3 };
    uint64_t start = g_ticks;

    arch_interrupts_on();
    while (g_ticks - start < TICKS)
        arch_wait();
    kprintf("timer: self-test passed, %u ticks counted with interrupts on\n", TICKS);
}
