///|
/// Add binary32 observations to the same state as Doubles.
/// Conversion from Float to Double preserves every finite value.
pub fn Accumulator::add_floats(
  self : Accumulator,
  xs : ArrayView[Float],
) -> Unit {
  for x in xs {
    self.add(x.to_double())
  }
}

///|
/// Accumulate binary32 products. A length mismatch consumes no input.
pub fn Accumulator::add_float_products(
  self : Accumulator,
  xs : ArrayView[Float],
  ys : ArrayView[Float],
) -> Result[Unit, LengthMismatch] {
  if xs.length() != ys.length() {
    return Err({ left: xs.length(), right: ys.length(), })
  }
  for i, x in xs {
    self.add_product(x.to_double(), ys[i].to_double())
  }
  Ok(())
}

///|
/// Sum a Float slice and round directly to binary32.
pub fn sum_f32(
  xs : ArrayView[Float],
  rounding~ : Rounding = NearestEven,
) -> Float {
  let state = Accumulator::new()
  state.add_floats(xs)
  state.total_f32(rounding~)
}

///|
/// Dot product of two Float slices with one final rounding to binary32.
pub fn dot_f32(
  xs : ArrayView[Float],
  ys : ArrayView[Float],
  rounding~ : Rounding = NearestEven,
) -> Result[Float, LengthMismatch] {
  let state = Accumulator::new()
  match state.add_float_products(xs, ys) {
    Err(mismatch) => Err(mismatch)
    Ok(_) => Ok(state.total_f32(rounding~))
  }
}
