import { once } from "node:events";
import { createReadStream } from "node:fs";
import { writeFile } from "node:fs/promises";
import { Worker } from "node:worker_threads";
import { collect, output } from "./groups.mjs";

const usage = "node run.mjs [--workers N] [--batch N] [--states | --save-states NEW] [file ...]";

function options(args) {
  const cfg = { workers: 2, batch: 1024, states: false, paths: [] };
  for (let i = 0; i < args.length; i++) {
    const arg = args[i];
    if (arg === "--") {
      cfg.paths.push(...args.slice(i + 1));
      break;
    }
    if (arg === "--states" || arg === "--save-states") {
      if (cfg.states) throw new Error(usage);
      cfg.states = true;
      if (arg === "--save-states") {
        cfg.save = args[++i];
        if (!cfg.save || cfg.save.startsWith("-")) throw new Error("--save-states needs a new file path");
      }
    } else if (arg === "--batch" || arg === "--workers") {
      const limit = arg === "--batch" ? 65536 : 32;
      const next = args[++i] ?? "";
      if (!/^[1-9][0-9]*$/.test(next) || Number(next) > limit) {
        throw new Error(arg + " expects an integer from 1 to " + limit);
      }
      cfg[arg.slice(2)] = Number(next);
    } else if (arg.startsWith("-") && arg !== "-") throw new Error(usage);
    else cfg.paths.push(arg);
  }
  if (!cfg.paths.length) cfg.paths.push("-");
  if (cfg.paths.filter(p => p === "-").length > 1) throw new Error("stdin may appear only once");
  return cfg;
}

// Decode per file. A split UTF-8 sequence may cross a chunk boundary,
// but malformed bytes must never silently rename a group.
async function* lines(path) {
  const input = path === "-" ? process.stdin : createReadStream(path);
  const decoder = new TextDecoder("utf-8", { fatal: true, ignoreBOM: true });
  let fragments = [];
  let line = 0;
  function decode(bytes) {
    line++;
    try {
      const text = decoder.decode(bytes);
      return line === 1 && text.charCodeAt(0) === 0xfeff ? text.slice(1) : text;
    } catch {
      throw new Error("line " + line + " contains invalid utf-8");
    }
  }
  for await (const bytes of input) {
    let start = 0;
    for (let end = bytes.indexOf(10); end !== -1; end = bytes.indexOf(10, start)) {
      const part = bytes.subarray(start, end);
      yield decode(fragments.length ? Buffer.concat([...fragments, part]) : part);
      fragments = [];
      start = end + 1;
    }
    if (start < bytes.length) fragments.push(bytes.subarray(start));
  }
  if (fragments.length) yield decode(Buffer.concat(fragments));
}

// Each worker accepts at most one request per wave. A failure between
// waves also rejects the next request, even if the worker is already dead.
class Lane {
  constructor() {
    this.thread = new Worker(new URL("./worker.mjs", import.meta.url));
    const stop = error => {
      this.failure = error;
      this.pending?.reject(error);
      this.pending = undefined;
    };
    this.thread.on("error", stop);
    this.thread.on("exit", code => stop(this.failure ?? new Error("worker exited " + code)));
    this.thread.on("message", message => {
      this.pending.resolve(message);
      this.pending = undefined;
    });
  }

  send(rows) {
    if (this.failure) return Promise.reject(this.failure);
    return new Promise((resolve, reject) => {
      this.pending = { resolve, reject };
      this.thread.postMessage(rows);
    });
  }
}

async function processFile(path, cfg, lanes, groups) {
  let chunk = [];
  let wave = [];
  async function flush() {
    while (lanes.length < wave.length) lanes.push(new Lane());
    const replies = await Promise.all(wave.map((rows, i) => lanes[i].send(rows)));
    for (const reply of replies) {
      if (reply.problem) throw new Error(reply.problem);
      collect(groups, reply.rows);
    }
    wave = [];
  }
  let number = 0;
  for await (const text of lines(path)) {
    number++;
    if (!text.trim()) continue;
    chunk.push([number, text]);
    if (chunk.length === cfg.batch) {
      wave.push(chunk);
      chunk = [];
      if (wave.length === cfg.workers) await flush();
    }
  }
  if (chunk.length) wave.push(chunk);
  if (wave.length) await flush();
}

async function run(cfg) {
  const groups = new Map();
  const lanes = [];
  try {
    for (const path of cfg.paths) {
      try {
        await processFile(path, cfg, lanes, groups);
      } catch (error) {
        throw new Error((path === "-" ? "stdin" : path) + ": " + error.message);
      }
    }
  } finally {
    await Promise.all(lanes.map(lane => lane.thread.terminate()));
  }
  if (cfg.save) {
    const data = [...output(groups, true)].join("");
    await writeFile(cfg.save, data, { flag: "wx", encoding: "utf8" });
    return;
  }
  for (const line of output(groups, cfg.states)) {
    if (!process.stdout.write(line)) await once(process.stdout, "drain");
  }
}

try {
  if (process.argv.length === 3 && process.argv[2] === "--help") console.log(usage);
  else await run(options(process.argv.slice(2)));
} catch (error) {
  console.error(error.message);
  process.exitCode = 2;
}
