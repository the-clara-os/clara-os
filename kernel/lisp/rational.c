/* Ratios (Julio's issue #282).
 *
 * A rational number is an integer or a ratio. A ratio is an object in the
 * heap that holds two integers of any length (integer.c), a numerator and
 * a denominator, and it has one form only, as an integer has: the two have
 * no divisor in common, the denominator is 2 or more, and the sign is the
 * numerator's. What comes out with 1 under the line is the integer, and no
 * ratio. So two rationals are the same number exactly when they are EQL:
 * the same integer, or two ratios of the same numerator and denominator.
 *
 * Every function here takes rationals of either kind, which the caller has
 * seen to be rationals, and gives the rational that the sum comes to. The
 * sums are those of school: a common denominator for a sum, tops and
 * bottoms multiplied for a product. The greatest common divisor is taken
 * out before the product is made, where that keeps the numbers short
 * (Knuth, The Art of Computer Programming, volume 2, 4.5.1).
 *
 * What a sum needs on the way is made in the heap and is garbage when the
 * sum is done: making an object never collects, so nothing here has to
 * hold on to anything. After failing, a function here returns NIL, which
 * no number is, and the error is under way. The integers of integer.c take
 * no NIL, so each step here looks at what the step before it gave. */
#include "lisp.h"

#define NIL  LISP_NIL
#define ZERO lisp_fixnum(0) /* no integer has two forms: these two words are every zero and every one */
#define ONE  lisp_fixnum(1)

/* What stands over the line of a rational and what stands under it: an
 * integer is itself over 1. */
static lisp over(lisp x)
{
    return lisp_is(x, LISP_RATIO) ? lisp_as_ratio(x)->numerator : x;
}

static lisp under(lisp x)
{
    return lisp_is(x, LISP_RATIO) ? lisp_as_ratio(x)->denominator : ONE;
}

/* The sums of integer.c for integers that may be NIL, which a step before
 * left after failing: NIL then, and nothing is looked at. */
static lisp plus(lisp a, lisp b)
{
    return a == NIL || b == NIL ? NIL : lisp_integer_add(a, b);
}

static lisp minus(lisp a, lisp b)
{
    return a == NIL || b == NIL ? NIL : lisp_integer_subtract(a, b);
}

static lisp times(lisp a, lisp b)
{
    return a == NIL || b == NIL ? NIL : lisp_integer_multiply(a, b);
}

static lisp common(lisp a, lisp b)
{
    return a == NIL || b == NIL ? NIL : lisp_integer_gcd(a, b);
}

/* a divided by b, which divides it: by 1 it is a itself, and nothing is made. */
static lisp shared(lisp a, lisp b)
{
    lisp quotient;

    if (a == NIL || b == NIL)
        return NIL;
    if (b == ONE)
        return a;
    return lisp_integer_divide(a, b, 0, &quotient, NULL) ? quotient : NIL;
}

/* The rational of two integers that have no divisor in common, the lower
 * one above zero: the upper one itself when the lower is 1. */
static lisp made(lisp numerator, lisp denominator)
{
    struct lisp_ratio *r;

    if (numerator == NIL || denominator == NIL)
        return NIL;
    if (denominator == ONE)
        return numerator;
    r = lisp_alloc(LISP_RATIO, 0);
    r->numerator = numerator;
    r->denominator = denominator;
    return (lisp)(uintptr_t)r | LISP_TAG_OBJECT;
}

/* One integer over another that is not zero, as the rational that it is:
 * what divides both is taken out, and the sign goes to the top. */
lisp lisp_rational(lisp numerator, lisp denominator)
{
    lisp divisor;

    if (numerator == NIL || denominator == NIL)
        return NIL;
    if (lisp_integer_sign(denominator) < 0) {
        numerator = lisp_integer_negate(numerator);
        denominator = lisp_integer_negate(denominator);
    }
    divisor = common(numerator, denominator);
    return made(shared(numerator, divisor), shared(denominator, divisor));
}

/* a + b, or a - b with `less`. With g the greatest divisor that the two
 * denominators share, the sum's top is n1 * (d2 / g) + n2 * (d1 / g), and
 * all that this can still share with the bottom divides g. */
static lisp sum(lisp a, lisp b, int less)
{
    lisp n1 = over(a), d1 = under(a), n2 = over(b), d2 = under(b), g, top, rest;

    if (d1 == ONE && d2 == ONE)
        return less ? lisp_integer_subtract(n1, n2) : lisp_integer_add(n1, n2);
    g = lisp_integer_gcd(d1, d2);
    d1 = shared(d1, g);
    n1 = times(n1, shared(d2, g));
    n2 = times(n2, d1);
    top = less ? minus(n1, n2) : plus(n1, n2);
    if (top == NIL || top == ZERO)
        return top;
    rest = g == ONE ? ONE : common(top, g);
    return made(shared(top, rest), times(d1, shared(d2, rest)));
}

lisp lisp_rational_add(lisp a, lisp b)
{
    return sum(a, b, 0);
}

lisp lisp_rational_subtract(lisp a, lisp b)
{
    return sum(a, b, 1);
}

/* n1/d1 times n2/d2, each of the two in lowest terms with its lower part
 * above zero: what the top of the one shares with the bottom of the other
 * is taken out first, and what is left shares nothing. */
static lisp product(lisp n1, lisp d1, lisp n2, lisp d2)
{
    lisp g1, g2;

    if (n1 == ZERO || n2 == ZERO)
        return ZERO;
    g1 = lisp_integer_gcd(n1, d2);
    g2 = lisp_integer_gcd(n2, d1);
    return made(times(shared(n1, g1), shared(n2, g2)), times(shared(d1, g2), shared(d2, g1)));
}

lisp lisp_rational_multiply(lisp a, lisp b)
{
    if (lisp_is_integer(a) && lisp_is_integer(b))
        return lisp_integer_multiply(a, b);
    return product(over(a), under(a), over(b), under(b));
}

/* a / b: a times b turned over, with the sign of b at the top. A division
 * by zero is the error that it is among integers. */
lisp lisp_rational_divide(lisp a, lisp b)
{
    lisp n = over(b), d = under(b);
    int sign = lisp_integer_sign(n);

    if (!sign)
        return lisp_fail_as("DIVISION-BY-ZERO", NULL, 0, "division by zero");
    if (sign < 0) {
        n = lisp_integer_negate(n);
        d = lisp_integer_negate(d);
        if (n == NIL || d == NIL)
            return NIL;
    }
    return product(over(a), under(a), d, n);
}

/* How a is to b: below zero when it is the smaller, zero when they are the
 * same number, above when it is the larger. Two ratios are held against
 * each other as the products that they are over one denominator, which
 * are made in the heap: after failing this says 0, and the error is under
 * way. */
int lisp_rational_compare(lisp a, lisp b)
{
    lisp n1 = over(a), d1 = under(a), n2 = over(b), d2 = under(b);
    int s1 = lisp_integer_sign(n1), s2 = lisp_integer_sign(n2);

    if (s1 != s2)
        return s1 < s2 ? -1 : 1;
    if (!lisp_eql(d1, d2)) {
        n1 = lisp_integer_multiply(n1, d2);
        n2 = lisp_integer_multiply(n2, d1);
        if (n1 == NIL || n2 == NIL)
            return 0;
    }
    return lisp_integer_compare(n1, n2);
}

/* a divided by b, for FLOOR and TRUNCATE: the quotient is an integer,
 * toward zero or with `down` toward the smaller, and what is left over is
 * a less the quotient times b, a rational. Over the one denominator
 * d1 * d2 the two are n1 * d2 and n2 * d1, whose division gives the
 * quotient and the top of what is left. Either may be NULL. Says 0 after
 * failing, which a division by zero does. */
int lisp_rational_divide_whole(lisp a, lisp b, int down, lisp *quotient, lisp *remainder)
{
    lisp d1 = under(a), d2 = under(b), top = times(over(a), d2), bottom = times(over(b), d1), left;

    if (top == NIL || bottom == NIL || !lisp_integer_divide(top, bottom, down, quotient, &left))
        return 0;
    if (remainder)
        *remainder = lisp_rational(left, times(d1, d2));
    return !remainder || *remainder != NIL;
}

/* The float of that kind which is nearest to a ratio. The top is moved up,
 * or the bottom, until the one divided by the other has 63 bits or 64:
 * those go to float.c, which rounds them, with a mark in the lowest when
 * the division left anything over. Says 0 when the ratio is too large for
 * the kind, and after failing; one too small for the kind is the nearest
 * float all the same, zero in the end. */
int lisp_ratio_float(int wide, lisp a, uint64_t *bits)
{
    lisp top = over(a), bottom = under(a), quotient, left;
    int negative = lisp_integer_sign(top) < 0;
    uint64_t fraction;
    int64_t up;

    if (negative)
        top = lisp_integer_negate(top);
    if (top == NIL)
        return 0;
    up = 63 + (int64_t)lisp_integer_length(bottom) - (int64_t)lisp_integer_length(top);
    if (up < -1200) /* 2 to the power 1262 at the least */
        return 0;
    if (up > 1300) { /* less than 2 to the power -1236: below half of the smallest float of either kind */
        *bits = (uint64_t)negative << (wide ? 63 : 31);
        return 1;
    }
    if (up >= 0)
        top = lisp_integer_shift(top, up);
    else
        bottom = lisp_integer_shift(bottom, -up);
    if (top == NIL || bottom == NIL || !lisp_integer_divide(top, bottom, 0, &quotient, &left))
        return 0;
    lisp_integer_word(quotient, &fraction);
    return lisp_float_pack(wide, negative, fraction | (uint64_t)(left != ZERO), (int)-up, bits);
}

/* The double float that is the same number as a ratio, when there is one:
 * the bottom is a power of two then, no higher than the smallest float's,
 * and the top has no more bits than a float's fraction. Says 0 when there
 * is none. Nothing is made in the heap for this, and so nothing fails: a
 * hash table asks it in the middle of its own work (builtin.c). */
int lisp_ratio_double(lisp a, uint64_t *bits)
{
    lisp top = over(a), bottom = under(a);
    uint64_t twos = lisp_integer_twos(bottom), size;
    int negative = lisp_integer_sign(top) < 0;

    if (twos + 1 != lisp_integer_length(bottom) || twos > 1074 || !lisp_integer_word(top, &size))
        return 0;
    if (negative)
        size = -size;
    return !(size >> 53) && lisp_float_pack(1, negative, size, -(int)twos, bits);
}

/* RATIONAL: the rational that a float is, exactly. A float is a fraction
 * of 64 bits times a power of two (float.c): an integer when the power is
 * not below zero, and otherwise the fraction over a power of two, less
 * the twos that the two share. */
lisp lisp_rational_of_float(int wide, uint64_t bits)
{
    uint64_t fraction;
    int negative, exponent;
    lisp top;

    lisp_float_unpack(wide, bits, &negative, &fraction, &exponent);
    if (!fraction)
        return ZERO;
    if (exponent < 0) {
        int twos = __builtin_ctzll(fraction); /* 63 at the most: the highest bit of the fraction is set */

        if (twos > -exponent)
            twos = -exponent;
        fraction >>= twos;
        exponent += twos;
    }
    top = lisp_integer_unsigned(fraction);
    if (top != NIL && negative)
        top = lisp_integer_negate(top);
    if (top == NIL)
        return NIL;
    return exponent >= 0 ? lisp_integer_shift(top, exponent) : made(top, lisp_integer_shift(ONE, -exponent));
}

/* RATIONALIZE: the rational with the smallest denominator among those
 * that a float stands for, which are the numbers nearer to it than to the
 * float on either side. SBCL's steps (RATIONALIZE in its
 * src/code/target-float.lisp), so that the answers are its answers. The
 * float is m * 2^e, with m an integer of as many bits as the kind has: a
 * float smaller than the usual ones has fewer bits of its own, and SBCL
 * takes it as if it had them all. The numbers around it lie from
 * (2m - 1) / 2^(1 - e) to (2m + 1) / 2^(1 - e). The first whole number
 * that is not below the low end is the answer when it is below the high
 * end. When it is not, the whole number k before it is the next term of a
 * continued fraction, and the search goes on between 1 / (high - k) and
 * 1 / (low - k). The answer is put together of the terms: p and q are its
 * top and bottom so far. */
lisp lisp_rational_simplest(int wide, uint64_t bits)
{
    uint64_t fraction;
    int negative, exponent, digits = wide ? 53 : 24;
    lisp m, two, low, high, first, k, p0 = ZERO, q0 = ONE, p1 = ONE, q1 = ZERO, p2, q2;

    lisp_float_unpack(wide, bits, &negative, &fraction, &exponent);
    fraction >>= 64 - digits;
    exponent += 64 - digits;
    if (!fraction || exponent >= 0)
        return lisp_rational_of_float(wide, bits);
    two = lisp_integer_shift(ONE, 1 - exponent);
    m = lisp_integer_unsigned(fraction << 1); /* 54 bits at the most: a fixnum */
    low = made(minus(m, ONE), two);
    high = made(plus(m, ONE), two);
    for (;;) {
        lisp left;

        if (low == NIL || high == NIL || !lisp_integer_divide(over(low), under(low), 1, &first, &left))
            return NIL;
        if (left != ZERO)
            first = lisp_integer_add(first, ONE);
        left = times(first, under(high)); /* is it below the high end? As a product, which says so when it fails */
        if (left == NIL)
            return NIL;
        if (lisp_integer_compare(left, over(high)) < 0)
            break;
        k = lisp_integer_subtract(first, ONE);
        p2 = plus(times(k, p1), p0);
        q2 = plus(times(k, q1), q0);
        if (k == NIL || p2 == NIL || q2 == NIL)
            return NIL;
        left = lisp_rational_subtract(high, k);
        high = lisp_rational_subtract(low, k);
        if (left == NIL || high == NIL)
            return NIL;
        low = lisp_rational_divide(ONE, left);
        high = lisp_rational_divide(ONE, high);
        p0 = p1;
        q0 = q1;
        p1 = p2;
        q1 = q2;
    }
    p2 = plus(times(first, p1), p0);
    q2 = plus(times(first, q1), q0);
    if (p2 != NIL && negative)
        p2 = lisp_integer_negate(p2);
    return made(p2, q2);
}

/* A number for a hash table to find a ratio by: the same for two that are
 * the same ratio. */
uint64_t lisp_ratio_hash(lisp a)
{
    return (lisp_integer_hash(over(a)) ^ 0x9e3779b97f4a7c15ULL) * 0x100000001b3ULL ^ lisp_integer_hash(under(a));
}

/* Are two ratios the same number? */
int lisp_ratio_same(lisp a, lisp b)
{
    return lisp_eql(over(a), over(b)) && lisp_eql(under(a), under(b));
}
