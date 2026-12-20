///|
/// Each finite term is an integer multiple of 2^-2148, the square of the
/// smallest positive Double. Keep signs separate until readout.
const SCALE : Int32 = -2148

///|
/// A mutable reduction. Call copy to branch and merge to combine states.
/// Assigning the same accumulator to another name shares its state.
pub struct Accumulator {
  priv positive : Words
  priv negative : Words
  // Bit 0 denotes +infinity, bit 1 denotes -infinity. Both denote NaN.
  priv mut special : Int32
  priv mut counted : BigInt
  priv mut pending : Int32
}

///|
/// Start an empty batch.
pub fn Accumulator::new() -> Accumulator {
  {
    positive: Words::new(),
    negative: Words::new(),
    special: 0,
    counted: 0N,
    pending: 0,
  }
}

///|
/// Create a state from a slice. Only the accumulated state is retained.
pub fn Accumulator::from_array(xs : ArrayView[Double]) -> Accumulator {
  let result = Accumulator::new()
  result.add_all(xs)
  result
}

///|
/// Number of terms, including zeros and non-finite values.
pub fn Accumulator::count(self : Accumulator) -> BigInt {
  self.counted + BigInt::from_int(self.pending)
}

///|
fn Accumulator::record(self : Accumulator) -> Unit {
  // Accumulate short runs in a machine integer without imposing a
  // machine-sized bound on a succession of merges.
  self.pending += 1
  if self.pending == 0x40000000 {
    self.counted += 1073741824N
    self.pending = 0
  }
}

///|
fn Accumulator::side(self : Accumulator, bits : UInt32) -> Words {
  if bits >> 31 != 0U {
    self.negative
  } else {
    self.positive
  }
}

///|
fn Accumulator::infinity(self : Accumulator, bits : UInt32) -> Unit {
  let tag = if bits >> 31 == 0U { 1 } else { 2 }
  self.special = self.special | tag
}

///|
/// Include one value. Opposing infinities or any NaN give a NaN result.
pub fn Accumulator::add(self : Accumulator, value : Double) -> Unit {
  self.record()
  let bits = value.reinterpret_as_uint64()
  let hi = (bits >> 32).to_uint()
  let e = exponent(hi)
  if e == 0x7ff {
    if value.is_nan() {
      self.special = 3
    } else {
      self.infinity(hi)
    }
  } else if self.special == 0 {
    self
    .side(hi)
    .deposit_pair(bits.to_uint(), high_part(hi, e), offset(e) - 1074 - SCALE)
  }
}

///|
/// Include all values of a slice in logical order.
pub fn Accumulator::add_all(self : Accumulator, xs : ArrayView[Double]) -> Unit {
  for x in xs {
    self.add(x)
  }
}

///|
/// Add the complete contents of another state. The source is unchanged
/// unless this is a self-merge, which doubles the sum and the count.
pub fn Accumulator::merge(self : Accumulator, other : Accumulator) -> Unit {
  self.counted = self.count() + other.count()
  self.pending = 0
  self.special = self.special | other.special
  if self.special == 0 {
    self.positive.merge(other.positive)
    self.negative.merge(other.negative)
  }
}

///|
/// Make an independent snapshot for further accumulation in memory.
pub fn Accumulator::copy(self : Accumulator) -> Accumulator {
  {
    positive: { data: self.positive.data.copy(), },
    negative: { data: self.negative.data.copy(), },
    special: self.special,
    counted: self.counted,
    pending: self.pending,
  }
}

///|
fn Accumulator::coefficient(self : Accumulator) -> BigInt {
  self.positive.value() - self.negative.value()
}

///|
fn Accumulator::read(self : Accumulator, divisor : BigInt) -> Double {
  match self.special {
    0 => rounded(self.coefficient(), divisor, SCALE)
    1 => 0x7ff0000000000000UL.reinterpret_as_double()
    2 => 0xfff0000000000000UL.reinterpret_as_double()
    _ => 0x7ff8000000000000UL.reinterpret_as_double()
  }
}

///|
/// Round the full sum to nearest, breaking ties to even. The empty sum
/// and exact cancellation return +0. Reading leaves the state intact.
pub fn Accumulator::total(self : Accumulator) -> Double {
  self.read(1N)
}

///|
/// Divide the exact total by the exact count before rounding.
/// An empty batch has no mean.
pub fn Accumulator::mean(self : Accumulator) -> Double? {
  let n = self.count()
  if n == 0N {
    None
  } else {
    Some(self.read(n))
  }
}

///|
/// Sum a slice with one final rounding.
pub fn sum(xs : ArrayView[Double]) -> Double {
  Accumulator::from_array(xs).total()
}

///|
/// Round the exact arithmetic mean of a non-empty slice.
pub fn mean(xs : ArrayView[Double]) -> Double? {
  Accumulator::from_array(xs).mean()
}
