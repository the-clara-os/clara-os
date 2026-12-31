#include "arch.h"

const char *const arch_name = "aarch64";
const char *const arch_kernel = "BOOTAA64.EFI";
const char *const arch_feature = "ARM64";

static size_t append(char *buffer, size_t size, size_t at, const char *s)
{
    while (*s && at + 1 < size)
        buffer[at++] = *s++;
    return at;
}

static size_t append_hex(char *buffer, size_t size, size_t at, unsigned value)
{
    static const char digits[] = "0123456789ABCDEF";
    char nibbles[8];
    int n = 0;

    do {
        nibbles[n++] = digits[value & 0xf];
        value >>= 4;
    } while (value && n < 8);
    for (int i = n - 1; i >= 0 && at + 1 < size; i--)
        buffer[at++] = nibbles[i];
    return at;
}

/* The processor's name for MACHINE-VERSION (builtin.c, issue #617). MIDR_EL1
 * gives a maker and a part in numbers (ARM Architecture Reference Manual,
 * D23.2.101): a small table turns the ones it knows into words, and the
 * numbers stand for a part that it does not, after the maker when it knows
 * that much. The register is always there, so MACHINE-VERSION is never NIL
 * on this machine. */
size_t arch_processor(char *buffer, size_t size)
{
    static const struct { uint8_t implementer; const char *maker; } makers[] = {
        { 0x41, "ARM" },      { 0x42, "Broadcom" }, { 0x43, "Cavium" },   { 0x48, "HiSilicon" },
        { 0x4e, "NVIDIA" },   { 0x50, "Ampere" },   { 0x51, "Qualcomm" }, { 0x53, "Samsung" },
        { 0x56, "Marvell" },  { 0x61, "Apple" },    { 0x66, "Faraday" },  { 0x69, "Intel" },
    };
    static const struct { uint8_t implementer; uint16_t part; const char *name; } cores[] = {
        { 0x41, 0xd03, "Cortex-A53" }, { 0x41, 0xd05, "Cortex-A55" }, { 0x41, 0xd07, "Cortex-A57" },
        { 0x41, 0xd08, "Cortex-A72" }, { 0x41, 0xd09, "Cortex-A73" }, { 0x41, 0xd0a, "Cortex-A75" },
        { 0x41, 0xd0b, "Cortex-A76" }, { 0x41, 0xd0c, "Neoverse-N1" }, { 0x41, 0xd0d, "Cortex-A77" },
        { 0x41, 0xd40, "Neoverse-V1" }, { 0x41, 0xd41, "Cortex-A78" }, { 0x41, 0xd49, "Neoverse-N2" },
        { 0x61, 0x022, "Apple M1" },    { 0x61, 0x032, "Apple M2" },   { 0x61, 0x049, "Apple M3" },
    };
    uint64_t midr;
    unsigned implementer, part;
    const char *maker = 0, *name = 0;
    size_t at = 0;

    if (!size)
        return 0;
    __asm__ volatile("mrs %0, midr_el1" : "=r"(midr));
    implementer = (unsigned)((midr >> 24) & 0xff);
    part = (unsigned)((midr >> 4) & 0xfff);
    for (size_t i = 0; i < sizeof makers / sizeof makers[0]; i++)
        if (makers[i].implementer == implementer) {
            maker = makers[i].maker;
            break;
        }
    for (size_t i = 0; i < sizeof cores / sizeof cores[0]; i++)
        if (cores[i].implementer == implementer && cores[i].part == part) {
            name = cores[i].name;
            break;
        }
    if (maker)
        at = append(buffer, size, at, maker);
    else {
        at = append(buffer, size, at, "processor 0x");
        at = append_hex(buffer, size, at, implementer);
    }
    at = append(buffer, size, at, " ");
    if (name)
        at = append(buffer, size, at, name);
    else {
        at = append(buffer, size, at, "part 0x");
        at = append_hex(buffer, size, at, part);
    }
    buffer[at] = '\0';
    return at;
}

/* PL011 UART of the QEMU/UTM "virt" machine. The address is assumed, not
 * read from ACPI yet (ROADMAP.md). */
#define UART_BASE   0x09000000ULL
#define UARTDR      (*(volatile uint32_t *)(UART_BASE + 0x00))
#define UARTFR      (*(volatile uint32_t *)(UART_BASE + 0x18))
#define UARTLCR_H   (*(volatile uint32_t *)(UART_BASE + 0x2c))
#define UARTCR      (*(volatile uint32_t *)(UART_BASE + 0x30))
#define UARTFR_BUSY (1u << 3)
#define UARTFR_RXFE (1u << 4)
#define UARTFR_TXFF (1u << 5)
#define UARTLCR_H_FEN (1u << 4)
#define UARTCR_UARTEN (1u << 0)

/* The firmware has configured the UART (115200 8N1), but with room for one
 * character in each direction. Nothing interrupts for a character yet: the
 * port is looked at a hundred times a second (console.c), and whatever
 * arrives between two looks has to wait in the UART. So its FIFOs are
 * switched on, which the line control register may only be told while the
 * UART is off and has sent what it was sending (PL011 Technical Reference
 * Manual, 3.3.8). */
void arch_early_init(void)
{
    uint32_t control;

    __asm__ volatile("msr daifset, #0xf" ::: "memory");
    control = UARTCR;
    UARTCR = control & ~UARTCR_UARTEN;
    while (UARTFR & UARTFR_BUSY)
        ;
    UARTLCR_H |= UARTLCR_H_FEN;
    UARTCR = control;
}

void arch_serial_putc(char c)
{
    while (UARTFR & UARTFR_TXFF)
        ;
    UARTDR = (uint8_t)c;
}

int arch_serial_getc(void)
{
    return UARTFR & UARTFR_RXFE ? -1 : (int)(UARTDR & 0xff); /* the bits above are error flags */
}

const char *const arch_serial_kind = "PL011";
const uint64_t arch_serial_base = UART_BASE;

/* The firmware of these machines reads no memory that it calls free. */
const uint64_t arch_kept_frame = 0;

/* There are no I/O ports on this architecture: every device is in memory. */
int arch_port_read(uint16_t port, unsigned size, uint32_t *value)
{
    (void)port;
    (void)size;
    (void)value;
    return 0;
}

int arch_port_write(uint16_t port, unsigned size, uint32_t value)
{
    (void)port;
    (void)size;
    (void)value;
    return 0;
}

void arch_map_devices(void)
{
    vm_map(UART_BASE, UART_BASE, 1, VM_WRITE | VM_DEVICE);
}

void arch_halt(void)
{
    __asm__ volatile("msr daifset, #0xf");
    interrupt_quiet();
    for (;;)
        __asm__ volatile("wfi");
}

/* The first argument travels in x0. The frame pointer and the link register
 * are cleared: there is no frame above fn and nowhere for it to return to.
 * The processor has two stack pointers at EL1, and the firmware runs on
 * SP_EL1. The kernel proper takes SP_EL0, selected here, and keeps SP_EL1
 * for its exception handlers (exception.c). */
void arch_switch_stack(void *top, void (*fn)(struct boot_info *), struct boot_info *arg)
{
    register struct boot_info *x0 __asm__("x0") = arg;
    register void *x9 __asm__("x9") = top;
    register void (*x10)(struct boot_info *) __asm__("x10") = fn;

    __asm__ volatile("msr spsel, #0\n"
                     "mov sp, x9\n"
                     "mov x29, xzr\n"
                     "mov x30, xzr\n"
                     "br x10"
                     : : "r"(x0), "r"(x9), "r"(x10));
    __builtin_unreachable();
}
