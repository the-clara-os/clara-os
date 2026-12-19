/* The Lisp world on the machine that machine.c makes of this computer,
 * answering forms that a file hands it: what runs the ANSI test suite of
 * Common Lisp against ClaraOS's Lisp (`make ansi`, tools/ansi/run.py,
 * issue #381).
 *
 * The world is the language as a kernel has it when its first prompt
 * comes, as far as it needs no machine and no code for a processor:
 * boot.lisp, the compiler, both of them once more, compiled, as new_world
 * loads them (kernel/lisp/lisp.c), and then the object system, the pretty
 * printer, FORMAT and LOOP.
 * The self-tests of the runtime are left out; `make sanitize` runs them.
 * A form is evaluated as one that is typed at a prompt is, compiled and
 * run by the machine of vm.c. What a kernel has besides is not here: no
 * file of the world from the console on, and no driver.
 *
 * Files are there all the same, for the tests that open, write and list
 * them (issue #400). The file system is the system's own, lisp/fat.lisp,
 * loaded last, and what it asks of a disk is answered by a stand-in for
 * the one driver, tools/ansi/disk.lisp: the disk is the image that
 * `make ansi` makes of the suite's directory sandbox/, which this program
 * is handed with the Lisp files and keeps in memory. A write changes that
 * memory and never the image, so every process begins with the same
 * volume. The other stream is the console, which is this program's
 * standard output.
 *
 * The file is named by ANSI_RECORDS, and it is a row of records: a line
 * with a number and a count of bytes, then so many bytes of text, and a
 * newline. The forms of a record are read and evaluated one after the
 * other, in the package that the forms before left, and when the record
 * is done a line says how it went. The line begins with the character of
 * code 1, which nothing prints at the start of a line by chance, and then
 * has the record's number and
 *
 *     ok                 every form was read and evaluated
 *     error <text>       a form ended with a condition that nothing
 *                        handled, which is printed; the forms after it
 *                        in the record are left
 *     unreadable <text>  the reader could make nothing of the text from
 *                        some form on, and says why
 *
 * Whatever a form prints is between those lines. A record that never
 * gets its line has brought the program to its end, a panic or a fault of
 * this computer's, or to a place that it does not come back from: the
 * runner sees which record that was by the last line before.
 *
 * Like world.c, this file is lisp.c, whole, with a few functions after
 * it, and is compiled like every file of the kernel. The order in which
 * the files are loaded is new_world's: what changes there changes here. */
#include "lisp/lisp.c"

extern char *getenv(const char *);
extern int open(const char *, int, ...);
extern long read(int, void *, unsigned long);

/* The longest record that is taken. The suite's longest form has 44,075
 * bytes. */
enum { RECORD_MAX = 1 << 20 };

static char g_record[RECORD_MAX];

/* What is said of a record stays on its line. */
static void say(void *to, char c)
{
    (void)to;
    kputc(c == '\n' || c == '\r' ? ' ' : c);
}

static void went(uint64_t number, const char *how)
{
    kputc('\n');
    kputc(1);
    kprintf("%llu %s", number, how);
}

static void answer(uint64_t number, uint64_t length)
{
    struct lisp_reader r;
    enum lisp_read_status status;
    lisp form;

    lisp_reader_init(&r, g_record, length);
    while ((status = lisp_read(&r, &form)) == LISP_READ_OK)
        if (!lisp_evaluate(form)) {
            went(number, "error ");
            lisp_princ(lisp_values.value[0], say, NULL);
            kputc('\n');
            return;
        }
    /* A form after #. is evaluated while the text is read, here at no top level. When it ended with
     * a condition, that is on its way still, and comes out at the one that is entered for it. */
    if (lisp_unwinding() && !lisp_evaluate(LISP_NIL)) {
        went(number, "error ");
        lisp_princ(lisp_values.value[0], say, NULL);
        kputc('\n');
        return;
    }
    if (status != LISP_READ_END) {
        went(number, "unreadable ");
        for (const char *why = r.error ? r.error : "the reader does not say why"; *why; why++)
            say(NULL, *why);
        kputc('\n');
        return;
    }
    went(number, "ok\n");
}

/* The file, a byte at a time; -1 at its end. */
static int next_byte(int file)
{
    static unsigned char some[1 << 16];
    static long have, at;

    if (at == have) {
        have = read(file, some, sizeof some);
        at = 0;
        if (have <= 0) {
            have = 0;
            return -1;
        }
    }
    return some[at++];
}

/* A number in digits and the character after it, which has to be `after`. */
static int next_number(int file, uint64_t *number, int after)
{
    int c = next_byte(file), digits = 0;

    for (*number = 0; c >= '0' && c <= '9'; c = next_byte(file), digits++)
        *number = *number * 10 + (uint64_t)(c - '0');
    return digits && c == after;
}

static void language(void)
{
    static const char *const files[] = { "boot.lisp", "compiler.lisp", "compiler.lisp", "boot.lisp", "clos.lisp",
                                         "pprint.lisp", "format.lisp", "loop.lisp", "disk.lisp", "fat.lisp" };
    const char *name = getenv("ANSI_RECORDS");
    uint64_t number, length;
    int file, c;

    for (size_t i = 0; i < sizeof files / sizeof files[0]; i++)
        load(files[i]);
    if (!lisp_evaluate(own_form("(progn (clara.disk:start) (clara.fat:start))")))
        panic("ansi: the disk and its file system did not start");
    lisp_as_symbol(lisp_roots.package)->value = lisp_roots.user;
    file = name ? open(name, 0) : -1;
    if (file < 0)
        panic("ansi: ANSI_RECORDS names no file of records that can be read");
    kprintf("ansi: the language, the compiler, the object system, the pretty printer, FORMAT, LOOP and the file "
            "system are loaded\n");
    while (next_number(file, &number, ' ')) {
        if (!next_number(file, &length, '\n') || length >= RECORD_MAX)
            panic("ansi: record %llu does not say how long it is, or is longer than %u bytes", number,
                  (unsigned)RECORD_MAX);
        for (uint64_t i = 0; i < length; i++) {
            if ((c = next_byte(file)) < 0)
                panic("ansi: record %llu ends before its %llu bytes", number, length);
            g_record[i] = (char)c;
        }
        if (next_byte(file) != '\n')
            panic("ansi: record %llu does not end after its %llu bytes", number, length);
        answer(number, length);
    }
    kprintf("\nansi: every record is answered\n");
}

void host_world(void)
{
    thread_join(lisp_first_thread(language));
}
