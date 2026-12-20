///|
/// Explicit precision zero keeps the exact product and sum here.
fn high(x : Double) -> @mpf.RawMpf {
  @mpf.RawMpf::from_double(x)
}

///|
fn convert(xs : Array[Double]) -> Array[@mpf.RawMpf] {
  xs.map(high)
}

///|
fn high_sum(xs : Array[@mpf.RawMpf]) -> Double {
  try! @mpf.RawMpf::sum(xs, 0, Nearest).to_double()
}

///|
fn high_dot(xs : Array[@mpf.RawMpf], ys : Array[@mpf.RawMpf]) -> Double {
  let mut s = @mpf.RawMpf::zero()
  for i, x in xs {
    let product = x.mul(ys[i], 0, Nearest)
    s = s.add(product, 0, Nearest)
  }
  try! s.to_double()
}

///|
/// Save the exact signed mantissa and exponent of a finite subtotal.
fn roundtrip(x : @mpf.RawMpf) -> @mpf.RawMpf {
  let (m, e) = try! x.mantissa_exponent(signed=true)
  @mpf.RawMpf::from_mantissa_exponent_unbounded(m, e, 0, Nearest)
}

///|
/// Identical timestamp readings, different worker boundaries.
fn jitter(split : Int32) -> (Double, Double, Double) {
  let t = 1700000000000000.0
  let data = [t, t, t + 1.0, t + 1.0]
  let lhs = @stats.OnlineStats::new()
  let rhs = @stats.OnlineStats::new()
  let left = @robust_stats.StreamingMoments::new()
  let right = @robust_stats.StreamingMoments::new()
  for j, x in data {
    if j < split {
      lhs.update(x)
      left.push(x)
    } else {
      rhs.update(x)
      right.push(x)
    }
  }
  let online = try! lhs.merge(rhs).variance(ddof=1)
  left.merge(right)
  let a = @roundonce.Moments::from_array(data[:split]).unwrap()
  let b = @roundonce.Moments::from_array(data[split:]).unwrap()
  let resumed = @roundonce.Moments::restore(a.snapshot()).unwrap()
  resumed.merge(b)
  (online, left.variance(sample=true), resumed.variance(sample=true).unwrap())
}

///|
/// Print the observed results of the installed versions.
pub fn compare() -> Unit {
  let large = 0x4c70000000000000UL.reinterpret_as_double()
  let xs = [large, 1.0, -large]
  let left = roundtrip(high(large).add(high(1.0), 0, Nearest))
  let full = try! left.add(high(-large), 0, Nearest).to_double()
  let rounded = (try! left.to_double()) - large
  println("sum of [2^200, 1, -2^200]")
  println("  fpcomp Kahan       \{@fpcomp.kahan_sum(0.0, xs)}")
  println("  numeric Neumaier   \{@numeric.neumaier_sum(xs)}")
  println("  RawMpf full array  \{high_sum(convert(xs))}")
  println("  RawMpf restored    \{full}")
  println("  Double subtotals   \{rounded}")
  println("  RoundOnce          \{@roundonce.sum(xs)}")
  let h = 0x3e40000000000000UL.reinterpret_as_double()
  let x = [1.0 + h, -1.0]
  let y = [1.0 - h, 1.0]
  let comp = try! @numeric.dot_kahan(x, y)
  let d = @roundonce.dot(x, y).unwrap()
  let reference = high_dot(convert(x), convert(y))
  println("dot product in units of 2^-54")
  println("  numeric dot_kahan  \{comp / (h * h)}")
  println("  RawMpf             \{reference / (h * h)}")
  println("  RoundOnce          \{d / (h * h)}")
  let u = 1UL.reinterpret_as_double()
  let exact = try! @moonnum.Fraction::of_float(u)
  let ratio = try! exact
    .add(exact)
    .add(exact)
    .divide(@moonnum.Fraction::of_int(4N))
  let f = try! ratio.to_double()
  let mean = @roundonce.mean([u, u, u, 0.0]).unwrap()
  println("3/4 of the smallest positive Double, result bits")
  println("  Fraction.to_double \{f.reinterpret_as_uint64()}")
  println("  RoundOnce          \{mean.reinterpret_as_uint64()}")
  println("split     OnlineStats   StreamingMoments   RoundOnce")
  for split in [4, 2, 3, 1] {
    let (online, streaming, resumed) = jitter(split)
    println("\{split} + \{4 - split} | \{online} | \{streaming} | \{resumed}")
  }
}
