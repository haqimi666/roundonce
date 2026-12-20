///|
fn sample_pairs(
  xs : ArrayView[Double],
  ys : ArrayView[Double],
) -> @roundonce.PairedMoments {
  @roundonce.PairedMoments::from_arrays(xs, ys).unwrap()
}

///|
test "clock calibration is independent of all contiguous three-way splits" {
  let t = 1700000000000000.0
  let x = [t, t + 3.0, t + 6.0, t + 9.0]
  let y = [0.0, 1.0, 2.0, 3.0]
  let expected = sample_pairs(x, y).snapshot()
  for i in 0..<=4 {
    for j in i..<=4 {
      let first = sample_pairs(x[:i], y[:i])
      let middle = sample_pairs(x[i:j], y[i:j])
      let combined = sample_pairs(x[j:], y[j:])
      combined.merge(
        @roundonce.PairedMoments::restore(middle.snapshot()).unwrap(),
      )
      combined.merge(first)
      assert_eq(combined.snapshot(), expected)
      assert_eq(combined.covariance(), Some(3.75))
      assert_eq(combined.covariance(sample=true), Some(5.0))
      assert_eq(combined.pearson(), Some(1.0))
      let line = combined.fit_y_on_x().unwrap()
      assert_eq(line.slope(), 1.0 / 3.0)
      assert_eq(line.intercept(), -t / 3.0)
      assert_eq(line.predict(t + 1.0), Ok(1.0 / 3.0))
      combined.add(t, 100.0).unwrap()
      assert_eq(line.predict(t), Ok(0.0))
    }
  }
}

///|
test "fitting handles an empty sample and a constant response or predictor" {
  let state = @roundonce.PairedMoments::new()
  assert_true(state.fit_y_on_x() is None)
  assert_eq(state.pearson(), None)
  assert_eq(state.covariance(), None)
  state.add(-1.0, 3.0).unwrap()
  assert_eq(state.covariance(), Some(0.0))
  assert_eq(state.covariance(sample=true), None)
  let constant = state.copy()
  constant.add(-1.0, -3.0).unwrap()
  assert_true(constant.fit_y_on_x() is None)
  assert_eq(constant.pearson(), None)
  state.add(2.0, 3.0).unwrap()
  let flat = state.fit_y_on_x().unwrap()
  assert_eq(state.pearson(), None)
  assert_eq(flat.slope(), 0.0)
  assert_eq(flat.intercept(), 3.0)
  assert_eq(flat.predict(2.0), Ok(3.0))
  assert_eq(
    flat.predict(f64(0x7ff0000000000000UL)),
    Err(NonFinite(row=0, column=0)),
  )
}

///|
test "summaries can branch without sharing mutable columns" {
  let xy = sample_pairs([-1.0, 0.0, 1.0], [4.0, -2.0, 4.0])
  let saved = xy.snapshot()
  let (x, y) = xy.marginals()
  assert_eq(x.mean(), Some(0.0))
  assert_eq(y.mean(), Some(2.0))
  x.add(0.0).unwrap()
  y.merge(y)
  let branch = xy.copy()
  for _ in 0..<90 {
    branch.merge(branch)
  }
  let large = @roundonce.PairedMoments::restore(branch.snapshot()).unwrap()
  assert_eq(large.count(), 3N << 90)
  assert_eq(large.pearson(), Some(0.0))
  assert_eq(large.fit_y_on_x().unwrap().intercept(), 2.0)
  assert_eq(xy.snapshot(), saved)
}

///|
test "batch errors identify the first invalid pair and leave all five totals unchanged" {
  let s = sample_pairs([1.0, 2.0], [3.0, -4.0])
  let saved = s.snapshot()
  let inf = f64(0x7ff0000000000000UL)
  let nan = f64(0x7ff8000000000000UL)
  guard s.add_all([1.0, nan], [2.0]) is Err(DifferentLengths(mismatch)) else {
    fail("expected length error")
  }
  assert_eq(mismatch.left, 2)
  assert_eq(mismatch.right, 1)
  assert_eq(
    s.add_all([1.0, 2.0, nan], [1.0, inf, 0.0]),
    Err(NonFinite(row=1, column=1)),
  )
  assert_eq(s.add_all([1.0, nan], [1.0, -inf]), Err(NonFinite(row=1, column=0)))
  assert_eq(s.add(-inf, nan), Err(NonFinite(row=0, column=0)))
  assert_eq(s.add(1.0, nan), Err(NonFinite(row=0, column=1)))
  assert_eq(s.snapshot(), saved)
}

///|
test "a prediction can be finite even when the displayed slope overflows" {
  let high = f64(0x7fefffffffffffffUL)
  let low = f64(1UL)
  let points = sample_pairs([-low, low], [high, -high])
  let fit = points.fit_y_on_x().unwrap()
  assert_true(fit.slope().is_neg_inf())
  assert_eq(fit.intercept(), 0.0)
  assert_eq(fit.predict(low), Ok(-high))
  assert_eq(fit.predict(0.0), Ok(0.0))
  assert_eq(points.pearson(), Some(-1.0))
  let tiny = sample_pairs([-low, low], [low, -low])
  assert_eq(bits(tiny.covariance().unwrap()), 0x8000000000000000UL)
  assert_eq(tiny.pearson(), Some(-1.0))
  let huge = sample_pairs([-high, high], [high, -high])
  assert_true(huge.covariance().unwrap().is_neg_inf())
  assert_eq(huge.pearson(), Some(-1.0))
}

///|
test "a paired record can exceed a single sample record's size limit" {
  let values = [f64(1UL), f64(0x7fefffffffffffffUL)]
  let state = sample_pairs(values, values)
  let text = state.snapshot()
  assert_true(text.length() > 4096)
  assert_true(
    @roundonce.PairedMoments::restore(text, limit=4096) is Err(TooLong),
  )
  let got = @roundonce.PairedMoments::restore(text).unwrap()
  assert_eq(got.snapshot(), text)
  assert_eq(got.pearson(), Some(1.0))
  assert_true(
    @roundonce.PairedMoments::restore(sample_of(values).snapshot())
    is Err(BadFormat),
  )
}

///|
test "three-row determinants survive cancellation on the whole grid" {
  let u = f64(1UL)
  let max = f64(0x7fefffffffffffffUL)
  for x in [u, 1.0, max] {
    for y in [-max, -u, 0.0, u, 1.0, max] {
      let s = sample_pairs([x, -x, 0.0], [y, 0.0, u])
      let restored = @roundonce.PairedMoments::restore(s.snapshot()).unwrap()
      assert_eq(restored.snapshot(), s.snapshot())
    }
  }
}
