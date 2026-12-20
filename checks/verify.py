"""Check the bit pattern of each result with independent rational arithmetic."""
from fractions import Fraction
from pathlib import Path
import struct
import subprocess
import sys
import zlib


def exact(bits):
    return Fraction.from_float(struct.unpack(">d", bits.to_bytes(8, "big"))[0])


def nearest(value):
    try:
        x = float(value)
    except OverflowError:
        x = float("-inf") if value < 0 else float("inf")
    return int.from_bytes(struct.pack(">d", x), "big")


INF = 0x7FF0000000000000


def check_root(value, got):
    """Certify the answer using both neighbors, without computing sqrt."""
    if not 0 <= got <= INF:
        raise AssertionError(("invalid root encoding", got))

    def endpoint(word):
        # The virtual neighbor of the largest finite value at overflow.
        return Fraction(1 << 1024) if word == INF else exact(word)

    if got:
        lower = (endpoint(got - 1) + endpoint(got)) / 2
        bound = lower * lower
        if value < bound or (value == bound and got % 2):
            raise AssertionError(("root too high", got, value))
    if got != INF:
        upper = (endpoint(got) + endpoint(got + 1)) / 2
        bound = upper * upper
        if value > bound or (value == bound and got % 2):
            raise AssertionError(("root too low", got, value))


def literal(value):
    if not value:
        return "0"
    n = value.numerator
    shift = (n & -n).bit_length() - 1
    power = shift - (value.denominator.bit_length() - 1)
    return f"{n >> shift:x}p{power}"


def seal(body):
    return f"{body}:{zlib.adler32(body.encode('ascii')):08x}"


def frame(count, total):
    return seal(f"ro1:{count}:{literal(total)}")


def check_pairs(case, xs, ys, mx, xx, results):
    n = len(xs)
    my = sum(ys, Fraction()) / n
    yy = sum((y - my) ** 2 for y in ys)
    xy = sum((x - mx) * (y - my) for x, y in zip(xs, ys))
    cov, sample, r, slope, intercept, prediction = results
    if cov != nearest(xy / n) or sample != (nearest(xy / (n - 1)) if n > 1 else -1):
        raise AssertionError((case, "covariance", cov, sample))
    if not xx or not yy:
        if r != -1:
            raise AssertionError((case, "undefined correlation", r))
    else:
        if r < 0 or (r >> 63) != int(xy < 0):
            raise AssertionError((case, "correlation sign", r))
        check_root(xy * xy / (xx * yy), r & ((1 << 63) - 1))
    expected = (-1, -1, -1)
    if xx:
        m = xy / xx
        # Center the query before applying the exact slope.
        expected = tuple(map(nearest, (m, my - m * mx, my + m * (xs[0] - mx))))
    if (slope, intercept, prediction) != expected:
        raise AssertionError((case, "line", results[3:], expected))


def check_directions(case, value, words, width):
    """Prove the directed pair is adjacent, then compare with its midpoint."""
    inf, power, code = (INF, 1024, ">d") if width == 64 else (0x7F800000, 128, ">f")
    sign = 1 << (width - 1) if value < 0 else 0
    if any(not 0 <= (word ^ sign) <= inf for word in words):
        raise AssertionError((case, "bad sign or non-number", width, words))
    near, zero, down, up = (word ^ sign for word in words)
    low, high = (up, down) if sign else (down, up)
    if zero != low or low >= inf or high - low not in (0, 1):
        raise AssertionError((case, "nonadjacent", width, words))

    def read(word):
        return Fraction.from_float(struct.unpack(code, word.to_bytes(width // 8, "big"))[0])

    x = abs(value)
    a = read(low)
    b = Fraction(1 << power) if high == inf else read(high)
    if low == high:
        if a != x or near != low:
            raise AssertionError((case, "inexact singleton", width, words))
        return
    if not (a < x and (high == inf or x < b)):
        raise AssertionError((case, "outside directed bounds", width, words))
    midpoint = (a + b) / 2
    expected = high if x > midpoint or (x == midpoint and low % 2) else low
    if near != expected:
        raise AssertionError((case, "wrong nearest", width, words))


def narrow(word):
    raw = word & 0xFFFFFFFF
    if (raw >> 23) & 255 == 255:
        raw -= 1 << 23
    return Fraction.from_float(struct.unpack(">f", raw.to_bytes(4, "big"))[0])


def check(target):
    command = ["moon", "run", ".", "--target", target, "--release"]
    output = subprocess.check_output(command, cwd=Path(__file__).parent, text=True)
    rows = output.splitlines()
    if len(rows) != 2048:
        raise ValueError(f"expected 2048 rows, got {len(rows)}")
    for i, row in enumerate(rows):
        fields, saved, mixed_saved = row.rsplit(" ", 2)
        values = list(map(int, fields.split()))
        values, modes = values[:-16], values[-16:]
        values, pairs = values[:-6], values[-6:]
        *raw, total, mean, product, average, mixed = values[:-5]
        var, std, svar, sstd, rms = values[-5:]
        n, remainder = divmod(len(raw), 2)
        if remainder or not n:
            raise ValueError(f"unpaired inputs at case {i}")
        xs = list(map(exact, raw[:n]))
        ys = list(map(exact, raw[n:]))
        f = list(map(narrow, raw[:n]))
        g = list(map(narrow, raw[n:]))
        mixed_value = xs[0] + sum(x * (1 + y) for x, y in zip(f, g))
        if mixed_saved != frame(2*n + 1, mixed_value):
            raise AssertionError((i, "mixed precision state", mixed_saved))
        s = sum(xs, Fraction())
        dot = sum((x * y for x, y in zip(xs, ys)), Fraction())
        for j, ratio in enumerate((dot, dot / n, dot, dot / n)):
            check_directions(i, ratio, modes[j::4], 64 if j < 2 else 32)
        if saved != frame(n, dot):
            raise AssertionError((i, "exact product state", saved, frame(n, dot)))
        expected = tuple(map(nearest, (s, s / n, dot, dot / n, s + dot)))
        got = total, mean, product, average, mixed
        if got != expected:
            raise AssertionError((i, raw, expected, got))
        # Center each input about the rational mean independently.
        mu = s / n
        deviations = sum((x - mu) ** 2 for x in xs)
        squares = sum(x * x for x in xs)
        check_pairs(i, xs, ys, mu, deviations, pairs)
        if var != nearest(deviations / n):
            raise AssertionError((i, "variance", var))
        check_root(deviations / n, std)
        check_root(squares / n, rms)
        if n == 1:
            if (svar, sstd) != (-1, -1):
                raise AssertionError((i, "singleton", svar, sstd))
        else:
            if svar != nearest(deviations / (n - 1)):
                raise AssertionError((i, "sample variance", svar))
            check_root(deviations / (n - 1), sstd)
    print(f"{target}: {len(rows)} cases, 16 statistics and 16 rounding checks per case with Fraction")


if __name__ == "__main__":
    for backend in sys.argv[1:] or ["wasm-gc", "js"]:
        check(backend)
