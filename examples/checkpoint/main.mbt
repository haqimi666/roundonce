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
fn[T] checked(result : Result[T, @roundonce.SnapshotError]) -> T {
  match result {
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
fn print_optional(name : String, value : Double?) -> Unit {
  match value {
    None => println("\{name} none")
    Some(x) => print_number(name, x)
  }
}

///|
fn show_moments(s : @roundonce.Moments) -> Unit {
  println("count \{s.count()}")
  print_number("sum", s.total())
  print_optional("mean", s.mean())
  print_optional("variance", s.variance())
  print_optional("sample_variance", s.variance(sample=true))
  print_optional("stddev", s.stddev())
  print_optional("sample_stddev", s.stddev(sample=true))
  print_optional("rms", s.rms())
}

///|
fn show_pairs(s : @roundonce.PairedMoments) -> Unit {
  println("count \{s.count()}")
  print_optional("covariance", s.covariance())
  print_optional("sample_covariance", s.covariance(sample=true))
  print_optional("pearson", s.pearson())
  match s.fit_y_on_x() {
    None => {
      print_optional("slope", None)
      print_optional("intercept", None)
    }
    Some(line) => {
      print_number("slope", line.slope())
      print_number("intercept", line.intercept())
    }
  }
}

///|
fn emit(text : String, limit : Int32) -> Unit {
  if text.length() > limit {
    stop("Result exceeds snapshot limit. Increase --limit and rerun.")
  }
  println(text)
}

///|
fn main {
  let args = @env.args()
  let mut pos = first_arg()
  let mut limit = 4096
  if pos < args.length() && args[pos] == "--limit" {
    if args.length() <= pos + 2 {
      stop("Expected --limit N and a command")
    }
    limit = @string.parse_int(args[pos + 1]) catch {
      _ => stop("Invalid limit")
    }
    if limit <= 0 {
      stop("Limit must be positive")
    }
    pos += 2
  }
  if args.length() <= pos {
    println(
      "[--limit N] sum X... | products X Y... | moments X... | pairs X Y... | merge STATE... | show STATE",
    )
    return
  }
  let inputs = args[pos + 1:]
  if pos == first_arg() &&
    (
      args[pos] == "pairs" ||
      (inputs.length() > 0 && inputs[0].has_prefix("rp1:"))
    ) {
    limit = 8192
  }
  let acc = @roundonce.Accumulator::new()
  match args[pos] {
    "pairs" => {
      let batch = @roundonce.PairedMoments::new()
      if inputs.length() % 2 != 0 {
        stop("Expected pairs")
      }
      for i = 0; i < inputs.length(); i = i + 2 {
        if batch.add(number(inputs[i]), number(inputs[i + 1])) is Err(_) {
          stop("Expected finite pairs")
        }
      }
      emit(batch.snapshot(), limit)
      return
    }
    "moments" => {
      let stats = @roundonce.Moments::new()
      for s in inputs {
        if stats.add(number(s)) is Err(_) {
          stop("Expected finite observations")
        }
      }
      emit(stats.snapshot(), limit)
      return
    }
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
    "merge" => {
      if inputs.length() > 0 && inputs[0].has_prefix("rp1:") {
        let batch = @roundonce.PairedMoments::new()
        for s in inputs {
          batch.merge(checked(@roundonce.PairedMoments::restore(s, limit~)))
        }
        emit(batch.snapshot(), limit)
        return
      }
      if inputs.length() > 0 && inputs[0].has_prefix("rm1:") {
        let stats = @roundonce.Moments::new()
        for s in inputs {
          stats.merge(checked(@roundonce.Moments::restore(s, limit~)))
        }
        emit(stats.snapshot(), limit)
        return
      }
      for s in inputs {
        acc.merge(checked(@roundonce.Accumulator::restore(s, limit~)))
      }
    }
    "show" => {
      if inputs.length() != 1 {
        stop("Expected one snapshot")
      }
      if inputs[0].has_prefix("rp1:") {
        show_pairs(
          checked(@roundonce.PairedMoments::restore(inputs[0], limit~)),
        )
        return
      }
      if inputs[0].has_prefix("rm1:") {
        show_moments(checked(@roundonce.Moments::restore(inputs[0], limit~)))
        return
      }
      let a = checked(@roundonce.Accumulator::restore(inputs[0], limit~))
      println("count \{a.count()}")
      print_number("sum", a.total())
      print_optional("mean", a.mean())
      return
    }
    _ => stop("Unknown command")
  }
  emit(acc.snapshot(), limit)
}
