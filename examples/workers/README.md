# Grouped readings across Node workers

Each input line is a pair. The first field is a group name and the second
is a finite JSON number or a saved group state. Use UTF-8. Files can mix
new readings and previous checkpoints.

```json
["elapsed_us",1700000000000000]
["residual",9007199254740992]
```

## Run the sample

Use Node 20 or later and the MoonBit toolchain. Run these commands in
`examples/workers`. The JavaScript modules use only Node built-ins.
The optional verification script uses Python 3.11 or newer.

```sh
moon build . --target js --release
node run.mjs --workers 3 --batch 2 example.jsonl
node run.mjs --states example.jsonl
python verify_workers.py
```

The report and the saved states refer to the same groups. In [the sample](example.jsonl)
the four timestamps give a sample variance of 1/3. The three residuals
add up to 1, including when the first two readings are in another batch.

| Option | Meaning |
| --- | --- |
| `--workers N` | Up to N worker threads. Default 2, allowed 1 to 32 |
| `--batch N` | Up to N nonblank rows per work item. Default 1,024, allowed 1 to 65,536 |
| `--states` | Write reusable `[group, "rm1:..."]` records |
| `--save-states NEW` | Create a new UTF-8 checkpoint file. An existing path is refused |
| `file ...` | Read these paths in order. No paths or one `-` selects standard input |

## Add the next file

For your own files named `morning.jsonl` and `evening.jsonl`, save each
morning group and pass those states alongside the evening readings. In Bash or PowerShell 7, use `&&`
to resume only if the first command succeeds.

```sh
node run.mjs --save-states morning.states morning.jsonl && node run.mjs morning.states evening.jsonl
```

Check the exit code of the writer before reading its output. A shell
pipeline may report success for the last command when the first failed.
`--save-states` encodes the full checkpoint file in memory before opening
the new path. A storage error may leave an incomplete file.

Supplying a file twice counts its rows twice. Keep track of which files
are already represented in a checkpoint. Each input checkpoint must be
nonempty and fit the [rm1 limit](../../snapshots.md) of 4,096 characters.
Internal worker counts can grow beyond this. If a final checkpoint is too
long, `--states` reports an error before emitting records. The default
report can still be printed.

## Output and costs

* The report has one `[group, object]` per line, sorted by the UTF-16
  code units of the group name. Values are decimal strings. This keeps
  counts exact and can represent `"-0"`, `"Infinity"` and `"-Infinity"`.
  `variance` and `stddev` use the population divisor. A singleton omits
  `sample_variance`.
* JSON numbers are first parsed as binary64. Large integer IDs belong
  in the group string. Blank lines are skipped. A bad row, invalid UTF-8
  or unreadable input terminates the run with status 2 before any report.
* Each worker builds one MoonBit `Moments` per group in its current
  batch. The coordinator receives exact snapshots and merges them into
  one state per group. It reads up to one batch per active worker before
  collecting results. Memory depends on group count, batch size, row
  length and state sizes. For short files, worker startup and encoding
  may dominate the arithmetic.
* The [checker](verify_workers.py) compares three worker configurations
  with rational arithmetic. It also tries reordered files, a restart,
  repeated groups, extreme magnitudes, malformed input and large counts.
