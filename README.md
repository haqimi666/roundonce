# RoundOnce

The first worker sums `[2^200, 1]`. The second sums `[-2^200]`.
Adding their two rounded subtotals gives **0**. Merging their states gives
**1**, even if a worker has already displayed its subtotal.

RoundOnce accumulates the exact values of binary64 inputs. Choose the batch
size and merge tree independently of the result. It uses only MoonBit core.

## Install from Mooncakes

Run this in your MoonBit module. To try it in an empty directory, first
create a `moon.mod` file with one line, `name = "demo/example"`.

```sh
moon add haqimi666/roundonce@0.1.0
```

Put these two files next to `moon.mod`.

`moon.pkg`

```text
import {
  "haqimi666/roundonce",
}

pkgtype(kind: "executable")
```

`main.mbt`

```mbt
fn main {
  let a = @roundonce.Accumulator::from_array([9007199254740992.0, 1.0])
  let b = @roundonce.Accumulator::from_array([-9007199254740992.0])
  a.merge(b)
  println(a.total())
}
```

Run `moon run .`. It prints `1`. At 2^53, adding 1 to a `Double` would
leave it unchanged. The accumulator keeps that unit until the two large
values cancel.

## Run from a checkout

```sh
git clone https://github.com/haqimi666/roundonce.git
cd roundonce
moon run examples/shards
```

```text
Rounded subtotals: 0
Merged states: 1 over 3 readings
Mean: 0.3333333333333333
```

To use the checkout in another project, place your application and this
repository next to each other. In the application, create a `moon.work`
with `members = [".", "../roundonce"]`. Add
`"haqimi666/roundonce@0.1.0"` to the `import` block in `moon.mod` and
`"haqimi666/roundonce"` to the package imports in `moon.pkg`.
The [reference checker](https://github.com/haqimi666/roundonce/tree/main/checks) is a complete local consumer with the
library one level up.

```mbt
let a = @roundonce.Accumulator::from_array([9007199254740992.0, 1.0])
let b = @roundonce.Accumulator::from_array([0.0])
a.merge(b)
println(a.mean().unwrap()) // 3002399751580331
println(a.total() / 3.0)   // 3002399751580330.5
```

### Try the split yourself

The [offline lab](https://github.com/haqimi666/roundonce/tree/main/lab)
lets you move a batch boundary and compare raw bits. Run
`python lab/build.py` from the checkout, then open
`lab/_build/RoundOnce.html`. It includes the compiled library and five
editable experiments with a Chinese interface.

## Pick a readout

| Need | Call |
| --- | --- |
| One slice | `sum(xs)` or `mean(xs)` |
| Matched slices | `dot(xs, ys)` returns `Ok(value)` or `Err(LengthMismatch)` |
| A running dot product | `add_product(x, y)` or `add_products(xs, ys)` |
| Several chunks | `Accumulator::new()`, then `add(x)` or `add_all(xs)` |
| A partial result for another worker | `merge(other)` on the receiving state |
| A restart or process boundary | `snapshot()` and `Accumulator::restore(text)` |
| A separate branch | `copy()` before adding more terms |
| A display value | `total()`, `mean()` or `count()` at any point |

Assignment shares a mutable state. Give each worker its own accumulator.
Self-merge doubles the number of readings and their sum. Count is a
`BigInt`. An empty sum is +0 and an empty mean is `None`.
A non-empty mean divides the exact sum by the count before rounding.
This works even when the displayed sum overflows.

By default, finite results round to nearest with ties to even. Exact zero becomes +0.
A negative value that rounds to zero keeps its sign. An infinity dominates
finite terms. Opposing infinities or any NaN yield NaN. A NaN payload
may change during conversion. Input order cannot
recover an error already present in a source value or a rounded subtotal.

## Round to the precision you need

For a Float output, converting a rounded Double can introduce a second
rounding error. Take 1, 2^-24 and 2^-80. All three fit in binary32.
Their sum lies just above the midpoint between 1 and the next Float.
A Double readout lands exactly on that midpoint. Converting it to Float
then picks 1 by the even tie rule. Run `moon run examples/precision`.

```text
Via Double: 0x3f800000
Direct:     0x3f800001
Enclosure:  [0x3f800000, 0x3f800001]
```

Use `sum_f32` and `dot_f32` for Float slices. For batches, call
`add_floats` or `add_float_products` on an accumulator. It can mix Float
and Double inputs. All four readouts, `total()`, `mean()`, `total_f32()`
and `mean_f32()`, accept an optional `rounding=` argument.

| Mode | Finite result |
| --- | --- |
| `NearestEven` (default) | Nearest value, ties to even |
| `TowardNegative` | Lower endpoint |
| `TowardPositive` | Upper endpoint |
| `TowardZero` | Endpoint of smaller magnitude |

The endpoints coincide for exact results. At finite overflow the interval
ends at an infinity on one side and the largest magnitude finite number
on the other. An actual infinite input stays infinite under directed
rounding. The interval encloses the reduction of the supplied binary
values. Measurement error and earlier conversions are outside its scope.

## A small residual hidden by multiplication

`moon run examples/residual` evaluates `(1 + h)(1 - h) - 1` with
`h = 2^-27`. The exact residual is `-2^-54`. Rounding the product first
gives 1, leaving a residual of 0.

```mbt
let h = 0x3e40000000000000UL.reinterpret_as_double() // 2^-27
let r = @roundonce.Accumulator::new()
r.add_product(1.0 + h, 1.0 - h)
r.add(-1.0)
println(r.total()) // -5.551115123125783e-17
```

A product counts as one term. For a dot product, `mean()` gives the mean
of the exact products. A length mismatch reports the two sizes and leaves
the destination untouched. Two empty slices give a zero dot product.
Multiplying infinity by zero produces NaN. Finite products can cancel even
if they exceed the Double range or fall below the smallest subnormal.

## Would the same readings trigger the same alarm?

Run `moon run examples/jitter`. Four microsecond timestamps differ from
1,700,000,000,000,000 by 0, 0, 1 and 1. Their sample variance is 1/3 µs².
The example saves one worker's state and restores it before merging. Each
split stays below the 0.36 µs² alarm threshold.

```mbt
let s = @roundonce.Moments::from_array([10.0, 10.0, 11.0, 11.0]).unwrap()
println(s.variance().unwrap())            // 0.25
println(s.variance(sample=true).unwrap()) // 0.3333333333333333
```

`Moments` and `PairedMoments` take finite Doubles and use nearest-even
rounding for statistical readouts. `add` and `add_all` report the
zero-based row of a non-finite value and leave the state unchanged.
`variance()` and `stddev()` default to population statistics. Passing
`sample=true` requires at least two readings. Other readouts except
`total()` and `count()` need at least one. Missing results use `None`.

For count n, sum S and sum of squares Q, the population variance is
`(nQ − S²) / n²`. All terms are exact up to the final division.
`stddev()` and `rms()` compare the unrounded fraction with squared
rounding midpoints. The standard deviation of two opposite maximum
finite values is the maximum finite value even though the variance
would display as infinity.

## Group readings across worker threads

The [Node command](https://github.com/haqimi666/roundonce/tree/main/examples/workers)
reads newline-delimited JSON from files or standard input. Each worker
sends one checkpoint per group in a batch. The coordinator can print
statistics or save the exact states to use alongside the next file.

```sh
cd examples/workers
moon build . --target js --release
node run.mjs --workers 3 --batch 2 example.jsonl
node run.mjs --states example.jsonl
```

## Work with MoonVec arrays

The [MoonVec example](https://github.com/haqimi666/roundonce/tree/main/examples/interop)
collects two non-adjacent channels from a table. Split it across workers,
combine the per-channel sums and compute a weighted dot product with a
broadcast view. The adapter accepts negative strides and transposed views
and returns F32 or F64 arrays. Call `cell(index)` to get a separate
accumulator for one channel.

## Interpolate a counter from two batches

A counter advances every three microseconds. The timestamps start near
1.7 × 10¹⁵. Fit a line, then evaluate it one microsecond after the first
reading. Run `moon run examples/calibration` to see what a pair of
rounded coefficients loses.

```text
Rounded coefficients: 0.375
Direct prediction: 0.3333333333333333
Correlation: 1
```

`PairedMoments` keeps the two sums, two sums of squares and one sum of
products. Call `add(x, y)` or `add_all(xs, ys)` and check the returned
`Result`. Unequal lengths or a non-finite input leave the batch unchanged.
`marginals()` gives independent copies of the two column summaries.

* `covariance()` uses the population divisor. Use `sample=true` for n−1.
* `pearson()` returns `None` if either column is constant or empty.
* `fit_y_on_x()` requires at least two distinct x values. The resulting
  line retains the exact ratio for the slope and intercept. Use
  `line.predict(x)` with a finite input for one rounding at the end.
  `line.slope()` and `line.intercept()` round the coefficients separately.

## Restart in another process

`moon run examples/checkpoint -- sum 1 0.5` prints
`ro1:2:3p-1:107802ba`. Another worker can resume from that line. The
[checkpoint guide](https://github.com/haqimi666/roundonce/blob/main/snapshots.md) walks through a Node to Wasm GC handoff
and specifies the text format, limits and checks for damaged records.

## How it works

Each finite Double has an integer significand and a power of two.
[Words](https://github.com/haqimi666/roundonce/blob/main/words.mbt) adds the significand at its bit offset in an array of
32-bit words, propagating carries as needed. [Products](https://github.com/haqimi666/roundonce/blob/main/product.mbt) use
the low 32 and high 21 bits of each significand. JavaScript splits these
into 16-bit factors for multiplication. The partial products
accumulate at the sum of the two input offsets in units of 2^-2148.
Positive and negative terms have separate arrays. Merging adds the arrays
and the counts. Readout
subtracts the magnitudes, locates the adjacent representable values and
[compares the exact remainder](https://github.com/haqimi666/roundonce/blob/main/rounding.mbt) to half the spacing.

The state holds no input rows. Its width grows with the exponents present
and logarithmically with the number of terms. A single add usually touches a
few words. A long carry or a merge can visit the whole occupied range.
For small, well-scaled inputs where the last bits do not matter, a normal
floating-point loop has less overhead.

## Check the result

```sh
moon check --deny-warn
moon test
moon test --target js --release
python checks/verify.py
python checks/exchange.py
```

The checker sends the original bit patterns and results of 2,048 five-way
reductions to Python, plus two-way dot products, product means and mixed
sums. For each case it also checks the variance and standard deviation
using both divisors, the root mean square, paired covariance, correlation,
line coefficients and a prediction. It reconstructs each
number with standard-library
`Fraction` and compares the final binary64 encodings on Wasm GC and
JavaScript. It also checks the complete dot-product snapshot, including bits
below the rounding point. For both the dot product and its mean the checker
verifies binary32 and binary64 directed bounds, adjacency and tie breaking.
A second calculation uses Float inputs for sums and products, then mixes
them with one Double and compares the exact saved state. Unit tests
also cover non-finite inputs, merging a state with
itself, halfway cases, carry chains and cancellation across the full
exponent range.

## Related work

[Neal's paper](https://arxiv.org/abs/1505.05571) describes exact summation
using superaccumulators. This implementation uses independent positive and
negative word arrays. [fpcomp](https://mooncakes.io/docs/huanguan-Q/fpcomp)
(Apache-2.0) provides error-free transforms and Kahan summation.
[moon_floating](https://github.com/caimeox/mbmath) (Apache-2.0) can retain
an exact finite sum using `RawMpf` arithmetic at precision zero. RoundOnce
packages the state, count, merging and final rounding for Double streams.
The [comparison project](https://github.com/haqimi666/roundonce/tree/main/examples/compare)
calls five published MoonBit libraries. Try splitting four timestamps at
different positions, or compare the cost of a dot product with and without
preconverted multiprecision inputs. These dependencies stay in the example.

[MIT license](https://github.com/haqimi666/roundonce/blob/main/LICENSE)
