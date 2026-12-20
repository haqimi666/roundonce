///|
fn bits(x : Double) -> UInt64 {
  x.reinterpret_as_uint64()
}

///|
fn f64(x : UInt64) -> Double {
  x.reinterpret_as_double()
}

///|
test "empty and zero are distinct for the mean" {
  let empty = @roundonce.Accumulator::new()
  assert_eq(bits(empty.total()), 0UL)
  assert_eq(empty.count(), 0N)
  assert_eq(empty.mean(), None)
  assert_eq(@roundonce.mean([]), None)
  empty.add(-0.0)
  assert_eq(bits(empty.mean().unwrap()), 0UL)
  assert_eq(bits(@roundonce.sum([1.0, -1.0])), 0UL)
  empty.merge(@roundonce.Accumulator::new())
  assert_eq(empty.count(), 1N)
}

///|
test "reading cannot force a rounded subtotal into a later merge" {
  let x = f64(0x4c70000000000000UL)
  let left = @roundonce.Accumulator::from_array([x, 1.0])
  let right = @roundonce.Accumulator::from_array([-x])
  assert_eq(left.total() + right.total(), 0.0)
  left.merge(right)
  assert_eq(left.total(), 1.0)
  assert_eq(left.count(), 3N)
  assert_eq(bits(left.mean().unwrap()), 0x3fd5555555555555UL)
  assert_eq(right.total(), -x)
  assert_eq(right.count(), 1N)
  left.add(-1.0)
  assert_eq(bits(left.total()), 0UL)
}

///|
test "all permutations and two-way splits retain the smallest subnormal" {
  let high = f64(0x7fefffffffffffffUL)
  let xs = [high, f64(1UL), -high]
  for a in 0..<3 {
    for b in 0..<3 {
      if a == b {
        continue
      }
      let v = [xs[a], xs[b], xs[3 - a - b]]
      assert_eq(bits(@roundonce.sum(v)), 1UL)
      for k in 0..<=3 {
        let l = @roundonce.Accumulator::from_array(v[:k])
        let r = @roundonce.Accumulator::from_array(v[k:])
        let reversed = r.copy()
        reversed.merge(l)
        l.merge(r)
        assert_eq(bits(l.total()), 1UL)
        assert_eq(bits(reversed.total()), 1UL)
        assert_eq(l.count(), 3N)
      }
    }
  }
}

///|
test "readout may overflow even when the exact mean is finite" {
  let max = f64(0x7fefffffffffffffUL)
  let s = @roundonce.Accumulator::new()
  s.add_all([max, max])
  assert_true(s.total().is_pos_inf())
  assert_eq(s.mean(), Some(max))
  s.add(-max)
  assert_eq(s.total(), max)
  s.add_all([-max, -max, -max])
  assert_true(s.total().is_neg_inf())
  s.add(max)
  assert_eq(s.total(), -max)
}

///|
test "normal halfway cases round to even in both directions" {
  let half = f64(0x3ca0000000000000UL) // 2^-53
  let one = 0x3ff0000000000000UL
  assert_eq(bits(@roundonce.sum([1.0, half])), one)
  assert_eq(bits(@roundonce.sum([1.0, half, f64(1UL)])), one + 1UL)
  assert_eq(bits(@roundonce.sum([f64(one + 1UL), half])), one + 2UL)
  assert_eq(bits(@roundonce.sum([-1.0, -half])), 0xbff0000000000000UL)
  assert_eq(bits(@roundonce.sum([f64(0x3fffffffffffffffUL), half])), bits(2.0))
}

///|
test "overflow threshold is a midpoint including the tie itself" {
  let largest = f64(0x7fefffffffffffffUL)
  let halfway = f64(0x7c90000000000000UL) // 2^970
  let below = @roundonce.sum([largest, halfway, -f64(1UL)])
  assert_eq(below, largest)
  assert_true(@roundonce.sum([largest, halfway]).is_pos_inf())
  assert_true(@roundonce.sum([-largest, -halfway]).is_neg_inf())
}

///|
test "tiny means carry a sign on underflow and cross into the normal range" {
  let u = f64(1UL)
  assert_eq(bits(@roundonce.mean([u, 0.0]).unwrap()), 0UL)
  assert_eq(bits(@roundonce.mean([-u, 0.0]).unwrap()), 0x8000000000000000UL)
  assert_eq(bits(@roundonce.mean([u, u, u, 0.0]).unwrap()), 1UL)
  assert_eq(bits(@roundonce.mean([u, f64(2UL)]).unwrap()), 2UL)
  let small = 0x0010000000000000UL
  assert_eq(
    bits(@roundonce.mean([f64(small), f64(small - 1UL)]).unwrap()),
    small,
  )
}

///|
test "mean avoids rounding the sum first" {
  let xs = [9007199254740992.0, 1.0, 0.0]
  assert_eq(@roundonce.sum(xs) / 3.0, 3002399751580330.5)
  assert_eq(@roundonce.mean(xs), Some(3002399751580331.0))
}

///|
test "branching, self merge and counts beyond UInt64" {
  let max = f64(0x7fefffffffffffffUL)
  let original = @roundonce.Accumulator::from_array([max, -max, 3.0])
  let child = original.copy()
  for _ in 0..<90 {
    child.merge(child)
  }
  assert_eq(child.count(), 3N << 90)
  assert_eq(child.mean(), Some(1.0))
  assert_eq(child.total(), 3.0 * f64(0x4590000000000000UL))
  assert_eq(original.count(), 3N)
  original.add(-3.0)
  assert_eq(original.total(), 0.0)
  assert_eq(child.mean(), Some(1.0))
}

///|
test "non-finite classes survive reordering and merges" {
  let inf = f64(0x7ff0000000000000UL)
  let nan = f64(0x7ff8000000000001UL)
  assert_true(@roundonce.sum([1.0, -inf, -inf]).is_neg_inf())
  assert_true(@roundonce.sum([nan]).is_nan())
  assert_true(@roundonce.mean([inf, nan]).unwrap().is_nan())
  let a = @roundonce.Accumulator::from_array([inf, 1.0])
  let b = @roundonce.Accumulator::from_array([-inf, -1.0])
  let c = a.copy()
  c.merge(b)
  b.merge(a)
  assert_true(c.total().is_nan())
  assert_true(b.mean().unwrap().is_nan())
  assert_eq(c.count(), 4N)
  assert_true(a.total().is_pos_inf())
}
