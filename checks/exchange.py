"""Swap checkpoints between separate Wasm GC and Node processes."""
from fractions import Fraction
from pathlib import Path
import subprocess

from verify import check_root, exact, frame, literal, nearest, seal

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
    run(reader, "show", seal("rm1:2:0:1p0"), reject=True)
    large_count = seal("ro1:" + "9" * 4081 + ":0")
    require(len(large_count), 4096)
    run(reader, "merge", large_count, large_count, reject=True)
    grown = run(writer, "--limit", "4097", "merge", large_count, large_count)
    require(len(grown), 4097)
    require(run(reader, "--limit", "4097", "merge", grown), grown)
    run(reader, "--limit", "-1", "show", grown, reject=True)


def test_timestamps(js, wasm):
    base = 1700000000000000
    xs = [base, base, base + 1, base + 1]
    values = list(map(str, xs))
    s = Fraction(sum(xs))
    q = Fraction(sum(x * x for x in xs))
    expected = seal(f"rm1:4:{literal(s)}:{literal(q)}")
    require(run(js, "moments", *values), expected)
    for i in range(5):
        left = run(wasm, "moments", *values[:i])
        right = run(js, "moments", *values[i:])
        message = run(wasm, "merge", right, left)
        require(message, expected)
        fields = {}
        for line in run(js, "show", message).splitlines():
            label, *parts = line.split()
            fields[label] = int(parts[-1], 0)
        require(fields["count"], 4)
        require(fields["mean"], nearest(s / 4))
        require(fields["variance"], nearest(Fraction(1, 4)))
        require(fields["sample_variance"], nearest(Fraction(1, 3)))
        check_root(Fraction(1, 4), fields["stddev"])
        check_root(Fraction(1, 3), fields["sample_stddev"])
        check_root(q / 4, fields["rms"])
    run(wasm, "merge", expected, frame(1, Fraction(0)), reject=True)
    run(js, "moments", "0x7ff0000000000000", reject=True)
    run(js, "show", seal("rm1:2:1p10:1p0"), reject=True)
    print("Every timestamp split produced one canonical sample and variance 1/3")


def test_calibration(js, wasm):
    t = 1700000000000000
    xs = [t + 3 * k for k in range(4)]
    ys = list(range(4))
    args = [str(v) for pair in zip(xs, ys) for v in pair]
    totals = (sum(xs), sum(x*x for x in xs), sum(ys), sum(y*y for y in ys),
              sum(x*y for x, y in zip(xs, ys)))
    expected = seal("rp1:4:" + ":".join(literal(Fraction(v)) for v in totals))
    for k in range(5):
        left = run(js, "pairs", *args[:2*k])
        right = run(wasm, "pairs", *args[2*k:])
        require(run(js, "merge", right, left), expected)
        require(run(wasm, "merge", left, right), expected)
    for backend in (js, wasm):
        fields = {}
        for line in run(backend, "show", expected).splitlines():
            key, *parts = line.split()
            fields[key] = int(parts[-1], 0)
        require(fields, dict(count=4, covariance=nearest(Fraction(15, 4)),
                             sample_covariance=nearest(5), pearson=nearest(1),
                             slope=nearest(Fraction(1, 3)), intercept=nearest(Fraction(-t, 3))))
    tiny = "0x0000000000000001"
    huge = "0x7fefffffffffffff"
    wide = run(js, "pairs", tiny, tiny, huge, huge)
    if len(wide) <= 4096:
        raise AssertionError("unexpectedly short record")
    require(run(wasm, "merge", wide), wide)
    run(wasm, "--limit", "4096", "merge", wide, reject=True)
    run(js, "--limit", "4096", "pairs", tiny, tiny, huge, huge, reject=True)
    run(js, "pairs", "1", reject=True)
    run(js, "pairs", "1", "0xfff0000000000000", reject=True)
    run(wasm, "merge", expected, run(js, "moments", "1"), reject=True)
    run(wasm, "show", seal("rp1:2:0:1p1:0:1p1:0"), reject=True)
    print("Paired frames preserve both clock calibration coefficients across all splits")


if __name__ == "__main__":
    js, wasm = build("js"), build("wasm-gc")
    test_pair(js, wasm)
    test_pair(wasm, js)
    test_timestamps(js, wasm)
    test_calibration(js, wasm)
    print("Restored both ways, including products below 2^-1074 and above 2^1024")
