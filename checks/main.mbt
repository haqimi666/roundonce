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
    println("\{input.to_string()}\{total} \{mean}")
  }
}
