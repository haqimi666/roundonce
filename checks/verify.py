"""Check the bit pattern of each result with independent rational arithmetic."""
from fractions import Fraction
from pathlib import Path
import struct
import subprocess
import sys


def exact(bits):
    return Fraction.from_float(struct.unpack(">d", bits.to_bytes(8, "big"))[0])


def nearest(value):
    try:
        x = float(value)
    except OverflowError:
        x = float("-inf") if value < 0 else float("inf")
    return int.from_bytes(struct.pack(">d", x), "big")


def check(target):
    command = ["moon", "run", ".", "--target", target, "--release"]
    output = subprocess.check_output(command, cwd=Path(__file__).parent, text=True)
    rows = output.splitlines()
    if len(rows) != 2048:
        raise ValueError(f"expected 2048 rows, got {len(rows)}")
    for i, row in enumerate(rows):
        *raw, total, mean = map(int, row.split())
        s = sum(map(exact, raw), Fraction())
        expected = nearest(s), nearest(s / len(raw))
        if (total, mean) != expected:
            raise AssertionError((i, raw, expected, (total, mean)))
    print(f"{target}: {len(rows)} partitioned sums and means match Fraction")


if __name__ == "__main__":
    for backend in sys.argv[1:] or ["wasm-gc", "js"]:
        check(backend)
