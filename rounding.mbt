///|
/// The high 20 stored fraction bits and, for a normal value, the
/// implicit leading bit. The low 32 fraction bits are used unchanged.
fn high_part(top : UInt32, exponent : Int32) -> UInt32 {
  let parsed = top & 0xfffffU
  if exponent == 0 {
    parsed
  } else {
    parsed | 0x100000U
  }
}

///|
fn offset(exponent : Int32) -> Int32 {
  if exponent == 0 {
    0
  } else {
    exponent - 1
  }
}

///|
fn exponent(top : UInt32) -> Int32 {
  ((top >> 20) & 0x7ffU).reinterpret_as_int()
}

///|
/// floor(log2(n / d)) for positive integers. Bit lengths give two
/// candidates. Comparing the scaled values chooses between them.
fn ratio_exponent(n : BigInt, d : BigInt) -> Int32 {
  let guess = n.bit_length() - d.bit_length()
  let below = if guess >= 0 { n < d << guess } else { n << -guess < d }
  if below {
    guess - 1
  } else {
    guess
  }
}

///|
/// Rounding for totals and means. Exact cancellation gives +0 in every
/// mode. A nonzero result rounded to zero keeps its sign.
#derive(Eq, Debug)
pub(all) enum Rounding {
  NearestEven
  TowardZero
  TowardNegative
  TowardPositive
}

///|
priv struct Format {
  fraction : Int32
  minimum : Int32
  maximum : Int32
  sign : UInt64
  infinity : UInt64
}

///|
let binary64 : Format = {
  fraction: 52,
  minimum: -1022,
  maximum: 1023,
  sign: 0x8000000000000000UL,
  infinity: 0x7ff0000000000000UL,
}

///|
let binary32 : Format = {
  fraction: 23,
  minimum: -126,
  maximum: 127,
  sign: 0x80000000UL,
  infinity: 0x7f800000UL,
}

///|
/// If we discarded a nonzero remainder, should we increase the magnitude?
/// Both rational rounding and square-root rounding use the same tie rule.
fn increment(
  mode : Rounding,
  negative : Bool,
  lower : UInt64,
  midpoint : Int32,
) -> Bool {
  match mode {
    NearestEven => midpoint > 0 || (midpoint == 0 && (lower & 1UL) != 0UL)
    TowardZero => false
    TowardNegative => negative
    TowardPositive => !negative
  }
}

///|
/// Round (numerator / denominator) * 2^scale to the destination format.
/// The denominator is positive. The return value carries the raw bits.
fn Format::encode(
  self : Format,
  numerator : BigInt,
  denominator : BigInt,
  scale : Int32,
  mode : Rounding,
) -> UInt64 {
  if numerator == 0N {
    return 0UL
  }
  let negative = numerator < 0N
  let sign = if negative { self.sign } else { 0UL }
  let n = numerator.abs()
  let e = ratio_exponent(n, denominator) + scale
  if e > self.maximum {
    let largest = self.infinity - 1UL
    return sign |
      (if increment(mode, negative, largest, 1) {
        self.infinity
      } else {
        largest
      })
  }
  // Subnormals and the smallest normal share one spacing.
  let binade = if e < self.minimum { self.minimum } else { e }
  let shift = scale - (binade - self.fraction)
  let a = if shift > 0 { n << shift } else { n }
  let b = if shift < 0 { denominator << -shift } else { denominator }
  let q = a / b
  let remainder = a - q * b
  let lower = q.to_uint64()
  let up = remainder != 0N &&
    increment(mode, negative, lower, (remainder << 1).compare(b))
  // Include the hidden bit, so a carry increments the exponent too.
  let base = (binade - self.minimum).to_uint64() << self.fraction
  sign | (base + lower + (if up { 1UL } else { 0UL }))
}

///|
fn rounded(numerator : BigInt, denominator : BigInt, scale : Int32) -> Double {
  binary64
  .encode(numerator, denominator, scale, NearestEven)
  .reinterpret_as_double()
}

///|
fn Accumulator::read(
  self : Accumulator,
  divisor : BigInt,
  format : Format,
  mode : Rounding,
) -> UInt64 {
  match self.special {
    0 => format.encode(self.coefficient(), divisor, SCALE, mode)
    1 => format.infinity
    2 => format.infinity | format.sign
    _ => format.infinity | (1UL << (format.fraction - 1))
  }
}

///|
/// Read a Double without changing the accumulated sum. Defaults to nearest
/// with ties to even. The empty sum and exact cancellation give +0.
pub fn Accumulator::total(
  self : Accumulator,
  rounding~ : Rounding = NearestEven,
) -> Double {
  self.read(1N, binary64, rounding).reinterpret_as_double()
}

///|
/// Divide by the exact count before rounding. Empty batches have no mean.
pub fn Accumulator::mean(
  self : Accumulator,
  rounding~ : Rounding = NearestEven,
) -> Double? {
  let n = self.count()
  if n == 0N {
    None
  } else {
    Some(self.read(n, binary64, rounding).reinterpret_as_double())
  }
}

///|
/// Round the exact total directly to a Float, including subnormal outputs.
pub fn Accumulator::total_f32(
  self : Accumulator,
  rounding~ : Rounding = NearestEven,
) -> Float {
  Float::reinterpret_from_uint(self.read(1N, binary32, rounding).to_uint())
}

///|
/// Round the exact mean directly to a Float. An empty batch gives None.
pub fn Accumulator::mean_f32(
  self : Accumulator,
  rounding~ : Rounding = NearestEven,
) -> Float? {
  let n = self.count()
  if n == 0N {
    None
  } else {
    Some(
      Float::reinterpret_from_uint(self.read(n, binary32, rounding).to_uint()),
    )
  }
}
