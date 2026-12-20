///|
#derive(FromJson)
priv struct Request {
  kind : String
  rows : Array[Array[String]]
  query : String
}

///|
#derive(ToJson)
priv struct Value {
  text : String
  bits : String
}

///|
#derive(ToJson)
priv struct Trial {
  plain : Value
  exact : Value
  left : String
  right : String
  merged : String
}

///|
priv suberror Invalid {
  Bad(String)
}

///|
fn number(word : String) -> Double raise Invalid {
  if word.length() != 16 {
    raise Bad("输入位数错误")
  }
  for c in word {
    if !(('0' <= c && c <= '9') ||
      ('a' <= c && c <= 'f') ||
      ('A' <= c && c <= 'F')) {
      raise Bad("请输入十六进制位模式")
    }
  }
  let bits = @string.parse_uint64(word, radix=16) catch {
    _ => raise Bad("无法读取输入")
  }
  let x = bits.reinterpret_as_double()
  if !x.is_finite() {
    raise Bad("只接受有限数值")
  }
  x
}

///|
fn display(x : Double) -> String {
  if x.is_nan() {
    return "NaN"
  }
  if x.is_pos_inf() {
    return "+∞"
  }
  if x.is_neg_inf() {
    return "−∞"
  }
  if x.reinterpret_as_uint64() == 0x8000000000000000UL {
    return "-0"
  }
  x.to_string()
}

///|
fn wide(x : Double) -> Value {
  {
    text: display(x),
    bits: x.reinterpret_as_uint64().to_string(radix=16).pad_start(16, '0'),
  }
}

///|
fn narrow(x : Float) -> Value {
  {
    text: display(x.to_double()),
    bits: x.reinterpret_as_uint().to_string(radix=16).pad_start(8, '0'),
  }
}

///|
/// Simulate separate producers and a receiver. Both checkpoints must
/// round-trip before we display any result.
fn reduce(kind : String, rows : Array[Array[Double]], cut : Int32) -> Trial {
  let a = @roundonce.Accumulator::new()
  let b = @roundonce.Accumulator::new()
  let mut x = 0.0
  let mut y = 0.0
  for i, row in rows {
    let state = if i < cut { a } else { b }
    let term = if kind == "dot" {
      state.add_product(row[0], row[1])
      row[0] * row[1]
    } else {
      state.add(row[0])
      row[0]
    }
    if i < cut {
      x += term
    } else {
      y += term
    }
  }
  let left = a.snapshot()
  let right = b.snapshot()
  let result = @roundonce.Accumulator::restore(left).unwrap()
  result.merge(@roundonce.Accumulator::restore(right).unwrap())
  let (plain, exact) = if kind == "float" {
    (narrow(Float::from_double(x + y)), narrow(result.total_f32()))
  } else {
    (wide(x + y), wide(result.total()))
  }
  { plain, exact, left, right, merged: result.snapshot(), }
}

///|
priv struct Running {
  mut n : Int32
  mut mean : Double
  mut squares : Double
}

///|
/// Welford updates and the parallel correction for two batches.
fn Running::push(self : Running, value : Double) -> Unit {
  self.n += 1
  let delta = value - self.mean
  self.mean += delta / self.n.to_double()
  self.squares += delta * (value - self.mean)
}

///|
fn Running::variance(a : Running, b : Running) -> Double {
  let count = (a.n + b.n).to_double()
  if a.n == 0 || b.n == 0 {
    return (a.squares + b.squares) / (count - 1.0)
  }
  let delta = a.mean - b.mean
  let change = delta * delta * a.n.to_double() * b.n.to_double() / count
  (a.squares + b.squares + change) / (count - 1.0)
}

///|
fn jitter(rows : Array[Array[Double]], cut : Int32) -> Trial {
  let a = @roundonce.Moments::new()
  let b = @roundonce.Moments::new()
  let p : Running = { n: 0, mean: 0.0, squares: 0.0, }
  let q : Running = { n: 0, mean: 0.0, squares: 0.0, }
  for i, row in rows {
    if i < cut {
      a.add(row[0]).unwrap()
      p.push(row[0])
    } else {
      b.add(row[0]).unwrap()
      q.push(row[0])
    }
  }
  let left = a.snapshot()
  let right = b.snapshot()
  let s = @roundonce.Moments::restore(left).unwrap()
  s.merge(@roundonce.Moments::restore(right).unwrap())
  {
    plain: wide(p.variance(q)),
    exact: wide(s.variance(sample=true).unwrap()),
    left,
    right,
    merged: s.snapshot(),
  }
}

///|
fn calibrate(
  rows : Array[Array[Double]],
  cut : Int32,
  query : Double,
) -> Trial raise Invalid {
  let a = @roundonce.PairedMoments::new()
  let b = @roundonce.PairedMoments::new()
  for i, row in rows {
    let batch = if i < cut { a } else { b }
    batch.add(row[0], row[1]).unwrap()
  }
  let left = a.snapshot()
  let right = b.snapshot()
  let s = @roundonce.PairedMoments::restore(left).unwrap()
  s.merge(@roundonce.PairedMoments::restore(right).unwrap())
  guard s.fit_y_on_x() is Some(line) else {
    raise Bad("第一列至少需要两个不同的数值")
  }
  let separate = line.slope() * query + line.intercept()
  {
    plain: wide(separate),
    exact: wide(line.predict(query).unwrap()),
    left,
    right,
    merged: s.snapshot(),
  }
}

///|
fn evaluate(request : Request) -> Array[Trial] raise Invalid {
  let kind = request.kind
  let width = match kind {
    "sum" | "jitter" | "float" => 1
    "dot" | "fit" => 2
    _ => raise Bad("找不到该实验")
  }
  let n = request.rows.length()
  if n < 2 || n > 12 {
    raise Bad("请填写 2 到 12 行数据")
  }
  let rows = request.rows.map(row => {
    if row.length() != width {
      raise Bad("请检查每行的列数")
    }
    row.map(number)
  })
  let query = number(request.query)
  Array::makei(n + 1, cut => {
    match kind {
      "jitter" => jitter(rows, cut)
      "fit" => calibrate(rows, cut, query)
      _ => reduce(kind, rows, cut)
    }
  })
}

///|
/// Numeric inputs cross the boundary as hexadecimal binary64 words.
#export_name("experiment")
pub fn experiment(text : String) -> String {
  let request : Request = @json.from_json(@json.parse(text)) catch {
    _ => return Json::string("输入格式错误").stringify()
  }
  let trials = evaluate(request) catch {
    Bad(msg) => return Json::string(msg).stringify()
  }
  @json.to_json(trials).stringify()
}
