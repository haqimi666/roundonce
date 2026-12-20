///|
fn restored(text : String) -> @roundonce.Accumulator {
  match @roundonce.Accumulator::restore(text) {
    Ok(state) => state
    Err(_) => abort("invalid fixture")
  }
}

///|
test "versioned examples are stable across targets" {
  let empty = @roundonce.Accumulator::new()
  assert_eq(empty.snapshot(), "ro1:0:0:08d001e7")
  assert_eq(restored(empty.snapshot()).mean(), None)
  let a = @roundonce.Accumulator::from_array([1.0, 0.5])
  assert_eq(a.snapshot(), "ro1:2:3p-1:107802ba")
  assert_eq(restored(a.snapshot()).mean(), Some(0.75))
  let b = @roundonce.Accumulator::from_array([-1.5])
  assert_eq(b.snapshot(), "ro1:1:-3p-1:130b02e6")
  assert_eq(restored(b.snapshot()).total(), -1.5)
  a.merge(b)
  assert_eq(a.total(), 0.0)
  assert_eq(restored(a.snapshot()).count(), 3N)
}

///|
test "the same count and exact total give the same bytes" {
  let high = f64(0x7fefffffffffffffUL)
  let a = @roundonce.Accumulator::from_array([high, -high, 0.0])
  let b = @roundonce.Accumulator::from_array([1.0, 0.0, -1.0])
  assert_eq(a.snapshot(), b.snapshot())
  let u = f64(1UL)
  a.add_product(u, u)
  b.add_product(u, u)
  assert_eq(a.snapshot(), b.snapshot())
  assert_eq(restored(a.snapshot()).snapshot(), b.snapshot())
  let c = @roundonce.Accumulator::new()
  c.add_product(u, u)
  assert_eq(c.snapshot(), "ro1:1:1p-2148:19c60355")
  let d = restored(c.snapshot())
  d.add_product(u, 0.5)
  assert_eq(bits(d.total()), 1UL)
}

///|
test "serialized totals above the overflow threshold can cancel later" {
  let high = f64(0x7fefffffffffffffUL)
  let a = @roundonce.Accumulator::new()
  a.add_product(high, high)
  assert_true(a.total().is_pos_inf())
  let b = restored(a.snapshot())
  b.add_product(1UL.reinterpret_as_double(), 1UL.reinterpret_as_double())
  let c = restored(b.snapshot())
  c.add_product(high, -high)
  c.add_product(f64(1UL), 0.5)
  assert_eq(bits(c.total()), 1UL)
  assert_eq(c.count(), 4N)
}

///|
test "non-finite tags survive across a process boundary" {
  let a = restored("ro1:1:+inf:10f40320")
  assert_true(a.total().is_pos_inf())
  a.add(f64(0xfff0000000000000UL))
  assert_eq(a.snapshot(), "ro1:2:nan:0e9202f6")
  assert_true(restored(a.snapshot()).mean().unwrap().is_nan())
  let b = @roundonce.Accumulator::from_array([f64(0xfff0000000000000UL)])
  assert_true(restored(b.snapshot()).total().is_neg_inf())
}

///|
test "large counts are exact and the size budget includes the checksum" {
  let a = @roundonce.Accumulator::from_array([1.25])
  for _ in 0..<150 {
    a.merge(a)
  }
  let text = a.snapshot()
  let b = restored(text)
  assert_eq(b.count(), 1N << 150)
  assert_eq(b.mean(), Some(1.25))
  assert_true(
    @roundonce.Accumulator::restore(text, limit=text.length()) is Ok(_),
  )
  assert_true(
    @roundonce.Accumulator::restore(text, limit=text.length() - 1)
    is Err(TooLong),
  )
  assert_true(@roundonce.Accumulator::restore("0".repeat(4097)) is Err(TooLong))
}

///|
test "truncated and changed snapshots are rejected" {
  let text = "ro1:1:1p0:0db60289"
  for i in 0..<text.length() {
    assert_true(@roundonce.Accumulator::restore(text[:i].to_owned()) is Err(_))
  }
  assert_true(
    @roundonce.Accumulator::restore("ro1:2:1p0:0db60289") is Err(BadChecksum),
  )
  assert_true(
    @roundonce.Accumulator::restore("ro1:1:1p0:0db60288") is Err(BadChecksum),
  )
}
