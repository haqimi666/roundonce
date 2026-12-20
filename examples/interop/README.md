# Reducing MoonVec views in batches

A recorder stores alternating ID and signal columns. Keep the two
signal columns with a step of two and process the first two rows and the
last row separately. The first signal is `[2^53, 1, -2^53]`, the second
is `[10, 11, 12]`. The example also broadcasts two weights over all rows.

From this directory, run the following commands.

```sh
moon update
moon run run --target wasm-gc --release
moon test . --target js
```

```text
MoonVec sum: [0, 33]
Merged sum:  [1, 33]
Means:       [0.3333333333333333, 11]
Weighted:    [2, 16.5]
```

The first line is the ordinary axis sum in the version below. The first
channel loses one unit when 1 is added to 2^53. The remaining lines come
from the [axis adapter](axis.mbt). It walks logical coordinates through
`NDArray.at` and keeps one RoundOnce accumulator per output cell. It
does not flatten the input to a temporary Double array.

## Reuse the adapter

[The executable](run/main.mbt) imports this local module as `@axes`.
For two slices with a common set of columns:

```mbt
let a = @axes.sums(first, axis=0)
let b = @axes.sums(last, axis=0)
a.merge(b)
let as_doubles = a.totals()
let as_floats = a.totals(dtype=F32)
let upper_means = a.means(rounding=TowardPositive)
let channel = a.cell([0]).snapshot()
```

* `sums` reduces an axis. `dots(x, y, axis=...)` pairs equal-shaped
  arrays and reduces their products. Broadcast explicitly before calling
  `dots`. The mean of products divides by the number of positions.
* The result drops the selected axis. Negative axes count from the end.
  Reducing a vector produces a scalar with shape `[]`. Use `cell([])`
  to copy its accumulator. Copies can be saved and restored independently.
* Inputs and outputs support F32 and F64. The default output is F64.
  Request F32 to round each cell directly from the exact total or mean.
  A reduction over an empty axis has a zero total and raises `EmptyAxis`
  on a mean readout.
* A merge requires the same normalized axis, operation and output shape.
  A rejected merge changes no cell. Reusing the same batch counts it
  again. The application is responsible for matching channel identities.
* For a wide output, process separate column groups to limit the number
  of live accumulators. Logical reads honor nonzero offsets, reversed
  axes and repeated positions in a broadcast. The work scales with the
  logical size even when the underlying buffer is small.

The example uses [MoonVec 0.2.3](https://github.com/moonbitstack/moonvec)
(Apache-2.0) for storage, views, indexing, output arrays and the comparison
sum. It calls the published API in this workspace. The root module depends
only on MoonBit core.
