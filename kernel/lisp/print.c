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
 * changes those characters. A name that NFKC changes, while each of its
 * characters stays as it is alone, is of the second kind too: nfkc_moves
 * says which. The third kind is in as_sbcl_counts below. */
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

/* The letters beyond ASCII that have an upper or a lower case, as ranges
 * from the first to the last, in order (issue #734). The first is U+00C0,
 * a capital A with a grave accent. SBCL counts such a letter as a number
 * marker in a name that could be a number, as in |0Ñ|, where this printer
 * wrote none. A letter with no case, such as a Han character, is not here:
 * SBCL counts it as no marker, and leaves 0中 without bars. This printer
 * makes a capital of a letter of ASCII only (issue #205), so a small
 * letter here still reads back as itself, and as_sbcl_counts asks this
 * table only for a name that could be a number. tools/cased.py makes the
 * table from SBCL. */
/* 2806 cased letters beyond ASCII in 145 ranges, by tools/cased.py and SBCL 2.6.10 */
static const uint32_t cased_letters[][2] = {
    { 0xC0, 0xD6 }, { 0xD8, 0xDE }, { 0xE0, 0xF6 }, { 0xF8, 0x12F },
    { 0x132, 0x137 }, { 0x139, 0x148 }, { 0x14A, 0x17E }, { 0x180, 0x18C },
    { 0x18E, 0x1A9 }, { 0x1AC, 0x1B9 }, { 0x1BC, 0x1BD }, { 0x1BF, 0x1BF },
    { 0x1C4, 0x1C4 }, { 0x1C6, 0x1C7 }, { 0x1C9, 0x1CA }, { 0x1CC, 0x1EF },
    { 0x1F1, 0x1F1 }, { 0x1F3, 0x220 }, { 0x222, 0x233 }, { 0x23A, 0x254 },
    { 0x256, 0x257 }, { 0x259, 0x259 }, { 0x25B, 0x25C }, { 0x260, 0x261 },
    { 0x263, 0x266 }, { 0x268, 0x26C }, { 0x26F, 0x26F }, { 0x271, 0x272 },
    { 0x275, 0x275 }, { 0x277, 0x277 }, { 0x27C, 0x27D }, { 0x280, 0x280 },
    { 0x282, 0x283 }, { 0x287, 0x28C }, { 0x292, 0x292 }, { 0x29D, 0x29E },
    { 0x370, 0x373 }, { 0x376, 0x377 }, { 0x37B, 0x37D }, { 0x37F, 0x37F },
    { 0x386, 0x386 }, { 0x388, 0x38A }, { 0x38C, 0x38C }, { 0x38E, 0x38F },
    { 0x391, 0x3A1 }, { 0x3A3, 0x3AF }, { 0x3B1, 0x3C1 }, { 0x3C3, 0x3CF },
    { 0x3D7, 0x3EF }, { 0x3F2, 0x3F3 }, { 0x3F7, 0x3FB }, { 0x3FD, 0x481 },
    { 0x48A, 0x52F }, { 0x531, 0x556 }, { 0x561, 0x586 }, { 0x10A0, 0x10C5 },
    { 0x10C7, 0x10C7 }, { 0x10CD, 0x10CD }, { 0x10D0, 0x10FA }, { 0x10FD, 0x10FF },
    { 0x13A0, 0x13F5 }, { 0x13F8, 0x13FD }, { 0x1C89, 0x1C8A }, { 0x1C90, 0x1CBA },
    { 0x1CBD, 0x1CBF }, { 0x1D79, 0x1D79 }, { 0x1D7D, 0x1D7D }, { 0x1D8E, 0x1D8E },
    { 0x1E00, 0x1E95 }, { 0x1EA0, 0x1F15 }, { 0x1F18, 0x1F1D }, { 0x1F20, 0x1F45 },
    { 0x1F48, 0x1F4D }, { 0x1F51, 0x1F51 }, { 0x1F53, 0x1F53 }, { 0x1F55, 0x1F55 },
    { 0x1F57, 0x1F57 }, { 0x1F59, 0x1F59 }, { 0x1F5B, 0x1F5B }, { 0x1F5D, 0x1F5D },
    { 0x1F5F, 0x1F7D }, { 0x1FB0, 0x1FB1 }, { 0x1FB8, 0x1FBB }, { 0x1FC8, 0x1FCB },
    { 0x1FD0, 0x1FD1 }, { 0x1FD8, 0x1FDB }, { 0x1FE0, 0x1FE1 }, { 0x1FE5, 0x1FE5 },
    { 0x1FE8, 0x1FEC }, { 0x1FF8, 0x1FFB }, { 0x2132, 0x2132 }, { 0x214E, 0x214E },
    { 0x2183, 0x2184 }, { 0x2C00, 0x2C70 }, { 0x2C72, 0x2C73 }, { 0x2C75, 0x2C76 },
    { 0x2C7E, 0x2CE3 }, { 0x2CEB, 0x2CEE }, { 0x2CF2, 0x2CF3 }, { 0x2D00, 0x2D25 },
    { 0x2D27, 0x2D27 }, { 0x2D2D, 0x2D2D }, { 0xA640, 0xA66D }, { 0xA680, 0xA69B },
    { 0xA722, 0xA72F }, { 0xA732, 0xA76F }, { 0xA779, 0xA787 }, { 0xA78B, 0xA78D },
    { 0xA790, 0xA794 }, { 0xA796, 0xA7AE }, { 0xA7B0, 0xA7DD }, { 0xA7E2, 0xA7E2 },
    { 0xA7F5, 0xA7F6 }, { 0xAB4B, 0xAB4C }, { 0xAB53, 0xAB53 }, { 0xAB6C, 0xAB6D },
    { 0xAB70, 0xABBF }, { 0xFF21, 0xFF3A }, { 0xFF41, 0xFF5A }, { 0x10400, 0x1044F },
    { 0x104B0, 0x104D3 }, { 0x104D8, 0x104FB }, { 0x10570, 0x1057A }, { 0x1057C, 0x1058A },
    { 0x1058C, 0x10592 }, { 0x10594, 0x10595 }, { 0x10597, 0x105A1 }, { 0x105A3, 0x105B1 },
    { 0x105B3, 0x105B9 }, { 0x105BB, 0x105BC }, { 0x10C80, 0x10CB2 }, { 0x10CC0, 0x10CF2 },
    { 0x10D50, 0x10D65 }, { 0x10D70, 0x10D85 }, { 0x118A0, 0x118DF }, { 0x16E40, 0x16E7F },
    { 0x16EA0, 0x16EB8 }, { 0x16EBB, 0x16ED3 }, { 0x1DF40, 0x1DF41 }, { 0x1DF48, 0x1DF4B },
    { 0x1DF4D, 0x1DF4E }, { 0x1DF51, 0x1DF52 }, { 0x1DF68, 0x1DF6F }, { 0x1DF72, 0x1DF7F },
    { 0x1E900, 0x1E943 },
};

/* SBCL writes bars around a name that NFKC changes, also when each of its
 * characters stays as it is alone (issues #700 and #720): an E and U+0301
 * become one character, and the marks U+0301 and U+0323 change places, in
 * the order of their classes. Its reader would read another name. A mark
 * that comes together with nothing, as U+0301 after an X, changes nothing,
 * and SBCL writes no bars there. nfkc_moves works this out as SBCL's
 * NORMALIZED-P does (src/code/unicode-norm.lisp), from three tables that
 * tools/nfkc.py makes from SBCL.
 *
 * The class of combining of each character that has one, in runs of one
 * class, in order: the first character of the run in the 18 bits at the
 * top, the length of the run less one in the next 6, and the class in
 * the lowest 8. Each other character has the class 0. */
/* 1002 characters in 422 runs, by tools/nfkc.py and SBCL 2.6.10 */
static const uint32_t nfkc_classes[] = {
    0x00C014E6, 0x00C540E8, 0x00C583DC, 0x00C680E8, 0x00C6C0D8, 0x00C704DC,
    0x00C841CA, 0x00C8C3DC, 0x00C9C1CA, 0x00CA4ADC, 0x00CD0401, 0x00CE43DC,
    0x00CF47E6, 0x00D140F0, 0x00D180E6, 0x00D1C2DC, 0x00D282E6, 0x00D341DC,
    0x00D402E6, 0x00D4C3DC, 0x00D5C0E6, 0x00D600E8, 0x00D641DC, 0x00D6C0E6,
    0x00D700E9, 0x00D741EA, 0x00D7C0E9, 0x00D801EA, 0x00D880E9, 0x00D8CCE6,
    0x0120C4E6, 0x016440DC, 0x016483E6, 0x016580DC, 0x0165C2E6, 0x016680DE,
    0x0166C0DC, 0x016705E6, 0x016885DC, 0x016A01E6, 0x016A80DC, 0x016AC1E6,
    0x016B40DE, 0x016B80E4, 0x016BC0E6, 0x016C000A, 0x016C400B, 0x016C800C,
    0x016CC00D, 0x016D000E, 0x016D400F, 0x016D8010, 0x016DC011, 0x016E0012,
    0x016E4113, 0x016EC014, 0x016F0015, 0x016F4016, 0x016FC017, 0x01704018,
    0x01708019, 0x017100E6, 0x017140DC, 0x0171C012, 0x0172000A, 0x01724015,
    0x018407E6, 0x0186001E, 0x0186401F, 0x01868020, 0x0192C01B, 0x0193001C,
    0x0193401D, 0x0193801E, 0x0193C01F, 0x01940020, 0x01944021, 0x01948022,
    0x0194C1E6, 0x019541DC, 0x0195C4E6, 0x019700DC, 0x019741E6, 0x0197C0DC,
    0x019C0023, 0x01B586E6, 0x01B7C3E6, 0x01B8C0DC, 0x01B900E6, 0x01B9C1E6,
    0x01BA80DC, 0x01BAC1E6, 0x01BB40DC, 0x01C44024, 0x01CC00E6, 0x01CC40DC,
    0x01CC81E6, 0x01CD00DC, 0x01CD41E6, 0x01CDC2DC, 0x01CE80E6, 0x01CEC1DC,
    0x01CF40E6, 0x01CF80DC, 0x01CFC2E6, 0x01D080DC, 0x01D0C0E6, 0x01D100DC,
    0x01D140E6, 0x01D180DC, 0x01D1C0E6, 0x01D200DC, 0x01D241E6, 0x01FAC6E6,
    0x01FC80DC, 0x01FCC0E6, 0x01FF40DC, 0x020583E6, 0x0206C8E6, 0x020942E6,
    0x020A44E6, 0x021642DC, 0x0225C1E6, 0x022642DC, 0x022703E6, 0x023284E6,
    0x0233C4DC, 0x02350DE6, 0x0238C0DC, 0x023901E6, 0x023980DC, 0x0239C1E6,
    0x023A40DC, 0x023A82E6, 0x023B42DC, 0x023C001B, 0x023C401C, 0x023C801D,
    0x023CC2E6, 0x023D80DC, 0x023DC1E6, 0x023E41DC, 0x023EC4E6, 0x024F0007,
    0x02534009, 0x025440E6, 0x025480DC, 0x0254C1E6, 0x026F0007, 0x02734009,
    0x027F80E6, 0x028F0007, 0x02934009, 0x02AF0007, 0x02B34009, 0x02CF0007,
    0x02D34009, 0x02F34009, 0x030F0007, 0x03134009, 0x03154054, 0x0315805B,
    0x032F0007, 0x03334009, 0x034EC109, 0x03534009, 0x03728009, 0x038E0167,
    0x038E8009, 0x0392036B, 0x03AE0176, 0x03AE8009, 0x03B2037A, 0x03C601DC,
    0x03CD40DC, 0x03CDC0DC, 0x03CE40D8, 0x03DC4081, 0x03DC8082, 0x03DD0084,
    0x03DE8382, 0x03E00082, 0x03E081E6, 0x03E10009, 0x03E181E6, 0x03F180DC,
    0x040DC007, 0x040E4109, 0x042340DC, 0x04D742E6, 0x05C50109, 0x05CD0009,
    0x05F48009, 0x05F740E6, 0x062A40E4, 0x064E40DE, 0x064E80E6, 0x064EC0DC,
    0x0685C0E6, 0x068600DC, 0x06980009, 0x069D47E6, 0x069FC0DC, 0x06AC04E6,
    0x06AD45DC, 0x06AEC1E6, 0x06AF40DC, 0x06AFC1DC, 0x06B041E6, 0x06B0C1DC,
    0x06B144E6, 0x06B280DC, 0x06B2D1E6, 0x06B740DC, 0x06B787E6, 0x06B980DC,
    0x06B9C3E6, 0x06BAC0EA, 0x06BB01E6, 0x06BB81DC, 0x06BC00E6, 0x06CD0007,
    0x06D10009, 0x06DAC0E6, 0x06DB00DC, 0x06DB46E6, 0x06EA8109, 0x06F98007,
    0x06FC8109, 0x070DC007, 0x073402E6, 0x07350001, 0x073544DC, 0x073681E6,
    0x073703DC, 0x073800E6, 0x07388601, 0x073B40DC, 0x073D00E6, 0x073E01E6,
    0x077001E6, 0x077080DC, 0x0770C6E6, 0x077280DC, 0x0772C1E6, 0x077340EA,
    0x077380D6, 0x0773C0DC, 0x077400CA, 0x077464E6, 0x077D80E8, 0x077DC1E4,
    0x077E40DC, 0x077E80DA, 0x077EC0E6, 0x077F00E9, 0x077F40DC, 0x077F80E6,
    0x077FC0DC, 0x083401E6, 0x08348101, 0x083503E6, 0x08360201, 0x0836C1E6,
    0x083840E6, 0x08394101, 0x0839C0E6, 0x083A00DC, 0x083A40E6, 0x083A8101,
    0x083B03DC, 0x083C00E6, 0x0B3BC2E6, 0x0B5FC009, 0x0B781FE6, 0x0C0A80DA,
    0x0C0AC0E4, 0x0C0B00E8, 0x0C0B40DE, 0x0C0B81E0, 0x0C264108, 0x299BC0E6,
    0x299D09E6, 0x29A781E6, 0x29BC01E6, 0x2A018009, 0x2A0B0009, 0x2A310009,
    0x2A3811E6, 0x2A4AC2DC, 0x2A54C009, 0x2A6CC007, 0x2A700009, 0x2AAC00E6,
    0x2AAC81E6, 0x2AAD00DC, 0x2AADC1E6, 0x2AAF81E6, 0x2AB040E6, 0x2ABD8009,
    0x2AFB4009, 0x3EC7801A, 0x3F8806E6, 0x3F89C6DC, 0x3F8B81E6, 0x407F40DC,
    0x40B800DC, 0x40DD84E6, 0x428340DC, 0x4283C0E6, 0x428E00E6, 0x428E4001,
    0x428E80DC, 0x428FC009, 0x42B940E6, 0x42B980DC, 0x434903E6, 0x435A44E6,
    0x43AAC1E6, 0x43B2C0E6, 0x43B301DC, 0x43B381E6, 0x43BC02DC, 0x43BCC0E6,
    0x43BD00DC, 0x43BD40E6, 0x43BD80DC, 0x43BDC2E6, 0x43BE81DC, 0x43BF42DC,
    0x43D181DC, 0x43D202E6, 0x43D2C0DC, 0x43D300E6, 0x43D343DC, 0x43E080E6,
    0x43E0C0DC, 0x43E100E6, 0x43E140DC, 0x44118009, 0x441C0009, 0x441FC009,
    0x442E4009, 0x442E8007, 0x444002E6, 0x444CC109, 0x445CC007, 0x44700009,
    0x44728007, 0x448D4009, 0x448D8007, 0x44BA4007, 0x44BA8009, 0x44CEC107,
    0x44D34009, 0x44D986E6, 0x44DC04E6, 0x44F38209, 0x45108009, 0x45118007,
    0x451780E6, 0x45308009, 0x4530C007, 0x456FC009, 0x45700007, 0x458FC009,
    0x45AD8009, 0x45ADC007, 0x45CAC009, 0x460E4009, 0x460E8007, 0x464F4109,
    0x4650C007, 0x46780009, 0x468D0009, 0x4691C009, 0x46A64009, 0x470FC009,
    0x47508007, 0x47510109, 0x4765C009, 0x47D04109, 0x584BC009, 0x5ABC0401,
    0x5ACC06E6, 0x5BFC0106, 0x6F278001, 0x7449C1DC, 0x745941D8, 0x7459C201,
    0x745B40E2, 0x745B84D8, 0x745EC7DC, 0x746144E6, 0x746281DC, 0x746A83E6,
    0x749082E6, 0x749402D8, 0x7496C101, 0x7497C0D8, 0x74A001D8, 0x780006E6,
    0x780210E6, 0x7806C6E6, 0x7808C1E6, 0x780984E6, 0x7823C0E6, 0x784C06E6,
    0x78AB80E6, 0x78BB03E6, 0x793B01E8, 0x793B80DC, 0x793BC0E6, 0x797B80E6,
    0x797BC0DC, 0x79B8C0E6, 0x79B980E6, 0x79BB81E6, 0x79BD40E6, 0x7A3406DC,
    0x7A5105E6, 0x7A528007,
};

/* Each pair of characters that SBCL puts together into one character, in
 * the order of what they make: what they make in the 21 bits at the top,
 * then the first, then the second in the lowest 21. Hangul is not here:
 * nfkc_part and nfkc_join work it out by its numbers, as SBCL does. */
/* 961 pairs, by tools/nfkc.py and SBCL 2.6.10 */
static const uint64_t nfkc_pairs[] = {
    0x0003000008200300ULL, 0x0003040008200301ULL, 0x0003080008200302ULL,
    0x00030C0008200303ULL, 0x0003100008200308ULL, 0x000314000820030AULL,
    0x00031C0008600327ULL, 0x0003200008A00300ULL, 0x0003240008A00301ULL,
    0x0003280008A00302ULL, 0x00032C0008A00308ULL, 0x0003300009200300ULL,
    0x0003340009200301ULL, 0x0003380009200302ULL, 0x00033C0009200308ULL,
    0x0003440009C00303ULL, 0x0003480009E00300ULL, 0x00034C0009E00301ULL,
    0x0003500009E00302ULL, 0x0003540009E00303ULL, 0x0003580009E00308ULL,
    0x000364000AA00300ULL, 0x000368000AA00301ULL, 0x00036C000AA00302ULL,
    0x000370000AA00308ULL, 0x000374000B200301ULL, 0x000380000C200300ULL,
    0x000384000C200301ULL, 0x000388000C200302ULL, 0x00038C000C200303ULL,
    0x000390000C200308ULL, 0x000394000C20030AULL, 0x00039C000C600327ULL,
    0x0003A0000CA00300ULL, 0x0003A4000CA00301ULL, 0x0003A8000CA00302ULL,
    0x0003AC000CA00308ULL, 0x0003B0000D200300ULL, 0x0003B4000D200301ULL,
    0x0003B8000D200302ULL, 0x0003BC000D200308ULL, 0x0003C4000DC00303ULL,
    0x0003C8000DE00300ULL, 0x0003CC000DE00301ULL, 0x0003D0000DE00302ULL,
    0x0003D4000DE00303ULL, 0x0003D8000DE00308ULL, 0x0003E4000EA00300ULL,
    0x0003E8000EA00301ULL, 0x0003EC000EA00302ULL, 0x0003F0000EA00308ULL,
    0x0003F4000F200301ULL, 0x0003FC000F200308ULL, 0x0004000008200304ULL,
    0x000404000C200304ULL, 0x0004080008200306ULL, 0x00040C000C200306ULL,
    0x0004100008200328ULL, 0x000414000C200328ULL, 0x0004180008600301ULL,
    0x00041C000C600301ULL, 0x0004200008600302ULL, 0x000424000C600302ULL,
    0x0004280008600307ULL, 0x00042C000C600307ULL, 0x000430000860030CULL,
    0x000434000C60030CULL, 0x000438000880030CULL, 0x00043C000C80030CULL,
    0x0004480008A00304ULL, 0x00044C000CA00304ULL, 0x0004500008A00306ULL,
    0x000454000CA00306ULL, 0x0004580008A00307ULL, 0x00045C000CA00307ULL,
    0x0004600008A00328ULL, 0x000464000CA00328ULL, 0x0004680008A0030CULL,
    0x00046C000CA0030CULL, 0x0004700008E00302ULL, 0x000474000CE00302ULL,
    0x0004780008E00306ULL, 0x00047C000CE00306ULL, 0x0004800008E00307ULL,
    0x000484000CE00307ULL, 0x0004880008E00327ULL, 0x00048C000CE00327ULL,
    0x0004900009000302ULL, 0x000494000D000302ULL, 0x0004A00009200303ULL,
    0x0004A4000D200303ULL, 0x0004A80009200304ULL, 0x0004AC000D200304ULL,
    0x0004B00009200306ULL, 0x0004B4000D200306ULL, 0x0004B80009200328ULL,
    0x0004BC000D200328ULL, 0x0004C00009200307ULL, 0x0004D00009400302ULL,
    0x0004D4000D400302ULL, 0x0004D80009600327ULL, 0x0004DC000D600327ULL,
    0x0004E40009800301ULL, 0x0004E8000D800301ULL, 0x0004EC0009800327ULL,
    0x0004F0000D800327ULL, 0x0004F4000980030CULL, 0x0004F8000D80030CULL,
    0x00050C0009C00301ULL, 0x000510000DC00301ULL, 0x0005140009C00327ULL,
    0x000518000DC00327ULL, 0x00051C0009C0030CULL, 0x000520000DC0030CULL,
    0x0005300009E00304ULL, 0x000534000DE00304ULL, 0x0005380009E00306ULL,
    0x00053C000DE00306ULL, 0x0005400009E0030BULL, 0x000544000DE0030BULL,
    0x000550000A400301ULL, 0x000554000E400301ULL, 0x000558000A400327ULL,
    0x00055C000E400327ULL, 0x000560000A40030CULL, 0x000564000E40030CULL,
    0x000568000A600301ULL, 0x00056C000E600301ULL, 0x000570000A600302ULL,
    0x000574000E600302ULL, 0x000578000A600327ULL, 0x00057C000E600327ULL,
    0x000580000A60030CULL, 0x000584000E60030CULL, 0x000588000A800327ULL,
    0x00058C000E800327ULL, 0x000590000A80030CULL, 0x000594000E80030CULL,
    0x0005A0000AA00303ULL, 0x0005A4000EA00303ULL, 0x0005A8000AA00304ULL,
    0x0005AC000EA00304ULL, 0x0005B0000AA00306ULL, 0x0005B4000EA00306ULL,
    0x0005B8000AA0030AULL, 0x0005BC000EA0030AULL, 0x0005C0000AA0030BULL,
    0x0005C4000EA0030BULL, 0x0005C8000AA00328ULL, 0x0005CC000EA00328ULL,
    0x0005D0000AE00302ULL, 0x0005D4000EE00302ULL, 0x0005D8000B200302ULL,
    0x0005DC000F200302ULL, 0x0005E0000B200308ULL, 0x0005E4000B400301ULL,
    0x0005E8000F400301ULL, 0x0005EC000B400307ULL, 0x0005F0000F400307ULL,
    0x0005F4000B40030CULL, 0x0005F8000F40030CULL, 0x0006800009E0031BULL,
    0x000684000DE0031BULL, 0x0006BC000AA0031BULL, 0x0006C0000EA0031BULL,
    0x000734000820030CULL, 0x000738000C20030CULL, 0x00073C000920030CULL,
    0x000740000D20030CULL, 0x0007440009E0030CULL, 0x000748000DE0030CULL,
    0x00074C000AA0030CULL, 0x000750000EA0030CULL, 0x000754001B800304ULL,
    0x000758001F800304ULL, 0x00075C001B800301ULL, 0x000760001F800301ULL,
    0x000764001B80030CULL, 0x000768001F80030CULL, 0x00076C001B800300ULL,
    0x000770001F800300ULL, 0x0007780018800304ULL, 0x00077C001C800304ULL,
    0x0007800044C00304ULL, 0x0007840044E00304ULL, 0x0007880018C00304ULL,
    0x00078C001CC00304ULL, 0x0007980008E0030CULL, 0x00079C000CE0030CULL,
    0x0007A0000960030CULL, 0x0007A4000D60030CULL, 0x0007A80009E00328ULL,
    0x0007AC000DE00328ULL, 0x0007B0003D400304ULL, 0x0007B4003D600304ULL,
    0x0007B80036E0030CULL, 0x0007BC005240030CULL, 0x0007C0000D40030CULL,
    0x0007D00008E00301ULL, 0x0007D4000CE00301ULL, 0x0007E00009C00300ULL,
    0x0007E4000DC00300ULL, 0x0007E80018A00301ULL, 0x0007EC001CA00301ULL,
    0x0007F00018C00301ULL, 0x0007F4001CC00301ULL, 0x0007F8001B000301ULL,
    0x0007FC001F000301ULL, 0x000800000820030FULL, 0x000804000C20030FULL,
    0x0008080008200311ULL, 0x00080C000C200311ULL, 0x0008100008A0030FULL,
    0x000814000CA0030FULL, 0x0008180008A00311ULL, 0x00081C000CA00311ULL,
    0x000820000920030FULL, 0x000824000D20030FULL, 0x0008280009200311ULL,
    0x00082C000D200311ULL, 0x0008300009E0030FULL, 0x000834000DE0030FULL,
    0x0008380009E00311ULL, 0x00083C000DE00311ULL, 0x000840000A40030FULL,
    0x000844000E40030FULL, 0x000848000A400311ULL, 0x00084C000E400311ULL,
    0x000850000AA0030FULL, 0x000854000EA0030FULL, 0x000858000AA00311ULL,
    0x00085C000EA00311ULL, 0x000860000A600326ULL, 0x000864000E600326ULL,
    0x000868000A800326ULL, 0x00086C000E800326ULL, 0x000878000900030CULL,
    0x00087C000D00030CULL, 0x0008980008200307ULL, 0x00089C000C200307ULL,
    0x0008A00008A00327ULL, 0x0008A4000CA00327ULL, 0x0008A8001AC00304ULL,
    0x0008AC001EC00304ULL, 0x0008B0001AA00304ULL, 0x0008B4001EA00304ULL,
    0x0008B80009E00307ULL, 0x0008BC000DE00307ULL, 0x0008C00045C00304ULL,
    0x0008C40045E00304ULL, 0x0008C8000B200304ULL, 0x0008CC000F200304ULL,
    0x000E140015000301ULL, 0x000E180072200301ULL, 0x000E200072A00301ULL,
    0x000E240072E00301ULL, 0x000E280073200301ULL, 0x000E300073E00301ULL,
    0x000E380074A00301ULL, 0x000E3C0075200301ULL, 0x000E400079400301ULL,
    0x000EA80073200308ULL, 0x000EAC0074A00308ULL, 0x000EB00076200301ULL,
    0x000EB40076A00301ULL, 0x000EB80076E00301ULL, 0x000EBC0077200301ULL,
    0x000EC00079600301ULL, 0x000F280077200308ULL, 0x000F2C0078A00308ULL,
    0x000F300077E00301ULL, 0x000F340078A00301ULL, 0x000F380079200301ULL,
    0x000F4C007A400301ULL, 0x000F50007A400308ULL, 0x0010000082A00300ULL,
    0x0010040082A00308ULL, 0x00100C0082600301ULL, 0x00101C0080C00308ULL,
    0x0010300083400301ULL, 0x0010340083000300ULL, 0x0010380084600306ULL,
    0x0010640083000306ULL, 0x0010E40087000306ULL, 0x0011400086A00300ULL,
    0x0011440086A00308ULL, 0x00114C0086600301ULL, 0x00115C008AC00308ULL,
    0x0011700087400301ULL, 0x0011740087000300ULL, 0x0011780088600306ULL,
    0x0011D8008E80030FULL, 0x0011DC008EA0030FULL, 0x0013040082C00306ULL,
    0x0013080086C00306ULL, 0x0013400082000306ULL, 0x0013440086000306ULL,
    0x0013480082000308ULL, 0x00134C0086000308ULL, 0x0013580082A00306ULL,
    0x00135C0086A00306ULL, 0x001368009B000308ULL, 0x00136C009B200308ULL,
    0x0013700082C00308ULL, 0x0013740086C00308ULL, 0x0013780082E00308ULL,
    0x00137C0086E00308ULL, 0x0013880083000304ULL, 0x00138C0087000304ULL,
    0x0013900083000308ULL, 0x0013940087000308ULL, 0x0013980083C00308ULL,
    0x00139C0087C00308ULL, 0x0013A8009D000308ULL, 0x0013AC009D200308ULL,
    0x0013B00085A00308ULL, 0x0013B40089A00308ULL, 0x0013B80084600304ULL,
    0x0013BC0088600304ULL, 0x0013C00084600308ULL, 0x0013C40088600308ULL,
    0x0013C8008460030BULL, 0x0013CC008860030BULL, 0x0013D00084E00308ULL,
    0x0013D40088E00308ULL, 0x0013E00085600308ULL, 0x0013E40089600308ULL,
    0x00188800C4E00653ULL, 0x00188C00C4E00654ULL, 0x00189000C9000654ULL,
    0x00189400C4E00655ULL, 0x00189800C9400654ULL, 0x001B0000DAA00654ULL,
    0x001B0800D8200654ULL, 0x001B4C00DA400654ULL, 0x0024A4012500093CULL,
    0x0024C4012600093CULL, 0x0024D0012660093CULL, 0x00272C0138E009BEULL,
    0x0027300138E009D7ULL, 0x002D200168E00B56ULL, 0x002D2C0168E00B3EULL,
    0x002D300168E00B57ULL, 0x002E500172400BD7ULL, 0x002F280178C00BBEULL,
    0x002F2C0178E00BBEULL, 0x002F300178C00BD7ULL, 0x0031200188C00C56ULL,
    0x0033000197E00CD5ULL, 0x00331C0198C00CD5ULL, 0x0033200198C00CD6ULL,
    0x0033280198C00CC2ULL, 0x00332C0199400CD5ULL, 0x00352801A8C00D3EULL,
    0x00352C01A8E00D3EULL, 0x00353001A8C00D57ULL, 0x00376801BB200DCAULL,
    0x00377001BB200DCFULL, 0x00377401BB800DCAULL, 0x00377801BB200DDFULL,
    0x0040980204A0102EULL, 0x006C180360A01B35ULL, 0x006C200360E01B35ULL,
    0x006C280361201B35ULL, 0x006C300361601B35ULL, 0x006C380361A01B35ULL,
    0x006C480362201B35ULL, 0x006CEC0367401B35ULL, 0x006CF40367801B35ULL,
    0x006D000367C01B35ULL, 0x006D040367E01B35ULL, 0x006D0C0368401B35ULL,
    0x0078000008200325ULL, 0x007804000C200325ULL, 0x0078080008400307ULL,
    0x00780C000C400307ULL, 0x0078100008400323ULL, 0x007814000C400323ULL,
    0x0078180008400331ULL, 0x00781C000C400331ULL, 0x0078200018E00301ULL,
    0x007824001CE00301ULL, 0x0078280008800307ULL, 0x00782C000C800307ULL,
    0x0078300008800323ULL, 0x007834000C800323ULL, 0x0078380008800331ULL,
    0x00783C000C800331ULL, 0x0078400008800327ULL, 0x007844000C800327ULL,
    0x007848000880032DULL, 0x00784C000C80032DULL, 0x0078500022400300ULL,
    0x0078540022600300ULL, 0x0078580022400301ULL, 0x00785C0022600301ULL,
    0x0078600008A0032DULL, 0x007864000CA0032DULL, 0x0078680008A00330ULL,
    0x00786C000CA00330ULL, 0x0078700045000306ULL, 0x0078740045200306ULL,
    0x0078780008C00307ULL, 0x00787C000CC00307ULL, 0x0078800008E00304ULL,
    0x007884000CE00304ULL, 0x0078880009000307ULL, 0x00788C000D000307ULL,
    0x0078900009000323ULL, 0x007894000D000323ULL, 0x0078980009000308ULL,
    0x00789C000D000308ULL, 0x0078A00009000327ULL, 0x0078A4000D000327ULL,
    0x0078A8000900032EULL, 0x0078AC000D00032EULL, 0x0078B00009200330ULL,
    0x0078B4000D200330ULL, 0x0078B80019E00301ULL, 0x0078BC001DE00301ULL,
    0x0078C00009600301ULL, 0x0078C4000D600301ULL, 0x0078C80009600323ULL,
    0x0078CC000D600323ULL, 0x0078D00009600331ULL, 0x0078D4000D600331ULL,
    0x0078D80009800323ULL, 0x0078DC000D800323ULL, 0x0078E003C6C00304ULL,
    0x0078E403C6E00304ULL, 0x0078E80009800331ULL, 0x0078EC000D800331ULL,
    0x0078F0000980032DULL, 0x0078F4000D80032DULL, 0x0078F80009A00301ULL,
    0x0078FC000DA00301ULL, 0x0079000009A00307ULL, 0x007904000DA00307ULL,
    0x0079080009A00323ULL, 0x00790C000DA00323ULL, 0x0079100009C00307ULL,
    0x007914000DC00307ULL, 0x0079180009C00323ULL, 0x00791C000DC00323ULL,
    0x0079200009C00331ULL, 0x007924000DC00331ULL, 0x0079280009C0032DULL,
    0x00792C000DC0032DULL, 0x007930001AA00301ULL, 0x007934001EA00301ULL,
    0x007938001AA00308ULL, 0x00793C001EA00308ULL, 0x0079400029800300ULL,
    0x0079440029A00300ULL, 0x0079480029800301ULL, 0x00794C0029A00301ULL,
    0x007950000A000301ULL, 0x007954000E000301ULL, 0x007958000A000307ULL,
    0x00795C000E000307ULL, 0x007960000A400307ULL, 0x007964000E400307ULL,
    0x007968000A400323ULL, 0x00796C000E400323ULL, 0x00797003CB400304ULL,
    0x00797403CB600304ULL, 0x007978000A400331ULL, 0x00797C000E400331ULL,
    0x007980000A600307ULL, 0x007984000E600307ULL, 0x007988000A600323ULL,
    0x00798C000E600323ULL, 0x007990002B400307ULL, 0x007994002B600307ULL,
    0x007998002C000307ULL, 0x00799C002C200307ULL, 0x0079A003CC400307ULL,
    0x0079A403CC600307ULL, 0x0079A8000A800307ULL, 0x0079AC000E800307ULL,
    0x0079B0000A800323ULL, 0x0079B4000E800323ULL, 0x0079B8000A800331ULL,
    0x0079BC000E800331ULL, 0x0079C0000A80032DULL, 0x0079C4000E80032DULL,
    0x0079C8000AA00324ULL, 0x0079CC000EA00324ULL, 0x0079D0000AA00330ULL,
    0x0079D4000EA00330ULL, 0x0079D8000AA0032DULL, 0x0079DC000EA0032DULL,
    0x0079E0002D000301ULL, 0x0079E4002D200301ULL, 0x0079E8002D400308ULL,
    0x0079EC002D600308ULL, 0x0079F0000AC00303ULL, 0x0079F4000EC00303ULL,
    0x0079F8000AC00323ULL, 0x0079FC000EC00323ULL, 0x007A00000AE00300ULL,
    0x007A04000EE00300ULL, 0x007A08000AE00301ULL, 0x007A0C000EE00301ULL,
    0x007A10000AE00308ULL, 0x007A14000EE00308ULL, 0x007A18000AE00307ULL,
    0x007A1C000EE00307ULL, 0x007A20000AE00323ULL, 0x007A24000EE00323ULL,
    0x007A28000B000307ULL, 0x007A2C000F000307ULL, 0x007A30000B000308ULL,
    0x007A34000F000308ULL, 0x007A38000B200307ULL, 0x007A3C000F200307ULL,
    0x007A40000B400302ULL, 0x007A44000F400302ULL, 0x007A48000B400323ULL,
    0x007A4C000F400323ULL, 0x007A50000B400331ULL, 0x007A54000F400331ULL,
    0x007A58000D000331ULL, 0x007A5C000E800308ULL, 0x007A60000EE0030AULL,
    0x007A64000F20030AULL, 0x007A6C002FE00307ULL, 0x007A800008200323ULL,
    0x007A84000C200323ULL, 0x007A880008200309ULL, 0x007A8C000C200309ULL,
    0x007A900018400301ULL, 0x007A94001C400301ULL, 0x007A980018400300ULL,
    0x007A9C001C400300ULL, 0x007AA00018400309ULL, 0x007AA4001C400309ULL,
    0x007AA80018400303ULL, 0x007AAC001C400303ULL, 0x007AB003D4000302ULL,
    0x007AB403D4200302ULL, 0x007AB80020400301ULL, 0x007ABC0020600301ULL,
    0x007AC00020400300ULL, 0x007AC40020600300ULL, 0x007AC80020400309ULL,
    0x007ACC0020600309ULL, 0x007AD00020400303ULL, 0x007AD40020600303ULL,
    0x007AD803D4000306ULL, 0x007ADC03D4200306ULL, 0x007AE00008A00323ULL,
    0x007AE4000CA00323ULL, 0x007AE80008A00309ULL, 0x007AEC000CA00309ULL,
    0x007AF00008A00303ULL, 0x007AF4000CA00303ULL, 0x007AF80019400301ULL,
    0x007AFC001D400301ULL, 0x007B000019400300ULL, 0x007B04001D400300ULL,
    0x007B080019400309ULL, 0x007B0C001D400309ULL, 0x007B100019400303ULL,
    0x007B14001D400303ULL, 0x007B1803D7000302ULL, 0x007B1C03D7200302ULL,
    0x007B200009200309ULL, 0x007B24000D200309ULL, 0x007B280009200323ULL,
    0x007B2C000D200323ULL, 0x007B300009E00323ULL, 0x007B34000DE00323ULL,
    0x007B380009E00309ULL, 0x007B3C000DE00309ULL, 0x007B40001A800301ULL,
    0x007B44001E800301ULL, 0x007B48001A800300ULL, 0x007B4C001E800300ULL,
    0x007B50001A800309ULL, 0x007B54001E800309ULL, 0x007B58001A800303ULL,
    0x007B5C001E800303ULL, 0x007B6003D9800302ULL, 0x007B6403D9A00302ULL,
    0x007B680034000301ULL, 0x007B6C0034200301ULL, 0x007B700034000300ULL,
    0x007B740034200300ULL, 0x007B780034000309ULL, 0x007B7C0034200309ULL,
    0x007B800034000303ULL, 0x007B840034200303ULL, 0x007B880034000323ULL,
    0x007B8C0034200323ULL, 0x007B90000AA00323ULL, 0x007B94000EA00323ULL,
    0x007B98000AA00309ULL, 0x007B9C000EA00309ULL, 0x007BA00035E00301ULL,
    0x007BA40036000301ULL, 0x007BA80035E00300ULL, 0x007BAC0036000300ULL,
    0x007BB00035E00309ULL, 0x007BB40036000309ULL, 0x007BB80035E00303ULL,
    0x007BBC0036000303ULL, 0x007BC00035E00323ULL, 0x007BC40036000323ULL,
    0x007BC8000B200300ULL, 0x007BCC000F200300ULL, 0x007BD0000B200323ULL,
    0x007BD4000F200323ULL, 0x007BD8000B200309ULL, 0x007BDC000F200309ULL,
    0x007BE0000B200303ULL, 0x007BE4000F200303ULL, 0x007C000076200313ULL,
    0x007C040076200314ULL, 0x007C0803E0000300ULL, 0x007C0C03E0200300ULL,
    0x007C1003E0000301ULL, 0x007C1403E0200301ULL, 0x007C1803E0000342ULL,
    0x007C1C03E0200342ULL, 0x007C200072200313ULL, 0x007C240072200314ULL,
    0x007C2803E1000300ULL, 0x007C2C03E1200300ULL, 0x007C3003E1000301ULL,
    0x007C3403E1200301ULL, 0x007C3803E1000342ULL, 0x007C3C03E1200342ULL,
    0x007C400076A00313ULL, 0x007C440076A00314ULL, 0x007C4803E2000300ULL,
    0x007C4C03E2200300ULL, 0x007C5003E2000301ULL, 0x007C5403E2200301ULL,
    0x007C600072A00313ULL, 0x007C640072A00314ULL, 0x007C6803E3000300ULL,
    0x007C6C03E3200300ULL, 0x007C7003E3000301ULL, 0x007C7403E3200301ULL,
    0x007C800076E00313ULL, 0x007C840076E00314ULL, 0x007C8803E4000300ULL,
    0x007C8C03E4200300ULL, 0x007C9003E4000301ULL, 0x007C9403E4200301ULL,
    0x007C9803E4000342ULL, 0x007C9C03E4200342ULL, 0x007CA00072E00313ULL,
    0x007CA40072E00314ULL, 0x007CA803E5000300ULL, 0x007CAC03E5200300ULL,
    0x007CB003E5000301ULL, 0x007CB403E5200301ULL, 0x007CB803E5000342ULL,
    0x007CBC03E5200342ULL, 0x007CC00077200313ULL, 0x007CC40077200314ULL,
    0x007CC803E6000300ULL, 0x007CCC03E6200300ULL, 0x007CD003E6000301ULL,
    0x007CD403E6200301ULL, 0x007CD803E6000342ULL, 0x007CDC03E6200342ULL,
    0x007CE00073200313ULL, 0x007CE40073200314ULL, 0x007CE803E7000300ULL,
    0x007CEC03E7200300ULL, 0x007CF003E7000301ULL, 0x007CF403E7200301ULL,
    0x007CF803E7000342ULL, 0x007CFC03E7200342ULL, 0x007D000077E00313ULL,
    0x007D040077E00314ULL, 0x007D0803E8000300ULL, 0x007D0C03E8200300ULL,
    0x007D1003E8000301ULL, 0x007D1403E8200301ULL, 0x007D200073E00313ULL,
    0x007D240073E00314ULL, 0x007D2803E9000300ULL, 0x007D2C03E9200300ULL,
    0x007D3003E9000301ULL, 0x007D3403E9200301ULL, 0x007D400078A00313ULL,
    0x007D440078A00314ULL, 0x007D4803EA000300ULL, 0x007D4C03EA200300ULL,
    0x007D5003EA000301ULL, 0x007D5403EA200301ULL, 0x007D5803EA000342ULL,
    0x007D5C03EA200342ULL, 0x007D640074A00314ULL, 0x007D6C03EB200300ULL,
    0x007D7403EB200301ULL, 0x007D7C03EB200342ULL, 0x007D800079200313ULL,
    0x007D840079200314ULL, 0x007D8803EC000300ULL, 0x007D8C03EC200300ULL,
    0x007D9003EC000301ULL, 0x007D9403EC200301ULL, 0x007D9803EC000342ULL,
    0x007D9C03EC200342ULL, 0x007DA00075200313ULL, 0x007DA40075200314ULL,
    0x007DA803ED000300ULL, 0x007DAC03ED200300ULL, 0x007DB003ED000301ULL,
    0x007DB403ED200301ULL, 0x007DB803ED000342ULL, 0x007DBC03ED200342ULL,
    0x007DC00076200300ULL, 0x007DC80076A00300ULL, 0x007DD00076E00300ULL,
    0x007DD80077200300ULL, 0x007DE00077E00300ULL, 0x007DE80078A00300ULL,
    0x007DF00079200300ULL, 0x007E0003E0000345ULL, 0x007E0403E0200345ULL,
    0x007E0803E0400345ULL, 0x007E0C03E0600345ULL, 0x007E1003E0800345ULL,
    0x007E1403E0A00345ULL, 0x007E1803E0C00345ULL, 0x007E1C03E0E00345ULL,
    0x007E2003E1000345ULL, 0x007E2403E1200345ULL, 0x007E2803E1400345ULL,
    0x007E2C03E1600345ULL, 0x007E3003E1800345ULL, 0x007E3403E1A00345ULL,
    0x007E3803E1C00345ULL, 0x007E3C03E1E00345ULL, 0x007E4003E4000345ULL,
    0x007E4403E4200345ULL, 0x007E4803E4400345ULL, 0x007E4C03E4600345ULL,
    0x007E5003E4800345ULL, 0x007E5403E4A00345ULL, 0x007E5803E4C00345ULL,
    0x007E5C03E4E00345ULL, 0x007E6003E5000345ULL, 0x007E6403E5200345ULL,
    0x007E6803E5400345ULL, 0x007E6C03E5600345ULL, 0x007E7003E5800345ULL,
    0x007E7403E5A00345ULL, 0x007E7803E5C00345ULL, 0x007E7C03E5E00345ULL,
    0x007E8003EC000345ULL, 0x007E8403EC200345ULL, 0x007E8803EC400345ULL,
    0x007E8C03EC600345ULL, 0x007E9003EC800345ULL, 0x007E9403ECA00345ULL,
    0x007E9803ECC00345ULL, 0x007E9C03ECE00345ULL, 0x007EA003ED000345ULL,
    0x007EA403ED200345ULL, 0x007EA803ED400345ULL, 0x007EAC03ED600345ULL,
    0x007EB003ED800345ULL, 0x007EB403EDA00345ULL, 0x007EB803EDC00345ULL,
    0x007EBC03EDE00345ULL, 0x007EC00076200306ULL, 0x007EC40076200304ULL,
    0x007EC803EE000345ULL, 0x007ECC0076200345ULL, 0x007ED00075800345ULL,
    0x007ED80076200342ULL, 0x007EDC03F6C00345ULL, 0x007EE00072200306ULL,
    0x007EE40072200304ULL, 0x007EE80072200300ULL, 0x007EF00072200345ULL,
    0x007F040015000342ULL, 0x007F0803EE800345ULL, 0x007F0C0076E00345ULL,
    0x007F100075C00345ULL, 0x007F180076E00342ULL, 0x007F1C03F8C00345ULL,
    0x007F200072A00300ULL, 0x007F280072E00300ULL, 0x007F300072E00345ULL,
    0x007F3403F7E00300ULL, 0x007F3803F7E00301ULL, 0x007F3C03F7E00342ULL,
    0x007F400077200306ULL, 0x007F440077200304ULL, 0x007F480079400300ULL,
    0x007F580077200342ULL, 0x007F5C0079400342ULL, 0x007F600073200306ULL,
    0x007F640073200304ULL, 0x007F680073200300ULL, 0x007F7403FFC00300ULL,
    0x007F7803FFC00301ULL, 0x007F7C03FFC00342ULL, 0x007F800078A00306ULL,
    0x007F840078A00304ULL, 0x007F880079600300ULL, 0x007F900078200313ULL,
    0x007F940078200314ULL, 0x007F980078A00342ULL, 0x007F9C0079600342ULL,
    0x007FA00074A00306ULL, 0x007FA40074A00304ULL, 0x007FA80074A00300ULL,
    0x007FB00074200314ULL, 0x007FB40015000300ULL, 0x007FC803EF800345ULL,
    0x007FCC0079200345ULL, 0x007FD00079C00345ULL, 0x007FD80079200342ULL,
    0x007FDC03FEC00345ULL, 0x007FE00073E00300ULL, 0x007FE80075200300ULL,
    0x007FF00075200345ULL, 0x0086680432000338ULL, 0x00866C0432400338ULL,
    0x0086B80432800338ULL, 0x008734043A000338ULL, 0x008738043A800338ULL,
    0x00873C043A400338ULL, 0x0088100440600338ULL, 0x0088240441000338ULL,
    0x0088300441600338ULL, 0x0088900444600338ULL, 0x0088980444A00338ULL,
    0x0089040447800338ULL, 0x0089100448600338ULL, 0x00891C0448A00338ULL,
    0x0089240449000338ULL, 0x0089800007A00338ULL, 0x008988044C200338ULL,
    0x0089B40449A00338ULL, 0x0089B80007800338ULL, 0x0089BC0007C00338ULL,
    0x0089C0044C800338ULL, 0x0089C4044CA00338ULL, 0x0089D0044E400338ULL,
    0x0089D4044E600338ULL, 0x0089E0044EC00338ULL, 0x0089E4044EE00338ULL,
    0x008A00044F400338ULL, 0x008A04044F600338ULL, 0x008A100450400338ULL,
    0x008A140450600338ULL, 0x008A200450C00338ULL, 0x008A240450E00338ULL,
    0x008AB00454400338ULL, 0x008AB40455000338ULL, 0x008AB80455200338ULL,
    0x008ABC0455600338ULL, 0x008B80044F800338ULL, 0x008B84044FA00338ULL,
    0x008B880452200338ULL, 0x008B8C0452400338ULL, 0x008BA80456400338ULL,
    0x008BAC0456600338ULL, 0x008BB00456800338ULL, 0x008BB40456A00338ULL,
    0x00C1300609603099ULL, 0x00C1380609A03099ULL, 0x00C1400609E03099ULL,
    0x00C148060A203099ULL, 0x00C150060A603099ULL, 0x00C158060AA03099ULL,
    0x00C160060AE03099ULL, 0x00C168060B203099ULL, 0x00C170060B603099ULL,
    0x00C178060BA03099ULL, 0x00C180060BE03099ULL, 0x00C188060C203099ULL,
    0x00C194060C803099ULL, 0x00C19C060CC03099ULL, 0x00C1A4060D003099ULL,
    0x00C1C0060DE03099ULL, 0x00C1C4060DE0309AULL, 0x00C1CC060E403099ULL,
    0x00C1D0060E40309AULL, 0x00C1D8060EA03099ULL, 0x00C1DC060EA0309AULL,
    0x00C1E4060F003099ULL, 0x00C1E8060F00309AULL, 0x00C1F0060F603099ULL,
    0x00C1F4060F60309AULL, 0x00C2500608C03099ULL, 0x00C2780613A03099ULL,
    0x00C2B00615603099ULL, 0x00C2B80615A03099ULL, 0x00C2C00615E03099ULL,
    0x00C2C80616203099ULL, 0x00C2D00616603099ULL, 0x00C2D80616A03099ULL,
    0x00C2E00616E03099ULL, 0x00C2E80617203099ULL, 0x00C2F00617603099ULL,
    0x00C2F80617A03099ULL, 0x00C3000617E03099ULL, 0x00C3080618203099ULL,
    0x00C3140618803099ULL, 0x00C31C0618C03099ULL, 0x00C3240619003099ULL,
    0x00C3400619E03099ULL, 0x00C3440619E0309AULL, 0x00C34C061A403099ULL,
    0x00C350061A40309AULL, 0x00C358061AA03099ULL, 0x00C35C061AA0309AULL,
    0x00C364061B003099ULL, 0x00C368061B00309AULL, 0x00C370061B603099ULL,
    0x00C374061B60309AULL, 0x00C3D00614C03099ULL, 0x00C3DC061DE03099ULL,
    0x00C3E0061E003099ULL, 0x00C3E4061E203099ULL, 0x00C3E8061E403099ULL,
    0x00C3F8061FA03099ULL, 0x04172420BA400307ULL, 0x04179020BB400307ULL,
    0x04426822132110BAULL, 0x04427022136110BAULL, 0x0442AC2214A110BAULL,
    0x0444B82226211127ULL, 0x0444BC2226411127ULL, 0x044D2C2268E1133EULL,
    0x044D302268E11357ULL, 0x044E0C22704113C9ULL, 0x044E1422708113BBULL,
    0x044E3822716113C2ULL, 0x044E4422720113C9ULL, 0x044F1422784113C2ULL,
    0x044F1C22784113B8ULL, 0x044F2022784113C9ULL, 0x0452EC22972114BAULL,
    0x0452F022972114B0ULL, 0x0452F822972114BDULL, 0x0456E822B70115AFULL,
    0x0456EC22B72115AFULL, 0x0464E02326A11930ULL, 0x0584842C23C1611EULL,
    0x0584882C23C16129ULL, 0x05848C2C23C1611FULL, 0x0584902C2521611FULL,
    0x0584942C23C16120ULL, 0x0584982C2421611FULL, 0x05849C2C2441611FULL,
    0x0584A02C24216120ULL, 0x05B5A02DACE16D67ULL, 0x05B5A42DAC616D67ULL,
    0x05B5A82DAD216D67ULL,
};

/* The characters of class 0 that can come together with the character
 * before them, as ranges: the second of a pair, as U+0B3E, the vowels and
 * the last consonants of Hangul, and each character whose parts begin with
 * such a character. A name needs nfkc_moves only when a character after
 * its first one is here or has a class. */
/* 96 characters in 34 ranges, by tools/nfkc.py and SBCL 2.6.10 */
static const uint32_t nfkc_joins[][2] = {
    { 0x9BE, 0x9BE }, { 0x9D7, 0x9D7 }, { 0xB3E, 0xB3E }, { 0xB56, 0xB57 },
    { 0xBBE, 0xBBE }, { 0xBD7, 0xBD7 }, { 0xCC2, 0xCC2 }, { 0xCD5, 0xCD6 },
    { 0xD3E, 0xD3E }, { 0xD57, 0xD57 }, { 0xDCF, 0xDCF }, { 0xDDF, 0xDDF },
    { 0xF73, 0xF73 }, { 0xF75, 0xF75 }, { 0xF81, 0xF81 }, { 0x102E, 0x102E },
    { 0x1161, 0x1175 }, { 0x11A8, 0x11C2 }, { 0x1B35, 0x1B35 }, { 0x11127, 0x11127 },
    { 0x1133E, 0x1133E }, { 0x11357, 0x11357 }, { 0x113B8, 0x113B8 }, { 0x113BB, 0x113BB },
    { 0x113C2, 0x113C2 }, { 0x113C5, 0x113C5 }, { 0x113C7, 0x113C9 }, { 0x114B0, 0x114B0 },
    { 0x114BA, 0x114BA }, { 0x114BD, 0x114BD }, { 0x115AF, 0x115AF }, { 0x11930, 0x11930 },
    { 0x1611E, 0x16129 }, { 0x16D67, 0x16D68 },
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

/* Whether c beyond ASCII has a case, by cased_letters: SBCL counts such a
 * letter as a number marker (issue #734). The letters of ASCII have their
 * own two cases in as_sbcl_counts, so this answers for the rest. */
static int cased_letter(uint32_t c)
{
    return c > 0x7f && in_ranges(cased_letters, sizeof cased_letters / sizeof cased_letters[0], c);
}

static int joins_under_nfkc(uint32_t c)
{
    return in_ranges(nfkc_joins, sizeof nfkc_joins / sizeof nfkc_joins[0], c);
}

/* The class of combining of c, by nfkc_classes. No character below U+0300
 * has one. */
static unsigned nfkc_class(uint32_t c)
{
    uint64_t low = 0, high = sizeof nfkc_classes / sizeof nfkc_classes[0];

    if (c < 0x300)
        return 0;
    while (low < high) { /* the first run that begins after c */
        uint64_t middle = low + (high - low) / 2;

        if (nfkc_classes[middle] >> 14 <= c)
            low = middle + 1;
        else
            high = middle;
    }
    if (!low)
        return 0;
    uint32_t run = nfkc_classes[low - 1];
    return c - (run >> 14) <= ((run >> 8) & 63) ? run & 255 : 0;
}

/* The pair that makes c, from nfkc_pairs, or 0 when no pair makes it. */
static uint64_t nfkc_pair(uint32_t c)
{
    uint64_t low = 0, high = sizeof nfkc_pairs / sizeof nfkc_pairs[0];

    while (low < high) {
        uint64_t middle = low + (high - low) / 2;
        uint32_t made = (uint32_t)(nfkc_pairs[middle] >> 42);

        if (made < c)
            low = middle + 1;
        else if (made > c)
            high = middle;
        else
            return nfkc_pairs[middle];
    }
    return 0;
}

/* The one character that SBCL makes of first and second, or 0 (its
 * PRIMARY-COMPOSITION). */
static uint32_t nfkc_join(uint32_t first, uint32_t second)
{
    if (first >= 0x1100 && first <= 0x1112 && second >= 0x1161 && second <= 0x1175)
        return 0xac00 + (first - 0x1100) * 588 + (second - 0x1161) * 28;
    if (first >= 0xac00 && first <= 0xd7a3 && (first - 0xac00) % 28 == 0 && second >= 0x11a8 && second <= 0x11c2)
        return first + second - 0x11a7;
    for (uint64_t i = 0; i < sizeof nfkc_pairs / sizeof nfkc_pairs[0]; i++)
        if (((nfkc_pairs[i] >> 21) & 0x1fffff) == first && (nfkc_pairs[i] & 0x1fffff) == second)
            return (uint32_t)(nfkc_pairs[i] >> 42);
    return 0;
}

/* Put the parts of c after the n parts that are there, as SBCL's
 * DECOMPOSE-STRING does: each pair and each syllable of Hangul is taken
 * apart, and a part that has a class goes after the last part before it
 * whose class is the same or lower. 0 when the room is not enough. */
static int nfkc_part(uint32_t c, uint32_t *parts, unsigned *n, unsigned room)
{
    if (c >= 0xac00 && c <= 0xd7a3) {
        uint32_t s = c - 0xac00;

        return nfkc_part(0x1100 + s / 588, parts, n, room) && nfkc_part(0x1161 + s % 588 / 28, parts, n, room) &&
               (s % 28 == 0 || nfkc_part(0x11a7 + s % 28, parts, n, room));
    }
    uint64_t pair = nfkc_pair(c);
    if (pair)
        return nfkc_part((uint32_t)(pair >> 21) & 0x1fffff, parts, n, room) &&
               nfkc_part((uint32_t)pair & 0x1fffff, parts, n, room);
    if (*n == room)
        return 0;
    unsigned class = nfkc_class(c), at = *n;
    if (class)
        while (at > 0 && nfkc_class(parts[at - 1]) > class)
            at--;
    for (unsigned i = *n; i > at; i--)
        parts[i] = parts[i - 1];
    parts[at] = c;
    (*n)++;
    return 1;
}

/* Whether NFKC changes a piece of a name that begins at a character which
 * comes together with nothing before it: the parts are put together again
 * as SBCL's CANONICALLY-COMPOSE does, and held against the piece. A part
 * comes together with the last part of class 0 before it, when no part
 * between them has its class or a higher one. A piece of more than 64
 * parts gets bars without that work: it reads back all the same. */
static int nfkc_piece_moves(const uint32_t *s, uint64_t length)
{
    uint32_t parts[64];
    unsigned n = 0, i = 0;

    for (uint64_t k = 0; k < length; k++)
        if (!nfkc_part(s[k], parts, &n, sizeof parts / sizeof parts[0]))
            return 1;
    while (i < n && nfkc_class(parts[i]))
        i++;
    if (i < n) {
        unsigned with = i, kept = i + 1, last = 0;
        int next_to = 1; /* the part before is the one that the others come together with */

        for (i++; i < n; i++) {
            unsigned class = nfkc_class(parts[i]);

            if (next_to || last < class) {
                uint32_t made = nfkc_join(parts[with], parts[i]);

                if (made) {
                    parts[with] = made;
                    continue;
                }
            }
            if (!class)
                with = kept;
            parts[kept++] = parts[i];
            next_to = !class;
            last = class;
        }
        n = kept;
    }
    if (n != length)
        return 1;
    for (uint64_t k = 0; k < length; k++)
        if (parts[k] != s[k])
            return 1;
    return 0;
}

/* Whether NFKC changes a name of which no character changes alone, as
 * SBCL's NORMALIZED-P says. A name needs the work only when a character
 * after its first one has a class or is in nfkc_joins. The name is cut
 * before each other character: nothing comes together across that place,
 * and no mark changes places across it. */
static int nfkc_moves(const uint32_t *s, uint64_t length)
{
    uint64_t i = 1;

    while (i < length && !nfkc_class(s[i]) && !joins_under_nfkc(s[i]))
        i++;
    if (i == length)
        return 0;
    for (uint64_t start = 0; start < length;) {
        uint64_t end = start + 1;

        while (end < length && (nfkc_class(s[end]) || joins_under_nfkc(s[end])))
            end++;
        if (end - start > 1 && nfkc_piece_moves(s + start, end - start))
            return 1;
        start = end;
    }
    return 0;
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
            changed_by_nfkc(s[i]) ||
            (letters == LISP_UPCASE && s[i] >= 'a' && s[i] <= 'z') ||
            (letters == LISP_DOWNCASE && s[i] >= 'A' && s[i] <= 'Z') ||
            (table != LISP_NIL && !lisp_constituent_under(table, s[i])))
            return 1;
        dots += s[i] == '.';
    }
    return dots == length || lisp_potential_number(s, length, 10) ||
           (base > 10 && lisp_potential_number(s, length, base)) || as_sbcl_counts(s, length, letters, base) ||
           nfkc_moves(s, length);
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
 * letter counts as a number marker: a letter of ASCII, and a letter above
 * U+00FF that cased_letter names, which SBCL counts as well, so that 0Ñ
 * gets bars (issue #734). A character that the table has no word for ends
 * the count with 0: the caller has looked at each such character before.
 * The one exception is a ^ or a _ after a letter that is a digit in a base
 * above 10: SBCL writes bars there, and so does this function.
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
        /* A letter above U+00FF counts whatever the readtable's case: SBCL takes a capital for a marker
           under :UPCASE, and a small one reads back as itself here, where the printer writes none of its own
           case (issue #734, issue #205). */
        int letter = (letters == LISP_UPCASE ? capital : letters == LISP_DOWNCASE ? small : capital || small) ||
                     cased_letter(c);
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

/* Whether x is (UNQUOTE (%STRUCTURE-FROM-PLIST (QUOTE name) (QUASIQUOTE plist))),
 * which is what the reader makes of a #S with a comma in it inside a
 * backquote (backquoted_structure, read.c), and the name and the plist. */
static int structure_in_backquote(lisp x, lisp *name, lisp *plist)
{
    lisp cl = lisp_roots.common_lisp, call, rest;

    if (!list_of_two(x, lisp_roots.unquote, &call) || !lisp_is_cons(call) ||
        lisp_as_cons(call)->car != lisp_symbol_in(cl, "%STRUCTURE-FROM-PLIST", 0))
        return 0;
    rest = lisp_as_cons(call)->cdr; /* ((quote name) (quasiquote plist)) */
    return lisp_is_cons(rest) && list_of_two(lisp_as_cons(rest)->car, lisp_roots.quote, name) && lisp_is_symbol(*name) &&
           lisp_is_cons(lisp_as_cons(rest)->cdr) && lisp_as_cons(lisp_as_cons(rest)->cdr)->cdr == LISP_NIL &&
           list_of_two(lisp_as_cons(lisp_as_cons(rest)->cdr)->car, lisp_roots.quasiquote, plist) &&
           (lisp_is_cons(*plist) || *plist == LISP_NIL);
}

/* Whether x is (UNQUOTE (MAKE-ARRAY (QUOTE dims) :INITIAL-CONTENTS
 * (QUASIQUOTE contents))), which is what the reader makes of a #nA with a
 * comma in it inside a backquote (backquoted_array, read.c). It gives the
 * rank, the count of dimensions, and the contents. */
static int array_in_backquote(lisp x, int64_t *rank, lisp *contents)
{
    lisp cl = lisp_roots.common_lisp, call, rest, dims;

    if (!list_of_two(x, lisp_roots.unquote, &call) || !lisp_is_cons(call) ||
        lisp_as_cons(call)->car != lisp_symbol_in(cl, "MAKE-ARRAY", 1))
        return 0;
    rest = lisp_as_cons(call)->cdr; /* ((quote dims) :initial-contents (quasiquote contents)) */
    if (!lisp_is_cons(rest) || !list_of_two(lisp_as_cons(rest)->car, lisp_roots.quote, &dims) ||
        (!lisp_is_cons(dims) && dims != LISP_NIL))
        return 0;
    rest = lisp_as_cons(rest)->cdr;
    if (!lisp_is_cons(rest) || lisp_as_cons(rest)->car != lisp_symbol_in(lisp_roots.keyword, "INITIAL-CONTENTS", 1) ||
        !lisp_is_cons(lisp_as_cons(rest)->cdr) || lisp_as_cons(lisp_as_cons(rest)->cdr)->cdr != LISP_NIL ||
        !list_of_two(lisp_as_cons(lisp_as_cons(rest)->cdr)->car, lisp_roots.quasiquote, contents))
        return 0;
    for (*rank = 0; lisp_is_cons(dims); dims = lisp_as_cons(dims)->cdr)
        ++*rank;
    return 1;
}

static void print_list(struct printer *p, lisp x)
{
    const struct lisp_cons *c = lisp_as_cons(x);
    lisp items, name, plist;
    int64_t rank;

    if (structure_in_backquote(x, &name, &plist)) {
        put_text(p, "#S("); /* `#S(point :x ,n), as it was written */
        print_object(p, name);
        for (lisp e = plist; lisp_is_cons(e); e = lisp_as_cons(e)->cdr) {
            put_char(p, ' ');
            print_nested(p, lisp_as_cons(e)->car);
        }
        put_char(p, ')');
        return;
    }
    if (array_in_backquote(x, &rank, &items)) {
        put_char(p, '#'); /* `#2A((1 ,n) (3 4)), as it was written */
        put_number(p, (uint64_t)rank, 10);
        put_char(p, 'A');
        print_nested(p, items);
        return;
    }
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

/* Does the type of a condition have a report, its own or one of a type
 * above it? DEFINE-CONDITION (lisp/boot.lisp) leaves the report under
 * %REPORT on the property list of the name, and the parents under
 * %CONDITION. A condition with a report and nothing of its own to say
 * says what the report says, which Lisp runs when the condition is
 * written, not when it is made (%CONDITION-TEXT, issue #302). */
static int condition_has_report(struct printer *p, lisp type, unsigned depth)
{
    lisp known;

    if (!lisp_is_symbol(type) || depth == 16)
        return 0;
    if (property_of(type, lisp_symbol_in(lisp_roots.common_lisp, "%REPORT", 0)) != LISP_NIL)
        return 1;
    if (!p->condition)
        p->condition = lisp_symbol_in(lisp_roots.common_lisp, "%CONDITION", 0);
    known = property_of(type, p->condition);
    for (lisp parents = lisp_is_cons(known) ? lisp_as_cons(known)->car : LISP_NIL; lisp_is_cons(parents);
         parents = lisp_as_cons(parents)->cdr)
        if (condition_has_report(p, lisp_as_cons(parents)->car, depth + 1))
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
/* The address at which an object lies, as %ADDRESS gives it, between a
 * space and a brace: #<... {HEX}>. The printer writes it for what has no
 * name that tells it from another of its kind (issue #260), the way it
 * does for a structure it can ask nobody about (print_structure) and for
 * :IDENTITY (lisp/clos.lisp). The number is another at every boot, so the
 * sessions hold it as {...} and compare everything but the digits
 * (tools/boottest.sh, lisp/host/tests.lisp). The caller writes the '>'. */
static void put_identity(struct printer *p, lisp x)
{
    put_text(p, " {");
    put_number(p, x & ~LISP_TAG_MASK, 16);
    put_char(p, '}');
}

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
        put_identity(p, x); /* no name tells one nameless function from another (issue #260) */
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
    /* For a person a condition with a report and nothing of its own to
     * say runs the report now (issue #302): Lisp makes the text
     * (%CONDITION-TEXT), between two rounds of the printer and not in the
     * middle of one. The condition is noted in a cons of its own, as a
     * restart is, so that the one who asks knows which text to ask for
     * (builtin.c). */
    if (p->ask && !p->escape && c->message == LISP_NIL && condition_has_report(p, c->type, 0) &&
        left_to_lisp(p, p->ask->found ? lisp_cons(x, LISP_NIL) : x))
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
    } else
        put_identity(p, x); /* no name tells one nameless thread, lock or event from another (issue #260) */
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
 * by mistake is put right by typing a form, which the REPL answers in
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
