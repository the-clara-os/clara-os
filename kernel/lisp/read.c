/* The reader: text into objects, in the syntax of Common Lisp as far as
 * this Lisp has the objects for it.
 *
 *   lists, with a dot before the last item if it is to be the tail
 *   symbols: letters fold to upper case; \ and | | keep a character as it
 *     is; package:name, package::name, :keyword, #:in-no-package
 *   integers of any length, ratios of two of them, and floats of two
 *     kinds; #x #o #b for an integer or a ratio in another base
 *   "strings", #\a and #\Space characters, #(vectors), and #3(a) and
 *     #1A(a b) for two more of them
 *   #36rZZ: an integer or a ratio in the base that is named, from 2 to 36
 *   'form and #'form
 *   `form, and inside it ,form and ,@form: lists for the evaluator, which
 *     knows what a backquote stands for (eval.c); a vector is
 *     `,(apply #'vector `(...)) there (backquoted_vector)
 *   ; to the end of the line, and #| |# around anything, as comments
 *   #+feature form and #-feature form: the form is there or is not,
 *     by whether *FEATURES* has the feature
 *   #.form: the value of the form, which is evaluated as the text is
 *     read, unless *READ-EVAL* is NIL
 *   #S(name :slot value ...): the structure that the type's constructor
 *     makes of the slots, which is how the printer writes one
 *   #1=object and #1#: the object under a number, and the same object
 *     again where the number comes back; inside the object too, which
 *     is how a text says a list that leads back into itself
 *
 *   #C(real imaginary): the complex number of two real numbers, as
 *     COMPLEX makes it (Julio's issue #437)
 *
 * What the # syntax has besides is refused, each with the name of what is
 * not there yet, and not taken for something else: the same text must not
 * mean one thing here and another under SBCL. Those are pathnames (#P).
 * So are a structure and an array of several dimensions inside a
 * backquote.
 *
 * The text is all in memory, so the reader never waits. Where the text
 * ends in the middle of a form it says LISP_READ_SHORT, and whoever can
 * get more of the text comes back with all of it. Lists nest by recursion
 * in C, on a stack of fixed size, so they may nest LISP_DEPTH deep.
 *
 * A text that comes back longer is read from its beginning, and a form
 * after #. must still be evaluated once. There are two ways to that
 * here. Whoever reads what is being typed brings a cons along
 * (r->given): the reader evaluates a form where it comes to it, as a
 * reader of a stream does, keeps in the cons what it was given, and
 * takes it from there when the text is back (again, keep). Whoever
 * brings none has nothing evaluated until the text of the whole form is
 * there, which a reader that runs nothing finds out first (whole). Such
 * a reader is what CLARA:READ-AS-WRITTEN gives a program too (r->dry):
 * the text as objects, with the form of a #. where its value would be.
 *
 * A reader can be told to pass over all that it reads (r->passing), which
 * is what *READ-SUPPRESS* asks of READ-FROM-STRING: every form is read as
 * one that a #+ or a #- leaves out, so nothing in it has to make sense
 * and nothing of it is evaluated, and what is left of the read is where
 * the form ends. The feature of a #+ or a #- outside any form that is
 * left out is still read for what it says: the form ends where it would
 * have ended for a reader that made something of it.
 *
 * #. and #S have Lisp run in the middle of a read, and with it the
 * collector may come by. What the reader has in hand then is nobody's but
 * its own: the lists that it is in the middle of, and what #n= has named.
 * It keeps those where it can find them (held, labels) and puts them on
 * the value stack for the time (hold). And what Lisp does then may not
 * come back, an error or a THROW: the read has failed, and whoever asked
 * for it looks at lisp_unwinding before it says anything of its own. */
#include "lisp.h"

enum item { FORM, CLOSE, DOT, END }; /* what read_item came upon */

enum { LETTER = 1, SMALL = 2 }; /* what a character of a token was */

struct token {
    uint64_t length;   /* characters in r->token */
    uint64_t room;     /* and how many r->token and `how` have room for */
    int escaped;       /* a \ or a | was in it: it is a symbol, whatever it looks like */
    unsigned colons;   /* package markers: colons that were not escaped */
    uint64_t colon[2]; /* where the first two are */
    int named;         /* a | stands after the last of them: a name is there, even one of no characters, :|| */
    uint8_t *how;      /* for each character: LETTER for a letter that nothing escaped, and SMALL with it for one
                          that was written small, which is a capital in r->token. `few`, or bytes in the heap */
    uint8_t few[LISP_TOKEN_MAX];
};

const struct lisp_character_name lisp_character_names[] = {
    { ' ', "Space" },   { '\n', "Newline" }, { '\n', "Linefeed" }, { '\t', "Tab" },     { '\r', "Return" },
    { '\f', "Page" },   { '\b', "Backspace" }, { 0x7f, "Rubout" }, { 0x1b, "Escape" }, { 0, "Nul" },
    { 0, NULL },
};

/* The 94 standard characters that ink shows, ! to ~, by the names that Unicode gives them, with a low line for
 * each blank, as SBCL writes them. CHAR-NAME answers with one, and NAME-CHAR and #\ take one in either case. The
 * printer writes the character itself after #\ (print_character, print.c). */
const char *const lisp_graphic_names[LISP_GRAPHIC_NAMES] = {
    "EXCLAMATION_MARK", "QUOTATION_MARK", "NUMBER_SIGN", "DOLLAR_SIGN", "PERCENT_SIGN", "AMPERSAND", "APOSTROPHE",
    "LEFT_PARENTHESIS", "RIGHT_PARENTHESIS", "ASTERISK", "PLUS_SIGN", "COMMA", "HYPHEN-MINUS", "FULL_STOP",
    "SOLIDUS", "DIGIT_ZERO", "DIGIT_ONE", "DIGIT_TWO", "DIGIT_THREE", "DIGIT_FOUR", "DIGIT_FIVE", "DIGIT_SIX",
    "DIGIT_SEVEN", "DIGIT_EIGHT", "DIGIT_NINE", "COLON", "SEMICOLON", "LESS-THAN_SIGN", "EQUALS_SIGN",
    "GREATER-THAN_SIGN", "QUESTION_MARK", "COMMERCIAL_AT", "LATIN_CAPITAL_LETTER_A", "LATIN_CAPITAL_LETTER_B",
    "LATIN_CAPITAL_LETTER_C", "LATIN_CAPITAL_LETTER_D", "LATIN_CAPITAL_LETTER_E", "LATIN_CAPITAL_LETTER_F",
    "LATIN_CAPITAL_LETTER_G", "LATIN_CAPITAL_LETTER_H", "LATIN_CAPITAL_LETTER_I", "LATIN_CAPITAL_LETTER_J",
    "LATIN_CAPITAL_LETTER_K", "LATIN_CAPITAL_LETTER_L", "LATIN_CAPITAL_LETTER_M", "LATIN_CAPITAL_LETTER_N",
    "LATIN_CAPITAL_LETTER_O", "LATIN_CAPITAL_LETTER_P", "LATIN_CAPITAL_LETTER_Q", "LATIN_CAPITAL_LETTER_R",
    "LATIN_CAPITAL_LETTER_S", "LATIN_CAPITAL_LETTER_T", "LATIN_CAPITAL_LETTER_U", "LATIN_CAPITAL_LETTER_V",
    "LATIN_CAPITAL_LETTER_W", "LATIN_CAPITAL_LETTER_X", "LATIN_CAPITAL_LETTER_Y", "LATIN_CAPITAL_LETTER_Z",
    "LEFT_SQUARE_BRACKET", "REVERSE_SOLIDUS", "RIGHT_SQUARE_BRACKET", "CIRCUMFLEX_ACCENT", "LOW_LINE",
    "GRAVE_ACCENT", "LATIN_SMALL_LETTER_A", "LATIN_SMALL_LETTER_B", "LATIN_SMALL_LETTER_C", "LATIN_SMALL_LETTER_D",
    "LATIN_SMALL_LETTER_E", "LATIN_SMALL_LETTER_F", "LATIN_SMALL_LETTER_G", "LATIN_SMALL_LETTER_H",
    "LATIN_SMALL_LETTER_I", "LATIN_SMALL_LETTER_J", "LATIN_SMALL_LETTER_K", "LATIN_SMALL_LETTER_L",
    "LATIN_SMALL_LETTER_M", "LATIN_SMALL_LETTER_N", "LATIN_SMALL_LETTER_O", "LATIN_SMALL_LETTER_P",
    "LATIN_SMALL_LETTER_Q", "LATIN_SMALL_LETTER_R", "LATIN_SMALL_LETTER_S", "LATIN_SMALL_LETTER_T",
    "LATIN_SMALL_LETTER_U", "LATIN_SMALL_LETTER_V", "LATIN_SMALL_LETTER_W", "LATIN_SMALL_LETTER_X",
    "LATIN_SMALL_LETTER_Y", "LATIN_SMALL_LETTER_Z", "LEFT_CURLY_BRACKET", "VERTICAL_LINE", "RIGHT_CURLY_BRACKET",
    "TILDE",
};

/* The standard character that has this graphic name, in either case, or -1. */
int64_t lisp_graphic_named(const uint32_t *text, uint64_t length)
{
    for (uint32_t n = 0; n < LISP_GRAPHIC_NAMES; n++) {
        const char *name = lisp_graphic_names[n];
        uint64_t i = 0;

        while (i < length && name[i]) {
            uint32_t c = text[i];

            if (c >= 'a' && c <= 'z')
                c -= 'a' - 'A';
            if (c != (uint8_t)name[i])
                break;
            i++;
        }
        if (i == length && !name[i])
            return '!' + (int64_t)n;
    }
    return -1;
}

static enum item read_item(struct lisp_reader *r, lisp *form);

static int failed(const struct lisp_reader *r)
{
    return r->status != LISP_READ_OK;
}

/* The first thing to go wrong is the one that is reported. */
static lisp fail(struct lisp_reader *r, const uint8_t *where, const char *error)
{
    if (!failed(r)) {
        r->status = LISP_READ_ERROR;
        r->where = where;
        r->error = error;
    }
    return LISP_NIL;
}

/* The text has run out in the middle of something. */
static lisp short_of(struct lisp_reader *r, const char *error)
{
    if (!failed(r)) {
        r->status = LISP_READ_SHORT;
        r->where = r->end;
        r->error = error;
    }
    return LISP_NIL;
}

/* The next character, or -1 at the end of the text and after a failure.
 * The text is UTF-8, and what is not well-formed UTF-8 is refused: a byte
 * out of place, a longer form than the character needs, half of a
 * surrogate pair, anything past U+10FFFF. */
static int64_t next(struct lisp_reader *r)
{
    const uint8_t *p = r->at;
    uint32_t c, least;
    unsigned more;

    if (failed(r) || p == r->end)
        return -1;
    c = *p++;
    if (c < 0x80) {
        r->at = p;
        return c;
    }
    if (c >= 0xc2 && c < 0xe0)
        more = 1, c &= 0x1f, least = 0x80;
    else if (c >= 0xe0 && c < 0xf0)
        more = 2, c &= 0x0f, least = 0x800;
    else if (c >= 0xf0 && c < 0xf5)
        more = 3, c &= 0x07, least = 0x10000;
    else
        more = 0, least = LISP_CODE_LIMIT; /* not the first byte of anything */
    for (; more && p != r->end && (*p & 0xc0) == 0x80; more--)
        c = c << 6 | (*p++ & 0x3f);
    if (more || c < least || c >= LISP_CODE_LIMIT || (c >= 0xd800 && c < 0xe000)) {
        fail(r, r->at, "the text is not UTF-8 here");
        return -1;
    }
    r->at = p;
    return c;
}

static int is_blank(int64_t c)
{
    return c == ' ' || c == '\n' || c == '\t' || c == '\r' || c == '\f';
}

/* What a character is to the reader (CLHS 2.1.4): one of a name, a blank,
 * an escape for the next character or for everything up to the next of its
 * kind, or a macro character, which begins something of its own and may
 * end a name that stands before it. */
enum syntax { CONSTITUENT, BLANK, SINGLE_ESCAPE, MULTIPLE_ESCAPE, MACRO };

struct meaning {
    enum syntax syntax;
    int64_t as;      /* a macro character: the one of ( ) ' " ; ` , # whose work it does, or 0 when Lisp does it */
    int terminating; /* a macro character: it ends a name */
    lisp entry;      /* what the readtable says of the character: NIL when it says nothing */
};

/* What a character means in the standard readtable. */
static void standard_meaning(int64_t c, struct meaning *m)
{
    m->entry = LISP_NIL;
    m->as = 0;
    m->terminating = 0;
    if (is_blank(c))
        m->syntax = BLANK;
    else if (c == '\\')
        m->syntax = SINGLE_ESCAPE;
    else if (c == '|')
        m->syntax = MULTIPLE_ESCAPE;
    else if (c == '(' || c == ')' || c == '\'' || c == '"' || c == ';' || c == '`' || c == ',' || c == '#') {
        m->syntax = MACRO;
        m->as = c;
        m->terminating = c != '#'; /* a # stops nothing: it only means something at the start */
    } else
        m->syntax = CONSTITUENT;
}

/* What a readtable's table has for a character. The table is a vector of
 * 129: an entry for each character of ASCII, and a list of (character .
 * entry) for the others (lisp/boot.lisp, "Readtables"). */
static lisp entry_of(lisp table, int64_t c)
{
    struct lisp_array a;

    if (table == LISP_NIL || c < 0 || !lisp_array(table, &a) || a.rank != 1 || a.active < 129)
        return LISP_NIL;
    if (c < 128)
        return lisp_array_element(&a, (uint64_t)c);
    for (lisp l = lisp_array_element(&a, 128); lisp_is_cons(l); l = lisp_as_cons(l)->cdr) {
        lisp pair = lisp_as_cons(l)->car;

        if (lisp_is_cons(pair) && lisp_as_cons(pair)->car == lisp_character((uint32_t)c))
            return lisp_as_cons(pair)->cdr;
    }
    return LISP_NIL;
}

/* What a character means under a readtable's table. An entry is
 *
 *   NIL                    the character means what the standard says
 *   a character            it means what that character means in the standard
 *   (x . non-terminating)  a macro character: x is one of ( ) ' " ; ` , #, whose work the reader does itself,
 *                          or the function of Lisp's that does it
 *   a vector of four       a dispatching macro character: whether it is non-terminating, a list of
 *                          (sub-character . function), whether the other sub-characters mean what they
 *                          mean after a #, and a function that only Lisp looks at
 *
 * A character keeps what it is in a name whatever its entry says: a blank
 * that becomes a constituent is still no character of a name (CLHS
 * 2.1.4.2), which read_token sees to. */
static void meaning_under(lisp table, int64_t c, struct meaning *m)
{
    lisp entry = entry_of(table, c);
    struct lisp_array a;

    standard_meaning(c, m);
    if (entry == LISP_NIL)
        return;
    if (lisp_is_character(entry))
        standard_meaning(lisp_character_code(entry), m);
    else if (lisp_is_cons(entry)) {
        lisp what = lisp_as_cons(entry)->car;

        m->syntax = MACRO;
        m->as = lisp_is_character(what) ? lisp_character_code(what) : 0;
        m->terminating = lisp_as_cons(entry)->cdr == LISP_NIL;
    } else if (lisp_array(entry, &a) && a.rank == 1 && a.active >= 3) {
        m->syntax = MACRO;
        m->as = lisp_array_element(&a, 2) != LISP_NIL ? '#' : 0;
        m->terminating = lisp_array_element(&a, 0) == LISP_NIL;
    } else
        return;
    m->entry = entry;
}

static void meaning_of(const struct lisp_reader *r, int64_t c, struct meaning *m)
{
    if (r->table == LISP_NIL)
        standard_meaning(c, m);
    else
        meaning_under(r->table, c, m);
}

/* Whether a character is one of a name under a readtable's table, or
 * means what it always meant: the printer asks, since a name with a
 * character that the table has made something else needs bars. */
int lisp_constituent_under(lisp table, uint32_t c)
{
    struct meaning m;

    meaning_under(table, c, &m);
    return m.entry == LISP_NIL || m.syntax == CONSTITUENT;
}

/* The function that a dispatching macro character has for a sub-character
 * (SET-DISPATCH-MACRO-CHARACTER), or NIL. */
static lisp dispatch_function(lisp entry, int64_t sub)
{
    struct lisp_array a;

    if (entry == LISP_NIL || lisp_is_character(entry) || lisp_is_cons(entry) || sub < 0 || !lisp_array(entry, &a) ||
        a.rank != 1 || a.active < 3)
        return LISP_NIL;
    for (lisp l = lisp_array_element(&a, 1); lisp_is_cons(l); l = lisp_as_cons(l)->cdr) {
        lisp pair = lisp_as_cons(l)->car;

        if (lisp_is_cons(pair) && lisp_as_cons(pair)->car == lisp_character((uint32_t)sub))
            return lisp_as_cons(pair)->cdr;
    }
    return LISP_NIL;
}

static int blank(const struct lisp_reader *r, int64_t c)
{
    struct meaning m;

    if (r->table == LISP_NIL)
        return is_blank(c);
    meaning_under(r->table, c, &m);
    return m.syntax == BLANK;
}

static int escapes(const struct lisp_reader *r, int64_t c)
{
    struct meaning m;

    if (r->table == LISP_NIL)
        return c == '\\';
    meaning_under(r->table, c, &m);
    return m.syntax == SINGLE_ESCAPE;
}

/* The characters a token stops at, the end of the text among them: blanks
 * and the macro characters that end a name (CLHS 2.1.4). A # stops
 * nothing: it only means something at the start. */
static int ends_token(const struct lisp_reader *r, int64_t c)
{
    struct meaning m;

    if (r->table == LISP_NIL)
        return c < 0 || is_blank(c) || c == '(' || c == ')' || c == '\'' || c == '"' || c == ';' || c == '`' || c == ',';
    if (c < 0)
        return 1;
    meaning_under(r->table, c, &m);
    return m.syntax == BLANK || (m.syntax == MACRO && m.terminating);
}

/* Is the next byte this one? Only for ASCII, which is a byte in UTF-8. */
static int looking_at(const struct lisp_reader *r, char c)
{
    return r->at != r->end && *r->at == (uint8_t)c;
}

/* Past blanks and comments, to whatever comes next. */
static void skip(struct lisp_reader *r)
{
    for (;;) {
        const uint8_t *before = r->at;
        int64_t c = next(r);
        struct meaning m;

        meaning_of(r, c, &m);
        if (m.syntax == BLANK)
            continue;
        if (m.syntax == MACRO && m.as == ';') {
            do
                c = next(r);
            while (c >= 0 && c != '\n');
            continue;
        }
        if (m.syntax == MACRO && m.as == '#' && looking_at(r, '|') && dispatch_function(m.entry, '|') == LISP_NIL) {
            /* #| |# comments can hold one another. */
            unsigned open = 1;

            r->at++;
            while (open) {
                c = next(r);
                if (c < 0) {
                    short_of(r, "the text ends inside a #| |# comment");
                    return;
                }
                if (c == '|' && looking_at(r, '#'))
                    r->at++, open--;
                else if (c == '#' && looking_at(r, '|'))
                    r->at++, open++;
            }
            continue;
        }
        r->at = before;
        return;
    }
}

/* A token of more characters than the reader keeps in itself goes on in the heap (issue #520): a string for
 * the characters and one for what each was, each time twice as long. Nothing collects between here and the
 * symbol or the number that the token becomes, and the two strings are nobody's after that. Says 0 after
 * failing. */
static int longer(struct lisp_reader *r, struct token *t, const uint8_t *where)
{
    uint64_t room = 2 * t->room + 2;
    lisp chars, how;

    if (!lisp_heap_room(4 + room)) {
        fail(r, where, "a name or a number of more characters than there is room for");
        return 0;
    }
    chars = lisp_make_string(NULL, room);
    how = lisp_make_string(NULL, (room + 3) / 4);
    memcpy(lisp_as_string(chars)->chars, r->token, t->length * sizeof r->token[0]);
    memcpy(lisp_as_string(how)->chars, t->how, t->length);
    r->token = lisp_as_string(chars)->chars;
    t->how = (uint8_t *)lisp_as_string(how)->chars;
    t->room = room;
    return 1;
}

/* A token into r->token: the characters up to one that ends it (CLHS 2.2,
 * steps 8 and 9). Letters fold to upper case, ASCII ones only, and the
 * token notes which ones they were and how each was written, for a
 * readtable that wants them otherwise in a symbol's name
 * (letters_as_asked). After a \ the next character is taken as it is, and
 * so is everything between two bars. */
static void read_token(struct lisp_reader *r, struct token *t)
{
    int bars = 0;

    t->length = 0;
    t->room = LISP_TOKEN_MAX;
    t->how = t->few;
    r->token = r->few;
    t->escaped = 0;
    t->colons = 0;
    t->named = 0;
    for (;;) {
        const uint8_t *before = r->at;
        int64_t c = next(r);
        struct meaning m;
        uint8_t how = 0;

        if (bars && c < 0) {
            short_of(r, "the text ends between two bars");
            return;
        }
        if (!bars && ends_token(r, c)) {
            r->at = before;
            return;
        }
        meaning_of(r, c, &m);
        if (m.syntax == MULTIPLE_ESCAPE) {
            bars = !bars;
            t->escaped = 1;
            t->named = 1;
            continue;
        }
        if (m.syntax == SINGLE_ESCAPE) {
            t->escaped = 1;
            c = next(r);
            if (c < 0) {
                short_of(r, "the text ends after a backslash");
                return;
            }
        } else if (!bars) {
            if (is_blank(c)) { /* which a readtable made part of a name: it still is no character of one */
                fail(r, before, "a blank that the readtable has made a character of a name, which it cannot be");
                return;
            }
            if (c < ' ' || c == 0x7f) {
                fail(r, before, "a control character that is not a blank");
                return;
            }
            if (c == ':') {
                if (t->colons < 2)
                    t->colon[t->colons] = t->length;
                t->colons++;
                t->named = 0;
            } else if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')) {
                how = LETTER;
                if (c >= 'a') {
                    how |= SMALL;
                    c -= 'a' - 'A';
                }
            }
        }
        if (t->length == t->room && !longer(r, t, before))
            return;
        t->how[t->length] = how;
        r->token[t->length++] = (uint32_t)c;
    }
}

static int is_digit(uint32_t c)
{
    return c >= '0' && c <= '9';
}

/* What a token spells in base ten when none of its characters was escaped:
 *
 *   integer  [sign] digits [.]
 *   ratio    [sign] digits / digits
 *   float    [sign] [digits] . digits [exponent]
 *            [sign] digits [. [digits]] exponent
 *   exponent a letter out of E S F D L, [sign] digits
 *
 * and anything else is a symbol. The letters are in upper case by now. */
enum lisp_number lisp_number_syntax(const uint32_t *s, uint64_t length)
{
    uint64_t i = 0, whole = 0, fraction = 0, exponent = 0;

    if (i < length && (s[i] == '+' || s[i] == '-'))
        i++;
    for (; i < length && is_digit(s[i]); i++)
        whole++;
    if (i == length)
        return whole ? LISP_AN_INTEGER : LISP_NO_NUMBER;
    if (s[i] == '/') {
        for (i++; i < length && is_digit(s[i]); i++)
            fraction++;
        return whole && fraction && i == length ? LISP_A_RATIO : LISP_NO_NUMBER;
    }
    if (s[i] == '.') {
        for (i++; i < length && is_digit(s[i]); i++)
            fraction++;
        if (i == length)
            return fraction ? LISP_A_FLOAT : whole ? LISP_AN_INTEGER : LISP_NO_NUMBER;
    }
    if (!whole && !fraction)
        return LISP_NO_NUMBER;
    if (s[i] != 'E' && s[i] != 'S' && s[i] != 'F' && s[i] != 'D' && s[i] != 'L')
        return LISP_NO_NUMBER;
    i++;
    if (i < length && (s[i] == '+' || s[i] == '-'))
        i++;
    for (; i < length && is_digit(s[i]); i++)
        exponent++;
    return exponent && i == length ? LISP_A_FLOAT : LISP_NO_NUMBER;
}

static int is_letter(uint32_t c)
{
    return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z');
}

/* Whether a name could be a number to another Lisp, or to this one some
 * day: what Common Lisp calls a potential number (CLHS 2.3.1.1), where
 * integers are read in a base. It is made of digits, signs, points,
 * slashes, ^ and _, and of letters that stand alone, as the one before an
 * exponent does; it has a digit; it begins with a digit, a sign, a point,
 * ^ or _; and it does not end with a sign. Whatever lisp_number_syntax
 * calls a number is one of them. The letters are the ones that have two
 * cases here, which are those of ASCII (issue #205), and they are capitals
 * by now. In a base above ten the letters below the base are digits,
 * unless the name has a point in it: a number with a point is read in
 * base ten whatever the base. */
int lisp_potential_number(const uint32_t *s, uint64_t length, unsigned base)
{
    int digits = 0, point = 0;

    for (uint64_t i = 0; i < length; i++)
        point |= s[i] == '.';
    if (point || base < 10)
        base = 10;
#define DIGIT(c) (is_digit(c) || ((c) >= 'A' && (c) < 'A' + base - 10) || ((c) >= 'a' && (c) < 'a' + base - 10))
    if (!length || (is_letter(s[0]) && !DIGIT(s[0])) || s[0] == '/' || s[length - 1] == '+' || s[length - 1] == '-')
        return 0;
    for (uint64_t i = 0; i < length; i++) {
        if (DIGIT(s[i]))
            digits = 1;
        else if (is_letter(s[i]) ? i + 1 < length && is_letter(s[i + 1]) && !DIGIT(s[i + 1])
                                 : s[i] != '+' && s[i] != '-' && s[i] != '.' && s[i] != '/' && s[i] != '^' && s[i] != '_')
            return 0;
    }
#undef DIGIT
    return digits;
}

/* The base that an integer is read in: what *READ-BASE* says, from 2 to
 * 36, and ten before the variable has a value or with anything else in
 * it. The symbol is found once in a boot: it is one of COMMON-LISP, which
 * stays. */
static unsigned read_base(void)
{
    static lisp variable;
    lisp value;

    if (!variable)
        variable = lisp_symbol_in(lisp_roots.common_lisp, "*READ-BASE*", 1);
    value = lisp_as_symbol(variable)->value;
    return lisp_is_fixnum(value) && lisp_fixnum_value(value) >= 2 && lisp_fixnum_value(value) <= 36
               ? (unsigned)lisp_fixnum_value(value)
               : 10;
}

/* The kind of float that a number with an E or with no letter is, and
 * that the printer writes without a letter: what
 * *READ-DEFAULT-FLOAT-FORMAT* names (issue #408). True for a double float,
 * which DOUBLE-FLOAT and LONG-FLOAT name here. SINGLE-FLOAT and
 * SHORT-FLOAT name a single one, and so does anything else in the
 * variable, and the variable before it has a value: an error is told in
 * print, so the printer refuses nothing that a variable holds. The three
 * symbols are found once in a boot, as *READ-BASE* is. */
int lisp_float_usual(void)
{
    static lisp variable, wide, wider;
    lisp value;

    if (!variable) {
        wide = lisp_symbol_in(lisp_roots.common_lisp, "DOUBLE-FLOAT", 1);
        wider = lisp_symbol_in(lisp_roots.common_lisp, "LONG-FLOAT", 1);
        variable = lisp_symbol_in(lisp_roots.common_lisp, "*READ-DEFAULT-FLOAT-FORMAT*", 1);
    }
    value = lisp_as_symbol(variable)->value;
    return value == wide || value == wider;
}

/* Digits of a base and nothing else, with a sign before them or without:
 * an integer where integers are read in that base. */
static int digits_in(const uint32_t *s, uint64_t length, unsigned base)
{
    uint64_t i = length && (s[0] == '+' || s[0] == '-');

    if (i == length)
        return 0;
    for (; i < length; i++)
        if (!(is_digit(s[i]) ? s[i] - '0' < base : s[i] >= 'A' && s[i] <= 'Z' && s[i] - 'A' + 10 < base))
            return 0;
    return 1;
}

/* What a token spells where integers are read in a base (*READ-BASE*,
 * CLHS 2.3.1.1 and 2.3.2). Digits of the base are an integer in it, and
 * two rows of them with a slash between are a ratio: 1E2 is 482 in base
 * sixteen. A number with a point is in base ten in any base: 10. is ten,
 * and 1.5 is a float. Digits of base ten that are not all digits of the
 * base are no number, and so a name: 18 in base eight. */
static enum lisp_number number_syntax_in(const uint32_t *s, uint64_t length, unsigned base)
{
    enum lisp_number tens = lisp_number_syntax(s, length);
    uint64_t slash = 0;

    if (base == 10)
        return tens;
    if (digits_in(s, length, base)) /* before a float is looked for: the E of 1E2 is a digit in base sixteen */
        return LISP_AN_INTEGER;
    if (tens == LISP_A_FLOAT || (tens == LISP_AN_INTEGER && s[length - 1] == '.'))
        return tens;
    while (slash < length && s[slash] != '/')
        slash++;
    if (slash < length && digits_in(s, slash, base) && slash + 1 < length && s[slash + 1] != '+' &&
        s[slash + 1] != '-' && digits_in(s + slash + 1, length - slash - 1, base))
        return LISP_A_RATIO;
    return LISP_NO_NUMBER;
}

/* The integer that s spells in a base up to 36: digits, with a sign before
 * them or without. Says whether it is one. An integer that is too large
 * for a fixnum is a bignum, which integer.c makes of the digits. */
static int read_integer(struct lisp_reader *r, const uint8_t *where, const uint32_t *s, uint64_t length,
                        unsigned base, lisp *value)
{
    const uint64_t limit = (uint64_t)LISP_FIXNUM_MAX + 1; /* how far below zero fixnums reach */
    uint64_t magnitude = 0, i = length && (s[0] == '+' || s[0] == '-'), first = i;
    int negative = length && s[0] == '-', fits = 1;

    if (i == length)
        return 0;
    for (; i < length; i++) {
        unsigned digit = is_digit(s[i]) ? s[i] - '0' : s[i] >= 'A' && s[i] <= 'Z' ? s[i] - 'A' + 10 : base;

        if (digit >= base)
            return 0;
        if (magnitude > (limit - digit) / base)
            fits = 0;
        else
            magnitude = magnitude * base + digit;
    }
    if (!fits || (magnitude == limit && !negative)) {
        uint8_t few[LISP_TOKEN_MAX], *digits = few; /* as bytes, which is how integer.c takes them */

        if (length - first > sizeof few) { /* more of them than a token had before issue #520: they go to the heap */
            if (!lisp_heap_room(2 + length / 4)) {
                *value = LISP_NIL;
                fail(r, where, "an integer that the heap has no room for");
                return 1;
            }
            digits = (uint8_t *)lisp_as_string(lisp_make_string(NULL, (length + 3) / 4))->chars;
        }
        for (i = first; i < length; i++)
            digits[i - first] = (uint8_t)s[i];
        *value = lisp_integer_read(digits, length - first, base, negative);
        if (*value == LISP_NIL)
            fail(r, where, "an integer that the heap has no room for");
    } else
        *value = lisp_fixnum(negative ? -(int64_t)magnitude : (int64_t)magnitude);
    return 1;
}

/* The ratio that s spells in a base: two rows of digits with a slash
 * between, and a sign before the first or none. Says whether it is one.
 * Its two integers are read as any other, and what they share is taken
 * out (rational.c): 2/4 is 1/2, and 4/2 is the integer 2. Nothing can
 * stand over zero. */
static int read_ratio(struct lisp_reader *r, const uint8_t *where, const uint32_t *s, uint64_t length, unsigned base,
                      lisp *value)
{
    uint64_t slash = 0;
    lisp top, bottom;

    while (slash < length && s[slash] != '/')
        slash++;
    if (slash + 1 >= length || s[slash + 1] == '+' || s[slash + 1] == '-' || !read_integer(r, where, s, slash, base, &top) ||
        !read_integer(r, where, s + slash + 1, length - slash - 1, base, &bottom))
        return 0;
    *value = LISP_NIL;
    if (failed(r))
        return 1;
    if (bottom == lisp_fixnum(0))
        fail(r, where, "a ratio whose denominator is zero");
    else if ((*value = lisp_rational(top, bottom)) == LISP_NIL)
        fail(r, where, "a ratio that the heap has no room for");
    return 1;
}

/* An integer or a ratio of more characters than a token holds
 * (LISP_TOKEN_MAX). The printer writes one, (fact 1000) has 2,568 digits,
 * and what the printer writes of a number has to read back. Digits are
 * ASCII, a byte each, and all of the text is in memory: such a number is
 * read straight from the text, with no token in between. It is a sign or
 * none and digits of the base; then nothing else, or a slash and more
 * digits of the base, or where `point` says so a point behind digits of
 * base ten; up to where a token ends. Says whether that is what stands at
 * r->at, and has passed it then: in a form that is left out or passed over
 * that is all, and nothing is made of the digits. A float and a name of
 * that many characters are tokens, which go on in the heap (read_token). */
static int read_long_number(struct lisp_reader *r, unsigned base, int point, lisp *value)
{
    const uint8_t *start = r->at, *s = start, *digits, *lower = NULL;
    int negative, tens = 1, based = 1, dot;

    if (failed(r) || (uint64_t)(r->end - s) <= LISP_TOKEN_MAX)
        return 0;
    negative = *s == '-';
    if (*s == '+' || *s == '-')
        s++;
    for (digits = s; s != r->end; s++) {
        unsigned c = *s, digit = c >= '0' && c <= '9' ? c - '0' : (c | 0x20) >= 'a' && (c | 0x20) <= 'z' ? (c | 0x20) - 'a' + 10 : 36;

        if (digit == 36) {
            if (c != '/' || lower || s == digits)
                break;
            lower = s + 1; /* one slash behind a digit: the digits under the line begin here */
            continue;
        }
        if (digit >= 10)
            tens = 0;
        if (digit >= base)
            based = 0;
    }
    dot = point && !lower && s != r->end && *s == '.';
    if ((uint64_t)(s - start) + (unsigned)dot <= LISP_TOKEN_MAX || !(dot ? tens : based) || lower == s ||
        (s + dot != r->end && !ends_token(r, s[dot])))
        return 0; /* a token like any other */
    r->at = s + dot;
    if (r->suppress)
        *value = LISP_NIL;
    else if (!lower) {
        *value = lisp_integer_read(digits, (uint64_t)(s - digits), dot ? 10 : base, negative);
        if (*value == LISP_NIL)
            fail(r, start, "an integer that the heap has no room for");
    } else {
        lisp top = lisp_integer_read(digits, (uint64_t)(lower - 1 - digits), base, negative);
        lisp bottom = top == LISP_NIL ? LISP_NIL : lisp_integer_read(lower, (uint64_t)(s - lower), base, 0);

        *value = LISP_NIL;
        if (bottom == lisp_fixnum(0))
            fail(r, start, "a ratio whose denominator is zero");
        else if ((*value = lisp_rational(top, bottom)) == LISP_NIL)
            fail(r, start, "a ratio that the heap has no room for");
    }
    return 1;
}

/* The readtable in *READTABLE*, a structure of two slots (lisp/boot.lisp,
 * "Readtables"): what it does with the letters of a name, and its table
 * of what single characters mean. NULL before the variable has a value,
 * and with anything else in it. A world that an older kernel saved has
 * readtables of one slot, the first. */
static const struct lisp_structure *readtable(void)
{
    lisp table = lisp_as_symbol(lisp_symbol_in(lisp_roots.common_lisp, "*READTABLE*", 1))->value;
    const struct lisp_structure *s;

    if (!lisp_is(table, LISP_STRUCTURE))
        return NULL;
    s = lisp_as_structure(table);
    if (!lisp_is_cons(s->type) || lisp_length(s->header) < 1 ||
        lisp_as_cons(s->type)->car != lisp_symbol_in(lisp_roots.common_lisp, "READTABLE", 1))
        return NULL;
    return s;
}

/* What the readtable says of single characters: its table (entry_of), or
 * NIL when every character means what the standard says. */
lisp lisp_reader_table(void)
{
    const struct lisp_structure *s = readtable();

    return s && lisp_length(s->header) > 1 ? s->slots[1] : LISP_NIL;
}

/* What the readtable in *READTABLE* does with the letters of a name: its
 * first slot holds :UPCASE, :DOWNCASE, :PRESERVE or :INVERT, and
 * READTABLE-CASE lets nothing else in. Without a readtable there, and
 * with anything else in the slot, letters are capitals, as the standard
 * readtable has them. */
enum lisp_letters lisp_letters(void)
{
    const struct lisp_structure *s = readtable();
    const struct lisp_string *name;
    lisp how;

    if (!s)
        return LISP_UPCASE;
    how = s->slots[0];
    if (!lisp_is_symbol(how) || how == LISP_NIL || lisp_as_symbol(how)->package != lisp_roots.keyword)
        return LISP_UPCASE;
    name = lisp_as_string(lisp_as_symbol(how)->name);
    switch (lisp_length(name->header) ? name->chars[0] : 0) {
    case 'D':
        return LISP_DOWNCASE;
    case 'P':
        return LISP_PRESERVE;
    case 'I':
        return LISP_INVERT;
    default:
        return LISP_UPCASE;
    }
}

/* The letters of a token as the readtable wants them in a symbol's name
 * (READTABLE-CASE, CLHS 23.1.2). read_token made capitals of the letters
 * that nothing escaped: that is what :UPCASE asks for, and what a number
 * is read by under any readtable. :DOWNCASE makes them small, :PRESERVE
 * leaves each as it was written, and :INVERT turns each around when all
 * of them were written in one case, and leaves them when they were not.
 * An escaped letter stays as it is. */
static void letters_as_asked(struct lisp_reader *r, const struct token *t)
{
    int capitals = 0, smalls = 0;

    if (r->letters == LISP_UPCASE)
        return;
    for (uint64_t i = 0; i < t->length; i++)
        if (t->how[i] & LETTER) {
            if (t->how[i] & SMALL)
                smalls = 1;
            else
                capitals = 1;
        }
    for (uint64_t i = 0; i < t->length; i++)
        if (t->how[i] & LETTER) {
            int small = (t->how[i] & SMALL) != 0;

            if (r->letters == LISP_DOWNCASE || (r->letters == LISP_PRESERVE && small) ||
                (r->letters == LISP_INVERT && (capitals && smalls ? small : !small)))
                r->token[i] += 'a' - 'A';
        }
}

/* The symbol that a token names: in the package where names are read, or
 * in the one named before the colon. Two bars with nothing between them
 * are a name of no characters, so :|| is the keyword that the printer
 * writes that way, and a colon with nothing at all after it is refused. */
static lisp read_symbol(struct lisp_reader *r, const struct token *t, const uint8_t *where)
{
    const uint32_t *s = r->token;
    uint64_t name = t->colons ? t->colon[t->colons > 1] + 1 : 0; /* where the symbol's own name begins */
    lisp package, symbol;

    if (!t->colons) {
        /* A name is not read into a package that was deleted (issue #622). The variable has the package
         * of the user's from then on, so that the next form can be read. */
        if (lisp_as_package(lisp_current_package())->name == LISP_NIL) {
            lisp_as_symbol(lisp_roots.package)->value = lisp_roots.user;
            return fail(r, where, "*PACKAGE* was a package that was deleted, and no name is read into it: it is"
                                  " COMMON-LISP-USER from now on");
        }
        return lisp_intern(lisp_current_package(), s, t->length);
    }
    if (t->colons > 2 || (t->colons == 2 && t->colon[1] != t->colon[0] + 1))
        return fail(r, where, "colons in the wrong places: it is package:name, package::name or :name");
    if (name == t->length && !t->named)
        return fail(r, where, "a colon with no name after it");
    if (t->colon[0] == 0) {
        if (t->colons == 2)
            return fail(r, where, "two colons with no package before them");
        return lisp_intern(lisp_roots.keyword, s + name, t->length - name);
    }
    package = lisp_find_package(s, t->colon[0]);
    if (!package)
        return fail(r, where, "no package has the name before the colon");
    if (t->colons == 2 || package == lisp_roots.keyword)
        return lisp_intern(package, s + name, t->length - name);
    if (lisp_find_symbol(package, s + name, t->length - name, &symbol) != LISP_EXTERNAL)
        return fail(r, where, "the package has no external symbol of that name: package::name reaches the others");
    return symbol;
}

/* The float that a token spells (float.c): a single one when the letter
 * before its exponent is an S or an F, a double one when it is a D or an
 * L, and the kind that *READ-DEFAULT-FLOAT-FORMAT* names when it is an E
 * or when there is no letter. One that is further from zero than its kind
 * goes fails the read. */
static lisp read_float(struct lisp_reader *r, const uint8_t *where, const uint32_t *s, uint64_t length)
{
    uint64_t bits;
    int wide;

    if (lisp_float_read(s, length, lisp_float_usual(), &wide, &bits) != LISP_FLOAT_FINE)
        return fail(r, where, "a floating-point number too large for a float of its kind");
    return wide ? lisp_double(bits) : lisp_single((uint32_t)bits);
}

/* A token is a number if it spells one and a symbol if it does not. A dot
 * all by itself is neither: it belongs to the list around it. In a form
 * that is left out or passed over a token need not make sense, and a dot
 * is a token like any other there: the standard asks for that
 * (*READ-SUPPRESS*, "invalid uses of the dot character are suppressed"). */
static enum item read_atom(struct lisp_reader *r, lisp *form)
{
    const uint8_t *start = r->at;
    struct token t;
    uint64_t dots = 0;
    enum lisp_number spells;

    if (read_long_number(r, r->base, 1, form))
        return FORM;
    read_token(r, &t);
    if (failed(r))
        return FORM;
    while (dots < t.length && r->token[dots] == '.')
        dots++;
    spells = t.escaped || t.colons ? LISP_NO_NUMBER : number_syntax_in(r->token, t.length, r->base);
    if (r->suppress)
        *form = LISP_NIL;
    else if (!t.escaped && dots == t.length) {
        if (dots == 1)
            return DOT;
        fail(r, start, "a name of nothing but dots");
    } else if (spells == LISP_A_FLOAT)
        *form = read_float(r, start, r->token, t.length);
    else if (spells == LISP_A_RATIO)
        read_ratio(r, start, r->token, t.length, r->base, form);
    else if (spells == LISP_AN_INTEGER) {
        int point = r->token[t.length - 1] == '.'; /* an integer with a point behind it is one in base ten */

        read_integer(r, start, r->token, t.length - point, point ? 10 : r->base, form);
    } else {
        letters_as_asked(r, &t);
        *form = read_symbol(r, &t, start);
    }
    return FORM;
}

/* The items up to the closing parenthesis, as a list. open is where the
 * list began, to say so when it turns out to be nested too deep. */
static lisp read_list(struct lisp_reader *r, const uint8_t *open)
{
    lisp head = LISP_NIL, tail = LISP_NIL, item = LISP_NIL, *held;

    if (++r->depth > LISP_DEPTH)
        return fail(r, open, "lists nested too deep for the reader");
    held = &r->held[r->lists++]; /* no more of them than the depth allows */
    *held = LISP_NIL;
    for (;;) {
        const uint8_t *before;
        enum item what;

        skip(r);
        before = r->at;
        what = read_item(r, &item);
        if (failed(r))
            return LISP_NIL;
        if (what == END)
            return short_of(r, "the text ends inside a list");
        if (what == CLOSE)
            break;
        if (what == DOT) {
            /* One form after the dot, the tail, and then the list must close. */
            if (head == LISP_NIL)
                return fail(r, before, "a dot with nothing before it in the list");
            skip(r);
            before = r->at;
            what = read_item(r, &item);
            if (failed(r))
                return LISP_NIL;
            if (what == END)
                return short_of(r, "the text ends after the dot in a list");
            if (what != FORM)
                return fail(r, before, "no form between the dot and what follows it");
            lisp_as_cons(tail)->cdr = item;
            skip(r);
            before = r->at;
            what = read_item(r, &item);
            if (failed(r))
                return LISP_NIL;
            if (what == END)
                return short_of(r, "the text ends inside a list");
            if (what != CLOSE)
                return fail(r, before, "more than one form after the dot");
            break;
        }
        item = lisp_cons(item, LISP_NIL);
        if (head == LISP_NIL)
            *held = head = item;
        else
            lisp_as_cons(tail)->cdr = item;
        tail = item;
    }
    r->depth--;
    r->lists--;
    return head;
}

/* 'form is (QUOTE form), and #'form is (FUNCTION form). */
static lisp read_quoted(struct lisp_reader *r, lisp symbol, const uint8_t *quote)
{
    const uint8_t *before;
    enum item what;
    lisp form = LISP_NIL;

    if (++r->depth > LISP_DEPTH)
        return fail(r, quote, "quotes nested too deep for the reader");
    skip(r);
    before = r->at;
    what = read_item(r, &form);
    if (failed(r))
        return LISP_NIL;
    if (what == END)
        return short_of(r, "the text ends after a quote");
    if (what != FORM)
        return fail(r, before, "no form after the quote");
    r->depth--;
    return lisp_cons(symbol, lisp_cons(form, LISP_NIL));
}

/* Between double quotes. A backslash takes the next character as it is,
 * which is how a string holds a double quote or a backslash. The text is
 * gone through twice: to count the characters, and to copy them. `quote`
 * is the character that began the string, which ends it too: a double
 * quote, or a character that a readtable gave its work. */
static lisp read_string(struct lisp_reader *r, int64_t quote)
{
    const uint8_t *start = r->at;
    uint64_t length = 0;
    int64_t c;
    lisp string;

    while ((c = next(r)) != quote) {
        if (escapes(r, c))
            c = next(r);
        if (c < 0)
            return short_of(r, "the text ends inside a string");
        length++;
    }
    string = lisp_make_string(NULL, length);
    r->at = start;
    for (uint64_t i = 0; i < length; i++) {
        c = next(r);
        if (escapes(r, c))
            c = next(r);
        lisp_as_string(string)->chars[i] = (uint32_t)c;
    }
    next(r);
    return string;
}

/* #\ and one character, or the name of one: Space, Newline and the others
 * of lisp_character_names in either case, the graphic name of a standard
 * character (lisp_graphic_names), or U+ and its code point in
 * hexadecimal. */
static lisp read_character(struct lisp_reader *r, const uint8_t *start)
{
    int64_t first = next(r);
    struct token t;

    if (first < 0)
        return short_of(r, "the text ends after #\\");
    read_token(r, &t);
    if (failed(r))
        return LISP_NIL;
    if (!t.length)
        return lisp_character((uint32_t)first);
    if (first >= 'a' && first <= 'z')
        first -= 'a' - 'A';
    if (first == 'U' && r->token[0] == '+') {
        lisp code;

        if (read_integer(r, start, r->token + 1, t.length - 1, 16, &code) && !failed(r) && lisp_is_fixnum(code) &&
            lisp_fixnum_value(code) >= 0 && lisp_fixnum_value(code) < LISP_CODE_LIMIT &&
            (lisp_fixnum_value(code) & ~0x7ffLL) != 0xd800)
            return lisp_character((uint32_t)lisp_fixnum_value(code));
        return fail(r, start, "no character has that code point");
    }
    for (const struct lisp_character_name *n = lisp_character_names; n->name; n++) {
        uint64_t i = 0;

        if (strlen(n->name) != t.length + 1 || n->name[0] != first)
            continue;
        while (i < t.length && (uint32_t)(n->name[1 + i] & ~0x20) == r->token[i])
            i++;
        if (i == t.length)
            return lisp_character(n->code);
    }
    if (t.length + 1 < LISP_TOKEN_MAX) {
        /* the graphic name of a standard character, as in #\LATIN_SMALL_LETTER_A: the first character and the token */
        uint32_t whole[LISP_TOKEN_MAX];
        int64_t code;

        whole[0] = (uint32_t)first;
        for (uint64_t i = 0; i < t.length; i++)
            whole[1 + i] = r->token[i];
        code = lisp_graphic_named(whole, t.length + 1);
        if (code >= 0)
            return lisp_character((uint32_t)code);
    }
    if (r->suppress)
        return lisp_character(' ');
    return fail(r, start, "no character has that name");
}

/* The one form that has to follow what a # began: after #., #S, #1A and
 * #1=. Says 0 after failing. */
static int read_after(struct lisp_reader *r, const uint8_t *sharp, lisp *form)
{
    const uint8_t *before;
    enum item what;

    if (++r->depth > LISP_DEPTH) {
        fail(r, sharp, "what a # begins nested too deep for the reader");
        return 0;
    }
    skip(r);
    before = r->at;
    what = read_item(r, form);
    if (failed(r))
        return 0;
    if (what == END) {
        short_of(r, "the text ends in the middle of what a # began");
        return 0;
    }
    if (what != FORM) {
        fail(r, before, "no form after a # that wants one");
        return 0;
    }
    r->depth--;
    return 1;
}

/* Lisp is about to run for the reader, and the collector may come by
 * meanwhile: what the reader has in hand goes on the value stack for the
 * time. Says 0 when that is full, and then an exit is under way. */
static int hold(struct lisp_reader *r)
{
    if (!lisp_push(r->labels) || !lisp_push(r->aside) || !lisp_push(r->string) || !lisp_push(r->table))
        return 0;
    for (unsigned i = 0; i < r->lists; i++)
        if (!lisp_push(r->held[i]))
            return 0;
    return 1;
}

/* Lisp ran for the reader, down to `base` of the value stack. Either it
 * did not come back, and the read has failed with it: an error, which is
 * on its way to whoever handles it, or an exit for somewhere else. Or it
 * made something. A list or a vector that it made is nothing that a label
 * is looked for in afterwards (resolve): nobody knows what is in it, or
 * whether it ever ends. */
static lisp made(struct lisp_reader *r, const uint8_t *sharp, lisp *base, lisp value)
{
    lisp_stack_drop(base);
    if (lisp_unwinding())
        return fail(r, sharp, "what Lisp was to make for a #. or a #S did not come back");
    if (r->open && (lisp_is_cons(value) || lisp_is(value, LISP_VECTOR)))
        r->labels = lisp_cons(lisp_cons(LISP_NIL, lisp_cons(value, LISP_NIL)), r->labels);
    return value;
}

/* Whoever reads what is being typed, a line at a time, comes back with
 * the text from its beginning when a line was not the end of a form
 * (lisp/repl.lisp). What Lisp ran for in the first read is not to run
 * again in the second: a stream would have given the reader each character
 * once. So such a reader brings a cons (r->given), and in its car the read
 * keeps, in their order, what came of more than the text: what a form
 * after #. gave, what a #S made, and T or NIL for a #+ or a #- whose form
 * was there or was not. The read that comes next goes the same way
 * through the same text, takes each of them from there (r->again) and has
 * Lisp run only from where the first one had to stop. The cons is on the
 * value stack of whoever brought it, and so the collector finds what
 * hangs on it.
 *
 * again: what the read before this one had here, when it came this far. */
static int again(struct lisp_reader *r, lisp *what)
{
    if (!lisp_is_cons(r->again))
        return 0;
    *what = lisp_as_cons(r->again)->car;
    r->again = lisp_as_cons(r->again)->cdr;
    return 1;
}

/* And what this read has here, for the next one. */
static void keep(struct lisp_reader *r, lisp what)
{
    lisp *end;

    if (!lisp_is_cons(r->given))
        return;
    what = lisp_cons(what, LISP_NIL);
    for (end = &lisp_as_cons(r->given)->car; lisp_is_cons(*end); end = &lisp_as_cons(*end)->cdr)
        ;
    *end = what;
}

/* A reader without such a cons evaluates a form after #. once the text of
 * the form around it is all there, and not before: somebody may come back
 * with the text all the same, and the form would be evaluated at every
 * line. So before the first one of a form is evaluated the text is read
 * once to see that it does not stop short, by a reader that has Lisp run
 * for nothing (dry). Says 0 when it does stop short, which the read then
 * has done as well.
 *
 * That reader cannot go everywhere this one will. Once it has passed a
 * form that Lisp is to run for, it no longer knows what a #+ or a #-
 * comes to: the form may be the feature, or may have changed *FEATURES*.
 * So it does not know whether the form after one is left out and the
 * read goes on for the next. It takes that form to be there, the
 * shortest way through the text (read_conditional): a text that can be
 * read is never taken to stop short. One that stops short on the way
 * that this reader goes then has had its forms evaluated, and they are
 * evaluated again when the text comes back, which is what the cons is
 * there to prevent.
 *
 * The other reader that has Lisp run for nothing (LISP_DRY_WRITTEN) gives
 * the forms of a text as they are written. A feature is to it what it is
 * to this one, but for a feature that has such a form in it: nobody
 * knows what that comes to, and the form after it is there. */
static int whole(struct lisp_reader *r)
{
    struct lisp_reader dry;
    lisp form;

    if (r->dry || r->whole || r->given != LISP_NIL)
        return 1;
    dry = *r;
    dry.at = r->from;
    dry.dry = LISP_DRY_WHOLE;
    dry.depth = dry.backquotes = dry.suppress = dry.lists = dry.open = dry.handing = dry.passed = 0;
    dry.labels = LISP_NIL;
    read_item(&dry, &form);
    if (dry.status == LISP_READ_SHORT) {
        r->status = dry.status;
        r->where = dry.where;
        r->error = dry.error;
        return 0;
    }
    return r->whole = 1;
}

/* Labels. r->labels is what #n= has named in the form that is being read,
 * the newest first, each (n object . state). While the object is read, it
 * is a cons that stands in for it, which is what #n# gives until then,
 * and the state is T, or 0 once a #n# has given it out. When the object
 * is there it takes the place of its stand-in wherever that got to
 * (resolve), and the state is NIL, or a number that resolve leaves. What
 * Lisp made has an entry too, with NIL for a number (made). */
static struct lisp_cons *label(const struct lisp_reader *r, uint64_t number)
{
    for (lisp l = r->labels; lisp_is_cons(l); l = lisp_as_cons(l)->cdr)
        if (lisp_as_cons(lisp_as_cons(l)->car)->car == lisp_fixnum((int64_t)number))
            return lisp_as_cons(lisp_as_cons(lisp_as_cons(l)->car)->cdr);
    return NULL;
}

/* May a list or a vector be gone into, for the label whose entry is
 * `mine`? Not one that Lisp made. Not one that has had a label since
 * before this one began: the stand-in cannot be in it. One that got its
 * label since is gone into where it stands, which is where it is come to
 * first, and not again where a #n# has put it: that is what keeps a list
 * that leads back into itself from being gone round for ever. */
static int entered(struct lisp_reader *r, lisp x, lisp mine)
{
    lisp walk = lisp_fixnum(lisp_fixnum_value(lisp_as_cons(mine)->car) + 1);
    int older = 0;

    for (lisp l = r->labels; lisp_is_cons(l); l = lisp_as_cons(l)->cdr) {
        struct lisp_cons *entry = lisp_as_cons(lisp_as_cons(l)->car), *named = lisp_as_cons(entry->cdr);

        if (lisp_as_cons(l)->car == mine)
            older = 1;
        else if (named->car == x) {
            if (older || entry->car == LISP_NIL || named->cdr == walk)
                return 0;
            named->cdr = walk;
            return 1;
        }
    }
    return 1;
}

/* One place in what is gone through: the stand-in goes, and the object is
 * there instead. Returns what is to be gone into next, a list or a vector
 * that was there, or NIL. */
static lisp inside(struct lisp_reader *r, lisp *place, lisp from, lisp to, lisp mine)
{
    lisp x = *place;

    if (x == from) {
        *place = to;
        return LISP_NIL;
    }
    return (lisp_is_cons(x) || lisp_is(x, LISP_VECTOR)) && entered(r, x, mine) ? x : LISP_NIL;
}

/* An object that was read under a label, and that a #n# inside it has
 * named before it was there: wherever its stand-in is, in the lists and
 * the vectors that the reader made of that text, the object goes. Along a
 * list it does not call itself, and it goes no deeper than the reader
 * did. */
static void resolve(struct lisp_reader *r, lisp x, lisp from, lisp to, lisp mine, unsigned depth)
{
    lisp into;

    if (depth > 2 * LISP_DEPTH)
        return;
    while (lisp_is_cons(x)) {
        if ((into = inside(r, &lisp_as_cons(x)->car, from, to, mine)) != LISP_NIL)
            resolve(r, into, from, to, mine, depth + 1);
        x = inside(r, &lisp_as_cons(x)->cdr, from, to, mine);
    }
    if (lisp_is(x, LISP_VECTOR))
        for (uint64_t i = 0; i < lisp_length(lisp_as_vector(x)->header); i++)
            if ((into = inside(r, &lisp_as_vector(x)->items[i], from, to, mine)) != LISP_NIL)
                resolve(r, into, from, to, mine, depth + 1);
}

/* #n=object: the object, which #n# stands for from here on to the end of
 * the form that is being read. */
static lisp read_labelled(struct lisp_reader *r, const uint8_t *start, uint64_t number)
{
    lisp entry, stand_in, form = LISP_NIL;
    struct lisp_cons *named;

    if (r->suppress)
        return read_after(r, start, &form), LISP_NIL;
    if (label(r, number))
        return fail(r, start, "a #n= with a number that another one has in the same form");
    stand_in = lisp_cons(LISP_NIL, LISP_NIL);
    entry = lisp_cons(lisp_fixnum((int64_t)number), lisp_cons(stand_in, lisp_roots.t));
    r->labels = lisp_cons(entry, r->labels);
    r->open++;
    if (!read_after(r, start, &form))
        return LISP_NIL;
    r->open--;
    if (form == stand_in)
        return fail(r, start, "#n=#n#, an object that is nothing but itself");
    named = lisp_as_cons(lisp_as_cons(entry)->cdr);
    named->car = form;
    if (named->cdr != lisp_roots.t) {
        named->cdr = LISP_NIL;
        resolve(r, form, stand_in, form, entry, 0);
    }
    named->cdr = LISP_NIL;
    return form;
}

/* What a name has on its property list under an indicator of COMMON-LISP's, or NIL. */
static lisp property(lisp name, const char *indicator)
{
    lisp symbol = lisp_symbol_in(lisp_roots.common_lisp, indicator, 0);

    for (lisp l = lisp_as_symbol(name)->plist; lisp_is_cons(l) && lisp_is_cons(lisp_as_cons(l)->cdr);
         l = lisp_as_cons(lisp_as_cons(l)->cdr)->cdr)
        if (lisp_as_cons(l)->car == symbol)
            return lisp_as_cons(lisp_as_cons(l)->cdr)->car;
    return LISP_NIL;
}

/* Whether what was read inside a backquote has a comma in it, at any
 * depth: a (UNQUOTE x) or a (UNQUOTE-SPLICING x), or the UNQUOTE that
 * (a . ,b) is read with. */
static int holds_comma(lisp form)
{
    for (; lisp_is_cons(form); form = lisp_as_cons(form)->cdr) {
        lisp item = lisp_as_cons(form)->car;

        if (item == lisp_roots.unquote || item == lisp_roots.splice || holds_comma(item))
            return 1;
    }
    return 0;
}

/* A #S with a comma in it inside a backquote: (UNQUOTE (%STRUCTURE-FROM-PLIST
 * (QUOTE name) (QUASIQUOTE (:slot value ...)))). The backquote fills the
 * plist in when the form runs, %STRUCTURE-FROM-PLIST calls the constructor
 * (builtin.c), and the printers write the form back as the #S it was read
 * from (print.c, lisp/pprint.lisp). The slot names are made into keywords
 * here, as read_structure does for a #S with no comma; the values are the
 * forms as they were read, a comma among them or not (issue #615). */
static lisp backquoted_structure(struct lisp_reader *r, const uint8_t *start, lisp form)
{
    lisp *base = lisp_stack(), cl = lisp_roots.common_lisp, name = lisp_as_cons(form)->car, pairs;
    lisp plist = LISP_NIL, inside, call;

    for (pairs = lisp_as_cons(form)->cdr; lisp_is_cons(pairs) && lisp_is_cons(lisp_as_cons(pairs)->cdr);
         pairs = lisp_as_cons(lisp_as_cons(pairs)->cdr)->cdr) {
        lisp slot = lisp_as_cons(pairs)->car, named = lisp_is_symbol(slot) ? lisp_as_symbol(slot)->name : slot;
        uint32_t one = lisp_is_character(slot) ? lisp_character_code(slot) : 0;

        if (!lisp_is(named, LISP_STRING) && !lisp_is_character(slot)) {
            lisp_stack_drop(base);
            return fail(r, start, "a slot in a #S that is named by neither a symbol nor a string nor a character");
        }
        slot = lisp_is_character(slot)
                   ? lisp_intern(lisp_roots.keyword, &one, 1)
                   : lisp_intern(lisp_roots.keyword, lisp_as_string(named)->chars, lisp_length(lisp_as_string(named)->header));
        if (!lisp_push(slot) || !lisp_push(lisp_as_cons(lisp_as_cons(pairs)->cdr)->car)) {
            lisp_stack_drop(base);
            return fail(r, start, "a structure of more slots than there is room for");
        }
    }
    if (pairs != LISP_NIL) {
        lisp_stack_drop(base);
        return fail(r, start, "a slot in a #S without a value after it");
    }
    if (!lisp_heap_room((uint64_t)(lisp_stack() - base) + 16)) {
        lisp_stack_drop(base);
        return fail(r, start, "a structure of more slots than there is room for");
    }
    for (lisp *at = lisp_stack(); at > base;) /* the pushed :slot value ... into a plist, in order */
        plist = lisp_cons(*--at, plist);
    lisp_stack_drop(base);
    inside = lisp_cons(lisp_roots.quasiquote, lisp_cons(plist, LISP_NIL));
    call = lisp_cons(lisp_symbol_in(cl, "%STRUCTURE-FROM-PLIST", 0),
                     lisp_cons(lisp_cons(lisp_roots.quote, lisp_cons(name, LISP_NIL)), lisp_cons(inside, LISP_NIL)));
    return lisp_cons(lisp_roots.unquote, lisp_cons(call, LISP_NIL));
}

/* #S(name slot value ...): what the constructor of the structure makes of
 * the values, the one that takes each slot by a keyword, which DEFSTRUCT
 * leaves under %CONSTRUCTOR on the name (lisp/boot.lisp). A slot is named
 * by a symbol of any package, by a string, or by a character, which
 * stands for the string of that one character. */
static lisp read_structure(struct lisp_reader *r, const uint8_t *start)
{
    lisp *base = lisp_stack(), form = LISP_NIL, constructor = LISP_NIL;
    unsigned argc = 0;

    r->handing++;
    if (!read_after(r, start, &form))
        return LISP_NIL;
    r->handing--;
    if (r->suppress || r->passing)
        return LISP_NIL;
    if (r->dry)
        return r->passed++, form; /* as it is written: no constructor is called */
    if (lisp_is_cons(form) && lisp_is_symbol(lisp_as_cons(form)->car))
        constructor = property(lisp_as_cons(form)->car, "%CONSTRUCTOR");
    if (!lisp_is_symbol(constructor) || constructor == LISP_NIL || lisp_as_symbol(constructor)->function == LISP_UNBOUND)
        return fail(r, start, "#S without the name of a structure that has a constructor which takes its slots by keywords");
    if (r->backquotes && holds_comma(form)) /* a comma inside: a form that makes the structure when the backquote runs */
        return backquoted_structure(r, start, form);
    if (!whole(r))
        return LISP_NIL;
    if (again(r, &form))
        return made(r, start, base, form); /* the one that the read before this one made */
    if (!hold(r))
        return made(r, start, base, LISP_NIL);
    for (form = lisp_as_cons(form)->cdr; lisp_is_cons(form) && lisp_is_cons(lisp_as_cons(form)->cdr);
         form = lisp_as_cons(lisp_as_cons(form)->cdr)->cdr, argc += 2) {
        lisp slot = lisp_as_cons(form)->car, name = lisp_is_symbol(slot) ? lisp_as_symbol(slot)->name : slot;
        uint32_t one = lisp_is_character(slot) ? lisp_character_code(slot) : 0;

        if (!lisp_is(name, LISP_STRING) && !lisp_is_character(slot)) {
            lisp_stack_drop(base);
            return fail(r, start, "a slot in a #S that is named by neither a symbol nor a string nor a character");
        }
        slot = lisp_is_character(slot)
                   ? lisp_intern(lisp_roots.keyword, &one, 1)
                   : lisp_intern(lisp_roots.keyword, lisp_as_string(name)->chars, lisp_length(lisp_as_string(name)->header));
        if (!lisp_push(slot) || !lisp_push(lisp_as_cons(lisp_as_cons(form)->cdr)->car))
            return made(r, start, base, LISP_NIL);
    }
    if (form != LISP_NIL) {
        lisp_stack_drop(base);
        return fail(r, start, "a slot in a #S without a value after it");
    }
    form = made(r, start, base, lisp_apply(constructor, argc, lisp_stack() - argc));
    if (!failed(r))
        keep(r, form);
    return form;
}

/* A vector of what a list, a vector or a string holds, for #( and #1A.
 * With a length it is that long, and the last item is there as often as
 * it takes to fill it. The vector after #1A can be of any kind, a bit
 * vector or one with a fill pointer for two: its items are those up to
 * the fill pointer, as they are for every function of sequences. */
static lisp read_vector(struct lisp_reader *r, const uint8_t *start, lisp from, int sized, uint64_t size)
{
    struct lisp_array a;
    int array = !lisp_is_cons(from) && from != LISP_NIL && lisp_array(from, &a) && a.rank == 1;
    uint64_t length = array ? a.active : 0;
    lisp vector, item = LISP_NIL;

    if (!array) {
        for (item = from; lisp_is_cons(item); item = lisp_as_cons(item)->cdr)
            length++;
        if (item != LISP_NIL)
            return fail(r, start, lisp_is_cons(from) ? "a dot in a vector" : "#1A without a list, a vector or a string after it");
    }
    if (!sized)
        size = length;
    if (length > size)
        return fail(r, start, "more items in a vector than the number after the # says it has");
    if (size && !length)
        return fail(r, start, "a vector that is to have items, and nothing to fill it with");
    if (!lisp_heap_room(1 + size))
        return fail(r, start, "a vector of more items than there is room for");
    vector = lisp_make_vector(size);
    for (uint64_t i = 0; i < size; i++) {
        if (i < length) {
            item = array ? lisp_array_element(&a, i) : lisp_as_cons(from)->car;
            if (!array)
                from = lisp_as_cons(from)->cdr;
        }
        lisp_as_vector(vector)->items[i] = item;
    }
    return vector;
}

/* How many items a list or a vector of any kind has, for the dimension of an array that is read; 0 for
 * anything else, and for a list that ends in something. */
static int items_of(lisp x, uint64_t *count)
{
    struct lisp_array a;

    *count = 0;
    if (lisp_array(x, &a)) {
        *count = a.active;
        return a.rank == 1;
    }
    for (; lisp_is_cons(x); x = lisp_as_cons(x)->cdr)
        ++*count;
    return x == LISP_NIL;
}

/* The first of them, when there is one. */
static lisp first_item(lisp x)
{
    struct lisp_array a;

    return lisp_is_cons(x) ? lisp_as_cons(x)->car : lisp_array(x, &a) && a.active ? lisp_array_element(&a, 0) : LISP_NIL;
}

/* The items of X put into ITEMS from *AT on, for the dimensions from the one numbered K: 0 when X, or something
 * inside it, has not as many items as its dimension says. */
static int fill_array(lisp x, const uint64_t *dimensions, unsigned rank, unsigned k, lisp *items, uint64_t *at)
{
    uint64_t count;

    if (k == rank) {
        items[(*at)++] = x;
        return 1;
    }
    if (!items_of(x, &count) || count != dimensions[k])
        return 0;
    if (lisp_is_cons(x) || x == LISP_NIL) {
        for (; lisp_is_cons(x); x = lisp_as_cons(x)->cdr)
            if (!fill_array(lisp_as_cons(x)->car, dimensions, rank, k + 1, items, at))
                return 0;
    } else {
        struct lisp_array a;

        lisp_array(x, &a);
        for (uint64_t i = 0; i < count; i++)
            if (!fill_array(lisp_array_element(&a, i), dimensions, rank, k + 1, items, at))
                return 0;
    }
    return 1;
}

/* #nA and what follows: an array of n dimensions, whose elements are the items of a sequence, of sequences
 * inside it for a second dimension, and so on. The first item at every level says how long its dimension is,
 * and every other one has to be as long. #0A takes the object itself for the array's one element. */
static lisp read_array(struct lisp_reader *r, const uint8_t *start, lisp from, uint64_t rank)
{
    enum { RANKS = 8 };
    uint64_t dimensions[RANKS], total = 1, at = 0;
    lisp storage, list = LISP_NIL, level = from;

    if (rank >= RANKS)
        return fail(r, start, "#nA with more dimensions than an array can have, which is 7");
    for (unsigned k = 0; k < rank; k++) {
        if (!items_of(level, &dimensions[k]))
            return fail(r, start, "#nA without a list or a vector for each of its dimensions");
        if (dimensions[k] >> 32)
            return fail(r, start, "an array of more items than there is room for");
        total *= dimensions[k];
        if (total >> 32)
            return fail(r, start, "an array of more items than there is room for");
        if (!dimensions[k]) { /* nothing to look into: the dimensions after this one are 0 as well */
            for (k++; k < rank; k++)
                dimensions[k] = 0;
            break;
        }
        level = first_item(level);
    }
    if (!lisp_heap_room(1 + total + 3 * rank + 10))
        return fail(r, start, "an array of more items than there is room for");
    storage = lisp_make_vector(total);
    if (total && !fill_array(from, dimensions, (unsigned)rank, 0, lisp_as_vector(storage)->items, &at))
        return fail(r, start, "#nA with a row that is not as long as the first row of its dimension");
    for (unsigned k = (unsigned)rank; k--;)
        list = lisp_cons(lisp_fixnum((int64_t)dimensions[k]), list);
    return lisp_make_array(storage, list, LISP_ARRAY_T);
}

/* An array of several dimensions with a comma in it inside a backquote:
 * (UNQUOTE (MAKE-ARRAY (QUOTE (d ...)) :INITIAL-CONTENTS (QUASIQUOTE from))).
 * The backquote fills the contents in when the form runs, MAKE-ARRAY builds
 * the array, and the printers write the form back as the #nA it was read
 * from (print.c, lisp/pprint.lisp). The dimensions come from the shape of
 * the contents as they were read, the way read_array measures them; a
 * splice that changes a row's length makes MAKE-ARRAY refuse the contents at
 * run time (issue #615). */
static lisp backquoted_array(struct lisp_reader *r, const uint8_t *start, lisp from, uint64_t rank)
{
    enum { RANKS = 8 };
    uint64_t dimensions[RANKS];
    lisp cl = lisp_roots.common_lisp, level = from, dims = LISP_NIL, contents, call;

    if (rank >= RANKS)
        return fail(r, start, "#nA with more dimensions than an array can have, which is 7");
    for (unsigned k = 0; k < rank; k++) {
        if (!items_of(level, &dimensions[k]))
            return fail(r, start, "#nA without a list or a vector for each of its dimensions");
        if (dimensions[k] >> 32)
            return fail(r, start, "an array of more items than there is room for");
        if (!dimensions[k]) { /* nothing to look into: the dimensions after this one are 0 as well */
            for (k++; k < rank; k++)
                dimensions[k] = 0;
            break;
        }
        level = first_item(level);
    }
    if (!lisp_heap_room(rank + 16))
        return fail(r, start, "an array of more items than there is room for");
    for (unsigned k = (unsigned)rank; k--;)
        dims = lisp_cons(lisp_fixnum((int64_t)dimensions[k]), dims);
    contents = lisp_cons(lisp_roots.quasiquote, lisp_cons(from, LISP_NIL));
    call = lisp_cons(lisp_symbol_in(cl, "MAKE-ARRAY", 1),
                     lisp_cons(lisp_cons(lisp_roots.quote, lisp_cons(dims, LISP_NIL)),
                               lisp_cons(lisp_symbol_in(lisp_roots.keyword, "INITIAL-CONTENTS", 1),
                                         lisp_cons(contents, LISP_NIL))));
    return lisp_cons(lisp_roots.unquote, lisp_cons(call, LISP_NIL));
}

/* #* and its bits, the zeroes and ones of a token: a vector of bits. With a number between the two it is that
 * long, and the last bit is there as often as it takes to fill it. */
static lisp read_bits(struct lisp_reader *r, const uint8_t *start, const struct token *t, int sized, uint64_t size)
{
    lisp storage;

    if (t->escaped || t->colons)
        return fail(r, start, "#* with something other than zeroes and ones after it");
    for (uint64_t i = 0; i < t->length; i++)
        if (r->token[i] != '0' && r->token[i] != '1')
            return fail(r, start, "#* with something other than zeroes and ones after it");
    if (!sized)
        size = t->length;
    if (t->length > size)
        return fail(r, start, "more bits after a #* than the number before the * says it has");
    if (size && !t->length)
        return fail(r, start, "a vector of bits that is to have bits, and nothing to fill it with");
    if (!lisp_heap_room(1 + size + 16))
        return fail(r, start, "a vector of more bits than there is room for");
    storage = lisp_make_vector(size);
    for (uint64_t i = 0; i < size; i++)
        lisp_as_vector(storage)->items[i] = lisp_fixnum(r->token[i < t->length ? i : t->length - 1] == '1');
    return lisp_make_array(storage, lisp_cons(lisp_fixnum((int64_t)size), LISP_NIL), LISP_ARRAY_BIT);
}

/* A vector inside a backquote. `#(a ,b) means `,(apply #'vector `(a ,b)),
 * in the standard's own words (CLHS 2.4.6): the list is the backquote's
 * to fill in, and the vector is made of it when the form is evaluated, a
 * new one each time, with a comma in it or without, as a list inside a
 * backquote is. So the evaluator and the compiler need to know nothing
 * of it, and the printers write the form back as a vector
 * (kernel/lisp/print.c, lisp/pprint.lisp). With a number between the #
 * and the list it is `,(%vector-of-length 3 `(a ,b)) (lisp/boot.lisp). */
static lisp backquoted_vector(lisp list, int sized, uint64_t size)
{
    lisp cl = lisp_roots.common_lisp;
    lisp filled = lisp_cons(lisp_roots.quasiquote, lisp_cons(list, LISP_NIL));
    lisp call;

    if (sized)
        call = lisp_cons(lisp_symbol_in(cl, "%VECTOR-OF-LENGTH", 0),
                         lisp_cons(lisp_fixnum((int64_t)size), lisp_cons(filled, LISP_NIL)));
    else
        call = lisp_cons(lisp_symbol_in(cl, "APPLY", 1),
                         lisp_cons(lisp_cons(lisp_roots.function, lisp_cons(lisp_symbol_in(cl, "VECTOR", 1), LISP_NIL)),
                                   lisp_cons(filled, LISP_NIL)));
    return lisp_cons(lisp_roots.unquote, lisp_cons(call, LISP_NIL));
}

/* What follows a #, after the number that some of it has in between:
 * #3(a), #16rFF, #1A(a), #1= and #1#. */
static lisp read_sharp(struct lisp_reader *r, const uint8_t *start)
{
    int64_t c = next(r);
    uint64_t number = 0;
    int numbered = 0;
    struct token t;
    lisp form = LISP_NIL, *base;

    /* The digits of what is left out or passed over are passed over, however many: nothing asks what they say.
     * The number of a label, #n= and #n#, is only a name, and it can be any that is a fixnum. Each other number
     * says how many or which, and one of 2^32 or more is larger than anything it could mean. */
    for (; c >= '0' && c <= '9'; c = next(r), numbered = 1) {
        if (!r->suppress && number > ((uint64_t)LISP_FIXNUM_MAX - (uint64_t)(c - '0')) / 10)
            return fail(r, start, "a number after a # that is larger than anything it could mean");
        if (!r->suppress)
            number = number * 10 + (uint64_t)(c - '0');
    }
    if (number >> 32 && c != '=' && c != '#')
        return fail(r, start, "a number after a # that is larger than anything it could mean");
    if (c >= 'a' && c <= 'z')
        c -= 'a' - 'A';
    if (c < 0)
        return short_of(r, "the text ends after a #");
    /* What is left out or passed over is held to none of this: not to whether a number stands there, not to
     * what the number is, and further down not to what the items of a vector or the name of a symbol are. */
    if (!r->suppress &&
        (numbered ? c != '(' && c != 'R' && c != 'A' && c != '=' && c != '#' && c != '*' : c == 'R' || c == '=' || c == '#'))
        return fail(r, start, numbered ? "a number after a # where what follows takes none"
                                       : "#R, #= or ## without the number that belongs between the two");
    switch (c) {
    case '\'':
        return read_quoted(r, lisp_roots.function, start);
    case '\\':
        return read_character(r, start);
    case '(':
        /* A vector is read as a list and copied. */
        form = read_list(r, start);
        if (failed(r) || r->suppress)
            return LISP_NIL;
        if (r->backquotes)
            return backquoted_vector(form, numbered, number);
        return read_vector(r, start, form, numbered, number);
    case ':':
        read_token(r, &t);
        if (failed(r) || r->suppress)
            return LISP_NIL;
        if (t.colons)
            return fail(r, start, "a colon in the name of a symbol that is in no package");
        letters_as_asked(r, &t);
        return lisp_make_symbol(r->token, t.length);
    case 'X': case 'O': case 'B': case 'R':
        if (c != 'R')
            number = c == 'X' ? 16 : c == 'O' ? 8 : 2;
        /* Where it is left out or passed over, the number before an R was not read: digits of any base will do. */
        if ((r->suppress || (number >= 2 && number <= 36)) && read_long_number(r, r->suppress ? 36 : (unsigned)number, 0, &form))
            return form;
        read_token(r, &t);
        if (failed(r) || r->suppress)
            return LISP_NIL;
        if (number < 2 || number > 36)
            return fail(r, start, "#R with a base that is not from 2 to 36");
        if (t.escaped || (!read_integer(r, start, r->token, t.length, (unsigned)number, &form) &&
                          !read_ratio(r, start, r->token, t.length, (unsigned)number, &form)))
            return fail(r, start, "not an integer or a ratio in the base that the # asks for");
        return form;
    case '.':
        base = lisp_stack();
        r->handing++;
        if (!read_after(r, start, &form))
            return LISP_NIL;
        r->handing--;
        if (r->suppress || r->passing) /* and not in the feature of a #+ either, for a reader that passes over its forms */
            return LISP_NIL;
        if (r->dry)
            return r->passed++, form; /* as it is written: nothing is evaluated */
        if (lisp_as_symbol(lisp_symbol_in(lisp_roots.common_lisp, "*READ-EVAL*", 1))->value == LISP_NIL)
            return fail(r, start, "a form after #., which is not evaluated while *READ-EVAL* is NIL");
        if (!whole(r))
            return LISP_NIL;
        if (again(r, &form))
            return made(r, start, base, form); /* what it gave the read before this one */
        form = made(r, start, base, hold(r) ? lisp_eval_form(form) : LISP_NIL);
        if (!failed(r))
            keep(r, form);
        return form;
    case 'S':
        return read_structure(r, start);
    case 'A':
        if (!read_after(r, start, &form) || r->suppress)
            return LISP_NIL;
        if (!numbered)
            return fail(r, start, "#A without the number of its dimensions between the two");
        if (r->backquotes && number == 1 && (lisp_is_cons(form) || form == LISP_NIL))
            return backquoted_vector(form, 0, 0);
        if (r->backquotes && holds_comma(form)) /* a comma inside: a form that makes the array when the backquote runs */
            return backquoted_array(r, start, form, number);
        return number == 1 ? read_vector(r, start, form, 0, 0) : read_array(r, start, form, number);
    case '=':
        return read_labelled(r, start, number);
    case '#': {
        struct lisp_cons *named = r->suppress ? NULL : label(r, number);

        if (r->suppress)
            return LISP_NIL;
        if (!named)
            return fail(r, start, "a #n# without a #n= before it for the same number");
        if (named->cdr == lisp_roots.t || named->cdr == lisp_fixnum(0)) {
            if (r->handing) /* its stand-in is nothing that Lisp is to see */
                return fail(r, start, "a #n# in a #. or a #S for an object that is not all read yet");
            named->cdr = lisp_fixnum(0);
        }
        return named->car;
    }
    case '*':
        read_token(r, &t);
        if (failed(r) || r->suppress)
            return LISP_NIL;
        return read_bits(r, start, &t, numbered, number);
    case 'P': { /* a string: the pathname that PATHNAME makes of it (lisp/boot.lisp) */
        lisp pathname = lisp_symbol_in(lisp_roots.common_lisp, "PATHNAME", 1);

        base = lisp_stack();
        if (!read_after(r, start, &form) || r->suppress || r->passing)
            return LISP_NIL;
        if (r->dry)
            return form; /* as it is written: PATHNAME is not called */
        if (!lisp_is(form, LISP_STRING))
            return fail(r, start, "#P wants a string after it, the name of a file");
        if (lisp_as_symbol(pathname)->function == LISP_UNBOUND)
            return fail(r, start, "#P begins a pathname, and PATHNAME is not defined yet");
        if (!hold(r) || !lisp_push(form))
            return made(r, start, base, LISP_NIL);
        return made(r, start, base, lisp_apply(pathname, 1, lisp_stack() - 1));
    }
    case 'C': { /* a list of two real numbers: the complex number that COMPLEX makes of them */
        lisp rest;

        if (!read_after(r, start, &form) || r->suppress)
            return LISP_NIL;
        rest = lisp_is_cons(form) ? lisp_as_cons(form)->cdr : LISP_NIL;
        if (!lisp_is_cons(rest) || lisp_as_cons(rest)->cdr != LISP_NIL || !lisp_is_real(lisp_as_cons(form)->car) ||
            !lisp_is_real(lisp_as_cons(rest)->car))
            return fail(r, start, "#C wants a list of two real numbers after it");
        form = lisp_complex(lisp_as_cons(form)->car, lisp_as_cons(rest)->car);
        if (form == LISP_NIL)
            return fail(r, start, "a part of a complex number that is too large for a float of the other part's kind");
        return form;
    }
    case '<':
        return fail(r, start, "#< begins the print of an object that cannot be read back");
    }
    return fail(r, start, "a # followed by something the reader does not know yet");
}

/* Does *FEATURES* have what a feature expression asks for? The expression
 * was read in KEYWORD: a feature, or (:AND ...), (:OR ...), (:NOT x). */
static int featured(lisp expression, unsigned depth)
{
    lisp key = lisp_roots.keyword, operator, rest;

    if (!lisp_is_cons(expression)) {
        for (lisp f = lisp_as_symbol(lisp_roots.features)->value; lisp_is_cons(f); f = lisp_as_cons(f)->cdr)
            if (lisp_as_cons(f)->car == expression)
                return 1;
        return 0;
    }
    operator = lisp_as_cons(expression)->car;
    rest = lisp_as_cons(expression)->cdr;
    if (depth == LISP_DEPTH)
        return 0;
    if (operator == lisp_symbol_in(key, "NOT", 1))
        return lisp_is_cons(rest) && !featured(lisp_as_cons(rest)->car, depth + 1);
    if (operator == lisp_symbol_in(key, "OR", 1)) {
        for (; lisp_is_cons(rest); rest = lisp_as_cons(rest)->cdr)
            if (featured(lisp_as_cons(rest)->car, depth + 1))
                return 1;
        return 0;
    }
    for (; lisp_is_cons(rest); rest = lisp_as_cons(rest)->cdr) /* :AND, and anything else is taken for it */
        if (!featured(lisp_as_cons(rest)->car, depth + 1))
            return 0;
    return 1;
}

static enum item read_item(struct lisp_reader *r, lisp *form);

/* #+feature form and #-feature form, from the sign on. The feature is
 * read in KEYWORD. When the form is to be left out it is read all the
 * same, to get past it, but without asking its symbols and numbers to
 * make sense: it may be written for another Lisp. What this gives is the
 * form, or else whatever comes after it. */
static enum item read_conditional(struct lisp_reader *r, const uint8_t *start, lisp *form)
{
    struct lisp_symbol *package = lisp_as_symbol(lisp_roots.package);
    lisp reading_in = package->value, aside = r->aside, feature = LISP_NIL, left_out = LISP_NIL, before;
    unsigned passed = r->dry == LISP_DRY_WRITTEN ? r->passed : 0, passing = r->suppress ? r->passing : 0;
    int wanted = *r->at++ == '+', kept = 0;
    enum item what;

    if (++r->depth > LISP_DEPTH) {
        fail(r, start, "#+ and #- nested too deep for the reader");
        return FORM;
    }
    /* The feature may have a form after #. in it, which could do away with the package that the text is
     * read in: the reader has the package meanwhile, for the collector (hold). */
    if (aside == LISP_NIL)
        r->aside = reading_in;
    package->value = lisp_roots.keyword;
    r->suppress -= passing; /* a reader that passes over its forms still wants to know which of them are there */
    what = read_item(r, &feature);
    r->suppress += passing;
    package->value = reading_in;
    r->aside = aside;
    if (!failed(r) && what == FORM) {
        /* A reader that has Lisp run for nothing does not always know what the feature comes to, and then
         * takes the form to be there: after any form that Lisp would have run for when it sees whether a
         * text is whole, and after one in the feature when it gives the forms of a text (whole). One that
         * is back with a text does what it did here the last time (again). */
        if (r->dry && r->passed != passed)
            kept = 1;
        else if (again(r, &before))
            kept = before != LISP_NIL;
        else
            keep(r, (kept = featured(feature, 0) == wanted) ? lisp_roots.t : LISP_NIL);
        r->suppress += !kept;
        what = read_item(r, kept ? form : &left_out);
        r->suppress -= !kept;
    }
    r->depth--;
    if (failed(r))
        return FORM;
    if (what == END) {
        short_of(r, "the text ends after a #+ or a #-");
        return FORM;
    }
    if (what != FORM) {
        fail(r, start, "a #+ or a #- without a feature and a form after it");
        return FORM;
    }
    return kept ? FORM : read_item(r, form);
}

/* How many characters the text has from one place to another, and the
 * place that many characters on. */
static uint64_t characters(const uint8_t *from, const uint8_t *to)
{
    uint64_t count = 0;

    for (; from < to; from++)
        count += (*from & 0xc0) != 0x80;
    return count;
}

static const uint8_t *forward(const uint8_t *at, const uint8_t *end, uint64_t count)
{
    for (; count && at < end; count--)
        for (at++; at < end && (*at & 0xc0) == 0x80; at++)
            ;
    return at;
}

/* The sub-character that follows a dispatching macro character, past the
 * digits between the two, as a capital: -1 where the text ends first, and
 * for a character that is not ASCII. Nothing is read. */
static int64_t sub_character(const struct lisp_reader *r)
{
    const uint8_t *p = r->at;

    while (p != r->end && *p >= '0' && *p <= '9')
        p++;
    if (p == r->end || *p >= 0x80)
        return -1;
    return *p >= 'a' && *p <= 'z' ? *p - ('a' - 'A') : *p;
}

/* A macro character whose work Lisp does (SET-MACRO-CHARACTER,
 * SET-DISPATCH-MACRO-CHARACTER). Its function wants a stream to read on
 * from, and the reader has a text. %READER-MACRO (lisp/boot.lisp) makes a
 * stream of the text as a string, which stands behind the character, calls
 * the function, and says how far the stream was read, the labels that the
 * read has now, and what the function gave: (place labels . values), or
 * something else when the stream ended first. The reader goes on from that
 * place, and takes the labels back when it lent its own (issue #611). A
 * function that gives no value has read a comment, and the next thing in
 * the text is read.
 *
 * The string is the one that whoever reads has the text as (r->source), or
 * one that the reader makes of the text from the form's beginning on, for
 * the form that is being read and no longer: Lisp runs between two forms
 * of a file, and nothing holds the string then.
 *
 * The function may be called more than once for one place in a text: when
 * the text comes back longer, and by a reader that only looks whether a
 * form is all there (whole). The standard lets a reader do that: such a
 * function is to do nothing but read (CLHS 2.1.4.4). */
static enum item read_by_lisp(struct lisp_reader *r, const uint8_t *start, int64_t c, const struct meaning *m, lisp *form)
{
    lisp *base = lisp_stack(), helper = lisp_symbol_in(lisp_roots.common_lisp, "%READER-MACRO", 0);
    lisp function, sub = LISP_NIL, number = LISP_NIL, gave = LISP_NIL;
    uint64_t from, at, end, behind;
    /* The read that the function starts begins with the labels of the form around the character and the
     * backquotes that are open there (issue #611). The labels go only when none of the form's own are still
     * being read (r->open == 0): a #n= that is not closed yet stands in what is read as a cons, and the
     * reader would not resolve one that a Lisp-made list carried off. The labels the read defines come back. */
    int thread_labels = r->open == 0;

    if (lisp_is_cons(m->entry))
        function = lisp_as_cons(m->entry)->car;
    else {
        /* A dispatching character: digits, and then the character that says which function it is. */
        int64_t s = next(r), typed;
        uint64_t n = 0;
        int numbered = 0;

        for (; s >= '0' && s <= '9'; s = next(r), numbered = 1)
            if ((n = n * 10 + (uint64_t)(s - '0')) >> 32) {
                fail(r, start, "a number after a dispatching macro character that is larger than anything it could mean");
                return FORM;
            }
        if (s < 0) {
            short_of(r, "the text ends after a dispatching macro character");
            return FORM;
        }
        typed = s; /* the function gets the character as it stands in the text, and is looked for by its capital */
        if (s >= 'a' && s <= 'z')
            s -= 'a' - 'A';
        function = dispatch_function(m->entry, s);
        if (function == LISP_NIL) {
            fail(r, start, "a dispatching macro character followed by a character that it has no function for");
            return FORM;
        }
        sub = lisp_character((uint32_t)typed);
        if (numbered)
            number = lisp_fixnum((int64_t)n);
    }
    if (lisp_as_symbol(helper)->function == LISP_UNBOUND) {
        fail(r, start, "a macro character whose function Lisp has, before Lisp can call one");
        return FORM;
    }
    if (r->string == LISP_NIL) {
        r->origin = r->from;
        r->string = lisp_string_from_utf8(r->origin, (size_t)(r->end - r->origin));
    }
    from = characters(r->origin, start);
    at = from + characters(start, r->at);
    end = at + characters(r->at, r->end);
    if (hold(r) && lisp_push(function) && lisp_push(lisp_character((uint32_t)c)) && lisp_push(r->string) &&
        lisp_push(lisp_fixnum((int64_t)from)) && lisp_push(lisp_fixnum((int64_t)at)) &&
        lisp_push(lisp_fixnum((int64_t)end)) && lisp_push(r->suppress ? lisp_roots.t : LISP_NIL) && lisp_push(sub) &&
        lisp_push(number) && lisp_push(thread_labels ? r->labels : LISP_NIL) &&
        lisp_push(lisp_fixnum((int64_t)r->backquotes)))
        gave = lisp_apply(helper, 11, lisp_stack() - 11);
    lisp_stack_drop(base);
    if (lisp_unwinding()) {
        fail(r, start, "the function of a macro character did not come back");
        return FORM;
    }
    if (!lisp_is_cons(gave) || !lisp_is_fixnum(lisp_as_cons(gave)->car)) {
        short_of(r, "the text ends inside what a macro character began");
        return FORM;
    }
    behind = (uint64_t)lisp_fixnum_value(lisp_as_cons(gave)->car);
    if (behind < at || behind > end) {
        fail(r, start, "the function of a macro character left its stream before the character, or past the text");
        return FORM;
    }
    r->at = forward(r->at, r->end, behind - at);
    gave = lisp_as_cons(gave)->cdr; /* (labels . values): the read's labels, then the value when it gave one */
    if (thread_labels && lisp_is_cons(gave))
        r->labels = lisp_as_cons(gave)->car; /* the labels the read has now, the form's own among the new ones */
    gave = lisp_is_cons(gave) ? lisp_as_cons(gave)->cdr : gave;
    if (!lisp_is_cons(gave))
        return read_item(r, form); /* a comment, to the reader */
    *form = r->suppress ? LISP_NIL : lisp_as_cons(gave)->car;
    /* A list or a vector that Lisp made is nothing that a label is looked for in (made). */
    if (r->open && (lisp_is_cons(*form) || lisp_is(*form, LISP_VECTOR)))
        r->labels = lisp_cons(lisp_cons(LISP_NIL, lisp_cons(*form, LISP_NIL)), r->labels);
    return FORM;
}

/* The next thing in the text. A form is stored; a closing parenthesis, a
 * dot on its own and the end of the text are for the caller to make sense
 * of. What a character begins is what the readtable says it begins
 * (meaning_of): a character that was given the work of another does that
 * work here. */
static enum item read_item(struct lisp_reader *r, lisp *form)
{
    const uint8_t *start;
    struct meaning m;
    int64_t c;

    skip(r);
    start = r->at;
    c = next(r);
    if (c < 0)
        return END;
    meaning_of(r, c, &m);
    if (m.syntax != MACRO) {
        r->at = start;
        return read_atom(r, form);
    }
    switch (m.as) {
    case 0:
        return read_by_lisp(r, start, c, &m, form);
    case '(':
        *form = read_list(r, start);
        return FORM;
    case ')':
        return CLOSE;
    case '\'':
        *form = read_quoted(r, lisp_roots.quote, start);
        return FORM;
    case '"':
        *form = read_string(r, c);
        return FORM;
    case '#':
        if (dispatch_function(m.entry, sub_character(r)) != LISP_NIL)
            return read_by_lisp(r, start, c, &m, form);
        if (looking_at(r, '+') || looking_at(r, '-'))
            return read_conditional(r, start, form);
        *form = read_sharp(r, start);
        return FORM;
    case '`':
        r->backquotes++;
        *form = read_quoted(r, lisp_roots.quasiquote, start);
        r->backquotes--;
        return FORM;
    case ',': {
        /* A comma answers a backquote, the innermost that is still open. What is left out or passed over need
         * not have one: the comma goes with the form after it. */
        unsigned open = r->backquotes != 0;

        if (!open && !r->suppress) {
            fail(r, start, "a comma that is not inside a backquote");
            return FORM;
        }
        c = looking_at(r, '@') || looking_at(r, '.');
        r->at += c;
        r->backquotes -= open;
        *form = read_quoted(r, c ? lisp_roots.splice : lisp_roots.unquote, start);
        r->backquotes += open;
        return FORM;
    }
    }
    r->at = start;
    return read_atom(r, form);
}

void lisp_reader_init(struct lisp_reader *r, const void *text, size_t size)
{
    r->text = r->at = text;
    r->end = r->text + size;
    r->status = LISP_READ_OK;
    r->error = NULL;
    r->where = r->text;
    r->depth = 0;
    r->suppress = r->passing = 0;
    r->letters = LISP_UPCASE;
    r->base = 10;
    r->token = r->few;
    r->lists = r->open = r->handing = 0;
    r->dry = r->whole = 0;
    r->passed = 0;
    r->labels = r->aside = r->given = r->again = LISP_NIL;
    r->from = r->text;
    r->table = r->source = r->string = LISP_NIL;
    r->origin = r->text;
    r->seed_labels = LISP_NIL;
    r->seed_backquotes = 0;
}

/* The next form of the text. After LISP_READ_SHORT or LISP_READ_ERROR,
 * r->error says what was wrong and r->where is the place; the reader is
 * of no more use then. */
enum lisp_read_status lisp_read(struct lisp_reader *r, lisp *form)
{
    const uint8_t *start;

    r->status = LISP_READ_OK;
    r->depth = 0;
    r->backquotes = r->seed_backquotes; /* a macro character's read begins inside the backquotes around it (issue #611) */
    r->suppress = r->passing;
    r->letters = lisp_letters(); /* a form can change the readtable for the forms after it, */
    r->table = lisp_reader_table();
    r->base = read_base();       /* and the base that integers are read in */
    r->string = r->source;       /* a string that the reader made itself was for the form before this one */
    r->origin = r->text;
    r->lists = r->open = r->handing = 0;
    r->whole = 0;
    r->passed = 0;
    r->labels = r->seed_labels; /* the labels of the form around a macro character, when it reads for one (issue #611) */
    r->aside = LISP_NIL;
    r->again = lisp_is_cons(r->given) ? lisp_as_cons(r->given)->car : LISP_NIL;
    skip(r);
    start = r->from = r->at;
    switch (read_item(r, form)) {
    case FORM:
        if (!failed(r))
            r->where = start; /* for whoever wants to say where the form is */
        break;
    case END:
        if (!failed(r))
            r->status = LISP_READ_END;
        break;
    case CLOSE:
        fail(r, r->at - 1, "a closing parenthesis that closes nothing");
        break;
    case DOT:
        fail(r, r->at - 1, "a dot outside a list");
        break;
    }
    return r->status;
}

/* READ takes the blank character that follows a form along with the form,
 * when there is one, and READ-PRESERVING-WHITESPACE leaves it (CLHS, READ):
 * past it, for whoever reads as the first does. One character, and not all
 * the blanks that there are. */
void lisp_read_blank(struct lisp_reader *r)
{
    if (r->at != r->end && blank(r, *r->at))
        r->at++;
}

/* A string of the characters that the text holds in UTF-8, as far as it is
 * UTF-8: for text that the substrate wrote itself. */
lisp lisp_string_from_utf8(const void *text, size_t size)
{
    struct lisp_reader r;
    uint64_t length = 0;
    lisp string;

    lisp_reader_init(&r, text, size);
    while (next(&r) >= 0)
        length++;
    string = lisp_make_string(NULL, length);
    lisp_reader_init(&r, text, size);
    for (uint64_t i = 0; i < length; i++)
        lisp_as_string(string)->chars[i] = (uint32_t)next(&r);
    return string;
}

/* How many bytes of a text are UTF-8, from its beginning: all of them, or
 * as far as the first that is not. */
size_t lisp_utf8_length(const void *text, size_t size)
{
    struct lisp_reader r;

    lisp_reader_init(&r, text, size);
    while (next(&r) >= 0)
        ;
    return (size_t)(r.at - r.text);
}

/* The line and the column of r->where, counted from 1. A column is a
 * character. */
void lisp_reader_where(const struct lisp_reader *r, unsigned *line, unsigned *column)
{
    *line = *column = 1;
    for (const uint8_t *p = r->text; p < r->where; p++) {
        if (*p == '\n') {
            ++*line;
            *column = 1;
        } else if ((*p & 0xc0) != 0x80)
            ++*column;
    }
}
