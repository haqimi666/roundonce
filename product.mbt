///|
/// Input lengths for a rejected pair of slices. No terms were consumed.
#derive(Eq, Debug)
pub struct LengthMismatch {
  left : Int32
  right : Int32
}

///|
/// Expand a 53-by-53-bit product in base 2^32. The two high parts
/// have at most 21 bits, so the sum of the cross terms fits in 54.
fn Words::product(self : Words, x : UInt64, y : UInt64, bit : Int32) -> Unit {
  let xl = x & 0xffffffffUL
  let yl = y & 0xffffffffUL
  let xh = x >> 32
  let yh = y >> 32
  self.add(xl * yl, bit)
  self.add(xh * yl + xl * yh, bit + 32)
  self.add(xh * yh, bit + 64)
}

///|
/// Include x times y as one term. The product never passes through a
/// Double, so two finite products can cancel even beyond the Double range.
/// Zero times infinity and any product with a NaN contribute NaN.
pub fn Accumulator::add_product(
  self : Accumulator,
  x : Double,
  y : Double,
) -> Unit {
  self.record()
  let a = x.reinterpret_as_uint64()
  let b = y.reinterpret_as_uint64()
  let e = exponent(a)
  let f = exponent(b)
  if e == 0x7ff || f == 0x7ff {
    if x.is_nan() || y.is_nan() || x == 0.0 || y == 0.0 {
      self.special = 3
    } else {
      self.infinity(a ^ b)
    }
  } else if self.special == 0 {
    self
    .side(a ^ b)
    .product(significand(a, e), significand(b, f), offset(e) + offset(f))
  }
}

///|
/// Add corresponding products to this state, counting one term per pair.
/// A mismatch leaves the receiver unchanged.
pub fn Accumulator::add_products(
  self : Accumulator,
  xs : ArrayView[Double],
  ys : ArrayView[Double],
) -> Result[Unit, LengthMismatch] {
  if xs.length() != ys.length() {
    return Err({ left: xs.length(), right: ys.length(), })
  }
  for i in 0..<xs.length() {
    self.add_product(xs[i], ys[i])
  }
  Ok(())
}

///|
/// Dot product with one final rounding. Two empty slices give Ok(+0).
pub fn dot(
  xs : ArrayView[Double],
  ys : ArrayView[Double],
) -> Result[Double, LengthMismatch] {
  let acc = Accumulator::new()
  match acc.add_products(xs, ys) {
    Ok(_) => Ok(acc.total())
    Err(mismatch) => Err(mismatch)
  }
}
