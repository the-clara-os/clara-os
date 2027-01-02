/* The Lisp runtime's beginning, its self-tests, and what the first thread
 * of the Lisp world does. The world is an image, when the boot volume had
 * one that this kernel can take (image.c); and otherwise it is made here,
 * out of the files of lisp/, with the runtime tested on the way. Then the
 * console, the drivers and the REPL are started, which reads forms,
 * evaluates them and prints what they give. */
#include "lisp.h"

#define IMAGE "clara.image" /* the file of \clara that is a world, saved */

static int g_resumed; /* the world is an image's: it was made on the boot that saved it, and not on this one */
static const struct boot_info *g_boot; /* what the handoff learned of the starts before this one */

/* The image among the files that the boot handoff read, when there is
 * one, taken out of their list: it is no file for LOAD to find. Its name
 * is found in letters of either case, as a file's is. */
static struct boot_file *take_image(struct boot_info *bi)
{
    for (struct boot_file **at = &bi->files; *at; at = &(*at)->next) {
        struct boot_file *f = *at;
        size_t i = 0;

        while (f->name[i] && IMAGE[i] && (f->name[i] | 0x20) == IMAGE[i])
            i++;
        if (!f->name[i] && !IMAGE[i]) {
            *at = f->next;
            return f;
        }
    }
    return NULL;
}

void lisp_init(struct boot_info *bi)
{
    struct boot_file *image = take_image(bi);

    g_boot = bi;
    lisp_heap_init();
    kprintf("lisp: objects are tagged 64-bit words, in a heap at %p that begins with NIL\n",
            (void *)(uintptr_t)VM_HEAP_BASE);
    /* A world that did not come to its prompt the last time is not started a second time: the
     * handoff did not read it (boot.c), and the world is made of the files, as on a new machine. */
    if (bi->image_passed_over)
        kprintf("lisp: clara.image is passed over: the start before this one did not come to its prompt\n");
    if (image) {
        g_resumed = lisp_image_load(image);
        /* What it held is in the heap by now, or of no use: the page frames it was read into are free. */
        pmm_free((uint64_t)(uintptr_t)image,
                 ((uint64_t)(image->data - (const uint8_t *)image) + image->size + PAGE_SIZE - 1) / PAGE_SIZE);
    }
    if (!g_resumed)
        lisp_symbols_init();
    lisp_eval_init(bi->files);
    lisp_unsafe_init(&bi->fb);
}

/* (start-state): what the kernel knows of this start and of the ones
 * before it, for the Lisp that sees to the system as a whole
 * (lisp/system.lisp), as a list of names and values: :SYSTEM, the name of
 * this system; :RESUMED, whether the world is one that was saved, and not
 * made on this start; :STARTS, how many starts in a row before this one
 * did not come to a prompt; :TOKEN, the sixteen digits that the handoff
 * wrote into \clara\starts on the volume that the machine was started
 * from, or NIL when it could write nothing; :TRIAL, whether this system is
 * being tried, with the one before it still in place; :FAILED, the name of
 * a system that was tried and did not come to its prompt, or NIL; and
 * :PASSED-OVER, whether a saved world was there and was not started. */
LISP_PRIMITIVE(lisp_p_start_state)
{
    static const char digits[] = "0123456789abcdef";
    lisp t = lisp_roots.t, state = LISP_NIL;
    char token[16];

    (void)argc;
    (void)argv;
#define FACT(name, value) state = lisp_cons(lisp_symbol_in(lisp_roots.keyword, name, 1), lisp_cons(value, state))
    FACT("PASSED-OVER", g_boot->image_passed_over ? t : LISP_NIL);
    FACT("FAILED", g_boot->failed[0] ? lisp_string_from_utf8(g_boot->failed, strlen(g_boot->failed)) : LISP_NIL);
    FACT("TRIAL", g_boot->trial ? t : LISP_NIL);
    for (unsigned i = 0; i < 16; i++)
        token[i] = digits[g_boot->token >> (60 - 4 * i) & 15];
    FACT("TOKEN", g_boot->token ? lisp_string_from_utf8(token, sizeof token) : LISP_NIL);
    FACT("STARTS", lisp_fixnum((int64_t)g_boot->starts));
    FACT("RESUMED", g_resumed ? t : LISP_NIL);
    FACT("SYSTEM", lisp_string_from_utf8(clara_system, strlen(clara_system)));
#undef FACT
    return state;
}

/* Where the self-test prints to: memory, so that it can look at the text. */
struct text {
    char chars[512];
    size_t length;
};

static void text_put(void *to, char c)
{
    struct text *t = to;

    if (t->length + 1 < sizeof t->chars)
        t->chars[t->length++] = c;
    t->chars[t->length] = 0;
}

static int same(const char *a, const char *b)
{
    return strlen(a) == strlen(b) && !memcmp(a, b, strlen(a));
}

/* Read the one form that the text is, and store its print. Returns how the
 * read went; anything after the form counts as an error. */
static enum lisp_read_status read_and_print(const char *text, struct text *printed, lisp *form)
{
    struct lisp_reader r;
    enum lisp_read_status status;
    lisp extra;

    printed->length = 0;
    printed->chars[0] = 0;
    lisp_reader_init(&r, text, strlen(text));
    status = lisp_read(&r, form);
    if (status != LISP_READ_OK)
        return status;
    lisp_print(*form, text_put, printed);
    return lisp_read(&r, &extra) == LISP_READ_END ? LISP_READ_OK : LISP_READ_ERROR;
}

static lisp read_one(const char *text)
{
    struct text printed;
    lisp form = LISP_NIL;

    if (read_and_print(text, &printed, &form) != LISP_READ_OK)
        panic("lisp self-test: %s was not read", text);
    return form;
}

/* A form of the substrate's own, read in COMMON-LISP-USER whatever package
 * names are read in just now: a world that was saved may have been left in
 * any. */
static lisp own_form(const char *text)
{
    struct lisp_symbol *package = lisp_as_symbol(lisp_roots.package);
    lisp current = package->value, form;

    package->value = lisp_roots.user;
    form = read_one(text);
    package->value = current;
    return form;
}

/* Digits and letters by the row, for a text of as many characters as a
 * token holds and of one more (LISP_TOKEN_MAX): 255 are three rows of 64
 * and one of 63, and 256 are four of 64. */
#define DIGITS_64  "1234567890123456789012345678901234567890123456789012345678901234"
#define DIGITS_63  "123456789012345678901234567890123456789012345678901234567890123"
#define DIGITS_256 DIGITS_64 DIGITS_64 DIGITS_64 DIGITS_64
#define ZEROES_64  "0000000000000000000000000000000000000000000000000000000000000000"
#define ZEROES_256 ZEROES_64 ZEROES_64 ZEROES_64 ZEROES_64
#define HEX_64     "fedcba9876543210FEDCBA9876543210fedcba9876543210FEDCBA9876543210"
#define NAME_64    "ABCDEFGHIJKLMNOPQRSTUVWXYZABCDEFGHIJKLMNOPQRSTUVWXYZABCDEFGHIJKL"
#define NAME_63    "ABCDEFGHIJKLMNOPQRSTUVWXYZABCDEFGHIJKLMNOPQRSTUVWXYZABCDEFGHIJK"

/* What the reader makes of a text, shown by what the printer makes of the
 * result. The texts are read in a package of the self-test's own, so that
 * the symbols it invents do not stay behind in COMMON-LISP-USER. */
static const struct {
    const char *text, *printed;
} forms[] = {
    /* integers */
    { "0", "0" },
    { "-0", "0" },
    { "+17", "17" },
    { "007", "7" },
    { "-42", "-42" },
    { "10.", "10" },
    { "4611686018427387903", "4611686018427387903" },
    { "-4611686018427387904", "-4611686018427387904" },
    { "#xFF", "255" },
    { "#x-ff", "-255" },
    { "#b101", "5" },
    { "#o17", "15" },
    { "#X3fffffffffffffff", "4611686018427387903" },
    /* integers that no fixnum holds: the first on either side, and longer ones in each way of writing one */
    { "4611686018427387904", "4611686018427387904" },
    { "-4611686018427387905", "-4611686018427387905" },
    { "#x4000000000000000", "4611686018427387904" },
    { "123456789012345678901234567890", "123456789012345678901234567890" },
    { "-123456789012345678901234567890.", "-123456789012345678901234567890" },
    { "#x-FFFFFFFFFFFFFFFFFFFFFFFF", "-79228162514264337593543950335" },
    { "#b10000000000000000000000000000000000000000000000000000000000000000", "18446744073709551616" },
    { "#36rClaraOSIsALispMachine", "168318604747903522400866754497706" },
    { "+000000000000000000000000000000000000000000007", "7" },
    /* and ones of more characters than a token holds, which the reader takes straight from the text: 255 digits
       are a token still and 256 are not; with a sign and a point; in a base that is said, in letters large and
       small; and where a #+ leaves them out */
    { DIGITS_64 DIGITS_64 DIGITS_64 DIGITS_63, DIGITS_64 DIGITS_64 DIGITS_64 DIGITS_63 },
    { DIGITS_256, DIGITS_256 },
    { "-" DIGITS_256 DIGITS_64 ".", "-" DIGITS_256 DIGITS_64 },
    { "#x" HEX_64 HEX_64 HEX_64 HEX_64,
      "1789703387596261170465569406062673502775746079505345425910669667132236407250420878319675995675385336"
      "6617541673107148907361361502707507308857708250259707521817573963146800772195261153552079347960028003"
      "7953974674727627325572655874762829161994710318641781991919305402165822082206400214772351350175808584"
      "611541520" },
    { "(#+nope " DIGITS_256 " #+nope -" DIGITS_256 ". #+nope #x" HEX_64 HEX_64 HEX_64 HEX_64 " #+nope #3r" DIGITS_256 " a)",
      "(A)" },
    /* ratios (issue #282): two integers with a slash between, written in their lowest terms with the sign above
       the line, and as the integer when 1 stands below it; in a base that is said; with more digits than a token
       holds on either side of the slash; and where a #+ leaves one out */
    { "1/2", "1/2" },
    { "-1/2", "-1/2" },
    { "+2/4", "1/2" },
    { "-6/4", "-3/2" },
    { "4/2", "2" },
    { "0/5", "0" },
    { "#x10/20", "1/2" },
    { "#b-101/10", "-5/2" },
    { "#o17/5", "3" },
    { "#3r12/20", "5/6" },
    { "#36rz/10", "35/36" },
    { "(1/2 . #(-3/4 6/3))", "(1/2 . #(-3/4 2))" },
    { DIGITS_256 "/" DIGITS_256, "1" },
    { "-1/" DIGITS_256, "-1/" DIGITS_256 },
    { DIGITS_256 "0/10", DIGITS_256 },
    /* complex numbers (issue #437): #C and a list of two real numbers, which are made floats of a kind where one
       of them is a float; of two rationals with nothing imaginary it is the rational */
    { "#C(1 2)", "#C(1 2)" },
    { "#c(1.5 2)", "#C(1.5 2.0)" },
    { "#C(1 0)", "1" },
    { "#C(1/2 -3/4)", "#C(1/2 -3/4)" },
    { "#C(1 2.0d0)", "#C(1.0d0 2.0d0)" },
    { "#C(0.0 0)", "#C(0.0 0.0)" },
    { "#C(-0.0 1)", "#C(-0.0 1.0)" },
    { "#C (3 4)", "#C(3 4)" },
    { "#C(#x10 #b11)", "#C(16 3)" },
    { "(#C(1 2) . #(#C(4/2 1) #C(5 0.0)))", "(#C(1 2) . #(#C(2 1) #C(5.0 0.0)))" },
    { "#C(" DIGITS_256 " -1)", "#C(" DIGITS_256 " -1)" },
    { "(#+nope #C(1 2) #-nope #C(3 4) #+nope #C(a b c))", "(#C(3 4))" },
    { "(#+nope " DIGITS_256 "/3 #+nope #x" HEX_64 HEX_64 HEX_64 HEX_64 "/" HEX_64 " a)", "(A)" },
    /* a name of as many characters as the reader's own room for a token holds, and names of more, which go on in
       the heap: one of letters, and one of digits with a letter behind them */
    { NAME_64 NAME_64 NAME_64 NAME_63, NAME_64 NAME_64 NAME_64 NAME_63 },
    { NAME_64 NAME_64 NAME_64 NAME_64, NAME_64 NAME_64 NAME_64 NAME_64 },
    { DIGITS_256 "x", "|" DIGITS_256 "X|" }, /* in bars, as a name that can be a number of a later standard is */
    /* a float of more digits than a float keeps: the digits that decide it are the first ones */
    { "1." DIGITS_256 DIGITS_256 DIGITS_256 DIGITS_256 "d0", "1.1234567890123457d0" },
    { "1" DIGITS_256 ".5d-256", "1.1234567890123457d0" },
    /* the digits after those are a mark when one of them is not zero: 54 digits write the place half way between
       1 and the next double float, which reads as the even one of the two, and a 1 after 768 zeroes more makes it
       the next one */
    { "1.00000000000000011102230246251565404236316680908203125" ZEROES_256 ZEROES_256 ZEROES_256 "0d0", "1.0d0" },
    { "1.00000000000000011102230246251565404236316680908203125" ZEROES_256 ZEROES_256 ZEROES_256 "1d0",
      "1.0000000000000002d0" },
    /* floats: single ones, and double ones with a D or an L before the exponent; what comes back is the fewest
       digits that read as the same float, as SBCL writes them */
    { "1.5", "1.5" },
    { ".5", "0.5" },
    { "-0.0", "-0.0" },
    { "1e3", "1000.0" },
    { "1.e3", "1000.0" },
    { "6.02e+23", "6.02e23" },
    { "9999999.0", "9999999.0" },
    { "1.0E7", "1.0e7" },
    { "0.001", "0.001" },
    { "1s-4", "1.0e-4" },
    { "0.1f0", "0.1" },
    { "123456789.123456789", "1.2345679e8" },
    { "3.4028235e38", "3.4028235e38" },
    { "1e-45", "1.0e-45" },
    { "7e-46", "0.0" },
    { "1.5d0", "1.5d0" },
    { "-1L0", "-1.0d0" },
    { "0.1d0", "0.1d0" },
    { "1d7", "1.0d7" },
    { "123456789.123456789d0", "1.2345678912345679d8" },
    { "1.7976931348623157d308", "1.7976931348623157d308" },
    { "4.9d-324", "5.0d-324" },
    { "1d-800", "0.0d0" },
    /* the nearest float, whatever the count of digits: half way between two floats it is the even one, and a
       digit forty places on tips it */
    { "1.000000059604644775390625", "1.0" },
    { "1.0000000596046447753906250000000000000000000000001", "1.0000001" },
    /* the fewest digits that read back: where the end of what reads as the float counts and where it does not,
       a last digit that lies half way, and a power of two, whose neighbour below is half as far away */
    { "4.7515798e8", "4.7515798e8" },
    { "3.525035e7", "3.525035e7" },
    { "1.1047722e8", "1.1047722e8" },
    { "2.4414063e-4", "2.4414063e-4" },
    { "9.8607613e-32", "9.8607613e-32" },
    { "(1.5 . 2.5d0)", "(1.5 . 2.5d0)" },
    /* symbols */
    { "foo", "FOO" },
    { "Foo-Bar", "FOO-BAR" },
    { "|foo|", "|foo|" },
    { "|FOO|", "FOO" },
    { "a\\ b", "|A B|" },
    { "fo\\o", "|FOo|" },
    { "||", "||" },
    { "|1|", "|1|" },
    { "\\1", "|1|" },
    { "|1.5|", "|1.5|" },
    { "1+", "1+" },
    { "+", "+" },
    { "-", "-" },
    /* a name that could be a number to another Lisp is written between bars as well (CLHS 2.3.1.1): digits with
       signs, points, slashes, ^ and _ and letters that stand alone, unless it has no digit, begins with a letter or
       a slash, or ends with a sign */
    { "1e", "|1E|" },
    { "1/", "|1/|" },
    { "+.e2", "|+.E2|" },
    { "1/2/3", "|1/2/3|" },
    { "1/-2", "|1/-2|" },
    { "1/2.", "|1/2.|" },
    { "1_000", "|1_000|" },
    { "^2", "|^2|" },
    { "1e5x", "|1E5X|" },
    { "1ex", "1EX" },
    { "+.e", "+.E" },
    { "e1", "E1" },
    { "/5", "/5" },
    { "1e-", "1E-" },
    { "1%", "1%" },
    { "a.b", "A.B" },
    { ".b", ".B" },
    { "|.|", "|.|" },
    /* SBCL writes three more kinds of name between bars, and the printer here does the same: a name with a # at any
       place, a name with a point among the signs that begin it, then letters and then a digit, and a name with a
       character from U+0080 to U+00A0 or one of the signs of Latin-1 that are neither a letter nor a mark of text */
    { "a#", "|A#|" },
    { "1#2", "|1#2|" },
    { "+.aa1", "|+.AA1|" },
    { ".+sa2", "|.+SA2|" },
    { "+.aa", "+.AA" },
    { "a\xc2\xa0", "|A\xc2\xa0|" },
    { "a\xc2\xb2", "|A\xc2\xb2|" },
    { "a\xc2\xa9", "A\xc2\xa9" },
    /* a name with a digit and a sign or a point and a letter above U+00FF that has a case gets bars, as a
       name that SBCL takes for a number by its count: a capital N with a tilde, a capital A with an inverted
       breve, a capital B with a line below. A Han character has no case, so a digit and it get none (#734) */
    { "0\xc3\x91", "|0\xc3\x91|" },
    { ".0\xc8\x82", "|.0\xc8\x82|" },
    { "+\xe1\xb8\x86" "0", "|+\xe1\xb8\x86" "0|" },
    { "0\xe4\xb8\xad", "0\xe4\xb8\xad" },
    /* above U+00FF, a name with a character that the normal form NFKC changes gets bars, as SBCL writes it (issue
       #685): the ligature IJ, the long s, the ligature fi, a subscript w that Unicode 17 does not have yet, and
       U+2FA1D, the last of the table. A capital A with a macron, a capital L with a caron between two ranges of the
       table, U+2FA1E after its end and the small ligature ij, a small letter with a capital (issue #205), get none */
    { "\xc4\xb2", "|\xc4\xb2|" },
    { "a\xc5\xbf", "|A\xc5\xbf|" },
    { "\xef\xac\x81x", "|\xef\xac\x81X|" },
    { "\xe2\x82\x9d", "|\xe2\x82\x9d|" },
    { "\xf0\xaf\xa8\x9d", "|\xf0\xaf\xa8\x9d|" },
    { "\xc4\x80", "\xc4\x80" },
    { "\xc4\xbd", "\xc4\xbd" },
    { "\xf0\xaf\xa8\x9e", "\xf0\xaf\xa8\x9e" },
    { "\xc4\xb3", "\xc4\xb3" },
    /* a name that NFKC changes gets bars, as SBCL writes it (issues #700 and #720): an E and the mark of an acute
       accent, an A with a dot below and then a circumflex, a kana and the mark of its voice, a syllable of Hangul
       and its last consonant, and two marks out of the order of their classes. A mark at the start of a name gets
       none. A mark gets none after a character that it does not come together with: the seven names of #720. An
       E with an acute accent and then the grave accent below get none: they change places, and come together again
       as they were */
    { "e\xcc\x81", "|E\xcc\x81|" },
    { "a\xcc\xa3\xcc\x82", "|A\xcc\xa3\xcc\x82|" },
    { "\xe3\x81\x8b\xe3\x82\x99", "|\xe3\x81\x8b\xe3\x82\x99|" },
    { "\xea\xb0\x80\xe1\x86\xa8", "|\xea\xb0\x80\xe1\x86\xa8|" },
    { "x\xcc\x81\xcc\x96", "|X\xcc\x81\xcc\x96|" },
    { "\xcc\x81" "e", "\xcc\x81" "E" },
    { "x\xcc\x81", "X\xcc\x81" },
    { "ab\xcc\x81", "AB\xcc\x81" },
    { "e\xcc\xb8", "E\xcc\xb8" },
    { "q\xcc\x87", "Q\xcc\x87" },
    { "-\xcc\x81", "-\xcc\x81" },
    { "a0\xcc\x81", "A0\xcc\x81" },
    { "\xe1\x84\x80\xe1\x86\xa8", "\xe1\x84\x80\xe1\x86\xa8" },
    { "\xc3\x89\xcc\x96", "\xc3\x89\xcc\x96" },
    { "|#a|", "|#a|" },
    { "|a:b|", "|a:b|" },
    { "a\\:b", "|A:B|" },
    { "|a\\|b|", "|a\\|b|" },
    { "caf\xc3\xa9", "CAF\xc3\xa9" },
    { "nil", "NIL" },
    { "()", "NIL" },
    { "( )", "NIL" },
    { "t", "T" },
    { "*package*", "*PACKAGE*" },
    { ":key", ":KEY" },
    { "keyword:key", ":KEY" },
    { ":|key|", ":|key|" },
    /* two bars with nothing between them are a name of no characters, after a colon as anywhere */
    { ":||", ":||" },
    { "keyword:||", ":||" },
    { "(:a :|| :|a|)", "(:A :|| :|a|)" },
    { "clara.self-test::||", "||" },
    { "cl:t", "T" },
    { "common-lisp::nil", "NIL" },
    { "clara.self-test::foo", "FOO" },
    { "#:gensym", "#:GENSYM" },
    /* characters */
    { "#\\a", "#\\a" },
    { "#\\A", "#\\A" },
    { "#\\space", "#\\ " },
    { "#\\ ", "#\\ " },
    { "#\\Newline", "#\\Newline" },
    { "#\\LINEFEED", "#\\Newline" },
    { "#\\tab", "#\\Tab" },
    { "#\\Rubout", "#\\Rubout" },
    { "#\\nul", "#\\Nul" },
    { "#\\(", "#\\(" },
    { "#\\\\", "#\\\\" },
    { "#\\;", "#\\;" },
    { "#\\\xc3\xa9", "#\\\xc3\xa9" },
    { "#\\u+e9", "#\\\xc3\xa9" },
    { "#\\U+2600", "#\\\xe2\x98\x80" },
    { "#\\U+1F600", "#\\\xf0\x9f\x98\x80" },
    { "#\\U+1", "#\\U+1" },
    { "#\\u+9B", "#\\U+9B" },
    /* strings */
    { "\"\"", "\"\"" },
    { "\"hello, world\"", "\"hello, world\"" },
    { "\"a\\\"b\\\\c\"", "\"a\\\"b\\\\c\"" },
    { "\"a\\nb\"", "\"anb\"" },
    { "\"two\nlines\"", "\"two\nlines\"" },
    { "\"caf\xc3\xa9 \xe2\x98\x80 \xf0\x9f\x98\x80\"", "\"caf\xc3\xa9 \xe2\x98\x80 \xf0\x9f\x98\x80\"" },
    { "\"; not a comment #| nor this\"", "\"; not a comment #| nor this\"" },
    /* lists */
    { "(a b c)", "(A B C)" },
    { "(a . b)", "(A . B)" },
    { "(a . (b . (c)))", "(A B C)" },
    { "(a . nil)", "(A)" },
    { "((a) (b (c)) . d)", "((A) (B (C)) . D)" },
    { "(a.b)", "(A.B)" },
    { "(a .b)", "(A .B)" },
    { "(1 2 . 3)", "(1 2 . 3)" },
    { "(a\"b\"c)", "(A \"b\" C)" },
    { "(a(b)c)", "(A (B) C)" },
    { "( a ; a comment\n b )", "(A B)" },
    { "(a #| b #| c |# d |# e)", "(A E)" },
    { "#| before |# (a) ; after", "(A)" },
    { "'a", "'A" },
    { "''a", "''A" },
    { "' a", "'A" },
    { "(quote a)", "'A" },
    { "(quote a b)", "(QUOTE A B)" },
    { "(quote . a)", "(QUOTE . A)" },
    { "(quote)", "(QUOTE)" },
    { "'(a 'b)", "'(A 'B)" },
    { "#'car", "#'CAR" },
    { "(function car)", "#'CAR" },
    { "`a", "`A" },
    { "`(a ,b ,@c . ,d)", "`(A ,B ,@C . ,D)" },
    { "`(a `(b ,(c ,d)))", "`(A `(B ,(C ,D)))" },
    { "`(a ,.b)", "`(A ,@B)" },
    /* a vector inside a backquote is a form that makes one, and is written back as it was read (issue #587) */
    { "`#(a ,b)", "`#(A ,B)" },
    { "`(a #(b c) #(d ,@e) #())", "`(A #(B C) #(D ,@E) #())" },
    { "`#1A(a ,b)", "`#(A ,B)" },
    { "`(a `#(b ,(c ,d)))", "`(A `#(B ,(C ,D)))" },
    { "`,(apply #'vector `(a ,b))", "`#(A ,B)" },
    { "`,(apply #'list `(a ,b))", "`,(APPLY #'LIST `(A ,B))" }, /* only VECTOR makes one */
    /* an array of several dimensions with a comma inside a backquote is a form that makes one, written back as it
       was read (issue #615); a structure the same, but it needs a defined type, so tools/resumed.txt shows one */
    { "`#2A((1 ,b) (c 2))", "`#2A((1 ,B) (C 2))" },
    { "`(a #3A(((,x)) ((2))))", "`(A #3A(((,X)) ((2))))" },
    /* what is there on one Lisp and not on another */
    { "(a #+clara b #-clara c #+(or nope (not clara)) d #-(and clara nope) e)", "(A B E)" },
    { "#+nope (sb-thread:x #\\nosuchname 1.5 no:where \"s\") a", "A" },
    { "#-nope a", "A" },
    { "(#+nope a)", "NIL" },
    { "#+(and) #+(or) a b", "B" },
    /* vectors */
    { "#()", "#()" },
    { "#(1 #(2 3) \"x\" y #\\z)", "#(1 #(2 3) \"x\" Y #\\z)" },
    { "(a #(b (c)) . #(d))", "(A #(B (C)) . #(D))" },
    /* a vector of a length that is said, and the vector that #1A makes of a list, a vector or a string */
    { "(#3(a) #3(a b) #0() #1A(a (b)) #1a\"ab\" #1A#(1 2))", "(#(A A A) #(A B B) #() #(A (B)) #(#\\a #\\b) #(1 2))" },
    /* a vector of bits, of a length that is said or as long as its bits; and an array of as many dimensions as the
       number says, whose rows are lists, vectors or strings (issues #424 and #433) */
    { "(#*101 #* #3*01 #1*1 #0*)", "(#*101 #* #*011 #*1 #*)" },
    { "(#2A((1 2) (3 4)) #0A5 #0A(a) #2A(\"ab\" #(c d)) #3A(((1) (2))) #2A() #2A(()))",
      "(#2A((1 2) (3 4)) #0A5 #0A(A) #2A((#\\a #\\b) (C D)) #3A(((1) (2))) #2A() #2A(()))" },
    /* an integer in a base that is said */
    { "(#3r102 #36rZZ #2R-101 #16r+ff)", "(11 1295 -5 255)" },
    /* an object under a number, and the same object where the number comes back */
    { "(#1=(a b) #1# #2=c . #1#)", "((A B) (A B) C A B)" },
    /* what #+ and #- leave out is read past, whatever of the # syntax it is: nothing of it is made or evaluated,
       and a label there is the label of nothing */
    { "(#+nope #.(a) #+nope #p\"x\" #+nope #c(1 2) #+nope #*101 #+nope #36r?! #+nope #S(a) #+nope #2A(()) #+nope #1=b #+nope #1# #1=(c) #1#)",
      "((C) (C))" },
    /* and a piece of a program */
    { "(defun fact (n) \"n!\" (if (> n 1) (* n (fact (1- n))) 1))",
      "(DEFUN FACT (N) \"n!\" (IF (> N 1) (* N (FACT (1- N))) 1))" },
};

/* Texts the reader has to turn down, and how: an error, or text that has
 * stopped short of a form, or nothing there to read. */
static const struct {
    const char *text;
    enum lisp_read_status status;
} refused[] = {
    { ")", LISP_READ_ERROR },
    { ".", LISP_READ_ERROR },
    { "..", LISP_READ_ERROR },
    { "(a . )", LISP_READ_ERROR },
    { "(a . b c)", LISP_READ_ERROR },
    { "( . a)", LISP_READ_ERROR },
    { "(a . . b)", LISP_READ_ERROR },
    { "(a . b . c)", LISP_READ_ERROR },
    { "')", LISP_READ_ERROR },
    { "(a ' . b)", LISP_READ_ERROR },
    { "1/0", LISP_READ_ERROR }, /* a ratio: nothing can stand over zero */
    { "-3/000", LISP_READ_ERROR },
    { "#x1/0", LISP_READ_ERROR },
    { "#x1/-2", LISP_READ_ERROR },
    { "#x1/2/3", LISP_READ_ERROR },
    { "#b1/2", LISP_READ_ERROR },
    { DIGITS_256 "/0", LISP_READ_ERROR },
    { "#x" HEX_64 HEX_64 HEX_64 HEX_64 "/g", LISP_READ_ERROR },
    /* many digits that are no number: a float further from zero than its kind goes, and digits that are not all
       digits of the base */
    { DIGITS_256 ".5", LISP_READ_ERROR },
    { "#b" DIGITS_256, LISP_READ_ERROR },
    { "#8r" DIGITS_256, LISP_READ_ERROR },
    { "3.4028236e38", LISP_READ_ERROR }, /* a float further from zero than its kind goes */
    { "1d309", LISP_READ_ERROR },
    { "1e99999999999999999999", LISP_READ_ERROR },
    { "1e800", LISP_READ_ERROR },
    { "#b102", LISP_READ_ERROR },
    { "#xyz", LISP_READ_ERROR },
    { "#x", LISP_READ_ERROR },
    { "#x|1|", LISP_READ_ERROR },
    { "nowhere:x", LISP_READ_ERROR },
    { "cl:no-such-symbol", LISP_READ_ERROR },
    { "clara.self-test:foo", LISP_READ_ERROR },
    { "a:b:c", LISP_READ_ERROR },
    { "cl:", LISP_READ_ERROR },
    { ":", LISP_READ_ERROR },
    { "|KEYWORD|:", LISP_READ_ERROR }, /* the bars stand before the colon, and nothing after it */
    { "cl:||", LISP_READ_ERROR }, /* a name of no characters, which COMMON-LISP does not export */
    { "::||", LISP_READ_ERROR },
    { "::a", LISP_READ_ERROR },
    { "cl:::t", LISP_READ_ERROR },
    { "#:a:b", LISP_READ_ERROR },
    { "#<PACKAGE \"KEYWORD\">", LISP_READ_ERROR },
    { "#q", LISP_READ_ERROR },
    { "#2(a b c)", LISP_READ_ERROR }, /* more items than the vector is to have, */
    { "#3()", LISP_READ_ERROR },      /* none to fill it with, */
    { "#4000000000(a)", LISP_READ_ERROR }, /* and more than there is room for */
    { "#99999999999(a)", LISP_READ_ERROR },
    { "#*102", LISP_READ_ERROR },      /* what is no bit, more bits than the number says, and none to fill with */
    { "#*1a", LISP_READ_ERROR },
    { "#2*101", LISP_READ_ERROR },
    { "#3*", LISP_READ_ERROR },
    { "#A(1)", LISP_READ_ERROR },      /* an array without its number of dimensions, with a row that is shorter, */
    { "#2A((1 2) (3))", LISP_READ_ERROR },
    { "#2A((1 2) 3)", LISP_READ_ERROR },
    { "#2A(1 2)", LISP_READ_ERROR },   /* with something that has no rows, and with more dimensions than there are */
    { "#8A()", LISP_READ_ERROR },
    { "#p\"file\"", LISP_READ_ERROR }, /* what there are no objects for yet */
    { "#C(1)", LISP_READ_ERROR }, /* a complex number: two real numbers in a list, no more and no fewer */
    { "#C(1 2 3)", LISP_READ_ERROR },
    { "#C(a b)", LISP_READ_ERROR },
    { "#C 5", LISP_READ_ERROR },
    { "#C()", LISP_READ_ERROR },
    { "#C(1 . 2)", LISP_READ_ERROR },
    { "#C(1 #C(1 2))", LISP_READ_ERROR },
    { "#1A5", LISP_READ_ERROR },
    { "#r10", LISP_READ_ERROR }, /* a base that is not said, or is none, and a digit that the base has not got */
    { "#1r0", LISP_READ_ERROR },
    { "#37r10", LISP_READ_ERROR },
    { "#3r3", LISP_READ_ERROR },
    { "#3r", LISP_READ_ERROR },
    { "#3x10", LISP_READ_ERROR },
    { "#1'a", LISP_READ_ERROR },
    { "#1=#1#", LISP_READ_ERROR }, /* a label for nothing but itself, one that is used twice, and one that nothing has */
    { "(#1=a #1=b)", LISP_READ_ERROR },
    { "(#1=a #2#)", LISP_READ_ERROR },
    { "#1=(a #.(b #1#))", LISP_READ_ERROR }, /* and one inside a #. or a #S whose object is not all read yet */
    { "#1=(a #S(b :c #1#))", LISP_READ_ERROR },
    { "#=a", LISP_READ_ERROR },
    { "##", LISP_READ_ERROR },
    { "#S(nothing-of-the-kind :a 1)", LISP_READ_ERROR },
    { "#S 5", LISP_READ_ERROR },
    { "`#S(nothing-of-the-kind :a ,b)", LISP_READ_ERROR }, /* a comma in a #S still needs a type that is defined (issue #615) */
    { "#1=", LISP_READ_SHORT },
    { "#1A", LISP_READ_SHORT },
    { "#12", LISP_READ_SHORT },
    { "#S(a", LISP_READ_SHORT },
    { "#+", LISP_READ_SHORT },
    { "#+clara", LISP_READ_SHORT },
    { "#-nope (a", LISP_READ_SHORT },
    { "(a #+clara)", LISP_READ_ERROR },
    { "#+ ) a", LISP_READ_ERROR },
    { "#+nope #q b", LISP_READ_ERROR }, /* what is left out still has to be syntax that the reader knows */
    { ",a", LISP_READ_ERROR },
    { ",@a", LISP_READ_ERROR },
    { "`(a ,,b)", LISP_READ_ERROR }, /* two commas to one backquote */
    { "`", LISP_READ_SHORT },
    { "`(a ,", LISP_READ_SHORT },
    { "#\\nosuchname", LISP_READ_ERROR },
    { "#\\U+110000", LISP_READ_ERROR },
    { "#\\U+D800", LISP_READ_ERROR },
    { "#(a . b)", LISP_READ_ERROR },
    { "a\x01", LISP_READ_ERROR },
    { "a b", LISP_READ_ERROR }, /* read_and_print wants one form */
    { "\xff", LISP_READ_ERROR },
    { "\"\xc3\"", LISP_READ_ERROR },         /* the second byte is missing */
    { "\xc0\x80", LISP_READ_ERROR },         /* two bytes for what fits in one */
    { "\xed\xa0\x80", LISP_READ_ERROR },     /* U+D800, half a surrogate pair */
    { "\xf4\x90\x80\x80", LISP_READ_ERROR }, /* U+110000 */
    { "\"abc", LISP_READ_SHORT },
    { "\"abc\\", LISP_READ_SHORT },
    { "(a b", LISP_READ_SHORT },
    { "(a . ", LISP_READ_SHORT },
    { "(a . b", LISP_READ_SHORT },
    { "(a ; b)", LISP_READ_SHORT },
    { "'", LISP_READ_SHORT },
    { "#'", LISP_READ_SHORT },
    { "#(1 2", LISP_READ_SHORT },
    { "#| never closed", LISP_READ_SHORT },
    { "(a #| b |# ", LISP_READ_SHORT },
    { "|abc", LISP_READ_SHORT },
    { "abc\\", LISP_READ_SHORT },
    { "#\\", LISP_READ_SHORT },
    { "#", LISP_READ_SHORT },
    { "", LISP_READ_END },
    { "  \n\t ", LISP_READ_END },
    { "; only a comment", LISP_READ_END },
    { "#| one |# ; and another\n", LISP_READ_END },
};

/* Lists inside lists, as deep as the reader goes, and one deeper, which it
 * has to refuse. The printer gets one deeper than it goes as well, made by
 * hand, and has to cut it short with a #. Nothing takes more stack than
 * this: reading at that depth about 18 KiB of the thread's 64 on x86_64
 * and 14 KiB on AArch64, printing about 8 KiB. */
static void nesting_selftest(void)
{
    static char text[2 * LISP_DEPTH + 4];
    struct text printed;
    lisp form, deep = lisp_fixnum(1);

    for (unsigned depth = LISP_DEPTH; depth <= LISP_DEPTH + 1; depth++) {
        memset(text, '(', depth);
        text[depth] = '1';
        memset(text + depth + 1, ')', depth);
        text[2 * depth + 1] = 0;
        if (read_and_print(text, &printed, &form) != (depth > LISP_DEPTH ? LISP_READ_ERROR : LISP_READ_OK))
            panic("lisp self-test: lists nested %u deep were %s", depth, depth > LISP_DEPTH ? "read" : "refused");
        if (depth == LISP_DEPTH && !same(printed.chars, text))
            panic("lisp self-test: lists nested %u deep came back as %s", depth, printed.chars);
    }
    for (unsigned depth = 0; depth <= LISP_DEPTH; depth++)
        deep = lisp_cons(deep, LISP_NIL);
    printed.length = 0;
    lisp_print(deep, text_put, &printed);
    memset(text, '(', LISP_DEPTH);
    text[LISP_DEPTH] = '#';
    memset(text + LISP_DEPTH + 1, ')', LISP_DEPTH);
    text[2 * LISP_DEPTH + 1] = 0;
    if (!same(printed.chars, text))
        panic("lisp self-test: lists nested %u deep were printed as %s", LISP_DEPTH + 1, printed.chars);
}

/* More symbols than a package's table starts with room for. The table has
 * to grow, three times over, and every name still has to give the symbol
 * it gave the first time. */
static void table_selftest(void)
{
    enum { SYMBOLS = 200 };
    struct lisp_vector *first = lisp_as_vector(lisp_make_vector(SYMBOLS));
    char name[] = "symbol-000";

    for (unsigned pass = 0; pass < 2; pass++)
        for (unsigned i = 0; i < SYMBOLS; i++) {
            lisp symbol;

            name[7] = (char)('0' + i / 100);
            name[8] = (char)('0' + i / 10 % 10);
            name[9] = (char)('0' + i % 10);
            symbol = read_one(name);
            if (!pass)
                first->items[i] = symbol;
            else if (first->items[i] != symbol)
                panic("lisp self-test: with %u symbols in a package, %s is not the symbol it was", SYMBOLS, name);
        }
}

static void count_digit(void *to, char c)
{
    (void)c;
    ++*(unsigned *)to;
}

/* An object larger than a page, and then many pages: the heap has to map
 * what it grows into, and the frames have to come from the allocator. */
static void heap_selftest(void)
{
    enum { ITEMS = 16384 };
    uint64_t frames = pmm_free_frames();
    struct lisp_vector *v = lisp_as_vector(lisp_make_vector(ITEMS));

    for (uint64_t i = 0; i < ITEMS; i++)
        v->items[i] = lisp_fixnum((int64_t)i - ITEMS / 2);
    for (uint64_t i = 0; i < ITEMS; i++)
        if (lisp_fixnum_value(v->items[i]) != (int64_t)i - ITEMS / 2)
            panic("lisp self-test: item %llu of a large vector did not keep its value", i);
    /* Page tables for the new part of the heap come out of the same frames. */
    if (frames - pmm_free_frames() < ITEMS * sizeof(lisp) / PAGE_SIZE)
        panic("lisp self-test: a vector of %u items took %llu page frames", ITEMS, frames - pmm_free_frames());
    /* What a primitive gives back is free at once, with no collection (lisp_give_back, issue
     * #535): the next object of that size lies where it lay. The second vector has free memory
     * or the heap's end behind it, the first has an object behind it. */
    {
        lisp first = lisp_make_vector(ITEMS), second = lisp_make_vector(ITEMS);

        lisp_give_back(lisp_as_vector(second));
        if (lisp_make_vector(ITEMS) != second)
            panic("lisp self-test: a vector that was given back is not where the next one lies");
        lisp_give_back(lisp_as_vector(first));
        if (lisp_make_vector(ITEMS) != first)
            panic("lisp self-test: a vector that was given back in front of an object is not where the next one lies");
    }
    /* A long free block that an object was cut from is one block again when the object is given back:
     * without that, each string of digits that the printer makes and gives back cut a piece off the
     * longest free block, and the text that grew beside them found no block long enough. */
    {
        lisp wide = lisp_make_vector(4 * ITEMS), part;

        lisp_make_vector(ITEMS); /* so that the wide one is not the last object of the heap */
        lisp_give_back(lisp_as_vector(wide));
        part = lisp_make_vector(ITEMS);
        if (part != wide)
            panic("lisp self-test: a vector was not cut from the free block that lies first");
        lisp_give_back(lisp_as_vector(part));
        if (lisp_make_vector(4 * ITEMS) != wide)
            panic("lisp self-test: a free block that an object was cut from and given back to is not one block again");
    }
    /* The printer's way to the digits of an integer leaves nothing in the heap: it gives back the string
     * of digits and the copy that the division wore down (lisp_integer_put, issue #535). */
    {
        struct lisp_heap before, after;
        unsigned digits = 0;

        v = lisp_as_vector(lisp_make_vector(1)); /* nothing lies between the integer and what is made after it */
        v->items[0] = lisp_integer_shift(lisp_fixnum(1), 1500);
        lisp_heap_state(&before);
        if (!lisp_integer_put(v->items[0], 10, count_digit, &digits) || digits != 452)
            panic("lisp self-test: two to the power of 1500 was written with %u digits", digits);
        lisp_heap_state(&after);
        if (after.size != before.size || after.free != before.free)
            panic("lisp self-test: after the digits of an integer the heap is %lld bytes longer, and %lld more bytes of it are free",
                  (long long)(after.size - before.size), (long long)(after.free - before.free));
    }
}

/* Integers of any length (integer.c). No answer is written down here: a
 * generator that begins the same at every boot makes the integers, and each
 * sum on them is held against the others by a rule that holds for any two
 * integers, so that a mistake in one shows unless another makes the same
 * one. An integer is up to twenty-four pieces long, and every other piece
 * of it is all zeros, all ones or a single bit: that is where a carry runs
 * furthest, and where the long division guesses a piece of its quotient
 * one too large. */
enum { INTEGER_PIECES = 24 };

static uint64_t g_chance;

static uint64_t chance(uint64_t below)
{
    g_chance ^= g_chance << 13;
    g_chance ^= g_chance >> 7;
    g_chance ^= g_chance << 17;
    return (g_chance >> 20) % below;
}

/* What a sum came to: an integer, and in its one form. A bignum that a
 * fixnum would hold, or whose highest piece is zero, is not the same
 * object as its equal to EQL, to a hash table or to the printer. */
static lisp came_to(lisp x)
{
    if (lisp_is(x, LISP_BIGNUM)) {
        const struct lisp_bignum *b = lisp_as_bignum(x);
        uint64_t used = lisp_length(b->header) >> 1, negative = lisp_length(b->header) & 1;

        if (used < 2 || !b->piece[used - 1] ||
            (used == 2 && (b->piece[0] | (uint64_t)b->piece[1] << 32) <= (uint64_t)LISP_FIXNUM_MAX + negative))
            panic("lisp self-test: a sum on integers came to a bignum of %llu pieces that is no integer's one form", used);
    } else if (!lisp_is_fixnum(x))
        panic("lisp self-test: a sum on integers failed, or came to what is no integer");
    return x;
}

static lisp plus(lisp x, lisp y)
{
    return came_to(lisp_integer_add(x, y));
}

static lisp minus(lisp x, lisp y)
{
    return came_to(lisp_integer_subtract(x, y));
}

static lisp times(lisp x, lisp y)
{
    return came_to(lisp_integer_multiply(x, y));
}

static lisp negated(lisp x)
{
    return came_to(lisp_integer_negate(x));
}

static lisp moved(lisp x, int64_t by)
{
    return came_to(lisp_integer_shift(x, by));
}

static lisp bits_of(char how, lisp x, lisp y)
{
    return came_to(lisp_integer_bits(how, x, y));
}

static lisp size_of(lisp x)
{
    return lisp_integer_sign(x) < 0 ? negated(x) : x;
}

static void divided(lisp x, lisp y, int down, lisp *quotient, lisp *rest)
{
    if (!lisp_integer_divide(x, y, down, quotient, rest))
        panic("lisp self-test: a division of integers failed");
    came_to(*quotient);
    came_to(*rest);
}

static int sign_of(int n)
{
    return (n > 0) - (n < 0);
}

/* An integer of so many pieces, read as eight digits of base sixteen for
 * each, the highest first. */
static lisp chance_integer(unsigned pieces)
{
    static const uint32_t edges[] = { 0, 0xffffffffu, 0x80000000u, 1, 0x7fffffffu };
    uint8_t digits[8 * INTEGER_PIECES];

    for (unsigned i = 0; i < pieces; i++) {
        uint32_t piece = chance(2) ? (uint32_t)chance(1ULL << 32) : edges[chance(sizeof edges / sizeof edges[0])];

        for (unsigned d = 0; d < 8; d++)
            digits[8 * i + d] = (uint8_t)"0123456789abcdef"[piece >> (28 - 4 * d) & 15];
    }
    return came_to(lisp_integer_read(digits, 8 * pieces, 16, (int)chance(2)));
}

/* How long the next one is: half of them are around where a fixnum ends. */
static unsigned chance_pieces(void)
{
    uint64_t kind = chance(4);

    return (unsigned)(kind < 2 ? chance(4) : kind == 2 ? 4 + chance(5) : 9 + chance(INTEGER_PIECES - 8));
}

static void integer_broken(const char *rule, lisp a, lisp b)
{
    struct text x = { .length = 0 }, y = { .length = 0 };

    lisp_print(a, text_put, &x);
    lisp_print(b, text_put, &y);
    panic("lisp self-test: integers: %s, with a = %s and b = %s", rule, x.chars, y.chars);
}

#define RULE(holds, rule)                \
    do {                                 \
        if (!(holds))                    \
            integer_broken(rule, a, b);  \
    } while (0)

/* The rules, for one pair. */
static void integer_rules(lisp a, lisp b)
{
    static uint8_t digits[2 * 32 * INTEGER_PIECES + 64]; /* those of the longest, in base two */
    lisp zero = lisp_fixnum(0), one = lisp_fixnum(1), sum = plus(a, b), less = minus(a, b), product = times(a, b);
    lisp both = bits_of('&', a, b), either = bits_of('|', a, b), one_of = bits_of('^', a, b), size = size_of(a);
    lisp quotient, rest, only, common, root, power, text, nearest;
    uint64_t length = lisp_integer_length(a), by = chance(length + 70), count, word = 0, bits = 0;
    unsigned base = 2 + (unsigned)chance(35);
    int order = lisp_integer_compare(a, b), fits, spelled = 1;

    /* Sums, and which of the two is the larger. */
    RULE(lisp_eql(minus(sum, b), a) && lisp_eql(minus(sum, a), b) && lisp_eql(plus(b, a), sum),
         "(a + b) - b is not a, or a + b is not b + a");
    RULE(lisp_eql(plus(less, b), a) && lisp_eql(minus(b, a), negated(less)), "(a - b) + b is not a, or b - a is not -(a - b)");
    RULE(minus(a, a) == zero && plus(a, negated(a)) == zero && lisp_eql(negated(negated(a)), a),
         "a - a is not 0, or -(-a) is not a");
    RULE(sign_of(order) == lisp_integer_sign(less) && sign_of(lisp_integer_compare(b, a)) == -sign_of(order) &&
             !lisp_integer_compare(a, a) && !lisp_eql(a, b) == !!order &&
             lisp_integer_sign(a) == sign_of(lisp_integer_compare(a, zero)),
         "a is not to b as a - b is to 0");
    RULE(lisp_integer_hash(minus(sum, b)) == lisp_integer_hash(a), "a has another hash when it is made another way");
    if (length > 1) {
        only = bits_of('^', a, moved(one, (int64_t)length - 2)); /* a with one of its high bits turned over */
        RULE(!lisp_eql(a, only) && lisp_integer_compare(a, only), "a is the same integer as one that differs from it in a bit");
    }

    /* Products. */
    RULE(lisp_eql(times(b, a), product) && lisp_eql(times(a, plus(b, one)), plus(product, a)) &&
             lisp_eql(times(negated(a), b), negated(product)) &&
             lisp_integer_sign(product) == lisp_integer_sign(a) * lisp_integer_sign(b),
         "a * b is not b * a, or a * (b + 1) is not a * b + a");
    RULE(lisp_eql(times(sum, sum), plus(plus(times(a, a), moved(product, 1)), times(b, b))),
         "(a + b) squared is not a squared, twice a * b and b squared");

    /* Divisions, toward zero and down. */
    if (b != zero)
        for (int down = 0; down < 2; down++) {
            divided(a, b, down, &quotient, &rest);
            RULE(lisp_eql(plus(times(quotient, b), rest), a), "(a / b) * b and what the division left over are not a");
            RULE(lisp_integer_compare(size_of(rest), size_of(b)) < 0 &&
                     (rest == zero || lisp_integer_sign(rest) == lisp_integer_sign(down ? b : a)),
                 "what a / b leaves over is not smaller than b, or has the wrong sign");
            RULE(lisp_integer_divide(a, b, down, &only, NULL) && lisp_eql(only, quotient) &&
                     lisp_integer_divide(a, b, down, NULL, &only) && lisp_eql(only, rest),
                 "a / b is another when only the half of it is asked for");
            divided(product, b, down, &quotient, &rest);
            RULE(lisp_eql(quotient, a) && rest == zero, "(a * b) / b is not a with nothing left over");
        }
    common = came_to(lisp_integer_gcd(a, b));
    if (common == zero)
        RULE(a == zero && b == zero, "nothing divides both a and b");
    else {
        divided(a, common, 0, &quotient, &rest);
        RULE(rest == zero && lisp_integer_sign(common) > 0, "the greatest divisor of a and b does not divide a");
        divided(b, common, 0, &only, &rest);
        RULE(rest == zero && lisp_integer_gcd(quotient, only) == one,
             "the greatest divisor of a and b does not divide b, or a greater one divides both");
    }
    RULE(lisp_eql(lisp_integer_gcd(product, b), size_of(b)), "the greatest divisor of a * b and b is not the size of b");
    root = came_to(lisp_integer_root(size));
    RULE(lisp_integer_sign(root) >= 0 && lisp_integer_compare(times(root, root), size) <= 0 &&
             lisp_integer_compare(times(plus(root, one), plus(root, one)), size) > 0,
         "the root of the size of a is not the largest integer whose square is no more than it");

    /* Bits. */
    power = moved(one, (int64_t)by);
    RULE(lisp_eql(moved(moved(a, (int64_t)by), -(int64_t)by), a) && lisp_eql(moved(a, (int64_t)by), times(a, power)),
         "a moved up by some bits is not a times that power of two, or does not move down to a again");
    divided(a, power, 1, &quotient, &rest);
    RULE(lisp_eql(moved(a, -(int64_t)by), quotient),
         "a moved down by some bits is not a divided by that power of two and rounded down");
    RULE(moved(a, -(int64_t)length) == lisp_fixnum(lisp_integer_sign(a) < 0 ? -1 : 0) &&
             (!length || moved(a, 1 - (int64_t)length) == lisp_fixnum(lisp_integer_sign(a) < 0 ? -2 : 1)),
         "a does not take as many bits as its length says");
    RULE(lisp_eql(plus(both, either), sum) && lisp_eql(bits_of('^', one_of, b), a) &&
             lisp_eql(bits_of('|', both, one_of), either) && lisp_eql(bits_of('^', both, either), one_of),
         "the bits that a and b both have, that either has and that one of them has do not add up");
    RULE(lisp_eql(bits_of('^', a, lisp_fixnum(-1)), minus(negated(a), one)) && lisp_eql(bits_of('&', a, a), a) &&
             lisp_eql(bits_of('|', a, a), a) && bits_of('^', a, a) == zero,
         "the bits of a turned over are not -a - 1, or a with its own bits is not a");
    fits = lisp_integer_word(a, &word);
    RULE(fits == (lisp_integer_compare(a, came_to(lisp_integer_unsigned(~0ULL))) <= 0 &&
                  lisp_integer_compare(a, came_to(lisp_integer(-0x7fffffffffffffffLL - 1))) >= 0) &&
             (!fits || lisp_eql(lisp_integer_sign(a) < 0 ? lisp_integer((int64_t)word) : lisp_integer_unsigned(word), a)),
         "a is not the 64 bits that it is as a word, or is one that is too long for a word");

    /* Digits, in a base that chance picks, and the floats. */
    text = lisp_integer_digits(a, base);
    RULE(lisp_is(text, LISP_STRING), "a has no digits");
    count = lisp_length(lisp_as_string(text)->header);
    RULE(count && count <= sizeof digits, "a has no digits, or more than an integer that long can have");
    for (uint64_t i = 0; i < count; i++) {
        uint32_t c = lisp_as_string(text)->chars[i];

        spelled &= c >= '0' && c <= 'Z' && (c <= '9' || c >= 'A') && (c <= '9' ? c - '0' : c - 'A' + 10) < base;
        digits[i] = (uint8_t)c;
    }
    RULE(spelled && (count == 1 || digits[0] != '0') &&
             lisp_eql(lisp_integer_read(digits, count, base, lisp_integer_sign(a) < 0), a),
         "the digits of a do not spell a");
    for (int wide = 0; wide < 2; wide++) {
        RULE(sign_of(lisp_integer_compare_float(a, wide, 0)) == lisp_integer_sign(a), "a is not to the float 0.0 as it is to 0");
        if (lisp_integer_float(wide, b, &bits)) /* another number as a rule, and as often as not on the other side of zero */
            RULE(sign_of(lisp_integer_compare_float(a, wide, bits)) ==
                     sign_of(lisp_integer_compare(a, came_to(lisp_integer_of_float(wide, bits)))),
                 "a is not to the float of b as it is to the integer that the float is");
        if (!lisp_integer_float(wide, a, &bits)) {
            RULE(length >= (wide ? 1024 : 128), "a has no float, and is not too large for one");
            continue;
        }
        nearest = came_to(lisp_integer_of_float(wide, bits));
        RULE(length <= (wide ? 1024 : 128) &&
                 lisp_integer_compare(moved(size_of(minus(a, nearest)), wide ? 53 : 24), size_of(nearest)) <= 0,
             "the float of a is not the nearest float to it");
        RULE(sign_of(lisp_integer_compare_float(a, wide, bits)) == sign_of(lisp_integer_compare(a, nearest)) &&
                 !lisp_integer_compare_float(nearest, wide, bits),
             "a is not to its float as it is to the integer that the float is");
    }
    RULE(a == zero || !lisp_integer_float(1, moved(a, 1100), &bits),
         "a moved up by more bits than a double float has room for has one all the same");
}
#undef RULE

static unsigned integer_selftest(void)
{
    enum { PAIRS = 160 };
    /* Dividends and divisors that make the long division take back a guess: from the tests of divmnu in
     * Hacker's Delight (Henry S. Warren, 9-2). */
    static const char *const taken_back[][2] = {
        { "800000000000000000000003", "200000000000000000000001" },
        { "000080000000000000000003", "000020000000000000000001" },
        { "00007fff000080000000000000000000", "000080000000000000000001" },
        { "8000000000000000fffffffe00000000", "80000000000000000000ffff" },
        { "8000000000000000fffffffe00000000", "8000000000000000ffffffff" },
    };
    /* Where a fixnum ends, where a piece does and where a word does, each with every other: in base sixteen. */
    static const char *const edges[] = { "0",
                                         "1",
                                         "-1",
                                         "ffffffff",
                                         "100000000",
                                         "-100000000",
                                         "3fffffffffffffff",
                                         "4000000000000000",
                                         "-4000000000000000",
                                         "-4000000000000001",
                                         "8000000000000000",
                                         "-8000000000000000",
                                         "ffffffffffffffff",
                                         "10000000000000000",
                                         "-10000000000000000" };
    enum { EDGES = sizeof edges / sizeof edges[0] };
    lisp one = lisp_fixnum(1), a, b;
    uint64_t bits = 0;

    g_chance = 0x9e3779b97f4a7c15ULL;
    for (unsigned i = 0; i < EDGES; i++)
        for (unsigned j = 0; j < EDGES; j++) {
            int below = edges[i][0] == '-', under = edges[j][0] == '-';

            integer_rules(came_to(lisp_integer_read((const uint8_t *)edges[i] + below, strlen(edges[i]) - (size_t)below, 16, below)),
                          came_to(lisp_integer_read((const uint8_t *)edges[j] + under, strlen(edges[j]) - (size_t)under, 16, under)));
        }
    for (unsigned pair = 0; pair < PAIRS; pair++) {
        a = chance_integer(chance_pieces());
        b = chance_integer(chance_pieces());
        integer_rules(a, b);
        /* A dividend that the divisor all but divides, and one just short of the divisor moved up by whole
         * pieces: what is left over is as small or as large as it gets. */
        if (pair % 4 == 0)
            integer_rules(plus(times(b, chance_integer(chance_pieces())), lisp_fixnum((int64_t)chance(3) - 1)), b);
        if (pair % 4 == 2)
            integer_rules(minus(moved(b, 32 * (int64_t)chance(4)), lisp_fixnum((int64_t)chance(3))), b);
    }
    for (unsigned i = 0; i < sizeof taken_back / sizeof taken_back[0]; i++)
        integer_rules(came_to(lisp_integer_read((const uint8_t *)taken_back[i][0], strlen(taken_back[i][0]), 16, 0)),
                      came_to(lisp_integer_read((const uint8_t *)taken_back[i][1], strlen(taken_back[i][1]), 16, (int)(i & 1))));

    /* Where the floats end: the largest of a kind is the nearest to every integer up to halfway from it to the
     * next power of two, and the integer halfway has none. And an integer halfway between two floats goes to
     * the one whose last bit is 0. */
    for (int wide = 0; wide < 2; wide++) {
        int most = wide ? 1024 : 128, places = wide ? 53 : 24;
        lisp top = moved(one, most), half = minus(top, moved(one, most - places - 1));
        lisp largest = minus(top, moved(one, most - places));

        if (lisp_integer_float(wide, half, &bits) || lisp_integer_float(wide, negated(half), &bits) ||
            lisp_integer_float(wide, top, &bits) || !lisp_integer_float(wide, minus(half, one), &bits) ||
            !lisp_eql(lisp_integer_of_float(wide, bits), largest) ||
            !lisp_integer_float(wide, plus(negated(half), one), &bits) ||
            !lisp_eql(lisp_integer_of_float(wide, bits), negated(largest)))
            panic("lisp self-test: the largest %s float is not the float of the integers up to halfway past it, "
                  "or an integer further out has a float",
                  wide ? "double" : "single");
    }
    a = moved(one, 70);
    if (!lisp_integer_float(1, plus(a, moved(one, 17)), &bits) || !lisp_eql(lisp_integer_of_float(1, bits), a) ||
        !lisp_integer_float(1, plus(a, plus(moved(one, 17), one)), &bits) ||
        !lisp_eql(lisp_integer_of_float(1, bits), plus(a, moved(one, 18))) ||
        !lisp_integer_float(1, plus(a, moved(lisp_fixnum(3), 17)), &bits) ||
        !lisp_eql(lisp_integer_of_float(1, bits), plus(a, moved(one, 19))))
        panic("lisp self-test: an integer halfway between two double floats does not go to the one whose last bit is 0");
    if (lisp_integer_float(1, moved(one, 3000), &bits))
        panic("lisp self-test: an integer of three thousand bits has a double float");
    return EDGES * EDGES + PAIRS + PAIRS / 2 + (unsigned)(sizeof taken_back / sizeof taken_back[0]);
}

/* Ratios (rational.c), in the same way: chance makes two rational numbers
 * of four integers, and each sum on them is held against the others by a
 * rule that holds for any two rationals. What a sum comes to has to be in
 * the one form that a rational has: an integer, or a ratio of two integers
 * that share no divisor, the lower one 2 or more. */
static lisp came_out(lisp x)
{
    if (lisp_is(x, LISP_RATIO)) {
        lisp top = came_to(lisp_as_ratio(x)->numerator), bottom = came_to(lisp_as_ratio(x)->denominator);

        if (lisp_integer_compare(bottom, lisp_fixnum(1)) <= 0 || lisp_integer_gcd(top, bottom) != lisp_fixnum(1))
            panic("lisp self-test: a sum on rationals came to a ratio that is not in a ratio's one form");
        return x;
    }
    return came_to(x);
}

static lisp top_of(lisp x)
{
    return lisp_is(x, LISP_RATIO) ? lisp_as_ratio(x)->numerator : x;
}

static lisp bottom_of(lisp x)
{
    return lisp_is(x, LISP_RATIO) ? lisp_as_ratio(x)->denominator : lisp_fixnum(1);
}

static lisp ratio_sum(lisp x, lisp y)
{
    return came_out(lisp_rational_add(x, y));
}

static lisp ratio_less(lisp x, lisp y)
{
    return came_out(lisp_rational_subtract(x, y));
}

static lisp ratio_product(lisp x, lisp y)
{
    return came_out(lisp_rational_multiply(x, y));
}

static lisp ratio_quotient(lisp x, lisp y)
{
    return came_out(lisp_rational_divide(x, y));
}

static lisp ratio_size(lisp x)
{
    return lisp_integer_sign(top_of(x)) < 0 ? ratio_less(lisp_fixnum(0), x) : x;
}

static void rational_broken(const char *rule, lisp a, lisp b)
{
    struct text x = { .length = 0 }, y = { .length = 0 };

    lisp_print(a, text_put, &x);
    lisp_print(b, text_put, &y);
    panic("lisp self-test: ratios: %s, with a = %s and b = %s", rule, x.chars, y.chars);
}

#define RULE(holds, rule)                \
    do {                                 \
        if (!(holds))                    \
            rational_broken(rule, a, b); \
    } while (0)

/* The rules, for one pair. */
static void rational_rules(lisp a, lisp b)
{
    lisp zero = lisp_fixnum(0), one = lisp_fixnum(1), sum = ratio_sum(a, b), less = ratio_less(a, b);
    lisp product = ratio_product(a, b), quotient, rest, only, nearest, away, by = chance_integer(1 + (unsigned)chance(2));
    int order = lisp_rational_compare(a, b);
    uint64_t bits = 0, other = 0;

    /* Sums, and which of the two is the larger. */
    RULE(lisp_eql(ratio_less(sum, b), a) && lisp_eql(ratio_less(sum, a), b) && lisp_eql(ratio_sum(b, a), sum),
         "(a + b) - b is not a, or a + b is not b + a");
    RULE(lisp_eql(ratio_sum(less, b), a) && lisp_eql(ratio_less(b, a), ratio_less(zero, less)),
         "(a - b) + b is not a, or b - a is not -(a - b)");
    RULE(ratio_less(a, a) == zero && lisp_eql(ratio_less(zero, ratio_less(zero, a)), a), "a - a is not 0, or -(-a) is not a");
    RULE(sign_of(order) == lisp_integer_sign(top_of(less)) && sign_of(lisp_rational_compare(b, a)) == -sign_of(order) &&
             !lisp_rational_compare(a, a) && !lisp_eql(a, b) == !!order &&
             lisp_integer_sign(top_of(a)) == sign_of(lisp_rational_compare(a, zero)),
         "a is not to b as a - b is to 0");
    RULE(lisp_ratio_hash(ratio_less(sum, b)) == lisp_ratio_hash(a), "a has another hash when it is made another way");

    /* Products and quotients. */
    RULE(lisp_eql(ratio_product(b, a), product) && lisp_eql(ratio_product(a, ratio_sum(b, one)), ratio_sum(product, a)) &&
             lisp_integer_sign(top_of(product)) == lisp_integer_sign(top_of(a)) * lisp_integer_sign(top_of(b)),
         "a * b is not b * a, or a * (b + 1) is not a * b + a");
    if (b != zero) {
        quotient = ratio_quotient(a, b);
        RULE(lisp_eql(ratio_quotient(product, b), a) && lisp_eql(ratio_product(quotient, b), a),
             "(a * b) / b is not a, or (a / b) * b is not");
        RULE(a == zero || lisp_eql(ratio_quotient(b, a), ratio_quotient(one, quotient)), "b / a is not 1 / (a / b)");
        /* FLOOR and TRUNCATE: an integer, and what is left over. */
        for (int down = 0; down < 2; down++) {
            if (!lisp_rational_divide_whole(a, b, down, &quotient, &rest))
                rational_broken("a division of a by b to an integer failed", a, b);
            came_to(quotient);
            came_out(rest);
            RULE(lisp_eql(ratio_sum(ratio_product(quotient, b), rest), a),
                 "the integer that a / b comes to, times b, and what the division left over are not a");
            RULE(lisp_rational_compare(ratio_size(rest), ratio_size(b)) < 0 &&
                     (rest == zero || lisp_integer_sign(top_of(rest)) == lisp_integer_sign(top_of(down ? b : a))),
                 "what a / b leaves over is not smaller than b, or has the wrong sign");
            RULE(lisp_rational_divide_whole(a, b, down, &only, NULL) && lisp_eql(only, quotient) &&
                     lisp_rational_divide_whole(a, b, down, NULL, &only) && lisp_eql(only, rest),
                 "a / b is another when only the half of it is asked for");
        }
    }

    /* The two integers of a, and a made of two others that are to each other as those. */
    RULE(lisp_eql(came_out(lisp_rational(top_of(a), bottom_of(a))), a) &&
             (by == zero || lisp_eql(came_out(lisp_rational(times(top_of(a), by), times(bottom_of(a), by))), a)),
         "a is not its upper integer over its lower one, or is not when both are multiplied by the same integer");

    /* Floats. The float of a is the nearest of its kind: neither of the two floats beside it is nearer, and
     * where one is as near, the last bit of a's is 0. A float is the next one when its bits are one more. */
    for (int wide = 0; wide < 2; wide++) {
        int most = wide ? 1024 : 128, places = wide ? 53 : 24;
        uint64_t sign = 1ULL << (wide ? 63 : 31), all = wide ? 0x7ffULL << 52 : 0xffULL << 23, size;
        lisp half = minus(moved(one, most), moved(one, most - places - 1));

        if (!lisp_ratio_float(wide, a, &bits)) {
            RULE(lisp_rational_compare(ratio_size(a), half) >= 0, "a has no float, and is not too large for one");
            continue;
        }
        size = bits & (sign - 1);
        nearest = came_out(lisp_rational_of_float(wide, bits));
        away = ratio_size(ratio_less(a, nearest));
        RULE(lisp_rational_compare(ratio_size(a), half) < 0 && size < all &&
                 !(bits & sign) == (lisp_integer_sign(top_of(a)) >= 0),
             "a has a float and is too large for one, or the float is on the other side of zero");
        for (int up = 0; up < 2; up++) {
            int how;

            if (up ? size + 1 >= all : !size)
                continue;
            other = up ? bits + 1 : bits - 1;
            how = lisp_rational_compare(away, ratio_size(ratio_less(a, came_out(lisp_rational_of_float(wide, other)))));
            RULE(how < 0 || (!how && !(bits & 1)),
                 "the float of a is not the nearest float to it, or of two that are as near not the one whose last bit is 0");
        }
        RULE(lisp_ratio_float(wide, nearest, &other) && (other == bits || !size),
             "the rational that the float of a is does not have that float");
        if (wide && lisp_is(a, LISP_RATIO))
            RULE(lisp_ratio_double(a, &other) ? other == bits && away == zero : away != zero,
                 "a is the same number as a double float, and its float is another; or is not, and its float is a");
        /* RATIONALIZE: the simplest rational that the float stands for has that float, and its lower integer
         * is no larger than that of the rational which the float is. */
        only = came_out(lisp_rational_simplest(wide, bits));
        RULE(lisp_ratio_float(wide, only, &other) && (other == bits || !size) &&
                 lisp_integer_compare(bottom_of(only), bottom_of(nearest)) <= 0 &&
                 lisp_integer_sign(top_of(only)) == lisp_integer_sign(top_of(nearest)),
             "the simplest rational of a's float does not have that float, or is not simpler than the float");
    }
}
#undef RULE

/* A rational that chance makes: two times in three of integers that fit a
 * word or two, and otherwise of longer ones. */
static lisp chance_rational(void)
{
    lisp top = chance_integer(chance(3) ? (unsigned)chance(3) : chance_pieces()), bottom;

    do
        bottom = chance_integer(chance(3) ? 1 + (unsigned)chance(2) : chance_pieces());
    while (bottom == lisp_fixnum(0));
    return came_out(lisp_rational(top, bottom));
}

static unsigned rational_selftest(void)
{
    enum { PAIRS = 120 };
    /* Where a ratio's integers stop being fixnums, where a float's fraction ends, and the plainest ones: an
     * upper and a lower integer each, in base sixteen. */
    static const char *const edges[][2] = {
        { "0", "1" },
        { "1", "1" },
        { "-1", "2" },
        { "1", "3" },
        { "-2", "3" },
        { "3fffffffffffffff", "2" },
        { "-4000000000000001", "2" },
        { "1", "4000000000000000" },
        { "ffffffffffffffff", "100000001" },
        { "ffffff", "1000000" },             /* the single float below 1 */
        { "1ffffff", "2000000" },            /* halfway from it to 1 */
        { "1000001", "1000000" },            /* halfway from 1 to the single float above it */
        { "-1fffffffffffff", "20000000000000" }, /* the double float above -1 */
        { "20000000000001", "20000000000000" },  /* halfway from 1 to the double float above it */
        { "1", "a" },
    };
    enum { EDGES = sizeof edges / sizeof edges[0] };
    lisp edge[EDGES];

    /* The sums of a pair leave tens of kilobytes behind: a greatest common divisor makes an integer at every
     * step. Nothing here is a safe point, so nothing collects by itself, and the heap would grow by twelve
     * megabytes, which a world that is saved then keeps. So this collects wherever it holds on to nothing. */
    lisp_collect();
    g_chance = 0x9e3779b97f4a7c15ULL;
    for (unsigned i = 0; i < EDGES; i++) {
        int below = edges[i][0][0] == '-';

        edge[i] = came_out(lisp_rational(
            came_to(lisp_integer_read((const uint8_t *)edges[i][0] + below, strlen(edges[i][0]) - (size_t)below, 16, below)),
            came_to(lisp_integer_read((const uint8_t *)edges[i][1], strlen(edges[i][1]), 16, 0))));
    }
    for (unsigned i = 0; i < EDGES; i++)
        for (unsigned j = 0; j < EDGES; j++)
            rational_rules(edge[i], edge[j]);
    for (unsigned pair = 0; pair < PAIRS; pair++) {
        lisp a, b;

        if (pair % 8 == 0)
            lisp_collect(); /* the edges are done with, and so is every pair before this one */
        a = chance_rational();
        b = chance_rational();
        rational_rules(a, b);
        if (pair % 4 == 0) /* a ratio and an integer, either way round */
            rational_rules(a, chance_integer(chance_pieces()));
        if (pair % 4 == 2)
            rational_rules(chance_integer(chance_pieces()), b);
    }
    return EDGES * EDGES + PAIRS + PAIRS / 2;
}

/* The reader and the printer, in a world that this boot has made. One
 * that came from an image is somebody's, with whatever they made of it,
 * and is not the place to try what a new world has to be like: the
 * runtime was tested on the boot that made it. */
void lisp_selftest(void)
{
    struct lisp_symbol *package = lisp_as_symbol(lisp_roots.package);
    lisp user = package->value, scratch, form, key, foo;
    struct text printed, again;
    struct lisp_reader r;
    unsigned line = 0, column = 0;
    uint64_t word;

    if (g_resumed)
        return;

    /* The words themselves. */
    if (lisp_fixnum_value(lisp_fixnum(LISP_FIXNUM_MAX)) != LISP_FIXNUM_MAX ||
        lisp_fixnum_value(lisp_fixnum(-LISP_FIXNUM_MAX - 1)) != -LISP_FIXNUM_MAX - 1 ||
        lisp_fixnum_value(lisp_fixnum(-1)) != -1 || lisp_fixnum(0) != 0)
        panic("lisp self-test: a fixnum does not come back as the integer it was made of");
    if (lisp_character_code(lisp_character(0x10ffff)) != 0x10ffff || !lisp_is_character(lisp_character('a')) ||
        lisp_is_fixnum(lisp_character('a')) || lisp_is_character(LISP_UNBOUND))
        panic("lisp self-test: a character is not told apart from the other words");
    if (lisp_single_bits(lisp_single(0xbfc00000u)) != 0xbfc00000u || !lisp_is_single(lisp_single(0)) ||
        lisp_is_fixnum(lisp_single(0)) || lisp_is_character(lisp_single(0x00000700u)) ||
        lisp_is_single(lisp_character(0x87)) || lisp_is_single(LISP_UNBOUND) || lisp_is(lisp_single(0), LISP_DOUBLE) ||
        !lisp_is(lisp_double(1), LISP_DOUBLE) || lisp_as_double(lisp_double(~0ULL))->bits != ~0ULL ||
        lisp_is_single(lisp_double(0)) || !lisp_is_float(lisp_double(0)) || lisp_is_float(lisp_fixnum(0)))
        panic("lisp self-test: a float is not told apart from the other words, or does not keep its bits");
    /* An integer is a fixnum for as long as a word holds it, and a bignum from there on: never both, and two
     * bignums that are the same integer are two objects. */
    if (lisp_integer(LISP_FIXNUM_MAX) != lisp_fixnum(LISP_FIXNUM_MAX) ||
        lisp_integer(-LISP_FIXNUM_MAX - 1) != lisp_fixnum(-LISP_FIXNUM_MAX - 1) ||
        !lisp_is(lisp_integer(LISP_FIXNUM_MAX + 1), LISP_BIGNUM) || !lisp_is(lisp_integer(-LISP_FIXNUM_MAX - 2), LISP_BIGNUM) ||
        !lisp_is(lisp_integer_unsigned(~0ULL), LISP_BIGNUM) || lisp_is_fixnum(lisp_integer(LISP_FIXNUM_MAX + 1)) ||
        !lisp_is_integer(lisp_integer(LISP_FIXNUM_MAX + 1)) || !lisp_is_integer(lisp_fixnum(0)) ||
        lisp_is_integer(lisp_double(0)) || lisp_is_float(lisp_integer(LISP_FIXNUM_MAX + 1)) ||
        lisp_integer(LISP_FIXNUM_MAX + 1) == lisp_integer(LISP_FIXNUM_MAX + 1) ||
        !lisp_eql(lisp_integer(LISP_FIXNUM_MAX + 1), lisp_integer(LISP_FIXNUM_MAX + 1)) ||
        lisp_eql(lisp_integer(LISP_FIXNUM_MAX + 1), lisp_integer(-LISP_FIXNUM_MAX - 2)) ||
        lisp_eql(lisp_integer(LISP_FIXNUM_MAX + 1), lisp_integer(LISP_FIXNUM_MAX + 2)) ||
        lisp_integer_subtract(lisp_integer(LISP_FIXNUM_MAX + 1), lisp_fixnum(1)) != lisp_fixnum(LISP_FIXNUM_MAX) ||
        lisp_integer_add(lisp_integer(-LISP_FIXNUM_MAX - 2), lisp_fixnum(1)) != lisp_fixnum(-LISP_FIXNUM_MAX - 1) ||
        !lisp_integer_word(lisp_integer_unsigned(~0ULL), &word) || word != ~0ULL ||
        !lisp_integer_word(lisp_integer(-LISP_FIXNUM_MAX - 2), &word) || word != (uint64_t)(-LISP_FIXNUM_MAX - 2) ||
        lisp_integer_word(lisp_integer_add(lisp_integer_unsigned(~0ULL), lisp_fixnum(1)), &word))
        panic("lisp self-test: an integer is not a fixnum for as long as a word holds it, and a bignum from there on");
    if (!lisp_is_symbol(LISP_NIL) || lisp_is_cons(LISP_NIL) || lisp_is_fixnum(LISP_NIL) ||
        !lisp_is_cons(lisp_cons(LISP_NIL, LISP_NIL)) || !lisp_is(lisp_make_vector(0), LISP_VECTOR) ||
        lisp_is(lisp_make_vector(0), LISP_STRING) || lisp_is(lisp_fixnum(5), LISP_VECTOR))
        panic("lisp self-test: the tags do not tell the objects apart");

    /* From here on names are read in a package that is thrown away at the end. */
    scratch = lisp_make_package("CLARA.SELF-TEST", NULL, lisp_cons(lisp_roots.common_lisp, LISP_NIL));
    package->value = scratch;

    for (unsigned i = 0; i < sizeof forms / sizeof forms[0]; i++) {
        if (read_and_print(forms[i].text, &printed, &form) != LISP_READ_OK)
            panic("lisp self-test: %s was not read", forms[i].text);
        if (!same(printed.chars, forms[i].printed))
            panic("lisp self-test: %s was printed as %s, not %s", forms[i].text, printed.chars, forms[i].printed);
        /* What was printed reads back, and prints the same again. */
        if (read_and_print(printed.chars, &again, &form) != LISP_READ_OK || !same(again.chars, printed.chars))
            panic("lisp self-test: %s was read back as %s", printed.chars, again.chars);
    }
    for (unsigned i = 0; i < sizeof refused / sizeof refused[0]; i++) {
        enum lisp_read_status status = read_and_print(refused[i].text, &printed, &form);

        if (status != refused[i].status)
            panic("lisp self-test: reading %s gave status %u, not %u", refused[i].text, (unsigned)status,
                  (unsigned)refused[i].status);
    }

    /* A text with several forms gives them one by one, and an error says where it is. */
    lisp_reader_init(&r, "1 (2) ; three\n four", 19);
    if (lisp_read(&r, &form) != LISP_READ_OK || form != lisp_fixnum(1) || lisp_read(&r, &form) != LISP_READ_OK ||
        !lisp_is_cons(form) || lisp_read(&r, &form) != LISP_READ_OK || form != read_one("four") ||
        lisp_read(&r, &form) != LISP_READ_END)
        panic("lisp self-test: four forms in one text were not read one after the other");
    lisp_reader_init(&r, "(a\n  (b . ) c)", 14);
    if (lisp_read(&r, &form) != LISP_READ_ERROR || (lisp_reader_where(&r, &line, &column), line != 2 || column != 8))
        panic("lisp self-test: an error on line 2, column 8 was reported at line %u, column %u", line, column);

    /* The same name is the same symbol, and so is every way of writing it. */
    foo = read_one("foo");
    key = read_one(":key");
    if (read_one("FOO") != foo || read_one("|FOO|") != foo || read_one("clara.self-test::foo") != foo ||
        read_one("fo\\O") != foo || read_one("|foo|") == foo || read_one("#:foo") == foo ||
        read_one("#:foo") == read_one("#:foo"))
        panic("lisp self-test: a name does not always give the same symbol");
    if (read_one("nil") != LISP_NIL || read_one("()") != LISP_NIL || read_one("cl:nil") != LISP_NIL ||
        read_one("t") != lisp_roots.t || read_one("common-lisp:t") != lisp_roots.t ||
        read_one("quote") != lisp_roots.quote || lisp_as_cons(read_one("'a"))->car != lisp_roots.quote)
        panic("lisp self-test: the symbols of COMMON-LISP are not found from a package that uses it");
    if (read_one("keyword:key") != key || lisp_as_symbol(key)->value != key ||
        lisp_as_symbol(key)->package != lisp_roots.keyword || lisp_as_symbol(foo)->value != LISP_UNBOUND ||
        lisp_as_symbol(foo)->package != scratch || lisp_as_symbol(LISP_NIL)->value != LISP_NIL)
        panic("lisp self-test: a symbol is not in the package it was read in, or has the wrong value");

    /* From a package that uses no other, each symbol is printed with the
     * package it is in, and that reads back as the same symbol. */
    package->value = lisp_roots.keyword;
    printed.length = 0;
    lisp_print(lisp_cons(foo, lisp_cons(lisp_roots.t, lisp_cons(key, lisp_cons(LISP_NIL, LISP_NIL)))), text_put,
               &printed);
    if (!same(printed.chars, "(CLARA.SELF-TEST::FOO COMMON-LISP:T :KEY COMMON-LISP:NIL)") ||
        lisp_as_cons(read_one(printed.chars))->car != foo)
        panic("lisp self-test: from another package the symbols were printed as %s", printed.chars);
    package->value = user;
    printed.length = 0;
    lisp_print(lisp_roots.keyword, text_put, &printed);
    if (!same(printed.chars, "#<PACKAGE \"KEYWORD\">"))
        panic("lisp self-test: a package was printed as %s", printed.chars);

    package->value = scratch;
    table_selftest();
    nesting_selftest();
    package->value = user;
    heap_selftest();

    /* The scratch package was the last one made, so it is the first in the list. */
    lisp_roots.packages = lisp_as_cons(lisp_roots.packages)->cdr;
    if (lisp_find_package((const uint32_t[]){ 'C', 'L' }, 2) != lisp_roots.common_lisp || lisp_current_package() != user)
        panic("lisp self-test: the packages are not as they were before it");

    kprintf("lisp: the reader and the printer passed: %u texts read and printed back, %u refused, lists %u deep\n",
            (unsigned)(sizeof forms / sizeof forms[0]), (unsigned)(sizeof refused / sizeof refused[0]), LISP_DEPTH);
    kprintf("lisp: the integers passed: %u pairs of them, of up to %u bits, each sum held against the others\n",
            integer_selftest(), 2 * 32 * INTEGER_PIECES);
    kprintf("lisp: the ratios passed: %u pairs of them, each sum held against the others and each float against its neighbours\n",
            rational_selftest());
}

/* What the evaluator makes of a text: the forms in it are evaluated one
 * after the other, and what the last one gives is written down, its
 * values with a space between them, or the error. With a compiler, which
 * is the function that evaluates a form by compiling it
 * (CLARA.COMPILER:EVALUATE, lisp/compiler.lisp), each form goes to that:
 * what is written down is then what compiled code makes of the text. */
/* The address between braces that a nameless function, lock, event, thread
 * or method is written with (issue #260) is another at every boot, so the
 * self-test cannot hold a text against it. As tools/boottest.sh and the
 * host tests do, {HEX}> becomes {...}> here, before what a text gave is
 * held against what it has to be: a missing or a spare address is still
 * caught, only the digits are let go. */
static void strip_identity(struct text *printed)
{
    size_t read = 0, write = 0;

    while (printed->chars[read]) {
        if (printed->chars[read] == '{') {
            size_t end = read + 1;
            while ((printed->chars[end] >= '0' && printed->chars[end] <= '9') ||
                   (printed->chars[end] >= 'A' && printed->chars[end] <= 'F'))
                end++;
            if (end >= read + 4 && printed->chars[end] == '}' && printed->chars[end + 1] == '>') {
                printed->chars[write++] = '{';
                printed->chars[write++] = '.';
                printed->chars[write++] = '.';
                printed->chars[write++] = '.';
                read = end; /* the } and the > are copied next */
                continue;
            }
        }
        printed->chars[write++] = printed->chars[read++];
    }
    printed->chars[write] = 0;
    printed->length = write;
}

static void evaluate_text(const char *source, struct text *printed, lisp compiler)
{
    struct lisp_reader r;
    enum lisp_read_status status;
    lisp form;

    printed->length = 0;
    printed->chars[0] = 0;
    lisp_reader_init(&r, source, strlen(source));
    while ((status = lisp_read(&r, &form)) == LISP_READ_OK) {
        printed->length = 0;
        printed->chars[0] = 0;
        if (compiler) /* (evaluate 'form): made here and handed over at once */
            form = lisp_cons(compiler, lisp_cons(lisp_cons(lisp_roots.quote, lisp_cons(form, LISP_NIL)), LISP_NIL));
        if (!lisp_evaluate(form)) {
            for (const char *s = "error: "; *s; s++)
                text_put(printed, *s);
            lisp_princ(lisp_values.value[0], text_put, printed);
            strip_identity(printed);
            return;
        }
        for (unsigned i = 0; i < lisp_values.count; i++) {
            if (i)
                text_put(printed, ' ');
            lisp_print(lisp_values.value[i], text_put, printed);
        }
    }
    if (status != LISP_READ_END)
        panic("lisp self-test: %s was not read", source);
    strip_identity(printed);
}

#define STACK_FULL "error: the stack is full: the forms are nested too deep, or a function calls itself without end"

/* Two texts about the calls that a thread is in the middle of
 * (CLARA:BACKTRACE), which are the calls of compiled functions: the
 * evaluator's answer is that there are none, and compiled code's is
 * another (compiled, below). The first is what a call is shown as: the
 * parameters that the caller passed, as they are now, the rest by its
 * elements, and a keyword's behind its keyword; a default that a
 * parameter took is not shown (issue #457). The second is which calls there are, by the names of their
 * functions: through a function in C that calls one, in a function that
 * was called for a condition while the call that the condition came up in
 * is still there, for a function in C that failed and for arguments that
 * were not what a function takes, and none of the thread's that made
 * this one. */
#define CALLS_SHOWN \
    "(progn (defun seen (a &optional (b (cdr (car (clara:backtrace)))) &rest more)" \
    " (list b more (cdr (car (clara:backtrace)))))" \
    " (defun keyed (a &key (b 2) (c (cdr (car (clara:backtrace))))) (list c (cdr (car (clara:backtrace)))))" \
    " (list (seen 1) (seen 1 2 3 4) (keyed 1) (keyed 1 :c 3 :b 4)))"
#define CALLS_NAMED \
    "(progn (defun names (n) (let ((names nil)) (dolist (call (clara:backtrace) (reverse names))" \
    " (when (= (length names) n) (return (reverse names)))" \
    " (push (nth-value 2 (function-lambda-expression (car call))) names))))" \
    " (defun inner (x) (list x (names 3))) (defun outer (x) (car (list (funcall #'inner x))))" \
    " (defun failing (x) (list (char-upcase x)))" \
    " (defun caught (x) (handler-bind ((error (lambda (c) (return-from caught (names 3))))) (list (failing x))))" \
    " (defun misused () (list (inner)))" \
    " (defun wrongly () (handler-bind ((error (lambda (c) (return-from wrongly (names 3))))) (list (misused))))" \
    " (list (outer 1) (caught 5) (wrongly) (clara:join-thread (clara:make-thread (lambda () (names 3))))))"

/* A hook hears of what the evaluator expands as it walks: the call of a macro, and a name that stands for a
 * form. Compiled, the text is expanded before the hook is bound, and the hook hears nothing. */
#define HOOK_HEARD \
    "(progn (defmacro ev-twice (x) (list '* 2 x)) (defvar *ev-heard*) (setq *ev-heard* nil)" \
    " (let ((cell (list 1)) (*macroexpand-hook* (lambda (expander form env) (setq *ev-heard*" \
    " (cons (if (consp form) (car form) form) *ev-heard*)) (funcall expander form env))))" \
    " (list (ev-twice 4) (symbol-macrolet ((ev-here (car cell))) ev-here)" \
    " (mapcar (lambda (name) (if (member name *ev-heard*) t)) '(ev-twice ev-here)))))"

/* Texts and what evaluating them has to give. They are evaluated in
 * order, in a package of the self-test's own, and a text can use what an
 * earlier one defined. The first part needs nothing but the substrate;
 * from the macros on, lisp/boot.lisp has its share in the answers.
 *
 * The compiler is held to the same texts and the same answers
 * (compiler_selftest): a compiled function means what the evaluator makes
 * of its forms. Where the two differ all the same, the text is in the
 * table after this one, with what compiled code gives. */
static const struct {
    const char *text, *printed;
} evaluations[] = {
    /* what is its own value, and variables */
    { "42", "42" },
    { "\"text\"", "\"text\"" },
    { "#\\a", "#\\a" },
    { ":key", ":KEY" },
    { "t", "T" },
    { "()", "NIL" },
    { "#(1 a)", "#(1 A)" },
    { "'(a . b)", "(A . B)" },
    { "no-such-variable", "error: the variable NO-SUCH-VARIABLE has no value" },
    { "(no-such-function 1)", "error: the function NO-SUCH-FUNCTION is not defined" },
    { "(1 2)", "error: 1 is not the name of a function, so (1 2) is not a form" },
    /* integers */
    { "(+ 1 2 3)", "6" },
    { "(+)", "0" },
    { "(- 10 3 2)", "5" },
    { "(- 5)", "-5" },
    { "(* 2 3 4)", "24" },
    { "(/ 12 3 2)", "2" },
    { "(/ 7 2)", "7/2" },
    { "(/ 1 0)", "error: division by zero" },
    /* ratios (issue #282): what a division of integers gives that does not come out even, in lowest terms, and
       the integer where it does; the four sums on them, which are exact; and the two integers of one */
    { "(list 1/2 (/ 6 4) (/ 6 3) (/ 3) (+ 1/2 1/3) (- 1/2 1/3) (* 2/3 3/2) (/ 2/3 4/9) (- 1/2) (abs -1/2) (1+ 1/2)"
      " (expt 2/3 -3) (expt 2 -3) (numerator 6/4) (denominator 6/4) (denominator 5) (cl::%type-of 1/2))",
      "(1/2 3/2 2 1/3 5/6 1/6 1 3/2 -1/2 1/2 3/2 27/8 1/8 3 2 1 RATIO)" },
    /* a ratio is compared as the number that it is, with a float too, and nothing is rounded for that; in a sum
       with a float it is made a float; FLOOR and TRUNCATE leave a rational over; and a float as a rational */
    { "(list (< 1/3 1/2) (= 1/2 2/4) (= 1/2 0.5) (eql 1/2 0.5) (equalp 1/2 0.5) (equalp 1/2 0.25) (equalp 0.5d0 3/4)"
      " (< 1/3 0.33333334) (max 1/2 1/3) (min 1/2 0.7) (multiple-value-list (floor 7/2))"
      " (multiple-value-list (truncate -7/2 2/3)) (mod 1/2 1/3) (float 1/3) (float 1/3 1d0) (+ 1/2 0.5)"
      " (rational 0.75) (rationalize 0.1) (rational 0.1))",
      "(T T T NIL T NIL NIL T 1/2 1/2 (3 1/2) (-5 -1/6) 1/6 0.33333334 0.3333333333333333d0 1.0 3/4 1/10"
      " 13421773/134217728)" },
    /* a float taken apart and put together (#406): the three values of each of the two, of a zero and of a float
       smaller than the usual ones too; SCALE-FLOAT gives the nearest float where bits go, the even one of two
       that are as near, a zero where nothing is left, and an error where the answer is too large */
    { "(list (multiple-value-list (decode-float -8.0)) (multiple-value-list (decode-float 0.1d0))"
      " (multiple-value-list (decode-float -0.0)) (multiple-value-list (decode-float 1.0e-45))"
      " (multiple-value-list (integer-decode-float 3.14159)) (multiple-value-list (integer-decode-float -0.0d0))"
      " (multiple-value-list (integer-decode-float 4.0e-45)) (scale-float 1.0 3) (scale-float -1.5d0 10)"
      " (scale-float 1.0 -149) (scale-float 1.0 -150) (scale-float 1.5 -150) (scale-float 1.5 -149)"
      " (scale-float 2.5 -149) (scale-float 1.0d0 -1075) (scale-float 1.5d0 -1075) (scale-float 1.0e-45 276)"
      " (scale-float -0.0 (expt 10 30)) (scale-float -1.0 (- (expt 10 30)))"
      " (handler-case (scale-float 1.0 128) (floating-point-overflow () 'over))"
      " (handler-case (scale-float 1.0d0 (expt 10 30)) (floating-point-overflow () 'over))"
      " (handler-case (scale-float 1.0 (expt 2 40)) (floating-point-overflow () 'over))"
      " (scale-float 1.0 (- (expt 2 40))))",
      "((0.5 4 -1.0) (0.8d0 -3 1.0d0) (0.0 0 -1.0) (0.5 -148 1.0) (13176784 -22 1) (0 0 -1) (3 -149 1) 8.0"
      " -1536.0d0 1.0e-45 0.0 1.0e-45 3.0e-45 3.0e-45 0.0d0 5.0d-324 1.7014118e38 -0.0 -0.0 OVER OVER OVER 0.0)" },
    /* the sign of a float, on 1.0 and on another float, where a double float makes the answer one; how many
       bits a kind keeps and how many a float has, which is fewer for a small one; and what is no float */
    { "(list (float-sign -2.5) (float-sign -0.0) (float-sign 1.0 -3.0) (float-sign -1.0d0 3.0) (float-sign -0.0 0.0)"
      " (float-digits 1.0) (float-digits 1d0) (float-precision 1.0) (float-precision 1d0) (float-precision 0.0)"
      " (float-precision 1.0e-45) (float-precision 1.0e-40) (float-precision 1d-320) (float-radix 1.0)"
      " (handler-case (decode-float 1) (type-error (c) (list (type-error-datum c) (type-error-expected-type c))))"
      " (handler-case (scale-float 1.0 2.0) (type-error (c) (list (type-error-datum c) (symbol-name"
      " (type-error-expected-type c))))) (handler-case (float-sign 1.0 2) (type-error (c) (type-error-datum c))))",
      "(-1.0 -1.0 3.0 -3.0d0 -0.0 24 53 24 53 0 1 17 11 2 (1 FLOAT) (2.0 \"INTEGER\") 2)" },
    /* how one is written in another base, what is refused, and the functions that go by a float */
    { "(list (rationalp 1/2) (integerp 1/2) (let ((*print-base* 16) (*print-radix* t)) (prin1-to-string -10/11))"
      " (let ((*print-radix* t)) (prin1-to-string 1/2)) (read-from-string \"#x10/20\")"
      " (handler-case (/ 1/2 0) (division-by-zero () 'by-zero))"
      " (handler-case (read-from-string \"1/0\") (reader-error () 'unread))"
      " (handler-case (evenp 1/2) (type-error (c) (type-error-datum c))) (sqrt 1/4) (log 8 1/2) (expt 1/4 1/2))",
      "(T NIL \"#x-A/B\" \"#10r1/2\" 1/2 BY-ZERO UNREAD 1/2 0.5 -3.0 0.5)" },
    { "(+ 4611686018427387903 1)", "4611686018427387904" },
    { "(1+ 4611686018427387903)", "4611686018427387904" },
    { "(- -4611686018427387904 1)", "-4611686018427387905" },
    { "(- -4611686018427387904)", "4611686018427387904" },
    { "(* 4611686018427387903 2)", "9223372036854775806" },
    { "(* -2305843009213693952 2)", "-4611686018427387904" },
    { "(floor 7 2)", "3 1" },
    { "(floor -7 2)", "-4 1" },
    { "(truncate -7 2)", "-3 -1" },
    { "(mod -7 2)", "1" },
    { "(rem -7 2)", "-1" },
    { "(< 1 2 3)", "T" },
    { "(< 1 3 2)", "NIL" },
    { "(= 2 2 2)", "T" },
    { "(/= 1 2 1)", "NIL" },
    { "(>= 3 3 2)", "T" },
    { "(ash 1 10)", "1024" },
    { "(ash -1024 -3)", "-128" },
    { "(ash 1 62)", "4611686018427387904" },
    { "(list (logand 12 10) (logior 12 10) (logxor 12 10) (lognot 0))", "(8 14 6 -1)" },
    /* integers that no fixnum holds, where the evaluator itself has to tell them apart: a tag of a TAGBODY is
       found by EQL, and so is one of two that are written the same. With them, the functions that are written
       in C, each once: the table of the compiler has the rest, and costs the boot that collects at every safe
       point nothing */
    { "(let ((way nil) (big 18446744073709551616)) (tagbody (go 18446744073709551616) 18446744073709551615 (setq"
      " way 'wrong) 18446744073709551616 (setq way (list way 'right))) (list way (eql big 18446744073709551616)"
      " (eql big 18446744073709551617) (= big 1.8446744073709552d19) (+ big -18446744073709551616) (-"
      " 4611686018427387904 1) (* big big) (multiple-value-list (truncate -340282366920938463463374607431768211457"
      " big)) (multiple-value-list (floor -18446744073709551617 4294967296)) (ash big -60) (logand -1 big) (lognot"
      " big) (integer-length (- big)) (< -4611686018427387905 4611686018427387903 big) (integerp big) (max 1.5"
      " big)))",
      "((NIL RIGHT) T NIL T 0 4611686018427387903 340282366920938463463374607431768211456 (-18446744073709551616"
      " -1) (-4294967297 4294967295) 16 18446744073709551616 -18446744073709551617 64 T T 18446744073709551616)" },
    { "(+ 1 \"2\")", "error: + wants a number, and \"2\" is not one" },
    /* floats: what SBCL answers, to the digit. The sums are done in integers (float.c), so both processors and
       the computer that builds the kernel come to the same bits */
    { "(list 0.1 -0.0 1.0e-45 3.4028235e38 0.1d0 5.0d-324 1.7976931348623157d308)",
      "(0.1 -0.0 1.0e-45 3.4028235e38 0.1d0 5.0d-324 1.7976931348623157d308)" },
    { "(list (+ 0.1 0.2) (+ 0.1d0 0.2d0) (- 1.5 0.25) (* 1.1 1.1) (/ 1.0 3) (/ 1 3.0d0) (/ 2.0))",
      "(0.3 0.30000000000000004d0 1.25 1.21 0.33333334 0.3333333333333333d0 0.5)" },
    /* sums whose last bit hangs on a bit far down: one that is lost where two numbers are lined up, the carry
       and the lower half of a product, what is left of a division */
    { "(list (+ 1.0d0 1.1102230246251568d-16) (+ 1.0d0 1.1102230246251565d-16)"
      " (* 0.0885566059920931d0 5.842492945260572d-9) (* 413823124.4414314d0 5536222.850812717d0)"
      " (/ 3612.4009219348427d0 0.5204399959274242d0))",
      "(1.0000000000000002d0 1.0d0 5.173913457650241d-10 2.2910170377273675d15 6941.051706638234d0)" },
    /* an integer that meets a float is made a float of its kind, and a single float that meets a double one a
       double one */
    { "(list (+ 1 1.5) (+ 1.5 1.5d0) (* 2 0.5d0) (+ 0.1 0.1d0) (+ 16777217 0.0) (- 5 0.5 0.25d0) (1+ 0.5) (1- 0.5d0))",
      "(2.5 3.0d0 1.0d0 0.20000000149011612d0 1.6777216e7 4.25d0 1.5 -0.5d0)" },
    /* the two zeroes */
    { "(list (- 0.0) (- 0.0 0.0) (+ -0.0 0) (+ -0.0) (* -1 0.0) (abs -0.0) (abs -1.5d0) (abs -5))",
      "(-0.0 0.0 0.0 -0.0 -0.0 0.0 1.5d0 5)" },
    /* a comparison is of the numbers themselves: no integer is rounded for it */
    { "(list (= 0.0 -0.0) (= 1 1.0 1.0d0) (= 16777217 1.6777216e7) (< 16777216 1.6777217e7)"
      " (< 9007199254740993 9007199254740992.0d0) (> 0.1 0.1d0) (/= 1 2.0 1.0) (< 1 1.5 2 2.5d0) (max 1 2.0) (min 1.0 1)"
      " (< -1.5 -0.5) (> -0.5d0 -1.5) (< 1e30 5) (< 1.0e-30 1) (= 0.0 0) (> -0.0 -1))",
      "(T T NIL NIL NIL T NIL T 2.0 1.0 T T NIL T T T)" },
    /* two double floats of the same bits are EQL, and no two floats of different kinds are */
    { "(list (eql 1.5 1.5) (eq 1.5 1.5) (eql 1.5d0 1.5d0) (eql 0.0 -0.0) (eql 1.0 1.0d0) (eql 1 1.0)"
      " (equal '(1.5d0) (list 1.5d0)) (equal 1.0 1) (member 1.5d0 '(1 1.5d0)) (case 1.5d0 (1.5 'single) (1.5d0 'double)))",
      "(T T T NIL NIL NIL T NIL (1.5d0) DOUBLE)" },
    /* the quotient is what the division of the two floats gives, rounded, without what follows its point, and
       what is left over is two rounded steps more: a third of 0.3 is 3 and nothing */
    { "(list (multiple-value-list (floor 2.5)) (multiple-value-list (floor -5.5 2)) (multiple-value-list (truncate -2.5))"
      " (multiple-value-list (floor 0.3 0.1)) (multiple-value-list (floor 1.0d0 0.1)) (multiple-value-list (floor -0.0))"
      " (mod -1 3.0) (rem -5.5 2) (mod 7.378698e19 9))",
      "((2 0.5) (-3 0.5) (-2 -0.5) (3 0.0) (9 0.09999998658895493d0) (0 -0.0) 2.0 -1.5 0.0)" },
    { "(list (float 1) (float 1 1d0) (float 1.5d0) (float 1.5d0 1.0) (float 0.1 1d0) (float 16777217)"
      " (float 4611686018427387903) (floatp 1.0) (floatp 1.5d0) (floatp 1) (numberp 1.5d0) (integerp 1.0) (zerop -0.0)"
      " (minusp -1.0e-45) (plusp 0.5d0))",
      "(1.0 1.0d0 1.5d0 1.5 0.10000000149011612d0 1.6777216e7 4.611686e18 T T NIL T NIL T T T)" },
    /* a result too small for its kind is the nearest float all the same, and one too large is an error */
    { "(list (* 1e-30 1e-30) (* 1e-30 1e-10) (/ 1e-30 1e30) (/ 5.0d-324 2) (/ 0.0 5) (* 3.4028235e38 1.0000001d0))",
      "(0.0 1.0e-40 0.0 0.0d0 0.0 3.402823806667635d38)" },
    { "(list (handler-case (/ 1 0.0) (division-by-zero () 'zero))"
      " (handler-case (* 1e38 10) (floating-point-overflow () 'over))"
      " (handler-case (/ 0 0.0) (division-by-zero () 'zero) (floating-point-invalid-operation () 'invalid))"
      " (handler-case (* 1d308 10) (arithmetic-error () 'arithmetic)))",
      "(ZERO OVER INVALID ARITHMETIC)" },
    { "(/ 1.5 0)", "error: division by zero" },
    { "(/ 0.0 0.0)", "error: zero divided by zero is no number" },
    { "(* 1e30 1e30)", "error: the result is too large for a float of its kind" },
    { "(float 1d300 1.0)", "error: the result is too large for a float of its kind" },
    /* a root and a power that are too large, of an integer: SBCL answers these with an infinity on a processor
       that does not stop for a float that is too large, so they are asked here and not in tools/language.txt */
    { "(list (handler-case (sqrt (expt 10 100)) (floating-point-overflow () 'over))"
      " (handler-case (expt 2.0 (expt 2 70)) (floating-point-overflow () 'over)))",
      "(OVER OVER)" },
    { "(floor 5e18)", "4999999990253223936 0.0" },
    { "(+ 1.5 'a)", "error: + wants a number, and A is not one" },
    { "(float 1 2)", "error: FLOAT wants a float, and 2 is not one" },
    { "(evenp 2.0)", "error: LOGAND wants an integer, and 2.0 is not one" },
    /* the functions whose answer is no fraction (float.c): SBCL's answers, by SBCL's steps. An integer is made a
       double float for the root and the logarithm and a single one for the others, and a single float's answer
       is the double float's, rounded once more */
    { "(list (sqrt 16) (sqrt 2) (sqrt 2.0d0) (sqrt 0) (sqrt -0.0) (sqrt 444316858745846871) (sqrt 1.0e-45) (isqrt 17)"
      " (isqrt 16) (isqrt 4611686018427387903))",
      "(4.0 1.4142135 1.4142135623730951d0 0.0 -0.0 6.6657094e8 3.743392e-23 4 4 2147483647)" },
    { "(list (exp 1) (exp 1.0d0) (exp 0) (exp -1.5) (exp 88.7) (exp -104) (exp -745.0d0) (exp 1.0d-10) (exp 16))",
      "(2.7182817 2.718281828459045d0 1.0 0.22313017 3.3259769e38 0.0 5.0d-324 1.0000000001d0 8886111.0)" },
    { "(list (log 8 2) (log 2) (log 2.0d0) (log 1) (log 100 10) (log 8 2.0d0) (log 3 3.0) (log 0.5 2) (log 2.0 10.0)"
      " (log 2 0) (log 1.0000000001d0) (log 5.0d-324))",
      "(3.0 0.6931472 0.6931471805599453d0 0.0 2.0 3.0d0 1.0 -1.0 0.30102998 0.0 1.000000082690371d-10"
      " -744.4400719213812d0)" },
    { "(list (expt 2.0 3) (expt 2 0.5) (expt 2.0d0 0.5) (expt 2.0 0) (expt 0 0.0d0) (expt -2.0 3) (expt -2.0 2) (expt 2 -1.0)"
      " (expt 0.0 2) (expt 1.1 100) (expt 10.0 38) (expt 2.0d0 -1074) (expt 2 10))",
      "(8.0 1.4142135 1.4142135623730951d0 1.0 1.0d0 -8.0 4.0 0.5 0.0 13780.643 1.0e38 5.0d-324 1024)" },
    /* a float of any size has its whole turns taken off: 2 / pi to 1,408 bits */
    { "(list (sin 0) (cos 0) (tan 0) (sin 1) (cos 1) (tan 1) (sin -1) (tan -1.0) (sin 1.0d0) (cos pi) (sin pi) (sin 16777217)"
      " (sin 16777216.0) (sin 1d22) (cos 1.7976931348623157d308) (tan 1.5707963267948966d0) (sin -0.0))",
      "(0.0 1.0 0.0 0.84147096 0.5403023 1.5574077 -0.84147096 -1.5574077 0.8414709848078965d0 -1.0d0 1.2246467991473532d-16 -0.77956367"
      " -0.77956367 -0.8522008497671888d0 -0.9999876894265599d0 1.633123935319537d16 -0.0)" },
    /* the nearest double float, where a C library may give the one beside it: 3 to the power 34 and 7 to the
       power 19 lie halfway between two, and the even one is taken, the lower and the upper; the sine of 4 is 0.44
       of a last place from this one; and e to this power lies next to halfway for 58 bits after the float's own */
    { "(list (expt 3.0d0 34) (expt 7.0d0 19) (sin 4.0d0) (exp 7.541752774995959d-10) pi (float pi 1.0))",
      "(1.6677181699666568d16 1.1398895185373144d16 -0.7568024953079282d0 1.0000000007541754d0 3.141592653589793d0"
      " 3.1415927)" },
    { "(list (handler-case (log 0) (division-by-zero () 'zero)) (handler-case (exp 89) (floating-point-overflow () 'over))"
      " (handler-case (expt 0 -1.5) (division-by-zero () 'zero))"
      " (handler-case (log 1 1) (floating-point-invalid-operation () 'invalid))"
      " (handler-case (isqrt -1) (type-error () 'type)))",
      "(ZERO OVER ZERO INVALID TYPE)" },
    /* what leaves the real numbers is a complex number (Julio's issue #437) */
    { "(list (sqrt -1) (log 8 -2) (expt -8.0 0.5) (log -1) (expt -8 1/3))",
      "(#C(0.0 1.0) #C(0.13926098 -0.6311809) #C(1.7319121e-16 2.828427) #C(0.0 3.1415927) #C(1.0 1.7320508))" },
    /* The arc functions and the hyperbolic ones (Julio's issue #415): a rational gives a single float, a float
       one of its kind, and ATAN of two real numbers is the angle of the point (x, y), from minus pi to pi. A
       double float is the nearest one: SBCL's C library gives the float beside it for (acos 0.5d0), which is a
       third of pi, and for (asinh 1.0d300). */
    { "(list (asin 0) (asin 1) (asin 0.5) (asin -1.0d0) (asin 1/2) (acos 1) (acos 0) (acos -1) (acos 0.5d0) (atan 1)"
      " (atan -1.0d0) (atan 1/2) (atan 1 1) (atan 1 -1) (atan -0.0 -1) (atan 1 0) (atan 0 1.0d0) (atan -1 -1.0d0)"
      " (atan 0 0))",
      "(0.0 1.5707964 0.5235988 -1.5707963267948966d0 0.5235988 0.0 1.5707964 3.1415927 1.0471975511965979d0 0.7853982"
      " -0.7853981633974483d0 0.4636476 0.7853982 2.3561945 -3.1415927 1.5707964 0.0d0 -2.356194490192345d0 0.0)" },
    { "(list (sinh 0) (sinh 1) (sinh -1.0d0) (cosh 0) (cosh 1) (tanh 1) (tanh 100) (tanh -0.0) (asinh 1) (asinh -1.0d0)"
      " (acosh 1) (acosh 2) (atanh 0) (atanh 0.5) (atanh -0.5d0) (sinh 1.0d-10) (asinh 1.0d300) (acos 0.1d0)"
      " (atan 3.0d0) (tanh 0.3d0))",
      "(0.0 1.1752012 -1.1752011936438014d0 1.0 1.5430807 0.7615942 1.0 -0.0 0.8813736 -0.881373587019543d0 0.0"
      " 1.316958 0.0 0.54930615 -0.5493061443340549d0 1.0d-10 691.4686750787737d0 1.4706289056333368d0"
      " 1.2490457723982544d0 0.2913126124515909d0)" },
    /* what leaves the real numbers is a complex number, on the side of the cut that the Standard names */
    { "(list (asin 2) (asin 2.0) (asin -2.0d0) (acos -2) (acos 1.5) (acosh 0.5) (acosh -2) (acosh 0) (atanh 2.0)"
      " (atanh -2) (atanh 3/2))",
      "(#C(1.5707964 -1.3169578) #C(1.5707964 -1.3169578) #C(-1.5707963267948966d0 1.3169578969248166d0)"
      " #C(3.1415927 -1.3169578) #C(0.0 0.9624237) #C(0.0 1.0471976) #C(1.3169578 3.1415927) #C(0.0 1.5707964)"
      " #C(0.54930615 1.5707964) #C(-0.54930615 1.5707964) #C(0.804719 1.5707964))" },
    /* a complex number, in SBCL's steps; SIN, COS and TAN take one as well (Julio's issue #525) */
    { "(list (sin #C(1 2)) (cos #C(1 2)) (tan #C(1 2)) (tan #C(0 1)) (sin #C(1.0d0 -2.0d0)) (asin #C(1 2))"
      " (acos #C(1 2)) (atan #C(1 2)) (sinh #C(1 2)) (cosh #C(1 2)) (tanh #C(1 2)) (asinh #C(1 2)) (acosh #C(1 2))"
      " (atanh #C(1 2)))",
      "(#C(3.1657784 1.9596009) #C(2.032723 -3.0518978) #C(0.033812825 1.0147936) #C(0.0 0.7615942)"
      " #C(3.165778513216168d0 -1.959601041421606d0) #C(0.4270786 1.5285709) #C(1.1437178 -1.5285709)"
      " #C(1.3389726 0.4023595) #C(-0.48905626 1.4031193) #C(-0.64214814 1.0686073) #C(1.1667362 -0.2434582)"
      " #C(1.4693518 1.0634401) #C(1.5285709 1.1437178) #C(0.1732868 1.1780972))" },
    /* on a cut the sign of a zero says which side; far out and next to 1 the steps keep inside the floats */
    { "(list (atanh #C(2.0 -0.0)) (atanh #C(2.0 0.0)) (atan #C(-0.0 2.0)) (atan #C(0.0 2.0)) (asin #C(2.0 -0.0))"
      " (acos #C(-2.0 0.0)) (acosh #C(-2.0 -0.0)) (asinh #C(0.0 2.0)) (tanh #C(30 2)) (acos #C(1.0d0 2.0d0))"
      " (atanh #C(1 1.0d-200)) (atanh #C(1.0d200 1.0d200)) (acos #C(1/2 1/3)))",
      "(#C(0.54930615 -1.5707964) #C(0.54930615 1.5707964) #C(-1.5707964 0.54930615) #C(1.5707964 0.54930615)"
      " #C(1.5707964 -1.3169578) #C(3.1415927 -1.3169578) #C(-1.3169578 -3.1415927) #C(1.3169578 1.5707964)"
      " #C(1.0 -1.3253899e-26) #C(1.1437177404024204d0 -1.5285709194809982d0)"
      " #C(177.09910463306602d0 0.7853981633974483d0) #C(5.0d-201 1.5707963267948966d0) #C(1.0839592 -0.36873883))" },
    /* Far out: TANH is 1 to the last bit where SINH and COSH are too large, and the imaginary part of the TANH
       of a complex number goes under; ATANH divides the smaller part by the larger, so that no square leaves
       the floats. The last two answers lie 0.000009 and 0.000013 of a last place from halfway between two
       floats: the root of a number in the making has to have more than its first 64 bits for them. */
    { "(list (tanh 1.0d300) (tanh -1.0d300) (tanh -1.0e30) (handler-case (sinh 1.0d300) (floating-point-overflow ()"
      " 'over)) (handler-case (cosh -1.0d300) (floating-point-overflow () 'over)) (tanh #C(400.0d0 -1.0d0))"
      " (tanh #C(-400.0d0 1.0d0)) (tan #C(1.0d0 -400.0d0)) (atanh #C(0.25d0 3.4d153)) (atanh #C(-0.25d0 4.0d153))"
      " (asin (scale-float 4616443903289879.0d0 -57)) (asinh (scale-float 4603217000325846.0d0 -53)))",
      "(1.0d0 -1.0d0 -1.0 OVER OVER #C(1.0d0 -0.0d0) #C(-1.0d0 0.0d0) #C(0.0d0 -1.0d0)"
      " #C(2.1626297577854675d-308 1.5707963267948966d0) #C(-1.5625000000000003d-308 1.5707963267948966d0)"
      " 0.0320384952435862d0 0.4910820218964185d0)" },
    { "(list (handler-case (atanh 1) (division-by-zero () 'zero)) (handler-case (atanh -1.0d0) (division-by-zero ()"
      " 'zero)) (handler-case (sinh 100.0) (floating-point-overflow () 'over)) (handler-case (cosh 1000.0d0)"
      " (floating-point-overflow () 'over)) (handler-case (atan #C(1 2) 1) (type-error () 'type))"
      " (handler-case (asin 'a) (type-error () 'type)) (handler-case (atan 1 'a) (type-error () 'type))"
      " (handler-case (sin #C(1 1000)) (floating-point-overflow () 'over)))",
      "(ZERO ZERO OVER OVER TYPE TYPE TYPE OVER)" },
    { "(asin 'a)", "error: ASIN wants a number, and A is not one" },
    { "(atan 1 #C(1 2))", "error: ATAN wants a real number, and #C(1 2) is not one" },
    { "(atan 1 2 3)", "error: the number of arguments ATAN takes is 1 to 2, not 3" },
    { "(atanh 1)", "error: division by zero" },
    { "(sinh 100.0)", "error: the result is too large for a float of its kind" },
    /* A complex number is two real numbers of one kind (Julio's issue #437): two rationals, or two floats of the
       kind that the wider of the two is. One whose parts are rational and whose imaginary part is zero is the
       rational, and a real number has the parts of one. */
    { "(list (complex 1 2) (complex 1 0) (complex 1.5 0) (complex 1 2.5) (complex 1/2 2d0) (complex 3) (complex"
      " 2.5) (realpart #C(1 2)) (imagpart #C(1 2)) (realpart 5) (imagpart 5) (imagpart 1.5) (imagpart 1.5d0)"
      " (complexp #C(1 2)) (complexp 1) (realp #C(1 2)) (realp 1/2) (numberp #C(1 2)) (rationalp #C(1 2))"
      " (conjugate #C(1 2)) (conjugate #C(1.5 -2.5)) (conjugate 7))",
      "(#C(1 2) 1 #C(1.5 0.0) #C(1.0 2.5) #C(0.5d0 2.0d0) 3 #C(2.5 0.0) 1 2 5 0 0.0 0.0d0 T NIL NIL T T NIL"
      " #C(1 -2) #C(1.5 2.5) 7)" },
    /* The sums take one, and give a rational where the imaginary part comes to nothing. */
    { "(list (+ #C(1 2) #C(3 4)) (+ #C(1 2) #C(1 -2)) (- #C(1 2)) (- #C(1 2) 1) (- 1 #C(1 2)) (* #C(1 2) #C(3"
      " 4)) (* #C(0 1) #C(0 1)) (/ #C(1 2) #C(3 4)) (/ #C(1 2)) (/ 1 #C(0 1)) (/ #C(4 6) 2) (* 2 #C(1/2 1/3)) (+"
      " 1/2 #C(1/2 1)) (1+ #C(1 2)) (1- #C(1 2)) (* 0 #C(1.0 2.0)) (+ #C(1 2) 1.5) (* #C(1 2) 0.5d0) (/ #C(1.0"
      " 2.0) #C(3.0 4.0)) (/ 5.0 #C(3 4)) (/ #C(1 2) #C(4 3)) (- #C(1.5 2.5) #C(1.5 2.5)) (+ 1 2 #C(0 1) 3.5) (*"
      " #C(1 1) #C(1 -1) 2))",
      "(#C(4 6) 2 #C(-1 -2) #C(0 2) #C(0 -2) #C(-5 10) -1 #C(11/25 2/25) #C(1/5 -2/5) #C(0 -1) #C(2 3) #C(1"
      " 2/3) #C(1 1) #C(2 2) #C(0 2) #C(0.0 0.0) #C(2.5 2.0) #C(0.5d0 1.0d0) #C(0.44 0.08) #C(0.6 -0.8) #C(2/5"
      " 1/5) #C(0.0 0.0) #C(6.5 1.0) 4)" },
    /* = compares the numbers and EQL the parts as well, the tables go by those, and what puts numbers in an order
       refuses one. */
    { "(list (= #C(1 2) #C(1 2)) (= #C(1 2) #C(1.0 2.0)) (= #C(1.0 0.0) 1) (= 1 #C(1.0 0.0)) (/= #C(1 2) #C(1"
      " 3)) (= #C(1 2) 1) (eql #C(1 2) #C(1 2)) (eql #C(1 2) #C(1.0 2.0)) (eql #C(1.0 2.0) #C(1.0 2.0)) (equal"
      " #C(1 2) #C(1 2)) (equalp #C(1 2) #C(1.0 2.0)) (equalp #C(1.0 0.0) 1) (zerop #C(0.0 0.0)) (zerop #C(0 1))"
      " (let ((table (make-hash-table))) (setf (gethash #C(1 2) table) 'eql) (gethash (complex 1 2) table)) (let"
      " ((table (make-hash-table :test 'equalp))) (setf (gethash #C(1 2) table) 'equalp) (list (gethash #C(1.0"
      " 2.0) table) (gethash #C(1 2) table))) (= (sxhash #C(1 2)) (sxhash (complex 1 2))) (case #C(1 2) (#C(1 2)"
      " 'found) (t 'missed)) (handler-case (< #C(1 2) 3) (type-error (c) (list (type-error-datum c) (symbol-name"
      " (type-error-expected-type c))))) (handler-case (max 1 #C(1 2)) (type-error (c) (symbol-name"
      " (type-error-expected-type c)))) (handler-case (floor #C(1 2)) (type-error (c) (symbol-name"
      " (type-error-expected-type c)))) (handler-case (float #C(1 2)) (type-error (c) (symbol-name"
      " (type-error-expected-type c)))) (handler-case (complex 'a) (type-error (c) (symbol-name"
      " (type-error-expected-type c)))) (handler-case (+ 'a #C(1 2)) (type-error (c) (symbol-name"
      " (type-error-expected-type c)))) (handler-case (cis #C(1 2)) (type-error (c) (symbol-name"
      " (type-error-expected-type c)))) (handler-case (realpart 'a) (type-error (c) (symbol-name"
      " (type-error-expected-type c)))))",
      "(T T T T T NIL T NIL T T T T T NIL EQL (EQUALP EQUALP) T FOUND (#C(1 2) \"REAL\") \"REAL\" \"REAL\""
      " \"REAL\" \"REAL\" \"NUMBER\" \"REAL\" \"NUMBER\")" },
    /* How far from zero and in which direction: ABS, SIGNUM, PHASE and CIS. */
    { "(list (abs #C(3 4)) (abs #C(1/2 1/3)) (abs #C(3.0 4.0)) (abs #C(3d0 -4d0)) (abs #C(1e30 1e30)) (signum"
      " #C(3 4)) (signum #C(0.0 0.0)) (signum #C(-5 12)) (phase 1) (phase -1) (phase -0.0) (phase -2d0) (phase"
      " 0) (phase #C(0 1)) (phase #C(-2 1)) (phase #C(1.0 -1.0)) (phase #C(-1d0 -0d0)) (phase #C(3 4)) (cis 0)"
      " (cis 1) (cis 1.5d0) (cis 1/2))",
      "(5.0 0.6009252 5.0 5.0d0 1.4142135e30 #C(0.6 0.8) #C(0.0 0.0) #C(-0.3846154 0.9230769) 0.0 3.1415927"
      " 3.1415927 3.141592653589793d0 0.0 1.5707964 2.6779451 -0.7853982 -3.141592653589793d0 0.9272952 #C(1.0"
      " 0.0) #C(0.5403023 0.84147096) #C(0.0707372016677029d0 0.9974949866040544d0) #C(0.87758255 0.47942555))" },
    /* The square root of a number below zero, and of a complex number, and e to the power of one. */
    { "(list (sqrt -4) (sqrt -2.0) (sqrt -1/4) (sqrt -4d0) (sqrt #C(3 4)) (sqrt #C(-1.0 -0.0)) (sqrt #C(0 2))"
      " (sqrt #C(1e30 1e30)) (sqrt #C(-3d0 4d0)) (sqrt #C(1 1)) (sqrt #C(-1 0.0)) (sqrt #C(1/4 -1/3)) (exp #C(0"
      " 1)) (exp #C(0.0 3.1415927)) (exp #C(1d0 1d0)) (exp #C(1 1)))",
      "(#C(0.0 2.0) #C(0.0 1.4142135) #C(0.0 0.5) #C(0.0d0 2.0d0) #C(2.0 1.0) #C(0.0 -1.0) #C(1.0 1.0)"
      " #C(1.0986841e15 4.5508987e14) #C(1.0d0 2.0d0) #C(1.0986841 0.45508987) #C(0.0 1.0) #C(0.57735026"
      " -0.28867513) #C(0.5403023 0.84147096) #C(-1.0 -8.742278e-8) #C(1.4686939399158851d0"
      " 2.2873552871788423d0) #C(1.4686939 2.2873552))" },
    /* The logarithm of a number below zero, of a complex number, and to a base that is either. */
    { "(list (log -1) (log -2.5) (log -1d0) (log -1/2) (log #C(0 1)) (log #C(0.6 0.8)) (log #C(3d0 4d0)) (log"
      " #C(1 1)) (log #C(1e30 1e30)) (log #C(1e-30 1e-30)) (log -8 2) (log 8 -2) (log -1 0) (log #C(1 2) 2) (log"
      " 2 #C(1 2)) (log #C(1 1) 10d0) (log -8 2d0) (log -8.0 2) (log #C(1.0 2.0) #C(3.0 4.0)) (log -1/8 -2))",
      "(#C(0.0 3.1415927) #C(0.91629076 3.1415927) #C(0.0d0 3.141592653589793d0) #C(-0.6931472 3.1415927)"
      " #C(0.0 1.5707964) #C(2.3841858e-8 0.9272952) #C(1.6094379124341003d0 0.9272952180016122d0) #C(0.3465736"
      " 0.7853982) #C(69.424126 0.7853982) #C(-68.73098 0.7853982) #C(3.0 4.53236) #C(0.13926098 -0.6311809) 0.0"
      " #C(1.160964 1.597278) #C(0.29774916 -0.40964934) #C(0.15051499783199057d0 0.3410940884604603d0) #C(3.0d0"
      " 4.532360141827194d0) #C(3.0 4.53236) #C(0.67295265 0.30018118) #C(0.8143187 0.8415745))" },
    /* A power: exact where the base is rational and the power an integer, and by the distance and the direction or
       by the logarithm elsewhere, as SBCL has it. */
    { "(list (expt #C(0 1) 2) (expt #C(1 2) 0) (expt #C(1 2) 3) (expt #C(0 1) -3) (expt #C(1/2 1/3) 3) (expt"
      " #C(1.0 2.0) 0) (expt #C(1.0 1.0) 2) (expt -8 1/3) (expt -1 1/2) (expt -8.0 0.5) (expt -27 2/3) (expt -8"
      " 0.5d0) (expt -2 1.5) (expt -8.0 2.0))",
      "(-1 1 #C(-11 -2) #C(0 1) #C(-1/24 23/108) #C(1.0 0.0) #C(-8.742277e-8 1.9999999) #C(1.0 1.7320508)"
      " #C(6.123234e-17 1.0) #C(1.7319121e-16 2.828427) #C(-4.5 7.7942286) #C(1.7319121124709868d-16"
      " 2.8284271247461903d0) #C(-5.195736e-16 -2.828427) 64.0)" },
    { "(list (expt -8.0d0 1/3) (expt -8 -1/3) (expt #C(1 1) 1/2) (expt #C(1 1) 0.5) (expt #C(1 1) #C(1 1))"
      " (expt 2 #C(1 1)) (expt 2d0 #C(1 1)) (expt 0 #C(1 1)) (expt 0.0 #C(1 1)) (expt #C(1 2) #C(0.0 0.0)) (expt"
      " #C(1 1) 0.5d0) (expt #C(1.0 1.0) 1/2) (expt 2 #C(1.5d0 0.5d0)) (expt #C(0.0 0.0) 2.5))",
      "(#C(1.0000000000000002d0 1.7320508075688772d0) #C(0.25 -0.4330127) #C(1.0986841 0.45508987) #C(1.0986841"
      " 0.45508987) #C(0.2739572 0.5837008) #C(1.5384778 1.2779225) #C(1.5384778027279442d0"
      " 1.2779225526272695d0) 0 #C(0.0 0.0) #C(1.0 0.0) #C(1.0986841134678098d0 0.45508986056222733d0)"
      " #C(1.0986841 0.45508987) #C(2.6602548008519573d0 0.9607519942961925d0) #C(0.0 0.0))" },
    /* It is written as #C and its two parts, and read back. */
    { "(list (prin1-to-string #C(1 2)) (princ-to-string #C(1.5 -2.5)) (let ((*print-base* 16) (*print-radix*"
      " t)) (prin1-to-string #C(255 16))) (let ((*print-radix* t)) (prin1-to-string #C(1 2))) (let"
      " ((*print-base* 2)) (prin1-to-string #C(5 1/2))) (read-from-string \"#C(1 2)\") (read-from-string"
      " \"#c(1.5 2)\") (read-from-string \"#C(1 0)\") (read-from-string \"#C(1/2 0.5d0)\") (read-from-string"
      " \"#C (3 4)\") (handler-case (read-from-string \"#C(1)\") (error () 'refused)) (handler-case"
      " (read-from-string \"#C(a b)\") (error () 'refused)) (handler-case (read-from-string \"#C 5\") (error ()"
      " 'refused)) (handler-case (read-from-string \"#C(1 2 3)\") (error () 'refused)) (let ((*read-suppress*"
      " t)) (read-from-string \"#C(a b c)\")))",
      "(\"#C(1 2)\" \"#C(1.5 -2.5)\" \"#C(#xFF #x10)\" \"#C(1. 2.)\" \"#C(101 1/10)\" #C(1 2) #C(1.5 2.0) 1"
      " #C(0.5d0 0.5d0) #C(3 4) REFUSED REFUSED REFUSED REFUSED NIL)" },
    /* What is refused, in the words of the one that refuses. */
    { "(< #C(1 2) 3)",
      "error: < wants a real number, and #C(1 2) is not one" },
    { "(max #C(1 2))",
      "error: MAX takes real numbers, and #C(1 2) is not one" },
    { "(complex 1 'a)",
      "error: COMPLEX wants a real number, and A is not one" },
    { "(expt #C(0 1) (expt 2 70))",
      "error: EXPT does not raise the complex number #C(0 1) to a power as large as 1180591620717411303424" },
    { "(/ #C(1 2) 0)",
      "error: division by zero" },
    { "(read-from-string \"#C(1 2 3)\")",
      "error: #C wants a list of two real numbers after it, at line 1, column 1" },
    /* What the first planted mistakes passed: a float made a double one beside a double one, EQUALP and its
     * table, the sign of a zero, and numbers too large and too small for their squares. */
    { "(list (complex 1.5d0 2.5) (complex 2.5 1.5d0) (equalp #C(1 2) #C(1 3)) (equalp #C(1 2) #C(1.0"
      " 2.0)) (equalp #C(1.0 2.0) 1.0) (equalp #C(1.5 0.0) 1.5))",
      "(#C(1.5d0 2.5d0) #C(2.5d0 1.5d0) NIL T NIL T)" },
    { "(let ((h (make-hash-table :test 'equalp))) (setf (gethash #C(1.5 0.0) h) 'a) (setf (gethash #C(1"
      " 2) h) 'b) (list (gethash 1.5 h) (gethash #C(1.0 2.0) h) (gethash 1 h)))",
      "(A B NIL)" },
    { "(list (phase #C(16777217 1)) (phase #C(1.0 -0.0)) (imagpart (log #C(1.0 -0.0))) (phase #C(-1.0"
      " -0.0)))",
      "(5.9604645e-8 -0.0 -0.0 -3.1415927)" },
    { "(list (sqrt #C(1d300 1d10)) (sqrt #C(1d-200 1d-200)) (sqrt #C(1d-160 2d-160)) (abs #C(10d0"
      " 185d0)) (abs #C(15d0 113d0)))",
      "(#C(1.0d150 5.0d-141) #C(1.09868411346781d-100 4.550898605622273d-101) #C(1.2720196495140688d-80"
      " 7.861513777574234d-81) 185.27007313648906d0 113.99122773266372d0)" },
    { "(list (log #C(1d0 1d-9)) (log #C(1d200 1d200)) (log #C(1d-160 2d-160)) (log #C(1d-200 1d-200)))",
      "(#C(5.0d-19 1.0d-9) #C(460.8635921890891d0 0.7853981633974483d0) #C(-367.60889592283024d0"
      " 1.1071487177940904d0) #C(-460.17044500852916d0 0.7853981633974483d0))" },
    { "(sqrt 'a)", "error: SQRT wants a number, and A is not one" },
    /* numbers by chance: xoshiro256** from the state that SplitMix64 makes of 1, and a copy of a state draws
       the same numbers */
    { "(let ((a (cl::%begun-random-state 1 nil)) (b nil))"
      "  (setq b (make-random-state a))"
      "  (list (random 10 a) (random 1000000 a) (random 1.0 a) (random 1.0d0 a) (random 10 b) (random 4611686018427387903 b)"
      "        (random-state-p a) (random-state-p 5) a))",
      "(7 540522 0.5741057 0.39132860204190445d0 7 376989097743764716 T NIL #S(RANDOM-STATE :A 3119248245 :B 4174339047"
      " :C 2364172279 :D 3618433277 :E 2501521187 :F 686581768 :G 898421795 :H 1613300357))" },
    { "(let ((*random-state* (make-random-state t)) (again nil))"
      "  (setq again (make-random-state))"
      "  (list (= (random 1000000) (random 1000000 again)) (< -1 (random 10) 10) (< -1 (random 2.5) 2.5)"
      "        (floatp (random 0.5d0)) (random 1) (random-state-p (make-random-state again))))",
      "(T T T T 0 T)" },
    { "(random 0)", "error: RANDOM wants an integer or a float above zero, and 0 is not one" },
    { "(random 10 5)", "error: RANDOM wants a random state, and 5 is not one" },
    { "(make-random-state 5)", "error: 5 is not a random state, T or NIL, which is what a new random state is made of" },
    /* a double float is an object in the heap, and what it holds is no Lisp value: the collector passes it by */
    { "(let ((x (* 1.5d0 2)) (v (vector 0.25d0 (/ 1 3.0d0)))) (cl::%collect) (list x v (+ x (aref v 0))))",
      "(3.0d0 #(0.25d0 0.3333333333333333d0) 3.25d0)" },
    { "(list (read-from-string \"1.5e2\") (prin1-to-string 2.5d0) (princ-to-string 1.0e10)"
      " (format nil \"~A ~S\" 0.5 -1.5d-7))",
      "(150.0 \"2.5d0\" \"1.0e10\" \"0.5 -1.5d-7\")" },
    { "(read-from-string \"1e39\")",
      "error: a floating-point number too large for a float of its kind, at line 1, column 1" },
    { "(list (cl::%type-of 1.5) (cl::%type-of 1.5d0) (cl::%address 1.5) (integerp (cl::%address 1.5d0)))",
      "(SINGLE-FLOAT DOUBLE-FLOAT NIL T)" },
    /* special forms */
    { "(if nil 1 2)", "2" },
    { "(if 0 1 2)", "1" },
    { "(if nil 1)", "NIL" },
    { "(if)", "error: (IF) has the wrong number of parts for IF" },
    { "(progn 1 2 3)", "3" },
    { "(progn)", "NIL" },
    { "(let ((a 1) (b 2)) (+ a b))", "3" },
    { "(let ((a 1)) (let ((a 2) (b a)) (list a b)))", "(2 1)" },
    { "(let* ((a 1) (b (+ a 1))) (list a b))", "(1 2)" },
    { "(let (a (b)) (list a b))", "(NIL NIL)" },
    { "(let ((a 1)) (setq a 2 b a) (list a b))", "(2 2)" },
    { "(setq)", "NIL" },
    { "(setq t 1)", "error: T cannot be set: it is not a variable" },
    { "(let ((x 1)) (declare (ignorable x)) \"not documentation\")", "\"not documentation\"" },
    { "(let ((x 1)) (declare (special x)) (list x (symbol-value 'x)))", "(1 1)" },
    /* functions and closures */
    { "(defun add (a b) \"The sum.\" (+ a b))", "ADD" },
    { "(add 1 2)", "3" },
    { "(add 1)", "error: #<FUNCTION ADD> got too few arguments" },
    { "(add 1 2 3)", "error: #<FUNCTION ADD> got too many arguments" },
    { "((lambda (x) (* x x)) 7)", "49" },
    { "(lambda (x) x)", "#<FUNCTION (LAMBDA (X)) {...}>" },
    { "(funcall (lambda (&optional (a 1) (b (+ a 1) b-p)) (list a b b-p)))", "(1 2 NIL)" },
    { "(funcall (lambda (&optional (a 1) (b (+ a 1) b-p)) (list a b b-p)) 5 6)", "(5 6 T)" },
    { "(funcall (lambda (a &rest more) (list a more)) 1 2 3)", "(1 (2 3))" },
    { "(funcall (lambda (&key a (b 2) ((:see c) 3 c-p)) (list a b c c-p)) :b 5 :see 6)", "(NIL 5 6 T)" },
    { "(funcall (lambda (&key a) a) :b 1)",
      "error: #<FUNCTION (LAMBDA (&KEY A)) {...}> does not take the keyword argument :B" },
    { "(funcall (lambda (&key a) a) :b 1 :allow-other-keys t)", "NIL" },
    { "(funcall (lambda (&key a &allow-other-keys) a) :b 1 :a 2 :a 3)", "2" },
    { "(funcall (lambda (&key a) a) :a)",
      "error: #<FUNCTION (LAMBDA (&KEY A)) {...}> got an odd number of keyword arguments" },
    { "(funcall (lambda (&rest all &key a) (list a all)) :a 1)", "(1 (:A 1))" },
    { "(funcall (lambda (a &aux (b (* a 2))) (list a b)) 4)", "(4 8)" },
    { "(defun make-counter () (let ((n 0)) (lambda () (setq n (+ n 1)))))", "MAKE-COUNTER" },
    { "(let ((c (make-counter)) (d (make-counter))) (funcall c) (funcall c) (list (funcall c) (funcall d)))",
      "(3 1)" },
    { "(apply #'+ 1 2 '(3 4))", "10" },
    { "(funcall 'add 1 2)", "3" },
    { "(funcall 5)", "error: 5 is not a function" },
    { "(list #'car #'add)", "(#<FUNCTION CAR> #<FUNCTION ADD>)" },
    { "(function if)", "error: IF is a macro or a special operator, not a function" },
    { "(flet ((add (a b) (* a b))) (add 3 4))", "12" },
    { "(labels ((even (n) (if (= n 0) t (odd (- n 1)))) (odd (n) (if (= n 0) nil (even (- n 1))))) (even 10))",
      "T" },
    { "(defun fact (n) (if (< n 2) 1 (* n (fact (- n 1)))))", "FACT" },
    { "(fact 20)", "2432902008176640000" },
    { "(fact 21)", "51090942171709440000" },
    { "(fact 30)", "265252859812191058636308480000000" },
    { "(car 1)", "error: CAR wants a list, and 1 is not one" },
    { "(car)", "error: the number of arguments CAR takes is 1, not 0" },
    { "(cons 1)", "error: the number of arguments CONS takes is 2, not 1" },
    /* special variables */
    { "(defvar *level* 1)", "*LEVEL*" },
    { "(defun level () *level*)", "LEVEL" },
    { "(list (let ((*level* 2)) (level)) (level))", "(2 1)" },
    { "(list (let* ((*level* 3) (deeper (level))) deeper) (level))", "(3 1)" },
    { "(defvar *level* 5) *level*", "1" },
    { "(defparameter *level* 6) *level*", "6" },
    { "(list (funcall (lambda (*level*) (level)) 7) (level))", "(7 6)" },
    { "(list (catch 'out (let ((*level* 8)) (throw 'out (level)))) (level))", "(8 6)" },
    { "(defconstant +two+ 2)", "+TWO+" },
    { "(setq +two+ 3)", "error: +TWO+ cannot be set: it is not a variable" },
    { "(let ((+two+ 3)) +two+)", "error: +TWO+ cannot be the name of a variable" },
    { "(list (defconstant +two+ 2) +two+)", "(+TWO+ 2)" },
    { "(defconstant +two+ 3)", "error: +TWO+ is a constant already, and its value is 2" },
    /* a constant is compared with EQL: a double float that is read again is another object of the same bits */
    { "(list (defconstant +half+ 0.5d0) (defconstant +half+ 0.5d0) +half+)", "(+HALF+ +HALF+ 0.5d0)" },
    { "(defun if (x) x)", "error: IF is a special operator, and stays one" },
    { "(defmacro if (x) x)", "error: IF is a special operator, and stays one" },
    /* a package that is deleted is found no more, and is a package still; the ones that are needed stay */
    { "(let ((p (make-package \"CLARA.GONE\")))"
      "  (list (delete-package p) (find-package \"CLARA.GONE\") (delete-package p) (packagep p)"
      "        (if (member p (list-all-packages)) 'listed) (if (member (find-package \"CLARA\") (list-all-packages)) 'listed)))",
      "(T NIL NIL T NIL LISTED)" },
    /* a symbol of a deleted package has no home, and the package gives no name any more (issue #622) */
    { "(let* ((p (make-package \"CLARA.GONE\")) (kept (intern \"KEPT\" p))) (delete-package \"CLARA.GONE\")"
      "  (cl::%collect)"
      "  (list kept (handler-case (find-symbol \"KEPT\" p) (error () :refused))"
      "        (symbol-name (intern \"KEPT\" (make-package \"CLARA.GONE\"))) (delete-package \"CLARA.GONE\")))",
      "(#:KEPT :REFUSED \"KEPT\" T)" },
    { "(progn (make-package \"CLARA.LEANS\" :use (list (make-package \"CLARA.GONE\")))"
      "  (list (handler-case (delete-package \"CLARA.GONE\") (error (c) (princ-to-string c)))"
      "        (delete-package \"CLARA.LEANS\") (delete-package \"CLARA.GONE\")))",
      "(\"the package CLARA.GONE is used by the package CLARA.LEANS, and is not deleted before that one\" T T)" },
    { "(delete-package \"COMMON-LISP\")",
      "error: the package COMMON-LISP is one that the system cannot do without, and is not deleted" },
    { "(delete-package \"CLARA.NEVER\")", "error: there is no package named CLARA.NEVER" },
    /* every symbol that a package has by name, its own and the ones it has of the packages it uses */
    { "(let* ((lent (make-package \"CLARA.LENT\")) (p (make-package \"CLARA.WALKED\" :use (list lent))) (names nil) (n 0))"
      "  (export (intern \"OFFERED\" lent) lent) (intern \"HIDDEN\" lent) (intern \"OWN\" p) (export (intern \"SHOWN\" p) p)"
      "  (do-symbols (s p) (push (symbol-name s) names))"
      "  (do-symbols (s \"CLARA.WALKED\") (setq n (+ n 1)))"
      "  (list (sort names #'string-lessp) n (do-symbols (s lent 'done))"
      "        (let ((*package* lent) (m 0)) (do-symbols (s) (setq m (+ m 1))) m)"
      "        (do-symbols (s p) (when (eq (symbol-package s) lent) (return (symbol-name s))))"
      "        (delete-package p) (delete-package lent)))",
      "((\"OFFERED\" \"OWN\" \"SHOWN\") 3 DONE 2 \"OFFERED\" T T)" },
    { "(do-symbols (s \"CLARA.NEVER\"))", "error: there is no package named CLARA.NEVER" },
    { "(list char-code-limit (char-code (code-char (1- char-code-limit))))", "(1114112 1114111)" },
    { "(list (let ((*package* (find-package \"KEYWORD\"))) (package-name *package*)) (package-name *package*))",
      "(\"KEYWORD\" \"CLARA.SELF-TEST\")" },
    /* blocks, tags and catches */
    { "(block b 1 (return-from b 2) 3)", "2" },
    { "(block b (funcall (lambda () (return-from b 5))) 6)", "5" },
    { "(funcall (block b (lambda () (return-from b 1))))", "error: RETURN-FROM B, a block that has been left already" },
    { "(return-from nowhere 1)", "error: RETURN-FROM NOWHERE, and no block of that name is in sight" },
    { "(defun early (n) (if (< n 0) (return-from early 'negative)) n) (list (early 1) (early -1))",
      "(1 NEGATIVE)" },
    { "(let ((n 0) (sum 0)) (tagbody again (setq sum (+ sum n) n (+ n 1)) (if (< n 5) (go again))) sum)", "10" },
    { "(let ((x nil)) (tagbody (go b) a (setq x (cons 'a x)) (go c) b (setq x (cons 'b x)) (go a) c) x)",
      "(A B)" },
    { "(go nowhere)", "error: GO to NOWHERE, and no TAGBODY in sight has that tag" },
    { "(catch 'c 1 (throw 'c 2) 3)", "2" },
    { "(catch 'c (catch 'd (throw 'c 1)) 2)", "1" },
    { "(defun thrower () (throw 'out 9)) (catch 'out (thrower) 1)", "9" },
    { "(throw 'c 1)", "error: THROW to C, and no CATCH is waiting for it" },
    /* several values, and none */
    { "(values 1 2 3)", "1 2 3" },
    { "(values)", "" },
    { "(list (values 1 2) (values))", "(1 NIL)" },
    { "(multiple-value-bind (a b c) (values 1 2) (list a b c))", "(1 2 NIL)" },
    { "(multiple-value-call #'list (values 1 2) 3 (values) (values 4 5))", "(1 2 3 4 5)" },
    /* a list taken apart, as a macro's arguments are */
    { "(destructuring-bind (a (b &optional (c 5)) &rest d) '(1 (2) 3 4) (list a b c d))", "(1 2 5 (3 4))" },
    { "(destructuring-bind (first second . others) (list 1 2 3 4) (list first second others))", "(1 2 (3 4))" },
    { "(destructuring-bind (&whole all &key x (y (+ x 6))) '(:x 1) (values x y all))", "1 7 (:X 1)" },
    { "(let ((n 0)) (destructuring-bind (a b) (progn (cl::%collect) (list 1 (list 2))) (setq n (+ n a)) (cl::%collect) (list n b)))",
      "(1 (2))" },
    { "(progn (defvar *apart* 1) (list (destructuring-bind (*apart* &optional (b *apart*)) '(2) (list *apart* b)) *apart*))",
      "((2 2) 1)" },
    { "(destructuring-bind (a b) '(1) (list a b))", "error: DESTRUCTURING-BIND got too few arguments" },
    { "(destructuring-bind (a) '(1 2) a)", "error: DESTRUCTURING-BIND got too many arguments" },
    { "(destructuring-bind (a (b)) '(1 2) (list a b))", "error: DESTRUCTURING-BIND got too few arguments" },
    { "(multiple-value-prog1 (values 1 2) (values 3 4))", "1 2" },
    { "(block b (return-from b (values 1 2)))", "1 2" },
    { "(catch 'c (throw 'c (values 1 2)))", "1 2" },
    { "(if t (values 1 2))", "1 2" },
    { "(let () (values 1 2))", "1 2" },
    { "(progn (values 1 2) 3)", "3" },
    { "(values-list '(1 2))", "1 2" },
    { "(funcall (lambda () (floor 17 5)))", "3 2" },
    /* macros and backquote */
    { "(defmacro swap (a b) `(let ((old ,a)) (setq ,a ,b ,b old)))", "SWAP" },
    { "(let ((x 1) (y 2)) (swap x y) (list x y))", "(2 1)" },
    { "(macroexpand-1 '(swap p q))", "(LET ((OLD P)) (SETQ P Q Q OLD)) T" },
    { "(macroexpand-1 '(car x))", "(CAR X) NIL" },
    { "(swap 1)", "error: #<MACRO SWAP> got too few arguments" },
    { "`(1 ,(+ 1 1) ,@(list 3 4) . 5)", "(1 2 3 4 . 5)" },
    { "`(a . ,(+ 1 2))", "(A . 3)" },
    { "`#(1 ,(+ 1 1))", "#(1 2)" }, /* a vector inside a backquote (issue #587) */
    { "`(a #(b c) #(,@(list 1 2) 3))", "(A #(B C) #(1 2 3))" },
    { "(let ((x '(b c))) `(a ,@x d ,x ,@nil))", "(A B C D (B C))" },
    { "``(a ,,(+ 1 2))", "`(A ,3)" },
    { "(defmacro with-pair ((a b) pair &body body) `(let ((,a (car ,pair)) (,b (cdr ,pair))) ,@body))",
      "WITH-PAIR" },
    { "(with-pair (x y) '(1 . 2) (list y x))", "(2 1)" },
    { "(defmacro whole (&whole form a . more) (list 'quote (list form a more))) (whole 1 2)", "((WHOLE 1 2) 1 (2))" },
    { "(macrolet ((twice (x) `(* 2 ,x))) (twice 21))", "42" },
    { "(flet ((swap (a b) (list b a))) (swap 1 2))", "(2 1)" },
    { "(funcall (lambda (x) \"documentation\" (declare (ignorable x)) (+ x 1)) 2)", "3" },
    { "(defun swapped (a b) (swap a b) (list a b)) (list (swapped 1 2) (swapped 3 4))", "((2 1) (4 3))" },
    { "(defmacro show (form) `(list ',form ,form)) (defun shows () (show (when t 1))) (list (shows) (shows))",
      "(((WHEN T 1) 1) ((WHEN T 1) 1))" },
    { "(eval '(+ 1 2))", "3" },
    { "(let ((form (list 'progn (list 'when t 1)))) (list (eval form) form))", "(1 (PROGN (WHEN T 1)))" },
    /* the language in boot.lisp: control */
    { "(cond ((= 1 2) 'a) ((= 1 1) 'b) (t 'c))", "B" },
    { "(cond ((= 1 2) 'a) (7))", "7" },
    { "(list (and) (and 1 2 3) (and 1 nil 3) (or) (or nil 2 3) (or nil nil))", "(T 3 NIL NIL 2 NIL)" },
    { "(list (when (= 1 1) 1 2) (unless (= 1 1) 1))", "(2 NIL)" },
    { "(case 2 (1 'one) ((2 3) 'few) (t 'many))", "FEW" },
    { "(case 'x (y 1) (otherwise 2))", "2" },
    /* a variable that is read, set and read again within one form: each reading is of its own moment */
    { "(let ((x 1) (y 2)) (list x (setq x 5) x (+ x (setq x 7)) y (setq y (+ y x)) y))", "(1 5 5 12 2 9 9)" },
    /* how many values there are after a function that has an instruction of its own, wherever its value goes
     * next: FLOOR has left word of two each time */
    { "(let ((x nil) (v (vector 1 2))) (list (progn (floor 7 2) (multiple-value-list (setq x (car '(a b)))))"
      " (progn (floor 7 2) (multiple-value-list (car '(c)))) (progn (floor 7 2) (multiple-value-list (+ 1 2)))"
      " (progn (floor 7 2) (multiple-value-list (svref v 1))) (progn (floor 7 2) (multiple-value-list (if x (eq x 'a) 'none)))"
      " (progn (floor 7 2) (multiple-value-list (cons 1 2))) (progn (floor 7 2) (multiple-value-list (< 1 2)))))",
      "((A) (C) (3) (2) (T) ((1 . 2)) (T))" },
    /* numbers below zero that are written into a function, compared with */
    { "(let ((n -3)) (list (< n -2) (< n -4) (= n -3) (> n -3) (<= -3 n) (if (>= n -1) 'high 'low)"
      " (if (= n -3) 'same 'other) (+ n -1) (- n -1)))",
      "(T NIL T NIL T LOW SAME -4 -2)" },
    /* keys that EQ tells apart, a clause to themselves or several to a clause, and keys that only EQL does */
    { "(list (case 'c ((a b) 1) ((c d) 2) (t 3)) (case 'd ((a b) 1) ((c d) 2)) (case 'e ((a b) 1) ((c d) 2))"
      " (case nil ((nil) 'none) (t 'some)) (case nil (nil 'never) (t 'some)))",
      "(2 2 NIL NONE SOME)" },
    { "(list (case #\\b (#\\a 1) ((#\\b #\\c) 2)) (case 7 ((1 #\\a) 'mixed) (7 'seven)) (case \"a\" (\"a\" 'same) (t 'other))"
      " (case -3 ((1 2) 'plus) ((-3 -4) 'minus)))",
      "(2 SEVEN OTHER MINUS)" },
    { "(ecase 5 (1 'one))", "error: 5 fell through an ECASE form, whose keys are (1)" },
    { "(let ((sum 0)) (dolist (x '(1 2 3) sum) (setq sum (+ sum x))))", "6" },
    { "(dolist (x '(1 2 3)) (if (= x 2) (return x)))", "2" },
    { "(let ((l nil)) (dotimes (i 4 l) (push i l)))", "(3 2 1 0)" },
    { "(do ((i 0 (1+ i)) (l nil (cons i l))) ((= i 3) l))", "(2 1 0)" },
    { "(do* ((i 0 (1+ i)) (l (list i) (cons i l))) ((= i 2) l))", "(2 1 0)" },
    { "(let ((n 0)) (loop (if (> n 9) (return n)) (incf n 3)))", "12" },
    { "(let ((a 1) (b 2)) (psetq a b b a) (list a b))", "(2 1)" },
    { "(prog1 1 2 3)", "1" },
    { "(multiple-value-list (floor 17 5))", "(3 2)" },
    { "(nth-value 1 (floor 17 5))", "2" },
    { "(let (q r) (multiple-value-setq (q r) (floor 17 5)) (list q r))", "(3 2)" },
    /* lists */
    { "(mapcar #'1+ '(1 2 3))", "(2 3 4)" },
    { "(mapcar #'+ '(1 2 3) '(10 20))", "(11 22)" },
    { "(mapcan (lambda (x) (list x x)) '(1 2))", "(1 1 2 2)" },
    { "(reduce #'+ '(1 2 3 4))", "10" },
    { "(reduce #'list '(1 2) :initial-value 0)", "((0 1) 2)" },
    { "(remove-if #'evenp '(1 2 3 4))", "(1 3)" },
    { "(list (find 2 '(1 2 3)) (position 3 '(1 2 3)) (every #'oddp '(1 3)) (some #'evenp '(1 3)))",
      "(2 2 T NIL)" },
    /* FIND, FIND-IF, POSITION and POSITION-IF: a list, a string or a
     * vector, the part from :START up to :END, the last one first with
     * :FROM-END, and what :KEY makes of an element. The answers are SBCL's. */
    { "(list (find #\\b \"abc\") (find 3 (vector 1 2 3)) (find #\\. \"1.5+2\" :start 2) (find #\\. \"1.5+2\" :start 1)"
      " (find 2 '(1 2 3) :start 2) (find 2 '(1 2 3) :start 1 :end 2) (find #\\. \"1.5+2\" :start 1 :end 1)"
      " (find 2 '(1 2 3) :end 1) (find 4 '(1 2 3)) (find 1 nil))",
      "(#\\b 3 NIL #\\. NIL 2 NIL NIL NIL NIL)" },
    { "(list (find 5 '((1 . a) (5 . b) (5 . c)) :key #'car) (find 5 '((1 . a) (5 . b) (5 . c)) :key #'car :from-end t)"
      " (find 3 '(1 2 3 4 5) :test #'<) (find 3 '(1 2 3 4 5) :test #'< :from-end t) (find nil '(1 nil 2))"
      " (find \"b\" '(\"a\" \"b\") :test #'equal))",
      "((5 . B) (5 . C) 4 5 NIL \"b\")" },
    { "(list (find-if #'evenp '(1 2 3 4)) (find-if #'evenp '(1 2 3 4) :from-end t) (find-if #'evenp '(1 2 3 4) :start 2)"
      " (find-if #'evenp (vector 1 2 3 4) :end 1) (find-if #'evenp '((a . 1) (b . 2)) :key #'cdr)"
      " (find-if (lambda (c) (char= c #\\b)) \"abcabc\") (find-if #'evenp '(1 2 3 4) :key nil) (find-if #'evenp (vector)))",
      "(2 4 4 NIL (B . 2) #\\b 2 NIL)" },
    { "(list (position #\\b \"abcabc\") (position #\\b \"abcabc\" :from-end t) (position #\\b \"abcabc\" :start 2)"
      " (position #\\b \"abcabc\" :start 2 :end 4) (position #\\b \"abcabc\" :start 4 :from-end t)"
      " (position #\\b \"abcabc\" :start 5 :from-end t) (position #\\b \"abcabc\" :end 1) (position #\\a \"\"))",
      "(1 4 4 NIL 4 NIL NIL NIL)" },
    { "(list (position 2 (vector 1 2 3 2) :from-end t) (position 2 '(1 2 3 2) :from-end t)"
      " (position 2 '(1 2 3 2) :from-end t :end 3) (position 2 '(1 2 3 2) :start 2)"
      " (position \"b\" '(\"a\" \"b\") :test #'string=) (position 'b '((a . 1) (b . 2)) :key #'car)"
      " (position 3 '(1 2 3 4 5) :test #'<) (position nil '(1 nil 2)) (position 1 nil) (position 5 '(1 2 3)))",
      "(3 3 1 3 1 1 3 1 NIL NIL)" },
    { "(list (position-if #'evenp '(1 2 3 4)) (position-if #'evenp '(1 2 3 4) :from-end t)"
      " (position-if (lambda (c) (find c \"+-*/%\")) \"12+3*45\" :from-end t)"
      " (position-if (lambda (c) (find c \"+-*/%\")) \"12345\" :from-end t)"
      " (position-if #'evenp (vector 1 3 5)) (position-if #'evenp (vector 1 3 6) :key #'1+)"
      " (position-if #'plusp '(-1 0 1) :start 3) (position-if #'plusp '(-1 0 1) :start 1 :end 3)"
      " (position-if #'plusp (vector -1 0 1) :start 3 :end 3))",
      "(1 3 4 NIL NIL 0 NIL 2 NIL)" },
    /* A part that is not there is an error. A string and a vector say so
     * at once. A list is walked and never measured (issue #82): that it has
     * not got the part shows when the walk comes to its end before the
     * part's, and not at all when what is looked for came first, which is
     * SBCL's way too. */
    { "(find 1 '(1 2 3) :start 4)", "error: (1 2 3) has no part from 4 to 3" },
    { "(list (position 1 '(1 2 3) :end 4) (position 9 '(1 2) :end 2) (position 2 '(1 2) :start 2))", "(0 NIL NIL)" },
    { "(position 9 '(1 2 3) :end 4)", "error: (1 2 3) has no part from 0 to 4" },
    { "(list (handler-case (position 1 '(1 2) :end 3 :from-end t) (error (c) (princ-to-string c)))"
      " (handler-case (find 1 '(1 2) :start 2 :end 1) (error (c) (princ-to-string c)))"
      " (handler-case (find 1 '(1 2) :end 'a) (error (c) (princ-to-string c))))",
      "(\"(1 2) has no part from 0 to 3\" \"(1 2) has no part from 2 to 1\" \"(1 2) has no part from 0 to A\")" },
    { "(position #\\a \"abc\" :start 2 :end 1)", "error: \"abc\" has no part from 2 to 1" },
    { "(list (handler-case (find-if #'evenp \"abc\" :start 9) (error (c) (princ-to-string c)))"
      " (handler-case (position 1 (vector 1 2) :end 3) (error (c) (princ-to-string c)))"
      " (handler-case (find 1 '(1 2 3) :start -1) (error (c) (princ-to-string c)))"
      " (handler-case (find 1 '(1 2 3) :start 'a) (error (c) (princ-to-string c))))",
      "(\"\\\"abc\\\" has no part from 9 to 3\" \"#(1 2) has no part from 0 to 3\""
      " \"(1 2 3) has no part from -1 to 3\" \"(1 2 3) has no part from A to 3\")" },
    { "(position-if #'evenp 5)", "error: POSITION-IF takes a list, a string or a vector, and 5 is none" },
    /* Their kin (issue #84): FIND-IF-NOT and POSITION-IF-NOT, COUNT with
     * its -IF and its -IF-NOT, :TEST-NOT, and SEARCH; and then what took a
     * list alone and takes a string or a vector as well (issue #83), with
     * REDUCE of nothing, which calls its function (issue #294). The answers
     * are SBCL's. They are few and their sequences short: where every safe
     * point collects, the evaluator walks these functions, and every
     * element of a sequence is some seven collections. What says that they
     * answer as SBCL's do whatever they are given is the host tests, which
     * read them out of lisp/boot.lisp and try both with what chance picks. */
    { "(list (find-if-not #'evenp '(2 5)) (position-if-not #'evenp (vector 5 2) :from-end t) (count 1 '(1 2 1))"
      " (count #\\a \"aaa\" :start 1) (count-if #'evenp (vector 1 2 4) :key #'1+) (count-if-not #'evenp '(1 3 2))"
      " (find 2 '(3 2) :test-not #'<) (position (list 1) '((1))))",
      "(5 0 2 2 1 2 2 NIL)" },
    { "(find 1 '(1 2 3) :test #'= :test-not #'=)", "error: FIND takes :TEST or :TEST-NOT, and not both" },
    { "(count 1 '(1 2) :end 3)", "error: (1 2) has no part from 0 to 3" },
    { "(count-if #'evenp 'a)", "error: COUNT-IF takes a list, a string or a vector, and A is none" },
    { "(list (search \"a\" \"aba\") (search \"a\" \"aba\" :from-end t) (search \"ab\" \"abc\" :start2 1 :from-end t)"
      " (search \"xa\" \"ba\" :start1 1) (search \"a\" \"ba\" :end2 1) (search \"\" \"ab\" :from-end t)"
      " (search '(2 3) (vector 1 2 3)) (search '((1)) '((0) (1)) :key #'car :test-not #'/=))",
      "(0 2 NIL 1 NIL 2 1 1)" },
    { "(list (handler-case (search '(1) '(1 2) :end2 5) (error (c) (princ-to-string c)))"
      " (handler-case (search \"a\" 5) (type-error (c) (princ-to-string c))))",
      "(\"(1 2) has no part from 0 to 5\" \"SEARCH takes a list, a string or a vector, and 5 is none\")" },
    { "(list (remove #\\a \"aba\") (remove 2 (vector 1 2 3) :test #'<) (remove-if-not #'evenp '(1 2 3 4))"
      " (every #'evenp (vector 2 5)) (some (lambda (c) (if (eql c #\\b) 'found)) \"ab\") (reduce #'list (vector 1 2 3))"
      " (reduce #'list \"ab\" :initial-value 0) (reduce #'+ nil))",
      "(\"b\" #(1 2) (2 4) NIL FOUND ((1 2) 3) ((0 #\\a) #\\b) 0)" },
    { "(reduce #'max (vector))", "error: #<FUNCTION MAX> got too few arguments" },
    /* REVERSE and SUBSEQ make a new one; NREVERSE and SORT change a string
     * or a vector where it is, and SORT keeps the order of what its
     * predicate does not tell apart there as well, where SBCL's does not. */
    { "(list (reverse \"abc\") (let ((v (vector 1 2 3))) (list (eq v (nreverse v)) v (reverse v) v))"
      " (let ((v (vector '(2 . a) '(1 . b) '(2 . c)))) (list (eq v (sort v #'< :key #'car)) v))"
      " (subseq (vector 1 2 3) 1 2) (let ((v (vector 1))) (eq v (subseq v 0))))",
      "(\"cba\" (T #(3 2 1) #(1 2 3) #(3 2 1)) (T #((1 . B) (2 . A) (2 . C))) #(2) NIL)" },
    { "(subseq (vector 1 2) 1 5)", "error: #(1 2) has no part from 1 to 5" },
    { "(list (handler-case (remove 1 5) (error (c) (princ-to-string c)))"
      " (handler-case (every #'evenp 5) (error (c) (princ-to-string c)))"
      " (handler-case (reverse 'a) (error (c) (princ-to-string c)))"
      " (handler-case (sort 5 #'<) (error (c) (princ-to-string c)))"
      " (handler-case (subseq 5 0) (type-error (c) (princ-to-string c))))",
      "(\"REMOVE takes a list, a string or a vector, and 5 is none\" \"EVERY takes a list, a string or a vector, and 5"
      " is none\" \"REVERSE takes a list, a string or a vector, and A is none\" \"SORT takes a list, a string or a"
      " vector, and 5 is none\" \"SUBSEQ takes a list, a string or a vector, and 5 is none\")" },
    /* The rest of the sequence functions (issues #332 and #340): one call
     * of each kind, with SBCL's answer but for DELETE, which leaves its
     * argument as it was here, and what four of them say to what
     * they cannot take, the first with what its condition holds beside
     * the words (%TYPE-ERROR, lisp/boot.lisp). That they answer as SBCL's
     * do whatever they are given is the host tests' to say, here as above. */
    { "(list (mismatch \"abc\" \"abd\") (elt (vector 1 2) 1) (let ((l (list 1 2 3))) (setf (elt l 1) 'b) l)"
      " (fill (list 1 2 3) 0 :start 1) (replace (vector 1 2 3) '(a b) :start1 1) (copy-seq \"ab\")"
      " (substitute 'x 1 '(1 2 1) :count 1 :from-end t) (remove-duplicates \"abca\")"
      " (remove 1 '(1 2 1) :count 1) (merge 'list (list 1 3) (list 2) #'<) (stable-sort (vector 2 1) #'<)"
      " (make-sequence 'string 2 :initial-element #\\a) (make-sequence '(vector t 1) 1)"
      " (let ((l (list 1 2 3))) (list (delete 2 l) l)))",
      "(2 2 (1 B 3) (1 0 0) #(1 A B) \"ab\" (1 2 X) \"bca\" (2 1) (1 2 3) #(1 2) \"aa\" #(0) ((1 3) (1 2 3)))" },
    { "(list (handler-case (elt '(1 2) 2) (simple-type-error (c) (list (princ-to-string c) (type-error-datum c)"
      " (simple-condition-format-control c) (simple-condition-format-arguments c))))"
      " (handler-case (make-sequence 'function 2) (error (c) (princ-to-string c)))"
      " (handler-case (make-sequence '(vector t 3) 2) (error (c) (princ-to-string c)))"
      " (handler-case (make-list -1) (error (c) (princ-to-string c))))",
      "((\"(1 2) has no element 2\" 2 \"~S has no element ~S\" ((1 2) 2))"
      " \"MAKE-SEQUENCE makes a list, a vector or a string, and the type FUNCTION names none of them\""
      " \"MAKE-SEQUENCE cannot make a (VECTOR T 3) of 2 elements\""
      " \"MAKE-LIST takes a count, an integer that is not negative, and -1 is not one\")" },
    { "(member 2 '(1 2 3))", "(2 3)" },
    { "(member \"b\" '(\"a\" \"b\") :test #'equal)", "(\"b\")" },
    { "(assoc 'b '((a . 1) (b . 2)))", "(B . 2)" },
    { "(append '(1) '(2 3) nil '(4))", "(1 2 3 4)" },
    { "(let ((a (list 1 2)) (b (list 3)))"
      " (list (nconc a nil b) a b (nconc) (nconc nil) (nconc nil 5) (nconc (list 1) 2) (nconc (list 1) nil)))",
      "((1 2 3) (1 2 3) (3) NIL NIL 5 (1 . 2) (1))" },
    { "(nconc 5 (list 1))", "error: NCONC joins lists, and 5 is none" },
    /* the last list is not walked, so a list can be joined to itself, which leads it back to its start; and an
       empty list after one that ends in something else takes that end off */
    { "(let ((x (list 'a 'b 'c)) (y (list 1))) (nconc x x) (nconc y nil y)"
      " (list (eq (cdddr x) x) (eq (cdr y) y) (nconc (list* 1 2 3) nil) (nconc nil (list* 1 2 3))))",
      "(T T (1 2) (1 2 . 3))" },
    /* a count is an integer: DOTIMES counts up to one, below zero not at all, and NTH and NTHCDR go that many
       steps along a list, which a number below zero is not; a float is a number that < takes, and is refused.
       What NTH and NTHCDR say to one is in tools/language.txt and not here: a text that ends in an error is
       the dearest kind for the boot that collects at every safe point */
    { "(let ((n 0) (two 2)) (list (dotimes (i -3 n) (incf n)) (dotimes (i two n) (incf n)) (nth 2 '(a b c))"
      " (nthcdr 0 5) (nthcdr 4 '(a b)) (let ((l (list 1 2 3))) (setf (nth 2 l) 'c) l)))",
      "(0 2 C 5 NIL (1 2 C))" },
    { "(dotimes (i 2.5) i)", "error: DOTIMES counts up to an integer, and 2.5 is not one" },
    { "(list (reverse '(1 2 3)) (nth 1 '(a b c)) (last '(1 2 3)) (length '(1 2 3)) (third '(1 2 3)))",
      "((3 2 1) B (3) 3 3)" },
    /* every name of up to four As and Ds between a C and an R is there (issue #339), and is a place, as FOURTH
       is; and MAKE-LIST makes a list of so many (issue #447) */
    { "(let ((l (list 1 (list 2 3) 4 5 6)))"
      " (list (caadr l) (cddddr l) (setf (cddr l) (list 'c 'd) (caadr l) 'b (fourth l) 'e) l"
      " (make-list 2 :initial-element 'x) (make-list 0)))",
      "(2 (6) E (1 (B 3) C E) (X X) NIL)" },
    /* the list functions of issue #459. FIFTH to TENTH are places, LAST takes a count, and BUTLAST, NBUTLAST, LDIFF,
       TAILP, REVAPPEND and NRECONC work on the end of a list, which may be something other than NIL. The host tests
       hold all of them against SBCL's with calls that chance makes */
    { "(let ((l (list 1 2 3 4 5 6 7 8 9 10))) (list (fifth l) (tenth l) (setf (sixth l) 'f) (ninth l) (last l"
      " 2) (last l 0) (last '(1 2 . 3) 0) (butlast l 8) (butlast '(1 2 . 3)) (nbutlast l 7) l (ldiff l (cddr l))"
      " (tailp (cdr l) l) (tailp '(3) l) (revappend '(1 2) '(3)) (nreconc (list 1 2) 3)))",
      "(5 10 F 9 (9 10) NIL 3 (1 2) (1) (1 2 3) (1 2 3) (1 2) T NIL (2 1 3) (2 1 . 3))" },
    /* MAPLIST, MAPL and MAPCON hand their function the rest of a list. MEMBER, ADJOIN and ASSOC take :TEST-NOT, and
       each has an -IF and an -IF-NOT beside it, as RASSOC does, which looks at the other half of a pair */
    { "(list (maplist #'identity '(1 2)) (mapcon #'copy-list '(1 2)) (let ((n 0)) (mapl (lambda (r) (incf n"
      " (length r))) '(1 2 3)) n) (member-if #'evenp '(1 2 3)) (member-if-not #'evenp '(2 3) :key #'1+) (member"
      " 2 '(1 2 3) :test-not #'=) (adjoin 1 '(2) :test-not #'=) (assoc 1 '((1 . a) (2 . b)) :test-not #'=)"
      " (assoc-if #'evenp '((1 . a) nil (2 . b))) (assoc-if-not #'evenp '((2 . a) (3 . b))) (rassoc 2 '((a . 1)"
      " (b . 2))) (rassoc-if #'evenp '((a . 1) (b . 2))) (rassoc-if-not #'evenp '((a . 2) (b . 1))) (acons 'a 1"
      " nil) (pairlis '(a b) '(1 2) '((c . 3))) (copy-alist '((a . 1) nil)))",
      "(((1 2) (2)) (1 2 2) 6 (2 3) (2 3) (1 2 3) (2) (2 . B) (2 . B) (3 . B) (B . 2) (B . 2) (B . 1) ((A . 1))"
      " ((B . 2) (A . 1) (C . 3)) ((A . 1) NIL))" },
    /* trees: COPY-TREE, TREE-EQUAL, SUBST and SUBLIS with their relations. The ones that begin with N write into the
       tree they are given */
    { "(let ((tree '(a (b c) (a . b) b))) (list (copy-tree tree) (eq (cadr tree) (cadr (copy-tree tree)))"
      " (tree-equal tree (copy-tree tree)) (tree-equal '(1 2) '(1 3)) (tree-equal '(\"a\") '(\"a\") :test"
      " #'equal) (subst 'x 'b tree) (subst 'x '(b c) tree :test #'equal) (subst-if 'n #'null '(1 (2)))"
      " (subst-if-not 'x #'listp '(1 (2))) (let ((l (list 1 (list 2 1)))) (list (eq l (nsubst 'x 1 l)) l))"
      " (nsubst-if 'y #'numberp (list 1 'a)) (nsubst-if-not 'z #'listp (list 1)) (sublis '((a . 1) (b . 2))"
      " tree) (sublis '((2 . two)) '(1 2 3) :test (lambda (leaf key) (and (integerp leaf) (= leaf (1- key)))))"
      " (let ((l (list 'a (list 'b)))) (list (eq l (nsublis '((a . 1) (b . 2)) l)) l)) tree))",
      "((A (B C) (A . B) B) NIL T NIL T (A (X C) (A . X) X) (A X (A . B) B) (1 (2 . N) . N) (X (X)) (T (X (2"
      " X))) (Y A) (Z) (1 (2 C) (1 . 2) 2) (TWO 2 3) (T (1 (2))) (A (B C) (A . B) B))" },
    /* lists as sets. The order of an answer is not promised, so the text sorts it */
    { "(flet ((s (list) (sort list #'<))) (list (s (union '(1 2) '(2 3))) (s (intersection '(1 2 3) '(2 3 4)))"
      " (s (set-difference '(1 2 3) '(2))) (s (set-exclusive-or '(1 2 3) '(2 3 4))) (s (nunion (list 1 2) (list"
      " 3))) (nintersection (list 1 2) (list 2 3)) (nset-difference (list 1 2) (list 1)) (nset-exclusive-or"
      " (list 1 2) (list 2)) (subsetp '(1 2) '(2 1 3)) (subsetp '(1 4) '(1 2)) (length (union '((1 a)) '((1 b))"
      " :key #'car)) (intersection '(1 2) '(10 30) :test (lambda (a b) (= (* 10 a) b))) (set-difference '(1 2 3)"
      " '(2) :test-not #'/=) (subsetp '(1) '(2) :test-not #'=)))",
      "((1 2 3) (2 3) (1 3) (1 4) (1 2 3) (2) (2) (1) T NIL 1 (1) (3 1) T)" },
    /* property lists, and two functions that make a function */
    { "(let ((p (list 'a 1 'b 2 'c 3))) (list (multiple-value-list (get-properties p '(c b)))"
      " (multiple-value-list (get-properties p '(z))) (remf p 'b) p (remf p 'a) p (remf p 'z) (funcall"
      " (complement #'evenp) 3) (funcall (complement #'<) 1 2) (funcall (constantly 5) 1 2) (mapcar (constantly"
      " 0) '(a b))))",
      "((B 2 (B 2 C 3)) (NIL NIL NIL) T (A 1 C 3) T (C 3) NIL T NIL 5 (0 0))" },
    /* what is no list, and a count below zero, are TYPE-ERRORs that name what was given */
    { "(list (handler-case (butlast 'a) (type-error (c) (list (type-error-datum c) (type-error-expected-type"
      " c)))) (handler-case (last '(1) -1) (type-error (c) (type-error-datum c))) (handler-case (pairlis '(a)"
      " 'b) (type-error (c) (type-error-datum c))))",
      "((A LIST) -1 B)" },
    { "(handler-case (union '(1) '(1) :test #'eql :test-not #'eql) (error (c) (princ-to-string c)))",
      "\"UNION takes :TEST or :TEST-NOT, and not both\"" },
    /* the ten variables of a prompt (issue #326) are special variables. A REPL sets them, and here nothing does,
       so the text binds the four that are also functions and asks whether the other six are there */
    { "(let ((* 2) (+ 3) (- 4) (/ '(8 2))) (list (* * 3) (symbol-value '*) (+ + 1) (- -) (apply #'/ /) (boundp"
      " '***) (boundp '///) (boundp '+++)))",
      "(6 2 4 -4 4 T T T)" },
    /* APROPOS-LIST finds the symbols whose names contain a string, whatever the case of its letters, and APROPOS
       writes them in the order of their names (issue #432). A package of five symbols keeps the text short: every
       symbol looked at is a call */
    { "(let ((p (make-package \"APROPOS-TEXT\"))) (dolist (name '(\"BETA\" \"ALPHORN\" \"ALPHA\" \"ALPHANUMERIC\"))"
      " (intern name p)) (set (intern \"ALPHA\" p) 1) (setf (symbol-function (intern \"ALPHABET\" p)) #'car) (prog1"
      " (list (mapcar #'symbol-name (apropos-list \"alph\" p)) (apropos-list \"z\" p)"
      " (with-output-to-string (*standard-output*) (apropos 'alphab p)) (with-output-to-string"
      " (*standard-output*) (apropos \"lpha\" p))) (delete-package p)))",
      "((\"ALPHA\" \"ALPHABET\" \"ALPHANUMERIC\" \"ALPHORN\") NIL \"APROPOS-TEXT::ALPHABET (fbound)\n\""
      " \"APROPOS-TEXT::ALPHA (bound)\nAPROPOS-TEXT::ALPHABET (fbound)\nAPROPOS-TEXT::ALPHANUMERIC\n\")" },
    { "(list (equal '(1 \"a\" (b)) (list 1 \"a\" '(b))) (eq \"a\" \"a\") (eql 1 1))", "(T NIL T)" },
    { "(list (max 1 3 2) (min 1 3 2) (abs -5) (expt 2 10) (evenp 4))", "(3 1 5 1024 T)" },
    /* the time of day, taken apart: the second, the minute, the hour, the day, the month, the year, the day of the
     * week with 0 for a Monday, no daylight saving time, and the time zone, which is hours behind Greenwich. The
     * first second of 2026, there and in New York; the last second of a 29th of February; a March that follows one,
     * and a March that follows a 28th in a year that can be divided by 4; and the day before 1900 began */
    { "(multiple-value-list (decode-universal-time 3976214400 0))", "(0 0 0 1 1 2026 3 NIL 0)" },
    { "(multiple-value-list (decode-universal-time 3976214400 5))", "(0 0 19 31 12 2025 2 NIL 5)" },
    { "(multiple-value-list (decode-universal-time 4044430799 -11))", "(59 59 23 29 2 2028 1 NIL -11)" },
    { "(list (multiple-value-list (decode-universal-time 3160857599 -1))"
      " (multiple-value-list (decode-universal-time 6316531200 0)) (multiple-value-list (decode-universal-time 0 24)))",
      "((59 59 0 1 3 2000 2 NIL -1) (0 0 0 1 3 2100 0 NIL 0) (0 0 0 31 12 1899 6 NIL 24))" },
    /* told no time zone, it goes by the one that the machine is said to be in */
    { "(let ((clara:*time-zone* -1)) (multiple-value-list (decode-universal-time 3160857599)))",
      "(59 59 0 1 3 2000 2 NIL -1)" },
    { "(decode-universal-time -1)",
      "error: a time is a count of seconds since 1900 began, an integer that is not negative, and -1 is not one" },
    { "(decode-universal-time 0 25)",
      "error: a time zone is so many hours behind Greenwich, from -24 to 24, and 25 is not one" },
    /* a part of an hour is a ratio, so many seconds of it: India is five hours and a half ahead (issue #209) */
    { "(list (multiple-value-list (decode-universal-time 3976214400 -11/2)) (let ((clara:*time-zone* -11/2))"
      " (multiple-value-list (decode-universal-time (encode-universal-time 0 30 5 1 1 2026)))))",
      "((0 30 5 1 1 2026 3 NIL -11/2) (0 30 5 1 1 2026 3 NIL -11/2))" },
    { "(decode-universal-time 0 1/7)",
      "error: a time zone is so many hours behind Greenwich, from -24 to 24, and 1/7 is not one" },
    { "(getf '(a 1 b 2) 'b)", "2" },
    /* places */
    { "(let ((l (list 1 2 3))) (setf (car l) 'a (cadr l) 'b) (incf (nth 2 l) 10) l)", "(A B 13)" },
    { "(let ((v (vector 1 2 3))) (setf (aref v 1) 'x) (push 0 (aref v 0)) v)", "#((0 . 1) X 3)" },
    { "(let ((l '(1 2))) (list (pop l) l))", "(1 (2))" },
    { "(let ((i 0) (v (vector 0 0))) (incf (aref v (incf i))) (list i v))", "(1 #(0 1))" },
    { "(progn (setf (get 'thing 'colour) 'red) (get 'thing 'colour))", "RED" },
    /* a place that no function writes is a call of a function that is not defined, whether or not something
       asked for (SETF name) before (issue #276) */
    { "(progn (fboundp '(setf no-such-place)) (setf (no-such-place 1) 2))",
      "error: the function (SETF NO-SUCH-PLACE) is not defined" },
    { "(handler-case (setf (never-a-place (list 1)) 2) (undefined-function (c) (cell-error-name c)))",
      "(SETF NEVER-A-PLACE)" },
    /* a function (SETF name) for a place of the system's is refused by DEFUN and by FLET, in the evaluator and
       in the compiler (issue #277) */
    { "(defun (setf car) (value cell) (list value cell))",
      "error: (SETF CAR) cannot be defined: SETF writes the place (CAR ...) in a way of its own, and never calls"
      " such a function" },
    { "(flet (((setf cdr) (value cell) (list value cell))) (setf (cdr (list 1)) 2))",
      "error: (SETF CDR) cannot be defined: SETF writes the place (CDR ...) in a way of its own, and never calls"
      " such a function" },
    /* a place that a function (SETF name) writes, which is given the new value first: the one that is there
       when the SETF is expanded, or the one that is found when the form runs */
    { "(let ((c (list 1))) (cl::%set-symbol-function (cl::%setf-name 'first-of)"
      " (lambda (value list) (rplaca list (* 2 value)) value)) (list (setf (first-of c) 5) c))",
      "(5 (10))" },
    { "(let ((c (list 1 2)) (order nil)) (cl::%set-symbol-function (cl::%setf-name 'item-of)"
      " (lambda (value list n) (setf (nth n list) value)))"
      " (setf (item-of (progn (push 'list order) c) (progn (push 'n order) 1)) (progn (push 'value order) 'b))"
      " (list c (reverse order)))",
      "((1 B) (LIST N VALUE))" },
    /* such a function made by DEFUN, which has the name as it is written: SETF calls it, FUNCTION gives it and
       FBOUNDP knows of it, and its block has the name that the place is written with */
    { "(let ((l (list 1 2 3)))"
      " (list (defun (setf third-of) (value list) (setf (car (cddr list)) value)) (setf (third-of l) 30) l"
      " (funcall #'(setf third-of) 31 l) (apply (function (setf third-of)) (list 32 l))"
      " (prin1-to-string #'(setf third-of)) (fboundp '(setf third-of)) (fboundp '(setf nobody-wrote-this))"
      " (symbol-name (cl::%setf-name 'third-of)) (eq (cl::%setf-name 'third-of) (cl::%setf-name 'third-of))))",
      "((SETF THIRD-OF) 30 (1 2 32) 31 32 \"#<FUNCTION (SETF THIRD-OF)>\" T NIL \"(SETF THIRD-OF)\" T)" },
    { "(progn (defun (setf early) (value list) \"Sets the first.\" (declare (ignorable value))"
      " (when (null list) (return-from early 'none)) (setf (car list) value))"
      " (let ((l (list 1))) (list (setf (early nil) 5) (setf (early l) 6) l)))",
      "(NONE 6 (6))" },
    /* one of FLET is the one that a SETF inside the form calls and that FUNCTION gives there, before the one
       that everybody has, and a function that was made there goes on calling it */
    { "(let ((l (list 1 2)))"
      " (defun (setf top-of) (value list) (setf (car list) (list 'global value)))"
      " (list (flet (((setf top-of) (value list) (setf (car list) (list 'local value))))"
      " (list (setf (top-of l) 1) (funcall #'(setf top-of) 2 l)))"
      " (setf (top-of l) 3)"
      " (funcall (flet (((setf top-of) (value list) (list value list))) (lambda (x) (setf (top-of x) 'kept))) 'x)))",
      "(((LOCAL 1) (LOCAL 2)) (GLOBAL 3) (KEPT X))" },
    /* those of LABELS call themselves and one another */
    { "(let ((l (list (list (list 1)))))"
      " (labels (((setf deep) (value list)"
      " (if (consp (car list)) (setf (deep (car list)) value) (setf (car list) value)))"
      " ((setf twice) (value list) (list (setf (deep list) value) (setf (deep list) (* 2 value)))))"
      " (list (setf (twice l) 4) l)))",
      "((4 8) (((8))))" },
    /* outside the form there is no such function, and the place says so in the words of a call */
    { "(let ((l (list 1)))"
      " (list (flet (((setf only-here) (value list) (setf (car list) value))) (setf (only-here l) 2))"
      " (handler-case (setf (only-here l) 3) (undefined-function (c) (list (cell-error-name c) (princ-to-string c))))"
      " (fboundp '(setf only-here)) l))",
      "(2 ((SETF ONLY-HERE) \"the function (SETF ONLY-HERE) is not defined\") NIL (2))" },
    /* what is no name of a function, for the forms that take one, and a name that nothing has defined */
    { "(defun (setf) (value) value)", "error: (SETF) cannot be the name of a function" },
    { "(defun (setf a b) (value) value)", "error: (SETF A B) cannot be the name of a function" },
    { "(defun (setf 5) (value) value)", "error: (SETF 5) cannot be the name of a function" },
    { "(defun (setf nil) (value) value)", "error: (SETF NIL) cannot be the name of a function" },
    { "(defun (getf a) (value) value)", "error: (GETF A) cannot be the name of a function" },
    { "(defmacro (setf a) (value) value)", "error: (SETF A) cannot be the name of a function" },
    { "(flet (((setf 5) (value) value)) 1)", "error: (SETF 5) cannot be the name of a function" },
    { "(macrolet (((setf a) (value) value)) 1)", "error: (SETF A) cannot be the name of a function" },
    { "(function (setf 5))", "error: (SETF 5) is not the name of a function" },
    { "#'(setf never-written)", "error: the function (SETF NEVER-WRITTEN) is not defined" },
    { "(fboundp '(setf 5))", "error: FBOUNDP wants the name of a function, and (SETF 5) is not one" },
    { "(list (fboundp 'car) (fboundp 'no-such-function) (fboundp nil) (fboundp '(setf car)))", "(T NIL NIL NIL)" },
    /* a function that is taken away, a macro, and a function that SETF writes with: their names are in no
     * package, since a name of this text's own package is one of the system's */
    { "(let ((went (make-symbol \"WENT\")) (too (make-symbol \"WENT-TOO\")))"
      " (eval (list 'defun went () 1)) (eval (list 'defmacro too () 2)) (eval (list 'defun (list 'setf went) '(v) 'v))"
      " (list (eq (fmakunbound went) went) (eq (fmakunbound too) too) (fmakunbound (list 'setf went))"
      " (fmakunbound 'never-there) (fmakunbound nil) (fboundp went) (fboundp too) (fboundp (list 'setf went))"
      " (handler-case (funcall went) (undefined-function () 'gone))))",
      "(T T (SETF #:WENT) NEVER-THERE NIL NIL NIL NIL GONE)" },
    { "(fmakunbound 'car)", "error: CAR is a function of the system's, and cannot be taken away" },
    { "(fmakunbound '(setf 5))",
      "error: FMAKUNBOUND takes the name of a function, a symbol or (SETF symbol), and (SETF 5) is not one" },
    { "(cl::%fmakunbound 'if)", "error: IF cannot be without its function" },
    { "(handler-case (setf ((lambda (x) x) 1) 2) (error () 'no-place))", "NO-PLACE" },
    /* names that stand for forms */
    { "(let ((pair (cons 1 2))) (symbol-macrolet ((head (car pair)) (tail (cdr pair)))"
      " (setq head 10 tail 20) (list head tail pair)))",
      "(10 20 (10 . 20))" },
    { "(let ((x 1)) (symbol-macrolet ((x (car (list 5))))"
      " (list x (let ((x 7)) x) ((lambda (x) x) 9) (flet ((f (x) x)) (f 8)))))",
      "(5 7 9 8)" },
    { "(let ((cell (list 1 nil))) (symbol-macrolet ((n (car cell)) (items (cadr cell)))"
      " (incf n 4) (push 'a items) (push 'b items) (list n (pop items) cell)))",
      "(5 B (5 (A)))" },
    { "(funcall (symbol-macrolet ((x (car y))) (let ((y (list 3))) (lambda () x))))", "3" },
    { "(symbol-macrolet ((x 1)) (symbol-macrolet ((y (+ x 1))) (let ((x 10)) (list x y))))", "(10 11)" },
    { "(multiple-value-list (symbol-macrolet ((x 1)) (declare (ignorable x)) (values x 2)))", "(1 2)" },
    { "(symbol-macrolet ((nil 1)) 2)", "error: NIL cannot be the name of a symbol macro" },
    { "(symbol-macrolet (5) 2)", "error: NIL cannot be the name of a symbol macro" },
    { "(symbol-macrolet ((*package* 1)) 2)", "error: *PACKAGE* cannot be the name of a symbol macro" },
    /* structures */
    { "(defstruct point x (y 10))", "POINT" },
    { "(make-point :x 1)", "#S(POINT :X 1 :Y 10)" },
    { "(let ((p (make-point :x 1 :y 2))) (setf (point-x p) 5) (incf (point-y p))"
      " (list (point-x p) (point-y p) (point-p p) (point-p 5)))",
      "(5 3 T NIL)" },
    { "(point-x 5)", "error: 5 is not a structure of type POINT" },
    { "(let* ((p (make-point :x 1)) (q (copy-point p))) (setf (point-x q) 2) (list (point-x p) (point-x q)))",
      "(1 2)" },
    /* what an object is, as the name of a class (lisp/clos.lisp) */
    { "(mapcar #'cl::%type-of (list 1 #\\a nil 'a '(1) \"s\" (vector) #'car (find-package \"KEYWORD\")"
      " (clara:current-thread)))",
      "(INTEGER CHARACTER NULL SYMBOL CONS STRING VECTOR FUNCTION PACKAGE CLARA:THREAD)" },
    { "(mapcar #'cl::%type-of (list 1 (ash 1 62) (- (ash 1 62)) (- -1 (ash 1 62))))", "(INTEGER BIGNUM INTEGER BIGNUM)" },
    { "(progn (defstruct ty a) (list (cl::%type-of (make-ty)) (get 'ty 'cl::%structure)"
      " (cl::%type-of (make-condition 'simple-error :format-control \"x\"))))",
      "(TY (TY A) SIMPLE-ERROR)" },
    /* a structure that Lisp writes: the printer asks for its text, between its rounds, wherever it comes to
       one; where nobody can be asked, in what an error of the substrate's says, it is its type and its address.
       (What the text puts back when nothing was there to ask is NOT, which says NIL of a structure and
       is a function in C: a function of the text's own would hold a symbol of the text's package, and
       the package with all that the texts defined would stay in the heap for as long as it is there.) */
    { "(progn (defstruct marked a) (cl::%put 'marked 'cl::%printed t)"
      " (let ((old (if (fboundp 'cl::%object-text) (symbol-function 'cl::%object-text) #'not)))"
      " (unwind-protect (progn (cl::%set-symbol-function 'cl::%object-text"
      " (lambda (object) (format nil \"<~D>\" (marked-a object))))"
      " (list (prin1-to-string (list (make-marked :a 1) \"two\" (make-marked :a 3)))"
      " (format nil \"~A and ~S\" (make-marked :a 4) (list (make-marked :a 5)))))"
      " (cl::%set-symbol-function 'cl::%object-text old))))",
      "(\"(<1> \\\"two\\\" <3>)\" \"<4> and (<5>)\")" },
    { "(progn (defstruct marked a) (cl::%put 'marked 'cl::%printed t)"
      " (let ((old (if (fboundp 'cl::%object-text) (symbol-function 'cl::%object-text) #'not)) (asked 0))"
      " (unwind-protect (progn (cl::%set-symbol-function 'cl::%object-text"
      " (lambda (object) (setq asked (+ asked 1)) (error \"~D cannot be shown\" (marked-a object))))"
      " (handler-case (prin1-to-string (list 1 (make-marked :a 2) (make-marked :a 3)))"
      " (error (c) (list asked (princ-to-string c)))))"
      " (cl::%set-symbol-function 'cl::%object-text old))))",
      "(1 \"2 cannot be shown\")" },
    /* (its address stands between the braces, another at every boot: tools/resumed.txt holds the digits
       against %ADDRESS at a kernel) */
    { "(progn (defstruct marked a) (cl::%put 'marked 'cl::%printed t)"
      " (let ((said (handler-case (car (make-marked :a 1)) (error (c) (princ-to-string c)))))"
      " (list (subseq said 0 32) (subseq said (- (length said) 13)))))",
      "(\"CAR wants a list, and #<MARKED {\" \"}> is not one\")" },
    /* a function that carries a structure (lisp/clos.lisp makes a generic function of one): it is of the
       structure's type, and to a call the function that it was; another function of the same code carries
       nothing; and only a function that is written in Lisp can be given one */
    { "(progn (defstruct carried a)"
      " (let* ((make (lambda (n) (lambda (x) (+ x n)))) (f (funcall make 1)) (g (funcall make 2))"
      " (s (make-carried :a 7)))"
      " (list (cl::%function-structure f) (eq (cl::%set-function-structure f s) f)"
      " (eq (cl::%function-structure f) s) (cl::%type-of f) (cl::%type-of g) (cl::%function-structure g)"
      " (funcall f 10) (functionp f) (cl::%function-structure #'car) (cl::%function-structure 5)"
      " (cl::%function-structure s) (prin1-to-string f))))",
      "(NIL T T CARRIED FUNCTION NIL 11 T NIL NIL NIL \"#<FUNCTION (LAMBDA (X)) {...}>\")" },
    { "(cl::%set-function-structure #'car (make-carried))",
      "error: %SET-FUNCTION-STRUCTURE wants a function that is written in Lisp, and #<FUNCTION CAR> is not one" },
    { "(cl::%set-function-structure (lambda () 1) 5)",
      "error: %SET-FUNCTION-STRUCTURE wants a structure, and 5 is not one" },
    /* such a function is Lisp's to write when its structure is, wherever the printer comes to it; where nobody
       can be asked it is written as the function that it also is */
    { "(progn (defstruct marked a) (cl::%put 'marked 'cl::%printed t)"
      " (let ((old (if (fboundp 'cl::%object-text) (symbol-function 'cl::%object-text) #'not))"
      " (f (cl::%set-function-structure (lambda (x) x) (make-marked :a 6))))"
      " (unwind-protect (progn (cl::%set-symbol-function 'cl::%object-text"
      " (lambda (object) (format nil \"<~D>\" (marked-a (cl::%function-structure object)))))"
      " (list (prin1-to-string (list f \"two\" f)) (format nil \"~A and ~S\" f (list f))))"
      " (cl::%set-symbol-function 'cl::%object-text old))))",
      "(\"(<6> \\\"two\\\" <6>)\" \"<6> and (<6>)\")" },
    /* a condition is Lisp's to write when its type has the mark, or a type above it; and the names of three
       classes stand for more than a type, STRUCTURE-OBJECT for every structure, FUNCTION for every function and
       T for those and every condition: with nobody to ask, each is written as it always was. %PLAIN is what
       Lisp has for the printer's own words of something that the printer would hand back to it */
    { "(list (cl::%plain 'a) (cl::%plain \"s\") (cl::%plain #'car) (cl::%plain (make-condition"
      " 'simple-error :format-control \"x\")))",
      "(\"A\" \"\\\"s\\\"\" \"#<FUNCTION CAR>\" \"#<SIMPLE-ERROR \\\"x\\\">\")" },
    { "(progn (define-condition shown (error) ()) (define-condition shown-below (shown) ())"
      " (cl::%put 'shown 'cl::%printed t) (let ((old (if (fboundp 'cl::%object-text)"
      " (symbol-function 'cl::%object-text) #'not))) (unwind-protect (progn"
      " (cl::%set-symbol-function 'cl::%object-text (lambda (object) \"<asked>\")) (list"
      " (prin1-to-string (list (make-condition 'shown) (make-condition 'shown-below) (make-condition"
      " 'simple-error :format-control \"x\"))) (handler-case (car (make-condition 'shown)) (error"
      " (c) (princ-to-string c))))) (cl::%set-symbol-function 'cl::%object-text old))))",
      "(\"(<asked> <asked> #<SIMPLE-ERROR \\\"x\\\">)\" \"CAR wants a list, and #<SHOWN> is not one\")" },
    { "(let ((old (if (fboundp 'cl::%object-text) (symbol-function 'cl::%object-text) #'not))"
      " (things (list (make-carried :a 1) #'car (make-condition 'simple-error :format-control \"x\")"
      " 5 \"s\"))) (flet ((try (name) (cl::%put name 'cl::%printed t) (prog1 (prin1-to-string"
      " things) (cl::%put name 'cl::%printed nil)))) (unwind-protect (progn"
      " (cl::%set-symbol-function 'cl::%object-text (lambda (object) \"<asked>\")) (list (try"
      " 'cl::structure-object) (try 'function) (try 't) (prin1-to-string things)))"
      " (cl::%set-symbol-function 'cl::%object-text old))))",
      "(\"(<asked> #<FUNCTION CAR> #<SIMPLE-ERROR \\\"x\\\"> 5 \\\"s\\\")\" \"(#S(CARRIED :A 1) <asked> #<SIMPLE-ERROR \\\"x\\\"> 5 \\\"s\\\")\" \"(<asked> <asked> <asked> 5 \\\"s\\\")\" \"(#S(CARRIED :A 1) #<FUNCTION CAR> #<SIMPLE-ERROR \\\"x\\\"> 5 \\\"s\\\")\")" },
    { "(progn (defstruct marked a) (cl::%put 'marked 'cl::%printed t)"
      " (flet ((named (x) x))"
      " (handler-case (car (cl::%set-function-structure #'named (make-marked :a 1)))"
      " (error (c) (princ-to-string c)))))",
      "\"CAR wants a list, and #<FUNCTION NAMED> is not one\"" },
    /* where an object lies: NIL is the first object of the heap, and an object has one address, which
       another has not; an integer or a character is a word by itself and lies nowhere */
    { "(let ((one (list 1)))"
      " (list (cl::%address nil) (cl::%address 5) (cl::%address #\\a) (= (cl::%address one) (cl::%address one))"
      " (= (cl::%address one) (cl::%address (list 1)))))",
      "(70368744177664 NIL NIL T NIL)" },
    /* characters, strings, symbols and packages */
    { "(list (char \"abc\" 1) (char-code #\\A) (code-char 955) (length \"four\"))", "(#\\b 65 #\\\xce\xbb 4)" },
    { "(char \"abc\" 3)", "error: CHAR wants an index that is inside what it is given, and 3 is not one" },
    { "(list (string= \"ABC\" 'abc) (string= \"a\" \"b\") (concatenate 'string \"ab\" \"cd\"))", "(T NIL \"abcd\")" },
    { "(format nil \"~A and ~S: ~D~%\" \"a\" \"b\" 42)", "\"a and \\\"b\\\": 42\n\"" },
    { "(format nil \"~Q\")", "error: FORMAT does not know the directive #\\Q in \"~Q\"" },
    /* what a condition says is FORMAT's to make too, by way of Lisp when the substrate's five are not enough */
    { "(handler-case (error \"~Q is wrong with ~A\" 1) (error (c) (format nil \"~A\" c)))",
      "\"FORMAT does not know the directive #\\\\Q in \\\"~Q is wrong with ~A\\\"\"" },
    { "(list (symbol-name 'foo) (eq (intern \"FOO\") 'foo) (symbolp (gensym)) (symbol-package (gensym)))",
      "(\"FOO\" T T NIL)" },
    { "(intern \"CAR\")", "CAR :INHERITED" },
    { "(find-symbol \"NO-SUCH\")", "NIL NIL" },
    { "(symbol-package 'car)", "#<PACKAGE \"COMMON-LISP\">" },
    { "(defpackage \"SCRATCH\" (:use \"COMMON-LISP\") (:export \"THING\"))", "#<PACKAGE \"SCRATCH\">" },
    { "(list 'scratch:thing (let ((*package* *package*)) (in-package \"SCRATCH\") (package-name *package*)))",
      "(SCRATCH:THING \"SCRATCH\")" },
    { "(error \"~A went wrong\" 'this)", "error: THIS went wrong" },
    { "(load \"nothing.lisp\")",
      "error: LOAD finds no file \"nothing.lisp\": no disk has it, and \\clara had none of that name at boot" },
    /* a file with a form that fails (kernel/lisp/self-test.lisp) */
    { "(load \"self-test.lisp\")",
      "error: CAR wants a list, and NOT-A-LIST is not one, in the form at line 15 of self-test.lisp" },
    { "(list (package-name *package*) clara.loaded::*reached*)",
      "(\"CLARA.SELF-TEST\" CLARA.LOADED::THE-FORM-BEFORE)" },
    /* while it loads, the file's pathname is in two variables, as it was given and as it was found, for a file
       to name what lies beside it; and they are NIL again afterwards. (Which directory the name has depends on
       who loaded the file first, and a session says it to the letter.) */
    { "(list (mapcar (lambda (name) (and (pathnamep name) (search \"self-test.lisp\" (namestring name)) t))"
      " clara.loaded::*named*) *load-pathname* *load-truename*)",
      "((T T) NIL NIL)" },
    /* the same file as the bytes that the handoff read: it begins with a comment */
    { "(multiple-value-bind (at bytes) (clara.unsafe:system-file \"SELF-TEST.lisp\")"
      " (list (code-char (clara.unsafe:memory-8 at)) (< 100 bytes 10000)))",
      "(#\\; T)" },
    { "(list (clara.unsafe:system-file \"no such file\") (clara.unsafe:system-file \"self-test\")"
      " (clara.unsafe:system-file \"self-test.lisp.\"))",
      "(NIL NIL NIL)" },
    /* the same file by its whole name: what the handoff read is what \clara held */
    { "(cl::%load \"/Clara/self-test.lisp\")",
      "error: CAR wants a list, and NOT-A-LIST is not one, in the form at line 15 of self-test.lisp" },
    { "(cl::%load \"/clara/\")",
      "error: LOAD finds no file \"/clara/\": no disk has it, and \\clara had none of that name at boot" },
    /* a text that is loaded, as LOAD does with a file from a disk */
    { "(cl::%load-text \"(defvar *from-a-text* 'the-form-before)\n(car 'not-a-list)\n(setq *from-a-text* nil)\" \"a text\")",
      "error: CAR wants a list, and NOT-A-LIST is not one, in the form at line 2 of a text" },
    { "*from-a-text*", "THE-FORM-BEFORE" },
    { "(handler-case (cl::%load-text \"(list 1 2)\n\n(car 'x)\" \"a text\") (error (c) (princ-to-string c)))",
      "\"CAR wants a list, and X is not one, in the form at line 3 of a text\"" },
    { "(handler-case (cl::%load-text \"(handler-case (car 'x) (error () 'handled-inside))\" \"a text\") (error () 'not-inside))",
      "T" },
    { "(cl::%load-text \"(in-package \\\"COMMON-LISP\\\") (defvar clara.loaded::*text* (package-name *package*))\" \"x\")",
      "T" },
    { "(list (package-name *package*) clara.loaded::*text*)", "(\"CLARA.SELF-TEST\" \"COMMON-LISP\")" },
    /* strings whatever the case of their letters, and SORT */
    { "(list (string-equal \"Boot.Lisp\" \"BOOT.lisp\") (string-equal \"a\" \"ab\") (string-equal #\\a 'a))",
      "(T NIL T)" },
    { "(list (string-lessp \"abc\" \"ABD\") (string-lessp \"b\" \"A\") (string-lessp \"ab\" \"abc\") (string-lessp \"x\" \"X\"))",
      "(2 NIL 2 NIL)" },
    { "(string-equal \"a\" 5)", "error: STRING-EQUAL wants a string, a symbol or a character, and 5 is not one" },
    /* the comparisons of strings, and a part of each (issue #232): where two differ is said in the first string's own
     * count, the six with a word for a name go by the small letter, and the first of a keyword twice is the one */
    { "(list (string= \"(-5)\" \"(-\" :end1 2) (string= \"abc\" \"xabcx\" :start2 1 :end2 4) (string= \"abc\" \"abd\" :end1 2 :end2 2))",
      "(T T T)" },
    { "(list (string-equal \"abc\" \"xABCx\" :start2 1 :end2 4) (string-equal \"abc\" \"xABCx\" :start2 1))",
      "(T NIL)" },
    { "(list (string< \"abc\" \"abd\") (string< \"abc\" \"abc\") (string<= \"abc\" \"abc\") (string> \"abd\" \"abc\") (string>= \"ab\" \"abc\"))",
      "(2 NIL 3 2 NIL)" },
    { "(list (string/= \"abc\" \"abd\") (string/= \"abc\" \"abc\") (string/= \"ab\" \"abc\") (string> \"abc\" \"ab\") (string< \"abc\" \"ab\"))",
      "(2 NIL 2 2 NIL)" },
    { "(list (string-not-equal \"abc\" \"ABD\") (string-greaterp \"abd\" \"ABC\") (string-not-lessp \"abc\" \"ABC\") (string-not-greaterp \"abc\" \"ABC\"))",
      "(2 2 3 3)" },
    { "(list (string-greaterp \"a\" \"B\") (string-not-equal \"a\" \"A\") (string-not-lessp \"a\" \"B\") (string-not-greaterp \"b\" \"A\"))",
      "(NIL NIL NIL NIL)" },
    { "(list (string< \"Z\" \"_\") (string-lessp \"Z\" \"_\") (string-lessp \"_\" \"a\") (string-lessp \"[\" \"A\") (string-equal \"[\" \"{\"))",
      "(0 NIL 0 0 NIL)" },
    { "(list (string< \"xxabc\" \"abd\" :start1 2) (string/= \"xabc\" \"abd\" :start1 1) (string<= \"\" \"\") (string< \"\" \"a\"))",
      "(4 3 0 0)" },
    { "(list (string> \"ab\" \"a\" :end1 1) (string= \"abc\" \"abc\" :start1 3 :start2 3) (string>= \"xab\" \"ab\" :start1 1 :end1 nil))",
      "(NIL T 3)" },
    { "(list (string= \"abc\" \"abd\" :end1 2 :end1 3 :end2 2) (string= \"a\" \"a\" :bogus 1 :allow-other-keys t) (string< 'abc #\\b))",
      "(T T 0)" },
    { "(list (string= \"abc\" \"ABC\") (string/= \"abd\" \"abc\") (string<= \"abc\" \"abd\") (string<= \"abd\" \"abc\"))",
      "(NIL 2 2 NIL)" },
    { "(list (string-not-equal \"abd\" \"ABC\") (string-greaterp \"abc\" \"ABC\") (string-lessp \"abc\" \"ABC\"))",
      "(2 NIL NIL)" },
    { "(list (string/= \"ab\" \"ac\" :end1 1 :end2 1) (string< \"ab\" \"ac\" :end1 1 :end2 1) (string> \"ac\" \"ab\" :end1 1 :end2 1))",
      "(NIL NIL NIL)" },
    { "(list (string<= \"ac\" \"ab\" :end1 1 :end2 1) (string>= \"ab\" \"ac\" :end1 1 :end2 1) (string-not-equal \"ab\" \"AC\" :end1 1 :end2 1))",
      "(1 1 NIL)" },
    { "(list (string-lessp \"ab\" \"AC\" :end1 1 :end2 1) (string-greaterp \"ac\" \"AB\" :end1 1 :end2 1))",
      "(NIL NIL)" },
    { "(list (string-not-greaterp \"ac\" \"AB\" :end1 1 :end2 1) (string-not-lessp \"ab\" \"AC\" :end1 1 :end2 1))",
      "(1 1)" },
    { "(string= \"abc\" \"abc\" :end1 4)", "error: \"abc\" has no part from 0 to 4" },
    { "(string= \"a\" \"a\" :start10 0)", "error: STRING= does not take the keyword argument :START10" },
    { "(string= \"a\" \"a\" :start 0)", "error: STRING= does not take the keyword argument :START" },
    { "(string= \"a\" \"a\" 'end1 1)", "error: STRING= does not take the keyword argument END1" },
    { "(string= \"a\" \"a\" :start1 -1)", "error: \"a\" has no part from -1 to 1" },
    { "(string= \"a\" \"a\" :start1 \"0\")", "error: \"a\" has no part from \"0\" to 1" },
    { "(string= \"a\" \"a\" :end1 \"1\")", "error: \"a\" has no part from 0 to \"1\"" },
    { "(string= \"abc\" \"abc\" :start1 (code-char 0))", "error: \"abc\" has no part from #\\Nul to 3" },
    { "(string= \"abc\" \"abc\" :end1 (code-char 0))", "error: \"abc\" has no part from 0 to #\\Nul" },
    { "(string< \"abc\" \"abd\" :start1 2 :end1 1)", "error: \"abc\" has no part from 2 to 1" },
    { "(string-lessp \"a\" \"b\" :start2 nil)", "error: \"b\" has no part from NIL to 1" },
    { "(string>= \"a\" \"a\" :start1)", "error: STRING>= got an odd number of keyword arguments" },
    { "(string-not-lessp \"a\" \"a\" :bogus 1)", "error: STRING-NOT-LESSP does not take the keyword argument :BOGUS" },
    { "(string/= \"a\" 5)", "error: STRING/= wants a string, a symbol or a character, and 5 is not one" },
    { "(string<= \"a\")", "error: the number of arguments STRING<= takes is 2 or more, not 1" },
    { "(sort '(3 1 2) #'<)", "(1 2 3)" },
    { "(sort (list \"pci\" \"Boot\" \"console\" \"FAT\") #'string-lessp)", "(\"Boot\" \"console\" \"FAT\" \"pci\")" },
    { "(sort '((2 . a) (1 . b) (2 . c) (1 . d)) #'< :key #'car)", "((1 . B) (1 . D) (2 . A) (2 . C))" },
    { "(list (sort nil #'<) (sort '(7) #'<))", "(NIL (7))" },
    /* files: names and patterns, and what can be refused before any file system is asked */
    { "(list (cl::%fits \"*.lisp\" \"boot.LISP\" 0 0) (cl::%fits \"b*t*\" \"boot.lisp\" 0 0) (cl::%fits \"*\" \"\" 0 0)"
      " (cl::%fits \"*.lisp\" \"lisp\" 0 0) (cl::%fits \"boot\" \"boot.lisp\" 0 0))",
      "(T T T NIL NIL)" },
    { "(list (multiple-value-list (cl::%split-name \"/clara/boot.lisp\")) (multiple-value-list (cl::%split-name \"boot.lisp\"))"
      " (cl::%plain-name \"/clara//\") (cl::%plain-name \"/\"))",
      "((\"/clara/\" \"boot.lisp\") (\"\" \"boot.lisp\") \"/clara\" \"\")" },
    { "(open \"/clara/boot.lisp\" :direction :sideways)",
      "error: OPEN: a file is opened for :INPUT, :OUTPUT, :IO or :PROBE, and not for :SIDEWAYS" },
    { "(open \"/clara/boot.lisp\" :direction :output :if-exists :sometimes)",
      "error: OPEN: :IF-EXISTS can say :ERROR, :NEW-VERSION, :RENAME, :RENAME-AND-DELETE, :OVERWRITE, :APPEND,"
      " :SUPERSEDE or NIL, and not :SOMETIMES" },
    { "(open \"/clara/boot.lisp\" :if-does-not-exist :maybe)",
      "error: OPEN: :IF-DOES-NOT-EXIST can say :ERROR, :CREATE or NIL, and not :MAYBE" },
    { "(open 'boot)", "error: BOOT names no file: a string, a pathname or a stream that OPEN made names one" },
    { "(delete-file 'boot)", "error: BOOT names no file: a string, a pathname or a stream that OPEN made names one" },
    { "(let ((in (make-string-input-stream \"a line\"))) (list (close in) (read-line in nil 'closed)))", "(T CLOSED)" },
    { "(let ((in (make-string-input-stream \"a line\"))) (list (close in :abort t) (read-line in nil 'closed)))",
      "(T CLOSED)" },
    /* more arguments than the 255 that stand for "any number" in the tables, and the strings of a list as
     * one string, which is what a stream that was written to hands over, however many they are */
    { "(let ((numbers '(1 2 3 4 5)) (parts '(\"ab\" \"c\")))"
      " (dotimes (i 8) (setq numbers (append numbers numbers) parts (append parts parts)))"
      " (list (length numbers) (apply #'+ numbers) (length (apply #'list numbers)) (length (cl::%join parts))))",
      "(1280 3840 1280 768)" },
    { "(list (cl::%join nil) (cl::%join '(\"one\")) (cl::%join '(\"a\" \"\" \"b\" \"c\")))", "(\"\" \"one\" \"abc\")" },
    { "(cl::%join '(\"a\" 5))", "error: %JOIN wants a list of strings, and (\"a\" 5) is not one" },
    { "(length (with-output-to-string (s) (dotimes (i 12) (write-string \"abc\" s) (write-char #\\d s))))", "48" },
    /* letters in capitals and in small letters, of every script that has a case (issue #205) */
    { "(list (string-upcase \"Hello, world!\") (string-downcase \"Hello\") (char-upcase #\\a) (char-downcase #\\A)"
      " (string-upcase 'abc) (string-downcase #\\Q) (string-upcase \"caf\xc3\xa9\") (char-upcase #\\\xc3\xa9))",
      "(\"HELLO, WORLD!\" \"hello\" #\\A #\\a \"ABC\" \"q\" \"CAF\xc3\x89\" #\\\xc3\x89)" },
    { "(mapcar #'string-upcase (list \"Hello\" \"world!\"))", "(\"HELLO\" \"WORLD!\")" },
    { "(string-upcase 5)", "error: STRING-UPCASE wants a string, a symbol or a character, and 5 is not one" },
    /* a string without the characters of a bag at its ends: at both, at its start, at its end */
    { "(list (string-trim \" \" \" emma \") (string-left-trim \" \" \" emma \") (string-right-trim \" \" \" emma \"))",
      "(\"emma\" \"emma \" \" emma\")" },
    /* the bag is a list, a vector or a string, and a symbol or a character stands for a string */
    { "(list (string-trim '(#\\Space #\\-) \"- emma\") (string-trim (vector #\\a) \"aha\")"
      " (string-right-trim \"XY\" 'taxy) (string-left-trim \"*\" #\\*)"
      " (string-trim \"\" \" a \") (string-trim \" \" \"  \"))",
      "(\"emma\" \"h\" \"TA\" \"\" \" a \" \"\")" },
    /* with nothing to take off, what comes back is the string itself */
    { "(let ((s \"emma\")) (list (eq s (string-trim \" \" s)) (eq s (string-right-trim \"a\" s)) s))",
      "(T NIL \"emma\")" },
    { "(string-trim #\\Space \" a \")",
      "error: STRING-TRIM takes the characters to take off as a list, a string or a vector, and #\\  is none" },
    { "(string-left-trim '(\" \") \" a \")", "error: CHAR= wants a character, and \" \" is not one" },
    { "(string-right-trim \" \" 5)", "error: STRING wants a string, a symbol or a character, and 5 is not one" },
    /* what a character is worth as a digit in a radix, and the digit that is worth so much */
    { "(list (digit-char-p #\\7) (digit-char-p #\\a) (digit-char-p #\\a 16) (digit-char-p #\\F 16) (digit-char-p #\\g 16)"
      " (digit-char-p #\\8 8) (digit-char-p #\\1 2) (digit-char-p #\\2 2)"
      " (digit-char-p #\\/) (digit-char-p #\\:) (digit-char-p #\\Space))",
      "(7 NIL 10 15 NIL NIL 1 NIL NIL NIL NIL)" },
    { "(list (digit-char-p #\\0 36) (digit-char-p #\\9 36) (digit-char-p #\\A 36) (digit-char-p #\\Z 36)"
      " (digit-char-p #\\a 36) (digit-char-p #\\z 36) (digit-char-p #\\@ 36) (digit-char-p #\\[ 36)"
      " (digit-char-p #\\` 36) (digit-char-p #\\{ 36))",
      "(0 9 10 35 10 35 NIL NIL NIL NIL)" },
    { "(list (digit-char 7) (digit-char 0) (digit-char 9) (digit-char 10) (digit-char 10 16)"
      " (digit-char 35 36) (digit-char 36 36) (digit-char 1 2) (digit-char 2 2))",
      "(#\\7 #\\0 #\\9 NIL #\\A #\\Z NIL #\\1 NIL)" },
    /* what kind of character a character is: the letters and the digits of ASCII, and what stands beside them */
    { "(list (remove-if-not #'alpha-char-p \"@AZ[`az{09\") (remove-if-not #'alphanumericp \"@AZ[`az{/09:\")"
      " (remove-if-not #'upper-case-p \"@AZ[az\") (remove-if-not #'lower-case-p \"AZ`az{\")"
      " (remove-if-not #'both-case-p \"@AZ[`az{09\"))",
      "(\"AZaz\" \"AZaz09\" \"AZ\" \"az\" \"AZaz\")" },
    /* ink or a blank, which nothing below 32 and nothing from 127 to 159 is; and the 96 standard characters */
    { "(list (graphic-char-p #\\Space) (graphic-char-p #\\~) (graphic-char-p #\\Newline)"
      " (graphic-char-p (code-char 31)) (graphic-char-p (code-char 127)) (graphic-char-p (code-char 159))"
      " (graphic-char-p (code-char 160)) (graphic-char-p #\\\xce\xbb))",
      "(T T NIL NIL NIL NIL T T)" },
    { "(list (standard-char-p #\\Space) (standard-char-p #\\~) (standard-char-p #\\Newline)"
      " (standard-char-p #\\Tab) (standard-char-p (code-char 127)) (standard-char-p #\\\xce\xbb))",
      "(T T T NIL NIL NIL)" },
    /* a letter beyond ASCII is a letter, with or without a case; a digit of another script is a digit (issues #205, #382) */
    { "(list (alpha-char-p #\\\xc3\xa9) (alphanumericp #\\\xc3\xa9) (upper-case-p #\\\xc3\x89)"
      " (lower-case-p #\\\xc3\xa9) (both-case-p #\\\xc3\xa9) (digit-char-p (code-char 1637)))",
      "(T T T T T 5)" },
    /* a letter without a case, a Han character, is a letter but neither an upper-case nor a lower-case one (issue #382) */
    { "(list (alpha-char-p #\\\xc3\x9f) (both-case-p #\\\xc3\x9f) (alpha-char-p (code-char 20013))"
      " (alphanumericp (code-char 1637)) (digit-char-p (code-char 1637) 4))",
      "(T NIL T T NIL)" },
    { "(alpha-char-p \"a\")", "error: ALPHA-CHAR-P wants a character, and \"a\" is not one" },
    { "(digit-char-p #\\7 37)", "error: DIGIT-CHAR-P wants a radix, an integer from 2 to 36, and 37 is not one" },
    { "(digit-char-p 7)", "error: DIGIT-CHAR-P wants a character, and 7 is not one" },
    { "(digit-char -1)", "error: DIGIT-CHAR wants an integer that is not negative, and -1 is not one" },
    { "(digit-char 7 1)", "error: DIGIT-CHAR wants a radix, an integer from 2 to 36, and 1 is not one" },
    /* the integer that a string has written out in it, and where the look stopped: blanks, a sign, digits, blanks */
    { "(list (parse-integer \"42\") (multiple-value-list (parse-integer \" -7f \" :radix 16))"
      " (multiple-value-list (parse-integer \"a 12 b\" :start 1 :end 5)))",
      "(42 (-127 5) (12 5))" },
    /* with junk allowed the look stops behind the last digit, and what does not begin with an integer gives NIL */
    { "(mapcar (lambda (s) (multiple-value-list (parse-integer s :junk-allowed t))) '(\"7x\" \" 12 34\" \"x1\""
      " \"-\"))",
      "((7 1) (12 3) (NIL 0) (NIL 1))" },
    /* a blank is a space, a tab or what ends a line or a page, and no other character that leaves no ink */
    { "(list (parse-integer (format nil \"~A~A7~A~A\" (code-char 9) (code-char 10) (code-char 12) (code-char 13)))"
      " (parse-integer (format nil \"~A7\" (code-char 11)) :junk-allowed t))",
      "(7 NIL)" },
    /* the digits are taken with the sign, so the least integer that there is can be read */
    { "(parse-integer \"-4611686018427387904\")", "-4611686018427387904 20" },
    { "(parse-integer \"7x\")", "error: PARSE-INTEGER found more than an integer in \"7x\"" },
    { "(parse-integer \"seven\")", "error: PARSE-INTEGER found no integer in \"seven\"" },
    { "(handler-case (parse-integer \"\") (parse-error () 'a-parse-error))", "A-PARSE-ERROR" },
    { "(parse-integer 42)", "error: PARSE-INTEGER takes a string, and 42 is not one" },
    { "(parse-integer \"42\" :radix 37)",
      "error: PARSE-INTEGER takes a radix, an integer from 2 to 36, and 37 is not one" },
    { "(parse-integer \"42\" :start 3)", "error: \"42\" has no part from 3 to 2" },
    /* a string of so many characters, all the same: the character of code 0 when none is named */
    { "(list (make-string 5 :initial-element #\\a) (make-string 0) (length (make-string 3))"
      " (char-code (char (make-string 2) 1)) (make-string 2 :initial-element #\\\xce\xbb))",
      "(\"aaaaa\" \"\" 3 0 \"\xce\xbb\xce\xbb\")" },
    { "(let ((s (make-string 2 :initial-element #\\-)) (r (make-string 2 :initial-element #\\-)))"
      " (setf (char s 0) #\\x) (list s r))",
      "(\"x-\" \"--\")" },
    { "(make-string 2 :initial-element 5)", "error: %MAKE-STRING wants a character, and 5 is not one" },
    { "(list (handler-case (make-string -1) (error (c) (princ-to-string c)))"
      " (handler-case (make-string 4294967296) (error () 'refused))"
      " (handler-case (make-string 4000000000) (storage-condition (c) (princ-to-string c))))",
      "(\"%MAKE-STRING wants an index that is inside what it is given, and -1 is not one\" REFUSED"
      " \"the heap is full: there is no room for an object that large\")" },
    /* :ELEMENT-TYPE names a type of characters for MAKE-STRING, which changes nothing, and nothing else */
    { "(list (length (make-string 2 :element-type 'character)) (make-string 1 :initial-element #\\a :element-type 'base-char)"
      " (handler-case (make-string 1 :element-type 'bit) (error (c) (princ-to-string c))))",
      "(2 \"a\" \"MAKE-STRING makes a string of characters, and BIT is no type of them\")" },
    /* what GENSYM counts with is a variable; a string is what the name begins with in the place of the G, and an
       integer is the number of the name, which leaves the counter where it is (issue #462). GENTEMP's symbol is
       in the package, and its numbers are its own */
    { "(let ((*gensym-counter* 41)) (list (symbol-name (gensym)) (symbol-name (gensym \"ROW\"))"
      " (symbol-name (gensym 7)) *gensym-counter*))",
      "(\"G41\" \"ROW42\" \"G7\" 43)" },
    { "(let* ((counter *gensym-counter*) (a (gentemp)) (b (gentemp \"ROW\"))) (list (eq a b) (char (symbol-name a) 0)"
      " (subseq (symbol-name b) 0 3) (eq b (find-symbol (symbol-name b))) (= counter *gensym-counter*)))",
      "(NIL #\\T \"ROW\" T T)" },
    { "(let ((*gensym-counter* 'x)) (handler-case (gensym) (type-error (c) (list (princ-to-string c)"
      " (type-error-expected-type c)))))",
      "(\"*GENSYM-COUNTER* is X, and GENSYM counts with an integer that is not negative\" (INTEGER 0))" },
    /* and it counts on past the last fixnum */
    { "(let ((*gensym-counter* 4611686018427387903)) (list (symbol-name (gensym)) *gensym-counter*"
      " (symbol-name (gensym 18446744073709551616)) (symbol-name (gensym \"ROW\"))))",
      "(\"G4611686018427387903\" 4611686018427387904 \"G18446744073709551616\" \"ROW4611686018427387904\")" },
    /* memory as text */
    { "(let ((page (clara.unsafe:allocate-memory 1)))"
      " (setf (clara.unsafe:memory-32 page) #x21bbce68)"
      " (prog1 (list (clara.unsafe:memory-string page 4) (clara.unsafe:memory-string page 0)"
      "              (handler-case (clara.unsafe:memory-string page 2) (error () 'not-text)))"
      "   (clara.unsafe:free-memory page 1)))",
      "(\"h\xce\xbb!\" \"\" NOT-TEXT)" },
    /* and text as memory */
    { "(let ((page (clara.unsafe:allocate-memory 1)) (text \"h\xce\xbb\xe2\x98\x80\xf0\x9f\x98\x80!\"))"
      " (prog1 (list (clara.unsafe:string-bytes text) (clara.unsafe:string-memory text page)"
      "              (clara.unsafe:memory-string page 11) (clara.unsafe:memory-8 (+ page 1)) (clara.unsafe:memory-8 (+ page 10))"
      "              (clara.unsafe:string-bytes \"\") (clara.unsafe:string-memory \"\" page))"
      "   (clara.unsafe:free-memory page 1)))",
      "(11 11 \"h\xce\xbb\xe2\x98\x80\xf0\x9f\x98\x80!\" 206 33 0 0)" },
    { "(handler-case (clara.unsafe:string-memory \"text\" 0) (error () 'nowhere))", "NOWHERE" },
    /* the heap as an image of it: how it begins, and that it is whole words in whole page frames */
    { "(multiple-value-bind (memory bytes pages) (clara.unsafe:heap-image)"
      " (prog1 (list (clara.unsafe:memory-string memory 8) (mod bytes 8) (- pages (floor (+ bytes 4095) 4096))"
      "              (> bytes 100000))"
      "   (clara.unsafe:free-memory memory pages)))",
      "(\"CLARAIMG\" 0 0 T)" },
    /* conditions */
    { "(handler-case (error \"~A went wrong\" 'this) (error (c) (list 'caught (format nil \"~A\" c))))",
      "(CAUGHT \"THIS went wrong\")" },
    { "(handler-case (+ 1 2) (error () 'never))", "3" },
    { "(handler-case (values 1 2) (error () 'never))", "1 2" },
    { "(handler-case (floor 7 2) (error () 'never) (:no-error (q r) (list r q)))", "(1 3)" },
    { "(handler-case (car 5) (type-error (c) (type-error-datum c)))", "5" },
    /* an error of a type that says what it holds in a program's own words */
    { "(handler-case (error 'simple-type-error :datum 5 :expected-type 'string :format-control \"~S is no ~S\""
      " :format-arguments '(5 string)) (type-error (c) (list (type-error-datum c) (type-error-expected-type c)"
      " (princ-to-string c))))",
      "(5 STRING \"5 is no STRING\")" },
    { "(handler-case no-such-variable (unbound-variable (c) (cell-error-name c)))", "NO-SUCH-VARIABLE" },
    { "(handler-case (no-such-function) (undefined-function (c) (cell-error-name c)))", "NO-SUCH-FUNCTION" },
    { "(handler-case (/ 1 0) (division-by-zero () 'zero) (error () 'other))", "ZERO" },
    { "(handler-case (/ 1 0) (arithmetic-error () 'arithmetic))", "ARITHMETIC" },
    { "(handler-case (/ 1 0) (type-error () 'no) (error () 'yes) (t () 'too-late))", "YES" },
    { "(handler-case (handler-case (/ 1 0) (type-error () 'inner)) (error () 'outer))", "OUTER" },
    { "(handler-case (handler-case (/ 1 0) (error () (car 5))) (type-error () 'from-the-clause))", "FROM-THE-CLAUSE" },
    { "(handler-case (car) (program-error () 'program))", "PROGRAM" },
    { "(handler-case (go nowhere) (control-error () 'control))", "CONTROL" },
    /* a stack that is full: no Lisp can be called to ask about a type then, and the clause is found all the
       same, one for a type that is put together like any other (covers, eval.c) */
    { "(defun deeper (n) (+ 1 (deeper n))) (handler-case (deeper 1) (error () 'an-error)"
      " ((and error (not storage-condition)) () 'an-error) ((or type-error storage-condition) () 'full))",
      "FULL" },
    /* and a function of HANDLER-BIND's is not called for it: there is nothing to call one with */
    { "(handler-case (handler-bind ((storage-condition (lambda (c) (throw 'full 'called)))) (catch 'full (make-array 4000000000)))"
      " (storage-condition (c) (format nil \"~A\" c)))",
      "\"the heap is full: there is no room for an object that large\"" },
    /* a clause for a type that only TYPEP knows is kept now (issue #464); with no condition it is never asked */
    { "(handler-case 1 (no-such-type () 2))", "1" },
    /* a clause for more types than one: an OR, an AND or a NOT of types of condition, one inside the other. NIL
       and (or) are the type that nothing is of, and (and) is every condition's. The first clause that is for
       the condition takes it */
    { "(handler-case (error \"x\") ((or type-error simple-error) () 'both))", "BOTH" },
    { "(list (handler-case (car 5) ((or type-error simple-error) (c) (type-error-datum c)))"
      " (handler-case (/ 1 0) ((or type-error simple-error) () 'no) ((and error (not type-error)) () 'yes))"
      " (handler-case (car 5) ((and error (not type-error)) () 'no) ((not (or warning arithmetic-error)) () 'yes))"
      " (handler-case (error \"x\") (nil () 'no) ((or) () 'no) ((not t) () 'no) ((and) () 'yes))"
      " (handler-case (warn \"x\") ((or (and warning (not error)) type-error) () 'warned))"
      " (handler-case (error \"x\") ((or t) () 'first) (error () 'second))"
      " (handler-case (handler-case (car 5) ((or arithmetic-error program-error) () 'inner)) ((or type-error) () 'outer)))",
      "(5 YES YES YES WARNED FIRST OUTER)" },
    /* as deep as 16, where a clause is still found, and one deeper is refused before the form is evaluated */
    { "(flet ((nested (n form) (let ((type 'error)) (dotimes (i n) (setq type (list 'or type)))"
      " (handler-case (eval (list 'handler-case form (list type () ''taken))) (error () 'too-deep)))))"
      " (list (nested 16 '(error \"x\")) (nested 16 ''unasked) (nested 17 ''unasked)))",
      "(TAKEN UNASKED TOO-DEEP)" },
    { "(handler-case 1 ((or type-error no-such-type) () 2))", "1" },
    /* a type that C cannot put together itself is kept (issue #464); a NOT of other than one part, an OR or an
       AND that is no proper list, and a list that begins with no symbol are still refused before the form runs */
    { "(mapcar (lambda (type) (handler-case (eval (list 'handler-case 1 (list type () 2))) (error () 'refused)))"
      " '((not) (not error warning) (or . error) (or error . warning) (satisfies identity) (member a) string (error)))",
      "(REFUSED REFUSED REFUSED REFUSED 1 1 1 1)" },
    { "(error 'no-such-type)", "error: NO-SUCH-TYPE is not the name of a type of condition" },
    { "(error 5)", "error: 5 is not a condition, nor the name of a type of one, nor a string or a function to make one of" },
    { "(define-condition low-fuel (error) ((left :initarg :left :reader fuel-left)"
      " (unit :initform 'litres :reader fuel-unit)))",
      "LOW-FUEL" },
    { "(handler-case (error 'low-fuel :left 3) (low-fuel (c) (list (fuel-left c) (fuel-unit c))))", "(3 LITRES)" },
    { "(error 'low-fuel :left 3)", "error: #<LOW-FUEL :LEFT 3 :UNIT LITRES>" },
    { "(error 'low-fuel :right 3)",
      "error: a condition of the type LOW-FUEL has no slot that :RIGHT is the argument for" },
    { "(handler-case (fuel-left (make-condition 'low-fuel)) (error (c) (princ-to-string c)))",
      "\"the slot LEFT of #<LOW-FUEL :UNIT LITRES> has no value\"" },
    { "(handler-case (error (make-condition 'low-fuel :left 2)) (t (c) (fuel-left c)))", "2" },
    { "(handler-case (signal 'low-fuel :left 1) (condition (c) (fuel-left c)))", "1" },
    { "(signal 'low-fuel :left 1)", "NIL" },
    { "(handler-case (warn \"~A is low\" 'fuel) (warning (c) (format nil \"~A\" c)))", "\"FUEL is low\"" },
    { "(let ((c (make-condition 'simple-error :format-control \"~A and ~A\" :format-arguments '(1 2))))"
      " (list (format nil \"~A\" c) (simple-condition-format-control c) (simple-condition-format-arguments c)))",
      "(\"1 and 2\" \"~A and ~A\" (1 2))" },
    { "(handler-case (error \"~A\" 1) (simple-error (c) (simple-condition-format-arguments c)))", "(1)" },
    /* WRITE and WRITE-TO-STRING (issue #477): :ESCAPE tells PRIN1's text from PRINC's, and WRITE gives back what
       it wrote */
    { "(list (write-to-string '(1 \"a\" #\\b)) (write-to-string '(1 \"a\" #\\b) :escape nil)"
      " (with-output-to-string (s) (write \"x\" :stream s) (write \"y\" :stream s :escape nil))"
      " (write 5 :stream (make-string-output-stream)))",
      "(\"(1 \\\"a\\\" #\\\\b)\" \"(1 a b)\" \"\\\"x\\\"y\" 5)" },
    /* CONSTANTP (issue #461): what is its own value, a symbol whose value cannot be changed, and (QUOTE object);
       and the two ends of the integers (issue #266), which are such symbols */
    { "(list (constantp 1) (constantp \"text\") (constantp :key) (constantp 'pi) (constantp nil) (constantp ''a)"
      " (constantp 'x) (constantp '(car x)) (constantp '(quote)) (constantp 'most-positive-fixnum)"
      " most-positive-fixnum most-negative-fixnum)",
      "(T T T T T T NIL NIL NIL T 4611686018427387903 -4611686018427387904)" },
    { "(multiple-value-list (ignore-errors (car 5)))",
      "(NIL #<TYPE-ERROR \"CAR wants a list, and 5 is not one\">)" },
    /* a TYPE-ERROR that a function in C makes has what it was given and the type that it wanted (issue #476): a
       type by its name, one that is worked out, a list for the end of a list that is no list, and NIL, which
       nothing is of, where Common Lisp has no name for what is wanted */
    { "(mapcar (lambda (form) (handler-case (eval form) (type-error (c) (list (type-error-datum c)"
      " (type-error-expected-type c))))) '((car 5) (char \"abc\" 3) (length '(1 2 . 3)) (cl::%join '(\"a\" 5))))",
      "((5 LIST) (3 (INTEGER 0 (3))) (3 LIST) ((\"a\" 5) NIL))" },
    /* and the words of a type that are no names of COMMON-LISP's: a class of CLARA (issue #489), keywords, and a
       number below zero */
    { "(equal (mapcar (lambda (form) (handler-case (eval form) (type-error (c) (type-error-expected-type c))))"
      " '((clara:thread-name 5) (clara.unsafe:interrupt-event 5) (clara:float-to-digits 1.5 500)))"
      " '(clara:thread (member :timer :serial) (integer -400 400)))",
      "T" },
    { "(ignore-errors (values 1 2))", "1 2" },
    /* what a type of condition says for itself (:REPORT) is written when the condition is written for a person
       (issue #302); written to be read again (escaped) it shows its type, as a restart does, not the text of a
       report that has nowhere to run to. The kernel printer alone shows that pair, so the smallest text holds it.
       The report by a name or a string, down a line of types, and when a program's PRINT-OBJECT hands on, SBCL
       shows the same way, so those live in tools/language.txt and lisp/host/tests.lisp, out of the GC stress boot
       (a text costs by what it compiles, issue #420). */
    { "(progn (define-condition spilt (error) () (:report (lambda (c s) (write-string \"spilt\" s))))"
      " (list (princ-to-string (make-condition 'spilt)) (prin1-to-string (make-condition 'spilt))))",
      "(\"spilt\" \"#<SPILT>\")" },
    /* A report function runs when the condition is written, not when it is made (issue #302): one that is
       handled and never written does not run, and MAKE-CONDITION of a type whose report signals makes the
       condition all the same. SBCL shows the same, so the test is in tools/language.txt, out of the GC
       stress boot (issue #420/#302, the texts' cost). The lines here hold the report mechanism and the
       escaped form, which a kernel alone can show. */
    { "(progn (defun say-so (c s) (write-string \"by a name\" s)) (define-condition named-so"
      " (error) () (:report say-so)) (define-condition no-words (simple-error) ()) (define-condition"
      " own-words (simple-error) () (:report \"its own\")) (define-condition spilt () ()) (list"
      " (princ-to-string (make-condition 'named-so)) (princ-to-string (make-condition 'no-words"
      " :format-control \"x ~D\" :format-arguments '(1))) (princ-to-string (make-condition"
      " 'own-words :format-control \"x\")) (princ-to-string (make-condition 'spilt))))",
      "(\"by a name\" \"x 1\" \"its own\" \"#<SPILT>\")" },
    /* :DEFAULT-INITARGS (Julio's issue #303): a key that MAKE-CONDITION is not given has the value of its
     * form, which is evaluated each time; the type nearest to the condition's own says it, and the forms of
     * the others are not evaluated; a key that fills no slot is refused as one that is given is. */
    { "(define-condition odd () () (:metaclass x))",
      "error: DEFINE-CONDITION with :METACLASS, which is not here yet" },
    { "(progn (defvar *born* 0) (define-condition defaulted (error) ((n :initarg :n :reader"
      " defaulted-n) (m :initarg :m :initform 7 :reader defaulted-m)) (:default-initargs :n (incf"
      " *born*))) (define-condition more-so (defaulted) () (:default-initargs :m 2)) (define-condition"
      " over-it (defaulted) () (:default-initargs :n 100)) (list (defaulted-n (make-condition"
      " 'defaulted)) (defaulted-n (make-condition 'defaulted :n 10)) (let ((c (make-condition"
      " 'more-so))) (list (defaulted-n c) (defaulted-m c))) (let ((c (make-condition 'over-it))) (list"
      " (defaulted-n c) (defaulted-m c))) *born* (handler-case (error 'over-it) (defaulted (c)"
      " (defaulted-n c))) (handler-case (signal 'over-it :n 5) (defaulted (c) (defaulted-n c))) (let"
      " ((x 5)) (define-condition closed-over (error) ((n :initarg :n :reader closed-n))"
      " (:default-initargs :n (* x 2))) (closed-n (make-condition 'closed-over)))))",
      "(1 10 (2 2) (100 7) 2 100 5 10)" },
    { "(define-condition odd () () (:default-initargs :n))",
      "error: DEFINE-CONDITION wants a form after each key of :DEFAULT-INITARGS, and :N has none" },
    { "(progn (define-condition stray (error) ((n :initarg :n)) (:default-initargs :zzz 1))"
      " (make-condition 'stray))",
      "error: a condition of the type STRAY has no slot that :ZZZ is the argument for" },
    { "(handler-case (load \"self-test.lisp\") (type-error (c) (list (type-error-datum c) (package-name *package*))))",
      "(CLARA.LOADED::NOT-A-LIST \"CLARA.SELF-TEST\")" },
    { "(type-error-expected-type (make-condition 'type-error :datum 1))",
      "error: the slot EXPECTED-TYPE of #<TYPE-ERROR :DATUM 1> has no value" },
    /* HANDLER-BIND: the function is called where the condition was signalled, before anything is left, for an
       error of the substrate's as for one of ERROR's; one that returns has declined; one that is called sees the
       handlers outside its own and no others; and a HANDLER-CASE that is nearer comes first */
    { "(let ((seen nil)) (list (handler-case (handler-bind ((error (lambda (c) (push 'asked seen))))"
      " (unwind-protect (car 5) (push 'left seen))) (type-error () (reverse seen)))"
      " (block b (handler-bind ((error (lambda (c) (return-from b (princ-to-string c))))) (error \"~A is wrong\" 'this)))"
      " (handler-bind ((error (lambda (c) (push 'outer seen)))) (handler-case (car 5) (error () 'nearer)))"
      " (handler-case (handler-bind ((error (lambda (c) (push 1 seen)))) (handler-bind ((error (lambda (c)"
      " (push 2 seen) (error \"its own\")))) (error \"the first\"))) (error (c) (list (princ-to-string c) seen)))))",
      "((ASKED LEFT) \"THIS is wrong\" NEARER (\"its own\" (1 2 LEFT ASKED)))" },
    /* restarts: a clause of RESTART-CASE with the arguments it was invoked with, WITH-SIMPLE-RESTART's two
       values, what a restart says for itself, which ones are in force, and none once the form is left */
    { "(list (restart-case (+ 1 (invoke-restart 'twice 4)) (twice (n) (* 2 n)))"
      " (multiple-value-list (with-simple-restart (skip \"Skip it\") (invoke-restart 'skip)))"
      " (restart-case (list (princ-to-string (find-restart 'again)) (mapcar #'restart-name (compute-restarts)))"
      " (again () :report \"Try it again\" nil) (other () nil))"
      " (find-restart 'again) (handler-case (invoke-restart 'again) (control-error () 'none)))",
      "(8 (NIL T) (\"Try it again\" (AGAIN OTHER)) NIL NONE)" },
    /* a function of HANDLER-BIND picks the restart: MUFFLE-WARNING of WARN, CONTINUE of CERROR and of ASSERT, and
       one of a program's own for an error of the substrate's */
    { "(let ((n 0)) (handler-bind ((warning #'muffle-warning) (error (lambda (c) (incf n) (use-value 7 c) (continue c))))"
      " (list (warn \"not said\") (cerror \"Go on\" \"~A is in the way\" 'this) (restart-case (car 5) (use-value (v) v))"
      " (assert (> n 3)) n)))",
      "(NIL NIL 7 NIL 4)" },
    /* an error that nothing handles goes to the function in *DEBUGGER-HOOK*, with the function itself for its
       second argument and the variable NIL meanwhile; and BREAK, with no debugger to stop in (the REPL's is
       not loaded here), says so on the terminal and takes the restart ABORT, whose function may take the CONTINUE
       that BREAK offers */
    { "(progn (defun hooked (c hook) (throw 'out (list (princ-to-string c) *debugger-hook* (eq hook #'hooked))))"
      " (let ((*debugger-hook* #'hooked)) (list (catch 'out (error \"nobody took ~A\" 'this)) (catch 'out (car 'x))"
      " (with-output-to-string (*debug-io*) (restart-case (break \"now at ~A\" 1) (abort () nil)))"
      " (with-output-to-string (*debug-io*)"
      " (restart-bind ((abort (lambda () (continue)))) (princ (list (break) 'went-on) *debug-io*))))))",
      "((\"nobody took THIS\" NIL T) (\"CAR wants a list, and X is not one\" NIL T) \"break: now at 1\""
      " \"break: BREAK was called(NIL WENT-ON)\")" },
    /* with no function there, INVOKE-DEBUGGER says the condition on the terminal and takes the innermost ABORT
       that is for it, for an error of the substrate's as well; and CONTINUE, USE-VALUE and STORE-VALUE do nothing
       when no restart has their name */
    { "(let ((one (make-condition 'simple-error :format-control \"one\"))"
      " (two (make-condition 'simple-error :format-control \"two\")))"
      " (list (continue) (use-value 1) (store-value 2)"
      " (with-output-to-string (*debug-io*) (princ (restart-case (car 5) (abort () 'gave-up)) *debug-io*))"
      " (with-output-to-string (*debug-io*) (princ (restart-case (restart-case (with-condition-restarts one"
      " (list (find-restart 'abort)) (invoke-debugger two)) (abort () 'inner)) (abort () 'outer)) *debug-io*))))",
      "(NIL NIL NIL \"error: CAR wants a list, and 5 is not oneGAVE-UP\" \"error: twoOUTER\")" },
    /* and with no ABORT in force the condition goes to the top level, as one that nothing handled */
    { "(progn (invoke-debugger (make-condition 'simple-error :format-control \"to the top\")) 'came-back)",
      "error: to the top" },
    /* the calls that led to where a thread is: none that the evaluator walks */
    { CALLS_SHOWN, "((NIL NIL NIL) (2 (3 4) NIL) (NIL NIL) (3 NIL))" },
    { CALLS_NAMED, "((1 NIL) NIL NIL NIL)" },
    /* *MACROEXPAND-HOOK*: the evaluator expands through it (issue #512) */
    { HOOK_HEARD, "(8 1 (T T))" },
    /* #.: the value of a form, evaluated while the text is read, once the text of the form around it is all
       there and not before; refused while *READ-EVAL* is NIL; and what the form ends with instead of a value is
       what comes out of the read: a condition of its own, or a THROW with its values */
    { "(let ((n 0)) (defun counted () (setq n (+ n 1))) (list '#.(+ 1 2) (read-from-string \"(a #.(counted) #.(list (counted) 'b))\")"
      " (handler-case (read-from-string \"(a #.(counted)\") (end-of-file () n))"
      " (let ((*read-eval* nil)) (handler-case (read-from-string \"#.(counted)\") (reader-error () n)))"
      " (handler-case (read-from-string \"(a #.(car 'b))\") (type-error (c) (type-error-datum c)))"
      " (multiple-value-list (catch 'out (read-from-string \"(a #.(throw 'out (values (counted) 'thrown)))\")))))",
      "(3 (A 1 (2 B)) 2 2 B (3 THROWN))" },
    /* #n= and #n#: the same object again, inside itself too, which makes a list that leads back into itself; and
       the lists that the reader is in the middle of are still there after a collection that a #. brought on */
    { "(let ((x '(#1=(a b) #1# . #2=(c . #2#))) (y '#3=(a #4=#(b #3# #4#) #.(progn (cl::%collect) 'c) . #3#)))"
      " (list (eq (car x) (cadr x)) (caddr x) (eq (cddr x) (cdddr x)) (car y) (eq y (aref (cadr y) 1))"
      " (eq (cadr y) (aref (cadr y) 2)) (caddr y) (eq y (cdddr y))))",
      "(T C T A T T C T)" },
    /* a form after #. in the feature of a #+ or a #-: it is evaluated with KEYWORD for the package, the
     * collector may come by, and the package is what it was afterwards, whether the form went well or not. When
     * the form did away with that package, the name after it is not read (issue #622) */
    { "(let ((p *package*)) (list (read-from-string"
      " \"(#+#.(cl:progn (cl::%collect) '(:and)) a #-#.(cl:progn (cl::%collect) '(:and)) b)\")"
      " (handler-case (read-from-string \"(#+#.(cl:car 5) a b)\") (type-error () 'failed)) (eq p *package*)"
      " (let ((*package* (make-package \"ASIDE\")))"
      " (list (handler-case (read-from-string"
      " \"#+#.(cl:progn (cl:delete-package \\\"ASIDE\\\") (cl::%collect) '(:and)) a\")"
      " (error () :refused)) (package-name *package*)))))",
      "((A) FAILED T (:REFUSED \"COMMON-LISP-USER\"))" },
    /* #S: a structure as the printer writes one, made by the constructor that DEFSTRUCT gave its type */
    { "(progn (defstruct spot x (y 2)) (let ((s (read-from-string (prin1-to-string (list (make-spot :x '(1)) (read-from-string \"#s(spot y 3)\"))))))"
      " (list s (spot-p (car s)) (spot-x (cadr s)) (handler-case (read-from-string \"#S(spot :z 1)\") (program-error () 'no-z)))))",
      "((#S(SPOT :X (1) :Y 2) #S(SPOT :X NIL :Y 3)) T NIL NO-Z)" },
    /* a text that is being typed comes back from its beginning when more of it is there, and what a form after
       #. gave the first time is not asked for again, nor what became of a #+ or a #-: each form is evaluated
       once, wherever the text stopped short; what was kept is gone when the form is whole, or cannot be */
    { "(let ((n 0) (given (list nil))) (defun counted () (setq n (+ n 1)))"
      " (list (handler-case (clara:read-typed \"(a #.(counted) #-clara b\" given) (end-of-file () (copy-list (car given))))"
      " (clara:read-typed \"(a #.(counted) #-clara b #.(counted))\" given) given n"
      " (handler-case (clara:read-typed \"#+#.(cl:progn (clara.self-test::counted) '(:or)) 1 (a\" given)"
      " (end-of-file () (car given)))"
      " (clara:read-typed \"#+#.(cl:progn (clara.self-test::counted) '(:or)) 1 (a)\" given) n"
      " (handler-case (clara:read-typed \"(#.(counted) #<\" given) (reader-error () (list (car given) n)))"
      " (handler-case (clara:read-typed \"(#.(counted) #.(car 'b)\" given) (type-error () (list (car given) n)))))",
      "((1 NIL) (A 1 2) (NIL) 2 ((:OR) NIL) (A) 3 (NIL 4) (NIL 5))" },
    /* a #S that the text stopped short behind is the same structure when the text is back */
    { "(let* ((given (list nil))"
      " (kept (handler-case (clara:read-typed \"(#S(spot :x 1)\" given) (end-of-file () (car (car given))))))"
      " (list (spot-p kept) (eq kept (car (clara:read-typed \"(#S(spot :x 1))\" given)))"
      " (handler-case (clara:read-typed \"a\" nil) (type-error (c) (type-error-datum c)))))",
      "(T T NIL)" },
    /* and a text that somebody only looks at has nothing of it evaluated: its forms as they are written, and
       whether one of them had a form in it that Lisp would have run for. A #+ or a #- is what it is to READ,
       but for one whose own feature is such a form: the form after that is there, whatever the form would
       come to as a feature */
    { "(let ((n 0)) (defun counted () (setq n (+ n 1)))"
      " (list (multiple-value-list (clara:read-as-written \"(a #.(counted) #S(spot :x 1)) b\"))"
      " (multiple-value-list (clara:read-as-written \"(a b) c\" t nil :start 1 :end 4))"
      " (multiple-value-list (clara:read-as-written \"(#.(counted) #-clara a #+clara b)\"))"
      " (multiple-value-list (clara:read-as-written \"#+#.(cl:identity :none) a b\"))"
      " (multiple-value-list (clara:read-as-written \"#-#.(cl:identity :clara) a b\"))"
      " (multiple-value-list (clara:read-as-written \"#-clara #.(counted) b\"))"
      " (multiple-value-list (clara:read-as-written \"\" nil 'none))"
      " (let ((*read-eval* nil)) (clara:read-as-written \"#.(counted)\")) n))",
      "(((A (COUNTED) (SPOT :X 1)) 30 T) (A 3 NIL) (((COUNTED) B) 33 T) (A 26 T) (A 27 T) (B 21 NIL) (NONE 0 NIL)"
      " (COUNTED) 0)" },
    /* a reader that only sees whether a text is all there knows what a #+ or a #- comes to as READ does, so
       the form behind one that is left out is seen to stop short before anything of it is evaluated; and when
       it cannot know, the text is read all the same */
    { "(let ((n 0)) (defun counted () (setq n (+ n 1)))"
      " (list (handler-case (read-from-string \"#-clara 1 (a #.(counted)\") (end-of-file () n))"
      " (read-from-string \"'#+#.(cl:progn (clara.self-test::counted) (cl:and :none :clara)) a\") n))",
      "(0 'A 1)" },
    /* unwind-protect */
    { "(let ((log nil)) (list (unwind-protect 1 (push 'cleaned log)) log))", "(1 (CLEANED))" },
    { "(multiple-value-list (unwind-protect (values 1 2) (values 3 4)))", "(1 2)" },
    { "(let ((log nil)) (list (block b (unwind-protect (return-from b 1) (push 'cleaned log))) log))",
      "(1 (CLEANED))" },
    { "(multiple-value-list (catch 'c (unwind-protect (throw 'c (values 1 2)) (values 3 4))))", "(1 2)" },
    { "(let ((n 0)) (tagbody (unwind-protect (go out) (setq n (+ n 1))) out) n)", "1" },
    { "(block b (unwind-protect (return-from b 1) (return-from b 2)))", "2" },
    { "(let ((log nil)) (list (handler-case (unwind-protect (error \"oops\") (push 'cleaned log)) (error () 'handled))"
      " log))",
      "(HANDLED (CLEANED))" },
    { "(let ((log nil)) (handler-case (unwind-protect (/ 1 0) (push 1 log) (car 5)) (type-error () (list 'second log))))",
      "(SECOND (1))" },
    { "(let ((log nil)) (list (handler-case (let ((*level* 9)) (unwind-protect (error \"x\") (push *level* log)))"
      " (error () *level*)) log))",
      "(6 (9))" },
    { "(handler-case (unwind-protect (error \"~A\" (list 1 2)) (list 3)) (error (c) (format nil \"~A\" c)))",
      "\"(1 2)\"" },
    { "(defvar *log* nil) (unwind-protect (error \"to the top\") (push 'cleaned *log*))", "error: to the top" },
    { "*log*", "(CLEANED)" },
    /* the collector, in the middle of things: what is held only by the evaluator has to come through */
    { "(let ((keep (list 1 2 3))) (cl::%collect) keep)", "(1 2 3)" },
    { "(let ((f (let ((n 10)) (lambda () (setq n (+ n 1)))))) (cl::%collect) (funcall f) (cl::%collect) (funcall f))",
      "12" },
    { "(list (list 1 2) (progn (cl::%collect) (list 3)) (list 4))", "((1 2) (3) (4))" },
    { "(progn (setq *level* (list 'old)) (let ((*level* 1)) (cl::%collect)) (prog1 *level* (setq *level* 6)))",
      "(OLD)" },
    { "(multiple-value-list (multiple-value-prog1 (values (list 1) (list 2)) (cl::%collect)))", "((1) (2))" },
    { "(multiple-value-list (catch 'c (unwind-protect (throw 'c (values (list 1) (list 2))) (cl::%collect))))",
      "((1) (2))" },
    { "(handler-case (unwind-protect (error 'low-fuel :left (list 1 2)) (cl::%collect)) (low-fuel (c) (fuel-left c)))",
      "(1 2)" },
    { "(handler-case (unwind-protect (error 'low-fuel :left (list 1 2)) (ignore-errors (car 5)) (cl::%collect))"
      " (low-fuel (c) (fuel-left c)))",
      "(1 2)" },
    { "(defun redefined () (defun redefined () 'new) (cl::%collect) 'old) (list (funcall 'redefined) (redefined))",
      "(OLD NEW)" },
    { "(defmacro split (&optional ((c &optional (e (progn (cl::%collect) 'e)) &rest d) (list 1))) `'(,c ,e ,d)) (split)",
      "(1 E NIL)" },
    { "(let ((v (make-array 3 :initial-element (list 'x)))) (cl::%collect) (let ((s (make-point :x v))) (cl::%collect)"
      " (point-x s)))",
      "#((X) (X) (X))" },
    { "(let ((l nil)) (dotimes (i 600) (push (list i (format nil \"~D\" i)) l)) (cl::%collect)"
      " (list (length l) (car l) (car (last l))))",
      "(600 (599 \"599\") (0 \"0\"))" },
    /* where the exit of a STORAGE-CONDITION ends, the collector runs and frees what the exit let go of
     * (issue #491): no safe point is between the clause and the count here, least of all in compiled code */
    { "(let ((before (nth-value 2 (cl::%room)))) (handler-case (make-array 4000000000) (storage-condition () nil))"
      " (< before (nth-value 2 (cl::%room))))",
      "T" },
    /* the same when the condition comes out at the top level in C, which no REPL is in front of here */
    { "(setq *level* (nth-value 2 (cl::%room))) (make-array 4000000000)",
      "error: the heap is full: there is no room for an object that large" },
    { "(prog1 (< *level* (nth-value 2 (cl::%room))) (setq *level* 6))", "T" },
    /* between two forms a REPL collects when the forms made much, and not twice for the same (issue #538) */
    { "(progn (cl::%collect-between) (cl::%collect-between))", "NIL" },
    /* streams: the printer makes a string, and a stream is where it goes */
    { "(with-output-to-string (s) (write-string \"a\" s) (prin1 \"b\" s) (princ \"c\" s) (write-char #\\d s) (terpri s)"
      " (format s \"~D~A\" 1 'e))",
      "\"a\\\"b\\\"cd\n1E\"" },
    { "(let ((s (make-string-output-stream))) (list (fresh-line s) (progn (write-string \"x\" s) (fresh-line s))"
      " (fresh-line s) (get-output-stream-string s) (get-output-stream-string s)))",
      "(NIL T NIL \"x\n\" \"\")" },
    { "(with-output-to-string (*standard-output*) (print 'a) (write-line \"b\") (format t \"~S\" \"c\"))",
      "\"\nA b\n\\\"c\\\"\"" },
    { "(list (prin1-to-string \"a\") (princ-to-string \"a\") (streamp *standard-output*) (streamp 5))",
      "(\"\\\"a\\\"\" \"a\" T NIL)" },
    { "(write-string \"x\" 5)", "error: 5 is not a stream that can be written to" },
    { "(format nil 5)", "error: FORMAT wants a control string or a function to go by, and 5 is not one" },
    /* a function in the control string's place is called with the stream and the arguments; FORMATTER makes one,
     * which has nothing to call until lisp/format.lisp is loaded, so what it writes is asked where that file is */
    { "(list (format nil (lambda (stream a b) (write-string a stream) (prin1 b stream)) \"x\" 'y)"
      " (with-output-to-string (s) (prin1 (format s (lambda (stream) (write-string \"z\" stream))) s))"
      " (format nil (lambda (stream &rest all) (prin1 (length all) stream)) 1 2 3))",
      "(\"xY\" \"zNIL\" \"3\")" },
    { "(format nil 'car '(1))", "error: FORMAT wants a control string or a function to go by, and CAR is not one" },
    { "(list (functionp (formatter \"~A\")) (functionp (formatter \"\")))", "(T T)" },
    { "(formatter 5)", "error: FORMATTER wants a control string, and 5 is not one" },
    /* the two variables of the reader and the printer that are here, as a Lisp has them when it starts */
    { "(let ((*package* (find-package \"KEYWORD\")) (*read-eval* nil))"
      " (list (with-standard-io-syntax (list (package-name *package*) *read-eval* (read-from-string \"#.(+ 1 2)\")))"
      " (package-name *package*) *read-eval*))",
      "((\"COMMON-LISP-USER\" T 3) \"KEYWORD\" NIL)" },
    { "(list (with-standard-io-syntax) (multiple-value-list (with-standard-io-syntax 1 (values 2 3))))", "(NIL (2 3))" },
    /* a warning is written to *ERROR-OUTPUT* */
    { "(with-output-to-string (e) (let ((*error-output* e)) (warn \"~A is low\" 'fuel)))",
      "\"warning: FUEL is low\n\"" },
    { "(let ((s (make-string-input-stream (format nil \"one~%two~%~%four\"))))"
      " (list (read-line s) (read-line s) (read-line s) (read-line s) (read-line s nil 'end)))",
      "(\"one\" \"two\" \"\" \"four\" END)" },
    /* reading a line past the end of a string stream signals END-OF-FILE (issue #393); the kernel printer's
       report that names the stream is held by the #505 stream text below, and that the report runs the same way
       SBCL does and for every function that reaches the end is in tools/language.txt, out of the GC stress boot,
       so the text here holds only the smallest kernel-alone fact, in the smallest form (a text costs by what it
       compiles, issue #420). */
    { "(handler-case (read-line (make-string-input-stream \"\")) (end-of-file () t))", "T" },
    /* T for a stream is *TERMINAL-IO*, which *QUERY-IO* stands for, and NIL is *STANDARD-OUTPUT*, as the T of FORMAT is */
    { "(with-output-to-string (o) (let ((*terminal-io* o) (*standard-output* (make-broadcast-stream)))"
      " (write-string \"t\" t) (write-string \"q\" *query-io*) (write-string \"lost\" nil) (format t \"lost too\")))",
      "\"tq\"" },
    /* a stream gives characters and forms as well as lines, and READ takes the blank behind a form along. (The
       other texts about streams are with the compiler's, below: they ask nothing else of the evaluator.) */
    { "(with-input-from-string (s \"ab (c) d\") (list (read-char s) (peek-char nil s) (read s) (read s) (read-char s)"
      " (read-char s nil :end)))",
      "(#\\a #\\b B (C) #\\d :END)" },
    /* a question is asked on *QUERY-IO* and answered there: here that is a stream which keeps what is asked
     * and gives the lines of a list. A line that begins with a y or an n answers, in either case, and any
     * other is told what to type */
    { "(defun asking (lines function &rest arguments)"
      " (let* ((heard nil)"
      " (*query-io* (clara:make-stream :write-string (lambda (text) (setq heard (cons text heard)))"
      " :read-line (lambda () (pop lines)))))"
      " (list (apply function arguments) (cl::%join (reverse heard)))))",
      "ASKING" },
    { "(asking '(\"maybe\" \"Yes\") #'y-or-n-p \"Keep ~A?\" 'it)",
      "(T \"Keep IT? (y or n) \nPlease type \\\"y\\\" for yes or \\\"n\\\" for no.\nKeep IT? (y or n) \")" },
    /* YES-OR-NO-P wants the word, with spaces around it or without, and there need be no question. %BELL
     * is bound off so the self-test makes no sound when %SELF-TEST runs it with a bell handed over (issue #392) */
    { "(let ((cl::%bell nil)) (asking '(\" NO \") #'yes-or-no-p))", "(NIL \"(yes or no) \")" },
    /* ASSERT with places: once CONTINUE has been chosen, each of them is asked about, and the test is made again */
    { "(asking '(\"y\" \"(+ 3 4)\") (lambda () (let ((x 1))"
      " (handler-bind ((error (lambda (c) (continue c)))) (assert (> x 5) (x) \"~A is too small\" x)) x)))",
      "(7 \"The value of X is 1.\nDo you want to give it another? (y or n) \nType a form to be evaluated: \")" },
    { "(list (streamp *query-io*) (handler-case (let ((*query-io* 5)) (y-or-n-p)) (error (c) (princ-to-string c))))",
      "(T \"5 is not a stream that can be written to\")" },
    /* the reader, from Lisp */
    { "(read-from-string \"(a b) c\")", "(A B) 6" }, /* behind the blank after the form, which READ takes along */
    { "(read-from-string \"(a b) c\" t nil :preserve-whitespace t)", "(A B) 5" },
    { "(read-from-string \"(a b)  c\")", "(A B) 6" }, /* the one blank, and no more of them */
    { "(read-from-string \"(a b) c\" t nil :start 5)", "C 7" },
    { "(read-from-string \"(a b) c\" t nil :start 1 :end 4)", "A 3" },
    { "(read-from-string \"(a b) c\" t nil :start 1 :end 2)", "A 2" }, /* the blank is past the end: not taken */
    { "(read-from-string \"abc def\" nil 'none :start 3 :end 4)", "NONE 4" },
    { "(handler-case (read-from-string \"(a b) c\" nil 'none :end 4) (end-of-file () 'short))", "SHORT" },
    { "(read-from-string \"caf\xc3\xa9 b c\" t nil :start 5 :end 7)", "B 7" }, /* counted in characters */
    { "(read-from-string \"abc\" t nil :end 4)",
      "error: %READ-FROM-STRING wants a place in the string to stop reading at, not before its start, or NIL, and 4 is not"
      " one" },
    { "(read-from-string \"abc\" t nil :start 2 :end 1)",
      "error: %READ-FROM-STRING wants a place in the string to stop reading at, not before its start, or NIL, and 1 is not"
      " one" },
    { "(read-from-string \" ; nothing\" nil 'none)", "NONE 10" },
    { "(handler-case (read-from-string \"\") (end-of-file () t))", "T" },
    { "(handler-case (read-from-string \"(a b\") (end-of-file (c) (format nil \"~A\" c)))",
      "\"the text ends inside a list\"" },
    { "(handler-case (read-from-string \"caf\xc3\xa9 (a . )\" t nil :start 4) (reader-error (c) (format nil \"~A\" c)))",
      "\"no form between the dot and what follows it, at line 1, column 11\"" },
    { "(handler-case (read-from-string \"(a b\") (reader-error () 'wrong) (error () 'an-error))", "AN-ERROR" },
    { "(read-from-string \"#+clara here #-clara there\")", "HERE 13" },
    /* while *READ-SUPPRESS* is true, READ-FROM-STRING passes over a form and gives NIL and where the form ends,
       be it one that could not be read: a package that is not there, a dot too many, a structure that nobody
       defined, a vector of more items than it says, a colon too many, a #R without its number, a comma with
       no backquote around it; and nothing of it is evaluated. A #+ or a #- is still asked what it says, and
       a text that stops short is still one. The two readers of CLARA do not ask the variable, and
       WITH-STANDARD-IO-SYNTAX sets it to NIL (lisp/host/tests.lisp asks the same of the host's) */
    { "(let ((n 0)) (defun counted () (setq n (+ n 1)))"
      " (let ((*read-suppress* t))"
      " (list (multiple-value-list (read-from-string \"(a b) c\"))"
      " (multiple-value-list (read-from-string \"nosuch:name rest\"))"
      " (multiple-value-list (read-from-string"
      " \"(a . . b #.(counted) #S(no-such x 1) no:such::name #2(1 2 3) #:a:b #r1 ,d ,@e) c\"))"
      " (multiple-value-list (read-from-string \"#+clara (a) (b)\"))"
      " (multiple-value-list (read-from-string \"#-clara (a) (b)\"))"
      " (handler-case (read-from-string \"(a\") (end-of-file () 'short))"
      " (multiple-value-list (clara:read-as-written \"(a b) c\"))"
      " (multiple-value-list (clara:read-typed \"a b\" (list nil)))"
      " (with-standard-io-syntax (read-from-string \"(1 2) 3\")) n)))",
      "((NIL 6) (NIL 12) (NIL 79) (NIL 12) (NIL 15) SHORT ((A B) 6 NIL) (A 2) (1 2) 0)" },
    { "(list (subseq \"hello\" 1 3) (subseq \"hello\" 2) (subseq '(a b c d) 1 3) (subseq '(a b c) 1))",
      "(\"el\" \"llo\" (B C) (B C))" },
    { "(subseq \"abc\" 2 5)", "error: \"abc\" has no part from 2 to 5" },
    { "(handler-case (error 'clara:keyboard-interrupt) (error () 'an-error) (clara:keyboard-interrupt () 'a-break))",
      "A-BREAK" },
    /* threads: each has stacks of its own, and its own bindings of the special variables */
    { "(defvar *threads* (length (clara:all-threads))) (clara:thread-name (clara:current-thread))", "\"REPL\"" },
    { "(clara:join-thread (clara:make-thread (lambda () (+ 1 2))))", "3" },
    { "(multiple-value-list (clara:join-thread (clara:make-thread (lambda () (values 1 2)))))", "(1 2)" },
    { "(defun five () 5) (clara:join-thread (clara:make-thread 'five))", "5" },
    { "(let ((thread (clara:make-thread (lambda () 1) :name \"one\"))) (clara:join-thread thread)"
      " (list thread (clara:thread-alive-p thread) (clara:threadp thread) (clara:threadp 1)))",
      "(#<THREAD \"one\"> NIL T NIL)" },
    { "(defvar *mine* 'everybodys)"
      " (let ((*mine* 'bound)) (list (clara:join-thread (clara:make-thread (lambda () *mine*))) *mine*))",
      "(EVERYBODYS BOUND)" },
    { "(let ((*mine* 'bound)) (clara:join-thread (clara:make-thread (lambda () (setq *mine* 'set-by-a-thread)))) *mine*)",
      "BOUND" },
    { "*mine*", "SET-BY-A-THREAD" },
    { "(let* ((bound (clara:make-event)) (seen (clara:make-event))"
      " (thread (clara:make-thread (lambda () (let ((*mine* 'theirs))"
      " (clara:signal-event bound) (clara:wait-event seen) *mine*)))))"
      " (clara:wait-event bound) (let ((here *mine*)) (clara:signal-event seen) (list here (clara:join-thread thread))))",
      "(SET-BY-A-THREAD THEIRS)" },
    /* a turn ends at a tick: the thread sets the flag while this one goes round and round */
    { "(let ((flag nil)) (clara:make-thread (lambda () (setq flag 'set))) (do () (flag flag)))", "SET" },
    /* a macro call that two threads come to at once is replaced by the one that has expanded it first:
       the other evaluates what it finds there, and takes nothing from under the first, which is in the
       middle of its expansion when the collector comes by */
    { "(defmacro at-once (&body body) (clara:thread-yield) `(progn ,@body))"
      " (defun come-twice () (at-once (clara:thread-yield) (cl::%collect) 'all-of-it))"
      " (let ((a (clara:make-thread #'come-twice)) (b (clara:make-thread #'come-twice)))"
      " (list (clara:join-thread a) (clara:join-thread b)))",
      "(ALL-OF-IT ALL-OF-IT)" },
    /* locks: without one, the threads would read the same total and additions would be lost */
    { "(let ((lock (clara:make-lock \"total\")) (total 0))"
      " (mapc #'clara:join-thread (mapcar (lambda (n) (clara:make-thread (lambda () (dotimes (i 50)"
      " (clara:with-lock-held (lock) (let ((old total)) (clara:thread-yield) (setq total (+ old n))))))))"
      " '(1 2 3)))"
      " (list total lock))",
      "(300 #<LOCK \"total\">)" },
    { "(let ((lock (clara:make-lock))) (clara:acquire-lock lock)"
      " (handler-case (clara:acquire-lock lock) (error (c) (format nil \"~A\" c))))",
      "\"the thread #<THREAD \\\"REPL\\\"> holds the lock #<LOCK {...}> already\"" },
    { "(clara:release-lock (clara:make-lock \"spare\"))",
      "error: the thread #<THREAD \"REPL\"> does not hold the lock #<LOCK \"spare\">" },
    /* events */
    { "(let ((e (clara:make-event \"e\"))) (clara:signal-event e 2)"
      " (list (clara:wait-event e) (clara:wait-event e) (clara:wait-event e 0) e))",
      "(T T NIL #<EVENT \"e\">)" },
    { "(clara:wait-event (clara:make-event) 20)", "NIL" },
    { "(let* ((go (clara:make-event))"
      " (threads (mapcar (lambda (n) (clara:make-thread (lambda () (clara:wait-event go) n))) '(1 2 3))))"
      " (clara:signal-event go 3) (mapcar #'clara:join-thread threads))",
      "(1 2 3)" },
    /* what a thread holds comes through a collection that another thread makes */
    { "(let* ((ready (clara:make-event)) (go (clara:make-event))"
      " (thread (clara:make-thread (lambda () (let ((kept (list 'a (list 'b))))"
      " (clara:signal-event ready) (clara:wait-event go) kept)))))"
      " (clara:wait-event ready) (cl::%collect) (dotimes (i 100) (list i)) (cl::%collect)"
      " (clara:signal-event go) (clara:join-thread thread))",
      "(A (B))" },
    { "(let ((thread (clara:make-thread (lambda () (let ((kept (list 1 2 3))) (clara:thread-yield) (cl::%collect) kept)))))"
      " (cl::%collect) (clara:join-thread thread))",
      "(1 2 3)" },
    /* a thread that fails, and threads that are stopped: computing, and waiting */
    { "(clara:join-thread (clara:make-thread (lambda () (handler-case (car 5) (error (c) (format nil \"~A\" c))))))",
      "\"CAR wants a list, and 5 is not one\"" },
    { "(let* ((started (clara:make-event)) (log nil)"
      " (thread (clara:make-thread (lambda () (unwind-protect (progn (clara:signal-event started) (loop))"
      " (push 'cleaned log))) :name \"spinner\")))"
      " (clara:wait-event started) (clara:destroy-thread thread)"
      " (list (handler-case (clara:join-thread thread) (error (c) (format nil \"~A\" c))) log"
      " (clara:thread-alive-p thread)))",
      "(\"the thread #<THREAD \\\"spinner\\\"> was stopped\" (CLEANED) NIL)" },
    { "(let* ((never (clara:make-event)) (waiting (clara:make-event))"
      " (thread (clara:make-thread (lambda () (clara:signal-event waiting)"
      " (handler-case (clara:wait-event never) (serious-condition () 'handled))))))"
      " (clara:wait-event waiting) (clara:thread-yield) (clara:destroy-thread thread)"
      " (handler-case (clara:join-thread thread) (error () 'stopped)))",
      "STOPPED" },
    { "(clara:destroy-thread (clara:current-thread))",
      "error: the thread #<THREAD \"REPL\"> reads from the console, and cannot be stopped" },
    { "(clara:join-thread (clara:current-thread))",
      "error: the thread #<THREAD \"REPL\"> cannot wait for itself to finish" },
    { "(clara:join-thread 5)", "error: CLARA:JOIN-THREAD wants a thread, and 5 is not one" },
    /* values that leave a loop, through its TAGBODY, are all still there */
    { "(list (multiple-value-list (dolist (x '(1 2)) (return (values x 'two))))"
      " (multiple-value-list (loop (return (values 1 2 3))))"
      " (multiple-value-list (dotimes (i 3) (when (= i 1) (return (values i 'one))))))",
      "((1 TWO) (1 2 3) (1 ONE))" },
    /* Ctrl-C for one thread: computing, waiting, and the thread itself; it is no error, and can be handled */
    { "(let* ((started (clara:make-event))"
      " (thread (clara:make-thread (lambda () (handler-case (progn (clara:signal-event started) (loop))"
      " (clara:keyboard-interrupt (c) (format nil \"~A\" c)))))))"
      " (clara:wait-event started)"
      " (list (clara:interrupt-thread thread) (clara:join-thread thread) (clara:interrupt-thread thread)))",
      "(T \"interrupted from the keyboard\" NIL)" },
    { "(let* ((never (clara:make-event)) (waiting (clara:make-event))"
      " (thread (clara:make-thread (lambda () (clara:signal-event waiting)"
      " (handler-case (clara:wait-event never) (error () 'an-error) (clara:keyboard-interrupt () 'interrupted))))))"
      " (clara:wait-event waiting) (clara:thread-yield) (clara:interrupt-thread thread) (clara:join-thread thread))",
      "INTERRUPTED" },
    { "(handler-case (progn (clara:interrupt-thread (clara:current-thread)) (identity 1) 'went-on)"
      " (clara:keyboard-interrupt () 'interrupted))",
      "INTERRUPTED" },
    { "(clara:interrupt-thread 5)", "error: CLARA:INTERRUPT-THREAD wants a thread, and 5 is not one" },
    /* a cleanup is not cut short: a thread that is interrupted or told to stop in the middle of one finishes it first */
    { "(let ((log nil))"
      " (handler-case (progn (unwind-protect nil (clara:interrupt-thread (clara:current-thread)) (identity 1)"
      " (setq log 'cleaned)) (identity 2) 'went-on)"
      " (clara:keyboard-interrupt () (list 'interrupted log))))",
      "(INTERRUPTED CLEANED)" },
    { "(let* ((cleaning (clara:make-event)) (go (clara:make-event)) (log nil)"
      " (thread (clara:make-thread (lambda () (unwind-protect nil (clara:signal-event cleaning) (clara:wait-event go)"
      " (identity 1) (push 'cleaned log)) (identity 2) 'went-on))))"
      " (clara:wait-event cleaning) (clara:destroy-thread thread) (clara:thread-yield) (clara:signal-event go)"
      " (list (handler-case (clara:join-thread thread) (error () 'stopped)) log))",
      "(STOPPED (CLEANED))" },
    { "(list (lisp-implementation-type) (lisp-implementation-version))", "(\"ClaraOS\" \"" CLARA_VERSION "\")" },
    { "(list (sleep 0) (- (length (clara:all-threads)) *threads*))", "(NIL 0)" }, /* the drivers have threads too */
    /* memory by its address, in page frames that are nobody else's */
    { "(defvar *page* (clara.unsafe:allocate-memory 2))"
      " (list (integerp *page*) (mod *page* 4096) (clara.unsafe:memory-64 *page*))",
      "(T 0 0)" },
    { "(progn (setf (clara.unsafe:memory-32 *page*) #x12345678) (list (clara.unsafe:memory-8 *page*)"
      " (clara.unsafe:memory-16 *page*) (clara.unsafe:memory-8 (+ *page* 3)) (clara.unsafe:memory-64 *page*)))",
      "(120 22136 18 305419896)" },
    { "(progn (setf (clara.unsafe:memory-8 (+ *page* 8)) -1 (clara.unsafe:memory-16 (+ *page* 10)) #xffff)"
      " (clara.unsafe:memory-32 (+ *page* 8)))",
      "4294902015" },
    /* a word of 64 bits is an integer of up to 64 bits, a bignum from 2^62 on; one below zero is written as
       its two's complement, and one of more bits is refused */
    { "(progn (setf (clara.unsafe:memory-64 (+ *page* 16)) -1 (clara.unsafe:memory-64 (+ *page* 24)) (ash 1 63)"
      " (clara.unsafe:memory-64 (+ *page* 32)) (- (ash 1 63)) (clara.unsafe:memory-64 (+ *page* 40)) (1- (ash 1 64)))"
      " (mapcar (lambda (at) (clara.unsafe:memory-64 (+ *page* at))) '(16 24 32 40)))",
      "(18446744073709551615 9223372036854775808 9223372036854775808 18446744073709551615)" },
    { "(setf (clara.unsafe:memory-64 (+ *page* 16)) (ash 1 64))",
      "error: 18446744073709551616 is not an integer that fits in 64 bits" },
    { "(setf (clara.unsafe:memory-64 (+ *page* 16)) (- -1 (ash 1 63)))",
      "error: -9223372036854775809 is not an integer that fits in 64 bits" },
    { "(clara.unsafe:memory-64 (ash 1 62))",
      "error: CLARA.UNSAFE:MEMORY-64 wants an address, a count or a port of 62 bits at the most, and"
      " 4611686018427387904 is not one" },
    { "(progn (clara.unsafe:fill-memory-32 *page* 1024 #xabcd) (list (clara.unsafe:memory-32 *page*)"
      " (clara.unsafe:memory-32 (+ *page* 4092)) (clara.unsafe:memory-32 (+ *page* 4096))))",
      "(43981 43981 0)" },
    { "(progn (dotimes (i 8) (setf (clara.unsafe:memory-8 (+ *page* 4096 i)) (1+ i)))"
      " (clara.unsafe:copy-memory (+ *page* 4098) (+ *page* 4096) 6) (clara.unsafe:memory-64 (+ *page* 4096)))",
      "433757350076154369" },
    { "(progn (clara.unsafe:copy-memory (+ *page* 4096) (+ *page* 4098) 6) (clara.unsafe:memory-64 (+ *page* 4096)))",
      "433759557723030017" },
    { "(progn (clara.unsafe:copy-memory *page* (+ *page* 4096) 4096)"
      " (list (clara.unsafe:memory-64 *page*) (clara.unsafe:memory-32 (+ *page* 8))))",
      "(433759557723030017 0)" },
    { "(progn (clara.unsafe:expand-bits-32 *page* 16 (vector #b1010 #b0110) 0 2 4 9 1)"
      " (mapcar (lambda (at) (clara.unsafe:memory-32 (+ *page* at))) '(0 4 8 12 16 20 24 28)))",
      "(9 1 9 1 1 9 9 1)" },
    /* a bit that is not set leaves its pixel as it was, a bit that is set does, and the lowest bit is passed over */
    { "(progn (clara.unsafe:fill-memory-32 *page* 8 5)"
      " (clara.unsafe:expand-bits-32 *page* 16 (vector #b1010 #b0110) 0 2 3 9 nil 1)"
      " (mapcar (lambda (at) (clara.unsafe:memory-32 (+ *page* at))) '(0 4 8 12 16 20 24 28)))",
      "(9 5 9 5 5 9 9 5)" },
    { "(progn (clara.unsafe:expand-bits-32 *page* 16 (vector #b1010 #b0110) 0 2 4 nil 1)"
      " (mapcar (lambda (at) (clara.unsafe:memory-32 (+ *page* at))) '(0 4 8 12 16 20 24 28)))",
      "(9 1 9 1 1 9 9 1)" },
    /* rectangles of pixels: rows of four here, 16 bytes from one to the next */
    { "(progn (clara.unsafe:fill-memory-32 *page* 2048 0) (clara.unsafe:fill-rectangle-32 (+ *page* 20) 16 2 3 7)"
      " (mapcar (lambda (at) (clara.unsafe:memory-32 (+ *page* at))) '(16 20 24 28 32 36 40 52 56 60 64 68)))",
      "(0 7 7 0 0 7 7 7 7 0 0 0)" },
    { "(progn (dotimes (i 16) (setf (clara.unsafe:memory-32 (+ *page* (* 4 i))) i))"
      " (clara.unsafe:copy-rectangle-32 (+ *page* 20) 16 *page* 16 2 2)" /* down and to the right, over itself */
      " (mapcar (lambda (i) (clara.unsafe:memory-32 (+ *page* (* 4 i)))) '(0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15)))",
      "(0 1 2 3 4 0 1 7 8 4 5 11 12 13 14 15)" },
    { "(progn (clara.unsafe:copy-rectangle-32 *page* 16 (+ *page* 20) 16 2 2)" /* and back up */
      " (mapcar (lambda (i) (clara.unsafe:memory-32 (+ *page* (* 4 i)))) '(0 1 2 3 4 5 6 7 8 9 10 11)))",
      "(0 1 2 3 4 5 1 7 8 4 5 11)" },
    { "(progn (clara.unsafe:copy-rectangle-32 (+ *page* 4) 16 *page* 16 3 1)" /* along a row, to the right and back */
      " (clara.unsafe:copy-rectangle-32 (+ *page* 16) 16 (+ *page* 20) 16 3 1)"
      " (mapcar (lambda (i) (clara.unsafe:memory-32 (+ *page* (* 4 i)))) '(0 1 2 3 4 5 6 7)))",
      "(0 0 1 2 5 1 7 7)" },
    { "(progn (clara.unsafe:copy-rectangle-32 (+ *page* 4096) 8 (+ *page* 36) 16 2 2)" /* into rows of another length */
      " (mapcar (lambda (at) (clara.unsafe:memory-32 (+ *page* 4096 at))) '(0 4 8 12 16)))",
      "(4 5 13 14 0)" },
    /* a colour laid over pixels by their shades: none of it, all of it, and what lies between, to the nearest;
     * the fourth pixel of each row is no part of the rectangle */
    { "(progn (clara.unsafe:fill-memory-32 *page* 8 #x102030)"
      " (clara.unsafe:blend-shades-32 *page* 16 (vector 0 255 128 64 1 254 0 9) 0 4 2 3 #xf0e0d0 #xff0000 #xff00 #xff)"
      " (mapcar (lambda (at) (clara.unsafe:memory-32 (+ *page* at))) '(0 4 8 12 16 20 24 28)))",
      "(1056816 15786192 8421504 1056816 1122609 15720399 1056816 1056816)" },
    /* parts of a pixel that are no bytes, bits of it that are no part of a colour, which stay, and shades from the second on */
    { "(progn (clara.unsafe:fill-memory-32 *page* 4 #xabcd1234)"
      " (clara.unsafe:blend-shades-32 *page* 16 (vector 7 255 128 64 1) 1 0 1 4 #xffff #xf800 #x07e0 #x001f)"
      " (mapcar (lambda (at) (clara.unsafe:memory-32 (+ *page* at))) '(0 4 8 12)))",
      "(2882404351 2882374938 2882358199 2882343476)" },
    { "(clara.unsafe:blend-shades-32 *page* 16 (vector 0 256) 0 2 1 2 0 255 0 0)",
      "error: 256 is not a shade: an integer from 0 to 255" },
    { "(clara.unsafe:blend-shades-32 *page* 16 (vector 0 0 0) 0 2 2 2 0 255 0 0)",
      "error: the vector has 3 shades, not 2 rows of 2 from 0 on" },
    { "(handler-case (clara.unsafe:blend-shades-32 4096 16 (vector 1) 0 1 1 1 0 255 0 0) (error () 'nothing-there))",
      "NOTHING-THERE" },
    { "(clara.unsafe:fill-rectangle-32 *page* 8 3 1 0)",
      "error: 1 rows of 3 pixels, 8 bytes from one row to the next, are not a rectangle of 32-bit pixels" },
    { "(clara.unsafe:fill-rectangle-32 4096 16 4 1 0)", "error: nothing is mapped at #x1000" },
    { "(handler-case (clara.unsafe:copy-rectangle-32 *page* 16 4096 16 4 2) (error () 'nothing-there))", "NOTHING-THERE" },
    /* a rectangle that begins in memory and whose rows, 16 MiB apart, go on for a tebibyte: past the end of it */
    { "(handler-case (clara.unsafe:fill-rectangle-32 *page* #x1000000 1 65536 0) (error () 'off-the-end))", "OFF-THE-END" },
    { "(handler-case (clara.unsafe:copy-rectangle-32 *page* 16 *page* #x1000000 1 65536) (error () 'off-the-end))",
      "OFF-THE-END" },
    { "(clara.unsafe:memory-8 0)", "error: nothing is mapped at #x0" },
    { "(clara.unsafe:memory-8 -1)", "error: CLARA.UNSAFE:MEMORY-8 wants an integer that is not negative, and -1 is not one" },
    { "(setf (clara.unsafe:memory-8 *page*) 256)", "error: 256 is not an integer that fits in 8 bits" },
    { "(handler-case (clara.unsafe:memory-32 (+ *page* 2)) (error () 'not-a-multiple-of-four))",
      "NOT-A-MULTIPLE-OF-FOUR" },
    { "(clara.unsafe:free-memory *page* 2)", "NIL" },
    /* an interrupt is an event that a thread waits for */
    { "(let ((tick (clara.unsafe:interrupt-event :timer)) (before (get-internal-real-time)))"
      " (dotimes (i 3) (clara:wait-event tick))"
      " (list tick (>= (- (get-internal-real-time) before) 2) internal-time-units-per-second))",
      "(#<EVENT \"TIMER\"> T 100)" },
    { "(clara.unsafe:interrupt-event :nothing)",
      "error: CLARA.UNSAFE:INTERRUPT-EVENT wants a source of interrupts, :TIMER or :SERIAL, and :NOTHING is not one" },
    /* a device's registers are mapped where they are, and memory is no device */
    { "(let ((page (clara.unsafe:allocate-memory 1)))"
      " (prog1 (handler-case (clara.unsafe:map-memory page 4096) (error () 'memory)) (clara.unsafe:free-memory page 1)))",
      "MEMORY" },
    { "(clara.unsafe:map-memory 4096 4096)",
      "error: the 4096 bytes at #x1000 cannot be mapped: the kernel maps nothing below #x100000, and from"
      " #x400000000000 on the addresses are the heap's" },
    { "(handler-case (clara.unsafe:map-memory #x3ffffffff000 8192) (error () 'the-heap))", "THE-HEAP" },
    { "(clara.unsafe:map-memory #x100000 0)",
      "error: 0 bytes are not the registers of a device: there are some, and no more than 256 MiB" },
    { "(clara.unsafe:message-interrupt 65536)",
      "error: CLARA.UNSAFE:MESSAGE-INTERRUPT wants the bus, device and function of a PCI device, as one number of"
      " 16 bits, and 65536 is not one" },
    /* Ctrl-C on a keyboard is Ctrl-C */
    { "(handler-case (progn (clara.unsafe:keyboard-break) (loop)) (clara:keyboard-interrupt () 'stopped))", "STOPPED" },
    /* &WHOLE in a list inside the lambda list is that list */
    { "(destructuring-bind (&whole all a (&whole inner b c)) '(1 (2 3)) (list a inner b c all))",
      "(1 (2 3) 2 3 (1 (2 3)))" },
    /* a macro inside a function sees the variables there, and one of MACROLET the macros of the one around it */
    { "(let ((n 5)) (defmacro five-more (x) (list '+ x n))) (five-more 1)", "6" },
    { "(macrolet ((make-form (op) (list 'quote (list op 1 2)))) (macrolet ((sum () (make-form +))) (sum)))", "3" },
    { "(handler-case (macrolet ((needs-one (a) a)) (needs-one)) (program-error () 'a-program-error))",
      "A-PROGRAM-ERROR" },
    /* a macro takes its form apart, and says what is wrong with one, the same walked and compiled */
    { "(defmacro taken (&whole all (a b) &optional (c 3) &rest more) (list 'quote (list a b c more all)))"
      " (list (taken (1 2)) (taken (1 2) 4 5 6))",
      "((1 2 3 NIL (TAKEN (1 2))) (1 2 4 (5 6) (TAKEN (1 2) 4 5 6)))" },
    { "(mapcar (lambda (form) (handler-case (macroexpand-1 form) (program-error (c) (princ-to-string c))))"
      " '((taken) (taken (1)) (taken (1 2 3))))",
      "(\"#<MACRO TAKEN> got too few arguments\" \"#<MACRO TAKEN> got too few arguments\""
      " \"#<MACRO TAKEN> got too many arguments\")" },
    { "(defmacro keyed (&key a (b 2)) (list 'quote (list a b)))"
      " (list (keyed) (keyed :b 5 :a 1) (handler-case (macroexpand-1 '(keyed :c 1)) (error (c) (princ-to-string c)))"
      " (handler-case (macroexpand-1 '(keyed :a)) (error (c) (princ-to-string c))))",
      "((NIL 2) (1 5) \"#<MACRO KEYED> does not take the keyword argument :C\""
      " \"#<MACRO KEYED> got an odd number of keyword arguments\")" },
    /* the functions that compiled code has instructions for: what they give, with any number of arguments, */
    { "(defun known (a b) (car a) (list (car a) (cdr a) (cons b a) (not a) (null b) (consp a) (atom a) (eq a a)"
      " (+ b 1) (- b 1) (* b 3) (1+ b) (1- b) (< b 3) (> b 3) (<= b 2) (>= b 3) (= b 2)"
      " (aref (vector 5 6) 1) (svref (vector 7 8) 0))) (known '(1 2) 2)",
      "(1 (2) (2 1 2) NIL NIL T NIL T 3 1 6 3 1 T NIL T NIL T 6 7)" },
    { "(list (+) (+ 1) (+ 1 2 3) (- 5) (- 9 1 2) (* 2 3 4) (< 1 2 3) (= 2 2 2) (>= 3 3 1) (car nil) (cdr nil))",
      "(0 1 6 -5 6 24 T T T NIL NIL)" },
    /* as the one value of a form, whatever the form before it left behind, */
    { "(defun last-is-known (x) (floor 7 2) (car x)) (list (multiple-value-list (last-is-known '(1 2)))"
      " (multiple-value-list (progn (floor 7 2) (+ 1 2))) (multiple-value-call #'list (floor 7 2) (car '(a)) (1+ 2)))",
      "((1) (3) (3 1 A 3))" },
    /* at the ends of what an integer can be, */
    { "(list (+ 4611686018427387902 1) (- -4611686018427387903 1) (* 2305843009213693951 2) (* -4611686018427387904 1)"
      " (1+ 4611686018427387902) (1- -4611686018427387903) (< -4611686018427387904 4611686018427387903))",
      "(4611686018427387903 -4611686018427387904 4611686018427387902 -4611686018427387904 4611686018427387903"
      " -4611686018427387904 T)" },
    /* and past them, where the integer is an object in the heap: the instruction sees that the two words do not
       add up to a word, and the function is asked */
    { "(mapcar #'funcall"
      " (list (lambda () (+ 4611686018427387903 1)) (lambda () (- -4611686018427387904 1))"
      " (lambda () (* 4611686018427387903 2)) (lambda () (1+ 4611686018427387903)) (lambda () (1- -4611686018427387904))))",
      "(4611686018427387904 -4611686018427387905 9223372036854775806 4611686018427387904 -4611686018427387905)" },
    /* with arguments that they do not take, in the words of the function, */
    { "(mapcar (lambda (f) (handler-case (funcall f) (error (c) (princ-to-string c))))"
      " (list (lambda () (cdr 5)) (lambda () (+ 1 'a)) (lambda () (- 'a 1)) (lambda () (* nil 1)) (lambda () (< 'a 1))"
      " (lambda () (>= 1 \"2\")) (lambda () (= 1 'a)) (lambda () (1+ nil)) (lambda () (1- 'a))))",
      "(\"CDR wants a list, and 5 is not one\" \"+ wants a number, and A is not one\""
      " \"- wants a number, and A is not one\" \"* wants a number, and NIL is not one\""
      " \"< wants a real number, and A is not one\" \">= wants a real number, and \\\"2\\\" is not one\""
      " \"= wants a number, and A is not one\" \"1+ wants a number, and NIL is not one\""
      " \"1- wants a number, and A is not one\")" },
    { "(mapcar (lambda (f) (handler-case (funcall f) (error (c) (princ-to-string c))))"
      " (list (lambda () (aref 5 0)) (lambda () (svref (vector 1) 3)) (lambda () (aref (vector 1) -1))"
      " (lambda () (aref \"abc\" 1)) (lambda () (svref (vector 1 2) 'a)) (lambda () (aref (vector 1 2) 2))"
      " (lambda () (svref (vector 1 2) 1))))",
      "(\"AREF wants a vector, and 5 is not one\""
      " \"SVREF wants an index that is inside what it is given, and 3 is not one\""
      " \"AREF wants an index that is inside what it is given, and -1 is not one\" #\\b"
      " \"SVREF wants an index that is inside what it is given, and A is not one\""
      " \"AREF wants an index that is inside what it is given, and 2 is not one\" 2)" },
    /* the variables of a call begin as NIL, whatever lay there before. Here it is what a call that is over
       left behind, a list that has been freed since, and the collector comes by before the variables
       have their values: it would follow the old words into memory that holds no object any more */
    { "(defun leaves-lists () (list (list 1 2 3) 4) nil)"
      " (defun has-variables () (let ((a (progn (cl::%collect) 1)) (b 2)) (list a b)))"
      " (defun over-old-words () (leaves-lists) (cl::%collect) (has-variables))"
      " (list (over-old-words) (over-old-words))",
      "((1 2) (1 2))" },
    /* a character is a small number to whoever forgets to ask what it is: small enough to pass for a place
       in a vector as long as this one */
    { "(let ((v (make-array 20000))) (list (svref v 19999) (handler-case (svref v #\\a) (error (c) (princ-to-string c)))"
      " (handler-case (aref v #\\a) (error () 'refused))))",
      "(0 \"SVREF wants an index that is inside what it is given, and #\\\\a is not one\" REFUSED)" },
    /* in the middle of a form, where what the function gave is one of several things on the stack, */
    { "(let ((s \"abc\") (v (vector 1 2))) (list (aref s 0) (aref v 1) (aref s 1) (+ 1 2 3) (aref s 2) (svref v 0)))",
      "(#\\a 2 #\\b 6 #\\c 1)" },
    /* and under their names, when the name means something else where the form stands */
    { "(list (flet ((car (x) (list 'mine x))) (car 5)) (macrolet ((cdr (x) (list 'quote x))) (cdr (a b)))"
      " (funcall #'car '(1)) (apply '+ '(1 2)))",
      "((MINE 5) (A B) 1 3)" },
    /* What came with a program that trains a small language model (Julio's issue #280): the pieces of the
       language that it uses and that were not here. */
    /* PUSHNEW and ADJOIN put a thing into a list that has not got it, by a test and by what a key makes of
       each */
    { "(let ((l (list 1)) (v (vector nil))) (pushnew 2 l) (pushnew 1 l) (pushnew \"a\" l :test #'equal)"
      " (pushnew \"a\" l :test #'equal) (pushnew 3 (aref v 0)) (list l v (adjoin 1 l) (adjoin '(9) '((9)) :key"
      " #'car) (adjoin 0 nil)))",
      "((\"a\" 2 1) #((3)) (\"a\" 2 1) ((9)) (0))" },
    /* ROTATEF, SHIFTF and PSETF: every place is read before any is written, and what leads to a place is
       worked out once */
    { "(let ((a 1) (b 2) (i 0) (v (vector 1 2 3))) (rotatef a b) (rotatef (aref v (incf i)) (aref v (incf i)))"
      " (list a b i v (shiftf a b 9) (psetf a b b a) a b (rotatef)))",
      "(2 1 2 #(1 3 2) 2 NIL 9 1 NIL)" },
    /* REDUCE of a part, of what a key makes of each element, and from the end */
    { "(list (reduce #'max '((1) (5) (3)) :key #'car) (reduce #'- '(1 2 3) :from-end t) (reduce #'+ #(1 2 3 4)"
      " :start 1 :end 3) (reduce #'list \"abcd\" :start 1 :from-end t :initial-value 0) (reduce #'+ '(1 2)"
      " :start 2) (handler-case (reduce #'+ '(1 2) :end 3) (error (c) (princ-to-string c))))",
      "(5 2 5 (#\\b (#\\c (#\\d 0))) 0 \"(1 2) has no part from 0 to 3\")" },
    /* MAP makes a sequence of the kind it is told, as far as the shortest goes, and MAP-INTO fills one that is
       there */
    { "(list (map 'list #'+ '(1 2) #(10 20 30)) (map 'vector #'1+ '(1 2)) (map 'string #'char-upcase \"ab\")"
      " (map nil #'list '(1)) (map-into (list 0 0 0) #'1+ #(1 2)) (map-into (vector 0 0) #'list \"abc\")"
      " (handler-case (map 'fixnum #'1+ '(1)) (error (c) (princ-to-string c))))",
      "((11 22) #(2 3) \"AB\" NIL (2 3 0) #((#\\a) (#\\b)) \"MAP makes a list, a vector or a string, and the"
      " type FIXNUM names none of them\")" },
    /* DECLAIM and PROCLAIM: SPECIAL makes a variable special, with no value, and the other declarations are
       passed over */
    { "(progn (declaim (optimize (speed 3)) (special *declaimed*) (ftype function f)) (proclaim '(inline f))"
      " (list (boundp '*declaimed*) (clara:variable-kind '*declaimed*) (let ((*declaimed* 1)) (symbol-value"
      " '*declaimed*))))",
      "(NIL :SPECIAL 1)" },
    /* a declaration that nobody knows (issue #623): the evaluator says so one time for a name, as the compiler
       does, once lisp/clos.lisp has said which names are types, and until then nothing is said. The name goes
       when the text ends, so that the next time is the first time again (%SELF-TEST, from the prompt). */
    { "(let ((seen 0)) (handler-bind ((style-warning (lambda (c) (setq seen (+ seen 1)) (muffle-warning c))))"
      " (dotimes (i 2) (let ((x i)) (declare (sloth-623 x)) x))) (unintern 'sloth-623)"
      " (= seen (if (fboundp 'cl::%type-name-p) 1 0)))",
      "T" },
    /* a name is filled in from another: the directory, and what follows the last point, when it has none of
       its own. (The rest of MERGE-PATHNAMES is among the compiled texts, where a pathname's many calls cost the
       GC stress boot nothing.) */
    { "(list (merge-pathnames \"names\" \"/home/microgpt.lisp\") *load-pathname* *load-truename*)",
      "(#P\"/home/names.lisp\" NIL NIL)" },
    /* hash tables: a key is found again by the table's test, and with it whether it was there */
    { "(let ((h (make-hash-table :test 'equal))) (setf (gethash \"wte\" h) 1 (gethash '(1 2) h) 2) (list"
      " (multiple-value-list (gethash \"wte\" h)) (gethash (list 1 2) h) (multiple-value-list (gethash \"WTE\""
      " h)) (gethash 5 h :no) (hash-table-count h) (hash-table-test h) (hash-table-p h) (hash-table-p 5)))",
      "((1 T) 2 (NIL NIL) :NO 2 EQUAL T NIL)" },
    /* a table grows, loses keys and keeps the rest, with the collector at work between */
    { "(let ((h (make-hash-table)) (sum 0)) (dotimes (i 80) (setf (gethash i h) (list i))) (dotimes (i 40)"
      " (remhash (* 2 i) h)) (cl::%collect) (maphash (lambda (k v) (setq sum (+ sum k (car v)))) h) (list"
      " (hash-table-count h) sum (gethash 2 h) (gethash 3 h) (remhash 3 h) (remhash 3 h) (eq h (clrhash h))"
      " (hash-table-count h)))",
      "(40 3200 NIL (3) T NIL T 0)" },
    /* the four tests: EQ and EQL know an object, EQUAL what it is made of, EQUALP that without the case of
       letters and the kinds of numbers */
    { "(let ((p (make-hash-table :test 'equalp)) (e (make-hash-table :test 'eq)) (l (make-hash-table)) (k"
      " (list 1))) (setf (gethash \"Abc\" p) 1 (gethash 1 p) 2 (gethash #(1 2) p) 3 (gethash k e) 4 (gethash"
      " 1.5d0 l) 5 (gethash \"a\" l) 6) (list (gethash \"aBC\" p) (gethash 1.0 p) (gethash (vector 1.0 2) p)"
      " (gethash k e) (gethash (list 1) e) (gethash 1.5d0 l) (gethash \"a\" l)))",
      "(1 2 3 4 NIL 5 NIL)" },
    /* a place in a table is a place like another, and a table is gone through pair by pair */
    { "(let ((h (make-hash-table)) (seen nil)) (incf (gethash 'a h 0)) (incf (gethash 'a h 0)) (push 1"
      " (gethash 'b h)) (with-hash-table-iterator (next h) (loop (multiple-value-bind (more k v) (next)"
      " (unless more (return)) (push (list k v) seen)))) (sort seen (lambda (x y) (string< (car x) (car y)))))",
      "((A 2) (B (1)))" },
    /* how a table is written, and what is no test and no table */
    { "(list (subseq (prin1-to-string (make-hash-table :test 'equal)) 0 35) (handler-case (make-hash-table"
      " :test 'string=) (error (c) (princ-to-string c))) (handler-case (gethash 1 5) (error (c)"
      " (princ-to-string c))))",
      "(\"#<HASH-TABLE :TEST EQUAL :COUNT 0 {\" \"the keys of a hash table are told apart by EQ, EQL, EQUAL or"
      " EQUALP, and not by STRING=\" \"GETHASH wants a hash table, and 5 is not one\")" },
    /* EQUALP, and SXHASH, which gives two things that are EQUAL the same number */
    { "(list (equalp '(1 \"a\" #(2 #\\b)) (list 1.0 \"A\" (vector 2 #\\B))) (equalp \"ab\" \"abc\") (equalp 1"
      " 'a) (equalp #(1) '(1)) (= (sxhash \"wte\") (sxhash (concatenate 'string \"w\" \"te\"))) (= (sxhash '(1"
      " \"a\" 2.5d0)) (sxhash (list 1 \"a\" 2.5d0))) (integerp (sxhash 'a)))",
      "(T NIL NIL NIL T T T)" },
    /* a vector with a fill pointer is as long as that says, and grows when it is full and may */
    { "(let ((v (make-array 2 :fill-pointer 0 :adjustable t))) (dotimes (i 40) (vector-push-extend (list i)"
      " v)) (cl::%collect) (list (length v) (aref v 39) (fill-pointer v) (vector-pop v) (length v)"
      " (array-has-fill-pointer-p v) (adjustable-array-p v) (vectorp v) (adjustable-array-p (vector))))",
      "(40 (39) 40 (39) 39 T T T NIL)" },
    /* what is past the fill pointer is there and is not counted; the functions on sequences go as far as it */
    { "(let ((v (make-array 3 :fill-pointer 1))) (list (vector-push 'a v) (vector-push 'b v) (vector-push 'c"
      " v) v (setf (fill-pointer v) 2) v (aref v 2) (reverse v) (reduce #'list v) (position 'a v) (equalp v"
      " #(0 a))))",
      "(1 2 NIL #(0 A) 2 #(0 A) B #(A 0) (0 A) 1 T)" },
    /* ADJUST-ARRAY gives the vector itself with another count of places; and what the vectors refuse */
    { "(let ((v (make-array 2 :initial-element 1 :adjustable t))) (list (eq v (adjust-array v 4"
      " :initial-element 9)) v (handler-case (vector-pop (make-array 2 :fill-pointer 0)) (error (c)"
      " (princ-to-string c))) (handler-case (fill-pointer (vector 1)) (error (c) (princ-to-string c)))"
      " (handler-case (make-array 3 :fill-pointer 4) (error (c) (princ-to-string c))) (handler-case"
      " (vector-push 1 (vector 1)) (error (c) (princ-to-string c)))))",
      "(T #(1 1 9 9) \"there is nothing left in #() to pop\" \"#(1) is not a vector with a fill pointer\" \"4"
      " is no fill pointer for a vector of 3 places\" \"#(1) is not a vector with a fill pointer\")" },
    /* arrays (issues #424 and #433; kernel/lisp/builtin.c has what an array is). MAKE-ARRAY takes :INITIAL-CONTENTS
       and :ELEMENT-TYPE: a type of characters makes a string, BIT a vector of bits, and any other type a vector that
       holds anything. SBCL answers each of these texts the same, and tools/language.txt holds it to them */
    { "(list (make-array 3 :initial-contents '(1 2 3)) (make-array 3 :initial-contents #(a b c)) (make-array 2"
      " :initial-contents \"ab\") (make-array 0) (make-array '(3) :initial-element 'x) (make-array 3"
      " :element-type 'character :initial-element #\\a) (make-array 2 :element-type 'bit :initial-element 1)"
      " (make-array 2 :element-type 'single-float :initial-element 0.5) (make-string 2 :initial-element #\\a"
      " :element-type 'base-char))",
      "(#(1 2 3) #(A B C) #(#\\a #\\b) #() #(X X X) \"aaa\" #*11 #(0.5 0.5) \"aa\")" },
    /* a vector with a fill pointer can grow here, whether MAKE-ARRAY was told :ADJUSTABLE or not. SBCL refuses
       this one, so no transcript holds it */
    { "(let ((v (make-array 1 :fill-pointer 0))) (vector-push-extend 'a v) (vector-push-extend 'b v) (list v"
      " (adjustable-array-p v)))",
      "(#(A B) T)" },
    /* a string with a fill pointer grows a character at a time, and the functions on strings read it as far as the
       fill pointer goes */
    { "(let ((s (make-array 0 :element-type 'character :fill-pointer 0 :adjustable t))) (vector-push-extend"
      " #\\h s) (vector-push-extend #\\i s) (list s (length s) (stringp s) (string= s \"hi\") (char s 1)"
      " (concatenate 'string s \"!\") (string-upcase s) (equal s \"hi\") (simple-string-p s) (simple-string-p"
      " \"hi\") (string< \"ha\" s) (subseq s 1) (symbol-name (make-symbol s)) (parse-integer (make-array 3"
      " :element-type 'character :fill-pointer 2 :initial-contents \"125\"))))",
      "(\"hi\" 2 T T #\\i \"hi!\" \"HI\" T NIL T 1 \"i\" \"hi\" 12)" },
    /* CHAR and AREF reach past the fill pointer, as far as the string has room */
    { "(let ((s (make-array 3 :element-type 'character :fill-pointer 1 :initial-contents \"abc\"))) (list s"
      " (aref s 2) (char s 2) (setf (char s 1) #\\x) (setf (fill-pointer s) 3) s (format nil \"~A-~S\" s s)"
      " (string-trim \"a\" s) (position #\\x s) (reverse s) (with-output-to-string (o) (write-string s o))))",
      "(\"axc\" #\\c #\\c #\\x 3 \"axc\" \"axc-\\\"axc\\\"\" \"xc\" 1 \"cxa\" \"axc\")" },
    /* an array of two dimensions: AREF and SETF take a subscript for each, and ROW-MAJOR-AREF counts the elements
       row by row. The collector runs with the array in hand */
    { "(let ((a (make-array '(2 3) :initial-element 0))) (setf (aref a 1 2) 'x (aref a 0 0) 'y) (cl::%collect)"
      " (list a (aref a 1 2) (array-dimensions a) (array-rank a) (array-total-size a) (array-dimension a 1)"
      " (arrayp a) (vectorp a) (array-in-bounds-p a 1 2) (array-in-bounds-p a 2 0) (array-row-major-index a 1 2)"
      " (row-major-aref a 5) (setf (row-major-aref a 1) 'z) a))",
      "(#2A((Y Z 0) (0 0 X)) X (2 3) 2 6 3 T NIL T NIL 5 X Z #2A((Y Z 0) (0 0 X)))" },
    /* the contents of every dimension are a sequence; an array of no dimension has one element, and one with a
       dimension of 0 has none */
    { "(list (make-array '(2 2) :initial-contents '((1 2) (3 4))) (make-array '(2 2) :initial-contents '(#(1 2)"
      " \"ab\")) (make-array nil :initial-element 7) (aref (make-array nil :initial-element 7)) (make-array '(0"
      " 2)) (make-array '(2 0)) (make-array '(2 1 2) :initial-contents '(((1 2)) ((3 4)))))",
      "(#2A((1 2) (3 4)) #2A((1 2) (#\\a #\\b)) #0A7 7 #2A() #2A(() ()) #3A(((1 2)) ((3 4))))" },
    /* what an array is: a simple vector and a simple string are arrays, a fill pointer makes neither a dimension
       shorter, and there are three kinds of element */
    { "(list (arrayp (vector)) (arrayp \"a\") (arrayp 5) (arrayp (make-array '(2 2))) (simple-vector-p (vector"
      " 1)) (simple-vector-p (make-array 2 :fill-pointer 0)) (simple-vector-p \"a\") (vectorp (make-array '(2"
      " 2))) (stringp (make-array 2 :element-type 'character :fill-pointer 1)) (array-rank \"abc\")"
      " (array-dimensions \"abc\") (array-total-size (vector 1 2)) (array-rank (make-array nil))"
      " (array-dimensions (make-array nil)) (array-element-type \"abc\") (array-element-type (make-array 2"
      " :element-type 'bit)) (array-element-type (vector 1)) (upgraded-array-element-type 'bit)"
      " (upgraded-array-element-type 'character) (upgraded-array-element-type t))",
      "(T T NIL T T NIL NIL NIL T 1 (3) 2 0 NIL CHARACTER BIT T BIT CHARACTER T)" },
    /* an array that is displaced has no elements of its own: it shares another array's from an offset on, in
       whatever shape it was given */
    { "(let* ((a (make-array 6 :initial-contents '(0 1 2 3 4 5))) (d (make-array 3 :displaced-to a"
      " :displaced-index-offset 2)) (m (make-array '(2 3) :displaced-to a))) (setf (aref d 0) 'x) (list d a"
      " (length d) (multiple-value-list (array-displacement d)) (multiple-value-list (array-displacement a))"
      " (reverse d) (position 3 d) m (aref m 1 1)))",
      "(#(X 3 4) #(0 1 X 3 4 5) 3 (#(0 1 X 3 4 5) 2) (NIL 0) #(4 3 X) 1 #2A((0 1 X) (3 4 5)) 4)" },
    { "(let* ((s (make-array 5 :element-type 'character :initial-contents \"hello\")) (d (make-array 3"
      " :element-type 'character :displaced-to s :displaced-index-offset 1))) (list d (string= d \"ell\")"
      " (stringp d) (string-upcase d) (progn (setf (char d 0) #\\a) s) (length d)))",
      "(\"all\" T T \"ELL\" \"hallo\" 3)" },
    /* a fill pointer is the length of a vector to LENGTH and to the functions on sequences, and VECTOR-PUSH stops
       where the room does */
    { "(let ((v (make-array 5 :fill-pointer 2 :initial-contents '(a b c d e)))) (list v (length v) (aref v 4)"
      " (array-dimensions v) (fill-pointer v) (setf (fill-pointer v) 4) v (array-total-size v) (reverse v)"
      " (copy-seq v) (vector-pop v) (vector-push 'z v) (vector-push 'y v) (vector-push 'w v) v"
      " (array-has-fill-pointer-p v) (array-has-fill-pointer-p (vector))))",
      "(#(A B C Z Y) 2 E (5) 2 4 #(A B C Z Y) 5 #(D C B A) #(A B C D) D 3 4 NIL #(A B C Z Y) T NIL)" },
    /* ADJUST-ARRAY changes an array that can grow where it is, and makes a new one of any other; the elements keep
       their subscripts */
    { "(let ((a (make-array '(2 2) :initial-contents '((1 2) (3 4)) :adjustable t)) (b (make-array '(2 2)"
      " :initial-contents '((1 2) (3 4))))) (list (eq a (adjust-array a '(3 3) :initial-element 0)) a"
      " (adjustable-array-p a) (adjustable-array-p b) (adjust-array b '(1 3) :initial-element 9) b (adjust-array"
      " (vector 1 2 3) 5 :initial-element 0) (adjust-array \"abc\" 2) (adjust-array (vector 1 2) 3"
      " :initial-contents '(a b c))))",
      "(T #2A((1 2 0) (3 4 0) (0 0 0)) T NIL #2A((1 2 9)) #2A((1 2) (3 4)) #(1 2 3 0 0) \"ab\" #(A B C))" },
    /* vectors of bits: #* reads one, BIT and SBIT read a bit, and two of them are EQUAL when their bits are */
    { "(list #*101 (read-from-string \"#*\") (length #*1010) (bit #*101 0) (sbit #*101 2) (aref #*101 1)"
      " (bit-vector-p #*1) (bit-vector-p #(1 0)) (simple-bit-vector-p #*1) (simple-bit-vector-p (make-array 2"
      " :element-type 'bit :fill-pointer 1)) (equal #*101 #*101) (equal #*101 #*100) (equal #*101 #(1 0 1))"
      " (equalp #*101 #(1 0 1)) (equal (make-array 3 :element-type 'bit :fill-pointer 2 :initial-contents '(1 0"
      " 1)) #*10) (let ((b (make-array '(2 2) :element-type 'bit :initial-element 0))) (setf (bit b 1 0) 1 (sbit"
      " b 0 0) 1) b))",
      "(#*101 #* 4 1 1 0 T NIL T NIL T NIL NIL T T #2A((1 0) (1 0)))" },
    /* the ten functions that combine two arrays of bits, and BIT-NOT; the last argument says where the answer goes */
    { "(list (bit-and #*1100 #*1010) (bit-ior #*1100 #*1010) (bit-xor #*1100 #*1010) (bit-eqv #*1100 #*1010)"
      " (bit-nand #*1100 #*1010) (bit-nor #*1100 #*1010) (bit-andc1 #*1100 #*1010) (bit-andc2 #*1100 #*1010)"
      " (bit-orc1 #*1100 #*1010) (bit-orc2 #*1100 #*1010) (bit-not #*1100) (let ((a (copy-seq #*1100)) (r"
      " (make-array 4 :element-type 'bit :initial-element 0))) (list (eq a (bit-and a #*1010 t)) a (eq r"
      " (bit-ior #*1100 #*1010 r)) r)))",
      "(#*1000 #*1110 #*0110 #*1001 #*0111 #*0001 #*0010 #*0100 #*1011 #*1101 #*0011 (T #*1000 T #*1110))" },
    /* a vector of bits is a sequence, and a function that makes a sequence of the kind it was given makes bits */
    { "(list (count 1 #*10110) (position 0 #*110) (reverse #*110) (subseq #*10110 1 4) (remove 1 #*10110) (sort"
      " (copy-seq #*1010) #'<) (fill (copy-seq #*000) 1) (make-sequence 'bit-vector 3) (map 'bit-vector"
      " #'identity '(1 0 1)) (replace (copy-seq #*000) #*11) (mismatch #*101 #*100))",
      "(3 2 #*011 #*011 #*00 #*0011 #*111 #*000 #*101 #*110 2)" },
    /* what an array refuses */
    { "(list (handler-case (progn (setf (bit (make-array 2 :element-type 'bit) 0) 2) :stored) (type-error (c)"
      " (type-error-datum c))) (handler-case (progn (setf (aref (make-array '(1 1) :element-type 'character) 0 0)"
      " 5) :stored) (type-error (c) (type-error-datum c))) (handler-case (make-array 2 :element-type 'bit"
      " :initial-element 5) (type-error (c) (type-error-datum c))) (handler-case (aref (make-array '(2 2)) 0)"
      " (error () :refused)) (handler-case (make-array 2 :initial-element 1 :initial-contents '(1 2)) (error ()"
      " :refused)) (handler-case (fill-pointer (vector 1)) (type-error (c) (type-error-datum c))) (handler-case"
      " (read-from-string \"#*102\") (error () :refused)))",
      "(2 5 5 :REFUSED :REFUSED #(1) :REFUSED)" },
    /* a vector of bits and a string with a fill pointer are keys of an EQUAL table by their contents; and MAP-INTO
       fills a vector past its fill pointer and then moves the fill pointer */
    { "(let ((table (make-hash-table :test 'equal)) (v (make-array 6 :initial-element 'x :fill-pointer 3)))"
      " (setf (gethash #*101 table) 'bits (gethash (make-array 2 :element-type 'character :fill-pointer 2"
      " :initial-contents \"hi\") table) 'text) (cl::%collect) (list (gethash (copy-seq #*101) table) (gethash"
      " \"hi\" table) (gethash #*100 table) (hash-table-count table) (copy-seq (map-into v #'identity '(1 2)))"
      " (fill-pointer v) (copy-seq (map-into v #'identity '(1 2 3 4 5))) (fill-pointer v)))",
      "(BITS TEXT NIL 2 #(1 2) 2 #(1 2 3 4 5) 5)" },
    /* PACKAGE-USED-BY-LIST: the packages that use a package (issue #486, its first way) */
    { "(let* ((a (make-package \"USED-TEXT\")) (b (make-package \"USER-TEXT\" :use (list a)))) (prog1 (list"
      " (mapcar #'package-name (package-used-by-list a)) (package-used-by-list b) (mapcar #'package-name"
      " (package-used-by-list \"USED-TEXT\"))) (delete-package b) (delete-package a)))",
      "((\"USER-TEXT\") NIL (\"USER-TEXT\"))" },
    /* DEFSTRUCT with options: other names for what it defines, a constructor that takes its arguments by their
       order, a slot that is only read */
    { "(progn (defstruct (dot (:conc-name d-) (:constructor new-dot (x &optional (y 2))) (:copier nil)"
      " (:predicate is-dot)) x (y 0 :read-only t)) (let ((d (new-dot 1))) (setf (d-x d) 5) (list d (is-dot d)"
      " (is-dot 5) (fboundp 'make-dot) (fboundp 'copy-dot) (fboundp 'dot-x) (handler-case (eval '(setf (d-y"
      " (new-dot 1)) 1)) (error () 'refused)))))",
      "(#S(DOT :X 5 :Y 2) T NIL NIL NIL NIL REFUSED)" },
    /* a structure that includes another has its slots first, is one of its kind too, and may begin a slot with
       another value */
    { "(progn (defstruct base (a 1) b) (defstruct (kid (:include base (a 7))) c) (let ((k (make-kid :b 2 :c"
      " 3))) (setf (base-b k) 9) (list k (base-p k) (kid-p (make-base)) (kid-a k) (base-a k) (copy-kid k)"
      " (equalp k (copy-kid k)) (handler-case (kid-c (make-base)) (error (c) (princ-to-string c))))))",
      "(#S(KID :A 7 :B 9 :C 3) T NIL 7 7 #S(KID :A 7 :B 9 :C 3) T \"#S(BASE :A 1 :B NIL) is not a structure of"
      " type KID\")" },
    /* several constructors, one of them by keywords under another name; an option that DEFSTRUCT does not know,
       and a structure to include that is not there */
    { "(progn (defstruct (two (:constructor new-two) (:constructor other-two (a &aux (b (* a 2))))) a (b 1))"
      " (list (new-two :a 0) (other-two 5) (fboundp 'make-two) (handler-case (eval '(defstruct (odd (:kind"
      " list)) a)) (error (c) (princ-to-string c))) (handler-case (eval '(defstruct (odd (:include"
      " nothing-there)) a)) (error (c) (princ-to-string c)))))",
      "(#S(TWO :A 0 :B 1) #S(TWO :A 5 :B 10) NIL \"DEFSTRUCT does not know the option (:KIND LIST)\""
      " \"DEFSTRUCT cannot include NOTHING-THERE, which is not the name of a structure\")" },
    /* the digits of a float as far as a place, rounded there, which FORMAT writes numbers with a fraction from */
    { "(list (multiple-value-list (clara:float-to-digits 1.5)) (multiple-value-list (clara:float-to-digits"
      " 2.675d0 -2)) (multiple-value-list (clara:float-to-digits 99.96 3 t)) (multiple-value-list"
      " (clara:float-to-digits 0.0 -2)) (multiple-value-list (clara:float-to-digits 1d23 -400)) (length"
      " (nth-value 1 (clara:float-to-digits 5d-324 -400))) (handler-case (clara:float-to-digits -1.0) (error"
      " () 'refused)) (handler-case (clara:float-to-digits 1.0 401) (error () 'refused)) (handler-case"
      " (clara:float-to-digits 1 2) (error () 'refused)))",
      "((1 \"15\") (1 \"267\") (2 \"9996\") (0 \"0\") (24 \"1\") 1 REFUSED REFUSED REFUSED)" },
    /* MACRO-FUNCTION gives the function that expands a macro, and SETF makes a macro of a function, which
       MACRO-FUNCTION then gives back. Nine special forms have one too, as the standard asks (issue #485) */
    { "(progn (defmacro twice-text (form) (list 'progn form form)) (let ((f (macro-function 'twice-text)) (g"
      " (lambda (form environment) (declare (ignore environment)) (list 'quote (cdr form))))) (setf"
      " (macro-function 'quoted-text) g) (list (funcall f '(twice-text (f)) nil) (functionp f)"
      " (macro-function 'car) (macro-function 'if) (eq g (macro-function 'quoted-text)) (eval"
      " '(quoted-text 1 2)) (handler-case (funcall f '(twice-text (f))) (program-error () :refused))"
      " (macroexpand-1 '(lambda (x) x)) (eval (macroexpand-1 '(multiple-value-bind (q r) (floor 7 2) (list q"
      " r)))) (mapcar (lambda (name) (functionp (macro-function name))) '(defun defmacro defvar defparameter"
      " defconstant lambda multiple-value-bind destructuring-bind handler-case)))))",
      "((PROGN (F) (F)) T NIL NIL T (1 2) :REFUSED #'(LAMBDA (X) X) (3 1) (T T T T T T T T T))" },
    /* what those nine expand to: LAMBDA to (FUNCTION ...), the others to the same form under a second name, which is
       no macro and means the same */
    { "(list (symbol-name (car (macroexpand '(defvar *v* 1)))) (symbol-package (car (macroexpand '(defun f"
      " ())))) (macro-function (car (macroexpand '(defun f ())))) (progn (eval (macroexpand-1 '(defun twin-text"
      " (x) (* 2 x)))) (funcall 'twin-text 4)) (eval (macroexpand-1 '(handler-case (error \"x\") (error ()"
      " :caught)))))",
      "(\"%DEFVAR\" #<PACKAGE \"COMMON-LISP\"> NIL 8 :CAUGHT)" },
    /* USE-PACKAGE, UNUSE-PACKAGE and PACKAGE-USE-LIST (issue #486). A name that would come to stand for two symbols
       is refused with a PACKAGE-ERROR, and so are a package that is still used and a name that finds none */
    { "(let* ((a (make-package \"BASE-TEXT\" :use nil)) (b (make-package \"LEANS-TEXT\" :use nil)) (c"
      " (make-package \"THIRD-TEXT\" :use nil))) (export (intern \"THING\" a) a) (export (intern \"THING\" c) c)"
      " (prog1 (list (package-use-list b) (use-package a b) (mapcar #'package-name (package-use-list b))"
      " (nth-value 1 (find-symbol \"THING\" b)) (handler-case (use-package c b) (package-error (e) (list"
      " (package-name (package-error-package e)) (princ-to-string e)))) (handler-case (delete-package a)"
      " (package-error (e) (package-name (package-error-package e)))) (handler-case (use-package"
      " \"NOWHERE-TEXT\" b) (package-error (e) (package-error-package e))) (unuse-package (list a c) b)"
      " (package-use-list b) (find-symbol \"THING\" b) (use-package (list \"THIRD-TEXT\") b) (mapcar"
      " #'package-name (package-used-by-list c))) (delete-package b) (delete-package a) (delete-package c)))",
      "(NIL T (\"BASE-TEXT\") :INHERITED (\"LEANS-TEXT\" \"the package LEANS-TEXT cannot use the package"
      " THIRD-TEXT: THING would name two symbols there, BASE-TEXT:THING and THIRD-TEXT:THING\") \"BASE-TEXT\""
      " \"NOWHERE-TEXT\" T NIL NIL T (\"LEANS-TEXT\"))" },
    /* the edges of those: the least integer and a remainder by -1, the bit that is the sign, a type that MAP refuses
       before it calls anything, a macro function that is none, a package that is not there for the functions in
       Lisp, a package that is used twice, a list of packages, and the one package that none uses */
    { "(list (gcd most-negative-fixnum 1) (logbitp 62 -1) (logbitp 62 1) (logbitp 61 most-positive-fixnum) (let"
      " ((n 0)) (list (handler-case (map 'fixnum (lambda (x) (setq n (1+ n)) x) '(1 2)) (type-error ()"
      " :refused)) n)) (handler-case (setf (macro-function 'bad-text) 5) (type-error (c) (list (type-error-datum"
      " c) (princ-to-string c)))) (handler-case (in-package \"NOWHERE-TEXT\") (package-error (c)"
      " (package-error-package c))) (let ((b (make-package \"TWICE-TEXT\" :use nil)) (c (make-package"
      " \"ONCE-TEXT\" :use nil))) (use-package \"COMMON-LISP\" b) (use-package (list \"COMMON-LISP\" c) b)"
      " (prog1 (list (length (package-use-list b)) (handler-case (use-package \"KEYWORD\" c) (package-error (e)"
      " (package-name (package-error-package e)))) (unuse-package (list c \"COMMON-LISP\") b) (package-use-list"
      " b)) (delete-package b) (delete-package c))))",
      "(1 T NIL T (:REFUSED 0) (5 \"a macro is expanded by a function, and 5 is not one\") \"NOWHERE-TEXT\" (2"
      " \"ONCE-TEXT\" T NIL))" },
    /* (DECLARE (SPECIAL name...)): a name that means the dynamic variable in one body, whatever is bound around it;
       a binding of the body's own form that is dynamic, of LET, of a parameter and of the default after it, of LET*,
       MULTIPLE-VALUE-BIND, DESTRUCTURING-BIND and a clause of HANDLER-CASE; LOCALLY; and the loops, where the
       declaration is about the variable of the loop, and where a tag in the body is one that GO goes to */
    { "(progn (defun depth-text () (declare (special *depth-text*)) *depth-text*) (defun bound-text (x"
      " &optional (y (symbol-value 'x))) (declare (special x)) (list x y (depth-text))) (list (let"
      " ((*depth-text* 2)) (declare (special *depth-text*)) (list (depth-text) (boundp '*depth-text*))) (boundp"
      " '*depth-text*) (let ((x 1)) (declare (special x)) (let ((x 2)) (list x (locally (declare (special x)) x)"
      " (symbol-value 'x)))) (let ((*depth-text* 0)) (declare (special *depth-text*)) (bound-text 5)) (let* ((x"
      " 1) (y (symbol-value 'x))) (declare (special x)) (setq x (+ x y)) (symbol-value 'x)) (multiple-value-bind"
      " (a b) (values 1 2) (declare (special a)) (list (symbol-value 'a) b)) (destructuring-bind (a (b)) '(1"
      " (2)) (declare (special b)) (list a (symbol-value 'b))) (handler-case (error \"x\") (error (c) (declare"
      " (special c)) (eq c (symbol-value 'c)))) (let ((i 0) (seen nil)) (declare (special i)) (flet ((i () i))"
      " (dotimes (i 2) (declare (special i)) (push (i) seen)) (dotimes (i 2) (push (i) seen)) (dolist (i '(7)"
      " seen) (declare (special i)) (push (i) seen)))) (do ((i 0 (1+ i)) (seen nil)) ((= i 2) seen) (declare"
      " (special i)) (push (symbol-value 'i) seen)) (let ((n 0)) (dolist (x '(1 2 3) n) (when (oddp x) (go"
      " skip)) (incf n 10) skip (incf n))) (let ((n 0)) (dotimes (i 4 n) (when (oddp i) (go skip)) (incf n 10)"
      " skip (incf n)))))",
      "((2 T) NIL (2 1 1) (5 5 0) 2 (1 2) (1 2) T (7 0 0 1 0) (1 0) 13 24)" },
    /* PROGV: the symbols of a list bound dynamically to the values of another, one without a value where the values
       run out, and nothing left bound afterwards; and what is refused: a constant, what is no symbol, a declaration
       of what is no variable, and a name that is a symbol macro and special in one body */
    { "(let ((names '(pa-text pb-text))) (list (progv names '(1) (list (symbol-value 'pa-text) (boundp"
      " 'pb-text))) (progv names '(1 2 3) (progv (cdr names) '(4) (mapcar #'symbol-value names))) (progv nil"
      " '(1) (boundp 'pa-text)) (handler-case (progv '(t) '(1) 1) (error (c) (princ-to-string c))) (handler-case"
      " (progv '(5) '(1) 1) (type-error (c) (type-error-datum c))) (handler-case (eval '(let ((x 1)) (declare"
      " (special 5)) x)) (error (c) (princ-to-string c))) (handler-case (eval '(symbol-macrolet ((x 5)) (declare"
      " (special x)) x)) (program-error (c) (princ-to-string c)))))",
      "((1 NIL) (1 4) NIL \"PROGV cannot bind T: it is a constant\" 5 \"5 cannot be the name of a variable\""
      " \"X cannot be the name of a symbol macro and a special variable of the same body\")" },
    /* &ENVIRONMENT: a macro asks where its form stands, and MACROEXPAND, MACROEXPAND-1 and MACRO-FUNCTION see there
       the macros of MACROLET, the names of SYMBOL-MACROLET and what hides them; a place of SETF and the form of
       RESTART-CASE are expanded where they stand; a macro of MACROLET sees the symbol macros and the macros around
       it; a default that stands before the parameter can ask the environment; INCF, PUSH, POP and ROTATEF expand a
       place that is a macro's call before they take it apart, and a symbol macro's form is evaluated once; and what
       is refused */
    { "(progn (defmacro meaning-text (form &environment e) `',(multiple-value-list (macroexpand form e)))"
      " (defmacro macro-text-p (&environment e name) (if (macro-function name e) t nil)) (list (macrolet ((two"
      " () 2)) (meaning-text (two))) (meaning-text (two)) (multiple-value-list (macroexpand-1 '(meaning-text"
      " (two)) nil)) (symbol-macrolet ((s (car x))) (list (meaning-text s) (let ((s 1)) (meaning-text s))))"
      " (macrolet ((m () 1)) (list (macro-text-p m) (flet ((m () 2)) (macro-text-p m)) (macro-text-p"
      " meaning-text) (macro-text-p car))) (macrolet ((meaning-text (&rest x) `',x)) (list (meaning-text 1 2)"
      " (macrolet ((f (&environment e) (funcall (macro-function 'meaning-text e) '(meaning-text 3) e))) (f))))"
      " (let ((l (list 1 2))) (macrolet ((first-of (x) `(car ,x))) (setf (first-of l) 5) (incf (first-of l)) l))"
      " (macrolet ((fail () '(error \"this\"))) (let ((other (make-condition 'simple-error :format-control"
      " \"other\"))) (handler-bind ((error (lambda (c) (throw 'out (and (find-restart 'mine other) t))))) (catch"
      " 'out (restart-case (fail) (mine () 1)))))) (macrolet ((in (&environment e) (list 'quote (list (subseq"
      " (prin1-to-string e) 0 14) (constantp 1 e) (constantp 'x e))))) (in)) (symbol-macrolet ((s 5)) (macrolet"
      " ((m () s)) (m))) (macrolet ((a () 1)) (macrolet ((b () (a))) (b))) (macrolet ((foo () 1)) (macrolet ((f"
      " (&optional (x (macroexpand '(foo) env)) &environment env) x)) (f))) (macrolet ((written (form"
      " &environment e) (macroexpand form e)) (m (z) z)) (let ((x nil) (y 1) (l (list 1 2))) (list (push 1"
      " (written (m x))) (incf (written (m y))) (pop (written (m l))) (rotatef (written (m x)) (written (m y)))"
      " x y l))) (let ((l (list (list 1 2)))) (symbol-macrolet ((s (car (pop l)))) (list (incf s) l)))"
      " (handler-case (eval '(destructuring-bind (a &environment e) '(1) a)) (error (c) (princ-to-string c)))"
      " (handler-case (eval '(macrolet ((m (&environment e &environment f) 1)) (m))) (error (c) (princ-to-string"
      " c))) (handler-case (macroexpand-1 '(when a) 5) (error (c) (princ-to-string c)))))",
      "((2 T) ((TWO) NIL) ('((TWO) NIL) T) (((CAR X) T) (S NIL)) (T NIL T NIL) ((1 2) (3)) (6 2) NIL"
      " (\"#<ENVIRONMENT \" T NIL) 5 1 1 ((1) 2 1 NIL 2 (1) (2)) (2 NIL) \"&ENVIRONMENT belongs at the top of a"
      " macro's lambda list, and this is another place\" \"&ENVIRONMENT twice in a macro's lambda list\""
      " \"MACROEXPAND-1 wants an environment, which a macro gets after &ENVIRONMENT, or NIL, and 5 is not one\")" },
    /* The same two, where a mistake hides most easily: SPECIAL as the second specifier of a DECLARE and in a second
       DECLARE; a name bound dynamically that the next binding of the same form reads; each kind of parameter, the
       variable that says whether an argument came, the rest of a dotted pattern and &WHOLE; a declaration at the
       head of FLET, LABELS, MACROLET, SYMBOL-MACROLET and LOCALLY, which is about the body and ends with it; a local
       function that hides a global macro from MACROEXPAND and MACRO-FUNCTION; a local macro that gets the
       environment that MACROEXPAND-1 was given; a tag that is an integer; the function of a macro called with an
       environment, and what it refuses; a place whose macro expands to another macro's call; a macro's name that
       SETF has a writer for; PUSHNEW to a place that only the environment explains; and a local macro and a local
       function, each of which hides the writer that SETF knows for its name, and a local macro that hides a place
       which SETF knows inside another; and two names in one specifier, and the variables of DESTRUCTURING-BIND,
       under names that no other text gives a value. The name that has a writer of DEFSETF's and a function
       (SETF name) is in no package: the self-test's own package is the system's, where such a function is
       refused (issue #277) */
    { "(progn (defmacro global-text () 1) (defmacro peek-text (x) `(car ,x)) (defun poke-text (x v) (setf (cdr"
      " x) (list v v)) v) (defsetf peek-text poke-text) (defun #1=#:under-text (x) (car x)) (defsetf #1#"
      " poke-text) (defun (setf #1#) (v x) (setf (cdr x) v)) (list (let ((x 1) (y 2)) (declare (ignorable y)"
      " (special x)) (list (symbol-value 'x) y)) (let ((x 1) (y 2)) (declare (ignorable y)) (declare (special"
      " x)) (list (symbol-value 'x) y)) (let ((x :lexical)) (list (let* ((x 1) (y x)) (declare (special x))"
      " (list x y)) (funcall (lambda (x &optional (y x)) (declare (special x)) (list x y)) 2) x)) (list (funcall"
      " (lambda (&optional (a 1 a-p)) (declare (special a-p)) (list a (symbol-value 'a-p)))) (funcall (lambda"
      " (&key (k 1 k-p)) (declare (special k-p)) (list k (symbol-value 'k-p))) :k 2) (funcall (lambda (&rest r)"
      " (declare (special r)) (symbol-value 'r)) 1 2) (funcall (lambda (&key k) (declare (special k))"
      " (symbol-value 'k)) :k 3) (funcall (lambda (&optional (o 5)) (declare (special o)) (symbol-value 'o)))"
      " (funcall (lambda (&aux (v 7)) (declare (special v)) (symbol-value 'v)))) (list (macrolet ((m (a . r)"
      " (declare (special r)) (list 'quote (list a (symbol-value 'r))))) (m 1 2 3)) (macrolet ((m (&whole w a)"
      " (declare (special w)) (list 'quote (list a (symbol-value 'w))))) (m 1))) (let ((x 1)) (declare (special"
      " x)) (let ((x 2)) (list (flet ((f () x)) (declare (special x)) (list x (f))) (labels ((f () x)) (declare"
      " (special x)) (list x (f))) (macrolet ((m () 'x)) (declare (special x)) (list x (m))) (symbol-macrolet"
      " ((y x)) (declare (special x)) (list x y)) (list (locally (declare (special x)) x) x)))) (flet"
      " ((global-text () 2)) (list (meaning-text (global-text)) (macro-text-p global-text) (global-text)))"
      " (macrolet ((inner () 1) (ask (&environment e) (list 'quote (macroexpand-1 '(inner) e)))) (macrolet"
      " ((outer (&environment e) (macroexpand-1 '(ask) e))) (outer))) (let ((n 0)) (dolist (x '(1 2 3) n) (when"
      " (oddp x) (go 10)) (incf n 10) 10 (incf n))) (macrolet ((two () 2)) (macrolet ((f (&environment e)"
      " (funcall (macro-function 'meaning-text) '(meaning-text (two)) e))) (f))) (handler-case (macro-function"
      " 'when 5) (type-error (c) (list (type-error-datum c) (type-error-expected-type c)))) (handler-case"
      " (funcall (macro-function 'meaning-text) '(meaning-text 1) (vector 1 2)) (type-error (c)"
      " (type-error-datum c))) (macrolet ((a (x) `(b :first ,x)) (b (which x) (if (eq which :first) `(car ,x)"
      " `(cdr ,x)))) (let ((l (list 1 2))) (list (incf (a l)) l))) (let ((l (list 1 2))) (list (incf (peek-text"
      " l)) l)) (macrolet ((written (form &environment e) (macroexpand form e)) (m (z) z)) (let ((x (list 1)))"
      " (list (pushnew 2 (written (m x))) x))) (let ((l (list 1 2))) (macrolet ((peek-text (x) `(cadr ,x)))"
      " (list (incf (peek-text l)) (push 0 (peek-text l)) l))) (let ((m (list 1 2)) (n (list 1 2))) (flet ((#1#"
      " (x) (cdr x))) (setf (#1# m) 7)) (setf (#1# n) 7) (list m n)) (macrolet ((cddr (x) `(car ,x))) (let ((l"
      " (list 1 2 3)) (m (list 1 2 3))) (setf (cddr l) 9) (incf (cddr m)) (list l m))) (handler-case (funcall"
      " (macro-function 'incf) '(incf (car x)) 5) (type-error (c) (type-error-datum c))) (let ((first-text 1)"
      " (second-text 2)) (declare (special first-text second-text)) (list (symbol-value 'first-text)"
      " (symbol-value 'second-text))) (destructuring-bind (apart-text (inner-text)) '(1 (2)) (declare (special"
      " apart-text inner-text)) (list (symbol-value 'apart-text) (symbol-value 'inner-text)))))",
      "((1 2) (1 2) ((1 1) (2 2) :LEXICAL) ((1 NIL) (2 T) (1 2) 3 5 7) ((1 (2 3)) (1 (M 1))) ((1 2) (1 2) (1 1)"
      " (1 1) (1 2)) (((GLOBAL-TEXT) NIL) NIL 2) 1 13 (2 T) (5 (OR NULL COMMON-LISP::%ENVIRONMENT)) #(1 2) (2 (2"
      " 2)) (2 (1 2 2)) ((2 1) (2 1)) (3 (0 . 3) (1 (0 . 3))) ((1 . 7) (1 7 7)) ((9 2 3) (2 2 3)) 5 (1 2) (1 2))" },
    /* IMPORT, SHADOW, SHADOWING-IMPORT, UNEXPORT and UNINTERN, with PACKAGE-NICKNAMES and PACKAGE-SHADOWING-SYMBOLS
       (issue #498): a symbol that is taken in is the package's own, one that shadows hides what a used package
       offers under its name, and a symbol without a home gets the package that takes it in */
    { "(let* ((a (make-package \"GIVES-TEXT\" :use nil :nicknames '(\"GT-TEXT\"))) (b (make-package"
      " \"TAKES-TEXT\" :use nil)) (s (intern \"ITEM\" a)) (o (intern \"OTHER\" a))) (export (list s o) a) (prog1"
      " (list (import s b) (eq (find-symbol \"ITEM\" b) s) (nth-value 1 (find-symbol \"ITEM\" b))"
      " (package-nicknames a) (package-nicknames b) (shadow \"OTHER\" b) (mapcar #'symbol-name"
      " (package-shadowing-symbols b)) (use-package a b) (eq (find-symbol \"OTHER\" b) o) (shadowing-import o b)"
      " (eq (find-symbol \"OTHER\" b) o) (eq (car (package-shadowing-symbols b)) o) (unexport s a) (nth-value 1"
      " (find-symbol \"ITEM\" a)) (unintern s b) (find-symbol \"ITEM\" b) (unintern s b) (eq (symbol-package s)"
      " a) (unintern s a) (symbol-package s) (import (list (make-symbol \"LOOSE\")) b) (package-name"
      " (symbol-package (find-symbol \"LOOSE\" b)))) (delete-package b) (delete-package a)))",
      "(T T :INTERNAL (\"GT-TEXT\") NIL T (\"OTHER\") T NIL T T T T :INTERNAL T NIL NIL T T NIL T"
      " \"TAKES-TEXT\")" },
    /* what those refuse, each with a PACKAGE-ERROR that names the package: a second symbol of a name, a symbol whose
       going would leave a name standing for two, one that is not there to take back, anything of COMMON-LISP's or
       KEYWORD's, and a package that is not there; and what is no symbol or name is a TYPE-ERROR */
    { "(let* ((a (make-package \"FIRST-TEXT\" :use nil)) (b (make-package \"SECOND-TEXT\" :use nil)) (c"
      " (make-package \"BOTH-TEXT\" :use nil)) (x (intern \"SAME\" a)) (y (intern \"SAME\" b)) (mine (intern"
      " \"MINE\" c))) (export x a) (export y b) (flet ((refused (thunk) (handler-case (funcall thunk)"
      " (package-error (e) (let ((p (package-error-package e))) (if (packagep p) (package-name p) (list p)))))))"
      " (prog1 (list (import x c) (refused (lambda () (import y c))) (shadowing-import y c) (eq (find-symbol"
      " \"SAME\" c) y) (use-package (list a b) c) (handler-case (unintern y c) (package-error (e)"
      " (princ-to-string e))) (unuse-package a c) (unintern y c) (nth-value 1 (find-symbol \"SAME\" c)) (shadow"
      " \"SAME\" c) (eq (find-symbol \"SAME\" c) y) (use-package a c) (refused (lambda () (unexport mine a)))"
      " (refused (lambda () (unintern 'car \"COMMON-LISP\"))) (refused (lambda () (unexport :key \"KEYWORD\")))"
      " (refused (lambda () (import mine \"KEYWORD\"))) (handler-case (import 5 c) (type-error (e)"
      " (type-error-datum e))) (handler-case (shadow 5 c) (type-error (e) (type-error-datum e))) (refused"
      " (lambda () (import mine \"NOWHERE-TEXT\")))) (delete-package c) (delete-package a) (delete-package b))))",
      "(T \"BOTH-TEXT\" T T T \"UNINTERN: without SECOND-TEXT:SAME the name would stand for two symbols in the"
      " package BOTH-TEXT, FIRST-TEXT:SAME and SECOND-TEXT:SAME\" T T :INHERITED T NIL T \"FIRST-TEXT\""
      " \"COMMON-LISP\" \"KEYWORD\" \"KEYWORD\" 5 5 (\"NOWHERE-TEXT\"))" },
    /* RENAME-PACKAGE: the old names find nothing afterwards, a name that another package has is refused in the name
       of the package that was to get it, and so is a package that the system cannot do without */
    { "(let ((p (make-package \"OLD-TEXT\" :use nil))) (flet ((refused (thunk) (handler-case (funcall thunk)"
      " (package-error (e) (list (package-name (package-error-package e)) (princ-to-string e)))))) (list"
      " (package-name (rename-package p \"NEW-TEXT\" '(\"NN-TEXT\" #\\N))) (package-nicknames p) (find-package"
      " \"OLD-TEXT\") (eq (find-package \"NN-TEXT\") p) (eq (find-package \"N\") p) (refused (lambda ()"
      " (rename-package p \"COMMON-LISP\"))) (refused (lambda () (rename-package p \"FRESH-TEXT\" '(\"CL\"))))"
      " (refused (lambda () (rename-package \"KEYWORD\" \"K-TEXT\"))) (eq (rename-package p 'new-text) p)"
      " (package-nicknames p) (find-package \"N\") (delete-package p))))",
      "(\"NEW-TEXT\" (\"NN-TEXT\" \"N\") NIL T T (\"NEW-TEXT\" \"there is a package named COMMON-LISP"
      " already\") (\"NEW-TEXT\" \"there is a package named CL already\") (\"KEYWORD\" \"the package KEYWORD is"
      " one that the system cannot do without, and keeps its name\") T NIL NIL T)" },
    /* the twelve comparisons of characters take any number of them (issue #231): CHAR/= and CHAR-NOT-EQUAL hold each
       against every other, the six with a word for a name take a capital for its small letter, and what is no
       character is refused wherever it stands */
    { "(list (char= #\\a #\\a #\\a) (char= #\\a #\\a #\\b) (char= #\\a) (char/= #\\a #\\b #\\c) (char/= #\\a"
      " #\\b #\\a) (char< #\\a #\\b #\\c) (char< #\\a #\\c #\\b) (char> #\\c #\\b #\\a) (char> #\\c #\\c)"
      " (char<= #\\a #\\a #\\b) (char<= #\\b #\\a) (char>= #\\b #\\b #\\a) (char>= #\\a #\\b) (char= #\\a #\\A)"
      " (char-equal #\\a #\\A #\\a) (char-equal #\\a #\\b) (char-not-equal #\\a #\\B #\\c) (char-not-equal #\\a"
      " #\\b #\\A) (char-lessp #\\a #\\B #\\c) (char-lessp #\\B #\\a) (char-greaterp #\\C #\\b #\\A)"
      " (char-greaterp #\\a #\\A) (char-not-greaterp #\\a #\\A #\\b) (char-not-greaterp #\\b #\\A)"
      " (char-not-lessp #\\B #\\b #\\a) (char-not-lessp #\\a #\\B) (char-lessp #\\[ #\\a) (char< #\\[ #\\a)"
      " (handler-case (char= #\\a 1) (type-error (c) (list (type-error-datum c) (type-error-expected-type c))))"
      " (handler-case (char-equal #\\a #\\b \"c\") (type-error (c) (type-error-datum c))) (handler-case (char/="
      " #\\a #\\a 'b) (type-error (c) (type-error-datum c))) (handler-case (char<) (program-error () :too-few)))",
      "(T NIL T T NIL T NIL T NIL T NIL T NIL NIL T NIL T NIL T NIL T NIL T NIL T NIL T T (1 CHARACTER) \"c\" B"
      " :TOO-FEW)" },
    /* CHARACTER, CHAR-INT, CHAR-NAME and NAME-CHAR (issue #383): a character has a name when it is not one to be
       seen, the reader's or U+ and its number, and NAME-CHAR takes either in letters large or small. The 94
       characters of ASCII that are seen have the names that Unicode gives them */
    { "(list (character #\\a) (character \"b\") (character 'c) (handler-case (character \"ab\") (type-error (c)"
      " (list (type-error-datum c) (type-error-expected-type c)))) (handler-case (character 65) (type-error (c)"
      " (type-error-datum c))) (handler-case (character 'ab) (type-error (c) (type-error-datum c))) (char-int"
      " #\\A) (= (char-int (code-char 955)) (char-code (code-char 955))) (char-name #\\Space) (char-name"
      " #\\Newline) (char-name #\\a) (char-name (code-char 1)) (char-name (code-char 127)) (char-name (code-char"
      " 159)) (char-name (code-char 955)) (name-char \"space\") (name-char \"NEWLINE\") (name-char 'tab)"
      " (name-char \"U+41\") (name-char \"u+3bb\") (name-char \"nothing\") (name-char \"U+110000\") (name-char"
      " (char-name (code-char 27))) (handler-case (char-name \"a\") (type-error (c) (type-error-datum c)))"
      " (handler-case (name-char 5) (type-error (c) (type-error-datum c))) (handler-case (char-int 65)"
      " (type-error (c) (type-error-datum c))))",
      "(#\\a #\\b #\\C (\"ab\" CHARACTER) 65 AB 65 T \"Space\" \"Newline\" \"LATIN_SMALL_LETTER_A\" \"U+1\" \"Rubout\""
      " \"U+9F\" NIL"
      " #\\  #\\Newline #\\Tab #\\A #\\λ NIL NIL #\\Escape \"a\" 5 65)" },
    /* a token of more characters than the reader's own room holds (issue #520) goes on in the heap, in room that
       doubles: a name of 576 characters is one symbol, with small letters where a backslash says so, and a float
       of 1,025 digits is the float that its first digits make */
    { "(list (length (symbol-name '" NAME_64 NAME_64 NAME_64 NAME_64 NAME_64 NAME_64 NAME_64 NAME_64 NAME_64 "))"
      " (eq '" NAME_64 NAME_64 NAME_64 NAME_64 NAME_64 NAME_64 NAME_64 NAME_64 NAME_64 " 'abcdefghijklmnopqrstuvwxyz"
      "abcdefghijklmnopqrstuvwxyzabcdefghijkl" NAME_64 NAME_64 NAME_64 NAME_64 NAME_64 NAME_64 NAME_64 NAME_64 ")"
      " (char (symbol-name '" NAME_64 NAME_64 NAME_64 NAME_64 NAME_64 "\\q" NAME_64 ") 320) (= 1." DIGITS_256
      DIGITS_256 DIGITS_256 DIGITS_256 "d0 1.1234567890123457d0) (eql 1." DIGITS_256 DIGITS_256 DIGITS_256
      DIGITS_256 " 1.1234568) (= 1" DIGITS_256 DIGITS_256 ".5d-512 1.1234567890123457d0))",
      "(576 T #\\q T T T)" },
    /* the room in the heap keeps what each letter of the token was, each time that it doubles: a readtable that
       wants small letters gets all 576 of them small */
    { "(let ((*readtable* (copy-readtable nil))) (setf (readtable-case *readtable*) :downcase) (let ((name"
      " (symbol-name (read-from-string \"" NAME_64 NAME_64 NAME_64 NAME_64 NAME_64 NAME_64 NAME_64 NAME_64 NAME_64
      "\")))) (list (length name) (char name 0) (char name 200) (char name 400) (char name 575) (string= name"
      " (string-downcase name)))))",
      "(576 #\\a #\\i #\\q #\\l T)" },
    /* NIL is a name that FLET, LABELS and MACROLET bind as they bind every symbol (issue #647) */
    { "(list (flet ((nil () 'a)) (nil)) (labels ((nil (n) (if (= n 0) 'done (nil (- n 1))))) (nil 3)) (macrolet"
      " ((nil () ''m)) (nil)) (flet ((nil (n) (+ n 1))) (funcall #'nil 1)))",
      "(A DONE M 2)" },
    /* the first :ALLOW-OTHER-KEYS of a call is the one that counts (issue #309): a true one after a false one does
       not let another key in, and a false one after a true one does not keep it out */
    { "(flet ((paint (thing &key color) (list thing color))) (list (handler-case (paint 5 :allow-other-keys nil"
      " :colour 1 :allow-other-keys t) (program-error () :refused)) (paint 5 :allow-other-keys t :colour 1"
      " :allow-other-keys nil) (handler-case (funcall (lambda (&key color) color) :allow-other-keys nil :colour 1"
      " :allow-other-keys t) (program-error () :refused)) (funcall (lambda (&key color) color) :allow-other-keys t"
      " :colour 1 :allow-other-keys nil :color 2)))",
      "(:REFUSED (5 NIL) :REFUSED 2)" },
    /* () in a pattern is the empty pattern (issue #516): it takes the empty list, and nothing else */
    { "(defmacro apart-516 (a () b) (list 'list a b)) (list (destructuring-bind (a () b) '(1 nil 2) (list a b))"
      " (handler-case (destructuring-bind (a () b) (list 1 '(3) 2) (list a b)) (program-error () :refused))"
      " (apart-516 1 () 2) (handler-case (macroexpand '(apart-516 1 (3) 2)) (program-error () :refused)))",
      "((1 2) :REFUSED (1 2) :REFUSED)" },
    /* ROUND and CEILING (issue #405): ROUND goes to the nearest integer and to the even one of two that are as near,
       CEILING up, and what is left over is the number less the quotient times the divisor, of integers, ratios and
       floats */
    { "(flet ((both (f &rest numbers) (multiple-value-list (apply f numbers)))) (list (both #'round 5 2) (both"
      " #'round 7 2) (both #'round -7 2) (both #'round 7 -2) (both #'round 2.5) (both #'round 3.5) (both #'round"
      " -2.5) (both #'round -0.4) (both #'round 7/2) (both #'round 5/2 1/3) (both #'round (expt 10 30) 7) (both"
      " #'round 10 4.0d0) (both #'round 0.5000001) (both #'ceiling 5 2) (both #'ceiling -5 2) (both #'ceiling 5"
      " -2) (both #'ceiling 6 2) (both #'ceiling 2.5) (both #'ceiling -2.5) (both #'ceiling 7/3 1/2) (both"
      " #'ceiling 1.0d0 3) (both #'ceiling (expt 10 30) (expt 10 15)) (handler-case (round 1 0)"
      " (division-by-zero () :by-zero)) (handler-case (ceiling 1.0 0) (division-by-zero () :by-zero))"
      " (handler-case (round 'a) (type-error (c) (type-error-datum c))) (handler-case (ceiling 1 #c(1 2))"
      " (type-error (c) (type-error-datum c)))))",
      "((2 1) (4 -1) (-4 1) (-4 -1) (2 0.5) (4 -0.5) (-2 -0.5) (0 -0.4) (4 -1/2) (8 -1/6)"
      " (142857142857142857142857142857 1) (2 2.0d0) (1 -0.49999988) (3 -1) (-2 -1) (-2 1) (3 0) (3 -0.5) (-2"
      " -0.5) (5 -1/6) (1 -2.0d0) (1000000000000000 0) :BY-ZERO :BY-ZERO A #C(1 2))" },
    /* FFLOOR, FCEILING, FTRUNCATE and FROUND give the quotient as a float, of the kind that the two numbers make
       together: a quotient that comes to nothing is the zero below zero when one of the two is below zero and the
       other is not, and one too large for a single float is an overflow */
    { "(flet ((both (f &rest numbers) (multiple-value-list (apply f numbers)))) (list (both #'ffloor 2.5) (both"
      " #'ffloor -5 2) (both #'ffloor 5 2) (both #'fceiling 5 2) (both #'fceiling -2.5) (both #'ftruncate -7 2)"
      " (both #'ftruncate 2.7d0) (both #'fround 5 2) (both #'fround 7 2) (both #'fround 2.5) (both #'fround 5"
      " 2.0d0) (both #'fround 7/2) (both #'fround -0.3) (both #'fceiling -1 2) (both #'ftruncate 0 -1) (both"
      " #'ffloor -0.0) (both #'ffloor 0.3) (both #'fround 1.0e30) (both #'ffloor (expt 10 30) 7) (handler-case"
      " (fround (expt 10 40)) (floating-point-overflow () :too-large)) (handler-case (ffloor 1 0)"
      " (division-by-zero () :by-zero)) (handler-case (ftruncate \"1\") (type-error (c) (type-error-datum c)))))",
      "((2.0 0.5) (-3.0 1) (2.0 1) (3.0 -1) (-2.0 -0.5) (-3.0 -1) (2.0d0 0.7000000000000002d0) (2.0 1) (4.0 -1)"
      " (2.0 0.5) (2.0d0 1.0d0) (4.0 -1/2) (-0.0 -0.3) (-0.0 -1) (-0.0 0) (-0.0 0.0) (0.0 0.3) (1.0e30 0.0)"
      " (1.4285714e29 1) :TOO-LARGE :BY-ZERO \"1\")" },
    /* DEFPACKAGE refuses what cannot be before it makes anything, with a PROGRAM-ERROR (issue #603): an option that
       is written once and comes twice, and a name that two options would bring into the package. */
    { "(list (mapcar (lambda (form) (handler-case (eval form) (program-error () :program-error) (error ()"
      " :another-error))) '((defpackage \"CLARA.GONE\" (:size 1) (:size 2)) (defpackage \"CLARA.GONE\""
      " (:documentation \"one\") (:documentation \"two\")) (defpackage \"CLARA.GONE\" (:shadow \"A\")"
      " (:intern \"A\")) (defpackage \"CLARA.GONE\" (:export \"A\") (:intern \"A\")) (defpackage"
      " \"CLARA.GONE\" (:shadow \"CAR\") (:import-from \"COMMON-LISP\" \"CAR\")))) (find-package"
      " \"CLARA.GONE\"))",
      "((:PROGRAM-ERROR :PROGRAM-ERROR :PROGRAM-ERROR :PROGRAM-ERROR :PROGRAM-ERROR) NIL)" },
    /* A package that was deleted has no name and no nicknames, its symbols are in no package, and the printer has
       words for it (issue #604). */
    { "(let* ((p (make-package \"CLARA.GONE\" :use nil :nicknames '(\"CLARA.AWAY\"))) (s (intern \"KEPT\""
      " p))) (delete-package p) (list (package-name p) (package-nicknames p) (find-package \"CLARA.AWAY\")"
      " (symbol-package s) (prin1-to-string s) (prin1-to-string p)))",
      "(NIL NIL NIL NIL \"#:KEPT\" \"#<PACKAGE (deleted)>\")" },
    /* MAKE-PACKAGE of a name that a package has is a PACKAGE-ERROR with a CONTINUE, which gives that package and
       leaves out a nickname that is taken (issue #605). */
    { "(let ((p (make-package \"CLARA.GONE\" :use nil))) (prog1 (list (handler-case (make-package"
      " \"CLARA.GONE\") (package-error (c) (package-error-package c))) (eq p (handler-bind ((package-error"
      " #'continue)) (make-package \"CLARA.GONE\"))) (let ((q (handler-bind ((package-error #'continue))"
      " (make-package \"CLARA.LEANS\" :use nil :nicknames '(\"CLARA.GONE\" \"CLARA.AWAY\"))))) (prog1 (list"
      " (eq q p) (package-nicknames q)) (delete-package q)))) (delete-package p)))",
      "(\"CLARA.GONE\" T (NIL (\"CLARA.AWAY\")))" },
    /* DELETE-PACKAGE has a CONTINUE for its two PACKAGE-ERRORs: a package that others use is taken out of them and
       deleted, and a name that no package has deletes nothing. The five packages of the system have none. */
    { "(let* ((p (make-package \"CLARA.GONE\" :use nil)) (q (make-package \"CLARA.LEANS\" :use (list p))))"
      " (prog1 (list (handler-bind ((package-error #'continue)) (delete-package p)) (package-use-list q)"
      " (package-name p) (handler-bind ((package-error #'continue)) (delete-package \"CLARA.NEVER\"))"
      " (handler-case (handler-bind ((error #'continue)) (delete-package \"COMMON-LISP\")) (package-error"
      " () :package-error) (error () :stays))) (delete-package q)))",
      "(T NIL NIL NIL :STAYS)" },
    /* DEFPACKAGE that takes a symbol from a package that has none of the name is a PACKAGE-ERROR with a CONTINUE,
       which makes the symbol there (issue #605). */
    { "(let ((from (make-package \"CLARA.LENT\" :use nil))) (prog1 (list (handler-case (eval '(defpackage"
      " \"CLARA.GONE\" (:use) (:import-from \"CLARA.LENT\" \"MISSING\"))) (package-error (c) (eq"
      " (package-error-package c) from))) (progn (handler-bind ((package-error #'continue)) (eval"
      " '(defpackage \"CLARA.GONE\" (:use) (:import-from \"CLARA.LENT\" \"MISSING\"))))"
      " (multiple-value-bind (symbol how) (find-symbol \"MISSING\" \"CLARA.GONE\") (list how (eq"
      " (symbol-package symbol) from))))) (delete-package \"CLARA.GONE\") (delete-package from)))",
      "(T (:INTERNAL T))" },
    /* The words of the standard's declarations are symbols of COMMON-LISP, and PROCLAIM wants a list to its end
       (issue #606). */
    { "(list (mapcar (lambda (name) (nth-value 1 (find-symbol name \"COMMON-LISP\"))) '(\"DECLARATION\""
      " \"DYNAMIC-EXTENT\" \"FTYPE\" \"IGNORABLE\" \"IGNORE\" \"OPTIMIZE\" \"SAFETY\" \"SPACE\" \"SPEED\""
      " \"DEBUG\" \"COMPILATION-SPEED\")) (mapcar (lambda (form) (handler-case (eval form) (type-error (c)"
      " (type-error-datum c)))) '((proclaim '(optimize . 1)) (proclaim '(inline car . cdr)) (proclaim"
      " '(optimize (speed 1))))))",
      "((:EXTERNAL :EXTERNAL :EXTERNAL :EXTERNAL :EXTERNAL :EXTERNAL :EXTERNAL :EXTERNAL :EXTERNAL"
      " :EXTERNAL :EXTERNAL) (1 CDR NIL))" },
    /* with *PRINT-READABLY* a symbol is written for the standard readtable, whatever the case of the current
       one is (issue #654) */
    { "(let ((*readtable* (copy-readtable nil))) (setf (readtable-case *readtable*) :invert) (list (let"
      " ((*print-readably* t)) (list (prin1-to-string '|ab|) (prin1-to-string '|Ab|) (prin1-to-string"
      " 'ab))) (prin1-to-string '|ab|)))",
      "((\"|ab|\" \"|Ab|\" \"AB\") \"AB\")" },
    /* with *PRINT-READABLY* an array with a dimension of zero before another dimension is a
       PRINT-NOT-READABLE: its text would not say the dimensions after the zero (issue #655) */
    { "(list (handler-case (let ((*print-readably* t)) (prin1-to-string (make-array '(0 2))))"
      " (print-not-readable (c) (array-dimensions (print-not-readable-object c)))) (handler-case (let"
      " ((*print-readably* t)) (prin1-to-string (make-array '(2 0 3)))) (print-not-readable ()"
      " 'not-readable)) (let ((*print-readably* t)) (prin1-to-string (make-array '(2 0)))) (prin1-to-string"
      " (make-array '(0 2))))",
      "((0 2) NOT-READABLE \"#2A(() ())\" \"#2A()\")" },
    /* IMAGPART of a real number is zero times the number: a float of the same kind, with the sign of the
       number (issue #664) */
    { "(list (imagpart -1.0) (imagpart 1.0) (imagpart -1.0d0) (imagpart -0.0) (imagpart 0.0) (imagpart -5)"
      " (imagpart -1/2) (imagpart #C(1 2)) (eql (imagpart -1.0) (* 0 -1.0)))",
      "(-0.0 0.0 -0.0d0 -0.0 0.0 0 0 2 T)" },
    /* SXHASH goes by the name of a symbol, so two symbols of one name have one code, in any package and in
       none (issue #666) */
    { "(list (= (sxhash (make-symbol \"FOO\")) (sxhash (make-symbol \"FOO\"))) (= (sxhash 'car) (sxhash"
      " :car)) (= (sxhash 'car) (sxhash 'cdr)) (= (sxhash (list 'a (make-symbol \"B\"))) (sxhash (list 'a"
      " (make-symbol \"B\")))))",
      "(T T NIL T)" },
    /* SXHASH gives the two zeros of a float kind one code (issue #667); a table of EQUAL keeps them apart, as
       EQUAL does */
    { "(list (= (sxhash 0.0) (sxhash -0.0)) (= (sxhash 0.0d0) (sxhash -0.0d0)) (= (sxhash #C(0.0 0.0))"
      " (sxhash #C(-0.0 0.0))) (= (sxhash #C(1.0 0.0)) (sxhash #C(1.0 -0.0))) (= (sxhash 0.0) (sxhash"
      " 0.0d0)) (= (sxhash 1.0) (sxhash -1.0)) (let ((h (make-hash-table :test 'equal))) (setf (gethash 0.0"
      " h) :plus (gethash -0.0 h) :minus) (list (gethash 0.0 h) (gethash -0.0 h) (hash-table-count h))))",
      "(T T T T NIL NIL (:PLUS :MINUS 2))" },
    /* EXPORT of a symbol that the package does not have is a PACKAGE-ERROR that names the package (issue #669) */
    { "(let ((p (make-package \"EXPORT-669\" :use nil))) (prog1 (list (handler-case (export (intern"
      " \"X-669\") p) (package-error (c) (eq (package-error-package c) p))) (export nil p) (export (intern"
      " \"Y\" p) p) (nth-value 1 (find-symbol \"Y\" p))) (delete-package p)))",
      "(T T T :EXTERNAL)" },
    { "(export (make-symbol \"BAR\") \"COMMON-LISP-USER\")",
      "error: EXPORT: #:BAR is not a symbol that the package COMMON-LISP-USER has" },
    /* EXPORT looks at each symbol of a list before it exports one: a list with a symbol that it refuses
       changes nothing */
    { "(let ((p (make-package \"EXPORT-ALL\" :use nil))) (prog1 (list (handler-case (export (list (intern"
      " \"A\" p) 'car) p) (package-error () :refused)) (nth-value 1 (find-symbol \"A\" p)) (export (list"
      " (intern \"A\" p) (intern \"B\" p)) p) (nth-value 1 (find-symbol \"A\" p)) (nth-value 1 (find-symbol"
      " \"B\" p))) (delete-package p)))",
      "(:REFUSED :INTERNAL T :EXTERNAL :EXTERNAL)" },
    /* EXPORT of a symbol whose name a package that uses this one has for another symbol is a conflict of
       names, and nothing is exported (issue #534) */
    { "(let ((a (make-package \"EXPORT-A\" :use nil)) (b (make-package \"EXPORT-B\" :use nil))) (intern"
      " \"X\" b) (use-package a b) (prog1 (handler-case (export (intern \"X\" a) a) (package-error (c)"
      " (list (package-name (package-error-package c)) (eq (find-symbol \"X\" b) (find-symbol \"X\" a))"
      " (nth-value 1 (find-symbol \"X\" a))))) (delete-package b) (delete-package a)))",
      "(\"EXPORT-B\" NIL :INTERNAL)" },
    { "(let ((a (make-package \"EXPORT-A\" :use nil)) (b (make-package \"EXPORT-B\" :use nil))) (intern"
      " \"X\" b) (use-package a b) (unwind-protect (export (intern \"X\" a) a) (delete-package b)"
      " (delete-package a)))",
      "error: EXPORT: the package EXPORT-B uses the package EXPORT-A and has the symbol EXPORT-B::X of"
      " that name already, and EXPORT-A::X would be a second one" },
    /* the restart RESOLVE-CONFLICT takes the symbol to keep: with the exported one, the package that uses this
       one gets it as a shadowing symbol */
    { "(let ((a (make-package \"EXPORT-A\" :use nil)) (b (make-package \"EXPORT-B\" :use nil))) (intern"
      " \"X\" b) (use-package a b) (prog1 (list (handler-bind ((package-error (lambda (c) (invoke-restart"
      " (find-restart 'clara::resolve-conflict c) (find-symbol \"X\" a))))) (export (intern \"X\" a) a))"
      " (eq (find-symbol \"X\" b) (find-symbol \"X\" a)) (nth-value 1 (find-symbol \"X\" a))"
      " (package-shadowing-symbols b)) (delete-package b) (delete-package a)))",
      "(T T :EXTERNAL (#:X))" },
    /* with its own one, that package keeps its symbol, and the rest of the list is exported */
    { "(let ((a (make-package \"EXPORT-A\" :use nil)) (b (make-package \"EXPORT-B\" :use nil))) (intern"
      " \"X\" b) (use-package a b) (prog1 (list (handler-bind ((package-error (lambda (c) (invoke-restart"
      " (find-restart 'clara::resolve-conflict c) (find-symbol \"X\" b))))) (export (list (intern \"Y\" a)"
      " (intern \"X\" a)) a)) (eq (find-symbol \"X\" b) (find-symbol \"X\" a)) (nth-value 1 (find-symbol"
      " \"X\" a)) (nth-value 1 (find-symbol \"Y\" b)) (length (package-shadowing-symbols b)))"
      " (delete-package b) (delete-package a)))",
      "(T NIL :EXTERNAL :INHERITED 1)" },
    /* a shadowing symbol of the package that uses this one is no conflict */
    { "(let ((a (make-package \"EXPORT-A\" :use nil)) (b (make-package \"EXPORT-B\" :use nil))) (shadow"
      " \"X\" b) (use-package a b) (prog1 (list (export (intern \"X\" a) a) (export (intern \"X\" a) a) (eq"
      " (find-symbol \"X\" b) (find-symbol \"X\" a))) (delete-package b) (delete-package a)))",
      "(T T NIL)" },
    /* the reader of the system's own texts binds the float format of COMMON-LISP (found with issue #534) */
    { "(clara::with-standard-reader (list (eq *read-default-float-format* 'single-float) (read-from-string"
      " \"1.5\")))",
      "(T 1.5)" },
    /* a random state that the printer wrote with *PRINT-READABLY* reads back as a state that gives the same
       numbers (issue #656) */
    { "(let* ((a (make-random-state t)) (b (read-from-string (let ((*print-readably* t)) (prin1-to-string"
      " a))))) (list (random-state-p b) (eq a b) (equalp a b) (= (random 1000000 a) (random 1000000 b))))",
      "(T NIL T T)" },
    /* a slot of such a text is an integer of 32 bits: the reader refuses each other value */
    { "(read-from-string \"#S(RANDOM-STATE :A -1)\")",
      "error: -1 is no slot of a random state, which is an integer from 0 to 4294967295" },
    { "(list (handler-case (read-from-string \"#S(RANDOM-STATE :A 4294967296)\") (type-error (c)"
      " (type-error-datum c))) (random-state-p (read-from-string \"#S(RANDOM-STATE :H 4294967295)\")))",
      "(4294967296 T)" },
    { "(list (handler-case (read-from-string \"#S(RANDOM-STATE :A x)\") (type-error (c) (list"
      " (type-error-datum c) (type-error-expected-type c)))) (random-state-p (read-from-string"
      " \"#S(RANDOM-STATE :A 1 :B 2)\")) (handler-case (read-from-string \"#S(RANDOM-STATE :Z 1)\") (error"
      " () 'refused)))",
      "((X (INTEGER 0 4294967295)) T REFUSED)" },
    /* a string stream of the element type NIL gives a string that holds nothing, and takes no character (issue
       #665) */
    { "(let ((s (make-string-output-stream :element-type nil))) (list (array-element-type"
      " (get-output-stream-string s)) (stream-element-type s) (write-string \"\" s) (handler-case"
      " (write-char #\\a s) (type-error (c) (list (type-error-datum c) (type-error-expected-type c))))"
      " (array-element-type (with-output-to-string (o nil :element-type 'base-char) (write-char #\\a o)))))",
      "(NIL NIL \"\" (#\\a NIL) CHARACTER)" },
    { "(write-char #\\a (make-string-output-stream :element-type nil))",
      "error: a string stream of the element type NIL takes no character, and #\\a was written to it" },
    /* SETF of a place with no writer is a call of the function (SETF name), which is not defined (issue #670) */
    { "(handler-case (setf (no-such-place-2 1) 2) (undefined-function (c) (cell-error-name c)))",
      "(SETF NO-SUCH-PLACE-2)" },
};

/* The texts above that mean something else once they are compiled, with
 * what they give then, and why. */
static const struct {
    const char *text, *printed;
} compiled[] = {
    /* the calls of compiled functions are followed, each to the one that it came from */
    { CALLS_SHOWN, "(((1) NIL (1)) (2 (3 4) (1 2 3 4)) ((1) (1)) (3 (1 :B 4 :C 3)))" },
    { CALLS_NAMED, "((1 (NAMES INNER OUTER)) (NAMES NIL FAILING) (NAMES NIL MISUSED) (NAMES NIL))" },
    /* the compiler has expanded the whole text before the hook is bound */
    { HOOK_HEARD, "(8 1 (NIL NIL))" },
};

/* Texts for the evaluator once there is a compiler: what COMPILE and its
 * kin give, and a function of each kind calling one of the other. */
static const struct {
    const char *text, *printed;
} compilations[] = {
    { "(list (compile 'add) (add 1 2) (compiled-function-p #'add) (compiled-function-p #'car) (compiled-function-p 'add))",
      "(ADD 3 T T NIL)" },
    { "(add 1)",
      "error: #<FUNCTION ADD> got too few arguments" },
    { "(defun walked (n) (* n 2)) (list (compiled-function-p #'walked) (function-lambda-expression #'walked))",
      "(NIL (LAMBDA (N) (* N 2)))" },
    { "(list (compile 'walked) (compiled-function-p #'walked) (walked 4) (function-lambda-expression #'walked))",
      "(WALKED T 8 NIL)" },
    { "(multiple-value-list (function-lambda-expression (let ((n 1)) (lambda () n))))",
      "((LAMBDA NIL N) T NIL)" },
    { "(funcall (compile nil '(lambda (a &optional (b 2) &key (c (+ a b))) (list a b c))) 1)",
      "(1 2 3)" },
    { "(compile nil (compile nil '(lambda () 1)))",
      "#<FUNCTION (LAMBDA NIL) {...}> NIL NIL" },
    /* the second names of eight special forms mean the same to the compiler (MACRO-FUNCTION, lisp/boot.lisp) */
    { "(funcall (compile nil (list 'lambda '(n) (macroexpand-1 '(multiple-value-bind (q r) (floor n 2) (handler-case"
      " (error \"x\") (error () (list q r))))))) 7)",
      "(3 1)" },
    { "(compile nil 5)",
      "error: COMPILE takes a function or a LAMBDA form, and 5 is neither" },
    { "(compile 5)",
      "error: COMPILE takes the name of a function, a symbol or (SETF symbol), and 5 is not one" },
    { "(compile 'no-such-function)",
      "error: the function NO-SUCH-FUNCTION is not defined" },
    /* the name of a function that SETF writes with */
    { "(defun (setf tail-of) (value list) (setf (cdr list) value))"
      " (list (compiled-function-p #'(setf tail-of)) (compile '(setf tail-of)) (compiled-function-p #'(setf tail-of))"
      " (let ((l (list 1))) (setf (tail-of l) 2) l) (nth-value 2 (function-lambda-expression #'(setf tail-of))))",
      "(NIL (SETF TAIL-OF) T (1 . 2) (SETF TAIL-OF))" },
    { "(compile '(setf never-defined))",
      "error: the function (SETF NEVER-DEFINED) is not defined" },
    { "(compile '(setf 5))",
      "error: COMPILE takes the name of a function, a symbol or (SETF symbol), and (SETF 5) is not one" },
    { "(compile 'when)",
      "error: COMPILE takes a function or a LAMBDA form, and #<MACRO WHEN> is neither" },
    { "(let ((n 1)) (compile nil (lambda () n)))",
      "error: #<FUNCTION (LAMBDA NIL) {...}> was made where variables or local functions were in sight, and holds on to them: the compiler takes a function that stands by itself" },
    { "(compile 'named '(lambda (n) (if (< n 0) (return-from named 'negative)) n)) (list (named 1) (named -1) #'named)",
      "(1 NEGATIVE #<FUNCTION NAMED>)" },
    /* an exit, a condition and a binding pass through functions of both kinds */
    { "(progn (compile 'thrower) (catch 'out (thrower) 1))",
      "9" },
    { "(block b (funcall (compile nil '(lambda (f) (funcall f) 'came-back)) (lambda () (return-from b 'left))))",
      "LEFT" },
    { "(funcall (compile nil '(lambda (f) (block b (funcall f (lambda () (return-from b 'left))) 'came-back))) (lambda (g) (funcall g)))",
      "LEFT" },
    { "(defvar *seen* nil) (list (catch 'c (funcall (compile nil '(lambda (f) (unwind-protect (funcall f) (push 'cleaned *seen*)))) (lambda () (throw 'c 1)))) *seen*)",
      "(1 (CLEANED))" },
    { "(handler-case (funcall (compile nil '(lambda () (car 5)))) (type-error (c) (type-error-datum c)))",
      "5" },
    { "(funcall (compile nil '(lambda (f) (handler-case (funcall f) (type-error () 'caught)))) (lambda () (car 5)))",
      "CAUGHT" },
    { "(list (funcall (compile nil '(lambda (f) (let ((*level* 9)) (funcall f)))) #'level) (level))",
      "(9 6)" },
    { "(mapcar (compile nil '(lambda (x) (* x x))) '(1 2 3))",
      "(1 4 9)" },
    { "(clara:join-thread (clara:make-thread (compile nil '(lambda () (+ 1 2)))))",
      "3" },
    /* the listing */
    { "(with-output-to-string (*standard-output*) (disassemble (compile nil '(lambda (x) (car x)))))",
      "\"(LAMBDA (X)): 1 local variable, 1 word of stack\n0   LOCAL 0\n1   CAR\n2   RETURN\n\"" },
    { "(with-output-to-string (*standard-output*) (disassemble 'car))",
      "\"#<FUNCTION CAR> is written in C, and there is no listing of it here\n\"" },
    { "(with-output-to-string (*standard-output*) (disassemble '(lambda (x) (lambda () x))))",
      "\"(LAMBDA (X)): 1 local variable, 1 word of stack\n0   LOCAL 0\n1   CLOSURE (LAMBDA NIL) 1\n2   RETURN-ONE\n"
      "(LAMBDA NIL): 0 local variables, 1 word of stack\n0   CLOSED 0\n1   RETURN-ONE\n\"" },
    /* a form compiled and evaluated at once, a part at a time */
    { "(clara.compiler:evaluate '(progn (defvar *apart-again* 1) (let ((*apart-again* 2)) (symbol-value '*apart-again*))))",
      "2" },
    { "(list (clara:variable-kind 'car) (clara:variable-kind '*package*) (clara:variable-kind :key) (clara:variable-kind t) (clara:variable-kind '+two+))",
      "(NIL :SPECIAL :CONSTANT :CONSTANT :CONSTANT)" },
    { "(clara:variable-kind 5)",
      "error: CLARA:VARIABLE-KIND wants a symbol, and 5 is not one" },
    /* what is not code is refused before the machine is given it */
    { "(clara.unsafe:make-compiled-function (vector 1 2 3))",
      "error: the machine cannot run that code: it is not a vector of the items that code has" },
    { "(let ((code (clara.unsafe:compiled-function-code (compile nil '(lambda () 1))))) (setf (aref (aref code 0) 0) 255) (clara.unsafe:make-compiled-function code))",
      "error: the machine cannot run that code: one of its instructions is none that the machine has" },
    { "(let ((code (clara.unsafe:compiled-function-code (compile nil '(lambda () 1))))) (setf (aref (aref code 0) 0) (+ 20 (ash 99 8))) (clara.unsafe:make-compiled-function code))",
      "error: the machine cannot run that code: an instruction jumps past the end" },
    { "(let ((code (clara.unsafe:compiled-function-code (compile nil '(lambda (x) x))))) (setf (aref code 9) 0) (clara.unsafe:make-compiled-function code))",
      "error: the machine cannot run that code: it has more parameters than local variables" },
    /* a function with &OPTIONAL or &KEY keeps a variable more, the word that says what a call passed (issue #457) */
    { "(let ((code (clara.unsafe:compiled-function-code (compile nil '(lambda (x &optional y) (list x y)))))) (setf (aref code 9) 2) (clara.unsafe:make-compiled-function code))",
      "error: the machine cannot run that code: it has more parameters than local variables" },
    { "(let ((code (clara.unsafe:compiled-function-code (compile nil '(lambda (x) (lambda () x)))))) (clara.unsafe:make-compiled-function (aref (aref code 1) 0)))",
      "error: the machine cannot run that code: it closes over values, and here are none" },
    { "(list (clara.unsafe:compiled-function-code #'car) (vectorp (clara.unsafe:compiled-function-code #'named)))",
      "(NIL T)" },
    { "(clara.unsafe:compiled-function-code 5)",
      "error: CLARA.UNSAFE:COMPILED-FUNCTION-CODE wants a function, and 5 is not one" },
    /* a binding that was made inside a form is undone before the cleanup of that form, and before a block is back */
    { "(let ((log nil)) (list (funcall (compile nil '(lambda (log) (handler-case (unwind-protect (let ((*level* 9)) (error \"x\")) (push *level* log)) (error () (list *level* log))))) log) *level*))",
      "((6 (6)) 6)" },
    { "(list (funcall (compile nil '(lambda () (block b (let ((*level* 9)) (funcall (lambda () (return-from b (level))))))))) (level))",
      "(9 6)" },
    /* values that leave from afar, and one value after a form that gave none */
    { "(multiple-value-list (funcall (compile nil '(lambda () (block b (funcall (lambda () (return-from b (values 1 2)))))))))",
      "(1 2)" },
    { "(funcall (compile nil '(lambda () (block b (funcall (lambda () (values) (return-from b 7)))))))",
      "7" },
    { "(multiple-value-list (funcall (compile nil '(lambda () (multiple-value-call #'list (progn (floor 7 2) 5) (values))))))",
      "((5))" },
    /* one value is one value, whatever the form before it left behind */
    { "(multiple-value-list (funcall (compile nil '(lambda () (floor 7 2) 5))))",
      "(5)" },
    { "(funcall (compile nil '(lambda () (values 8 9) (list (multiple-value-list (multiple-value-prog1 5 (values 3 4))) (multiple-value-bind (a b) 6 (list a b)) (unwind-protect 7 (identity 1)) (catch 'c (throw 'c 4))))))",
      "((5) (6 NIL) 7 4)" },
    /* a GO from afar undoes the bindings on its way, and a function that returns from inside a CATCH or a HANDLER-CASE takes them off */
    { "(funcall (compile nil '(lambda () (let ((n 0)) (tagbody (let ((*level* 9)) (funcall (lambda () (go out)))) out (setq n (level))) n))))",
      "6" },
    { "(list (funcall (compile nil '(lambda () (block b (catch 'x (return-from b 1)))))) (funcall (compile nil '(lambda () (block b (handler-case (return-from b 2) (error () 3)))))) (catch 'x (throw 'x 4)) (handler-case (car 5) (error () 6)))",
      "(1 2 4 6)" },
    /* what is on the stack around a form is still there after it, whichever way the form ended */
    { "(funcall (compile nil '(lambda () (list 1 (handler-case (error \"x\") (error () 2) (:no-error () 3)) (handler-case 5 (error () 2) (:no-error (v) (+ v 1))) 4))))",
      "(1 2 6 4)" },
    { "(funcall (compile nil '(lambda () (list 1 (block b (funcall (lambda (x) (if x (return-from b 2) 3)) nil)) 4))))",
      "(1 3 4)" },
    { "(multiple-value-list (funcall (compile nil '(lambda (f) (block b (funcall f (lambda () (return-from b 1))) (floor 7 2) 5))) (lambda (g) g)))",
      "(5)" },
    { "(defmacro define-and-bind () '(progn (defvar *bound-at-once* 1) (let ((*bound-at-once* 2)) (symbol-value '*bound-at-once*)))) (clara.compiler:evaluate '(define-and-bind))",
      "2" },
    /* a function with much of its own on the stack, calling itself without end */
    { "(compile 'wide '(lambda (n) (unwind-protect (multiple-value-call #'+ 1 (wide (+ n 1))) (identity n)))) (handler-case (wide 1) (storage-condition () 'full))",
      "FULL" },
    /* code with an instruction that names what is not there */
    { "(defun refused (word) (let ((code (clara.unsafe:compiled-function-code (compile nil '(lambda () 1))))) (setf (aref (aref code 0) 0) word) (handler-case (clara.unsafe:make-compiled-function code) (error (c) (subseq (princ-to-string c) 34))))) (list (refused 'x) (refused -1) (refused (ash 99 8)))",
      "(\"one of its instructions is none that the machine has\" \"one of its instructions is none that the machine has\" \"an instruction names a constant that is not there\")" },
    { "(list (refused (+ 1 (ash 99 8))) (refused (+ 3 (ash 5 8))) (refused 7))",
      "(\"an instruction names a local variable that is not there\" \"an instruction names a closed-over value that is not there\" \"an instruction wants a symbol, and its constant is not one\")" },
    { "(list (refused (+ 41 (ash 9 8))) (refused (+ 46 (ash 9 8)))"
      " (let ((code (clara.unsafe:compiled-function-code (compile nil '(lambda () 1))))) (setf (aref (aref code 0) 1) 16)"
      " (handler-case (clara.unsafe:make-compiled-function code) (error (c) (subseq (princ-to-string c) 34)))))",
      "(\"an instruction jumps past the end\" \"an instruction fails in a way that there is no type for\""
      " \"its last instruction lets the machine run on past the end\")" },
    { "(let ((code (clara.unsafe:compiled-function-code (compile nil '(lambda (x) (lambda () x)))))) (setf (aref (aref (aref code 1) 0) 11) 2) (handler-case (clara.unsafe:make-compiled-function code) (error (c) (subseq (princ-to-string c) 34))))",
      "\"a function inside it is not given the values that it closes over\"" },
    /* with a compiler there, what EVAL is given is compiled, and so is what LOAD reads */
    { "(progn (eval '(defun through-eval (n) (* n 2)))"
      " (list (compiled-function-p #'through-eval) (through-eval 4) (compiled-function-p (eval '(lambda () 1)))))",
      "(T 8 T)" },
    { "(progn (eval '(let ((n 0)) (defun counter () (setq n (+ n 1))))) (list (compiled-function-p #'counter) (counter) (counter)))",
      "(T 1 2)" },
    { "(progn (cl::%load-text \"(defun from-a-text (n) (+ n 1))\n(defmacro twice-it (x) (list '* 2 x))\n"
      "(defvar *loaded* (lambda () 'loaded))\" \"a text\")"
      " (list (compiled-function-p #'from-a-text) (from-a-text 1) (twice-it 4) (compiled-function-p *loaded*)))",
      "(T 2 8 T)" },
    { "(let ((form (list 'when t (list 'when t 1)))) (list (eval form) form))",
      "(1 (WHEN T (WHEN T 1)))" },
    /* a macro of each kind, used from the other side */
    { "(defmacro walked-twice (x) (list '* 2 x)) (eval '(defmacro compiled-twice (x) (list '* 2 x)))"
      " (list (funcall (compile nil '(lambda (n) (walked-twice n))) 4) (compiled-twice 5) (macroexpand-1 '(compiled-twice y)))",
      "(8 10 (* 2 Y))" },
    /* and the environment that each side makes is one that a macro of the other side can ask */
    { "(defmacro walked-meaning (form &environment e) (list 'quote (macroexpand form e))) (eval '(defmacro"
      " compiled-meaning (form &environment e) (list 'quote (macroexpand form e)))) (list (funcall (compile nil"
      " '(lambda () (macrolet ((two () 2)) (symbol-macrolet ((s 3)) (list (walked-meaning (two)) (walked-meaning"
      " s) (compiled-meaning (two)) (compiled-meaning s))))))) (macrolet ((two () 2)) (symbol-macrolet ((s 3))"
      " (list (walked-meaning (two)) (walked-meaning s) (compiled-meaning (two)) (compiled-meaning s))))"
      " (macrolet ((two () 2)) (funcall (macro-function 'compiled-meaning) '(compiled-meaning (two)) nil)))",
      "((2 3 2 3) (2 3 2 3) '(TWO))" },
    /* a function that the machine has an instruction for is defined again, in each of the ways there are,
     * and is the one that compiled code calls, with arguments that the instruction would have taken for
     * itself; put back, it is the function in C again */
    { "(defun peek (v) (svref v 0)) (defvar *svref* #'svref) (list (compile 'peek) (peek (vector 9)))",
      "(PEEK 9)" },
    /* A comparison that is only there for the jump after it, with its name given another function: the
     * jump is taken on what that function says, either way, for numbers too, which the instruction would
     * otherwise compare itself. The names are put right again by the function in C itself, since SETF is
     * Lisp, and Lisp compares. */
    { "(let ((less (symbol-function '<)) (none (symbol-function 'null)) (same (symbol-function 'eq))"
      " (pair (symbol-function 'cons))"
      " (f (compile nil '(lambda (x y) (list (if (< x y) 'less 'not-less) (if (< x 2) 'short 'long)"
      " (if (null x) 'none 'some) (if (eq x y) 'same 'other) (car (cons x y)))))))"
      " (let ((backwards (lambda (a b) (funcall less (if (listp b) (length b) b) (if (listp a) (length a) a))))"
      " (nothing (lambda (a) (if (listp a) (funcall same (car a) 'nothing) nil)))"
      " (opposite (lambda (a b) (if (funcall same a b) nil t))) (turned (lambda (a b) (funcall pair b a)))"
      " (one '(a)))"
      " (list (funcall f 1 2)"
      " (unwind-protect (progn (cl::%set-symbol-function '< backwards) (cl::%set-symbol-function 'null nothing)"
      " (cl::%set-symbol-function 'eq opposite) (cl::%set-symbol-function 'cons turned)"
      " (list (funcall f '(nothing) '(1 2)) (funcall f '(1 2) '(nothing)) (funcall f 5 1) (funcall f one one)))"
      " (cl::%set-symbol-function '< less) (cl::%set-symbol-function 'null none) (cl::%set-symbol-function 'eq same)"
      " (cl::%set-symbol-function 'cons pair))"
      " (funcall f 2 3))))",
      "((LESS SHORT SOME OTHER 1) ((NOT-LESS LONG NONE SAME (1 2)) (LESS LONG SOME SAME (NOTHING))"
      " (LESS SHORT SOME SAME 1) (NOT-LESS LONG SOME OTHER (A))) (LESS LONG SOME OTHER 2))" },
    { "(unwind-protect (progn (setf (symbol-function 'svref) (lambda (v i) (values (list 'set (length v) i) 'and-more)))"
      " (multiple-value-list (peek (vector 5)))) (setf (symbol-function 'svref) *svref*))",
      "((SET 1 0) AND-MORE)" },
    { "(unwind-protect (progn (defun svref (v i) (list 'walked (length v) i)) (peek (vector 6)))"
      " (setf (symbol-function 'svref) *svref*))",
      "(WALKED 1 0)" },
    { "(unwind-protect (progn (setf (symbol-function 'svref) #'list) (cdr (peek (vector 4))))"
      " (setf (symbol-function 'svref) *svref*))",
      "(0)" },
    { "(unwind-protect (progn (eval '(defun svref (v i) (list 'compiled (length v) i))) (peek (vector 7)))"
      " (setf (symbol-function 'svref) *svref*))",
      "(COMPILED 1 0)" },
    { "(unwind-protect (progn (eval '(defmacro svref (v i) (list 'list v i)))"
      " (handler-case (peek (vector 8)) (error (c) (princ-to-string c)))) (setf (symbol-function 'svref) *svref*))",
      "\"#<MACRO SVREF> is not a function, and cannot be called like one\"" },
    { "(list (peek (vector 3)) (eq #'svref *svref*) (handler-case (peek 5) (error (c) (princ-to-string c))))",
      "(3 T \"SVREF wants a simple vector, and 5 is not one\")" },
    /* how long a form took goes to where things are written, and its values come back */
    { "(let* ((values nil) (said (with-output-to-string (*trace-output*) (setq values (multiple-value-list (time (floor 7 2))))))) (list values (subseq said (- (length said) 14))))",
      "((3 1) \" milliseconds\n\")" },
    /* whatever a form does, it leaves the stack of its function as deep as it found it: what it took for
       a record, for the values of a form or for arguments that were never used is given back, whichever way
       control went. The compiler counts those words as it writes the code, and here they are counted again. */
    { "(defun left-behind (form) (funcall (compile nil (list 'lambda nil (list 'let '((before (cl::%stack-depth))) form '(- (cl::%stack-depth) before))))))",
      "LEFT-BEHIND" },
    { "(mapcar #'left-behind '((tagbody (funcall (lambda () (go out))) out)"
      " (block b (funcall (lambda () (return-from b 1))))"
      " (block b (let ((f (lambda () (return-from b 1)))) (if (car (list nil)) (funcall f)) 2))"
      " (tagbody (let ((f (lambda () (go out)))) (if (car (list nil)) (funcall f))) out)"
      " (block b (list 1 2 (if (car (list t)) (return-from b 3) 4)))"
      " (tagbody (list 1 2 (if (car (list t)) (go out) 4)) out)"
      " (dotimes (i 3) (list i (if (= i 1) (return 5))))))",
      "(0 0 0 0 0 0 0)" },
    { "(mapcar #'left-behind '((catch 'c (list 1 2 (throw 'c 3))) (catch 'c 1)"
      " (handler-case (list 1 2 (error \"no\")) (error (c) c)) (handler-case 1 (error (c) c))"
      " (handler-case (values 1 2) (error (c) c) (:no-error (a b) (list a b)))"
      " (handler-case (list 1 (car 5)) (program-error () 1) (type-error () 2) (error () 3))"
      " (unwind-protect (list 1 2) (list 3)) (catch 'c (unwind-protect (list 1 (throw 'c 1)) (list 3)))"
      " (let ((*package* *package*)) (catch 'c (list 1 (throw 'c 1))))))",
      "(0 0 0 0 0 0 0 0 0)" },
    { "(mapcar #'left-behind '((multiple-value-call #'list (values 1 2) (values) (values 3 4 5))"
      " (multiple-value-list (multiple-value-prog1 (values 1 2) (list 3)))"
      " (multiple-value-bind (a b c) (values 1 2) (list a b c))"
      " (list 1 (multiple-value-call #'+ (values 1 2) 3))"
      " (funcall (lambda (a &optional (b 2) &rest c &key d) (list a b c d)) 1 5 :d 2)))",
      "(0 0 0 0 0)" },
    /* a function that makes a record, called by compiled code that has a special variable bound: when it
       returns, it undoes what it bound itself and nothing of its caller's */
    { "(defvar *kept* 0) (defvar *within* nil) (defun inner (x) (catch 'c (let ((*within* x)) (+ x *kept*))))"
      " (compile 'inner)"
      " (funcall (compile nil '(lambda () (let ((*kept* 1)) (list (inner 5) *kept* (let ((*kept* 2)) (list (inner 6) *kept*)) *kept*)))))",
      "(6 1 (8 2) 1)" },
    /* the same for one whose arguments C has to sort out, which is where its record of them begins */
    { "(defun keyed (x &optional (y 1) &key z) (catch 'c (let ((*within* x)) (list x y z *kept*))))"
      " (compile 'keyed)"
      " (funcall (compile nil '(lambda () (let ((*kept* 1)) (list (keyed 5) (keyed 5 2 :z 3) *kept*"
      " (handler-case (keyed 5 2 :w 3) (error () 'refused)) (handler-case (keyed) (error () 'refused)) *kept*)))))",
      "((5 1 NIL 1) (5 2 3 1) 1 REFUSED REFUSED 1)" },
    /* The texts from here on are in this table for what they cost and not for what they need. They ask nothing
       of the evaluator that the texts of its own table do not ask, and call functions of lisp/boot.lisp, which
       are compiled here like any other. In the boot that collects at every safe point a text of the evaluator's
       is a collection for every call that it comes to, some thousand for each of these, and a text of this
       table is two hundred at most. */
    /* EVERY, SOME, NOTANY and NOTEVERY ask about the elements of several sequences, of any kinds together, as far as
       the shortest goes (issue #328) */
    { "(list (every #'< '(1 2) #(3 4)) (every #'< '(1 5) #(3 4)) (every #'char= \"ab\" '(#\\a #\\b #\\c)) (some"
      " #'eql \"ab\" '(1)) (some (lambda (a b) (if (char= a b) (list a b))) \"abc\" '(#\\x #\\b)) (notany"
      " #'evenp '(1 3)) (notany #'> '(1 2) #(0 3 9)) (notevery #'evenp #(2 3)) (notevery #'char= \"ab\" \"abc\")"
      " (handler-case (notany #'evenp 5) (type-error (c) (type-error-datum c))) (handler-case (every #'= '(1)"
      " 'a) (type-error (c) (type-error-datum c))))",
      "(T NIL T NIL (#\\b #\\b) T NIL T NIL 5 A)" },
    /* CONCATENATE takes sequences of any kinds and makes any kind that MAKE-SEQUENCE makes, and so does MAP (issues
       #331 and #474) */
    { "(list (concatenate 'list \"ab\" #(1) '(c)) (concatenate 'vector \"ab\" '(1)) (concatenate"
      " 'vector) (concatenate 'string '(#\\a) #(#\\b) \"c\") (concatenate 'bit-vector #*10 '(1))"
      " (concatenate '(vector * 3) '(1) #(2 3)) (map 'bit-vector #'logxor #*1100 '(1 0 1 0)) (handler-case"
      " (concatenate '(vector * 3) '(1)) (type-error (c) (type-error-datum c))) (handler-case (concatenate"
      " 'fixnum '(1)) (type-error (c) (type-error-datum c))) (handler-case (concatenate 'list '(1) 5)"
      " (type-error (c) (type-error-datum c))))",
      "((#\\a #\\b 1 C) #(#\\a #\\b 1) #() \"abc\" #*101 #(1 2 3) #*0110 1 FIXNUM 5)" },
    /* BOOLE with its sixteen operations, the six that have a function of their own, and the questions about the bits
       of an integer (issue #412) */
    { "(list (mapcar (lambda (op) (boole op 12 10)) (list boole-clr boole-set boole-1 boole-2 boole-c1 boole-c2"
      " boole-and boole-ior boole-xor boole-eqv boole-nand boole-nor boole-andc1 boole-andc2 boole-orc1"
      " boole-orc2)) (list (logandc1 12 10) (logandc2 12 10) (logorc1 12 10) (logorc2 12 10) (lognand 12 10)"
      " (lognor 12 10) (logeqv 12 10) (logeqv)) (list (logbitp 3 10) (logbitp 2 10) (logbitp 99 -1) (logtest 12"
      " 3) (logtest 12 4) (logcount 13) (logcount -13) (integer-length 255) (integer-length -256)"
      " (integer-length most-negative-fixnum)))",
      "((0 -1 12 10 -13 -11 8 14 6 -7 -9 -15 2 4 -5 -3) (2 4 -5 -3 -9 -15 -7 -1) (T NIL T NIL T 3 2 8 8 62))" },
    /* GCD and LCM, SIGNUM, and what an integer and a float are to the kinds of number that are not here (issue #412) */
    { "(list (gcd) (gcd 12 -18) (gcd 0 5) (gcd most-negative-fixnum 6) (lcm) (lcm 4 -6) (lcm 3 0) (signum -7)"
      " (signum 2.5) (signum -0.0) (signum -3d0) (numerator -3) (denominator -3) (conjugate 1.5) (realp 1.5)"
      " (rationalp 1.5) (rationalp 2) (complexp 2) (handler-case (gcd 1.5) (type-error (c) (type-error-datum"
      " c))) (handler-case (logbitp -1 1) (type-error (c) (type-error-datum c))) (handler-case (boole 16 1 1)"
      " (type-error (c) (type-error-datum c))))",
      "(0 6 5 2 1 12 0 -1 1.0 -0.0 -1.0d0 -3 1 1.5 T NIL T NIL 1.5 -1 16)" },
    /* a warning is written to *ERROR-OUTPUT* and what TIME says to *TRACE-OUTPUT*, and neither to *STANDARD-OUTPUT* */
    { "(list (with-output-to-string (*standard-output*) (let ((*error-output* (make-broadcast-stream))) (warn \"unseen\")))"
      " (with-output-to-string (e) (let ((*error-output* e)) (warn \"~A is low\" 'fuel)))"
      " (let* ((said nil) (told (with-output-to-string (o) (let ((*trace-output* o))"
      " (setq said (with-output-to-string (*standard-output*) (time (+ 1 2))))))))"
      " (list said (not (null (search \"milliseconds\" told))))))",
      "(\"\" \"warning: FUEL is low\n\" (\"\" T))" },
    /* T for a stream is *TERMINAL-IO*, which *QUERY-IO* and *DEBUG-IO* stand for; NIL is *STANDARD-OUTPUT*, and so is the T of FORMAT */
    { "(with-output-to-string (o) (with-input-from-string (i \"typed\") (let ((*terminal-io* (make-two-way-stream i o)))"
      " (write-string \"t:\" t) (write-string (read-line t) t) (write-string \"/q\" *query-io*) (write-string \"/d\" *debug-io*)"
      " (let ((*standard-output* (make-broadcast-stream))) (write-string \"lost\" nil) (format t \"lost too\") (write-char #\\. t)))))",
      "\"t:typed/q/d.\"" },
    /* a stream that gives lines gives characters and forms: a form goes on over as many lines as it takes, what is left of a line is the next to be read, CLEAR-INPUT forgets it, and nothing waits for a line that READ-CHAR-NO-HANG and LISTEN would have to wait for */
    { "(let* ((lines (list \"(a\" \" b) c\" \"rest of it\" \"x\" \"typed and forgotten\" \"(1 2\"))"
      " (s (clara:make-stream :read-line (lambda () (pop lines)))))"
      " (list (read s) (read-char s) (listen s) (read-line s) (listen s) (read-line s) (read-char s) (read-char-no-hang s)"
      " (read-char-no-hang s) (progn (peek-char nil s) (clear-input s))"
      " (handler-case (read s) (end-of-file (c) (princ-to-string c))) (read s nil :end) (interactive-stream-p s)))",
      "((A B) #\\c T \"\" NIL \"rest of it\" #\\x #\\Newline NIL NIL \"the text ends inside a list\" :END T)" },
    /* WITH-INPUT-FROM-STRING evaluates what stands behind the string in the order in which it is written, tells the place of :INDEX how far the reading came when the forms end by themselves, and closes the stream */
    { "(let ((order nil) (i :unset) (j :unset) (kept nil))"
      " (list (with-input-from-string (s \"abcdef\" :end (progn (push :end order) 4) :index i :start (progn (push :start order) 1))"
      " (setq kept s) (list (read-char s) (read-char s)))"
      " (reverse order) i (catch 'out (with-input-from-string (s \"abc\" :index j) (read-char s) (throw 'out :thrown)))"
      " j (open-stream-p kept) (read-char kept nil :closed)))",
      "((#\\b #\\c) (:END :START) 3 :THROWN :UNSET NIL :CLOSED)" },
    /* a stream that is closed, a synonym stream that leads to itself, a stream that is asked for what it has not, and a character that is put back and was not the last one read */
    { "(let ((o (make-string-output-stream)) (w (make-string-output-stream))"
      " (two (make-two-way-stream (make-string-input-stream \"x\") (make-string-output-stream))))"
      " (close o) (close two) (set 'looping (make-synonym-stream 'looping))"
      " (list (handler-case (write-char #\\a o) (error (c) (princ-to-string c)))"
      " (handler-case (read-char two) (error (c) (princ-to-string c)))"
      " (handler-case (write-char #\\a (symbol-value 'looping)) (error (c) (princ-to-string c)))"
      " (handler-case (read-char w) (type-error (c) (eq (type-error-datum c) w)))"
      " (handler-case (read-char 5) (type-error (c) (princ-to-string c)))"
      " (handler-case (with-input-from-string (s \"ab\") (read-char s) (unread-char #\\z s)) (error (c) (princ-to-string c)))))",
      "(\"a stream that is closed takes nothing more\" \"a stream that is closed gives nothing more\" \"a synonym stream that leads back to itself is no stream to write to or to read from\" T \"5 is not a stream that can be read from\" \"UNREAD-CHAR puts back the character that was read last, and #\\\\z is not that\")" },
    /* READ passes over a form that cannot be read, and takes the blank behind a form along, which READ-PRESERVING-WHITESPACE leaves; the reader says so in a value when the text stops short and whoever asks can get more of it */
    { "(list (with-input-from-string (s \"nopackage:sym next\") (list (handler-case (read s) (error () :refused)) (read s)))"
      " (with-input-from-string (s \") next\") (list (handler-case (read s) (reader-error () :refused)) (read s)))"
      " (with-input-from-string (s \"(a #.(car 5) b) next\") (list (handler-case (read s) (error () :refused)) (read s)))"
      " (with-input-from-string (s \"a b\") (list (read-preserving-whitespace s) (read-char s) (read s) (read s nil :end)))"
      " (multiple-value-list (cl::%read-from-string \"(a\" 0 nil nil nil :short)))",
      "((:REFUSED NEXT) (:REFUSED NEXT) (:REFUSED NEXT) (A #\\  B :END) (NIL :SHORT))" },
    /* READ hands the reader a part of a long text, and a longer one when the form goes on behind it: a list of 300 lines, which is longer than two parts, and a part that ends behind a new line that a backslash made a character of a name */
    { "(let ((n 0) (last nil))"
      " (with-input-from-string (s (with-output-to-string (o) (dotimes (i 40) (format o \"(~D \\\"a~%b\\\" |c~%d|)~%\" i))))"
      " (loop (let ((form (read s nil :end))) (when (eq form :end) (return)) (setq last form n (1+ n)))))"
      " (list n (car last) (length (cadr last)) (length (symbol-name (caddr last)))"
      " (with-input-from-string (s (concatenate 'string (make-string 510 :initial-element #\\Space) \"ab\\\\\" (string #\\Newline) \"cd rest\"))"
      " (let ((name (symbol-name (read s)))) (list (length name) (char name 2) (read s))))"
      " (with-input-from-string (s (with-output-to-string (o) (write-string \"(\" o) (dotimes (i 300) (print i o))"
      " (write-string \") after\" o))) (list (length (read s)) (read s)))))",
      "(40 39 3 3 (5 #\\Newline REST) (300 AFTER))" },
    /* a question is asked at the terminal that *TERMINAL-IO* is, and what was typed before it and not read is no answer to it: the n that is left of the first line would be one */
    { "(let* ((lines (list \"xn\" \"y\")) (heard nil)"
      " (*terminal-io* (clara:make-stream :write-string (lambda (text) (setq heard (cons text heard)))"
      " :read-line (lambda () (pop lines)))))"
      " (list (read-char *query-io*) (y-or-n-p \"Go on?\") (cl::%join (reverse heard))))",
      "(#\\x T \"Go on? (y or n) \")" },
    /* the printer writes a stream as its kind and its address, and END-OF-FILE keeps the stream */
    { "(let* ((in (make-string-input-stream \"\"))"
      " (texts (mapcar #'prin1-to-string (list in *query-io* *standard-output* (make-broadcast-stream)))))"
      " (list (mapcar (lambda (text) (subseq text 0 (1+ (position #\\{ text)))) texts)"
      " (handler-case (read-char in) (stream-error (c) (list (eq (stream-error-stream c) in) (princ-to-string c))))"
      " (synonym-stream-symbol *query-io*)"
      " (handler-case (synonym-stream-symbol in) (type-error (c) (type-error-expected-type c)))))",
      "((\"#<STRING-STREAM {\" \"#<SYNONYM-STREAM *TERMINAL-IO* {\" \"#<STREAM {\" \"#<BROADCAST-STREAM {\") (T \"#<STRING-STREAM {...}> has nothing more to read\") *TERMINAL-IO* SYNONYM-STREAM)" },
    /* a condition of the reader keeps its stream: the one that READ had the text from, or a stream that reads the rest of the string that was read by itself, the same one each time it is asked for */
    { "(list (with-input-from-string (s \") x\") (handler-case (read s) (reader-error (c) (list (eq (stream-error-stream c) s) (read s)))))"
      " (with-input-from-string (s \"(a\") (handler-case (read s) (end-of-file (c) (eq (stream-error-stream c) s))))"
      " (handler-case (read-from-string \") rest\") (reader-error (c) (let ((s (stream-error-stream c)))"
      " (list (eq s (stream-error-stream c)) (read s)))))"
      " (handler-case (read-from-string \"(a\") (end-of-file (c) (read-char (stream-error-stream c) nil :end)))"
      " (handler-case (stream-error-stream (make-condition 'stream-error)) (error (c) (princ-to-string c))))",
      "((T X) T (T REST) :END \"the slot STREAM of #<STREAM-ERROR> has no value\")" },
    /* a two-way stream and a broadcast stream, :START and :END of what is written, a string with a fill pointer that is written to, and WITH-OPEN-STREAM */
    { "(let ((a (make-string-output-stream)) (b (make-string-output-stream))"
      " (filled (make-array 16 :element-type 'character :fill-pointer 0)))"
      " (list (with-input-from-string (i \"xyz\") (let ((two (make-two-way-stream i (make-broadcast-stream a b))))"
      " (write-char (read-char two) two) (write-string (read-line two) two :start 1) (write-line \"0123\" two :end 2)"
      " (list (input-stream-p two) (output-stream-p two) (eq (two-way-stream-input-stream two) i)"
      " (length (broadcast-stream-streams (two-way-stream-output-stream two))))))"
      " (get-output-stream-string a) (get-output-stream-string b)"
      " (multiple-value-list (with-output-to-string (o filled) (write-string \"filled up\" o) (values 1 2))) filled"
      " (let ((kept nil)) (list (with-open-stream (s (make-string-input-stream \"abc\")) (setq kept s) (read-char s))"
      " (open-stream-p kept)))))",
      "((T T T 2) \"xz01\n\" \"xz01\n\" (1 2) \"filled up\" (#\\a NIL))" },
    /* a readtable says what becomes of the letters of a name that nothing escaped (READTABLE-CASE): the reader asks for every symbol, and not for a number, a character or the letters of a #x */
    { "(list (mapcar (lambda (how) (let ((*readtable* (copy-readtable nil))) (setf (readtable-case *readtable*) how)"
      " (mapcar (lambda (x) (symbol-name (read-from-string x))) '(\"zebra\" \"Zebra\" \"ZEBRA\" \"zebr\\\\a\" \"Zebr\\\\A\"))))"
      " '(:upcase :downcase :preserve :invert))"
      " (let ((*readtable* (copy-readtable))) (setf (readtable-case *readtable*) :invert)"
      " (list (read-from-string \"1e2\") (read-from-string \"#xff\") (symbol-name (read-from-string \"#:abC\"))"
      " (eq (read-from-string \"cl:car\") 'car) (read-from-string \"#\\\\a\")"
      " (with-input-from-string (in \"(setf (readtable-case *readtable*) :preserve) Abc\")"
      " (eval (read in)) (symbol-name (read in))))))",
      "(((\"ZEBRA\" \"ZEBRA\" \"ZEBRA\" \"ZEBRa\" \"ZEBRA\") (\"zebra\" \"zebra\" \"zebra\" \"zebra\" \"zebrA\") (\"zebra\" \"Zebra\" \"ZEBRA\" \"zebra\" \"ZebrA\") (\"ZEBRA\" \"Zebra\" \"zebra\" \"ZEBRa\" \"ZebrA\")) (100.0 255 \"abC\" T #\\a \"Abc\"))" },
    /* the printer writes a name so that the readtable reads the same name back: bars around the letters that the reader would change, capitals for small letters under :DOWNCASE, and every letter of a name of one case turned around under :INVERT */
    { "(mapcar (lambda (how) (let ((*readtable* (copy-readtable nil))) (setf (readtable-case *readtable*) how)"
      " (list (mapcar (lambda (name) (list (prin1-to-string (make-symbol name)) (princ-to-string (make-symbol name))))"
      " '(\"ZEBRA\" \"zebra\" \"Zebra\" \"a b\"))"
      " (every (lambda (name) (let ((symbol (intern name \"KEYWORD\"))) (eq symbol (read-from-string (prin1-to-string symbol)))))"
      " '(\"ZEBRA\" \"zebra\" \"Zebra\" \"a b\" \"1E5\" \"x:y\")))))"
      " '(:upcase :downcase :preserve :invert))",
      "((((\"#:ZEBRA\" \"ZEBRA\") (\"#:|zebra|\" \"zebra\") (\"#:|Zebra|\" \"Zebra\") (\"#:|a b|\" \"a b\")) T) (((\"#:|ZEBRA|\" \"ZEBRA\") (\"#:ZEBRA\" \"ZEBRA\") (\"#:|Zebra|\" \"ZEBRA\") (\"#:|a b|\" \"A B\")) T) (((\"#:ZEBRA\" \"ZEBRA\") (\"#:zebra\" \"zebra\") (\"#:Zebra\" \"Zebra\") (\"#:|a b|\" \"a b\")) T) (((\"#:zebra\" \"zebra\") (\"#:ZEBRA\" \"ZEBRA\") (\"#:Zebra\" \"Zebra\") (\"#:|a b|\" \"A B\")) T))" },
    /* a readtable as an object: COPY-READTABLE makes one or makes one like another, READTABLE-CASE refuses what is no readtable and what is no case, the standard readtable is not changed and WITH-STANDARD-IO-SYNTAX binds it, the printer writes its address, LOAD binds *READTABLE*, READ-DELIMITED-LIST reads up to a character and passes over a comment before it, and the readtable that a program may change is not the standard one, which (copy-readtable nil) copies whatever the current one says */
    { "(let ((rt (copy-readtable)))"
      " (list (readtablep rt) (readtablep 5) (eq rt *readtable*) (setf (readtable-case rt) :invert) (readtable-case (copy-readtable rt))"
      " (readtable-case (copy-readtable nil)) (eq (copy-readtable nil rt) rt) (readtable-case rt)"
      " (let ((text (prin1-to-string rt))) (subseq text 0 (1+ (position #\\{ text))))"
      " (handler-case (readtable-case 5) (type-error (c) (list (type-error-datum c) (type-error-expected-type c))))"
      " (handler-case (setf (readtable-case rt) :up) (type-error (c) (list (type-error-datum c) (type-error-expected-type c))))"
      " (handler-case (copy-readtable nil 5) (type-error (c) (type-error-datum c)))"
      " (handler-case (with-standard-io-syntax (setf (readtable-case *readtable*) :invert)) (error (c) (princ-to-string c)))"
      " (let ((*readtable* (copy-readtable))) (setf (readtable-case *readtable*) :downcase)"
      " (list (with-standard-io-syntax (symbol-name (read-from-string \"abc\"))) (symbol-name (read-from-string \"ABC\"))))"
      " (let ((*readtable* (copy-readtable)))"
      " (cl::%load-text \"(setq *readtable* (copy-readtable nil)) (setf (readtable-case *readtable*) :preserve)\" \"a text\")"
      " (readtable-case *readtable*))"
      " (with-input-from-string (in \"1 (2 a) ; a note\n #| b #| c |# |# \\\"x\\\" #(3) ; the end\n]y\") (list (read-delimited-list #\\] in) (read-char in)))"
      " (with-input-from-string (in \"1 2\") (handler-case (read-delimited-list #\\) in) (end-of-file () :end)))"
      " (eq *readtable* (with-standard-io-syntax *readtable*))"
      " (let ((*readtable* (copy-readtable))) (setf (readtable-case *readtable*) :invert)"
      " (list (readtable-case (copy-readtable nil)) (readtable-case (copy-readtable))))))",
      "(T NIL NIL :INVERT :INVERT :UPCASE T :UPCASE \"#<READTABLE {\" (5 READTABLE) (:UP (MEMBER :UPCASE :DOWNCASE :PRESERVE :INVERT)) 5 \"the standard readtable is not to be changed: COPY-READTABLE makes one that can be\" (\"ABC\" \"abc\") :UPCASE ((1 (2 A) \"x\" #(3)) #\\y) :END NIL (:UPCASE :INVERT))" },
    /* the printer writes an integer in the base that *PRINT-BASE* holds, and with *PRINT-RADIX* it says which: a point after one in tens, #b, #o, #x or #NNr before another; a float is in tens always */
    { "(list (let ((*print-base* 16)) (prin1-to-string '(255 -255 \"10\" #\\a 1.5 0))) (let ((*print-radix* t)) (mapcar"
      " (lambda (base) (let ((*print-base* base)) (prin1-to-string '(10 -10 1.5)))) '(2 8 10 16 3 36))) (let"
      " ((*print-base* 16) (*print-radix* t)) (princ-to-string 255)))",
      "(\"(FF -FF \\\"10\\\" #\\\\a 1.5 0)\" (\"(#b1010 #b-1010 1.5)\" \"(#o12 #o-12 1.5)\" \"(10. -10. 1.5)\" \"(#xA #x-A 1.5)\" \"(#3r101 #3r-101 1.5)\" \"(#36rA #36r-A 1.5)\") \"#xFF\")" },
    /* *PRINT-CASE* turns the capitals of a name, and of the printer's own words; *PRINT-GENSYM* leaves the #: off a symbol that is in no package; *PRINT-ESCAPE* is what PRIN1 and PRINC bind, and what WRITE asks */
    { "(list (let ((*print-case* :downcase)) (list (prin1-to-string '(abc |Abc| :key nil t #\\Newline \"ABC\" car))"
      " (princ-to-string '|Abc|) (prin1-to-string #'car))) (let ((*print-case* :capitalize)) (prin1-to-string"
      " '(foo-bar foo1bar |a| :key one-2three))) (let ((*print-gensym* nil)) (list (prin1-to-string (make-symbol \"G\"))"
      " (prin1-to-string :k))) (let ((*print-escape* nil)) (list (write-to-string '(\"a b\" #\\a |a b| :k))"
      " (prin1-to-string \"a\") (princ-to-string \"a\"))) (let ((*print-escape* t)) (list (princ-to-string \"a\")"
      " (write-to-string \"a\"))))",
      "((\"(abc |Abc| :key nil t #\\\\Newline \\\"ABC\\\" car)\" \"abc\" \"#<function car>\") \"(Foo-Bar Foo1bar |a| :Key One-2three)\" (\"G\" \":K\") (\"(a b a a b K)\" \"\\\"a\\\"\" \"a\") (\"a\" \"\\\"a\\\"\"))" },
    /* a name that could be read as a number has bars: one that is a number in tens, and one that is a number in the base that the printer writes in */
    { "(mapcar (lambda (base) (let ((*print-base* base)) (prin1-to-string '(|101| face |1F| |7| zz |+1| |1.5|"
      " |1E5|)))) '(2 10 16 36))",
      "(\"(|101| FACE |1F| |7| ZZ |+1| |1.5| |1E5|)\" \"(|101| FACE |1F| |7| ZZ |+1| |1.5| |1E5|)\" \"(|101| |FACE| |1F| |7| ZZ |+1| |1.5| |1E5|)\" \"(|101| |FACE| |1F| |7| |ZZ| |+1| |1.5| |1E5|)\")" },
    /* *PRINT-LEVEL*: a list or a vector that lies deeper than that is a #, and nothing else is */
    { "(list (let ((*print-level* 1)) (prin1-to-string '(1 (2 (3)) #(4 (5)) \"s\" . 6))) (let ((*print-level* 0))"
      " (mapcar #'prin1-to-string '((1) 1 \"s\" #(1) nil a))) (let ((*print-level* 2)) (prin1-to-string '(1 (2 (3 (4)))"
      " #(5 #(6 #(7)))))))",
      "(\"(1 # # \\\"s\\\" . 6)\" (\"#\" \"1\" \"\\\"s\\\"\" \"#\" \"NIL\" \"A\") \"(1 (2 #) #(5 #))\")" },
    /* *PRINT-LENGTH*: what a list, a vector or a row of an array has beyond that many is three points, a string and a vector of bits are written whole, and each dimension of an array is a level */
    { "(list (let ((*print-length* 2)) (mapcar #'prin1-to-string '((1 2 3) (1 2) (1 2 . 3) (1 . 2) #(1 2 3) #(1 2)"
      " \"abc\" #*101))) (let ((*print-length* 0)) (mapcar #'prin1-to-string '((1) nil #() #(1) (1 . 2)))) (let"
      " ((*print-level* 1) (*print-length* 1)) (prin1-to-string (make-array '(2 2) :initial-contents '((1 2) (3 4)))))"
      " (let ((*print-length* 1)) (prin1-to-string (make-array '(2 2) :initial-contents '((1 2) (3 4))))) (let"
      " ((*print-level* 1)) (prin1-to-string (make-array '(2 2) :initial-contents '((1 2) (3 4))))) (let"
      " ((*print-level* 0)) (prin1-to-string (make-array '(2 2) :initial-contents '((1 2) (3 4))))))",
      "((\"(1 2 ...)\" \"(1 2)\" \"(1 2 . 3)\" \"(1 . 2)\" \"#(1 2 ...)\" \"#(1 2)\" \"\\\"abc\\\"\" \"#*101\") (\"(...)\" \"NIL\" \"#()\" \"#(...)\" \"(...)\") \"#2A(# ...)\" \"#2A((1 ...) ...)\" \"#2A(# #)\" \"#\")" },
    /* *PRINT-ARRAY*: without it an array is its type, as TYPE-OF says it, and its address; a string is written all the same */
    { "(let ((*print-array* nil)) (mapcar (lambda (x) (let ((text (prin1-to-string x))) (subseq text 0 (1+ (or"
      " (position #\\{ text) (1- (length text))))))) (list #(1 2) \"str\" (make-array '(2 2)) #*101 (make-array 2"
      " :fill-pointer 1) (make-array 3 :element-type 'bit :fill-pointer 2) (make-array '(2 2) :adjustable t)"
      " (make-array nil) (list 1 #(2)))))",
      "(\"#<(SIMPLE-VECTOR 2) {\" \"\\\"str\\\"\" \"#<(SIMPLE-ARRAY T (2 2)) {\" \"#<(SIMPLE-BIT-VECTOR 3) {\" \"#<(VECTOR T 2) {\" \"#<(BIT-VECTOR 3) {\" \"#<(ARRAY T (2 2)) {\" \"#<(SIMPLE-ARRAY T NIL) {\" \"(1 #<(SIMPLE-VECTOR 1) {\")" },
    /* *PRINT-READABLY*: everything is written to be read back, whatever the other variables say, and what has no such text is refused with a PRINT-NOT-READABLE that holds it, before anything is written; PRINC and ~A ask for no such thing, and neither does what a condition says */
    { "(let ((*print-readably* t)) (list (prin1-to-string \"a\") (princ-to-string \"a\") (write-to-string '(1 #\\a |x y|"
      " \"s\") :escape nil) (let ((*print-gensym* nil)) (prin1-to-string (make-symbol \"G\"))) (let ((*print-level* 0)"
      " (*print-length* 0) (*print-array* nil)) (prin1-to-string '(1 #(2 (3))))) (format nil \"~A\" #'car)"
      " (princ-to-string #'car) (handler-case (prin1-to-string #'car) (print-not-readable (c) (eq"
      " (print-not-readable-object c) #'car))) (handler-case (format nil \"~S\" (list 1 (make-hash-table)))"
      " (print-not-readable (c) (hash-table-p (print-not-readable-object c)))) (handler-case (print #'car)"
      " (print-not-readable () :refused)) (handler-case (error \"~S\" #'car) (error (c) (princ-to-string c)))))",
      "(\"\\\"a\\\"\" \"a\" \"(1 #\\\\a |x y| \\\"s\\\")\" \"#:G\" \"(1 #(2 (3)))\" \"#<FUNCTION CAR>\" \"#<FUNCTION CAR>\" T T :REFUSED \"#<FUNCTION CAR>\")" },
    /* PRINT-NOT-READABLE keeps the object, wherever it stood in what was to be written, and says so in words */
    { "(list (handler-case (write-to-string #'car :readably t) (print-not-readable (c) (list (eq"
      " (print-not-readable-object c) #'car) (princ-to-string c)))) (handler-case (write-to-string (list (find-package"
      " \"COMMON-LISP\")) :readably t) (print-not-readable (c) (packagep (print-not-readable-object c)))) (handler-case"
      " (error 'print-not-readable :object 5) (error (c) (print-not-readable-object c))))",
      "((T \"#<FUNCTION CAR> has no text that reads back as the same object, which *PRINT-READABLY* asks for\") T 5)" },
    /* WRITE and WRITE-TO-STRING bind the variables that their keywords name, and no others */
    { "(list (write-to-string 255 :base 16 :radix t) (write-to-string 'abc :case :downcase) (write-to-string \"a\""
      " :escape nil) (write-to-string '(1 (2 (3)) 4) :level 1 :length 2) (write-to-string (make-symbol \"G\") :gensym"
      " nil) (let ((text (write-to-string #(1) :array nil))) (subseq text 0 18)) (with-output-to-string (s) (write 10"
      " :stream s :base 2) (write 'a :stream s :escape nil :case :downcase)) (write-to-string 1 :pretty nil :circle"
      " nil :lines nil :miser-width nil :right-margin nil) (let ((*print-base* 16)) (write-to-string 255 :base 10"
      " :radix nil)) (let ((*print-level* 0)) (write-to-string '(1) :level nil)))",
      "(\"#xFF\" \"abc\" \"a\" \"(1 # ...)\" \"G\" \"#<(SIMPLE-VECTOR 1\" \"1010a\" \"1\" \"255\" \"(1)\")" },
    /* a keyword of theirs with a value that its variable cannot hold is a TYPE-ERROR; the five of the pretty printer
       are taken, and the object is written as ever while lisp/pprint.lisp is not loaded; and :CIRCLE is taken */
    { "(list (handler-case (write-to-string 1 :base 1) (type-error (c) (list (type-error-datum c)"
      " (type-error-expected-type c)))) (handler-case (write-to-string 1 :case :up) (type-error (c) (list"
      " (type-error-datum c) (type-error-expected-type c)))) (handler-case (write-to-string 1 :level -1)"
      " (type-error (c) (list (type-error-datum c) (type-error-expected-type c)))) (handler-case"
      " (write-to-string 1 :length 'x) (type-error (c) (type-error-datum c))) (write-to-string '(1 2) :pretty t"
      " :right-margin 1 :miser-width 1 :lines 1 :pprint-dispatch nil) (handler-case (write-to-string 1 :circle"
      " t) (error (c) (princ-to-string c))) (handler-case (write-to-string 1 :bogus t) (error (c)"
      " (princ-to-string c))) (handler-case (write-to-string 1 :base) (error (c) (princ-to-string c))))",
      "((1 (INTEGER 2 36)) (:UP (MEMBER :UPCASE :DOWNCASE :CAPITALIZE)) (-1 (OR NULL (INTEGER 0))) X \"(1 2)\""
      " \"1\" \"#<FUNCTION"
      " WRITE-TO-STRING> does not take the keyword argument :BOGUS\" \"#<FUNCTION WRITE-TO-STRING> got an odd"
      " number of keyword arguments\")" },
    /* a variable that holds what it cannot hold counts as what the standard gives it: the printer refuses nothing, since every error is said with it; and a keyword of WRITE may say again what its variable holds */
    { "(let ((*print-base* 99) (*print-case* :up) (*print-level* -1) (*print-length* 'x) (*print-radix* 5)"
      " (*print-escape* 0)) (list (prin1-to-string '(10 abc (1 (2)))) (write-to-string '(10 \"s\")) (write-to-string 10"
      " :base 99 :case :up :level -1 :length 'x)))",
      "(\"(10. ABC (1. (2.)))\" \"(10. \\\"s\\\")\" \"10.\")" },
    /* what a condition says is made when the condition is made, as the standard has the variables: an error reads the same wherever it comes up, and GENSYM counts in tens */
    { "(let ((*print-base* 16) (*print-radix* t) (*print-case* :downcase) (*print-level* 0) (*print-length* 0)"
      " (*print-escape* nil)) (list (handler-case (error \"~S and ~A in ~D\" '(a \"b\" 255) 255 255) (error (c)"
      " (princ-to-string c))) (handler-case (car 255) (error (c) (princ-to-string c))) (handler-case (symbol-value"
      " 'no-such-variable-here) (error (c) (princ-to-string c))) (handler-case (parse-integer \"ff\") (error (c)"
      " (princ-to-string c))) (handler-case (the-function-that-is-not) (error (c) (princ-to-string c)))"
      " (handler-case (nthcdr -255 nil) (error (c) (princ-to-string c))) (let"
      " ((*gensym-counter* 255)) (symbol-name (gensym \"G\"))) (format nil \"~D ~A ~S\" 255 255 255)))",
      "(\"(A \\\"b\\\" 255) and 255 in 255\" \"CAR wants a list, and 255 is not one\" \"the variable NO-SUCH-VARIABLE-HERE has no value\" \"PARSE-INTEGER found no integer in \\\"ff\\\"\" \"the function THE-FUNCTION-THAT-IS-NOT is not defined\" \"NTHCDR takes a count, an integer that is not negative, and -255 is not one\" \"G255\" \"255 #xFF #xFF\")" },
    /* *READ-BASE*: the digits of the base make an integer, before a float is looked for; a point makes the number one in tens; a name is whatever is neither; and the reader asks at every form */
    { "(list (let ((*read-base* 16)) (mapcar #'read-from-string '(\"ff\" \"10\" \"1e2\" \"10.\" \"1.5\" \"-a\" \"+f\" \"#b11\""
      " \"#10r12\" \"#xff\" \"1e2.\"))) (let ((*read-base* 16)) (mapcar (lambda (text) (symbolp (read-from-string text)))"
      " '(\"g1\" \"1g\" \"f.f\" \"ff\" \"\\\\ff\" \"|ff|\"))) (let ((*read-base* 8)) (list (read-from-string \"17\") (symbolp"
      " (read-from-string \"18\")) (read-from-string \"18.\") (read-from-string \"1.8\"))) (let ((*read-base* 2)) (list"
      " (read-from-string \"101\") (symbolp (read-from-string \"102\")) (read-from-string \"(10 11)\"))) (let ((*read-base*"
      " 36)) (list (read-from-string \"z\") (read-from-string \"10\") (symbolp (read-from-string \"z-z\")))) (let"
      " ((*read-base* 99)) (read-from-string \"10\")) (let ((*read-base* nil)) (read-from-string \"10\")) (let"
      " ((*read-base* 16) (*print-base* 16)) (equal (read-from-string (prin1-to-string '(255 face |FACE| 1.5 \"10\""
      " -16))) '(255 face |FACE| 1.5 \"10\" -16))) (let ((*read-base* 16)) (with-input-from-string (in"
      " \"10 (setq *read-base* 8) 10 10\") (list (read in) (eval (read in)) (read in) (read in)))))",
      "((255 16 482 10 1.5 -10 15 3 12 255 |1E2.|) (T T T NIL T T) (15 T 18 1.8) (5 T (2 3)) (35 36 T) 10 10 T (16 8 8 8))" },
    /* WITH-STANDARD-IO-SYNTAX binds the ten to what the standard gives them, whatever they hold around it, and the
       four of the pretty printer, which changes nothing while lisp/pprint.lisp is not loaded; the one that nothing
       here reads is not there */
    { "(list (with-standard-io-syntax (list *print-base* *print-radix* *print-case* *print-escape*"
      " *print-gensym* *print-array* *print-level* *print-length* *print-readably* *read-base*)) (let"
      " ((*print-base* 2) (*print-radix* t) (*print-case* :downcase) (*print-escape* nil) (*print-gensym* nil)"
      " (*print-array* nil) (*print-level* 0) (*print-length* 0) (*print-readably* nil) (*read-base* 2))"
      " (with-standard-io-syntax (list (prin1-to-string (list 10 'car \"s\" #(1) (make-symbol \"G\")))"
      " (read-from-string \"10\")))) (list *print-base* *print-radix* *print-case* *print-escape* *print-gensym*"
      " *print-array* *print-level* *print-length* *print-readably* *read-base*) (mapcar #'boundp"
      " '(*print-circle* *print-pretty* *print-lines* *print-miser-width* *print-right-margin*"
      " *print-pprint-dispatch* *read-default-float-format*)) (let ((*print-pretty* t) (*print-right-margin* 5)"
      " (*print-miser-width* 5) (*print-lines* 5)) (list (prin1-to-string '(1 2 3 4 5 6))"
      " (with-standard-io-syntax (list *print-pretty* *print-right-margin* *print-miser-width*"
      " *print-lines*)))))",
      "((10 NIL :UPCASE T T T NIL NIL T 10) (\"(10 CAR \\\"s\\\" #(1) #:G)\" 10) (10 NIL :UPCASE T T T NIL NIL"
      " NIL 10) (T T T T T T T) (\"(1 2 3 4 5 6)\" (NIL NIL NIL NIL)))" },
    /* a function that writes an object for the printer is called with the variables as the printer had them where it came to the object: the escape of ~A or of ~S, the tens of ~D whatever *PRINT-BASE* holds, a base that WRITE named, and of *PRINT-LEVEL* what is left below the object */
    { "(progn (defstruct marked a) (cl::%put 'marked 'cl::%printed t) (let ((old (if (fboundp 'cl::%object-text)"
      " (symbol-function 'cl::%object-text) #'not)) (m (make-marked))) (unwind-protect (progn"
      " (cl::%set-symbol-function 'cl::%object-text (lambda (object) (let ((seen (list *print-escape* *print-readably*"
      " *print-base* *print-radix* *print-case* *print-gensym* *print-array* *print-level* *print-length*)))"
      " (with-standard-io-syntax (princ-to-string seen))))) (list (prin1-to-string m) (princ-to-string m) (let"
      " ((*print-base* 16) (*print-radix* t) (*print-case* :downcase) (*print-gensym* nil) (*print-array* nil)"
      " (*print-level* 3) (*print-length* 5)) (prin1-to-string (list 1 (list m)))) (format nil \"~A ~S ~D\" m m m) (let"
      " ((*print-base* 16) (*print-radix* t)) (format nil \"~D\" m)) (let"
      " ((*print-readably* t) (*print-escape* nil) (*print-gensym* nil) (*print-array* nil) (*print-level* 1)"
      " (*print-length* 1)) (prin1-to-string (list m))) (let ((*print-level* 1)) (list (prin1-to-string (list m))"
      " (prin1-to-string (list (list m))) (prin1-to-string (vector m)))) (write-to-string m :escape nil :base 2 :level"
      " 4) (list *print-escape* *print-base* *print-level*))) (cl::%set-symbol-function 'cl::%object-text old))))",
      "(\"(T NIL 10 NIL UPCASE T T NIL NIL)\" \"(NIL NIL 10 NIL UPCASE T T NIL NIL)\" \"(#x1 ((T NIL 16 T DOWNCASE NIL NIL 1 5)))\" \"(NIL NIL 10 NIL UPCASE T T NIL NIL) (T NIL 10 NIL UPCASE T T NIL NIL) (NIL NIL 10 NIL UPCASE T T NIL NIL)\" \"(NIL NIL 10 NIL UPCASE T T NIL NIL)\" \"((T T 10 NIL UPCASE NIL NIL 0 1))\" (\"((T NIL 10 NIL UPCASE T T 0 NIL))\" \"(#)\" \"#((T NIL 10 NIL UPCASE T T 0 NIL))\") \"(NIL NIL 2 NIL UPCASE T T 4 NIL)\" (T 10 NIL))" },
    /* a structure is written like a list, with a # below the level and three points beyond the length; one that holds itself ends in a # where the printer goes no deeper, and is refused when it is to be read back */
    { "(progn (defstruct spot x (y 2) z) (let ((s (make-spot :x '(1 (2)) :z \"z\")) (ring (make-spot))) (setf (spot-x"
      " ring) ring) (list (let ((*print-level* 1)) (prin1-to-string s)) (let ((*print-level* 0)) (prin1-to-string s))"
      " (let ((*print-length* 2)) (prin1-to-string s)) (let ((*print-length* 0)) (prin1-to-string s)) (let"
      " ((*print-case* :downcase) (*print-base* 2)) (prin1-to-string s)) (let ((*print-level* 1)) (prin1-to-string"
      " (list s))) (length (prin1-to-string ring)) (let ((*print-level* 2)) (prin1-to-string ring)) (handler-case"
      " (write-to-string ring :readably t) (print-not-readable (c) (eq (print-not-readable-object c) ring))) (let"
      " ((*print-readably* t)) (prin1-to-string s)))))",
      "(\"#S(SPOT :X # :Y 2 :Z \\\"z\\\")\" \"#\" \"#S(SPOT :X (1 (2)) :Y 2 ...)\" \"#S(SPOT ...)\" \"#S(spot :x (1 (10)) :y 10 :z \\\"z\\\")\" \"(#)\" 1537 \"#S(SPOT :X #S(SPOT :X # :Y 2 :Z NIL) :Y 2 :Z NIL)\" T \"#S(SPOT :X (1 (2)) :Y 2 :Z \\\"z\\\")\")" },
    /* integers that no fixnum holds, in compiled code and in code for the processor: a sum, a difference and a
       product of fixnums that is none (the instructions hand those to the functions in C), division, the bits,
       comparing and hashing, a CASE and a TAGBODY with such keys and tags, reading and writing, in every base
       and with more digits than a token holds, and floats. The answers are SBCL's */
    { "(funcall (compile nil '(lambda (n) (list (+ n 1) (1+ n) (- (- n) 2) (1- (- (- n) 1)) (* n n) (- (- n) 1 1)"
      " (- (+ n 1) 1) (* (+ n 1) 0) (+ (- (+ n 1)) n) (- (- (- n) 1)) (* (- (- n) 1) -1) (abs (- (- n) 1)) (*"
      " 3037000500 3037000500) (* -3037000500 3037000500) (+ n n 2) (let ((i n) (steps 0)) (dotimes (k 3) (setq i"
      " (+ i 1) steps (1+ steps))) (list i steps))))) 4611686018427387903)",
      "(4611686018427387904 4611686018427387904 -4611686018427387905 -4611686018427387905"
      " 21267647932558653957237540927630737409 -4611686018427387905 4611686018427387903 0 -1 4611686018427387904"
      " 4611686018427387904 4611686018427387904 9223372037000250000 -9223372037000250000 9223372036854775808"
      " (4611686018427387906 3))" },
    { "(funcall (compile nil '(lambda (ten two) (list (multiple-value-list (floor (expt ten 30) 7))"
      " (multiple-value-list (floor (- (expt ten 30)) 7)) (multiple-value-list (truncate (- (expt ten 30)) 7)) (mod"
      " (- (expt ten 30)) (expt ten 20)) (rem (- (expt ten 30)) 7) (multiple-value-list (floor (expt two 200) (1+"
      " (expt two 100)))) (rem most-negative-fixnum -1) (multiple-value-list (truncate most-negative-fixnum -1))"
      " (gcd (expt two 100) (expt 6 50)) (gcd most-negative-fixnum 0) (lcm (expt two 70) 6) (isqrt (expt ten 40))"
      " (expt 7 40) (expt -2 63) (handler-case (floor (expt two 70) 0) (division-by-zero () 'by-zero))))) 10 2)",
      "((142857142857142857142857142857 1) (-142857142857142857142857142858 6) (-142857142857142857142857142857"
      " -1) 0 -1 (1267650600228229401496703205375 1) 0 (4611686018427387904 0) 1125899906842624 4611686018427387904"
      " 3541774862152233910272 100000000000000000000 6366805760909027985741435139224001 -9223372036854775808"
      " BY-ZERO)" },
    { "(funcall (compile nil '(lambda (big) (list (ash 1 100) (ash (ash 1 100) -98) (ash -1 64) (ash (- big) -69)"
      " (ash (- big 1) -70) (ash -5 -200) (logand big (1- (* 2 big))) (logand -1 big) (logior big 1) (logxor big"
      " big) (logxor -1 big) (lognot big) (integer-length big) (integer-length (- big)) (logbitp 70 big) (logbitp"
      " 500 -1) (logcount (1- big)) (logtest big (* 2 big)) (ash big -70) (ash 3 62)))) (expt 2 70))",
      "(1267650600228229401496703205376 4 -18446744073709551616 -2 0 -1 1180591620717411303424"
      " 1180591620717411303424 1180591620717411303425 0 -1180591620717411303425 -1180591620717411303425 71 70 T T"
      " 70 NIL 1 13835058055282163712)" },
    { "(funcall (compile nil '(lambda (big) (list (< most-positive-fixnum (expt 2 62) (expt 2 63)) (= (expt 2 62)"
      " (1+ most-positive-fixnum)) (> (- (expt 2 62)) (- (expt 2 63))) (eql big (expt 2 70)) (eql big (1+ big))"
      " (equal (list big) (list (expt 2 70))) (= (sxhash big) (sxhash (* (expt 2 35) (expt 2 35)))) (let ((h"
      " (make-hash-table))) (setf (gethash big h) 'big) (gethash (* (expt 2 35) (expt 2 35)) h)) (max 1 big 2.0)"
      " (min (- big) 0) (evenp big) (oddp (1+ big)) (plusp big) (minusp (- big)) (zerop (- big big)) (signum (-"
      " big)) (abs (- big)) (member big (list 1 (expt 2 70))) (case big (1180591620717411303424 'found) (t"
      " 'missed)) (let ((way nil)) (tagbody (go 1180591620717411303424) 1180591620717411303423 (setq way 'wrong)"
      " 1180591620717411303424 (setq way (list way 'right))) way)))) (expt 2 70))",
      "(T T T T NIL T T BIG 1180591620717411303424 -1180591620717411303424 T T T T T -1 1180591620717411303424"
      " (1180591620717411303424) FOUND (NIL RIGHT))" },
    { "(funcall (compile nil '(lambda (big) (list 123456789012345678901234567890 -123456789012345678901234567890"
      " #xFFFFFFFFFFFFFFFFFFFF #b-10000000000000000000000000000000000000000000000000000000000000000"
      " #36rCLARAOSISALISPMACHINE (let ((*print-base* 16)) (prin1-to-string (expt 2 100))) (let ((*print-base* 2)"
      " (*print-radix* t)) (prin1-to-string (- (expt 2 64)))) (parse-integer \"-123456789012345678901234567890\")"
      " (parse-integer \"zzzzzzzzzzzzzzzz\" :radix 36) (read-from-string \"4611686018427387904\") (princ-to-string"
      " (- (expt 10 25))) (length (prin1-to-string big)) (= big (read-from-string (prin1-to-string big))) (= (-"
      " big) (let ((*read-base* 36) (*print-base* 36)) (read-from-string (prin1-to-string (- big)))))))) (expt 7"
      " 400))",
      "(123456789012345678901234567890 -123456789012345678901234567890 1208925819614629174706175"
      " -18446744073709551616 168318604747903522400866754497706 \"10000000000000000000000000\""
      " \"#b-10000000000000000000000000000000000000000000000000000000000000000\" -123456789012345678901234567890"
      " 7958661109946400884391935 4611686018427387904 \"-10000000000000000000000000\" 339 T T)" },
    { "(funcall (compile nil '(lambda (big) (list (float big) (float (expt 10 30) 1d0) (multiple-value-list"
      " (truncate 1d30)) (multiple-value-list (floor -1d20)) (< (expt 10 30) 1d30) (= big (float big 1d0)) (= (1+"
      " big) (float big 1d0)) (+ big 0.5d0) (* (expt 10 25) 1d-25) (handler-case (float (expt 10 400) 1d0)"
      " (floating-point-overflow () 'over)) (handler-case (+ 1.0 (expt 10 100)) (floating-point-overflow () 'over))"
      " (sqrt (expt 10 40)) (log (expt 2 100) 2) (< 1d300 (expt 10 301)) (> -1d300 (- (expt 10 301)))"
      " (multiple-value-list (floor 5e18)) (float (1+ (expt 2 24))) (float (+ 3 (expt 2 53)) 1d0) (- big 1.5d0) (/"
      " big 2.0)))) (expt 2 64))",
      "(1.8446744e19 1.0d30 (1000000000000000019884624838656 0.0d0) (-100000000000000000000 0.0d0) T T NIL"
      " 1.8446744073709552d19 1.0000000000000002d0 OVER OVER 1.0e20 100.0 T T (4999999990253223936 0.0) 1.6777216e7"
      " 9.007199254740996d15 1.8446744073709552d19 9.223372e18)" },
    /* Ratios (issue #282), in compiled code: the sums and the comparisons of its own instructions, which hand a
       ratio to the primitive; a ratio as a constant and as a key; ratios of long integers; the float nearest to
       one, at the ends of the floats; and the functions that go by a float. */
    { "(funcall (compile nil '(lambda (a b) (list (+ a b) (- a b) (* a b) (/ a b) (< a b) (> a b) (= a b) (<= a b)"
      " (1+ a) (1- a) (- a) (+ a 1) (- 1 a) (* a 2) (/ a 2) (= a 1/2) (eql a 1/2) (zerop (- a a)) (max a b) (min a b)"
      " (floor a b) (float b)))) 1/2 1/3)",
      "(5/6 1/6 1/6 3/2 NIL T NIL NIL 3/2 -1/2 -1/2 3/2 1/2 1 1/4 T T T 1/2 1/3 1 0.33333334)" },
    { "(funcall (compile nil '(lambda (n) (let ((sum 0) (h (make-hash-table)) (e (make-hash-table :test 'equalp)))"
      " (dotimes (i n) (setq sum (+ sum (/ 1 (1+ i))))) (setf (gethash 1/2 h) 'half (gethash 3/4 e) 'three) (list sum"
      " 1/2 '-3/4 (case (/ 2 4) (1/2 'half) (t 'other)) (gethash (/ 3 6) h) (gethash 0.5 h) (gethash 0.75 e) (gethash"
      " 0.75d0 e) (member 2/4 '(1 1/2)) (equal (list 1/2) (list (/ 2 4))) (equalp 3/4 0.75) (= (sxhash 1/2) (sxhash (/"
      " 2 4))))))) 10)",
      "(7381/2520 1/2 -3/4 HALF HALF NIL THREE THREE (1/2) T T T)" },
    { "(funcall (compile nil '(lambda (big) (list (/ big 3) (/ 3 big) (* (/ big 3) 3) (- (/ big 3) (/ big 3))"
      " (numerator (/ (* 2 big) 6)) (denominator (/ big (* 3 big))) (< (/ 1 big) (/ 2 big)) (float (/ big 3)) (float"
      " (/ 3 big) 1d0) (eql (/ big 7) (read-from-string (prin1-to-string (/ big 7)))) (let ((*print-base* 36))"
      " (prin1-to-string (/ 35 big))) (multiple-value-list (floor (/ big 3) 1/2)) (expt (/ 3 big) 2)))) (expt 2 70))",
      "(1180591620717411303424/3 3/1180591620717411303424 1180591620717411303424 0 1180591620717411303424 3 T"
      " 3.9353055e20 2.541098841762901d-21 T \"Z/6X5KXTVUWILUKG\" (787061080478274202282 1/3)"
      " 9/1393796574908163946345982392040522594123776)" },
    { "(funcall (compile nil '(lambda (ten) (list (float 16777217/16777216) (float 16777219/16777216) (float"
      " 33554435/2) (float 9007199254740993/2 1d0) (float 9007199254740995/2 1d0) (float (/ 1 (expt 2 150))) (float"
      " (/ 3 (expt 2 150))) (float (/ -1 (expt ten 400)) 1d0) (handler-case (float (/ (expt ten 400) 3))"
      " (floating-point-overflow () 'over)) (handler-case (+ 1d0 (/ (expt ten 400) 3)) (floating-point-overflow ()"
      " 'over)) (< (/ 1 (expt ten 400)) 1d-300) (= (/ 1 (expt 2 1074)) 4.9d-324) (rational 1e-45) (rationalize"
      " 1e-45) (rationalize 3.14159) (rational 0.1d0) (rationalize 0.1d0)))) 10)",
      "(1.0 1.0000002 1.6777218e7 4.503599627370496d15 4.503599627370498d15 0.0 3.0e-45 -0.0d0 OVER OVER T T"
      " 1/713623846352979940529142984724747568191373312 1/713623803817686610712884392543280002697789472 9563/3044"
      " 3602879701896397/36028797018963968 1/10)" },
    /* a float taken apart, scaled and put together again by compiled code (#406) */
    { "(funcall (compile nil '(lambda (x y n) (list (multiple-value-list (decode-float x)) (multiple-value-list"
      " (integer-decode-float y)) (scale-float x n) (float-sign y x) (float-digits y) (float-precision x)"
      " (float-radix y) (multiple-value-bind (f e s) (decode-float y) (= y (* s (scale-float f e)))))))"
      " 10.0 -0.1d0 -1)",
      "((0.625 4 1.0) (7205759403792794 -56 -1) 5.0 -10.0d0 53 24 2 T)" },
    /* the arc functions and the hyperbolic ones from compiled code (#415) */
    { "(funcall (compile nil '(lambda (x y) (list (asin x) (acos x) (atan x) (atan x y) (sinh x) (cosh x) (tanh x)"
      " (asinh x) (acosh y) (atanh x) (asin y) (sin (complex x y))))) 0.5 2)",
      "(0.5235988 1.0471976 0.4636476 0.24497867 0.5210953 1.127626 0.46211717 0.4812118 1.316958 0.54930615"
      " #C(1.5707964 -1.3169578) #C(1.8036927 3.1828694))" },
    { "(funcall (compile nil '(lambda (ten) (list (log 1/2) (log 1000001/1000000) (log 4/3) (log 1/3 2d0) (log 2d0"
      " 1/3) (log 3/2 2) (log (/ (expt ten 400) 3)) (log (/ 3 (expt ten 400)) 10) (sqrt 4/9) (sqrt (/ 1 (expt ten"
      " 40))) (exp 1/2) (sin 1/2) (cos 1/3) (tan 1/4) (expt 2 1/2) (expt 9/4 3/2) (expt 1/2 2.0) (expt 2d0 1/2)"
      " (handler-case (log 1/2 1) (division-by-zero () 'by-zero))))) 10)",
      "(-0.6931472 9.999995e-7 0.2876821 -1.5849625007211563d0 -0.6309297535714574d0 0.5849625 919.9354 -399.5229"
      " 0.6666667 1.0e-20 1.6487212 0.47942555 0.94495696 0.25534192 1.4142135 3.375 0.25 1.4142135623730951d0"
      " BY-ZERO)" },
    /* a ratio close to 1, whose logarithm is close to nothing: with a base it is the logarithm of 1 and a little
       more when the ratio lies between a half and two, and without one when it lies from 3/4 to 5/4; the little
       can be less than a sum of 192 bits keeps beside the 1 */
    { "(funcall (compile nil '(lambda (ten) (list (log 1000001/1000000 2d0) (log 999999/1000000 2d0)"
      " (log (/ (1+ (expt ten 15)) (expt ten 15))) (log (/ (1+ (expt 2 200)) (expt 2 200)) 2d0) (log 5/4 2d0)"
      " (log 3/4 2d0)))) 10)",
      "(1.4426943195419239d-6 -1.442695762236965d-6 1.0e-15 8.977913280746524d-61 0.32192809488736235d0"
      " -0.4150374992788438d0)" },
    /* DO-EXTERNAL-SYMBOLS, DO-ALL-SYMBOLS, FIND-ALL-SYMBOLS and WITH-PACKAGE-ITERATOR (issue #498), which says how
       each symbol is there and in which package, and refuses kinds that it has not got as the form is expanded */
    { "(funcall (compile nil '(lambda () (let* ((a (make-package \"WALK-TEXT\" :use nil)) (b (make-package"
      " \"WALKS-TEXT\" :use (list a))) (out (intern \"OUT\" a)) (own (intern \"OWN\" b))) (intern \"IN\" a)"
      " (export out a) (prog1 (list (let ((seen nil)) (list (do-external-symbols (s a seen) (push (symbol-name"
      " s) seen)) seen)) (let ((n 0) (found nil)) (do-all-symbols (s) (setq n (1+ n)) (if (eq s own) (setq found"
      " t))) (list (> n 1000) found)) (do-external-symbols (s b :none)) (if (member out (find-all-symbols"
      " \"OUT\")) t) (find-all-symbols \"NOWHERE-TEXT\") (with-package-iterator (next b :internal :inherited)"
      " (let ((seen nil)) (loop (multiple-value-bind (more s how p) (next) (unless more (return seen)) (push"
      " (list (symbol-name s) how (package-name p)) seen))))) (with-package-iterator (next (list a) :external"
      " :internal) (let ((n 0)) (loop (unless (next) (return n)) (setq n (1+ n))))) (handler-case (macroexpand"
      " '(with-package-iterator (next b) nil)) (program-error () :no-kinds)) (handler-case (macroexpand"
      " '(with-package-iterator (next b :hidden) nil)) (program-error () :no-such-kind))) (delete-package b)"
      " (delete-package a))))))",
      "(((\"OUT\") (\"OUT\")) (T T) :NONE T NIL ((\"OUT\" :INHERITED \"WALKS-TEXT\") (\"OWN\" :INTERNAL"
      " \"WALKS-TEXT\")) 2 :NO-KINDS :NO-SUCH-KIND)" },
    /* DEFPACKAGE with :SHADOW, :SHADOWING-IMPORT-FROM, :IMPORT-FROM, :INTERN, :SIZE and :DOCUMENTATION: the symbols
       that shadow come before the packages that are used, and a form that names a symbol which is not there makes no
       package */
    { "(funcall (compile nil '(lambda () (make-package \"LENDS-TEXT\" :use nil) (export (list (intern \"ONE\""
      " \"LENDS-TEXT\") (intern \"TWO\" \"LENDS-TEXT\") (intern \"CAR\" \"LENDS-TEXT\")) \"LENDS-TEXT\") (let"
      " ((p (eval '(defpackage \"MADE-TEXT\" (:use \"COMMON-LISP\" \"LENDS-TEXT\") (:nicknames \"MT-TEXT\")"
      " (:shadow \"CDR\") (:shadowing-import-from \"LENDS-TEXT\" \"CAR\") (:import-from \"LENDS-TEXT\" \"ONE\")"
      " (:intern \"KEPT\") (:export \"CDR\" \"GIVEN\") (:size 10) (:documentation \"made\"))))) (prog1 (list"
      " (package-name p) (package-nicknames p) (sort (mapcar #'symbol-name (package-shadowing-symbols p))"
      " #'string<) (mapcar (lambda (name) (multiple-value-bind (s how) (find-symbol name p) (list name how"
      " (package-name (symbol-package s))))) '(\"CAR\" \"CDR\" \"ONE\" \"TWO\" \"KEPT\" \"GIVEN\" \"CONS\"))"
      " (handler-case (eval '(defpackage \"WRONG-TEXT\" (:import-from \"LENDS-TEXT\" \"THREE\"))) (package-error"
      " (e) (package-name (package-error-package e)))) (find-package \"WRONG-TEXT\")) (delete-package p)"
      " (delete-package \"LENDS-TEXT\"))))))",
      "(\"MADE-TEXT\" (\"MT-TEXT\") (\"CAR\" \"CDR\") ((\"CAR\" :INTERNAL \"LENDS-TEXT\") (\"CDR\" :EXTERNAL"
      " \"MADE-TEXT\") (\"ONE\" :INTERNAL \"LENDS-TEXT\") (\"TWO\" :INHERITED \"LENDS-TEXT\") (\"KEPT\""
      " :INTERNAL \"MADE-TEXT\") (\"GIVEN\" :EXTERNAL \"MADE-TEXT\") (\"CONS\" :INHERITED \"COMMON-LISP\"))"
      " \"LENDS-TEXT\" NIL)" },
    /* the constants of the floats (issue #407): the largest and the smallest of each kind, the smallest that add to
       1 and take from it, the short ones that are the single ones and the long ones that are the double ones */
    { "(funcall (compile nil '(lambda () (list most-positive-single-float least-positive-single-float"
      " least-positive-normalized-single-float single-float-epsilon single-float-negative-epsilon"
      " most-positive-double-float least-positive-double-float least-positive-normalized-double-float"
      " double-float-epsilon double-float-negative-epsilon (= most-negative-single-float (-"
      " most-positive-single-float)) (= least-negative-double-float (- least-positive-double-float)) (eql"
      " most-positive-short-float most-positive-single-float) (eql long-float-epsilon double-float-epsilon) (eql"
      " least-negative-normalized-long-float least-negative-normalized-double-float) (/= 1.0 (+ 1.0"
      " single-float-epsilon)) (= 1.0 (+ 1.0 (/ single-float-epsilon 2))) (/= 1.0 (- 1.0"
      " single-float-negative-epsilon)) (= 1.0 (- 1.0 (/ single-float-negative-epsilon 2))) (/= 1d0 (+ 1d0"
      " double-float-epsilon)) (= 1d0 (+ 1d0 (/ double-float-epsilon 2))) (handler-case (* 2"
      " most-positive-single-float) (floating-point-overflow () :too-large)) (/ least-positive-single-float 2)"
      " (constantp 'double-float-epsilon) (rational least-positive-normalized-single-float)))))",
      "(3.4028235e38 1.0e-45 1.1754944e-38 5.960465e-8 2.9802326e-8 1.7976931348623157d308 5.0d-324"
      " 2.2250738585072014d-308 1.1102230246251568d-16 5.551115123125784d-17 T T T T T T T T T T T :TOO-LARGE"
      " 0.0 T 1/85070591730234615865843651857942052864)" },
    /* BYTE, LDB, DPB, LDB-TEST, MASK-FIELD, DEPOSIT-FIELD, BYTE-SIZE and BYTE-POSITION (issue #497), of long
       integers and of integers below zero, whose bits are ones as far up as a field reaches; LDB and MASK-FIELD as
       places, which write the place inside them and evaluate what is in it once */
    { "(funcall (compile nil '(lambda (big) (list (ldb (byte 4 4) 255) (dpb 1 (byte 1 3) 0) (ldb-test (byte 1"
      " 0) 5) (ldb-test (byte 3 1) 1) (mask-field (byte 4 4) 255) (deposit-field 255 (byte 4 4) 0) (byte-size"
      " (byte 4 2)) (byte-position (byte 4 2)) (ldb (byte 8 100) -1) (ldb (byte 0 3) -1) (ldb (byte 16 60) big)"
      " (dpb -1 (byte 8 60) big) (dpb 0 (byte 4 0) -1) (dpb 0 (byte 4 100) -1) (deposit-field -1 (byte 4 100) 0)"
      " (mask-field (byte 70 4) -1) (ldb-test (byte 4 100) -1) (let ((n 0)) (list (setf (ldb (byte 4 0) n) 255)"
      " n)) (let ((x (list 255 0))) (list (setf (mask-field (byte 4 2) (cadr x)) 255) (decf (ldb (byte 4 2) (car"
      " x)) 2) x)) (let ((v (vector 0 0 0)) (i 0)) (list (setf (ldb (byte 2 (incf i)) (aref v (incf i))) 3) v"
      " i)) (let ((a 12)) (rotatef (ldb (byte 2 0) a) (ldb (byte 2 2) a)) a) (let ((a 0) (b 0)) (psetf (ldb"
      " (byte 4 0) a) 5 (ldb (byte 4 4) b) 6) (list a b)) (handler-case (byte -1 0) (type-error (c)"
      " (type-error-datum c))) (handler-case (ldb 5 3) (type-error (c) (type-error-datum c))) (handler-case (dpb"
      " 1 (byte 4 0) nil) (type-error (c) (type-error-expected-type c)))))) (expt 10 30))",
      "(15 8 T NIL 240 240 4 2 255 0 52484 1000000000289383297656318590976 -16"
      " -19014759003423441022450548080641 19014759003423441022450548080640 18889465931478580854768 T (255 15)"
      " (255 13 (247 60)) (3 #(0 0 6) 2) 3 (5 96) -1 5 INTEGER)" },
    /* SETF of GETF (issue #494): SETF writes the value into the list when the list has the indicator, and otherwise
       writes the place inside with a longer list; INCF, PUSH, ROTATEF, SHIFTF, REMF and a field of LDB take such a
       place; the forms inside it run once and in order, the default before the new value; a GETF of FLET is no such
       place, and a list that ends after an indicator is refused */
    { "(funcall (compile nil '(lambda () (list (let ((p (list 'a 1))) (list (setf (getf p 'b) 2) (setf (getf p"
      " 'a) 5) p)) (let ((p nil)) (list (incf (getf p 'n 10)) (push 1 (getf p 'items)) p)) (let ((p (list (list"
      " 'a 1))) (i 0) x y z w) (setf (getf (car (progn (setq x (incf i)) p)) (progn (setq y (incf i)) 'c) (setq"
      " z (incf i))) (progn (setq w (incf i)) 3)) (list x y z w p)) (let* ((p (list 'a 1)) (q p)) (setf (getf p"
      " 'a) 2) (list (eq p q) (progn (setf (getf p 'b) 3) (eq p q)) q)) (let ((v (vector nil)) (i 0)) (list"
      " (incf (getf (aref v (progn (incf i) 0)) 'n 0) 5) v i)) (let ((p (list 'x (list 'y 1)))) (setf (getf"
      " (getf p 'x) 'z) 3) (list (remf (getf p 'x) 'y) p)) (let ((p (list 'a 1 'b 2))) (rotatef (getf p 'a)"
      " (getf p 'b)) (list (shiftf (getf p 'a) 9) p)) (let ((p (list 'n 5))) (list (setf (ldb (byte 4 4) (getf p"
      " 'n)) 15) p)) (flet ((getf (x y) (list x y))) (handler-case (let ((p nil)) (setf (getf p 'a) 1) :stored)"
      " (error () :no-place))) (handler-case (let ((p (list 'a 1 'b))) (setf (getf p 'b) 2) :stored) (error ()"
      " :refused))))))",
      "((2 5 (B 2 A 5)) (11 (1) (ITEMS (1) N 11)) (1 2 3 4 ((C 3 A 1))) (T NIL (A 2)) (5 #((N 5)) 1) (T (X (Z"
      " 3))) (2 (A 9 B 1)) (15 (N 245)) :NO-PLACE :REFUSED)" },
    /* READ-SEQUENCE and WRITE-SEQUENCE (issue #504): a part of a string, a list or a vector is filled as far as the
       stream has characters, and written; what is no sequence, no part, no character and no stream of the right kind
       is refused */
    { "(funcall (compile nil '(lambda () (list (let ((x (make-string 5 :initial-element #\\.))) (list"
      " (read-sequence x (make-string-input-stream \"abcdefgh\") :start 1 :end 4) x)) (let ((x (list 1 2 3 4)))"
      " (list (read-sequence x (make-string-input-stream \"ab\") :start 1) x)) (let ((x (vector 1 2 3))) (list"
      " (read-sequence x (make-string-input-stream \"abcdef\") :end 2) x)) (let ((x (make-string 3)))"
      " (with-input-from-string (s \"abcdefg\") (list (read-sequence x s) (copy-seq x) (read-sequence x s)"
      " (copy-seq x) (read-sequence x s) x (read-sequence x s)))) (read-sequence (make-string 0)"
      " (make-string-input-stream \"abc\")) (with-output-to-string (s) (write-sequence \"abcdef\" s)"
      " (write-sequence \"abcdef\" s :start 4) (write-sequence \"abcdef\" s :end 2) (write-sequence '(#\\x #\\y"
      " #\\z) s :start 1) (write-sequence (vector #\\1 #\\2 #\\3) s :start 1 :end 2) (write-sequence nil s))"
      " (let ((x (list #\\a))) (eq x (write-sequence x (make-broadcast-stream)))) (handler-case (read-sequence 5"
      " (make-string-input-stream \"abc\")) (type-error (c) (type-error-datum c))) (handler-case (read-sequence"
      " (make-string 3) (make-string-input-stream \"abc\") :start 4) (error () :no-such-part)) (handler-case"
      " (write-sequence '(#\\a 1) (make-string-output-stream)) (type-error (c) (princ-to-string c)))"
      " (handler-case (write-sequence \"abc\" 5) (type-error (c) (type-error-datum c))) (handler-case"
      " (read-sequence (make-string 3) (make-string-output-stream)) (type-error () :not-read-from))))))",
      "((4 \".abc.\") (3 (1 #\\a #\\b 4)) (2 #(#\\a #\\b 3)) (3 \"abc\" 3 \"def\" 1 \"gef\" 0) 0"
      " \"abcdefefabyz2\" T 5 :NO-SUCH-PART \"WRITE-SEQUENCE writes characters, and 1 of (#\\\\a 1) is not one\""
      " 5 :NOT-READ-FROM)" },
    /* a concatenated stream (issue #503) reads its streams one after the other: a character can be put back across
       the place where two meet, a line and a form go on from one stream into the next, a character stays with its
       stream until it is read, and a stream that is read to its end leaves the list */
    { "(funcall (compile nil '(lambda () (flet ((of (&rest texts) (apply #'make-concatenated-stream (mapcar"
      " #'make-string-input-stream texts)))) (list (let ((s (of \"ab\" \"\" \"cd\"))) (list (read-char s)"
      " (read-char s) (peek-char nil s) (read-char s) (unread-char #\\c s) (read-char s) (read-char s)"
      " (read-char s nil :end) (listen s))) (let ((s (of \"ab\" (format nil \"~%def\")))) (list"
      " (multiple-value-list (read-line s)) (multiple-value-list (read-line s)) (multiple-value-list (read-line"
      " s nil :end)))) (let ((s (of \"(1 2\" \" 3) fo\" \"o bar\"))) (list (read s) (read s) (read s) (read s"
      " nil :end))) (let ((s (of \"\" \"x\"))) (list (listen s) (read-char-no-hang s) (listen s)"
      " (read-char-no-hang s nil :end) (clear-input s))) (let* ((a (make-string-input-stream \"abc\")) (b"
      " (make-string-input-stream \"d\")) (s (make-concatenated-stream a b))) (list (read-char s) (read-char a)"
      " (read-char s) (length (concatenated-stream-streams s)) (read-char s) (eq (car"
      " (concatenated-stream-streams s)) b) (read-char s nil :end) (concatenated-stream-streams s) (close s)"
      " (open-stream-p a) (read-char s nil :closed))) (let ((s (of \"abc\")) (x (make-string 5 :initial-element"
      " #\\-))) (list (read-sequence x s :start 1) x (streamp s) (input-stream-p s) (output-stream-p s) (subseq"
      " (prin1-to-string s) 0 22))) (let ((s (make-concatenated-stream))) (list (read-char s nil :end)"
      " (concatenated-stream-streams s))) (handler-case (make-concatenated-stream (make-string-output-stream))"
      " (type-error () :not-read-from)) (handler-case (concatenated-stream-streams (make-string-input-stream"
      " \"\")) (type-error (c) (type-error-expected-type c))))))))",
      "((#\\a #\\b #\\c #\\c NIL #\\c #\\d :END NIL) ((\"ab\" NIL) (\"def\" T) (:END T)) ((1 2 3) FOO BAR :END)"
      " (T #\\x NIL :END NIL) (#\\a #\\b #\\c 2 #\\d T :END NIL T T :CLOSED) (4 \"-abc-\" T T NIL"
      " \"#<CONCATENATED-STREAM \") (:END NIL) :NOT-READ-FROM CONCATENATED-STREAM)" },
    /* an echo stream writes what is read from it, when it is read: not what PEEK-CHAR only looks at, not twice what
       UNREAD-CHAR put back, and of a line that READ had fetched only what the form took; what is written to it goes
       to its output */
    { "(funcall (compile nil '(lambda () (flet ((echo (text) (let ((o (make-string-output-stream))) (values"
      " (make-echo-stream (make-string-input-stream text) o) o)))) (list (multiple-value-bind (s o) (echo"
      " \"foo\") (list (read-char s) (get-output-stream-string o) (unread-char #\\f s) (read-char s) (read-char"
      " s) (get-output-stream-string o) (read-char s) (read-char s nil :end) (get-output-stream-string o)))"
      " (multiple-value-bind (s o) (echo \"  ab\") (list (peek-char nil s) (get-output-stream-string o)"
      " (peek-char t s) (get-output-stream-string o) (read-char s) (get-output-stream-string o)))"
      " (multiple-value-bind (s o) (echo (format nil \"one~%two\")) (list (read-line s) (length"
      " (get-output-stream-string o)) (multiple-value-list (read-line s)) (get-output-stream-string o)))"
      " (multiple-value-bind (s o) (echo \"foo (bar baz) qux\") (list (read s) (get-output-stream-string o)"
      " (read-preserving-whitespace s) (get-output-stream-string o) (read-char s) (get-output-stream-string o)))"
      " (multiple-value-bind (s o) (echo \"abc\") (let ((x (make-string 5 :initial-element #\\-))) (list"
      " (read-sequence x s) x (get-output-stream-string o) (listen s) (read-char-no-hang s nil :end))))"
      " (multiple-value-bind (s o) (echo \"in\") (list (write-string \"out\" s) (format s \"~D\" 12)"
      " (get-output-stream-string o) (eq (echo-stream-output-stream s) o) (read-char (echo-stream-input-stream"
      " s)) (input-stream-p s) (output-stream-p s) (streamp s) (subseq (prin1-to-string s) 0 14) (close s)"
      " (open-stream-p s) (open-stream-p o))) (handler-case (make-echo-stream (make-string-output-stream)"
      " (make-string-output-stream)) (type-error () :not-read-from)) (handler-case (make-echo-stream"
      " (make-string-input-stream \"\") (make-string-input-stream \"\")) (type-error () :not-written-to))"
      " (handler-case (echo-stream-input-stream *standard-output*) (type-error (c) (type-error-expected-type"
      " c))))))))",
      "((#\\f \"f\" NIL #\\f #\\o \"o\" #\\o :END \"o\") (#\\  \"\" #\\a \"  \" #\\a \"a\") (\"one\" 4"
      " (\"two\" T) \"two\") (FOO \"foo \" (BAR BAZ) \"(bar baz)\" #\\  \" \") (3 \"abc--\" \"abc\" NIL"
      " :END) (\"out\" NIL \"out12\" T #\\i T T T \"#<ECHO-STREAM \" T NIL T) :NOT-READ-FROM :NOT-WRITTEN-TO"
      " ECHO-STREAM)" },
    /* a pathname (issue #423): PATHNAME takes a name apart into its volume, its directories, its name and its type,
       the reader makes one after #P and the printer writes it so, EQUAL and a table of EQUAL keys go by the parts
       and pass over the version, a string is no pathname, and a pathname whose namestring spells another one is not
       written under *PRINT-READABLY* */
    { "(funcall (compile nil '(lambda () (list (mapcar (lambda (name) (let ((p (pathname name))) (list"
      " (pathname-device p) (pathname-directory p) (pathname-name p) (pathname-type p) (pathname-version p))))"
      " '(\"2:/home/notes.txt\" \"sub/a.b.c\" \".emacs\" \"/\" \"\" \"/a/*/**/../x.*\" \"/a/b:c.d\")) (let ((p"
      " (read-from-string \"#P\\\"/home/a b.txt\\\"\"))) (list (pathnamep p) (prin1-to-string p)"
      " (princ-to-string p) (eq p (pathname p)) (equal p (pathname \"/home/a b.txt\")) (equal p (pathname"
      " \"/home/A b.txt\")) (equalp p (pathname \"/HOME/A B.TXT\")) (equal (make-pathname :name \"a\") (pathname"
      " \"a\")) (= (sxhash p) (sxhash (pathname \"/home/a b.txt\"))) (let ((table (make-hash-table :test"
      " 'equal))) (setf (gethash p table) 1) (list (gethash (pathname \"/home/a b.txt\") table) (gethash"
      " \"/home/a b.txt\" table))))) (handler-case (read-from-string \"#P(1 2)\") (error (c) (search \"#P wants"
      " a string\" (princ-to-string c)))) (read-from-string \"(#+no-such-feature #P\\\"x\\\" 1)\") (list"
      " (write-to-string (make-pathname :name \"a\" :type \"txt\") :readably t) (write-to-string (make-pathname"
      " :type \"txt\")) (handler-case (write-to-string (make-pathname :type \"txt\") :readably t)"
      " (print-not-readable (c) (list :not-readable (pathname-type (print-not-readable-object c)))))"
      " (handler-case (write-to-string (merge-pathnames (make-pathname :name \"a.b\") \"/x/\") :readably t)"
      " (print-not-readable () :not-readable)))))))",
      "(((\"2\" (:ABSOLUTE \"home\") \"notes\" \"txt\" :NEWEST) (NIL (:RELATIVE \"sub\") \"a.b\" \"c\" :NEWEST)"
      " (NIL NIL \".emacs\" NIL :NEWEST) (NIL (:ABSOLUTE) NIL NIL NIL) (NIL NIL NIL NIL NIL) (NIL (:ABSOLUTE"
      " \"a\" :WILD :WILD-INFERIORS :UP) \"x\" :WILD :NEWEST) (NIL (:ABSOLUTE \"a\") \"b:c\" \"d\" :NEWEST)) (T"
      " \"#P\\\"/home/a b.txt\\\"\" \"/home/a b.txt\" T T NIL NIL T T (1 NIL)) 0 (1) (\"#P\\\"a.txt\\\"\""
      " \"#P\\\".txt\\\"\" (:NOT-READABLE \"txt\") :NOT-READABLE))" },
    /* MAKE-PATHNAME, MERGE-PATHNAMES and the functions that write a pathname as a string, whole or in part; a name
       with a star is wild and fits the names it stands for; what is no part of a pathname is refused, a directory
       above the first with a FILE-ERROR, and so are a wild name where one file is wanted and a file for LOAD that is
       nowhere, before any file system is asked */
    { "(funcall (compile nil '(lambda () (list (list (make-pathname :name \"notes\" :type \"txt\")"
      " (make-pathname :directory \"home\" :name :wild :type :wild) (make-pathname :type \"md\" :defaults"
      " \"/home/notes.txt\") (make-pathname :device \"2\" :directory '(:absolute \"a\" :up \"b\"))"
      " (make-pathname :name \"NOTES\" :directory '(:absolute \"HOME\" \"Sub\") :case :common) (pathname-name"
      " \"/Home/Notes.TXT\" :case :common) (pathname-type \"/home/notes.TXT\" :case :common)) (list"
      " (merge-pathnames \"names.txt\" \"/home/microgpt.lisp\") (merge-pathnames \"sub/a\" \"2:/x/y.lisp\")"
      " (merge-pathnames (make-pathname :directory '(:relative :back \"q\") :name \"a\") \"/x/y/z.lisp\") (let"
      " ((*default-pathname-defaults* (pathname \"/home/\"))) (list (merge-pathnames \"a.txt\") (cl::%file-name"
      " \"a.txt\"))) (cl::%file-name \"a.txt\") (cl::%file-name (pathname \"/b/c.d\"))) (list (namestring"
      " \"/a/b.c\") (file-namestring \"/a/b.c\") (directory-namestring \"/a/b.c\") (host-namestring \"/a/b.c\")"
      " (enough-namestring \"/a/b/c.d\" \"/a/\") (enough-namestring \"/a/b.c\" \"/x/\") (enough-namestring"
      " \"2:/a/b.c\" \"/a/\") (multiple-value-list (parse-namestring \"xx/a/b.c yy\" nil nil :start 2 :end 8)))"
      " (list (wild-pathname-p \"/a/*.c\") (wild-pathname-p \"/a/b.c\") (wild-pathname-p \"/a/*/b.c\""
      " :directory) (wild-pathname-p \"/a/*/b.c\" :name) (pathname-match-p \"/a/b.c\" \"/a/*.c\")"
      " (pathname-match-p \"/a/b.c\" \"/a/*.d\") (pathname-match-p \"/a/x/y/b.c\" \"/a/**/b.*\")"
      " (pathname-match-p \"2:/a.txt\" \"3:/*.txt\") (pathname-match-p \"2:/a.txt\" \"2:/*.txt\")"
      " (translate-logical-pathname \"/a/b.c\") (user-homedir-pathname)) (list (handler-case (pathname 3)"
      " (type-error (c) (type-error-datum c))) (handler-case (make-pathname :name 3) (type-error (c)"
      " (type-error-datum c))) (handler-case (make-pathname :directory '(:absolute :up)) (file-error (c) (list"
      " :file-error (namestring (file-error-pathname c))))) (handler-case (make-pathname :host \"h\")"
      " (type-error (c) (type-error-datum c))) (handler-case (probe-file \"/a/*.c\") (file-error (c) (list"
      " :file-error (file-error-pathname c)))) (handler-case (load \"nothing.lisp\") (file-error (c) (list"
      " :file-error (file-error-pathname c)))))))))",
      "((#P\"notes.txt\" #P\"/home/*.*\" #P\"/home/notes.md\" #P\"2:/a/../b/\" #P\"/home/Sub/notes\" \"Notes\""
      " \"txt\") (#P\"/home/names.txt\" #P\"2:/x/sub/a.lisp\" #P\"/x/q/a.lisp\" (#P\"/home/a.txt\""
      " \"/home/a.txt\") \"a.txt\" \"/b/c.d\") (\"/a/b.c\" \"b.c\" \"/a/\" \"\" \"b/c.d\" \"/a/b.c\""
      " \"2:/a/b.c\" (#P\"/a/b.c\" 8)) (T NIL T NIL T NIL T NIL T #P\"/a/b.c\" #P\"/home/\") (3 3 (:FILE-ERROR"
      " \"/../\") \"h\" (:FILE-ERROR #P\"/a/*.c\") (:FILE-ERROR #P\"nothing.lisp\")))" },
    /* where a stream is (issue #505): FILE-POSITION counts the characters of a string stream from where it began and
       moves it, a string stream that is written to moves too and writes on from there (issue #546), a broadcast
       stream with no streams is at 0, FILE-STRING-LENGTH counts the bytes of a text as UTF-8, a stream that OPEN did
       not make has no FILE-LENGTH and no bytes to read or write, and an integer of a file takes one, two, four or
       eight bytes, or as many as it needs */
    { "(funcall (compile nil '(lambda () (list (with-input-from-string (s \"abcdef\" :start 2) (list"
      " (file-position s) (read-char s) (file-position s) (file-position s 3) (read-char s) (file-position s"
      " :start) (read-char s) (file-position s :end) (read-char s nil :end) (handler-case (file-position s 5)"
      " (error () :past-the-end)))) (let ((s (make-string-output-stream))) (write-string \"abc\" s) (list"
      " (file-position s) (file-position s 3) (file-position s 1))) (list (file-position"
      " (make-broadcast-stream)) (file-position (make-broadcast-stream) 7) (file-length (make-broadcast-stream))"
      " (file-string-length (make-broadcast-stream) \"abc\") (file-position (make-concatenated-stream))) (let"
      " ((s (make-string-output-stream)) (text (concatenate 'string \"a\" (string (code-char 233)) (string"
      " (code-char 8364)) (string (code-char 128512))))) (list (file-string-length s text) (file-string-length s"
      " #\\a) (stream-external-format s) (finish-output s) (cl::%bytes-between text 1 3) (cl::%character-at text"
      " 3) (cl::%character-at text 2) (cl::%character-at text 10) (cl::%character-at text 11))) (list"
      " (handler-case (file-length (make-string-input-stream \"abc\")) (type-error (c) (type-error-expected-type"
      " c))) (handler-case (file-position (make-string-input-stream \"abc\") -1) (type-error (c)"
      " (type-error-datum c))) (handler-case (file-position 3) (type-error (c) (type-error-datum c)))"
      " (handler-case (read-byte (make-string-input-stream \"abc\")) (error () :no-bytes)) (handler-case"
      " (write-byte 65 (make-string-output-stream)) (error () :no-bytes)) (handler-case (file-string-length"
      " (make-broadcast-stream) 3) (type-error (c) (type-error-datum c))) (handler-case (file-string-length"
      " (make-string-output-stream) 4) (type-error (c) (type-error-datum c)))) (mapcar (lambda (type)"
      " (multiple-value-list (cl::%element-width type))) '(cl::character :default (cl::unsigned-byte 8)"
      " (cl::signed-byte 8) cl::unsigned-byte cl::bit (cl::unsigned-byte 12) (cl::signed-byte 33) (cl::mod 300)"
      " (cl::mod 256) (cl::integer -1 1000) (cl::unsigned-byte 100)))))))",
      "((0 #\\c 1 T #\\f T #\\c T :END :PAST-THE-END) (3 T T) (0 T 0 1 NIL) (10 1 :DEFAULT NIL 5 2 NIL 4 NIL)"
      " (FILE-STREAM -1 3 :NO-BYTES :NO-BYTES 3 4) ((NIL) (NIL) (1 NIL) (1 T) (1 NIL) (1 NIL) (2 NIL) (8 T) (2"
      " NIL) (1 NIL) (2 T) (13 NIL)))" },
    /* FILE-POSITION moves a string stream that is written to as well (issue #546): writing after the move puts the
       characters at the new place and keeps what is further on, and past the old end it reaches that far;
       GET-OUTPUT-STREAM-STRING gives what is there, as far as the writing ever came. */
    { "(list (let ((s (make-string-output-stream))) (write-string \"abcdef\" s) (list (file-position s 2)"
      " (progn (write-string \"XY\" s) (file-position s)) (get-output-stream-string s)))"
      " (let ((s (make-string-output-stream))) (write-string \"abc\" s) (file-position s 0) (write-string \"xyz!\" s)"
      " (list (file-position s) (get-output-stream-string s))))",
      "((T 4 \"abXYef\") (4 \"xyz!\"))" },
    /* DEFSTRUCT with a :TYPE (issue #421): the structure is a plain list or vector, :NAMED puts its name in front of
       its slots, :INITIAL-OFFSET leaves elements free, an included structure comes first, and only a named one has a
       predicate; the constructor with keywords binds no slot's name, so a slot can be named by a keyword or NIL */
    { "(progn (defstruct (tpair (:type list)) a (b 2)) (defstruct (trow (:type vector) :named (:initial-offset"
      " 1)) a b) (defstruct (tkid (:type vector) :named (:include trow (b 8)) (:initial-offset 2) (:conc-name"
      " k-) (:constructor new-tkid (a &optional (c 3))) (:predicate is-tkid) (:copier nil)) c) (defstruct (tbits"
      " (:type (vector cl::bit))) (a 0) (b 1)) (defstruct tfree :k nil (other 5)) (funcall (compile nil '(lambda"
      " () (let ((p (make-tpair :a 1)) (r (make-trow :a 1 :b 2)) (k (new-tkid 5))) (setf (tpair-b p) 7 (trow-a"
      " r) 9 (k-c k) 4) (list p r k (k-a k) (k-b k) (trow-p r) (trow-p k) (is-tkid k) (is-tkid r) (trow-p"
      " (vector 0 'trow)) (trow-p '(0 trow 1 2)) (trow-p 5) (fboundp 'tpair-p) (fboundp 'tkid-p) (fboundp"
      " 'copy-tkid) (eq p (copy-tpair p)) (copy-tpair p) (make-tbits :a 1) (get 'tpair 'cl::%structure)"
      " (make-tfree :k 1 :nil 2) (mapcar (lambda (form) (handler-case (eval form) (error (c) (princ-to-string"
      " c)))) '((defstruct (tno (:type list) (:predicate tno-what)) a) (defstruct (tno (:initial-offset 1)) a)"
      " (defstruct (tno (:type list) (:include tfree)) a) (defstruct (tno (:type list) (:initial-offset -1))"
      " a)))))))))",
      "((1 7) #(0 TROW 9 2) #(0 TROW 5 8 0 0 TKID 4) 5 8 T T T NIL NIL NIL NIL NIL NIL NIL NIL (1 7) #*11 NIL"
      " #S(TFREE :K 1 :NIL 2 :OTHER 5) (\"DEFSTRUCT cannot define the predicate TNO-WHAT: TNO has a :TYPE and is"
      " not :NAMED\" \"DEFSTRUCT takes :INITIAL-OFFSET only with a :TYPE, and TNO has none\" \"DEFSTRUCT cannot"
      " include TFREE in TNO: TFREE is no structure with a :TYPE\" \"DEFSTRUCT takes a count of elements after"
      " :INITIAL-OFFSET, and -1 is none\"))" },
    /* SETF of SUBSEQ (issue #550): REPLACE puts the new elements into the part, as many as the shorter of the two
       has, and SETF gives the new sequence as it was given; the end may be left out or NIL, the forms inside the
       place are evaluated once and in order, ROTATEF takes two such places, a list that is written into itself is
       copied first, and a part that the sequence has not got is refused */
    { "(funcall (compile nil '(lambda () (list (let ((s (list 1 2 3 4 5))) (list (setf (subseq s 1 3) '(a b))"
      " s)) (let ((s (copy-seq \"hello world\"))) (list (setf (subseq s 0 5) \"HOWDY\") s)) (let ((s (list 1 2 3"
      " 4 5))) (setf (subseq s 3) '(a b c d)) s) (let ((s (list 1 2 3 4 5))) (setf (subseq s 1 4) '(a)) s) (let"
      " ((s (vector 1 2 3 4 5))) (setf (subseq s 1 nil) \"xy\") s) (let ((s (list 1 2 3)) (order nil)) (setf"
      " (subseq (progn (push 1 order) s) (progn (push 2 order) 0) (progn (push 3 order) 2)) (progn (push 4"
      " order) '(a b))) (list s (reverse order))) (let ((a (list 1 2 3)) (b (list 4 5 6))) (rotatef (subseq a 0"
      " 2) (subseq b 0 2)) (list a b)) (let ((s (list 1 2 3))) (setf (subseq s 1) s) s) (let ((s (copy-seq"
      " \"abc\")) (new \"xy\")) (eq (setf (subseq s 0) new) new)) (handler-case (let ((s (list 1 2 3))) (setf"
      " (subseq s 0 5) '(a)) :stored) (error () :refused))))))",
      "(((A B) (1 A B 4 5)) (\"HOWDY\" \"HOWDY world\") (1 2 3 A B) (1 A 3 4 5) #(1 #\\x #\\y 4 5) ((A B 3) (1"
      " 2 3 4)) ((4 5 3) (1 2 6)) (1 1 2) T :REFUSED)" },
    /* STRING-CAPITALIZE, the three NSTRING functions, and :START and :END for STRING-UPCASE and STRING-DOWNCASE
       (issue #551): a word is a run of letters and digits and the part's first character begins one, what lies
       outside the part stays as it is, a symbol and a character stand for a string, an NSTRING function changes the
       string that it is given, below its fill pointer, and gives it back, and refuses what is no string; a part that
       the string has not got is refused */
    { "(funcall (compile nil '(lambda () (list (string-capitalize \"hello wORLD\") (string-capitalize"
      " \"3d-printer don't STOP_now x1y\") (string-capitalize \"hello world\" :start 3 :end 8)"
      " (string-capitalize 'hello-world) (string-capitalize #\\a) (string-upcase \"hello world\" :start 6)"
      " (string-upcase \"hello world\" :start 2 :end 4) (string-downcase \"HELLO WORLD\" :end 5)"
      " (string-downcase 'abc :start 1) (let ((s (copy-seq \"hello\"))) (list (eq (nstring-upcase s) s) s)) (let"
      " ((s (copy-seq \"HELLO WORLD\"))) (nstring-downcase s :start 2 :end 4) s) (let ((s (copy-seq \"hello"
      " wORLD\"))) (list (eq (nstring-capitalize s :start 3) s) s)) (let ((s (make-array 11 :element-type"
      " 'character :fill-pointer 5 :initial-contents \"hello world\"))) (nstring-upcase s) (setf (fill-pointer"
      " s) 11) s) (let ((s \"ABC\")) (list (eq (string-upcase s) s) (eq (string-downcase s :start 3) s) (eq"
      " (string-capitalize s) s))) (handler-case (nstring-upcase 'abc) (error () :refused)) (handler-case"
      " (string-upcase \"abc\" :start 2 :end 1) (error () :refused)) (handler-case (string-capitalize \"abc\""
      " :end 4) (error () :refused)) (handler-case (string-downcase 12 :start 1) (error () :refused))))))",
      "(\"Hello World\" \"3d-Printer Don'T Stop_Now X1y\" \"helLo World\" \"Hello-World\" \"A\" \"hello WORLD\""
      " \"heLLo world\" \"hello WORLD\" \"Abc\" (T \"HELLO\") \"HEllO WORLD\" (T \"helLo World\") \"HELLO"
      " world\" (NIL NIL NIL) :REFUSED :REFUSED :REFUSED :REFUSED)" },
    /* PROG2, PROG and PROG* (issues #553 and #515): PROG2 gives its second form's one value after the forms behind
       it; PROG binds at once and PROG* one after the other, a tag among the forms is one of a TAGBODY, RETURN leaves
       with its values, and without one the value is NIL; a declaration stands where the variables are bound */
    { "(funcall (compile nil '(lambda () (list (prog2 1 2 3) (let ((order nil)) (list (prog2 (push 1 order)"
      " (push 2 order) (push 3 order)) (reverse order))) (multiple-value-list (prog2 1 (values 2 3) 4)) (prog2 1"
      " 2) (prog ((x 1) (y 2)) (return (list x y))) (prog* ((x 1) (y (1+ x))) (return (list x y))) (prog (i)"
      " (setq i 0) again (when (< i 3) (incf i) (go again)) (return i)) (prog () 1) (let ((x 5)) (list (prog ((x"
      " 1) (y x)) (return (list x y))) (prog* ((x 1) (y x)) (return (list x y))))) (multiple-value-list (prog"
      " ((x 1)) (return (values x 2)))) (prog ((x 10)) (declare (special x)) (return (symbol-value 'x))) (block"
      " nil (prog () (return 1)) 2) (prog ((list '(1 2 3)) (sum 0)) next (when list (incf sum (pop list)) (go"
      " next)) (return sum))))))",
      "(2 ((2 1) (1 2 3)) (2) 2 (1 2) (1 2) 3 NIL ((1 5) (1 1)) (1 2) 10 2 6)" },
    /* REMPROP, COPY-SYMBOL and MAKUNBOUND (issue #554): REMPROP takes a property out wherever it stands in the list
       and says whether it was there; a copy has the name alone, or with a second argument the value, the function or
       the macro, and a copy of the property list; MAKUNBOUND takes the value of the binding that is in sight, gives
       the symbol, and refuses a constant and what is no symbol */
    { "(funcall (compile nil '(lambda () (list (progn (setf (get 'pear-s 'a) 1 (get 'pear-s 'b) 2 (get 'pear-s"
      " 'c) 3) (list (remprop 'pear-s 'b) (symbol-plist 'pear-s) (remprop 'pear-s 'b) (remprop 'pear-s 'c)"
      " (remprop 'pear-s 'a) (symbol-plist 'pear-s) (remprop 'pear-s 'a))) (let ((copy (copy-symbol 'pear-s)))"
      " (list (symbol-name copy) (symbol-package copy) (eq copy 'pear-s) (boundp copy) (fboundp copy))) (progn"
      " (defparameter *source-s* 7) (setf (get '*source-s* 'k) 'v) (let ((copy (copy-symbol '*source-s* t))"
      " (bare (copy-symbol '*source-s*))) (list (symbol-value copy) (symbol-plist copy) (eq (symbol-plist copy)"
      " (symbol-plist '*source-s*)) (boundp bare) (symbol-plist bare)))) (let ((copy (copy-symbol 'car t)))"
      " (list (eq (symbol-function copy) #'car) (funcall copy '(1 2)))) (list (if (macro-function (copy-symbol"
      " 'when t)) :macro :none) (fboundp (copy-symbol 'if t)) (fboundp (copy-symbol 'when))) (progn (defvar"
      " *q-s* 1) (list (makunbound '*q-s*) (boundp '*q-s*) (handler-case (symbol-value '*q-s*) (error ()"
      " :unbound)) (progn (defvar *q-s* 2) *q-s*))) (progn (defvar *r-s* 1) (eval '(list (let ((*r-s* 2))"
      " (makunbound '*r-s*) (boundp '*r-s*)) (boundp '*r-s*) *r-s*))) (handler-case (progn (makunbound 't)"
      " :unbound) (error () :refused)) (handler-case (progn (makunbound :k) :unbound) (error () :refused))"
      " (handler-case (progn (makunbound 'pi) :unbound) (error () :refused)) (handler-case (makunbound 12)"
      " (error () :refused)) (list (boundp 't) (boundp :k) (boundp 'pi))))))",
      "((T (C 3 A 1) NIL T T NIL NIL) (\"PEAR-S\" NIL NIL NIL NIL) (7 (K V) NIL NIL NIL) (T 1) (:MACRO NIL NIL)"
      " (*Q-S* NIL :UNBOUND 2) (NIL T 1) :REFUSED :REFUSED :REFUSED :REFUSED (T T T))" },
    /* FLOATING-POINT-UNDERFLOW and FLOATING-POINT-INEXACT (issue #562) are types of condition below ARITHMETIC-ERROR
       that nothing signals: a handler can name either, a float that is too small is zero, and each is caught as
       itself and as what stands above it, and not as the other */
    { "(funcall (compile nil '(lambda () (list (handler-case (scale-float 1.0 -200) (floating-point-underflow"
      " () :under)) (handler-case (error 'floating-point-underflow) (arithmetic-error () :caught)) (handler-case"
      " (error 'floating-point-inexact) (floating-point-inexact () :caught)) (handler-case (error"
      " 'floating-point-inexact) (floating-point-underflow () :wrong) (error () :other)) (handler-case (error"
      " 'floating-point-underflow) (floating-point-inexact () :wrong) (floating-point-overflow () :wrong) (error"
      " () :other)) (handler-case (signal 'floating-point-inexact) (floating-point-inexact () :signalled)) (*"
      " least-positive-single-float 0.5)))))",
      "(0.0 :CAUGHT :CAUGHT :OTHER :OTHER :SIGNALLED 0.0)" },
    /* HASH-TABLE-SIZE, HASH-TABLE-REHASH-SIZE and HASH-TABLE-REHASH-THRESHOLD (issue #425): a table has room for two
       keys to a place, begins with the places that hold the keys of :SIZE and doubles when it has more keys than
       room, whatever :REHASH-SIZE and :REHASH-THRESHOLD say, which are held against what the standard lets them be
       all the same */
    { "(funcall (compile nil '(lambda () (list (mapcar (lambda (size) (hash-table-size (make-hash-table :size"
      " size))) '(0 1 16 17 32 33 100 1000)) (hash-table-size (make-hash-table)) (let ((h (make-hash-table))"
      " (sizes nil)) (dotimes (i 40 (reverse sizes)) (setf (gethash i h) i) (unless (eql (car sizes)"
      " (hash-table-size h)) (push (hash-table-size h) sizes)))) (let ((h (make-hash-table :size 100"
      " :rehash-size 2.5 :rehash-threshold 0.5 :test 'equal))) (dotimes (i 300) (setf (gethash (list i) h) i))"
      " (list (hash-table-count h) (hash-table-size h) (gethash (list 299) h) (hash-table-rehash-size h)"
      " (hash-table-rehash-threshold h))) (mapcar (lambda (bad) (handler-case (progn (apply #'make-hash-table"
      " bad) :made) (error () :refused))) '((:size -1) (:size 1.5) (:size a) (:rehash-size 0.5) (:rehash-size 0)"
      " (:rehash-size 1.0) (:rehash-size 1) (:rehash-size 3.5) (:rehash-threshold 2) (:rehash-threshold -1)"
      " (:rehash-threshold 1) (:rehash-threshold 0) (:rehash-threshold a))) (mapcar (lambda (reader)"
      " (handler-case (funcall reader 12) (error () :refused))) (list #'hash-table-size #'hash-table-rehash-size"
      " #'hash-table-rehash-threshold))))))",
      "((16 16 16 32 32 64 128 1024) 16 (16 32 64) (300 512 299 2.0 1.0) (:REFUSED :REFUSED :REFUSED :REFUSED"
      " :REFUSED :REFUSED :MADE :MADE :REFUSED :REFUSED :MADE :MADE :REFUSED) (:REFUSED :REFUSED :REFUSED))" },
    /* LIST-LENGTH (issue #428) is the length of a list that ends in NIL and NIL for one that leads back into itself,
       wherever it joins itself and whether its conses are odd or even in number; one that ends in something else is
       refused, and so is what is no list */
    { "(funcall (compile nil '(lambda () (list (mapcar #'list-length '(nil (a) (a b) (a b c) (a (b c) d)))"
      " (list-length (make-list 1001)) (let ((x (list 'a))) (rplacd x x) (list-length x)) (let ((x (list 'a"
      " 'b))) (nconc x x) (list-length x)) (let ((x (list 'a 'b 'c))) (nconc x x) (list-length x)) (let ((x"
      " (list 1 2 3 4 5))) (rplacd (cddddr x) (cddr x)) (list-length x)) (let ((x (list 1 2 3 4))) (rplacd"
      " (cdddr x) (cdr x)) (list-length x)) (let ((x (list 1 2 3 4 5 6))) (rplacd (nthcdr 5 x) (nthcdr 5 x))"
      " (list-length x)) (mapcar (lambda (bad) (handler-case (list-length bad) (type-error (c) (list :refused"
      " (type-error-datum c))))) '((a b . c) (a . b) 12 \"abc\" (a b c . d)))))))",
      "((0 1 2 3 3) 1001 NIL NIL NIL NIL NIL NIL ((:REFUSED C) (:REFUSED B) (:REFUSED 12) (:REFUSED \"abc\")"
      " (:REFUSED D)))" },
    /* SPECIAL-OPERATOR-P and LOAD-TIME-VALUE (issue #500): the standard's twenty-five special operators are true,
       PROGV and LOAD-TIME-VALUE among them, which are macros here; a name that is a special operator here and a
       macro to the standard is not, and neither is DECLARE, a function, a macro or a name with nothing; LOAD-TIME-
       VALUE evaluates its form once, where the variables around it are not in sight, and its value stands in the
       code */
    { "(funcall (compile nil '(lambda () (list (remove-if #'special-operator-p '(block catch eval-when flet"
      " function go if labels let let* load-time-value locally macrolet multiple-value-call multiple-value-prog1"
      " progn progv quote return-from setq symbol-macrolet tagbody the throw unwind-protect)) (remove-if-not"
      " #'special-operator-p '(defun defmacro defvar defparameter defconstant lambda multiple-value-bind"
      " destructuring-bind handler-case declare when car never-defined-here nil :if)) (handler-case"
      " (special-operator-p 12) (error () :refused)) (handler-case (special-operator-p '(setf car)) (error ()"
      " :refused)) (load-time-value (+ 1 2)) (let ((f (compile nil '(lambda () (load-time-value (list 1 2))))))"
      " (list (funcall f) (eq (funcall f) (funcall f)))) (let ((x 5)) (list x (handler-case (eval"
      " '(load-time-value (1+ x))) (error () :not-in-sight)))) (handler-case (eval '(load-time-value)) (error ()"
      " :refused))))))",
      "(NIL NIL :REFUSED :REFUSED 3 ((1 2) T) (5 :NOT-IN-SIGHT) :REFUSED)" },
    /* CALL-ARGUMENTS-LIMIT, LAMBDA-PARAMETERS-LIMIT, MULTIPLE-VALUES-LIMIT and LAMBDA-LIST-KEYWORDS (issue #552): a
       call takes one argument fewer than the first and VALUES one value fewer than the third, a function of sixty
       parameters is compiled and called, each is a constant, and the list is the same list after the file was loaded
       a second time. A function of as many parameters as the second allows is for tools/language.txt: the compiler
       is not compiled yet where this runs, and takes half a minute for one where the machine is emulated */
    { "(funcall (compile nil '(lambda () (list call-arguments-limit lambda-parameters-limit"
      " multiple-values-limit lambda-list-keywords (length (apply #'list (make-list (1-"
      " call-arguments-limit) :initial-element 0))) (let ((names (let ((names nil)) (dotimes (i 60 names)"
      " (setq names (cons (gensym) names)))))) (length (apply (compile nil (list 'lambda names (cons 'list"
      " names))) names))) (length (multiple-value-list (values-list (make-list (1- multiple-values-limit)"
      " :initial-element 0)))) (handler-case (values-list (make-list multiple-values-limit :initial-element"
      " 0)) (error () :too-many)) (mapcar #'constantp '(call-arguments-limit lambda-parameters-limit"
      " multiple-values-limit lambda-list-keywords)) (handler-case (eval '(setq lambda-list-keywords nil))"
      " (error () :refused))))))",
      "(4096 4096 21 (&ALLOW-OTHER-KEYS &AUX &BODY &ENVIRONMENT &KEY &OPTIONAL &REST &WHOLE) 4095 60 20"
      " :TOO-MANY (T T T T) :REFUSED)" },
    /* TRACE and UNTRACE (issue #555): a traced function writes a line when it is called and one when it comes back,
       each set in by how deep the call lies among the traced ones; a function (SETF name) is traced by that name,
       TRACE with no name lists the traced names in the order of their TRACEs, and UNTRACE takes one name off or all
       of them. The names are in no package: the self-test's own package is the system's, whose functions TRACE
       refuses */
    { "(funcall (compile nil '(lambda () (let ((square (make-symbol \"SQUARE\")) (twice (make-symbol"
      " \"TWICE\")) (top (list 'setf (make-symbol \"TOP\"))) (both (make-symbol \"BOTH\")) (none"
      " (make-symbol \"NONE\"))) (flet ((traced () (eval '(trace))) (said (function &rest arguments)"
      " (with-output-to-string (*trace-output*) (apply function arguments)))) (setf (fdefinition square)"
      " (lambda (x) (* x x)) (fdefinition twice) (lambda (x) (+ (funcall square x) (funcall square x)))"
      " (fdefinition top) (lambda (value list) (setf (car list) value)) (fdefinition both) (lambda ()"
      " (values 1 2)) (fdefinition none) (lambda () (values))) (untrace) (list (eval (list 'trace square))"
      " (said square 3) (eval (list 'trace twice top)) (traced) (said twice 2) (said (fdefinition top) 9"
      " (list 1 2)) (eval (list 'untrace square)) (traced) (said twice 2) (untrace) (traced) (said twice"
      " 2)))))))",
      "((#:SQUARE) \"  0: (#:SQUARE 3)\n  0: #:SQUARE returned 9\n\" (#:TWICE (SETF #:TOP)) (#:SQUARE"
      " #:TWICE (SETF #:TOP)) \"  0: (#:TWICE 2)\n    1: (#:SQUARE 2)\n    1: #:SQUARE returned 4\n    1:"
      " (#:SQUARE 2)\n    1: #:SQUARE returned 4\n  0: #:TWICE returned 8\n\" \"  0: ((SETF #:TOP) 9 (1"
      " 2))\n  0: (SETF #:TOP) returned 9\n\" T (#:TWICE (SETF #:TOP)) \"  0: (#:TWICE 2)\n  0: #:TWICE"
      " returned 8\n\" T NIL \"\")" },
    /* more of TRACE: a second TRACE of a name changes nothing, each value that comes back is written, a name that
       gets another function is traced no longer, and what is no function of a program's own is refused, a function
       of the system's, a macro, a special operator, a name without a function and what is no name */
    { "(funcall (compile nil '(lambda () (let ((square (make-symbol \"SQUARE\")) (twice (make-symbol"
      " \"TWICE\")) (top (list 'setf (make-symbol \"TOP\"))) (both (make-symbol \"BOTH\")) (none"
      " (make-symbol \"NONE\"))) (flet ((traced () (eval '(trace))) (said (function &rest arguments)"
      " (with-output-to-string (*trace-output*) (apply function arguments)))) (setf (fdefinition square)"
      " (lambda (x) (* x x)) (fdefinition twice) (lambda (x) (+ (funcall square x) (funcall square x)))"
      " (fdefinition top) (lambda (value list) (setf (car list) value)) (fdefinition both) (lambda ()"
      " (values 1 2)) (fdefinition none) (lambda () (values))) (untrace) (list (progn (eval (list 'trace"
      " twice)) (eval (list 'trace twice)) (list (traced) (said twice 1))) (progn (eval (list 'trace both"
      " none)) (said (lambda () (funcall both) (funcall none)))) (traced) (progn (setf (fdefinition none)"
      " (lambda () 1)) (traced)) (progn (eval (list 'trace none)) (eval (list 'untrace none both)) (list"
      " (traced) (said none))) (mapcar (lambda (bad) (handler-case (progn (eval (list 'trace bad)) :traced)"
      " (undefined-function () :undefined) (error () :refused))) (list 'car 'when 'if (make-symbol"
      " \"NEVER\") (list 'setf (make-symbol \"NEVER\")) 12 nil '(setf) (let ((m (make-symbol \"M\"))) (setf"
      " (macro-function m) (lambda (form environment) (declare (ignore form environment)) 1)) m))) (eval"
      " (list 'untrace (make-symbol \"NEVER\"))) (untrace) (traced)))))))",
      "(((#:TWICE) \"  0: (#:TWICE 1)\n  0: #:TWICE returned 2\n\") \"  0: (#:BOTH)\n  0: #:BOTH returned 1"
      " 2\n  0: (#:NONE)\n  0: #:NONE returned\n\" (#:TWICE #:BOTH #:NONE) (#:TWICE #:BOTH) ((#:TWICE)"
      " \"\") (:REFUSED :REFUSED :REFUSED :UNDEFINED :UNDEFINED :REFUSED :REFUSED :REFUSED :REFUSED) T T"
      " NIL)" },
    /* ENCODE-UNIVERSAL-TIME (issue #210) puts a time together that DECODE-UNIVERSAL-TIME takes apart: a count of
       seconds since 1900 began in Greenwich, from the place that the time zone says, which can be a part of an hour,
       and by default the place that CLARA:*TIME-ZONE* says; a day of no month, a time zone that is none and a day
       before 1900 are refused */
    { "(funcall (compile nil '(lambda () (list (encode-universal-time 0 0 0 1 1 1900 0)"
      " (encode-universal-time 0 0 0 1 1 2026 0) (encode-universal-time 59 59 23 31 12 1999 0)"
      " (encode-universal-time 0 0 0 1 3 2024 5) (encode-universal-time 0 30 5 1 1 2026 -11/2)"
      " (multiple-value-list (decode-universal-time (encode-universal-time 7 8 9 29 2 2024 0) 0)) (let"
      " ((clara:*time-zone* 5)) (- (encode-universal-time 0 0 0 1 1 2026) (encode-universal-time 0 0 0 1 1"
      " 2026 0))) (mapcar (lambda (arguments) (handler-case (apply (function encode-universal-time)"
      " arguments) (error () :refused))) '((0 0 0 1 1 1899 0) (60 0 0 1 1 2026 0) (0 0 24 1 1 2026 0) (0 0"
      " 0 0 1 2026 0) (0 0 0 1 13 2026 0) (0 0 0 1 1 2026 25) (0 0 0 1 1 2026 1/7) (0 0 0 1 1 2026.0"
      " 0)))))))",
      "(0 3976214400 3155673599 3918258000 3976214400 (7 8 9 29 2 2024 3 NIL 0) 18000 (:REFUSED :REFUSED"
      " :REFUSED :REFUSED :REFUSED :REFUSED :REFUSED :REFUSED))" },
    /* a logical pathname (issue #542): a host that (SETF LOGICAL-PATHNAME-TRANSLATIONS) defined, then words with
       semicolons after them for the directories, a name, a type and a version; it is written in capitals, its parts
       are asked as a pathname's, and TRANSLATE-LOGICAL-PATHNAME makes the name of a file of it by the first
       translation that fits, in small letters. The host SYS leads to /clara */
    { "(funcall (compile nil '(lambda () (let ((cl::%logical-hosts cl::%logical-hosts)) (setf"
      " (logical-pathname-translations \"rows\") '((\"SRC;**;*.LISP.*\" \"/home/src/**/*.lisp\")"
      " (\"**;*.*.*\" \"2:/rows/**/*.*\"))) (let ((p (pathname \"rows:src;deep;file.lisp.newest\"))) (list"
      " (list p (pathname-host p) (pathname-device p) (pathname-directory p) (pathname-name p)"
      " (pathname-type p) (pathname-version p)) (list (namestring p) (file-namestring p)"
      " (directory-namestring p) (host-namestring p) (enough-namestring p \"ROWS:SRC;\")) (list"
      " (translate-logical-pathname p) (translate-logical-pathname \"ROWS:NOTES.TXT\")"
      " (translate-logical-pathname \"rows:a;b;c.d\") (translate-logical-pathname"
      " \"SYS:SITE;ROWS.TRANSLATIONS\") (cl::%file-name \"ROWS:SRC;A.LISP\"))"
      " (logical-pathname-translations \"rows\")))))))",
      "((#P\"ROWS:SRC;DEEP;FILE.LISP.NEWEST\" \"ROWS\" :UNSPECIFIC (:ABSOLUTE \"SRC\" \"DEEP\") \"FILE\""
      " \"LISP\" :NEWEST) (\"ROWS:SRC;DEEP;FILE.LISP.NEWEST\" \"FILE.LISP.NEWEST\" \"SRC;DEEP;\" \"ROWS\""
      " \"ROWS:SRC;DEEP;FILE.LISP.NEWEST\") (#P\"/home/src/deep/file.lisp\" #P\"2:/rows/notes.txt\""
      " #P\"2:/rows/a/b/c.d\" #P\"/clara/site/rows.translations\" \"/home/src/a.lisp\")"
      " ((#P\"ROWS:SRC;**;*.LISP.*\" #P\"/home/src/**/*.lisp\") (#P\"ROWS:**;*.*.*\""
      " #P\"2:/rows/**/*.*\")))" },
    /* logical pathnames among the others: one is filled in from another and from a string beside it, a pathname of a
       file stays one, MAKE-PATHNAME and PARSE-NAMESTRING take the host, two are EQUAL when their versions are too,
       which the pathname of a file never asks, and hash alike then, and a pattern fits a pathname of its own host
       only */
    { "(funcall (compile nil '(lambda () (let ((cl::%logical-hosts cl::%logical-hosts)) (setf"
      " (logical-pathname-translations \"ROWS\") '((\"**;*.*.*\" \"/rows/**/*.*\"))) (let ((p (pathname"
      " \"ROWS:SRC;DEEP;FILE.LISP.NEWEST\"))) (list (merge-pathnames \"ROWS:SRC;A\" \"ROWS:X;B.LISP\")"
      " (merge-pathnames \"a\" p) (merge-pathnames (pathname \"/a/b\") p) (merge-pathnames \"ROWS:A\""
      " \"/x/y.txt\") (make-pathname :host \"ROWS\" :directory '(:absolute \"SRC\") :name \"A\" :type"
      " \"LISP\") (make-pathname :name \"B\" :defaults p) (multiple-value-list (parse-namestring \"A;B.C\""
      " \"ROWS\")) (parse-namestring \"b.c\" nil p) (equal p (pathname \"rows:src;deep;file.lisp.newest\"))"
      " (equal p (pathname \"ROWS:SRC;DEEP;FILE.LISP\")) (equalp p (pathname"
      " \"ROWS:SRC;DEEP;FILE.LISP.3\")) (= (sxhash p) (sxhash (pathname"
      " \"rows:src;deep;file.lisp.newest\"))) (let ((table (make-hash-table :test 'equal))) (setf (gethash"
      " p table) 1) (list (gethash (pathname \"ROWS:SRC;DEEP;FILE.LISP.NEWEST\") table) (gethash (pathname"
      " \"ROWS:SRC;DEEP;FILE.LISP\") table))) (pathname-match-p \"ROWS:SRC;A.LISP\" \"ROWS:SRC;*.LISP\")"
      " (pathname-match-p \"ROWS:SRC;A.LISP\" \"ROWS:**;*.*\") (pathname-match-p \"ROWS:SRC;A.LISP\""
      " \"/src/*.lisp\") (wild-pathname-p \"ROWS:**;*.*\") (logical-pathname \"rows:a;b\")"
      " (logical-pathname p)))))))",
      "(#P\"ROWS:SRC;A.LISP.NEWEST\" #P\"ROWS:A.LISP.NEWEST\" #P\"/a/b.lisp\" #P\"ROWS:A.TXT.NEWEST\""
      " #P\"ROWS:SRC;A.LISP\" #P\"ROWS:SRC;DEEP;B.LISP.NEWEST\" (#P\"ROWS:A;B.C\" 5) #P\"ROWS:B.C\" T NIL"
      " NIL T (1 NIL) T T T T #P\"ROWS:A;B\" #P\"ROWS:SRC;DEEP;FILE.LISP.NEWEST\")" },
    /* what logical pathnames refuse: a name that no translation fits is a FILE-ERROR with the pathname, what names
       no logical pathname is a TYPE-ERROR for LOGICAL-PATHNAME, a slash is no part of a logical word, a host is
       letters, digits and hyphens and no number, which a volume is, a host that is not defined has no translations
       and is none for MAKE-PATHNAME, and a pattern of another host is none of this one's */
    { "(funcall (compile nil '(lambda () (let ((cl::%logical-hosts cl::%logical-hosts)) (setf"
      " (logical-pathname-translations \"ROWS\") '((\"A;*.*\" \"/a/*.*\"))) (mapcar (lambda (thunk)"
      " (handler-case (funcall thunk) (file-error (c) (list :file-error (file-error-pathname c)))"
      " (type-error (c) (list :type-error (type-error-datum c) (type-error-expected-type c))) (parse-error"
      " () :parse-error) (error () :error))) (list (lambda () (translate-logical-pathname \"ROWS:B;C.D\"))"
      " (lambda () (logical-pathname \"/a/b\")) (lambda () (logical-pathname 12)) (lambda () (pathname"
      " \"ROWS:A/B\")) (lambda () (pathname \"ROWS:A B\")) (lambda () (setf (logical-pathname-translations"
      " \"12\") nil)) (lambda () (setf (logical-pathname-translations \"A_B\") nil)) (lambda ()"
      " (logical-pathname-translations \"NONE\")) (lambda () (make-pathname :host \"NONE\")) (lambda ()"
      " (setf (logical-pathname-translations \"ROWS\") '((\"OTHER:*.*\" \"/a/*.*\")))) (lambda () (pathname"
      " \"NONE:A;B.C\")) (lambda () (pathname \"2:/a/b.c\"))))))))",
      "((:FILE-ERROR #P\"ROWS:B;C.D\") (:TYPE-ERROR \"/a/b\" LOGICAL-PATHNAME) (:TYPE-ERROR 12"
      " LOGICAL-PATHNAME) :PARSE-ERROR :PARSE-ERROR :ERROR :ERROR :ERROR (:TYPE-ERROR \"NONE\" (MEMBER NIL"
      " :UNSPECIFIC)) :PARSE-ERROR #P\"NONE:A;B.C\" #P\"2:/a/b.c\")" },
    /* TRANSLATE-PATHNAME makes a name after a pattern: each star of the pattern that the name fits stands for a
       piece of it, and the same star of the other pattern is that piece again; ** carries directories, a part
       without a star is taken as it stands, and a name that does not fit the first pattern is refused */
    { "(funcall (compile nil '(lambda () (list (translate-pathname \"/a/b/c.lisp\" \"/a/**/*.lisp\""
      " \"/x/**/*.bak\") (translate-pathname \"/src/foo-bar.txt\" \"/src/foo-*.txt\" \"/dst/*-baz.*\")"
      " (translate-pathname \"/a/b.c\" \"/a/*.*\" \"2:/z/*.*\") (translate-pathname \"/a/b/c/d.e\""
      " \"/a/**/*.*\" \"/**/x/*.*\") (translate-pathname \"/a/b.c\" \"/a/b.c\" \"/q/r.s\")"
      " (translate-pathname \"/a/b-c-d.e\" \"/a/*-*-*.e\" \"/z/*+*+*.f\") (handler-case (translate-pathname"
      " \"/a/b.c\" \"/x/*.*\" \"/y/*.*\") (error () :no-fit))))))",
      "(#P\"/x/b/c.bak\" #P\"/dst/bar-baz.txt\" #P\"2:/z/b.c\" #P\"/b/c/x/d.e\" #P\"/q/r.s\""
      " #P\"/z/b+c+d.f\" :NO-FIT)" },
    /* STYLE-WARNING is a kind of warning that a handler can tell from the others (issue #579) */
    { "(list (handler-case (warn 'style-warning) (style-warning () :style)) (handler-case (warn \"w\")"
      " (style-warning () :style) (warning () :warning)) (handler-case (signal 'style-warning) (warning ()"
      " :a-warning)) (handler-bind ((style-warning #'muffle-warning)) (warn 'style-warning)))",
      "(:STYLE :WARNING :A-WARNING NIL)" },
    /* LOAD reads a stream that is no file's to its end, and :PRINT writes each form's values (issue #580) */
    { "(let ((*load-truename* :outside)) (list (with-output-to-string (*standard-output*)"
      " (with-input-from-string (in \"(+ 1 2) (values 3 4) *load-truename*\") (load in :print t)))"
      " (with-input-from-string (in \"\") (load in :verbose nil :if-does-not-exist nil)) (handler-case"
      " (load (make-string-input-stream \"\") :external-format :latin-1) (error () :refused))"
      " *load-verbose* *load-print*))",
      "(\"; 3\n; 3, 4\n; NIL\n\" T :REFUSED NIL NIL)" },
    /* what COMPILE-FILE writes: every symbol with its package, EVAL-WHEN settled for a file (issue #581), and a
     * label for a list that leads back into itself (issue #609) */
    { "(let ((cl::%dump-table (make-hash-table :test 'eq)) (cl::%dump-waiting nil)) (list"
      " (with-output-to-string (out) (cl::%dump-form '(car \"b\" #\\c 5/2 (:d . list) #(nil t)) out))"
      " (with-output-to-string (out) (cl::%compile-top-level '(progn (eval-when (:load-toplevel) 1)"
      " (eval-when (:execute) 2) (eval-when (:compile-toplevel :load-toplevel) 3) (eval-when"
      " (:compile-toplevel) 4)) nil out)) (with-output-to-string (out) (cl::%dump-form '#1=(1 2 . #1#) out))"
      " (compile-file-pathname \"/a/b.lisp\") (compile-file-pathname \"/a/b.lisp\" :output-file"
      " \"c\") *compile-file-pathname* *compile-file-truename* *compile-verbose* *compile-print*))",
      "(\"(COMMON-LISP:CAR \\\"b\\\" #\\\\c 5/2 (:D . COMMON-LISP:LIST) #(COMMON-LISP:NIL"
      " COMMON-LISP:T))\n\" \"1\n3\n\" \"#1=(1 2 . #1#)\n\" #P\"/a/b.fasl\" #P\"/a/c.fasl\" NIL NIL NIL NIL)" },
    /* a module is a name on *MODULES*, and WITH-COMPILATION-UNIT is PROGN with :OVERRIDE (issues #582 and #583) */
    { "(let ((*modules* nil)) (list (provide :row) (provide \"ROW\") (provide #\\r) *modules* (require"
      " \"ROW\") (handler-case (require \"row\") (error () :not-provided)) (multiple-value-list"
      " (with-compilation-unit (:override nil) 1 (values 2 3))) (block out (with-compilation-unit ()"
      " (return-from out 4)))))",
      "(T T T (\"r\" \"ROW\") NIL :NOT-PROVIDED (2 3) 4)" },
    /* a .. goes with the directory before it, and above the top is a FILE-ERROR (issue #588) */
    { "(list (cl::%without-up \"/a/b/../c.txt\") (cl::%without-up \"1:/a/../b/\") (cl::%without-up"
      " \"a/b/../../c\") (cl::%without-up \"/a/b..c/d\") (cl::%without-up \"/a/..\") (handler-case"
      " (cl::%without-up \"/a/../../b\") (file-error (c) (file-error-pathname c))))",
      "(\"/a/c.txt\" \"1:/b/\" \"c\" \"/a/b..c/d\" \"/\" #P\"/a/../../b\")" },
    /* what the console said is kept, and read from a place on (issue #245) */
    { "(let* ((end (car (clara.unsafe:console-noted 1099511627776))) (piece (clara.unsafe:console-noted (max 0 (-"
      " end 40))))) (list (integerp end) (>= (car piece) end) (stringp (cdr piece)) (>= (car"
      " (clara.unsafe:console-noted end)) end) (clara.unsafe:note-console \"\") (handler-case"
      " (clara.unsafe:console-noted -1) (error () :refused)) (handler-case (clara.unsafe:note-console 7)"
      " (error () :refused))))",
      "(T T T T \"\" :REFUSED :REFUSED)" },
    /* a . is the directory that it stands in (issue #680) */
    { "(list (cl::%without-up \"/a/./c.txt\") (cl::%without-up \"1:/a/./\") (cl::%without-up \"./c\")"
      " (cl::%without-up \"/a/.b/c.\") (cl::%without-up \"/a/./b/../c\") (cl::%without-up \"/a/.\"))",
      "(\"/a/c.txt\" \"1:/a/\" \"c\" \"/a/.b/c.\" \"/a/c\" \"/a\")" },
    /* a clause of HANDLER-CASE has a list of one variable or of none after its type (issue #465) */
    { "(list (handler-case (eval '(handler-case (error \"x\") (error))) (error () :refused)) (handler-case"
      " (eval '(handler-case (error \"x\") (error (a b) 'two))) (error () :refused)) (handler-case (error \"x\")"
      " (error () 1 2)) (handler-case (error \"x\") (error ())))",
      "(:REFUSED :REFUSED 2 NIL)" },
    { "(handler-case 1 (error))",
      "error: HANDLER-CASE has the clause (ERROR): after its type a clause has a list of one variable or of none,"
      " and then forms" },
    { "(handler-case 1 (error 5))",
      "error: HANDLER-CASE has the clause (ERROR 5): after its type a clause has a list of one variable or of none,"
      " and then forms" },
    /* a DEFUN of a traced name keeps the trace on the new function, from the evaluator and from the compiler
       (issue #577). The name is in no package: TRACE refuses a function of the system's, and the
       self-test's own package is the system's */
    { "(progn (untrace) (defun #1=#:sq (x) (* x x)) (trace #1#) (defun #1# (x) (* x x x)) (let ((names (trace))"
      " (cube (let ((*trace-output* (make-broadcast-stream))) (#1# 2)))) (eval '(defun #1# (x) (* x x x x)))"
      " (let ((still (trace)) (lines (count #\\Newline (with-output-to-string (*trace-output*) (#1# 2)))))"
      " (untrace) (list names cube still lines (trace) (#1# 3)))))",
      "((#:SQ) 8 (#:SQ) 2 NIL 81)" },
    /* a deleted package takes no name and no change, and the reader reads no name into it (issue #622) */
    { "(let ((gone (make-package \"GONE-622\" :use nil))) (delete-package gone) (list (handler-case (intern"
      " \"A\" gone) (error () :refused)) (handler-case (find-symbol \"A\" gone) (error () :refused))"
      " (handler-case (use-package \"COMMON-LISP\" gone) (error () :refused)) (handler-case (export 'car gone)"
      " (error () :refused)) (handler-case (unintern 'car gone) (error () :refused)) (handler-case (import 'car"
      " gone) (error () :refused)) (handler-case (shadow \"CAR\" gone) (error () :refused)) (handler-case"
      " (rename-package gone \"BACK-622\") (error () :refused)) (package-use-list gone) (package-name gone) (let"
      " ((*package* gone)) (list (handler-case (read-from-string \"b\") (error () :refused)) (package-name"
      " *package*)))))",
      "(:REFUSED :REFUSED :REFUSED :REFUSED :REFUSED :REFUSED :REFUSED :REFUSED NIL NIL (:REFUSED \"COMMON-LISP-USER\"))" },
    /* a list has no part past its end, and none that ends before it begins (issue #330) */
    { "(list (handler-case (subseq '(1 2 3) 1 5) (error () :refused)) (handler-case (subseq '(1 2 3) 4) (error"
      " () :refused)) (handler-case (subseq '(1 2 3) 2 1) (error () :refused)) (subseq '(1 2 3) 1 3) (subseq '(1"
      " 2 3) 3) (subseq nil 0))",
      "(:REFUSED :REFUSED :REFUSED (2 3) NIL NIL)" },
    /* an OR of ranges is as wide as its widest part, and signed when a part is (issue #594) */
    { "(list (multiple-value-list (cl::%element-width '(or (integer 0 1) (integer 100 200))))"
      " (multiple-value-list (cl::%element-width '(or (integer 0 70000) (integer -1 0))))"
      " (multiple-value-list (cl::%element-width '(or (mod 256) (integer -128 127)))) (handler-case"
      " (cl::%element-width '(or (integer 0 1) character)) (error () :refused)))",
      "((1 NIL) (4 T) (2 T) :REFUSED)" },
    /* a macro character's function reads on from the text behind the character, and the reader goes on behind what
       it read (issue #507) */
    { "(let ((*readtable* (copy-readtable))) (set-macro-character #\\? (lambda (s c) (list c (read s t nil"
      " t)))) (set-macro-character #\\% (lambda (s c) (declare (ignore c)) (read-line s nil) (values)))"
      " (list (multiple-value-list (read-from-string (concatenate 'string \"(a ?(b ?c) % no\" (string"
      " #\\Newline) \" d) e\"))) (nth-value 1 (get-macro-character #\\?)) (handler-case (read-from-string"
      " \"(a ?\") (end-of-file () :short)) (let ((*read-suppress* t)) (multiple-value-list"
      " (read-from-string \"?(1 2) 3\"))) (read-from-string \"(#+no-such-feature ?a ?b)\")))",
      "(((A (#\\? (B (#\\? C))) D) 20) NIL :SHORT (NIL 7) ((#\\? B)))" },
    /* a non-terminating macro character stands inside a name, and a function that gives no value has read a comment */
    { "(let ((*readtable* (copy-readtable))) (set-macro-character #\\? (lambda (s c) (declare (ignore s c))"
      " 17) t) (set-macro-character #\\! (lambda (s c) (declare (ignore s c)) (values))) (list"
      " (multiple-value-list (read-from-string \"?a\")) (multiple-value-list (read-from-string \"a?b\"))"
      " (read-from-string \"(1 ! 2 !)\") (multiple-value-list (get-macro-character #\\a)) (nth-value 1"
      " (get-macro-character #\\?))))",
      "((17 1) (A?B 3) (1 2) (NIL NIL) T)" },
    /* the functions of the standard macro characters have names, and a character that is given one does that
       character's work */
    { "(let ((*readtable* (copy-readtable))) (set-macro-character #\\! (get-macro-character #\\'))"
      " (set-macro-character #\\] (get-macro-character #\\))) (set-macro-character #\\[ (lambda (s c)"
      " (declare (ignore c)) (read-delimited-list #\\] s t))) (list (read-from-string \"(!a [1 [2] 3])\")"
      " (multiple-value-list (get-macro-character #\\!)) (multiple-value-list (get-macro-character #\\#))"
      " (funcall (get-macro-character #\\() (make-string-input-stream \"1 2) 3\") #\\() (funcall"
      " (get-macro-character #\\\") (make-string-input-stream \"ab\\\" c\") #\\\") (multiple-value-list"
      " (funcall (get-macro-character #\\;) (make-string-input-stream \"no\") #\\;))))",
      "(('A (1 (2) 3)) (COMMON-LISP::%READ-AS-QUOTE NIL) (COMMON-LISP::%READ-AS-SHARP T) (1 2) \"ab\" NIL)" },
    /* a dispatching macro character, one sub-character more for #, and the functions of the sub-characters that #
       has */
    { "(let ((*readtable* (copy-readtable))) (make-dispatch-macro-character #\\!)"
      " (set-dispatch-macro-character #\\! #\\x (lambda (s c n) (list c n (read s t nil t))))"
      " (set-dispatch-macro-character #\\# #\\$ (lambda (s c n) (declare (ignore c)) (list :dollar n (read"
      " s t nil t)))) (set-macro-character #\\& (get-macro-character #\\!)) (list (read-from-string \"(!12x"
      " a !Xb #3$c #'d #(1) #b11 &7x e)\") (handler-case (read-from-string \"!y\") (reader-error ()"
      " :reader-error)) (handler-case (read-from-string \"!1\") (end-of-file () :short)) (funcall"
      " (get-dispatch-macro-character #\\# #\\') (make-string-input-stream \"car x\") #\\' nil)"
      " (get-dispatch-macro-character #\\! #\\y) (get-dispatch-macro-character #\\# #\\1) (handler-case"
      " (get-dispatch-macro-character #\\a #\\a) (error () :no-dispatching-character)) (handler-case"
      " (set-dispatch-macro-character #\\# #\\1 #'list) (error () :a-digit))))",
      "(((#\\x 12 A) (#\\X NIL B) (:DOLLAR 3 C) #'D #(1) 3 (#\\x 7 E)) :READER-ERROR :SHORT #'CAR NIL NIL"
      " :NO-DISPATCHING-CHARACTER :A-DIGIT)" },
    /* the function of a macro character reads with the labels and the backquotes of the form around the
       character (issue #611): a #n# inside [ ] finds a #n= before the [ , and a #n= inside [ ] is found by a
       #n# after the ] , and a comma inside answers a backquote outside */
    { "(let ((*readtable* (copy-readtable))) (set-macro-character #\\[ (lambda (s c) (declare (ignore c))"
      " (read-delimited-list #\\] s t))) (set-macro-character #\\] (get-macro-character #\\)))"
      " (list (read-from-string \"(#1=(a) [b #1#])\") (read-from-string \"([#1=(a) b] #1#)\")))",
      "(((A) (B (A))) (((A) B) (A)))" },
    { "(let ((*readtable* (copy-readtable))) (set-macro-character #\\[ (lambda (s c) (declare (ignore c))"
      " (read-delimited-list #\\] s t))) (set-macro-character #\\] (get-macro-character #\\)))"
      " (eval (read-from-string \"`[list ,(+ 1 2)]\")))",
      "(LIST 3)" },
    /* the stream and the second call stay as they are: the reader reads the whole form once for a #. that is
       in it before it runs anything, so the function is called twice, and the stream it gets is one of the
       reader's own, not the one READ was called with */
    { "(let ((*readtable* (copy-readtable)) (calls 0)) (set-macro-character #\\? (lambda (s c) (declare"
      " (ignore c)) (incf calls) (read s t nil t))) (list (read-from-string \"(?a #.(+ 1 2))\") calls))",
      "((A 3) 2)" },
    { "(let ((*readtable* (copy-readtable)) (seen nil)) (set-macro-character #\\? (lambda (s c) (declare"
      " (ignore c)) (setq seen s) (read s t nil t))) (with-input-from-string (in \"?a\") (list (read in)"
      " (eq seen in))))",
      "(A NIL)" },
    /* SET-SYNTAX-FROM-CHAR: a character takes another's place in the reader and stays what it is inside a name */
    { "(let ((*readtable* (copy-readtable nil))) (set-syntax-from-char #\\a #\\;) (set-syntax-from-char"
      " #\\b #\\() (set-syntax-from-char #\\c #\\)) (set-syntax-from-char #\\d #\\\") (set-syntax-from-char"
      " #\\e #\\\\) (set-syntax-from-char #\\f #\\|) (set-syntax-from-char #\\g #\\#) (set-syntax-from-char"
      " #\\( #\\X) (list (read-from-string \"bd d eb fqf g'x g|no|# 1c\") (symbol-name (read-from-string"
      " \"(\")) (read-from-string \"0a2\") (let ((*readtable* (copy-readtable nil))) (set-syntax-from-char"
      " #\\Space #\\X) (handler-case (read-from-string \" Z\") (reader-error () :reader-error))) (let"
      " ((*readtable* (copy-readtable nil))) (set-syntax-from-char #\\: #\\X) (set-syntax-from-char #\\k"
      " #\\:) (list (read-from-string \"cl:car\") (symbol-name (read-from-string \"akb\"))))))",
      "((\" \" |b| |q| #'X 1) \"(\" 0 :READER-ERROR (CAR \"AKB\"))" },
    /* the printer puts a name between bars when the readtable makes something else of one of its characters; a copy
       keeps what a readtable was told, and the standard one is not to be changed */
    { "(let* ((*readtable* (copy-readtable)) (name (intern \"A?B\")) (plain (prin1-to-string name)))"
      " (set-macro-character #\\? (lambda (s c) (declare (ignore s c)) :q)) (prog1 (list plain"
      " (prin1-to-string name) (eq (read-from-string (prin1-to-string name)) name) (let ((*readtable*"
      " (copy-readtable))) (read-from-string \"(a?b)\")) (equal (let ((*readtable* (copy-readtable nil)))"
      " (read-from-string \"(a?b)\")) (list name)) (let ((other (copy-readtable))) (set-macro-character"
      " #\\? (lambda (s c) (declare (ignore s c)) :r) nil other) (list (read-from-string \"?\") (let"
      " ((*readtable* other)) (read-from-string \"?\")))) (handler-case (set-macro-character #\\? #'list"
      " nil nil) (error () :the-standard-readtable)) (handler-case (set-syntax-from-char #\\a #\\b nil)"
      " (error () :no-readtable))) (unintern name)))",
      "(\"A?B\" \"|A?B|\" T (A :Q B) T (:Q :R) :THE-STANDARD-READTABLE :NO-READTABLE)" },
    /* PEEK-CHAR and READ go by the readtable's blanks, and READ from a stream hands the function a stream that
       stands at the same place */
    { "(let ((*readtable* (copy-readtable))) (set-syntax-from-char #\\x #\\Space) (set-macro-character #\\?"
      " (lambda (s c) (declare (ignore c)) (list :q (read s t nil t)))) (list (with-input-from-string (in"
      " \"xxa\") (peek-char t in)) (with-input-from-string (in \"abxcd\") (list (read in) (read-char in)))"
      " (with-input-from-string (in \"(1 ?(2\") (handler-case (read in) (end-of-file () :end-of-file)))"
      " (with-input-from-string (in \"?(a ?b) c\") (list (read in) (read in))) (multiple-value-list"
      " (read-from-string \"y ?ab c\" t nil :start 2 :end 5))))",
      "(#\\a (AB #\\c) :END-OF-FILE ((:Q (A (:Q B))) C) ((:Q AB) 5))" },
    /* the function that # has for a sub-character of the standard reads on from a stream as if the #, the number and
       the sub-character had been read (issue #507) */
    { "(list (with-input-from-string (s \"ff\") (funcall (get-dispatch-macro-character #\\# #\\R) s #\\R"
      " 16)) (with-input-from-string (s \"101 rest\") (funcall (get-dispatch-macro-character #\\# #\\b) s"
      " #\\b nil)) (with-input-from-string (s \"1 2) rest\") (funcall (get-dispatch-macro-character #\\#"
      " #\\() s #\\( 3)))",
      "(255 5 #(1 2 2))" },
    /* NIL takes the function of a sub-character away again, and a sub-character of the standard then means what it
       meant (issue #507) */
    { "(let ((*readtable* (copy-readtable nil))) (set-dispatch-macro-character #\\# #\\' (lambda (s c n)"
      " (declare (ignore s c n)) :mine)) (list (read-from-string \"#'car\") (progn"
      " (set-dispatch-macro-character #\\# #\\' nil) (functionp (get-dispatch-macro-character #\\# #\\')))"
      " (equal (read-from-string \"#'car\") '(function car))))",
      "(:MINE T T)" },
    /* a vector with a comma in it inside a backquote reads back from what either printer writes of it, and a #1A is
       one too (issue #587) */
    { "(let ((form '`(a #(b ,c ,@d) e)) (x 4)) (list (equal (read-from-string (prin1-to-string form)) form)"
      " (equal (read-from-string (let ((*print-pretty* t)) (prin1-to-string form))) form) (let"
      " ((*print-pretty* t)) (prin1-to-string form)) `#1A(1 ,x) (handler-case `#1(a ,x) (error ()"
      " :refused))))",
      "(T T \"`(A #(B ,C ,@D) E)\" #(1 4) :REFUSED)" },
    /* the function that the reader calls for a macro character of Lisp's stays a name inside COMMON-LISP (issue
       #507) */
    { "(let ((*readtable* (copy-readtable nil))) (set-macro-character #\\$ (lambda (s c) (declare (ignore s"
      " c)) 1)) (list (read-from-string \"$\") (nth-value 1 (find-symbol \"%READER-MACRO\""
      " \"COMMON-LISP\"))))",
      "(1 :INTERNAL)" },
    /* CCASE stores what STORE-VALUE is given in the place and goes through its clauses again, and evaluates the
       forms inside the place once (issue #435) */
    { "(let ((x 3) (v (vector 9 2)) (i 0)) (list (handler-bind ((type-error (lambda (c) (store-value (1-"
      " (type-error-datum c)) c)))) (ccase x (1 'one))) x (handler-bind ((type-error (lambda (c)"
      " (store-value 2 c)))) (ccase (aref v (progn (incf i) 0)) (2 'two))) v i (handler-case (ccase x (t"
      " :all)) (type-error (c) (type-error-expected-type c))) (handler-case (ecase x ((2 3) :more)"
      " (otherwise :all)) (type-error (c) (list (type-error-datum c) (type-error-expected-type c))))))",
      "(ONE 1 TWO #(2 2) 1 (MEMBER T) (1 (MEMBER 2 3 OTHERWISE)))" },
    /* a condition of the type in *BREAK-ON-SIGNALS* comes to BREAK before a handler is asked, one of the substrate's
       too; the variable is NIL meanwhile, and CONTINUE goes on to the handlers (issue #435) */
    { "(let* ((out (make-string-output-stream)) (*debug-io* (make-two-way-stream (make-string-input-stream"
      " \"\") out)) (seen :unset)) (list (restart-case (let ((*break-on-signals* 'error)) (handler-case"
      " (error \"no ~A\" 1) (error () :handled))) (abort () :stopped)) (get-output-stream-string out) (let"
      " ((*break-on-signals* 'warning)) (handler-case (error \"no\") (error () :handled))) (restart-case"
      " (let ((*break-on-signals* 'type-error)) (handler-case (car 1) (error () :handled))) (abort ()"
      " :stopped-in-c)) (restart-case (let ((*break-on-signals* t)) (handler-bind ((condition (lambda (c)"
      " (declare (ignore c)) (throw 'out :handled)))) (catch 'out (signal \"x\")))) (abort ()"
      " :stopped-for-any)) (let ((cl::%debugger (lambda (c) (declare (ignore c)) (setq seen"
      " *break-on-signals*) (continue))) (*break-on-signals* 'error)) (handler-case (error \"no\") (error"
      " () :went-on-to-the-handler))) seen))",
      "(:STOPPED \"break: *BREAK-ON-SIGNALS* is ERROR, and a condition of that type was signalled: no 1\""
      " :HANDLED :STOPPED-IN-C :STOPPED-FOR-ANY :WENT-ON-TO-THE-HANDLER NIL)" },
    /* a program says how a place of its own is written, with DEFINE-SETF-EXPANDER, the long DEFSETF and DEFINE-
       MODIFY-MACRO, and the macros that read a place and write it go by that; GET-SETF-EXPANSION gives the five
       values of any place (issue #513) */
    { "(prog1 (progn (defun st-last-of (l) (car (last l))) (define-setf-expander st-last-of (l &environment"
      " env) (multiple-value-bind (vars vals stores writer reader) (get-setf-expansion l env) (declare"
      " (ignore stores writer)) (let ((store (gensym))) (values vars vals (list store) `(progn (rplaca"
      " (last ,reader) ,store) ,store) `(st-last-of ,reader))))) (defun st-second (l) (cadr l)) (defsetf"
      " st-second (l) (new) `(progn (rplaca (cdr ,l) ,new) ,new)) (define-modify-macro st-maxf (&optional"
      " (other 0) &rest more) max) (let ((l (list 1 2 3)) (i 0)) (list (setf (st-last-of l) 9) (incf"
      " (st-last-of (progn (incf i) l)) 10) (push :p (st-second l)) (st-maxf (car l) 5 7) (rotatef"
      " (st-last-of l) (car l)) l i (multiple-value-bind (temps forms stores writer reader)"
      " (get-setf-expansion '(st-second (f x))) (declare (ignore writer)) (list (length temps) forms"
      " (length stores) (eq (car reader) 'st-second))) (multiple-value-bind (temps forms stores writer"
      " reader) (get-setf-expansion '(st-plain 1)) (declare (ignore temps stores)) (list forms (equal (cadr"
      " writer) '(function (setf st-plain))) (eq (car reader) 'st-plain)))))) (mapc #'unintern '(st-last-of"
      " st-second st-maxf st-plain)))",
      "(9 19 (:P . 2) 7 NIL (19 (:P . 2) 7) 1 (1 ((F X)) 1 T) ((1) T T))" },
    /* a compiler macro, which the compiler asks about a call of the name's function for everybody, written (name
       ...), (funcall #'name ...) or as a SETF of a place: not where a declaration says NOTINLINE, not for a function
       of FLET, not for (funcall 'name ...); a local INLINE wins over a NOTINLINE for the whole world, a macro that
       fails does so when its call runs, and (setf compiler-macro-function) takes it away (issue #514) */
    { "(prog1 (progn (defun st-tag (x) (list :function x)) (define-compiler-macro st-tag (&whole form x)"
      " \"folds\" (cond ((eql x 0) form) ((eql x 9) (error \"no nine\")) (t `(list :compiler-macro ,x))))"
      " (defun (setf st-tag) (new l) (rplaca l (list :function new)) new) (define-compiler-macro (setf"
      " st-tag) (new l) `(let ((n ,new)) (rplaca ,l (list :compiler-macro n)) n)) (flet ((run (body &rest"
      " arguments) (apply (compile nil body) arguments))) (list (run '(lambda (a) (st-tag a)) 1) (run"
      " '(lambda () (st-tag 0))) (run '(lambda (a) (declare (notinline st-tag)) (st-tag a)) 2) (run"
      " '(lambda (a) (funcall #'st-tag a)) 3) (run '(lambda (a) (funcall 'st-tag a)) 4) (run '(lambda (a)"
      " (flet ((st-tag (x) (list :local x))) (st-tag a))) 5) (run '(lambda (l) (setf (st-tag l) 6) l) (list"
      " 0)) (run '(lambda (l) (declare (notinline (setf st-tag))) (setf (st-tag l) 7) l) (list 0)) (progn"
      " (proclaim '(notinline st-tag)) (list (run '(lambda () (st-tag 8))) (run '(lambda () (declare"
      " (inline st-tag)) (st-tag 8))))) (progn (declaim (inline st-tag)) (let ((f (compile nil '(lambda"
      " (go) (if go (st-tag 9) :not-called))))) (list (funcall f nil) (handler-case (funcall f t) (error"
      " (c) (princ-to-string c)))))) (progn (setf"
      " (compiler-macro-function 'st-tag) nil) (run '(lambda () (st-tag 10)))) (compiler-macro-function"
      " 'st-tag) (functionp (compiler-macro-function '(setf st-tag) nil))))) (mapc #'unintern '(st-tag)))",
      "((:COMPILER-MACRO 1) (:FUNCTION 0) (:FUNCTION 2) (:COMPILER-MACRO 3) (:FUNCTION 4) (:LOCAL 5)"
      " ((:COMPILER-MACRO 6)) ((:FUNCTION 7)) ((:FUNCTION 8) (:COMPILER-MACRO 8)) (:NOT-CALLED \"no nine\")"
      " (:FUNCTION 10) NIL T)" },
    /* a name of DEFINE-SYMBOL-MACRO's stands for its form wherever nothing binds it, walked and compiled: read, set
       with SETQ and as a place, hidden by a binding and by SYMBOL-MACROLET; MACROEXPAND-1 gives the form as it was
       written; a special variable cannot become one, and DEFVAR and DEFCONSTANT refuse one (issue #511) */
    { "(prog1 (progn (defvar *st-cell* (list 1 2)) (define-symbol-macro st-head (car *st-cell*))"
      " (define-symbol-macro st-count (values (incf (cadr *st-cell*)))) (list st-head (setq st-head 5)"
      " (incf st-head) (let ((st-head :let)) st-head) (symbol-macrolet ((st-head :local)) st-head) ((lambda"
      " (st-head) st-head) :parameter) st-count st-count (prin1-to-string (macroexpand-1 'st-count))"
      " (prin1-to-string (multiple-value-list (macroexpand-1 'st-head))) (funcall (compile nil '(lambda (x)"
      " (setq st-head x) (list st-head st-count (let ((st-head :let)) st-head)))) 9) (copy-list *st-cell*)"
      " (boundp 'st-head) (handler-case (eval '(define-symbol-macro *st-cell* 1)) (program-error ()"
      " :program-error)) (handler-case (defvar st-head 1) (error (c) (princ-to-string c))) (handler-case"
      " (defconstant st-head 1) (error () :refused)) (handler-case (eval '(define-symbol-macro :st-key 1))"
      " (program-error (c) (princ-to-string c))) (progn (setf (symbol-plist 'st-count) nil) (handler-case"
      " (eval 'st-count) (unbound-variable () :a-variable-again))))) (mapc #'unintern '(st-head st-count"
      " *st-cell*)))",
      "(1 5 6 :LET :LOCAL :PARAMETER 3 4 \"(VALUES (INCF (CADR *ST-CELL*)))\" \"((CAR *ST-CELL*) T)\" (9 5"
      " :LET) (9 5) NIL :PROGRAM-ERROR \"ST-HEAD is a symbol macro, and cannot be made a variable or a"
      " constant\" :REFUSED \":ST-KEY is a constant, and cannot be a symbol macro\" :A-VARIABLE-AGAIN)" },
    /* every expansion goes through the function that *MACROEXPAND-HOOK* holds, which gets the function that expands,
       the form and the environment: a macro's, and the one of a name that stands for a form, for MACROEXPAND-1 and
       for EVAL; the variable holds FUNCALL to begin with, and a hook can give another form (issue #512; what the
       compiler expands under a hook is in tools/session.txt, since the compiler of this text is walked and the hook
       would hear of its own macros) */
    { "(prog1 (progn (defvar *st-heard* nil) (defmacro st-twice (x) (list '* 2 x)) (define-symbol-macro"
      " st-name (list :expanded)) (setf (symbol-function 'st-hook) (compile nil '(lambda (expander form"
      " env) (setq *st-heard* (cons (if (consp form) (car form) form) *st-heard*)) (funcall expander form"
      " env)))) (flet ((heard (name) (prog1 (and (member name *st-heard*) t) (setq *st-heard* nil)))) (list"
      " (eq *macroexpand-hook* 'funcall) (let ((*macroexpand-hook* 'st-hook)) (macroexpand-1 '(st-twice"
      " 4))) (heard 'st-twice) (let ((*macroexpand-hook* #'st-hook)) (macroexpand-1 'st-name)) (heard"
      " 'st-name) (let ((*macroexpand-hook* 'st-hook)) (macroexpand-1 '(car x))) (heard 'car)"
      " (macroexpand-1 '(st-twice 4)) *st-heard* (mapcar #'prin1-to-string (let ((*macroexpand-hook*"
      " (compile nil '(lambda (expander form env) (declare (ignore expander env)) (list 'quote form)))))"
      " (list (macroexpand-1 '(st-twice 5)) (macroexpand-1 'st-name) (macroexpand-1 '(car x)))))))) (mapc"
      " #'unintern '(st-twice st-name st-hook *st-heard*)))",
      "(T (* 2 4) T (LIST :EXPANDED) T (CAR X) NIL (* 2 4) NIL (\"'(ST-TWICE 5)\" \"'ST-NAME\" \"(CAR"
      " X)\"))" },
    /* a division by zero says which function divided and the two numbers it had (ARITHMETIC-ERROR-OPERATION,
       ARITHMETIC-ERROR-OPERANDS): the function that the program called, also for a ratio, a float and a complex
       number; EXPT says itself for zero to a negative power; an overflow, and a division by zero that a float's own
       arithmetic finds, say NIL for both, also right after another function divided; the readers take nothing but an
       ARITHMETIC-ERROR, */
    { "(flet ((seen (function &rest numbers) (handler-case (apply function numbers) (arithmetic-error (c)"
      " (list (arithmetic-error-operation c) (arithmetic-error-operands c)))))) (list (seen #'/ 1 0) (seen"
      " #'/ 0) (seen #'/ 6 3 0) (seen #'floor 7 0) (seen #'truncate 7 0) (seen #'ceiling 7 0) (seen #'round"
      " 7 0) (seen #'mod 7 0) (seen #'rem 7 0) (seen #'ffloor 7 0) (seen #'/ 1/2 0) (seen #'floor 1/2 0)"
      " (seen #'/ 1.5 0) (seen #'/ 2 0.0) (seen #'floor 7.5 0) (seen #'/ #c(1 2) 0) (seen #'expt 0 -1)"
      " (progn (floor 9 2) (seen #'expt 0.0 -1)) (progn (/ 9 3) (seen #'log 0)) (seen #'exp 1000.0) (seen"
      " #'/ (expt 10 30) 0) (seen #'/ 8 2) (handler-case (arithmetic-error-operation 5) (type-error ()"
      " :type-error)) (handler-case (arithmetic-error-operands (make-condition 'simple-error)) (type-error"
      " (c) (type-error-expected-type c))) (let ((made (make-condition 'division-by-zero))) (list"
      " (arithmetic-error-operation made) (arithmetic-error-operands made)))))",
      "((/ (1 0)) (/ (1 0)) (/ (2 0)) (FLOOR (7 0)) (TRUNCATE (7 0)) (CEILING (7 0)) (ROUND (7 0)) (MOD (7"
      " 0)) (REM (7 0)) (FFLOOR (7 0)) (/ (1/2 0)) (FLOOR (1/2 0)) (/ (1.5 0)) (/ (2 0.0)) (FLOOR (7.5 0))"
      " (/ (#C(1 2) 0)) (EXPT (0 -1)) (NIL NIL) (NIL NIL) (NIL NIL) (/ (1000000000000000000000000000000 0))"
      " 4 :TYPE-ERROR ARITHMETIC-ERROR (NIL NIL))" },
    /* SLEEP takes a part of a second, a ratio or a float, and waits until the tick of the timer at or after it; a
       time below zero and what is no real number are TYPE-ERRORs, */
    { "(flet ((ticks (time) (let ((start (get-internal-real-time))) (sleep time) (-"
      " (get-internal-real-time) start)))) (list (<= 3 (ticks 3/100) 200) (<= 3 (ticks 0.025) 200) (<= 3"
      " (ticks 0.025d0) 200) (<= 1 (ticks 1/1000) 200) (<= 0 (ticks 0) 200) (<= 0 (ticks 0.0) 200)"
      " (handler-case (sleep -1/2) (type-error (c) (let ((type (type-error-expected-type c))) (cons"
      " (symbol-name (car type)) (cdr type))))) (handler-case (sleep -0.5) (type-error (c)"
      " (type-error-datum c))) (handler-case (sleep 'soon) (type-error () :type-error)) (handler-case"
      " (sleep (expt 10 200)) (type-error () :type-error))))",
      "(T T T T T T (\"REAL\" 0 1099511627776) -0.5 :TYPE-ERROR :TYPE-ERROR)" },
    /* a :START or an :END that names no part of a sequence is a TYPE-ERROR of the bound that is wrong: the start,
       one of the integers from 0 to the length, or else the end, one of those from the start to the length; for a
       list that was not measured the type has no upper end; the words are the ones that were, */
    { "(flet ((seen (thunk) (handler-case (funcall thunk) (type-error (c) (list (type-error-datum c)"
      " (type-error-expected-type c)))))) (list (seen (lambda () (subseq \"abc\" 2 5))) (seen (lambda ()"
      " (subseq \"abc\" 4))) (seen (lambda () (subseq \"abc\" -1 2))) (seen (lambda () (subseq \"abc\" 2"
      " 1))) (seen (lambda () (remove 1 '(1 2) :start 3))) (seen (lambda () (fill (vector 0 0 0) 'x :start"
      " 'a))) (seen (lambda () (fill (vector 0 0 0) 'x :end -1))) (seen (lambda () (find 1 '(1 2 3) :start"
      " 4))) (seen (lambda () (position 9 '(1 2 3) :end 4))) (seen (lambda () (find 1 '(1 2) :start 'a)))"
      " (seen (lambda () (find 1 '(1 2) :start 1 :end 0))) (seen (lambda () (subseq '(1 2 3) -1))) (seen"
      " (lambda () (string= \"abc\" \"abc\" :end1 4))) (seen (lambda () (string< \"abc\" \"abd\" :start1 2"
      " :end1 1))) (seen (lambda () (string-lessp \"a\" \"b\" :start2 nil))) (seen (lambda ()"
      " (make-string-input-stream \"abc\" 4))) (seen (lambda () (make-string-input-stream \"abc\" 2 1)))"
      " (handler-case (subseq \"abc\" 2 5) (error (c) (princ-to-string c))) (handler-case"
      " (make-string-input-stream \"abc\" 2 1) (error (c) (princ-to-string c)))))",
      "((5 (INTEGER 2 3)) (4 (INTEGER 0 3)) (-1 (INTEGER 0 3)) (1 (INTEGER 2 3)) (3 (INTEGER 0 2)) (A"
      " (INTEGER 0 3)) (-1 (INTEGER 0 3)) (4 (INTEGER 0 3)) (4 (INTEGER 0 3)) (A (INTEGER 0)) (0 (INTEGER"
      " 1)) (-1 (INTEGER 0)) (4 (INTEGER 0 3)) (1 (INTEGER 2 3)) (NIL (INTEGER 0 1)) (4 (INTEGER 0 3)) (1"
      " (INTEGER 2 3)) \"\\\"abc\\\" has no part from 2 to 5\" \"the characters from 2 to 1 are no part of"
      " \\\"abc\\\"\")" },
    /* GET-INTERNAL-RUN-TIME counts the ticks that found the calling thread at work: an integer that never goes back
       and never passes the clock's, and an argument is a PROGRAM-ERROR, */
    { "(let ((a (get-internal-run-time))) (list (integerp a) (>= a 0) (<= a (get-internal-run-time)) (<="
      " (get-internal-run-time) (get-internal-real-time)) (dotimes (i 1000 :never-back) (let ((now"
      " (get-internal-run-time))) (if (< now a) (return :went-back)) (setq a now))) (handler-case (eval"
      " '(get-internal-run-time 1)) (program-error () :program-error))))",
      "(T T T T :NEVER-BACK :PROGRAM-ERROR)" },
    /* *PRINT-CIRCLE*: what an object holds twice is written once, behind #n=, and is #n# after that, so a list that
       is its own rest has an end; a number and a symbol in a package get no label, the label stands before a # of
       *PRINT-LEVEL*, what a condition says is written without, and WRITE takes :CIRCLE, */
    { "(let ((x (list 1 2)) (y (list 'quote 'a)) (v (vector 0 0)) (s (make-symbol \"S\"))) (rplacd (cdr x)"
      " x) (setf (aref v 1) v) (list (let ((*print-circle* t)) (list (prin1-to-string x) (prin1-to-string"
      " (list y y s s (cdr x))) (prin1-to-string v) (princ-to-string (list 1.5 1.5 'a 'a \"s\" (list y)"
      " (cons y y))) (let ((*print-level* 1)) (prin1-to-string (list y y))) (let ((*print-length* 2))"
      " (prin1-to-string (list y 2 y))) (handler-case (subseq (vector y y) 1 5) (error (c) (princ-to-string"
      " c))) (handler-case (error \"~S\" (list y y)) (error (c) (princ-to-string c)))"
      " (with-standard-io-syntax *print-circle*) (write-to-string (list y y) :circle nil) (write-to-string"
      " (list y y)))) *print-circle* (write-to-string (list y y) :circle t) (let ((*print-length* 5))"
      " (prin1-to-string x))))",
      "((\"#1=(1 2 . #1#)\" \"(#1='A #1# #2=#:S #2# #3=(2 1 . #3#))\" \"#1=#(0 #1#)\" \"(1.5 1.5 A A s"
      " (#1='A) (#1# . #1#))\" \"(#1=# #1#)\" \"('A 2 ...)\" \"#('A 'A) has no part from 1 to 5\" \"('A"
      " 'A)\" NIL \"('A 'A)\" \"(#1='A #1#)\") NIL \"(#1='A #1#)\" \"(1 2 1 2 1 ...)\")" },
};

/* The texts of the table above that give something else when what is
 * compiled is made code for the processor as well (native_selftest): a
 * listing says so. */
static const struct {
    const char *text, *printed;
} translated[] = {
    { "(with-output-to-string (*standard-output*) (disassemble (compile nil '(lambda (x) (car x)))))",
      "\"(LAMBDA (X)): 1 local variable, 1 word of stack, translated for the processor\n0   LOCAL 0\n1   CAR\n"
      "2   RETURN\n\"" },
    { "(with-output-to-string (*standard-output*) (disassemble '(lambda (x) (lambda () x))))",
      "\"(LAMBDA (X)): 1 local variable, 1 word of stack, translated for the processor\n0   LOCAL 0\n"
      "1   CLOSURE (LAMBDA NIL) 1\n2   RETURN-ONE\n"
      "(LAMBDA NIL): 0 local variables, 1 word of stack, translated for the processor\n0   CLOSED 0\n"
      "1   RETURN-ONE\n\"" },
};

/* Texts that give one thing on a machine of one kind and something else on
 * the other: with I/O ports or without, with a screen or without. */
static const struct {
    const char *text, *printed, *otherwise;
} either[] = {
    /* the line status of the serial port, where that is a port */
    { "(handler-case (integerp (clara.unsafe:port-8 #x3fd)) (error (c) (format nil \"~A\" c)))", "T",
      "\"this machine has no I/O ports\"" },
    { "(handler-case (setf (clara.unsafe:port-8 #x80) 0) (error (c) (format nil \"~A\" c)))", "0",
      "\"this machine has no I/O ports\"" },
    /* which of the two this is, for #+ and #- */
    { "*features*", "(:CLARA :X86-64)", "(:CLARA :ARM64)" },
    /* and for a program that asks where it runs: the machine by that name, its processor a text that it reads from
       the chip (issue #617), the software this system, and NIL for the name and the place that nobody told it */
    { "(list (machine-type) (stringp (machine-version)) (machine-instance) (software-type) (software-version)"
      " (short-site-name) (long-site-name))",
      "(\"X86-64\" T NIL \"ClaraOS\" \"" CLARA_VERSION "\" NIL NIL)",
      "(\"ARM64\" T NIL \"ClaraOS\" \"" CLARA_VERSION "\" NIL NIL)" },
    /* the time of day, where the firmware has a clock: later than the beginning of 2026, and not going backwards */
    { "(handler-case (let ((now (get-universal-time))) (list (> now 3976214400) (<= now (get-universal-time))))"
      " (error (c) (format nil \"~A\" c)))",
      "(T T)", "\"this machine does not know what time it is: its firmware did not say\"" },
    /* and that time taken apart: nine values, of which the year is this one or a later one */
    { "(handler-case (let ((now (multiple-value-list (get-decoded-time)))) (list (length now) (>= (nth 5 now) 2026)))"
      " (error (c) (format nil \"~A\" c)))",
      "(9 T)", "\"this machine does not know what time it is: its firmware did not say\"" },
    /* what the firmware said about the machine */
    { "(list (keywordp (clara.unsafe:serial-device)) (integerp (nth-value 1 (clara.unsafe:serial-device)))"
      " (let ((screen (multiple-value-list (clara.unsafe:framebuffer)))) (or (null (car screen)) (length screen))))",
      "(T T 7)", "(T T T)" },
    /* and where it put the configuration space of the PCI devices: the first of them is there to be read */
    { "(multiple-value-bind (base first last) (clara.unsafe:pci-configuration)"
      " (if base (list (= base (clara.unsafe:map-memory base 4096)) (/= (clara.unsafe:memory-16 base) #xffff)"
      " (<= first last)) 'none))",
      "(T T T)", "NONE" },
};

/* The evaluator, and the language that lisp/boot.lisp builds on it. Then a
 * function that calls itself without end: the evaluator has to say that
 * the stack is full, well before the guard page says it. Returns how many
 * texts there were, and leaves how deep the function got in *deep.
 *
 * %SELF-TEST runs this again from the prompt, which is how the boot test
 * puts all of it through a collection at every safe point. */
enum {
    WATCHED = 200,      /* the safe points of compiled code that begin with a collection, to a text, */
    WATCHED_NATIVE = 50 /* and those of code for the processor, where a collection goes through the whole world */
};

static int g_translating; /* what is compiled is made code for the processor as well: for what the self-test says */

/* A collection before each of the next so many safe points that the code of
 * a text comes to: the processor's, when the texts are translated, and the
 * machine's otherwise. */
static void watch(unsigned points)
{
    if (g_translating)
        lisp_native_watched(points);
    else
        lisp_compiled_watched(points);
}

static unsigned eval_texts(int64_t *deep, lisp compiler, unsigned watched)
{
    struct lisp_symbol *package = lisp_as_symbol(lisp_roots.package);
    lisp user = package->value, packages = lisp_roots.packages;
    unsigned texts = sizeof evaluations / sizeof evaluations[0], others = sizeof either / sizeof either[0], wrong = 0;
    const char *who = g_translating ? "the processor" : compiler ? "compiled code" : "the evaluator";
    struct text printed;
    int64_t depth;

    package->value = lisp_make_package("CLARA.SELF-TEST", NULL, lisp_cons(lisp_roots.common_lisp, LISP_NIL));
    for (unsigned i = 0; i < texts; i++) {
        const char *expected = evaluations[i].printed;

        for (unsigned k = 0; compiler && k < sizeof compiled / sizeof compiled[0]; k++)
            if (same(evaluations[i].text, compiled[k].text))
                expected = compiled[k].printed;
        watch(watched);
        evaluate_text(evaluations[i].text, &printed, compiler);
        if (!same(printed.chars, expected)) {
            kprintf("lisp self-test: to %s, %s gave %s, not %s\n", who, evaluations[i].text, printed.chars, expected);
            wrong++;
        }
    }
    for (unsigned i = 0; i < others; i++) {
        watch(watched);
        evaluate_text(either[i].text, &printed, compiler);
        if (!same(printed.chars, either[i].printed) && !same(printed.chars, either[i].otherwise)) {
            kprintf("lisp self-test: to %s, %s gave %s, not %s or %s\n", who, either[i].text, printed.chars,
                    either[i].printed, either[i].otherwise);
            wrong++;
        }
    }
    texts += others;
    for (unsigned i = 0; compiler && i < sizeof compilations / sizeof compilations[0]; i++, texts++) {
        const char *expected = compilations[i].printed;

        for (unsigned k = 0; g_translating && k < sizeof translated / sizeof translated[0]; k++)
            if (same(compilations[i].text, translated[k].text))
                expected = translated[k].printed;
        watch(watched);
        evaluate_text(compilations[i].text, &printed, 0);
        if (!same(printed.chars, expected)) {
            kprintf("lisp self-test: with a compiler, %s gave %s, not %s\n", compilations[i].text, printed.chars,
                    expected);
            wrong++;
        }
    }
    if (wrong)
        panic("lisp self-test: %s gave %u wrong answers out of %u", who, wrong, texts);

    watch(watched);
    evaluate_text("(defvar *depth* 0) (defun dive (n) (setq *depth* n) (+ 1 (dive (+ n 1)))) (dive 1)", &printed, compiler);
    watch(0);
    if (!same(printed.chars, STACK_FULL))
        panic("lisp self-test: to %s, a function that calls itself without end gave %s", who, printed.chars);
    evaluate_text("*depth*", &printed, 0);
    depth = lisp_fixnum_value(lisp_values.value[0]);
    if (depth < 1000)
        panic("lisp self-test: to %s, a function could call itself only %lld deep", who, (long long)depth);
    /* And one that keeps nothing in hand while it does: its calls take the least of the value stack that a
     * call can take, so what stops compiled code is how deep the thread's own stack may go. The evaluator
     * comes to that end with the function above, and is spared this one: where every safe point of its
     * collects, it is some thousands of collections for nothing new. */
    if (compiler) {
        evaluate_text("(defun deeper (n) (deeper n)) (deeper 1)", &printed, compiler);
        if (!same(printed.chars, STACK_FULL))
            panic("lisp self-test: to %s, a function that only calls itself gave %s", who, printed.chars);
    }

    /* The packages the texts made go with the self-test's own, and so does what the last texts gave:
     * a value that is left there holds on to its package, and to every function in it. */
    package->value = user;
    lisp_roots.packages = packages;
    lisp_values.count = 1;
    for (unsigned i = 0; i < LISP_VALUES_MAX; i++)
        lisp_values.value[i] = LISP_NIL;
    *deep = depth;
    return texts;
}

unsigned lisp_eval_texts(void)
{
    int64_t depth;

    return eval_texts(&depth, 0, 0);
}

/* What the heap holds, once what nobody holds has been collected. In a
 * heap that is an image's that collection is the first: it frees what the
 * threads held that ran when the image was saved, and it finds the free
 * blocks, which were in no list until now. */
static void heap_report(void)
{
    uint64_t count[LISP_TYPES], bytes;
    struct lisp_functions functions;
    struct lisp_code_state code;
    struct lisp_heap heap;

    lisp_collect();
    bytes = lisp_heap_census(count);
    lisp_heap_state(&heap);
    kprintf("lisp: %llu KiB of heap in use after %llu collections: %llu conses, %llu symbols, %llu strings,\n",
            bytes >> 10, heap.collections, count[LISP_CONS], count[LISP_SYMBOL], count[LISP_STRING]);
    kprintf("lisp:   %llu vectors, %llu packages, %llu functions, %llu structures, %llu conditions,\n",
            count[LISP_VECTOR], count[LISP_PACKAGE], count[LISP_FUNCTION], count[LISP_STRUCTURE],
            count[LISP_CONDITION]);
    kprintf("lisp:   %llu threads, %llu locks, %llu events, %llu double floats, %llu bignums, %llu ratios and\n",
            count[LISP_THREAD], count[LISP_LOCK], count[LISP_EVENT], count[LISP_DOUBLE], count[LISP_BIGNUM],
            count[LISP_RATIO]);
    kprintf("lisp:   %llu complex numbers\n", count[LISP_COMPLEX]);
    lisp_heap_functions(&functions);
    kprintf("lisp:   of the functions %llu are in C, %llu are compiled, %llu of them macros, and %llu are walked\n",
            functions.in_c, functions.compiled + functions.macros, functions.macros, functions.walked);
    lisp_code_state(&code);
    kprintf("lisp:   the processor runs %llu of the compiled ones itself, %llu KiB of code, and the machine %llu\n",
            functions.native, (code.size - code.free) >> 10, functions.compiled - functions.native);
}

/* The evaluator's self-test, and then what the heap holds once the
 * self-tests' own objects have been collected. */
static void eval_selftest(void)
{
    uint64_t collections, frames, lists = 0;
    struct lisp_heap heap;
    struct text printed;
    int64_t depth;
    unsigned texts = eval_texts(&depth, 0, 0);

    /* Nobody asks for the next collection: the evaluator has to see for itself that it is time. When
     * that is depends on how much was in use after the last one, so there is one first, with
     * nothing in hand, and then lists by the thousand until the evaluator has stopped for one. It
     * is due when as many bytes have been made as were in use, and a thousand lists are 48000 of
     * them: twice that many, and a megabyte more, are lists enough. */
    lisp_collect();
    lisp_heap_state(&heap);
    collections = heap.collections;
    for (uint64_t in_use = heap.size - heap.free; heap.collections == collections; lists += 1000) {
        if (lists * 48 > 2 * in_use + (1 << 20))
            panic("lisp self-test: the evaluator made %llu lists and did not once stop to collect", lists);
        evaluate_text("(dotimes (i 1000) (list i i i))", &printed, 0);
        lisp_heap_state(&heap);
    }

    /* A text that is read or loaded is written out in page frames first, and those have to come
     * back. A hundred texts of either kind that kept theirs would be a hundred frames; what the
     * heap grows by meanwhile is a few. */
    frames = pmm_free_frames();
    evaluate_text("(dotimes (i 100) (read-from-string \"(a text)\") (cl::%load-text \"(car '(a text))\" \"a text\"))",
                  &printed, 0);
    if ((int64_t)(frames - pmm_free_frames()) > 50)
        panic("lisp self-test: two hundred texts were read and loaded, and %llu page frames did not come back",
              frames - pmm_free_frames());

    kprintf("lisp: the evaluator passed: %u texts evaluated, and a function called itself %lld deep\n", texts,
            (long long)depth);
    heap_report();
}

/* Was that object made where the heap ended, at *END? Then the heap ends
 * after it now. */
static int at_the_end(const lisp *object, uint64_t *end)
{
    if ((uint64_t)(uintptr_t)object != *end)
        return 0;
    *end += lisp_object_words(*object) * sizeof(lisp);
    return 1;
}

/* The collector. Objects that are held, on the evaluator's stack, with as
 * many again that nothing holds made in between them: after a collection
 * the first are what they were and the second are gone, and what is made
 * next goes where those were. The objects that are held make the
 * collector work: more of them wait to be looked into at one time than it
 * has room for, a list is longer than any C stack is deep, and a cons
 * leads back to itself. Once nothing is held any more, the heap is what
 * it was before.
 *
 * The blocks that the reader's self-test left free are filled before any
 * of that, with a list that is held. Made in one of those, two objects
 * that nothing holds can come to lie side by side, where each of the rest
 * lies between two that are held: the collector makes one free block of
 * the two, of a length that nothing asks for afterwards, and as much again
 * does not fit any more where the first lot was. Which objects come to
 * lie so depends on every text of the reader's self-test. */
static void collector_selftest(void)
{
    enum { ITEMS = 10000, LINKS = 50000 };
    lisp *base = lisp_stack(), wide, list = LISP_NIL, ring;
    const lisp *lost = NULL;
    struct lisp_heap before, held, again, after;
    uint64_t frames, made = 0, freed, n = 0;
    uint32_t c;

    lisp_collect(); /* what the reader's self-test left behind */
    lisp_heap_state(&before);
    frames = pmm_free_frames();

    /* A vector of two words and a cons of three, until both go to the end of the heap: any block that is
     * left free is long enough for the one or for the other. */
    lisp_push(LISP_NIL);
    for (uint64_t end = VM_HEAP_BASE + before.size, full = 0; !full;) {
        lisp filler = lisp_make_vector(1);

        full = (uint64_t)at_the_end((const lisp *)lisp_as_vector(filler), &end);
        base[0] = lisp_cons(filler, base[0]);
        full &= (uint64_t)at_the_end((const lisp *)lisp_as_cons(base[0]), &end);
    }

    wide = lisp_make_vector(ITEMS);
    lisp_push(wide);
    for (uint64_t i = 0; i < ITEMS; i++) {
        const lisp *nobodys = lisp_as_vector(lisp_make_vector(1 + i % 7))->items;

        made += 2 + i % 7;
        if (i == 6)
            lost = &nobodys[6]; /* the last word of one that nobody holds, past where a free block has its link */
        c = (uint32_t)('a' + i % 26);
        lisp_as_vector(wide)->items[i] = lisp_cons(lisp_fixnum((int64_t)i), lisp_make_string(&c, 1));
    }
    lisp_push(LISP_NIL);
    for (uint64_t i = 0; i < LINKS; i++) {
        made += 2 + i % 5;
        lisp_make_vector(1 + i % 5);
        base[2] = list = lisp_cons(lisp_fixnum((int64_t)i), list);
    }
    ring = lisp_cons(wide, LISP_NIL);
    lisp_as_cons(ring)->cdr = ring;
    lisp_push(ring);

    freed = lisp_collect();
    lisp_heap_state(&held);
    if (freed != made * sizeof(lisp))
        panic("lisp self-test: the collector freed %llu bytes where %llu were in nobody's hands", freed,
              made * sizeof(lisp));
    if (*lost != LISP_FREED)
        panic("lisp self-test: an object that the collector freed still holds %llx", *lost);
    for (uint64_t i = 0; i < ITEMS; i++) {
        lisp item = lisp_as_vector(wide)->items[i];

        if (!lisp_is_cons(item) || lisp_as_cons(item)->car != lisp_fixnum((int64_t)i) ||
            !lisp_is(lisp_as_cons(item)->cdr, LISP_STRING) ||
            lisp_as_string(lisp_as_cons(item)->cdr)->chars[0] != 'a' + i % 26)
            panic("lisp self-test: item %llu of a vector did not come through a collection", i);
    }
    for (lisp l = list; lisp_is_cons(l); l = lisp_as_cons(l)->cdr, n++)
        if (lisp_as_cons(l)->car != lisp_fixnum((int64_t)(LINKS - 1 - n)))
            panic("lisp self-test: item %llu of a list did not come through a collection", n);
    if (n != LINKS || lisp_as_cons(ring)->cdr != ring || lisp_as_cons(ring)->car != wide)
        panic("lisp self-test: a list of %u items has %llu after a collection, or a ring is no longer one", LINKS, n);

    /* As much again in nobody's hands: it all fits where the first lot was. */
    for (uint64_t i = 0; i < ITEMS; i++)
        lisp_make_vector(1 + i % 7);
    for (uint64_t i = 0; i < LINKS; i++)
        lisp_make_vector(1 + i % 5);
    lisp_heap_state(&again);
    if (again.size != held.size || held.free - again.free != made * sizeof(lisp))
        panic("lisp self-test: the heap grew from %llu to %llu bytes with %llu of it free", held.size, again.size,
              held.free);

    lisp_stack_drop(base);
    lisp_collect();
    lisp_heap_state(&after);
    if (after.size != before.size || after.free != before.free)
        panic("lisp self-test: the heap is %llu bytes with %llu free, and was %llu with %llu before the collector's test",
              after.size, after.free, before.size, before.free);
    if (frames - pmm_free_frames() > 16) /* a few stay behind as page tables */
        panic("lisp self-test: %llu page frames did not come back from the heap", frames - pmm_free_frames());
    kprintf("lisp: the collector passed: %u objects kept, %llu KiB freed and used again, a heap of %llu KiB\n",
            2 * ITEMS + LINKS + 2, freed >> 10, after.size >> 10);
}

/* The compiler, once lisp/compiler.lisp is loaded: the texts of the
 * evaluator's self-test once more, each form compiled and then run by the
 * machine of vm.c, with the answers that the evaluator gave. Then a
 * function that calls itself without end, compiled: the machine has to say
 * that the stack is full too.
 *
 * When more is asked for (new_world), all of it once again with a
 * collection where compiled code comes to a safe point, at the first
 * WATCHED of them in every text: whatever the machine fails to hold on to
 * is gone at its next call of a function in Lisp, or at the next turn of
 * its loop. The compiler and the functions that compiled code calls are
 * left alone meanwhile. They are Lisp that the evaluator walks, a
 * collection at each of their calls takes minutes where the machine is
 * emulated, and the evaluator has been through that already. */
/* Code that the compiler made has to stop and collect when enough has been made, and not only where
 * it calls a function in Lisp. Two programs show that. The first is a loop that makes lists and calls
 * nothing in Lisp. The second never jumps backwards: a function calls itself twice at every level,
 * and each call is a safe point. The next collection comes when as much has been made as is in use
 * (lisp_collect, heap.c). So each program makes twice that much or more: 30 lists of three conses
 * for each KiB in use. A count that is written here is too small on the day that the files of the
 * system have grown enough. WHOSE says what runs the code. */
static void stops_to_collect(const char *whose)
{
    struct lisp_heap heap;
    struct text printed;
    uint64_t collections;

    lisp_collect();
    lisp_heap_state(&heap);
    collections = heap.collections;
    /* The texts are read in COMMON-LISP-USER, and a name that they invent stays there in every world: they have
       the names I, N and GROW, which the texts before them had, and no other. N is the size of the heap and I is
       what is free of it, in KiB. */
    evaluate_text("(funcall (compile nil '(lambda (n) (dotimes (i n) (list i i i))))"
                  " (multiple-value-bind (n i) (cl::%room) (* 30 (- n i))))",
                  &printed, 0);
    lisp_heap_state(&heap);
    if (heap.collections == collections)
        panic("lisp self-test: %s made lists, twice what the heap held, and did not once stop to collect", whose);
    lisp_collect();
    lisp_heap_state(&heap);
    collections = heap.collections;
    evaluate_text("(funcall (compile nil '(lambda (i) (labels ((grow (n) (if (= n 0) (list 1 2 3)"
                  " (progn (grow (- n 1)) (grow (- n 1)))))) (grow i))))"
                  " (multiple-value-bind (n i) (cl::%room) (integer-length (* 30 (- n i)))))",
                  &printed, 0);
    lisp_heap_state(&heap);
    if (heap.collections == collections)
        panic("lisp self-test: %s called itself to make lists, twice what the heap held, and did not once stop"
              " to collect", whose);
}

static void compiler_selftest(int more)
{
    struct lisp_heap heap;
    uint64_t before;
    int64_t depth;
    unsigned texts = eval_texts(&depth, own_form("clara.compiler:evaluate"), 0);

    kprintf("lisp: the compiler passed: %u texts compiled and run, and a function called itself %lld deep\n", texts,
            (long long)depth);
    if (!more)
        return;
    lisp_heap_state(&heap);
    before = heap.collections;
    texts = eval_texts(&depth, own_form("clara.compiler:evaluate"), WATCHED);
    lisp_heap_state(&heap);
    kprintf("lisp: a collection at the safe points of compiled code, %u to a text: %u texts once more in %llu\n",
            WATCHED, texts, heap.collections - before);
}

/* Code for the processor, once the language, the compiler and what makes
 * such code are such code themselves: the same texts a fourth time. Each form is compiled as before, and
 * what the compiler made is then translated, every function of it, so that
 * the processor runs the text itself, and whatever of the world the text
 * calls. The answers are the evaluator's. Then the two kinds of code
 * together, since the machine still runs what is compiled while
 * *TRANSLATE* is NIL: functions of each kind that call each other, with
 * exits that pass through both, and one of the machine's that is made the
 * processor's afterwards, with a closure that was made of it before. Then
 * what a loop and a function that calls itself have to do without being
 * asked, stop for the collector, and with more asked for the texts once
 * again with a collection at the safe points of this code.
 *
 * Nothing of the texts may be left when it is over. The code lies outside
 * the heap, in pieces that are freed when the collector frees what holds
 * them (native.c): once the texts' functions are gone, as many pieces are
 * in use as before. */
static void native_selftest(int more)
{
    struct lisp_code_state code, before;
    struct lisp_heap heap;
    struct text printed;
    struct lisp_symbol *package = lisp_as_symbol(lisp_roots.package);
    lisp user = package->value, packages = lisp_roots.packages;
    uint64_t collections, ticks, entered, stepped, slow, now;
    unsigned texts;
    int64_t depth;

    lisp_collect();
    lisp_code_state(&before);
    g_translating = 1;
    lisp_native_counts(&entered, &stepped, &slow);
    ticks = timer_ticks();
    texts = eval_texts(&depth, own_form("clara.compiler:evaluate"), 0);
    ticks = timer_ticks() - ticks;
    lisp_code_state(&code);
    /* The answers would be right, too, if the machine had run the texts as before: so the code has to
     * have been made, and the processor has to have been sent into it. */
    lisp_native_counts(&now, &stepped, &slow);
    if (code.made - before.made < texts || now - entered < texts)
        panic("lisp self-test: the processor was to run %u texts itself: code was made for %llu functions, and "
              "it was entered %llu times",
              texts, code.made - before.made, now - entered);
    /* And they would be right if the processor left everything to C after all, which is what this code
     * falls back on at every turn. What it is there for is what it does alone: a function that calls
     * itself by its name, twenty thousand times, with a comparison, an addition and two subtractions to
     * a call, and a loop that adds, are C's business a few times at most, when a safe point has
     * something to look at. */
    package->value = lisp_make_package("CLARA.SELF-TEST", NULL, lisp_cons(lisp_roots.common_lisp, LISP_NIL));
    evaluate_text("(defun alone (n) (if (< n 2) n (+ (alone (- n 1)) (alone (- n 2)))))"
                  " (defun adds () (let ((sum 0)) (dotimes (i 10000) (setq sum (+ sum i))) sum))",
                  &printed, own_form("clara.compiler:evaluate"));
    /* (what compiled the two is such code as well, and has left instructions to C by now: only the calls
     * are counted, which the evaluator makes) */
    lisp_native_counts(&entered, &stepped, &slow);
    evaluate_text("(list (alone 20) (adds))", &printed, 0);
    lisp_native_counts(&entered, &now, &collections);
    if (!same(printed.chars, "(6765 49995000)") || now - stepped > 100 || collections - slow > 100)
        panic("lisp self-test: the processor gave %s, and left %llu instructions and %llu calls to C that are its own",
              printed.chars, now - stepped, collections - slow);
    /* The machine's code and the processor's, each calling the other nine and ten deep, and a THROW and
     * an error that go out through all of it. SLOW is the machine's, compiled while nothing was
     * translated, and so is the function that it has made by then, which counts; both are the
     * processor's once SLOW is translated, and the count goes on where it was. */
    evaluate_text("(setq clara.native:*translate* nil)"
                  " (defun slow (n f) (if (= n 0) (funcall f) (+ 1 (quick (- n 1) f))))"
                  " (defun counter () (let ((n 0)) (lambda () (setq n (+ n 1)))))"
                  " (defvar *count* (counter))"
                  " (setq clara.native:*translate* t)"
                  " (defun quick (n f) (if (= n 0) (funcall f) (+ 1 (slow (- n 1) f))))"
                  " (list (clara.native:translated-p 'slow) (clara.native:translated-p 'quick)"
                  " (slow 9 (lambda () 0)) (quick 10 (lambda () 0))"
                  " (catch 'out (slow 7 (lambda () (throw 'out 'thrown))))"
                  " (handler-case (quick 6 (lambda () (error \"no\"))) (error () 'failed))"
                  " (clara.native:translated-p *count*) (funcall *count*)"
                  " (progn (clara.native:translate 'slow) (clara.native:translate 'counter)"
                  " (clara.native:translated-p 'slow))"
                  " (clara.native:translated-p *count*) (funcall *count*) (slow 9 (lambda () 0)))",
                  &printed, own_form("clara.compiler:evaluate"));
    if (!same(printed.chars, "(NIL T 9 10 THROWN FAILED NIL 1 T T 2 9)"))
        panic("lisp self-test: the machine's code and the processor's, calling each other, gave %s", printed.chars);
    package->value = user; /* and the package goes, with the functions in it */
    lisp_roots.packages = packages;
    lisp_values.count = 1;
    lisp_values.value[0] = LISP_NIL;
    kprintf("lisp: code for the processor passed: %u texts in %llu functions and %llu ms, one called itself %lld deep\n",
            texts, code.made - before.made, ticks * (1000 / TIMER_HZ), (long long)depth);
    stops_to_collect("code for the processor");
    lisp_heap_state(&heap);
    if (more) {
        collections = heap.collections;
        texts = eval_texts(&depth, own_form("clara.compiler:evaluate"), WATCHED_NATIVE);
        lisp_heap_state(&heap);
        kprintf("lisp: a collection at the safe points of code for the processor, %u to a text: %u texts in %llu\n",
                WATCHED_NATIVE, texts, heap.collections - collections);
        /* Most of those were calls. A loop that calls nothing comes to its safe points by jumping
         * backwards, and each of the first fifty turns has to have had its collection. */
        collections = heap.collections;
        lisp_native_watched(50);
        evaluate_text("(funcall (compile nil '(lambda () (let ((n 0)) (dotimes (i 100) (setq n (+ n i))) n))))",
                      &printed, 0);
        lisp_native_watched(0);
        lisp_heap_state(&heap);
        if (!same(printed.chars, "4950") || heap.collections - collections < 50)
            panic("lisp self-test: a loop of code for the processor gave %s, and stopped for the collector %llu times "
                  "in its first fifty turns",
                  printed.chars, heap.collections - collections);
    }
    g_translating = 0;
    lisp_collect();
    lisp_code_state(&code);
    if (code.pieces != before.pieces)
        panic("lisp self-test: the texts are over, and %llu pieces of code for the processor are in use, where %llu "
              "were before them",
              code.pieces, before.pieces);
}

static void console_put(void *to, char c)
{
    (void)to;
    kputc(c);
}

/* (load "file"), for a file that the Lisp world cannot do without. */
static void load(const char *file)
{
    /* Made here and handed over at once: nothing holds it but this variable. */
    lisp form = lisp_cons(lisp_symbol_in(lisp_roots.common_lisp, "LOAD", 1),
                          lisp_cons(lisp_string_from_utf8(file, strlen(file)), LISP_NIL));

    if (!lisp_evaluate(form)) {
        kputs("lisp: ");
        lisp_princ(lisp_values.value[0], console_put, NULL);
        kputc('\n');
        panic("lisp: %s did not load, and without it there is no Lisp world to start", file);
    }
}

/* A world, made: the collector is tested in the empty heap; boot.lisp is
 * loaded, the part of the language that is written in Lisp, and the
 * evaluator tested with it; then the compiler, the first file of the
 * world, and tested with the same texts; and then the other files that
 * are the beginning of the world. */
/* What a file \clara\stress on the boot volume asks for (new_world). The file has two halves to ask
 * for, and its first words say which: "the evaluator" is the first half alone, "compiled code" is the
 * second half alone, and each other text is the two halves. The boot test asks for each half in a
 * boot of its own (the Makefile, tools/mkdisk.py --stress), because the two halves together are the
 * longest boot that there is where the machine is emulated. */
enum { MORE_EVALUATOR = 1, MORE_CODE = 2 };

static int more_asked(void)
{
    static const struct {
        const char *words;
        int         more;
    } halves[] = { { "the evaluator", MORE_EVALUATOR }, { "compiled code", MORE_CODE } };
    const struct boot_file *file = lisp_boot_file_named("stress");

    if (!file)
        return 0;
    for (size_t h = 0; h < sizeof halves / sizeof halves[0]; h++) {
        size_t length = strlen(halves[h].words);

        if (file->size >= length && !memcmp(file->data, halves[h].words, length))
            return halves[h].more;
    }
    return MORE_EVALUATOR | MORE_CODE;
}

static void new_world(void)
{
    static const char *const world[] = { "compiler.lisp", "native.lisp",   "clos.lisp",    "pprint.lisp",
                                         "format.lisp",   "loop.lisp",     "font.lisp",     "console.lisp",
                                         "draw.lisp",     "pci.lisp",      "virtio.lisp",  "uhci.lisp",     "ehci.lisp",
                                         "usb.lisp",      "input.lisp",
                                         "disk.lisp",     "fat.lisp",      "type.lisp",     "random.lisp",   "net.lisp",
                                         "hda.lisp",      "sound.lisp",    "syntax.lisp",   "repl.lisp",
                                         "windows.lisp",  "terminal.lisp", "system.lisp",   "tls.lisp",
                                         "parker.lisp" };
    uint64_t before[LISP_TYPES], after[LISP_TYPES], ticks, collections;
    char processor[16] = { 0 };
    struct lisp_functions functions;
    struct lisp_code_state code;
    struct lisp_heap heap;
    unsigned texts;
    int64_t depth;
    int more;

    collector_selftest();
    lisp_heap_census(before);
    load("boot.lisp");
    lisp_heap_census(after);
    kprintf("lisp: boot.lisp is loaded, with %llu functions and macros in Lisp\n",
            after[LISP_FUNCTION] - before[LISP_FUNCTION]);
    eval_selftest();
    /* A boot volume with a file \clara\stress asks for more: boot.lisp
     * loaded once again and the evaluator's texts evaluated once again,
     * with a collection at every safe point of the evaluator, so that
     * whatever the evaluator fails to hold on to is gone at its next call.
     * Here the heap has the language in it and nothing else yet, and such
     * a collection is as short as it will ever be: afterwards it goes
     * through the whole world every time. The boot test asks for this, on
     * one of its machines (tools/session.txt writes the file). That is the
     * first half of what the file can ask for (more_asked). The second
     * half is the same for compiled code and for code for the processor,
     * in the two self-tests below. */
    more = more_asked();
    if (more & MORE_EVALUATOR) {
        uint64_t between;

        lisp_heap_state(&heap);
        collections = heap.collections;
        lisp_collect_every(1);
        load("boot.lisp");
        lisp_heap_state(&heap);
        between = heap.collections;
        texts = lisp_eval_texts();
        lisp_collect_every(0);
        lisp_heap_state(&heap);
        kprintf("lisp: a collection at every safe point: boot.lisp once more in %llu, %u texts once more in %llu\n",
                between - collections, texts, heap.collections - between);
    }
    /* The compiler, and its self-test at once, while the heap is small: with more asked for, every
     * safe point of compiled code is a collection there. */
    load(world[0]);
    compiler_selftest(more & MORE_CODE);
    /* The compiler has said that it is there, so from here on LOAD compiles
     * every form that it reads, and EVAL the form that it is given
     * (lisp_eval_form, eval.c). The two files that the evaluator has walked
     * until now are loaded once more, the compiler first: the compiler that
     * the evaluator walks compiles itself, a definition at a time, and what
     * comes of that compiles boot.lisp. Both files bear being loaded twice:
     * a DEFVAR leaves what the first one made alone, and everything else
     * in them is said again to the same effect. Then the texts a third
     * time: what compiles them now is compiled code, and so are the
     * functions of boot.lisp that they call, and the answers are the same. */
    ticks = timer_ticks();
    load(world[0]);
    load("boot.lisp");
    ticks = timer_ticks() - ticks;
    texts = eval_texts(&depth, own_form("clara.compiler:evaluate"), 0);
    kprintf("lisp: the compiler compiled itself and boot.lisp in %llu ms, and then the %u texts as before\n",
            ticks * (1000 / TIMER_HZ), texts);
    /* A safe point of compiled code is a look at a word (safe_point, eval.h), and whoever has something
     * for the thread says so there. The allocator does when enough has been made: a loop of compiled
     * code that makes lists and calls nothing in Lisp has to stop and collect all the same. */
    stops_to_collect("compiled code");
    /* What makes code for the processor of what the compiler makes (lisp/native.lisp), and of the files
     * that say how a processor's instructions are written the one for this machine's, which has the name
     * that *FEATURES* has for the machine, in small letters. They are compiled like any file, and so
     * the machine runs them at first, as it runs everything that there is by now. Then all of that is
     * translated, the language, the compiler and the translator itself: from here on the processor
     * runs them, and whatever is compiled is translated before it is run. */
    ticks = timer_ticks();
    load(world[1]);
    for (size_t i = 0; arch_feature[i] && i + 6 < sizeof processor; i++)
        processor[i] = arch_feature[i] >= 'A' && arch_feature[i] <= 'Z' ? (char)(arch_feature[i] | 0x20) : arch_feature[i];
    memcpy(processor + strlen(processor), ".lisp", 6);
    load(processor);
    if (!lisp_evaluate(own_form("(progn (clara.native:start) (clara.native:translate-all))")))
        panic("lisp: the language and the compiler were not translated for the processor");
    ticks = timer_ticks() - ticks;
    lisp_code_state(&code);
    lisp_heap_functions(&functions);
    if (functions.native != functions.compiled)
        panic("lisp: what was there was to be translated, and the machine still runs %llu of its %llu functions",
              functions.compiled - functions.native, functions.compiled);
    kprintf("lisp: all of that is translated for the processor in %llu ms: %lld functions, %llu KiB of code\n",
            ticks * (1000 / TIMER_HZ), (long long)lisp_fixnum_value(lisp_values.value[0]),
            (code.size - code.free) >> 10);
    /* The texts a fourth time, which the processor now runs, and with more asked for a fifth, with a
     * collection at the safe points of its code: here, while the heap holds the language and the two
     * that make code, and a collection is as short as it will be for such code. */
    native_selftest(more & MORE_CODE);
    ticks = timer_ticks();
    for (unsigned i = 2; i < sizeof world / sizeof world[0]; i++)
        load(world[i]);
    ticks = timer_ticks() - ticks;
    /* What the self-tests made, and the forms of the functions that were compiled, nobody holds any
     * more. Whatever the evaluator would still have to walk after that was not compiled, and whatever
     * the machine would still have to run was not translated: a world that is saved is to be the
     * processor's through and through. */
    lisp_collect();
    lisp_heap_functions(&functions);
    if (functions.walked)
        panic("lisp: the world is loaded, and %llu of its functions and macros are still the evaluator's to walk",
              functions.walked);
    if (functions.native != functions.compiled)
        panic("lisp: the world is loaded, and %llu of its %llu compiled functions are still the machine's to run",
              functions.compiled - functions.native, functions.compiled);
    kprintf("lisp: the world is loaded in %llu ms, compiled and translated: %llu functions, %llu macros\n",
            ticks * (1000 / TIMER_HZ), functions.compiled, functions.macros);
}

/* What the first thread of the Lisp world does. The world is made, unless
 * it came whole, as an image. Then it is started, the same way in both
 * cases, because what is started is the machine's and no image holds it:
 * the console, which takes the serial port and the screen over from the
 * substrate; the drivers, which find the devices on the PCI bus, start a
 * thread for each keyboard and mouse, and open the disks; the file system,
 * which finds the volumes on them; what draws, which finds the screen; the
 * window manager, when the world was saved with it running; and the
 * REPL, which reads what is typed on the serial port, and on the
 * keyboard unless the window manager has that, evaluates it and prints
 * what it gives, until the input ends.
 * Should a condition come all the way out of the REPL, it is started
 * again and told so. */
static void lisp_main(void)
{
    lisp listen, condition = LISP_NIL;
    unsigned told = 0;

    if (g_resumed)
        heap_report();
    else
        new_world();
    /* What makes code for the processor asks the kernel where its words lie, at every start: a world
     * that an older kernel saved has no such thing. */
    if (!lisp_evaluate(own_form("(let ((native (find-package \"CLARA.NATIVE\")))"
                                "  (if native (funcall (intern \"START\" native))))")))
        panic("lisp: what makes code for the processor did not start");
    if (!lisp_evaluate(own_form("(clara.console:start)")))
        panic("lisp: the console did not start");
    /* A machine without a PCI bus, or without a keyboard or a disk on it,
     * is said and is no reason to stop: there is the serial port, and
     * there are the files that came with the kernel. */
    if (!lisp_evaluate(own_form("(progn (clara.pci:start) (clara.input:start) (clara.disk:start) (clara.fat:start))")))
        panic("lisp: the drivers did not start");
    /* The device that makes numbers which nobody can guess, and the network
     * card, when the machine has them: each is found and opened, and the
     * card asks nothing of the network until something wants it. */
    if (!lisp_evaluate(own_form("(let ((random (find-package \"CLARA.RANDOM\")))"
                                "  (if random (funcall (intern \"START\" random))))")))
        panic("lisp: what makes numbers that nobody can guess did not start");
    if (!lisp_evaluate(own_form("(let ((net (find-package \"CLARA.NET\")))"
                                "  (if net (funcall (intern \"START\" net))))")))
        panic("lisp: the network did not start");
    /* The sound card, when the machine has one: it is found, opened and told what it will be given
     * to play, and plays nothing until something asks it to. */
    if (!lisp_evaluate(own_form("(let ((sound (find-package \"CLARA.SOUND\")))"
                                "  (if sound (funcall (intern \"START\" sound))))")))
        panic("lisp: sound did not start");
    /* What draws finds the screen. A world that was saved before there was
     * anything to draw with has no such package, and starts without it. */
    if (!lisp_evaluate(own_form("(let ((draw (find-package \"CLARA.DRAW\")))"
                                "  (if draw (funcall (intern \"START\" draw))))")))
        panic("lisp: drawing did not start");
    /* The fonts of outlines forget where the files were that an earlier start read: the window
     * manager draws its letters in one, so this comes before it. */
    if (!lisp_evaluate(own_form("(let ((type (find-package \"CLARA.TYPE\")))"
                                "  (if type (funcall (intern \"START\" type))))")))
        panic("lisp: the fonts did not start");
    /* The window manager, in a world that was saved while it ran: it takes
     * the screen, the keyboard and the pointer again, and opens a REPL
     * in a window. That is the world's to say and not the substrate's, so
     * all that is here is the question. The REPL below goes on all the
     * same, with the serial port. */
    if (!lisp_evaluate(own_form("(let ((windows (find-package \"CLARA.WINDOWS\")))"
                                "  (if windows (funcall (intern \"RESUME\" windows))))")))
        panic("lisp: the window manager did not start");
    /* What shuts the machine down hears its power button from here on. A
     * world that an older kernel saved has no such thing, and is stopped
     * from outside as it always was. */
    if (!lisp_evaluate(own_form("(let ((system (find-package \"CLARA.SYSTEM\")))"
                                "  (if system (funcall (intern \"START\" system))))")))
        panic("lisp: what shuts the machine down did not start");
    /* What keeps a connection closed forgets whom an earlier start had read
     * that it trusts: that was read into memory which is this start's to
     * hand out again. */
    if (!lisp_evaluate(own_form("(let ((tls (find-package \"CLARA.TLS\")))"
                                "  (if tls (funcall (intern \"START\" tls))))")))
        panic("lisp: what keeps a connection closed did not start");
    /* What the start let go of is collected before the first form is read:
     * what it made and dropped, and in a world that was saved the glyphs
     * that came with it, which the fonts forgot above. Until a collection
     * that memory is in no list of free blocks, so what the first program
     * makes goes behind it, at the end of the heap, and what it keeps of
     * that holds the heap that long, as between two forms (issue #538,
     * lisp_collect_between). An application's file that was loaded first
     * in a world which had the pictures of the emoji in it kept the heap
     * 4 MiB longer, and the world was saved that long. */
    lisp_collect();
    listen = own_form("clara.repl:run");
    while (!lisp_call(listen, told, &condition)) {
        condition = lisp_values.value[0];
        told = 1;
    }
    if (!lisp_evaluate(own_form("(clara.console:stop)")))
        panic("lisp: the console did not stop");
}

void lisp_run(void)
{
    thread_join(lisp_first_thread(lisp_main));
}
