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
#cfg(not(target="js"))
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
#cfg(not(target="js"))
fn Words::deposit_pair(
  self : Words,
  low : UInt32,
  high : UInt32,
  bit : Int32,
) -> Unit {
  let index = bit >> 5
  let shift = bit & 31
  self.deposit(index, low.to_uint64() << shift)
  self.deposit(index + 1, high.to_uint64() << shift)
}

///|
/// On JavaScript use 32-bit additions throughout the carry chain.
/// Insert one word and propagate the overflow bit.
#cfg(target="js")
fn Words::increment(self : Words, index : Int32, amount : UInt32) -> Unit {
  let mut carry = amount
  let mut i = index
  while carry != 0U {
    while i >= self.data.length() {
      self.data.push(0U)
    }
    let next = self.data[i] + carry
    self.data[i] = next
    if next >= carry {
      break
    }
    carry = 1U
    i += 1
  }
}

///|
#cfg(target="js")
fn Words::deposit_pair(
  self : Words,
  low : UInt32,
  high : UInt32,
  bit : Int32,
) -> Unit {
  let start = bit >> 5
  let shift = bit & 31
  if shift == 0 {
    self.increment(start, low)
    self.increment(start + 1, high)
  } else {
    self.increment(start, low << shift)
    self.increment(start + 1, (high << shift) | (low >> (32 - shift)))
    self.increment(start + 2, high >> (32 - shift))
  }
}

///|
fn Words::add(self : Words, value : UInt64, bit : Int32) -> Unit {
  self.deposit_pair(value.to_uint(), (value >> 32).to_uint(), bit)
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
  if carry != 0UL {
    self.add(carry, length * 32)
  }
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
