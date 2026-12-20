///|
/// Integer Newton iteration, starting above the root. The first
/// non-decreasing step identifies the integer part of the root.
fn floor_root(n : BigInt) -> BigInt {
  if n <= 1N {
    return n
  }
  let mut x = 1N << ((n.bit_length() + 1) >> 1)
  while true {
    let y = (x + n / x) >> 1
    if y >= x {
      return x
    }
    x = y
  }
  x
}

///|
/// sqrt((n / d) * 2^scale), with n nonnegative and d positive.
/// Compare with the square of the midpoint rather than rounding the
/// radicand first. An intermediate square could overflow or vanish.
fn rounded_root(n : BigInt, d : BigInt, scale : Int32) -> Double {
  if n == 0N {
    return 0.0
  }
  let e = (ratio_exponent(n, d) + scale) >> 1
  if e > 1023 {
    return 0x7ff0000000000000UL.reinterpret_as_double()
  }
  let binade = if e < -1022 { -1022 } else { e }
  let shift = scale - 2 * (binade - 52)
  let a = if shift > 0 { n << shift } else { n }
  let b = if shift < 0 { d << -shift } else { d }
  // Scaling limits the integer radicand here to 106 bits.
  let q = floor_root(a / b)
  let twice_midpoint = (q << 1) + 1N
  let cmp = (a << 2).compare(twice_midpoint * twice_midpoint * b)
  let lower = q.to_uint64()
  let up = increment(NearestEven, false, lower, cmp)
  let base = (binade - binary64.minimum).to_uint64() << binary64.fraction
  (base + lower + (if up { 1UL } else { 0UL })).reinterpret_as_double()
}
