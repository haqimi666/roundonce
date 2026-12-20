///|
test "valid checksums do not excuse malformed or non-canonical bodies" {
  for
    body in [
      "", "ro1:0", "ro2:1:0", "ro1:0:0:0", "ro1:-1:0", "ro1:00:0", "ro1:+1:1p0",
      "ro1:1:01p0", "ro1:1:1p+0", "ro1:1:1p-0", "ro1:1:1p00", "ro1:1:2p-1", "ro1:1:0p0",
      "ro1:1:-0", "ro1:1:1p", "ro1:1:1p0p0", "ro1:1:0x1p0", "ro1:1:1P0", "ro1:1:ABp0",
      "ro1:1:3p_0", "ro1:1: 1p0", "ro1:1:3p2147483648", "ro1:1:3p-2147483649", "ro1:1:nan ",
      "ro1:1:∞", "ro1:１:0",
    ] {
    assert_true(Accumulator::restore(seal(body)) is Err(_))
  }
}

///|
test "a numeric bound is checked before shifting the significand" {
  for
    body in [
      "ro1:0:1p0", "ro1:0:nan", "ro1:1:1p-2149", "ro1:1:1p2048", "ro1:1:-1p2048",
      "ro1:1:1p2147483647", "ro1:1:1p-2147483648", "ro1:1:3p2047",
    ] {
    assert_true(Accumulator::restore(seal(body)) is Err(OutOfRange))
  }
}

///|
test "single-character edits must still be canonical after rechecking" {
  let body = "ro1:2:-f1p-3"
  for pos in 0..<body.length() {
    for code in 0..<128 {
      let c = code.to_char().unwrap()
      let edited = seal("\{body[:pos]}\{c}\{body[pos + 1:]}")
      if Accumulator::restore(edited) is Ok(a) {
        assert_eq(a.snapshot(), edited)
      }
    }
  }
}

///|
test "an explicit size limit can admit an unusually large count" {
  let text = seal("ro1:1" + "0".repeat(4200) + ":0")
  assert_true(Accumulator::restore(text) is Err(TooLong))
  guard Accumulator::restore(text, limit=text.length()) is Ok(a) else {
    fail("valid large count")
  }
  assert_eq(a.snapshot(), text)
  assert_eq(a.mean(), Some(0.0))
}
