/* x86_64: the machine's own clock.
 *
 * A PC has had the same clock since the AT, the MC146818 and what took its
 * place, behind two I/O ports: the number of a register is written to
 * port 0x70, and its byte is read from port 0x71. Six registers hold the
 * second, the minute, the hour, the day of the month, the month and the
 * last two digits of the year. The FADT says which register holds the
 * century, when one does, and says in a flag when the machine has no such
 * clock at all (ACPI 6.5, 5.2.9).
 *
 * Bit 7 of register A says that the clock is about to move its registers
 * on, and what is read then can be half of one second and half of the
 * next. So the registers are read when that bit is clear, and read again
 * until two readings are the same.
 *
 * Register B says how the numbers are written: two decimal digits of four
 * bits each unless bit 2 is set, and an hour of twelve, with bit 7 of it
 * set in the afternoon, unless bit 1 is set. QEMU's clock writes decimal
 * digits and an hour of twenty-four, and those are what was tried.
 *
 * The kernel reads and writes nothing but the number of a register: the
 * clock stays the firmware's to set. A number below 0x80 at port 0x70
 * leaves the interrupt that cannot be masked on, which is how the firmware
 * left it. */
#include "acpi.h"
#include "arch.h"

#define CLOCK_INDEX 0x70
#define CLOCK_DATA  0x71

enum { SECOND = 0x00, MINUTE = 0x02, HOUR = 0x04, DAY = 0x07, MONTH = 0x08, YEAR = 0x09, STATUS_A = 0x0a, STATUS_B = 0x0b };

#define A_MOVING   0x80 /* register A: the registers are about to change */
#define B_HOURS_24 0x02 /* register B: the hour counts to 23 */
#define B_BINARY   0x04 /*   and the numbers are binary */
#define HOUR_PM    0x80 /* the hour, where it counts to 12: the afternoon */

struct reading {
    uint8_t second, minute, hour, day, month, year, century, how;
};

static int g_there;       /* the machine has the clock, and it said a time when it was found */
static uint8_t g_century; /* the register that holds the century, or 0 */

static uint8_t clock_register(uint8_t number)
{
    outb(CLOCK_INDEX, number);
    return inb(CLOCK_DATA);
}

static void read_registers(struct reading *r)
{
    for (unsigned i = 0; i < 100000 && (clock_register(STATUS_A) & A_MOVING); i++)
        ;
    r->second = clock_register(SECOND);
    r->minute = clock_register(MINUTE);
    r->hour = clock_register(HOUR);
    r->day = clock_register(DAY);
    r->month = clock_register(MONTH);
    r->year = clock_register(YEAR);
    r->century = g_century ? clock_register(g_century) : 0;
    r->how = clock_register(STATUS_B);
}

static unsigned number(uint8_t byte, int binary)
{
    return binary ? byte : (byte >> 4) * 10u + (byte & 15);
}

/* The time that a reading says, in seconds since 1970 began, or 0 when it
 * says none. A clock with no register for the century is in the years
 * from 2000 to 2099. */
static uint64_t seconds_of(const struct reading *r)
{
    int binary = r->how & B_BINARY;
    unsigned second = number(r->second, binary), minute = number(r->minute, binary);
    unsigned hour = number((uint8_t)(r->hour & 0x7f), binary);
    unsigned day = number(r->day, binary), month = number(r->month, binary);
    unsigned year = (g_century ? number(r->century, binary) : 20) * 100 + number(r->year, binary);

    if (!(r->how & B_HOURS_24)) {
        if (hour < 1 || hour > 12)
            return 0;
        hour = hour % 12 + (r->hour & HOUR_PM ? 12 : 0);
    }
    if (year < 1970 || year > 9999 || month < 1 || month > 12 || day < 1 || day > 31 || hour > 23 || minute > 59 ||
        second > 59)
        return 0;
    return timer_seconds(year, month, day, hour, minute, second);
}

static int same(const struct reading *a, const struct reading *b)
{
    return a->second == b->second && a->minute == b->minute && a->hour == b->hour && a->day == b->day &&
           a->month == b->month && a->year == b->year && a->century == b->century && a->how == b->how;
}

int arch_clock_read(uint64_t *seconds)
{
    struct reading one, other;

    if (!g_there)
        return 0;
    read_registers(&other);
    for (unsigned tries = 0; tries < 5; tries++) {
        one = other;
        read_registers(&other);
        if (same(&one, &other)) {
            *seconds = seconds_of(&one);
            return *seconds != 0;
        }
    }
    return 0;
}

/* The arithmetic of a reading, on readings that no clock gave. */
static void selftest(void)
{
    static const struct {
        struct reading r;
        uint64_t seconds;
    } cases[] = {
        { { 0x56, 0x34, 0x12, 0x25, 0x12, 0x26, 0x20, B_HOURS_24 }, 1798202096 }, /* 2026-12-25 12:34:56, in decimal digits */
        { { 56, 34, 12, 25, 12, 26, 20, B_HOURS_24 | B_BINARY }, 1798202096 },    /* the same, binary */
        { { 0x56, 0x34, 0x12 | HOUR_PM, 0x25, 0x12, 0x26, 0x20, 0 }, 1798202096 }, /* 12 in the afternoon is noon */
        { { 0x56, 0x34, 0x12, 0x25, 0x12, 0x26, 0x20, 0 }, 1798158896 },          /* 12 in the morning is midnight */
        { { 0x00, 0x00, 0x01 | HOUR_PM, 0x29, 0x02, 0x24, 0x20, 0 }, 1709211600 }, /* 2024-02-29 13:00:00 */
        { { 0x00, 0x00, 0x00, 0x01, 0x01, 0x70, 0x19, B_HOURS_24 }, 0 },          /* 1970 began: 0, which is no time */
        { { 0x60, 0x00, 0x00, 0x01, 0x01, 0x26, 0x20, B_HOURS_24 }, 0 },          /* no second 60 */
        { { 0x00, 0x00, 0x13, 0x01, 0x01, 0x26, 0x20, 0 }, 0 },                   /* no hour 13 of twelve */
        { { 0x00, 0x00, 0x00, 0x01, 0x13, 0x26, 0x20, B_HOURS_24 }, 0 },          /* no month 13 */
    };
    uint8_t kept = g_century;

    g_century = 0x32;
    for (unsigned i = 0; i < sizeof cases / sizeof cases[0]; i++)
        if (seconds_of(&cases[i].r) != cases[i].seconds)
            panic("clock self-test: reading %u is %llu seconds, not %llu", i, seconds_of(&cases[i].r), cases[i].seconds);
    g_century = 0;
    if (seconds_of(&cases[0].r) != cases[0].seconds)
        panic("clock self-test: a clock with no century is not in the years from 2000");
    g_century = kept;
}

void arch_clock_init(const struct boot_info *bi)
{
    const struct acpi_fadt *fadt = acpi_fadt();
    uint64_t seconds;

    (void)bi;
    selftest();
    if (fadt && (fadt->pc_boot_flags & ACPI_FADT_PC_NO_CLOCK)) {
        kprintf("clock: ACPI says that the machine has no clock of a PC: the time goes on by the ticks\n");
        return;
    }
    /* A register from 0x0e to 0x7f can hold the century: the first fourteen are the clock's own. */
    g_century = fadt && fadt->century >= 0x0e && fadt->century < 0x80 ? fadt->century : 0;
    g_there = 1;
    if (!arch_clock_read(&seconds)) {
        g_there = 0;
        kprintf("clock: the clock of the PC, behind the ports 0x70 and 0x71, says no time: the time goes on by the ticks\n");
        return;
    }
    kprintf("clock: the machine's own clock is the clock of a PC, behind the ports 0x70 and 0x71\n");
}
