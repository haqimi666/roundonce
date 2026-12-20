import { experiment } from "./_build/js/release/build/local/roundonce_lab/roundonce_lab.js";
import { alarm, calculate, cases, openExperiment } from "./experiments.mjs";

const $ = id => document.getElementById(id);
const text = (id, value) => { $(id).textContent = value; };
const element = (tag, value = "") => {
  const el = document.createElement(tag);
  el.textContent = value;
  return el;
};
const preferences = new Map();
let kind;
let results;
let cut = 2;
let pendingImport = null;

function small(s, width) {
  if (s.length <= width) return s;
  const x = Number(s);
  if (!Number.isFinite(x)) return s;
  if (Math.abs(x) >= 0.0001 && Math.abs(x) < 1e5) return "≈" + x.toPrecision(5);
  return "≈" + x.toExponential(2);
}

function bitPlot(id, value) {
  text(id, value.text);
  text(id + "Word", "0x" + value.bits);
  const size = value.bits.length * 4;
  const source = BigInt("0x" + value.bits).toString(2).padStart(size, "0");
  const row = $(id + "Bits");
  row.replaceChildren();
  const e = size === 64 ? 12 : 9;
  for (const group of [source.slice(0,1), source.slice(1,e), source.slice(e)]) {
    const run = element("span");
    run.style.flexGrow = group.length;
    run.style.flexBasis = "0";
    for (const digit of group) {
      const bit = element("i");
      if (digit === "1") bit.className = "lit";
      run.append(bit);
    }
    row.append(run);
  }
}

function fitType() {
  for (const id of ["plain", "exact"]) {
    const node = $(id);
    node.style.fontSize = "";
    const width = node.clientWidth;
    const length = node.textContent.length;
    if (width && length > 7) {
      const px = Math.min(38, Math.max(14, Math.floor(width / (length * 0.62))));
      node.style.fontSize = px + "px";
    }
  }
}

function sequence() {
  const items = $("sequence");
  items.replaceChildren();
  const labels = results.labels;
  const space = items.clientWidth / labels.length;
  items.classList.toggle("dense", space < 45);
  const first = Number(labels[0]);
  const compact = space < 100;
  const showTime = !compact && getComputedStyle($("railHint")).display !== "none" && first === 1700000000000000;
  for (const [i, value] of labels.entries()) {
    const item = element("div");
    const line = results.lines[i];
    item.className = "item" + (i < cut ? "" : " b");
    item.title = "第 " + line + " 行 · " + value;
    const batch = i < cut ? "A" : "B";
    let label = value;
    if (kind === "sum" && Math.abs(Number(value)) === 2**53) {
      label = Number(value) < 0 ? "−2⁵³" : "2⁵³";
    } else if (kind === "jitter" && showTime &&
               (Number(value) === first || Number(value) === first + 1)) {
      label = Number(value) === first ? "T" : "T + 1";
    } else if (kind === "dot" || kind === "fit") {
      label = value.length > space / 11 ? "第 " + line + " 行" : value;
    } else {
      label = small(label, Math.max(5, Math.floor(space / 11)));
    }
    if (!compact) item.append(element("small", batch + " · " + line));
    if (compact || label.length * 10 > space - 28) label = (space < 45 ? "" : "#") + line;
    item.append(element("span", label));
    items.append(item);
  }
  $("rail").style.setProperty("--cut", (100*cut/labels.length) + "%");
  text("railHint", compact ? "格内编号对应输入行" :
    kind === "jitter" && showTime ? "T = 1700000000000000" :
    "拖动分界线或用方向键");
}

function renderCut(position, follow = false) {
  if (!results) return;
  pendingImport = null;
  const n = results.labels.length;
  cut = Math.max(0, Math.min(position, n));
  const t = results.trials[cut];
  $("cut").max = String(n);
  $("cut").value = String(cut);
  $("cut").setAttribute("aria-valuetext", "A 批 " + cut + " 行，B 批 " + (n-cut) + " 行");
  $("prev").disabled = cut === 0;
  $("next").disabled = cut === n;
  text("cutLabel", cut + " + " + (n-cut));
  text("batchA", "A 批 · " + cut + " 行");
  text("batchB", "B 批 · " + (n-cut) + " 行");
  sequence();
  bitPlot("plain", t.plain);
  bitPlot("exact", t.exact);
  fitType();
  const changes = (BigInt("0x" + t.plain.bits) ^ BigInt("0x" + t.exact.bits))
    .toString(2).replaceAll("0", "").length;
  const same = changes === 0;
  let summary = same ? "当前切法的结果逐位相同" : "当前结果有 " + changes + " 个二进制位不同";
  if (kind === "jitter") {
    summary = "阈值 0.36  ·  对照" + alarm(t.plain) + "，精确结果" + alarm(t.exact);
  }
  text("bitSummary", summary);
  text("resultStatus", cases[kind].plain + "为 " + t.plain.text + "，合并结果为 " + t.exact.text);
  for (const [i, button] of Array.from($("choices").children).entries()) {
    button.setAttribute("aria-pressed", String(i === cut));
    if (i === cut && follow) {
      const scroll = button.parentNode.parentNode;
      const box = button.getBoundingClientRect();
      const parent = scroll.getBoundingClientRect();
      if (box.right > parent.right) scroll.scrollLeft += box.right - parent.right + 4;
      if (box.left < parent.left) scroll.scrollLeft -= parent.left - box.left + 4;
    }
  }
  text("recordId", t.merged.split(":")[0] + " · " + t.merged.length + " 字符");
  $("frames").replaceChildren();
  for (const [label, raw] of [["A 批",t.left],["B 批",t.right],["合并后",t.merged]]) {
    $("frames").append(element("h3", label), element("code",raw));
  }
}

function inputError(message = "") {
  const field = message.startsWith("查询时刻") ? "query" : "data";
  for (const id of ["data","query"]) {
    if (message && id === field) {
      $(id).setAttribute("aria-invalid","true");
      $(id).setAttribute("aria-describedby","error");
    } else {
      $(id).removeAttribute("aria-invalid");
      $(id).removeAttribute("aria-describedby");
    }
  }
  $("error").hidden = !message;
  text("error",message);
}

function update(position = cut) {
  pendingImport = null;
  const cfg = cases[kind];
  const raw = $("data").value;
  const query = $("query").value;
  const initial = raw.trim() === cfg.initial && (kind !== "fit" || query === cfg.query);
  text("title", initial ? cfg.title : cfg.name + " · 自定义数据");
  text("subtitle", initial ? cfg.note : "试着改变切分位置。每次计算都从当前输入重新开始。");
  text("plainTitle",cfg.plain);
  text("exactTitle",cfg.exact);
  text("method",cfg.method);
  text("whyTitle",initial ? "读懂这组结果" : "怎样比较");
  text("why",initial ? cfg.why : "上方两排色块对应计算结果的二进制位。两组数据各自保存，再恢复和合并。下方列出每种切分位置的对照值。");
  text("fileMessage","");
  text("count",raw.split("\n").filter(t => t.trim()).length + " / 12 行");
  try {
    results = calculate(experiment,kind,raw,query);
    inputError();
    $("download").disabled = false;
    $("records").hidden = false;
    $("cut").disabled = false;
    $("board").classList.remove("inactive");
  } catch (error) {
    results = null;
    inputError(error.message);
    text("resultStatus","");
    for (const id of ["choices","sequence","plainBits","exactBits","frames"]) $(id).replaceChildren();
    for (const id of ["invariant","batchA","batchB","railHint","plainWord","exactWord","sweepTip","recordId"]) text(id,"");
    for (const id of ["cut","download","prev","next"]) $(id).disabled = true;
    $("cut").setAttribute("aria-valuetext","请先检查输入数据");
    $("records").hidden = true;
    $("board").classList.add("inactive");
    text("plain","—");
    text("exact","—");
    text("cutLabel","—");
    text("bitSummary","请先检查输入数据");
    return;
  }
  const n = results.labels.length;
  const choices = $("choices");
  choices.replaceChildren();
  for (const [i,trial] of results.trials.entries()) {
    const button = element("button");
    button.className = "choice";
    button.title = cfg.plain + " · " + trial.plain.text;
    button.setAttribute("aria-label",i + " 加 " + (n-i) + "，对照值 " + trial.plain.text);
    button.append(element("span",i + " + " + (n-i)),element("b",small(trial.plain.text,9)));
    button.addEventListener("click",() => renderCut(i));
    choices.append(button);
  }
  const unique = new Set(results.trials.map(t => t.plain.bits)).size;
  text("invariant","✓  " + (n+1) + " 种切法的合并状态相同");
  text("sweepTip","对照值共 " + unique + " 种。点击任意切法查看完整数值。");
  renderCut(position,true);
}

function select(next, saved = null) {
  if (kind) preferences.set(kind,{ data:$("data").value,query:$("query").value,cut });
  kind = next;
  const cfg = cases[kind];
  const initial = saved || preferences.get(kind) || { data:cfg.initial,query:cfg.query,cut:cfg.cut };
  for (const btn of $("tabs").children) btn.setAttribute("aria-pressed",String(btn.dataset.kind === kind));
  text("hint",kind === "fit" ? "每行填写时刻和计数，以空格分隔。" : kind === "dot" ? "每行填写一对因数，以空格分隔。" : "每行一个数，支持科学计数法。");
  text("format",kind === "float" ? "32 位单精度" : "64 位双精度");
  $("queryWrap").hidden = kind !== "fit";
  $("query").value = initial.query || "";
  $("data").value = initial.data;
  cut = initial.cut;
  update(cut);
}

for (const [i,[key,cfg]] of Object.entries(cases).entries()) {
  const btn = element("button");
  btn.dataset.kind = key;
  btn.append(element("b","0"+(i+1)),document.createTextNode(cfg.name));
  btn.addEventListener("click",() => { if (key !== kind) select(key); });
  $("tabs").append(btn);
}

$("cut").addEventListener("input",e => renderCut(Number(e.currentTarget.value),true));
$("prev").onclick = () => renderCut(cut-1,true);
$("next").onclick = () => renderCut(cut+1,true);
$("data").oninput = $("query").oninput = () => update();
$("rotate").onclick = () => {
  const lines = $("data").value.split("\n").filter(s => s.trim());
  if (lines.length < 2) return;
  lines.push(lines.shift());
  $("data").value = lines.join("\n");
  update();
};
$("reset").onclick = () => {
  const preset = cases[kind];
  select(kind, {data:preset.initial,query:preset.query,cut:preset.cut});
};
$("helpButton").onclick = () => $("help").showModal();
$("closeHelp").onclick = () => $("help").close();
$("download").onclick = () => {
  if (!results) return;
  const record = {
    version: 1, kind, data:$("data").value, query:$("query").value,
    cut, observed:results.trials[cut]
  };
  const blob = new Blob([JSON.stringify(record,null,2)], { type:"application/json" });
  const link = element("a");
  link.href = URL.createObjectURL(blob);
  link.download = "roundonce-" + kind + ".json";
  link.click();
  setTimeout(() => URL.revokeObjectURL(link.href),1000);
};
$("open").onclick = () => $("file").click();
$("file").onchange = async () => {
  const file = $("file").files[0];
  $("file").value = "";
  if (!file) return;
  // A later edit, split or file selection takes precedence over a slow read.
  pendingImport = file;
  $("fileMessage").classList.remove("ok");
  text("fileMessage","");
  let data;
  try {
    if (file.size > 128*1024) throw new Error("实验文件超过 128 KiB。");
    const source = await file.text();
    if (pendingImport !== file) return;
    data = openExperiment(experiment,source);
  } catch (error) {
    if (pendingImport !== file) return;
    pendingImport = null;
    text("fileMessage","载入失败。" + error.message);
    return;
  }
  select(data.kind,data);
  $("fileMessage").classList.add("ok");
  text("fileMessage","已用文件中的输入重新计算。");
};
new ResizeObserver(() => {
  if (results) { sequence();fitType(); }
}).observe($("rail"));
select("sum");
