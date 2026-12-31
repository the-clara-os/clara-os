/* Integers of any length.
 *
 * An integer that fits in 63 bits is a fixnum, a word by itself (lisp.h).
 * Any other is an object in the heap, a bignum: its size as pieces of
 * thirty-two bits, the lowest first, and its sign in the header beside the
 * count of them. No integer has two forms. What fits a fixnum is one, and
 * the highest piece of a bignum is not zero: so two integers are the same
 * number exactly when they are the same word, or two bignums of the same
 * sign and the same pieces, which is what EQL looks at.
 *
 * Every function here takes integers of either kind, which the caller has
 * seen to be integers, and gives back the integer that the sum comes to, a
 * fixnum where it is one. The sums are those of school, a piece at a time
 * with the carry in a word of 64 bits. A product costs as much as the
 * lengths of the two multiplied, and so does a division: right for numbers
 * of a few words, and slow for numbers of ten thousand digits.
 *
 * A result is made in the heap as long as it can come out, and is cut to
 * what it came to (lisp_shorten, heap.c). What a sum needs on the way is
 * made there too and is garbage when the sum is done: making an object
 * never collects, so nothing here has to hold on to anything. An integer
 * that the heap has no room for is the error that any object too large is.
 * After failing, a function here returns NIL, which no integer is, and the
 * error is under way.
 *
 * A sum on integers of a hundred thousand digits takes seconds, and one on
 * a million of them minutes (Julio's issue #518). The loops that take that
 * long look up once for every row of pieces: has Ctrl-C been typed where
 * the thread reads, or has the thread been told to stop (given_up)? For a
 * stop, the sum gives up, as it does when the heap is full, and what it
 * made so far is garbage. For Ctrl-C, the keyboard interrupt calls Lisp and
 * the debugger offers CONTINUE to go on from the row (lisp_break_point,
 * eval.c; issue #742). That is safe because the long product
 * (lisp_integer_multiply) and the long division (lisp_integer_divide) put
 * their integers and their result on the value stack first, where the
 * collector finds them: a collection during that call frees none of them,
 * and no object ever moves, so the pieces that the sum reads stay where
 * they are. The other threads have their turn there all the same, when a
 * tick has gone by and one of them waits (issue #533); no collection runs
 * in them while a sum is away (lisp_heap_hold, heap.c), and whichever of
 * them has made so much that a collection cannot wait waits until the sum
 * has the runtime back. It waits at a safe point and holds everything on
 * the value stack, so a Ctrl-C there offers CONTINUE too (issue #753). So
 * nothing that a sum reads may be something that another thread can change:
 * an integer never changes, and what the sum makes for itself nobody else
 * has seen.
 *
 * The digits of an integer look up before they make room as well. The
 * printer comes to every integer of a list, and to each of them twice,
 * also after one of them has given up, and nothing is collected before the
 * printer is done. A thread on its way out gives up every sum that it
 * comes to (lisp_break_point), and so it makes nothing there: a list of a
 * hundred long integers left hundreds of megabytes otherwise. */
#include "lisp.h"

#define NIL LISP_NIL

/* Between two rows of a long sum: 1 when the sum is not to go on. The look
 * is at one word for as long as nothing waits to be looked at. ASK 1 where
 * the caller put its objects on the value stack, so Ctrl-C may call Lisp
 * and the debugger offers CONTINUE (lisp_break_point, eval.c; issues #742
 * and #753); 0 where it holds them in C only, and Ctrl-C offers ABORT only.
 * The long product, the long division, the reader (lisp_integer_read) and
 * the printer (digits_of) all put their pieces on the value stack, so each
 * one passes 1. A row before the pieces are rooted passes 0. */
static int given_up(int ask)
{
    return lisp_attention && !lisp_break_point(ask);
}

/* An integer as its size and its sign, whichever kind it is: the size of a
 * fixnum is put into two pieces of the view's own. A view is not copied,
 * since it may point into itself. */
struct whole {
    const uint32_t *piece;
    uint64_t used; /* how many pieces count: the highest of them is not zero, and zero has none */
    int negative;
    uint32_t own[2];
};

static void whole_of(lisp x, struct whole *w)
{
    if (lisp_is_fixnum(x)) {
        int64_t n = lisp_fixnum_value(x);
        uint64_t size = n < 0 ? -(uint64_t)n : (uint64_t)n;

        w->negative = n < 0;
        w->own[0] = (uint32_t)size;
        w->own[1] = (uint32_t)(size >> 32);
        w->used = w->own[1] ? 2 : w->own[0] ? 1 : 0;
        w->piece = w->own;
    } else {
        const struct lisp_bignum *b = lisp_as_bignum(x);

        w->negative = (int)(lisp_length(b->header) & 1);
        w->used = lisp_length(b->header) >> 1;
        w->piece = b->piece;
    }
}

/* Room in the heap for an integer of so many pieces, all of them zero.
 * NULL after failing. */
static struct lisp_bignum *room_for(uint64_t pieces)
{
    if (pieces >> 40 || !lisp_heap_room(1 + (pieces + 1) / 2)) {
        lisp_fail_as("STORAGE-CONDITION", NULL, 0, "the heap is full: there is no room for an integer that large");
        return NULL;
    }
    return lisp_alloc(LISP_BIGNUM, pieces << 1);
}

/* The integer that the first `used` pieces of b are the size of: a fixnum
 * where it is one, and otherwise b itself, cut to the pieces that count. */
static lisp made(struct lisp_bignum *b, uint64_t used, int negative)
{
    while (used && !b->piece[used - 1])
        used--;
    if (used <= 2) {
        uint64_t size = used ? b->piece[0] | (used > 1 ? (uint64_t)b->piece[1] << 32 : 0) : 0;

        if (size <= (uint64_t)LISP_FIXNUM_MAX + (uint64_t)negative)
            return lisp_fixnum(negative ? -(int64_t)size : (int64_t)size);
    }
    lisp_shorten(b, used << 1 | (uint64_t)negative);
    return (lisp)(uintptr_t)b | LISP_TAG_OBJECT;
}

lisp lisp_integer_unsigned(uint64_t n)
{
    struct lisp_bignum *b;

    if (n <= (uint64_t)LISP_FIXNUM_MAX)
        return lisp_fixnum((int64_t)n);
    b = room_for(2);
    if (!b)
        return NIL;
    b->piece[0] = (uint32_t)n;
    b->piece[1] = (uint32_t)(n >> 32);
    return made(b, 2, 0);
}

lisp lisp_integer(int64_t n)
{
    struct lisp_bignum *b;
    uint64_t size = n < 0 ? -(uint64_t)n : (uint64_t)n;

    if (n >= -LISP_FIXNUM_MAX - 1 && n <= LISP_FIXNUM_MAX)
        return lisp_fixnum(n);
    b = room_for(2);
    if (!b)
        return NIL;
    b->piece[0] = (uint32_t)size;
    b->piece[1] = (uint32_t)(size >> 32);
    return made(b, 2, n < 0);
}

/* Which of two sizes is the larger: below zero, zero or above it. */
static int compare_sizes(const struct whole *x, const struct whole *y)
{
    if (x->used != y->used)
        return x->used < y->used ? -1 : 1;
    for (uint64_t i = x->used; i-- > 0;)
        if (x->piece[i] != y->piece[i])
            return x->piece[i] < y->piece[i] ? -1 : 1;
    return 0;
}

int lisp_integer_sign(lisp a)
{
    if (lisp_is_fixnum(a))
        return (int64_t)a < 0 ? -1 : a != 0;
    return lisp_length(lisp_as_bignum(a)->header) & 1 ? -1 : 1;
}

/* How a is to b: below zero when it is the smaller, zero when they are the
 * same integer, above when it is the larger. */
int lisp_integer_compare(lisp a, lisp b)
{
    struct whole x, y;
    int further;

    if (lisp_is_fixnum(a) && lisp_is_fixnum(b))
        return (int64_t)a < (int64_t)b ? -1 : a != b;
    whole_of(a, &x);
    whole_of(b, &y);
    if (x.negative != y.negative)
        return x.negative ? -1 : 1;
    further = compare_sizes(&x, &y);
    return x.negative ? -further : further;
}

/* a + b, or a - b with `minus`. */
static lisp sum(lisp a, lisp b, int minus)
{
    struct whole x, y;
    const struct whole *more = &x, *less = &y;
    struct lisp_bignum *r;
    uint64_t carry = 0, i;

    whole_of(a, &x);
    whole_of(b, &y);
    y.negative ^= minus;
    if (x.negative == y.negative) {
        if (x.used < y.used) {
            more = &y;
            less = &x;
        }
        r = room_for(more->used + 1);
        if (!r)
            return NIL;
        for (i = 0; i < more->used; i++) {
            carry += (uint64_t)more->piece[i] + (i < less->used ? less->piece[i] : 0);
            r->piece[i] = (uint32_t)carry;
            carry >>= 32;
        }
        r->piece[i] = (uint32_t)carry;
        return made(r, more->used + 1, x.negative);
    }
    /* The signs differ: the smaller size is taken from the larger, and the sign is the larger one's. */
    if (compare_sizes(&x, &y) < 0) {
        more = &y;
        less = &x;
    }
    r = room_for(more->used);
    if (!r)
        return NIL;
    for (i = 0; i < more->used; i++) {
        uint64_t piece = (uint64_t)more->piece[i] - (i < less->used ? less->piece[i] : 0) - carry;

        r->piece[i] = (uint32_t)piece;
        carry = piece >> 63;
    }
    return made(r, more->used, more->negative);
}

lisp lisp_integer_add(lisp a, lisp b)
{
    int64_t n;

    if (lisp_is_fixnum(a) && lisp_is_fixnum(b) && !__builtin_add_overflow((int64_t)a, (int64_t)b, &n))
        return (lisp)n;
    return sum(a, b, 0);
}

lisp lisp_integer_subtract(lisp a, lisp b)
{
    int64_t n;

    if (lisp_is_fixnum(a) && lisp_is_fixnum(b) && !__builtin_sub_overflow((int64_t)a, (int64_t)b, &n))
        return (lisp)n;
    return sum(a, b, 1);
}

lisp lisp_integer_negate(lisp a)
{
    return lisp_integer_subtract(lisp_fixnum(0), a);
}

lisp lisp_integer_multiply(lisp a, lisp b)
{
    struct whole x, y;
    struct lisp_bignum *r;
    int64_t n;
    lisp *base, result;

    if (lisp_is_fixnum(a) && lisp_is_fixnum(b) && !__builtin_mul_overflow((int64_t)a, lisp_fixnum_value(b), &n))
        return (lisp)n;
    whole_of(a, &x);
    whole_of(b, &y);
    if (!x.used || !y.used)
        return lisp_fixnum(0);
    r = room_for(x.used + y.used);
    if (!r)
        return NIL;
    /* The two integers and the result go where the collector finds them, on the value stack, so that
     * Ctrl-C at a row can call Lisp and a collection is safe (issue #742). No object moves, so the pieces
     * that x, y and r point at stay put across a collection. Early in the start, before the value stack is
     * set up (lisp_stack is NULL), there is no keyboard and nothing to root: the sum runs as it did. */
    base = lisp_stack();
    if (base && (!lisp_push(a) || !lisp_push(b) || !lisp_push((lisp)(uintptr_t)r | LISP_TAG_OBJECT))) {
        lisp_stack_drop(base);
        return NIL;
    }
    for (uint64_t i = 0; i < x.used; i++) {
        uint64_t carry = 0, by = x.piece[i];

        if (!by)
            continue;
        if (given_up(base != NULL)) {
            lisp_stack_drop(base);
            return NIL;
        }
        for (uint64_t j = 0; j < y.used; j++) {
            carry += by * y.piece[j] + r->piece[i + j];
            r->piece[i + j] = (uint32_t)carry;
            carry >>= 32;
        }
        r->piece[i + y.used] = (uint32_t)carry;
    }
    result = made(r, x.used + y.used, x.negative != y.negative);
    lisp_stack_drop(base);
    return result;
}

/* A size divided by one piece, in place: the quotient is where the size
 * was, and what is left over comes back. */
static uint32_t divide_by_piece(uint32_t *piece, uint64_t used, uint32_t by)
{
    uint64_t rest = 0;

    for (uint64_t i = used; i-- > 0;) {
        rest = rest << 32 | piece[i];
        piece[i] = (uint32_t)(rest / by);
        rest %= by;
    }
    return (uint32_t)rest;
}

/* A size of m pieces divided by one of n, two at the least and no more
 * than m: Knuth's algorithm D (The Art of Computer Programming, volume 2,
 * 4.3.1). Both have been moved up by as many bits as give the divisor's
 * highest piece its highest bit, and the dividend has a piece more for
 * what that moved out, m + 1 of them. Each piece of the quotient is guessed
 * from the two highest pieces of what is left and the highest of the
 * divisor, a guess that is right or one too many, hardly ever two; the
 * divisor times the guess is taken away, and put back once when that was
 * too much. The quotient has m - n + 1 pieces, and what is left over is in
 * the dividend's lowest n, still moved up. Says 0 when it gave up. */
static int divide_sizes(uint32_t *quotient, uint32_t *u, uint64_t m, const uint32_t *v, uint64_t n, int ask)
{
    for (uint64_t j = m - n + 1; j-- > 0;) {
        uint64_t top = (uint64_t)u[j + n] << 32 | u[j + n - 1];
        uint64_t guess = top / v[n - 1], rest = top % v[n - 1], carry = 0, borrow = 0, piece;

        if (given_up(ask))
            return 0;
        while (guess >> 32 || guess * v[n - 2] > (rest << 32 | u[j + n - 2])) {
            guess--;
            rest += v[n - 1];
            if (rest >> 32)
                break;
        }
        for (uint64_t i = 0; i < n; i++) {
            carry += guess * v[i];
            piece = (uint64_t)u[i + j] - (uint32_t)carry - borrow;
            u[i + j] = (uint32_t)piece;
            borrow = piece >> 63;
            carry >>= 32;
        }
        piece = (uint64_t)u[j + n] - carry - borrow;
        u[j + n] = (uint32_t)piece;
        if (piece >> 63) {
            guess--;
            carry = 0;
            for (uint64_t i = 0; i < n; i++) {
                carry += (uint64_t)u[i + j] + v[i];
                u[i + j] = (uint32_t)carry;
                carry >>= 32;
            }
            u[j + n] += (uint32_t)carry;
        }
        quotient[j] = (uint32_t)guess;
    }
    return 1;
}

/* A size moved up by less than a piece's worth of bits, into `to`, which
 * has room for a piece more than `used`. */
static void move_up(uint32_t *to, const uint32_t *piece, uint64_t used, unsigned bits)
{
    uint32_t carry = 0;

    for (uint64_t i = 0; i < used; i++) {
        to[i] = bits ? piece[i] << bits | carry : piece[i];
        carry = bits ? piece[i] >> (32 - bits) : 0;
    }
    to[used] = carry;
}

/* a divided by b: the quotient, toward zero or with `down` toward the
 * integer below, and what is left over, which has the sign of a or with
 * `down` that of b. Either may be NULL for a caller that wants only the
 * other. Says 0 after failing: b was zero, or the heap is full. */
int lisp_integer_divide(lisp a, lisp b, int down, lisp *quotient, lisp *remainder)
{
    struct whole x, y;
    struct lisp_bignum *q, *u, *v;
    lisp whole, rest;

    if (b == lisp_fixnum(0)) {
        lisp_division_by_zero();
        return 0;
    }
    if (lisp_is_fixnum(a) && lisp_is_fixnum(b)) {
        int64_t n = lisp_fixnum_value(a), d = lisp_fixnum_value(b), by = n / d, left = n % d;

        if (down && left && (left < 0) != (d < 0)) {
            by--;
            left += d;
        }
        whole = lisp_integer(by); /* the least fixnum divided by -1 is no fixnum */
        rest = lisp_fixnum(left);
    } else {
        whole_of(a, &x);
        whole_of(b, &y);
        if (compare_sizes(&x, &y) < 0) {
            whole = lisp_fixnum(0);
            rest = a;
        } else if (y.used == 1) {
            uint32_t left;

            q = room_for(x.used);
            if (!q)
                return 0;
            memcpy(q->piece, x.piece, x.used * sizeof x.piece[0]);
            left = divide_by_piece(q->piece, x.used, y.piece[0]);
            whole = made(q, x.used, x.negative != y.negative);
            rest = lisp_fixnum(x.negative ? -(int64_t)left : (int64_t)left);
        } else {
            unsigned bits = (unsigned)__builtin_clz(y.piece[y.used - 1]);
            lisp *base;

            q = room_for(x.used - y.used + 1);
            u = q ? room_for(x.used + 1) : NULL;
            v = u ? room_for(y.used + 1) : NULL;
            if (!v)
                return 0;
            move_up(u->piece, x.piece, x.used, bits);
            move_up(v->piece, y.piece, y.used, bits);
            /* The two integers and the scratch go where the collector finds them, on the value stack, so
             * that Ctrl-C at a row can call Lisp and a collection is safe (issue #742). No object moves.
             * Before the value stack is set up (lisp_stack is NULL), there is nothing to root. */
            base = lisp_stack();
            if (base && (!lisp_push(a) || !lisp_push(b) || !lisp_push((lisp)(uintptr_t)q | LISP_TAG_OBJECT) ||
                         !lisp_push((lisp)(uintptr_t)u | LISP_TAG_OBJECT) ||
                         !lisp_push((lisp)(uintptr_t)v | LISP_TAG_OBJECT))) {
                lisp_stack_drop(base);
                return 0;
            }
            if (!divide_sizes(q->piece, u->piece, x.used, v->piece, y.used, base != NULL)) {
                lisp_stack_drop(base);
                return 0;
            }
            if (bits) /* what is left over, moved down again */
                for (uint64_t i = 0; i < y.used; i++)
                    u->piece[i] = u->piece[i] >> bits | u->piece[i + 1] << (32 - bits);
            for (uint64_t i = y.used; i <= x.used; i++)
                u->piece[i] = 0;
            whole = made(q, x.used - y.used + 1, x.negative != y.negative);
            rest = made(u, y.used, x.negative);
            lisp_stack_drop(base);
        }
        if (down && rest != lisp_fixnum(0) && (lisp_integer_sign(rest) < 0) != (lisp_integer_sign(b) < 0)) {
            whole = lisp_integer_subtract(whole, lisp_fixnum(1));
            rest = lisp_integer_add(rest, b);
        }
    }
    if (whole == NIL || rest == NIL)
        return 0;
    if (quotient)
        *quotient = whole;
    if (remainder)
        *remainder = rest;
    return 1;
}

/* The greatest integer that divides both, which is not below zero: Euclid's
 * way, on words for as long as both are fixnums. */
lisp lisp_integer_gcd(lisp a, lisp b)
{
    while (!lisp_is_fixnum(a) || !lisp_is_fixnum(b)) {
        lisp rest;

        if (b == lisp_fixnum(0))
            return lisp_integer_sign(a) < 0 ? lisp_integer_negate(a) : a;
        if (!lisp_integer_divide(a, b, 0, NULL, &rest))
            return NIL;
        a = b;
        b = rest;
    }
    {
        int64_t n = lisp_fixnum_value(a), d = lisp_fixnum_value(b);
        uint64_t x = n < 0 ? -(uint64_t)n : (uint64_t)n, y = d < 0 ? -(uint64_t)d : (uint64_t)d;

        while (y) {
            uint64_t rest = x % y;

            x = y;
            y = rest;
        }
        return lisp_integer_unsigned(x);
    }
}

/* How many bits the size of an integer takes. */
static uint64_t size_bits(const struct whole *w)
{
    return w->used ? 32 * w->used - (uint64_t)__builtin_clz(w->piece[w->used - 1]) : 0;
}

/* Is the size a power of two? */
static int one_bit(const struct whole *w)
{
    if (!w->used || (w->piece[w->used - 1] & (w->piece[w->used - 1] - 1)))
        return 0;
    for (uint64_t i = 0; i + 1 < w->used; i++)
        if (w->piece[i])
            return 0;
    return 1;
}

/* INTEGER-LENGTH: how many bits an integer takes without its sign. One
 * below zero is the ones' complement of one that is not, and as long: its
 * size less one. */
uint64_t lisp_integer_length(lisp a)
{
    struct whole w;

    whole_of(a, &w);
    return size_bits(&w) - (uint64_t)(w.negative && one_bit(&w));
}

/* ASH: a moved up by so many bits, or down by so many when `by` is below
 * zero, where the bits that go are gone and an integer below zero stays
 * one: it is rounded down, as FLOOR rounds. */
lisp lisp_integer_shift(lisp a, int64_t by)
{
    struct whole w;
    struct lisp_bignum *r;
    uint64_t pieces, used;
    unsigned bits;

    if (a == lisp_fixnum(0) || !by)
        return a;
    if (lisp_is_fixnum(a)) { /* in a word, where the answer is one */
        int64_t n = lisp_fixnum_value(a), moved;

        if (by < 0)
            return lisp_fixnum(by < -62 ? -(int64_t)(n < 0) : n >> -by);
        moved = by < 63 ? (int64_t)((uint64_t)n << by) : 0;
        if (by < 63 && moved >> by == n && moved <= LISP_FIXNUM_MAX && moved >= -LISP_FIXNUM_MAX - 1)
            return lisp_fixnum(moved);
    }
    whole_of(a, &w);
    if (by > 0) {
        pieces = (uint64_t)by / 32;
        bits = (unsigned)(by % 32);
        r = room_for(w.used + pieces + 1);
        if (!r)
            return NIL;
        move_up(r->piece + pieces, w.piece, w.used, bits);
        return made(r, w.used + pieces + 1, w.negative);
    }
    pieces = -(uint64_t)by / 32;
    bits = (unsigned)(-(uint64_t)by % 32);
    if (pieces >= w.used)
        return lisp_fixnum(w.negative ? -1 : 0);
    used = w.used - pieces;
    r = room_for(used + 1);
    if (!r)
        return NIL;
    for (uint64_t i = 0; i < used; i++)
        r->piece[i] = bits ? w.piece[i + pieces] >> bits | (i + 1 < used ? w.piece[i + pieces + 1] << (32 - bits) : 0)
                           : w.piece[i + pieces];
    if (w.negative) { /* rounded down: one more in size when any bit that went was a 1 */
        int lost = bits && (w.piece[pieces] & ((1u << bits) - 1));

        for (uint64_t i = 0; i < pieces && !lost; i++)
            lost = w.piece[i] != 0;
        for (uint64_t i = 0; lost && i <= used; i++)
            lost = !++r->piece[i];
    }
    return made(r, used + 1, w.negative);
}

/* LOGAND, LOGIOR and LOGXOR of two integers: `how` is '&', '|' or '^'. The
 * bits of an integer below zero are those of its two's complement, with a
 * 1 in every place above its size: each is taken a piece at a time as its
 * size goes by, the two are combined, and a result whose highest bit is a
 * 1 is below zero and is turned into its size the same way. */
lisp lisp_integer_bits(char how, lisp a, lisp b)
{
    struct whole x, y;
    struct lisp_bignum *r;
    uint64_t used, carry_x = 1, carry_y = 1, carry = 1;
    int negative;

    if (lisp_is_fixnum(a) && lisp_is_fixnum(b)) /* the tag bit is 0 in both, and stays 0 */
        return how == '&' ? a & b : how == '|' ? a | b : a ^ b;
    whole_of(a, &x);
    whole_of(b, &y);
    used = (x.used > y.used ? x.used : y.used) + 1;
    r = room_for(used);
    if (!r)
        return NIL;
    for (uint64_t i = 0; i < used; i++) {
        uint32_t p = i < x.used ? x.piece[i] : 0, q = i < y.used ? y.piece[i] : 0;

        if (x.negative) {
            carry_x += (uint32_t)~p;
            p = (uint32_t)carry_x;
            carry_x >>= 32;
        }
        if (y.negative) {
            carry_y += (uint32_t)~q;
            q = (uint32_t)carry_y;
            carry_y >>= 32;
        }
        r->piece[i] = how == '&' ? p & q : how == '|' ? p | q : p ^ q;
    }
    negative = (int)(r->piece[used - 1] >> 31);
    if (negative)
        for (uint64_t i = 0; i < used; i++) {
            carry += (uint32_t)~r->piece[i];
            r->piece[i] = (uint32_t)carry;
            carry >>= 32;
        }
    return made(r, used, negative);
}

/* ISQRT: the largest integer whose square is no more than a, which is not
 * below zero. Newton's way, from a power of two that is the root at the
 * least: each step is the mean of the guess and a divided by it, and the
 * first that does not come out smaller is the root. */
lisp lisp_integer_root(lisp a)
{
    lisp root, next, quotient;

    if (lisp_is_fixnum(a)) {
        uint64_t n = (uint64_t)lisp_fixnum_value(a), r = 0;

        for (unsigned bit = 32; bit-- > 0;) {
            uint64_t with = r | 1ULL << bit;

            if (with * with <= n)
                r = with;
        }
        return lisp_fixnum((int64_t)r);
    }
    root = lisp_integer_shift(lisp_fixnum(1), (int64_t)((lisp_integer_length(a) + 1) / 2));
    for (;;) {
        if (root == NIL || !lisp_integer_divide(a, root, 0, &quotient, NULL))
            return NIL;
        next = lisp_integer_add(root, quotient);
        if (next == NIL)
            return NIL;
        next = lisp_integer_shift(next, -1);
        if (next == NIL || lisp_integer_compare(next, root) >= 0)
            return next == NIL ? NIL : root;
        root = next;
    }
}

/* The float of that kind which is nearest to an integer: its first
 * sixty-four bits go to float.c with a mark for the rest, which rounds
 * them. Says 0 when the integer is too large for the kind. */
int lisp_integer_float(int wide, lisp a, uint64_t *bits)
{
    struct whole w;
    uint64_t length, fraction = 0;
    int lost = 0;

    if (lisp_is_fixnum(a)) {
        *bits = lisp_float_of_integer(wide, lisp_fixnum_value(a));
        return 1;
    }
    whole_of(a, &w);
    length = size_bits(&w);
    if (length > 2048)
        return 0;
    for (uint64_t i = 0; i < length; i++) { /* from the highest bit down */
        uint64_t at = length - 1 - i;
        int bit = (int)(w.piece[at / 32] >> (at % 32) & 1);

        if (i < 64)
            fraction |= (uint64_t)bit << (63 - i);
        else if (bit) {
            lost = 1;
            break;
        }
    }
    return lisp_float_pack(wide, w.negative, fraction | (uint64_t)lost, (int)length - 64, bits);
}

/* The integer that a float is, when it is a whole number: lisp_float_whole
 * has seen to that. */
lisp lisp_integer_of_float(int wide, uint64_t bits)
{
    uint64_t fraction;
    int negative, exponent;
    lisp size;

    lisp_float_unpack(wide, bits, &negative, &fraction, &exponent);
    if (!fraction)
        return lisp_fixnum(0);
    size = lisp_integer_unsigned(exponent < -63 ? 0 : exponent < 0 ? fraction >> -exponent : fraction);
    if (size != NIL && exponent > 0)
        size = lisp_integer_shift(size, exponent);
    return size == NIL || !negative ? size : lisp_integer_negate(size);
}

/* How an integer is to a float, as the numbers that they are: nothing is
 * rounded. Below zero when the integer is the smaller. */
int lisp_integer_compare_float(lisp a, int wide, uint64_t bits)
{
    struct whole w;
    uint64_t fraction, length, first = 0;
    int negative, exponent, further = 0;

    if (lisp_is_fixnum(a))
        return -lisp_float_compare_integer(wide, bits, lisp_fixnum_value(a));
    whole_of(a, &w);
    lisp_float_unpack(wide, bits, &negative, &fraction, &exponent);
    if (!fraction || negative != w.negative)
        return w.negative ? -1 : 1;
    /* Both on one side of zero, and the integer has 63 bits or more: the float's highest bit is worth
       2^(exponent + 63). The one with more bits is further from zero, and of two with as many, the one
       whose bits are the larger number. */
    length = size_bits(&w);
    if (exponent + 64 <= 0 || length != (uint64_t)(exponent + 64))
        further = exponent + 64 > 0 && length < (uint64_t)(exponent + 64) ? -1 : 1;
    else {
        /* As many bits in both: the integer's first sixty-four against the float's, and when those are
           the same, the integer is further from zero exactly when any bit below them is a 1. */
        for (uint64_t i = 0; i < length && !further; i++) {
            uint64_t at = length - 1 - i;
            uint64_t bit = w.piece[at / 32] >> (at % 32) & 1;

            if (i < 64)
                first |= bit << (63 - i);
            else if (bit)
                further = 1;
            if (i == 63 || (i < 63 && i + 1 == length))
                further = first < fraction ? -1 : first > fraction;
        }
    }
    return w.negative ? -further : further;
}

/* The integer that digits spell in a base up to 36, with no sign among
 * them: the reader has seen that they are digits of the base, in letters
 * large or small. They are bytes, as they stand in a text: the reader
 * hands over the text itself where an integer has more digits than a
 * token holds. As many digits at a time as a piece holds go in, nine of
 * base ten: what is there so far times that power of the base, and the
 * digits on top. */
lisp lisp_integer_read(const uint8_t *digits, uint64_t length, unsigned base, int negative)
{
    struct lisp_bignum *r = room_for(length / 5 + 2); /* a digit is less than six bits and a half */
    uint64_t used = 0, i = 0;
    lisp *root, result;

    if (!r)
        return NIL;
    /* The integer that is read goes where the collector finds it, on the value stack, so that Ctrl-C at a
     * row can call Lisp and a collection is safe (issue #753). No object moves, so the digits that the read
     * reads stay put: the caller holds them, in the string that READ-FROM-STRING was given (r->source, on
     * the value stack) or in the text that a form is read from, which is no heap object. Before the value
     * stack is set up (lisp_stack is NULL), there is no keyboard and nothing to root. */
    root = lisp_stack();
    if (root && !lisp_push((lisp)(uintptr_t)r | LISP_TAG_OBJECT)) {
        lisp_stack_drop(root);
        return NIL;
    }
    while (i < length) {
        uint64_t scale = 1, carry = 0;

        if (given_up(root != NULL)) {
            lisp_stack_drop(root);
            return NIL;
        }
        for (; i < length && scale * base <= 0xffffffffULL; i++) {
            carry = carry * base + (digits[i] <= '9' ? digits[i] - '0' : (digits[i] | 0x20u) - 'a' + 10u);
            scale *= base;
        }
        for (uint64_t j = 0; j < used; j++) {
            carry += (uint64_t)r->piece[j] * scale; /* less than 2^64: both are less than 2^32, and so is what is carried */
            r->piece[j] = (uint32_t)carry;
            carry >>= 32;
        }
        if (carry)
            r->piece[used++] = (uint32_t)carry;
    }
    result = made(r, used, negative);
    lisp_stack_drop(root);
    return result;
}

/* The digits of an integer's size in a base from 2 to 36, the highest
 * first, in a string that has room for the most that there can be: how
 * many there are is stored in *counted, and the characters after them are
 * zero. The size is divided by the largest power of the base that a piece
 * holds, again and again, and what is left over each time is so many
 * digits, the lowest first: they are turned round at the end.
 *
 * The copy of the size that is divided is in *copy, for the caller to
 * give back (lisp_give_back, heap.c) once it has given the string back or
 * cut it: the later of two objects goes first, so that a free block which
 * both were cut from is whole again. After giving up both are given back
 * here. Nothing else has seen either. The printer comes to every integer
 * of a list, and to each of them twice, and nothing is collected before
 * it is done: four thousand integers of fifteen thousand digits left
 * 570 MiB that way, and the heap was full before their text was made
 * (issue #535). */
static lisp digits_of(lisp a, unsigned base, uint64_t *counted, struct lisp_bignum **copy)
{
    struct whole w;
    struct lisp_bignum *rest;
    struct lisp_string *text;
    uint64_t used, count = 0, room;
    uint32_t power = base, left;
    unsigned digits = 1, bits = 0;
    lisp string, *root;

    whole_of(a, &w);
    while ((uint64_t)power * base <= 0xffffffffULL) {
        power *= base;
        digits++;
    }
    while (2u << bits <= base)
        bits++; /* a digit says that many bits at the least */
    room = w.used * 32 / bits + 1;
    if (given_up(0)) /* before there is room for anything: a thread on its way out makes nothing */
        return NIL;
    rest = room_for(w.used);
    if (!rest)
        return NIL;
    if (!lisp_heap_room(1 + (room + 1) / 2)) {
        lisp_give_back(rest);
        return lisp_fail_as("STORAGE-CONDITION", NULL, 0, "the heap is full: there is no room for the digits of an integer that large");
    }
    string = lisp_make_string(NULL, room);
    text = lisp_as_string(string);
    memcpy(rest->piece, w.piece, w.used * sizeof w.piece[0]);
    used = w.used;
    /* The copy and the text go where the collector finds them, on the value stack, so that Ctrl-C at a row
     * can call Lisp and a collection is safe (issue #753). The integer itself (a) is read only above, into
     * the copy, and the caller holds it; past here the loop divides the copy in place. Before the value
     * stack is set up (lisp_stack is NULL), there is nothing to root. */
    root = lisp_stack();
    if (root && (!lisp_push((lisp)(uintptr_t)rest | LISP_TAG_OBJECT) || !lisp_push(string))) {
        lisp_stack_drop(root);
        lisp_give_back(text);
        lisp_give_back(rest);
        return NIL;
    }
    while (used) {
        if (given_up(root != NULL)) {
            lisp_stack_drop(root);
            lisp_give_back(text);
            lisp_give_back(rest);
            return NIL;
        }
        left = divide_by_piece(rest->piece, used, power);
        while (used && !rest->piece[used - 1])
            used--;
        for (unsigned i = 0; i < digits && (used || left); i++) {
            text->chars[count++] = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"[left % base];
            left /= base;
        }
    }
    if (!count)
        text->chars[count++] = '0';
    for (uint64_t i = 0; i < count / 2; i++) {
        uint32_t c = text->chars[i];

        text->chars[i] = text->chars[count - 1 - i];
        text->chars[count - 1 - i] = c;
    }
    for (uint64_t i = count; i < room; i++)
        text->chars[i] = 0;
    lisp_stack_drop(root); /* the caller takes the string and gives the copy back, with no collection between */
    *counted = count;
    *copy = rest;
    return string;
}

/* The digits as a string of their own length: for whoever keeps them. The
 * printer does not (lisp_integer_put). */
lisp lisp_integer_digits(lisp a, unsigned base)
{
    struct lisp_bignum *copy;
    uint64_t count;
    lisp string = digits_of(a, base, &count, &copy);

    if (string != NIL) {
        lisp_shorten(lisp_as_string(string), count);
        lisp_give_back(copy);
    }
    return string;
}

/* The digits, one after the other, to PUT: for the printer, which writes
 * the sign and whatever says the base. The string that they were worked
 * out in is given back, so that the next integer of a list is worked out
 * in the same memory. Says 0 after failing, with the error under way. */
int lisp_integer_put(lisp a, unsigned base, void (*put)(void *to, char c), void *to)
{
    struct lisp_bignum *copy;
    uint64_t count;
    lisp string = digits_of(a, base, &count, &copy);

    if (string == NIL)
        return 0;
    for (uint64_t i = 0; i < count; i++)
        put(to, (char)lisp_as_string(string)->chars[i]);
    lisp_give_back(lisp_as_string(string));
    lisp_give_back(copy);
    return 1;
}

/* A number for a hash table to find an integer by: the same for two that
 * are the same integer. */
uint64_t lisp_integer_hash(lisp a)
{
    struct whole w;
    uint64_t h = 0xcbf29ce484222325ULL;

    if (lisp_is_fixnum(a))
        return (uint64_t)lisp_fixnum_value(a);
    whole_of(a, &w);
    for (uint64_t i = 0; i < w.used; i++)
        h = (h ^ w.piece[i]) * 0x100000001b3ULL;
    return h ^ (uint64_t)w.negative;
}

/* Are two bignums the same integer? */
int lisp_integer_same(lisp a, lisp b)
{
    const struct lisp_bignum *x = lisp_as_bignum(a), *y = lisp_as_bignum(b);
    uint64_t length = lisp_length(x->header);

    return length == lisp_length(y->header) && !memcmp(x->piece, y->piece, (length >> 1) * sizeof x->piece[0]);
}

/* How many times 2 divides an integer that is not zero: the zeroes at its
 * low end. */
uint64_t lisp_integer_twos(lisp a)
{
    struct whole w;
    uint64_t i = 0;

    whole_of(a, &w);
    while (i < w.used && !w.piece[i])
        i++;
    return i < w.used ? i * 32 + (uint64_t)__builtin_ctz(w.piece[i]) : 0;
}

/* An integer as the 64 bits of a word: one from 0 as it stands, and one
 * below zero as its two's complement. Says 0 for one that is longer. */
int lisp_integer_word(lisp a, uint64_t *word)
{
    struct whole w;
    uint64_t size;

    whole_of(a, &w);
    size = w.used ? w.piece[0] | (w.used > 1 ? (uint64_t)w.piece[1] << 32 : 0) : 0;
    if (w.used > 2 || (w.negative && size > 1ULL << 63))
        return 0;
    *word = w.negative ? -size : size;
    return 1;
}
