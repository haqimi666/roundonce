///|
/// Four independent timestamps, each an exactly represented microsecond.
fn main {
  let base = 1700000000000000.0
  let values = [base, base, base + 1.0, base + 1.0]
  for cut in [4, 2, 3, 1] {
    let a = @roundonce.Moments::from_array(values[:cut]).unwrap()
    let b = @roundonce.Moments::from_array(values[cut:]).unwrap()
    let resumed = @roundonce.Moments::restore(a.snapshot()).unwrap()
    resumed.merge(b)
    let v = resumed.variance(sample=true).unwrap()
    println(
      "\{cut} + \{4 - cut} readings: sample variance \{v}, alarm \{v > 0.36}",
    )
  }
}
