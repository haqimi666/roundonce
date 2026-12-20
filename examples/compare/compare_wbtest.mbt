///|
test "retaining the full finite subtotal works in either representation" {
  let high_bit = 0x4c70000000000000UL.reinterpret_as_double()
  for pivot in [high_bit, -high_bit] {
    let batch = roundtrip(high(pivot).add(high(1.0), 0, Nearest))
    let merged = batch.add(high(-pivot), 0, Nearest).to_double()
    let state = @roundonce.Accumulator::from_array([pivot, 1.0])
    let resumed = @roundonce.Accumulator::restore(state.snapshot()).unwrap()
    resumed.add(-pivot)
    assert_eq(merged, 1.0)
    assert_eq(merged, resumed.total())
    assert_eq(high_sum(convert([pivot, 1.0, -pivot])), merged)
  }
}

///|
test "precision zero retains products outside the binary64 range" {
  let max = 0x7fefffffffffffffUL.reinterpret_as_double()
  let eps = 0x3e40000000000000UL.reinterpret_as_double()
  for
    (xs, ys) in [
      ([max, max, 1.0], [max, -max, 1.0]),
      ([1.0 + eps, -1.0], [1.0 - eps, 1.0]),
    ] {
    assert_eq(
      @roundonce.dot(xs, ys).unwrap(),
      high_dot(convert(xs), convert(ys)),
    )
  }
}

///|
test "all splits agree with the exact sample variance" {
  for i in 0..<=4 {
    let (_, _, v) = jitter(i)
    assert_eq(v, 1.0 / 3.0)
  }
}
