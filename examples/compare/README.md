# What to keep between batches

Run these probes in this directory. The workspace resolves RoundOnce from
the checkout. The other modules come from Mooncakes.

```sh
moon update
moon run run --target wasm-gc --release
moon run run --target js --release
moon test . --target js
moon bench throughput_wbtest.mbt --target js --release
moon bench distribution_wbtest.mbt --target wasm-gc --release
```

## Four timestamps

A worker samples a clock at microsecond resolution. The readings are
`[t, t, t + 1, t + 1]` with `t = 1700000000000000`. All four integers
are exactly representable as Doubles. The sum of squared deviations is 1,
so the sample variance is 1/3 square microsecond.

[jitter](reference.mbt) changes the position of a single split, merges
the two batches, then asks for the sample variance. It saves and restores
the first RoundOnce state before merging. Here are the results on JS and
Wasm GC, displayed to six decimal places.

| Left + right | OnlineStats | StreamingMoments | RoundOnce |
| --- | ---: | ---: | ---: |
| 4 + 0 | 0.375000 | 0.362847 | 0.333333 |
| 2 + 2 | 0.333333 | 0.333333 | 0.333333 |
| 3 + 1 | 0.390625 | 0.362847 | 0.333333 |
| 1 + 3 | 0.348958 | 0.362847 | 0.333333 |

At a threshold of 0.36 the split can change a decision. An application
with a known baseline could subtract it before feeding these readings to
an online estimator. RoundOnce can also take the original readings from
independent workers with no agreed baseline.

## Three smaller probes

* On `[2^200, 1, -2^200]` Kahan returned 0 and Neumaier returned 1.
  `RawMpf::sum` at precision zero and RoundOnce both gave 1. Saving the
  signed mantissa and exponent of the first two terms in RawMpf also
  worked. Converting that subtotal to Double discarded the 1.
* For `h = 2^-27` the dot product `(1+h)(1-h) + (-1)·1` is `-2^-54`.
  `dot_kahan` returned zero. Both precision-zero RawMpf arithmetic and
  RoundOnce retained the residual.
* Let `u` be the smallest positive Double. For the exact fraction
  `3u/4`, MoonNum's `Fraction.to_double()` returned zero. The RoundOnce
  mean of `[u, u, u, 0]` gave `u`, the closer of the two neighbors.

These observations describe the calls below on specific inputs. RawMpf
also supports general high-precision arithmetic. RoundOnce specializes
in accumulating streams and sending resumable summaries between workers.

## Cost for 4,096 input rows

[The benchmark](throughput_wbtest.mbt) repeats `[2^200, 1, -2^200, -0.25]`
for summation and the two residual terms above for the dot product.
It checks both answers before timing. Each measurement includes the final
Double readout. Input generation is outside the timed loop. The last column
also excludes conversion of the arrays to RawMpf.

| Task | RoundOnce (µs) | RawMpf from Double (µs) | RawMpf preconverted (µs) |
| --- | ---: | ---: | ---: |
| JS sum | 196 | 4,050 | 274 |
| JS dot | 430 | 7,970 | 1,670 |
| Wasm GC sum | 41 | 1,320 | 520 |
| Wasm GC dot | 110 | 4,510 | 2,130 |

Numbers are medians of three release benchmark means on a Ryzen 7 8845HS,
Windows, MoonBit compiler 1.0.0-rc2+ca74ebe6d and Node 24.23.0 for JS.
Repeated small significands favor short carry chains. The
[second benchmark](distribution_wbtest.mbt) exercises full significands,
mixed signs, a wider exponent range and short inputs.

## Modules used by this example

| Module | License | Calls |
| --- | --- | --- |
| [fpcomp 0.1.2](https://mooncakes.io/docs/huanguan-Q/fpcomp) | Apache-2.0 | Kahan sum |
| [moonScienceCore 0.6.0](https://github.com/ks250206/moonScienceCore) | MIT | Neumaier sum, compensated dot, OnlineStats |
| [moon_floating 0.4.0](https://github.com/caimeox/mbmath) | Apache-2.0 | RawMpf arithmetic and conversion |
| [MoonNum 0.4.2](https://github.com/moonbitstack/moonnum) | Apache-2.0 | Fraction arithmetic and conversion |
| [robust_stats 0.2.2](https://github.com/hxiuzheng/moon-robust-stats) | Apache-2.0 | StreamingMoments |

This example imports the published APIs. The core library has no dependency
on these packages.
