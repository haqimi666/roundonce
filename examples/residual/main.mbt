///|
/// Evaluate a row of A x - b when the product is very close to b.
fn main {
  let h = 0x3e40000000000000UL.reinterpret_as_double() // 2^-27
  let a = 1.0 + h
  let x = 1.0 - h
  let b = 1.0
  let residual = @roundonce.Accumulator::new()
  residual.add_product(a, x)
  residual.add(-b)
  println("Rounded product minus b: \{a * x - b}")
  println("Residual: \{residual.total()}")
  println("In units of 2^-54: \{residual.total() / (h * h)}")
}
