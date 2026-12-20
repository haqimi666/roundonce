///|
/// Zero-based position within the rejected input. A single add has row 0.
#derive(Eq, Debug)
pub(all) enum SampleError {
  NonFinite(row~ : Int32, column~ : Int32)
}

///|
/// Mergeable first and second moments of a finite sample. Each input is
/// counted once. Use the same sample convention on every readout.
pub struct Moments {
  priv first : Accumulator
  priv second : Accumulator
}

///|
/// Start an empty set of observations.
pub fn Moments::new() -> Moments {
  { first: Accumulator::new(), second: Accumulator::new(), }
}

///|
/// Reject a non-finite value before recording any observations.
pub fn Moments::from_array(
  xs : ArrayView[Double],
) -> Result[Moments, SampleError] {
  let state = Moments::new()
  match state.add_all(xs) {
    Err(err) => Err(err)
    Ok(_) => Ok(state)
  }
}

///|
fn Moments::observe(self : Moments, x : Double) -> Unit {
  self.first.add(x)
  self.second.add_product(x, x)
}

///|
/// Record one finite value.
pub fn Moments::add(self : Moments, x : Double) -> Result[Unit, SampleError] {
  if !x.is_finite() {
    return Err(NonFinite(row=0, column=0))
  }
  self.observe(x)
  Ok(())
}

///|
/// Validate the whole slice before modifying the receiver.
pub fn Moments::add_all(
  self : Moments,
  xs : ArrayView[Double],
) -> Result[Unit, SampleError] {
  for i, x in xs {
    if !x.is_finite() {
      return Err(NonFinite(row=i, column=0))
    }
  }
  for x in xs {
    self.observe(x)
  }
  Ok(())
}

///|
/// Combine two independent sets. Self-merge repeats all observations.
pub fn Moments::merge(self : Moments, other : Moments) -> Unit {
  self.first.merge(other.first)
  self.second.merge(other.second)
}

///|
/// Make a copy that can receive its own observations.
pub fn Moments::copy(self : Moments) -> Moments {
  { first: self.first.copy(), second: self.second.copy(), }
}

///|
/// Number of observations.
pub fn Moments::count(self : Moments) -> BigInt {
  self.first.count()
}

///|
/// Sum of the observations, rounded once.
pub fn Moments::total(self : Moments) -> Double {
  self.first.total()
}

///|
/// Arithmetic mean or None for an empty set.
pub fn Moments::mean(self : Moments) -> Double? {
  self.first.mean()
}

///|
/// Each scalar is a multiple of 2^-1074. Dropping the 1,074 zero
/// low bits puts the square of the sum on the same grid as sum(x*x).
fn Moments::linear(self : Moments) -> BigInt {
  self.first.coefficient() >> 1074
}

///|
fn Moments::centered(self : Moments) -> BigInt {
  let sum = self.linear()
  self.count() * self.second.coefficient() - sum * sum
}

///|
fn Moments::dispersion(self : Moments, sample : Bool, root : Bool) -> Double? {
  let n = self.count()
  let divisor = if sample { n - 1N } else { n }
  if divisor <= 0N {
    return None
  }
  let den = n * divisor
  let numerator = self.centered()
  if root {
    Some(rounded_root(numerator, den, SCALE))
  } else {
    Some(rounded(numerator, den, SCALE))
  }
}

///|
/// Population variance by default. Setting sample=true divides by n-1
/// instead of n. Fewer than the required observations give None.
pub fn Moments::variance(self : Moments, sample~ : Bool = false) -> Double? {
  self.dispersion(sample, false)
}

///|
/// Standard deviation from the exact variance, even if the variance
/// itself would round to zero or infinity.
pub fn Moments::stddev(self : Moments, sample~ : Bool = false) -> Double? {
  self.dispersion(sample, true)
}

///|
/// Root mean square or None for an empty set.
pub fn Moments::rms(self : Moments) -> Double? {
  let n = self.count()
  if n == 0N {
    None
  } else {
    Some(rounded_root(self.second.coefficient(), n, SCALE))
  }
}

///|
/// Save the shared count, exact sum and sum of squares in one frame.
pub fn Moments::snapshot(self : Moments) -> String {
  seal("rm1:\{self.count()}:\{self.first.literal()}:\{self.second.literal()}")
}

///|
/// Whether a scalar in units of 2^-1074 fits the binary64 grid.
fn fits_scalar(x : BigInt) -> Bool {
  let magnitude = x.abs()
  let width = magnitude.bit_length()
  width <= 2098 && (width <= 53 || magnitude.ctz() >= width - 53)
}

///|
/// Basic consistency conditions for scalar moments on the binary64 grid.
fn checked_moments(
  sum : Accumulator,
  squares : Accumulator,
) -> Result[Moments, SnapshotError] {
  if sum.special != 0 || squares.special != 0 {
    return Err(OutOfRange)
  }
  let state : Moments = { first: sum, second: squares, }
  let n = state.count()
  let s = state.linear()
  let q = squares.coefficient()
  if s << 1074 != sum.coefficient() || q < 0N {
    return Err(OutOfRange)
  }
  // k and k^2 have the same parity for every integer k.
  if (s.abs() & 1N) != (q & 1N) {
    return Err(OutOfRange)
  }
  let spread = n * q - s * s
  if spread < 0N || (n <= 1N && spread != 0N) {
    return Err(OutOfRange)
  }
  if n > 0N && spread == 0N {
    // A constant sample must repeat a representable observation.
    let value = s / n
    if value * n != s || !fits_scalar(value) {
      return Err(OutOfRange)
    }
  } else if n == 2N {
    // For two readings the spread is (x - y)^2. The sum and the
    // absolute difference determine both original values up to order.
    let gap = floor_root(spread)
    let twice_larger = s + gap
    let larger = twice_larger / 2N
    if gap * gap != spread ||
      larger * 2N != twice_larger ||
      !fits_scalar(larger) ||
      !fits_scalar(s - larger) {
      return Err(OutOfRange)
    }
  }
  Ok(state)
}

///|
/// Restore a finite sample from a canonical rm1 checkpoint.
pub fn Moments::restore(
  text : String,
  limit~ : Int32 = 4096,
) -> Result[Moments, SnapshotError] {
  let (n, parts) = match open_frame(text, "rm1", 2, limit) {
    Ok(parts) => parts
    Err(err) => return Err(err)
  }
  let sum = match from_literal(n, parts[2]) {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  let squares = match from_literal(n, parts[3]) {
    Ok(value) => value
    Err(err) => return Err(err)
  }
  checked_moments(sum, squares)
}
