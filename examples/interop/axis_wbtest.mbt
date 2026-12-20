///|
test "a strided projection merges without rereading a changed buffer" {
  let large = 9007199254740992.0
  let rows = @moonvec.from_doubles(
    [0.0, large, 0.0, 1.0, 0.0, 1.0, 0.0, 2.0, 0.0, -large, 0.0, 3.0],
    [3, 4],
  )
  let view = @moonvec.slice(rows, [All, @moonvec.span(1, 4, step=2)])
  assert_eq(view.strides(), [4, 2])
  assert_eq(view.offset(), 1)
  let first = sums(view[:2], axis=0)
  let last = sums(view[2:], axis=-2)
  let row = first.cell([0])
  let sent = @roundonce.Accumulator::restore(row.snapshot()).unwrap()
  row.add(41.0)
  sent.merge(last.cell([0]))
  assert_eq(sent.total(), 1.0)
  assert_eq(sent.count(), 3N)
  rows.set_at([1, 1], Real(500.0))
  first.merge(last)
  assert_eq(first.shape(), [2])
  assert_eq(first.count(), 3N)
  assert_eq(first.totals().to_doubles(), [1.0, 6.0])
  assert_eq(first.means().to_doubles(), [1.0 / 3.0, 2.0])
  assert_eq(last.count(), 1N)
  assert_eq(sums(view, axis=0).totals().to_doubles(), [500.0, 6.0])
  first.merge(first)
  assert_eq(first.totals().to_doubles(), [2.0, 12.0])
  assert_eq(first.count(), 6N)
}

///|
test "negative and zero strides pair by logical row" {
  let v = @moonvec.from_doubles([0.0, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0], [2, 4])
  let part = @moonvec.slice(v, [All, @moonvec.span(3, 0, step=-1)])
  let cols = @moonvec.transpose(part)
  assert_eq(cols.strides(), [-1, 4])
  assert_eq(cols.to_doubles(), [3.0, 7.0, 2.0, 6.0, 1.0, 5.0])
  let weights = @moonvec.broadcast_to(@moonvec.array([2.0, -0.5]), [3, 2])
  assert_eq(weights.strides()[0], 0)
  let weighted = dots(cols, weights, axis=0)
  assert_eq(weighted.totals().to_doubles(), [12.0, -9.0])
  assert_eq(weighted.means().to_doubles(), [4.0, -3.0])
  let vertical = dots(cols, weights, axis=-1)
  assert_eq(vertical.totals().to_doubles(), [2.5, 1.0, -0.5])
  let rest = dots(cols[1:], weights[1:], axis=0)
  rest.merge(dots(cols[:1], weights[:1], axis=0))
  assert_eq(rest.totals().to_doubles(), weighted.totals().to_doubles())
}

///|
test "reducing rank three slices at every position and every split" {
  let data = Array::makei(60, i => (i - 30).to_double())
  let v = @moonvec.from_doubles(data, [3, 4, 5])
  for axes in [[0, 1, 2], [2, 1, 0], [1, 0, 2], [1, 2, 0], [2, 0, 1], [0, 2, 1]] {
    let x = @moonvec.transpose(v, axes~)
    let shape = x.shape()
    for axis in 0..<3 {
      let expected_shape = shape.copy()
      let length = expected_shape.remove(axis)
      let expected = @moonvec.sum(x, axis~).to_doubles()
      for split in 0..<=length {
        let left : Array[@moonvec.Index] = [All, All, All]
        let right = left.copy()
        left[axis] = @moonvec.span(0, split)
        right[axis] = @moonvec.span(split, length)
        let s = sums(@moonvec.slice(x, left), axis~)
        let t = sums(@moonvec.slice(x, right), axis~)
        t.merge(s)
        assert_eq(t.count(), BigInt::from_int(length))
        assert_eq(t.shape(), expected_shape)
        assert_eq(t.totals().to_doubles(), expected)
      }
    }
  }
}

///|
test "binary32 inputs retain a small term above the midpoint" {
  let half = Float::reinterpret_from_uint(0x33800000U).to_double()
  let tiny = Float::reinterpret_from_uint(0x17800000U).to_double()
  let x = @moonvec.array([1.0, half, tiny], dtype=F32)
  let s = sums(x, axis=0)
  let z = s.totals(dtype=F32)
  assert_eq(z.shape(), [])
  assert_eq(s.cell([]).count(), 3N)
  assert_eq(z.dtype(), F32)
  assert_eq(
    z.at([]).to_double(),
    Float::reinterpret_from_uint(0x3f800001U).to_double(),
  )
  assert_eq(s.totals(dtype=F32, rounding=TowardZero).at([]).to_double(), 1.0)
  let ones = @moonvec.array([1.0, 1.0, 1.0])
  assert_eq(
    dots(x, ones, axis=-1).totals(dtype=F32).to_doubles(),
    z.to_doubles(),
  )
  let high = Float::reinterpret_from_uint(0x7f7fffffU).to_double()
  let repeated = @moonvec.array([high, high], dtype=F32)
  let state = sums(repeated, axis=0)
  assert_true(state.totals(dtype=F32).at([]).to_double().is_pos_inf())
  assert_eq(state.means(dtype=F32).at([]).to_double(), high)
}

///|
test "zero size reductions and zero output dimensions" {
  let empty = @moonvec.zeros([4, 0, 3])
  let a = sums(empty, axis=1)
  assert_eq(a.count(), 0N)
  assert_eq(a.cell([3, 2]).total(), 0.0)
  assert_eq(a.totals().to_doubles(), Array::make(12, 0.0))
  assert_true((Some(a.means()) catch { _ => None }) is None)
  let b = sums(empty, axis=-1)
  assert_eq(b.count(), 3N)
  assert_true((Some(b.cell([0, 0])) catch { _ => None }) is None)
  assert_eq(b.means().shape(), [4, 0])
  assert_eq(b.means().to_doubles(), [])
}

///|
test "shape, axis, format and operation mismatches leave the destination unchanged" {
  let x = @moonvec.from_doubles([1.0, 2.0, 3.0, 4.0], [2, 2])
  let y = @moonvec.array([2.0, 1.0])
  let s = sums(x, axis=0)
  let z = @moonvec.from_doubles([1.0], [1, 1])
  assert_true((Some(s.cell([0, 1])) catch { _ => None }) is None)
  assert_true((Some(s.cell([2])) catch { _ => None }) is None)
  assert_true((Some(s.cell([-1])) catch { _ => None }) is None)
  assert_true((Some(sums(y, axis=1)) catch { _ => None }) is None)
  assert_true((Some(sums(y, axis=-2)) catch { _ => None }) is None)
  assert_true(
    (Some(sums(@moonvec.array([1.0], dtype=I64), axis=0)) catch { _ => None })
    is None,
  )
  assert_true((Some(dots(x, y, axis=0)) catch { _ => None }) is None)
  assert_true((Some(s.merge(sums(x, axis=1))) catch { _ => None }) is None)
  assert_true((Some(s.merge(sums(z, axis=0))) catch { _ => None }) is None)
  assert_true((Some(s.merge(dots(x, x, axis=0))) catch { _ => None }) is None)
  assert_true((Some(s.totals(dtype=I32)) catch { _ => None }) is None)
  assert_eq(s.count(), 2N)
  assert_eq(s.totals().to_doubles(), [4.0, 6.0])
}

///|
test "a split contraction keeps low product bits and signs across a storage conversion" {
  let h = 0x3e40000000000000UL.reinterpret_as_double()
  let high = 0x7fefffffffffffffUL.reinterpret_as_double()
  let u = 1UL.reinterpret_as_double()
  let a = @moonvec.from_doubles([1.0 + h, high, -u, -1.0, high, 0.0], [2, 3])
  let b = @moonvec.from_doubles([1.0 - h, high, u, 1.0, -high, 0.0], [2, 3])
  let merged = dots(a[:1], b[:1], axis=0)
  merged.merge(dots(a[1:], b[1:], axis=0))
  let values = merged.totals().to_doubles()
  assert_eq(values[0], -h * h)
  assert_eq(values[1].reinterpret_as_uint64(), 0UL)
  assert_eq(values[2].reinterpret_as_uint64(), 0x8000000000000000UL)
  let lower = merged.totals(dtype=F32, rounding=TowardNegative).to_doubles()
  assert_eq(Float::from_double(lower[2]).reinterpret_as_uint(), 0x80000001U)
  let restored = @roundonce.Accumulator::restore(merged.cell([0]).snapshot()).unwrap()
  assert_eq(restored.mean(), Some(-h * h * 0.5))
  assert_eq(restored.total(), values[0])
}

///|
test "output size arithmetic detects unrepresentable dimension products" {
  assert_eq(positions([]), 1)
  assert_eq(positions([4096, 0, 4096]), 0)
  assert_eq(positions([1000, 1000, 1000]), 1000000000)
  assert_true((Some(positions([65536, 65536])) catch { _ => None }) is None)
}
