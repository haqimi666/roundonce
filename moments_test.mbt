///|
fn sample_of(xs : ArrayView[Double]) -> @roundonce.Moments {
  match @roundonce.Moments::from_array(xs) {
    Ok(state) => state
    Err(_) => abort("expected finite input")
  }
}

///|
test "all ordered shard boundaries preserve the microsecond variance" {
  let t = 1700000000000000.0
  let v = [t, t, t + 1.0, t + 1.0]
  let expected = sample_of(v).snapshot()
  for i in 0..<=4 {
    for j in i..<=4 {
      let first = sample_of(v[:i])
      let middle = sample_of(v[i:j])
      let last = sample_of(v[j:])
      guard @roundonce.Moments::restore(middle.snapshot()) is Ok(other) else {
        fail("failed handoff")
      }
      last.merge(first)
      last.merge(other)
      assert_eq(last.count(), 4N)
      assert_eq(last.snapshot(), expected)
      assert_eq(last.mean(), Some(t + 0.5))
      assert_eq(last.variance(), Some(0.25))
      assert_eq(last.stddev(), Some(0.5))
      assert_eq(last.variance(sample=true), Some(1.0 / 3.0))
      assert_eq(bits(last.stddev(sample=true).unwrap()), 0x3fe279a74590331cUL)
    }
  }
}

///|
test "root statistics do not round the square first" {
  let u = f64(1UL)
  let small = sample_of([-u, u])
  assert_eq(small.variance(), Some(0.0))
  assert_eq(small.stddev(), Some(u))
  assert_eq(small.rms(), Some(u))
  let max = f64(0x7fefffffffffffffUL)
  let large = sample_of([max, -max])
  assert_true(large.variance().unwrap().is_pos_inf())
  assert_eq(large.stddev(), Some(max))
  assert_eq(large.rms(), Some(max))
  assert_true(large.stddev(sample=true).unwrap().is_pos_inf())
  let constant = sample_of([-max, -max, -max])
  assert_true(constant.total().is_neg_inf())
  assert_eq(constant.mean(), Some(-max))
  assert_eq(constant.variance(), Some(0.0))
  assert_eq(constant.stddev(sample=true), Some(0.0))
  assert_eq(constant.rms(), Some(max))
}

///|
test "empty singleton and repeated measurement conventions" {
  let state = @roundonce.Moments::new()
  assert_eq(state.mean(), None)
  assert_eq(state.variance(), None)
  assert_eq(state.stddev(sample=true), None)
  assert_eq(state.rms(), None)
  assert_eq(state.add(-3.0), Ok(()))
  assert_eq(state.variance(), Some(0.0))
  assert_eq(state.variance(sample=true), None)
  assert_eq(state.stddev(sample=true), None)
  assert_eq(state.rms(), Some(3.0))
  let copy = state.copy()
  copy.merge(copy)
  assert_eq(copy.count(), 2N)
  assert_eq(copy.stddev(sample=true), Some(0.0))
  assert_eq(state.count(), 1N)
  assert_eq(state.add_all([1.0, 5.0]), Ok(()))
  assert_eq(state.mean(), Some(1.0))
  assert_eq(state.variance(sample=true), Some(16.0))
  assert_eq(state.stddev(sample=true), Some(4.0))
  assert_eq(copy.mean(), Some(-3.0))
}

///|
test "invalid readings do not partially update a sample" {
  let s = sample_of([-2.0, 9.25])
  let saved = s.snapshot()
  let bad = f64(0x7ff8000000000000UL)
  assert_eq(s.add(bad), Err(NonFinite(row=0, column=0)))
  let xs = [6.0, 2.5, f64(0xfff0000000000000UL), 4.0]
  assert_eq(s.add_all(xs[1:]), Err(NonFinite(row=1, column=0)))
  assert_eq(s.snapshot(), saved)
  assert_true(@roundonce.Moments::from_array(xs) is Err(_))
  assert_true(@roundonce.Accumulator::restore(saved) is Err(BadFormat))
}

///|
test "exact mean and variance survive counts larger than a Word" {
  let s = sample_of([-3.0, 1.0])
  for _ in 0..<96 {
    s.merge(s)
  }
  guard @roundonce.Moments::restore(s.snapshot()) is Ok(a) else {
    fail("restore")
  }
  assert_eq(a.count(), 1N << 97)
  assert_eq(a.mean(), Some(-1.0))
  assert_eq(a.variance(), Some(4.0))
  assert_eq(a.stddev(sample=true), Some(2.0))
}

///|
test "two-reading checkpoints recover representable values over the whole range" {
  let xs = [
    -f64(0x7fefffffffffffffUL),
    -1.0,
    -f64(1UL),
    0.0,
    f64(1UL),
    f64(0xfffffffffffffUL),
    f64(0x10000000000000UL),
    1.0,
    f64(0x3ff0000000000001UL),
    9007199254740992.0,
    f64(0x7fefffffffffffffUL),
  ]
  for x in xs {
    for y in xs {
      let a = sample_of([x, y])
      guard @roundonce.Moments::restore(a.snapshot()) is Ok(b) else {
        fail("lost a pair")
      }
      assert_eq(b.snapshot(), a.snapshot())
      assert_eq(b.stddev(), a.stddev())
    }
  }
}
