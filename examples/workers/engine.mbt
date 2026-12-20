///|
#export_name("create")
pub fn create() -> @roundonce.Moments {
  @roundonce.Moments::new()
}

///|
#export_name("add")
pub fn add(state : @roundonce.Moments, x : Double) -> Bool {
  state.add(x) is Ok(_)
}

///|
fn merge_frame(
  state : @roundonce.Moments,
  saved : String,
  limit : Int32,
) -> Bool {
  match @roundonce.Moments::restore(saved, limit~) {
    Ok(other) => {
      if other.count() == 0N {
        return false
      }
      state.merge(other)
      true
    }
    Err(_) => false
  }
}

///|
/// Validate caller-supplied records with the public limit.
#export_name("combine")
pub fn combine(state : @roundonce.Moments, saved : String) -> Bool {
  merge_frame(state, saved, 4096)
}

///|
/// The worker has already limited each input record. A temporary
/// count or coefficient may be longer after combining several batches.
#export_name("combineWorker")
pub fn combine_worker(state : @roundonce.Moments, saved : String) -> Bool {
  merge_frame(state, saved, saved.length())
}

///|
#export_name("save")
pub fn save(state : @roundonce.Moments) -> String {
  state.snapshot()
}
