///|
#cfg(target="js")
fn first_arg() -> Int32 {
  2
}

///|
#cfg(not(target="js"))
fn first_arg() -> Int32 {
  1
}

///|
fn[T] stop(message : String) -> T {
  println(message)
  @env.exit(2)
}

///|
/// Prefer the bit form for machine input. The decimal form uses the
/// target's Double parser before the reduction begins.
fn number(s : String) -> Double {
  if s.strip_prefix("0x") is Some(hex) {
    if hex.length() != 16 {
      stop("Expected 16 hex digits")
    }
    for c in hex {
      if !(('0' <= c && c <= '9') ||
        ('a' <= c && c <= 'f') ||
        ('A' <= c && c <= 'F')) {
        stop("Invalid hex digit")
      }
    }
    let bits = @string.parse_uint64(hex, radix=16) catch {
      _ => stop("Invalid bit pattern")
    }
    return bits.reinterpret_as_double()
  }
  @string.parse_double(s) catch {
    _ => stop("Invalid number")
  }
}

///|
fn read_state(text : String) -> @roundonce.Accumulator {
  match @roundonce.Accumulator::restore(text) {
    Ok(state) => state
    Err(TooLong) => stop("Snapshot too long")
    Err(BadFormat) => stop("Invalid snapshot")
    Err(BadChecksum) => stop("Damaged snapshot")
    Err(OutOfRange) => stop("Snapshot out of range")
  }
}

///|
fn print_number(name : String, x : Double) -> Unit {
  let bits = x.reinterpret_as_uint64().to_string(radix=16).pad_start(16, '0')
  println("\{name} \{x} 0x\{bits}")
}

///|
fn main {
  let args = @env.args()
  let pos = first_arg()
  if args.length() <= pos {
    println("sum X... | products X Y... | merge STATE... | show STATE")
    return
  }
  let inputs = args[pos + 1:]
  let acc = @roundonce.Accumulator::new()
  match args[pos] {
    "sum" =>
      for s in inputs {
        acc.add(number(s))
      }
    "products" => {
      if inputs.length() % 2 != 0 {
        stop("Expected pairs")
      }
      for i = 0; i < inputs.length(); i = i + 2 {
        acc.add_product(number(inputs[i]), number(inputs[i + 1]))
      }
    }
    "merge" =>
      for s in inputs {
        acc.merge(read_state(s))
      }
    "show" => {
      if inputs.length() != 1 {
        stop("Expected one snapshot")
      }
      let a = read_state(inputs[0])
      println("count \{a.count()}")
      print_number("sum", a.total())
      match a.mean() {
        None => println("mean none")
        Some(value) => print_number("mean", value)
      }
      return
    }
    _ => stop("Unknown command")
  }
  println(acc.snapshot())
}
