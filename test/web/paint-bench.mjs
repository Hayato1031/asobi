#!/usr/bin/env node
// How long lib/asobi/web/paint.js takes to draw still Canvas reels: grids of
// 1,000 / 5,000 / 20,000 circles in one colour and in five, and three blurred
// pictures (20 dots glowing white: a canvas shadow; two shapes glowing in their
// own colours, and a square as high as the canvas blurred a little: blurs),
// these also as where ctx.filter is missing (Safari), in headless Chrome, at
// device scale 1 (1280 x 800 pixels) and 2 (2560 x 1600).
//
//   node test/web/paint-bench.mjs [--draws 30] [--paint PATH] [--visible] [--profile DIR]
//   node test/web/paint-bench.mjs --frames [--seconds 3] [--paint PATH] [--visible] [--profile DIR]
//   node test/web/paint-bench.mjs --node [--draws 30] [--paint PATH]
//
// For each: prepare() once, then --draws full draws. "draw" is the time in
// draw() (the commands), "flush" the time until the pixels are there: draw()
// and then a one-pixel getImageData, which makes Chrome finish every command
// and hand the pixels back to the page. Reading back again and again makes
// Chrome keep the canvas in memory and draw it without the GPU, so flush is
// the whole work done one way, not how fast a picture reaches the screen.
// Medians in milliseconds.
// --frames is the screen's number: each reel drawn again on every animation
// frame for --seconds, never read back (the canvas stays on the GPU), as a
// moving picture is drawn. It prints the frames a second, the time between
// frames (p50, p95, p99, the longest) and the median time in draw(). While a
// redraw fits in a frame, the frames come at the display's rate (60 Hz: 16.7
// ms apart, 120 Hz: 8.3 ms); "nothing" is that rate with nothing drawn.
// --paint draws with another copy of the painter (to compare two versions).
// --visible draws in a real Chrome window (headful, real GPU) at its own
// display scale: keep it in front and the machine quiet while it runs.
// --profile makes Chrome's profile in DIR (default: tmp/pixels/bench/).
// --node times draw() and hit() in plain Node instead, on a canvas that does
// nothing: the painter's own work, without Chrome's.
// The reels are made by Ruby into tmp/pixels/bench/. The moving ones (the
// 20,000 circles turning as one, and pulsing one by one) are made here from
// the still one's nodes, so that the numbers compare with its own; each draw
// is 1/60 s later on the page's clock. "hit" is the median time of picture.hit on the 20,000
// circles each in a click react and all in one: where none is (a miss, between
// circles), and on one.
import fs from "node:fs";
import path from "node:path";
import { createRequire } from "node:module";
import { execFileSync } from "node:child_process";
import { launch } from "./chrome-lib.mjs";
import { ROOT, js } from "./pixels.mjs";

const OUT = path.join(ROOT, "tmp/pixels/bench");
const args = process.argv.slice(2);
const opt = (name, value) => { const i = args.indexOf(`--${name}`); return i >= 0 ? args[i + 1] : value; };
const draws = +opt("draws", 30);
const visible = args.includes("--visible");
const frames = args.includes("--frames"), seconds = +opt("seconds", 3);
const paint = path.resolve(opt("paint", path.join(ROOT, "lib/asobi/web/paint.js")));

const RUBY = String.raw`
require "asobi"
require "json"
include Asobi
Reel.default_renderer = :canvas
out = ARGV[0]
[1000, 5000, 20_000].each do |n|
  cols = Math.sqrt(n).ceil
  side = cols * 3.0 + 20
  { "one" => [:crimson], "five" => %i[crimson orange gold teal navy] }.each do |name, colors|
    art = circle(1).repeat(n).in_grid(columns: cols, gap: 1).colored(*colors)
    File.write(File.join(out, "circles-#{n}-#{name}.canvas.json"), Reel.json(Reel.of(art, paper: [side, side], on: "#101018")))
  end
end
{
  "glow-dots" => [circle(4).repeat(20).in_grid(columns: 5, gap: 6).colored(:crimson, :gold, :teal).glowing(3, color: :white), [160, 100]],
  "glow-group" => [[circle(30).colored(from: :gold, to: :crimson), square(40).colored(:teal).move(right: 30)].to_art.glowing(6), [160, 100]],
  "blur-wide" => [square(100).colored(from: :gold, to: :crimson).blurred(0.2), [100, 100]]
}.each { |name, (art, paper)| File.write(File.join(out, "#{name}.canvas.json"), Reel.json(Reel.of(art, paper: paper, on: "#101018"))) }
`;

fs.mkdirSync(OUT, { recursive: true });
execFileSync("ruby", ["-Ilib", "-e", RUBY, OUT], { cwd: ROOT, env: { ...process.env, ASOBI_LIVE: "0", LANG: "en_US.UTF-8" }, stdio: "inherit" });
const reels = fs.readdirSync(OUT).filter((f) => f.endsWith(".canvas.json")).sort((a, b) => (parseInt(a.split("-")[1]) || 0) - (parseInt(b.split("-")[1]) || 0) || a.localeCompare(b));

// The moving reels and those for hits, from the 20,000 circles in one colour.
const still = JSON.parse(fs.readFileSync(path.join(OUT, "circles-20000-one.canvas.json"), "utf8"));
const items = still.scene[1], R = Math.hypot(still.view[2], still.view[3]) / 2;
const word = (is, child, o, room) => ["word", { is, every: 1, ...o }, child, room];
const moving = {
  "moving-spin-20000": { ...still, scene: word("spin", still.scene, { every: 7 }, [-R, -R, 2 * R, 2 * R]) },
  "moving-pulse-20000": { ...still, scene: ["group", items.map(([, x, y, d], i) => ["move", x, y, word("pulse", d, { to: 1.5, ...(i ? { delay: i / items.length } : {}) }, [-1.5, -1.5, 3, 3])])] },
};
const hitting = {
  "hit-each-20000": { ...still, scene: ["group", items.map(([, x, y, d]) => ["move", x, y, ["react", { turn: "click" }, d]])] },
  "hit-one-20000": { ...still, scene: ["react", { turn: "click" }, still.scene] },
};
const [, hx, hy] = items[items.length >> 1]; // a circle's centre; the view's centre lies between circles

const page = `<!doctype html><meta charset=utf-8><body style="margin:0;background:#101018">
<script>${fs.readFileSync(paint, "utf8").replace(/<\/(script)/gi, "<\\/$1")}</script>
<script>
const median = (xs) => xs.slice().sort((a, b) => a - b)[xs.length >> 1];
const q = (xs, p) => { const s = xs.slice().sort((a, b) => a - b); return s[Math.min(s.length - 1, Math.floor(p * s.length))]; };
// --frames: the reel (null: nothing) drawn on every animation frame for +seconds+, 1280 x 800 CSS pixels.
window.loop = (reel, scale, seconds, options) => new Promise((resolve) => {
  const canvas = document.createElement("canvas");
  canvas.width = 1280 * scale; canvas.height = 800 * scale;
  canvas.style.cssText = "display:block;width:1280px;height:800px";
  document.body.appendChild(canvas);
  const ctx = canvas.getContext("2d"), picture = reel && AsobiPaint.prepare(reel), gaps = [], work = [];
  let last = 0, start = 0;
  const tick = (t) => {
    if (last) gaps.push(t - last);
    last = t; start = start || t;
    if (options.clock) options.t = (t - start) / 1000;
    if (picture) { const s = performance.now(); picture.draw(ctx, canvas.width, canvas.height, options); work.push(performance.now() - s); }
    if (t - start < seconds * 1000) return requestAnimationFrame(tick);
    canvas.remove();
    resolve({ frames: gaps.length, fps: gaps.length / ((t - start) / 1000), p50: q(gaps, 0.5), p95: q(gaps, 0.95), p99: q(gaps, 0.99),
              max: Math.max(...gaps), draw: picture ? median(work) : 0, dpr: devicePixelRatio });
  };
  requestAnimationFrame(() => requestAnimationFrame(tick));
});
window.bench = (reel, scale, draws, options) => {
  const canvas = document.createElement("canvas");
  canvas.width = 1280 * scale; canvas.height = 800 * scale;
  document.body.appendChild(canvas);
  const ctx = canvas.getContext("2d");
  let t = performance.now();
  const picture = AsobiPaint.prepare(reel);
  const prepare = performance.now() - t;
  t = performance.now();
  picture.draw(ctx, canvas.width, canvas.height, options);
  ctx.getImageData(0, 0, 1, 1);
  const first = performance.now() - t;
  const draw = [], flush = [];
  for (let i = 0; i < draws; i++) {
    if (options.clock) options.t = (i + 1) / 60;
    t = performance.now();
    picture.draw(ctx, canvas.width, canvas.height, options);
    const u = performance.now();
    ctx.getImageData(0, 0, 1, 1);
    draw.push(u - t);
    flush.push(performance.now() - t);
  }
  canvas.remove();
  return { prepare, first, draw: median(draw), flush: median(flush) };
};
// The time of a hit at each of the view's points, once drawn: the median of
// count runs of 20 (the page's clock counts only tenths of a millisecond).
window.hits = (reel, scale, count, points) => {
  const canvas = document.createElement("canvas");
  canvas.width = 1280 * scale; canvas.height = 800 * scale;
  const picture = AsobiPaint.prepare(reel), k = AsobiPaint.fit(reel.view, canvas.width, canvas.height);
  picture.draw(canvas.getContext("2d"), canvas.width, canvas.height, {});
  return points.map(([x, y]) => {
    const times = [];
    let found = null;
    for (let i = 0; i < count; i++) {
      const t = performance.now();
      for (let j = 0; j < 20; j++) found = picture.hit(x * k[0] + k[1], y * k[0] + k[2]);
      times.push((performance.now() - t) / 20);
    }
    return { time: median(times), found: found.length };
  });
};
window.READY = true;
</script>`;
const n = (x) => x.toFixed(1).padStart(7);
const named = (f, filter) => f.replace(".canvas.json", "") + (filter ? "" : " (no filter)");
// Every reel to draw: { name, reel(), filters, clock }.
const all = [
  ...reels.map((f) => ({ name: f, reel: () => JSON.parse(fs.readFileSync(path.join(OUT, f), "utf8")), filters: f.startsWith("circles") ? [true] : [true, false] })),
  ...Object.entries(moving).map(([name, reel]) => ({ name, reel: () => reel, filters: [true], clock: true })),
];
const points = [[0, 0], [hx, hy]]; // in the view: between circles, on one

// The time in draw() and until the pixels are there: medians of --draws draws.
async function drawTimes(chrome) {
  console.log(`painter: ${path.relative(ROOT, paint)}; ${visible ? "visible" : "headless"} Chrome; ${draws} draws each; medians in ms`);
  console.log("reel                          scale  prepare  first   draw  flush");
  for (const { name, reel, filters, clock } of all) {
    for (const filter of filters) {
      for (const scale of [1, 2]) {
        const r = await chrome.evaluate(`bench(${js(reel())}, ${scale}, ${draws}, ${js({ filter, clock })})`);
        console.log(`${named(name, filter).padEnd(30)}${String(scale).padStart(5)}${n(r.prepare)}${n(r.first)}${n(r.draw)}${n(r.flush)}`);
      }
    }
  }
  console.log("hits (median ms)              scale   miss    hit");
  for (const [name, reel] of Object.entries(hitting)) {
    for (const scale of [1, 2]) {
      const [miss, hit] = await chrome.evaluate(`hits(${js(reel)}, ${scale}, 30, ${js(points)})`);
      console.log(`${name.padEnd(30)}${String(scale).padStart(5)}${miss.time.toFixed(3).padStart(7)}${hit.time.toFixed(3).padStart(7)}${miss.found || !hit.found ? "  (not as expected)" : ""}`);
    }
  }
}

// --frames: drawn on every animation frame for --seconds, and the time between frames.
async function everyFrame(chrome) {
  console.log(`painter: ${path.relative(ROOT, paint)}; ${visible ? "visible" : "headless"} Chrome; every frame for ${seconds} s; ms`);
  console.log("reel                          scale frames    fps    p50    p95    p99    max   draw  dpr");
  for (const entry of [null, ...all]) {
    const reel = entry && entry.reel();
    for (const filter of entry ? entry.filters : [true]) {
      for (const scale of [1, 2]) {
        const r = await chrome.evaluate(`loop(${reel ? js(reel) : "null"}, ${scale}, ${seconds}, ${js({ filter, clock: entry && entry.clock })})`);
        console.log(`${(entry ? named(entry.name, filter) : "nothing").padEnd(30)}${String(scale).padStart(5)}${String(r.frames).padStart(7)}` +
                    `${n(r.fps)}${n(r.p50)}${n(r.p95)}${n(r.p99)}${n(r.max)}${n(r.draw)}${String(r.dpr).padStart(5)}`);
      }
    }
  }
}

// --node: draw() and hit() in plain Node on a canvas that does nothing, 1280 x 800.
function inNode() {
  const nothing = () => {}, ctx = { getContextAttributes: () => ({}), measureText: () => ({ width: 10, fontBoundingBoxAscent: 8, fontBoundingBoxDescent: 2 }),
    getImageData: (x, y, w, h) => ({ data: new Uint8ClampedArray(w * h * 4) }), createImageData: (w, h) => ({ data: new Uint8ClampedArray(w * h * 4) }),
    createPattern: () => ({}), createLinearGradient: () => ({ addColorStop: nothing }), createRadialGradient: () => ({ addColorStop: nothing }),
    isPointInPath: () => false, isPointInStroke: () => false, fillStyle: "", strokeStyle: "", lineWidth: 1, font: "", textAlign: "", globalAlpha: 1,
    globalCompositeOperation: "", filter: "none", lineJoin: "", lineCap: "", textBaseline: "", direction: "", shadowColor: "", shadowBlur: 0,
    shadowOffsetX: 0, shadowOffsetY: 0, imageSmoothingQuality: "" };
  for (const m of ["save", "restore", "setTransform", "fill", "stroke", "fillRect", "strokeRect", "clearRect", "beginPath", "arc", "fillText",
    "strokeText", "drawImage", "clip", "putImageData"]) ctx[m] = nothing;
  // In this realm (a vm context's globals, Math among them, are slow to reach).
  globalThis.Path2D = class { arc() {} ellipse() {} rect() {} moveTo() {} lineTo() {} bezierCurveTo() {} quadraticCurveTo() {} closePath() {} };
  globalThis.document = { createElement: () => ({ width: 1, height: 1, getContext: () => ctx }) };
  createRequire(import.meta.url)(paint);
  const sandbox = globalThis;
  const median = (xs) => xs.slice().sort((a, b) => a - b)[xs.length >> 1];
  const time = (f) => { const t = performance.now(); f(); return performance.now() - t; };
  console.log(`painter: ${path.relative(ROOT, paint)}; Node ${process.version}, a canvas that does nothing; ${draws} draws each; medians in ms`);
  console.log("reel                          prepare   draw");
  for (const { name, reel, clock } of all.filter((e) => /20000|moving/.test(e.name))) {
    const r = JSON.parse(JSON.stringify(reel()));
    let picture;
    const prepare = time(() => { picture = sandbox.AsobiPaint.prepare(r); });
    const options = {}, times = [];
    for (let i = 0; i < draws + 5; i++) {
      if (clock) options.t = (i + 1) / 60;
      const t = time(() => picture.draw(ctx, 1280, 800, options));
      if (i >= 5) times.push(t); // after warming up
    }
    console.log(`${named(name, true).padEnd(30)}${n(prepare)}${n(median(times))}`);
  }
  console.log("hits (median ms)                 miss    hit");
  for (const [name, reel] of Object.entries(hitting)) {
    const picture = sandbox.AsobiPaint.prepare(JSON.parse(JSON.stringify(reel))), k = sandbox.AsobiPaint.fit(reel.view, 1280, 800);
    picture.draw(ctx, 1280, 800, {});
    const got = points.map(([x, y]) => {
      const times = [];
      let found;
      for (let i = 0; i < 220; i++) { const t = time(() => { found = picture.hit(x * k[0] + k[1], y * k[0] + k[2]); }); if (i >= 20) times.push(t); }
      return [median(times), found.length];
    });
    console.log(`${name.padEnd(30)}${got[0][0].toFixed(3).padStart(7)}${got[1][0].toFixed(3).padStart(7)}${got[0][1] || !got[1][1] ? "  (not as expected)" : ""}`);
  }
}

if (args.includes("--node")) inNode();
else {
  const work = fs.mkdtempSync(path.join(OUT, "work-"));
  fs.writeFileSync(path.join(work, "page.html"), page);
  // A visible window a little larger than the canvas, for --frames: all of it on the screen.
  const chrome = await launch({ headless: !visible, width: frames && visible ? 1300 : 1280, height: frames && visible ? 900 : 800,
                                emulate: !visible, profileIn: path.resolve(opt("profile", OUT)) });
  try {
    await chrome.goto("file://" + path.join(work, "page.html"));
    await (frames ? everyFrame(chrome) : drawTimes(chrome));
  } finally {
    chrome.close();
    fs.rmSync(work, { recursive: true, force: true });
  }
}
