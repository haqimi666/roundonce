# Checkpoints for separate workers

A worker can send one line instead of a column of observations. Save
`state.snapshot()`. The receiver calls `@roundonce.Accumulator::restore(text)`,
checks the result, then merges the restored state. Restored data can also
receive new observations. Checkpoints with equal exact totals and counts
are byte-for-byte identical even when their inputs arrived in different orders.

## Try the command line

Generate two states with different backends.

```sh
moon run examples/checkpoint --target js -- sum 9007199254740992 1
moon run examples/checkpoint --target wasm-gc -- sum -9007199254740992
```

The two outputs below include the low bit the rounded subtotal would lose.

```text
ro1:2:20000000000001p0:3ca004fc
ro1:1:-1p53:131502ee
```

Combine them in a fresh process. Running the final command in Node reads
the result produced by Wasm GC.

```sh
moon run examples/checkpoint --target wasm-gc -- merge ro1:2:20000000000001p0:3ca004fc ro1:1:-1p53:131502ee
moon run examples/checkpoint --target js -- show ro1:3:1p0:0dc0028b
```

```text
count 3
sum 1 0x3ff0000000000000
mean 0.3333333333333333 0x3fd5555555555555
```

The `products` command takes alternating factors, so
`products 2 3 -4 5` accumulates 2 × 3 − 4 × 5. For an exact input bit
pattern use `0x` followed by 16 hexadecimal digits. Decimal arguments
are converted to Double before accumulation. A malformed argument or
rejected state gives a diagnostic and exit code 2 in the executable.

## Timestamps split between workers

Run `moon run examples/checkpoint -- moments 1700000000000000 1700000000000000`
for one worker and run the same command with both values increased by
one for the other. Use `merge` on their two output lines and `show` on
the result. The sample variance is 1/3 and the population variance is 1/4.
The [jitter example](examples/jitter/main.mbt) also tries unequal splits.
A merge rejects mixed kinds of records.

## Wire format

One ASCII record, no whitespace or newline. The header `ro1` identifies
an accumulator and the format version. The example program adds a newline
when printing a record.

```text
ro1:<term count>:<exact value>:<check>
```

* Term count is an unsigned decimal integer with no leading zeros except
  for zero itself. It includes zeros, non-finite inputs and each product
  as one term. An empty state must have value `0`.
* The value is `0`, `+inf`, `-inf`, `nan` or `[-]HpE`. H is an odd
  positive integer in lowercase hexadecimal, without leading zeros.
  E is a decimal exponent with an optional negative sign. No leading
  zeros, plus sign or negative zero. The value is ±H × 2^E.
  For example, `-3p-1` means −1.5. Zero and non-finite values have a
  single encoding per category.
* The check is the Adler-32 of all ASCII bytes before the last colon,
  written as eight lowercase hex digits. For example, the empty state is
  `ro1:0:0:08d001e7`. Python's `zlib.adler32` also computes this field.
* The smallest allowed exponent is −2148. A finite magnitude cannot
  exceed the count times the square of the largest finite Double.
  The reader bounds exponents before shifting any integer.

The sample version uses one shared count followed by two exact values.

```text
rm1:<count>:<sum>:<sum of squares>:<check>
```

Both fields must be finite. The reader checks the scalar grid, nonnegative
sum of squares, matching parity in integer units, nonnegative spread
`nQ − S²` and consistency of singleton and constant samples. For two readings,
the sum and squared difference must reconstruct two binary64 values.
For larger samples the reader checks necessary conditions, without
proving that a given set of observations exists.

The paired version records both columns and the sum of products.

```text
rp1:<count>:<sum x>:<sum x²>:<sum y>:<sum y²>:<sum xy>:<check>
```

Try `moon run examples/checkpoint -- pairs 0 5 3 6` for the two points
(0, 5) and (3, 6). The same `merge` and `show` commands work for these
records. Each column passes the one-column checks. Additionally, put
`D = n·sum(xy) − sum(x)·sum(y)`. Its square must be at most the product
of the two spreads. Equality is required for at most two rows. For three
rows, the determinant of the Gram matrix of the integer columns 1, x, y
must be a square (x and y are measured in units of 2^-1074). These
necessary checks cannot prove that a batch of three or more rows exists.

The fitted slope is D divided by the spread of x. Pearson correlation divides D by the
square root of the product of the spreads.

The default read limit is 4,096 UTF-16 code units for `ro1` and `rm1`
and 8,192 for `rp1`, enough for the full product range and practical counts. For very large counts produced by
repeated self-merges, choose a suitable `limit=` on restore. The writer
does not truncate the state. The example command applies the limit to
both input and output. Put `--limit 8192` before a command to allow
larger records, for example `--limit 8192 merge STATE1 STATE2`.
An oversized result is rejected before printing. Expect `TooLong`, `BadFormat`,
`BadChecksum` or `OutOfRange` on rejected records.

The check catches common transmission errors. It cannot prove the origin
of a state or that the declared observations took place. Keep the
partition ID and delivery log in the surrounding system. Merging a
checkpoint twice contributes its observations twice. An empty batch and
a batch whose terms cancel have the same total but different counts.

Run `python checks/exchange.py` from a checkout to cross-check both
directions against independently encoded states.
