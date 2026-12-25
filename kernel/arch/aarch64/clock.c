/* AArch64: the machine's own clock.
 *
 * QEMU's machine has a PL031, Arm's real-time clock (Arm DDI 0224): one
 * register that counts the seconds, which the firmware reads for its
 * GetTime. No table of ACPI names the device. On Arm, ACPI leaves the time
 * to the services of the firmware, and this kernel calls no service of the
 * firmware after the handoff: that would be the firmware's code, run with
 * the kernel's rights, in memory that the kernel maps as data.
 *
 * The firmware's map of memory has the device all the same. The firmware
 * reads the clock for as long as the machine runs, so the page of its
 * registers is a region of device memory in that map. The kernel looks at
 * each region of device memory that is one page long, for the eight
 * identification registers that a device of Arm's PrimeCell family has at
 * the end of its page, and takes the first that says PL031.
 *
 * The kernel reads the count and writes nothing: the device stays the
 * firmware's, and its page is mapped for reading only. What the count
 * starts from is the firmware's matter too, and kernel/timer.c does not
 * need to know. */
#include "arch.h"
#include "efi.h"

#define CLOCK_COUNT    0x000 /* RTCDR: how many seconds the clock has counted */
#define CLOCK_IDENTITY 0xfe0 /* eight registers of one byte each, four bytes apart: the device, and its family */

static const volatile uint32_t *g_clock; /* the registers of the PL031, or NULL */

/* The first four registers say which device: the part 0x031 in twelve
 * bits, and its designer 0x41, Arm, in the next eight. The four bits
 * after those are the revision, which can be any. The last four registers
 * say the family, and are the same bytes for each of its devices. */
static int is_pl031(const volatile uint32_t *page)
{
    static const uint8_t family[4] = { 0x0d, 0xf0, 0x05, 0xb1 };
    const volatile uint32_t *identity = page + CLOCK_IDENTITY / 4;

    for (unsigned i = 0; i < 4; i++)
        if ((identity[4 + i] & 0xff) != family[i])
            return 0;
    return (identity[0] & 0xff) == 0x31 && (identity[1] & 0xff) == 0x10 && (identity[2] & 0x0f) == 0x04;
}

void arch_clock_init(const struct boot_info *bi)
{
    uint64_t regions = bi->desc_size ? bi->memory_map_size / bi->desc_size : 0;

    for (uint64_t i = 0; i < regions && !g_clock; i++) {
        const EFI_MEMORY_DESCRIPTOR *d = efi_region(bi->memory_map, bi->desc_size, i);
        uint64_t page = d->PhysicalStart;

        /* A page that something has mapped by now is some other driver's device. */
        if (d->Type != EfiMemoryMappedIO || d->NumberOfPages != 1 || page < LOW_LIMIT || (page & (PAGE_SIZE - 1)) ||
            pmm_is_ram(page) || vm_lookup(page))
            continue;
        vm_map(page, page, 1, VM_DEVICE);
        if (is_pl031((const volatile uint32_t *)(uintptr_t)page))
            g_clock = (const volatile uint32_t *)(uintptr_t)page;
        else
            vm_unmap(page, 1);
    }
    if (g_clock)
        kprintf("clock: the machine's own clock is a PL031 at %p\n", (const void *)g_clock);
    else
        kprintf("clock: the machine has no clock that the kernel knows: the time goes on by the ticks\n");
}

int arch_clock_read(uint64_t *seconds)
{
    if (!g_clock)
        return 0;
    *seconds = g_clock[CLOCK_COUNT / 4];
    return 1;
}
