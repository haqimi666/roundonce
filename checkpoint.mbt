///|
/// Possible rejection reasons for a serialized state.
#derive(Eq, Debug)
pub(all) enum SnapshotError {
  TooLong
  BadFormat
  BadChecksum
  OutOfRange
}

///|
/// Adler-32 over the ASCII body, for accidental damage in transit.
fn checksum(text : StringView) -> String {
  let mut a = 1U
  let mut b = 0U
  for i in 0..<text.length() {
    a = (a + text[i].to_uint()) % 65521U
    b = (b + a) % 65521U
  }
  ((b << 16) | a).to_string(radix=16).pad_start(8, '0')
}

///|
/// A nonzero dyadic has a unique representation as an odd signed
/// integer times a power of two. This also omits the long tail of
/// zeros that would otherwise occur for most normal observations.
fn binary_literal(c : BigInt) -> String {
  if c == 0N {
    return "0"
  }
  let trailing = c.abs().ctz()
  let digits = (c.abs() >> trailing).to_string(radix=16)
  let prefix = if c < 0N { "-" } else { "" }
  "\{prefix}\{digits}p\{trailing + SCALE}"
}

///|
fn Accumulator::literal(self : Accumulator) -> String {
  match self.special {
    0 => binary_literal(self.coefficient())
    1 => "+inf"
    2 => "-inf"
    _ => "nan"
  }
}

///|
fn seal(body : String) -> String {
  "\{body}:\{checksum(body)}"
}

///|
/// Save a mergeable state, including its count. Equal counts and exact
/// totals have the same encoding, independent of the partition tree.
pub fn Accumulator::snapshot(self : Accumulator) -> String {
  seal("ro1:\{self.count()}:\{self.literal()}")
}

///|
/// Check the envelope before parsing integers. Limit measures UTF-16
/// code units, one per character for well-formed frames.
fn open_frame(
  text : String,
  tag : StringView,
  fields : Int32,
  limit : Int32,
) -> Result[(BigInt, Array[StringView]), SnapshotError] {
  if text.length() > limit {
    return Err(TooLong)
  }
  guard text.rev_split_once(":") is Some((body, check)) else {
    return Err(BadFormat)
  }
  if check.length() != 8 || check.to_owned() != checksum(body) {
    return Err(BadChecksum)
  }
  for i in 0..<body.length() {
    let ch = body[i].to_int()
    if ch < 33 || ch > 126 {
      return Err(BadFormat)
    }
  }
  let parts = body.split(":").collect()
  if parts.length() != fields + 2 || parts[0] != tag {
    return Err(BadFormat)
  }
  let n = @string.parse_bigint(parts[1]) catch { _ => return Err(BadFormat) }
  if n < 0N || n.to_string() != parts[1].to_owned() {
    return Err(BadFormat)
  }
  Ok((n, parts))
}

///|
fn words_from_integer(value : BigInt) -> Words {
  let words = Words::new()
  let bytes = value.to_octets()
  for i in 0..<bytes.length() {
    words.add(bytes[bytes.length() - i - 1].to_uint64(), i * 8)
  }
  words
}

///|
fn from_literal(
  n : BigInt,
  field : StringView,
) -> Result[Accumulator, SnapshotError] {
  let state = Accumulator::new()
  state.counted = n
  if field == "0" {
    return Ok(state)
  }
  if n == 0N {
    return Err(OutOfRange)
  }
  match field {
    "+inf" => state.special = 1
    "-inf" => state.special = 2
    "nan" => state.special = 3
    _ => {
      guard field.split_once("p") is Some((digits, power)) else {
        return Err(BadFormat)
      }
      let e = @string.parse_int(power) catch { _ => return Err(BadFormat) }
      // At most n products of the largest finite Double. Bound the
      // shift before allocating any space based on it.
      if e < SCALE || e > 2047 + n.bit_length() {
        return Err(OutOfRange)
      }
      let m = @string.parse_bigint(digits, radix=16) catch {
        _ => return Err(BadFormat)
      }
      if m == 0N || (m.abs() & 1N) == 0N {
        return Err(BadFormat)
      }
      let value = m.abs() << (e - SCALE)
      let high = (1N << 53) - 1N
      if value > (n * high * high) << 4090 {
        return Err(OutOfRange)
      }
      let words = words_from_integer(value)
      let negative = m < 0N
      let result : Accumulator = {
        positive: if negative {
          Words::new()
        } else {
          words
        },
        negative: if negative {
          words
        } else {
          Words::new()
        },
        special: 0,
        counted: n,
        pending: 0,
      }
      if result.literal() != field.to_owned() {
        return Err(BadFormat)
      }
      return Ok(result)
    }
  }
  Ok(state)
}

///|
/// Read one canonical ro1 frame. The default limit is 4,096 characters.
/// Use a caller-chosen upper bound for exceptionally large counts.
/// Source identity and duplicate delivery are the caller's responsibility.
pub fn Accumulator::restore(
  text : String,
  limit~ : Int32 = 4096,
) -> Result[Accumulator, SnapshotError] {
  match open_frame(text, "ro1", 1, limit) {
    Err(err) => Err(err)
    Ok((n, parts)) => from_literal(n, parts[2])
  }
}
