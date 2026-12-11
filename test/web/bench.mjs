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
//   --dir PATH         where the reels, the Chrome profile and recordings go (default tmp/bench)
//   --record S         then record S seconds of each moving workload with the player's
//                      button and measure the video with ffprobe (frames, intervals; the
//                      file is deleted after); the final check is 60 s with --visible
//
// The moving workloads (moving-*, react-*) are Canvas reels made here, not by
// bench-reels.rb: 20,000 circles turning as one, pulsing one by one, and under
// hover reacts with the pointer on them (looked for every frame). While each is
// measured the same reel is handed to update() every 500 ms, as a new reel
// arriving: "update" is that call (its check and prepare halves are in the JSON),
// "max" the longest frame; "wall" (JSON) the same intervals as performance.now()
// reads them in each callback, where a long update shows even headless.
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
const opt = { visible: false, warm: 2, seconds: 10, only: null, size: "1280x800", rebuild: false, out: null, dir: path.join(root, "tmp/bench"), record: 0 };
for (let i = 0; i < args.length; i++) {
  const a = args[i];
  if (a === "--visible") opt.visible = true;
  else if (a === "--rebuild") opt.rebuild = true;
  else if (["--warm", "--seconds", "--only", "--size", "--out", "--dir", "--record"].includes(a)) {
    const v = args[++i];
    if (v === undefined) { console.error(`${a} needs a value`); process.exit(2); }
    const k = a.slice(2);
    opt[k] = k === "warm" || k === "seconds" || k === "record" ? +v : k === "only" ? v.split(",") : k === "dir" ? path.resolve(v) : v;
  } else { console.error(`unknown option ${a}`); process.exit(2); }
}
const sz = /^(\d+)x(\d+)$/.exec(opt.size);
if (!sz) { console.error("--size must look like 1280x800"); process.exit(2); }
const [W, H] = [+sz[1], +sz[2]];
needChrome();

// ---- the reels ---------------------------------------------------------------
// The moving Canvas reels (DESIGN.md section 16), made here: n small circles in a
// grid, as the still canvas-N ones (three colours on a dark paper).
function moving(kind, n) {
  const cols = Math.ceil(Math.sqrt(n)), gap = 3, side = cols * gap + 20, r = side * Math.SQRT1_2;
  const dot = (i, inner) => ["move", -side / 2 + 11 + (i % cols) * gap, -side / 2 + 11 + Math.floor(i / cols) * gap, inner];
  const pulse = (i, o) => ["word", { is: "pulse", every: 1, to: 1.5, ...o }, ["draw", 0, i % 3], [-1.5, -1.5, 3, 3]];
  const all = (f) => Array.from({ length: n }, (_, i) => f(i));
  const scene = kind === "spin" ? ["word", { is: "spin", every: 4 }, ["group", all((i) => dot(i, ["draw", 0, i % 3]))], [-r, -r, 2 * r, 2 * r]]
    : kind === "pulse" ? ["group", all((i) => dot(i, pulse(i, { delay: (i % 97 + 1) / 98 })))]
    : ["group", all((i) => dot(i, ["react", { turn: "hover" }, pulse(i)]))];
  return { asobi: "canvas", v: 1, view: [-side / 2, -side / 2, side, side], background: [16, 16, 24, 1], fps: 60,
           colors: [[220, 20, 60, 1], [255, 165, 0, 1], [255, 215, 0, 1]], gradients: [], looks: [{ fill: 0 }, { fill: 1 }, { fill: 2 }],
           shapes: [["circle", 1]], fonts: [], shared: [], scene, code: null, error: null };
}
const MOVING = {
  "moving-spin-20000": { shapes: 20000, make: () => moving("spin", 20000) },
  "moving-pulse-20000": { shapes: 20000, make: () => moving("pulse", 20000) },
  "react-hover-20000": { shapes: 20000, make: () => moving("hover", 20000), pointer: true },
};
const made = {};
const movingNames = Object.keys(MOVING);
const manifestPath = path.join(opt.dir, "manifest.json");
const onlyMoving = opt.only && opt.only.every((n) => MOVING[n]);
if (!onlyMoving && (opt.rebuild || !fs.existsSync(manifestPath))) {
  console.error("making the workload reels (ruby test/web/bench-reels.rb) ...");
  const r = spawnSync("ruby", ["-I" + path.join(root, "lib"), path.join(here, "bench-reels.rb"), opt.dir], {
    stdio: ["ignore", "inherit", "inherit"], cwd: root, env: { ...process.env, LANG: "en_US.UTF-8", LC_ALL: "en_US.UTF-8" },
  });
  if (r.status !== 0) { console.error("bench-reels.rb failed"); process.exit(2); }
}
const manifest = (onlyMoving ? [] : JSON.parse(fs.readFileSync(manifestPath, "utf8")))
  .concat(movingNames.map((name) => ({ name, shapes: MOVING[name].shapes, canvas: true, moving: true })));
const todo = manifest.filter((m) => !opt.only || opt.only.includes(m.name));
if (!todo.length) { console.error("no workload matches --only"); process.exit(2); }

// ---- a small server for the page, the player and the reels -------------------
let recordingFile = null;
const server = http.createServer((req, res) => {
  const u = new URL(req.url, "http://x");
  let file = null, type = "text/plain";
  if (req.method === "POST" && u.pathname === "/recording") { // the page's video, kept until it is measured
    recordingFile = path.join(opt.dir, "recording." + (/mp4/.test(req.headers["content-type"] || "") ? "mp4" : "webm"));
    req.pipe(fs.createWriteStream(recordingFile)).on("finish", () => { res.writeHead(204); res.end(); });
    return;
  }
  const name = u.pathname.slice(7, -5); // /reels/NAME.json
  if (u.pathname.startsWith("/reels/") && MOVING[name]) {
    const body = made[name] || (made[name] = Buffer.from(JSON.stringify(MOVING[name].make())));
    res.writeHead(200, { "content-type": "application/json; charset=utf-8", "content-length": body.length, "cache-control": "no-store" });
    res.end(body);
    return;
  }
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

// A recording's video frames, measured with ffprobe: how many, their size, the
// intervals between them (ms). The file is deleted after.
const FFPROBE = ["/opt/homebrew/bin/ffprobe", "/usr/local/bin/ffprobe", "/usr/bin/ffprobe"].find((p) => fs.existsSync(p)) || "ffprobe";
function measureVideo(file) {
  try {
    const r = spawnSync(FFPROBE, ["-v", "error", "-select_streams", "v:0", "-show_entries", "stream=codec_name,width,height",
      "-show_entries", "frame=best_effort_timestamp_time", "-of", "json", file], { encoding: "utf8", maxBuffer: 64 << 20 });
    if (r.status !== 0) return { error: (r.stderr || String(r.error)).trim().slice(0, 200) };
    const j = JSON.parse(r.stdout), st = j.streams[0] || {};
    const t = j.frames.map((x) => +x.best_effort_timestamp_time).filter(Number.isFinite).sort((a, b) => a - b);
    const gaps = t.slice(1).map((x, i) => (x - t[i]) * 1000).sort((a, b) => a - b);
    const at = (q) => gaps[Math.min(gaps.length - 1, Math.ceil(q * gaps.length) - 1)];
    return { codec: st.codec_name, width: st.width, height: st.height, frames: t.length, seconds: t.length ? t[t.length - 1] - t[0] : 0,
             p50: at(0.5), p99: at(0.99), max: gaps[gaps.length - 1], over20: gaps.filter((g) => g > 20).length, over34: gaps.filter((g) => g > 34).length };
  } finally {
    fs.rmSync(file, { force: true });
  }
}
const results = [];
const f = (x, d = 1) => (x === null || x === undefined ? "-" : x.toFixed(d));
try {
  for (const m of todo) {
    if (m.capped) { results.push({ ...m, skipped: m.capped }); console.error(`${m.name}: ${m.capped}`); continue; }
    process.stderr.write(`${m.name} ... `);
    // the hover reacts: the pointer on the circle up and right of the middle (its centre is 1, 1 in the view)
    const k = m.moving && MOVING[m.name].pointer && Math.min(W, H) / JSON.parse(made[m.name] || (made[m.name] = Buffer.from(JSON.stringify(MOVING[m.name].make())))).view[2];
    const extra = m.moving ? `&again=500${k ? `&pointer=${Math.round(W / 2 + k)},${Math.round(H / 2 + k)}` : ""}${opt.record ? `&record=${opt.record}` : ""}` : "";
    await chrome.goto(`${base}/bench.html?reel=${encodeURIComponent(m.name)}&warm=${opt.warm * 1000}&dur=${opt.seconds * 1000}${extra}`);
    const r = await chrome.evaluate("run()");
    if (r.recording && recordingFile) { r.recording.video = measureVideo(recordingFile); recordingFile = null; }
    results.push({ ...m, ...(made[m.name] ? { reel_bytes: made[m.name].length } : {}), measured: r });
    process.stderr.write(`p50 ${f(r.interval.p50)} ms, p99 ${f(r.interval.p99)} ms, long ${r.longFrames}${r.updates ? `, update p50 ${f(r.updates.p50, 2)} ms (check ${f(r.updateParts.check.p50, 2)}, prepare ${f(r.updateParts.prepare.p50, 2)}), wall max ${f(r.wall.max)} ms` : ""}\n`);
  }
} finally {
  chrome.close();
  server.close();
}

// ---- table and JSON ----------------------------------------------------------
const rows = [["workload", "shapes", "build s", "reel MB", "frames", "shown ms", "p50 ms", "p95 ms", "p99 ms", "max ms", "long", "dropped", "apply p50", "apply p95", "tick p95", "update p50", "update max", "heap MB"]];
for (const r of results) {
  const x = r.measured;
  rows.push([r.name, String(r.shapes ?? "-"), f(r.build_s), f(r.reel_bytes / 1e6), r.canvas ? "Canvas" : String(r.frames ?? "-"),
    ...(x ? [f(x.arrival.shownMs), f(x.interval.p50), f(x.interval.p95), f(x.interval.p99), f(x.interval.max), String(x.longFrames), String(x.droppedEstimate), f(x.apply.p50, 2), f(x.apply.p95, 2), f(x.tick.p95, 2),
             x.updates ? f(x.updates.p50, 2) : "-", x.updates ? f(x.updates.max, 2) : "-", x.memory ? f(x.memory.usedMB, 0) : "-"] : [r.skipped || "skipped", "", "", "", "", "", "", "", "", "", "", "", ""])]);
}
const widths = rows[0].map((_, c) => Math.max(...rows.map((r) => r[c].length)));
console.log(rows.map((r) => r.map((cell, c) => (c === 0 ? cell.padEnd(widths[c]) : cell.padStart(widths[c]))).join("  ")).join("\n"));
for (const r of results) {
  const v = r.measured && r.measured.recording && r.measured.recording.video;
  if (v) console.log(`recording ${r.name}: ${v.error || `${v.codec} ${v.width}x${v.height}, ${v.frames} frames in ${f(v.seconds, 2)} s, interval p50 ${f(v.p50)} ms, p99 ${f(v.p99)} ms, max ${f(v.max)} ms, over 20 ms ${v.over20}, over 34 ms ${v.over34}`}`);
}
const first = results.find((r) => r.measured)?.measured;
if (first) console.log(`\n${opt.visible ? "visible" : "headless"} Chrome, window ${first.viewport[0]}x${first.viewport[1]} @${first.viewport[2]}x, display interval ${f(first.displayIntervalMs, 2)} ms; ${opt.warm} s warm-up + ${opt.seconds} s measured per workload; long = interval > 1.5 x display interval. shown = from the reel handed to the player to the next frame after it was drawn (bench.html); apply = innerHTML set; tick = the player's whole rAF callback.`);

const out = opt.out || path.join(opt.dir, `results-${opt.visible ? "visible" : "headless"}.json`);
fs.writeFileSync(out, JSON.stringify({ mode: opt.visible ? "visible" : "headless", date: new Date().toISOString(), chrome: chrome.chromePath, options: { warm: opt.warm, seconds: opt.seconds, size: opt.size }, results }, null, 2));
console.log(`JSON: ${out}`);
process.exit(0);
