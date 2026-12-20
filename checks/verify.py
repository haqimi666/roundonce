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


def check(target):
    command = ["moon", "run", ".", "--target", target, "--release"]
    output = subprocess.check_output(command, cwd=Path(__file__).parent, text=True)
    rows = output.splitlines()
    if len(rows) != 2048:
        raise ValueError(f"expected 2048 rows, got {len(rows)}")
    for i, row in enumerate(rows):
        fields, saved = row.rsplit(" ", 1)
        values = list(map(int, fields.split()))
        *raw, total, mean, product, average, mixed = values[:-5]
        var, std, svar, sstd, rms = values[-5:]
        n, remainder = divmod(len(raw), 2)
        if remainder or not n:
            raise ValueError(f"unpaired inputs at case {i}")
        xs = list(map(exact, raw[:n]))
        ys = list(map(exact, raw[n:]))
        s = sum(xs, Fraction())
        dot = sum((x * y for x, y in zip(xs, ys)), Fraction())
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
    print(f"{target}: {len(rows)} cases, 10 readouts each checked with Fraction")


if __name__ == "__main__":
    for backend in sys.argv[1:] or ["wasm-gc", "js"]:
        check(backend)
