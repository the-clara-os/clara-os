/* Floating-point numbers (Julio's issue #280): the two kinds that IEEE 754
 * calls binary32 and binary64, which are SINGLE-FLOAT and DOUBLE-FLOAT to
 * Lisp, and everything that is done with their bits. A float here is those
 * bits in a uint64_t, 32 of them or 64, and `wide` says which.
 *
 * Every sum is done in integers. The kernels are built to leave the
 * floating-point registers of the processor alone (-mgeneral-regs-only):
 * no handler of an interrupt saves them and no switch from one thread to
 * another moves them, so nothing in the kernel may put a number there. And
 * done this way a sum is the same on both processors to the last bit, and
 * on the computer that builds the kernel as well, where the tests run. The
 * price is speed: a division is a loop of sixty-four steps.
 *
 * What comes out is what the standard asks for with rounding to the
 * nearest, and to the even one of two that are as near: so it is what a
 * processor's own instructions give, and what SBCL gives, which uses them.
 * SBCL has the processor stop at a result that is too large, at a division
 * by zero and at zero divided by zero, and makes an error of each; the
 * functions here say so in what they return, and there are therefore no
 * infinities and nothing that is "not a number" for anything else to look
 * out for. A result too small for the format is the nearest float all the
 * same, a smaller one than the format's usual ones or zero, as it is there.
 *
 * A number is taken apart into a sign and fraction * 2^exponent (unpack),
 * worked on, and put together again (pack), which is the one place that
 * rounds. A fraction that has lost bits at its low end on the way carries
 * the fact in its lowest bit, which is set when any bit that went was: the
 * rounding is many bits further up, and all it has to know of what lies
 * below is whether it is exactly half, more or less.
 *
 * Reading and writing take whole numbers longer than a word: a float is
 * read to the nearest one of what its digits say, however many digits, and
 * written with the fewest digits that read back as the same float. Those
 * are pieces of thirty-two bits in a `struct integer`, the lowest first, on
 * the stack of whoever reads or writes. */
#include "lisp.h"

/* A format: how many bits its fraction has, the hidden one included; what
 * the last bit of its smallest number is worth, as a power of two; and the
 * power of two that the first bit of its largest is worth. */
struct format {
    int digits, least, most;
};
static const struct format formats[2] = { { 24, -149, 127 }, { 53, -1074, 1023 } };

/* A number taken apart: fraction * 2^exponent, below zero when `negative`
 * says so. Zero has no fraction; any other has the highest bit of its
 * fraction set once it is unpacked. */
struct parts {
    int negative, exponent;
    uint64_t fraction;
};

static unsigned width_of(int wide)
{
    return wide ? 64 : 32;
}

static struct parts unpack(int wide, uint64_t bits)
{
    const struct format *f = &formats[wide];
    unsigned width = width_of(wide);
    uint64_t field = bits >> (f->digits - 1) & ((1ULL << (width - (unsigned)f->digits)) - 1);
    struct parts p = { (int)(bits >> (width - 1) & 1), f->least, bits & ((1ULL << (f->digits - 1)) - 1) };

    if (field) { /* a usual number: the bit before its fraction is 1 and is not stored */
        p.fraction |= 1ULL << (f->digits - 1);
        p.exponent += (int)field - 1;
    }
    if (p.fraction) {
        int shift = __builtin_clzll(p.fraction);

        p.fraction <<= shift;
        p.exponent -= shift;
    }
    return p;
}

/* The float that is nearest to those parts, whose fraction may be any
 * number of 64 bits. Says 0 when it is too large for the format. */
static int pack(int wide, struct parts p, uint64_t *bits)
{
    const struct format *f = &formats[wide];
    uint64_t sign = (uint64_t)p.negative << (width_of(wide) - 1), kept = 0;
    int shift, last, up = 0;

    *bits = sign;
    if (!p.fraction)
        return 1;
    shift = __builtin_clzll(p.fraction);
    p.fraction <<= shift;
    p.exponent -= shift;
    /* The first bit is worth 2^(exponent + 63). The last bit that the format keeps lies digits - 1 places
       below it, and no lower than the last bit of the smallest number: `shift` bits go, eleven at the least. */
    last = p.exponent + 63 - (f->digits - 1);
    if (last < f->least)
        last = f->least;
    shift = last - p.exponent;
    if (shift == 64)
        up = p.fraction > 1ULL << 63; /* all of it goes, half of the last place or more: up when it is more */
    else if (shift < 64) {
        uint64_t rest = p.fraction & ((1ULL << shift) - 1), half = 1ULL << (shift - 1);

        kept = p.fraction >> shift;
        up = rest > half || (rest == half && (kept & 1));
    }
    kept += (uint64_t)up;
    if (kept == 1ULL << f->digits) { /* rounded up into one more bit */
        kept >>= 1;
        last++;
    }
    if (!(kept >> (f->digits - 1))) { /* zero, or smaller than the usual numbers: the fraction as it is */
        *bits = sign | kept;
        return 1;
    }
    if (last + f->digits - 1 > f->most)
        return 0;
    *bits = sign | (uint64_t)(last - f->least + 1) << (f->digits - 1) | (kept & ((1ULL << (f->digits - 1)) - 1));
    return 1;
}

/* The same two for a number that is neither a float nor a fixnum: an
 * integer of any length or a ratio, whose first sixty-four bits are the
 * fraction and whose other bits are the mark in its lowest (integer.c). */
int lisp_float_pack(int wide, int negative, uint64_t fraction, int exponent, uint64_t *bits)
{
    struct parts p = { negative, exponent, fraction };

    return pack(wide, p, bits);
}

void lisp_float_unpack(int wide, uint64_t bits, int *negative, uint64_t *fraction, int *exponent)
{
    struct parts p = unpack(wide, bits);

    *negative = p.negative;
    *fraction = p.fraction;
    *exponent = p.exponent;
}

/* A float as a whole number times a power of two, which is what
 * INTEGER-DECODE-FLOAT says of it (Julio's issue #406): the whole number
 * has as many bits as the kind keeps, twenty-four or fifty-three, and
 * fewer for a float smaller than the usual ones, whose last bit is worth
 * what the kind's last bit is. A zero is nothing times 2^0. Returns how
 * many bits the kind keeps. */
int lisp_float_decode(int wide, uint64_t bits, int *negative, uint64_t *whole, int *exponent)
{
    const struct format *f = &formats[wide];
    struct parts p = unpack(wide, bits);
    int last = p.exponent + 64 - f->digits;

    if (last < f->least)
        last = f->least;
    *negative = p.negative;
    *whole = p.fraction ? p.fraction >> (last - p.exponent) : 0;
    *exponent = p.fraction ? last : 0;
    return f->digits;
}

uint64_t lisp_float_of_integer(int wide, int64_t n)
{
    struct parts p = { n < 0, 0, n < 0 ? -(uint64_t)n : (uint64_t)n };
    uint64_t bits;

    pack(wide, p, &bits); /* no integer of 64 bits is too large for either format */
    return bits;
}

/* A single float as a double one is the same number: every single float is
 * one of the double ones. */
uint64_t lisp_float_widen(uint32_t single)
{
    uint64_t bits;

    pack(1, unpack(0, single), &bits);
    return bits;
}

enum lisp_float_error lisp_float_narrow(uint64_t wide, uint32_t *single)
{
    uint64_t bits;

    if (!pack(0, unpack(1, wide), &bits))
        return LISP_FLOAT_OVERFLOW;
    *single = (uint32_t)bits;
    return LISP_FLOAT_FINE;
}

enum lisp_float_error lisp_float_add(int wide, uint64_t a, uint64_t b, uint64_t *sum)
{
    struct parts x = unpack(wide, a), y = unpack(wide, b), z;
    int apart;

    if (!x.fraction || !y.fraction) {
        /* Two zeroes make the zero that is not negative, unless both are negative; and a number is not
           changed by a zero. */
        *sum = !x.fraction && !y.fraction ? a & b : x.fraction ? a : b;
        return LISP_FLOAT_FINE;
    }
    if (x.exponent < y.exponent || (x.exponent == y.exponent && x.fraction < y.fraction)) {
        z = x;
        x = y;
        y = z;
    }
    /* x is the one further from zero. Both make room at the top for a bit that the sum may carry into: the
       bits that go are zeroes, since a fraction has fifty-three bits at the most. Then y is moved to where
       x's bits are worth what its own are, and says in its lowest bit whether any of them went. */
    apart = x.exponent - y.exponent;
    x.fraction >>= 1;
    y.fraction >>= 1;
    x.exponent++;
    if (apart > 63)
        y.fraction = 1;
    else if (apart)
        y.fraction = y.fraction >> apart | ((y.fraction & ((1ULL << apart) - 1)) != 0);
    z.negative = x.negative;
    z.exponent = x.exponent;
    z.fraction = x.negative == y.negative ? x.fraction + y.fraction : x.fraction - y.fraction;
    if (!z.fraction)
        z.negative = 0; /* a number less itself is the zero that is not negative */
    return pack(wide, z, sum) ? LISP_FLOAT_FINE : LISP_FLOAT_OVERFLOW;
}

enum lisp_float_error lisp_float_subtract(int wide, uint64_t a, uint64_t b, uint64_t *difference)
{
    return lisp_float_add(wide, a, b ^ 1ULL << (width_of(wide) - 1), difference);
}

/* The product of two numbers of 64 bits: its upper half, and its lower. */
static uint64_t times(uint64_t a, uint64_t b, uint64_t *low)
{
    uint64_t a1 = a >> 32, a0 = (uint32_t)a, b1 = b >> 32, b0 = (uint32_t)b;
    uint64_t middle = (a0 * b0 >> 32) + (uint32_t)(a0 * b1) + (uint32_t)(a1 * b0);

    *low = middle << 32 | (uint32_t)(a0 * b0);
    return a1 * b1 + (a0 * b1 >> 32) + (a1 * b0 >> 32) + (middle >> 32);
}

enum lisp_float_error lisp_float_multiply(int wide, uint64_t a, uint64_t b, uint64_t *product)
{
    struct parts x = unpack(wide, a), y = unpack(wide, b), z = { x.negative != y.negative, 0, 0 };
    uint64_t low;

    if (x.fraction && y.fraction) {
        z.fraction = times(x.fraction, y.fraction, &low) | (low != 0);
        z.exponent = x.exponent + y.exponent + 64;
    }
    return pack(wide, z, product) ? LISP_FLOAT_FINE : LISP_FLOAT_OVERFLOW;
}

enum lisp_float_error lisp_float_divide(int wide, uint64_t a, uint64_t b, uint64_t *quotient)
{
    struct parts x = unpack(wide, a), y = unpack(wide, b), z = { x.negative != y.negative, 0, 0 };
    uint64_t rest, by;

    if (!y.fraction)
        return x.fraction ? LISP_FLOAT_DIVISION_BY_ZERO : LISP_FLOAT_INVALID;
    if (x.fraction) {
        /* Long division, a bit at a time. Both fractions give up a zero at the low end, so that what is left
           of x can be doubled in a word; x begins as large as y at the least, so the first bit of the
           quotient is a 1 and it comes out with sixty-four of them. */
        rest = x.fraction >> 1;
        by = y.fraction >> 1;
        z.exponent = x.exponent - y.exponent - 63;
        if (rest < by) {
            rest <<= 1;
            z.exponent--;
        }
        for (unsigned i = 0; i < 64; i++) {
            z.fraction <<= 1;
            if (rest >= by) {
                rest -= by;
                z.fraction |= 1;
            }
            rest <<= 1;
        }
        z.fraction |= rest != 0;
    }
    return pack(wide, z, quotient) ? LISP_FLOAT_FINE : LISP_FLOAT_OVERFLOW;
}

/* Below zero when a is the smaller, zero when they are the same number,
 * above when a is the larger. The two zeroes are the same number. */
int lisp_float_compare(int wide, uint64_t a, uint64_t b)
{
    uint64_t sign = 1ULL << (width_of(wide) - 1), x = a & (sign - 1), y = b & (sign - 1);
    int negative = (a & sign) != 0;

    if (!x && !y)
        return 0;
    if (negative != ((b & sign) != 0))
        return negative ? -1 : 1;
    return x == y ? 0 : (x < y) != negative ? -1 : 1; /* further from zero is what has the larger bits */
}

/* The same for a float and an integer, as the numbers that they are: the
 * integer is not made a float first, which could round it. */
int lisp_float_compare_integer(int wide, uint64_t a, int64_t n)
{
    struct parts p = unpack(wide, a);
    uint64_t size = n < 0 ? -(uint64_t)n : (uint64_t)n, whole;
    int further;

    if (!p.fraction)
        return n > 0 ? -1 : n < 0;
    if (!n || p.negative != (n < 0))
        return p.negative ? -1 : 1;
    if (p.exponent >= 0)
        further = 1; /* 2^63 or more, which no integer of 64 bits is */
    else if (p.exponent < -63)
        further = -1; /* less than 1 */
    else {
        whole = p.fraction >> -p.exponent;
        further = whole > size ? 1 : whole < size ? -1 : (p.fraction & ((1ULL << -p.exponent) - 1)) != 0;
    }
    return p.negative ? -further : further;
}

/* A float without what follows its point: the whole number next below it,
 * the next one toward zero, the next above it, or the nearest one and of
 * two that are as near the even one, which is a float of its kind exactly.
 * Of a zero, and of what comes to nothing, it is the zero that is not
 * negative. */
uint64_t lisp_float_whole(int wide, uint64_t a, enum lisp_rounding how)
{
    struct parts p = unpack(wide, a);
    uint64_t bits, whole = 0;
    int nearer; /* the whole number further from zero is the nearest, or the even one of two as near */

    if (!p.fraction)
        return 0;
    if (p.exponent >= 0)
        return a; /* 2^63 or more: nothing follows the point of a number that large */
    if (p.exponent < -63) /* less than 1, and something: a half or more when the first bit is worth a half */
        nearer = p.exponent == -64 && p.fraction > 1ULL << 63;
    else {
        uint64_t rest = p.fraction & ((1ULL << -p.exponent) - 1), half = 1ULL << (-p.exponent - 1);

        whole = p.fraction >> -p.exponent;
        nearer = rest > half || (rest == half && (whole & 1));
        if (!rest)
            how = LISP_ROUND_TO_ZERO; /* a whole number already */
    }
    p.fraction = whole + (uint64_t)(how == LISP_ROUND_DOWN ? p.negative
                                    : how == LISP_ROUND_UP ? !p.negative
                                                           : how == LISP_ROUND_NEAREST && nearer);
    p.exponent = 0;
    p.negative = p.negative && p.fraction;
    pack(wide, p, &bits);
    return bits;
}

/* The integer that a float is, a whole number: 0 when it is no fixnum. */
int lisp_float_integer(int wide, uint64_t a, int64_t *n)
{
    struct parts p = unpack(wide, a);
    uint64_t size = 0;

    if (p.fraction) {
        if (p.exponent >= 0 || p.exponent < -63)
            return 0;
        size = p.fraction >> -p.exponent;
    }
    if (size > (uint64_t)LISP_FIXNUM_MAX + (uint64_t)p.negative)
        return 0;
    *n = p.negative ? -(int64_t)size : (int64_t)size;
    return 1;
}

/* A whole number of any length up to PIECES pieces. The longest that is
 * made here is a divisor of the reader's: ten to the power 1,168, for the
 * 768 digits that the reader keeps of a number that begins four hundred
 * places after the point (lisp_float_read), moved up by 63 bits, which is
 * 3,944 bits. The writer's are far shorter. */
enum { PIECES = 128 };
struct integer {
    unsigned used; /* how many pieces count: the highest of them is not zero */
    uint32_t piece[PIECES];
};

static void integer_set(struct integer *b, uint64_t n)
{
    b->used = 0;
    for (; n; n >>= 32)
        b->piece[b->used++] = (uint32_t)n;
}

/* b * by + plus */
static void integer_times(struct integer *b, uint32_t by, uint32_t plus)
{
    uint64_t carry = plus;

    for (unsigned i = 0; i < b->used; i++) {
        carry += (uint64_t)b->piece[i] * by;
        b->piece[i] = (uint32_t)carry;
        carry >>= 32;
    }
    if (carry && b->used < PIECES)
        b->piece[b->used++] = (uint32_t)carry;
}

static void integer_times_ten_to(struct integer *b, unsigned power)
{
    for (; power >= 9; power -= 9)
        integer_times(b, 1000000000, 0);
    for (; power; power--)
        integer_times(b, 10, 0);
}

static unsigned integer_bits(const struct integer *b)
{
    return b->used ? 32 * b->used - (unsigned)__builtin_clz(b->piece[b->used - 1]) : 0;
}

static void integer_shift_up(struct integer *b, unsigned bits)
{
    unsigned pieces = bits / 32, used = b->used;
    uint32_t carry = 0;

    bits %= 32;
    if (!used || used + pieces + 1 > PIECES)
        return;
    if (bits)
        for (unsigned i = 0; i < used; i++) {
            uint32_t piece = b->piece[i];

            b->piece[i] = piece << bits | carry;
            carry = piece >> (32 - bits);
        }
    if (carry)
        b->piece[used++] = carry;
    for (unsigned i = used; i-- > 0;)
        b->piece[i + pieces] = b->piece[i];
    for (unsigned i = 0; i < pieces; i++)
        b->piece[i] = 0;
    b->used = used + pieces;
}

static void integer_halve(struct integer *b)
{
    uint32_t carry = 0;

    for (unsigned i = b->used; i-- > 0;) {
        uint32_t piece = b->piece[i];

        b->piece[i] = piece >> 1 | carry;
        carry = piece << 31;
    }
    if (b->used && !b->piece[b->used - 1])
        b->used--;
}

static int integer_compare(const struct integer *a, const struct integer *b)
{
    if (a->used != b->used)
        return a->used < b->used ? -1 : 1;
    for (unsigned i = a->used; i-- > 0;)
        if (a->piece[i] != b->piece[i])
            return a->piece[i] < b->piece[i] ? -1 : 1;
    return 0;
}

/* a + b in a */
static void integer_add(struct integer *a, const struct integer *b)
{
    uint64_t carry = 0;

    for (unsigned i = 0; i < a->used || i < b->used || carry; i++) {
        if (i == PIECES)
            return;
        carry += (uint64_t)(i < a->used ? a->piece[i] : 0) + (i < b->used ? b->piece[i] : 0);
        a->piece[i] = (uint32_t)carry;
        carry >>= 32;
        if (i >= a->used)
            a->used = i + 1;
    }
}

/* a - b in a, for an a that is b at the least */
static void integer_subtract(struct integer *a, const struct integer *b)
{
    uint64_t borrow = 0;

    for (unsigned i = 0; i < a->used; i++) {
        uint64_t piece = (uint64_t)a->piece[i] - (i < b->used ? b->piece[i] : 0) - borrow;

        a->piece[i] = (uint32_t)piece;
        borrow = piece >> 63;
    }
    while (a->used && !a->piece[a->used - 1])
        a->used--;
}

/* The float that the digits of a token spell: lisp_number_syntax (read.c)
 * has said that it is one, [sign] [digits] [. [digits]] [letter [sign]
 * digits], with the letter in upper case. S and F are for a single float,
 * D and L for a double one, and an E or no letter for the kind that USUAL
 * says, true for a double one: what *READ-DEFAULT-FLOAT-FORMAT* names
 * (issue #408). The float is the nearest one to the number that is written,
 * whatever the count of its digits: the digits are a whole number, which
 * is multiplied by a power of ten or divided by one, exactly, and the
 * first sixty-four bits of that go to pack with a mark for the rest. A
 * number can have any count of digits (issue #520). The first 768 that
 * count decide the float: the place between two double floats that is
 * the longest to write has 767 digits. A digit after those is a place
 * when it stands before the point, and a mark for the rest when it is
 * not zero. */
enum lisp_float_error lisp_float_read(const uint32_t *token, uint64_t length, int usual, int *wide, uint64_t *bits)
{
    enum { FAR = 400 }; /* as many places before the point, or after it, are outside both formats by a long way */
    enum { KEPT = 768 }; /* the digits that decide a float */
    struct parts p = { 0, 0, 0 };
    struct integer number, divisor;
    uint64_t i = 0;
    int digits = 0, after = 0, point = 0, power = 0, power_negative = 0, apart, places = 0, more = 0;

    *wide = usual;
    integer_set(&number, 0);
    if (i < length && (token[i] == '+' || token[i] == '-'))
        p.negative = token[i++] == '-';
    for (; i < length && ((token[i] >= '0' && token[i] <= '9') || token[i] == '.'); i++) {
        if (token[i] == '.') {
            point = 1;
            continue;
        }
        if (digits == KEPT) {
            more |= token[i] != '0';
            if (!point && places < 100000)
                places++;
            continue;
        }
        if (point && after < 100000)
            after++;
        if (digits || token[i] != '0') { /* the zeroes that a number begins with count for nothing */
            integer_times(&number, 10, token[i] - '0');
            digits++;
        }
    }
    if (i < length) {
        if (token[i] != 'E')
            *wide = token[i] == 'D' || token[i] == 'L';
        i++;
        if (i < length && (token[i] == '+' || token[i] == '-'))
            power_negative = token[i++] == '-';
        for (; i < length; i++)
            if (power < 100000) /* further than any float goes, and no more is asked of it */
                power = power * 10 + (int)(token[i] - '0');
    }
    power = (power_negative ? -power : power) - after + places;
    if (!digits || digits + power < -FAR) { /* zero: nothing but zeroes, or far less than half of the smallest */
        pack(*wide, p, bits);
        return LISP_FLOAT_FINE;
    }
    if (digits + power > FAR)
        return LISP_FLOAT_OVERFLOW;
    /* The number is `number` times ten to `power`, or divided by ten to minus `power`. Whichever of the
       two is the shorter is moved up, until the quotient of the two has sixty-three bits or sixty-four. */
    integer_set(&divisor, 1);
    if (power > 0)
        integer_times_ten_to(&number, (unsigned)power);
    else
        integer_times_ten_to(&divisor, (unsigned)-power);
    apart = 63 - ((int)integer_bits(&number) - (int)integer_bits(&divisor));
    if (apart > 0)
        integer_shift_up(&number, (unsigned)apart);
    else
        integer_shift_up(&divisor, (unsigned)-apart);
    p.exponent = -apart;
    integer_shift_up(&divisor, 63);
    for (unsigned bit = 64; bit-- > 0;) {
        if (integer_compare(&number, &divisor) >= 0) {
            integer_subtract(&number, &divisor);
            p.fraction |= 1ULL << bit;
        }
        if (bit)
            integer_halve(&divisor);
    }
    p.fraction |= number.used != 0 || more;
    return pack(*wide, p, bits) ? LISP_FLOAT_FINE : LISP_FLOAT_OVERFLOW;
}

/* The digits of a float that is not zero, the fewest that read back as the
 * same float, and of those the ones nearest to it: the number is 0.digits
 * times ten to the power that is returned. This is the algorithm of Burger
 * and Dybvig (Printing Floating-Point Numbers Quickly and Accurately,
 * 1996), the free-format one, with whole numbers of any length, which is
 * SBCL's too (%FLONUM-TO-DIGITS in its src/code/print.lisp), so the two
 * write the same digits. The float is rest / scale; `below` and `above`
 * are half the distance to the float before it and to the one after it,
 * in the same units, so every number between rest - below and rest +
 * above is read as this float, and the ends themselves are when the
 * fraction is even, which is where a tie goes.
 *
 * With `cut` the digits stop at a place, and the last of them is rounded
 * there: the place of ten to the power `position`, or, with `relative`,
 * after so many digits. That is the same algorithm with the two distances
 * no shorter than half a unit of that place, as SBCL has it in the same
 * function (its SCALE-P), which is what its FORMAT asks for ~F, ~E, ~G
 * and ~$; so that those write the same digits here, every step of it is
 * kept, where the place is worked out of a count of digits too. The
 * digits go to `digits`, which has room for `room` of them. */
unsigned lisp_float_digits(int wide, uint64_t bits, int cut, int position, int relative, char *digits, unsigned room,
                           int *power)
{
    const struct format *f = &formats[wide];
    uint64_t fraction = bits & ((1ULL << (f->digits - 1)) - 1), first = 1ULL << (f->digits - 1);
    int field = (int)(bits >> (f->digits - 1) & ((1ULL << (width_of(wide) - (unsigned)f->digits)) - 1));
    int exponent = f->least + (field ? field - 1 : 0), even, k = 0;
    struct integer rest, scale, below, above, sum;
    unsigned count = 0;

    if (field)
        fraction |= first;
    even = !(fraction & 1);
    integer_set(&rest, fraction);
    integer_set(&scale, 1);
    integer_set(&below, 1);
    integer_set(&above, 1);
    /* The float before a power of two is half as far away as the one after it, except at the lowest
       exponent, where the smaller floats begin, which lie as close as these. */
    if (fraction == first && exponent != f->least) {
        integer_shift_up(&rest, 2);
        integer_shift_up(&scale, 2);
        integer_shift_up(&above, 1);
    } else {
        integer_shift_up(&rest, 1);
        integer_shift_up(&scale, 1);
    }
    if (exponent >= 0) {
        integer_shift_up(&rest, (unsigned)exponent);
        integer_shift_up(&below, (unsigned)exponent);
        integer_shift_up(&above, (unsigned)exponent);
    } else
        integer_shift_up(&scale, (unsigned)-exponent);
    if (cut) {
        struct integer unit;

        if (relative) { /* so many digits: the place that they end at, which is worked out as SBCL does it,
                           one further down when the float rounded there would begin a place higher */
            struct integer left = rest, right = scale;
            int places = 0, apart;

            sum = rest;
            integer_add(&sum, &above);
            for (; integer_compare(&right, &sum) < 0; places++)
                integer_times(&right, 10, 0);
            apart = position - places;
            integer_shift_up(&left, 1);
            integer_shift_up(&right, 1);
            if (apart > 0) {
                integer_times_ten_to(&left, (unsigned)apart);
                integer_add(&left, &scale);
                integer_times_ten_to(&right, (unsigned)apart);
            } else {
                unit = scale;
                integer_times_ten_to(&unit, (unsigned)-apart);
                integer_add(&left, &unit);
            }
            position = integer_compare(&left, &right) < 0 ? places - position : places - position - 1;
        }
        /* Half a unit of the place, in the units of the rest: everything is doubled, and moved up by the
           powers of ten that the place lies below the point, so that it is a whole number. */
        unit = scale;
        if (position > 0)
            integer_times_ten_to(&unit, (unsigned)position);
        integer_shift_up(&rest, 1);
        integer_shift_up(&scale, 1);
        integer_shift_up(&below, 1);
        integer_shift_up(&above, 1);
        if (position < 0) {
            integer_times_ten_to(&rest, (unsigned)-position);
            integer_times_ten_to(&scale, (unsigned)-position);
            integer_times_ten_to(&below, (unsigned)-position);
            integer_times_ten_to(&above, (unsigned)-position);
        }
        if (integer_compare(&below, &unit) < 0)
            below = unit;
        if (integer_compare(&above, &unit) < 0)
            above = unit;
        even = 1;
    }
    /* The power of ten: the least for which the upper end is below 1, or is 1 and does not count. */
    for (;; k++) {
        int upper;

        sum = rest;
        integer_add(&sum, &above);
        upper = integer_compare(&sum, &scale);
        if (upper < 0 || (upper == 0 && !even))
            break;
        integer_times(&scale, 10, 0);
    }
    for (;; k--) {
        int upper;

        sum = rest;
        integer_add(&sum, &above);
        integer_times(&sum, 10, 0);
        upper = integer_compare(&sum, &scale);
        if (integer_compare(&rest, &below) <= 0 || !(upper < 0 || (upper == 0 && !even)))
            break;
        integer_times(&rest, 10, 0);
        integer_times(&below, 10, 0);
        integer_times(&above, 10, 0);
    }
    *power = k;
    for (;;) {
        int digit = 0, low, high;

        integer_times(&rest, 10, 0);
        integer_times(&below, 10, 0);
        integer_times(&above, 10, 0);
        for (; integer_compare(&rest, &scale) >= 0; digit++)
            integer_subtract(&rest, &scale);
        /* Would the digits so far, as they are, read as this float? And with the last of them one higher? */
        low = integer_compare(&rest, &below);
        low = low < 0 || (low == 0 && even);
        sum = rest;
        integer_add(&sum, &above);
        high = integer_compare(&sum, &scale);
        high = high > 0 || (high == 0 && even);
        if (low || high) {
            if (low && high) { /* both would: the nearer of the two */
                sum = rest;
                integer_shift_up(&sum, 1);
                high = integer_compare(&sum, &scale) >= 0;
            }
            digits[count++] = (char)('0' + digit + high);
            return count;
        }
        digits[count++] = (char)('0' + digit);
        if (count + 1 >= room) /* more than any float has, which never comes about */
            return count;
    }
}

static unsigned shortest(int wide, uint64_t bits, char *digits, int *power)
{
    return lisp_float_digits(wide, bits, 0, 0, 0, digits, 20, power);
}

/* A float as SBCL writes it, which reads back as the same float: 0.001,
 * 1234567.0 and whatever lies between them with every digit in its place,
 * and anything smaller or larger with one digit before the point and a
 * power of ten after an e, 1.0e-4 and 1.2345678e7. That is a float of the
 * kind that USUAL says, true for a double one, which is the kind that a
 * number without a letter is read as (*READ-DEFAULT-FLOAT-FORMAT*, issue
 * #408). A float of the other kind has its own letter there, a d or an f,
 * and d0 or f0 where the first has nothing. Returns how many characters
 * that is; the longest is a double float below a thousandth, 24 of them. */
unsigned lisp_float_text(int wide, uint64_t bits, int usual, char *text)
{
    char digits[20];
    unsigned count, length = 0;
    int power = 0, shown, plain;

    if (bits >> (width_of(wide) - 1) & 1)
        text[length++] = '-';
    if (!(bits << (65 - width_of(wide)))) {
        digits[0] = '0';
        count = 1;
        power = 1;
    } else
        count = shortest(wide, bits, digits, &power);
    plain = power > -3 && power < 8;
    if (plain && power <= 0) {
        text[length++] = '0';
        text[length++] = '.';
        for (int i = power; i < 0; i++)
            text[length++] = '0';
        for (unsigned i = 0; i < count; i++)
            text[length++] = digits[i];
    } else {
        unsigned before = plain ? (unsigned)power : 1;

        for (unsigned i = 0; i < before; i++)
            text[length++] = i < count ? digits[i] : '0';
        text[length++] = '.';
        for (unsigned i = before; i < count; i++)
            text[length++] = digits[i];
        if (count <= before)
            text[length++] = '0';
    }
    shown = plain ? 0 : power - 1;
    if (wide != usual || shown) {
        char number[8];
        unsigned n = 0, size = shown < 0 ? (unsigned)-shown : (unsigned)shown;

        text[length++] = wide == usual ? 'e' : wide ? 'd' : 'f';
        if (shown < 0)
            text[length++] = '-';
        do
            number[n++] = (char)('0' + size % 10);
        while (size /= 10);
        while (n--)
            text[length++] = number[n];
    }
    return length;
}

/* The functions whose answer is no fraction (Julio's issue #281): the
 * square root, e to a power, the logarithm, a power, and the sine, the
 * cosine and the tangent.
 *
 * SBCL takes all of them but the root from the C library of the computer
 * that it runs on, for a double float, and makes a single float a double
 * one first and the answer a single one after (its src/code/irrat.lisp).
 * Such a library gives the double float nearest to the true answer nearly
 * always, and now and then the one beside it; which libraries do so, and
 * for which numbers, differs. What is here gives the nearest one: the
 * answer is worked out to 192 bits, of which a double float keeps 53, so
 * the 139 that go say on which side of a float the answer lies, but for a
 * number in very many more than anyone will ever type. An answer for a
 * single float is then SBCL's wherever its library was within a few
 * hundred millionths of the last place of its double float, which they
 * are. The root is exact: a whole number's root, and whether anything was
 * left over.
 *
 * A number of 192 bits is a `struct great`: limbs * 2^exponent, the limbs a
 * whole number with its lowest sixty-four bits first and, unless it is
 * zero, the highest bit of the last limb set. A product and a quotient cut
 * off what lies below; nothing here rounds but pack. */
enum { LIMBS = 3, WIDTH = 64 * LIMBS };
struct great {
    int negative, exponent;
    uint64_t limb[LIMBS];
};

static const struct great LN2 = { 0, -192, { 0x40f343267298b62dULL, 0xc9e3b39803f2f6afULL, 0xb17217f7d1cf79abULL } };
static const struct great LOG2_E = { 0, -191, { 0xeb577aa8dd695a58ULL, 0xbe87fed0691d3e88ULL, 0xb8aa3b295c17f0bbULL } }; /* 1 / ln 2 */
static const struct great HALF_PI = { 0, -191, { 0x29024e088a67cc74ULL, 0xc4c6628b80dc1cd1ULL, 0xc90fdaa22168c234ULL } };
/* 2 / pi: the bits after its point, the first of them at the top of the
 * first word. A double float can be as large as 2^1024, and what is left
 * of it after the whole quarter turns is in the bits of 2 / pi that far
 * down and 384 further. */
static const uint64_t two_over_pi[22] = {
    0xa2f9836e4e441529ULL, 0xfc2757d1f534ddc0ULL, 0xdb6295993c439041ULL, 0xfe5163abdebbc561ULL,
    0xb7246e3a424dd2e0ULL, 0x06492eea09d1921cULL, 0xfe1deb1cb129a73eULL, 0xe88235f52ebb4484ULL,
    0xe99c7026b45f7e41ULL, 0x3991d639835339f4ULL, 0x9c845f8bbdf9283bULL, 0x1ff897ffde05980fULL,
    0xef2f118b5a0a6d1fULL, 0x6d367ecf27cb09b7ULL, 0x4f463f669e5fea2dULL, 0x7527bac7ebe5f17bULL,
    0x3d0739f78a5292eaULL, 0x6bfb5fb11f8d5d08ULL, 0x56033046fc7b6babULL, 0xf0cfbc209af4361dULL,
    0xa9e391615ee61b08ULL, 0x6599855f14a06840ULL,
};

static int great_zero(const struct great *b)
{
    return !b->limb[LIMBS - 1];
}

/* The limbs moved up until the highest bit is set. */
static void great_normalize(struct great *b)
{
    unsigned empty = 0, shift;

    while (empty < LIMBS && !b->limb[LIMBS - 1 - empty])
        empty++;
    if (empty == LIMBS) {
        b->negative = 0;
        b->exponent = 0;
        return;
    }
    if (empty) {
        for (unsigned i = LIMBS; i-- > 0;)
            b->limb[i] = i >= empty ? b->limb[i - empty] : 0;
        b->exponent -= 64 * (int)empty;
    }
    shift = (unsigned)__builtin_clzll(b->limb[LIMBS - 1]);
    if (shift) {
        for (unsigned i = LIMBS - 1; i > 0; i--)
            b->limb[i] = b->limb[i] << shift | b->limb[i - 1] >> (64 - shift);
        b->limb[0] <<= shift;
        b->exponent -= (int)shift;
    }
}

static struct great great_of_integer(uint64_t n, int negative)
{
    struct great b = { negative, 0, { n } };

    great_normalize(&b);
    return b;
}

static struct great great_of_parts(struct parts p)
{
    struct great b = { p.negative, p.exponent - 64 * (LIMBS - 1), { 0 } };

    b.limb[LIMBS - 1] = p.fraction;
    great_normalize(&b);
    return b;
}

static int limbs_compare(const uint64_t *a, const uint64_t *b)
{
    for (unsigned i = LIMBS; i-- > 0;)
        if (a[i] != b[i])
            return a[i] < b[i] ? -1 : 1;
    return 0;
}

static void limbs_down(uint64_t *limb, unsigned bits)
{
    unsigned whole = bits / 64;

    bits %= 64;
    for (unsigned i = 0; i < LIMBS; i++) {
        uint64_t low = i + whole < LIMBS ? limb[i + whole] >> bits : 0;
        uint64_t high = bits && i + whole + 1 < LIMBS ? limb[i + whole + 1] << (64 - bits) : 0;

        limb[i] = low | high;
    }
}

/* Doubled: says the bit that went off the top. */
static unsigned limbs_double(uint64_t *limb)
{
    unsigned carry = 0;

    for (unsigned i = 0; i < LIMBS; i++) {
        unsigned next = (unsigned)(limb[i] >> 63);

        limb[i] = limb[i] << 1 | carry;
        carry = next;
    }
    return carry;
}

static void limbs_subtract(uint64_t *a, const uint64_t *b)
{
    uint64_t borrow = 0;

    for (unsigned i = 0; i < LIMBS; i++) {
        uint64_t piece = a[i] - b[i] - borrow;

        borrow = a[i] < b[i] || (a[i] == b[i] && borrow);
        a[i] = piece;
    }
}

static struct great great_add(const struct great *a, const struct great *b)
{
    struct great x = *a, y = *b, z;
    uint64_t carry = 0;
    int apart;

    if (great_zero(a))
        return *b;
    if (great_zero(b))
        return *a;
    if (x.exponent < y.exponent || (x.exponent == y.exponent && limbs_compare(x.limb, y.limb) < 0)) {
        z = x;
        x = y;
        y = z;
    }
    /* x is the one further from zero. Both make room at the top for a bit that the sum may carry into. */
    apart = x.exponent - y.exponent;
    limbs_down(x.limb, 1);
    limbs_down(y.limb, apart < WIDTH ? (unsigned)apart + 1 : WIDTH);
    z.negative = x.negative;
    z.exponent = x.exponent + 1;
    if (x.negative == y.negative)
        for (unsigned i = 0; i < LIMBS; i++) {
            uint64_t piece = x.limb[i] + y.limb[i] + carry;

            carry = piece < x.limb[i] || (piece == x.limb[i] && carry);
            z.limb[i] = piece;
        }
    else {
        limbs_subtract(x.limb, y.limb);
        memcpy(z.limb, x.limb, sizeof z.limb);
    }
    great_normalize(&z);
    return z;
}

static struct great great_multiply(const struct great *a, const struct great *b)
{
    uint64_t product[2 * LIMBS] = { 0 };
    struct great z = { a->negative != b->negative, a->exponent + b->exponent + WIDTH, { 0 } };

    if (great_zero(a) || great_zero(b)) {
        great_normalize(&z);
        return z;
    }
    for (unsigned i = 0; i < LIMBS; i++) {
        uint64_t carry = 0;

        for (unsigned j = 0; j < LIMBS; j++) {
            uint64_t low, high = times(a->limb[i], b->limb[j], &low);

            low += carry;
            high += low < carry;
            product[i + j] += low;
            high += product[i + j] < low;
            carry = high;
        }
        product[i + LIMBS] = carry;
    }
    memcpy(z.limb, product + LIMBS, sizeof z.limb);
    great_normalize(&z);
    return z;
}

/* a / b, for a b that is not zero: long division, a bit at a time. */
static struct great great_divide(const struct great *a, const struct great *b)
{
    struct great z = { a->negative != b->negative, a->exponent - b->exponent - (WIDTH - 1), { 0 } };
    uint64_t rest[LIMBS];
    unsigned over = 0;

    if (great_zero(a)) {
        great_normalize(&z);
        return z;
    }
    memcpy(rest, a->limb, sizeof rest);
    if (limbs_compare(rest, b->limb) < 0) {
        over = limbs_double(rest);
        z.exponent--;
    }
    for (unsigned i = 0; i < WIDTH; i++) {
        limbs_double(z.limb);
        if (over || limbs_compare(rest, b->limb) >= 0) {
            limbs_subtract(rest, b->limb);
            z.limb[0] |= 1;
        }
        over = limbs_double(rest);
    }
    return z;
}

/* a / n, for an n of thirty-two bits that is not zero. */
static struct great great_divide_by(const struct great *a, uint32_t n)
{
    struct great z = *a;
    uint64_t rest = 0;

    for (unsigned i = LIMBS; i-- > 0;) {
        uint64_t high = rest << 32 | z.limb[i] >> 32, low;

        rest = high % n;
        low = rest << 32 | (uint32_t)z.limb[i];
        rest = low % n;
        z.limb[i] = high / n << 32 | low / n;
    }
    great_normalize(&z);
    return z;
}

/* Does a term still count in a sum? Not when it is nothing, or lies below the last bit of the sum. */
static int counts(const struct great *term, const struct great *sum)
{
    return !great_zero(term) && term->exponent > sum->exponent - WIDTH - 8;
}

/* The whole number nearest to a number that is below 2^62 either way. */
static int64_t great_nearest(const struct great *a)
{
    struct great half = great_of_integer(1, a->negative), sum;
    int whole;
    uint64_t n;

    half.exponent--;
    sum = great_add(a, &half);
    whole = sum.exponent + WIDTH; /* how many bits lie before the point */
    if (great_zero(&sum) || whole <= 0)
        return 0;
    n = sum.limb[LIMBS - 1] >> (64 - whole);
    return sum.negative ? -(int64_t)n : (int64_t)n;
}

/* The double float nearest to a number. A number that is all but one of 64
 * bits, for sixty bits below them, is taken for that one: 8 for a power
 * that came to 7.99999..., and the same for a tie, which only a number that
 * is exact can be. Says 0 when it is too large for the format. */
static int great_pack(const struct great *b, uint64_t *bits)
{
    struct parts p = { b->negative, b->exponent + 64 * (LIMBS - 1), b->limb[LIMBS - 1] };
    uint64_t below = b->limb[LIMBS - 2] >> 4;

    if (below == (1ULL << 60) - 1) {
        if (!++p.fraction) {
            p.fraction = 1ULL << 63;
            p.exponent++;
        }
    } else if (below)
        p.fraction |= 1;
    return pack(1, p, bits);
}

/* e to the power of x. Says 0 when the answer is too large for any float.
 * x is k * ln 2 and a rest of 0.35 at the most either way: the answer is
 * 2^k times the series 1 + rest + rest^2 / 2 + rest^3 / 6 ... */
static int great_exp(const struct great *to, struct great *result)
{
    struct great x = *to, one = great_of_integer(1, 0), turns, rest, term = one, sum = one;
    int64_t k;

    *result = one;
    if (great_zero(&x))
        return 1;
    if (x.exponent + WIDTH > 11) { /* 2048 or more either way: e to that is beyond every float, or below them all */
        if (!x.negative)
            return 0;
        result->exponent = -100000;
        return 1;
    }
    turns = great_multiply(&x, &LOG2_E);
    k = great_nearest(&turns);
    turns = great_of_integer(k < 0 ? (uint64_t)-k : (uint64_t)k, k >= 0); /* -k */
    turns = great_multiply(&turns, &LN2);
    rest = great_add(&x, &turns);
    for (uint32_t n = 1; n < 100; n++) {
        term = great_multiply(&term, &rest);
        term = great_divide_by(&term, n);
        if (!counts(&term, &sum))
            break;
        sum = great_add(&sum, &term);
    }
    sum.exponent += (int)k;
    *result = sum;
    return 1;
}

/* Twice the series z + z^3 / 3 + z^5 / 5 ..., for a z of a third at the
 * most either way: that is the natural logarithm of (1 + z) / (1 - z). */
static struct great logarithm_series(const struct great *z)
{
    struct great square = great_multiply(z, z), term = *z, sum = *z;

    for (uint32_t n = 3; n < 400; n += 2) {
        struct great part;

        term = great_multiply(&term, &square);
        part = great_divide_by(&term, n);
        if (!counts(&part, &sum))
            break;
        sum = great_add(&sum, &part);
    }
    if (!great_zero(&sum))
        sum.exponent++;
    return sum;
}

/* The natural logarithm of a number above zero, in two parts: so many
 * times ln 2, and a rest. The number is m * 2^e with m from the root of a
 * half to the root of 2, and ln m is the series above of
 * z = (m - 1) / (m + 1), which is 0.172 at the most. */
static void logarithm(const struct great *x, int *e, struct great *rest)
{
    struct great m = *x, one = great_of_integer(1, 0), less = great_of_integer(1, 1), z;

    *e = m.exponent + WIDTH;
    m.exponent = -WIDTH; /* m is from a half to 1 */
    m.negative = 0;      /* a float below zero stands for its size here: its power is worked out of that */
    if (m.limb[LIMBS - 1] < 0xb504f333f9de6484ULL) { /* below the root of a half */
        m.exponent++;
        --*e;
    }
    less = great_add(&m, &less);
    one = great_add(&m, &one);
    z = great_divide(&less, &one);
    *rest = logarithm_series(&z);
}

/* The 64 bits of a whole number of `count` words, lowest first, whose
 * highest is the bit `top`; below the number's last bit they are zeroes. */
static uint64_t bits_from(const uint64_t *word, unsigned count, int top)
{
    int low = top - 63;
    unsigned at, shift;
    uint64_t bits;

    if (low < 0)
        return low > -64 ? word[0] << -low : 0;
    at = (unsigned)low / 64;
    shift = (unsigned)low % 64;
    bits = word[at] >> shift;
    if (shift && at + 1 < count)
        bits |= word[at + 1] << (64 - shift);
    return bits;
}

/* A double float that is not negative as so many quarter turns, of which
 * the last two bits are returned, and what is left over, a quarter of pi
 * at the most either way. The float is M * 2^E, and it is so many quarter
 * turns as M * 2^E * 2 / pi says: of the bits of 2 / pi, those that are
 * worth four turns or more of a whole M count for nothing, and 384 after
 * them are multiplied with M. The whole turns are above the point of that
 * product; what is after it is the rest, as a part of a quarter turn. A
 * float can lie so near to a whole number of quarter turns that the first
 * sixty bits and more after the point are all zeroes, or all ones, which
 * is why so many are taken. This is Payne and Hanek's way (Radian
 * reduction for trigonometric functions, 1983). */
static unsigned quarter_turns(uint64_t bits, struct great *rest)
{
    enum { WINDOW = 6 };
    struct parts p = unpack(1, bits);
    uint64_t window[WINDOW], product[WINDOW + 1] = { 0 }, carry = 0;
    struct great part = { 0, 0, { 0 } };
    unsigned turns, first, point;
    int top, negative;

    if (bits < 0x3fe921fb54442d18ULL) { /* below a quarter of pi: no turn at all */
        *rest = great_of_parts(p);
        return 0;
    }
    first = p.exponent > 2 ? (unsigned)p.exponent - 2 : 0; /* how many bits of 2 / pi are passed over */
    for (unsigned i = 0; i < WINDOW; i++) {
        unsigned at = (first + 64 * i) / 64, shift = (first + 64 * i) % 64;

        window[WINDOW - 1 - i] = two_over_pi[at] << shift | (shift ? two_over_pi[at + 1] >> (64 - shift) : 0);
    }
    for (unsigned i = 0; i < WINDOW; i++) {
        uint64_t low, high = times(p.fraction, window[i], &low);

        low += carry;
        high += low < carry;
        product[i] = low;
        carry = high;
    }
    product[WINDOW] = carry;
    point = first + 64 * WINDOW - (unsigned)p.exponent; /* how many bits of the product lie after its point: 382 to 448 */
    turns = (unsigned)(bits_from(product, WINDOW + 1, (int)point + 1) >> 62);
    negative = (int)(bits_from(product, WINDOW + 1, (int)point - 1) >> 63); /* half a quarter turn or more: the next one, less the rest */
    for (unsigned i = 0; i <= WINDOW; i++) { /* what is after the point, */
        unsigned low = 64 * i;

        if (low >= point)
            product[i] = 0;
        else if (point - low < 64)
            product[i] &= (1ULL << (point - low)) - 1;
    }
    if (negative) { /* or what is missing to a whole one */
        unsigned borrow = 0;

        turns++;
        for (unsigned i = 0; i <= WINDOW; i++) {
            unsigned low = 64 * i;
            uint64_t one = low <= point && point - low < 64 ? 1ULL << (point - low) : 0, piece = one - product[i] - borrow;

            borrow = one < product[i] || (one == product[i] && borrow);
            product[i] = low <= point ? piece : 0;
        }
    }
    for (top = 64 * (WINDOW + 1) - 1; top >= 0 && !(product[top / 64] >> (top % 64) & 1); top--)
        ;
    if (top >= 0) {
        for (unsigned i = 0; i < LIMBS; i++)
            part.limb[LIMBS - 1 - i] = bits_from(product, WINDOW + 1, top - 64 * (int)i);
        part.exponent = top - (WIDTH - 1) - (int)point;
        part.negative = negative;
    }
    *rest = great_multiply(&part, &HALF_PI);
    return turns & 3;
}

/* The sine and the cosine of a number that is a quarter of pi at the most
 * either way: x - x^3 / 6 + x^5 / 120 ..., and 1 - x^2 / 2 + x^4 / 24 ... */
static void sine_and_cosine(const struct great *x, struct great *sine, struct great *cosine)
{
    struct great square = great_multiply(x, x), term = *x;

    *sine = *x;
    for (uint32_t n = 2; n < 200 && !great_zero(&term); n += 2) {
        term = great_multiply(&term, &square);
        term = great_divide_by(&term, n * (n + 1));
        term.negative = !term.negative;
        if (!counts(&term, sine))
            break;
        *sine = great_add(sine, &term);
    }
    term = *cosine = great_of_integer(1, 0);
    for (uint32_t n = 1; n < 200; n += 2) {
        term = great_multiply(&term, &square);
        term = great_divide_by(&term, n * (n + 1));
        term.negative = !term.negative;
        if (!counts(&term, cosine))
            break;
        *cosine = great_add(cosine, &term);
    }
}

/* The root of a double float that is not below zero, which is exact: the
 * float is a whole number of 128 bits times an even power of two, the
 * root of that number is found a bit at a time, the largest whose square
 * is no more, and pack rounds it. */
static uint64_t root(uint64_t bits)
{
    struct parts p = unpack(1, bits), q = { 0, 0, 0 };

    if (!p.fraction)
        return bits; /* either zero is its own root */
    if (p.exponent & 1) {
        p.fraction >>= 1;
        p.exponent++;
    }
    for (unsigned bit = 64; bit-- > 0;) {
        uint64_t low, with = q.fraction | 1ULL << bit, high = times(with, with, &low);

        if (high < p.fraction || (high == p.fraction && !low))
            q.fraction = with;
    }
    q.fraction |= 1; /* more may lie below: a root that is exact has no bit so far down, and no root lies halfway between two floats */
    q.exponent = (p.exponent - 64) / 2;
    pack(1, q, &bits);
    return bits;
}

static struct great arctangent(const struct great *z);

/* The root of a number above zero, cut off as a quotient is. The root of
 * its upper 128 bits is found a bit at a time, as the root of a float is:
 * sixty-four bits that are right. Each of two steps after that doubles
 * them: the mean of the guess and of the number divided by the guess. */
static struct great great_root(const struct great *a)
{
    struct great guess, quotient;
    uint64_t high = a->limb[LIMBS - 1], low = a->limb[LIMBS - 2], under, found = 0;
    int exponent = a->exponent + 64 * (LIMBS - 2);

    if (great_zero(a))
        return *a;
    if (exponent & 1) { /* the root is of a whole number times an even power of two */
        low = low >> 1 | high << 63;
        high >>= 1;
        exponent++;
    }
    for (unsigned bit = 64; bit-- > 0;) {
        uint64_t with = found | 1ULL << bit, over = times(with, with, &under);

        if (over < high || (over == high && under <= low))
            found = with;
    }
    guess = great_of_integer(found, 0);
    guess.exponent += exponent / 2;
    for (unsigned step = 0; step < 2; step++) {
        quotient = great_divide(a, &guess);
        guess = great_add(&guess, &quotient);
        guess.exponent--;
    }
    return guess;
}

/* The angle that the point (along, up) stands at, two numbers that are
 * not below zero and not both zero: from nothing to half of pi. The
 * smaller of the two is divided by the larger, so the arc tangent is of
 * a number from 0 to 1, and it is taken from half of pi when `up` was the
 * larger. */
static struct great angle_between(const struct great *up, const struct great *along)
{
    struct great less = *along, more, angle;

    if (great_zero(along))
        return HALF_PI;
    less.negative = 1;
    more = great_add(up, &less); /* above zero when `up` is the larger */
    if (more.negative || great_zero(&more)) {
        angle = great_divide(up, along);
        return arctangent(&angle);
    }
    angle = great_divide(along, up);
    angle = arctangent(&angle);
    angle.negative = 1;
    return great_add(&HALF_PI, &angle);
}

/* The natural logarithm of 1 + w for a w that is not below zero, which
 * keeps the digits of a w close to zero. Below 1 it is the series of
 * z = w / (2 + w), which is a third at the most; from 1 on it is the
 * logarithm of the sum. */
static struct great logarithm_of_one_and(const struct great *w)
{
    struct great one = great_of_integer(1, 0), two = great_of_integer(2, 0), z, value, rest;
    int e;

    if (great_zero(w))
        return *w;
    if (w->exponent + WIDTH <= 0) {
        two = great_add(w, &two);
        z = great_divide(w, &two);
        return logarithm_series(&z);
    }
    one = great_add(w, &one);
    logarithm(&one, &e, &rest);
    value = great_of_integer(e < 0 ? (uint64_t)-e : (uint64_t)e, e < 0);
    value = great_multiply(&value, &LN2);
    return great_add(&value, &rest);
}

/* The hyperbolic sine and cosine of a number that is not below zero: half
 * the difference and half the sum of e to that power and of 1 divided by
 * it. Says 0 when e to that power is too large for any float. Below a
 * quarter the difference would lose its upper bits, and the sine is its
 * series there: x + x^3 / 6 + x^5 / 120 ... */
static int hyperbolic(const struct great *x, struct great *sine, struct great *cosine)
{
    struct great one = great_of_integer(1, 0), up, down;

    if (!great_exp(x, &up))
        return 0;
    down = great_divide(&one, &up);
    *cosine = great_add(&up, &down);
    cosine->exponent--;
    if (great_zero(x) || x->exponent + WIDTH <= -2) {
        struct great square = great_multiply(x, x), term = *x;

        *sine = *x;
        for (uint32_t n = 2; n < 200; n += 2) {
            term = great_multiply(&term, &square);
            term = great_divide_by(&term, n * (n + 1));
            if (!counts(&term, sine))
                break;
            *sine = great_add(sine, &term);
        }
    } else {
        down.negative = 1;
        *sine = great_add(&up, &down);
        sine->exponent--;
    }
    return 1;
}

/* One of those functions of a double float, as the nearest double float.
 * The root and the two logarithms are of a float that is not below zero,
 * and the logarithm of 1 + x is of an x that is not below -1: whoever
 * calls has seen to that, and to the floats that the arcs and the
 * hyperbolic arcs are of (lisp.h). */
enum lisp_float_error lisp_float_function(enum lisp_float_function which, uint64_t a, uint64_t *result)
{
    const uint64_t unit = 0x3ff0000000000000ULL;
    uint64_t sign = a & 1ULL << 63, size = a ^ sign;
    struct great x = great_of_parts(unpack(1, a)), one = great_of_integer(1, 0), rest, sine, cosine, value, other;
    unsigned turns;
    int e;

    switch (which) {
    case LISP_FLOAT_ROOT:
        *result = root(a);
        return LISP_FLOAT_FINE;
    case LISP_FLOAT_ARCTANGENT:
        return lisp_float_arctangent(a, unit, result);
    case LISP_FLOAT_ARCSINE:
    case LISP_FLOAT_ARCCOSINE:
        /* The point whose angle is asked for is as far up as the sine and as far along as the cosine: one of
           the two is the number, and the other is the root of (1 - x)(1 + x), which is 1 - x^2 without the
           bits that the square of a float close to 1 has lost. */
        if (!size && which == LISP_FLOAT_ARCSINE) {
            *result = a; /* the arc sine of a zero is that zero */
            return LISP_FLOAT_FINE;
        }
        x.negative = 1;
        other = great_add(&one, &x);
        x.negative = 0;
        value = great_add(&one, &x);
        other = great_multiply(&other, &value);
        other = great_root(&other);
        if (which == LISP_FLOAT_ARCSINE) {
            value = angle_between(&x, &other);
            value.negative = sign != 0;
        } else {
            value = angle_between(&other, &x);
            if (sign) { /* left of the axis: what is missing to pi */
                struct great pi = HALF_PI;

                pi.exponent++;
                value.negative = 1;
                value = great_add(&pi, &value);
            }
        }
        break;
    case LISP_FLOAT_SINH:
    case LISP_FLOAT_COSH:
    case LISP_FLOAT_TANH:
        if (!size && which != LISP_FLOAT_COSH) {
            *result = a; /* the hyperbolic sine and tangent of a zero are that zero */
            return LISP_FLOAT_FINE;
        }
        x.negative = 0;
        if (!hyperbolic(&x, &sine, &cosine)) {
            if (which != LISP_FLOAT_TANH)
                return LISP_FLOAT_OVERFLOW;
            *result = sign | unit; /* so far out the tangent is 1 to the last bit, */
            return LISP_FLOAT_FINE;
        }
        value = which == LISP_FLOAT_SINH ? sine : which == LISP_FLOAT_COSH ? cosine : great_divide(&sine, &cosine);
        value.negative = which != LISP_FLOAT_COSH && sign;
        break;
    case LISP_FLOAT_ASINH:
        /* The logarithm of x + root(x^2 + 1), as that of 1 + w with w = x + x^2 / (1 + root(1 + x^2)), which
           keeps the digits of an x close to zero. */
        if (!size) {
            *result = a;
            return LISP_FLOAT_FINE;
        }
        x.negative = 0;
        value = great_multiply(&x, &x);
        other = great_add(&value, &one);
        other = great_root(&other);
        other = great_add(&other, &one);
        value = great_divide(&value, &other);
        value = great_add(&x, &value);
        value = logarithm_of_one_and(&value);
        value.negative = sign != 0;
        break;
    case LISP_FLOAT_ACOSH:
        /* The logarithm of x + root(x^2 - 1), as that of 1 + w with w = t + root(t (t + 2)) and t = x - 1,
           which keeps the digits of an x close to 1. */
        one.negative = 1;
        x = great_add(&x, &one);
        other = great_of_integer(2, 0);
        other = great_add(&x, &other);
        other = great_multiply(&x, &other);
        other = great_root(&other);
        value = great_add(&x, &other);
        value = logarithm_of_one_and(&value);
        break;
    case LISP_FLOAT_ATANH:
        /* Half the logarithm of (1 + x) / (1 - x): of an x up to a quarter either way the series that is that
           logarithm, and of any other the logarithm of the quotient. */
        if (!size) {
            *result = a;
            return LISP_FLOAT_FINE;
        }
        if (size == unit)
            return LISP_FLOAT_DIVISION_BY_ZERO; /* as the processor says it for SBCL: the answer would be endless */
        x.negative = 0;
        if (size <= 0x3fd0000000000000ULL)
            value = logarithm_series(&x);
        else {
            other = great_add(&one, &x);
            x.negative = 1;
            value = great_add(&one, &x);
            value = great_divide(&other, &value);
            logarithm(&value, &e, &rest);
            value = great_of_integer(e < 0 ? (uint64_t)-e : (uint64_t)e, e < 0);
            value = great_multiply(&value, &LN2);
            value = great_add(&value, &rest);
        }
        value.exponent--;
        value.negative = sign != 0;
        break;
    case LISP_FLOAT_EXP:
        if (!great_exp(&x, &value))
            return LISP_FLOAT_OVERFLOW;
        break;
    case LISP_FLOAT_LOG:
    case LISP_FLOAT_LOG2:
        if (!size)
            return LISP_FLOAT_DIVISION_BY_ZERO; /* as the processor says it for SBCL: the answer would be endlessly far below zero */
        logarithm(&x, &e, &rest);
        value = great_of_integer(e < 0 ? (uint64_t)-e : (uint64_t)e, e < 0);
        if (which == LISP_FLOAT_LOG)
            value = great_multiply(&value, &LN2);
        else
            rest = great_multiply(&rest, &LOG2_E);
        value = great_add(&value, &rest);
        break;
    case LISP_FLOAT_LOG1P:
        /* The natural logarithm of 1 + x, which keeps the digits of an x close to zero, where 1 + x as a float
           has lost them. Of an x above a half below zero and below 1 it is the series of z = x / (2 + x), which
           is a third at the most either way; of any other, 1 + x is exact in 192 bits, and its logarithm is
           worked out as any other. */
        if (!size) {
            *result = a; /* the logarithm of 1 and a zero more is that zero */
            return LISP_FLOAT_FINE;
        }
        if (a == 0xbff0000000000000ULL)
            return LISP_FLOAT_DIVISION_BY_ZERO; /* of -1: the logarithm of zero */
        if (size < 0x3fe0000000000000ULL || (!sign && size < 0x3ff0000000000000ULL)) {
            struct great two = great_of_integer(2, 0), z;

            two = great_add(&x, &two);
            z = great_divide(&x, &two);
            value = logarithm_series(&z);
        } else {
            other = great_add(&x, &one);
            logarithm(&other, &e, &rest);
            value = great_of_integer(e < 0 ? (uint64_t)-e : (uint64_t)e, e < 0);
            value = great_multiply(&value, &LN2);
            value = great_add(&value, &rest);
        }
        break;
    default:
        if (!size) { /* the sine and the tangent of a zero are that zero */
            *result = which == LISP_FLOAT_COSINE ? 0x3ff0000000000000ULL : a;
            return LISP_FLOAT_FINE;
        }
        turns = quarter_turns(size, &rest);
        sine_and_cosine(&rest, &sine, &cosine);
        if (which == LISP_FLOAT_COSINE) {
            value = turns & 1 ? sine : cosine;
            value.negative ^= turns == 1 || turns == 2;
        } else {
            struct great over = turns & 1 ? cosine : sine, under = turns & 1 ? sine : cosine;

            over.negative ^= (turns >> 1 & 1) ^ (sign != 0);
            under.negative ^= turns == 1 || turns == 2;
            value = which == LISP_FLOAT_SINE ? over : great_divide(&over, &under);
        }
    }
    return great_pack(&value, result) ? LISP_FLOAT_FINE : LISP_FLOAT_OVERFLOW;
}

/* The arc tangent of a number from 0 to 1. Of a z of 53/128 at the most
 * it is the series z - z^3 / 3 + z^5 / 5 ..., and a larger one is brought
 * there first: the arc tangent of z is a quarter of pi less that of
 * (1 - z) / (1 + z), which is 0.4144 at the most. */
static struct great arctangent(const struct great *z)
{
    struct great x = *z, one = great_of_integer(1, 0), limit = great_of_integer(53, 1), over, under, square, term, sum;
    int folded;

    limit.exponent -= 7;
    limit = great_add(&x, &limit);
    folded = !limit.negative && !great_zero(&limit);
    if (folded) {
        over = x;
        over.negative = 1;
        over = great_add(&one, &over);
        under = great_add(&one, &x);
        x = great_divide(&over, &under);
    }
    square = great_multiply(&x, &x);
    term = sum = x;
    for (uint32_t n = 3; n < 400; n += 2) {
        struct great part;

        term = great_multiply(&term, &square);
        part = great_divide_by(&term, n);
        part.negative = n >> 1 & 1; /* the third power is taken away, the fifth is added */
        if (!counts(&part, &sum))
            break;
        sum = great_add(&sum, &part);
    }
    if (folded) {
        struct great quarter = HALF_PI;

        quarter.exponent--;
        sum.negative = !sum.negative;
        sum = great_add(&quarter, &sum);
    }
    return sum;
}

/* The angle that the point (x, y) stands at, seen from where the two axes
 * cross and counted from the x axis: the nearest double float to it,
 * between pi below zero and pi above, as `atan2` of C has it and SBCL has
 * it from there for ATAN, for PHASE and for the logarithm of a complex
 * number. Of a y that is a zero it is that zero when x is not negative,
 * and pi with the sign of y when it is; of an x that is a zero it is half
 * of pi with the sign of y. Any other is the angle between the two sizes
 * (angle_between, above), taken from pi when x is below zero. */
enum lisp_float_error lisp_float_arctangent(uint64_t y, uint64_t x, uint64_t *result)
{
    struct parts py = unpack(1, y), px = unpack(1, x);
    struct great up = great_of_parts(py), along = great_of_parts(px), half = HALF_PI, pi = HALF_PI, angle;

    pi.exponent++;
    if (!py.fraction) {
        if (!px.negative) {
            *result = y;
            return LISP_FLOAT_FINE;
        }
        angle = pi;
    } else if (!px.fraction)
        angle = half;
    else {
        up.negative = 0;
        along.negative = 0;
        angle = angle_between(&up, &along);
        if (px.negative) {
            angle.negative = !angle.negative;
            angle = great_add(&pi, &angle);
        }
    }
    angle.negative = py.negative;
    return great_pack(&angle, result) ? LISP_FLOAT_FINE : LISP_FLOAT_OVERFLOW;
}

/* The root of x * x + y * y, two double floats, as the nearest double
 * float: how far the point (x, y) is from where the axes cross, which is
 * the size of a complex number. The two squares are exact in 192 bits, and
 * so is their sum unless one is so much the smaller that it cannot change
 * the answer. The root is that of the sum's upper 128 bits, found a bit at
 * a time as the root of a float is, with a bit set below it when anything
 * was left over. */
enum lisp_float_error lisp_float_hypotenuse(uint64_t x, uint64_t y, uint64_t *result)
{
    struct great a = great_of_parts(unpack(1, x)), b = great_of_parts(unpack(1, y)), sum;
    struct parts q = { 0, 0, 0 };
    uint64_t high, low, under;
    int exponent, left; /* is anything of the sum below its upper 128 bits? */

    a = great_multiply(&a, &a);
    b = great_multiply(&b, &b);
    sum = great_add(&a, &b);
    if (great_zero(&sum)) {
        *result = 0;
        return LISP_FLOAT_FINE;
    }
    high = sum.limb[2];
    low = sum.limb[1];
    left = sum.limb[0] != 0;
    exponent = sum.exponent + 64;
    if (exponent & 1) { /* the root is of a whole number times an even power of two */
        left |= (int)(low & 1);
        low = low >> 1 | high << 63;
        high >>= 1;
        exponent++;
    }
    for (unsigned bit = 64; bit-- > 0;) {
        uint64_t with = q.fraction | 1ULL << bit, over = times(with, with, &under);

        if (over < high || (over == high && under <= low))
            q.fraction = with;
    }
    if (times(q.fraction, q.fraction, &under) != high || under != low || left)
        q.fraction |= 1;
    q.exponent = exponent / 2;
    return pack(1, q, result) ? LISP_FLOAT_FINE : LISP_FLOAT_OVERFLOW;
}

/* Is a number that was taken apart a whole number, and an odd one? */
static int odd(struct parts p)
{
    return p.fraction && p.exponent <= 0 && p.exponent >= -63 && (p.fraction >> -p.exponent & 1);
}

/* x to the power y, two double floats, as the nearest double float: e to
 * the power y * ln x, and what the C library's `pow` says where there is
 * no logarithm. Anything to the power zero is 1. Zero to a power above
 * zero is zero, and to one below it a division by zero. A number below
 * zero has a power only when y is a whole number, which whoever calls has
 * seen to: the power of the number without its sign, and below zero when y
 * is odd. */
enum lisp_float_error lisp_float_power(uint64_t x, uint64_t y, uint64_t *result)
{
    struct parts px = unpack(1, x), py = unpack(1, y);
    struct great rest, value, power = great_of_parts(py), size = great_of_parts(px);
    int e, negative = px.negative && odd(py);

    if (!py.fraction) {
        *result = 0x3ff0000000000000ULL;
        return LISP_FLOAT_FINE;
    }
    if (!px.fraction) {
        *result = (uint64_t)negative << 63;
        return py.negative ? LISP_FLOAT_DIVISION_BY_ZERO : LISP_FLOAT_FINE;
    }
    logarithm(&size, &e, &rest);
    value = great_of_integer(e < 0 ? (uint64_t)-e : (uint64_t)e, e < 0);
    value = great_multiply(&value, &LN2);
    value = great_add(&value, &rest);
    value = great_multiply(&value, &power);
    if (!great_exp(&value, &value))
        return LISP_FLOAT_OVERFLOW;
    value.negative = negative;
    return great_pack(&value, result) ? LISP_FLOAT_FINE : LISP_FLOAT_OVERFLOW;
}
