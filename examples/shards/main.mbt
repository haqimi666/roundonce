///|
/// Two workers see different parts of one column.
fn main {
  let large = 0x4c70000000000000UL.reinterpret_as_double() // 2^200
  let left = @roundonce.Accumulator::from_array([large, 1.0])
  let right = @roundonce.Accumulator::from_array([-large])
  println("Rounded subtotals: \{left.total() + right.total()}")
  left.merge(right)
  println("Merged states: \{left.total()} over \{left.count()} readings")
  println("Mean: \{left.mean().unwrap()}")
}
