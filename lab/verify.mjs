import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { experiment } from "./_build/js/release/build/local/roundonce_lab/roundonce_lab.js";
import { alarm, cases, calculate, openExperiment, read } from "./experiments.mjs";

const expected = {
  sum: ["3ff0000000000000", "0", "ro1"],
  jitter: ["3fd5555555555555", "0.390625", "rm1"],
  dot: ["bc90000000000000", "0", "ro1"],
  float: ["3f800001", "1", "ro1"],
  fit: ["3fd5555555555555", "0.375", "rp1"]
};

for (const [kind, cfg] of Object.entries(cases)) {
  test(kind + " includes every split and restarts from the original data", () => {
    const {trials,labels} = calculate(experiment,kind,cfg.initial,cfg.query);
    const [word, plain, tag] = expected[kind];
    assert.equal(trials.length, labels.length + 1);
    assert.equal(trials[cfg.cut].plain.text, plain);
    for (const [cut,t] of trials.entries()) {
      assert.equal(t.exact.bits, word);
      assert.ok(t.left.startsWith(tag + ":" + cut + ":"));
      assert.ok(t.right.startsWith(tag + ":" + (labels.length-cut) + ":"));
      assert.equal(t.merged,trials[0].merged);
    }
    const reversed = cfg.initial.split("\n").reverse().join("\n");
    assert.equal(calculate(experiment,kind,reversed,cfg.query).trials[0].merged,trials[0].merged);
    const original = {kind,cut:cfg.cut,data:cfg.initial,query:cfg.query || ""};
    const replay = openExperiment(experiment, JSON.stringify({
      ...original, version:1, observed:{ exact:{ text:"changed" },merged:"changed" }
    }));
    assert.deepEqual(replay,original);
    const again = calculate(experiment,replay.kind,replay.data,replay.query);
    assert.deepEqual(again.trials,trials);
  });
}

test("the actual comparison depends on the location of the split", () => {
  const trial = name => calculate(experiment,name,cases[name].initial,"").trials;
  assert.deepEqual(trial("sum").map(t => t.plain.text), ["0","1","0","0"]);
  assert.deepEqual(trial("jitter").map(t => Number(t.plain.text) > 0.36),
    [true,false,false,true,true]);
});

test("stored binary inputs include subnormals and a signed zero", () => {
  const data = "5e-324\n-0\n1.7976931348623157e308";
  assert.deepEqual(read("sum",data,"").input.rows,
    [["0000000000000001"],["8000000000000000"],["7fefffffffffffff"]]);
  const s = calculate(experiment,"sum",data,"").trials[0];
  assert.equal(s.exact.bits,"7fefffffffffffff");
  const z = calculate(experiment,"dot","-5e-324 5e-324\n0 1","").trials[1];
  assert.equal(z.exact.bits,"8000000000000000");
  assert.equal(z.exact.text,"-0");
  const overflow = calculate(experiment,"sum","1e308\n1e308\n-1e308","").trials[2];
  assert.equal(overflow.plain.text,"+∞");
  assert.equal(Number(overflow.exact.text),1e308);
});

test("data has finite entries and each mode enforces its column count", () => {
  for (const raw of ["1","1\nfoo","1\n0x1","1\n2e400","1\n1e-500","1\n+.","1\n".repeat(13)]) {
    assert.throws(() => read("sum",raw,""));
  }
  assert.throws(() => read("dot","1 2\n1",""));
  assert.throws(() => calculate(experiment,"fit","2 1\n2 2","2"));
  assert.throws(() => read("fit","1 2\n2 1","-Infinity"));
  assert.throws(() => openExperiment(experiment, "null"));
  const good = { version:1,kind:"sum",query:"",cut:1,data:"1\n2" };
  for (const bad of [{version:0},{cut:3},{cut:0.5},{kind:"constructor"},{query:2},{data:[]}]) {
    assert.throws(() => openExperiment(experiment,JSON.stringify({...good,...bad})));
  }
  assert.equal(calculate(experiment,"sum","1\n".repeat(12),"").trials.length,13);
});

test("alarm reporting excludes invalid variance and preserves physical row numbers", () => {
  const result = calculate(experiment,"jitter","1e308\n\n-1e308","0");
  assert.deepEqual(result.lines,[1,3]);
  assert.equal(alarm(result.trials[0].plain),"无法判断");
  assert.equal(alarm(result.trials[0].exact),"告警");
  assert.equal(alarm({text:"-1"}),"无法判断");
  assert.equal(alarm({text:"NaN"}),"无法判断");
  assert.equal(alarm({text:"0.36"}),"未告警");
  for (const word of ["0_00000000000001","0x00000000000001","ffffffffffffffff"]) {
    const request = {kind:"sum",rows:[[word],[word]],query:"0000000000000000"};
    assert.equal(typeof JSON.parse(experiment(JSON.stringify(request))),"string");
  }
});

test("the offline file contains the tested modules and no remote scripts", async () => {
  const page = readFileSync(new URL("./_build/RoundOnce.html",import.meta.url),"utf8");
  const imports = Array.from(page.matchAll(/"(data:text\/javascript;base64,[A-Za-z0-9+/=]+)"/g),x => x[1]);
  assert.equal(imports.length,2);
  assert.doesNotMatch(page,/<script[^>]*\bsrc=|<link[^>]*\bhref=|<iframe/i);
  const [{experiment:embedded},ui] = await Promise.all(imports.map(url => import(url)));
  for (const [kind,cfg] of Object.entries(cases)) {
    assert.deepEqual(ui.calculate(embedded,kind,cfg.initial,cfg.query),
      calculate(experiment,kind,cfg.initial,cfg.query));
  }
});
