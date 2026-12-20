///|
/// Unsigned magnitude in little-endian base 2^32. Pushes normally touch
/// only the words under the significand. Carry can grow either magnitude.
priv struct Words {
  data : Array[UInt32]
}

///|
fn Words::new() -> Words {
  { data: [], }
}

///|
/// Add at most 32 bits shifted left by at most 31. Including the old
/// 32-bit word, the first addition and every carry fit in UInt64.
fn Words::deposit(self : Words, index : Int32, part : UInt64) -> Unit {
  let mut carry = part
  let mut i = index
  while carry != 0UL {
    while self.data.length() <= i {
      self.data.push(0U)
    }
    let t = self.data[i].to_uint64() + carry
    self.data[i] = t.to_uint()
    carry = t >> 32
    i += 1
  }
}

///|
fn Words::add(self : Words, value : UInt64, offset : Int32) -> Unit {
  let index = offset >> 5
  let shift = offset & 31
  self.deposit(index, (value & 0xffffffffUL) << shift)
  self.deposit(index + 1, value >> 32 << shift)
}

///|
/// Read each pair before updating the receiver. Even when both sides
/// alias, a carry goes into a word that has not been read or changed yet.
fn Words::merge(self : Words, other : Words) -> Unit {
  let length = other.data.length()
  let mut carry = 0UL
  for i in 0..<length {
    let b = other.data[i].to_uint64()
    if i == self.data.length() {
      self.data.push(0U)
    }
    let t = self.data[i].to_uint64() + b + carry
    self.data[i] = t.to_uint()
    carry = t >> 32
  }
  self.deposit(length, carry)
}

///|
/// Pack the occupied span. Skip whole low zero words before constructing
/// a BigInt so ordinary data close to 1 needs only a few bytes of input.
fn Words::value(self : Words) -> BigInt {
  let length = self.data.length()
  let mut first = 0
  while first < length && self.data[first] == 0U {
    first += 1
  }
  if first == length {
    return 0N
  }
  let size = (length - first) * 4
  let bytes = Bytes::makei(size, i => {
    let word = self.data[length - 1 - (i >> 2)]
    (word >> ((3 - (i & 3)) * 8)).to_byte()
  })
  BigInt::from_octets(bytes) << (first * 32)
}
