///|
test "an already rounded product can erase the entire answer" {
  let eps = f64(0x3e40000000000000UL) // 2^-27
  let left = [1.0 + eps, -1.0]
  let right = [1.0 - eps, 1.0]
  assert_eq(left[0] * right[0] - 1.0, 0.0)
  assert_eq(@roundonce.dot(left, right), Ok(-(eps * eps)))
  let a = @roundonce.Accumulator::new()
  a.add_product(left[0], right[0])
  assert_eq(a.total(), 1.0)
  a.add(-1.0)
  assert_eq(a.total(), -(eps * eps))
  assert_eq(a.count(), 2N)
  assert_eq(a.mean(), Some(-(eps * eps) / 2.0))
}

///|
test "product states can recover from intermediate overflow" {
  let max = f64(0x7fefffffffffffffUL)
  let a = @roundonce.Accumulator::new()
  let b = @roundonce.Accumulator::new()
  a.add_product(max, max)
  b.add_product(max, -max)
  assert_true(a.total().is_pos_inf())
  assert_true(b.total().is_neg_inf())
  b.add_product(f64(1UL), 1.0)
  a.merge(b)
  assert_eq(bits(a.total()), 1UL)
  assert_eq(a.count(), 3N)
  assert_eq(@roundonce.dot([max, max, 1.0], [2.0, -2.0, 1.0]), Ok(1.0))
}

///|
test "bits below the smallest subnormal can change the result" {
  let u = f64(1UL)
  let a = @roundonce.Accumulator::new()
  a.add_product(u, 0.5)
  assert_eq(bits(a.total()), 0UL)
  a.add_product(u, u)
  assert_eq(bits(a.total()), 1UL)
  a.add_product(u, -u)
  assert_eq(bits(a.total()), 0UL)
  a.add_product(u, -1.0)
  assert_eq(bits(a.total()), 0x8000000000000000UL)
  assert_eq(@roundonce.dot([u, u], [0.5, 0.5]), Ok(u))
}

///|
test "length checks precede mutations and slices use their own indices" {
  let a = @roundonce.Accumulator::from_array([9.0])
  let xs = [50.0, 3.0, -2.0, 9.0]
  let ys = [5.0, 1.0, 7.0]
  guard a.add_products(xs, ys) is Err(mismatch) else { fail("lengths") }
  assert_eq((mismatch.left, mismatch.right), (4, 3))
  assert_eq((a.total(), a.count()), (9.0, 1N))
  assert_eq(a.add_products(xs[1:3], ys[:2]), Ok(()))
  assert_eq((a.total(), a.count()), (22.0, 3N))
  assert_eq(@roundonce.dot(xs[1:3], ys[1:]), Ok(-11.0))
  assert_eq(@roundonce.dot([], []), Ok(0.0))
  assert_true(@roundonce.dot([], xs) is Err(_))
}

///|
test "non-finite products use the signs of both factors" {
  let inf = f64(0x7ff0000000000000UL)
  let nan = f64(0x7ff8000000000000UL)
  for (x, y) in [(0.0, inf), (-inf, -0.0), (1.0, nan), (nan, inf)] {
    let a = @roundonce.Accumulator::new()
    a.add_product(x, y)
    assert_true(a.total().is_nan())
  }
  let a = @roundonce.Accumulator::new()
  a.add_product(-inf, -3.0)
  a.add_product(inf, inf)
  assert_true(a.total().is_pos_inf())
  a.add_product(1.0, -inf)
  assert_true(a.total().is_nan())
  let b = @roundonce.Accumulator::new()
  b.add_product(-2.0, inf)
  assert_true(b.mean().unwrap().is_neg_inf())
}
