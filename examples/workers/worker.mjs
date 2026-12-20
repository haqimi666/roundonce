import { parentPort } from "node:worker_threads";
import { aggregate } from "./groups.mjs";

parentPort.on("message", lines => {
  try {
    parentPort.postMessage({ rows: aggregate(lines) });
  } catch (error) {
    parentPort.postMessage({ problem: error.message });
  }
});
