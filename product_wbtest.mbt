///|
test "full-width products use every word of the exact significand" {
  let full = 0x1fffffffffffffUL
  for x in [0UL, 1UL, 0xffffffffUL, 0x100000000UL, full] {
    for y in [0UL, 1UL, 0xffffffffUL, 0x100000001UL, full] {
      for k in 0..<32 {
        let words = Words::new()
        words.product(
          x.to_uint(),
          (x >> 32).to_uint(),
          y.to_uint(),
          (y >> 32).to_uint(),
          k,
        )
        assert_eq(
          words.value(),
          (BigInt::from_uint64(x) * BigInt::from_uint64(y)) << k,
        )
      }
    }
  }
}

///|
test "the exact accumulator unit is the smallest product" {
  let u = 1UL.reinterpret_as_double()
  let state = Accumulator::new()
  state.add_product(u, u)
  assert_eq(state.coefficient(), 1N)
  state.add_product(-u, 1.0)
  assert_eq(state.coefficient(), 1N - (1N << 1074))
}

///|
test "partial products agree with unbounded integer addition before rounding" {
  let mut seed = 0x8ebc6af09c88c6e3UL
  let draw = fn() {
    seed = seed ^ (seed << 13)
    seed = seed ^ (seed >> 7)
    seed = seed ^ (seed << 17)
    seed & 0x1fffffffffffffUL
  }
  let combined = Words::new()
  let mut expected = 0N
  for i in 0..<4096 {
    let x = draw()
    let y = draw()
    let shift = i * 121 % 4091
    combined.product(
      x.to_uint(),
      (x >> 32).to_uint(),
      y.to_uint(),
      (y >> 32).to_uint(),
      shift,
    )
    expected += (BigInt::from_uint64(x) * BigInt::from_uint64(y)) << shift
    if i % 31 == 0 {
      assert_eq(combined.value(), expected)
    }
  }
  assert_eq(combined.value(), expected)
}
