///|
/// A length mismatch takes priority over an invalid observation. Rows
/// and columns are zero-based, with x in column 0 and y in column 1.
#derive(Eq, Debug)
pub(all) enum PairError {
  DifferentLengths(LengthMismatch)
  NonFinite(row~ : Int32, column~ : Int32)
}

///|
/// Sums of x, y, x², y² and xy over the same finite pairs.
pub struct PairedMoments {
  priv xs : Moments
  priv ys : Moments
  priv xy : Accumulator
}

///|
/// Start a sequence of matched readings.
pub fn PairedMoments::new() -> PairedMoments {
  { xs: Moments::new(), ys: Moments::new(), xy: Accumulator::new(), }
}

///|
/// Collect matched observations, rejecting unequal lengths or non-finite entries.
pub fn PairedMoments::from_arrays(
  xs : ArrayView[Double],
  ys : ArrayView[Double],
) -> Result[PairedMoments, PairError] {
  let state = PairedMoments::new()
  match state.add_all(xs, ys) {
    Ok(_) => Ok(state)
    Err(problem) => Err(problem)
  }
}

///|
fn PairedMoments::observe(self : PairedMoments, x : Double, y : Double) -> Unit {
  self.xs.observe(x)
  self.ys.observe(y)
  self.xy.add_product(x, y)
}

///|
/// Append a single finite pair. A rejected pair leaves the state intact.
pub fn PairedMoments::add(
  self : PairedMoments,
  x : Double,
  y : Double,
) -> Result[Unit, PairError] {
  if !x.is_finite() {
    return Err(NonFinite(row=0, column=0))
  }
  if !y.is_finite() {
    return Err(NonFinite(row=0, column=1))
  }
  self.observe(x, y)
  Ok(())
}

///|
/// Validate both slices before recording any observations.
pub fn PairedMoments::add_all(
  self : PairedMoments,
  xs : ArrayView[Double],
  ys : ArrayView[Double],
) -> Result[Unit, PairError] {
  if xs.length() != ys.length() {
    return Err(DifferentLengths({ left: xs.length(), right: ys.length(), }))
  }
  for i, x in xs {
    if !x.is_finite() {
      return Err(NonFinite(row=i, column=0))
    }
    if !ys[i].is_finite() {
      return Err(NonFinite(row=i, column=1))
    }
  }
  for i, x in xs {
    self.observe(x, ys[i])
  }
  Ok(())
}

///|
/// Combine batches, counting any repeated observations again.
pub fn PairedMoments::merge(
  self : PairedMoments,
  other : PairedMoments,
) -> Unit {
  self.xs.merge(other.xs)
  self.ys.merge(other.ys)
  self.xy.merge(other.xy)
}

///|
/// Create independent state for a separate branch.
pub fn PairedMoments::copy(self : PairedMoments) -> PairedMoments {
  { xs: self.xs.copy(), ys: self.ys.copy(), xy: self.xy.copy(), }
}

///|
/// Number of matched pairs.
pub fn PairedMoments::count(self : PairedMoments) -> BigInt {
  self.xy.count()
}

///|
/// Return independent summaries for x and y, respectively.
pub fn PairedMoments::marginals(self : PairedMoments) -> (Moments, Moments) {
  (self.xs.copy(), self.ys.copy())
}

///|
/// n times the sum of centered products, measured in units of 2^-2148.
fn PairedMoments::cross(self : PairedMoments) -> BigInt {
  self.count() * self.xy.coefficient() - self.xs.linear() * self.ys.linear()
}

///|
/// Divide by n for the population, or n-1 when sample=true.
/// Return None if the divisor would be zero or negative.
pub fn PairedMoments::covariance(
  self : PairedMoments,
  sample~ : Bool = false,
) -> Double? {
  let n = self.count()
  let divisor = if sample { n - 1N } else { n }
  if divisor <= 0N {
    return None
  }
  Some(rounded(self.cross(), n * divisor, SCALE))
}

///|
/// Pearson correlation. A constant or empty column has no correlation.
pub fn PairedMoments::pearson(self : PairedMoments) -> Double? {
  let squares = self.xs.centered() * self.ys.centered()
  if squares == 0N {
    return None
  }
  let cross = self.cross()
  let r = rounded_root(cross * cross, squares, 0)
  Some(if cross < 0N { -r } else { r })
}

///|
/// A fitted line with a common exact denominator for both coefficients.
/// It is independent of subsequent changes to the sample.
pub struct Line {
  priv gradient : BigInt
  priv offset : BigInt
  priv denominator : BigInt
}

///|
/// Ordinary least squares with an intercept. Requires two distinct x values.
pub fn PairedMoments::fit_y_on_x(self : PairedMoments) -> Line? {
  let spread = self.xs.centered()
  if spread == 0N {
    return None
  }
  let cross = self.cross()
  let n = self.count()
  // b = mean(y) - m * mean(x). Keep b in units of 2^-1074.
  Some({
    gradient: n * cross,
    offset: self.ys.linear() * spread - self.xs.linear() * cross,
    denominator: n * spread,
  })
}

///|
/// Display the slope rounded to the nearest Double.
pub fn Line::slope(self : Line) -> Double {
  rounded(self.gradient, self.denominator, 0)
}

///|
/// Display the intercept, computed without rounding the slope.
pub fn Line::intercept(self : Line) -> Double {
  rounded(self.offset, self.denominator, -1074)
}

///|
/// Evaluate the fitted line at finite x before rounding either coefficient.
pub fn Line::predict(self : Line, x : Double) -> Result[Double, SampleError] {
  if !x.is_finite() {
    return Err(NonFinite(row=0, column=0))
  }
  let value = Accumulator::new()
  value.add(x)
  let k = value.coefficient() >> 1074
  Ok(rounded(self.gradient * k + self.offset, self.denominator, -1074))
}

///|
/// Save the five exact totals and one observation count.
pub fn PairedMoments::snapshot(self : PairedMoments) -> String {
  let x = "\{self.xs.first.literal()}:\{self.xs.second.literal()}"
  let y = "\{self.ys.first.literal()}:\{self.ys.second.literal()}"
  seal("rp1:\{self.count()}:\{x}:\{y}:\{self.xy.literal()}")
}

///|
/// Read a canonical rp1 frame. The extra fields have a larger default
/// size allowance than the one-column format.
pub fn PairedMoments::restore(
  text : String,
  limit~ : Int32 = 8192,
) -> Result[PairedMoments, SnapshotError] {
  let (n, parts) = match open_frame(text, "rp1", 5, limit) {
    Ok(parts) => parts
    Err(e) => return Err(e)
  }
  let values = []
  for i in 2..<7 {
    match from_literal(n, parts[i]) {
      Ok(value) => values.push(value)
      Err(e) => return Err(e)
    }
  }
  let xs = match checked_moments(values[0], values[1]) {
    Ok(m) => m
    Err(e) => return Err(e)
  }
  let ys = match checked_moments(values[2], values[3]) {
    Ok(m) => m
    Err(e) => return Err(e)
  }
  let xy = values[4]
  if xy.special != 0 {
    return Err(OutOfRange)
  }
  let state : PairedMoments = { xs, ys, xy, }
  // Centered columns obey Cauchy-Schwarz. With at most two rows
  // the centered space has dimension at most one.
  let product = xs.centered() * ys.centered()
  let cross = state.cross()
  let square = cross * cross
  if square > product || (n <= 2N && square != product) {
    return Err(OutOfRange)
  }
  // For three rows the integer matrix A with columns [1, x, y]
  // is square. det(Aᵀ A) = det(A)² = (product - square) / 3.
  if n == 3N && product != square {
    let determinant = (product - square) / 3N
    let root = floor_root(determinant)
    if root * root != determinant {
      return Err(OutOfRange)
    }
  }
  Ok(state)
}
