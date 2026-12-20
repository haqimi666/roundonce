///|
/// A counter advances every three microseconds. Interpolate one microsecond
/// after the first observation, using two independently recorded batches.
fn main {
  let t = 1700000000000000.0
  let first = @roundonce.PairedMoments::from_arrays([t, t + 3.0], [0.0, 1.0]).unwrap()
  let later = @roundonce.PairedMoments::from_arrays([t + 6.0, t + 9.0], [
    2.0, 3.0,
  ]).unwrap()
  let samples = @roundonce.PairedMoments::restore(first.snapshot()).unwrap()
  samples.merge(later)
  let line = samples.fit_y_on_x().unwrap()
  let query = t + 1.0
  let separate = line.slope() * query + line.intercept()
  println("Rounded coefficients: \{separate}")
  println("Direct prediction: \{line.predict(query).unwrap()}")
  println("Correlation: \{samples.pearson().unwrap()}")
}
