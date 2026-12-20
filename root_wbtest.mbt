///|
test "Newton iteration straddles squares for all relevant bit widths" {
  assert_eq(floor_root(0N), 0N)
  for shift in 0..<=52 {
    let n = (1N << shift) + 1N
    assert_eq(floor_root(n * n - 1N), n - 1N)
    assert_eq(floor_root(n * n), n)
    assert_eq(floor_root(n * n + 1N), n)
    assert_eq(floor_root((n + 1N) * (n + 1N) - 1N), n)
  }
}

///|
test "the exact midpoint is compared before taking a root" {
  let even = (1N << 53) + 1N
  let odd = even + 2N
  let one = 0x3ff0000000000000UL
  assert_eq(rounded_root(even * even, 1N, -106).reinterpret_as_uint64(), one)
  assert_eq(
    rounded_root(even * even + 1N, 1N, -106).reinterpret_as_uint64(),
    one + 1UL,
  )
  assert_eq(
    rounded_root(odd * odd, 1N, -106).reinterpret_as_uint64(),
    one + 2UL,
  )
  assert_eq(
    rounded_root(odd * odd - 1N, 1N, -106).reinterpret_as_uint64(),
    one + 1UL,
  )
  assert_eq(rounded_root(1N, 4N, -2148).reinterpret_as_uint64(), 0UL)
  assert_eq(rounded_root(9N, 4N, -2148).reinterpret_as_uint64(), 2UL)
  let top = (1N << 54) - 1N
  assert_true(rounded_root(top * top, 1N, 1940).is_pos_inf())
  assert_eq(
    rounded_root(top * top - 1N, 1N, 1940).reinterpret_as_uint64(),
    0x7fefffffffffffffUL,
  )
}

///|
test "inconsistent moments are rejected even with a valid check field" {
  for
    body in [
      "rm1:2:0:1p0", "rm1:1:1p0:0", "rm1:2:1p0:-1p0", "rm1:1:1p0:3p0", "rm1:1:0:1p0",
      "rm1:2:1p-2148:1p0", "rm1:2:20000000000001p1:400000000000040000000000001p1",
      "rm1:1:nan:nan", "rm1:2:0:1p-2148", "rm1:2:1p10:1p0", "rm1:1:1p1024:1p2047",
    ] {
    assert_true(Moments::restore(seal(body)) is Err(OutOfRange))
  }
}
