///|
/// Two cancellation patterns. Exclude generation from all timed regions.
/// Only the preconverted cases may reuse arrays of multiprecision inputs.
test "sum and dot over 4096 input rows" (b : @bench.T) {
  let large = 0x4c70000000000000UL.reinterpret_as_double()
  let h = 0x3e40000000000000UL.reinterpret_as_double()
  let xs = Array::makei(4096, i => {
    match i % 4 {
      0 => large
      1 => 1.0
      2 => -large
      _ => -0.25
    }
  })
  let left = Array::makei(4096, i => if i % 2 == 0 { 1.0 + h } else { -1.0 })
  let right = Array::makei(4096, i => if i % 2 == 0 { 1.0 - h } else { 1.0 })
  let sum_inputs = convert(xs)
  let aa = convert(left)
  let bb = convert(right)
  let expected = 768.0
  let dot = -2048.0 * h * h
  guard @roundonce.sum(xs) == expected &&
    high_sum(sum_inputs) == expected &&
    @roundonce.dot(left, right).unwrap() == dot &&
    high_dot(aa, bb) == dot else {
    abort("reference values changed")
  }
  b.bench(name="sum RoundOnce", fn() { b.keep(@roundonce.sum(xs)) })
  b.bench(name="sum RawMpf from Double", fn() { b.keep(high_sum(convert(xs))) })
  b.bench(name="sum RawMpf preconverted", fn() { b.keep(high_sum(sum_inputs)) })
  b.bench(name="dot RoundOnce", fn() {
    b.keep(@roundonce.dot(left, right).unwrap())
  })
  b.bench(name="dot RawMpf from Double", fn() {
    b.keep(high_dot(convert(left), convert(right)))
  })
  b.bench(name="dot RawMpf preconverted", fn() { b.keep(high_dot(aa, bb)) })
}
