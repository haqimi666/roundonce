///|
fn f32(word : UInt32) -> Float {
  Float::reinterpret_from_uint(word)
}

///|
test "an exact result above a binary32 midpoint survives binary64 double rounding" {
  let one = f32(0x3f800000U)
  let half = f32(0x33800000U)
  let small = f32(0x17800000U)
  let state = @roundonce.Accumulator::new()
  assert_eq(state.mean_f32(), None)
  state.add_floats([one, half, small])
  let saved = state.snapshot()
  assert_eq(Float::from_double(state.total()), one)
  assert_eq(state.total_f32().reinterpret_as_uint(), 0x3f800001U)
  assert_eq(state.total_f32(rounding=TowardZero), one)
  assert_eq(@roundonce.sum_f32([one, half, small]), state.total_f32())
  let dot = @roundonce.dot_f32([one, half, small], [one, one, one]).unwrap()
  assert_eq(dot, state.total_f32())
  assert_eq(@roundonce.dot_f32([], []).unwrap().reinterpret_as_uint(), 0U)
  assert_true(state.add_float_products([half], [one, one]) is Err(_))
  assert_true(@roundonce.dot_f32([one], []) is Err(_))
  assert_eq(state.snapshot(), saved)
}

///|
test "the Float mean divides before conversion" {
  let half = f64(0x3e70000000000000UL)
  let state = @roundonce.Accumulator::from_array([
    4.0,
    4.0 * half,
    f64(1UL),
    0.0,
  ])
  assert_eq(
    Float::from_double(state.mean().unwrap()).reinterpret_as_uint(),
    0x3f800000U,
  )
  assert_eq(state.mean_f32().unwrap().reinterpret_as_uint(), 0x3f800001U)
  let negative = @roundonce.Accumulator::from_array([-1.0, 0.0, 0.0])
  assert_eq(
    negative.mean_f32(rounding=TowardPositive).unwrap().reinterpret_as_uint(),
    0xbeaaaaaaU,
  )
  assert_eq(
    negative.mean_f32(rounding=TowardNegative).unwrap().reinterpret_as_uint(),
    0xbeaaaaabU,
  )
  assert_eq(
    bits(negative.mean(rounding=TowardPositive).unwrap()),
    0xbfd5555555555555UL,
  )
  assert_eq(
    bits(negative.mean(rounding=TowardNegative).unwrap()),
    0xbfd5555555555556UL,
  )
}

///|
test "probe both ends of every binary32 exponent at and around a midpoint" {
  let tiny = f64(1UL)
  for exponent in 0..<255 {
    for fraction in [0U, 1U, 0x7ffffeU, 0x7fffffU] {
      let lo = (exponent.reinterpret_as_uint() << 23) | fraction
      let hi = lo + 1U
      let a = f32(lo).to_double()
      let b = if hi == 0x7f800000U {
        f64(0x47f0000000000000UL)
      } else {
        f32(hi).to_double()
      }
      let middle = (a + b) * 0.5
      for (delta, expected) in [(-tiny, lo), (0.0, lo + (lo & 1U)), (tiny, hi)] {
        let pos = @roundonce.Accumulator::from_array([middle, delta])
        assert_eq(pos.total_f32().reinterpret_as_uint(), expected)
        assert_eq(
          pos.total_f32(rounding=TowardNegative).reinterpret_as_uint(),
          lo,
        )
        assert_eq(
          pos.total_f32(rounding=TowardPositive).reinterpret_as_uint(),
          hi,
        )
        let neg = @roundonce.Accumulator::from_array([-middle, -delta])
        assert_eq(neg.total_f32().reinterpret_as_uint(), expected | 0x80000000U)
        assert_eq(
          neg.total_f32(rounding=TowardPositive).reinterpret_as_uint(),
          lo | 0x80000000U,
        )
        assert_eq(
          neg.total_f32(rounding=TowardNegative).reinterpret_as_uint(),
          hi | 0x80000000U,
        )
      }
    }
  }
}

///|
test "directed reads distinguish out-of-range finite sums from infinity" {
  let high = f64(0x7fefffffffffffffUL)
  let pos = @roundonce.Accumulator::from_array([high, high])
  let neg = @roundonce.Accumulator::from_array([-high, -high])
  assert_true(pos.total(rounding=TowardPositive).is_pos_inf())
  assert_eq(pos.total(rounding=TowardNegative), high)
  assert_eq(neg.total(rounding=TowardPositive), -high)
  assert_true(neg.total(rounding=TowardNegative).is_neg_inf())
  assert_eq(pos.total_f32(rounding=TowardZero), f32(0x7f7fffffU))
  assert_eq(neg.total_f32(rounding=TowardZero), f32(0xff7fffffU))
  assert_eq(pos.mean(rounding=TowardPositive), Some(high))
  let inf = f32(0x7f800000U)
  assert_eq(@roundonce.sum_f32([inf], rounding=TowardZero), inf)
  assert_true(@roundonce.dot_f32([inf], [f32(0U)]).unwrap().is_nan())
  pos.merge(neg)
  assert_eq(pos.total_f32(rounding=TowardNegative).reinterpret_as_uint(), 0U)
  assert_eq(bits(pos.total(rounding=TowardNegative)), 0UL)
}

///|
test "a nonzero product below both formats retains its signed bounds" {
  let state = @roundonce.Accumulator::new()
  state.add_product(-f64(1UL), f64(1UL))
  assert_eq(bits(state.total(rounding=TowardPositive)), 0x8000000000000000UL)
  assert_eq(bits(state.total(rounding=TowardNegative)), 0x8000000000000001UL)
  assert_eq(
    state.total_f32(rounding=TowardPositive).reinterpret_as_uint(),
    0x80000000U,
  )
  assert_eq(
    state.total_f32(rounding=TowardNegative).reinterpret_as_uint(),
    0x80000001U,
  )
}
