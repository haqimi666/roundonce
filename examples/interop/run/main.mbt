///|
fn display(x : @moonvec.NDArray) -> String raise @moonvec.Refused {
  "[" + x.to_doubles().map(v => v.to_string()).join(", ") + "]"
}

///|
/// Columns 1 and 3 contain the two signals. The skipped columns are IDs.
fn demo() -> Unit raise @moonvec.Refused {
  let t = 9007199254740992.0
  let rows = @moonvec.from_doubles(
    [101.0, t, 201.0, 10.0, 102.0, 1.0, 202.0, 11.0, 103.0, -t, 203.0, 12.0],
    [3, 4],
  )
  let channels = @moonvec.slice(rows, [All, @moonvec.span(1, 4, step=2)])
  let left = @axes.sums(channels[:2], axis=0)
  let right = @axes.sums(channels[2:], axis=0)
  let ordinary = @moonvec.sum(channels, axis=0)
  println("MoonVec sum: \{display(ordinary)}")
  left.merge(right)
  println("Merged sum:  \{display(left.totals())}")
  println("Means:       \{display(left.means())}")
  let weights = @moonvec.broadcast_to(@moonvec.array([2.0, 0.5]), [3, 2])
  let weighted = @axes.dots(channels, weights, axis=0)
  println("Weighted:    \{display(weighted.totals())}")
}

///|
fn main {
  try! demo()
}
