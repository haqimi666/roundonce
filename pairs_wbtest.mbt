///|
test "restore checks the joint totals even with a valid checksum" {
  for
    body in [
      "rp1:2:0:1p1:0:1p1:0", "rp1:2:0:1p1:0:1p1:1p2", "rp1:3:0:1p1:0:1p1:3p0", "rp1:1:1p0:1p0:1p0:1p0:0",
      "rp1:1:1p0:1p0:1p0:1p0:nan", "rp1:1:1p0:+inf:1p0:1p0:1p0", "rp1:1:1p0:1p0:0:1p0:0",
    ] {
    assert_true(PairedMoments::restore(seal(body)) is Err(OutOfRange))
  }
  // Both columns would permute [-u, 0, u] for the smallest positive
  // u. No permutation makes the two columns orthogonal.
  let impossible = seal("rp1:3:0:1p-2147:0:1p-2147:0")
  assert_true(PairedMoments::restore(impossible) is Err(OutOfRange))
  for sign in ["", "-"] {
    let text = seal("rp1:2:0:1p1:0:1p1:" + sign + "1p1")
    assert_eq(PairedMoments::restore(text).unwrap().snapshot(), text)
  }
}
