/* The functions written in C: the ones the rest of the language is built
 * from in lisp/boot.lisp, and the ones that have to reach inside an
 * object. Each takes its arguments where the evaluator left them, argc
 * words at argv on the value stack, and lisp_apply has checked how many
 * there are against the table at the end of this file.
 *
 * None of them holds an object in a C variable across a call back into
 * the evaluator, where the collector may run (eval.c says why). The few
 * that call back, FUNCALL, APPLY, EVAL, LOAD and ERROR with the name of a
 * type, have nothing to hold; whatever maps a function over a list is
 * written in Lisp for that reason. The functions that wait are in
 * thread.c, and hold nothing but their arguments while they do. */
#include "lisp.h"
#include "characters.h"

#define PRIMITIVE(name) static lisp name(unsigned argc __attribute__((unused)), lisp *argv)
#define NIL LISP_NIL
#define T   lisp_roots.t
#define INTEGER(x) \
    do { \
        if (!lisp_is_fixnum(x)) \
            return no_fixnum(x); \
    } while (0)
#define SYMBOL(x) \
    do { \
        if (!lisp_is_symbol(x)) \
            return lisp_wants("a symbol", "SYMBOL", x); \
    } while (0)

/* What stands where an environment is taken: an environment or NIL, and
 * anything else is a TYPE-ERROR. who is the function that a program
 * called, which is not always the primitive. */
static lisp no_environment(const char *who, lisp x)
{
    lisp type = lisp_cons(lisp_symbol_in(lisp_roots.common_lisp, "OR", 1),
                          lisp_cons(lisp_symbol_in(lisp_roots.common_lisp, "NULL", 1),
                                    lisp_cons(lisp_symbol_in(lisp_roots.common_lisp, "%ENVIRONMENT", 0), LISP_NIL)));

    return lisp_type_error(x, type, "~Z wants an environment, which a macro gets after &ENVIRONMENT, or NIL, and ~S is not one",
                           who, x);
}

/* What stands where a function counts with an integer, and is none that
 * it can count with: no integer at all, or one that is no fixnum. */
static lisp no_fixnum(lisp x)
{
    return lisp_is(x, LISP_BIGNUM) ? lisp_wants("an integer that fits in 63 bits", "FIXNUM", x)
                                   : lisp_wants("an integer", "INTEGER", x);
}

static lisp boolean(int x)
{
    return x ? T : NIL;
}

/* An object as large as a program asked for, and the heap cannot hold it. */
static lisp no_room(void)
{
    return lisp_fail_as("STORAGE-CONDITION", NULL, 0, "the heap is full: there is no room for an object that large");
}

/* Conses and lists. */
PRIMITIVE(p_cons)
{
    return lisp_cons(argv[0], argv[1]);
}

PRIMITIVE(p_car)
{
    if (argv[0] == NIL)
        return NIL;
    return lisp_is_cons(argv[0]) ? lisp_as_cons(argv[0])->car : lisp_wants("a list", "LIST", argv[0]);
}

PRIMITIVE(p_cdr)
{
    if (argv[0] == NIL)
        return NIL;
    return lisp_is_cons(argv[0]) ? lisp_as_cons(argv[0])->cdr : lisp_wants("a list", "LIST", argv[0]);
}

PRIMITIVE(p_rplaca)
{
    if (!lisp_is_cons(argv[0]))
        return lisp_wants("a cons", "CONS", argv[0]);
    lisp_as_cons(argv[0])->car = argv[1];
    return argv[0];
}

PRIMITIVE(p_rplacd)
{
    if (!lisp_is_cons(argv[0]))
        return lisp_wants("a cons", "CONS", argv[0]);
    lisp_as_cons(argv[0])->cdr = argv[1];
    return argv[0];
}

PRIMITIVE(p_list)
{
    lisp list = NIL;

    while (argc--)
        list = lisp_cons(argv[argc], list);
    return list;
}

PRIMITIVE(p_list_star)
{
    lisp list = argv[--argc];

    while (argc--)
        list = lisp_cons(argv[argc], list);
    return list;
}

/* Every list but the last is copied. */
PRIMITIVE(p_append)
{
    lisp head = NIL, tail = NIL;

    for (unsigned i = 0; i < argc; i++) {
        lisp list = argv[i];

        if (i + 1 == argc) {
            if (tail == NIL)
                return list;
            lisp_as_cons(tail)->cdr = list;
            break;
        }
        for (; lisp_is_cons(list); list = lisp_as_cons(list)->cdr) {
            lisp c = lisp_cons(lisp_as_cons(list)->car, NIL);

            if (tail == NIL)
                head = c;
            else
                lisp_as_cons(tail)->cdr = c;
            tail = c;
        }
        if (list != NIL)
            return list == argv[i] ? lisp_wants("lists", "LIST", list) : lisp_wants_end(argv[i], list);
    }
    return head;
}

PRIMITIVE(p_length)
{
    lisp x = argv[0];
    struct lisp_array a;
    int64_t n = 0;

    if (lisp_is(x, LISP_STRING) || lisp_is(x, LISP_VECTOR))
        return lisp_fixnum((int64_t)lisp_length(*(lisp *)lisp_object(x)));
    if (lisp_is(x, LISP_STRUCTURE) && lisp_array(x, &a)) /* a vector's length is its fill pointer */
        return a.rank == 1 ? lisp_fixnum((int64_t)a.active)
                           : lisp_wants("a list, a string or a vector", "SEQUENCE", x);
    for (; lisp_is_cons(x); x = lisp_as_cons(x)->cdr)
        n++;
    if (x == NIL)
        return lisp_fixnum(n);
    return n ? lisp_wants_end(argv[0], x) : lisp_wants("a list, a string or a vector", "SEQUENCE", x);
}

/* What things are. EQL is EQ for everything but two double floats: a
 * fixnum, a character and a single float are their own words, and a double
 * float is an object, of which two can be the same number. */
PRIMITIVE(p_eq)
{
    return boolean(argv[0] == argv[1]);
}

static int eql(lisp a, lisp b)
{
    return lisp_eql(a, b);
}

PRIMITIVE(p_eql)
{
    return boolean(eql(argv[0], argv[1]));
}

/* EQUAL of two arrays that are not both simple strings: two strings with the same characters, or two vectors
 * of bits with the same bits, each as far as its fill pointer goes. No other two arrays are EQUAL. */
static int equal_arrays(lisp a, lisp b)
{
    struct lisp_array x, y;

    if (!lisp_array(a, &x) || !lisp_array(b, &y) || x.rank != 1 || y.rank != 1 || x.active != y.active ||
        !((x.text && y.text) || (x.kind == LISP_ARRAY_BIT && y.kind == LISP_ARRAY_BIT)))
        return 0;
    for (uint64_t i = 0; i < x.active; i++)
        if (lisp_array_element(&x, i) != lisp_array_element(&y, i))
            return 0;
    return 1;
}

/* Is it a pathname? A structure of the type PATHNAME, which lisp/boot.lisp makes: the host, the device, the
 * directory, the name, the type and the version, in the seventh slot its namestring, which says the first five,
 * and in the eighth whether that string reads back as this pathname. */
static int is_pathname(lisp x)
{
    static lisp name; /* found once in a boot: a symbol of COMMON-LISP, which stays */
    const struct lisp_structure *s;

    if (!lisp_is(x, LISP_STRUCTURE))
        return 0;
    if (!name)
        name = lisp_symbol_in(lisp_roots.common_lisp, "PATHNAME", 1);
    s = lisp_as_structure(x);
    return lisp_is_cons(s->type) && lisp_as_cons(s->type)->car == name && lisp_length(s->header) == 8;
}

static int equal(lisp a, lisp b)
{
    for (;;) {
        if (a == b)
            return 1;
        if (lisp_is_cons(a) && lisp_is_cons(b)) {
            if (lisp_out_of_stack() || !equal(lisp_as_cons(a)->car, lisp_as_cons(b)->car))
                return 0;
            a = lisp_as_cons(a)->cdr;
            b = lisp_as_cons(b)->cdr;
            continue;
        }
        if (lisp_is(a, LISP_STRING) && lisp_is(b, LISP_STRING)) {
            const struct lisp_string *s = lisp_as_string(a), *t = lisp_as_string(b);

            return s->header == t->header && !memcmp(s->chars, t->chars, lisp_length(s->header) * sizeof s->chars[0]);
        }
        if (is_pathname(a) && is_pathname(b)) { /* two pathnames with the same parts. The version counts for a
                                                    logical pathname, whose host is a string and which says its
                                                    version; no file system here keeps versions, so the pathname of
                                                    a file has none to compare, and SBCL passes over it there too */
            if (lisp_out_of_stack())
                return 0;
            for (unsigned i = 0; i < 5; i++)
                if (!equal(lisp_as_structure(a)->slots[i], lisp_as_structure(b)->slots[i]))
                    return 0;
            return !lisp_is(lisp_as_structure(a)->slots[0], LISP_STRING) ||
                   equal(lisp_as_structure(a)->slots[5], lisp_as_structure(b)->slots[5]);
        }
        if (lisp_is(a, LISP_STRUCTURE) || lisp_is(b, LISP_STRUCTURE))
            return equal_arrays(a, b);
        return eql(a, b);
    }
}

PRIMITIVE(p_equal)
{
    return boolean(equal(argv[0], argv[1]));
}

#define PREDICATE(name, test) \
    PRIMITIVE(name) \
    { \
        lisp x = argv[0]; \
        return boolean(test); \
    }
PREDICATE(p_null, x == NIL)
PREDICATE(p_consp, lisp_is_cons(x))
PREDICATE(p_atom, !lisp_is_cons(x))
PREDICATE(p_listp, lisp_is_cons(x) || x == NIL)
PREDICATE(p_symbolp, lisp_is_symbol(x))
PREDICATE(p_keywordp, lisp_is_symbol(x) && lisp_as_symbol(x)->package == lisp_roots.keyword)
PREDICATE(p_integerp, lisp_is_integer(x))
PREDICATE(p_fixnump, lisp_is_fixnum(x)) /* an integer that is a word by itself: of two such, EQL is EQ */
PREDICATE(p_floatp, lisp_is_float(x))
PREDICATE(p_rationalp, lisp_is_rational(x))
PREDICATE(p_numberp, lisp_is_real(x) || lisp_is(x, LISP_COMPLEX))
PREDICATE(p_realp, lisp_is_real(x))
PREDICATE(p_complexp, lisp_is(x, LISP_COMPLEX))
PREDICATE(p_characterp, lisp_is_character(x))

/* Is it a vector that is no simple vector and no simple string: one with a header (below)? Of that kind of
 * element, or with ANY of whatever kind; and with SIMPLE only one that has no fill pointer and cannot grow. */
static int vector_with_header(lisp x, enum lisp_array_kind kind, int any, int simple)
{
    struct lisp_array a;

    return lisp_is(x, LISP_STRUCTURE) && lisp_array(x, &a) && a.rank == 1 && (any || a.kind == kind) &&
           (!simple || a.simple);
}

static int is_array(lisp x)
{
    struct lisp_array a;

    return lisp_array(x, &a);
}

/* A vector of the element type NIL is a string: NIL is a subtype of CHARACTER (CLHS, System Class STRING).
 * It holds nothing, and it is simple when it has no fill pointer and cannot grow (issue #613). */
static int string_of_nothing(lisp x, int simple)
{
    struct lisp_array a;

    return lisp_is(x, LISP_STRUCTURE) && lisp_array(x, &a) && a.rank == 1 && a.kind == LISP_ARRAY_NIL && a.text &&
           (!simple || a.simple);
}

PREDICATE(p_stringp, lisp_is(x, LISP_STRING) || vector_with_header(x, LISP_ARRAY_CHARACTER, 0, 0) ||
                         string_of_nothing(x, 0))
PREDICATE(p_vectorp, lisp_is(x, LISP_VECTOR) || lisp_is(x, LISP_STRING) || vector_with_header(x, LISP_ARRAY_T, 1, 0))
PREDICATE(p_arrayp, is_array(x))
PREDICATE(p_simple_vector_p, lisp_is(x, LISP_VECTOR))
PREDICATE(p_simple_string_p, lisp_is(x, LISP_STRING) || string_of_nothing(x, 1))
PREDICATE(p_bit_vector_p, vector_with_header(x, LISP_ARRAY_BIT, 0, 0))
PREDICATE(p_simple_bit_vector_p, vector_with_header(x, LISP_ARRAY_BIT, 0, 1))
/* What FUNCTIONP says: a macro and a special operator are objects of the same kind, and no functions. */
static int is_function(lisp x)
{
    return lisp_is(x, LISP_FUNCTION) && (lisp_function_kind(x) == LISP_PRIMITIVE ||
                                         lisp_function_kind(x) == LISP_CLOSURE ||
                                         lisp_function_kind(x) == LISP_COMPILED);
}

PREDICATE(p_functionp, is_function(x))
PREDICATE(p_packagep, lisp_is(x, LISP_PACKAGE))

/* (constantp form): whether a form has the same value whenever it is
 * evaluated. That is so of an object that is its own value, which is
 * everything but a symbol and a cons; of a symbol whose value cannot be
 * changed, as T, NIL, a keyword and what DEFCONSTANT defined; and of
 * (QUOTE object). Of any other form it says NIL, which the standard
 * leaves it free to say. The second argument is an environment, what a
 * macro gets after &ENVIRONMENT, or NIL: it changes nothing here, where
 * no form is constant in one place and not in another. */
PRIMITIVE(p_constantp)
{
    lisp form = argv[0], rest;

    if (argc > 1 && argv[1] != NIL && !lisp_is_environment(argv[1]))
        return no_environment("CONSTANTP", argv[1]);
    if (lisp_is_symbol(form))
        return boolean(lisp_symbol_flags(form) & LISP_CONSTANT);
    if (!lisp_is_cons(form))
        return T;
    rest = lisp_as_cons(form)->cdr;
    return boolean(lisp_as_cons(form)->car == lisp_roots.quote && lisp_is_cons(rest) && lisp_as_cons(rest)->cdr == NIL);
}

/* Numbers. An integer is a fixnum or, when 63 bits do not hold it, a
 * bignum, as long as it has to be (integer.c): no sum of integers is
 * refused for its size, and none gives the wrong number. Two fixnums can
 * be added as the words they are, and the sum leaves 64 bits exactly when
 * the integers leave 63: that is tried first, here and in the machine that
 * runs compiled code, and whatever it does not settle goes to integer.c.
 *
 * A ratio is one integer over another (Julio's issue #282, rational.c): it
 * is what a division of integers gives that does not come out even. The
 * integers and the ratios are the rational numbers, and a sum of those is
 * the rational that it comes to, an integer where it is one.
 *
 * A float is a single one or a double one, and float.c does their sums.
 * Where a float meets a rational in a sum, the rational is made a float of
 * its kind first, the nearest one, which fails for a rational that is too
 * large for the kind; where a single float meets a double one it is made a
 * double one, which changes nothing of it. Then the sum is done in that
 * kind and gives one of it. A comparison is of the numbers themselves: no
 * rational is rounded to be compared.
 *
 * Those are the real numbers. A complex number is two of them, a real part
 * and an imaginary one (Julio's issue #437, Complex numbers below): the
 * sums and = take one, and what puts numbers in an order refuses it. */
static int is_number(lisp x)
{
    return lisp_is_real(x) || lisp_is(x, LISP_COMPLEX);
}

#define NUMBER(x) \
    do { \
        if (!is_number(x)) \
            return lisp_wants("a number", "NUMBER", x); \
    } while (0)
#define REAL(x) \
    do { \
        if (!lisp_is_real(x)) \
            return lisp_wants("a real number", "REAL", x); \
    } while (0)
#define ANY_INTEGER(x) \
    do { \
        if (!lisp_is_integer(x)) \
            return lisp_wants("an integer", "INTEGER", x); \
    } while (0)

/* A part that a string has not got: a TYPE-ERROR of the bound that is wrong. The start is one of the integers
 * from 0 to the length, and the end one of those from the start to the length, which is the type that the
 * condition has. %NO-PART makes the same one for the functions in Lisp (lisp/boot.lisp). */
static lisp no_part(lisp string, lisp start, lisp end, uint64_t length)
{
    if (!lisp_is_fixnum(start) || lisp_fixnum_value(start) < 0 || (uint64_t)lisp_fixnum_value(start) > length)
        return lisp_type_error(start, lisp_type("(INTEGER 0 #)", (int64_t)length), "~S has no part from ~S to ~S", string,
                               start, end);
    return lisp_type_error(end, lisp_type("(INTEGER # #)", (int64_t)lisp_fixnum_value(start), (int64_t)length),
                           "~S has no part from ~S to ~S", string, start, end);
}

/* What went wrong with a sum of floats, as the error that SBCL makes of
 * it, where the processor stops at these three. */
static lisp float_failed(enum lisp_float_error error)
{
    switch (error) {
    case LISP_FLOAT_OVERFLOW:
        return lisp_fail_as("FLOATING-POINT-OVERFLOW", NULL, 0, "the result is too large for a float of its kind");
    case LISP_FLOAT_DIVISION_BY_ZERO:
        return lisp_division_by_zero();
    default:
        return lisp_fail_as("FLOATING-POINT-INVALID-OPERATION", NULL, 0, "zero divided by zero is no number");
    }
}

/* The bits of a float, in the kind that it is of. */
static uint64_t own_bits(lisp x)
{
    return lisp_is_single(x) ? lisp_single_bits(x) : lisp_as_double(x)->bits;
}

/* A number as the bits of a float: a double one's when `wide` says so.
 * Says 0 after failing, which a rational does that is further from zero
 * than any float of the kind. */
static int float_bits(lisp x, int wide, uint64_t *bits)
{
    if (lisp_is_integer(x)) {
        if (lisp_integer_float(wide, x, bits))
            return 1;
        lisp_fail_as("FLOATING-POINT-OVERFLOW", NULL, 0, "an integer of ~S bits is too large for a ~Z float",
                     lisp_fixnum((int64_t)lisp_integer_length(x)), wide ? "double" : "single");
        return 0;
    }
    if (lisp_is(x, LISP_RATIO)) {
        if (lisp_ratio_float(wide, x, bits))
            return 1;
        lisp_fail_as("FLOATING-POINT-OVERFLOW", NULL, 0, "a ratio of ~S bits over ~S is too large for a ~Z float",
                     lisp_fixnum((int64_t)lisp_integer_length(lisp_as_ratio(x)->numerator)),
                     lisp_fixnum((int64_t)lisp_integer_length(lisp_as_ratio(x)->denominator)), wide ? "double" : "single");
        return 0;
    }
    *bits = lisp_is_single(x) && wide ? lisp_float_widen(lisp_single_bits(x)) : own_bits(x);
    return 1;
}

static lisp float_of(int wide, uint64_t bits)
{
    return wide ? lisp_double(bits) : lisp_single((uint32_t)bits);
}

/* One step of a sum, a difference, a product or a quotient, a and b, of
 * which one at least is a float. Says 0 after failing. */
static int float_sum(char which, lisp a, lisp b, lisp *to)
{
    int wide = lisp_is(a, LISP_DOUBLE) || lisp_is(b, LISP_DOUBLE);
    enum lisp_float_error error;
    uint64_t x, y, bits;

    if (!float_bits(a, wide, &x) || !float_bits(b, wide, &y))
        return 0;
    error = which == '+'   ? lisp_float_add(wide, x, y, &bits)
            : which == '-' ? lisp_float_subtract(wide, x, y, &bits)
            : which == '*' ? lisp_float_multiply(wide, x, y, &bits)
                           : lisp_float_divide(wide, x, y, &bits);
    if (error) {
        float_failed(error);
        return 0;
    }
    *to = float_of(wide, bits);
    return 1;
}

static lisp complex_sum(char which, lisp a, lisp b);

/* a and b added, the one taken from the other, multiplied, or the one
 * divided by the other: `which` is '+', '-', '*' or '/'. A division of
 * integers gives an integer when it comes out even, and the ratio of the
 * two when it does not. NIL after failing. */
static lisp sum_of(char which, lisp a, lisp b)
{
    lisp sum, remainder;

    if (lisp_is(a, LISP_COMPLEX) || lisp_is(b, LISP_COMPLEX))
        return complex_sum(which, a, b);
    if (lisp_is_integer(a) && lisp_is_integer(b)) {
        if (which != '/')
            return which == '+'   ? lisp_integer_add(a, b)
                   : which == '-' ? lisp_integer_subtract(a, b)
                                  : lisp_integer_multiply(a, b);
        if (!lisp_integer_divide(a, b, 0, &sum, &remainder))
            return NIL;
        return remainder == lisp_fixnum(0) ? sum : lisp_rational(a, b);
    }
    if (lisp_is_rational(a) && lisp_is_rational(b))
        return which == '+'   ? lisp_rational_add(a, b)
               : which == '-' ? lisp_rational_subtract(a, b)
               : which == '*' ? lisp_rational_multiply(a, b)
                              : lisp_rational_divide(a, b);
    return float_sum(which, a, b, &sum) ? sum : NIL;
}

/* The same of two numbers that a step before may have failed to make:
 * NIL then, and nothing is looked at. */
static lisp sum_after(char which, lisp a, lisp b)
{
    return a == NIL || b == NIL ? NIL : sum_of(which, a, b);
}

/* A real number with the other sign, and without one. Of the zero that is
 * negative the second is the zero that is not. */
static lisp negated(lisp x)
{
    if (lisp_is_integer(x))
        return lisp_integer_negate(x);
    if (lisp_is(x, LISP_RATIO))
        return lisp_rational_subtract(lisp_fixnum(0), x);
    return lisp_is_single(x) ? lisp_single(lisp_single_bits(x) ^ 0x80000000u)
                             : lisp_double(lisp_as_double(x)->bits ^ 1ULL << 63);
}

static lisp size_of(lisp x)
{
    if (lisp_is_integer(x))
        return lisp_integer_sign(x) < 0 ? lisp_integer_negate(x) : x;
    if (lisp_is(x, LISP_RATIO))
        return lisp_integer_sign(lisp_as_ratio(x)->numerator) < 0 ? lisp_rational_subtract(lisp_fixnum(0), x) : x;
    if (lisp_is_single(x))
        return lisp_single(lisp_single_bits(x) & 0x7fffffffu);
    return lisp_as_double(x)->bits >> 63 ? lisp_double(lisp_as_double(x)->bits & ~(1ULL << 63)) : x;
}

PRIMITIVE(p_add)
{
    lisp sum = lisp_fixnum(0);
    int64_t n;

    for (unsigned i = 0; i < argc; i++) {
        lisp x = argv[i];

        if (lisp_is_fixnum(sum) && lisp_is_fixnum(x) && !__builtin_add_overflow((int64_t)sum, (int64_t)x, &n)) {
            sum = (lisp)n;
            continue;
        }
        NUMBER(x);
        sum = i ? sum_of('+', sum, x) : x; /* a float by itself is the float that it is: nothing is added to it */
        if (sum == NIL)
            return NIL;
    }
    return sum;
}

PRIMITIVE(p_subtract)
{
    lisp difference = argv[0];
    int64_t n;

    NUMBER(difference);
    if (argc == 1) {
        if (lisp_is(difference, LISP_COMPLEX))
            return lisp_complex(negated(lisp_as_complex(difference)->real), negated(lisp_as_complex(difference)->imaginary));
        return negated(difference);
    }
    for (unsigned i = 1; i < argc; i++) {
        lisp x = argv[i];

        if (lisp_is_fixnum(difference) && lisp_is_fixnum(x) &&
            !__builtin_sub_overflow((int64_t)difference, (int64_t)x, &n)) {
            difference = (lisp)n;
            continue;
        }
        NUMBER(x);
        difference = sum_of('-', difference, x);
        if (difference == NIL)
            return NIL;
    }
    return difference;
}

PRIMITIVE(p_multiply)
{
    lisp product = lisp_fixnum(1);
    int64_t n;

    for (unsigned i = 0; i < argc; i++) {
        lisp x = argv[i];

        if (lisp_is_fixnum(product) && lisp_is_fixnum(x) &&
            !__builtin_mul_overflow((int64_t)product, lisp_fixnum_value(x), &n)) {
            product = (lisp)n;
            continue;
        }
        NUMBER(x);
        product = i ? sum_of('*', product, x) : x;
        if (product == NIL)
            return NIL;
    }
    return product;
}

/* n divided by d where one of the two is a float. Both are made floats of
 * one kind and divided as floats are, rounded; the quotient is that
 * without what follows its point, as an integer of whatever length; and
 * what is left over is the number less the divisor times the quotient,
 * each of the two steps rounded as any sum of floats is. So the two do not
 * always add up to the number: a third of a float, three times, need not
 * be the float. It is what SBCL does, and what it answers. The quotient
 * may be NULL, for a caller that wants only what is left over. With
 * `as_float` the quotient is the float that it is, for the four functions
 * with an F, and a quotient that comes to nothing keeps the sign of the
 * division, there and in what is left over. */
static int float_divide(lisp n, lisp d, enum lisp_rounding how, int as_float, lisp *quotient, lisp *remainder)
{
    int wide = lisp_is(n, LISP_DOUBLE) || lisp_is(d, LISP_DOUBLE);
    enum lisp_float_error error;
    uint64_t x, y, bits;

    if (!float_bits(n, wide, &x) || !float_bits(d, wide, &y))
        return 0;
    error = lisp_float_divide(wide, x, y, &bits);
    if (!error) {
        uint64_t sign = bits & 1ULL << (wide ? 63 : 31);

        bits = lisp_float_whole(wide, bits, how);
        if (as_float) {
            if (!bits)
                bits = sign;
            if (quotient)
                *quotient = float_of(wide, bits);
        } else if (quotient && (*quotient = lisp_integer_of_float(wide, bits)) == NIL)
            return 0;
        error = lisp_float_multiply(wide, y, bits, &bits);
    }
    if (!error)
        error = lisp_float_subtract(wide, x, bits, &bits);
    if (error) {
        float_failed(error);
        return 0;
    }
    *remainder = float_of(wide, bits);
    return 1;
}

/* Below zero, zero or above it: a rational. */
static int rational_sign(lisp x)
{
    return lisp_integer_sign(lisp_is(x, LISP_RATIO) ? lisp_as_ratio(x)->numerator : x);
}

/* CEILING and ROUND of two rationals, from what FLOOR made of them: the
 * quotient below, and what that leaves over, which has the divisor's
 * sign. The quotient above is one more and leaves the divisor less.
 * CEILING takes it whenever anything is left over, and ROUND when more
 * than half of the divisor is, or half of it under a quotient that is
 * odd: of two that are as near it takes the even one. Says 0 after
 * failing. */
static int rounded_up(enum lisp_rounding how, lisp divisor, lisp *quotient, lisp *remainder)
{
    if (*remainder == lisp_fixnum(0))
        return 1;
    if (how == LISP_ROUND_NEAREST) {
        lisp left = size_of(*remainder), over = sum_after('-', sum_after('+', left, left), size_of(divisor)), odd;
        int more;

        if (over == NIL)
            return 0;
        more = rational_sign(over);
        if (!more) {
            if (!lisp_integer_divide(*quotient, lisp_fixnum(2), 0, NULL, &odd))
                return 0;
            more = odd != lisp_fixnum(0);
        }
        if (more <= 0)
            return 1;
    }
    *quotient = lisp_integer_add(*quotient, lisp_fixnum(1));
    *remainder = sum_of('-', *remainder, divisor);
    return *quotient != NIL && *remainder != NIL;
}

/* FLOOR, TRUNCATE, CEILING and ROUND: a number divided by another, or by
 * 1, with the quotient rounded down, toward zero, up, or to the nearest
 * integer and to the even one of two that are as near. The quotient is an
 * integer, and what is left over is a number of the kind that the two
 * make together: a rational of two rationals. `which` is 1 for MOD and
 * REM, which are what FLOOR and TRUNCATE leave over, and 2 for the four
 * with an F, whose quotient is the same number as a float: of the kind
 * that the two make together, and a single one of two rationals. A
 * quotient that comes to nothing is the zero below zero there when one of
 * the two is below zero and the other is not, as it is in SBCL. */
static lisp quotient_and_remainder(unsigned argc, lisp *argv, enum lisp_rounding how, unsigned which)
{
    lisp divisor = argc > 1 ? argv[1] : lisp_fixnum(1), quotient = lisp_fixnum(0), remainder;
    lisp *whole = which == 1 ? NULL : &quotient;
    int down = how != LISP_ROUND_TO_ZERO; /* CEILING and ROUND begin with what FLOOR makes */

    REAL(argv[0]);
    REAL(divisor);
    lisp_dividing(argv[0], divisor);
    if (lisp_is_rational(argv[0]) && lisp_is_rational(divisor)) {
        if (lisp_is_integer(argv[0]) && lisp_is_integer(divisor)
                ? !lisp_integer_divide(argv[0], divisor, down, whole, &remainder)
                : !lisp_rational_divide_whole(argv[0], divisor, down, whole, &remainder))
            return NIL;
        if ((how == LISP_ROUND_UP || how == LISP_ROUND_NEAREST) && !rounded_up(how, divisor, &quotient, &remainder))
            return NIL;
        if (which == 2) {
            uint64_t bits;

            if (!float_bits(quotient, 0, &bits))
                return NIL;
            if (!bits && (rational_sign(argv[0]) < 0) != (rational_sign(divisor) < 0))
                bits = 1ULL << 31; /* of nothing over a divisor below zero as well */
            quotient = lisp_single((uint32_t)bits);
        }
    } else if (!float_divide(argv[0], divisor, how, which == 2, whole, &remainder))
        return NIL;
    if (which == 1)
        return remainder;
    lisp_values.count = 2;
    lisp_values.value[0] = quotient;
    lisp_values.value[1] = remainder;
    return lisp_values.value[0];
}

PRIMITIVE(p_floor)
{
    return quotient_and_remainder(argc, argv, LISP_ROUND_DOWN, 0);
}

PRIMITIVE(p_truncate)
{
    return quotient_and_remainder(argc, argv, LISP_ROUND_TO_ZERO, 0);
}

PRIMITIVE(p_ceiling)
{
    return quotient_and_remainder(argc, argv, LISP_ROUND_UP, 0);
}

PRIMITIVE(p_round)
{
    return quotient_and_remainder(argc, argv, LISP_ROUND_NEAREST, 0);
}

PRIMITIVE(p_ffloor)
{
    return quotient_and_remainder(argc, argv, LISP_ROUND_DOWN, 2);
}

PRIMITIVE(p_ftruncate)
{
    return quotient_and_remainder(argc, argv, LISP_ROUND_TO_ZERO, 2);
}

PRIMITIVE(p_fceiling)
{
    return quotient_and_remainder(argc, argv, LISP_ROUND_UP, 2);
}

PRIMITIVE(p_fround)
{
    return quotient_and_remainder(argc, argv, LISP_ROUND_NEAREST, 2);
}

PRIMITIVE(p_mod)
{
    return quotient_and_remainder(argc, argv, LISP_ROUND_DOWN, 1);
}

PRIMITIVE(p_rem)
{
    return quotient_and_remainder(argc, argv, LISP_ROUND_TO_ZERO, 1);
}

/* / of two integers gives an integer when the division comes out even,
 * and the ratio of the two when it does not. By itself a number is 1
 * divided by it. */
PRIMITIVE(p_divide)
{
    lisp n = argc == 1 ? lisp_fixnum(1) : argv[0];

    NUMBER(argv[0]);
    for (unsigned i = argc > 1; i < argc; i++) {
        NUMBER(argv[i]);
        lisp_dividing(n, argv[i]);
        n = sum_of('/', n, argv[i]);
        if (n == NIL)
            return NIL;
    }
    return n;
}

PRIMITIVE(p_add_one)
{
    int64_t n;

    if (lisp_is_fixnum(argv[0]) && !__builtin_add_overflow((int64_t)argv[0], (int64_t)lisp_fixnum(1), &n))
        return (lisp)n;
    NUMBER(argv[0]);
    return sum_of('+', argv[0], lisp_fixnum(1));
}

PRIMITIVE(p_subtract_one)
{
    int64_t n;

    if (lisp_is_fixnum(argv[0]) && !__builtin_sub_overflow((int64_t)argv[0], (int64_t)lisp_fixnum(1), &n))
        return (lisp)n;
    NUMBER(argv[0]);
    return sum_of('-', argv[0], lisp_fixnum(1));
}

static lisp complex_size(lisp x);

/* A number without its sign. Of the zero that is negative it is the zero
 * that is not. Of a complex number it is how far the number is from zero,
 * a float. */
PRIMITIVE(p_abs)
{
    NUMBER(argv[0]);
    return lisp_is(argv[0], LISP_COMPLEX) ? complex_size(argv[0]) : size_of(argv[0]);
}

/* (float number [float]): a float as it is, and a rational as the single
 * float nearest to it; with a second float, either as a float of that
 * one's kind. A double float that is made a single one is the nearest. */
PRIMITIVE(p_float)
{
    lisp x = argv[0];
    int wide = lisp_is(argc > 1 ? argv[1] : x, LISP_DOUBLE);
    enum lisp_float_error error;
    uint64_t bits;
    uint32_t single;

    REAL(x);
    if (argc > 1 && !lisp_is_float(argv[1]))
        return lisp_wants("a float", "FLOAT", argv[1]);
    if (lisp_is_float(x) && wide == lisp_is(x, LISP_DOUBLE))
        return x;
    if (wide || !lisp_is(x, LISP_DOUBLE))
        return float_bits(x, wide, &bits) ? float_of(wide, bits) : NIL;
    error = lisp_float_narrow(lisp_as_double(x)->bits, &single);
    return error ? float_failed(error) : lisp_single(single);
}

/* (clara:float-to-digits float [position [relative]]): the digits of a
 * float that is not below zero, in a string, and before it the power of
 * ten that 0.digits is to be multiplied by. With no position they are the
 * fewest that read back as the float, the ones the printer writes. With
 * one they stop at the place of ten to that power, -2 for hundredths, and
 * are rounded there; with RELATIVE true the position is a count of digits
 * to stop after. FORMAT's directives for numbers with a fraction are made
 * of this (lisp/format.lisp). Zero is the digit 0 and the power 0. */
PRIMITIVE(p_float_to_digits)
{
    static char digits[LISP_FLOAT_DIGITS];
    static uint32_t wide_digits[LISP_FLOAT_DIGITS];
    lisp x = argv[0];
    int wide = lisp_is(x, LISP_DOUBLE), cut = argc > 1 && argv[1] != NIL, relative = argc > 2 && argv[2] != NIL;
    int power = 0, position = 0;
    unsigned count = 1;
    uint64_t bits;

    if (!lisp_is_float(x))
        return lisp_wants("a float", "FLOAT", x);
    bits = own_bits(x);
    if (bits >> (wide ? 63 : 31))
        return lisp_wants("a float that is not below zero", NULL, x);
    if (cut) {
        if (!lisp_is_fixnum(argv[1]) || lisp_fixnum_value(argv[1]) > LISP_FLOAT_PLACES ||
            lisp_fixnum_value(argv[1]) < (relative ? 1 : -LISP_FLOAT_PLACES))
            return lisp_wants(relative ? "a count of digits from 1 to 400" : "a power of ten from -400 to 400",
                              relative ? "(INTEGER 1 400)" : "(INTEGER -400 400)", argv[1]);
        position = (int)lisp_fixnum_value(argv[1]);
    }
    digits[0] = '0';
    if (bits)
        count = lisp_float_digits(wide, bits, cut, position, relative, digits, LISP_FLOAT_DIGITS, &power);
    for (unsigned i = 0; i < count; i++)
        wide_digits[i] = (uint32_t)digits[i];
    lisp_values.count = 2;
    lisp_values.value[0] = lisp_fixnum(power);
    lisp_values.value[1] = lisp_make_string(wide_digits, count);
    return lisp_values.value[0];
}

/* How a is to b, two numbers: below zero when it is the smaller, zero when
 * they are the same number, above when it is the larger. A ratio is held
 * against a float as the rational that the float is, and against a
 * rational as the products that the two are over one denominator: those
 * are made in the heap, and after failing this says 0, and the error is
 * under way. */
static int order(lisp a, lisp b)
{
    int wide = lisp_is(a, LISP_DOUBLE) || lisp_is(b, LISP_DOUBLE);
    uint64_t x, y;

    if (lisp_is_integer(a) && lisp_is_integer(b))
        return lisp_integer_compare(a, b);
    if (lisp_is(a, LISP_RATIO) || lisp_is(b, LISP_RATIO)) {
        if (lisp_is_float(a))
            a = lisp_rational_of_float(lisp_is(a, LISP_DOUBLE), own_bits(a));
        if (lisp_is_float(b))
            b = lisp_rational_of_float(lisp_is(b, LISP_DOUBLE), own_bits(b));
        return a == NIL || b == NIL ? 0 : lisp_rational_compare(a, b);
    }
    if (lisp_is_integer(b))
        return -lisp_integer_compare_float(b, lisp_is(a, LISP_DOUBLE), own_bits(a));
    if (lisp_is_integer(a))
        return lisp_integer_compare_float(a, lisp_is(b, LISP_DOUBLE), own_bits(b));
    float_bits(a, wide, &x);
    float_bits(b, wide, &y);
    return lisp_float_compare(wide, x, y);
}

/* The functions whose answer is no fraction (Julio's issue #281), which
 * float.c works out for a double float. The steps around that are SBCL's
 * (its src/code/irrat.lisp), so that the answers are: a rational and a
 * single float are made double floats, the function is asked, and the
 * answer is made a single float again, the nearest one, unless a double
 * float was given. Where SBCL answers with a complex number, the root or
 * the logarithm of a number below zero, so does this (Complex numbers,
 * below). */
static int below_zero(lisp x)
{
    return lisp_is_integer(x) ? lisp_integer_sign(x) < 0 : order(x, lisp_fixnum(0)) < 0;
}

/* A double float that was worked out, as a float of the kind that is asked for. */
static lisp float_made(int wide, enum lisp_float_error error, uint64_t bits)
{
    uint32_t single;

    if (!error && !wide) {
        error = lisp_float_narrow(bits, &single);
        bits = single;
    }
    return error ? float_failed(error) : float_of(wide, bits);
}

/* One of those functions of a real number. A rational is made a double
 * float for the root, and for the others a single float first, the nearest
 * one, which is SBCL's way: (sin 16777217) is the sine of 16777216.0. */
static lisp float_function(enum lisp_float_function which, lisp x)
{
    uint64_t bits = 0, of;
    enum lisp_float_error error;

    REAL(x);
    if (lisp_is_rational(x) && which != LISP_FLOAT_ROOT) {
        if (!float_bits(x, 0, &of))
            return NIL;
        x = lisp_single((uint32_t)of);
    }
    if (!float_bits(x, 1, &of))
        return NIL;
    error = lisp_float_function(which, of, &bits);
    return float_made(lisp_is(x, LISP_DOUBLE), error, bits);
}

/* The same of a number that a step before may have failed to make: NIL then. */
static lisp float_function_after(enum lisp_float_function which, lisp x)
{
    return x == NIL ? NIL : float_function(which, x);
}

static lisp complex_root(lisp z);
static lisp complex_logarithm(lisp z);

/* The root of a number below zero is the root of the number without its
 * sign, as the imaginary part of a complex number whose real part is a
 * zero: #C(0.0 2.0) for -4. */
PRIMITIVE(p_sqrt)
{
    lisp x = argv[0];

    NUMBER(x);
    if (lisp_is(x, LISP_COMPLEX))
        return complex_root(x);
    if (!below_zero(x))
        return float_function(LISP_FLOAT_ROOT, x);
    return lisp_complex(lisp_is(x, LISP_DOUBLE) ? lisp_double(0) : lisp_single(0),
                        float_function_after(LISP_FLOAT_ROOT, negated(x)));
}

/* e to a complex power is e to the real part, times the complex number
 * that the cosine and the sine of the imaginary part are: SBCL's steps,
 * (* (exp (realpart z)) (cis (imagpart z))). */
PRIMITIVE(p_exp)
{
    lisp x = argv[0], size;

    NUMBER(x);
    if (!lisp_is(x, LISP_COMPLEX))
        return float_function(LISP_FLOAT_EXP, x);
    size = float_function(LISP_FLOAT_EXP, lisp_as_complex(x)->real);
    return lisp_complex(sum_after('*', float_function(LISP_FLOAT_COSINE, lisp_as_complex(x)->imaginary), size),
                        sum_after('*', float_function(LISP_FLOAT_SINE, lisp_as_complex(x)->imaginary), size));
}

static lisp of_products(enum lisp_float_function f, enum lisp_float_function g, enum lisp_float_function h,
                        enum lisp_float_function k, lisp z, int negative);
static lisp tangent_of(lisp z);

/* The sine and the cosine of a complex number are two products each, of
 * the sine and the cosine of its real part and the hyperbolic ones of its
 * imaginary part (issue #525): SBCL's steps, as the tangent's are, which
 * is made of the hyperbolic tangent (below, with the arcs). */
PRIMITIVE(p_sin)
{
    lisp x = argv[0];

    NUMBER(x);
    if (!lisp_is(x, LISP_COMPLEX))
        return float_function(LISP_FLOAT_SINE, x);
    return of_products(LISP_FLOAT_SINE, LISP_FLOAT_COSH, LISP_FLOAT_COSINE, LISP_FLOAT_SINH, x, 0);
}

PRIMITIVE(p_cos)
{
    lisp x = argv[0];

    NUMBER(x);
    if (!lisp_is(x, LISP_COMPLEX))
        return float_function(LISP_FLOAT_COSINE, x);
    return of_products(LISP_FLOAT_COSINE, LISP_FLOAT_COSH, LISP_FLOAT_SINE, LISP_FLOAT_SINH, x, 1);
}

PRIMITIVE(p_tan)
{
    lisp x = argv[0];

    NUMBER(x);
    return lisp_is(x, LISP_COMPLEX) ? tangent_of(x) : float_function(LISP_FLOAT_TANGENT, x);
}

/* The logarithm to the base 2 of a rational that is not below zero, as a
 * double float. The steps are SBCL's (LOG2/NONNEGATIVE-RATIONAL in its
 * src/code/irrat.lisp), so that the answers are its answers. An integer
 * that fits a word of 64 bits is made a double float, the nearest, and the
 * logarithm is that float's. A ratio between a half and two is 1 + y: its
 * logarithm is that of 1 + y for the double float nearest to y, which
 * keeps the digits of a ratio close to 1, whose logarithm is close to
 * nothing. Any other rational is made a double float where it is neither
 * too large for one nor too small. Where it is, a power of two brings it
 * to between a half and two first, and that power is added to the
 * logarithm of what is left: no rational is too large to have one. Says 0
 * after failing. */
#define LOG2_OF_E  0x3ff71547652b82feULL /* 1.4426950408889634d0 */
#define LOG_OF_2   0x3fe62e42fefa39efULL /* 0.6931471805599453d0 */
#define PI_DOUBLE  0x400921fb54442d18ULL /* 3.141592653589793d0 */
#define PI_SINGLE  0x40490fdbu           /* 3.1415927 */
#define PI_BY_LOG_OF_2 0x40122123045b5decULL /* 4.532360141827194d0: pi as a logarithm to the base 2 has it */

static int rational_log2(lisp x, uint64_t *bits)
{
    lisp top = lisp_is(x, LISP_RATIO) ? lisp_as_ratio(x)->numerator : x;
    lisp bottom = lisp_is(x, LISP_RATIO) ? lisp_as_ratio(x)->denominator : lisp_fixnum(1), twice;
    int64_t e = (int64_t)lisp_integer_length(top) - (int64_t)lisp_integer_length(bottom);
    enum lisp_float_error error;
    uint64_t of;
    int near = 0;

    if (lisp_is(x, LISP_RATIO) && e >= -1 && e <= 1) { /* between a half and two? Two integers as long always are */
        twice = lisp_integer_shift(e > 0 ? bottom : top, 1);
        if (twice == NIL)
            return 0;
        near = !e || (e > 0 ? lisp_integer_compare(top, twice) < 0 : lisp_integer_compare(twice, bottom) > 0);
    }
    if (near) {
        lisp more = lisp_rational_subtract(x, lisp_fixnum(1));

        if (more == NIL || !float_bits(more, 1, &of))
            return 0;
        error = lisp_float_function(LISP_FLOAT_LOG1P, of, &of);
        if (!error)
            error = lisp_float_divide(1, of, LOG_OF_2, bits);
    } else if ((lisp_is_integer(x) && lisp_integer_length(x) < 64) || (e >= -1020 && e <= 1020)) {
        if (!float_bits(x, 1, &of))
            return 0;
        error = lisp_float_function(LISP_FLOAT_LOG2, of, bits);
    } else {
        lisp scaled = e > 0 ? lisp_rational(top, lisp_integer_shift(bottom, e)) : lisp_rational(lisp_integer_shift(top, -e), bottom);

        if (scaled == NIL || !float_bits(scaled, 1, &of))
            return 0;
        error = lisp_float_function(LISP_FLOAT_LOG2, of, &of);
        if (!error)
            error = lisp_float_add(1, lisp_float_of_integer(1, e), of, bits);
    }
    if (error)
        float_failed(error);
    return !error;
}

/* A logarithm of a real number that is not below zero, as a double float:
 * of a rational the one to the base 2, above, and of a float the one that
 * is asked for. Says 0 after failing. */
static int logarithm_of(enum lisp_float_function which, lisp x, uint64_t *bits)
{
    enum lisp_float_error error;
    uint64_t of;

    if (lisp_is_rational(x))
        return rational_log2(x, bits);
    if (!float_bits(x, 1, &of))
        return 0;
    error = lisp_float_function(which, of, bits);
    if (error)
        float_failed(error);
    return !error;
}

/* Is a ratio from three quarters to five quarters? Says -1 after failing. */
static int close_to_one(lisp x)
{
    lisp top = lisp_as_ratio(x)->numerator, bottom = lisp_as_ratio(x)->denominator, four, three, five;
    int64_t e = (int64_t)lisp_integer_length(top) - (int64_t)lisp_integer_length(bottom);

    if (e < -1 || e > 1)
        return 0;
    four = lisp_integer_shift(top, 2);
    three = lisp_integer_multiply(bottom, lisp_fixnum(3));
    five = lisp_integer_multiply(bottom, lisp_fixnum(5));
    if (four == NIL || three == NIL || five == NIL)
        return -1;
    return lisp_integer_compare(three, four) <= 0 && lisp_integer_compare(four, five) <= 0;
}

/* The natural logarithm of one number, in SBCL's steps (LOG in the same
 * file), each of them rounded. Of a float it is the natural logarithm, a
 * float of its kind. Of an integer it is the logarithm to the base 2
 * divided by that of e, as double floats, and then a single float. Of a
 * ratio from three quarters to five quarters it is the logarithm of 1 + y
 * for the double float nearest to the y that the ratio is more than 1; of
 * any other ratio it is the difference of its two integers' logarithms to
 * the base 2, divided by that of e. Both are a single float in the end.
 * Of a number below zero it is the logarithm of the number without its
 * sign, and pi as the imaginary part beside it: a float of the number's
 * kind, and a single one for a rational. NIL for a number that a step
 * before failed to make. */
static lisp natural_logarithm(lisp x)
{
    enum lisp_float_error error;
    uint64_t a = 0, b = 0, bits = 0;
    int close;

    if (x == NIL)
        return NIL;
    if (lisp_is(x, LISP_COMPLEX))
        return complex_logarithm(x);
    if (below_zero(x))
        return lisp_complex(natural_logarithm(negated(x)),
                            lisp_is(x, LISP_DOUBLE) ? lisp_double(PI_DOUBLE) : lisp_single(PI_SINGLE));
    if (lisp_is_float(x))
        return logarithm_of(LISP_FLOAT_LOG, x, &a) ? float_made(lisp_is(x, LISP_DOUBLE), LISP_FLOAT_FINE, a) : NIL;
    if (!lisp_is(x, LISP_RATIO)) {
        if (!rational_log2(x, &a))
            return NIL;
        error = lisp_float_divide(1, a, LOG2_OF_E, &bits);
        return float_made(0, error, bits);
    }
    close = close_to_one(x);
    if (close < 0)
        return NIL;
    if (close) {
        lisp more = lisp_rational_subtract(x, lisp_fixnum(1));

        if (more == NIL || !float_bits(more, 1, &a))
            return NIL;
        error = lisp_float_function(LISP_FLOAT_LOG1P, a, &bits);
        return float_made(0, error, bits);
    }
    if (!rational_log2(lisp_as_ratio(x)->numerator, &a) || !rational_log2(lisp_as_ratio(x)->denominator, &b))
        return NIL;
    error = lisp_float_subtract(1, a, b, &bits);
    if (!error)
        error = lisp_float_divide(1, bits, LOG2_OF_E, &bits);
    return float_made(0, error, bits);
}

static int is_wide(lisp x);
static lisp widened(lisp x);
static lisp of_kind(lisp x, int wide);
static lisp logarithm_to_2(lisp x);
static int is_zero(lisp x);

/* (log number [base]). With a base it is one logarithm divided by the
 * other, in SBCL's steps: those to the base 2 when either number is
 * rational, as double floats, and the answer is a single float unless the
 * other number is a double one; of two floats the natural ones, as double
 * floats, and as single ones when both numbers are single floats. To the
 * base zero it is zero. Where a number is below zero or complex, the
 * logarithms are complex numbers and so is what they come to: those to
 * the base 2 for two real numbers of which one is rational, and the
 * natural ones for any others, of numbers that are made double floats
 * first when either holds one. */
PRIMITIVE(p_log)
{
    lisp x = argv[0], base = argc > 1 ? argv[1] : NIL;
    int wide = argc > 1 && (is_wide(x) || is_wide(base));
    enum lisp_float_function which = LISP_FLOAT_LOG;
    enum lisp_float_error error;
    uint64_t a = 0, b = 0, bits = 0;
    uint32_t s, t;

    NUMBER(x);
    if (argc == 1)
        return natural_logarithm(x);
    NUMBER(base);
    if (is_zero(base))
        return float_of(wide, 0);
    if (!lisp_is_real(x) || !lisp_is_real(base) || below_zero(x) || below_zero(base)) {
        if (lisp_is_real(x) && lisp_is_real(base) && (lisp_is_rational(x) || lisp_is_rational(base)))
            return of_kind(sum_after('/', logarithm_to_2(x), logarithm_to_2(base)), wide);
        if (wide) {
            x = widened(x);
            base = widened(base);
        }
        return sum_after('/', natural_logarithm(x), natural_logarithm(base));
    }
    if (lisp_is_rational(x) || lisp_is_rational(base))
        which = LISP_FLOAT_LOG2;
    if (!logarithm_of(which, x, &a) || !logarithm_of(which, base, &b))
        return NIL;
    if (which == LISP_FLOAT_LOG && !wide) {
        lisp_float_narrow(a, &s); /* no logarithm is too large for a single float */
        lisp_float_narrow(b, &t);
        error = lisp_float_divide(0, s, t, &bits);
        return error ? float_failed(error) : lisp_single((uint32_t)bits);
    }
    error = lisp_float_divide(1, a, b, &bits);
    return float_made(wide, error, bits);
}

/* (%power base power), of which one is a float or the power a ratio: EXPT
 * has seen to that (lisp/boot.lisp). Both are made double floats, as SBCL makes
 * them for the C library's `pow`, and the answer is a single float unless
 * one of them was a double one. A number below zero has such a power only
 * when the power is a whole number. To any other power it gives a complex
 * number, by SBCL's steps (REAL-EXPT in its src/code/irrat.lisp): the power
 * of the number without its sign, turned by the angle that the power times
 * pi is. All of it is in double floats, and each part is made a float of
 * the answer's kind at the end. */
PRIMITIVE(p_power)
{
    lisp base = argv[0], power = argv[1], size, angle;
    int wide = lisp_is(base, LISP_DOUBLE) || lisp_is(power, LISP_DOUBLE);
    enum lisp_float_error error;
    uint64_t x, y, bits = 0;

    NUMBER(base);
    NUMBER(power);
    REAL(base);
    REAL(power);
    if (!float_bits(base, 1, &x) || !float_bits(power, 1, &y))
        return NIL;
    if (below_zero(base) && y << 1 && lisp_float_whole(1, y, LISP_ROUND_TO_ZERO) != y) {
        error = lisp_float_power(x ^ (1ULL << 63), y, &bits);
        size = float_made(1, error, bits);
        angle = sum_of('*', lisp_double(y), lisp_double(PI_DOUBLE));
        return lisp_complex(of_kind(sum_after('*', size, float_function_after(LISP_FLOAT_COSINE, angle)), wide),
                            of_kind(sum_after('*', size, float_function_after(LISP_FLOAT_SINE, angle)), wide));
    }
    error = lisp_float_power(x, y, &bits);
    return float_made(wide, error, bits);
}

/* Complex numbers (Julio's issue #437). One is a real part and an
 * imaginary one, two real numbers of a kind: two rationals, two single
 * floats or two double ones. COMPLEX makes one of any two real numbers,
 * and makes a rational one a float where the other is a float, a double
 * one where either is. Of two rationals of which the imaginary one is
 * zero it gives the real one itself: no complex number is the same number
 * as a rational, so a number has one form only. A float beside a zero that
 * is a float stays complex, #C(1.5 0.0), as in SBCL.
 *
 * The sums are SBCL's, step by step (TWO-ARG-+, -, * and / in its
 * src/code/numbers.lisp), so that the answers are its answers to the last
 * digit of a float: each part is a sum of real numbers, which the
 * functions above do. A complex number and a real one are added part by
 * part, the real one beside the integer 0; they are multiplied by
 * multiplying each part; and anything is divided by a complex number in
 * Smith's way, by the larger of the divisor's two parts first, which
 * keeps the squares of large parts out of the sum. */
lisp lisp_complex(lisp real, lisp imaginary)
{
    struct lisp_complex *c;
    int wide = lisp_is(real, LISP_DOUBLE) || lisp_is(imaginary, LISP_DOUBLE);
    uint64_t bits;

    if (real == NIL || imaginary == NIL)
        return NIL;
    if (lisp_is_rational(real) && lisp_is_rational(imaginary)) {
        if (imaginary == lisp_fixnum(0))
            return real;
    } else {
        if (!lisp_is_float(real) || lisp_is(real, LISP_DOUBLE) != wide) {
            if (!float_bits(real, wide, &bits))
                return NIL;
            real = float_of(wide, bits);
        }
        if (!lisp_is_float(imaginary) || lisp_is(imaginary, LISP_DOUBLE) != wide) {
            if (!float_bits(imaginary, wide, &bits))
                return NIL;
            imaginary = float_of(wide, bits);
        }
    }
    c = lisp_alloc(LISP_COMPLEX, 0);
    c->real = real;
    c->imaginary = imaginary;
    return (lisp)(uintptr_t)c | LISP_TAG_OBJECT;
}

int lisp_complex_same(lisp a, lisp b)
{
    return lisp_eql(lisp_as_complex(a)->real, lisp_as_complex(b)->real) &&
           lisp_eql(lisp_as_complex(a)->imaginary, lisp_as_complex(b)->imaginary);
}

/* The real part of a number, which a real number is itself, and its
 * imaginary part, which is a zero of the real number's kind: 0, 0.0 or
 * 0.0d0. */
static lisp real_part(lisp x)
{
    return lisp_is(x, LISP_COMPLEX) ? lisp_as_complex(x)->real : x;
}

static lisp imaginary_part(lisp x)
{
    if (lisp_is(x, LISP_COMPLEX))
        return lisp_as_complex(x)->imaginary;
    return lisp_is_single(x) ? lisp_single(0) : lisp_is(x, LISP_DOUBLE) ? lisp_double(0) : lisp_fixnum(0);
}

static lisp complex_sum(char which, lisp a, lisp b)
{
    int complex_a = lisp_is(a, LISP_COMPLEX), complex_b = lisp_is(b, LISP_COMPLEX);
    lisp ra = real_part(a), ia = imaginary_part(a), rb = real_part(b), ib = imaginary_part(b), r, under;

    switch (which) {
    case '+':
    case '-': /* a real number has the integer 0 beside it here, whatever its kind */
        return lisp_complex(sum_after(which, ra, rb),
                            sum_after(which, complex_a ? ia : lisp_fixnum(0), complex_b ? ib : lisp_fixnum(0)));
    case '*':
        if (!complex_a)
            return lisp_complex(sum_after('*', rb, a), sum_after('*', ib, a));
        if (!complex_b)
            return lisp_complex(sum_after('*', ra, b), sum_after('*', ia, b));
        return lisp_complex(sum_after('-', sum_after('*', ra, rb), sum_after('*', ia, ib)),
                            sum_after('+', sum_after('*', ra, ib), sum_after('*', ia, rb)));
    default:
        if (!complex_b)
            return lisp_complex(sum_after('/', ra, b), sum_after('/', ia, b));
        if (order(size_of(rb), size_of(ib)) > 0) {
            r = sum_after('/', ib, rb);
            under = sum_after('+', rb, sum_after('*', r, ib));
            return lisp_complex(sum_after('/', sum_after('+', ra, sum_after('*', ia, r)), under),
                                sum_after('/', sum_after('-', ia, sum_after('*', ra, r)), under));
        }
        r = sum_after('/', rb, ib);
        under = sum_after('+', ib, sum_after('*', r, rb));
        return lisp_complex(sum_after('/', sum_after('+', sum_after('*', ra, r), ia), under),
                            sum_after('/', sum_after('-', sum_after('*', ia, r), ra), under));
    }
}

/* Is a number zero? A complex one is when both of its parts are, which
 * only floats can be. */
static int is_zero(lisp x)
{
    if (lisp_is(x, LISP_COMPLEX))
        return !order(lisp_as_complex(x)->real, lisp_fixnum(0)) && !order(lisp_as_complex(x)->imaginary, lisp_fixnum(0));
    return !order(x, lisp_fixnum(0));
}

/* Does a number hold a double float? */
static int is_wide(lisp x)
{
    return lisp_is(real_part(x), LISP_DOUBLE);
}

/* A number as double floats: a real one as the nearest, and a complex one
 * part by part. NIL after failing. */
static lisp widened(lisp x)
{
    uint64_t bits;

    if (lisp_is(x, LISP_COMPLEX))
        return is_wide(x) ? x : lisp_complex(widened(lisp_as_complex(x)->real), widened(lisp_as_complex(x)->imaginary));
    if (lisp_is(x, LISP_DOUBLE))
        return x;
    return float_bits(x, 1, &bits) ? lisp_double(bits) : NIL;
}

/* A double float, or a complex number of two, as floats of the kind that
 * is asked for: the nearest single ones unless `wide`. */
static lisp of_kind(lisp x, int wide)
{
    if (x == NIL || wide)
        return x;
    if (lisp_is(x, LISP_COMPLEX))
        return lisp_complex(of_kind(lisp_as_complex(x)->real, 0), of_kind(lisp_as_complex(x)->imaginary, 0));
    return float_made(0, LISP_FLOAT_FINE, lisp_as_double(x)->bits);
}

/* The logarithm to the base 2 of a real number, as a double float, and of
 * one below zero as the complex number of that and of pi as such a
 * logarithm has it (SBCL's LOG2/RATIONAL and LOG2/DOUBLE-FLOAT). */
static lisp logarithm_to_2(lisp x)
{
    int negative = below_zero(x);
    uint64_t bits;

    if (!logarithm_of(LISP_FLOAT_LOG2, negative ? negated(x) : x, &bits))
        return NIL;
    return negative ? lisp_complex(lisp_double(bits), lisp_double(PI_BY_LOG_OF_2)) : lisp_double(bits);
}

/* (complex real [imaginary]), (realpart number) and (imagpart number). */
PRIMITIVE(p_complex)
{
    REAL(argv[0]);
    if (argc > 1)
        REAL(argv[1]);
    return lisp_complex(argv[0], argc > 1 ? argv[1] : lisp_fixnum(0));
}

PRIMITIVE(p_realpart)
{
    NUMBER(argv[0]);
    return real_part(argv[0]);
}

/* The imaginary part of a real number is that number times zero (CLHS, IMAGPART): of a rational the integer 0,
 * and of a float the zero of its kind with its sign, which is -0.0 for a float below zero (issue #664). SBCL
 * answers 0.0 for each float. */
PRIMITIVE(p_imagpart)
{
    NUMBER(argv[0]);
    if (lisp_is_single(argv[0]))
        return lisp_single(lisp_single_bits(argv[0]) & 0x80000000u);
    if (lisp_is(argv[0], LISP_DOUBLE))
        return lisp_double(lisp_as_double(argv[0])->bits & 0x8000000000000000ULL);
    return imaginary_part(argv[0]);
}

/* How far a complex number is from zero: of rational parts the root of
 * the sum of their squares, which SQRT makes a single float; of floats
 * what the C library's `hypot` says to SBCL, the nearest float to that
 * root, of the kind that the parts are. */
static lisp complex_size(lisp x)
{
    lisp real = lisp_as_complex(x)->real, imaginary = lisp_as_complex(x)->imaginary;
    enum lisp_float_error error;
    uint64_t a, b, bits = 0;

    if (lisp_is_rational(real))
        return float_function_after(LISP_FLOAT_ROOT,
                                    sum_after('+', sum_of('*', real, real), sum_of('*', imaginary, imaginary)));
    float_bits(real, 1, &a);
    float_bits(imaginary, 1, &b);
    error = lisp_float_hypotenuse(a, b, &bits);
    return float_made(lisp_is(real, LISP_DOUBLE), error, bits);
}

/* The angle of the point (x, y), two real numbers, which is ATAN of two
 * numbers: a double float where either is one. Any other two are made
 * single floats first, the nearest ones, and the angle is a single float:
 * SBCL's way.
 *
 * (phase number): the angle of a number, seen from zero and counted from
 * the numbers above zero. Of a real number it is zero, or pi for one below
 * zero, which the zero that is negative counts as: a float of the
 * number's kind, a single one for a rational. Of a complex number it is
 * the angle of the point that its two parts are. */
static lisp angle_of(lisp y, lisp x)
{
    int wide = lisp_is(y, LISP_DOUBLE) || lisp_is(x, LISP_DOUBLE);
    enum lisp_float_error error;
    uint64_t a, b, bits = 0;

    if (!wide) { /* the nearest single floats first */
        if (!float_bits(y, 0, &a) || !float_bits(x, 0, &b))
            return NIL;
        y = lisp_single((uint32_t)a);
        x = lisp_single((uint32_t)b);
    }
    if (!float_bits(y, 1, &a) || !float_bits(x, 1, &b))
        return NIL;
    error = lisp_float_arctangent(a, b, &bits);
    return float_made(wide, error, bits);
}

PRIMITIVE(p_phase)
{
    lisp x = argv[0];

    NUMBER(x);
    if (lisp_is(x, LISP_DOUBLE))
        return lisp_double(lisp_as_double(x)->bits >> 63 ? PI_DOUBLE : 0);
    if (lisp_is_single(x))
        return lisp_single(lisp_single_bits(x) >> 31 ? PI_SINGLE : 0);
    if (!lisp_is(x, LISP_COMPLEX))
        return lisp_single(below_zero(x) ? PI_SINGLE : 0);
    return angle_of(lisp_as_complex(x)->imaginary, lisp_as_complex(x)->real);
}

/* A double float times a power of two, which is exact unless the answer
 * is smaller than the usual floats; and the power of two that a double
 * float begins at, one that is not zero. */
static uint64_t double_scaled(uint64_t bits, int by)
{
    int negative, exponent;
    uint64_t fraction;

    lisp_float_unpack(1, bits, &negative, &fraction, &exponent);
    if (fraction)
        lisp_float_pack(1, negative, fraction, exponent + by, &bits);
    return bits;
}

static int power_of(uint64_t bits)
{
    int negative, exponent;
    uint64_t fraction;

    lisp_float_unpack(1, bits, &negative, &fraction, &exponent);
    return exponent + 63;
}

/* One step of a sum of double floats that cannot fail: its numbers were
 * brought to a size first. */
static uint64_t double_sum(char which, uint64_t a, uint64_t b)
{
    uint64_t bits = 0;

    if (which == '+')
        lisp_float_add(1, a, b, &bits);
    else if (which == '-')
        lisp_float_subtract(1, a, b, &bits);
    else if (which == '*')
        lisp_float_multiply(1, a, b, &bits);
    else
        lisp_float_divide(1, a, b, &bits);
    return bits;
}

/* The two parts of a complex number as double floats, and the larger and
 * the smaller of their sizes. A real number is its own real part beside a
 * zero. Says 0 after failing. */
struct point {
    uint64_t x, y, larger, smaller;
};

static int point_of(lisp z, struct point *p)
{
    const uint64_t sign = 1ULL << 63;

    if (!float_bits(real_part(z), 1, &p->x) || !float_bits(imaginary_part(z), 1, &p->y))
        return 0;
    p->larger = p->x & ~sign;
    p->smaller = p->y & ~sign;
    if (p->larger < p->smaller) { /* two floats that are not below zero are in the order of their bits */
        p->larger = p->y & ~sign;
        p->smaller = p->x & ~sign;
    }
    return 1;
}

/* The square of the size of a complex number that was divided by 2^k: its
 * two parts are brought to a size by that power first, so that no square
 * is too large for a float or too small to keep its bits. */
static uint64_t square_of_size(const struct point *p, int k)
{
    uint64_t x = double_scaled(p->x, -k), y = double_scaled(p->y, -k);

    return double_sum('+', double_sum('*', x, x), double_sum('*', y, y));
}

/* Does the square of a double float lose bits by being too small for the
 * usual floats? It does when it is below the smallest of those and has a
 * bit below the last place that any float has, 2^-1074. */
static int square_loses(uint64_t bits, uint64_t square)
{
    int negative, exponent;
    uint64_t fraction;

    if (!(bits << 1) || square >= 0x0010000000000000ULL)
        return 0;
    lisp_float_unpack(1, bits, &negative, &fraction, &exponent);
    return 2 * (exponent + __builtin_ctzll(fraction)) < -1074;
}

/* The sum of the squares of the two parts, as SBCL has it (CSSQS in its
 * src/code/irrat.lisp): the sum itself and k = 0 as a rule. Where a square
 * is too large for a float, or one lost bits by being too small and the
 * sum is small as well, the parts are divided by a power of two first,
 * 2^k, the one that the larger part begins at, and the sum is that of the
 * squares of what is left. */
static uint64_t squares_of(const struct point *p, int *k)
{
    enum lisp_float_error error;
    uint64_t a = 0, b = 0, rho = 0;

    *k = 0;
    error = lisp_float_multiply(1, p->x, p->x, &a);
    if (!error)
        error = lisp_float_multiply(1, p->y, p->y, &b);
    if (!error)
        error = lisp_float_add(1, a, b, &rho);
    if (error || ((square_loses(p->x, a) || square_loses(p->y, b)) && rho < 0x001ffffffffffffeULL)) {
        *k = power_of(p->larger);
        rho = square_of_size(p, *k);
    }
    return rho;
}

/* The principal square root of a complex number, in SBCL's steps
 * (COMPLEX-SQRT in its src/code/irrat.lisp, which is Kahan's way), each
 * of them a sum of double floats that is rounded as SBCL's is: the answer
 * is two double floats, and two single ones unless the number held double
 * floats. With rho the root of (|x| + |z|) / 2, the root is rho and
 * y / (2 rho) for a real part x that is not below zero, and |y| / (2 rho)
 * and rho with the sign of y for one that is. */
static lisp complex_root(lisp z)
{
    const uint64_t sign = 1ULL << 63;
    int wide = is_wide(z), k;
    struct point p;
    uint64_t rho, root = 0, eta, nu;

    if (!point_of(z, &p))
        return NIL;
    lisp_float_function(LISP_FLOAT_ROOT, squares_of(&p, &k), &root);
    rho = double_sum('+', double_scaled(p.x & ~sign, -k), root);
    if (k & 1)
        k = (k - 1) / 2;
    else {
        k = k / 2 - 1;
        rho = double_sum('+', rho, rho);
    }
    lisp_float_function(LISP_FLOAT_ROOT, rho, &root);
    rho = double_scaled(root, k);
    eta = rho;
    nu = p.y;
    if (rho << 1) {
        nu = double_sum('/', double_sum('/', nu, rho), 0x4000000000000000ULL);
        if (p.x >> 63 && p.x << 1) { /* a real part below zero */
            eta = nu & ~sign;
            nu = rho | (p.y & sign);
        }
    }
    return lisp_complex(float_made(wide, LISP_FLOAT_FINE, eta), float_made(wide, LISP_FLOAT_FINE, nu));
}

/* The natural logarithm of a complex number, in SBCL's steps (COMPLEX-LOG
 * in the same file, Kahan's way again): the logarithm of its size as the
 * real part, and its angle as the imaginary one. The size's logarithm is
 * half that of the sum of the two squares, and where the parts were
 * divided by a power of two for that sum, that power's logarithm is
 * added. Close to the circle of the numbers whose size is 1, where the
 * logarithm is close to nothing, it is half the logarithm of 1 and what
 * the sum of the squares is more than 1, worked out without the 1. */
static lisp complex_logarithm(lisp z)
{
    const uint64_t one = 0x3ff0000000000000ULL, two = 0x4000000000000000ULL;
    int wide = is_wide(z), k;
    struct point p;
    enum lisp_float_error error;
    uint64_t a, rho, real = 0, angle = 0;

    if (!point_of(z, &p))
        return NIL;
    rho = squares_of(&p, &k);
    if (!k && p.larger > 0x3fe6a09e667f3bcdULL && (p.larger <= 0x3ff3333333333333ULL || rho < 0x4008000000000000ULL)) {
        a = double_sum('+', double_sum('*', double_sum('-', p.larger, one), double_sum('+', p.larger, one)),
                       double_sum('*', p.smaller, p.smaller));
        error = lisp_float_function(LISP_FLOAT_LOG1P, a, &real);
        if (!error)
            real = double_sum('/', real, two);
    } else {
        error = lisp_float_function(LISP_FLOAT_LOG, rho, &real);
        if (!error)
            real = double_sum('+', double_sum('/', real, two), double_sum('*', lisp_float_of_integer(1, k), LOG_OF_2));
    }
    if (!error)
        error = lisp_float_arctangent(p.y, p.x, &angle);
    if (error)
        return float_failed(error);
    return lisp_complex(float_made(wide, LISP_FLOAT_FINE, real), float_made(wide, LISP_FLOAT_FINE, angle));
}

/* (isqrt integer): the largest whole number whose square is no more. */
PRIMITIVE(p_isqrt)
{
    if (!lisp_is_integer(argv[0]) || lisp_integer_sign(argv[0]) < 0)
        return lisp_wants("an integer that is not below zero", "(INTEGER 0)", argv[0]);
    return lisp_integer_root(argv[0]);
}

/* (integer-length integer): how many bits an integer takes without its
 * sign. An integer below zero is the ones' complement of one that is not,
 * and the two are as long. */
PRIMITIVE(p_integer_length)
{
    ANY_INTEGER(argv[0]);
    return lisp_fixnum((int64_t)lisp_integer_length(argv[0]));
}

/* (numerator rational) and (denominator rational): the two integers of a
 * ratio, of which the first has the sign, and of an integer itself and 1. */
PRIMITIVE(p_numerator)
{
    if (!lisp_is_rational(argv[0]))
        return lisp_wants("a rational number", "RATIONAL", argv[0]);
    return lisp_is(argv[0], LISP_RATIO) ? lisp_as_ratio(argv[0])->numerator : argv[0];
}

PRIMITIVE(p_denominator)
{
    if (!lisp_is_rational(argv[0]))
        return lisp_wants("a rational number", "RATIONAL", argv[0]);
    return lisp_is(argv[0], LISP_RATIO) ? lisp_as_ratio(argv[0])->denominator : lisp_fixnum(1);
}

/* (rational number): a rational as it is, and of a float the rational
 * that it is, exactly: every float is an integer times a power of two.
 * (rationalize number) is the simplest rational that a float stands for,
 * the one with the smallest denominator among the numbers that are nearer
 * to this float than to any other: a tenth for 0.1, where RATIONAL gives
 * 13421773/134217728. */
PRIMITIVE(p_rational)
{
    lisp x = argv[0];

    if (lisp_is_rational(x))
        return x;
    if (!lisp_is_float(x))
        return lisp_wants("a real number", "REAL", x);
    return lisp_rational_of_float(lisp_is(x, LISP_DOUBLE), own_bits(x));
}

PRIMITIVE(p_rationalize)
{
    lisp x = argv[0];

    if (lisp_is_rational(x))
        return x;
    if (!lisp_is_float(x))
        return lisp_wants("a real number", "REAL", x);
    return lisp_rational_simplest(lisp_is(x, LISP_DOUBLE), own_bits(x));
}

/* A float taken apart and put together (Julio's issue #406). A float is a
 * sign, a fraction and a power of two, and these seven say which, each as
 * SBCL says it.
 *
 * (decode-float float) gives three values: the fraction as a float of the
 * same kind from a half to 1, the power of two that it is to be multiplied
 * by, and 1.0 or -1.0 for the sign. (integer-decode-float float) gives the
 * same three as integers: the fraction as a whole number of twenty-four
 * bits or fifty-three, the power of two that its last bit is worth, and 1
 * or -1. A float smaller than the usual ones has fewer bits, and a zero is
 * 0 and the power 0, with the sign that the zero has. */
#define FLOAT(x) \
    do { \
        if (!lisp_is_float(x)) \
            return lisp_wants("a float", "FLOAT", x); \
    } while (0)

static int float_negative(lisp x)
{
    return (int)(own_bits(x) >> (lisp_is(x, LISP_DOUBLE) ? 63 : 31) & 1);
}

/* 1.0 of a kind, or -1.0. */
static lisp float_one(int wide, int negative)
{
    uint64_t bits;

    lisp_float_pack(wide, negative, 1, 0, &bits);
    return float_of(wide, bits);
}

PRIMITIVE(p_decode_float)
{
    lisp x = argv[0];
    int wide = lisp_is(x, LISP_DOUBLE), negative, exponent;
    uint64_t fraction, bits;

    FLOAT(x);
    lisp_float_unpack(wide, own_bits(x), &negative, &fraction, &exponent);
    lisp_float_pack(wide, 0, fraction, -64, &bits); /* the first bit of the fraction is worth a half: nothing is rounded */
    lisp_values.count = 3;
    lisp_values.value[0] = float_of(wide, bits);
    lisp_values.value[1] = lisp_fixnum(fraction ? exponent + 64 : 0);
    lisp_values.value[2] = float_one(wide, negative);
    return lisp_values.value[0];
}

PRIMITIVE(p_integer_decode_float)
{
    lisp x = argv[0];
    int negative, exponent;
    uint64_t whole;

    FLOAT(x);
    lisp_float_decode(lisp_is(x, LISP_DOUBLE), own_bits(x), &negative, &whole, &exponent);
    lisp_values.count = 3;
    lisp_values.value[0] = lisp_fixnum((int64_t)whole);
    lisp_values.value[1] = lisp_fixnum(exponent);
    lisp_values.value[2] = lisp_fixnum(negative ? -1 : 1);
    return lisp_values.value[0];
}

/* (scale-float float integer): the float times two to that power, which
 * is exact unless the answer is smaller than the usual floats, where it is
 * the nearest one, and FLOATING-POINT-OVERFLOW when it is too large. A zero
 * stays the zero that it is. */
PRIMITIVE(p_scale_float)
{
    enum { FAR = 4000 }; /* no float is as many powers of two from another: the largest is 2^2098 times the smallest */
    lisp x = argv[0], by = argv[1];
    int wide = lisp_is(x, LISP_DOUBLE), negative, exponent;
    uint64_t fraction, bits;
    int64_t power;

    FLOAT(x);
    ANY_INTEGER(by);
    lisp_float_unpack(wide, own_bits(x), &negative, &fraction, &exponent);
    if (!fraction)
        return x;
    power = lisp_is_fixnum(by) ? lisp_fixnum_value(by) : lisp_integer_sign(by) * FAR;
    power = power > FAR ? FAR : power < -FAR ? -FAR : power;
    if (!lisp_float_pack(wide, negative, fraction, exponent + (int)power, &bits))
        return float_failed(LISP_FLOAT_OVERFLOW);
    return float_of(wide, bits);
}

/* (float-sign float [float]): 1.0 with the sign of the first float, or the
 * second float with it. A zero has a sign too. Of a single float and a
 * double one the answer is a double one, as it is in SBCL, which multiplies
 * the two. */
PRIMITIVE(p_float_sign)
{
    lisp x = argv[0];
    int wide = lisp_is(x, LISP_DOUBLE);
    uint64_t bits;

    FLOAT(x);
    if (argc == 1)
        return float_one(wide, float_negative(x));
    FLOAT(argv[1]);
    wide |= lisp_is(argv[1], LISP_DOUBLE);
    float_bits(argv[1], wide, &bits);
    bits = (bits & ~(1ULL << (wide ? 63 : 31))) | (uint64_t)float_negative(x) << (wide ? 63 : 31);
    return float_of(wide, bits);
}

/* (float-digits float): how many bits the fraction of such a float has,
 * 24 or 53. (float-precision float): how many of them this float has: as
 * many, fewer for one smaller than the usual floats, and none for a zero.
 * (float-radix float): what the digits of a float count in, which is 2. */
PRIMITIVE(p_float_digits)
{
    FLOAT(argv[0]);
    return lisp_fixnum(lisp_is(argv[0], LISP_DOUBLE) ? 53 : 24);
}

PRIMITIVE(p_float_precision)
{
    int negative, exponent;
    uint64_t whole;

    FLOAT(argv[0]);
    lisp_float_decode(lisp_is(argv[0], LISP_DOUBLE), own_bits(argv[0]), &negative, &whole, &exponent);
    return lisp_fixnum(whole ? 64 - __builtin_clzll(whole) : 0);
}

PRIMITIVE(p_float_radix)
{
    FLOAT(argv[0]);
    return lisp_fixnum(2);
}

/* The arcs and the hyperbolic functions (Julio's issue #415): ASIN, ACOS
 * and ATAN, SINH, COSH and TANH, ASINH, ACOSH and ATANH. float.c works
 * each out for a double float, and the steps around that are SBCL's (its
 * src/code/irrat.lisp), as they are for the root: a rational is made a
 * single float first, and the answer is a single float unless a double
 * one was given. Where the answer is no real number it is a complex one:
 * the arc sine and the arc cosine of a number outside -1 to 1, the
 * hyperbolic arc cosine of a number below 1 and the hyperbolic arc tangent
 * of one outside -1 to 1. Those, and each of the nine of a complex number,
 * are SBCL's steps too, which are Kahan's ("Branch Cuts for Complex
 * Elementary Functions", 1987), every sum in them rounded as SBCL's is. */
#define HALF_PI_DOUBLE 0x3ff921fb54442d18ULL /* 1.5707963267948966d0 */
#define HALF_PI_SINGLE 0x3fc90fdbu           /* 1.5707964 */

/* The parts of a number that a step before may have failed to make. */
static lisp real_after(lisp x)
{
    return x == NIL ? NIL : real_part(x);
}

static lisp imaginary_after(lisp x)
{
    return x == NIL ? NIL : imaginary_part(x);
}

static lisp negated_after(lisp x)
{
    return x == NIL ? NIL : negated(x);
}

static lisp conjugate_after(lisp z)
{
    return z == NIL ? NIL : lisp_complex(real_part(z), negated(imaginary_part(z)));
}

static lisp root_after(lisp z)
{
    return z == NIL ? NIL : complex_root(z);
}

/* i times a number, as SBCL makes it, (complex (- (imagpart z)) (realpart z)),
 * and a number divided by i, (complex (imagpart z) (- (realpart z))). */
static lisp times_i(lisp z)
{
    return lisp_complex(negated(imaginary_part(z)), real_part(z));
}

static lisp over_i(lisp z)
{
    return z == NIL ? NIL : lisp_complex(imaginary_part(z), negated(real_part(z)));
}

/* Is a real number from -1 to 1? */
static int within_one(lisp x)
{
    return order(x, lisp_fixnum(-1)) >= 0 && order(x, lisp_fixnum(1)) <= 0;
}

/* (atan (/ over under)), two real numbers, where SBCL has the division by
 * zero masked: a number that is not zero, divided by a zero that is a
 * float, is endless there, and the arc tangent of that is half of pi with
 * the two signs. */
static lisp arc_of_quotient(lisp over, lisp under)
{
    if (over == NIL || under == NIL)
        return NIL;
    if (lisp_is_float(under) && is_zero(under) && !is_zero(over)) {
        int negative = float_negative(under) != below_zero(over);

        return lisp_is(under, LISP_DOUBLE) || lisp_is(over, LISP_DOUBLE)
                   ? lisp_double(HALF_PI_DOUBLE | (uint64_t)negative << 63)
                   : lisp_single(HALF_PI_SINGLE | (uint32_t)negative << 31);
    }
    return float_function_after(LISP_FLOAT_ARCTANGENT, sum_of('/', over, under));
}

/* The two products that the sine and the cosine of a complex number are
 * made of, and their hyperbolic relations:
 * (complex (* (f x) (g y)) (* (h x) (k y))), the second product with the
 * other sign for the cosine. */
static lisp of_products(enum lisp_float_function f, enum lisp_float_function g, enum lisp_float_function h,
                        enum lisp_float_function k, lisp z, int negative)
{
    lisp x = lisp_as_complex(z)->real, y = lisp_as_complex(z)->imaginary, a, b, real, imaginary;

    a = float_function(f, x);
    b = float_function_after(g, a == NIL ? NIL : y);
    real = sum_after('*', a, b);
    a = float_function_after(h, real == NIL ? NIL : x);
    b = float_function_after(k, a == NIL ? NIL : y);
    imaginary = sum_after('*', a, b);
    return lisp_complex(real, negative ? negated_after(imaginary) : imaginary);
}

/* SBCL's COMPLEX-ASIN, COMPLEX-ACOS and COMPLEX-ACOSH, each of a complex
 * number or of a rational: the roots of 1 - z and 1 + z, or of z - 1 and
 * z + 1, and of their products one part each, of which one is the arc
 * tangent of a quotient and the other a hyperbolic arc sine. */
static lisp complex_arcsine(lisp z)
{
    lisp one = lisp_fixnum(1), below, above, real, imaginary;

    below = root_after(sum_of('-', one, z));
    above = below == NIL ? NIL : root_after(sum_of('+', one, z));
    real = arc_of_quotient(real_part(z), real_after(sum_after('*', below, above)));
    imaginary = real == NIL ? NIL : imaginary_after(sum_after('*', conjugate_after(below), above));
    return lisp_complex(real, float_function_after(LISP_FLOAT_ASINH, imaginary));
}

static lisp complex_arccosine(lisp z)
{
    lisp one = lisp_fixnum(1), below, above, real, imaginary;

    above = root_after(sum_of('+', one, z));
    below = above == NIL ? NIL : root_after(sum_of('-', one, z));
    real = sum_after('*', lisp_fixnum(2), arc_of_quotient(real_after(below), real_after(above)));
    imaginary = real == NIL ? NIL : imaginary_after(sum_after('*', conjugate_after(above), below));
    return lisp_complex(real, float_function_after(LISP_FLOAT_ASINH, imaginary));
}

static lisp complex_arccosh(lisp z)
{
    lisp one = lisp_fixnum(1), less, more, real, imaginary;

    less = root_after(sum_of('-', z, one));
    more = less == NIL ? NIL : root_after(sum_of('+', z, one));
    real = float_function_after(LISP_FLOAT_ASINH, real_after(sum_after('*', conjugate_after(less), more)));
    imaginary = real == NIL ? NIL : arc_of_quotient(imaginary_after(less), real_after(more));
    return lisp_complex(real, sum_after('*', lisp_fixnum(2), imaginary));
}

/* SBCL's COMPLEX-ATANH, of a complex number or of a rational, in double
 * floats: (log(1 + z) - log(1 - z)) / 2 with the real part brought to the
 * right of zero first. Far out it is 1 / z beside half of pi; at x = 1,
 * where the logarithm is endless, it stops at about 176; and anywhere
 * else it is a quarter of the logarithm of 1 and 4x / ((1 - x)^2 + y^2),
 * and half the angle of the point (1 - x^2 - y^2, 2y). No step of it can
 * fail: theta and rho keep every square inside the floats. */
static lisp complex_arctanh(lisp z)
{
    const uint64_t sign = 1ULL << 63, one = 0x3ff0000000000000ULL, two = 0x4000000000000000ULL,
                   four = 0x4010000000000000ULL, half = 0x3fe0000000000000ULL, quarter = 0x3fd0000000000000ULL,
                   theta = 0x5fcfffffffffffffULL, /* a quarter of the root of the largest float */
                   rho = 0x2010000000000001ULL;   /* and four divided by that root */
    int wide = is_wide(z);
    uint64_t rp, ip, flip, x, y, size, eta = 0, nu = 0, r, d, t1, t2, a = 0;

    if (!float_bits(real_part(z), 1, &rp) || !float_bits(imaginary_part(z), 1, &ip))
        return NIL;
    flip = rp & sign;     /* beta is 1 with the sign of the real part: */
    x = rp ^ flip;        /* beta times the real part, */
    y = ip ^ sign ^ flip; /* and beta times the imaginary part with the other sign */
    size = y & ~sign;
    if (x > theta || size > theta) { /* two floats that are not below zero are in the order of their bits */
        nu = HALF_PI_DOUBLE | (y & sign);
        if (x > size) {
            r = double_sum('/', y, x);
            d = double_sum('+', one, double_sum('*', r, r));
            eta = double_sum('/', double_sum('/', one, x), d);
        } else {
            r = double_sum('/', x, y);
            d = double_sum('+', one, double_sum('*', r, r));
            eta = double_sum('/', double_sum('/', r, y), d);
        }
    } else if (x == one) {
        t1 = double_sum('+', four, double_sum('*', y, y));
        t2 = double_sum('+', size, rho);
        lisp_float_function(LISP_FLOAT_ROOT, t1, &a);
        lisp_float_function(LISP_FLOAT_ROOT, a, &t1);
        lisp_float_function(LISP_FLOAT_ROOT, t2, &a);
        lisp_float_function(LISP_FLOAT_LOG, double_sum('/', t1, a), &eta);
        lisp_float_function(LISP_FLOAT_ARCTANGENT, double_sum('*', half, t2), &a);
        nu = double_sum('*', half, double_sum('+', HALF_PI_DOUBLE, a) | (y & sign));
    } else {
        t1 = double_sum('+', size, rho);
        t1 = double_sum('*', t1, t1);
        d = double_sum('-', one, x);
        r = double_sum('/', double_sum('*', four, x), double_sum('+', double_sum('*', d, d), t1));
        lisp_float_function(LISP_FLOAT_LOG1P, r, &a);
        eta = double_sum('*', quarter, a);
        r = double_sum('-', double_sum('*', d, double_sum('+', one, x)), t1);
        lisp_float_arctangent(double_sum('*', two, y), r, &a);
        nu = double_sum('*', half, a);
    }
    return lisp_complex(float_made(wide, LISP_FLOAT_FINE, eta ^ flip),
                        float_made(wide, LISP_FLOAT_FINE, nu ^ flip ^ sign));
}

/* SBCL's COMPLEX-TANH, in double floats, which is Kahan's way: with t the
 * tangent of y, s the hyperbolic sine of x and beta = 1 + t^2, the answer
 * is beta * root(1 + s^2) * s and t, each divided by 1 + beta * s^2. From
 * 22 on either way the real part is 1 to the last bit, and the imaginary
 * one is 4 * sin y * cos y / e^2|x|. No step of it can fail. */
static lisp complex_tanh(lisp z)
{
    const uint64_t sign = 1ULL << 63, one = 0x3ff0000000000000ULL, four = 0x4010000000000000ULL;
    int wide = is_wide(z);
    struct point p;
    uint64_t real, imaginary, sine = 0, cosine = 0, tangent = 0, s = 0, down = 0, rho = 0, beta, under;

    if (!point_of(z, &p))
        return NIL;
    if ((p.x & ~sign) >= 0x4036000000000000ULL) { /* 22.0d0 */
        lisp_float_function(LISP_FLOAT_EXP, p.x | sign, &down);
        lisp_float_function(LISP_FLOAT_SINE, p.y, &sine);
        lisp_float_function(LISP_FLOAT_COSINE, p.y, &cosine);
        real = one | (p.x & sign);
        imaginary = double_sum('*', double_sum('*', double_sum('*', double_sum('*', four, sine), cosine), down), down);
    } else {
        lisp_float_function(LISP_FLOAT_TANGENT, p.y, &tangent);
        beta = double_sum('+', one, double_sum('*', tangent, tangent));
        lisp_float_function(LISP_FLOAT_SINH, p.x, &s);
        lisp_float_function(LISP_FLOAT_ROOT, double_sum('+', one, double_sum('*', s, s)), &rho);
        under = double_sum('+', one, double_sum('*', double_sum('*', beta, s), s));
        real = double_sum('/', double_sum('*', double_sum('*', beta, rho), s), under);
        imaginary = double_sum('/', tangent, under);
    }
    return lisp_complex(float_made(wide, LISP_FLOAT_FINE, real), float_made(wide, LISP_FLOAT_FINE, imaginary));
}

/* The hyperbolic tangent of any number, and the tangent of a complex one,
 * which is that of i times the number, divided by i. */
static lisp tanh_of(lisp x)
{
    return x == NIL ? NIL : lisp_is(x, LISP_COMPLEX) ? complex_tanh(x) : float_function(LISP_FLOAT_TANH, x);
}

static lisp tangent_of(lisp z)
{
    return over_i(tanh_of(times_i(z)));
}

PRIMITIVE(p_asin)
{
    lisp x = argv[0];

    NUMBER(x);
    if (lisp_is(x, LISP_COMPLEX))
        return complex_arcsine(x);
    if (within_one(x))
        return float_function(LISP_FLOAT_ARCSINE, x);
    return complex_arcsine(lisp_is_float(x) ? lisp_complex(x, lisp_fixnum(0)) : x);
}

PRIMITIVE(p_acos)
{
    lisp x = argv[0];

    NUMBER(x);
    if (lisp_is(x, LISP_COMPLEX))
        return complex_arccosine(x);
    if (within_one(x))
        return float_function(LISP_FLOAT_ARCCOSINE, x);
    return complex_arccosine(lisp_is_float(x) ? lisp_complex(x, lisp_fixnum(0)) : x);
}

/* (atan y [x]): the angle whose tangent y is, or with x the angle of the
 * point (x, y), which no complex number has. */
PRIMITIVE(p_atan)
{
    lisp y = argv[0];

    if (argc > 1) {
        REAL(y);
        REAL(argv[1]);
        return angle_of(y, argv[1]);
    }
    NUMBER(y);
    if (lisp_is(y, LISP_COMPLEX)) /* SBCL's COMPLEX-ATAN: the hyperbolic arc tangent of i times the number, divided by i */
        return over_i(complex_arctanh(times_i(y)));
    return float_function(LISP_FLOAT_ARCTANGENT, y);
}

PRIMITIVE(p_sinh)
{
    lisp x = argv[0];

    NUMBER(x);
    if (!lisp_is(x, LISP_COMPLEX))
        return float_function(LISP_FLOAT_SINH, x);
    return of_products(LISP_FLOAT_SINH, LISP_FLOAT_COSINE, LISP_FLOAT_COSH, LISP_FLOAT_SINE, x, 0);
}

PRIMITIVE(p_cosh)
{
    lisp x = argv[0];

    NUMBER(x);
    if (!lisp_is(x, LISP_COMPLEX))
        return float_function(LISP_FLOAT_COSH, x);
    return of_products(LISP_FLOAT_COSH, LISP_FLOAT_COSINE, LISP_FLOAT_SINH, LISP_FLOAT_SINE, x, 0);
}

PRIMITIVE(p_tanh)
{
    NUMBER(argv[0]);
    return tanh_of(argv[0]);
}

PRIMITIVE(p_asinh)
{
    lisp x = argv[0];

    NUMBER(x);
    if (lisp_is(x, LISP_COMPLEX)) /* SBCL's COMPLEX-ASINH: the arc sine of i times the number, divided by i */
        return over_i(complex_arcsine(times_i(x)));
    return float_function(LISP_FLOAT_ASINH, x);
}

PRIMITIVE(p_acosh)
{
    lisp x = argv[0];

    NUMBER(x);
    if (lisp_is(x, LISP_COMPLEX))
        return complex_arccosh(x);
    if (order(x, lisp_fixnum(1)) >= 0)
        return float_function(LISP_FLOAT_ACOSH, x);
    return complex_arccosh(lisp_is_float(x) ? lisp_complex(x, lisp_fixnum(0)) : x);
}

PRIMITIVE(p_atanh)
{
    lisp x = argv[0];

    NUMBER(x);
    if (lisp_is(x, LISP_COMPLEX))
        return complex_arctanh(x);
    if (within_one(x))
        return float_function(LISP_FLOAT_ATANH, x);
    return complex_arctanh(lisp_is_float(x) ? lisp_complex(x, lisp_fixnum(0)) : x);
}

/* (%gcd a b): the greatest integer that divides both, which is never
 * below zero. GCD is made of it (lisp/boot.lisp). */
PRIMITIVE(p_gcd)
{
    ANY_INTEGER(argv[0]);
    ANY_INTEGER(argv[1]);
    return lisp_integer_gcd(argv[0], argv[1]);
}

/* (%times count): the count, when it is an integer. DOTIMES hands its
 * count through here when a loop begins (lisp/boot.lisp): a float is a
 * number that < takes as well, and the loop would go round until its
 * variable was past it. It is here and not in Lisp because every loop of
 * the world pays for it: one call of a function in C is what the loop has
 * more to compile and to run, where a function in Lisp is a safe point at
 * every start, and the same look written out into the loop four forms. */
PRIMITIVE(p_times)
{
    if (!lisp_is_integer(argv[0]))
        return lisp_type_error(argv[0], lisp_type("INTEGER"), "DOTIMES counts up to an integer, and ~S is not one",
                               argv[0]);
    return argv[0];
}

/* Is every argument to the one after it as the three flags allow? Real
 * numbers only: a complex number is neither less nor more than another. */
static lisp compare(unsigned argc, lisp *argv, int less, int same, int greater)
{
    for (unsigned i = 0; i < argc; i++)
        REAL(argv[i]);
    for (unsigned i = 0; i + 1 < argc; i++) {
        int how = order(argv[i], argv[i + 1]);

        if (!(how < 0 ? less : how ? greater : same))
            return NIL;
    }
    return T;
}

/* Are two numbers the same number? Two real ones when neither is the
 * smaller, and a complex one and another number when their real parts
 * are the same and their imaginary parts are, of which a real number's is
 * zero. */
static int same_numbers(lisp a, lisp b)
{
    if (!lisp_is(a, LISP_COMPLEX) && !lisp_is(b, LISP_COMPLEX))
        return !order(a, b);
    return !order(real_part(a), real_part(b)) &&
           !order(lisp_is(a, LISP_COMPLEX) ? lisp_as_complex(a)->imaginary : lisp_fixnum(0),
                  lisp_is(b, LISP_COMPLEX) ? lisp_as_complex(b)->imaginary : lisp_fixnum(0));
}

PRIMITIVE(p_same)
{
    for (unsigned i = 0; i < argc; i++)
        NUMBER(argv[i]);
    for (unsigned i = 0; i + 1 < argc; i++)
        if (!same_numbers(argv[i], argv[i + 1]))
            return NIL;
    return T;
}

PRIMITIVE(p_less)
{
    return compare(argc, argv, 1, 0, 0);
}

PRIMITIVE(p_greater)
{
    return compare(argc, argv, 0, 0, 1);
}

PRIMITIVE(p_at_most)
{
    return compare(argc, argv, 1, 1, 0);
}

PRIMITIVE(p_at_least)
{
    return compare(argc, argv, 0, 1, 1);
}

PRIMITIVE(p_different)
{
    for (unsigned i = 0; i < argc; i++)
        NUMBER(argv[i]);
    for (unsigned i = 0; i < argc; i++)
        for (unsigned j = i + 1; j < argc; j++)
            if (same_numbers(argv[i], argv[j]))
                return NIL;
    return T;
}

/* The bits of integers, combined place by place. Those of two fixnums can
 * be combined as the words they are: the tag bit is 0 in both, and stays
 * 0. An integer below zero has a 1 in every place above its size, however
 * long it is (integer.c). */
static lisp combined(char how, lisp bits, unsigned argc, lisp *argv)
{
    for (unsigned i = 0; i < argc && bits != NIL; i++) {
        ANY_INTEGER(argv[i]);
        bits = lisp_integer_bits(how, bits, argv[i]);
    }
    return bits;
}

PRIMITIVE(p_logand)
{
    return combined('&', lisp_fixnum(-1), argc, argv);
}

PRIMITIVE(p_logior)
{
    return combined('|', lisp_fixnum(0), argc, argv);
}

PRIMITIVE(p_logxor)
{
    return combined('^', lisp_fixnum(0), argc, argv);
}

PRIMITIVE(p_lognot)
{
    ANY_INTEGER(argv[0]);
    return lisp_is_fixnum(argv[0]) ? ~argv[0] & ~1ULL : lisp_integer_subtract(lisp_fixnum(-1), argv[0]);
}

/* (ash integer count): the integer moved up by so many bits, or down by
 * so many when the count is below zero. A count that is no fixnum moves
 * every bit out at the low end, or is more than the heap has room for. */
PRIMITIVE(p_ash)
{
    ANY_INTEGER(argv[0]);
    ANY_INTEGER(argv[1]);
    if (lisp_is_fixnum(argv[1]))
        return lisp_integer_shift(argv[0], lisp_fixnum_value(argv[1]));
    if (lisp_integer_sign(argv[1]) < 0 || argv[0] == lisp_fixnum(0))
        return lisp_fixnum(lisp_integer_sign(argv[0]) < 0 ? -1 : 0);
    return lisp_fail_as("STORAGE-CONDITION", NULL, 0, "the heap is full: there is no room for an integer that large");
}

/* Characters, strings and vectors. */
PRIMITIVE(p_char_code)
{
    if (!lisp_is_character(argv[0]))
        return lisp_wants("a character", "CHARACTER", argv[0]);
    return lisp_fixnum(lisp_character_code(argv[0]));
}

PRIMITIVE(p_code_char)
{
    int64_t code;

    if (lisp_is(argv[0], LISP_BIGNUM)) /* past every code, as a fixnum above the limit is */
        return NIL;
    INTEGER(argv[0]);
    code = lisp_fixnum_value(argv[0]);
    if (code < 0 || code >= LISP_CODE_LIMIT || (code & ~0x7ffLL) == 0xd800)
        return NIL;
    return lisp_character((uint32_t)code);
}

/* What a string, a symbol or a character stands for where a string is
 * wanted, or 0 after failing. */
static lisp string_of(lisp x)
{
    uint32_t c = lisp_character_code(x);

    x = lisp_plain(x); /* a string with a fill pointer: the part of it that counts */
    if (lisp_is(x, LISP_STRING))
        return x;
    if (lisp_is_symbol(x))
        return lisp_as_symbol(x)->name;
    if (lisp_is_character(x))
        return lisp_make_string(&c, 1);
    lisp_wants("a string, a symbol or a character", "(OR STRING SYMBOL CHARACTER)", x);
    return 0;
}

/* (string x). A string is itself, whichever kind of string it is: one with a fill pointer, one that can grow,
 * one that shares the characters of another, and a vector of the element type NIL, which holds nothing. The
 * functions that take a name make a simple string of such a string themselves (lisp_plain). */
PRIMITIVE(p_string)
{
    const uint32_t *chars;
    uint64_t length;
    lisp string;

    if (string_of_nothing(argv[0], 0) || lisp_string_chars(argv[0], &chars, &length))
        return argv[0];
    string = string_of(argv[0]);
    return string ? string : NIL;
}

/* The comparisons of strings, (string< a b :start1 :end1 :start2 :end2)
 * and its eleven relations. Each holds a part of one string against a
 * part of another, a character at a time. The two differ at the first
 * place where their characters do, or where one part ends and the other
 * goes on, and the lesser one is the part that ends there, or the one
 * whose character has the lesser code. STRING= and STRING-EQUAL say T or
 * NIL. The others say where that place is in the first string, counted
 * from the start of the string and not of the part, or NIL when the
 * answer is no; for two parts that are the same it is where the first
 * one ends.
 *
 * The six with a word for a name take a capital and its small letter for
 * one character. They go by the small letter, as SBCL does, which shows in
 * the six characters that ASCII has between its two alphabets. The folding
 * is of all the letters that have a case, not of ASCII alone (issue #205).
 *
 * The keywords are read here and not by the evaluator, so a call with two
 * strings and nothing else costs what it did when that was all there
 * was. The first of a keyword that comes twice is the one that counts,
 * and :ALLOW-OTHER-KEYS does what it does for a function in Lisp. */
/* The distance from a character beyond ASCII to its other case, by the
 * tables of tools/characters.py: a run says a first code, a last code and
 * one distance, and the list holds a code and its distance for each that no
 * run covers. Both are sorted, so a look is two binary searches. A
 * character has another case when its simple mapping goes there and back,
 * which is SBCL's rule for BOTH-CASE-P (issue #205). The few titlecase
 * characters go through neither, so they keep their case here. */
static int32_t case_delta(uint32_t c, const struct lisp_case_run *runs, unsigned nruns,
                          const struct lisp_case_one *list, unsigned nlist)
{
    unsigned lo = 0, hi = nruns;

    while (lo < hi) {
        unsigned mid = (lo + hi) / 2;

        if (c < runs[mid].start)
            hi = mid;
        else if (c > runs[mid].end)
            lo = mid + 1;
        else
            return runs[mid].delta;
    }
    for (lo = 0, hi = nlist; lo < hi;) {
        unsigned mid = (lo + hi) / 2;

        if (c < list[mid].code)
            hi = mid;
        else if (c > list[mid].code)
            lo = mid + 1;
        else
            return list[mid].delta;
    }
    return 0;
}

static uint32_t upper(uint32_t c)
{
    if (c < 0x80)
        return c >= 'a' && c <= 'z' ? c - ('a' - 'A') : c;
    return (uint32_t)((int32_t)c + case_delta(c, lisp_upcase_runs, LISP_UPCASE_RUNS, lisp_upcase_list, LISP_UPCASE_LIST));
}

static uint32_t lower(uint32_t c)
{
    if (c < 0x80)
        return c >= 'A' && c <= 'Z' ? c + ('a' - 'A') : c;
    return (uint32_t)((int32_t)c + case_delta(c, lisp_downcase_runs, LISP_DOWNCASE_RUNS, lisp_downcase_list, LISP_DOWNCASE_LIST));
}

/* Whether a character is a letter, of the general categories Lu, Ll, Lt, Lm
 * and Lo, as SBCL's ALPHA-CHAR-P is (issue #382). A letter beyond ASCII need
 * have no case: a Han character and the German ss are letters and neither
 * an upper-case nor a lower-case one. The letters beyond ASCII are the
 * ranges of tools/characters.py. */
static int is_letter(uint32_t c)
{
    unsigned lo = 0, hi = LISP_LETTER_RANGES;

    if (c < 0x80)
        return (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z');
    while (lo < hi) {
        unsigned mid = (lo + hi) / 2;

        if (c < lisp_letter_ranges[mid].start)
            hi = mid;
        else if (c > lisp_letter_ranges[mid].end)
            lo = mid + 1;
        else
            return 1;
    }
    return 0;
}

/* What a character is worth as a decimal digit, from 0 to 9, or -1 when it
 * is none. The digits of other scripts are the category Nd, which comes ten
 * codes in a row for each script; a block of tools/characters.py says the
 * code of the zero, so a value is the code less the zero's (issue #382). */
static int digit_value(uint32_t c)
{
    unsigned lo = 0, hi = LISP_DIGIT_BLOCKS;

    if (c >= '0' && c <= '9')
        return (int)(c - '0');
    if (c < 0x80)
        return -1;
    while (lo < hi) {
        unsigned mid = (lo + hi) / 2;

        if (c < lisp_digit_blocks[mid])
            hi = mid;
        else if (c >= lisp_digit_blocks[mid] + 10)
            lo = mid + 1;
        else
            return (int)(c - lisp_digit_blocks[mid]);
    }
    return -1;
}

enum { LESS = 1, SAME = 2, MORE = 4, FOLD = 8, TRUTH = 16 }; /* the outcomes that are a yes, and how to look and to answer */

static int keyword_named(lisp x, const char *name)
{
    const struct lisp_string *s;
    uint64_t i = 0, length;

    if (!lisp_is_symbol(x) || lisp_as_symbol(x)->package != lisp_roots.keyword)
        return 0;
    s = lisp_as_string(lisp_as_symbol(x)->name);
    for (length = lisp_length(s->header); i < length && name[i]; i++)
        if (s->chars[i] != (uint32_t)name[i])
            return 0;
    return i == length && !name[i];
}

static lisp compare_strings(const char *name, unsigned how, unsigned argc, lisp *argv)
{
    static const char *const keys[] = { "START1", "END1", "START2", "END2", "ALLOW-OTHER-KEYS" };
    enum { KEYS = sizeof keys / sizeof keys[0] };
    lisp string[2], given[KEYS] = { lisp_fixnum(0), NIL, lisp_fixnum(0), NIL, NIL };
    const uint32_t *chars[2];
    uint64_t bound[4], i, j;
    uint32_t x = 0, y = 0;
    unsigned k, key, seen = 0, stranger = 0, outcome;

    string[0] = string_of(argv[0]);
    string[1] = string[0] ? string_of(argv[1]) : 0;
    if (!string[1])
        return NIL;
    if (argc & 1)
        return lisp_fail_as("PROGRAM-ERROR", NULL, 0, "~Z got an odd number of keyword arguments", name);
    for (k = 2; k < argc; k += 2) {
        for (key = 0; key < KEYS && !keyword_named(argv[k], keys[key]); key++)
            ;
        if (key == KEYS) {
            if (!stranger)
                stranger = k;
        } else if (!(seen >> key & 1)) {
            seen |= 1u << key;
            given[key] = argv[k + 1];
        }
    }
    if (stranger && given[KEYS - 1] == NIL)
        return lisp_fail_as("PROGRAM-ERROR", NULL, 0, "~Z does not take the keyword argument ~S", name, argv[stranger]);
    for (k = 0; k < 2; k++) {
        const struct lisp_string *s = lisp_as_string(string[k]);
        lisp start = given[2 * k], end = given[2 * k + 1];

        if (end == NIL)
            end = lisp_fixnum((int64_t)lisp_length(s->header));
        if (!lisp_is_fixnum(start) || !lisp_is_fixnum(end) || lisp_fixnum_value(start) < 0 ||
            lisp_fixnum_value(start) > lisp_fixnum_value(end) || (uint64_t)lisp_fixnum_value(end) > lisp_length(s->header))
            return no_part(string[k], start, end, lisp_length(s->header));
        chars[k] = s->chars;
        bound[2 * k] = (uint64_t)lisp_fixnum_value(start);
        bound[2 * k + 1] = (uint64_t)lisp_fixnum_value(end);
    }
    for (i = bound[0], j = bound[2]; i < bound[1] && j < bound[3]; i++, j++) {
        x = how & FOLD ? lower(chars[0][i]) : chars[0][i];
        y = how & FOLD ? lower(chars[1][j]) : chars[1][j];
        if (x != y)
            break;
    }
    if (i < bound[1] && j < bound[3])
        outcome = x < y ? LESS : MORE;
    else
        outcome = i < bound[1] ? MORE : j < bound[3] ? LESS : SAME;
    if (!(how & outcome))
        return NIL;
    return how & TRUTH ? T : lisp_fixnum((int64_t)i);
}

#define COMPARISON(function, name, how) \
    PRIMITIVE(function) \
    { \
        return compare_strings(name, how, argc, argv); \
    }

COMPARISON(p_string_same, "STRING=", SAME | TRUTH)
COMPARISON(p_string_differs, "STRING/=", LESS | MORE)
COMPARISON(p_string_less, "STRING<", LESS)
COMPARISON(p_string_more, "STRING>", MORE)
COMPARISON(p_string_not_more, "STRING<=", LESS | SAME)
COMPARISON(p_string_not_less, "STRING>=", MORE | SAME)
COMPARISON(p_string_equal, "STRING-EQUAL", SAME | TRUTH | FOLD)
COMPARISON(p_string_not_equal, "STRING-NOT-EQUAL", LESS | MORE | FOLD)
COMPARISON(p_string_lessp, "STRING-LESSP", LESS | FOLD)
COMPARISON(p_string_greaterp, "STRING-GREATERP", MORE | FOLD)
COMPARISON(p_string_not_greaterp, "STRING-NOT-GREATERP", LESS | SAME | FOLD)
COMPARISON(p_string_not_lessp, "STRING-NOT-LESSP", MORE | SAME | FOLD)

PRIMITIVE(p_string_append)
{
    uint64_t length = 0, at = 0;
    lisp string;

    const uint32_t *chars;
    uint64_t n;

    for (unsigned i = 0; i < argc; i++) {
        if (!lisp_string_chars(argv[i], &chars, &n))
            return lisp_wants("a string", "STRING", argv[i]);
        length += n;
    }
    if (!lisp_heap_room(1 + (length + 1) / 2))
        return no_room();
    string = lisp_make_string(NULL, length);
    for (unsigned i = 0; i < argc; i++) {
        lisp_string_chars(argv[i], &chars, &n);
        memcpy(lisp_as_string(string)->chars + at, chars, n * sizeof chars[0]);
        at += n;
    }
    return string;
}

/* (%join strings): the strings of a list as one string. What a program
 * has written to a string stream, or to a file, is a list of the strings
 * it wrote, which can be more of them than a function can be given as
 * arguments: the evaluator's stack would have to hold them all. */
PRIMITIVE(p_join)
{
    uint64_t length = 0, at = 0;
    lisp string, list;

    const uint32_t *chars;
    uint64_t n;

    for (list = argv[0]; lisp_is_cons(list); list = lisp_as_cons(list)->cdr) {
        if (!lisp_string_chars(lisp_as_cons(list)->car, &chars, &n))
            return lisp_wants("a list of strings", NULL, argv[0]);
        length += n;
    }
    if (list != NIL)
        return lisp_wants("a list of strings", NULL, argv[0]);
    if (!lisp_heap_room(1 + (length + 1) / 2))
        return no_room();
    string = lisp_make_string(NULL, length);
    for (list = argv[0]; lisp_is_cons(list); list = lisp_as_cons(list)->cdr) {
        lisp_string_chars(lisp_as_cons(list)->car, &chars, &n);
        memcpy(lisp_as_string(string)->chars + at, chars, n * sizeof chars[0]);
        at += n;
    }
    return string;
}

/* Letters in capitals, or in small letters: every letter that has a case,
 * by the tables of tools/characters.py (issue #205). A character alone, and
 * a new string of what a string, a symbol or a character stands for. */
static lisp recased(lisp x, uint32_t (*recase)(uint32_t))
{
    lisp from = string_of(x), string;
    uint64_t length;

    if (!from)
        return NIL;
    length = lisp_length(lisp_as_string(from)->header);
    if (!lisp_heap_room(1 + (length + 1) / 2))
        return no_room();
    string = lisp_make_string(lisp_as_string(from)->chars, length);
    for (uint64_t i = 0; i < length; i++)
        lisp_as_string(string)->chars[i] = recase(lisp_as_string(string)->chars[i]);
    return string;
}

PRIMITIVE(p_string_upcase)
{
    return recased(argv[0], upper);
}

PRIMITIVE(p_string_downcase)
{
    return recased(argv[0], lower);
}

PRIMITIVE(p_char_upcase)
{
    if (!lisp_is_character(argv[0]))
        return lisp_wants("a character", "CHARACTER", argv[0]);
    return lisp_character(upper(lisp_character_code(argv[0])));
}

PRIMITIVE(p_char_downcase)
{
    if (!lisp_is_character(argv[0]))
        return lisp_wants("a character", "CHARACTER", argv[0]);
    return lisp_character(lower(lisp_character_code(argv[0])));
}

/* The comparisons of characters: CHAR= and its eleven relations, each for
 * any number of characters. Every argument has to be a character, also
 * one that stands behind the pair which decides. The six with a word for
 * a name take a capital and its small letter for one character, and go by
 * the small letter as the comparisons of strings do. CHAR/= and
 * CHAR-NOT-EQUAL hold every character against every other, and the rest
 * hold each against the next. */
static lisp compare_characters(unsigned how, unsigned argc, lisp *argv)
{
    int every = (how & (LESS | MORE)) == (LESS | MORE);

    for (unsigned i = 0; i < argc; i++)
        if (!lisp_is_character(argv[i]))
            return lisp_wants("a character", "CHARACTER", argv[i]);
    for (unsigned i = 0; i + 1 < argc; i++)
        for (unsigned j = i + 1; j < (every ? argc : i + 2); j++) {
            uint32_t a = lisp_character_code(argv[i]), b = lisp_character_code(argv[j]);

            if (how & FOLD) {
                a = lower(a);
                b = lower(b);
            }
            if (!(how & (a < b ? LESS : a == b ? SAME : MORE)))
                return NIL;
        }
    return T;
}

#define CHARACTER_COMPARISON(function, how) \
    PRIMITIVE(function) \
    { \
        return compare_characters(how, argc, argv); \
    }

CHARACTER_COMPARISON(p_char_same, SAME)
CHARACTER_COMPARISON(p_char_differs, LESS | MORE)
CHARACTER_COMPARISON(p_char_less, LESS)
CHARACTER_COMPARISON(p_char_more, MORE)
CHARACTER_COMPARISON(p_char_not_more, LESS | SAME)
CHARACTER_COMPARISON(p_char_not_less, MORE | SAME)
CHARACTER_COMPARISON(p_char_equal, SAME | FOLD)
CHARACTER_COMPARISON(p_char_not_equal, LESS | MORE | FOLD)
CHARACTER_COMPARISON(p_char_lessp, LESS | FOLD)
CHARACTER_COMPARISON(p_char_greaterp, MORE | FOLD)
CHARACTER_COMPARISON(p_char_not_greaterp, LESS | SAME | FOLD)
CHARACTER_COMPARISON(p_char_not_lessp, MORE | SAME | FOLD)

/* CHARACTER: the character that a string or a symbol of one character
 * stands for, and a character itself. */
PRIMITIVE(p_character)
{
    lisp x = lisp_plain(argv[0]);
    const struct lisp_string *s = NULL;

    if (lisp_is_character(x))
        return x;
    if (lisp_is(x, LISP_STRING))
        s = lisp_as_string(x);
    else if (lisp_is_symbol(x))
        s = lisp_as_string(lisp_as_symbol(x)->name);
    if (s && lisp_length(s->header) == 1)
        return lisp_character(s->chars[0]);
    return lisp_wants("a character, or a string or a symbol of one character", "CHARACTER", argv[0]);
}

/* CHAR-NAME and NAME-CHAR: the name that the printer writes after #\ for
 * a character which no ink shows, and the character that the reader takes
 * such a name for (lisp_character_names, read.c). A control character
 * that the table has no name for is U+ and its code in hexadecimal, as
 * the printer writes it. A standard character that ink shows, ! to ~,
 * has the name that Unicode gives it (lisp_graphic_names, read.c), as in
 * SBCL: the ANSI test suite names 82 of its tests after CHAR-NAME. Every
 * other character that ink shows has no name, and a name that nothing
 * has is NIL. NAME-CHAR takes a name in either case. */
PRIMITIVE(p_char_name)
{
    static const char digits[] = "0123456789ABCDEF";
    uint32_t code, name[LISP_TOKEN_MAX];
    uint64_t length = 0;

    if (!lisp_is_character(argv[0]))
        return lisp_wants("a character", "CHARACTER", argv[0]);
    code = lisp_character_code(argv[0]);
    for (const struct lisp_character_name *n = lisp_character_names; n->name; n++)
        if (n->code == code) {
            while (n->name[length]) {
                name[length] = (uint8_t)n->name[length];
                length++;
            }
            return lisp_make_string(name, length);
        }
    if (code >= '!' && code < '!' + LISP_GRAPHIC_NAMES) {
        const char *graphic = lisp_graphic_names[code - '!'];

        while (graphic[length]) {
            name[length] = (uint8_t)graphic[length];
            length++;
        }
        return lisp_make_string(name, length);
    }
    if (code >= ' ' && !(code >= 0x7f && code < 0xa0))
        return NIL;
    name[length++] = 'U';
    name[length++] = '+';
    if (code >= 0x10)
        name[length++] = (uint8_t)digits[code >> 4];
    name[length++] = (uint8_t)digits[code & 0xf];
    return lisp_make_string(name, length);
}

PRIMITIVE(p_name_char)
{
    lisp string = string_of(argv[0]);
    const struct lisp_string *s;
    uint64_t length;

    if (!string)
        return NIL;
    s = lisp_as_string(string);
    length = lisp_length(s->header);
    for (const struct lisp_character_name *n = lisp_character_names; n->name; n++) {
        uint64_t i = 0;

        while (i < length && n->name[i] && upper(s->chars[i]) == upper((uint8_t)n->name[i]))
            i++;
        if (i == length && !n->name[i])
            return lisp_character(n->code);
    }
    {
        int64_t graphic = lisp_graphic_named(s->chars, length);

        if (graphic >= 0)
            return lisp_character((uint32_t)graphic);
    }
    if (length > 2 && upper(s->chars[0]) == 'U' && s->chars[1] == '+') {
        uint32_t code = 0;

        for (uint64_t i = 2; i < length; i++) {
            uint32_t c = upper(s->chars[i]);

            if (c >= '0' && c <= '9')
                code = code * 16 + (c - '0');
            else if (c >= 'A' && c <= 'F')
                code = code * 16 + (c - 'A' + 10);
            else
                return NIL;
            if (code >= LISP_CODE_LIMIT)
                return NIL;
        }
        if ((code & ~0x7ffu) != 0xd800)
            return lisp_character(code);
    }
    return NIL;
}

/* What kind of character a character is. A capital is a character that
 * lower changes and a small letter one that upper changes, so these know
 * the letters that those two know (issue #205). A letter is wider than the
 * two: a letter beyond ASCII need have no case (issue #382, is_letter). A
 * digit is one of ASCII's ten or one of another script's (digit_value).
 * What is written with ink or is a blank is every code from 32 to 126 and
 * from 160 on, which is SBCL's rule, and the standard characters are the
 * 95 of those that ASCII has and the end of a line. */
static int capital(uint32_t c)
{
    return lower(c) != c;
}

static int small(uint32_t c)
{
    return upper(c) != c;
}

#define CHARACTER_PREDICATE(name, test) \
    PRIMITIVE(name) \
    { \
        uint32_t c = lisp_character_code(argv[0]); \
        if (!lisp_is_character(argv[0])) \
            return lisp_wants("a character", "CHARACTER", argv[0]); \
        return boolean(test); \
    }
CHARACTER_PREDICATE(p_alpha_char_p, is_letter(c))
CHARACTER_PREDICATE(p_alphanumericp, is_letter(c) || digit_value(c) >= 0)
CHARACTER_PREDICATE(p_upper_case_p, capital(c))
CHARACTER_PREDICATE(p_lower_case_p, small(c))
CHARACTER_PREDICATE(p_both_case_p, capital(c) || small(c))
CHARACTER_PREDICATE(p_graphic_char_p, (c >= 32 && c < 127) || c >= 160)
CHARACTER_PREDICATE(p_standard_char_p, (c >= 32 && c < 127) || c == '\n')

/* The radix that a function was given as its second argument, 10 when it
 * was given none. Says 0 after failing. */
static int radix_of(unsigned argc, lisp *argv)
{
    if (argc < 2)
        return 10;
    if (lisp_is_fixnum(argv[1]) && lisp_fixnum_value(argv[1]) >= 2 && lisp_fixnum_value(argv[1]) <= 36)
        return (int)lisp_fixnum_value(argv[1]);
    lisp_wants("a radix, an integer from 2 to 36", "(INTEGER 2 36)", argv[1]);
    return 0;
}

/* (digit-char-p character radix) is what a character is worth as a digit
 * of a number that is written in that radix, or NIL when it is none there:
 * 0 to 9 for the ten digits of a script, and from 10 on for the letters, in
 * either case, as the reader takes them after #x. The decimal digits of
 * other scripts count for a radix of up to 10 (issue #382); the letters that
 * stand for 10 and up are ASCII's, as no other script writes numbers so. */
PRIMITIVE(p_digit_char_p)
{
    uint32_t c = lisp_character_code(argv[0]);
    int radix, weight, value;

    if (!lisp_is_character(argv[0]))
        return lisp_wants("a character", "CHARACTER", argv[0]);
    radix = radix_of(argc, argv);
    if (!radix)
        return NIL;
    if ((value = digit_value(c)) >= 0)
        weight = value;
    else if (c >= 'A' && c <= 'Z')
        weight = (int)(c - 'A') + 10;
    else if (c >= 'a' && c <= 'z')
        weight = (int)(c - 'a') + 10;
    else
        return NIL;
    return weight < radix ? lisp_fixnum(weight) : NIL;
}

/* (digit-char weight radix) is the other way round: the character that is
 * the digit of that worth, a capital when it is a letter, or NIL when the
 * radix has no such digit. */
PRIMITIVE(p_digit_char)
{
    int64_t weight;
    int radix;

    if (!lisp_is_integer(argv[0]) || lisp_integer_sign(argv[0]) < 0)
        return lisp_wants("an integer that is not negative", "(INTEGER 0)", argv[0]);
    radix = radix_of(argc, argv);
    if (!radix)
        return NIL;
    weight = lisp_is_fixnum(argv[0]) ? lisp_fixnum_value(argv[0]) : radix;
    if (weight >= radix)
        return NIL;
    return lisp_character((uint32_t)(weight < 10 ? '0' + weight : 'A' + weight - 10));
}

/* Is index a place in something that long? Says 0 after failing. */
static int index_in(lisp index, uint64_t length, uint64_t *i)
{
    if (lisp_is_fixnum(index) && (uint64_t)lisp_fixnum_value(index) < length) {
        *i = (uint64_t)lisp_fixnum_value(index);
        return 1;
    }
    lisp_wants_type("an index that is inside what it is given", lisp_type("(INTEGER 0 (#))", (int64_t)length),
                    index);
    return 0;
}

/* Where the characters of a string are, simple or not, and how many it has room for: CHAR reaches every one of
 * them, as AREF does, and not only those before a fill pointer. */
static uint32_t *string_places(lisp x, uint64_t *room)
{
    struct lisp_array a;

    if (lisp_is(x, LISP_STRING)) {
        *room = lisp_length(lisp_as_string(x)->header);
        return lisp_as_string(x)->chars;
    }
    if (!lisp_is(x, LISP_STRUCTURE) || !lisp_array(x, &a) || a.rank != 1 || a.kind != LISP_ARRAY_CHARACTER)
        return NULL;
    *room = a.total;
    return lisp_as_string(a.storage)->chars + a.first;
}

/* What CHAR says of a string that it cannot read. A vector of the element type NIL is a string since 0.0.248
 * (issue #613), and it holds no character, so it is refused in other words. */
static lisp no_characters(lisp x)
{
    return string_of_nothing(x, 0) ? lisp_wants("a string that holds characters", "(VECTOR CHARACTER)", x)
                                   : lisp_wants("a string", "STRING", x);
}

PRIMITIVE(p_char)
{
    uint64_t i, room;
    const uint32_t *chars = string_places(argv[0], &room);

    if (!chars)
        return no_characters(argv[0]);
    if (!index_in(argv[1], room, &i))
        return NIL;
    return lisp_character(chars[i]);
}

PRIMITIVE(p_set_char) /* string index character */
{
    uint64_t i, room;
    uint32_t *chars = string_places(argv[0], &room);

    if (!chars)
        return no_characters(argv[0]);
    if (!lisp_is_character(argv[2]))
        return lisp_wants("a character", "CHARACTER", argv[2]);
    if (!index_in(argv[1], room, &i))
        return NIL;
    chars[i] = lisp_character_code(argv[2]);
    return argv[2];
}

PRIMITIVE(p_make_string) /* length, and the character that every place is to hold */
{
    uint64_t length;
    lisp string;

    if (!lisp_is_character(argv[1]))
        return lisp_wants("a character", "CHARACTER", argv[1]);
    if (!index_in(argv[0], 1ULL << 32, &length))
        return NIL;
    if (!lisp_heap_room(1 + (length + 1) / 2))
        return no_room();
    string = lisp_make_string(NULL, length);
    for (uint64_t i = 0; i < length; i++)
        lisp_as_string(string)->chars[i] = lisp_character_code(argv[1]);
    return string;
}

/* Arrays (Julio's issue #292, and issues #424 and #433). A simple vector is a header with its length and its
 * elements after it, and a simple string is the same with characters. An object neither moves nor grows, and
 * those two have room for nothing else. So every other array is a second object beside its elements: a
 * structure of the type %ARRAY, which lisp/boot.lisp makes, with seven slots.
 *
 *   the fill pointer   a fixnum, or NIL for an array that has none
 *   the elements       a simple vector, or a simple string for an array of characters; for an array that is
 *                      displaced, the array whose elements it shares
 *   the dimensions     a list of fixnums: one of them for a vector, none for an array of no dimension
 *   the kind           what an element can be: T, CHARACTER, BIT, or NIL for an array that can hold nothing
 *   adjustable         T for an array that ADJUST-ARRAY changes where it is
 *   the offset         for a displaced array, where its first element is in the other array; NIL otherwise
 *   the total          how many elements there are: the product of the dimensions
 *
 * A vector of bits keeps every bit as a fixnum, 0 or 1, in a simple vector. That takes 64 times the room of
 * bits side by side, and everything here that reads a simple vector reads it as it is.
 *
 * lisp_array is how C reads an array of any kind: where its elements are, the first of them, how many there
 * are, and how many count. It trusts nothing that a slot holds. Lisp can put anything into a structure, so an
 * array whose slots do not agree is cut down to what its storage has. */
enum { ARRAY_FILL, ARRAY_ELEMENTS, ARRAY_DIMENSIONS, ARRAY_KIND, ARRAY_ADJUSTABLE, ARRAY_OFFSET, ARRAY_TOTAL,
       ARRAY_SLOTS };
enum { ARRAY_RANK_LIMIT = 8,  /* an array has fewer dimensions than this, */
       ARRAY_DISPLACED = 16 };/* and its elements are found at most so many arrays away */

/* The name of a header's type, and the names of the four kinds, T, CHARACTER, BIT and NIL: found once in a
 * boot, symbols of COMMON-LISP, which stay. */
static lisp array_name, array_kinds[4];

static void array_names(void)
{
    if (array_name)
        return;
    array_name = lisp_symbol_in(lisp_roots.common_lisp, "%ARRAY", 0);
    array_kinds[LISP_ARRAY_T] = lisp_roots.t;
    array_kinds[LISP_ARRAY_CHARACTER] = lisp_symbol_in(lisp_roots.common_lisp, "CHARACTER", 1);
    array_kinds[LISP_ARRAY_BIT] = lisp_symbol_in(lisp_roots.common_lisp, "BIT", 1);
    array_kinds[LISP_ARRAY_NIL] = NIL;
}

static const struct lisp_structure *array_header(lisp x)
{
    const struct lisp_structure *s;

    if (!lisp_is(x, LISP_STRUCTURE))
        return NULL;
    array_names();
    s = lisp_as_structure(x);
    return lisp_as_cons(s->type)->car == array_name && lisp_length(s->header) == ARRAY_SLOTS ? s : NULL;
}

int lisp_array(lisp x, struct lisp_array *a)
{
    const struct lisp_structure *s;
    uint64_t room;
    lisp d;

    if (lisp_is(x, LISP_VECTOR) || lisp_is(x, LISP_STRING)) {
        a->storage = x;
        a->first = 0;
        a->total = a->active = lisp_length(*(lisp *)lisp_object(x));
        a->dimensions = 0;
        a->rank = 1;
        a->kind = lisp_is(x, LISP_STRING) ? LISP_ARRAY_CHARACTER : LISP_ARRAY_T;
        a->simple = 1;
        a->text = lisp_is(x, LISP_STRING);
        return 1;
    }
    if (!(s = array_header(x)))
        return 0;
    a->dimensions = s->slots[ARRAY_DIMENSIONS];
    for (a->rank = 0, d = a->dimensions; lisp_is_cons(d) && a->rank < ARRAY_RANK_LIMIT; d = lisp_as_cons(d)->cdr)
        a->rank++;
    if (d != NIL)
        return 0;
    a->kind = s->slots[ARRAY_KIND] == array_kinds[LISP_ARRAY_CHARACTER] ? LISP_ARRAY_CHARACTER
              : s->slots[ARRAY_KIND] == array_kinds[LISP_ARRAY_BIT]     ? LISP_ARRAY_BIT
              : s->slots[ARRAY_KIND] == NIL                             ? LISP_ARRAY_NIL
                                                                        : LISP_ARRAY_T;
    a->simple = s->slots[ARRAY_FILL] == NIL && s->slots[ARRAY_ADJUSTABLE] == NIL && s->slots[ARRAY_OFFSET] == NIL;
    a->total = lisp_is_fixnum(s->slots[ARRAY_TOTAL]) && lisp_fixnum_value(s->slots[ARRAY_TOTAL]) > 0
                   ? (uint64_t)lisp_fixnum_value(s->slots[ARRAY_TOTAL])
                   : 0;
    a->active = lisp_is_fixnum(s->slots[ARRAY_FILL]) && (uint64_t)lisp_fixnum_value(s->slots[ARRAY_FILL]) < a->total
                    ? (uint64_t)lisp_fixnum_value(s->slots[ARRAY_FILL])
                    : a->total;
    /* The elements are the header's own, or those of the array that it is displaced to, some way in, or of
     * the array that that one is displaced to. */
    a->first = 0;
    for (unsigned away = 0;; away++) {
        lisp elements = s->slots[ARRAY_ELEMENTS], offset = s->slots[ARRAY_OFFSET];

        if (lisp_is_fixnum(offset) && lisp_fixnum_value(offset) > 0)
            a->first += (uint64_t)lisp_fixnum_value(offset);
        if (lisp_is(elements, LISP_VECTOR) || lisp_is(elements, LISP_STRING)) {
            a->storage = elements;
            break;
        }
        if (away == ARRAY_DISPLACED || !(s = array_header(elements)))
            return 0;
    }
    /* The elements of an array of characters lie in a string, and those of every other array in a vector. A
     * vector of the element type NIL has a string too since 0.0.248, and a vector in a world from before. */
    a->text = lisp_is(a->storage, LISP_STRING);
    if (a->kind == LISP_ARRAY_NIL ? a->text && a->rank != 1 : a->text != (a->kind == LISP_ARRAY_CHARACTER))
        return 0;
    room = lisp_length(*(lisp *)lisp_object(a->storage));
    if (a->first > room)
        a->first = room;
    if (a->total > room - a->first) /* the array that it shares was made shorter under it */
        a->total = room - a->first;
    if (a->active > a->total)
        a->active = a->total;
    return 1;
}

lisp lisp_array_element(const struct lisp_array *a, uint64_t i)
{
    return a->text ? lisp_character(lisp_as_string(a->storage)->chars[a->first + i])
                                           : lisp_as_vector(a->storage)->items[a->first + i];
}

int lisp_string_chars(lisp x, const uint32_t **chars, uint64_t *length)
{
    struct lisp_array a;

    if (!lisp_array(x, &a) || a.rank != 1 || !a.text)
        return 0;
    *chars = lisp_as_string(a.storage)->chars + a.first;
    *length = a.active;
    return 1;
}

/* When there is no room for the simple string, x stays what it was, and the function that wanted a string
 * refuses it in its own words. */
lisp lisp_plain(lisp x)
{
    const uint32_t *chars;
    uint64_t length;

    if (!lisp_is(x, LISP_STRUCTURE) || !lisp_string_chars(x, &chars, &length) ||
        !lisp_heap_room(1 + (length + 1) / 2))
        return x;
    return lisp_make_string(chars, length);
}

/* The type of a header, as DEFSTRUCT writes a type down: the name and the slots. It is the value of %ARRAY, and
 * lisp/boot.lisp has a DEFVAR of the same list, so whichever comes first makes it and both use that one. */
static lisp array_type(void)
{
    static const char *const slots[] = { "TOTAL", "OFFSET", "ADJUSTABLE", "KIND", "DIMENSIONS", "ELEMENTS",
                                         "FILL-POINTER" };
    lisp list = NIL;

    array_names();
    if (!lisp_is_cons(lisp_as_symbol(array_name)->value)) {
        for (unsigned i = 0; i < sizeof slots / sizeof slots[0]; i++)
            list = lisp_cons(lisp_symbol_in(lisp_roots.common_lisp, slots[i], 0), list); /* FILL-POINTER is exported with the language */
        lisp_as_symbol(array_name)->value = lisp_cons(array_name, list);
    }
    return lisp_as_symbol(array_name)->value;
}

/* A header for storage that was just made: for the reader, which makes an array of what it reads. */
lisp lisp_make_array(lisp storage, lisp dimensions, enum lisp_array_kind kind)
{
    lisp type = array_type();
    struct lisp_structure *s;
    int64_t total = 1;

    for (lisp d = dimensions; lisp_is_cons(d); d = lisp_as_cons(d)->cdr)
        total *= lisp_fixnum_value(lisp_as_cons(d)->car);
    s = lisp_alloc(LISP_STRUCTURE, ARRAY_SLOTS);
    s->type = type;
    s->slots[ARRAY_FILL] = NIL;
    s->slots[ARRAY_ELEMENTS] = storage;
    s->slots[ARRAY_DIMENSIONS] = dimensions;
    s->slots[ARRAY_KIND] = array_kinds[kind];
    s->slots[ARRAY_ADJUSTABLE] = NIL;
    s->slots[ARRAY_OFFSET] = NIL;
    s->slots[ARRAY_TOTAL] = lisp_fixnum(total);
    return (lisp)(uintptr_t)s | LISP_TAG_OBJECT;
}

/* The place of an element in its array, counted row by row, that so many subscripts name: one for each
 * dimension, each inside its dimension. Says 0 after failing. */
static int array_place(lisp array, const struct lisp_array *a, unsigned count, const lisp *subscripts, uint64_t *place)
{
    uint64_t i, at = 0;
    lisp d = a->dimensions;

    if (count != a->rank) {
        lisp_fail("~S has ~S dimensions, and was given ~S subscripts", array, lisp_fixnum((int64_t)a->rank),
                  lisp_fixnum((int64_t)count));
        return 0;
    }
    if (!d) { /* a simple vector or a simple string */
        if (!index_in(subscripts[0], a->total, &at))
            return 0;
    } else {
        for (unsigned k = 0; k < count; k++, d = lisp_as_cons(d)->cdr) {
            lisp size = lisp_as_cons(d)->car;
            uint64_t length = lisp_is_fixnum(size) && lisp_fixnum_value(size) > 0 ? (uint64_t)lisp_fixnum_value(size) : 0;

            if (!index_in(subscripts[k], length, &i))
                return 0;
            at = at * length + i;
        }
        if (at >= a->total) { /* its slots do not agree, or what it shares was made shorter */
            lisp_fail("~S has no element at those subscripts any more", array);
            return 0;
        }
    }
    *place = at;
    return 1;
}

/* Whether an array of that kind can hold a value: a string holds characters, an array of bits 0 and 1, and an
 * array of the type NIL nothing. Says 0 after failing. */
static int array_takes(const struct lisp_array *a, lisp value)
{
    if (a->kind == LISP_ARRAY_CHARACTER && !lisp_is_character(value))
        return lisp_wants("a character", "CHARACTER", value), 0;
    if (a->kind == LISP_ARRAY_BIT && value != lisp_fixnum(0) && value != lisp_fixnum(1))
        return lisp_wants("a bit, 0 or 1", "BIT", value), 0;
    if (a->kind == LISP_ARRAY_NIL)
        return lisp_wants("nothing: the elements of this array are of the type NIL, and it holds none", "NIL", value), 0;
    return 1;
}

static lisp array_store(const struct lisp_array *a, uint64_t place, lisp value)
{
    if (a->kind == LISP_ARRAY_CHARACTER)
        lisp_as_string(a->storage)->chars[a->first + place] = lisp_character_code(value);
    else
        lisp_as_vector(a->storage)->items[a->first + place] = value;
    return value;
}

PRIMITIVE(p_aref); /* SVREF below reads through it */

/* A read of an element of an array of the element type NIL (issue #630). The array holds no element that a
 * program can read: the standard does not define the read (15.1.2.1), and it is a TYPE-ERROR here, as it is
 * in SBCL. AREF, ELT, which reads a vector through AREF, and ROW-MAJOR-AREF say this. The functions that go
 * through all of a string read its storage, which is NUL characters. */
static lisp nothing_to_read(lisp array)
{
    /* The text does not show the array: the printer reads its storage, which is NUL characters. */
    return lisp_type_error(array, lisp_type("(NOT (ARRAY NIL))"),
                           "this array holds no element that can be read: its elements are of the type NIL");
}

/* SVREF reads a simple vector. A string, a bit vector and a vector with a fill pointer are arrays that AREF
 * reads: for SVREF each is a TYPE-ERROR (issue #492). */
PRIMITIVE(p_svref)
{
    if (!lisp_is(argv[0], LISP_VECTOR))
        return lisp_wants("a simple vector", "SIMPLE-VECTOR", argv[0]);
    return p_aref(argc, argv);
}

PRIMITIVE(p_aref) /* an array and a subscript for each of its dimensions */
{
    struct lisp_array a;
    uint64_t place;

    if (argc == 2 && lisp_is(argv[0], LISP_VECTOR)) { /* the commonest by far */
        if (!index_in(argv[1], lisp_length(lisp_as_vector(argv[0])->header), &place))
            return NIL;
        return lisp_as_vector(argv[0])->items[place];
    }
    if (!lisp_array(argv[0], &a)) /* with one subscript it was to be a vector */
        return argc == 2 ? lisp_wants("a vector", "VECTOR", argv[0]) : lisp_wants("an array", "ARRAY", argv[0]);
    if (!array_place(argv[0], &a, argc - 1, argv + 1, &place))
        return NIL;
    if (a.kind == LISP_ARRAY_NIL)
        return nothing_to_read(argv[0]);
    return lisp_array_element(&a, place);
}

PRIMITIVE(p_set_aref) /* an array, a subscript for each of its dimensions, and the value */
{
    struct lisp_array a;
    uint64_t place;

    if (!lisp_array(argv[0], &a))
        return argc == 3 ? lisp_wants("a vector", "VECTOR", argv[0]) : lisp_wants("an array", "ARRAY", argv[0]);
    if (!array_place(argv[0], &a, argc - 2, argv + 1, &place) || !array_takes(&a, argv[argc - 1]))
        return NIL;
    return array_store(&a, place, argv[argc - 1]);
}

/* (%array-ref array place) and (%array-set array place value): an element by its place in the whole array,
 * counted row by row. ROW-MAJOR-AREF is the first, and lisp/boot.lisp goes through an array of any shape with
 * the two. */
PRIMITIVE(p_array_ref)
{
    struct lisp_array a;
    uint64_t place;

    if (!lisp_array(argv[0], &a))
        return lisp_wants("an array", "ARRAY", argv[0]);
    if (!index_in(argv[1], a.total, &place))
        return NIL;
    return lisp_array_element(&a, place);
}

/* (row-major-aref array place): %ARRAY-REF for a program, which reads no element of an array that holds none. */
PRIMITIVE(p_row_major_aref)
{
    struct lisp_array a;
    uint64_t place;

    if (!lisp_array(argv[0], &a))
        return lisp_wants("an array", "ARRAY", argv[0]);
    if (!index_in(argv[1], a.total, &place))
        return NIL;
    if (a.kind == LISP_ARRAY_NIL)
        return nothing_to_read(argv[0]);
    return lisp_array_element(&a, place);
}

PRIMITIVE(p_array_set)
{
    struct lisp_array a;
    uint64_t place;

    if (!lisp_array(argv[0], &a))
        return lisp_wants("an array", "ARRAY", argv[0]);
    if (!index_in(argv[1], a.total, &place) || !array_takes(&a, argv[2]))
        return NIL;
    return array_store(&a, place, argv[2]);
}

PRIMITIVE(p_array_rank)
{
    struct lisp_array a;

    if (!lisp_array(argv[0], &a))
        return lisp_wants("an array", "ARRAY", argv[0]);
    return lisp_fixnum((int64_t)a.rank);
}

PRIMITIVE(p_array_total_size)
{
    struct lisp_array a;

    if (!lisp_array(argv[0], &a))
        return lisp_wants("an array", "ARRAY", argv[0]);
    return lisp_fixnum((int64_t)a.total);
}

/* The dimensions in a list of the caller's own: a fill pointer does not shorten a vector here. */
PRIMITIVE(p_array_dimensions)
{
    struct lisp_array a;
    lisp list = NIL, *tail = &list;

    if (!lisp_array(argv[0], &a))
        return lisp_wants("an array", "ARRAY", argv[0]);
    if (!a.dimensions)
        return lisp_cons(lisp_fixnum((int64_t)a.total), NIL);
    for (lisp d = a.dimensions; lisp_is_cons(d); d = lisp_as_cons(d)->cdr) {
        *tail = lisp_cons(lisp_as_cons(d)->car, NIL);
        tail = &lisp_as_cons(*tail)->cdr;
    }
    return list;
}

PRIMITIVE(p_array_element_type)
{
    struct lisp_array a;

    if (!lisp_array(argv[0], &a))
        return lisp_wants("an array", "ARRAY", argv[0]);
    array_names();
    return array_kinds[a.kind];
}

PRIMITIVE(p_vector)
{
    lisp vector = lisp_make_vector(argc);

    memcpy(lisp_as_vector(vector)->items, argv, argc * sizeof(lisp));
    return vector;
}

PRIMITIVE(p_make_vector) /* length, and what every item is to be */
{
    uint64_t length;
    lisp vector;

    if (!index_in(argv[0], 1ULL << 32, &length))
        return NIL;
    if (!lisp_heap_room(1 + length))
        return no_room();
    vector = lisp_make_vector(length);
    for (uint64_t i = 0; i < length; i++)
        lisp_as_vector(vector)->items[i] = argv[1];
    return vector;
}

/* Symbols. */
PRIMITIVE(p_symbol_name)
{
    SYMBOL(argv[0]);
    return lisp_as_symbol(argv[0])->name;
}

PRIMITIVE(p_symbol_package)
{
    SYMBOL(argv[0]);
    return lisp_as_symbol(argv[0])->package;
}

PRIMITIVE(p_symbol_value)
{
    SYMBOL(argv[0]);
    if (lisp_as_symbol(argv[0])->value == LISP_UNBOUND)
        return lisp_fail_as("UNBOUND-VARIABLE", "NAME", argv[0], "the variable ~S has no value", argv[0]);
    return lisp_as_symbol(argv[0])->value;
}

PRIMITIVE(p_symbol_function)
{
    SYMBOL(argv[0]);
    if (lisp_as_symbol(argv[0])->function == LISP_UNBOUND)
        return lisp_fail_as("UNDEFINED-FUNCTION", "NAME", argv[0], "the function ~S is not defined", argv[0]);
    return lisp_as_symbol(argv[0])->function;
}

PRIMITIVE(p_symbol_plist)
{
    SYMBOL(argv[0]);
    return lisp_as_symbol(argv[0])->plist;
}

PRIMITIVE(p_boundp)
{
    SYMBOL(argv[0]);
    return boolean(lisp_as_symbol(argv[0])->value != LISP_UNBOUND);
}

/* (makunbound symbol): the symbol has no value from then on, which BOUNDP says, and reading it is the error of a
 * variable that has none. Inside a LET that binds the variable it is that binding which goes, and the value
 * from before the LET is back after it. A constant keeps its value: T, NIL, a keyword, what DEFCONSTANT named. */
PRIMITIVE(p_makunbound)
{
    SYMBOL(argv[0]);
    if (lisp_symbol_flags(argv[0]) & LISP_CONSTANT)
        return lisp_fail("~S cannot be made unbound: it is a constant", argv[0]);
    lisp_as_symbol(argv[0])->value = LISP_UNBOUND;
    return argv[0];
}

/* (fboundp name): a symbol, or (SETF reader) for the function that SETF writes with. Asking makes nothing: a
 * reader that keeps no symbol for such a function gives NIL here, which has no function either. */
PRIMITIVE(p_fboundp)
{
    lisp symbol = argv[0];

    if (!lisp_is_symbol(symbol) && !(symbol = lisp_setf_symbol(symbol, 0)))
        return lisp_wants("the name of a function", "(OR SYMBOL (CONS (EQL SETF) (CONS SYMBOL NULL)))", argv[0]);
    if (lisp_is_declare(symbol)) /* the evaluator has a row for DECLARE, which says where one belongs: no function,
                                    no macro and no special operator has the name */
        return NIL;
    return boolean(lisp_as_symbol(symbol)->function != LISP_UNBOUND);
}

/* (%setf-name reader): the symbol in which the function (SETF reader) lives, made when there is none yet. */
PRIMITIVE(p_setf_name)
{
    SYMBOL(argv[0]);
    return lisp_setf_symbol_of(argv[0], 1);
}

PRIMITIVE(p_set)
{
    SYMBOL(argv[0]);
    if (lisp_symbol_flags(argv[0]) & LISP_CONSTANT)
        return lisp_fail("~S cannot be set: it is not a variable", argv[0]);
    return lisp_as_symbol(argv[0])->value = argv[1];
}

PRIMITIVE(p_set_symbol_function) /* symbol function */
{
    lisp old;

    SYMBOL(argv[0]);
    old = lisp_as_symbol(argv[0])->function;
    if (!lisp_is(argv[1], LISP_FUNCTION) || lisp_function_kind(argv[1]) == LISP_SPECIAL_OPERATOR)
        return lisp_wants("a function", lisp_is(argv[1], LISP_FUNCTION) ? NULL : "FUNCTION", argv[1]);
    if (argv[0] == NIL || (old != LISP_UNBOUND && lisp_function_kind(old) == LISP_SPECIAL_OPERATOR))
        return lisp_fail("~S cannot be given a function", argv[0]);
    lisp_set_function(argv[0], argv[1]);
    return argv[1];
}

/* (%fmakunbound symbol): the symbol has no function from then on, and no macro. FMAKUNBOUND in boot.lisp is what
 * asks, for a name that is not the system's; a special form stays what it is whoever asks. */
PRIMITIVE(p_fmakunbound)
{
    lisp old;

    SYMBOL(argv[0]);
    old = lisp_as_symbol(argv[0])->function;
    if (old != LISP_UNBOUND && lisp_function_kind(old) == LISP_SPECIAL_OPERATOR)
        return lisp_fail("~S cannot be without its function", argv[0]);
    lisp_set_function(argv[0], LISP_UNBOUND);
    return argv[0];
}

PRIMITIVE(p_set_symbol_plist) /* symbol list */
{
    SYMBOL(argv[0]);
    return lisp_as_symbol(argv[0])->plist = argv[1];
}

PRIMITIVE(p_make_symbol)
{
    const struct lisp_string *name = lisp_as_string(argv[0] = lisp_plain(argv[0]));

    if (!lisp_is(argv[0], LISP_STRING))
        return lisp_wants("a string", "STRING", argv[0]);
    return lisp_make_symbol(name->chars, lisp_length(name->header));
}

/* A symbol in no package, with a name that says which one it is: G and a
 * number that goes up. The number is the value of *GENSYM-COUNTER*, as
 * Common Lisp has it: in the heap, so a world that is saved goes on
 * counting where it was (image.c). (gensym "ROW") begins the name with ROW
 * in the place of the G, for that call. (gensym 7) makes G7 and leaves the
 * counter where it is. */
PRIMITIVE(p_gensym)
{
    struct lisp_symbol *counter = lisp_as_symbol(lisp_symbol_in(lisp_roots.common_lisp, "*GENSYM-COUNTER*", 1));
    int counted = !argc || lisp_is(argv[0] = lisp_plain(argv[0]), LISP_STRING); /* the counter's number, which goes up */
    lisp number = counted ? counter->value : argv[0], next;
    uint32_t name[24] = { 'G' }, own[20], *chars = name;
    const uint32_t *digits = own; /* of the number, the highest first */
    uint64_t before = 1, n = 0;

    if (!lisp_is_integer(number) || lisp_integer_sign(number) < 0)
        return counted ? lisp_type_error(number, lisp_type("(INTEGER 0)"),
                                         "*GENSYM-COUNTER* is ~S, and GENSYM counts with an integer that is not negative",
                                         number)
                       : lisp_wants("a string or an integer that is not negative", "(OR STRING (INTEGER 0))", number);
    if (lisp_is_fixnum(number)) {
        for (uint64_t c = (uint64_t)lisp_fixnum_value(number); c || !n; c /= 10)
            own[19 - n++] = (uint32_t)('0' + c % 10);
        digits = own + 20 - n;
    } else {
        lisp text = lisp_integer_digits(number, 10);

        if (text == NIL)
            return NIL;
        digits = lisp_as_string(text)->chars;
        n = lisp_length(lisp_as_string(text)->header);
    }
    if ((argc && counted) || n > 23) { /* a string, or a number of many digits: the name is as long as the two together */
        const struct lisp_string *prefix = argc && counted ? lisp_as_string(argv[0]) : NULL;

        before = prefix ? lisp_length(prefix->header) : 1;
        if (!lisp_heap_room(2 * (1 + (before + n + 1) / 2)))
            return no_room();
        chars = lisp_as_string(lisp_make_string(NULL, before + n))->chars;
        if (prefix)
            memcpy(chars, prefix->chars, before * sizeof chars[0]);
        else
            chars[0] = 'G';
    }
    memcpy(chars + before, digits, n * sizeof chars[0]);
    if (counted) {
        next = lisp_integer_add(number, lisp_fixnum(1));
        if (next == NIL)
            return NIL;
        counter->value = next;
    }
    return lisp_make_symbol(chars, before + n);
}

/* Packages. Where a package is wanted its name will do, as a string or a
 * symbol. A name that finds none is a PACKAGE-ERROR, which keeps what was
 * given: so is every other refusal here that is about a package and not
 * about the kind of thing an argument is. */
static lisp package_of(lisp x)
{
    lisp name, package;

    if (lisp_is(x, LISP_PACKAGE))
        return x;
    if (!(name = string_of(x)))
        return 0;
    package = lisp_find_package(lisp_as_string(name)->chars, lisp_length(lisp_as_string(name)->header));
    if (!package)
        lisp_fail_as("PACKAGE-ERROR", "PACKAGE", x, "there is no package named ~A", name);
    return package;
}

/* A package for a function that changes it or looks a name up in it: one that was deleted is a
 * PACKAGE-ERROR there (issue #622). The functions that only say what a package has give what an empty
 * package has. 0, with the error under way, for no package and for one that was deleted. */
static lisp live(lisp package)
{
    if (package && lisp_as_package(package)->name == NIL) {
        lisp_fail_as("PACKAGE-ERROR", "PACKAGE", package, "the package ~S was deleted", package);
        return 0;
    }
    return package;
}

PRIMITIVE(p_find_package)
{
    lisp name, package;

    if (lisp_is(argv[0], LISP_PACKAGE))
        return argv[0];
    if (!(name = string_of(argv[0])))
        return NIL;
    package = lisp_find_package(lisp_as_string(name)->chars, lisp_length(lisp_as_string(name)->header));
    return package ? package : NIL;
}

PRIMITIVE(p_package_name)
{
    lisp package = package_of(argv[0]);

    return package ? lisp_as_package(package)->name : NIL;
}

PRIMITIVE(p_make_package) /* name, a list of nicknames, a list of the packages it uses */
{
    for (unsigned i = 0; i < 2; i++)
        for (lisp names = i ? argv[1] : lisp_cons(argv[0], NIL); names != NIL; names = lisp_as_cons(names)->cdr) {
            const struct lisp_string *name;

            if (!lisp_is_cons(names) || !lisp_is(lisp_as_cons(names)->car, LISP_STRING))
                return lisp_wants("a list of strings for the names of a package",
                                  lisp_is_cons(names) ? NULL : "LIST", names);
            name = lisp_as_string(lisp_as_cons(names)->car);
            if (lisp_find_package(name->chars, lisp_length(name->header)))
                return lisp_fail_as("PACKAGE-ERROR", "PACKAGE", lisp_as_cons(names)->car,
                                    "there is a package named ~A already", lisp_as_cons(names)->car);
        }
    for (lisp uses = argv[2]; uses != NIL; uses = lisp_as_cons(uses)->cdr)
        if (!lisp_is_cons(uses) || !lisp_is(lisp_as_cons(uses)->car, LISP_PACKAGE))
            return lisp_wants("a list of packages to use", lisp_is_cons(uses) ? NULL : "LIST", uses);
    return lisp_new_package(argv[0], argv[1], argv[2]);
}

/* INTERN and FIND-SYMBOL: the symbol a name gives in a package, and how
 * it comes to be there. INTERN makes it when there is none. */
static lisp find_symbol(unsigned argc, lisp *argv, int make)
{
    static const char *const how[] = { NULL, "INTERNAL", "EXTERNAL", "INHERITED" };
    lisp package = live(argc > 1 ? package_of(argv[1]) : lisp_current_package()), symbol;
    const struct lisp_string *name = lisp_as_string(argv[0] = lisp_plain(argv[0]));
    enum lisp_access access;

    if (!package)
        return NIL;
    if (!lisp_is(argv[0], LISP_STRING))
        return lisp_wants("a string", "STRING", argv[0]);
    access = lisp_find_symbol(package, name->chars, lisp_length(name->header), &symbol);
    if (access == LISP_ABSENT)
        symbol = make ? lisp_intern(package, name->chars, lisp_length(name->header)) : NIL;
    lisp_values.count = 2;
    lisp_values.value[0] = symbol;
    lisp_values.value[1] = access == LISP_ABSENT ? NIL : lisp_symbol_in(lisp_roots.keyword, how[access], 1);
    return symbol;
}

PRIMITIVE(p_intern)
{
    return find_symbol(argc, argv, 1);
}

PRIMITIVE(p_find_symbol)
{
    return find_symbol(argc, argv, 0);
}

/* The package is one no longer: no name finds it, and what was defined in
 * it goes with the last thing that holds one of its symbols, a function
 * that is still running for one. It has no name and no nicknames from
 * then on, which is how a program tells that the package it holds was
 * deleted (PACKAGE-NAME is NIL), and the printer has words for it
 * (print.c). The symbols that had their home there are in no package, as
 * SBCL has it. T, or NIL for a package that was deleted before. The five that the substrate holds itself stay, and so does a
 * package that another one uses: DELETE-PACKAGE of lisp/boot.lisp, which
 * calls this, takes it out of those first when a program says CONTINUE. */
PRIMITIVE(p_delete_package)
{
    lisp package = package_of(argv[0]);

    if (!package)
        return NIL;
    if (package == lisp_roots.keyword || package == lisp_roots.common_lisp || package == lisp_roots.user ||
        package == lisp_roots.clara || package == lisp_roots.unsafe)
        return lisp_fail("the package ~A is one that the system cannot do without, and is not deleted",
                         lisp_as_package(package)->name);
    for (lisp all = lisp_roots.packages; all != NIL; all = lisp_as_cons(all)->cdr)
        for (lisp uses = lisp_as_package(lisp_as_cons(all)->car)->uses; uses != NIL; uses = lisp_as_cons(uses)->cdr)
            if (lisp_as_cons(uses)->car == package)
                return lisp_fail_as("PACKAGE-ERROR", "PACKAGE", package,
                                    "the package ~A is used by the package ~A, and is not deleted before that one",
                                    lisp_as_package(package)->name, lisp_as_package(lisp_as_cons(all)->car)->name);
    for (lisp *link = &lisp_roots.packages; *link != NIL; link = &lisp_as_cons(*link)->cdr)
        if (lisp_as_cons(*link)->car == package) {
            *link = lisp_as_cons(*link)->cdr;
            lisp_as_package(package)->name = NIL;
            lisp_as_package(package)->nicknames = NIL;
            lisp_disown(package);
            return T;
        }
    return NIL;
}

/* The packages that use a package, in a list of the caller's own (issue #486, its first way). The ANSI suite
 * asks this before it deletes a package that a test left behind. */
PRIMITIVE(p_package_used_by_list)
{
    lisp package = package_of(argv[0]), list = NIL;

    if (!package)
        return NIL;
    for (lisp all = lisp_roots.packages; all != NIL; all = lisp_as_cons(all)->cdr)
        for (lisp uses = lisp_as_package(lisp_as_cons(all)->car)->uses; uses != NIL; uses = lisp_as_cons(uses)->cdr)
            if (lisp_as_cons(uses)->car == package) {
                list = lisp_cons(lisp_as_cons(all)->car, list);
                break;
            }
    return list;
}

/* The packages that a package uses, in a list of the caller's own. */
PRIMITIVE(p_package_use_list)
{
    lisp package = package_of(argv[0]), list = NIL, *tail = &list;

    if (!package)
        return NIL;
    for (lisp uses = lisp_as_package(package)->uses; uses != NIL; uses = lisp_as_cons(uses)->cdr) {
        *tail = lisp_cons(lisp_as_cons(uses)->car, NIL);
        tail = &lisp_as_cons(*tail)->cdr;
    }
    return list;
}

/* Whether a symbol is one of the package's shadowing symbols: one that
 * SHADOW or SHADOWING-IMPORT put there to hide what the package would
 * otherwise take from the packages it uses. */
static int shadows(lisp package, lisp symbol)
{
    for (lisp s = lisp_as_package(package)->shadowing; s != NIL; s = lisp_as_cons(s)->cdr)
        if (lisp_as_cons(s)->car == symbol)
            return 1;
    return 0;
}

/* One package comes to use another: the external symbols of the other can
 * be had in it by their names from then on. A name must go on standing for
 * one symbol there, so the other package is refused when it offers a name
 * that the package has for another symbol, its own or one that it takes
 * from a package it uses already, unless that symbol is a shadowing one,
 * which wins. Nothing has changed then. Says 0 after failing. */
static int use_package(lisp used, lisp package)
{
    struct lisp_package *p = lisp_as_package(package);
    const struct lisp_vector *offered = lisp_as_vector(lisp_as_package(used)->external);
    uint64_t slots = lisp_length(offered->header) - 1;
    lisp *link, cell;

    if (used == package)
        return 1;
    for (link = &p->uses; *link != NIL; link = &lisp_as_cons(*link)->cdr)
        if (lisp_as_cons(*link)->car == used)
            return 1;
    if (used == lisp_roots.keyword) {
        lisp_fail_as("PACKAGE-ERROR", "PACKAGE", package,
                     "the package KEYWORD is not one to use: a keyword is written with its colon in every package");
        return 0;
    }
    for (uint64_t i = 1; i <= slots; i++)
        if (offered->items[i]) {
            lisp name = lisp_as_symbol(offered->items[i])->name, other;

            if (lisp_find_symbol(package, lisp_as_string(name)->chars, lisp_length(lisp_as_string(name)->header),
                                 &other) != LISP_ABSENT &&
                other != offered->items[i] && !shadows(package, other)) {
                lisp_fail_as("CLARA:NAME-CONFLICT", "PACKAGE", package,
                             "the package ~A cannot use the package ~A: ~A would name two symbols there, ~S and ~S",
                             p->name, lisp_as_package(used)->name, name, other, offered->items[i]);
                return 0;
            }
        }
    cell = lisp_cons(used, NIL);
    for (link = &p->uses; *link != NIL; link = &lisp_as_cons(*link)->cdr)
        ;
    *link = cell;
    return 1;
}

/* And lets go of it: the symbols that were read while it was used stay
 * the symbols they are. */
static int unuse_package(lisp used, lisp package)
{
    for (lisp *link = &lisp_as_package(package)->uses; *link != NIL; link = &lisp_as_cons(*link)->cdr)
        if (lisp_as_cons(*link)->car == used) {
            *link = lisp_as_cons(*link)->cdr;
            break;
        }
    return 1;
}

/* USE-PACKAGE and UNUSE-PACKAGE take a package or a list of packages, each
 * as itself or by its name, and then the package that is to use them or
 * to let go of them, which is the current one when nothing says. A list
 * is gone through in its order, and what was done before a refusal stays
 * done. */
static lisp for_each_package(unsigned argc, lisp *argv, int (*each)(lisp used, lisp package))
{
    lisp package = live(argc > 1 ? package_of(argv[1]) : lisp_current_package()), names = argv[0];

    if (!package)
        return NIL;
    while (names != NIL) {
        lisp used = live(package_of(lisp_is_cons(names) ? lisp_as_cons(names)->car : names));

        if (!used || !each(used, package))
            return NIL;
        names = lisp_is_cons(names) ? lisp_as_cons(names)->cdr : NIL;
    }
    return T;
}

PRIMITIVE(p_use_package)
{
    return for_each_package(argc, argv, use_package);
}

PRIMITIVE(p_unuse_package)
{
    return for_each_package(argc, argv, unuse_package);
}

/* Every package there is, the oldest first, in a list of the caller's own. */
PRIMITIVE(p_list_all_packages)
{
    lisp list = NIL;

    (void)argv;
    for (lisp all = lisp_roots.packages; all != NIL; all = lisp_as_cons(all)->cdr)
        list = lisp_cons(lisp_as_cons(all)->car, list);
    return list;
}

/* The symbols of a table (symbol.c) in front of a list. */
static lisp with_symbols(lisp table, lisp list)
{
    const struct lisp_vector *v = lisp_as_vector(table);
    uint64_t slots = lisp_length(v->header) - 1;

    for (uint64_t i = 1; i <= slots; i++)
        if (v->items[i])
            list = lisp_cons(v->items[i], list);
    return list;
}

/* The symbols that a package takes from the packages it uses, in front of
 * a list: every external symbol of theirs that its own name finds in the
 * package. One that a symbol of the package's own hides is not among
 * them, and one that two of the used packages offer comes once, for the
 * first of them. */
static lisp with_inherited(lisp package, lisp list)
{
    for (lisp uses = lisp_as_package(package)->uses; uses != NIL; uses = lisp_as_cons(uses)->cdr) {
        const struct lisp_vector *v = lisp_as_vector(lisp_as_package(lisp_as_cons(uses)->car)->external);
        uint64_t slots = lisp_length(v->header) - 1;

        for (uint64_t i = 1; i <= slots; i++)
            if (v->items[i]) {
                const struct lisp_string *name = lisp_as_string(lisp_as_symbol(v->items[i])->name);
                lisp found, earlier, seen = 0;

                if (lisp_find_symbol(package, name->chars, lisp_length(name->header), &found) != LISP_INHERITED ||
                    found != v->items[i])
                    continue;
                for (earlier = lisp_as_package(package)->uses; earlier != uses && !seen;
                     earlier = lisp_as_cons(earlier)->cdr)
                    if (lisp_find_symbol(lisp_as_cons(earlier)->car, name->chars, lisp_length(name->header),
                                         &found) == LISP_EXTERNAL)
                        seen = found;
                if (!seen)
                    list = lisp_cons(v->items[i], list);
            }
    }
    return list;
}

/* Every symbol that can be had by its name in a package: the package's
 * own, and the external ones of the packages that it uses. In a list of
 * the caller's own, which is what DO-SYMBOLS goes through. */
PRIMITIVE(p_package_symbols)
{
    lisp package = package_of(argv[0]), list;

    if (!package)
        return NIL;
    list = with_inherited(package, NIL);
    list = with_symbols(lisp_as_package(package)->external, list);
    return with_symbols(lisp_as_package(package)->internal, list);
}

/* One part of them: the package's own that it keeps (:INTERNAL), its own
 * that it offers (:EXTERNAL), or the ones it takes from the packages it
 * uses (:INHERITED). In a list of the caller's own, which is what
 * DO-EXTERNAL-SYMBOLS, DO-ALL-SYMBOLS and WITH-PACKAGE-ITERATOR go
 * through (lisp/boot.lisp). */
PRIMITIVE(p_package_part)
{
    lisp package = package_of(argv[0]);

    if (!package)
        return NIL;
    if (argv[1] == lisp_symbol_in(lisp_roots.keyword, "INTERNAL", 1))
        return with_symbols(lisp_as_package(package)->internal, NIL);
    if (argv[1] == lisp_symbol_in(lisp_roots.keyword, "EXTERNAL", 1))
        return with_symbols(lisp_as_package(package)->external, NIL);
    if (argv[1] == lisp_symbol_in(lisp_roots.keyword, "INHERITED", 1))
        return with_inherited(package, NIL);
    return lisp_wants("one of :INTERNAL, :EXTERNAL and :INHERITED", "(MEMBER :INTERNAL :EXTERNAL :INHERITED)", argv[1]);
}

/* A copy of a list, for a caller who may do with it what he likes. */
static lisp copy_of(lisp list)
{
    lisp copy = NIL, *tail = &copy;

    for (; list != NIL; list = lisp_as_cons(list)->cdr) {
        *tail = lisp_cons(lisp_as_cons(list)->car, NIL);
        tail = &lisp_as_cons(*tail)->cdr;
    }
    return copy;
}

/* The other names of a package, and its shadowing symbols, each in a list
 * of the caller's own. */
PRIMITIVE(p_package_nicknames)
{
    lisp package = package_of(argv[0]);

    return package ? copy_of(lisp_as_package(package)->nicknames) : NIL;
}

PRIMITIVE(p_package_shadowing_symbols)
{
    lisp package = package_of(argv[0]);

    return package ? copy_of(lisp_as_package(package)->shadowing) : NIL;
}

/* The packages that the system is made of: COMMON-LISP, CLARA and
 * CLARA.UNSAFE, whose symbols every file of the world reads by name. No
 * function takes a symbol out of one of them or hides one there, as
 * DELETE-PACKAGE deletes none of them. Says 0 after failing. */
static int may_lose(lisp package, const char *who)
{
    if (package != lisp_roots.common_lisp && package != lisp_roots.clara && package != lisp_roots.unsafe)
        return 1;
    lisp_fail_as("PACKAGE-ERROR", "PACKAGE", package,
                 "~Z: the package ~A is one that the system cannot do without, and keeps its symbols as they are",
                 who, lisp_as_package(package)->name);
    return 0;
}

/* A keyword is external in KEYWORD and is its own value, which a symbol
 * from elsewhere is not: so none comes into that package. Says 0 after
 * failing. */
static int may_take(lisp package, lisp symbol, const char *who)
{
    if (package != lisp_roots.keyword || lisp_as_symbol(symbol)->package == package)
        return 1;
    lisp_fail_as("PACKAGE-ERROR", "PACKAGE", package,
                 "~Z: ~S is no keyword, and the package KEYWORD takes no symbol from elsewhere", who, symbol);
    return 0;
}

/* IMPORT: a symbol becomes one of the package's own, so that its name
 * finds it there whatever the package uses. A name must go on standing for
 * one symbol, so a symbol is refused when the package has another of that
 * name, its own or one that it takes from a package it uses. */
static int import_symbol(lisp symbol, lisp package)
{
    const struct lisp_string *name;
    enum lisp_access access;
    lisp other;

    if (!lisp_is_symbol(symbol)) {
        lisp_wants("a symbol", "SYMBOL", symbol);
        return 0;
    }
    name = lisp_as_string(lisp_as_symbol(symbol)->name);
    access = lisp_find_symbol(package, name->chars, lisp_length(name->header), &other);
    if (access != LISP_ABSENT && other != symbol) {
        lisp_fail_as("CLARA:NAME-CONFLICT", "PACKAGE", package,
                     "IMPORT: the package ~A has the symbol ~S of that name already, and ~S would be a second one",
                     lisp_as_package(package)->name, other, symbol);
        return 0;
    }
    if (access == LISP_INTERNAL || access == LISP_EXTERNAL)
        return 1;
    if (!may_take(package, symbol, "IMPORT"))
        return 0;
    lisp_import(package, symbol);
    return 1;
}

/* A symbol goes onto the list of the package's shadowing symbols, once. */
static void shadow_with(lisp package, lisp symbol)
{
    if (!shadows(package, symbol))
        lisp_as_package(package)->shadowing = lisp_cons(symbol, lisp_as_package(package)->shadowing);
}

/* SHADOW: the package's own symbol of a name, made if it has none, hides
 * every symbol of that name which the package takes or comes to take
 * from a package it uses. The name is a string, or a symbol or a
 * character that stands for one. */
static int shadow_name(lisp name, lisp package)
{
    lisp string = string_of(name);

    if (!string)
        return 0;
    shadow_with(package, lisp_intern_own(package, lisp_as_string(string)->chars,
                                         lisp_length(lisp_as_string(string)->header)));
    return 1;
}

/* SHADOWING-IMPORT: the symbol becomes one of the package's own and a
 * shadowing one, whatever stands in its way: a symbol of that name that
 * was the package's own leaves the package first. */
static int shadowing_import_symbol(lisp symbol, lisp package)
{
    const struct lisp_string *name;
    enum lisp_access access;
    lisp other;

    if (!lisp_is_symbol(symbol)) {
        lisp_wants("a symbol", "SYMBOL", symbol);
        return 0;
    }
    name = lisp_as_string(lisp_as_symbol(symbol)->name);
    access = lisp_find_symbol(package, name->chars, lisp_length(name->header), &other);
    if ((access != LISP_INTERNAL && access != LISP_EXTERNAL) || other != symbol) {
        if (!may_take(package, symbol, "SHADOWING-IMPORT"))
            return 0;
        if (access == LISP_INTERNAL || access == LISP_EXTERNAL) {
            if (!may_lose(package, "SHADOWING-IMPORT"))
                return 0;
            lisp_unintern(package, other);
        }
        lisp_import(package, symbol);
    }
    shadow_with(package, symbol);
    return 1;
}

/* UNEXPORT: a symbol that the package offers becomes one that it keeps.
 * One that the package only keeps, or takes from a package it uses, stays
 * as it is; one that its name does not find there is refused. */
static int unexport_symbol(lisp symbol, lisp package)
{
    const struct lisp_string *name;
    enum lisp_access access;
    lisp found;

    if (!lisp_is_symbol(symbol)) {
        lisp_wants("a symbol", "SYMBOL", symbol);
        return 0;
    }
    name = lisp_as_string(lisp_as_symbol(symbol)->name);
    access = lisp_find_symbol(package, name->chars, lisp_length(name->header), &found);
    if (access == LISP_ABSENT || found != symbol) {
        lisp_fail_as("PACKAGE-ERROR", "PACKAGE", package, "UNEXPORT: ~S is not a symbol that the package ~A has",
                     symbol, lisp_as_package(package)->name);
        return 0;
    }
    if (access != LISP_EXTERNAL)
        return 1;
    if (package == lisp_roots.keyword) {
        lisp_fail_as("PACKAGE-ERROR", "PACKAGE", package,
                     "UNEXPORT: ~S is a keyword, and every keyword is external in the package KEYWORD", symbol);
        return 0;
    }
    if (!may_lose(package, "UNEXPORT"))
        return 0;
    lisp_unexport(package, symbol);
    return 1;
}

/* IMPORT, SHADOW, SHADOWING-IMPORT and UNEXPORT take one thing or a list
 * of them, and then the package, which is the current one when nothing
 * says. A list is gone through in its order, and what was done before a
 * refusal stays done. */
static lisp for_each_symbol(unsigned argc, lisp *argv, int (*each)(lisp item, lisp package))
{
    lisp package = live(argc > 1 ? package_of(argv[1]) : lisp_current_package()), items = argv[0];

    if (!package)
        return NIL;
    while (items != NIL) {
        if (!each(lisp_is_cons(items) ? lisp_as_cons(items)->car : items, package))
            return NIL;
        items = lisp_is_cons(items) ? lisp_as_cons(items)->cdr : NIL;
    }
    return T;
}

PRIMITIVE(p_import)
{
    return for_each_symbol(argc, argv, import_symbol);
}

PRIMITIVE(p_shadow)
{
    return for_each_symbol(argc, argv, shadow_name);
}

PRIMITIVE(p_shadowing_import)
{
    return for_each_symbol(argc, argv, shadowing_import_symbol);
}

PRIMITIVE(p_unexport)
{
    return for_each_symbol(argc, argv, unexport_symbol);
}

/* UNINTERN: one of the package's own symbols leaves it, and T; NIL for a
 * symbol that is not one of its own. A shadowing symbol is refused when
 * two of the packages that are used offer different symbols of its name:
 * without it the name would stand for both. */
PRIMITIVE(p_unintern)
{
    lisp package = live(argc > 1 ? package_of(argv[1]) : lisp_current_package()), symbol = argv[0], found, first = 0;
    const struct lisp_string *name;
    enum lisp_access access;

    if (!package)
        return NIL;
    SYMBOL(symbol);
    name = lisp_as_string(lisp_as_symbol(symbol)->name);
    access = lisp_find_symbol(package, name->chars, lisp_length(name->header), &found);
    if ((access != LISP_INTERNAL && access != LISP_EXTERNAL) || found != symbol)
        return NIL;
    if (!may_lose(package, "UNINTERN"))
        return NIL;
    if (shadows(package, symbol))
        for (lisp uses = lisp_as_package(package)->uses; uses != NIL; uses = lisp_as_cons(uses)->cdr)
            if (lisp_find_symbol(lisp_as_cons(uses)->car, name->chars, lisp_length(name->header), &found) ==
                LISP_EXTERNAL) {
                if (first && found != first)
                    return lisp_fail_as("CLARA:NAME-CONFLICT", "PACKAGE", package,
                                        "UNINTERN: without ~S the name would stand for two symbols in the package ~A, "
                                        "~S and ~S",
                                        symbol, lisp_as_package(package)->name, first, found);
                first = found;
            }
    lisp_unintern(package, symbol);
    return T;
}

/* RENAME-PACKAGE, with what lisp/boot.lisp made of its arguments: the
 * package, its new name, a string, and its new nicknames, a list of
 * strings. A name that another package has is refused, and so are the
 * five packages that the substrate holds, which the system finds by their
 * names. */
PRIMITIVE(p_rename_package)
{
    lisp package = live(package_of(argv[0]));

    if (!package)
        return NIL;
    if (package == lisp_roots.keyword || package == lisp_roots.common_lisp || package == lisp_roots.user ||
        package == lisp_roots.clara || package == lisp_roots.unsafe)
        return lisp_fail_as("PACKAGE-ERROR", "PACKAGE", package,
                            "the package ~A is one that the system cannot do without, and keeps its name",
                            lisp_as_package(package)->name);
    for (unsigned i = 0; i < 2; i++)
        for (lisp names = i ? argv[2] : lisp_cons(argv[1], NIL); names != NIL; names = lisp_as_cons(names)->cdr) {
            const struct lisp_string *name;
            lisp other;

            if (!lisp_is_cons(names) || !lisp_is(lisp_as_cons(names)->car, LISP_STRING))
                return lisp_wants("a list of strings for the names of a package",
                                  lisp_is_cons(names) ? NULL : "LIST", names);
            name = lisp_as_string(lisp_as_cons(names)->car);
            other = lisp_find_package(name->chars, lisp_length(name->header));
            if (other && other != package)
                return lisp_fail_as("PACKAGE-ERROR", "PACKAGE", package, "there is a package named ~A already",
                                    lisp_as_cons(names)->car);
        }
    lisp_as_package(package)->name = argv[1];
    lisp_as_package(package)->nicknames = argv[2];
    return package;
}

/* A package that uses PACKAGE and has, by the name of SYMBOL, another symbol that is no shadowing symbol
 * there: the first such package, with its symbol in *other, or 0. To make SYMBOL external would give that
 * package two symbols of one name, its own and the one that it inherits (CLHS 11.1.1.2.5, issue #534). */
static lisp export_conflict(lisp package, lisp symbol, lisp *other)
{
    const struct lisp_string *name = lisp_as_string(lisp_as_symbol(symbol)->name);

    for (lisp all = lisp_roots.packages; all != NIL; all = lisp_as_cons(all)->cdr) {
        lisp user = lisp_as_cons(all)->car;

        for (lisp uses = lisp_as_package(user)->uses; uses != NIL; uses = lisp_as_cons(uses)->cdr)
            if (lisp_as_cons(uses)->car == package &&
                lisp_find_symbol(user, name->chars, lisp_length(name->header), other) != LISP_ABSENT &&
                *other != symbol && !shadows(user, *other))
                return user;
    }
    return 0;
}

/* (export symbols [package]): a symbol or a list of them. A symbol that the package does not have is a
 * PACKAGE-ERROR (issue #669), and a symbol whose name a package that uses this one has for another symbol is a
 * CLARA:NAME-CONFLICT with that package in it, as SBCL has it. The files of the system make no such conflict:
 * a name that a file exports from COMMON-LISP is no name of a symbol that an earlier file read into a package
 * which uses COMMON-LISP. lisp/boot.lisp gives EXPORT the restart for the conflict. EXPORT goes through its
 * symbols two times: the first time it looks, and the second time it exports. So it changes nothing when it
 * refuses a symbol, as IMPORT and UNINTERN do, and as SBCL has it. */
PRIMITIVE(p_export)
{
    lisp package = live(argc > 1 ? package_of(argv[1]) : lisp_current_package());
    int pass;

    if (!package)
        return NIL;
    for (pass = 0; pass < 2; pass++)
        for (lisp symbols = argv[0]; symbols != NIL; symbols = lisp_is_cons(symbols) ? lisp_as_cons(symbols)->cdr : NIL) {
            lisp symbol = lisp_is_cons(symbols) ? lisp_as_cons(symbols)->car : symbols, found, user, other;
            const struct lisp_string *name;

            if (pass) {
                lisp_export(package, symbol);
                continue;
            }
            SYMBOL(symbol);
            name = lisp_as_string(lisp_as_symbol(symbol)->name);
            if (lisp_find_symbol(package, name->chars, lisp_length(name->header), &found) == LISP_ABSENT ||
                found != symbol)
                return lisp_fail_as("PACKAGE-ERROR", "PACKAGE", package,
                                    "EXPORT: ~S is not a symbol that the package ~A has", symbol,
                                    lisp_as_package(package)->name);
            if (lisp_find_symbol(package, name->chars, lisp_length(name->header), &found) != LISP_EXTERNAL &&
                (user = export_conflict(package, symbol, &other)))
                return lisp_fail_as("CLARA:NAME-CONFLICT", "PACKAGE", user,
                                    "EXPORT: the package ~A uses the package ~A and has the symbol ~S of that name "
                                    "already, and ~S would be a second one",
                                    lisp_as_package(user)->name, lisp_as_package(package)->name, other, symbol);
        }
    return T;
}

/* Structures, for DEFSTRUCT (lisp/boot.lisp). The type of one is the list
 * DEFSTRUCT made of its name and the names of its slots. */
PRIMITIVE(p_make_structure) /* (name slot...) and a value for each slot */
{
    struct lisp_structure *s;

    if (!lisp_is_cons(argv[0]))
        return lisp_wants("the name and the slots of a structure, in a list", "CONS", argv[0]);
    s = lisp_alloc(LISP_STRUCTURE, argc - 1);
    s->type = argv[0];
    memcpy(s->slots, argv + 1, (argc - 1) * sizeof(lisp));
    return (lisp)(uintptr_t)s | LISP_TAG_OBJECT;
}

/* A structure of a type that includes another is one of the other type as
 * well (DEFSTRUCT's :INCLUDE): its slots begin with the other's, so what
 * reads a slot of the one reads it of the other. DEFSTRUCT leaves the name
 * of the type that a type includes under %INCLUDES on the property list of
 * its name. */
static lisp included(lisp name)
{
    static lisp includes; /* found once in a boot: a symbol of COMMON-LISP, which stays */

    if (!lisp_is_symbol(name) || name == NIL)
        return NIL;
    if (!includes)
        includes = lisp_symbol_in(lisp_roots.common_lisp, "%INCLUDES", 0);
    for (lisp p = lisp_as_symbol(name)->plist; lisp_is_cons(p) && lisp_is_cons(lisp_as_cons(p)->cdr);
         p = lisp_as_cons(lisp_as_cons(p)->cdr)->cdr)
        if (lisp_as_cons(p)->car == includes)
            return lisp_as_cons(lisp_as_cons(p)->cdr)->car;
    return NIL;
}

static int is_structure(lisp x, lisp name)
{
    lisp type;

    if (!lisp_is(x, LISP_STRUCTURE))
        return 0;
    type = lisp_as_cons(lisp_as_structure(x)->type)->car;
    for (unsigned depth = 0; type != name; depth++)
        if (depth == 64 || (type = included(type)) == NIL)
            return 0;
    return 1;
}

PRIMITIVE(p_structure_p) /* object name */
{
    return boolean(is_structure(argv[0], argv[1]));
}

/* %STRUCTURE-FROM-PLIST: the structure that a type's constructor makes of a
 * plist of slots and values. The reader makes (%STRUCTURE-FROM-PLIST 'name
 * (:slot value ...)) for a #S with a comma in it inside a backquote (read.c);
 * the backquote fills the plist in when the form runs, and the printer writes
 * the form back as the #S (print.c, issue #615). The constructor is the one
 * that DEFSTRUCT left under %CONSTRUCTOR on the name, looked up now so that a
 * redefinition of the type is seen. (%MAKE-STRUCTURE above builds a structure
 * of positional slots; this one takes a plist and the keyword constructor.) */
PRIMITIVE(p_structure_from_plist) /* name plist */
{
    lisp *base = lisp_stack(), constructor = NIL, indicator = lisp_symbol_in(lisp_roots.common_lisp, "%CONSTRUCTOR", 0), list, value;

    if (lisp_is_symbol(argv[0]) && argv[0] != NIL)
        for (lisp p = lisp_as_symbol(argv[0])->plist; lisp_is_cons(p) && lisp_is_cons(lisp_as_cons(p)->cdr);
             p = lisp_as_cons(lisp_as_cons(p)->cdr)->cdr)
            if (lisp_as_cons(p)->car == indicator)
                constructor = lisp_as_cons(lisp_as_cons(p)->cdr)->car;
    if (!lisp_is_symbol(constructor) || constructor == NIL || lisp_as_symbol(constructor)->function == LISP_UNBOUND)
        return lisp_fail("~S is not the name of a structure that a #S inside a backquote can make", argv[0]);
    for (list = argv[1]; lisp_is_cons(list); list = lisp_as_cons(list)->cdr)
        if (!lisp_push(lisp_as_cons(list)->car)) {
            lisp_stack_drop(base);
            return NIL;
        }
    value = lisp_apply(constructor, (unsigned)(lisp_stack() - base), base);
    lisp_stack_drop(base);
    return value;
}

PRIMITIVE(p_structure_ref) /* object name index */
{
    uint64_t i;

    if (!is_structure(argv[0], argv[1]))
        return lisp_fail("~S is not a structure of type ~S", argv[0], argv[1]);
    if (!index_in(argv[2], lisp_length(lisp_as_structure(argv[0])->header), &i))
        return NIL;
    return lisp_as_structure(argv[0])->slots[i];
}

PRIMITIVE(p_structure_set) /* object name index value */
{
    uint64_t i;

    if (!is_structure(argv[0], argv[1]))
        return lisp_fail("~S is not a structure of type ~S", argv[0], argv[1]);
    if (!index_in(argv[2], lisp_length(lisp_as_structure(argv[0])->header), &i))
        return NIL;
    return lisp_as_structure(argv[0])->slots[i] = argv[3];
}

/* EQUALP: what EQUAL takes for the same, and more: two numbers that are
 * the same number, whatever their kinds; two characters and two strings
 * that differ in the case of their letters only; two arrays of one shape,
 * whatever each can hold, with elements that are EQUALP in turn; two
 * structures of one type whose slots are. A hash table is EQUALP to itself. */
/* Two arrays have the same shape: as many dimensions, each as long, where a vector is as long as its fill
 * pointer says. */
static int same_shape(const struct lisp_array *a, const struct lisp_array *b)
{
    lisp d = a->dimensions, e = b->dimensions;

    if (a->rank != b->rank)
        return 0;
    if (a->rank == 1)
        return a->active == b->active;
    for (; lisp_is_cons(d) && lisp_is_cons(e); d = lisp_as_cons(d)->cdr, e = lisp_as_cons(e)->cdr)
        if (lisp_as_cons(d)->car != lisp_as_cons(e)->car)
            return 0;
    return a->total == b->total;
}

/* Are two numbers the same number, as = asks? Nothing is made in the
 * heap for the answer, and so nothing fails: a hash table asks it in the
 * middle of its own work. Two rationals are the same number exactly when
 * they are EQL, and a ratio is a float when it is the double float that
 * rational.c finds for it. A complex number is another number when the
 * real parts are the same and the imaginary ones are, of which a real
 * number's is zero. */
static int same_number(lisp a, lisp b)
{
    uint64_t bits, other;

    if (lisp_is(a, LISP_COMPLEX) || lisp_is(b, LISP_COMPLEX))
        return same_number(real_part(a), real_part(b)) &&
               same_number(lisp_is(a, LISP_COMPLEX) ? lisp_as_complex(a)->imaginary : lisp_fixnum(0),
                           lisp_is(b, LISP_COMPLEX) ? lisp_as_complex(b)->imaginary : lisp_fixnum(0));
    if (lisp_is_rational(a) && lisp_is_rational(b))
        return lisp_eql(a, b);
    if (lisp_is(a, LISP_RATIO) || lisp_is(b, LISP_RATIO)) {
        float_bits(lisp_is(a, LISP_RATIO) ? b : a, 1, &other); /* a float, which is a double float as it stands */
        return lisp_ratio_double(lisp_is(a, LISP_RATIO) ? a : b, &bits) && bits == other;
    }
    return !order(a, b);
}

static int tables_equalp(lisp a, lisp b);

/* Two structures of one DEFSTRUCT are EQUALP when their slots are, the one after the other. Two hash tables
 * are when they have the same test and the same keys with EQUALP values (tables_equalp, below). An instance
 * of a class is no structure for the standard: it is EQUALP to itself only. */
static int equalp(lisp a, lisp b)
{
    struct lisp_array v, w;

    for (;;) {
        if (a == b)
            return 1;
        if (is_number(a) || is_number(b))
            return is_number(a) && is_number(b) && same_number(a, b);
        if (lisp_is_character(a) || lisp_is_character(b))
            return lisp_is_character(a) && lisp_is_character(b) &&
                   lower(lisp_character_code(a)) == lower(lisp_character_code(b));
        if (lisp_is_cons(a) && lisp_is_cons(b)) {
            if (lisp_out_of_stack() || !equalp(lisp_as_cons(a)->car, lisp_as_cons(b)->car))
                return 0;
            a = lisp_as_cons(a)->cdr;
            b = lisp_as_cons(b)->cdr;
            continue;
        }
        if (lisp_array(a, &v)) {
            if (!lisp_array(b, &w) || !same_shape(&v, &w) || lisp_out_of_stack())
                return 0;
            for (uint64_t i = 0; i < (v.rank == 1 ? v.active : v.total); i++)
                if (!equalp(lisp_array_element(&v, i), lisp_array_element(&w, i)))
                    return 0;
            return 1;
        }
        if (is_pathname(a) || is_pathname(b)) /* two pathnames are EQUALP when they are EQUAL */
            return equal(a, b);
        if (lisp_is(a, LISP_STRUCTURE) && lisp_is(b, LISP_STRUCTURE)) {
            const struct lisp_structure *s = lisp_as_structure(a), *t = lisp_as_structure(b);
            static lisp table, instance; /* found once in a boot: symbols of COMMON-LISP, which stay */

            if (!table) {
                instance = lisp_symbol_in(lisp_roots.common_lisp, "STANDARD-OBJECT", 1);
                table = lisp_symbol_in(lisp_roots.common_lisp, "HASH-TABLE", 1);
            }
            if (lisp_as_cons(s->type)->car != lisp_as_cons(t->type)->car || s->header != t->header ||
                lisp_as_cons(s->type)->car == instance || lisp_out_of_stack())
                return 0;
            if (lisp_as_cons(s->type)->car == table)
                return tables_equalp(a, b);
            for (uint64_t i = 0; i < lisp_length(s->header); i++)
                if (!equalp(s->slots[i], t->slots[i]))
                    return 0;
            return 1;
        }
        return 0;
    }
}

PRIMITIVE(p_equalp)
{
    return boolean(equalp(argv[0], argv[1]));
}

/* Hash tables (Julio's issue #284). A table is a structure of the type
 * HASH-TABLE, which lisp/boot.lisp makes: the name of the function that
 * its keys are compared with, EQ, EQL, EQUAL or EQUALP, how many keys it
 * has, and a vector of lists, each of the pairs (key . value) whose keys
 * come to one number, a hash, that leads to that place. The vector is as
 * long as a power of two, and is let go for one twice as long when the
 * table has two keys for each of its places.
 *
 * The number of a key is made of what the table's test looks at, so that
 * two keys which are the same to the test have one number. For EQ and EQL
 * that is the key's own word: an integer, a character and a single float
 * are their words, and anything else is where it lies in the heap, which
 * it keeps for as long as it is there, since nothing in the heap moves
 * and a world that was saved comes back with every object where it was
 * (%ADDRESS, below). A double float is its bits, of which two objects can
 * hold the same, a bignum its pieces, and a ratio its two integers. For EQUAL it is made of the characters of a string and of
 * the first elements of a list, and for EQUALP of those without the case
 * of their letters, of the elements of a vector, and of a number's worth,
 * since 1 and 1.0 are one key there. */
enum { HASH_TEST, HASH_COUNT, HASH_PLACES, HASH_SLOTS };
enum hash_test { HASH_EQ, HASH_EQL, HASH_EQUAL, HASH_EQUALP, HASH_TESTS, HASH_SXHASH = HASH_TESTS };

static uint64_t mixed(uint64_t x)
{
    x ^= x >> 30;
    x *= 0xbf58476d1ce4e5b9ULL;
    x ^= x >> 27;
    x *= 0x94d049bb133111ebULL;
    return x ^ (x >> 31);
}

/* The number of a number for EQUALP: of the integer that a float is the
 * worth of, when it is the worth of one, and otherwise of its bits as a
 * double float, which every single float has exactly. A ratio that is
 * the worth of a double float has that one's number, and any other has
 * the number of its two integers. A complex number whose imaginary part is
 * a zero is the same number as its real part, and has that one's number;
 * any other has one that is made of both parts'. */
static uint64_t number_hash(lisp x)
{
    uint64_t bits;
    int64_t whole;

    if (lisp_is(x, LISP_COMPLEX))
        return order(lisp_as_complex(x)->imaginary, lisp_fixnum(0))
                   ? mixed(number_hash(lisp_as_complex(x)->real) + 31 * number_hash(lisp_as_complex(x)->imaginary))
                   : number_hash(lisp_as_complex(x)->real);
    if (lisp_is_fixnum(x))
        return mixed((uint64_t)lisp_fixnum_value(x));
    if (lisp_is(x, LISP_BIGNUM)) /* a double float that is the same number, when there is one, has its bits as its number */
        return lisp_integer_float(1, x, &bits) && !lisp_integer_compare_float(x, 1, bits) ? mixed(bits)
                                                                                           : mixed(lisp_integer_hash(x));
    if (lisp_is(x, LISP_RATIO))
        return mixed(lisp_ratio_double(x, &bits) ? bits : lisp_ratio_hash(x));
    float_bits(x, 1, &bits);
    if (!(bits << 1))
        return mixed(0);
    if (lisp_float_whole(1, bits, LISP_ROUND_TO_ZERO) == bits && lisp_float_integer(1, bits, &whole))
        return mixed((uint64_t)whole);
    return mixed(bits);
}

static uint64_t hash(lisp x, enum hash_test test, unsigned depth)
{
    uint64_t h = 0xcbf29ce484222325ULL, n;
    struct lisp_array a;

    if (test == HASH_EQUALP && is_number(x))
        return number_hash(x);
    if (test == HASH_EQUALP && lisp_is_character(x))
        return mixed(lower(lisp_character_code(x)) + 0x100000000ULL);
    if (test >= HASH_EQUAL && lisp_is_cons(x)) {
        for (n = 0; lisp_is_cons(x) && n < 8; n++, x = lisp_as_cons(x)->cdr)
            h = mixed(h ^ (depth < 3 ? hash(lisp_as_cons(x)->car, test, depth + 1) : 0));
        return lisp_is_cons(x) || depth >= 3 ? h : mixed(h ^ hash(x, test, depth + 1));
    }
    if ((test == HASH_EQUAL || test == HASH_SXHASH) && lisp_is(x, LISP_STRING)) {
        const struct lisp_string *s = lisp_as_string(x);

        for (uint64_t i = 0; i < lisp_length(s->header); i++)
            h = (h ^ s->chars[i]) * 0x100000001b3ULL;
        return mixed(h);
    }
    /* What EQUAL takes for one key has one number: a string that is no simple one has the number of the simple
     * string with its characters, and a vector of bits the number of its bits. */
    if ((test == HASH_EQUAL || test == HASH_SXHASH) && lisp_is(x, LISP_STRUCTURE) && lisp_array(x, &a) && a.rank == 1 &&
        (a.text || a.kind == LISP_ARRAY_BIT)) {
        for (uint64_t i = 0; i < a.active; i++)
            h = (h ^ (a.text ? lisp_as_string(a.storage)->chars[a.first + i]
                             : (uint32_t)lisp_fixnum_value(lisp_array_element(&a, i)))) *
                0x100000001b3ULL;
        return mixed(a.text ? h : h ^ 0x62697473ULL);
    }
    /* Two pathnames that are EQUAL have the same five parts before the version, and EQUALP takes them as EQUAL
     * does. The namestring of a logical pathname says its version, so it is no number for the two. */
    if (test >= HASH_EQUAL && is_pathname(x)) {
        for (unsigned i = 0; i < 5; i++)
            h = mixed(h ^ hash(lisp_as_structure(x)->slots[i], HASH_EQUAL, depth + 1));
        return mixed(h ^ 0x70617468ULL);
    }
    if (test == HASH_EQUALP && lisp_array(x, &a)) {
        n = a.rank == 1 ? a.active : a.total;
        h ^= n;
        for (uint64_t i = 0; i < n && i < 8 && depth < 3; i++)
            h = mixed(h ^ hash(lisp_array_element(&a, i), test, depth + 1));
        return mixed(h);
    }
    if (test == HASH_EQUALP && lisp_is(x, LISP_STRUCTURE))
        return mixed(lisp_as_cons(lisp_as_structure(x)->type)->car);
    /* SXHASH has one number for two objects that are similar (CLHS 3.2.4.2.2), and those need not be EQUAL: two
     * symbols of one name have the number of the name, whatever their packages are (issue #666), and the two
     * zeros of a kind of float have one number, also as a part of a complex number (issue #667). A table of
     * the test EQUAL keeps the address of a symbol and the bits of a float, which cost less. */
    if (test == HASH_SXHASH && lisp_is_symbol(x)) {
        const struct lisp_string *s = lisp_as_string(lisp_as_symbol(x)->name);

        for (uint64_t i = 0; i < lisp_length(s->header); i++)
            h = (h ^ s->chars[i]) * 0x100000001b3ULL;
        return mixed(h ^ 0x73796d626f6cULL);
    }
    if (test == HASH_SXHASH && lisp_is_single(x) && !(uint32_t)(lisp_single_bits(x) << 1))
        return mixed(lisp_single(0));
    if (test == HASH_SXHASH && lisp_is(x, LISP_DOUBLE) && !(lisp_as_double(x)->bits << 1))
        return mixed(0);
    if (lisp_is(x, LISP_DOUBLE))
        return mixed(lisp_as_double(x)->bits);
    if (lisp_is(x, LISP_BIGNUM))
        return mixed(lisp_integer_hash(x));
    if (lisp_is(x, LISP_RATIO))
        return mixed(lisp_ratio_hash(x));
    if (lisp_is(x, LISP_COMPLEX))
        return mixed(hash(lisp_as_complex(x)->real, test, depth) + 31 * hash(lisp_as_complex(x)->imaginary, test, depth));
    return mixed(x);
}

static lisp hash_names[HASH_TESTS]; /* found once in a boot: symbols of COMMON-LISP, which stay */

/* The table that x is, and its test in *test when somebody wants it: NULL when x is no hash table, and nothing
 * is said then. */
static struct lisp_structure *table_of(lisp x, enum hash_test *test)
{
    static const char *const names[HASH_TESTS] = { "EQ", "EQL", "EQUAL", "EQUALP" };
    static lisp name;
    struct lisp_structure *s;

    if (!name) {
        name = lisp_symbol_in(lisp_roots.common_lisp, "HASH-TABLE", 1);
        for (unsigned i = 0; i < HASH_TESTS; i++)
            hash_names[i] = lisp_symbol_in(lisp_roots.common_lisp, names[i], 1);
    }
    s = lisp_is(x, LISP_STRUCTURE) ? lisp_as_structure(x) : NULL;
    if (s && lisp_as_cons(s->type)->car == name && lisp_length(s->header) == HASH_SLOTS &&
        lisp_is_fixnum(s->slots[HASH_COUNT]) && lisp_is(s->slots[HASH_PLACES], LISP_VECTOR) &&
        lisp_length(lisp_as_vector(s->slots[HASH_PLACES])->header))
        for (unsigned i = 0; i < HASH_TESTS; i++)
            if (s->slots[HASH_TEST] == hash_names[i]) {
                if (test)
                    *test = (enum hash_test)i;
                return s;
            }
    return NULL;
}

static struct lisp_structure *hash_table(lisp x, enum hash_test *test)
{
    struct lisp_structure *s = table_of(x, test);

    if (!s)
        lisp_wants("a hash table", "HASH-TABLE", x);
    return s;
}

/* Where the list of a key's number begins in a table, and, in *link, the
 * cons of that list whose CAR is the key's pair, or NIL when the table has
 * not got the key; *before is the cons before that one, or NIL. */
static lisp *hash_place(const struct lisp_structure *table, enum hash_test test, lisp key, lisp *link, lisp *before)
{
    struct lisp_vector *places = lisp_as_vector(table->slots[HASH_PLACES]);
    lisp *place = &places->items[hash(key, test, 0) & (lisp_length(places->header) - 1)];

    if (before)
        *before = NIL;
    for (*link = *place; lisp_is_cons(*link); *link = lisp_as_cons(*link)->cdr) {
        lisp held = lisp_as_cons(lisp_as_cons(*link)->car)->car;

        if (test == HASH_EQ      ? held == key
            : test == HASH_EQL   ? eql(held, key)
            : test == HASH_EQUAL ? equal(held, key)
                                 : equalp(held, key))
            return place;
        if (before)
            *before = *link;
    }
    *link = NIL;
    return place;
}

/* EQUALP of two hash tables: the same test, the same number of keys, and for each key of the one a value in
 * the other that is EQUALP to its own. A key is looked for as the test of the tables has it. Nothing is made
 * in the heap. Two tables that hold themselves end with the error for a full stack, as two structures that
 * hold themselves do. */
static int tables_equalp(lisp a, lisp b)
{
    enum hash_test test, other;
    const struct lisp_structure *s = table_of(a, &test), *t = table_of(b, &other);
    const struct lisp_vector *places;
    lisp link;

    if (!s || !t || test != other || s->slots[HASH_COUNT] != t->slots[HASH_COUNT] || lisp_out_of_stack())
        return 0;
    places = lisp_as_vector(s->slots[HASH_PLACES]);
    for (uint64_t i = 0; i < lisp_length(places->header); i++)
        for (lisp c = places->items[i]; lisp_is_cons(c); c = lisp_as_cons(c)->cdr) {
            lisp pair = lisp_as_cons(c)->car;

            if (!lisp_is_cons(pair))
                return 0;
            hash_place(t, test, lisp_as_cons(pair)->car, &link, NULL);
            if (link == NIL || !equalp(lisp_as_cons(pair)->cdr, lisp_as_cons(lisp_as_cons(link)->car)->cdr))
                return 0;
        }
    return 1;
}

PRIMITIVE(p_gethash) /* key table, and what to give when the table has not got the key */
{
    enum hash_test test;
    const struct lisp_structure *table = hash_table(argv[1], &test);
    lisp link;

    if (!table)
        return NIL;
    hash_place(table, test, argv[0], &link, NULL);
    lisp_values.count = 2;
    lisp_values.value[0] = link != NIL ? lisp_as_cons(lisp_as_cons(link)->car)->cdr : argc > 2 ? argv[2] : NIL;
    lisp_values.value[1] = boolean(link != NIL);
    return lisp_values.value[0];
}

/* (%puthash key table value), or with what GETHASH would give for a key
 * that is not there before the value, which is how SETF writes a place
 * that was read with one. */
PRIMITIVE(p_puthash)
{
    enum hash_test test;
    struct lisp_structure *table = hash_table(argv[1], &test);
    lisp value = argv[argc - 1], link, *place;
    uint64_t length, count;

    if (!table)
        return NIL;
    place = hash_place(table, test, argv[0], &link, NULL);
    if (link != NIL)
        return lisp_as_cons(lisp_as_cons(link)->car)->cdr = value;
    *place = lisp_cons(lisp_cons(argv[0], value), lisp_is_cons(*place) ? *place : NIL);
    count = (uint64_t)lisp_fixnum_value(table->slots[HASH_COUNT]) + 1;
    table->slots[HASH_COUNT] = lisp_fixnum((int64_t)count);
    length = lisp_length(lisp_as_vector(table->slots[HASH_PLACES])->header);
    if (count > 2 * length && length < (1ULL << 30) && lisp_heap_room(1 + 2 * length)) {
        const struct lisp_vector *old = lisp_as_vector(table->slots[HASH_PLACES]);
        lisp longer = lisp_make_vector(2 * length);
        struct lisp_vector *places = lisp_as_vector(longer);

        for (uint64_t i = 0; i < 2 * length; i++)
            places->items[i] = NIL;
        for (uint64_t i = 0; i < length; i++)
            for (lisp next, rest = old->items[i]; lisp_is_cons(rest); rest = next) {
                lisp *to = &places->items[hash(lisp_as_cons(lisp_as_cons(rest)->car)->car, test, 0) & (2 * length - 1)];

                next = lisp_as_cons(rest)->cdr;
                lisp_as_cons(rest)->cdr = *to;
                *to = rest;
            }
        table->slots[HASH_PLACES] = longer;
    }
    return value;
}

PRIMITIVE(p_remhash)
{
    enum hash_test test;
    struct lisp_structure *table = hash_table(argv[1], &test);
    lisp link, before, *place;

    if (!table)
        return NIL;
    place = hash_place(table, test, argv[0], &link, &before);
    if (link == NIL)
        return NIL;
    if (before != NIL)
        lisp_as_cons(before)->cdr = lisp_as_cons(link)->cdr;
    else
        *place = lisp_as_cons(link)->cdr;
    table->slots[HASH_COUNT] = lisp_fixnum(lisp_fixnum_value(table->slots[HASH_COUNT]) - 1);
    return T;
}

PRIMITIVE(p_clrhash)
{
    struct lisp_structure *table = hash_table(argv[0], NULL);
    struct lisp_vector *places;

    if (!table)
        return NIL;
    places = lisp_as_vector(table->slots[HASH_PLACES]);
    for (uint64_t i = 0; i < lisp_length(places->header); i++)
        places->items[i] = NIL;
    table->slots[HASH_COUNT] = lisp_fixnum(0);
    return argv[0];
}

/* (%hash-pairs table): the pairs of a table, (key . value), in a new
 * list. MAPHASH and what else goes through a table go through that list
 * (lisp/boot.lisp), so a table may be changed meanwhile; a pair is the
 * table's own, and a value that is written while the list is walked is
 * seen. */
PRIMITIVE(p_hash_pairs)
{
    const struct lisp_structure *table = hash_table(argv[0], NULL);
    const struct lisp_vector *places;
    lisp pairs = NIL;

    if (!table)
        return NIL;
    places = lisp_as_vector(table->slots[HASH_PLACES]);
    for (uint64_t i = lisp_length(places->header); i--;)
        for (lisp rest = places->items[i]; lisp_is_cons(rest); rest = lisp_as_cons(rest)->cdr)
            pairs = lisp_cons(lisp_as_cons(rest)->car, pairs);
    return pairs;
}

PRIMITIVE(p_hash_table_count)
{
    const struct lisp_structure *table = hash_table(argv[0], NULL);

    return table ? table->slots[HASH_COUNT] : NIL;
}

PRIMITIVE(p_hash_table_test)
{
    const struct lisp_structure *table = hash_table(argv[0], NULL);

    return table ? table->slots[HASH_TEST] : NIL;
}

/* SXHASH: a number for an object that two objects have alike when they are
 * EQUAL, or similar, and that is no less than zero. */
PRIMITIVE(p_sxhash)
{
    return lisp_fixnum((int64_t)(hash(argv[0], HASH_SXHASH, 0) & (uint64_t)LISP_FIXNUM_MAX));
}

/* Numbers by chance (Julio's issue #283). A state is a structure of the
 * type RANDOM-STATE, which lisp/boot.lisp makes: eight slots, each half of
 * one of the four words of 64 bits that the generator goes by, the lower
 * half first, since an integer here has 63. The generator is xoshiro256**
 * (Blackman and Vigna, Scrambled Linear Pseudorandom Number Generators,
 * 2018): each number is made of the state by a rule, and the state moves
 * on by one, so a copy of a state draws the same numbers again. That is
 * what a program wants that is to run once more as it ran, and what a key
 * must not come of: lisp/random.lisp is for those. */
static uint64_t turned_left(uint64_t x, unsigned by)
{
    return x << by | x >> (64 - by);
}

static uint64_t random_next(uint64_t *s)
{
    uint64_t result = turned_left(s[1] * 5, 7) * 9, t = s[1] << 17;

    s[2] ^= s[0];
    s[3] ^= s[1];
    s[1] ^= s[2];
    s[0] ^= s[3];
    s[2] ^= t;
    s[3] = turned_left(s[3], 45);
    return result;
}

/* The four words of a state; 0 when it is none. A state of nothing but
 * zeroes would stay one, and stands for another. */
static int random_state(lisp state, lisp name, uint64_t *s)
{
    struct lisp_structure *structure;

    if (!is_structure(state, name) || lisp_length(lisp_as_structure(state)->header) != 8)
        return 0;
    structure = lisp_as_structure(state);
    for (unsigned i = 0; i < 8; i++) {
        lisp half = structure->slots[i];

        if (!lisp_is_fixnum(half) || lisp_fixnum_value(half) < 0 || lisp_fixnum_value(half) > 0xffffffffLL)
            return 0;
        s[i / 2] = i & 1 ? s[i / 2] | (uint64_t)lisp_fixnum_value(half) << 32 : (uint64_t)lisp_fixnum_value(half);
    }
    if (!(s[0] | s[1] | s[2] | s[3]))
        s[0] = 0x9e3779b97f4a7c15ULL;
    return 1;
}

static void random_keep(lisp state, const uint64_t *s)
{
    for (unsigned i = 0; i < 8; i++)
        lisp_as_structure(state)->slots[i] = lisp_fixnum((int64_t)(s[i / 2] >> (i & 1 ? 32 : 0) & 0xffffffffULL));
}

/* (%random limit state name): a number from zero up to the limit, the
 * limit itself not among them, each as likely as any other. Below an
 * integer it is what is left of a number of 64 bits after dividing by the
 * limit, and a number from the uneven stretch at the low end is thrown
 * away for another. Below an integer that is no fixnum it is as many
 * bits as the limit has, thirty-two at a time, and a number that is not
 * below the limit is thrown away. Below a float it is the limit times one of the 2^24
 * fractions from 0 to 1 that are as far from one another, 2^53 of them for
 * a double float, and a product that was rounded up to the limit itself
 * is thrown away. */
PRIMITIVE(p_random)
{
    lisp limit = argv[0];
    uint64_t s[4], n, bits = 0, limit_bits;
    int wide = lisp_is(limit, LISP_DOUBLE);

    if (!(lisp_is_integer(limit) || lisp_is_float(limit)) || order(limit, lisp_fixnum(0)) <= 0)
        return lisp_type_error(limit, lisp_type("(OR (INTEGER 1) (FLOAT (0)))"),
                               "RANDOM wants an integer or a float above zero, and ~S is not one", limit);
    if (!random_state(argv[1], argv[2], s))
        return lisp_type_error(argv[1], lisp_type("RANDOM-STATE"), "RANDOM wants a random state, and ~S is not one",
                               argv[1]);
    if (lisp_is_fixnum(limit)) {
        n = (uint64_t)lisp_fixnum_value(limit);
        do
            bits = random_next(s);
        while (bits < -n % n);
        random_keep(argv[1], s);
        return lisp_fixnum((int64_t)(bits % n));
    }
    if (lisp_is(limit, LISP_BIGNUM)) {
        lisp number;

        n = lisp_integer_length(limit);
        do {
            number = lisp_fixnum(0);
            for (uint64_t left = n; left && number != NIL; left -= left < 32 ? left : 32) {
                unsigned take = left < 32 ? (unsigned)left : 32;

                number = lisp_integer_shift(number, take);
                if (number != NIL)
                    number = lisp_integer_add(number, lisp_fixnum((int64_t)(random_next(s) >> (64 - take))));
            }
            if (number == NIL)
                return NIL;
        } while (lisp_integer_compare(number, limit) >= 0);
        random_keep(argv[1], s);
        return number;
    }
    limit_bits = own_bits(limit);
    do {
        n = random_next(s) >> (wide ? 11 : 40);
        if (n) /* the fraction: the integer as a float, moved down by 24 places or by 53 */
            n = lisp_float_of_integer(wide, (int64_t)n) - (wide ? 53ULL << 52 : 24ULL << 23);
        lisp_float_multiply(wide, limit_bits, n, &bits);
    } while (lisp_float_compare(wide, bits, limit_bits) >= 0);
    random_keep(argv[1], s);
    return float_of(wide, bits);
}

/* (%random-seed state name integer clock): the state begun anew from a
 * number, which SplitMix64 makes the four words of (Steele, Lea and Flood,
 * Fast Splittable Pseudorandom Number Generators, 2014), as the authors of
 * the generator say to do it. With a clock that is not NIL the number is
 * joined by the time of day, where the machine knows it, and the ticks of
 * the timer: a beginning that differs from one start to the next, and that
 * anyone who knows the hour can work out. */
PRIMITIVE(p_random_seed)
{
    uint64_t s[4], z;

    INTEGER(argv[2]);
    if (!random_state(argv[0], argv[1], s))
        return lisp_wants("a random state", "RANDOM-STATE", argv[0]);
    z = (uint64_t)lisp_fixnum_value(argv[2]);
    if (argv[3] != NIL)
        z += timer_clock() * 1000003 + timer_ticks() * 4099;
    for (unsigned i = 0; i < 4; i++) {
        uint64_t x = z += 0x9e3779b97f4a7c15ULL;

        x = (x ^ x >> 30) * 0xbf58476d1ce4e5b9ULL;
        x = (x ^ x >> 27) * 0x94d049bb133111ebULL;
        s[i] = x ^ x >> 31;
    }
    random_keep(argv[0], s);
    return argv[0];
}

/* (%type-of object): what an object is, as the name of the class that it
 * is an instance of when nothing more is known of it (lisp/clos.lisp,
 * which makes CLASS-OF and TYPE-OF of this). A structure is of its type,
 * and so is a condition; an instance of a class that DEFCLASS made is a
 * structure too, of the type STANDARD-OBJECT, and Lisp looks inside. A
 * function that carries a structure is of that structure's type, so a
 * generic function is a STANDARD-GENERIC-FUNCTION and no plain FUNCTION.
 * An array is a STRING, a BIT-VECTOR or a VECTOR when it has one
 * dimension, by what it holds, and an ARRAY otherwise.
 * A float is a SINGLE-FLOAT or a DOUBLE-FLOAT, an integer an INTEGER
 * when it is a fixnum and a BIGNUM when it is none, a ratio a RATIO and a
 * complex number a COMPLEX. What has no class of its own is a T: a thread,
 * a lock, an event. */
PRIMITIVE(p_type_of)
{
    static const char *const names[] = { "INTEGER", "CHARACTER", "NULL",    "SYMBOL",       "CONS",         "STRING",
                                         "VECTOR",  "FUNCTION",  "PACKAGE", "SINGLE-FLOAT", "DOUBLE-FLOAT", "T",
                                         "BIT-VECTOR", "ARRAY", "BIGNUM", "RATIO", "COMPLEX" };
    static lisp symbols[sizeof names / sizeof names[0]]; /* found once in a boot: symbols of COMMON-LISP, which stay */
    lisp x = lisp_carried(argv[0]) ? lisp_carried(argv[0]) : argv[0];
    struct lisp_array a;
    unsigned i;

    if (lisp_is(x, LISP_STRUCTURE) && !lisp_array(x, &a))
        return lisp_as_cons(lisp_as_structure(x)->type)->car;
    if (lisp_is(x, LISP_CONDITION))
        return lisp_as_condition(x)->type;
    /* A thread, a lock and an event each have a class of their own in CLARA
     * (lisp/clos.lisp, issue #489), where before the three were a T. */
    if (lisp_is(x, LISP_THREAD) || lisp_is(x, LISP_LOCK) || lisp_is(x, LISP_EVENT)) {
        static lisp tle[3];
        unsigned k = lisp_is(x, LISP_THREAD) ? 0 : lisp_is(x, LISP_LOCK) ? 1 : 2;

        if (!tle[k])
            tle[k] = lisp_symbol_in(lisp_roots.clara, k == 0 ? "THREAD" : k == 1 ? "LOCK" : "EVENT", 1);
        return tle[k];
    }
    i = lisp_is_fixnum(x)             ? 0
        : lisp_is_character(x)        ? 1
        : x == NIL                    ? 2
        : lisp_is_symbol(x)           ? 3
        : lisp_is_cons(x)             ? 4
        : lisp_is(x, LISP_STRING)     ? 5
        : lisp_is(x, LISP_VECTOR)     ? 6
        : lisp_is(x, LISP_STRUCTURE)  ? (a.rank != 1 ? 13 /* an array with a header: by its shape and its kind */
                                         : a.text ? 5 : a.kind == LISP_ARRAY_BIT ? 12 : 6)
        : lisp_is(x, LISP_FUNCTION)   ? 7
        : lisp_is(x, LISP_PACKAGE)    ? 8
        : lisp_is_single(x)           ? 9
        : lisp_is(x, LISP_DOUBLE)     ? 10
        : lisp_is(x, LISP_BIGNUM)     ? 14
        : lisp_is(x, LISP_RATIO)      ? 15
        : lisp_is(x, LISP_COMPLEX)    ? 16
                                      : 11;
    if (!symbols[i])
        symbols[i] = lisp_symbol_in(lisp_roots.common_lisp, names[i], 1);
    return symbols[i];
}

/* (%address object): where an object lies in the heap, as a number. The
 * object keeps it for as long as it is there, since nothing in the heap
 * moves (heap.c), and a world that was saved comes back with every object
 * where it was (image.c): so it tells an object from every other that is
 * there, and PRINT-UNREADABLE-OBJECT writes it for :IDENTITY (lisp/clos.lisp),
 * as the printer does for an instance that it can ask nobody about
 * (print.c). NIL for what is a word by itself and lies nowhere, an integer,
 * a character or a single float. */
PRIMITIVE(p_address)
{
    lisp x = argv[0];

    if (lisp_is_fixnum(x) || (x & LISP_TAG_MASK) == LISP_TAG_IMMEDIATE)
        return NIL;
    return lisp_fixnum((int64_t)(x & ~LISP_TAG_MASK));
}

/* (clara:object-at address): the object that lies at that address, the way
 * back from the number that %ADDRESS gives (issue #261). It walks the heap
 * from the first object, so it follows no number on trust: a number that
 * names no object, because it lies inside one, in free memory or outside
 * the heap, is refused in words. The address keeps nothing alive: an object
 * that only an error's text named is gone at the next collection, and its
 * memory another object's, so a number that worked once can name nothing,
 * or something else, later. */
PRIMITIVE(p_object_at)
{
    lisp x = argv[0], found;

    if (!lisp_is_fixnum(x) || lisp_fixnum_value(x) < 0)
        return lisp_wants("an address, an integer that is not negative", "(INTEGER 0)", x);
    found = lisp_object_at((uint64_t)lisp_fixnum_value(x));
    if (!found)
        return lisp_fail("no object of the heap begins at ~A", x);
    return found;
}

/* (%function-structure object): the structure that a function carries, or
 * NIL, which is the answer for a function that carries none and for
 * whatever is no function. (%set-function-structure function structure)
 * gives a function one to carry, and gives the function back. A function
 * is a thing to call, and this is how one comes to be something more
 * besides: a generic function is the function that is called under its
 * name, and carries a structure with its methods and the rest of what it
 * keeps (lisp/clos.lisp). To %TYPE-OF and to the printer the function is
 * then what the structure is; to a call it is the function that it was.
 * The function is one that is written in Lisp, and one that nothing else
 * has: a closure, fresh from the form that made it. */
PRIMITIVE(p_function_structure)
{
    return lisp_carried(argv[0]) ? lisp_carried(argv[0]) : NIL;
}

PRIMITIVE(p_set_function_structure)
{
    if (!lisp_is(argv[0], LISP_FUNCTION) ||
        (lisp_function_kind(argv[0]) != LISP_CLOSURE && lisp_function_kind(argv[0]) != LISP_COMPILED))
        return lisp_wants("a function that is written in Lisp", NULL, argv[0]);
    if (!lisp_is(argv[1], LISP_STRUCTURE))
        return lisp_wants("a structure", "STRUCTURE-OBJECT", argv[1]);
    lisp_as_function(argv[0])->structure = argv[1];
    return argv[0];
}

PRIMITIVE(p_copy_structure)
{
    const struct lisp_structure *s = lisp_as_structure(argv[0]);
    struct lisp_structure *copy;

    if (!lisp_is(argv[0], LISP_STRUCTURE))
        return lisp_wants("a structure", "STRUCTURE-OBJECT", argv[0]);
    copy = lisp_alloc(LISP_STRUCTURE, lisp_length(s->header));
    copy->type = s->type;
    memcpy(copy->slots, s->slots, lisp_length(s->header) * sizeof(lisp));
    return (lisp)(uintptr_t)copy | LISP_TAG_OBJECT;
}

/* Calling and evaluating. */
PRIMITIVE(p_funcall)
{
    return lisp_apply(argv[0], argc - 1, argv + 1);
}

/* (apply function argument... list): the items of the list are the last
 * arguments. They are spread on the value stack after the others. */
PRIMITIVE(p_apply)
{
    lisp *base = lisp_stack(), list = argv[argc - 1], value = NIL;

    for (unsigned i = 1; i + 1 < argc; i++)
        if (!lisp_push(argv[i]))
            goto out;
    for (; lisp_is_cons(list); list = lisp_as_cons(list)->cdr)
        if (!lisp_push(lisp_as_cons(list)->car))
            goto out;
    if (list != NIL && list != argv[argc - 1])
        lisp_wants_end(argv[argc - 1], list);
    else if (list != NIL)
        lisp_wants("a list for its last argument", "LIST", list);
    else
        value = lisp_apply(argv[0], (unsigned)(lisp_stack() - base), base);
out:
    lisp_stack_drop(base);
    return value;
}

PRIMITIVE(p_values)
{
    if (argc > LISP_VALUES_MAX)
        return lisp_fail("VALUES with ~A values, and the most there can be is ~A", lisp_fixnum(argc),
                         lisp_fixnum(LISP_VALUES_MAX));
    lisp_values.count = argc;
    memcpy(lisp_values.value, argv, argc * sizeof(lisp));
    return argc ? argv[0] : NIL;
}

PRIMITIVE(p_values_list)
{
    unsigned n = 0;
    lisp list;

    for (list = argv[0]; lisp_is_cons(list); list = lisp_as_cons(list)->cdr) {
        if (n == LISP_VALUES_MAX)
            return lisp_fail("VALUES-LIST with more than ~A values", lisp_fixnum(LISP_VALUES_MAX));
        lisp_values.value[n++] = lisp_as_cons(list)->car;
    }
    if (list != NIL) /* no list, or a list that ends with something else: a TYPE-ERROR (issue #492) */
        return list == argv[0] ? lisp_wants("a list", "LIST", list) : lisp_wants_end(argv[0], list);
    lisp_values.count = n;
    return n ? lisp_values.value[0] : NIL;
}

/* The lists of a form, copied: the evaluator puts the expansion of a
 * macro call in the place of the call, and what EVAL is given is the
 * caller's own, to be left as it was. */
static lisp copy(lisp form)
{
    lisp head = NIL, tail = NIL;

    if (!lisp_is_cons(form) || lisp_out_of_stack())
        return form;
    for (; lisp_is_cons(form); form = lisp_as_cons(form)->cdr) {
        lisp c = lisp_cons(copy(lisp_as_cons(form)->car), NIL);

        if (tail == NIL)
            head = c;
        else
            lisp_as_cons(tail)->cdr = c;
        tail = c;
    }
    lisp_as_cons(tail)->cdr = form;
    return head;
}

PRIMITIVE(p_eval)
{
    /* The evaluator writes what a macro made of a form into the form, so it gets a copy. A compiler
     * leaves the form as it is. */
    lisp form = lisp_compiler() == NIL ? copy(argv[0]) : argv[0];

    return lisp_unwinding() ? NIL : lisp_eval_form(form);
}

/* For MACRO-FUNCTION (lisp/boot.lisp). (%expands object): whether the
 * object makes another form of a form, as a macro does, and the nine
 * special forms that the standard calls macros (eval.c). (%expand object
 * form [environment]): what it makes of that form, which stands where the
 * environment says. (%macro name function): a macro of that name which
 * the function expands, given a form and an environment. (%expander
 * object): the function that such a macro was made of, or NIL. (%macro-in
 * name environment): the macro that the name stands for there, or NIL.
 * (%local-in name environment): whether a function of FLET or LABELS or a
 * macro of MACROLET has the name there, which SETF asks before it takes
 * a place for one that it knows by its name. (%environment functions
 * variables): an environment of those two lists, which is how the
 * compiler says what is in sight (eval.c). */
PRIMITIVE(p_expands)
{
    return boolean(lisp_expands(argv[0]));
}


PRIMITIVE(p_expand)
{
    lisp form, env = argc > 2 ? argv[2] : NIL;

    if (!lisp_expands(argv[0]))
        return lisp_wants("a macro", NULL, argv[0]);
    if (env != NIL && !lisp_is_environment(env))
        return no_environment("the function of a macro", env);
    form = lisp_expand(argv[0], argv[1], env);
    lisp_values.count = 1;
    return lisp_unwinding() ? NIL : form;
}

PRIMITIVE(p_macro_in)
{
    SYMBOL(argv[0]);
    if (argv[1] != NIL && !lisp_is_environment(argv[1]))
        return no_environment("MACRO-FUNCTION", argv[1]);
    return lisp_macro_in(argv[0], argv[1]);
}

PRIMITIVE(p_local_in)
{
    SYMBOL(argv[0]);
    if (argv[1] != NIL && !lisp_is_environment(argv[1]))
        return no_environment("a macro that takes a place", argv[1]);
    return boolean(lisp_local_in(argv[0], argv[1]));
}

PRIMITIVE(p_environment)
{
    return lisp_make_environment(argv[0], argv[1]);
}

PRIMITIVE(p_macro)
{
    SYMBOL(argv[0]);
    if (!lisp_is(argv[1], LISP_FUNCTION) || lisp_expands(argv[1]) ||
        lisp_function_kind(argv[1]) == LISP_SPECIAL_OPERATOR)
        return lisp_wants("a function", "FUNCTION", argv[1]);
    return lisp_make_macro(argv[0], argv[1]);
}

PRIMITIVE(p_expander)
{
    return lisp_expands(argv[0]) ? lisp_macro_function(argv[0]) : NIL;
}

PRIMITIVE(p_macroexpand_1)
{
    int expanded;
    lisp form, env = argc > 1 ? argv[1] : NIL;

    if (env != NIL && !lisp_is_environment(env))
        return no_environment("MACROEXPAND-1", env);
    form = lisp_macroexpand_1(argv[0], env, &expanded);

    if (lisp_unwinding())
        return NIL;
    lisp_values.count = 2;
    lisp_values.value[0] = form;
    lisp_values.value[1] = boolean(expanded);
    return form;
}

PRIMITIVE(p_load)
{
    return lisp_load(argv[0]);
}

/* (%progv symbols values function), for PROGV (lisp/boot.lisp): every
 * symbol is bound dynamically to its value while the function runs, and a
 * symbol that the values do not reach is bound and has no value. The
 * values of the function come back as they are. */
PRIMITIVE(p_progv)
{
    unsigned bound = lisp_bound();
    lisp values = argv[1], value = NIL;

    for (lisp s = argv[0]; lisp_is_cons(s); s = lisp_as_cons(s)->cdr) {
        lisp symbol = lisp_as_cons(s)->car;

        if (!lisp_is_symbol(symbol)) {
            lisp_wants("a symbol", "SYMBOL", symbol);
            goto out;
        }
        if (lisp_symbol_flags(symbol) & LISP_CONSTANT) {
            lisp_fail("PROGV cannot bind ~S: it is a constant", symbol);
            goto out;
        }
        lisp_bind(symbol, lisp_is_cons(values) ? lisp_as_cons(values)->car : LISP_UNBOUND);
        if (lisp_unwinding())
            goto out;
        if (lisp_is_cons(values))
            values = lisp_as_cons(values)->cdr;
    }
    value = lisp_apply(argv[2], 0, argv + 3);
out:
    lisp_unbind(bound);
    return value;
}

/* Writing. What is written goes to a stream, and streams are Lisp
 * (lisp/boot.lisp): a stream is given a string. So the printer's part
 * here is to make the string: PRIN1-TO-STRING and PRINC-TO-STRING for an
 * object, %FORMAT for a control string and its arguments, which knows
 * five directives: ~A and ~S for an argument as PRINC and PRIN1 write it,
 * ~D for an integer, ~% for a new line, and ~~. Those are what most
 * control strings are made of. One with anything else in it, a parameter,
 * a modifier, another directive, is Lisp's to do (lisp/format.lisp, which
 * FORMAT in lisp/boot.lisp hands it to): %FORMAT then gives the character
 * that it stopped at, in place of a string. */

/* Where the printer writes when it makes a string: its bytes become
 * characters again, counted the first time through and stored the second,
 * and no more of them are stored than were counted. */
struct sink {
    uint32_t *chars;
    uint64_t length;
    uint32_t code;
    unsigned more; /* bytes of the character still to come */
    uint64_t room; /* how many characters chars has room for */
};

static void sink_put(void *to, char c)
{
    struct sink *s = to;
    uint8_t byte = (uint8_t)c;

    if (byte < 0x80)
        s->code = byte, s->more = 0;
    else if (byte < 0xc0)
        s->code = s->code << 6 | (byte & 0x3f), s->more--;
    else if (byte < 0xe0)
        s->code = byte & 0x1f, s->more = 1;
    else if (byte < 0xf0)
        s->code = byte & 0x0f, s->more = 2;
    else
        s->code = byte & 0x07, s->more = 3;
    if (s->more)
        return;
    if (s->chars && s->length < s->room)
        s->chars[s->length] = s->code;
    s->length++;
}

/* The printer leaves some structures to Lisp: the instances of a class,
 * and whatever a method of PRINT-OBJECT was written for (print.c). It is
 * gone through three times then. The first time it counts, and notes
 * those structures in base[0], the last first. Then Lisp is asked for the
 * text of each (%OBJECT-TEXT, lisp/clos.lisp; %RESTART-TEXT of a restart, lisp/boot.lisp), here, between two rounds of
 * the printer and not in the middle of one; the texts are base[1], in the
 * order in which the printer came to the structures. The second time it counts with the texts in place, and
 * the third time it stores. base[2] is the list as far as the printer has
 * used it. All three are words of the value stack, where the collector
 * finds them while Lisp runs.
 *
 * This is the asking, in the order in which the printer came to them: a
 * method of PRINT-OBJECT may do more than write, and the first one that
 * fails is the one that is heard of. 0 after failing: something went wrong
 * in Lisp, and an exit is under way.
 *
 * Each is asked with the printer's variables bound to how the printer was
 * writing when it came to the object, which the number before the object
 * says where it differs from HOW (print.c): so a method hears whether it
 * writes for a person, by *PRINT-ESCAPE*, and what it writes in turn goes
 * by the same base and the same limits. *PRINT-LEVEL* is bound to the
 * levels that are left below the object. */
static lisp turned(lisp list) /* a list back to front, in its own conses */
{
    lisp done = NIL;

    while (list != NIL) {
        lisp next = lisp_as_cons(list)->cdr;

        lisp_as_cons(list)->cdr = done;
        done = list;
        list = next;
    }
    return done;
}

static int ask_for_texts(lisp *base, const struct lisp_print_how *how)
{
    lisp object = lisp_symbol_in(lisp_roots.common_lisp, "%OBJECT-TEXT", 0);
    lisp restart = lisp_symbol_in(lisp_roots.common_lisp, "%RESTART-TEXT", 0);
    lisp report = lisp_symbol_in(lisp_roots.common_lisp, "%CONDITION-TEXT", 0);

    base[0] = turned(base[0]); /* each object, and behind it the number that the printer noted with it */
    while (base[0] != NIL) {
        lisp *argv = lisp_stack(), text = NIL, item = lisp_as_cons(base[0])->car, symbol = object;
        uint64_t found = (uint64_t)lisp_fixnum_value(lisp_as_cons(lisp_as_cons(base[0])->cdr)->car);
        struct lisp_print_how there = *how;
        unsigned bound = lisp_bound();

        if (lisp_is_cons(item)) { /* a restart, or a condition that runs its report (print.c), wrapped in a cons */
            item = lisp_as_cons(item)->car;
            symbol = lisp_is(item, LISP_CONDITION) ? report : restart;
        }
        if (!lisp_push(item))
            return 0;
        base[0] = lisp_as_cons(lisp_as_cons(base[0])->cdr)->cdr;
        there.escape = (found & LISP_FOUND_ESCAPE) != 0;
        there.readably = (found & LISP_FOUND_READABLY) != 0;
        there.radix = (found & LISP_FOUND_RADIX) != 0;
        there.base = LISP_FOUND_BASE(found);
        if (there.level >= 0)
            there.level = there.level > (int64_t)LISP_FOUND_LEVEL(found) ? there.level - LISP_FOUND_LEVEL(found) : 0;
        if (lisp_print_bind(&there) && lisp_as_symbol(symbol)->function != LISP_UNBOUND)
            text = lisp_apply(lisp_as_symbol(symbol)->function, 1, argv);
        lisp_unbind(bound);
        lisp_stack_drop(argv);
        if (lisp_unwinding())
            return 0;
        base[1] = lisp_cons(text, base[1]);
    }
    base[1] = turned(base[1]);
    return 1;
}

/* *PRINT-READABLY* asked for a text that the reader makes the same object
 * of, and the printer came to an object that has none: the condition
 * PRINT-NOT-READABLE, which keeps the object. */
static lisp not_readable(lisp object)
{
    return lisp_fail_as("PRINT-NOT-READABLE", "OBJECT", object,
                        "~S has no text that reads back as the same object, which *PRINT-READABLY* asks for", object);
}

/* Says 0 after failing, and 2 when the control string has something in it
 * that is not one of the five: nothing has failed then, *beyond is the
 * character that stands there after the tilde, and what was written means
 * nothing. HOW is what the printer's variables say. A ~S writes what
 * reads back, whatever *PRINT-ESCAPE* is; a ~A writes for a person, and
 * a ~D does that in base ten with nothing that names the base, whatever
 * *PRINT-BASE* and *PRINT-RADIX* are: neither is asked for what reads
 * back (CLHS 22.3.4.1, 22.3.2.2). *refused is the first object that
 * *PRINT-READABLY* shut out, as lisp_print_as says it, when it was 0
 * before. */
static int format(void (*put)(void *to, char c), void *to, lisp control, unsigned argc, const lisp *argv,
                  struct lisp_printing *ask, const struct lisp_print_how *how, uint32_t *beyond, lisp *refused)
{
    const struct lisp_string *s = lisp_as_string(control);
    uint64_t length = lisp_length(s->header);
    unsigned used = 0;

    for (uint64_t i = 0; i < length; i++) {
        uint32_t c = s->chars[i];

        if (c != '~') {
            lisp_princ(lisp_character(c), put, to);
            continue;
        }
        c = ++i < length ? s->chars[i] : 0;
        if (c >= 'a' && c <= 'z')
            c -= 'a' - 'A';
        if (c == '%')
            put(to, '\n');
        else if (c == '~')
            put(to, '~');
        else if (c != 'A' && c != 'S' && c != 'D') {
            *beyond = c;
            return 2;
        } else if (used == argc) {
            lisp_fail("FORMAT has no argument left for a directive of ~S", control);
            return 0;
        } else {
            struct lisp_print_how as = *how;
            lisp none;

            as.escape = c == 'S';
            if (c != 'S')
                as.readably = 0;
            if (c == 'D') {
                as.base = 10;
                as.radix = 0;
            }
            none = lisp_print_as(argv[used++], &as, put, to, ask);
            if (none && !*refused)
                *refused = none;
        }
    }
    return 1;
}

/* What is written: the object of PRIN1-TO-STRING, or the control string
 * of FORMAT with its arguments. All of it is on the value stack, since
 * Lisp may run in the middle. */
struct written {
    lisp *x;           /* the object, or NULL for a control string, */
    lisp *control;     /* which has */
    unsigned argc;     /* this many arguments */
    const lisp *argv;
    uint32_t beyond;   /* the character after a tilde that FORMAT stopped at, */
    lisp refused;      /* and the first object that *PRINT-READABLY* shut out, or 0 */
};

/* One round of the printer over it, into SINK from its beginning. Says
 * what format says: 0 after failing, and 2 for a control string with
 * more in it than the five directives. A round of a piece of writing
 * that more calls than this one write has a number of its own (print.c,
 * "A piece of writing"). */
static int round_of(struct written *w, struct sink *sink, struct lisp_printing *ask, const struct lisp_print_how *how)
{
    struct lisp_print_how now = *how;
    lisp none;

    if (now.shared)
        now.round = lisp_circle_next(now.shared, 1);
    sink->length = 0;
    sink->code = 0;
    sink->more = 0;
    if (!w->x)
        return format(sink_put, sink, *w->control, w->argc, w->argv, ask, &now, &w->beyond, &w->refused);
    none = lisp_print_as(*w->x, &now, sink_put, sink, ask);
    if (none && !w->refused)
        w->refused = none;
    return 1;
}

/* The text of what is written, in a new string; 0 after failing. A
 * control string with more in it than the five directives is 0 as well,
 * with nothing failed and the character that says so in *beyond, which is
 * 0 otherwise. With *PRINT-READABLY*, an object that the printer has no
 * text for which reads back fails the whole, before Lisp is asked for
 * anything.
 *
 * The rounds are the ones that ask_for_texts says: one that counts and
 * notes the objects that Lisp writes, the asking, one that counts with
 * the texts in place, and one that stores. In the round that writes a
 * piece of writing with labels, Lisp is asked for one text at a time: the
 * first round stops at the first object that has no text yet, and comes
 * again from the beginning with that text in place, until it finds none.
 * So the labels that Lisp gives and the labels that the printer gives
 * are numbered in the order of the text. */
static lisp rounds(struct written *w, const struct lisp_print_how *how, lisp *beyond)
{
    struct sink sink = { NULL, 0, 0, 0, 0 };
    struct lisp_printing ask = { NULL, NULL, 0 };
    lisp *base = lisp_stack(), string = 0;
    int in_order = how->shared && lisp_circle_in_order(how->shared);

    if (beyond)
        *beyond = 0;
    w->refused = 0;
    if (!lisp_push(NIL) || !lisp_push(NIL) || !lisp_push(NIL))
        return 0;
    ask.found = &base[0];
    if (in_order) {
        ask.texts = &base[2];
        ask.first = 1;
    }
    for (;;) {
        base[0] = NIL;
        base[2] = base[1];
        switch (round_of(w, &sink, &ask, how)) {
        case 0:
            goto out;
        case 2:
            if (beyond)
                *beyond = lisp_character(w->beyond);
            goto out;
        }
        if (w->refused) {
            not_readable(w->refused);
            goto out;
        }
        if (base[0] == NIL) /* nothing is left to ask for, and this round has counted */
            break;
        if (in_order)
            base[1] = turned(base[1]); /* the newest text first, for ask_for_texts to put the next before it */
        if (!ask_for_texts(base, how))
            goto out;
        if (in_order)
            continue;
        ask.found = NULL;
        ask.texts = &base[2];
        base[2] = base[1];
        round_of(w, &sink, &ask, how);
        break;
    }
    ask.found = NULL;
    ask.texts = &base[2];
    ask.first = 0;
    if (!lisp_heap_room(1 + (sink.length + 1) / 2)) {
        no_room();
        goto out;
    }
    string = lisp_make_string(NULL, sink.length);
    sink.chars = lisp_as_string(string)->chars;
    sink.room = sink.length;
    base[2] = base[1];
    round_of(w, &sink, &ask, how);
out:
    lisp_stack_drop(base);
    return string;
}

/* The same for a caller that may be the outermost one of a piece of
 * writing. While *PRINT-CIRCLE* is true, the outermost call for an object
 * with parts makes the table that every call inside the piece shares, in
 * the variable %CIRCLE, and writes the piece twice: once to note what it
 * holds, with the text thrown away, and once to write (issue #620). A
 * method of PRINT-OBJECT runs in each of the two. A control string is no
 * such piece here: FORMAT in Lisp writes each of its arguments as a piece
 * of its own (lisp/boot.lisp). */
static lisp written(struct written *w, const struct lisp_print_how *given, lisp *beyond)
{
    struct lisp_print_how how = *given;
    unsigned bound = lisp_bound();
    lisp string;

    if (!how.circle || how.shared || !w->x || !lisp_print_parts(*w->x) || !(how.shared = lisp_circle_record()))
        return rounds(w, given, beyond);
    lisp_bind(lisp_circle_symbol(), how.shared);
    if (lisp_unwinding())
        return 0;
    how.call = lisp_circle_next(how.shared, 0);
    string = rounds(w, &how, beyond);
    if (string) {
        lisp_circle_write(how.shared);
        how.call = lisp_circle_next(how.shared, 0);
        string = rounds(w, &how, beyond);
    }
    lisp_unbind(bound);
    return string;
}

/* What FORMAT makes of a control string and its arguments, in a new
 * string; 0 after failing, and 0 with a character in *beyond for a
 * control string with more in it than the five directives. */
static lisp format_string(lisp *control, unsigned argc, const lisp *argv, lisp *beyond)
{
    struct written w = { NULL, control, argc, argv, 0, 0 };
    struct lisp_print_how how;

    lisp_print_how(&how); /* once: every round goes by the same answers, whatever Lisp does in between */
    return written(&w, &how, beyond);
}

/* A control string and its arguments: the text, or the character that
 * %FORMAT stopped at, from which only FORMAT in Lisp goes on. */
PRIMITIVE(p_format)
{
    lisp string, beyond;

    if (!lisp_is(argv[0] = lisp_plain(argv[0]), LISP_STRING))
        return lisp_type_error(argv[0], lisp_type("(OR STRING FUNCTION)"),
                               "FORMAT wants a control string or a function to go by, and ~S is not one", argv[0]);
    string = format_string(&argv[0], argc - 1, argv + 1, &beyond);
    return string ? string : beyond ? beyond : NIL;
}

/* The same for what a condition says, when the control string has more in
 * it than the five directives: FORMAT itself makes the text, the function
 * in Lisp, (format nil control argument...), with lisp/format.lisp behind
 * it once that file is loaded. The control string and its arguments are
 * the ARGC values at ARGV, and BEYOND is the character that %FORMAT
 * stopped at. 0 after failing. */
static lisp format_in_lisp(unsigned argc, const lisp *argv, lisp beyond)
{
    lisp function = lisp_as_symbol(lisp_symbol_in(lisp_roots.common_lisp, "FORMAT", 1))->function;
    lisp *base = lisp_stack(), said = 0;
    unsigned i = 0;

    if (function == LISP_UNBOUND) { /* boot.lisp has not come to it yet */
        lisp_fail("FORMAT does not know the directive ~S in ~S", beyond, argv[0]);
        return 0;
    }
    if (lisp_push(NIL))
        while (i < argc && lisp_push(argv[i]))
            i++;
    if (i == argc) {
        said = lisp_apply(function, argc + 1, base);
        if (lisp_unwinding())
            said = 0;
        else if (!lisp_is(said, LISP_STRING)) {
            lisp_fail("FORMAT made ~S of the control string ~S, and no string", said, argv[0]);
            said = 0;
        }
    }
    lisp_stack_drop(base);
    return said;
}

/* What the printer makes of an object, in a new string; 0 after failing.
 * The object is on the value stack, like the arguments of FORMAT. HOW is
 * how it is written. */
static lisp print_string(lisp *x, const struct lisp_print_how *how)
{
    struct written w = { x, NULL, 0, NULL, 0, 0 };

    return written(&w, how, NULL);
}

/* PRIN1-TO-STRING writes what reads back, whatever *PRINT-ESCAPE* is, and
 * PRINC-TO-STRING writes for a person, whatever it and *PRINT-READABLY*
 * are (CLHS, WRITE). The other variables of the printer are heard by
 * both. */
static lisp printed(lisp *x, int escape)
{
    struct lisp_print_how how;
    lisp string;

    lisp_print_how(&how);
    how.escape = escape;
    if (!escape)
        how.readably = 0;
    string = print_string(x, &how);
    return string ? string : NIL;
}

/* While *PRINT-PRETTY* is true the text of the two is the pretty printer's
 * to make, which breaks it into lines (lisp/pprint.lisp): %PRETTY-TEXT is
 * asked (lisp/boot.lisp), with the object and whether the text is to read
 * back. Says 1 with the text in *text, which is NIL after failing, and 0
 * when the text is the printer's own: the variable is NIL, or boot.lisp has
 * not come to the function yet. */
static int pretty_text(lisp object, int escape, lisp *text)
{
    lisp function, *base;

    if (!lisp_print_pretty())
        return 0;
    function = lisp_as_symbol(lisp_symbol_in(lisp_roots.common_lisp, "%PRETTY-TEXT", 0))->function;
    if (function == LISP_UNBOUND)
        return 0;
    base = lisp_stack();
    *text = NIL;
    if (lisp_push(object) && lisp_push(escape ? lisp_roots.t : NIL)) {
        *text = lisp_apply(function, 2, base);
        if (lisp_unwinding())
            *text = NIL;
    }
    lisp_stack_drop(base);
    return 1;
}

PRIMITIVE(p_prin1_to_string)
{
    lisp text;

    return pretty_text(argv[0], 1, &text) ? text : printed(&argv[0], 1);
}

PRIMITIVE(p_princ_to_string)
{
    lisp text;

    return pretty_text(argv[0], 0, &text) ? text : printed(&argv[0], 0);
}

/* (%prin1-to-string object) and (%princ-to-string object): the two as the
 * printer here writes, on one line, whatever *PRINT-PRETTY* is. The pretty
 * printer writes with them what it does not break into lines itself. */
PRIMITIVE(p_plain_prin1)
{
    return printed(&argv[0], 1);
}

PRIMITIVE(p_plain_princ)
{
    return printed(&argv[0], 0);
}

/* (%plain object): the object as the printer writes it when it asks nobody, in a new string. It is what the
 * method of PRINT-OBJECT for everything says of a condition and of a function (lisp/clos.lisp), which the
 * printer would hand straight back to it. The variables say how, *PRINT-ESCAPE* among them: the printer bound
 * them for the method that asks (ask_for_texts). */
PRIMITIVE(p_plain)
{
    struct sink sink = { NULL, 0, 0, 0, 0 };
    struct lisp_print_how how;
    lisp string, refused;

    lisp_print_how(&how);
    if (how.shared) /* a part of a piece of writing: two rounds of one call (print.c) */
        how.round = lisp_circle_next(how.shared, 1);
    refused = lisp_print_as(argv[0], &how, sink_put, &sink, NULL);
    if (refused)
        return not_readable(refused);
    if (!lisp_heap_room(1 + (sink.length + 1) / 2))
        return no_room();
    string = lisp_make_string(NULL, sink.length);
    sink.chars = lisp_as_string(string)->chars;
    sink.room = sink.length;
    sink.length = 0;
    if (how.shared)
        how.round = lisp_circle_next(how.shared, 1);
    lisp_print_as(argv[0], &how, sink_put, &sink, NULL);
    return string;
}

/* The table of labels that the calls of the printer inside one piece of
 * writing share (print.c, "A piece of writing"), for the pretty printer,
 * which writes a list part by part and is the outermost caller of what it
 * writes (lisp/pprint.lisp). (%circle-record) is a new record, for the
 * variable %CIRCLE to hold while the piece is written: the round that
 * notes comes first. (%circle-writing record) begins the round that
 * writes. (%circle-met object) says what to do about an object in the
 * piece that %CIRCLE holds: NIL to write it, T when the round that notes
 * has come to it before, n to write #n= before it, and -n to write #n#
 * in its place. (%circle-rest list) says whether what is left of a list
 * is an object of its own that is there twice. */
static lisp piece(void)
{
    struct lisp_print_how how;

    lisp_print_how(&how); /* the record that the printer would take, when *PRINT-CIRCLE* is true */
    return how.shared;
}

PRIMITIVE(p_circle_record)
{
    lisp record = lisp_circle_record();

    (void)argv;
    return record ? record : no_room();
}

PRIMITIVE(p_circle_writing)
{
    if (!lisp_is(argv[0], LISP_VECTOR) || lisp_length(lisp_as_vector(argv[0])->header) != 8)
        return lisp_fail("%CIRCLE-WRITING wants the record of a piece of writing, and ~S is not one", argv[0]);
    lisp_circle_write(argv[0]);
    return NIL;
}

PRIMITIVE(p_circle_met)
{
    lisp record = piece();

    return record ? lisp_circle_met(record, argv[0]) : NIL;
}

PRIMITIVE(p_circle_rest)
{
    lisp record = piece();

    return record ? lisp_circle_rest(record, argv[0]) : NIL;
}

/* (%console-write string): to the substrate's own console, the serial
 * port and the screen as the boot report has them. That is where Lisp
 * writes until the console in Lisp has started. */
static void console_put(void *to, char c)
{
    (void)to;
    kputc(c);
}

PRIMITIVE(p_console_write)
{
    if (!lisp_is(argv[0] = lisp_plain(argv[0]), LISP_STRING))
        return lisp_wants("a string", "STRING", argv[0]);
    lisp_princ(argv[0], console_put, NULL);
    return argv[0];
}

/* (%substring string start end) */
PRIMITIVE(p_substring)
{
    const struct lisp_string *s = lisp_as_string(argv[0] = lisp_plain(argv[0]));
    uint64_t start = (uint64_t)lisp_fixnum_value(argv[1]), end = (uint64_t)lisp_fixnum_value(argv[2]);

    if (!lisp_is(argv[0], LISP_STRING))
        return lisp_wants("a string", "STRING", argv[0]);
    if (!lisp_is_fixnum(argv[1]) || !lisp_is_fixnum(argv[2]) || start > end || end > lisp_length(s->header))
        return no_part(argv[0], argv[1], argv[2], lisp_length(s->header));
    return lisp_make_string(s->chars + start, end - start);
}

/* Reading. (%read-from-string string start end blank how): the first
 * form of the text from START on, as far as END when that is a number,
 * and where in the string it ends; NIL and NIL when nothing is left but
 * blanks and comments. With BLANK, the blank after the form is taken
 * along when there is one, as READ takes it. HOW says what becomes of a
 * form after #. and of a #S. NIL: Lisp runs for them while the text is
 * read, and may end with a condition of its own or leave for somewhere
 * else, which is then what comes out of here. T: nothing runs, the forms
 * are as they are written, and a third value says whether one of them
 * had such a form in it (CLARA:READ-AS-WRITTEN). A cons: the text is
 * being typed and comes back when more of it is there, and the cons has
 * what Lisp gave so far, for as long as the text stops short and no
 * longer (CLARA:READ-TYPED; again, read.c). Two arguments are all that a
 * world has for it which an older kernel saved.
 *
 * A sixth argument is for READ, which reads a stream a part at a time
 * and can get more of the text (lisp/boot.lisp): when it is not NIL, a
 * text that stops in the middle of a form is no condition, and the two
 * values are NIL and that argument. A seventh is the stream that READ has
 * the text from, for the condition to keep.
 *
 * An eighth and a ninth are for a read that READ does for the function of
 * a macro character (%READ, %READER-MACRO): the labels of the form around
 * the character, which this read begins with, and how many backquotes were
 * open there. The read then gives one value more, the labels it has at the
 * end, so that the next read of the same stream, and the reader that the
 * function reads for, go on with the labels it named (issue #611).
 *
 * While *READ-SUPPRESS* is true, READ-FROM-STRING passes over the form
 * and makes nothing of it (r->passing, read.c): the first value is NIL
 * then, and the second is where the form ends. The other two do not ask:
 * a text that is being typed is read as ever, so that whoever set the
 * variable can type the form that sets it back, and so is a text that the
 * system wants the forms of, which is not to lose them to a variable. A
 * world that an older kernel saved has no such variable, which is as good
 * as NIL.
 *
 * A text that stops in the middle of a form is the condition END-OF-FILE,
 * and one that the reader refuses is READER-ERROR, which says where: the
 * line and the column in the string. Either keeps its stream, as a
 * STREAM-ERROR does: the one that READ named, or else the string and how
 * many of its characters the reader had read, which STREAM-ERROR-STREAM
 * makes a stream of when somebody asks for it (lisp/boot.lisp). The
 * reader wants its text in UTF-8, so the string is written out in page
 * frames that are given back at the end. */
struct bytes {
    uint8_t *at; /* NULL: only count */
    uint64_t length;
};

static void bytes_put(void *to, char c)
{
    struct bytes *b = to;

    if (b->at)
        b->at[b->length] = (uint8_t)c;
    b->length++;
}

/* Past n characters of a text in UTF-8, which has that many: a character
 * is a byte and the bytes that continue it. */
static const uint8_t *past(const uint8_t *at, const uint8_t *end, uint64_t n)
{
    for (; n; n--)
        for (at++; at < end && (*at & 0xc0) == 0x80; at++)
            ;
    return at;
}

/* What a condition of the reader keeps in its slot STREAM. */
static lisp read_from(const struct lisp_reader *r, lisp string, lisp stream)
{
    uint64_t position = 0;

    if (stream != NIL)
        return stream;
    for (const uint8_t *p = r->text; p < r->at; p++)
        position += (*p & 0xc0) != 0x80;
    return lisp_cons(string, lisp_fixnum((int64_t)position));
}

PRIMITIVE(p_read_from_string)
{
    const struct lisp_string *s = lisp_as_string(argv[0] = lisp_plain(argv[0]));
    struct bytes text = { NULL, 0 };
    struct lisp_reader r;
    enum lisp_read_status status;
    lisp to = argc > 2 ? argv[2] : NIL, blank = argc > 3 ? argv[3] : NIL, how = argc > 4 ? argv[4] : NIL, form = NIL;
    lisp suppress = lisp_as_symbol(lisp_symbol_in(lisp_roots.common_lisp, "*READ-SUPPRESS*", 1))->value;
    uint64_t start = (uint64_t)lisp_fixnum_value(argv[1]), end, memory, pages, position = 0;
    unsigned line, column;

    if (!lisp_is(argv[0], LISP_STRING))
        return lisp_wants("a string", "STRING", argv[0]);
    if (!lisp_is_fixnum(argv[1]) || start > lisp_length(s->header))
        return lisp_wants_type("a place in the string to start reading at",
                               lisp_type("(INTEGER 0 #)", (int64_t)lisp_length(s->header)), argv[1]);
    end = to == NIL ? lisp_length(s->header) : (uint64_t)lisp_fixnum_value(to);
    if (to != NIL && (!lisp_is_fixnum(to) || end < start || end > lisp_length(s->header)))
        return lisp_wants_type("a place in the string to stop reading at, not before its start, or NIL",
                               lisp_type("(OR NULL (INTEGER # #))", (int64_t)start,
                                         (int64_t)lisp_length(s->header)),
                               to);
    if (how != NIL && how != T && !lisp_is_cons(how))
        return lisp_wants("NIL, T or a cons for what was read of the text before", "(OR CONS BOOLEAN)", how);
    lisp_princ(argv[0], bytes_put, &text);
    pages = text.length / PAGE_SIZE + 1;
    if (!(memory = pmm_alloc(pages)))
        return no_room();
    text.at = phys_ptr(memory);
    text.length = 0;
    lisp_princ(argv[0], bytes_put, &text);
    lisp_reader_init(&r, text.at, text.length);
    r.at = past(r.at, r.end, start);
    r.end = past(r.at, r.end, end - start);
    r.source = argv[0]; /* the function of a macro character reads on from the string itself (read_by_lisp) */
    r.dry = how == T ? LISP_DRY_WRITTEN : 0;
    if (lisp_is_cons(how))
        r.given = how;
    else if (how == NIL && suppress != LISP_UNBOUND && suppress != NIL)
        r.passing = 1;
    r.seed_labels = argc > 7 ? argv[7] : NIL; /* the labels and backquotes of the form around a macro character, */
    r.seed_backquotes = argc > 8 && lisp_is_fixnum(argv[8]) ? (unsigned)lisp_fixnum_value(argv[8]) : 0; /* when %READ reads for one (#611) */
    status = lisp_read(&r, &form);
    if (lisp_is_cons(how) && status != LISP_READ_SHORT)
        lisp_as_cons(how)->car = NIL; /* the form is whole, or never will be: nobody comes back for it */
    if (lisp_unwinding()) { /* a form after #. was evaluated and did not come back: what it left for has its own values */
        pmm_free(memory, pages);
        return NIL;
    }
    switch (status) {
    case LISP_READ_OK:
        if (blank != NIL)
            lisp_read_blank(&r);
        for (const uint8_t *p = r.text; p < r.at; p++)
            position += (*p & 0xc0) != 0x80;
        if (r.passing)
            form = NIL; /* what a reader that passes over a form made on its way is nothing to anybody */
        lisp_values.count = how == T ? 3 : 2;
        lisp_values.value[0] = form;
        lisp_values.value[1] = lisp_fixnum((int64_t)position);
        lisp_values.value[2] = r.passed ? T : NIL;
        if (argc > 7) /* the labels the read has now, for %READ to carry from one read of a macro's stream to the next (#611) */
            lisp_values.value[lisp_values.count++] = r.labels;
        break;
    case LISP_READ_END:
        lisp_values.count = 2;
        lisp_values.value[0] = lisp_values.value[1] = NIL;
        break;
    case LISP_READ_SHORT:
        if (argc > 5 && argv[5] != NIL) { /* whoever asked can get more of the text, and says so */
            lisp_values.count = 2;
            lisp_values.value[0] = NIL;
            lisp_values.value[1] = argv[5];
            break;
        }
        lisp_fail_as("END-OF-FILE", "STREAM", read_from(&r, argv[0], argc > 6 ? argv[6] : NIL), "~Z", r.error);
        break;
    default:
        lisp_reader_where(&r, &line, &column);
        lisp_fail_as("READER-ERROR", "STREAM", read_from(&r, argv[0], argc > 6 ? argv[6] : NIL),
                     "~Z, at line ~A, column ~A", r.error, lisp_fixnum(line), lisp_fixnum(column));
    }
    pmm_free(memory, pages);
    return form;
}

/* (%load-text text name): the forms of a text, evaluated one after the
 * other, for LOAD (lisp/boot.lisp) when a file system has the file: it
 * hands the file over as a string. The reader wants UTF-8, so the string
 * is written out in page frames here as well. */
PRIMITIVE(p_load_text)
{
    struct bytes text = { NULL, 0 };
    uint64_t memory, pages;

    if (!lisp_is(argv[0] = lisp_plain(argv[0]), LISP_STRING))
        return lisp_wants("a string", "STRING", argv[0]);
    if (!lisp_is(argv[1] = lisp_plain(argv[1]), LISP_STRING))
        return lisp_wants("a string", "STRING", argv[1]);
    lisp_princ(argv[0], bytes_put, &text);
    pages = text.length / PAGE_SIZE + 1;
    if (!(memory = pmm_alloc(pages)))
        return no_room();
    text.at = phys_ptr(memory);
    text.length = 0;
    lisp_princ(argv[0], bytes_put, &text);
    lisp_load_text(text.at, text.length, argv[1], 1);
    pmm_free(memory, pages);
    return T;
}

/* Conditions. One is a type, a symbol that DEFINE-CONDITION gave parents
 * and slots (lisp/boot.lisp), what it says to a person, and the values of
 * its slots. */
PRIMITIVE(p_make_condition) /* type, a string or NIL, the names of slots and their values in turn */
{
    SYMBOL(argv[0]);
    if (argv[1] != NIL && !lisp_is(argv[1] = lisp_plain(argv[1]), LISP_STRING))
        return lisp_wants("a string, or NIL, for what a condition says", "(OR STRING NULL)", argv[1]);
    return lisp_make_condition(argv[0], argv[1], argv[2]);
}

PRIMITIVE(p_condition_type)
{
    return lisp_is(argv[0], LISP_CONDITION) ? lisp_as_condition(argv[0])->type
                                            : lisp_wants("a condition", "CONDITION", argv[0]);
}

PRIMITIVE(p_condition_slots)
{
    return lisp_is(argv[0], LISP_CONDITION) ? lisp_as_condition(argv[0])->slots
                                            : lisp_wants("a condition", "CONDITION", argv[0]);
}

/* (%set-condition-slots condition plist): the slots that have a value, and the values, from here on. SLOT-VALUE
 * writes a slot of a condition with it (lisp/clos.lisp, issue #592). */
PRIMITIVE(p_set_condition_slots)
{
    if (!lisp_is(argv[0], LISP_CONDITION))
        return lisp_wants("a condition", "CONDITION", argv[0]);
    lisp_as_condition(argv[0])->slots = argv[1];
    return argv[1];
}

/* What ERROR, SIGNAL and WARN make of their arguments, or 0 after failing.
 * A condition is itself. A string is the control string of a condition of
 * the simple type, and what FORMAT makes of it and of the arguments is
 * what the condition says. A function stands for a control string, as it
 * does for FORMAT (issue #469): FORMAT in Lisp calls it one time, here,
 * and the condition keeps the text. The name of a type goes to
 * MAKE-CONDITION (lisp/boot.lisp) with the arguments, which name slots and
 * give their values. */
static lisp condition_of(unsigned argc, lisp *argv, lisp simple)
{
    lisp cl = lisp_roots.common_lisp, datum = argv[0] = lisp_plain(argv[0]), said, beyond, arguments = NIL;

    if (lisp_is(datum, LISP_CONDITION) && argc == 1)
        return datum;
    if (lisp_is(datum, LISP_STRING) || is_function(datum)) {
        struct lisp_print_how plain;
        unsigned bound = lisp_bound();

        /* What a condition says is for a person, and is read wherever the condition ends up: it is written
         * as the standard's values of the printer's variables have it, whatever they are bound to here. */
        lisp_print_plainly(&plain, 1);
        if (!lisp_print_bind(&plain))
            return 0;
        if (!lisp_is(datum, LISP_STRING))
            said = format_in_lisp(argc, argv, datum);
        else if (!(said = format_string(&argv[0], argc - 1, argv + 1, &beyond)) && beyond)
            said = format_in_lisp(argc, argv, beyond);
        lisp_unbind(bound);
        if (!said)
            return 0;
        while (--argc)
            arguments = lisp_cons(argv[argc], arguments);
        arguments = lisp_cons(lisp_symbol_in(cl, "FORMAT-ARGUMENTS", 0), lisp_cons(arguments, NIL));
        return lisp_make_condition(simple, said,
                                   lisp_cons(lisp_symbol_in(cl, "FORMAT-CONTROL", 0), lisp_cons(datum, arguments)));
    }
    if (lisp_is_symbol(datum) && datum != NIL) {
        datum = lisp_apply(lisp_symbol_in(cl, "MAKE-CONDITION", 1), argc, argv);
        return lisp_unwinding() ? 0 : datum;
    }
    /* A TYPE-ERROR for what can be none of them (issue #492). A condition that came with arguments and NIL
     * are of the type that is wanted: each stays an error of no special type. */
    if (lisp_is(datum, LISP_CONDITION) || lisp_is_symbol(datum))
        lisp_fail("~S is not a condition, nor the name of a type of one, nor a string or a function to make one of",
                  datum);
    else
        lisp_type_error(datum, lisp_type("(OR STRING FUNCTION SYMBOL CONDITION)"),
                        "~S is not a condition, nor the name of a type of one, nor a string or a function to make one of",
                        datum);
    return 0;
}

/* (error datum argument...): a condition that somebody has to handle. The
 * handlers are asked, the innermost first: a HANDLER-CASE with a clause
 * for it takes it, and a function that HANDLER-BIND bound to its type is
 * called, here, and takes it by leaving. When nobody has taken it, it goes
 * to INVOKE-DEBUGGER, or to the top level (lisp_unhandled, eval.c). */
PRIMITIVE(p_error)
{
    lisp condition = condition_of(argc, argv, lisp_symbol_in(lisp_roots.common_lisp, "SIMPLE-ERROR", 1));

    return condition ? lisp_signal(condition, 1) : NIL;
}

/* (signal datum argument...): a condition for whoever wants it, asked in
 * the same way. NIL when nobody took it. */
PRIMITIVE(p_signal)
{
    lisp condition = condition_of(argc, argv, lisp_symbol_in(lisp_roots.common_lisp, "SIMPLE-CONDITION", 1));

    return condition ? lisp_signal(condition, 0) : NIL;
}

/* (%handler-depth): how many HANDLER-CASEs are in force, which HANDLER-BIND
 * (lisp/boot.lisp) keeps with the functions that it binds: by that number
 * a condition finds which of the two kinds of handler is the inner one. */
PRIMITIVE(p_handler_depth)
{
    (void)argv;
    return lisp_fixnum(lisp_handler_depth());
}

/* (%unhandled condition): INVOKE-DEBUGGER's last word (lisp/boot.lisp),
 * when no debugger stopped for the condition and no ABORT is in force: it
 * goes to the top level as one that nothing handled. */
PRIMITIVE(p_unhandled)
{
    return lisp_is(argv[0], LISP_CONDITION) ? lisp_to_top_level(argv[0])
                                            : lisp_wants("a condition", "CONDITION", argv[0]);
}

/* (%condition simple-type datum argument...): the condition itself, for
 * WARN (lisp/boot.lisp), which signals it and then writes it down. */
PRIMITIVE(p_condition)
{
    lisp condition;

    SYMBOL(argv[0]);
    condition = condition_of(argc - 1, argv + 1, argv[0]);
    return condition ? condition : NIL;
}

/* The heap. %ROOM says how full it is, for ROOM (lisp/boot.lisp): how long
 * it is and how much of that is free, in KiB, and how many collections
 * there have been. The three after it are for testing the collector: one
 * collection now, a collection at every nth safe point, and the texts of
 * the boot's self-test evaluated again. */
PRIMITIVE(p_room)
{
    struct lisp_heap heap;

    (void)argv;
    lisp_heap_state(&heap);
    lisp_values.count = 3;
    lisp_values.value[0] = lisp_fixnum((int64_t)(heap.size >> 10));
    lisp_values.value[1] = lisp_fixnum((int64_t)(heap.free >> 10));
    lisp_values.value[2] = lisp_fixnum((int64_t)heap.collections);
    return lisp_values.value[0];
}

/* (%heap-room): T while the heap has room to spare, NIL once it runs short.
 * A terminal that keeps all its rows (CLARA.TERMINAL:*ROWS-KEPT* NIL) asks
 * this, so that a program that writes without end does not fill the heap:
 * the oldest rows go once it says NIL (issue #144). The margin is room for a
 * one-mebibyte object, which lisp_heap_room keeps g_low/2 beyond, so a form
 * and CLEAR still have the heap they need. */
PRIMITIVE(p_heap_room)
{
    (void)argv;
    return boolean(lisp_heap_room(131072));
}

PRIMITIVE(p_collect)
{
    (void)argv;
    return lisp_fixnum((int64_t)lisp_collect());
}

/* (%collect-between): for a REPL, between two forms that were typed.
 * T when it collected (lisp_collect_between, heap.c). */
PRIMITIVE(p_collect_between)
{
    (void)argv;
    return boolean(lisp_collect_between());
}

PRIMITIVE(p_collect_every)
{
    INTEGER(argv[0]);
    if (lisp_fixnum_value(argv[0]) < 0)
        return lisp_wants("an integer that is not negative", "(INTEGER 0)", argv[0]);
    return lisp_fixnum((int64_t)lisp_collect_every((uint64_t)lisp_fixnum_value(argv[0])));
}

PRIMITIVE(p_self_test)
{
    (void)argv;
    return lisp_fixnum(lisp_eval_texts());
}

/* (%stack-depth): where the top of the value stack is, in words. For the
 * self-test: compiled code that calls this twice, from the same place in
 * a form, has to get the same number when what it did in between left the
 * stack as it found it. */
PRIMITIVE(p_stack_depth)
{
    (void)argv;
    return lisp_fixnum((int64_t)((uintptr_t)lisp_stack() / sizeof(lisp)));
}

/* Time, as far as there is any: the ticks since the timer was started. */
PRIMITIVE(p_get_internal_real_time)
{
    (void)argv;
    return lisp_fixnum((int64_t)timer_ticks());
}

/* (get-internal-run-time): how long the calling thread has been at work, in the same ticks: the ones that came
 * while it had the processor. What it waited, asleep, for a lock, for a key or for its turn, is not in it. A
 * tick counts whole for the thread that it finds, so the time is right to a tick or two for work that lasts,
 * and work that always ends between two ticks goes uncounted. */
PRIMITIVE(p_get_internal_run_time)
{
    (void)argv;
    return lisp_fixnum((int64_t)thread_run_ticks());
}

/* (get-universal-time): how many seconds have gone by since 1900 began in
 * Greenwich, which is how Common Lisp counts the time of day: what the
 * firmware's clock said when the machine was started, and the seconds
 * since, by the machine's own clock or by the ticks (kernel/timer.c). An
 * error on a machine whose firmware said nothing. */
PRIMITIVE(p_get_universal_time)
{
    uint64_t now = timer_clock();

    (void)argv;
    if (!now)
        return lisp_fail("this machine does not know what time it is: its firmware did not say");
    return lisp_fixnum((int64_t)(now + 2208988800ULL));
}

/* What this Lisp is, and which: the system's name and the kernel's version. */
PRIMITIVE(p_lisp_implementation_type)
{
    (void)argv;
    return lisp_string_from_utf8("ClaraOS", 7);
}

PRIMITIVE(p_lisp_implementation_version)
{
    (void)argv;
    return lisp_string_from_utf8(CLARA_VERSION, strlen(CLARA_VERSION));
}

/* Where a program runs. The machine is one of the two architectures, by the name that *FEATURES* has for it.
 * The software is this system, so SOFTWARE-TYPE and SOFTWARE-VERSION are the two functions above under other
 * names. Which processor this is, which computer and where it stands, nobody has told the system: NIL, which the
 * standard lets each of the seven answer. */
PRIMITIVE(p_machine_type)
{
    (void)argv;
    return lisp_string_from_utf8(arch_feature, strlen(arch_feature));
}

/* (machine-version): the processor's name, which the architecture reads
 * from the processor itself (kernel/arch/, issue #617). NIL when it has no
 * way to say, which the standard lets it. */
PRIMITIVE(p_machine_version)
{
    char name[64];
    size_t length = arch_processor(name, sizeof name);

    (void)argv;
    return length ? lisp_string_from_utf8(name, length) : NIL;
}

/* (machine-instance), (short-site-name) and (long-site-name): what the
 * owner has typed into Settings for the machine's name and where it stands
 * (lisp/system.lisp, issue #617), which are variables of CLARA that the
 * disk keeps. NIL when the owner has set none, as the standard lets each
 * answer. */
static lisp site_variable(const char *name)
{
    lisp symbol = lisp_symbol_in(lisp_roots.clara, name, 0);
    lisp value = lisp_as_symbol(symbol)->value;

    return value == LISP_UNBOUND ? NIL : value;
}

PRIMITIVE(p_machine_instance)
{
    (void)argv;
    return site_variable("*MACHINE-INSTANCE*");
}

PRIMITIVE(p_short_site_name)
{
    (void)argv;
    return site_variable("*SHORT-SITE-NAME*");
}

PRIMITIVE(p_long_site_name)
{
    (void)argv;
    return site_variable("*LONG-SITE-NAME*");
}

const struct lisp_primitive lisp_primitives[] = {
    { "CONS", p_cons, 2, 2 },
    { "CAR", p_car, 1, 1 },
    { "CDR", p_cdr, 1, 1 },
    { "RPLACA", p_rplaca, 2, 2 },
    { "RPLACD", p_rplacd, 2, 2 },
    { "LIST", p_list, 0, LISP_MANY },
    { "LIST*", p_list_star, 1, LISP_MANY },
    { "APPEND", p_append, 0, LISP_MANY },
    { "LENGTH", p_length, 1, 1 },
    { "EQ", p_eq, 2, 2 },
    { "EQL", p_eql, 2, 2 },
    { "EQUAL", p_equal, 2, 2 },
    { "EQUALP", p_equalp, 2, 2 },
    { "NULL", p_null, 1, 1 },
    { "NOT", p_null, 1, 1 },
    { "CONSP", p_consp, 1, 1 },
    { "ATOM", p_atom, 1, 1 },
    { "LISTP", p_listp, 1, 1 },
    { "SYMBOLP", p_symbolp, 1, 1 },
    { "KEYWORDP", p_keywordp, 1, 1 },
    { "CONSTANTP", p_constantp, 1, 2 },
    { "INTEGERP", p_integerp, 1, 1 },
    { "%FIXNUMP", p_fixnump, 1, 1 },
    { "NUMBERP", p_numberp, 1, 1 },
    { "REALP", p_realp, 1, 1 },
    { "COMPLEXP", p_complexp, 1, 1 },
    { "RATIONALP", p_rationalp, 1, 1 },
    { "FLOATP", p_floatp, 1, 1 },
    { "CHARACTERP", p_characterp, 1, 1 },
    { "STRINGP", p_stringp, 1, 1 },
    { "VECTORP", p_vectorp, 1, 1 },
    { "ARRAYP", p_arrayp, 1, 1 },
    { "SIMPLE-VECTOR-P", p_simple_vector_p, 1, 1 },
    { "SIMPLE-STRING-P", p_simple_string_p, 1, 1 },
    { "BIT-VECTOR-P", p_bit_vector_p, 1, 1 },
    { "SIMPLE-BIT-VECTOR-P", p_simple_bit_vector_p, 1, 1 },
    { "FUNCTIONP", p_functionp, 1, 1 },
    { "COMPILED-FUNCTION-P", lisp_p_compiled_function_p, 1, 1 },
    { "FUNCTION-LAMBDA-EXPRESSION", lisp_p_function_lambda_expression, 1, 1 },
    { "PACKAGEP", p_packagep, 1, 1 },
    { "+", p_add, 0, LISP_MANY },
    { "-", p_subtract, 1, LISP_MANY },
    { "*", p_multiply, 0, LISP_MANY },
    { "/", p_divide, 1, LISP_MANY },
    { "FLOOR", p_floor, 1, 2 },
    { "TRUNCATE", p_truncate, 1, 2 },
    { "CEILING", p_ceiling, 1, 2 },
    { "ROUND", p_round, 1, 2 },
    { "FFLOOR", p_ffloor, 1, 2 },
    { "FTRUNCATE", p_ftruncate, 1, 2 },
    { "FCEILING", p_fceiling, 1, 2 },
    { "FROUND", p_fround, 1, 2 },
    { "MOD", p_mod, 2, 2 },
    { "REM", p_rem, 2, 2 },
    { "1+", p_add_one, 1, 1 },
    { "1-", p_subtract_one, 1, 1 },
    { "ABS", p_abs, 1, 1 },
    { "FLOAT", p_float, 1, 2 },
    { "SQRT", p_sqrt, 1, 1 },
    { "ISQRT", p_isqrt, 1, 1 },
    { "INTEGER-LENGTH", p_integer_length, 1, 1 },
    { "%GCD", p_gcd, 2, 2 },
    { "NUMERATOR", p_numerator, 1, 1 },
    { "DENOMINATOR", p_denominator, 1, 1 },
    { "RATIONAL", p_rational, 1, 1 },
    { "RATIONALIZE", p_rationalize, 1, 1 },
    { "DECODE-FLOAT", p_decode_float, 1, 1 },
    { "INTEGER-DECODE-FLOAT", p_integer_decode_float, 1, 1 },
    { "SCALE-FLOAT", p_scale_float, 2, 2 },
    { "FLOAT-SIGN", p_float_sign, 1, 2 },
    { "FLOAT-DIGITS", p_float_digits, 1, 1 },
    { "FLOAT-PRECISION", p_float_precision, 1, 1 },
    { "FLOAT-RADIX", p_float_radix, 1, 1 },
    { "COMPLEX", p_complex, 1, 2 },
    { "REALPART", p_realpart, 1, 1 },
    { "IMAGPART", p_imagpart, 1, 1 },
    { "PHASE", p_phase, 1, 1 },
    { "%TIMES", p_times, 1, 1 },
    { "EXP", p_exp, 1, 1 },
    { "LOG", p_log, 1, 2 },
    { "%POWER", p_power, 2, 2 },
    { "SIN", p_sin, 1, 1 },
    { "COS", p_cos, 1, 1 },
    { "TAN", p_tan, 1, 1 },
    { "ASIN", p_asin, 1, 1 },
    { "ACOS", p_acos, 1, 1 },
    { "ATAN", p_atan, 1, 2 },
    { "SINH", p_sinh, 1, 1 },
    { "COSH", p_cosh, 1, 1 },
    { "TANH", p_tanh, 1, 1 },
    { "ASINH", p_asinh, 1, 1 },
    { "ACOSH", p_acosh, 1, 1 },
    { "ATANH", p_atanh, 1, 1 },
    { "%RANDOM", p_random, 3, 3 },
    { "%RANDOM-SEED", p_random_seed, 4, 4 },
    { "=", p_same, 1, LISP_MANY },
    { "/=", p_different, 1, LISP_MANY },
    { "<", p_less, 1, LISP_MANY },
    { ">", p_greater, 1, LISP_MANY },
    { "<=", p_at_most, 1, LISP_MANY },
    { ">=", p_at_least, 1, LISP_MANY },
    { "LOGAND", p_logand, 0, LISP_MANY },
    { "LOGIOR", p_logior, 0, LISP_MANY },
    { "LOGXOR", p_logxor, 0, LISP_MANY },
    { "LOGNOT", p_lognot, 1, 1 },
    { "ASH", p_ash, 2, 2 },
    { "CHAR-CODE", p_char_code, 1, 1 },
    { "CODE-CHAR", p_code_char, 1, 1 },
    { "STRING", p_string, 1, 1 },
    { "STRING=", p_string_same, 2, LISP_MANY },
    { "STRING/=", p_string_differs, 2, LISP_MANY },
    { "STRING<", p_string_less, 2, LISP_MANY },
    { "STRING>", p_string_more, 2, LISP_MANY },
    { "STRING<=", p_string_not_more, 2, LISP_MANY },
    { "STRING>=", p_string_not_less, 2, LISP_MANY },
    { "STRING-EQUAL", p_string_equal, 2, LISP_MANY },
    { "STRING-NOT-EQUAL", p_string_not_equal, 2, LISP_MANY },
    { "STRING-LESSP", p_string_lessp, 2, LISP_MANY },
    { "STRING-GREATERP", p_string_greaterp, 2, LISP_MANY },
    { "STRING-NOT-GREATERP", p_string_not_greaterp, 2, LISP_MANY },
    { "STRING-NOT-LESSP", p_string_not_lessp, 2, LISP_MANY },
    { "%STRING-UPCASE", p_string_upcase, 1, 1 },
    { "%STRING-DOWNCASE", p_string_downcase, 1, 1 },
    { "CHAR-UPCASE", p_char_upcase, 1, 1 },
    { "CHAR-DOWNCASE", p_char_downcase, 1, 1 },
    { "CHAR=", p_char_same, 1, LISP_MANY },
    { "CHAR/=", p_char_differs, 1, LISP_MANY },
    { "CHAR<", p_char_less, 1, LISP_MANY },
    { "CHAR>", p_char_more, 1, LISP_MANY },
    { "CHAR<=", p_char_not_more, 1, LISP_MANY },
    { "CHAR>=", p_char_not_less, 1, LISP_MANY },
    { "CHAR-EQUAL", p_char_equal, 1, LISP_MANY },
    { "CHAR-NOT-EQUAL", p_char_not_equal, 1, LISP_MANY },
    { "CHAR-LESSP", p_char_lessp, 1, LISP_MANY },
    { "CHAR-GREATERP", p_char_greaterp, 1, LISP_MANY },
    { "CHAR-NOT-GREATERP", p_char_not_greaterp, 1, LISP_MANY },
    { "CHAR-NOT-LESSP", p_char_not_lessp, 1, LISP_MANY },
    { "CHAR-INT", p_char_code, 1, 1 },
    { "CHARACTER", p_character, 1, 1 },
    { "CHAR-NAME", p_char_name, 1, 1 },
    { "NAME-CHAR", p_name_char, 1, 1 },
    { "ALPHA-CHAR-P", p_alpha_char_p, 1, 1 },
    { "ALPHANUMERICP", p_alphanumericp, 1, 1 },
    { "UPPER-CASE-P", p_upper_case_p, 1, 1 },
    { "LOWER-CASE-P", p_lower_case_p, 1, 1 },
    { "BOTH-CASE-P", p_both_case_p, 1, 1 },
    { "GRAPHIC-CHAR-P", p_graphic_char_p, 1, 1 },
    { "STANDARD-CHAR-P", p_standard_char_p, 1, 1 },
    { "DIGIT-CHAR-P", p_digit_char_p, 1, 2 },
    { "DIGIT-CHAR", p_digit_char, 1, 2 },
    { "%STRING-APPEND", p_string_append, 0, LISP_MANY },
    { "%JOIN", p_join, 1, 1 },
    { "CHAR", p_char, 2, 2 },
    { "SCHAR", p_char, 2, 2 },
    { "%SET-CHAR", p_set_char, 3, 3 },
    { "%MAKE-STRING", p_make_string, 2, 2 },
    { "AREF", p_aref, 1, LISP_MANY },
    { "ROW-MAJOR-AREF", p_row_major_aref, 2, 2 },
    { "SVREF", p_svref, 2, 2 },
    { "%SET-AREF", p_set_aref, 2, LISP_MANY },
    { "%ARRAY-REF", p_array_ref, 2, 2 },
    { "%ARRAY-SET", p_array_set, 3, 3 },
    { "ARRAY-RANK", p_array_rank, 1, 1 },
    { "ARRAY-TOTAL-SIZE", p_array_total_size, 1, 1 },
    { "ARRAY-DIMENSIONS", p_array_dimensions, 1, 1 },
    { "ARRAY-ELEMENT-TYPE", p_array_element_type, 1, 1 },
    { "VECTOR", p_vector, 0, LISP_MANY },
    { "%MAKE-VECTOR", p_make_vector, 2, 2 },
    { "SYMBOL-NAME", p_symbol_name, 1, 1 },
    { "SYMBOL-PACKAGE", p_symbol_package, 1, 1 },
    { "SYMBOL-VALUE", p_symbol_value, 1, 1 },
    { "SYMBOL-FUNCTION", p_symbol_function, 1, 1 },
    { "SYMBOL-PLIST", p_symbol_plist, 1, 1 },
    { "BOUNDP", p_boundp, 1, 1 },
    { "MAKUNBOUND", p_makunbound, 1, 1 },
    { "FBOUNDP", p_fboundp, 1, 1 },
    { "%SETF-NAME", p_setf_name, 1, 1 },
    { "SET", p_set, 2, 2 },
    { "%SET-SYMBOL-FUNCTION", p_set_symbol_function, 2, 2 },
    { "%FMAKUNBOUND", p_fmakunbound, 1, 1 },
    { "%SET-SYMBOL-PLIST", p_set_symbol_plist, 2, 2 },
    { "MAKE-SYMBOL", p_make_symbol, 1, 1 },
    { "GENSYM", p_gensym, 0, 1 },
    { "FIND-PACKAGE", p_find_package, 1, 1 },
    { "PACKAGE-NAME", p_package_name, 1, 1 },
    { "%DELETE-PACKAGE", p_delete_package, 1, 1 },
    { "LIST-ALL-PACKAGES", p_list_all_packages, 0, 0 },
    { "PACKAGE-USED-BY-LIST", p_package_used_by_list, 1, 1 },
    { "PACKAGE-USE-LIST", p_package_use_list, 1, 1 },
    /* USE-PACKAGE, IMPORT and UNINTERN are these functions until lisp/boot.lisp defines them again around the
     * three with a %, with the restart for a name conflict (issue #532) */
    { "USE-PACKAGE", p_use_package, 1, 2 },
    { "%USE-PACKAGE", p_use_package, 1, 2 },
    { "UNUSE-PACKAGE", p_unuse_package, 1, 2 },
    { "%PACKAGE-SYMBOLS", p_package_symbols, 1, 1 },
    { "%PACKAGE-PART", p_package_part, 2, 2 },
    { "PACKAGE-NICKNAMES", p_package_nicknames, 1, 1 },
    { "PACKAGE-SHADOWING-SYMBOLS", p_package_shadowing_symbols, 1, 1 },
    { "IMPORT", p_import, 1, 2 },
    { "%IMPORT", p_import, 1, 2 },
    { "SHADOW", p_shadow, 1, 2 },
    { "SHADOWING-IMPORT", p_shadowing_import, 1, 2 },
    { "UNEXPORT", p_unexport, 1, 2 },
    { "UNINTERN", p_unintern, 1, 2 },
    { "%UNINTERN", p_unintern, 1, 2 },
    { "%RENAME-PACKAGE", p_rename_package, 3, 3 },
    { "%MAKE-PACKAGE", p_make_package, 3, 3 },
    { "INTERN", p_intern, 1, 2 },
    { "FIND-SYMBOL", p_find_symbol, 1, 2 },
    { "EXPORT", p_export, 1, 2 },
    { "%EXPORT", p_export, 1, 2 },
    { "%MAKE-STRUCTURE", p_make_structure, 1, LISP_MANY },
    { "%STRUCTURE-P", p_structure_p, 2, 2 },
    { "%STRUCTURE-FROM-PLIST", p_structure_from_plist, 2, 2 },
    { "%STRUCTURE-REF", p_structure_ref, 3, 3 },
    { "%STRUCTURE-SET", p_structure_set, 4, 4 },
    { "COPY-STRUCTURE", p_copy_structure, 1, 1 },
    { "GETHASH", p_gethash, 2, 3 },
    { "%PUTHASH", p_puthash, 3, 4 },
    { "REMHASH", p_remhash, 2, 2 },
    { "CLRHASH", p_clrhash, 1, 1 },
    { "%HASH-PAIRS", p_hash_pairs, 1, 1 },
    { "HASH-TABLE-COUNT", p_hash_table_count, 1, 1 },
    { "HASH-TABLE-TEST", p_hash_table_test, 1, 1 },
    { "SXHASH", p_sxhash, 1, 1 },
    { "%TYPE-OF", p_type_of, 1, 1 },
    { "CLARA:FLOAT-TO-DIGITS", p_float_to_digits, 1, 3 },
    { "%ADDRESS", p_address, 1, 1 },
    { "CLARA:OBJECT-AT", p_object_at, 1, 1 },
    { "%FUNCTION-STRUCTURE", p_function_structure, 1, 1 },
    { "%SET-FUNCTION-STRUCTURE", p_set_function_structure, 2, 2 },
    { "FUNCALL", p_funcall, 1, LISP_MANY },
    { "APPLY", p_apply, 2, LISP_MANY },
    { "VALUES", p_values, 0, LISP_MANY },
    { "VALUES-LIST", p_values_list, 1, 1 },
    { "EVAL", p_eval, 1, 1 },
    { "%PROGV", p_progv, 3, 3 },
    { "MACROEXPAND-1", p_macroexpand_1, 1, 2 },
    { "%EXPANDS", p_expands, 1, 1 },
    { "%EXPAND", p_expand, 2, 3 },
    { "%MACRO-IN", p_macro_in, 2, 2 },
    { "%LOCAL-IN", p_local_in, 2, 2 },
    { "%ENVIRONMENT", p_environment, 2, 2 },
    { "%MACRO", p_macro, 2, 2 },
    { "%EXPANDER", p_expander, 1, 1 },
    { "LOAD", p_load, 1, 1 },
    { "%LOAD", p_load, 1, 1 },
    { "%LOAD-TEXT", p_load_text, 2, 2 },
    { "PRIN1-TO-STRING", p_prin1_to_string, 1, 1 },
    { "PRINC-TO-STRING", p_princ_to_string, 1, 1 },
    { "%PRIN1-TO-STRING", p_plain_prin1, 1, 1 },
    { "%PRINC-TO-STRING", p_plain_princ, 1, 1 },
    { "%PLAIN", p_plain, 1, 1 },
    { "%CIRCLE-RECORD", p_circle_record, 0, 0 },
    { "%CIRCLE-WRITING", p_circle_writing, 1, 1 },
    { "%CIRCLE-MET", p_circle_met, 1, 1 },
    { "%CIRCLE-REST", p_circle_rest, 1, 1 },
    { "%FORMAT", p_format, 1, LISP_MANY },
    { "%CONSOLE-WRITE", p_console_write, 1, 1 },
    { "%SUBSTRING", p_substring, 3, 3 },
    { "%READ-FROM-STRING", p_read_from_string, 2, 9 },
    { "ERROR", p_error, 1, LISP_MANY },
    { "SIGNAL", p_signal, 1, LISP_MANY },
    { "%HANDLER-DEPTH", p_handler_depth, 0, 0 },
    { "%UNHANDLED", p_unhandled, 1, 1 },
    { "%CONDITION", p_condition, 2, LISP_MANY },
    { "%MAKE-CONDITION", p_make_condition, 3, 3 },
    { "%CONDITION-TYPE", p_condition_type, 1, 1 },
    { "%CONDITION-SLOTS", p_condition_slots, 1, 1 },
    { "%SET-CONDITION-SLOTS", p_set_condition_slots, 2, 2 },
    { "%ROOM", p_room, 0, 0 },
    { "%HEAP-ROOM", p_heap_room, 0, 0 },
    { "%COLLECT", p_collect, 0, 0 },
    { "%COLLECT-BETWEEN", p_collect_between, 0, 0 },
    { "%COLLECT-EVERY", p_collect_every, 1, 1 },
    { "%STACK-DEPTH", p_stack_depth, 0, 0 },
    { "%SELF-TEST", p_self_test, 0, 0 },
    /* threads, locks and events (thread.c) */
    { "SLEEP", lisp_p_sleep, 1, 1 },
    { "CLARA:%MAKE-THREAD", lisp_p_make_thread, 2, 2 },
    { "CLARA:CURRENT-THREAD", lisp_p_current_thread, 0, 0 },
    { "CLARA:THREADP", lisp_p_threadp, 1, 1 },
    { "CLARA:THREAD-NAME", lisp_p_thread_name, 1, 1 },
    { "CLARA:THREAD-ALIVE-P", lisp_p_thread_alive_p, 1, 1 },
    { "CLARA:ALL-THREADS", lisp_p_all_threads, 0, 0 },
    { "CLARA:JOIN-THREAD", lisp_p_join_thread, 1, 1 },
    { "CLARA:DESTROY-THREAD", lisp_p_destroy_thread, 1, 1 },
    { "CLARA:INTERRUPT-THREAD", lisp_p_interrupt_thread, 1, 1 },
    { "CLARA:THREAD-YIELD", lisp_p_thread_yield, 0, 0 },
    { "CLARA:MAKE-LOCK", lisp_p_make_lock, 0, 1 },
    { "CLARA:ACQUIRE-LOCK", lisp_p_acquire_lock, 1, 1 },
    { "CLARA:RELEASE-LOCK", lisp_p_release_lock, 1, 1 },
    { "CLARA:MAKE-EVENT", lisp_p_make_event, 0, 1 },
    { "CLARA:SIGNAL-EVENT", lisp_p_signal_event, 1, 2 },
    { "CLARA:WAIT-EVENT", lisp_p_wait_event, 1, 2 },
    { "CLARA:VARIABLE-KIND", lisp_p_variable_kind, 1, 1 },
    { "%MARK-SYMBOL-MACRO", lisp_p_mark_symbol_macro, 1, 1 },
    { "%MARK-DECLARATION", lisp_p_mark_declaration, 1, 1 },
    { "%KNOWN-DECLARATION", lisp_p_known_declaration, 1, 1 },
    { "CLARA:BACKTRACE", lisp_p_backtrace, 0, 0 },
    { "%CALL-PLACES", lisp_p_call_places, 0, 0 },
    { "%CALL-VARIABLES", lisp_p_call_variables, 1, 1 },
    { "%CALL-VARIABLE", lisp_p_call_variable, 2, 2 },
    { "%SET-CALL-VARIABLE", lisp_p_set_call_variable, 3, 3 },
    { "%LEAVE-CALL", lisp_p_leave_call, 3, 3 },
    { "%STEP", lisp_p_step, 2, 2 },
    { "GET-INTERNAL-REAL-TIME", p_get_internal_real_time, 0, 0 },
    { "GET-INTERNAL-RUN-TIME", p_get_internal_run_time, 0, 0 },
    { "GET-UNIVERSAL-TIME", p_get_universal_time, 0, 0 },
    { "LISP-IMPLEMENTATION-TYPE", p_lisp_implementation_type, 0, 0 },
    { "LISP-IMPLEMENTATION-VERSION", p_lisp_implementation_version, 0, 0 },
    { "MACHINE-TYPE", p_machine_type, 0, 0 },
    { "MACHINE-VERSION", p_machine_version, 0, 0 },
    { "MACHINE-INSTANCE", p_machine_instance, 0, 0 },
    { "SOFTWARE-TYPE", p_lisp_implementation_type, 0, 0 },
    { "SOFTWARE-VERSION", p_lisp_implementation_version, 0, 0 },
    { "SHORT-SITE-NAME", p_short_site_name, 0, 0 },
    { "LONG-SITE-NAME", p_long_site_name, 0, 0 },
    /* what only a driver should touch (unsafe.c) */
    { "CLARA.UNSAFE:MEMORY-8", lisp_p_memory_8, 1, 1 },
    { "CLARA.UNSAFE:MEMORY-16", lisp_p_memory_16, 1, 1 },
    { "CLARA.UNSAFE:MEMORY-32", lisp_p_memory_32, 1, 1 },
    { "CLARA.UNSAFE:MEMORY-64", lisp_p_memory_64, 1, 1 },
    { "CLARA.UNSAFE:%SET-MEMORY-8", lisp_p_set_memory_8, 2, 2 },
    { "CLARA.UNSAFE:%SET-MEMORY-16", lisp_p_set_memory_16, 2, 2 },
    { "CLARA.UNSAFE:%SET-MEMORY-32", lisp_p_set_memory_32, 2, 2 },
    { "CLARA.UNSAFE:%SET-MEMORY-64", lisp_p_set_memory_64, 2, 2 },
    { "CLARA.UNSAFE:FILL-MEMORY-32", lisp_p_fill_memory_32, 3, 3 },
    { "CLARA.UNSAFE:COPY-MEMORY", lisp_p_copy_memory, 3, 3 },
    { "CLARA.UNSAFE:EXPAND-BITS-32", lisp_p_expand_bits_32, 8, 9 },
    { "CLARA.UNSAFE:FILL-RECTANGLE-32", lisp_p_fill_rectangle_32, 5, 5 },
    { "CLARA.UNSAFE:COPY-RECTANGLE-32", lisp_p_copy_rectangle_32, 6, 6 },
    { "CLARA.UNSAFE:BLEND-SHADES-32", lisp_p_blend_shades_32, 11, 11 },
    { "CLARA.UNSAFE:ALLOCATE-MEMORY", lisp_p_allocate_memory, 1, 1 },
    { "CLARA.UNSAFE:FREE-MEMORY", lisp_p_free_memory, 2, 2 },
    { "CLARA.UNSAFE:PORT-8", lisp_p_port_8, 1, 1 },
    { "CLARA.UNSAFE:PORT-16", lisp_p_port_16, 1, 1 },
    { "CLARA.UNSAFE:PORT-32", lisp_p_port_32, 1, 1 },
    { "CLARA.UNSAFE:%SET-PORT-8", lisp_p_set_port_8, 2, 2 },
    { "CLARA.UNSAFE:%SET-PORT-16", lisp_p_set_port_16, 2, 2 },
    { "CLARA.UNSAFE:%SET-PORT-32", lisp_p_set_port_32, 2, 2 },
    { "CLARA.UNSAFE:INTERRUPT-EVENT", lisp_p_interrupt_event, 1, 1 },
    { "CLARA.UNSAFE:MESSAGE-INTERRUPT", lisp_p_message_interrupt, 1, 1 },
    { "CLARA.UNSAFE:MAP-MEMORY", lisp_p_map_memory, 2, 2 },
    { "CLARA.UNSAFE:PCI-CONFIGURATION", lisp_p_pci_configuration, 0, 0 },
    { "CLARA.UNSAFE:KEYBOARD-BREAK", lisp_p_keyboard_break, 0, 0 },
    { "CLARA.UNSAFE:SHA-512", lisp_p_sha_512, 2, 2 },
    { "CLARA.UNSAFE:ED25519", lisp_p_ed25519, 4, 4 },
    { "CLARA.UNSAFE:INTERNET-SUM", lisp_p_internet_sum, 2, 2 },
    { "CLARA.UNSAFE:DIGEST", lisp_p_digest, 4, 4 },
    { "CLARA.UNSAFE:HMAC", lisp_p_hmac, 6, 6 },
    { "CLARA.UNSAFE:AES-128-GCM-SEAL", lisp_p_aes_128_gcm_seal, 8, 8 },
    { "CLARA.UNSAFE:AES-128-GCM-OPEN", lisp_p_aes_128_gcm_open, 8, 8 },
    { "CLARA.UNSAFE:X25519", lisp_p_x25519, 3, 3 },
    { "CLARA.UNSAFE:POWER-MOD", lisp_p_power_mod, 6, 6 },
    { "CLARA.UNSAFE:ECDSA", lisp_p_ecdsa, 8, 8 },
    { "CLARA.UNSAFE:START-STATE", lisp_p_start_state, 0, 0 },
    { "CLARA.UNSAFE:POWER-OFF", lisp_p_power_off, 0, 0 },
    { "CLARA.UNSAFE:RESET", lisp_p_reset, 0, 0 },
    { "CLARA.UNSAFE:POWER-BUTTON", lisp_p_power_button, 0, 0 },
    { "CLARA.UNSAFE:MEMORY-STRING", lisp_p_memory_string, 2, 2 },
    { "CLARA.UNSAFE:STRING-BYTES", lisp_p_string_bytes, 1, 1 },
    { "CLARA.UNSAFE:STRING-MEMORY", lisp_p_string_memory, 2, 2 },
    { "CLARA.UNSAFE:NOTE-CONSOLE", lisp_p_note_console, 1, 1 },
    { "CLARA.UNSAFE:CONSOLE-NOTED", lisp_p_console_noted, 1, 1 },
    { "CLARA.UNSAFE:HEAP-IMAGE", lisp_p_heap_image, 0, 0 },
    { "CLARA.UNSAFE:MAKE-COMPILED-FUNCTION", lisp_p_make_compiled_function, 1, 1 },
    { "CLARA.UNSAFE:COMPILED-FUNCTION-CODE", lisp_p_compiled_function_code, 1, 1 },
    { "CLARA.UNSAFE:NATIVE-LAYOUT", lisp_p_native_layout, 0, 0 },
    { "CLARA.UNSAFE:INSTALL-NATIVE-CODE", lisp_p_install_native_code, 3, 3 },
    { "CLARA.UNSAFE:NATIVE-CODE-BYTES", lisp_p_native_code_bytes, 1, 1 },
    { "CLARA.UNSAFE:NATIVE-FUNCTION", lisp_p_native_function, 1, 2 },
    { "CLARA.UNSAFE:UNTRANSLATED-CODE", lisp_p_untranslated_code, 0, 0 },
    { "CLARA.UNSAFE:NATIVE-FUNCTIONS", lisp_p_native_functions, 0, 0 },
    { "CLARA.UNSAFE:FRAMEBUFFER", lisp_p_framebuffer, 0, 0 },
    { "CLARA.UNSAFE:SYSTEM-FILE", lisp_p_system_file, 1, 1 },
    { "CLARA.UNSAFE:SERIAL-DEVICE", lisp_p_serial_device, 0, 0 },
    { "CLARA.UNSAFE:SERIAL-BYTE", lisp_p_serial_byte, 0, 0 },
    { "CLARA.UNSAFE:SERIAL-BREAK", lisp_p_serial_break, 1, 1 },
    { "CLARA.UNSAFE:TAKE-SCREEN", lisp_p_take_screen, 0, 0 },
    { "CLARA.UNSAFE:GIVE-SCREEN", lisp_p_give_screen, 2, 2 },
};
const unsigned lisp_primitive_count = sizeof lisp_primitives / sizeof lisp_primitives[0];
