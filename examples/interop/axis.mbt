///|
/// One exact accumulator per output position. The reduced axis may
/// have a different length in each part of a batch.
pub struct AxisBatch {
  priv axis : Int32
  priv dimensions : Array[Int32]
  priv products : Bool
  priv cells : Array[@roundonce.Accumulator]
  priv mut length : BigInt
}

///|
/// Accept only the two storage formats exposed as readouts.
fn supported(dtype : @moonvec.DType) -> Unit raise @moonvec.Refused {
  if dtype != F32 && dtype != F64 {
    raise @moonvec.Domain(message="expected F32 or F64")
  }
}

///|
fn positions(shape : Array[Int32]) -> Int32 raise @moonvec.Refused {
  if shape.contains(0) {
    return 0
  }
  let mut count = 1
  for size in shape {
    if size < 0 || count > 2147483647 / size {
      raise @moonvec.Domain(message="output size exceeds Int32")
    }
    count *= size
  }
  count
}

///|
/// Reuse one input index vector. The array owns the mapping from
/// logical coordinates to storage, including offset and negative strides.
fn collect(
  x : @moonvec.NDArray,
  y : @moonvec.NDArray?,
  along : Int32,
) -> AxisBatch raise @moonvec.Refused {
  supported(x.dtype())
  let rank = x.ndim()
  let axis = if along < 0 { along + rank } else { along }
  if axis < 0 || axis >= rank {
    raise @moonvec.AxisOutOfRange(axis=along, ndim=rank)
  }
  let shape = x.shape()
  if y is Some(other) {
    supported(other.dtype())
    if shape != other.shape() {
      raise @moonvec.ShapeMismatch(want=shape, got=other.shape())
    }
  }
  let dimensions = shape.copy()
  let extent = dimensions.remove(axis)
  let count = positions(dimensions)
  let cells = Array(capacity=count)
  let index = Array::make(rank, 0)
  for flat in 0..<count {
    let mut left = flat
    for j = rank - 1; j >= 0; j = j - 1 {
      if j != axis {
        index[j] = left % shape[j]
        left = left / shape[j]
      }
    }
    let a = @roundonce.Accumulator::new()
    for i in 0..<extent {
      index[axis] = i
      let value = x.at(index).to_double()
      match y {
        None => a.add(value)
        Some(other) => a.add_product(value, other.at(index).to_double())
      }
    }
    cells.push(a)
  }
  {
    axis,
    dimensions,
    products: y is Some(_),
    cells,
    length: BigInt::from_int(extent),
  }
}

///|
/// Reduce logical positions along one axis. Negative axes count from the end.
pub fn sums(
  x : @moonvec.NDArray,
  axis~ : Int32,
) -> AxisBatch raise @moonvec.Refused {
  collect(x, None, axis)
}

///|
/// Pair equal-shaped arrays at each logical coordinate, then reduce
/// their products along the selected axis. Broadcast operands explicitly.
pub fn dots(
  x : @moonvec.NDArray,
  y : @moonvec.NDArray,
  axis~ : Int32,
) -> AxisBatch raise @moonvec.Refused {
  collect(x, Some(y), axis)
}

///|
/// Number of included positions along the reduced axis.
pub fn AxisBatch::count(self : AxisBatch) -> BigInt {
  self.length
}

///|
/// Shape with the reduced axis removed.
pub fn AxisBatch::shape(self : AxisBatch) -> Array[Int32] {
  self.dimensions.copy()
}

///|
/// Copy one output accumulator for a per-channel checkpoint. Its indices
/// follow the result shape, with the reduced dimension removed.
pub fn AxisBatch::cell(
  self : AxisBatch,
  index : ArrayView[Int32],
) -> @roundonce.Accumulator raise @moonvec.Refused {
  if index.length() != self.dimensions.length() {
    raise @moonvec.ShapeMismatch(
      want=self.shape(),
      got=Array::makei(index.length(), i => index[i]),
    )
  }
  let mut flat = 0
  for j, coord in index {
    let size = self.dimensions[j]
    if coord < 0 || coord >= size {
      raise @moonvec.IndexOutOfBounds(index=coord, len=size)
    }
    flat = flat * size + coord
  }
  self.cells[flat].copy()
}

///|
/// Merge only matching reductions. No cell is changed on error.
pub fn AxisBatch::merge(
  self : AxisBatch,
  other : AxisBatch,
) -> Unit raise @moonvec.Refused {
  if self.axis != other.axis || self.products != other.products {
    raise @moonvec.Domain(message="reduction axis or operation differs")
  }
  if self.dimensions != other.dimensions {
    raise @moonvec.ShapeMismatch(want=self.shape(), got=other.shape())
  }
  self.length = self.length + other.length
  for i, state in self.cells {
    state.merge(other.cells[i])
  }
}

///|
fn AxisBatch::read(
  self : AxisBatch,
  average : Bool,
  dtype : @moonvec.DType,
  rounding : @roundonce.Rounding,
) -> @moonvec.NDArray raise @moonvec.Refused {
  supported(dtype)
  if average && self.length == 0N {
    raise @moonvec.EmptyAxis(axis=self.axis)
  }
  let out = self.cells.map(a => {
    if dtype == F32 {
      let f = if average {
        a.mean_f32(rounding~).unwrap()
      } else {
        a.total_f32(rounding~)
      }
      f.to_double()
    } else if average {
      a.mean(rounding~).unwrap()
    } else {
      a.total(rounding~)
    }
  })
  @moonvec.from_doubles(out, self.shape(), dtype~)
}

///|
/// Return an array rounded once per cell. A zero-length reduction sums to +0.
pub fn AxisBatch::totals(
  self : AxisBatch,
  dtype~ : @moonvec.DType = F64,
  rounding~ : @roundonce.Rounding = NearestEven,
) -> @moonvec.NDArray raise @moonvec.Refused {
  self.read(false, dtype, rounding)
}

///|
/// Mean of terms or products. An empty reduction raises EmptyAxis.
pub fn AxisBatch::means(
  self : AxisBatch,
  dtype~ : @moonvec.DType = F64,
  rounding~ : @roundonce.Rounding = NearestEven,
) -> @moonvec.NDArray raise @moonvec.Refused {
  self.read(true, dtype, rounding)
}
