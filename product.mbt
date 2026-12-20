///|
/// Input lengths for a rejected pair of slices. No terms were consumed.
#derive(Eq, Debug)
pub struct LengthMismatch {
  left : Int32
  right : Int32
}

///|
/// A native 64-bit product handles two full 32-bit words. The high
/// parts have at most 21 bits, so the cross terms fit in 54 bits.
#cfg(not(target="js"))
fn Words::product(
  self : Words,
  xl : UInt32,
  xh : UInt32,
  yl : UInt32,
  yh : UInt32,
  bit : Int32,
) -> Unit {
  self.add(xl.to_uint64() * yl.to_uint64(), bit)
  self.add(
    xh.to_uint64() * yl.to_uint64() + xl.to_uint64() * yh.to_uint64(),
    bit + 32,
  )
  self.add(xh.to_uint64() * yh.to_uint64(), bit + 64)
}

///|
/// JavaScript represents UInt64 operations with BigInt. Use 16-bit
/// factors here. Both middle sums fit in one UInt32 and the final
/// high word is the upper half of an unsigned 32-by-32 product.
#cfg(target="js")
fn Words::mul_add(self : Words, a : UInt32, b : UInt32, bit : Int32) -> Unit {
  if a == 0U || b == 0U {
    return
  }
  let a0 = a & 0xffffU
  let b0 = b & 0xffffU
  let a1 = a >> 16
  let b1 = b >> 16
  let low = a0 * b0
  let t = a1 * b0 + (low >> 16)
  let u = a0 * b1 + (t & 0xffffU)
  let high = a1 * b1 + (t >> 16) + (u >> 16)
  self.deposit_pair((u << 16) | (low & 0xffffU), high, bit)
}

///|
#cfg(target="js")
fn Words::product(
  self : Words,
  xl : UInt32,
  xh : UInt32,
  yl : UInt32,
  yh : UInt32,
  bit : Int32,
) -> Unit {
  self.mul_add(xl, yl, bit)
  self.mul_add(xl, yh, bit + 32)
  self.mul_add(xh, yl, bit + 32)
  self.mul_add(xh, yh, bit + 64)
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
  let ax = (a >> 32).to_uint()
  let bx = (b >> 32).to_uint()
  let e = exponent(ax)
  let f = exponent(bx)
  if e == 0x7ff || f == 0x7ff {
    if x.is_nan() || y.is_nan() || x == 0.0 || y == 0.0 {
      self.special = 3
    } else {
      self.infinity(ax ^ bx)
    }
  } else if self.special == 0 {
    self
    .side(ax ^ bx)
    .product(
      a.to_uint(),
      high_part(ax, e),
      b.to_uint(),
      high_part(bx, f),
      offset(e) + offset(f),
    )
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
