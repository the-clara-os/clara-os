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
 * or the next one toward zero, which is a float of its kind exactly. Of a
 * zero, and of what comes to nothing, it is the zero that is not negative. */
uint64_t lisp_float_whole(int wide, uint64_t a, enum lisp_rounding how)
{
    struct parts p = unpack(wide, a);
    uint64_t bits;

    if (!p.fraction)
        return 0;
    if (p.exponent >= 0)
        return a; /* 2^63 or more: nothing follows the point of a number that large */
    if (p.exponent < -63)
        p.fraction = how == LISP_ROUND_DOWN && p.negative; /* less than 1 */
    else {
        int more = how == LISP_ROUND_DOWN && p.negative && (p.fraction & ((1ULL << -p.exponent) - 1));

        p.fraction = (p.fraction >> -p.exponent) + (uint64_t)more;
    }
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
 * made here is a divisor of the reader's: ten to the power 655, for a
 * token of 255 digits that begins four hundred places after the point,
 * moved up by 63 bits, which is 2,239 bits. The writer's are half that. */
enum { PIECES = 80 };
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
 * digits], with the letter in upper case. E, S and F are for a single
 * float, as no letter is, D and L for a double one, which is how SBCL
 * reads them. The float is the nearest one to the number that is written,
 * whatever the count of its digits: the digits are a whole number, which
 * is multiplied by a power of ten or divided by one, exactly, and the
 * first sixty-four bits of that go to pack with a mark for the rest. */
enum lisp_float_error lisp_float_read(const uint32_t *token, uint64_t length, int *wide, uint64_t *bits)
{
    enum { FAR = 400 }; /* as many places before the point, or after it, are outside both formats by a long way */
    struct parts p = { 0, 0, 0 };
    struct integer number, divisor;
    uint64_t i = 0;
    int digits = 0, after = 0, point = 0, power = 0, power_negative = 0, apart;

    *wide = 0;
    integer_set(&number, 0);
    if (i < length && (token[i] == '+' || token[i] == '-'))
        p.negative = token[i++] == '-';
    for (; i < length && ((token[i] >= '0' && token[i] <= '9') || token[i] == '.'); i++) {
        if (token[i] == '.') {
            point = 1;
            continue;
        }
        after += point;
        if (digits || token[i] != '0') { /* the zeroes that a number begins with count for nothing */
            integer_times(&number, 10, token[i] - '0');
            digits++;
        }
    }
    if (i < length) {
        *wide = token[i] == 'D' || token[i] == 'L';
        i++;
        if (i < length && (token[i] == '+' || token[i] == '-'))
            power_negative = token[i++] == '-';
        for (; i < length; i++)
            if (power < 100000) /* further than any float goes, and no more is asked of it */
                power = power * 10 + (int)(token[i] - '0');
    }
    power = (power_negative ? -power : power) - after;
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
    p.fraction |= number.used != 0;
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
 * fraction is even, which is where a tie goes. */
static unsigned shortest(int wide, uint64_t bits, char *digits, int *power)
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
    }
}

/* A float as SBCL writes it, which reads back as the same float: 0.001,
 * 1234567.0 and whatever lies between them with every digit in its place,
 * and anything smaller or larger with one digit before the point and a
 * power of ten after an e, 1.0e-4 and 1.2345678e7. A double float has a d
 * there, and d0 where a single one has nothing, since a number without a
 * letter is read as a single one. Returns how many characters that is; the
 * longest is a double float below a thousandth, 24 of them. */
unsigned lisp_float_text(int wide, uint64_t bits, char *text)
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
    if (wide || shown) {
        char number[8];
        unsigned n = 0, size = shown < 0 ? (unsigned)-shown : (unsigned)shown;

        text[length++] = wide ? 'd' : 'e';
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
