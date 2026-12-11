#!/usr/bin/env node
// One command: makes the workload reels (bench-reels.rb), plays each in the real
// player in Chrome (bench.html), prints a table and writes JSON.
//
//   node test/web/bench.mjs                 headless Chrome, 2 s warm-up + 10 s per workload
//   node test/web/bench.mjs --visible       a real Chrome window (headful, real GPU) for real numbers
//
// Options:
//   --visible          headful Chrome; keep the window in front and untouched while it runs
//   --warm S           warm-up seconds (default 2)
//   --seconds S        measured seconds (default 10)
//   --only a,b         only these workloads (names as in tmp/bench/manifest.json)
//   --size WxH         window size (default 1280x800)
//   --rebuild          make the reels again (otherwise reuse tmp/bench when manifest.json is there)
//   --out PATH         JSON file (default tmp/bench/results-<headless|visible>.json)
//
// Frame timing comes from requestAnimationFrame. Headless Chrome has no real GPU
// or display, so its numbers say how heavy the DOM work is, not how smooth a
// screen would look: use --visible for that.
import fs from "node:fs";
import http from "node:http";
import path from "node:path";
import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { launch, needChrome } from "./chrome-lib.mjs";

const here = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(here, "../..");
const args = process.argv.slice(2);
const opt = { visible: false, warm: 2, seconds: 10, only: null, size: "1280x800", rebuild: false, out: null, dir: path.join(root, "tmp/bench") };
for (let i = 0; i < args.length; i++) {
  const a = args[i];
  if (a === "--visible") opt.visible = true;
  else if (a === "--rebuild") opt.rebuild = true;
  else if (["--warm", "--seconds", "--only", "--size", "--out", "--dir"].includes(a)) {
    const v = args[++i];
    if (v === undefined) { console.error(`${a} needs a value`); process.exit(2); }
    const k = a.slice(2);
    opt[k] = k === "warm" || k === "seconds" ? +v : k === "only" ? v.split(",") : v;
  } else { console.error(`unknown option ${a}`); process.exit(2); }
}
const sz = /^(\d+)x(\d+)$/.exec(opt.size);
if (!sz) { console.error("--size must look like 1280x800"); process.exit(2); }
const [W, H] = [+sz[1], +sz[2]];
needChrome();

// ---- the reels ---------------------------------------------------------------
const manifestPath = path.join(opt.dir, "manifest.json");
if (opt.rebuild || !fs.existsSync(manifestPath)) {
  console.error("making the workload reels (ruby test/web/bench-reels.rb) ...");
  const r = spawnSync("ruby", ["-I" + path.join(root, "lib"), path.join(here, "bench-reels.rb"), opt.dir], {
    stdio: ["ignore", "inherit", "inherit"], cwd: root, env: { ...process.env, LANG: "en_US.UTF-8", LC_ALL: "en_US.UTF-8" },
  });
  if (r.status !== 0) { console.error("bench-reels.rb failed"); process.exit(2); }
}
const manifest = JSON.parse(fs.readFileSync(manifestPath, "utf8"));
const todo = manifest.filter((m) => !opt.only || opt.only.includes(m.name));
if (!todo.length) { console.error("no workload matches --only"); process.exit(2); }

// ---- a small server for the page, the player and the reels -------------------
const server = http.createServer((req, res) => {
  const u = new URL(req.url, "http://x");
  let file = null, type = "text/plain";
  if (u.pathname === "/bench.html") { file = path.join(here, "bench.html"); type = "text/html"; }
  else if (/^\/(player|check|paint)\.js$/.test(u.pathname)) { file = path.join(root, "lib/asobi/web", u.pathname.slice(1)); type = "text/javascript"; }
  else if (u.pathname.startsWith("/reels/") && /^\/reels\/[\w.-]+\.json$/.test(u.pathname)) { file = path.join(opt.dir, path.basename(u.pathname)); type = "application/json"; }
  if (!file || !fs.existsSync(file)) { res.writeHead(404); res.end("not found"); return; }
  res.writeHead(200, { "content-type": type + "; charset=utf-8", "content-length": fs.statSync(file).size, "cache-control": "no-store" });
  fs.createReadStream(file).pipe(res);
});
await new Promise((r) => server.listen(0, "127.0.0.1", r));
const base = `http://127.0.0.1:${server.address().port}`;

// ---- run ---------------------------------------------------------------------
const chrome = await launch({ headless: !opt.visible, width: W, height: H, emulate: !opt.visible, extraArgs: ["--js-flags=--expose-gc"], profileIn: opt.dir });
const results = [];
const f = (x, d = 1) => (x === null || x === undefined ? "-" : x.toFixed(d));
try {
  for (const m of todo) {
    if (m.capped) { results.push({ ...m, skipped: m.capped }); console.error(`${m.name}: ${m.capped}`); continue; }
    process.stderr.write(`${m.name} ... `);
    await chrome.goto(`${base}/bench.html?reel=${encodeURIComponent(m.name)}&warm=${opt.warm * 1000}&dur=${opt.seconds * 1000}`);
    const r = await chrome.evaluate("run()");
    results.push({ ...m, measured: r });
    process.stderr.write(`p50 ${f(r.interval.p50)} ms, p99 ${f(r.interval.p99)} ms, long ${r.longFrames}\n`);
  }
} finally {
  chrome.close();
  server.close();
}

// ---- table and JSON ----------------------------------------------------------
const rows = [["workload", "shapes", "build s", "reel MB", "frames", "shown ms", "p50 ms", "p95 ms", "p99 ms", "long", "dropped", "apply p50", "apply p95", "tick p95", "heap MB"]];
for (const r of results) {
  const x = r.measured;
  rows.push([r.name, String(r.shapes ?? "-"), f(r.build_s), f(r.reel_bytes / 1e6), r.canvas ? "Canvas" : String(r.frames ?? "-"),
    ...(x ? [f(x.arrival.shownMs), f(x.interval.p50), f(x.interval.p95), f(x.interval.p99), String(x.longFrames), String(x.droppedEstimate), f(x.apply.p50, 2), f(x.apply.p95, 2), f(x.tick.p95, 2), x.memory ? f(x.memory.usedMB, 0) : "-"] : [r.skipped || "skipped", "", "", "", "", "", "", "", "", ""])]);
}
const widths = rows[0].map((_, c) => Math.max(...rows.map((r) => r[c].length)));
console.log(rows.map((r) => r.map((cell, c) => (c === 0 ? cell.padEnd(widths[c]) : cell.padStart(widths[c]))).join("  ")).join("\n"));
const first = results.find((r) => r.measured)?.measured;
if (first) console.log(`\n${opt.visible ? "visible" : "headless"} Chrome, window ${first.viewport[0]}x${first.viewport[1]} @${first.viewport[2]}x, display interval ${f(first.displayIntervalMs, 2)} ms; ${opt.warm} s warm-up + ${opt.seconds} s measured per workload; long = interval > 1.5 x display interval. shown = from the reel handed to the player to the next frame after it was drawn (bench.html); apply = innerHTML set; tick = the player's whole rAF callback.`);

const out = opt.out || path.join(opt.dir, `results-${opt.visible ? "visible" : "headless"}.json`);
fs.writeFileSync(out, JSON.stringify({ mode: opt.visible ? "visible" : "headless", date: new Date().toISOString(), chrome: chrome.chromePath, options: { warm: opt.warm, seconds: opt.seconds, size: opt.size }, results }, null, 2));
console.log(`JSON: ${out}`);
process.exit(0);
