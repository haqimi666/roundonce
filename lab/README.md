# RoundOnce floating-point lab

The lab is an offline Chinese-language interface to the MoonBit library.
Try the same inputs on both sides of a batch boundary. Select a preset,
drag the divider or use the arrow keys, then inspect the result words and
the checkpoints produced by the two batches.

From the repository root:

```sh
cd lab
python build.py
node --test verify.mjs
```

Open `_build/RoundOnce.html` in a modern browser with JavaScript enabled.
The build needs MoonBit and Python 3.11 or newer. The automated checks
also use Node 20 or later. No package install or running web server is
needed to open the generated file.

## What is compared

| Preset | Comparison | RoundOnce readout |
| --- | --- | --- |
| 分批求和 | Binary64 subtotals added together | Total of merged accumulators |
| 微秒抖动 | Welford updates and a parallel merge | Sample variance from exact moments |
| 点积残差 | Rounded products and subtotals | One rounding after the last product |
| 单精度输出 | Binary64 additions then a cast to Float | One rounding to binary32 |
| 时钟校准 | A rounded slope and intercept | A prediction from the same fit with exact coefficients |

[The MoonBit engine](engine.mbt) saves, restores and merges both batches
at every split, including the empty batches at the ends. The interface
compares the complete merged records and result bits. The two rows of
colored blocks display sign, exponent and fraction from most to least
significant bit. Hexadecimal words show the full encoding.

The jitter preset tests whether the displayed sample variance exceeds
0.36 µs². A negative variance or NaN in the comparison is marked
**无法判断** (invalid). Positive infinity exceeds the threshold.

## Replay a case

Enter 2 to 12 rows. Use one number per line, or two whitespace-separated
numbers for a dot product or a fit. Inputs are parsed into finite binary64
values and passed to the engine as 16-digit hex words. A nonzero input
that would become zero is rejected. Approximate labels in the selector
are for navigation. The main readouts show the result and its bit pattern.
Switching presets keeps your edits, including unfinished inputs, until
you reload the page. **恢复示例** resets the selected preset.

**导出实验** saves a JSON file with the data, cut, query, results and exact
states. **载入文件** reruns all splits from the input and ignores the saved
results. If you change the input or the split while the file is loading,
your change takes precedence. The records in the disclosure panel are also accepted by
[the checkpoint example](../snapshots.md).
