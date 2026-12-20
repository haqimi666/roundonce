///|
fn as_bits(value : Double?) -> String {
  match value {
    Some(x) => x.reinterpret_as_uint64().to_string()
    None => "-1"
  }
}

///|
/// Use the low word of each supplied input as another test pattern.
/// Fold the all-ones exponent into the highest finite binade.
fn narrow(x : Double) -> Float {
  let word = x.reinterpret_as_uint64().to_uint()
  let finite = if (word & 0x7f800000U) == 0x7f800000U {
    word ^ 0x00800000U
  } else {
    word
  }
  Float::reinterpret_from_uint(finite)
}

///|
fn mixed_frame(xs : Array[Double], ys : Array[Double]) -> String {
  let f = xs.map(narrow)
  let g = ys.map(narrow)
  let mixed = @roundonce.Accumulator::new()
  mixed.add_floats(f)
  mixed.add_float_products(f, g).unwrap()
  mixed.add(xs[0])
  mixed.snapshot()
}

///|
fn directions(state : @roundonce.Accumulator) -> String {
  let out = StringBuilder()
  let modes : Array[@roundonce.Rounding] = [
    NearestEven,
    TowardZero,
    TowardNegative,
    TowardPositive,
  ]
  for rounding in modes {
    let sum = state.total(rounding~).reinterpret_as_uint64()
    let mean = state.mean(rounding~).unwrap().reinterpret_as_uint64()
    let small = state.total_f32(rounding~).reinterpret_as_uint()
    let small_mean = state.mean_f32(rounding~).unwrap().reinterpret_as_uint()
    out.write_string("\{sum} \{mean} \{small} \{small_mean} ")
  }
  out.to_string()
}

///|
/// Send the actual input bits with the result. The checker does not need
/// to trust the generator, reproduce its sequence or parse decimal floats.
fn main {
  let mut state = 0x84df9b26035c42aeUL
  let next = fn() {
    state = state ^ (state << 13)
    state = state ^ (state >> 7)
    state = state ^ (state << 17)
    state
  }
  let finite = fn() {
    let bits = next()
    if ((bits >> 52) & 0x7ffUL) == 0x7ffUL {
      (bits ^ (1UL << 52)).reinterpret_as_double()
    } else {
      bits.reinterpret_as_double()
    }
  }
  for i in 0..<2048 {
    let length = 1 + (next() % 23UL).to_int()
    let xs = Array::makei(length, _ => finite())
    let x = finite()
    let low = (next() & 0x000fffffffffffffUL).reinterpret_as_double()
    match i % 8 {
      0 => {
        xs.push(x)
        xs.push(-x)
      }
      1 => {
        xs.clear()
        xs.append([x, low, -x])
      }
      2 => {
        xs.clear()
        xs.append([low, 0.0, -low, -1UL.reinterpret_as_double()])
      }
      3 =>
        for j in 0..<xs.length() {
          xs[j] = (next() & 0x800fffffffffffffUL).reinterpret_as_double()
        }
      4 => {
        let high = 0x7fefffffffffffffUL.reinterpret_as_double()
        xs.push(high)
        xs.push(high)
      }
      5 => {
        xs.push(x)
        xs.push(x)
      }
      6 => {
        let half = 0x3ca0000000000000UL.reinterpret_as_double()
        xs.clear()
        xs.append([1.0, half, if (i & 8) == 0 { low } else { -low }])
      }
      _ => ()
    }
    let parts = Array::makei(5, _ => @roundonce.Accumulator::new())
    let input = StringBuilder()
    for j, term in xs {
      input.write_string("\{term.reinterpret_as_uint64()} ")
      parts[(j + i) % 5].add(term)
    }
    parts[2].merge(parts[4])
    parts[1].merge(parts[3])
    parts[0].merge(parts[1])
    parts[0].merge(parts[2])
    let total = parts[0].total().reinterpret_as_uint64()
    let mean = parts[0].mean().unwrap().reinterpret_as_uint64()
    guard total == @roundonce.sum(xs).reinterpret_as_uint64() &&
      mean == @roundonce.mean(xs).unwrap().reinterpret_as_uint64() &&
      parts[0].count() == BigInt::from_int(xs.length()) else {
      abort("inconsistent partitions at case \{i}")
    }
    let ys = Array::makei(xs.length(), j => {
      match i % 5 {
        0 => xs[xs.length() - 1 - j]
        1 => if j % 2 == 0 { 0.5 } else { -0.5 }
        2 => {
          // Products near unity even when xs spans many binades.
          let power = (xs[j].reinterpret_as_uint64() >> 52) & 0x7ffUL
          let exponent = 2046UL - power
          let sign_and_fraction = next() & 0x800fffffffffffffUL
          (sign_and_fraction | (exponent << 52)).reinterpret_as_double()
        }
        _ => finite()
      }
    })
    let products = @roundonce.Accumulator::new()
    let tail = @roundonce.Accumulator::new()
    let split = i % xs.length()
    for j, y in ys {
      input.write_string("\{y.reinterpret_as_uint64()} ")
      let target = if j < split { products } else { tail }
      target.add_product(xs[j], y)
    }
    let saved = products.snapshot()
    guard @roundonce.Accumulator::restore(saved) is Ok(resumed) &&
      resumed.snapshot() == saved else {
      abort("cannot restore product batch")
    }
    resumed.merge(tail)
    products.merge(tail)
    guard resumed.snapshot() == products.snapshot() else {
      abort("checkpoint changed the exact state")
    }
    let product = products.total().reinterpret_as_uint64()
    let average = products.mean().unwrap().reinterpret_as_uint64()
    guard @roundonce.dot(xs, ys) is Ok(d) &&
      d.reinterpret_as_uint64() == product else {
      abort("inconsistent dot product at case \{i}")
    }
    let exact_product = products.snapshot()
    let rounds = directions(resumed)
    products.merge(parts[0])
    let mixed = products.total().reinterpret_as_uint64()
    let initial = @roundonce.Moments::from_array(xs[:split]).unwrap()
    let stats = @roundonce.Moments::restore(initial.snapshot()).unwrap()
    stats.merge(@roundonce.Moments::from_array(xs[split:]).unwrap())
    guard stats.mean().unwrap().reinterpret_as_uint64() == mean else {
      abort("inconsistent sample mean")
    }
    let variance = as_bits(stats.variance())
    let deviation = as_bits(stats.stddev())
    let sample_variance = as_bits(stats.variance(sample=true))
    let sample_deviation = as_bits(stats.stddev(sample=true))
    let rms = as_bits(stats.rms())
    let sums = "\{total} \{mean} \{product} \{average} \{mixed}"
    let spread = "\{variance} \{deviation} \{sample_variance} \{sample_deviation} \{rms}"
    let start = @roundonce.PairedMoments::from_arrays(xs[:split], ys[:split]).unwrap()
    let other = @roundonce.PairedMoments::from_arrays(xs[split:], ys[split:]).unwrap()
    let paired = @roundonce.PairedMoments::restore(start.snapshot()).unwrap()
    paired.merge(other)
    let cov = as_bits(paired.covariance())
    let scov = as_bits(paired.covariance(sample=true))
    let r = as_bits(paired.pearson())
    let fit = match paired.fit_y_on_x() {
      None => "-1 -1 -1"
      Some(line) => {
        let m = line.slope().reinterpret_as_uint64()
        let b = line.intercept().reinterpret_as_uint64()
        let pred = line.predict(xs[0]).unwrap().reinterpret_as_uint64()
        "\{m} \{b} \{pred}"
      }
    }
    let summary = "\{cov} \{scov} \{r} \{fit}"
    println(
      "\{input.to_string()}\{sums} \{spread} \{summary} \{rounds}\{exact_product} \{mixed_frame(xs,ys)}",
    )
  }
}
