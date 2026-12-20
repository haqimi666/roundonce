///|
fn word(value : Float) -> String {
  "0x" + value.reinterpret_as_uint().to_string(radix=16).pad_start(8, '0')
}

///|
/// At 1.0, half a Float spacing is 2^-24. One more term decides the tie.
fn main {
  let half = Float::reinterpret_from_uint(0x33800000U)
  let small = Float::reinterpret_from_uint(0x17800000U)
  let a = @roundonce.Accumulator::new()
  a.add_floats([Float::from_int(1), half, small])
  let via_double = Float::from_double(a.total())
  let direct = a.total_f32()
  println("Via Double: \{word(via_double)}")
  println("Direct:     \{word(direct)}")
  let lo = word(a.total_f32(rounding=TowardNegative))
  let hi = word(a.total_f32(rounding=TowardPositive))
  println("Enclosure:  [\{lo}, \{hi}]")
}
