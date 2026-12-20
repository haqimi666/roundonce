///|
/// A Double has 52 stored fraction bits. Its integer significand is
/// measured in units of 2^(offset - 1074), including subnormals.
fn significand(bits : UInt64, exponent : Int32) -> UInt64 {
  let fraction = bits & 0xfffffffffffffUL
  if exponent == 0 {
    fraction
  } else {
    fraction | 0x10000000000000UL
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
fn exponent(bits : UInt64) -> Int32 {
  ((bits >> 52) & 0x7ffUL).to_int()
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
/// Round (numerator / denominator) * 2^scale directly to binary64.
/// The caller supplies a positive denominator.
fn rounded(numerator : BigInt, denominator : BigInt, scale : Int32) -> Double {
  if numerator == 0N {
    return 0.0
  }
  let sign = if numerator < 0N { 0x8000000000000000UL } else { 0UL }
  let n = numerator.abs()
  let e = ratio_exponent(n, denominator) + scale
  if e > 1023 {
    return (sign | 0x7ff0000000000000UL).reinterpret_as_double()
  }
  // At and below the smallest normal, adjacent values are 2^-1074 apart.
  let binade = if e < -1022 { -1022 } else { e }
  let shift = scale - (binade - 52)
  let a = if shift > 0 { n << shift } else { n }
  let b = if shift < 0 { denominator << -shift } else { denominator }
  let q = a / b
  let twice = (a - q * b) << 1
  pack(sign, binade, q, twice.compare(b))
}

///|
/// Given the lower candidate and a comparison with the exact midpoint,
/// share the same tie rule across rational and square-root readouts.
fn pack(sign : UInt64, binade : Int32, q : BigInt, midpoint : Int32) -> Double {
  let odd = (q & 1N) != 0N
  let up = midpoint > 0 || (midpoint == 0 && odd)
  let mantissa = q.to_uint64() + (if up { 1UL } else { 0UL })
  // Include the implicit leading bit in this addition. A rounded carry
  // then increments the exponent, including at the overflow boundary.
  let base = (binade + 1022).to_uint64() << 52
  (sign | (base + mantissa)).reinterpret_as_double()
}
