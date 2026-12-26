/* The printer: an object as text. lisp_print writes it so that the reader
 * makes the same object of it again where that can be done. A symbol gets
 * its package when the name alone would not find it from the package that
 * names are being read in, and bars when its name would not read back as
 * it is; a string gets its quotes; (QUOTE X) comes out as 'X, and what the
 * reader made of a backquote comes out as the backquote. A float is
 * written with the fewest digits that read back as the same float. A
 * package, a function, a structure and a condition have no text that
 * reads back, and print as #<PACKAGE "NAME">, #<FUNCTION NAME>, #S(NAME
 * :SLOT value) and #<TYPE "what it says">. lisp_princ writes for a person: no quotes, no
 * bars, no package, and of a condition what it says and no more. A restart
 * is #<RESTART NAME {40000012A458}>, and for a person what it says for
 * itself, which the debugger lists.
 *
 * A structure of a type whose name has %PRINTED on its property list is
 * not the printer's to write: it is an instance of a class, or of a type
 * that a method of PRINT-OBJECT was written for (lisp/clos.lisp), and what
 * it looks like is for Lisp to say. The printer cannot call Lisp in the
 * middle of its work, which is done twice over, once to count and once to
 * store. So lisp_print_as is told how far things have come: with
 * `found` it leaves such a structure out and notes it there; with `texts`
 * it writes the next text of that list in its place, which is what Lisp
 * said when the caller asked (kernel/lisp/builtin.c). With neither, as
 * lisp_print and lisp_princ are, it writes the name of the type and the
 * structure's address between #< and >, #<STANDARD-OBJECT {40000012A458}>,
 * which is all that can be said where nobody can be asked: in what an
 * error of the substrate's says, for one. The address is what Lisp writes
 * for an instance too, so it says which one is meant.
 *
 * A function that carries such a structure (lisp.h) is left to Lisp in
 * the same way: a generic function is one, and is written by its method
 * of PRINT-OBJECT like an instance. Where nobody can be asked it is the
 * function that it also is, #<FUNCTION NAME>.
 *
 * A method of PRINT-OBJECT can be written for more than one type at a
 * time, and the mark is then on the name of the class that it was written
 * for: on a type of condition, which a condition of that type and of every
 * type below it goes by; on STRUCTURE-OBJECT, for every structure; on
 * FUNCTION, for every function; and on T, for all three. Those matter only
 * where somebody can be asked: with nobody to ask, a condition, a
 * structure of a type without a mark and a function are written as they
 * always were.
 *
 * Lists nest by recursion in C here too: below LISP_DEPTH a list is
 * printed as #, and so is a structure that is written slot by slot.
 * Without *PRINT-CIRCLE* nothing looks out for a list that leads back
 * into itself, which RPLACD can make; the printer stops after LIMIT
 * objects with three dots, so it ends whatever it is given. With the
 * variable, what an object holds twice is written once behind #n= and is
 * #n# everywhere else (met, below).
 *
 * How an object is written is what nine variables say (struct
 * lisp_print_how, lisp.h; CLHS 22.1.1.1). *PRINT-ESCAPE* tells the text
 * that reads back from the one for a person. *PRINT-BASE* is the base of
 * an integer or a ratio, and with *PRINT-RADIX* the number says which
 * base that is.
 * *PRINT-CASE* is the case of the letters of a name that the reader would
 * make capitals of anyway. *PRINT-GENSYM* is the #: of a symbol in no
 * package, and *PRINT-ARRAY* the elements of a vector or an array that is
 * no string. *PRINT-LEVEL* is how deep lists, vectors, arrays and
 * structures are written, with a # for one that lies deeper, and
 * *PRINT-LENGTH* how many elements of each, with three dots for the rest.
 * *PRINT-READABLY* asks for a text that reads back and nothing else: it
 * counts as *PRINT-ESCAPE*, *PRINT-GENSYM* and *PRINT-ARRAY*, takes the
 * two limits away, and an object that has no such text is one that the
 * caller hears of, to refuse it: the printer fails nothing.
 * *PRINT-CIRCLE* is a tenth, for the labels.
 *
 * The variables are asked once for a piece of writing, by the caller
 * (lisp_print_how), and not here: the printer goes through an object more
 * than once, and Lisp runs in between. lisp_print and lisp_princ ask none:
 * they are the substrate's own words, which are written as the standard's
 * values of the nine have it. */
#include "lisp.h"

enum { LIMIT = 65536 };

struct printer {
    void (*put)(void *to, char c);
    void *to;
    int escape;    /* write what reads back: *PRINT-ESCAPE*, or *PRINT-READABLY* in its place */
    unsigned depth;
    unsigned left; /* objects it may still print */
    struct lisp_printing *ask; /* what to do about a structure that Lisp writes, or NULL */
    lisp printed;  /* the symbol %PRINTED, once it has been looked for, */
    lisp condition; /* and %CONDITION */
    int letters;   /* what the readtable does with the letters of a name (lisp_letters), or -1 before a name asked */
    struct lisp_print_how how; /* what the caller said, */
    int gensym, array;         /* and *PRINT-GENSYM*, *PRINT-ARRAY*, */
    int64_t level, length;     /* *PRINT-LEVEL* and *PRINT-LENGTH* as *PRINT-READABLY* leaves the four */
    lisp unreadable; /* with *PRINT-READABLY*: the first object that had no text which reads back, or 0 */
    lisp table;      /* what the readtable says of single characters (lisp_reader_table): asked along with letters */
    int circle;      /* *PRINT-CIRCLE*, for an object that can hold something twice: the labels #n= and #n# */
    int noting;      /* the round before the one that writes: what the object holds is kept, and nothing is written */
    lisp seen;       /* what was kept: a vector of pairs, an object and how it was come to (ONCE, TWICE, a label), or 0 */
    uint64_t room, held; /* how many pairs it has room for, a power of two, and how many it holds */
    int64_t twice;   /* how many of them were come to again, */
    int64_t labels;  /* and how many of those have their #n= written */
    lisp told;       /* while noting: what is left of the texts that Lisp said, which only the round that writes takes off */
    lisp shared;     /* the record of a piece of writing whose table this is, or 0 for a table of its own */
    int writing;     /* with a record: the piece is in the round that writes */
    uint32_t call, round; /* with a record: which call of the printer this is, and which of its rounds */
};

static void print_object(struct printer *p, lisp x);

/* One character, as UTF-8. */
static void put_char(struct printer *p, uint32_t c)
{
    if (c < 0x80)
        p->put(p->to, (char)c);
    else {
        unsigned more = c < 0x800 ? 1 : c < 0x10000 ? 2 : 3;

        p->put(p->to, (char)(uint8_t)(0xf0 << (3 - more) | c >> (6 * more))); /* 110x xxxx, 1110 xxxx, 1111 0xxx */
        while (more--)
            p->put(p->to, (char)(0x80 | ((c >> (6 * more)) & 0x3f)));
    }
}

static void put_text(struct printer *p, const char *s)
{
    while (*s)
        put_char(p, (uint8_t)*s++);
}

static void put_number(struct printer *p, uint64_t n, unsigned base)
{
    char digits[64]; /* as many as a word has in base two */
    int i = 0;

    do
        digits[i++] = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"[n % base];
    while (n /= base);
    while (i--)
        put_char(p, (uint8_t)digits[i]);
}

/* The digits of an integer in a base, with its sign before them. Those of
 * a bignum are worked out into a string first, which is given back when
 * they are written (integer.c). */
static void put_integer(struct printer *p, lisp x, unsigned base)
{
    int64_t n = lisp_is_fixnum(x) ? lisp_fixnum_value(x) : lisp_integer_sign(x);

    if (n < 0)
        put_char(p, '-');
    if (lisp_is_fixnum(x))
        put_number(p, n < 0 ? -(uint64_t)n : (uint64_t)n, base);
    else
        lisp_integer_put(x, base, p->put, p->to); /* after failing nothing is written, and the error is under way */
}

/* An integer or a ratio in the base that *PRINT-BASE* names: a ratio is
 * its two integers with a slash between. With *PRINT-RADIX* the number
 * says which base that is: by #b, #o, #x or #nr before it, the sign after
 * that; in base ten an integer says it by a point behind it, and a ratio
 * by #10r, since a point there would make a float of what stands under
 * the line. */
static void print_rational(struct printer *p, lisp x)
{
    unsigned base = p->how.base;
    int ratio = lisp_is(x, LISP_RATIO);

    if (p->how.radix && (base != 10 || ratio)) {
        put_char(p, '#');
        if (base == 2 || base == 8 || base == 16)
            put_char(p, base == 2 ? 'b' : base == 8 ? 'o' : 'x');
        else {
            put_number(p, base, 10);
            put_char(p, 'r');
        }
    }
    put_integer(p, ratio ? lisp_as_ratio(x)->numerator : x, base);
    if (ratio) {
        put_char(p, '/');
        put_integer(p, lisp_as_ratio(x)->denominator, base);
    } else if (p->how.radix && base == 10)
        put_char(p, '.');
}

/* An object that has no text which reads back. With *PRINT-READABLY* the
 * first of them is kept for the caller, who refuses the whole piece of
 * writing (builtin.c). The printer writes on as it would without, so that
 * its rounds agree. */
static void unreadable(struct printer *p, lisp x)
{
    if (p->how.readably && !p->unreadable)
        p->unreadable = x;
}

/* Is it written element by element: a list, a vector, or an array that is
 * no string and no vector of bits? Those are what *PRINT-LEVEL* counts,
 * with the structures that are written slot by slot (print_structure). */
static int nests(lisp x)
{
    struct lisp_array a;

    return lisp_is_cons(x) || lisp_is(x, LISP_VECTOR) ||
           (lisp_is(x, LISP_STRUCTURE) && lisp_array(x, &a) &&
            !(a.rank == 1 && (a.text || a.kind == LISP_ARRAY_BIT)));
}

/* Is the object that is being written at a level that *PRINT-LEVEL* shuts
 * out? Its level is how many of p->depth were counted before it. */
static int too_deep(const struct printer *p, unsigned depth)
{
    return p->level >= 0 && (int64_t)depth >= p->level;
}

/* *PRINT-CIRCLE*: what an object holds twice is written once, behind
 * #n=, and is #n# wherever else it stands, which is how the reader takes
 * the two (read.c). So a list that leads back into itself has an end, and
 * what is read back shares what the object shared.
 *
 * The printer goes through the object once before it writes, by the same
 * steps and with nothing written (p->noting), and keeps what it comes to
 * in a table: an object, and behind it ONCE, or TWICE when it was come to
 * again, which is where that round turns back. The round that writes
 * gives an object that is there TWICE its number when it comes to it
 * first, so the numbers run in the order of the text. Every round of a
 * piece of writing does both, and they all agree.
 *
 * Numbers, characters and symbols that are in a package are not kept: two
 * of them cannot be told apart in a text. Every other object is, a string
 * and a symbol in no package among them, as SBCL has it.
 *
 * The table is a vector of threes that is found in by the address of the
 * object, which stays where it is (heap.c), and it is made anew when it is
 * half full. With no room for it an object is not kept, and is written as
 * it is without the variable.
 *
 * A piece of writing
 *
 * Lisp runs in the middle of a piece of writing: a method of PRINT-OBJECT
 * writes the parts of its object, and the pretty printer writes a list
 * element by element (lisp/pprint.lisp). Each of them calls the printer
 * again. All those calls keep one table (issue #620), so a label that one
 * of them gives is known to the others. The table is in a record that the
 * variable %CIRCLE holds, and the outermost call binds the variable
 * (builtin.c, lisp/pprint.lisp). It writes the piece twice, as SBCL does:
 * once to note what the piece holds, with the text thrown away, and once
 * to write.
 *
 * A call of the printer goes through its object in several rounds, so the
 * third word behind an object says which call came to it first, or gave
 * it its label, and in which round that was. A later round of that call
 * takes the object as the first round took it. Another call, and a second
 * time in the same round, come to an object that is there twice.
 *
 * The labels are numbered in the order of the text. So in the round that
 * writes, a call asks Lisp for one text at a time (lisp_printing.first):
 * it goes as far as the first object that Lisp writes and stops, Lisp
 * writes that object, with the labels that are given so far, and the call
 * goes from the beginning again with that text in place. */
enum { ONCE = 1, TWICE = 2, LABEL = 2 }; /* behind an object in the table; LABEL + n is the label n, once #n= is written */
enum { RECORD = 8, R_TABLE = 0, R_ROOM, R_HELD, R_WRITING, R_TWICE, R_LABELS, R_CALLS, R_ROUNDS }; /* a record */

static void nowhere(void *to, char c)
{
    (void)to;
    (void)c;
}

static int told_apart(lisp x)
{
    if (lisp_is_rational(x) || lisp_is_character(x) || lisp_is_single(x) || lisp_is(x, LISP_DOUBLE) ||
        lisp_is(x, LISP_COMPLEX) || x == LISP_UNBOUND)
        return 0;
    return !lisp_is_symbol(x) || lisp_as_symbol(x)->package == LISP_NIL;
}

static uint64_t place(lisp x, uint64_t room)
{
    return (uint64_t)((x >> 3) * 0x9E3779B97F4A7C15ull) >> 32 & (room - 1);
}

/* The word behind an object in the table. With MAKE the object is put
 * there when it is not, with 0 behind it. NULL when it is not there, or
 * when there was no room to keep it. */
static lisp *kept(struct printer *p, lisp x, int make)
{
    lisp *items;
    uint64_t at;

    if (make && 2 * (p->held + 1) > p->room) { /* half full: twice the room, and everything goes over */
        uint64_t room = p->room ? 2 * p->room : 32;
        lisp grown;

        if (!lisp_heap_room(3 * room + 2))
            return NULL;
        grown = lisp_make_vector(3 * room);
        items = lisp_as_vector(grown)->items;
        for (uint64_t i = 0; i < p->room; i++) {
            lisp key = lisp_as_vector(p->seen)->items[3 * i];

            if (key == lisp_fixnum(0))
                continue;
            for (at = place(key, room); items[3 * at] != lisp_fixnum(0); at = (at + 1) & (room - 1))
                ;
            items[3 * at] = key;
            items[3 * at + 1] = lisp_as_vector(p->seen)->items[3 * i + 1];
            items[3 * at + 2] = lisp_as_vector(p->seen)->items[3 * i + 2];
        }
        p->seen = grown;
        p->room = room;
    }
    if (!p->seen)
        return NULL;
    items = lisp_as_vector(p->seen)->items;
    for (at = place(x, p->room); items[3 * at] != lisp_fixnum(0); at = (at + 1) & (p->room - 1))
        if (items[3 * at] == x)
            return &items[3 * at + 1];
    if (!make)
        return NULL;
    items[3 * at] = x;
    p->held++;
    return &items[3 * at + 1];
}

/* The same for a piece of writing that several calls of the printer write
 * (above). STATE is the two words behind an object: what it is, and who
 * came to it. Says 1 when the object is done with.
 *
 * The round that notes: an object that nobody came to is this call's, and
 * a later round of this call comes to it for the first time again. Any
 * other time the object is there twice.
 *
 * The round that writes: an object that is there twice gets its number
 * from the call that comes to it first, which writes #n= before it in
 * every one of its rounds. Any other time the object is #n#. */
static lisp mine(const struct printer *p)
{
    return lisp_fixnum((int64_t)((uint64_t)p->call << 30 | p->round));
}

static int first_again(const struct printer *p, const lisp *state)
{
    return state[0] != lisp_fixnum(0) && state[1] != mine(p) &&
           (uint64_t)lisp_fixnum_value(state[1]) >> 30 == p->call;
}

static int met_by_all(struct printer *p, lisp *state)
{
    if (!p->writing) {
        if (state[0] == lisp_fixnum(0) || first_again(p, state)) {
            if (state[0] == lisp_fixnum(0))
                state[0] = lisp_fixnum(ONCE);
            state[1] = mine(p);
            return 0;
        }
        if (state[0] == lisp_fixnum(ONCE))
            p->twice++;
        state[0] = lisp_fixnum(TWICE);
        return 1;
    }
    if (state[0] == lisp_fixnum(ONCE))
        return 0;
    put_char(p, '#');
    if (state[0] == lisp_fixnum(TWICE))
        state[0] = lisp_fixnum(LABEL + ++p->labels);
    else if (!first_again(p, state)) {
        put_number(p, (uint64_t)(lisp_fixnum_value(state[0]) - LABEL), 10);
        put_char(p, '#');
        return 1;
    }
    state[1] = mine(p);
    put_number(p, (uint64_t)(lisp_fixnum_value(state[0]) - LABEL), 10);
    put_char(p, '=');
    return 0;
}

/* An object where one may stand that is there twice: an element, a slot,
 * what is behind a dot, the whole. Says 1 when the object is done with:
 * the round that notes has come to it before, or the round that writes
 * has written its label, and writes #n# now. The first time it writes an
 * object that is there twice, #n= goes before it. */
static int met(struct printer *p, lisp x)
{
    lisp *state;

    if (!p->circle || !p->left || !told_apart(x) || !(state = kept(p, x, p->shared ? !p->writing : p->noting)))
        return 0;
    if (p->shared)
        return met_by_all(p, state);
    if (p->noting) {
        if (*state == lisp_fixnum(0)) {
            *state = lisp_fixnum(ONCE);
            return 0;
        }
        if (*state == lisp_fixnum(ONCE))
            p->twice++;
        *state = lisp_fixnum(TWICE);
        return 1;
    }
    if (*state == lisp_fixnum(ONCE))
        return 0;
    put_char(p, '#');
    if (*state == lisp_fixnum(TWICE)) {
        *state = lisp_fixnum(LABEL + ++p->labels);
        put_number(p, (uint64_t)p->labels, 10);
        put_char(p, '=');
        return 0;
    }
    put_number(p, (uint64_t)(lisp_fixnum_value(*state) - LABEL), 10);
    put_char(p, '#');
    return 1;
}

/* The rest of a list, a cons: does it go behind a dot, as an object of
 * its own that is there twice? (a . #1=(b c)) and #1=(a . #1#) are written
 * so. The round that notes keeps a rest that it comes to first, and the
 * list goes on; one that it has come to before is for print_nested to
 * say. */
static int rest_met(struct printer *p, lisp rest)
{
    lisp *state;

    if (!p->circle || !(state = kept(p, rest, p->shared ? !p->writing : p->noting)))
        return 0;
    if (p->shared && !p->writing) {
        if (state[0] != lisp_fixnum(0) && !first_again(p, state))
            return 1;
        if (state[0] == lisp_fixnum(0))
            state[0] = lisp_fixnum(ONCE);
        state[1] = mine(p);
        return 0;
    }
    if (p->shared || !p->noting)
        return *state != lisp_fixnum(ONCE);
    if (*state != lisp_fixnum(0))
        return 1;
    *state = lisp_fixnum(ONCE);
    return 0;
}

/* An object one level further in. A list, a vector or an array that lies
 * deeper than *PRINT-LEVEL* allows is a #, and so is one that lies deeper
 * than the printer goes at all, which is no text to read back. An array
 * whose elements *PRINT-ARRAY* leaves out has no level to be too deep
 * at. With *PRINT-CIRCLE*, an object that was written before is its #n#
 * however deep it lies, and the #n= of one that is too deep stands before
 * the #, as SBCL has both. */
static void print_nested(struct printer *p, lisp x)
{
    if (met(p, x))
        return;
    if (nests(x) && (p->array || lisp_is_cons(x))) {
        if (p->depth == LISP_DEPTH)
            unreadable(p, x);
        if (p->depth == LISP_DEPTH || too_deep(p, p->depth)) {
            put_char(p, '#');
            return;
        }
    }
    p->depth++;
    print_object(p, x);
    p->depth--;
}

static int is_one_of(uint32_t c, const char *these)
{
    for (; *these; these++)
        if (c == (uint8_t)*these)
            return 1;
    return 0;
}

/* Would the reader make something else of this name: another name, a
 * number, or more than one thing? Or might another Lisp's reader take it
 * for a number, which is every name that could be one, 1E or 1/2/3 as
 * much as 1.5? The letters that the reader would change are the small
 * ones under a readtable that makes capitals, the capitals under one that
 * makes small letters, and none under the other two (CLHS 22.1.3.3.2).
 * A number is one in base ten, where a number with a point is always
 * read, or in the base that integers are being written in: FACE is 64206
 * to a reader that counts in sixteens, as the one must that reads what
 * *PRINT-BASE* 16 wrote (CLHS 22.1.3.3). And a character that the
 * readtable has made something other than one of a name
 * (SET-MACRO-CHARACTER, SET-SYNTAX-FROM-CHAR) would end the name or begin
 * something else.
 *
 * SBCL's printer writes bars around three more kinds of names, and this
 * printer writes them too, so that the text of a symbol is SBCL's text
 * (issue #427, 0.0.347). The reader reads each of them back as the same
 * symbol with bars or without. The first kind is a name with a # in it,
 * at any place. The second kind is a name with a character from U+0080
 * to U+00A0 in it, or one of U+00A8, AA, AF, B2 to B5, B8 to BA and BC to
 * BE, or one above U+00FF that changed_by_nfkc names: SBCL's reader
 * changes those characters. A name with a character that joins_under_nfkc
 * names after its first character is of the second kind too. The third
 * kind is in as_sbcl_counts below. */
static int as_sbcl_counts(const uint32_t *s, uint64_t length, enum lisp_letters letters, unsigned base);

/* The characters above U+00FF that SBCL's printer writes bars around, as
 * ranges from the first to the last, in order (issue #685). Its reader
 * changes a name to the normal form NFKC, so the ligature U+0132 without
 * bars reads back as IJ there. The small letters that have a capital letter are not here:
 * SBCL writes bars around those since its reader would make capitals of
 * them, and the reader here makes capitals of a to z only (issue #205).
 * tools/nfkc.py makes the table from SBCL. */
/* 4979 characters in 250 ranges, by tools/nfkc.py and SBCL 2.6.10 */
static const uint32_t nfkc_changes[][2] = {
    { 0x132, 0x132 }, { 0x13F, 0x13F }, { 0x149, 0x149 }, { 0x17F, 0x17F },
    { 0x1C4, 0x1C5 }, { 0x1C7, 0x1C8 }, { 0x1CA, 0x1CB }, { 0x1F1, 0x1F2 },
    { 0x2B0, 0x2B8 }, { 0x2D8, 0x2DD }, { 0x2E0, 0x2E4 }, { 0x340, 0x341 },
    { 0x343, 0x344 }, { 0x374, 0x374 }, { 0x37A, 0x37A }, { 0x37E, 0x37E },
    { 0x384, 0x385 }, { 0x387, 0x387 }, { 0x3D0, 0x3D6 }, { 0x3F0, 0x3F1 },
    { 0x3F4, 0x3F5 }, { 0x3F9, 0x3F9 }, { 0x558, 0x558 }, { 0x587, 0x587 },
    { 0x58B, 0x58C }, { 0x675, 0x678 }, { 0x958, 0x95F }, { 0x9DC, 0x9DD },
    { 0x9DF, 0x9DF }, { 0xA33, 0xA33 }, { 0xA36, 0xA36 }, { 0xA59, 0xA5B },
    { 0xA5E, 0xA5E }, { 0xB5C, 0xB5D }, { 0xE33, 0xE33 }, { 0xEB3, 0xEB3 },
    { 0xEDC, 0xEDD }, { 0xF0C, 0xF0C }, { 0xF43, 0xF43 }, { 0xF4D, 0xF4D },
    { 0xF52, 0xF52 }, { 0xF57, 0xF57 }, { 0xF5C, 0xF5C }, { 0xF69, 0xF69 },
    { 0xF73, 0xF73 }, { 0xF75, 0xF79 }, { 0xF81, 0xF81 }, { 0xF93, 0xF93 },
    { 0xF9D, 0xF9D }, { 0xFA2, 0xFA2 }, { 0xFA7, 0xFA7 }, { 0xFAC, 0xFAC },
    { 0xFB9, 0xFB9 }, { 0x10FC, 0x10FC }, { 0x1D2C, 0x1D2E }, { 0x1D30, 0x1D3A },
    { 0x1D3C, 0x1D4D }, { 0x1D4F, 0x1D6A }, { 0x1D78, 0x1D78 }, { 0x1D9B, 0x1DBF },
    { 0x1E9A, 0x1E9B }, { 0x1FBB, 0x1FBB }, { 0x1FBD, 0x1FC1 }, { 0x1FC9, 0x1FC9 },
    { 0x1FCB, 0x1FCB }, { 0x1FCD, 0x1FCF }, { 0x1FD3, 0x1FD3 }, { 0x1FDB, 0x1FDB },
    { 0x1FDD, 0x1FDF }, { 0x1FE3, 0x1FE3 }, { 0x1FEB, 0x1FEB }, { 0x1FED, 0x1FEF },
    { 0x1FF9, 0x1FF9 }, { 0x1FFB, 0x1FFB }, { 0x1FFD, 0x1FFE }, { 0x2000, 0x200A },
    { 0x2011, 0x2011 }, { 0x2017, 0x2017 }, { 0x2024, 0x2026 }, { 0x202F, 0x202F },
    { 0x2033, 0x2034 }, { 0x2036, 0x2037 }, { 0x203C, 0x203C }, { 0x203E, 0x203E },
    { 0x2047, 0x2049 }, { 0x2057, 0x2057 }, { 0x205F, 0x205F }, { 0x2070, 0x2071 },
    { 0x2074, 0x208E }, { 0x2090, 0x209F }, { 0x20A8, 0x20A8 }, { 0x2100, 0x2103 },
    { 0x2105, 0x2107 }, { 0x2109, 0x2113 }, { 0x2115, 0x2116 }, { 0x2119, 0x211D },
    { 0x2120, 0x2122 }, { 0x2124, 0x2124 }, { 0x2126, 0x2126 }, { 0x2128, 0x2128 },
    { 0x212A, 0x212D }, { 0x212F, 0x2131 }, { 0x2133, 0x2139 }, { 0x213B, 0x2140 },
    { 0x2145, 0x2149 }, { 0x2150, 0x217F }, { 0x2189, 0x2189 }, { 0x222C, 0x222D },
    { 0x222F, 0x2230 }, { 0x2329, 0x232A }, { 0x2460, 0x24EA }, { 0x2A0C, 0x2A0C },
    { 0x2A74, 0x2A76 }, { 0x2ADC, 0x2ADC }, { 0x2C7C, 0x2C7D }, { 0x2D6F, 0x2D6F },
    { 0x2E9F, 0x2E9F }, { 0x2EF3, 0x2EF3 }, { 0x2F00, 0x2FD5 }, { 0x3000, 0x3000 },
    { 0x3036, 0x3036 }, { 0x3038, 0x303A }, { 0x309B, 0x309C }, { 0x309F, 0x309F },
    { 0x30FF, 0x30FF }, { 0x3131, 0x318E }, { 0x3192, 0x319F }, { 0x3200, 0x321E },
    { 0x3220, 0x3247 }, { 0x3250, 0x327E }, { 0x3280, 0x33FF }, { 0xA69C, 0xA69D },
    { 0xA770, 0xA770 }, { 0xA7F1, 0xA7F4 }, { 0xA7F8, 0xA7F9 }, { 0xAB5C, 0xAB5F },
    { 0xAB69, 0xAB69 }, { 0xF900, 0xFA0D }, { 0xFA10, 0xFA10 }, { 0xFA12, 0xFA12 },
    { 0xFA15, 0xFA1E }, { 0xFA20, 0xFA20 }, { 0xFA22, 0xFA22 }, { 0xFA25, 0xFA26 },
    { 0xFA2A, 0xFA6D }, { 0xFA70, 0xFAD9 }, { 0xFB00, 0xFB06 }, { 0xFB13, 0xFB17 },
    { 0xFB1D, 0xFB1D }, { 0xFB1F, 0xFB36 }, { 0xFB38, 0xFB3C }, { 0xFB3E, 0xFB3E },
    { 0xFB40, 0xFB41 }, { 0xFB43, 0xFB44 }, { 0xFB46, 0xFBB1 }, { 0xFBD3, 0xFD3D },
    { 0xFD50, 0xFD8F }, { 0xFD92, 0xFDC7 }, { 0xFDF0, 0xFDFC }, { 0xFE10, 0xFE19 },
    { 0xFE30, 0xFE44 }, { 0xFE47, 0xFE52 }, { 0xFE54, 0xFE66 }, { 0xFE68, 0xFE6B },
    { 0xFE70, 0xFE72 }, { 0xFE74, 0xFE74 }, { 0xFE76, 0xFEFC }, { 0xFF01, 0xFF40 },
    { 0xFF5B, 0xFFBE }, { 0xFFC2, 0xFFC7 }, { 0xFFCA, 0xFFCF }, { 0xFFD2, 0xFFD7 },
    { 0xFFDA, 0xFFDC }, { 0xFFE0, 0xFFE6 }, { 0xFFE8, 0xFFEE }, { 0x10781, 0x10785 },
    { 0x10787, 0x107B0 }, { 0x107B2, 0x107BF }, { 0x1B123, 0x1B126 }, { 0x1CCD6, 0x1CCF9 },
    { 0x1D15E, 0x1D164 }, { 0x1D1BB, 0x1D1C0 }, { 0x1D400, 0x1D454 }, { 0x1D456, 0x1D49C },
    { 0x1D49E, 0x1D49F }, { 0x1D4A2, 0x1D4A2 }, { 0x1D4A5, 0x1D4A6 }, { 0x1D4A9, 0x1D4AC },
    { 0x1D4AE, 0x1D4B9 }, { 0x1D4BB, 0x1D4BB }, { 0x1D4BD, 0x1D4C3 }, { 0x1D4C5, 0x1D505 },
    { 0x1D507, 0x1D50A }, { 0x1D50D, 0x1D514 }, { 0x1D516, 0x1D51C }, { 0x1D51E, 0x1D539 },
    { 0x1D53B, 0x1D53E }, { 0x1D540, 0x1D544 }, { 0x1D546, 0x1D546 }, { 0x1D54A, 0x1D550 },
    { 0x1D552, 0x1D6A6 }, { 0x1D6A8, 0x1D7CB }, { 0x1D7CE, 0x1D7FF }, { 0x1DF95, 0x1DF95 },
    { 0x1DFCD, 0x1DFFF }, { 0x1E030, 0x1E06D }, { 0x1EE00, 0x1EE03 }, { 0x1EE05, 0x1EE1F },
    { 0x1EE21, 0x1EE22 }, { 0x1EE24, 0x1EE24 }, { 0x1EE27, 0x1EE27 }, { 0x1EE29, 0x1EE32 },
    { 0x1EE34, 0x1EE37 }, { 0x1EE39, 0x1EE39 }, { 0x1EE3B, 0x1EE3B }, { 0x1EE42, 0x1EE42 },
    { 0x1EE47, 0x1EE47 }, { 0x1EE49, 0x1EE49 }, { 0x1EE4B, 0x1EE4B }, { 0x1EE4D, 0x1EE4F },
    { 0x1EE51, 0x1EE52 }, { 0x1EE54, 0x1EE54 }, { 0x1EE57, 0x1EE57 }, { 0x1EE59, 0x1EE59 },
    { 0x1EE5B, 0x1EE5B }, { 0x1EE5D, 0x1EE5D }, { 0x1EE5F, 0x1EE5F }, { 0x1EE61, 0x1EE62 },
    { 0x1EE64, 0x1EE64 }, { 0x1EE67, 0x1EE6A }, { 0x1EE6C, 0x1EE72 }, { 0x1EE74, 0x1EE77 },
    { 0x1EE79, 0x1EE7C }, { 0x1EE7E, 0x1EE7E }, { 0x1EE80, 0x1EE89 }, { 0x1EE8B, 0x1EE9B },
    { 0x1EEA1, 0x1EEA3 }, { 0x1EEA5, 0x1EEA9 }, { 0x1EEAB, 0x1EEBB }, { 0x1F100, 0x1F10A },
    { 0x1F110, 0x1F12E }, { 0x1F130, 0x1F14F }, { 0x1F16A, 0x1F16C }, { 0x1F190, 0x1F190 },
    { 0x1F200, 0x1F202 }, { 0x1F210, 0x1F23B }, { 0x1F240, 0x1F248 }, { 0x1F250, 0x1F251 },
    { 0x1FBF0, 0x1FBF9 }, { 0x2F800, 0x2FA1D },
};

/* The characters that NFKC can put together with the character before
 * them, as ranges in the same way (issue #700): the marks of accents, as
 * U+0301 after an E, the vowels and the last consonants of Hangul, and
 * some signs of other scripts. SBCL writes bars around a name in which two
 * characters come together, since its reader would make one character of
 * them. needs_bars writes bars around each name that has one of these
 * characters after its first character. That is more names than SBCL's:
 * an X and U+0301 come together into no character, and SBCL writes them
 * without bars. tools/nfkc.py makes this table from SBCL as well. */
/* 120 characters in 49 ranges, by tools/nfkc.py and SBCL 2.6.10 */
static const uint32_t nfkc_joins[][2] = {
    { 0x300, 0x304 }, { 0x306, 0x30C }, { 0x30F, 0x30F }, { 0x311, 0x311 },
    { 0x313, 0x314 }, { 0x31B, 0x31B }, { 0x323, 0x328 }, { 0x32D, 0x32E },
    { 0x330, 0x331 }, { 0x338, 0x338 }, { 0x342, 0x342 }, { 0x345, 0x345 },
    { 0x653, 0x655 }, { 0x93C, 0x93C }, { 0x9BE, 0x9BE }, { 0x9D7, 0x9D7 },
    { 0xB3E, 0xB3E }, { 0xB56, 0xB57 }, { 0xBBE, 0xBBE }, { 0xBD7, 0xBD7 },
    { 0xC56, 0xC56 }, { 0xCC2, 0xCC2 }, { 0xCD5, 0xCD6 }, { 0xD3E, 0xD3E },
    { 0xD57, 0xD57 }, { 0xDCA, 0xDCA }, { 0xDCF, 0xDCF }, { 0xDDF, 0xDDF },
    { 0x102E, 0x102E }, { 0x1161, 0x1175 }, { 0x11A8, 0x11C2 }, { 0x1B35, 0x1B35 },
    { 0x3099, 0x309A }, { 0x110BA, 0x110BA }, { 0x11127, 0x11127 }, { 0x1133E, 0x1133E },
    { 0x11357, 0x11357 }, { 0x113B8, 0x113B8 }, { 0x113BB, 0x113BB }, { 0x113C2, 0x113C2 },
    { 0x113C9, 0x113C9 }, { 0x114B0, 0x114B0 }, { 0x114BA, 0x114BA }, { 0x114BD, 0x114BD },
    { 0x115AF, 0x115AF }, { 0x11930, 0x11930 }, { 0x1611E, 0x16120 }, { 0x16129, 0x16129 },
    { 0x16D67, 0x16D67 },
};

/* Whether a table of ranges in order has the character c. */
static int in_ranges(const uint32_t (*ranges)[2], uint64_t count, uint32_t c)
{
    uint64_t low = 0, high = count;

    if (c < ranges[0][0])
        return 0;
    while (low < high) {
        uint64_t middle = low + (high - low) / 2;

        if (c < ranges[middle][0])
            high = middle;
        else if (c > ranges[middle][1])
            low = middle + 1;
        else
            return 1;
    }
    return 0;
}

static int changed_by_nfkc(uint32_t c)
{
    return in_ranges(nfkc_changes, sizeof nfkc_changes / sizeof nfkc_changes[0], c);
}

static int joins_under_nfkc(uint32_t c)
{
    return in_ranges(nfkc_joins, sizeof nfkc_joins / sizeof nfkc_joins[0], c);
}

static int needs_bars(const uint32_t *s, uint64_t length, enum lisp_letters letters, lisp table, unsigned base)
{
    uint64_t dots = 0;

    if (!length)
        return 1;
    for (uint64_t i = 0; i < length; i++) {
        if (s[i] <= ' ' || s[i] == 0x7f || is_one_of(s[i], "()'\";`,|\\:#") ||
            (s[i] >= 0x80 && s[i] <= 0xa0) || s[i] == 0xa8 || s[i] == 0xaa || s[i] == 0xaf ||
            (s[i] >= 0xb2 && s[i] <= 0xb5) || (s[i] >= 0xb8 && s[i] <= 0xba) || (s[i] >= 0xbc && s[i] <= 0xbe) ||
            changed_by_nfkc(s[i]) || (i > 0 && joins_under_nfkc(s[i])) ||
            (letters == LISP_UPCASE && s[i] >= 'a' && s[i] <= 'z') ||
            (letters == LISP_DOWNCASE && s[i] >= 'A' && s[i] <= 'Z') ||
            (table != LISP_NIL && !lisp_constituent_under(table, s[i])))
            return 1;
        dots += s[i] == '.';
    }
    return dots == length || lisp_potential_number(s, length, 10) ||
           (base > 10 && lisp_potential_number(s, length, base)) || as_sbcl_counts(s, length, letters, base);
}

/* SBCL does not go by the standard's rule for a name that could be a
 * number. Its printer goes through the name with a table of states
 * (SYMBOL-QUOTEP in its src/code/print.lisp), and that table writes bars
 * around some names that the standard's rule lets stand: a name that
 * begins with signs, points, ^ or _ , has a point among them, and has a
 * digit after them. Two letters side by side between the point and the
 * digit do not end the count there, as they do in the standard's rule:
 * +.AF5S and .+SA2 get bars. This function is that table, state for state.
 * It answers 1 for a name that SBCL takes for a number by its count. A
 * character that the table has no word for ends the count with 0: the
 * caller has looked at each such character before. The one exception is
 * a ^ or a _ after a letter that is a digit in a base above 10: SBCL
 * writes bars there, and so does this function.
 *
 * The caller asks the standard's rule first, in base 10 and in the base
 * of the printer, and this table after it. In base 10 the answer is
 * SBCL's for each name. In another base the answer is 1 for each name
 * that SBCL writes with bars, and for some names more: SBCL writes the
 * symbol |7.5| as 7.5 in base 2, and the reader takes that text for a
 * number. */
static int as_sbcl_counts(const uint32_t *s, uint64_t length, enum lisp_letters letters, unsigned base)
{
    enum { START, DOT_FOUND, START_STUFF, START_MARKER, START_DOT_STUFF, START_DOT_MARKER, DOT_DIGIT, DOT_MARKER,
           LAST_DIGIT_ALPHA, ALPHA_DIGIT, ALPHA_MARKER, DIGIT, MARKER } state = START;

    for (uint64_t i = 0; i < length; i++) {
        uint32_t c = s[i];
        int capital = c >= 'A' && c <= 'Z', small = c >= 'a' && c <= 'z';
        int letter = letters == LISP_UPCASE ? capital : letters == LISP_DOWNCASE ? small : capital || small;
        unsigned weight = c >= '0' && c <= '9' ? c - '0' : capital ? c - 'A' + 10 : small ? c - 'a' + 10 : 99;
        int digit = weight < base, number = c >= '0' && c <= '9', other = is_one_of(c, "!@$%&*=~[]{}?<>");
        int sign = c == '+' || c == '-', extension = c == '^' || c == '_', dot = c == '.', slash = c == '/';
        int quiet = 0; /* the name ends here: 0, and not what its last character says */

        if ((state == START_MARKER || state == START_DOT_MARKER || state == DOT_MARKER || state == ALPHA_MARKER ||
             state == MARKER) && letter)
            return 0;
        switch (state) {
        case START:
            if (digit)
                state = letter ? LAST_DIGIT_ALPHA : DIGIT;
            else if (letter || number || other || slash)
                return 0;
            else if (dot)
                state = DOT_FOUND;
            else if (sign || extension)
                state = START_STUFF, quiet = 1;
            else
                return 0;
            break;
        case DOT_FOUND:
            if (letter)
                state = START_DOT_MARKER, quiet = 1;
            else if (digit)
                state = DOT_DIGIT;
            else if (number || other)
                return 0;
            else if (extension || slash || sign)
                state = START_DOT_STUFF, quiet = 1;
            else if (dot)
                state = DOT_FOUND;
            else
                return 0;
            break;
        case START_STUFF:
        case START_MARKER:
            if (digit)
                state = letter ? LAST_DIGIT_ALPHA : DIGIT;
            else if (number || other)
                return 0;
            else if (letter)
                state = START_MARKER, quiet = 1;
            else if (dot)
                state = START_DOT_STUFF, quiet = 1;
            else if (sign || extension || slash)
                state = START_STUFF, quiet = 1;
            else
                return 0;
            break;
        case START_DOT_STUFF:
        case START_DOT_MARKER:
            if (letter)
                state = START_DOT_STUFF, quiet = 1;
            else if (digit)
                state = DOT_DIGIT;
            else if (sign || extension || dot || slash)
                state = START_DOT_STUFF, quiet = 1;
            else
                return 0;
            break;
        case DOT_DIGIT:
        case DOT_MARKER:
            if (letter)
                state = DOT_MARKER;
            else if (digit)
                state = DOT_DIGIT;
            else if (number || other)
                return 0;
            else if (sign || extension || dot || slash)
                state = DOT_DIGIT;
            else
                return 0;
            break;
        case LAST_DIGIT_ALPHA:
            if (digit || sign || slash)
                state = ALPHA_DIGIT;
            else if (extension)
                return 1; /* SBCL's table has no word for ^ or _ after a letter that is a digit: bars */
            else
                return 0;
            break;
        case ALPHA_DIGIT:
        case ALPHA_MARKER:
            if (digit || sign || slash)
                state = letter ? LAST_DIGIT_ALPHA : ALPHA_DIGIT;
            else if (letter)
                state = ALPHA_MARKER;
            else if (extension)
                return 1;
            else
                return 0;
            break;
        case DIGIT:
        case MARKER:
            if (digit)
                state = letter ? ALPHA_DIGIT : DIGIT;
            else if (number || other)
                return 0;
            else if (letter)
                state = MARKER;
            else if (extension || slash || sign)
                state = DIGIT;
            else if (dot)
                state = DOT_DIGIT;
            else
                return 0;
            break;
        }
        if (i + 1 == length)
            return quiet ? 0 : !sign; /* a name that ends in a sign is no number */
    }
    return 0;
}

/* What the readtable does with the letters of a name. The printer asks
 * once for all that it prints, and for the readtable's table of single
 * characters (p->table) at the same time. */
static enum lisp_letters letters_of(struct printer *p)
{
    if (p->letters < 0) {
        if (p->how.readably) {
            /* The standard readtable reads the text back, whatever *READTABLE* is (CLHS, *PRINT-READABLY*): its
             * reader makes capitals, and none of its characters is changed (issue #654). */
            p->letters = (int)LISP_UPCASE;
            p->table = LISP_NIL;
        } else {
            p->letters = (int)lisp_letters();
            p->table = lisp_reader_table();
        }
    }
    return (enum lisp_letters)p->letters;
}

/* The characters of a name that stands between no bars, so that the
 * readtable in *READTABLE* reads the same name back (CLHS 22.1.3.3.2).
 * Under :UPCASE the reader makes a capital of a letter in either case, so
 * *PRINT-CASE* says how a capital is written: as it is, small, or small
 * but for the first letter of each word, a word being letters and digits
 * in a row; a small letter is written as it is. Under :DOWNCASE it is the
 * other way around, and *PRINT-CASE* is asked about the small letters.
 * Under :PRESERVE every letter is written as it is, and under :INVERT
 * every letter is turned around when all of them are of one case:
 * *PRINT-CASE* has no say under those two. */
static void put_letters(struct printer *p, const uint32_t *s, uint64_t length)
{
    enum lisp_letters letters = letters_of(p);
    int capitals = 0, smalls = 0, inside = 0;

    if (letters == LISP_INVERT)
        for (uint64_t i = 0; i < length; i++) {
            capitals |= s[i] >= 'A' && s[i] <= 'Z';
            smalls |= s[i] >= 'a' && s[i] <= 'z';
        }
    for (uint64_t i = 0; i < length; i++) {
        uint32_t c = s[i];
        int capital = c >= 'A' && c <= 'Z', small = c >= 'a' && c <= 'z';

        if (letters == LISP_INVERT) {
            if (small && !capitals)
                c -= 'a' - 'A';
            else if (capital && !smalls)
                c += 'a' - 'A';
        } else if ((letters == LISP_UPCASE && capital) || (letters == LISP_DOWNCASE && small)) {
            if (p->how.letters == LISP_PRINT_UPCASE || (p->how.letters == LISP_PRINT_CAPITALIZE && !inside))
                c = small ? c - ('a' - 'A') : c;
            else
                c = capital ? c + ('a' - 'A') : c;
        }
        inside = capital || small || (c >= '0' && c <= '9');
        put_char(p, c);
    }
}

/* A word of the printer's own, FUNCTION in #<FUNCTION CAR>: written as
 * the symbol of that name is for a person. */
static void put_word(struct printer *p, const char *word)
{
    uint32_t wide[32];
    uint64_t length = 0;

    while (word[length] && length < 32) {
        wide[length] = (uint8_t)word[length];
        length++;
    }
    put_letters(p, wide, length);
}

/* The name of a symbol or of a package, between bars when it needs them.
 * Between bars it is written as it is. */
static void print_name(struct printer *p, lisp string)
{
    const struct lisp_string *s = lisp_as_string(string);
    uint64_t length = lisp_length(s->header);
    enum lisp_letters letters = letters_of(p); /* which asks for p->table as well */

    if (!p->escape || !needs_bars(s->chars, length, letters, p->table, p->how.base)) {
        put_letters(p, s->chars, length);
        return;
    }
    put_char(p, '|');
    for (uint64_t i = 0; i < length; i++) {
        if (s->chars[i] == '|' || s->chars[i] == '\\')
            put_char(p, '\\');
        put_char(p, s->chars[i]);
    }
    put_char(p, '|');
}

/* A symbol that its name finds from the current package is printed as the
 * name alone. Otherwise its package comes first, with one colon when the
 * symbol is external there and two when it is not. A keyword has the
 * colon and no package, and a symbol in no package has #: instead, unless
 * *PRINT-GENSYM* takes that away. DELETE-PACKAGE leaves the symbols of
 * its package in no package; a symbol that comes into a deleted package
 * after that is written the same way, for its package has no name. */
static void print_symbol(struct printer *p, lisp x)
{
    const struct lisp_symbol *symbol = lisp_as_symbol(x);
    const struct lisp_string *name = lisp_as_string(symbol->name);
    uint64_t length = lisp_length(name->header);
    lisp found;

    if (!p->escape)
        ;
    else if (symbol->package == lisp_roots.keyword)
        put_char(p, ':');
    else if (symbol->package == LISP_NIL || lisp_as_package(symbol->package)->name == LISP_NIL)
        put_text(p, p->gensym ? "#:" : "");
    else if (lisp_find_symbol(lisp_current_package(), name->chars, length, &found) == LISP_ABSENT || found != x) {
        print_name(p, lisp_as_package(symbol->package)->name);
        put_text(p, lisp_find_symbol(symbol->package, name->chars, length, &found) == LISP_EXTERNAL ? ":" : "::");
    }
    print_name(p, symbol->name);
}

/* A character after #\: the character itself when ink or a blank shows it, the space too, which has a name
 * (CLHS 22.1.3.2, issue #653), and the name of one that has a name and shows nothing. */
static void print_character(struct printer *p, uint32_t code)
{
    put_text(p, "#\\");
    for (const struct lisp_character_name *n = lisp_character_names; n->name; n++)
        if (n->code == code && code != ' ') {
            put_text(p, n->name);
            return;
        }
    if (code < ' ' || (code >= 0x7f && code < 0xa0)) {
        /* A control character with no name. */
        put_text(p, "U+");
        put_number(p, code, 16);
    } else
        put_char(p, code);
}

/* A float, with the fewest digits that read back as the same one (float.c).
 * It is written the same for a person as for the reader: without a letter
 * when it is of the kind that *READ-DEFAULT-FLOAT-FORMAT* names, and with
 * its own letter when it is of the other kind (issue #408). */
static void print_float(struct printer *p, int wide, uint64_t bits)
{
    char text[LISP_FLOAT_TEXT];
    unsigned length = lisp_float_text(wide, bits, lisp_float_usual(), text);

    for (unsigned i = 0; i < length; i++)
        put_char(p, (uint8_t)text[i]);
}

/* What the reader's shorthand for (operator form) is, if it has one. */
static const char *shorthand(lisp operator)
{
    return operator == lisp_roots.quote        ? "'"
           : operator == lisp_roots.function   ? "#'"
           : operator == lisp_roots.quasiquote ? "`"
           : operator == lisp_roots.unquote    ? ","
           : operator == lisp_roots.splice     ? ",@"
                                               : NULL;
}

/* Whether x is the list (operator form), and the form. */
static int list_of_two(lisp x, lisp operator, lisp *form)
{
    if (!lisp_is_cons(x) || lisp_as_cons(x)->car != operator || !lisp_is_cons(lisp_as_cons(x)->cdr) ||
        lisp_as_cons(lisp_as_cons(x)->cdr)->cdr != LISP_NIL)
        return 0;
    *form = lisp_as_cons(lisp_as_cons(x)->cdr)->car;
    return 1;
}

/* Whether x is (UNQUOTE (APPLY (FUNCTION VECTOR) (QUASIQUOTE list))), which
 * is what the reader makes of a vector inside a backquote
 * (backquoted_vector, kernel/lisp/read.c), and the list, which is one of
 * items or NIL. */
static int vector_in_backquote(lisp x, lisp *list)
{
    lisp cl = lisp_roots.common_lisp, call, rest, function;

    if (!list_of_two(x, lisp_roots.unquote, &call) || !lisp_is_cons(call) ||
        lisp_as_cons(call)->car != lisp_symbol_in(cl, "APPLY", 1))
        return 0;
    rest = lisp_as_cons(call)->cdr; /* ((function vector) (quasiquote list)) */
    return lisp_is_cons(rest) && list_of_two(lisp_as_cons(rest)->car, lisp_roots.function, &function) &&
           function == lisp_symbol_in(cl, "VECTOR", 1) && lisp_is_cons(lisp_as_cons(rest)->cdr) &&
           lisp_as_cons(lisp_as_cons(rest)->cdr)->cdr == LISP_NIL &&
           list_of_two(lisp_as_cons(lisp_as_cons(rest)->cdr)->car, lisp_roots.quasiquote, list) &&
           (lisp_is_cons(*list) || *list == LISP_NIL);
}

static void print_list(struct printer *p, lisp x)
{
    const struct lisp_cons *c = lisp_as_cons(x);
    lisp items;

    if (vector_in_backquote(x, &items)) {
        put_char(p, '#'); /* `#(a ,b), as it was written */
        if (items == LISP_NIL) {
            put_text(p, "()");
            return;
        }
        c = lisp_as_cons(items);
    } else if (shorthand(c->car) && lisp_is_cons(c->cdr) && lisp_as_cons(c->cdr)->cdr == LISP_NIL) {
        put_text(p, shorthand(c->car));
        print_nested(p, lisp_as_cons(c->cdr)->car);
        return;
    }
    put_char(p, '(');
    for (int64_t written = 0;; written++) {
        if (p->length >= 0 && written >= p->length) { /* as many as *PRINT-LENGTH* allows, and there are more */
            put_text(p, "...)");
            return;
        }
        print_nested(p, c->car);
        /* (a . ,b) is the list (a unquote b), and is printed the way it was written. */
        if (!lisp_is_cons(c->cdr) || !p->left ||
            (lisp_as_cons(c->cdr)->car == lisp_roots.unquote && lisp_is_cons(lisp_as_cons(c->cdr)->cdr) &&
             lisp_as_cons(lisp_as_cons(c->cdr)->cdr)->cdr == LISP_NIL) ||
            rest_met(p, c->cdr)) /* what is left of the list is there twice: behind a dot, with its label */
            break;
        c = lisp_as_cons(c->cdr);
        put_char(p, ' ');
    }
    if (c->cdr != LISP_NIL && p->left) {
        put_text(p, " . ");
        print_nested(p, c->cdr); /* as deep as the elements are */
    }
    put_char(p, ')');
}

/* What a name has on its property list under an indicator, or NIL. */
static lisp property_of(lisp name, lisp indicator)
{
    for (lisp l = lisp_as_symbol(name)->plist; lisp_is_cons(l) && lisp_is_cons(lisp_as_cons(l)->cdr);
         l = lisp_as_cons(lisp_as_cons(l)->cdr)->cdr)
        if (lisp_as_cons(l)->car == indicator)
            return lisp_as_cons(lisp_as_cons(l)->cdr)->car;
    return LISP_NIL;
}

/* Is this a structure that Lisp writes? Its type's name says so, with
 * %PRINTED on its property list, or the name of a type that it includes,
 * which DEFSTRUCT (lisp/boot.lisp) leaves under %INCLUDES there: a method
 * for a type is one for the types that begin with it. */
static int written_by_lisp(struct printer *p, lisp name)
{
    static lisp includes; /* found once in a boot: a symbol of COMMON-LISP, which stays */

    if (!p->printed)
        p->printed = lisp_symbol_in(lisp_roots.common_lisp, "%PRINTED", 0);
    if (!includes)
        includes = lisp_symbol_in(lisp_roots.common_lisp, "%INCLUDES", 0);
    for (unsigned depth = 0; lisp_is_symbol(name) && name != LISP_NIL && depth < 64; depth++) {
        if (property_of(name, p->printed) != LISP_NIL)
            return 1;
        name = property_of(name, includes);
    }
    return 0;
}

/* Does Lisp write everything of a kind? The name of the class that stands
 * for the kind says so, STRUCTURE-OBJECT or FUNCTION, or T, which stands
 * for whatever the printer can ask about. Only where somebody can be
 * asked. */
static int all_written_by_lisp(struct printer *p, const char *kind)
{
    return p->ask && (written_by_lisp(p, lisp_symbol_in(lisp_roots.common_lisp, kind, 0)) ||
                      written_by_lisp(p, lisp_roots.t));
}

/* Does Lisp write a condition of this type? The type says so, or a type
 * above it: DEFINE-CONDITION (lisp/boot.lisp) leaves the parents of a type
 * under %CONDITION on the property list of its name, in the CAR of what it
 * puts there. */
static int condition_written_by_lisp(struct printer *p, lisp type, unsigned depth)
{
    lisp known;

    if (written_by_lisp(p, type))
        return 1;
    if (!lisp_is_symbol(type) || depth == 16)
        return 0;
    if (!p->condition)
        p->condition = lisp_symbol_in(lisp_roots.common_lisp, "%CONDITION", 0);
    known = property_of(type, p->condition);
    for (lisp parents = lisp_is_cons(known) ? lisp_as_cons(known)->car : LISP_NIL; lisp_is_cons(parents);
         parents = lisp_as_cons(parents)->cdr)
        if (condition_written_by_lisp(p, lisp_as_cons(parents)->car, depth + 1))
            return 1;
    return 0;
}

/* An object that Lisp writes: with `found` it is noted and nothing of it
 * is written this time, and with `texts` what Lisp said of it is written
 * in its place. Says 0 when it is still the printer's to write, in words
 * of its own: nobody was asked, or nothing was said.
 *
 * What is noted with the object is how the printer was writing when it
 * came to it (LISP_FOUND_..., lisp.h): the caller binds the variables to
 * that around the method, which is how a method of PRINT-OBJECT hears
 * whether it writes for a person, and how what it writes in turn is as
 * deep as the object is. The object is one level in from whatever it is
 * part of, and p->depth has counted that level already. */
static int left_to_lisp(struct printer *p, lisp x)
{
    lisp text = LISP_NIL, *texts = !p->ask || !p->ask->texts ? NULL : p->noting ? &p->told : p->ask->texts;

    if (p->ask && p->ask->found && p->noting) /* the round that notes leaves it out as well, and notes nothing for Lisp */
        return 1;
    if (p->ask && p->ask->found && !(p->ask->first && texts && lisp_is_cons(*texts))) {
        uint64_t how = (p->how.escape ? LISP_FOUND_ESCAPE : 0) | (p->how.readably ? LISP_FOUND_READABLY : 0) |
                       (p->how.radix ? LISP_FOUND_RADIX : 0) | (uint64_t)p->how.base << 3 |
                       (uint64_t)(p->depth ? p->depth - 1 : 0) << 9;

        *p->ask->found = lisp_cons(lisp_fixnum((int64_t)how), lisp_cons(x, *p->ask->found)); /* to be asked for */
        if (p->ask->first)
            p->left = 0; /* and this round ends here: what comes after it in the text waits for its text */
        return 1;
    }
    if (texts && lisp_is_cons(*texts)) { /* the round that notes goes along a list of its own */
        text = lisp_as_cons(*texts)->car;
        *texts = lisp_as_cons(*texts)->cdr;
    }
    if (!lisp_is(text, LISP_STRING))
        return 0;
    for (uint64_t i = 0; i < lisp_length(lisp_as_string(text)->header); i++) /* what Lisp said */
        put_char(p, lisp_as_string(text)->chars[i]);
    return 1;
}

/* A function that carries a structure which Lisp writes is Lisp's to
 * write as well: a generic function is one. So is every function once a
 * method of PRINT-OBJECT was written for them all. Where nobody can be
 * asked it is written as the function that it also is. */
static void print_function(struct printer *p, lisp x)
{
    static const char *const kinds[] = { "FUNCTION", "SPECIAL-OPERATOR", "FUNCTION", "MACRO", "FUNCTION" };
    const struct lisp_function *f = lisp_as_function(x);
    lisp carried = lisp_carried(x);

    if (((carried && lisp_is_cons(lisp_as_structure(carried)->type) &&
          written_by_lisp(p, lisp_as_cons(lisp_as_structure(carried)->type)->car)) ||
         all_written_by_lisp(p, "FUNCTION")) &&
        left_to_lisp(p, x))
        return;
    unreadable(p, x);
    put_text(p, "#<");
    put_word(p, kinds[lisp_function_kind(x)]);
    put_char(p, ' ');
    if (f->name != LISP_NIL)
        print_object(p, f->name);
    else {
        put_char(p, '(');
        put_word(p, "LAMBDA");
        put_char(p, ' ');
        print_nested(p, lisp_is_cons(f->code)                     ? lisp_as_cons(f->code)->car
                        : lisp_function_kind(x) == LISP_COMPILED ? lisp_as_vector(f->code)->items[LISP_CODE_LAMBDA_LIST]
                                                                 : LISP_NIL);
        put_char(p, ')');
    }
    put_char(p, '>');
}

/* #S(NAME :SLOT value ...): the names come from the structure's type.
 * Such a structure is written slot by slot, so *PRINT-LEVEL* and
 * *PRINT-LENGTH* count it as they count a list: it is a # when it lies
 * too deep, by the variable or for the printer, and three dots stand for
 * the slots beyond the length. The others have a text of their own
 * between #< and >, which nothing reads back. */
static void print_structure(struct printer *p, lisp x)
{
    const struct lisp_structure *s = lisp_as_structure(x);
    lisp names = s->type;

    if (lisp_is_cons(names) && written_by_lisp(p, lisp_as_cons(names)->car)) {
        if (!left_to_lisp(p, x)) { /* its type, and its address as %ADDRESS gives it */
            unreadable(p, x);
            put_text(p, "#<");
            print_name(p, lisp_as_symbol(lisp_as_cons(names)->car)->name);
            put_text(p, " {");
            put_number(p, x & ~LISP_TAG_MASK, 16);
            put_text(p, "}>");
        }
        return;
    }
    if (all_written_by_lisp(p, "STRUCTURE-OBJECT") && left_to_lisp(p, x))
        return;
    if (lisp_is_cons(names) && lisp_as_cons(names)->car == lisp_symbol_in(lisp_roots.common_lisp, "HASH-TABLE", 1) &&
        lisp_length(s->header) == 3) { /* a hash table: its test, how many keys it has, and its address */
        unreadable(p, x);
        put_text(p, "#<");
        put_word(p, "HASH-TABLE");
        put_text(p, " :");
        put_word(p, "TEST");
        put_char(p, ' ');
        print_nested(p, s->slots[0]);
        put_text(p, " :");
        put_word(p, "COUNT");
        put_char(p, ' ');
        print_nested(p, s->slots[1]);
        put_text(p, " {");
        put_number(p, x & ~LISP_TAG_MASK, 16);
        put_text(p, "}>");
        return;
    }
    if (lisp_is_cons(names) && lisp_as_cons(names)->car == lisp_symbol_in(lisp_roots.common_lisp, "RESTART", 1) &&
        lisp_length(s->header) == 5) { /* a restart (lisp/boot.lisp): its name, what it says for itself, and three more */
        lisp report = s->slots[1];

        if (!p->escape && (lisp_is(report, LISP_STRING) || (report == LISP_NIL && s->slots[0] != LISP_NIL))) {
            print_object(p, report == LISP_NIL ? s->slots[0] : report); /* for a person: what it says, or its name */
            return;
        }
        /* What a function of a stream writes is for Lisp to find out (%RESTART-TEXT), like the text of an instance.
         * The restart is noted in a cons of its own, and so the one who asks knows which of the two it is to ask for
         * (builtin.c): nothing else is noted in one. */
        if (!p->escape && report != LISP_NIL && p->ask && left_to_lisp(p, p->ask->found ? lisp_cons(x, LISP_NIL) : x))
            return;
        unreadable(p, x);
        put_text(p, "#<");
        put_word(p, "RESTART");
        put_char(p, ' ');
        print_nested(p, s->slots[0]);
        put_text(p, " {");
        put_number(p, x & ~LISP_TAG_MASK, 16);
        put_text(p, "}>");
        return;
    }
    if (lisp_is_cons(names) && lisp_as_cons(names)->car == lisp_symbol_in(lisp_roots.common_lisp, "%STREAM", 0) &&
        lisp_length(s->header) == 12) { /* a stream (lisp/boot.lisp): its kind, the variable of a synonym stream, and its address */
        lisp kind = s->slots[8], of = s->slots[9];

        unreadable(p, x);
        put_text(p, "#<");
        if (lisp_is_symbol(kind) && kind != LISP_NIL)
            print_name(p, lisp_as_symbol(kind)->name);
        else
            put_word(p, "STREAM");
        if (lisp_is_symbol(of) && of != LISP_NIL) {
            put_char(p, ' ');
            print_nested(p, of);
        }
        put_text(p, " {");
        put_number(p, x & ~LISP_TAG_MASK, 16);
        put_text(p, "}>");
        return;
    }
    if (lisp_is_cons(names) && lisp_as_cons(names)->car == lisp_symbol_in(lisp_roots.common_lisp, "READTABLE", 1) &&
        lisp_length(s->header) >= 1) { /* a readtable (lisp/boot.lisp): its address, as the standard's printers have it */
        unreadable(p, x);
        put_text(p, "#<");
        put_word(p, "READTABLE");
        put_text(p, " {");
        put_number(p, x & ~LISP_TAG_MASK, 16);
        put_text(p, "}>");
        return;
    }
    if (lisp_is_cons(names) && lisp_as_cons(names)->car == lisp_symbol_in(lisp_roots.common_lisp, "PATHNAME", 1) &&
        lisp_length(s->header) == 8) { /* a pathname (lisp/boot.lisp): #P and its namestring, which the reader takes apart again */
        if (s->slots[7] == LISP_NIL) /* but for one whose namestring spells another pathname, which says so itself */
            unreadable(p, x);
        if (p->escape)
            put_text(p, "#P");
        print_object(p, s->slots[6]); /* the namestring: part of the pathname's text, which gets no label of its own */
        return;
    }
    if (lisp_is_environment(x)) { /* what a macro gets after &ENVIRONMENT (eval.c): its address, and nothing of what is in sight there */
        unreadable(p, x);
        put_text(p, "#<");
        put_word(p, "ENVIRONMENT");
        put_text(p, " {");
        put_number(p, x & ~LISP_TAG_MASK, 16);
        put_text(p, "}>");
        return;
    }
    if (p->depth > LISP_DEPTH) /* structures in structures, deeper than the printer goes: one may hold itself */
        unreadable(p, x);
    if (p->depth > LISP_DEPTH || too_deep(p, p->depth - 1)) {
        put_char(p, '#');
        return;
    }
    put_text(p, "#S(");
    print_object(p, lisp_as_cons(names)->car);
    for (uint64_t i = 0; i < lisp_length(s->header) && p->left; i++) {
        if (p->length >= 0 && (int64_t)i >= p->length) {
            put_text(p, " ...");
            break;
        }
        names = lisp_is_cons(names) ? lisp_as_cons(names)->cdr : LISP_NIL;
        put_text(p, " :");
        if (lisp_is_cons(names) && lisp_is_symbol(lisp_as_cons(names)->car))
            print_name(p, lisp_as_symbol(lisp_as_cons(names)->car)->name);
        put_char(p, ' ');
        print_nested(p, s->slots[i]);
    }
    put_char(p, ')');
}

/* For a person a condition is what it says. Otherwise it is its type and
 * what it says, and one that says nothing shows its slots. One of a type
 * that a method of PRINT-OBJECT was written for, or for a type above it,
 * is Lisp's to write either way, where Lisp can be asked. */
static void print_condition(struct printer *p, lisp x)
{
    const struct lisp_condition *c = lisp_as_condition(x);

    if (p->ask && (condition_written_by_lisp(p, c->type, 0) || written_by_lisp(p, lisp_roots.t)) && left_to_lisp(p, x))
        return;
    if (!p->escape && c->message != LISP_NIL) {
        print_object(p, c->message);
        return;
    }
    unreadable(p, x);
    put_text(p, "#<");
    print_object(p, c->type);
    if (c->message != LISP_NIL) {
        put_char(p, ' ');
        print_object(p, c->message);
    } else
        for (lisp s = c->slots; lisp_is_cons(s) && lisp_is_cons(lisp_as_cons(s)->cdr) && p->left;
             s = lisp_as_cons(lisp_as_cons(s)->cdr)->cdr) {
            put_text(p, " :");
            if (lisp_is_symbol(lisp_as_cons(s)->car))
                print_name(p, lisp_as_symbol(lisp_as_cons(s)->car)->name);
            put_char(p, ' ');
            print_nested(p, lisp_as_cons(lisp_as_cons(s)->cdr)->car);
        }
    put_char(p, '>');
}

/* A thread, a lock or an event: what it is, and its name if it has one. */
static void print_named(struct printer *p, lisp x, const char *type, lisp name)
{
    unreadable(p, x);
    put_text(p, "#<");
    put_word(p, type);
    if (name != LISP_NIL) {
        put_char(p, ' ');
        p->escape++;
        print_object(p, name);
        p->escape--;
    }
    put_char(p, '>');
}

/* An array that is no simple vector and no simple string (builtin.c). A vector is written as far as its fill
 * pointer goes: a string as a string, a vector of bits as #* and its bits, any other as #( and its elements.
 * An array of another shape is written as #nA and its elements in lists, one inside the other for each
 * dimension, whatever the elements are: SBCL writes a row of characters as a list of them too. Each of those
 * lists is a level further in for *PRINT-LEVEL*, and *PRINT-LENGTH* counts the elements of each; the
 * characters of a string and the bits of a vector of bits are neither counted nor cut short. */
enum row { ROW_LIST, ROW_BITS, ROW_STRING };

static void print_row(struct printer *p, const struct lisp_array *a, uint64_t from, uint64_t count, enum row as)
{
    if (from > a->total)
        from = a->total;
    if (count > a->total - from)
        count = a->total - from;
    if (as == ROW_STRING) {
        const uint32_t *chars = lisp_as_string(a->storage)->chars + a->first + from;

        if (p->escape)
            put_char(p, '"');
        for (uint64_t i = 0; i < count; i++) {
            if (p->escape && (chars[i] == '"' || chars[i] == '\\'))
                put_char(p, '\\');
            put_char(p, chars[i]);
        }
        if (p->escape)
            put_char(p, '"');
    } else if (as == ROW_BITS) {
        for (uint64_t i = 0; i < count && p->left; i++)
            put_char(p, lisp_array_element(a, from + i) == lisp_fixnum(0) ? '0' : '1');
    } else {
        put_char(p, '(');
        for (uint64_t i = 0; i < count && p->left; i++) {
            if (i)
                put_char(p, ' ');
            if (p->length >= 0 && (int64_t)i >= p->length) {
                put_text(p, "...");
                break;
            }
            print_nested(p, lisp_array_element(a, from + i));
        }
        put_char(p, ')');
    }
}

/* SIZE elements from FROM on: the part of an array that the dimensions DIMENSIONS are left of. */
static void print_part(struct printer *p, const struct lisp_array *a, lisp dimensions, uint64_t from, uint64_t size)
{
    uint64_t count, each;

    if (!lisp_is_cons(dimensions)) {
        if (from < a->total)
            print_nested(p, lisp_array_element(a, from));
        return;
    }
    count = (uint64_t)lisp_fixnum_value(lisp_as_cons(dimensions)->car);
    if (!lisp_is_cons(lisp_as_cons(dimensions)->cdr)) {
        print_row(p, a, from, count, ROW_LIST);
        return;
    }
    each = count ? size / count : 0;
    put_char(p, '(');
    for (uint64_t i = 0; i < count && p->left; i++) {
        if (i)
            put_char(p, ' ');
        if (p->length >= 0 && (int64_t)i >= p->length) {
            put_text(p, "...");
            break;
        }
        if (too_deep(p, p->depth))
            put_char(p, '#');
        else {
            p->depth++;
            print_part(p, a, lisp_as_cons(dimensions)->cdr, from + i * each, each);
            p->depth--;
        }
    }
    put_char(p, ')');
}

/* An array whose elements *PRINT-ARRAY* leaves out: the type that TYPE-OF
 * says it is of (lisp/clos.lisp), as SBCL writes one, and its address,
 * which tells it from the others. A is NULL for a simple vector. A string
 * is never written so. */
static void print_array_briefly(struct printer *p, lisp x, const struct lisp_array *a)
{
    static const char *const kinds[] = { "T", "CHARACTER", "BIT", "NIL" };

    put_text(p, "#<(");
    if (!a || (a->rank == 1 && !a->text)) {
        /* a vector, with its one dimension, which a fill pointer does not shorten */
        uint64_t length = !a                            ? lisp_length(lisp_as_vector(x)->header)
                          : lisp_is_cons(a->dimensions) ? (uint64_t)lisp_fixnum_value(lisp_as_cons(a->dimensions)->car)
                                                        : a->total;

        if (a && a->kind == LISP_ARRAY_BIT)
            put_word(p, a->simple ? "SIMPLE-BIT-VECTOR" : "BIT-VECTOR");
        else if (!a || (a->simple && a->kind == LISP_ARRAY_T))
            put_word(p, "SIMPLE-VECTOR");
        else {
            put_word(p, "VECTOR");
            put_char(p, ' ');
            put_word(p, kinds[a->kind]);
        }
        put_char(p, ' ');
        put_number(p, length, 10);
    } else {
        put_word(p, a->simple ? "SIMPLE-ARRAY" : "ARRAY");
        put_char(p, ' ');
        put_word(p, kinds[a->kind]);
        put_char(p, ' ');
        if (!a->rank)
            put_word(p, "NIL");
        else {
            put_char(p, '(');
            if (!lisp_is_cons(a->dimensions))
                put_number(p, a->total, 10);
            for (lisp d = a->dimensions; lisp_is_cons(d); d = lisp_as_cons(d)->cdr) {
                put_number(p, (uint64_t)lisp_fixnum_value(lisp_as_cons(d)->car), 10);
                if (lisp_is_cons(lisp_as_cons(d)->cdr))
                    put_char(p, ' ');
            }
            put_char(p, ')');
        }
    }
    put_text(p, ") {");
    put_number(p, x & ~LISP_TAG_MASK, 16);
    put_text(p, "}>");
}

/* #nA says the dimensions through the lists of the elements alone, and a list of no elements has nothing
 * inside it: the reader takes each dimension after one of zero for zero. An array that has another number
 * there, of the dimensions (0 2), has no text which reads back (CLHS 22.1.3.8, issue #655). */
static void print_array(struct printer *p, lisp x, const struct lisp_array *a)
{
    if (a->rank != 1) {
        int empty = 0;

        for (lisp d = a->dimensions; lisp_is_cons(d); d = lisp_as_cons(d)->cdr) {
            if (empty && lisp_as_cons(d)->car != lisp_fixnum(0))
                unreadable(p, x);
            empty |= lisp_as_cons(d)->car == lisp_fixnum(0);
        }
        put_char(p, '#');
        put_number(p, a->rank, 10);
        put_char(p, 'A');
        print_part(p, a, a->dimensions, 0, a->total);
    } else if (a->text)
        print_row(p, a, 0, a->active, ROW_STRING);
    else if (a->kind == LISP_ARRAY_BIT) {
        put_text(p, "#*");
        print_row(p, a, 0, a->active, ROW_BITS);
    } else {
        put_char(p, '#');
        print_row(p, a, 0, a->active, ROW_LIST);
    }
}

static void print_object(struct printer *p, lisp x)
{
    struct lisp_array a;

    if (!p->left)
        return;
    if (!--p->left) {
        unreadable(p, x);
        put_text(p, "...");
        return;
    }
    if (lisp_is_rational(x))
        print_rational(p, x);
    else if (lisp_is(x, LISP_COMPLEX)) { /* #C(real imaginary), each part as it is written by itself */
        put_text(p, "#C(");
        print_object(p, lisp_as_complex(x)->real);
        put_char(p, ' ');
        print_object(p, lisp_as_complex(x)->imaginary);
        put_char(p, ')');
    } else if (lisp_is_character(x)) {
        if (p->escape)
            print_character(p, lisp_character_code(x));
        else
            put_char(p, lisp_character_code(x));
    } else if (lisp_is_single(x))
        print_float(p, 0, lisp_single_bits(x));
    else if (lisp_is_symbol(x))
        print_symbol(p, x);
    else if (lisp_is_cons(x))
        print_list(p, x);
    else if (lisp_is(x, LISP_STRING)) {
        const struct lisp_string *s = lisp_as_string(x);

        if (p->escape)
            put_char(p, '"');
        for (uint64_t i = 0; i < lisp_length(s->header); i++) {
            if (p->escape && (s->chars[i] == '"' || s->chars[i] == '\\'))
                put_char(p, '\\');
            put_char(p, s->chars[i]);
        }
        if (p->escape)
            put_char(p, '"');
    } else if (lisp_is(x, LISP_VECTOR) && !p->array)
        print_array_briefly(p, x, NULL);
    else if (lisp_is(x, LISP_VECTOR)) {
        const struct lisp_vector *v = lisp_as_vector(x);

        put_text(p, "#(");
        for (uint64_t i = 0; i < lisp_length(v->header) && p->left; i++) {
            if (i)
                put_char(p, ' ');
            if (p->length >= 0 && (int64_t)i >= p->length) {
                put_text(p, "...");
                break;
            }
            print_nested(p, v->items[i]);
        }
        put_char(p, ')');
    } else if (lisp_is(x, LISP_STRUCTURE) && lisp_array(x, &a)) {
        if (p->array || (a.rank == 1 && a.text))
            print_array(p, x, &a);
        else
            print_array_briefly(p, x, &a);
    } else if (lisp_is(x, LISP_PACKAGE)) {
        unreadable(p, x);
        put_text(p, "#<");
        put_word(p, "PACKAGE");
        put_char(p, ' ');
        if (lisp_as_package(x)->name == LISP_NIL)
            put_text(p, "(deleted)"); /* DELETE-PACKAGE took its name (builtin.c) */
        else {
            p->escape++;
            print_object(p, lisp_as_package(x)->name);
            p->escape--;
        }
        put_char(p, '>');
    } else if (lisp_is(x, LISP_FUNCTION))
        print_function(p, x);
    else if (lisp_is(x, LISP_STRUCTURE))
        print_structure(p, x);
    else if (lisp_is(x, LISP_CONDITION))
        print_condition(p, x);
    else if (lisp_is(x, LISP_THREAD))
        print_named(p, x, "THREAD", lisp_as_thread(x)->name);
    else if (lisp_is(x, LISP_LOCK))
        print_named(p, x, "LOCK", lisp_as_lock(x)->name);
    else if (lisp_is(x, LISP_EVENT))
        print_named(p, x, "EVENT", lisp_as_event(x)->name);
    else if (lisp_is(x, LISP_DOUBLE))
        print_float(p, 1, lisp_as_double(x)->bits);
    else if (lisp_is(x, LISP_NATIVE)) {
        unreadable(p, x);
        put_text(p, "#<CODE of ");
        put_number(p, (uint64_t)lisp_fixnum_value(lisp_as_native(x)->bytes), 10);
        put_text(p, " bytes for the processor>");
    }
    else if (x == LISP_UNBOUND) {
        unreadable(p, x);
        put_text(p, "#<unbound>");
    } else {
        unreadable(p, x);
        put_text(p, "#<unknown ");
        put_number(p, x, 16);
        put_char(p, '>');
    }
}

/* A printer that writes nothing yet, set as HOW says. */
static struct printer printer_as(const struct lisp_print_how *how, struct lisp_printing *ask)
{
    struct printer p = { nowhere, NULL, how->escape, 0, LIMIT, ask, 0, 0, -1, *how, how->gensym, how->array,
                         how->level, how->length, 0, LISP_NIL, 0, 0, 0, 0, 0, 0, 0, LISP_NIL, 0, 0, 0, 0 };

    if (how->readably) { /* as if the three were true and the two were NIL (CLHS, *PRINT-READABLY*) */
        p.escape = p.gensym = p.array = 1;
        p.level = p.length = -1;
    }
    return p;
}

/* The round that notes, for *PRINT-CIRCLE*: once through the object as it
 * will be written, with nothing written. Only an object that has parts
 * can hold something twice. Says how many objects were come to again, and
 * leaves the printer ready to write: without the labels when there are
 * none to give. */
int lisp_print_parts(lisp x)
{
    return lisp_is_cons(x) || lisp_is(x, LISP_VECTOR) || lisp_is(x, LISP_STRUCTURE) || lisp_is(x, LISP_CONDITION) ||
           lisp_is(x, LISP_FUNCTION);
}

static int64_t note(struct printer *p, lisp x)
{
    if (!p->how.circle || !lisp_print_parts(x))
        return 0;
    p->circle = p->noting = 1;
    p->told = p->ask && p->ask->texts ? *p->ask->texts : LISP_NIL;
    print_nested(p, x);
    p->noting = 0;
    p->circle = p->twice != 0;
    p->depth = 0;
    p->left = LIMIT;
    p->unreadable = 0;
    return p->twice;
}

/* The table of a record, for a printer to work in, and back. No Lisp
 * runs while a printer works, so the record waits. */
static void record_in(struct printer *p, lisp record)
{
    const lisp *r = lisp_as_vector(record)->items;

    p->shared = record;
    p->seen = r[R_TABLE] == lisp_fixnum(0) ? 0 : r[R_TABLE];
    p->room = (uint64_t)lisp_fixnum_value(r[R_ROOM]);
    p->held = (uint64_t)lisp_fixnum_value(r[R_HELD]);
    p->writing = r[R_WRITING] != lisp_fixnum(0);
    p->twice = lisp_fixnum_value(r[R_TWICE]);
    p->labels = lisp_fixnum_value(r[R_LABELS]);
    p->circle = !p->writing || p->twice != 0; /* a piece that holds nothing twice is written without the table */
}

static void record_out(const struct printer *p)
{
    lisp *r = lisp_as_vector(p->shared)->items;

    r[R_TABLE] = p->seen ? p->seen : lisp_fixnum(0);
    r[R_ROOM] = lisp_fixnum((int64_t)p->room);
    r[R_HELD] = lisp_fixnum((int64_t)p->held);
    r[R_TWICE] = lisp_fixnum(p->twice);
    r[R_LABELS] = lisp_fixnum(p->labels);
}

lisp lisp_print_as(lisp x, const struct lisp_print_how *how, void (*put)(void *to, char c), void *to,
                   struct lisp_printing *ask)
{
    struct printer p = printer_as(how, ask);

    if (how->circle && how->shared) { /* one round of one call, of a piece that more calls than this one write */
        record_in(&p, how->shared);
        p.call = how->call;
        p.round = how->round;
        p.put = put;
        p.to = to;
        print_nested(&p, x);
        record_out(&p);
        return p.unreadable;
    }
    note(&p, x);
    p.put = put;
    p.to = to;
    print_nested(&p, x);
    return p.unreadable;
}

lisp lisp_circle_record(void)
{
    return lisp_heap_room(RECORD + 2) ? lisp_make_vector(RECORD) : 0;
}

void lisp_circle_write(lisp record)
{
    lisp_as_vector(record)->items[R_WRITING] = lisp_fixnum(1);
}

uint32_t lisp_circle_next(lisp record, int round)
{
    lisp *count = &lisp_as_vector(record)->items[round ? R_ROUNDS : R_CALLS];

    *count = lisp_fixnum((lisp_fixnum_value(*count) + 1) & 0x3fffffff);
    return (uint32_t)lisp_fixnum_value(*count);
}

int lisp_circle_in_order(lisp record)
{
    const lisp *r = lisp_as_vector(record)->items;

    return r[R_WRITING] != lisp_fixnum(0) && r[R_TWICE] != lisp_fixnum(0);
}

/* What Lisp asks of an object that it writes part by part, a list of the
 * pretty printer's: NIL to write it, T when the round that notes has come
 * to it before, the number n to write #n= before it, and -n to write #n#
 * in its place. Lisp goes through its object once in each of the two
 * rounds, so it is the call 0 in the round 0, which never comes to an
 * object for the first time again. */
lisp lisp_circle_met(lisp record, lisp x)
{
    struct lisp_print_how how;
    struct printer p;
    lisp *state, said = LISP_NIL;

    lisp_print_plainly(&how, 1);
    p = printer_as(&how, NULL);
    record_in(&p, record);
    if (!p.circle || !told_apart(x) || !(state = kept(&p, x, !p.writing)))
        ;
    else if (!p.writing) {
        if (state[0] == lisp_fixnum(0)) {
            state[0] = lisp_fixnum(ONCE);
            state[1] = lisp_fixnum(0);
        } else {
            if (state[0] == lisp_fixnum(ONCE))
                p.twice++;
            state[0] = lisp_fixnum(TWICE);
            said = lisp_roots.t;
        }
    } else if (state[0] == lisp_fixnum(TWICE)) {
        state[0] = lisp_fixnum(LABEL + ++p.labels);
        state[1] = lisp_fixnum(0);
        said = lisp_fixnum(p.labels);
    } else if (state[0] != lisp_fixnum(ONCE))
        said = lisp_fixnum(LABEL - lisp_fixnum_value(state[0]));
    record_out(&p);
    return said;
}

/* What is left of a list that Lisp writes element by element: is it an
 * object of its own that is there twice, which goes behind a dot? The
 * round that notes keeps a rest that it comes to first. */
lisp lisp_circle_rest(lisp record, lisp x)
{
    struct lisp_print_how how;
    struct printer p;
    lisp *state, said = LISP_NIL;

    lisp_print_plainly(&how, 1);
    p = printer_as(&how, NULL);
    record_in(&p, record);
    if (!p.circle || !(state = kept(&p, x, !p.writing)))
        ;
    else if (p.writing)
        said = state[0] != lisp_fixnum(ONCE) ? lisp_roots.t : LISP_NIL;
    else if (state[0] == lisp_fixnum(0)) {
        state[0] = lisp_fixnum(ONCE);
        state[1] = lisp_fixnum(0);
    } else {
        if (state[0] == lisp_fixnum(ONCE))
            p.twice++;
        state[0] = lisp_fixnum(TWICE);
        said = lisp_roots.t;
    }
    record_out(&p);
    return said;
}

void lisp_print_plainly(struct lisp_print_how *how, int escape)
{
    how->escape = escape;
    how->readably = 0;
    how->base = 10;
    how->radix = 0;
    how->letters = LISP_PRINT_UPCASE;
    how->gensym = how->array = 1;
    how->level = how->length = -1;
    how->pretty = 0;
    how->circle = 0;
    how->shared = 0;
    how->call = how->round = 0;
}

void lisp_print(lisp x, void (*put)(void *to, char c), void *to)
{
    struct lisp_print_how how;

    lisp_print_plainly(&how, 1);
    lisp_print_as(x, &how, put, to, NULL);
}

void lisp_princ(lisp x, void (*put)(void *to, char c), void *to)
{
    struct lisp_print_how how;

    lisp_print_plainly(&how, 0);
    lisp_print_as(x, &how, put, to, NULL);
}

/* The nine variables, *PRINT-PRETTY*, *PRINT-CIRCLE* and the three values of *PRINT-CASE*:
 * found once in a boot, symbols of COMMON-LISP and of KEYWORD, which stay.
 * They are made here when lisp/boot.lisp has not come to them yet, and a
 * variable that has no value yet says what the standard begins it with. */
static struct {
    lisp escape, readably, base, radix, letters, gensym, array, level, length, pretty, circle;
    lisp upcase, downcase, capitalize;
    lisp shared; /* %CIRCLE, which holds the record of a piece of writing while the piece is written */
} V;

static void variables(void)
{
    if (V.escape)
        return;
    V.readably = lisp_symbol_in(lisp_roots.common_lisp, "*PRINT-READABLY*", 1);
    V.base = lisp_symbol_in(lisp_roots.common_lisp, "*PRINT-BASE*", 1);
    V.radix = lisp_symbol_in(lisp_roots.common_lisp, "*PRINT-RADIX*", 1);
    V.letters = lisp_symbol_in(lisp_roots.common_lisp, "*PRINT-CASE*", 1);
    V.gensym = lisp_symbol_in(lisp_roots.common_lisp, "*PRINT-GENSYM*", 1);
    V.array = lisp_symbol_in(lisp_roots.common_lisp, "*PRINT-ARRAY*", 1);
    V.level = lisp_symbol_in(lisp_roots.common_lisp, "*PRINT-LEVEL*", 1);
    V.length = lisp_symbol_in(lisp_roots.common_lisp, "*PRINT-LENGTH*", 1);
    V.pretty = lisp_symbol_in(lisp_roots.common_lisp, "*PRINT-PRETTY*", 1);
    V.circle = lisp_symbol_in(lisp_roots.common_lisp, "*PRINT-CIRCLE*", 1);
    V.upcase = lisp_symbol_in(lisp_roots.keyword, "UPCASE", 1);
    V.downcase = lisp_symbol_in(lisp_roots.keyword, "DOWNCASE", 1);
    V.capitalize = lisp_symbol_in(lisp_roots.keyword, "CAPITALIZE", 1);
    V.shared = lisp_symbol_in(lisp_roots.common_lisp, "%CIRCLE", 0);
    V.escape = lisp_symbol_in(lisp_roots.common_lisp, "*PRINT-ESCAPE*", 1);
}

/* What a variable says when it stands for yes or no, and STANDARD while
 * it has no value. */
static int said(lisp variable, int standard)
{
    lisp value = lisp_as_symbol(variable)->value;

    return value == LISP_UNBOUND ? standard : value != LISP_NIL;
}

/* What a variable says when it is a number of things, from LEAST on and
 * up to MOST: -1 for anything else, NIL among it. */
static int64_t counted(lisp variable, int64_t least, int64_t most)
{
    lisp value = lisp_as_symbol(variable)->value;

    return lisp_is_fixnum(value) && lisp_fixnum_value(value) >= least && lisp_fixnum_value(value) <= most
               ? lisp_fixnum_value(value)
               : -1;
}

/* What the variables say now. A value that is none of its variable's, a
 * base of 40 or a level of -1, is not refused here: it counts as the
 * value that the standard begins the variable with. The printer is what
 * every error is told by, and a variable that was set to something else
 * by mistake is put right by typing a form, which the listener answers in
 * print. */
void lisp_print_how(struct lisp_print_how *how)
{
    lisp letters;
    int64_t base;

    variables();
    lisp_print_plainly(how, said(V.escape, 1));
    how->readably = said(V.readably, 0);
    base = counted(V.base, 2, 36);
    how->base = base < 0 ? 10 : (unsigned)base;
    how->radix = said(V.radix, 0);
    letters = lisp_as_symbol(V.letters)->value;
    how->letters = letters == V.downcase ? LISP_PRINT_DOWNCASE
                   : letters == V.capitalize ? LISP_PRINT_CAPITALIZE
                                             : LISP_PRINT_UPCASE;
    how->gensym = said(V.gensym, 1);
    how->array = said(V.array, 1);
    how->level = counted(V.level, 0, LISP_FIXNUM_MAX);
    how->length = counted(V.length, 0, LISP_FIXNUM_MAX);
    how->pretty = said(V.pretty, 0);
    how->circle = said(V.circle, 0);
    if (how->circle) { /* a call inside a piece of writing is a part of that piece */
        lisp record = lisp_as_symbol(V.shared)->value;

        if (record != LISP_UNBOUND && lisp_is(record, LISP_VECTOR) && lisp_length(lisp_as_vector(record)->header) == RECORD) {
            how->shared = record;
            how->call = lisp_circle_next(record, 0);
        }
    }
}

lisp lisp_circle_symbol(void)
{
    variables();
    return V.shared;
}

/* Whether *PRINT-PRETTY* is true. The printer here breaks no line: a text
 * that is asked for while the variable is true is the pretty printer's to
 * make (lisp/pprint.lisp), and the one who was asked for it hands the
 * object on (PRIN1-TO-STRING and PRINC-TO-STRING, builtin.c). The
 * substrate's own words never ask. */
int lisp_print_pretty(void)
{
    variables();
    return said(V.pretty, 0);
}

/* The nine, *PRINT-PRETTY* and *PRINT-CIRCLE*, bound to what HOW says, for Lisp that runs
 * in the middle of a piece of writing: a method of PRINT-OBJECT, which the
 * printer asks between two of its rounds, and the text of a condition,
 * which is made when the condition is (builtin.c). The caller undoes the
 * bindings (lisp_unbind). 0 when there were too many bindings, which has
 * failed. */
int lisp_print_bind(const struct lisp_print_how *how)
{
    const lisp t = (variables(), lisp_roots.t);
    const struct {
        lisp variable, value;
    } all[] = {
        { V.escape, how->escape ? t : LISP_NIL },
        { V.readably, how->readably ? t : LISP_NIL },
        { V.base, lisp_fixnum(how->base) },
        { V.radix, how->radix ? t : LISP_NIL },
        { V.letters, how->letters == LISP_PRINT_DOWNCASE     ? V.downcase
                     : how->letters == LISP_PRINT_CAPITALIZE ? V.capitalize
                                                             : V.upcase },
        { V.gensym, how->gensym ? t : LISP_NIL },
        { V.array, how->array ? t : LISP_NIL },
        { V.level, how->level < 0 ? LISP_NIL : lisp_fixnum(how->level) },
        { V.length, how->length < 0 ? LISP_NIL : lisp_fixnum(how->length) },
        { V.pretty, how->pretty ? t : LISP_NIL },
        { V.circle, how->circle ? t : LISP_NIL },
    };

    for (unsigned i = 0; i < sizeof all / sizeof all[0]; i++) {
        lisp_bind(all[i].variable, all[i].value);
        if (lisp_unwinding())
            return 0;
    }
    return 1;
}
