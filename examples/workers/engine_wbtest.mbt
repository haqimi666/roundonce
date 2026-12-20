///|
test "a rejected row does not change the next report" {
  let state = create()
  assert_eq(report(state), "null")
  assert_true(add(state, 4.0))
  let before = save(state)
  assert_false(combine(state, create().snapshot()))
  assert_false(combine(state, "rm1:1:0:0:12345678"))
  assert_false(add(state, 0x7ff0000000000000UL.reinterpret_as_double()))
  assert_eq(save(state), before)
  assert_true(combine(state, before))
  assert_eq(state.count(), 2N)
  assert_eq(state.mean(), Some(4.0))
  assert_eq(state.variance(sample=true), Some(0.0))
}

///|
test "text fields distinguish overflow, signed zero and an absent mean" {
  assert_eq(decimal(0x7ff0000000000000UL.reinterpret_as_double()), "Infinity")
  assert_eq(decimal(0xfff0000000000000UL.reinterpret_as_double()), "-Infinity")
  let s = create()
  assert_true(add(s, -1UL.reinterpret_as_double()))
  assert_true(add(s, 0.0))
  assert_eq(decimal(s.mean().unwrap()), "-0")
}
