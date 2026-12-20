///|
/// Use decimal strings so an overflowing variance remains distinguishable
/// from a missing sample variance. Preserve a negative underflow.
fn decimal(x : Double) -> String {
  if x.reinterpret_as_uint64() == 0x8000000000000000UL {
    return "-0"
  }
  if x.is_pos_inf() {
    return "Infinity"
  }
  if x.is_neg_inf() {
    return "-Infinity"
  }
  x.to_string()
}

///|
#derive(ToJson)
priv struct Summary {
  count : String
  sum : String
  mean : String
  variance : String
  sample_variance : String?
  stddev : String
  rms : String
}

///|
/// Empty groups are never printed by the command.
#export_name("report")
pub fn report(state : @roundonce.Moments) -> String {
  if state.count() == 0N {
    return "null"
  }
  let summary : Summary = {
    count: state.count().to_string(),
    sum: decimal(state.total()),
    mean: decimal(state.mean().unwrap()),
    variance: decimal(state.variance().unwrap()),
    sample_variance: state.variance(sample=true).map(decimal),
    stddev: decimal(state.stddev().unwrap()),
    rms: decimal(state.rms().unwrap()),
  }
  @json.to_json(summary).stringify()
}
