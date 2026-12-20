///|
fn vectors(n : Int32, span : Int32, seed : UInt64) -> Array[Double] {
  let mut stream = seed
  Array::makei(n, _ => {
    stream = stream * 6364136223846793005UL + 1442695040888963407UL
    let exp = 1023 - span / 2 + ((stream >> 33) % span.to_uint64()).to_int()
    let raw = (stream & 0x800fffffffffffffUL) | (exp.to_uint64() << 52)
    raw.reinterpret_as_double()
  })
}

///|
test "compare common scales and mixed signs with full significands" (
  b : @bench.T,
) {
  let left = vectors(4096, 16, 1973UL)
  let right = vectors(4096, 16, 9539UL)
  let wide = vectors(4096, 900, 339UL)
  let varying = vectors(4096, 900, 793UL)
  let small = vectors(16, 32, 903UL)
  let rhs = vectors(16, 32, 117UL)
  for (a, c) in [(left, right), (wide, varying), (small, rhs)] {
    let aa = convert(a)
    let cc = convert(c)
    assert_eq(high_sum(aa), @roundonce.sum(a))
    assert_eq(high_dot(aa, cc), @roundonce.dot(a, c).unwrap())
  }
  b.bench(name="ordinary sum", fn() { b.keep(@roundonce.sum(left)) }, count=6U)
  b.bench(
    name="ordinary dot",
    fn() { b.keep(@roundonce.dot(left, right).unwrap()) },
    count=6U,
  )
  b.bench(name="wide sum", fn() { b.keep(@roundonce.sum(wide)) }, count=6U)
  b.bench(
    name="wide dot",
    fn() { b.keep(@roundonce.dot(wide, varying).unwrap()) },
    count=6U,
  )
  b.bench(name="short sum", fn() { b.keep(@roundonce.sum(small)) }, count=6U)
  b.bench(
    name="short dot",
    fn() { b.keep(@roundonce.dot(small, rhs).unwrap()) },
    count=6U,
  )
}
