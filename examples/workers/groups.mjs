import { add, combine, combineWorker, create, report, save } from "./_build/js/release/build/local/roundonce_workers/roundonce_workers.js";

function insert(groups, key, value) {
  const state = groups.get(key) ?? create();
  const ok = typeof value === "number" ? add(state, value)
    : typeof value === "string" && combine(state, value);
  if (!ok) return false;
  groups.set(key, state);
  return true;
}

function checkpoint(state) {
  const text = save(state);
  if (text.length > 4096) throw new Error("group exceeds the 4096-character checkpoint limit");
  return text;
}

export function aggregate(lines) {
  const groups = new Map();
  for (const [line, text] of lines) {
    let row;
    try {
      row = JSON.parse(text);
    } catch {
      throw new Error("line " + line + " contains invalid JSON");
    }
    if (!Array.isArray(row) || row.length !== 2 || typeof row[0] !== "string" ||
        !insert(groups, row[0], row[1])) {
      throw new Error("line " + line + " needs [group, finite number or nonempty rm1 checkpoint]");
    }
  }
  return [...groups].map(([key, state]) => [key, save(state)]);
}

export function collect(groups, rows) {
  for (const [key, saved] of rows) {
    const state = groups.get(key) ?? create();
    if (!combineWorker(state, saved)) throw new Error("invalid worker checkpoint");
    groups.set(key, state);
  }
}

export function* output(groups, states) {
  const keys = [...groups.keys()].sort();
  // Validate the size of every outgoing state before writing the first one.
  const frames = states ? keys.map(key => checkpoint(groups.get(key))) : null;
  for (const [i, key] of keys.entries()) {
    const value = frames ? frames[i] : JSON.parse(report(groups.get(key)));
    yield JSON.stringify([key, value]) + "\n";
  }
}
