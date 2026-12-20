"""Swap checkpoints between separate Wasm GC and Node processes."""
from fractions import Fraction
from pathlib import Path
import subprocess
import zlib

from verify import exact, nearest

ROOT = Path(__file__).resolve().parents[1]


def build(target):
    subprocess.run(
        ["moon", "build", "examples/checkpoint", "--release", "--target", target],
        cwd=ROOT,
        check=True,
    )
    runtime, suffix = ("node", "js") if target == "js" else ("moonrun", "wasm")
    directory = ROOT / "_build" / target / "release/build/examples/checkpoint"
    return [runtime, str(directory / f"checkpoint.{suffix}")]


def run(command, *args, reject=False):
    p = subprocess.run([*command, *args], capture_output=True, text=True, timeout=30)
    if p.returncode != (2 if reject else 0):
        raise RuntimeError((command, args, p.stdout, p.stderr, p.returncode))
    return p.stdout.strip()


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


def require(actual, expected):
    if actual != expected:
        raise AssertionError((actual, expected))


def show(command, message, count, total):
    lines = run(command, "show", message).splitlines()
    require(lines[0], f"count {count}")
    require(int(lines[1].split()[-1], 16), nearest(total))
    if count:
        require(int(lines[2].split()[-1], 16), nearest(total / count))
    else:
        require(lines[2], "mean none")


def test_pair(writer, reader):
    huge = 0x7FEFFFFFFFFFFFFF
    neg = huge | (1 << 63)
    one = 0x3FF0000000000000
    half = 0x3FE0000000000000
    # The first product overflows on its own. The second underflows.
    # After cancellation the last bit of the second breaks a halfway tie.
    a = [(huge, huge), (1, 1)]
    b = [(neg, huge), (1, half)]

    def products(command, pairs):
        args = [f"0x{x:016x}" for pair in pairs for x in pair]
        total = sum((exact(x) * exact(y) for x, y in pairs), Fraction())
        saved = run(command, "products", *args)
        require(saved, frame(len(pairs), total))
        return saved, total

    first, x = products(writer, a)
    second, y = products(reader, b)
    show(reader, first, len(a), x)
    show(writer, second, len(b), y)
    combined = run(reader, "merge", first, second)
    require(combined, run(writer, "merge", second, first))
    require(combined, products(writer, a + b)[0])
    show(writer, combined, 4, x + y)
    require(nearest(x + y), 1)
    large = run(writer, "sum", f"0x{huge:016x}", f"0x{one:016x}")
    offset = run(reader, "sum", f"0x{neg:016x}")
    require(run(reader, "merge", large, offset), frame(3, Fraction(1)))
    empty = run(writer, "sum")
    show(reader, empty, 0, Fraction())
    require(run(reader, "merge", empty, first), first)
    # A one-byte change with the original check value must be refused.
    run(reader, "merge", first.replace("ro1:2:", "ro1:3:"), reject=True)
    run(reader, "show", seal("ro1:0:1p0"), reject=True)
    run(reader, "products", "1", reject=True)
    run(reader, "sum", "0x007", reject=True)


if __name__ == "__main__":
    js, wasm = build("js"), build("wasm-gc")
    test_pair(js, wasm)
    test_pair(wasm, js)
    print("Restored both ways, including products below 2^-1074 and above 2^1024")
