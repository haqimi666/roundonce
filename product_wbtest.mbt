///|
test "full-width products use every word of the exact significand" {
  let full = 0x1fffffffffffffUL
  for x in [0UL, 1UL, 0xffffffffUL, 0x100000000UL, full] {
    for y in [0UL, 1UL, 0xffffffffUL, 0x100000001UL, full] {
      for k in 0..<32 {
        let words = Words::new()
        words.product(x, y, k)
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
