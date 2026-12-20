///|
test "word additions cover every offset and a carry through several words" {
  for shift in 0..<96 {
    let words = Words::new()
    let full = 0xffffffffffffffffUL
    words.add(full, shift)
    words.add(full, shift + 64)
    words.add(1UL, shift)
    assert_eq(words.value(), 1N << (128 + shift))
  }
}

///|
test "the receiver can be longer or shorter than its source" {
  let a = Words::new()
  let b = Words::new()
  a.add(0xffffffffffffffffUL, 0)
  a.add(0xffffffffUL, 64)
  b.add(1UL, 0)
  b.merge(a)
  assert_eq(b.value(), 1N << 96)
  a.merge(b)
  assert_eq(a.value(), (1N << 97) - 1N)
  a.merge(a)
  assert_eq(a.value(), (1N << 98) - 2N)
}

///|
test "the short count flushes before reaching the machine limit" {
  let a = Accumulator::new()
  a.pending = 0x3fffffff
  a.add(2.0)
  assert_eq(a.pending, 0)
  assert_eq(a.count(), 1073741824N)
  a.merge(a)
  assert_eq(a.count(), 2147483648N)
}
