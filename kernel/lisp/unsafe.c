/* The package CLARA.UNSAFE: what a driver written in Lisp needs and no
 * other program should have. Memory by its address, the I/O ports of the
 * machines that have them, page frames of its own, and the facts about
 * the machine that the firmware gave the substrate at boot.
 *
 * Lisp cannot make a pointer of an integer, and that is what keeps one
 * program out of another's objects, there being no page tables between
 * them (DESIGN.md). These functions are the exception, all of it in one
 * package, so that who uses it can be found by looking for its name. A
 * mistake here is a mistake in the kernel: a write through a wrong address
 * lands wherever that address is, in an object or in a page table.
 *
 * One mistake is caught, because it is the commonest and costs little to
 * look for: an address where nothing is mapped is an error, not a fault
 * that stops the machine. A write to memory that is mapped read-only still
 * is one.
 *
 * Interrupts reach Lisp as events (thread.c): INTERRUPT-EVENT gives the
 * event that a source of interrupts signals, and a thread waits for it
 * like for any other. */
#include "acpi.h"
#include "lisp.h"

#define NIL LISP_NIL
#define T   lisp_roots.t

/* The most that a rectangle of pixels can be, as the functions below take
 * one: pixels in a row and rows, and bytes from one row to the next. */
#define SIDE_LIMIT  (1 << 16)
#define PITCH_LIMIT (1 << 24)

static const struct framebuffer *g_screen;

void lisp_unsafe_init(const struct framebuffer *fb)
{
    g_screen = fb;
}

/* A long step over memory, the sum or the copy of megabytes, is taken in
 * pieces, and between two of them the thread comes to a safe point when
 * something waits to be looked at: another thread whose turn it is, the
 * collector, a Ctrl-C. Otherwise nothing else runs for as long as the step
 * takes, and a sound card that plays by the clock is given nothing to play
 * meanwhile (issue #89). 1 to go on, and 0 when the thread is on its way
 * out, as lisp_safe_point says: the caller returns, with what it has done
 * so far done. Nothing holds an object across it here: what such a step
 * works on is memory by its address. A piece is short enough to be nothing
 * to wait for where the machine is emulated, and long enough to cost a
 * step nothing: a look at one word. */
enum { SUM_PIECE = 1 << 16, COPY_PIECE = 1 << 20 };

static int between(void)
{
    return !lisp_attention || lisp_safe_point();
}

/* An address, a count or a port from Lisp: an integer that is not
 * negative, and that fits a fixnum, which is more than any of the three
 * comes to. Says 0 after failing. */
static int number(lisp x, uint64_t *n)
{
    if (lisp_is(x, LISP_BIGNUM)) {
        lisp_wants("an address, a count or a port of 62 bits at the most", "(UNSIGNED-BYTE 62)", x);
        return 0;
    }
    if (!lisp_is_fixnum(x) || lisp_fixnum_value(x) < 0) {
        lisp_wants("an integer that is not negative", "(INTEGER 0)", x);
        return 0;
    }
    *n = (uint64_t)lisp_fixnum_value(x);
    return 1;
}

/* Is something mapped at every one of that many bytes from addr on? Says
 * 0 after failing. Whether it can be written is not looked at. */
static int mapped(uint64_t addr, uint64_t bytes)
{
    uint64_t page = addr & ~(PAGE_SIZE - 1);

    if (!bytes)
        return 1;
    if (addr + bytes < addr || addr + bytes > 1ULL << 48) {
        lisp_fail("there is no memory at ~X: an address has 48 bits", lisp_fixnum((int64_t)addr));
        return 0;
    }
    for (; page < addr + bytes; page += PAGE_SIZE)
        if (!vm_lookup(page)) {
            lisp_fail("nothing is mapped at ~X", lisp_fixnum((int64_t)(page > addr ? page : addr)));
            return 0;
        }
    return 1;
}

/* An address for an access of that many bytes: it has to be a multiple
 * of them, as a device's registers and the processor's own tables are. */
static int place(lisp x, unsigned size, uint64_t *addr)
{
    if (!number(x, addr))
        return 0;
    if (*addr % size) {
        lisp_fail("~X is not the address of ~A bytes: it is not a multiple of ~A", x, lisp_fixnum(size),
                  lisp_fixnum(size));
        return 0;
    }
    return mapped(*addr, size);
}

/* Raw memory, read. What is there is taken for an integer that is not
 * negative: 64 bits can be one that no fixnum holds. */
static lisp peek(lisp x, unsigned size)
{
    uint64_t addr, value;

    if (!place(x, size, &addr))
        return NIL;
    switch (size) {
    case 1:
        value = *(volatile uint8_t *)(uintptr_t)addr;
        break;
    case 2:
        value = *(volatile uint16_t *)(uintptr_t)addr;
        break;
    case 4:
        value = *(volatile uint32_t *)(uintptr_t)addr;
        break;
    default:
        value = *(volatile uint64_t *)(uintptr_t)addr;
    }
    return lisp_integer_unsigned(value);
}

/* An integer that fits in that many bytes, as it stands or as the two's
 * complement of a negative one. Says 0 after failing. */
static int fits(lisp x, unsigned size, uint64_t *value)
{
    int64_t n = lisp_fixnum_value(x);

    if (size == 8 && lisp_is(x, LISP_BIGNUM) && lisp_integer_word(x, value))
        return 1;
    if (!lisp_is_fixnum(x) || (size < 8 && (n >= (int64_t)1 << (8 * size) || n < -((int64_t)1 << (8 * size - 1))))) {
        lisp_fail("~S is not an integer that fits in ~A bits", x, lisp_fixnum(8 * size));
        return 0;
    }
    *value = (uint64_t)n;
    return 1;
}

static lisp poke(lisp x, lisp new, unsigned size)
{
    uint64_t addr, value;

    if (!fits(new, size, &value) || !place(x, size, &addr))
        return NIL;
    switch (size) {
    case 1:
        *(volatile uint8_t *)(uintptr_t)addr = (uint8_t)value;
        break;
    case 2:
        *(volatile uint16_t *)(uintptr_t)addr = (uint16_t)value;
        break;
    case 4:
        *(volatile uint32_t *)(uintptr_t)addr = (uint32_t)value;
        break;
    default:
        *(volatile uint64_t *)(uintptr_t)addr = value;
    }
    return new;
}

#define ACCESS(bits) \
    LISP_PRIMITIVE(lisp_p_memory_##bits) \
    { \
        (void)argc; \
        return peek(argv[0], bits / 8); \
    } \
    LISP_PRIMITIVE(lisp_p_set_memory_##bits) \
    { \
        (void)argc; \
        return poke(argv[0], argv[1], bits / 8); \
    }
ACCESS(8)
ACCESS(16)
ACCESS(32)
ACCESS(64)

/* (fill-memory-32 address count value): that many 32-bit words, all the same. */
LISP_PRIMITIVE(lisp_p_fill_memory_32)
{
    uint64_t addr, count, value;
    volatile uint32_t *at;

    (void)argc;
    if (!number(argv[1], &count) || !fits(argv[2], 4, &value) || !place(argv[0], 4, &addr) ||
        !mapped(addr, count * 4))
        return NIL;
    at = (volatile uint32_t *)(uintptr_t)addr;
    while (count) {
        uint64_t piece = count < COPY_PIECE / 4 ? count : COPY_PIECE / 4;

        count -= piece;
        while (piece--)
            *at++ = (uint32_t)value;
        if (count && !between())
            return NIL;
    }
    return NIL;
}

/* (copy-memory to from bytes): the two may overlap. Eight bytes at a time
 * where the addresses allow it, which is what scrolling a screen wants.
 * Where the bytes go to what is still to be copied, the last piece is
 * copied first. */
LISP_PRIMITIVE(lisp_p_copy_memory)
{
    uint64_t to, from, bytes, piece;
    int backwards, plain;

    (void)argc;
    if (!number(argv[0], &to) || !number(argv[1], &from) || !number(argv[2], &bytes) || !mapped(to, bytes) ||
        !mapped(from, bytes))
        return NIL;
    backwards = to > from && to < from + bytes;
    plain = (to | from | bytes) % 8 || backwards;
    for (uint64_t done = 0; done < bytes; done += piece) {
        uint64_t at;

        piece = bytes - done < COPY_PIECE ? bytes - done : COPY_PIECE;
        at = backwards ? bytes - done - piece : done;
        if (plain)
            memmove((void *)(uintptr_t)(to + at), (const void *)(uintptr_t)(from + at), piece);
        else {
            uint64_t *d = (uint64_t *)(uintptr_t)(to + at);
            const uint64_t *s = (const uint64_t *)(uintptr_t)(from + at);

            for (uint64_t words = piece / 8; words--;)
                *d++ = *s++;
        }
        if (done + piece < bytes && !between())
            return NIL;
    }
    return NIL;
}

/* (expand-bits-32 address pitch bits start rows width one zero) and, for
 * a ninth argument, skip: a bitmap of one bit to the pixel becomes 32-bit
 * pixels. The rows of the bitmap are items of the vector bits, from start
 * on, each an integer; the lowest skip bits of it are passed over, and the
 * width bits above them are the row, the leftmost pixel in the highest of
 * them. A row of pixels begins pitch bytes after the one before. A pixel
 * is the word one where the bit is set and the word zero where it is not,
 * and NIL for either leaves those pixels as they are. This is how a
 * character of a bitmap font gets on the screen in one call: with its
 * paper, as the console draws it, or without, over a picture, and with
 * skip when its right-hand end is not to be drawn. */
LISP_PRIMITIVE(lisp_p_expand_bits_32)
{
    uint64_t addr, pitch, start, rows, width, one = 0, zero = 0, skip = 0;
    const struct lisp_vector *bits = lisp_as_vector(argv[2]);
    int ink = argv[6] != NIL, paper = argv[7] != NIL;

    if (!lisp_is(argv[2], LISP_VECTOR))
        return lisp_wants("a vector of the rows of a bitmap", "SIMPLE-VECTOR", argv[2]);
    if (!number(argv[1], &pitch) || !number(argv[3], &start) || !number(argv[4], &rows) ||
        !number(argv[5], &width) || (ink && !fits(argv[6], 4, &one)) || (paper && !fits(argv[7], 4, &zero)) ||
        (argc > 8 && !number(argv[8], &skip)) || !place(argv[0], 4, &addr))
        return NIL;
    if (width > 62 || skip > 62 - width || pitch % 4 || pitch < width * 4 || pitch > PITCH_LIMIT)
        return lisp_fail("a row of ~A pixels does not fit in a fixnum, or in ~A bytes", argv[5], argv[1]);
    if (start + rows > lisp_length(bits->header))
        return lisp_fail("the bitmap has ~A rows, not the ~A from ~A on", lisp_fixnum((int64_t)lisp_length(bits->header)),
                         argv[4], argv[3]);
    if (rows && !mapped(addr, (rows - 1) * pitch + width * 4))
        return NIL;
    for (uint64_t r = 0; r < rows; r++) {
        volatile uint32_t *at = (volatile uint32_t *)(uintptr_t)(addr + r * pitch);
        uint64_t row = (uint64_t)lisp_fixnum_value(bits->items[start + r]) >> skip;

        for (uint64_t x = 0; x < width; x++) {
            if (row >> (width - 1 - x) & 1) {
                if (ink)
                    at[x] = (uint32_t)one;
            } else if (paper)
                at[x] = (uint32_t)zero;
        }
    }
    return NIL;
}

/* A rectangle of 32-bit pixels in memory, for the two functions below:
 * across of them in each of down rows, a row beginning row bytes after
 * the one before. Says 0 after failing. No screen comes near the limits,
 * which keep the sums within 64 bits. */
static int rectangle(lisp at, lisp row, lisp across, lisp down, uint64_t *addr, uint64_t *pitch, uint64_t *width,
                     uint64_t *height)
{
    if (!number(row, pitch) || !number(across, width) || !number(down, height) || !place(at, 4, addr))
        return 0;
    if (*width > SIDE_LIMIT || *height > SIDE_LIMIT || *pitch % 4 || *pitch < *width * 4 || *pitch > PITCH_LIMIT) {
        lisp_fail("~A rows of ~A pixels, ~A bytes from one row to the next, are not a rectangle of 32-bit pixels", down,
                  across, row);
        return 0;
    }
    return !*width || !*height || mapped(*addr, (*height - 1) * *pitch + *width * 4);
}

/* (fill-rectangle-32 address pitch width height value): a rectangle of
 * 32-bit pixels, all the same: width of them in each of height rows, a
 * row beginning pitch bytes after the one before. */
LISP_PRIMITIVE(lisp_p_fill_rectangle_32)
{
    uint64_t addr, pitch, width, height, value;

    (void)argc;
    if (!fits(argv[4], 4, &value) || !rectangle(argv[0], argv[1], argv[2], argv[3], &addr, &pitch, &width, &height))
        return NIL;
    for (uint64_t r = 0; r < height; r++) {
        volatile uint32_t *at = (volatile uint32_t *)(uintptr_t)(addr + r * pitch);

        for (uint64_t x = 0; x < width; x++)
            at[x] = (uint32_t)value;
    }
    return NIL;
}

/* (copy-rectangle-32 to to-pitch from from-pitch width height): the pixels
 * of one rectangle become those of another of the same size. The two may
 * be parts of one picture that lie over each other: the rows, and the
 * pixels of a row, are taken in the order in which each is read before it
 * is written over, which is what moving a part of a picture within the
 * picture wants. */
LISP_PRIMITIVE(lisp_p_copy_rectangle_32)
{
    uint64_t to, to_pitch, from, from_pitch, width, height;

    (void)argc;
    if (!rectangle(argv[0], argv[1], argv[4], argv[5], &to, &to_pitch, &width, &height) ||
        !rectangle(argv[2], argv[3], argv[4], argv[5], &from, &from_pitch, &width, &height))
        return NIL;
    for (uint64_t n = 0; n < height; n++) {
        uint64_t r = to <= from ? n : height - 1 - n;
        volatile uint32_t *d = (volatile uint32_t *)(uintptr_t)(to + r * to_pitch);
        const volatile uint32_t *s = (const volatile uint32_t *)(uintptr_t)(from + r * from_pitch);

        if (d <= s)
            for (uint64_t x = 0; x < width; x++)
                d[x] = s[x];
        else
            for (uint64_t x = width; x--;)
                d[x] = s[x];
    }
    return NIL;
}

/* (blend-shades-32 address pitch shades start step rows width color red
 * green blue): a colour is laid over 32-bit pixels, and each pixel takes
 * as much of it as its shade says, from 0, none of it, to 255, all of it.
 * The shades are items of the vector shades, one to the pixel: those of
 * the first row from start on, and those of each row after it step items
 * further on. Red, green and blue are the bits of a pixel that hold each
 * part of a colour. Each part of a pixel becomes what lies as far as the
 * shade says on the way from what it was to the colour's, to the nearest
 * whole number, and the bits of a pixel that are none of the three stay
 * as they are. This is how a letter of an outline font gets on the screen
 * (lisp/type.lisp): the edge of a shape goes through pixels, and a pixel
 * that the shape covers a part of takes that part of the colour. Nothing
 * is drawn unless every shade is one. */
LISP_PRIMITIVE(lisp_p_blend_shades_32)
{
    uint64_t addr, pitch, width, rows, start, step, color, mask[3], all;
    const struct lisp_vector *shades = lisp_as_vector(argv[2]);

    (void)argc;
    if (!lisp_is(argv[2], LISP_VECTOR))
        return lisp_wants("a vector of shades", "SIMPLE-VECTOR", argv[2]);
    if (!number(argv[3], &start) || !number(argv[4], &step) || !fits(argv[7], 4, &color) ||
        !fits(argv[8], 4, &mask[0]) || !fits(argv[9], 4, &mask[1]) || !fits(argv[10], 4, &mask[2]) ||
        !rectangle(argv[0], argv[1], argv[6], argv[5], &addr, &pitch, &width, &rows))
        return NIL;
    if (!rows || !width)
        return NIL;
    if (step > PITCH_LIMIT || start > lisp_length(shades->header) ||
        start + (rows - 1) * step + width > lisp_length(shades->header))
        return lisp_fail("the vector has ~A shades, not ~A rows of ~A from ~A on", lisp_fixnum((int64_t)lisp_length(shades->header)),
                         argv[5], argv[6], argv[3]);
    for (uint64_t r = 0; r < rows; r++)
        for (uint64_t x = 0; x < width; x++) {
            lisp shade = shades->items[start + r * step + x];

            if (!lisp_is_fixnum(shade) || lisp_fixnum_value(shade) < 0 || lisp_fixnum_value(shade) > 255)
                return lisp_fail("~S is not a shade: an integer from 0 to 255", shade);
        }
    all = (mask[0] | mask[1] | mask[2]) & 0xffffffff;
    for (uint64_t r = 0; r < rows; r++) {
        volatile uint32_t *at = (volatile uint32_t *)(uintptr_t)(addr + r * pitch);
        const lisp *row = shades->items + start + r * step;

        for (uint64_t x = 0; x < width; x++) {
            uint64_t shade = (uint64_t)lisp_fixnum_value(row[x]), old, new;

            if (!shade)
                continue;
            old = at[x];
            new = old & ~all;
            if (shade == 255)
                new |= color & all;
            else
                for (int part = 0; part < 3; part++) {
                    uint64_t m = mask[part] & 0xffffffff, lowest = m & (~m + 1);

                    /* The part as a number is what the mask holds divided by its lowest bit. Left
                     * where they are, the sum is that many times too large, and so is the half
                     * that makes the division round: what comes of it has the part where it
                     * belongs, and below it a rest that the mask takes away. */
                    new |= ((old & m) * (255 - shade) + (color & m) * shade + 127 * lowest) / 255 & m;
                }
            at[x] = (uint32_t)new;
        }
    }
    return NIL;
}

/* (allocate-memory pages): page frames side by side, all zeroes, for a
 * driver to share with its device; their address, which is their physical
 * address too. (free-memory address pages) gives them back, and trusts
 * that they came from here. */
LISP_PRIMITIVE(lisp_p_allocate_memory)
{
    uint64_t pages, memory;

    (void)argc;
    if (!number(argv[0], &pages))
        return NIL;
    if (!pages || pages > 1 << 20 || !lisp_heap_room(pages * PAGE_SIZE / sizeof(lisp)) || !(memory = pmm_alloc(pages)))
        return lisp_fail_as("STORAGE-CONDITION", NULL, 0, "there are no ~A page frames side by side to be had", argv[0]);
    memset(phys_ptr(memory), 0, pages * PAGE_SIZE);
    return lisp_fixnum((int64_t)memory);
}

LISP_PRIMITIVE(lisp_p_free_memory)
{
    uint64_t addr, pages;

    (void)argc;
    if (!number(argv[0], &addr) || !number(argv[1], &pages))
        return NIL;
    if (addr % PAGE_SIZE || !pages || !mapped(addr, pages * PAGE_SIZE))
        return lisp_fail("~X is not the address of ~A page frames", argv[0], argv[1]);
    pmm_free(addr, pages);
    return NIL;
}

/* I/O ports. */
static lisp port_in(lisp x, unsigned size)
{
    uint64_t port;
    uint32_t value;

    if (!number(x, &port))
        return NIL;
    if (port > 0xffff)
        return lisp_wants("the number of a port, which has 16 bits", "(UNSIGNED-BYTE 16)", x);
    if (!arch_port_read((uint16_t)port, size, &value))
        return lisp_fail("this machine has no I/O ports");
    return lisp_fixnum(value);
}

static lisp port_out(lisp x, lisp new, unsigned size)
{
    uint64_t port, value;

    if (!number(x, &port) || !fits(new, size, &value))
        return NIL;
    if (port > 0xffff)
        return lisp_wants("the number of a port, which has 16 bits", "(UNSIGNED-BYTE 16)", x);
    if (!arch_port_write((uint16_t)port, size, (uint32_t)value))
        return lisp_fail("this machine has no I/O ports");
    return new;
}

#define PORT(bits) \
    LISP_PRIMITIVE(lisp_p_port_##bits) \
    { \
        (void)argc; \
        return port_in(argv[0], bits / 8); \
    } \
    LISP_PRIMITIVE(lisp_p_set_port_##bits) \
    { \
        (void)argc; \
        return port_out(argv[0], argv[1], bits / 8); \
    }
PORT(8)
PORT(16)
PORT(32)

/* What the firmware said about the machine. (framebuffer): the address of
 * the screen's pixels, 32 bits each, its width and height in pixels, how
 * many bytes one row of them takes, and the bits of a pixel that hold red,
 * green and blue; or NIL when the machine has no screen. */
LISP_PRIMITIVE(lisp_p_framebuffer)
{
    (void)argc;
    (void)argv;
    if (!g_screen || !g_screen->pixels)
        return NIL;
    lisp_values.count = 7;
    lisp_values.value[0] = lisp_fixnum((int64_t)(uintptr_t)g_screen->pixels);
    lisp_values.value[1] = lisp_fixnum(g_screen->width);
    lisp_values.value[2] = lisp_fixnum(g_screen->height);
    lisp_values.value[3] = lisp_fixnum((int64_t)g_screen->pitch * 4);
    lisp_values.value[4] = lisp_fixnum(g_screen->red_mask);
    lisp_values.value[5] = lisp_fixnum(g_screen->green_mask);
    lisp_values.value[6] = lisp_fixnum(g_screen->blue_mask);
    return lisp_values.value[0];
}

/* (system-file name): a file of this system's that the handoff read into
 * memory before there was a driver for any disk, whatever the case of the
 * letters of its name: where its bytes are, and how many there are. NIL
 * when there is no such file. That memory is the kernel's, for as long as
 * the machine runs, and nobody's to write to or to give back. A font that
 * comes with the system is read this way (lisp/type.lisp), so that a
 * window has its letters on a machine with no disk that is known here. */
LISP_PRIMITIVE(lisp_p_system_file)
{
    const struct boot_file *file;

    (void)argc;
    if (!lisp_is(argv[0] = lisp_plain(argv[0]), LISP_STRING))
        return lisp_wants("the name of a file, in a string", "STRING", argv[0]);
    file = lisp_boot_file_of(argv[0]);
    if (!file)
        return NIL;
    lisp_values.count = 2;
    lisp_values.value[0] = lisp_fixnum((int64_t)(uintptr_t)file->data);
    lisp_values.value[1] = lisp_fixnum((int64_t)file->size);
    return lisp_values.value[0];
}

/* (serial-device): what the serial port is, a keyword, and where: the
 * first of its I/O ports, or the address of its registers. */
LISP_PRIMITIVE(lisp_p_serial_device)
{
    (void)argc;
    (void)argv;
    lisp_values.count = 2;
    lisp_values.value[0] = lisp_symbol_in(lisp_roots.keyword, arch_serial_kind, 1);
    lisp_values.value[1] = lisp_fixnum((int64_t)arch_serial_base);
    return lisp_values.value[0];
}

/* (serial-byte): the next byte that was typed on the serial port, or NIL
 * when there is none. The timer's interrupt takes them in (console.c), and
 * signals the event of the source :SERIAL when it has. */
LISP_PRIMITIVE(lisp_p_serial_byte)
{
    int c = console_getc();

    (void)argc;
    (void)argv;
    return c < 0 ? NIL : lisp_fixnum(c);
}

/* (take-screen): the console in Lisp draws on the screen from now on, and
 * the substrate's own leaves it alone; the row and the column where that
 * one left off, or NIL when there is no screen. (give-screen row column)
 * hands it back, for the substrate's last line. Should the kernel have to
 * report a fault meanwhile, it takes the screen without asking. */
LISP_PRIMITIVE(lisp_p_take_screen)
{
    uint32_t row, column;

    (void)argc;
    (void)argv;
    if (!fbcon_lend(&row, &column))
        return NIL;
    lisp_values.count = 2;
    lisp_values.value[0] = lisp_fixnum(row);
    lisp_values.value[1] = lisp_fixnum(column);
    return lisp_values.value[0];
}

LISP_PRIMITIVE(lisp_p_give_screen)
{
    uint64_t row, column;

    (void)argc;
    if (!number(argv[0], &row) || !number(argv[1], &column))
        return NIL;
    fbcon_return((uint32_t)row, (uint32_t)column);
    return NIL;
}

/* (map-memory address bytes): the registers of a device, which the
 * firmware or the device's own configuration says are at that address, can
 * be read and written there from now on. The kernel maps a device where it
 * is, like everything else, so three places are refused: memory, which is
 * mapped already and is nobody's registers; the first megabyte; and what
 * lies where the heap of Lisp has its addresses. What is mapped already is
 * left as it is. */
LISP_PRIMITIVE(lisp_p_map_memory)
{
    uint64_t addr, bytes, first, end;

    (void)argc;
    if (!number(argv[0], &addr) || !number(argv[1], &bytes))
        return NIL;
    first = addr & ~(PAGE_SIZE - 1);
    end = (addr + bytes + PAGE_SIZE - 1) & ~(PAGE_SIZE - 1);
    if (!bytes || bytes > 256 << 20)
        return lisp_fail("~A bytes are not the registers of a device: there are some, and no more than 256 MiB", argv[1]);
    if (addr < LOW_LIMIT || end > VM_HEAP_BASE)
        return lisp_fail("the ~A bytes at ~X cannot be mapped: the kernel maps nothing below ~X, and from ~X on"
                         " the addresses are the heap's",
                         argv[1], argv[0], lisp_fixnum(LOW_LIMIT), lisp_fixnum((int64_t)VM_HEAP_BASE));
    for (uint64_t page = first; page < end; page += PAGE_SIZE)
        if (pmm_is_ram(page))
            return lisp_fail("~X is memory, not the registers of a device", lisp_fixnum((int64_t)page));
    for (uint64_t page = first; page < end; page += PAGE_SIZE)
        if (!vm_lookup(page))
            vm_map(page, page, 1, VM_WRITE | VM_DEVICE);
    return argv[0];
}

/* (pci-configuration): where the configuration space of the PCI devices is
 * in memory, by the firmware's table of it (ACPI MCFG). Three values: the
 * address at which bus 0 would begin, and the first and the last bus that
 * are there; each bus has a megabyte, each of its 32 devices 32 KiB, and
 * each of a device's 8 functions a page. NIL when the firmware names no
 * such place. Of several, this is the first of segment 0. */
LISP_PRIMITIVE(lisp_p_pci_configuration)
{
    const struct acpi_mcfg *mcfg = acpi_table("MCFG");
    uint64_t entries = mcfg && mcfg->header.length > sizeof *mcfg
                           ? (mcfg->header.length - sizeof *mcfg) / sizeof mcfg->entries[0]
                           : 0;

    (void)argc;
    (void)argv;
    for (uint64_t i = 0; i < entries; i++) {
        if (mcfg->entries[i].segment)
            continue;
        lisp_values.count = 3;
        lisp_values.value[0] = lisp_fixnum((int64_t)mcfg->entries[i].base);
        lisp_values.value[1] = lisp_fixnum(mcfg->entries[i].first_bus);
        lisp_values.value[2] = lisp_fixnum(mcfg->entries[i].last_bus);
        return lisp_values.value[0];
    }
    return NIL;
}

/* (power-off) turns the machine off and (reset) starts it again, there
 * and then: nothing is saved, nobody is told, and what a disk was still to
 * write is not waited for, so whoever calls these has seen to all that
 * (lisp/system.lisp). Neither returns, unless the machine has no way of
 * doing it that the kernel knows, or did not go by it: then NIL.
 * (power-button) says whether the machine's power button has been pressed
 * since it was last asked, which is how a host asks a machine to stop; NIL
 * as well on a machine that has none. */
LISP_PRIMITIVE(lisp_p_power_off)
{
    (void)argc;
    (void)argv;
    arch_power_off();
    return NIL;
}

LISP_PRIMITIVE(lisp_p_reset)
{
    (void)argc;
    (void)argv;
    arch_restart();
    return NIL;
}

LISP_PRIMITIVE(lisp_p_power_button)
{
    (void)argc;
    (void)argv;
    return arch_power_button() > 0 ? T : NIL;
}

/* (sha-512 address bytes): the SHA-512 of that many bytes of memory, as a
 * string of its 128 digits in base sixteen, in small letters, which is how
 * such a sum is written down wherever it is kept. */
LISP_PRIMITIVE(lisp_p_sha_512)
{
    struct sha512_state state;
    uint64_t addr, bytes, piece;
    uint8_t sum[64];
    char text[128];

    (void)argc;
    if (!number(argv[0], &addr) || !number(argv[1], &bytes) || !mapped(addr, bytes))
        return NIL;
    sha512_begin(&state);
    for (uint64_t done = 0; done < bytes; done += piece) {
        piece = bytes - done < SUM_PIECE ? bytes - done : SUM_PIECE;
        sha512_add(&state, (const uint8_t *)(uintptr_t)addr + done, piece);
        if (done + piece < bytes && !between())
            return NIL;
    }
    sha512_end(&state, sum);
    for (unsigned i = 0; i < 64; i++) {
        text[2 * i] = "0123456789abcdef"[sum[i] >> 4];
        text[2 * i + 1] = "0123456789abcdef"[sum[i] & 15];
    }
    return lisp_string_from_utf8(text, sizeof text);
}

/* The bytes that a string of digits in base sixteen stands for, COUNT of
 * them: 1, or 0 when the string is not twice that many such digits. */
static int digits(lisp text, uint8_t *bytes, unsigned count)
{
    const struct lisp_string *s;

    if (!lisp_is(text, LISP_STRING) || lisp_length(lisp_as_string(text)->header) != 2 * count)
        return 0;
    s = lisp_as_string(text);
    for (unsigned i = 0; i < 2 * count; i++) {
        uint32_t c = s->chars[i];
        unsigned digit = c >= '0' && c <= '9' ? c - '0' : c >= 'a' && c <= 'f' ? c - 'a' + 10 : c >= 'A' && c <= 'F' ? c - 'A' + 10 : 16;

        if (digit > 15)
            return 0;
        bytes[i / 2] = (uint8_t)(i % 2 ? bytes[i / 2] | digit : digit << 4);
    }
    return 1;
}

/* (ed25519 address bytes signature key): T when the signature is the one
 * that the key gives those bytes of memory (kernel/ed25519.c). The
 * signature is 128 digits in base sixteen and the key, its public half,
 * 64; anything else is no signature and no key, and the answer is NIL. */
LISP_PRIMITIVE(lisp_p_ed25519)
{
    uint64_t addr, bytes;
    uint8_t signature[64], key[32];

    (void)argc;
    if (!number(argv[0], &addr) || !number(argv[1], &bytes) || !mapped(addr, bytes))
        return NIL;
    if (!digits(argv[2], signature, 64) || !digits(argv[3], key, 32))
        return NIL;
    return ed25519_verify(key, (const void *)(uintptr_t)addr, bytes, signature) ? T : NIL;
}

/* What a connection that is kept closed is made of, for lisp/tls.lisp:
 * the arithmetic is the substrate's (kernel/hmac.c, aes.c, ed25519.c,
 * bignum.c, ecdsa.c), and everything that says what it means is Lisp. All
 * of it works on bytes of memory, by their addresses, and writes what it
 * makes to an address that it is given.
 *
 * (digest bits address bytes to): the sum of that many bytes, SHA-256,
 * SHA-384 or SHA-512 by the number of its bits, written at TO; how many
 * bytes that is. */
LISP_PRIMITIVE(lisp_p_digest)
{
    uint64_t bits, addr, bytes, to;
    unsigned size;

    (void)argc;
    if (!number(argv[0], &bits) || !number(argv[1], &addr) || !number(argv[2], &bytes) || !number(argv[3], &to))
        return NIL;
    size = bits <= 512 ? digest_bytes((unsigned)bits) : 0;
    if (!size)
        return lisp_fail("there is no sum of ~S bits here: there are the ones of 256, of 384 and of 512", argv[0]);
    if (!mapped(addr, bytes) || !mapped(to, size))
        return NIL;
    digest((unsigned)bits, (const void *)(uintptr_t)addr, bytes, (uint8_t *)(uintptr_t)to);
    return lisp_fixnum(size);
}

/* (hmac bits key key-bytes address bytes to): the sum of those bytes that
 * only somebody with the key can make (RFC 2104), written at TO; how many
 * bytes that is. */
LISP_PRIMITIVE(lisp_p_hmac)
{
    uint64_t bits, key, key_bytes, addr, bytes, to;
    unsigned size;

    (void)argc;
    if (!number(argv[0], &bits) || !number(argv[1], &key) || !number(argv[2], &key_bytes) || !number(argv[3], &addr) ||
        !number(argv[4], &bytes) || !number(argv[5], &to))
        return NIL;
    size = bits <= 512 ? digest_bytes((unsigned)bits) : 0;
    if (!size)
        return lisp_fail("there is no sum of ~S bits here: there are the ones of 256, of 384 and of 512", argv[0]);
    if (!mapped(key, key_bytes) || !mapped(addr, bytes) || !mapped(to, size))
        return NIL;
    hmac((unsigned)bits, (const void *)(uintptr_t)key, key_bytes, (const void *)(uintptr_t)addr, bytes,
         (uint8_t *)(uintptr_t)to);
    return lisp_fixnum(size);
}

/* (aes-128-gcm-seal key nonce beside beside-bytes from bytes to tag) and
 * (aes-128-gcm-open ...): bytes are closed with the sixteen bytes at KEY
 * and the twelve at NONCE, or opened, from FROM to TO, which may be the
 * same place. BESIDE are bytes that are not closed and that count for the
 * sixteen bytes at TAG all the same. Closing writes the tag. Opening
 * holds the bytes against it: T when it is theirs, and NIL, with nothing
 * written, when it is not. */
static lisp gcm(lisp *argv, int opening)
{
    uint64_t key, nonce, beside, beside_bytes, from, bytes, to, tag;

    if (!number(argv[0], &key) || !number(argv[1], &nonce) || !number(argv[2], &beside) || !number(argv[3], &beside_bytes) ||
        !number(argv[4], &from) || !number(argv[5], &bytes) || !number(argv[6], &to) || !number(argv[7], &tag))
        return NIL;
    if (bytes > 1 << 24 || beside_bytes > 1 << 24)
        return lisp_fail("16777216 bytes at most are closed or opened at once, and not ~S", argv[bytes > 1 << 24 ? 5 : 3]);
    if (!mapped(key, 16) || !mapped(nonce, 12) || !mapped(beside, beside_bytes) || !mapped(from, bytes) || !mapped(to, bytes) ||
        !mapped(tag, 16))
        return NIL;
    return aes128_gcm(opening, (const uint8_t *)(uintptr_t)key, (const uint8_t *)(uintptr_t)nonce,
                      (const uint8_t *)(uintptr_t)beside, beside_bytes, (const uint8_t *)(uintptr_t)from, bytes,
                      (uint8_t *)(uintptr_t)to, (uint8_t *)(uintptr_t)tag)
               ? T
               : NIL;
}

LISP_PRIMITIVE(lisp_p_aes_128_gcm_seal)
{
    (void)argc;
    return gcm(argv, 0);
}

LISP_PRIMITIVE(lisp_p_aes_128_gcm_open)
{
    (void)argc;
    return gcm(argv, 1);
}

/* (x25519 scalar point to): the thirty-two bytes at POINT times the
 * number in the thirty-two at SCALAR, written at TO (RFC 7748): what two
 * sides agree on. NIL when that is all zeroes, which no honest point
 * makes. */
LISP_PRIMITIVE(lisp_p_x25519)
{
    uint64_t scalar, point, to;
    uint8_t out[32];

    (void)argc;
    if (!number(argv[0], &scalar) || !number(argv[1], &point) || !number(argv[2], &to) || !mapped(scalar, 32) ||
        !mapped(point, 32) || !mapped(to, 32))
        return NIL;
    if (!x25519(out, (const uint8_t *)(uintptr_t)scalar, (const uint8_t *)(uintptr_t)point))
        return NIL;
    memcpy((void *)(uintptr_t)to, out, 32);
    return T;
}

/* (power-mod base base-bytes exponent modulus modulus-bytes to): the
 * number at BASE to the power of EXPONENT, modulo the number at MODULUS,
 * written at TO, as many bytes as the modulus is; the numbers are bytes
 * with the highest first (kernel/bignum.c). This is what checking a
 * signature of RSA's is. NIL when it is not to be had: a modulus that is
 * even, begins with a zero or has more than 4096 bits, or a base that is
 * not below it. */
LISP_PRIMITIVE(lisp_p_power_mod)
{
    static uint8_t out[BIG_WORDS * 4];
    uint64_t base, base_bytes, exponent, modulus, modulus_bytes, to;

    (void)argc;
    if (!number(argv[0], &base) || !number(argv[1], &base_bytes) || !number(argv[2], &exponent) || !number(argv[3], &modulus) ||
        !number(argv[4], &modulus_bytes) || !number(argv[5], &to))
        return NIL;
    if (modulus_bytes > sizeof out || base_bytes > 2 * sizeof out)
        return NIL;
    if (!mapped(base, base_bytes) || !mapped(modulus, modulus_bytes) || !mapped(to, modulus_bytes))
        return NIL;
    if (!power_mod(out, (const uint8_t *)(uintptr_t)base, base_bytes, exponent, (const uint8_t *)(uintptr_t)modulus,
                   modulus_bytes))
        return NIL;
    memcpy((void *)(uintptr_t)to, out, modulus_bytes);
    return T;
}

/* (ecdsa bits key sum sum-bytes r r-bytes s s-bytes): T when the numbers
 * at R and S are the signature that the key gives the sum, on the curve
 * P-256 or P-384 by BITS (kernel/ecdsa.c). The key is the x and the y of
 * its point, each as many bytes as the curve has; the numbers are bytes
 * with the highest first. NIL for anything else, another curve among it. */
LISP_PRIMITIVE(lisp_p_ecdsa)
{
    uint64_t bits, key, sum, sum_bytes, r, r_bytes, s, s_bytes;

    (void)argc;
    if (!number(argv[0], &bits) || !number(argv[1], &key) || !number(argv[2], &sum) || !number(argv[3], &sum_bytes) ||
        !number(argv[4], &r) || !number(argv[5], &r_bytes) || !number(argv[6], &s) || !number(argv[7], &s_bytes))
        return NIL;
    if ((bits != 256 && bits != 384) || sum_bytes > 64 || r_bytes > 128 || s_bytes > 128)
        return NIL;
    if (!mapped(key, bits / 4) || !mapped(sum, sum_bytes) || !mapped(r, r_bytes) || !mapped(s, s_bytes))
        return NIL;
    return ecdsa_verify((unsigned)bits, (const uint8_t *)(uintptr_t)key, (const uint8_t *)(uintptr_t)sum, sum_bytes,
                        (const uint8_t *)(uintptr_t)r, r_bytes, (const uint8_t *)(uintptr_t)s, s_bytes)
               ? T
               : NIL;
}

/* (internet-sum address bytes): the bytes of memory added up two at a
 * time, the first of each two being the higher half, and a last one that
 * is alone counting as a higher half: what the checksums of the Internet's
 * protocols are made of (RFC 1071). The sum is not folded here, so that
 * more can be added to it. */
LISP_PRIMITIVE(lisp_p_internet_sum)
{
    uint64_t addr, bytes, total = 0;
    const uint8_t *p;

    (void)argc;
    if (!number(argv[0], &addr) || !number(argv[1], &bytes) || !mapped(addr, bytes))
        return NIL;
    if (bytes > 1 << 24)
        return lisp_fail("a checksum is of 16777216 bytes at most, and not of ~S", argv[1]);
    p = (const uint8_t *)(uintptr_t)addr;
    for (; bytes >= 2; bytes -= 2, p += 2)
        total += (uint64_t)p[0] << 8 | p[1];
    if (bytes)
        total += (uint64_t)p[0] << 8;
    return lisp_fixnum((int64_t)total);
}

/* (keyboard-break): Ctrl-C has been typed on a keyboard. The driver of a
 * keyboard is a thread in Lisp, and this is how it does what the serial
 * port's Ctrl-C does: it stops what the thread that reads from the console
 * is computing, or the wait it is in. */
LISP_PRIMITIVE(lisp_p_keyboard_break)
{
    (void)argc;
    (void)argv;
    console_break_now();
    lisp_attention = 1;
    return NIL;
}

/* (memory-string address bytes): the text that those bytes of memory are,
 * as a string. Text outside the heap is UTF-8 (DESIGN.md), a file's on a
 * disk for one, and this is how its driver hands it to Lisp in one piece.
 * Bytes that are not UTF-8 are an error, which says where they stop being
 * it. */
LISP_PRIMITIVE(lisp_p_memory_string)
{
    uint64_t addr, bytes, text;

    (void)argc;
    if (!number(argv[0], &addr) || !number(argv[1], &bytes) || !mapped(addr, bytes))
        return NIL;
    text = lisp_utf8_length((const void *)(uintptr_t)addr, bytes);
    if (text != bytes)
        return lisp_fail("the ~A bytes at ~X are not text: after ~A of them they are no longer UTF-8", argv[1], argv[0],
                         lisp_fixnum((int64_t)text));
    if (!lisp_heap_room(1 + (bytes + 1) / 2)) /* a character to the byte at most */
        return lisp_fail_as("STORAGE-CONDITION", NULL, 0, "the heap is full: there is no room for ~A bytes of text",
                            argv[1]);
    return lisp_string_from_utf8((const void *)(uintptr_t)addr, bytes);
}

/* (console-noted from): what the console said from the place FROM on, which
 * is a count of bytes since the machine started (kernel/console.c; issue
 * #245): (next . text), a text of a thousand bytes at the most, and the
 * place after it, which is where to ask from the next time. The text is
 * whole characters. A piece that begins inside a character begins after
 * it, a character that the piece ends inside waits for the next time, and
 * a byte that is no part of a character reads as a question mark. */
LISP_PRIMITIVE(lisp_p_console_noted)
{
    char piece[1024];
    char *text = piece;
    uint64_t from, start, count;

    (void)argc;
    if (!number(argv[0], &from))
        return NIL;
    count = console_noted(from, piece, sizeof piece, &start);
    while (count && ((uint8_t)*text & 0xc0) == 0x80) {
        text++;
        start++;
        count--;
    }
    for (uint64_t back = 1; back <= 3 && back <= count; back++) {
        uint8_t byte = (uint8_t)text[count - back];

        if ((byte & 0xc0) == 0x80)
            continue;
        if (byte >= 0xc0 && (byte >= 0xf0 ? 4u : byte >= 0xe0 ? 3u : 2u) > back)
            count -= back;
        break;
    }
    for (;;) {
        uint64_t good = lisp_utf8_length(text, count);

        if (good >= count)
            break;
        text[good] = '?';
    }
    if (!lisp_heap_room(8 + (count + 1) / 2))
        return lisp_fail_as("STORAGE-CONDITION", NULL, 0, "the heap is full: there is no room for ~A bytes of text",
                            lisp_fixnum((int64_t)count));
    return lisp_cons(lisp_fixnum((int64_t)(start + count)), lisp_string_from_utf8(text, count));
}

/* The other way. A string holds code points, and what a disk holds of a
 * text is UTF-8: (string-bytes string) is how many bytes the text takes
 * there, and (string-memory string address) writes them out from that
 * address on, into memory that the caller has that much of, and says how
 * many they were. */
static unsigned utf8(uint32_t c, uint8_t bytes[4])
{
    if (c < 0x80) {
        bytes[0] = (uint8_t)c;
        return 1;
    }
    if (c < 0x800) {
        bytes[0] = (uint8_t)(0xc0 | c >> 6);
        bytes[1] = (uint8_t)(0x80 | (c & 0x3f));
        return 2;
    }
    if (c < 0x10000) {
        bytes[0] = (uint8_t)(0xe0 | c >> 12);
        bytes[1] = (uint8_t)(0x80 | (c >> 6 & 0x3f));
        bytes[2] = (uint8_t)(0x80 | (c & 0x3f));
        return 3;
    }
    bytes[0] = (uint8_t)(0xf0 | c >> 18);
    bytes[1] = (uint8_t)(0x80 | (c >> 12 & 0x3f));
    bytes[2] = (uint8_t)(0x80 | (c >> 6 & 0x3f));
    bytes[3] = (uint8_t)(0x80 | (c & 0x3f));
    return 4;
}

static uint64_t utf8_bytes(const struct lisp_string *s)
{
    uint8_t bytes[4];
    uint64_t total = 0;

    for (uint64_t i = 0; i < lisp_length(s->header); i++)
        total += utf8(s->chars[i], bytes);
    return total;
}

LISP_PRIMITIVE(lisp_p_string_bytes)
{
    (void)argc;
    if (!lisp_is(argv[0] = lisp_plain(argv[0]), LISP_STRING))
        return lisp_wants("a string", "STRING", argv[0]);
    return lisp_fixnum((int64_t)utf8_bytes(lisp_as_string(argv[0])));
}

/* (note-console string): the console in Lisp has sent that text to the
 * serial port, and what the console said has it from now on, as UTF-8
 * (kernel/console.c; issue #245). */
LISP_PRIMITIVE(lisp_p_note_console)
{
    const struct lisp_string *s;
    uint8_t bytes[4];

    (void)argc;
    if (!lisp_is(argv[0] = lisp_plain(argv[0]), LISP_STRING))
        return lisp_wants("a string", "STRING", argv[0]);
    s = lisp_as_string(argv[0]);
    for (uint64_t i = 0; i < lisp_length(s->header); i++) {
        unsigned count = utf8(s->chars[i], bytes);

        for (unsigned j = 0; j < count; j++)
            console_note((char)bytes[j]);
    }
    return argv[0];
}

LISP_PRIMITIVE(lisp_p_string_memory)
{
    const struct lisp_string *s = lisp_as_string(argv[0] = lisp_plain(argv[0]));
    uint64_t addr, total;
    uint8_t *at;

    (void)argc;
    if (!lisp_is(argv[0], LISP_STRING))
        return lisp_wants("a string", "STRING", argv[0]);
    total = utf8_bytes(s);
    if (!number(argv[1], &addr) || !mapped(addr, total))
        return NIL;
    at = (uint8_t *)(uintptr_t)addr;
    for (uint64_t i = 0; i < lisp_length(s->header); i++)
        at += utf8(s->chars[i], at);
    return lisp_fixnum((int64_t)total);
}
