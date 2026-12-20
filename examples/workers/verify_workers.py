"""Exercise real Node workers and independently encode each expected frame."""
from collections import defaultdict
from fractions import Fraction
import json
import math
from pathlib import Path
import random
import struct
import subprocess
import sys
from uuid import uuid4

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1] / "checks"))
from verify import check_root, literal, nearest, seal


def run(data, *args, error=None):
    proc = subprocess.run(["node", "run.mjs", *args], cwd=HERE, input=data,
                          capture_output=True, timeout=60)
    if error is not None:
        if proc.returncode != 2 or proc.stdout or error not in proc.stderr.decode("utf8"):
            raise AssertionError((args, proc.returncode, proc.stdout[:100], proc.stderr))
        return
    if proc.returncode or proc.stderr:
        raise AssertionError((args, proc.returncode, proc.stderr))
    return proc.stdout


def encode(rows):
    return b"".join((json.dumps(row, ensure_ascii=False, separators=(",", ":"),
                                allow_nan=False) + "\n").encode("utf8") for row in rows)


def make_data():
    rng = random.Random(592032)
    keys = ["__proto__", "meter", "time", "计时器", "sensor\nA", "", "𝄞", "\ue000", "α"]
    rows = []
    for i in range(4097):
        key = keys[i % len(keys)]
        if i % 5 == 0:
            x = rng.choice([1.0, -1.0, 5e-324, -5e-324, 2.0**1023, -(2.0**1023)])
        elif i % 5 == 1:
            x = 1700000000000000.0 + rng.randrange(5)
        else:
            x = math.ldexp(rng.random()-0.5, rng.randrange(-1073, 1024))
        rows.append([key, x])
    rows.extend([["singleton", -0.0], ["tiny", -5e-324], ["tiny", 0.0],
                 ["clock", 1700000000000000.0], ["clock", 1700000000000001.0],
                 ["overflow", 2.0**1023], ["overflow", 2.0**1023]])
    return rows


def reference(rows):
    # JavaScript sorts strings by UTF-16 code units.
    by_key = defaultdict(list)
    for key, value in rows:
        by_key[key].append(Fraction.from_float(value))
    frames = []
    expected = {}
    for key in sorted(by_key, key=lambda s: s.encode("utf-16-be")):
        xs = by_key[key]
        n = len(xs)
        s = sum(xs, Fraction())
        q = sum(x*x for x in xs)
        frames.append([key, seal(f"rm1:{n}:{literal(s)}:{literal(q)}")])
        center = s / n
        diff = sum((x-center)**2 for x in xs)
        expected[key] = (n, s, center, diff, q)
    return encode(frames), expected


def bits(text):
    return int.from_bytes(struct.pack(">d", float(text)), "big")


def check_report(data, expected):
    rows = list(map(json.loads, data.decode("utf8").rstrip("\n").split("\n")))
    if [key for key, _ in rows] != list(expected):
        raise AssertionError("wrong key order or group count")
    for key, obj in rows:
        n, total, mean, diff, q = expected[key]
        if obj["count"] != str(n):
            raise AssertionError((key, obj))
        for field, want in [("sum", total), ("mean", mean), ("variance", diff/n)]:
            if bits(obj[field]) != nearest(want):
                raise AssertionError((key, field, obj[field]))
        if n == 1:
            if "sample_variance" in obj:
                raise AssertionError((key, obj))
        elif bits(obj["sample_variance"]) != nearest(diff/(n-1)):
            raise AssertionError((key, "sample variance"))
        check_root(diff/n, bits(obj["stddev"]))
        check_root(q/n, bits(obj["rms"]))


def same(actual, expected):
    if actual != expected:
        raise AssertionError((actual[:160], expected[:160]))


def main():
    rows = make_data()
    frames, truth = reference(rows)
    report = run(encode(rows), "--workers", "1")
    check_report(report, truth)
    for threads, size in [(1, 101), (2, 17), (5, 37)]:
        random.Random(size).shuffle(rows)
        raw = encode(rows).replace(b"\n", b"\r\n").rstrip(b"\r\n")
        opts = ["--workers", str(threads), "--batch", str(size)]
        same(run(raw, "--states", *opts), frames)
        same(run(raw, *opts), report)
    one, two, three = (run(encode(rows[i::3]), "--states") for i in range(3))
    same(run(three + one + two, "--states", "--batch", "1"), frames)
    same(run(two + encode(rows[::3]) + three, "--batch", "2"), report)
    sample = (HERE / "example.jsonl").read_bytes()
    same(run(sample, "example.jsonl", "-"), run(sample + sample))
    path = HERE / "_build" / ("state-" + uuid4().hex + ".jsonl")
    run(b"invalid", "--save-states", path, error="line 1")
    if path.exists():
        raise AssertionError("created a state file after an input error")
    same(run(sample, "--save-states", path), b"")
    same(run(b"", path), run(sample))
    run(b"", "--save-states", path, error="EEXIST")
    same(path.read_bytes(), run(sample, "--states"))
    run(b"", "--save-states", error="new file path")
    run(b"", "--states", "--save-states", path, error="node run.mjs")
    same(run(b"\n  \n"), b"")
    # Force a multibyte character across a read boundary.
    prefix = b" " * 65533
    same(run(prefix + encode([["江", 2.0]])), run(encode([["江", 2.0]])))
    for bad in (b"null", b'["x",1e999]', b'["x",true]', b"{}",
                b'["x","rm1:1:0:0:12345678"]', b'["x",null]', b"oops"):
        run(b'["x",1]\n\n' + bad, "--batch", "1", error="line 3")
    run(b'["x",1]\n["\xff",2]', error="line 2 contains invalid utf-8")
    # A temporary worker total may outgrow the public record limit.
    frame = seal("rm1:" + "9"*4079 + ":0:0")
    if len(frame) != 4096:
        raise AssertionError("wrong test boundary")
    pair = encode([["z", frame], ["z", frame]])
    same(run(pair, "--batch", "1"), run(pair, "--batch", "2"))
    for size in ("1", "2"):
        run(encode([["a", 1]]) + pair, "--states", "--batch", size, error="4096")
    run(encode([["z", seal("rm1:" + "9"*4080 + ":0:0")]]), error="line 1")
    run(encode([["x", seal("rm1:0:0:0")]]), error="line 1")
    run(b"", "--workers", "0", error="--workers")
    run(b"", "--batch", "1e3", error="--batch")
    run(b"", "-", "-", error="stdin")
    print(f"{len(rows)} readings, {len(truth)} groups, 1/2/5 workers, exact frames and matching reports")


if __name__ == "__main__":
    main()
