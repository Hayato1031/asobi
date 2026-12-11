#!/usr/bin/env node
// How long lib/asobi/web/paint.js takes to draw still Canvas reels: grids of
// 1,000 / 5,000 / 20,000 circles in one colour and in five, and three blurred
// pictures (20 dots glowing white: a canvas shadow; two shapes glowing in their
// own colours, and a square as high as the canvas blurred a little: blurs),
// these also as where ctx.filter is missing (Safari), in headless Chrome, at
// device scale 1 (1280 x 800 pixels) and 2 (2560 x 1600).
//
//   node test/web/paint-bench.mjs [--draws 30] [--paint PATH] [--visible]
//   node test/web/paint-bench.mjs --frames [--seconds 3] [--paint PATH] [--visible]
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
// The reels are made by Ruby into tmp/pixels/bench/.
import fs from "node:fs";
import path from "node:path";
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
window.READY = true;
</script>`;
const work = fs.mkdtempSync(path.join(OUT, "work-"));
fs.writeFileSync(path.join(work, "page.html"), page);
// A visible window a little larger than the canvas, for --frames: all of it on the screen.
const chrome = await launch({ headless: !visible, width: frames && visible ? 1300 : 1280, height: frames && visible ? 900 : 800,
                              emulate: !visible, profileIn: OUT });
const n = (x) => x.toFixed(1).padStart(7);
const named = (f, filter) => f.replace(".canvas.json", "") + (filter ? "" : " (no filter)");

// The time in draw() and until the pixels are there: medians of --draws draws.
async function drawTimes() {
  console.log(`painter: ${path.relative(ROOT, paint)}; ${visible ? "visible" : "headless"} Chrome; ${draws} draws each; medians in ms`);
  console.log("reel                          scale  prepare  first   draw  flush");
  for (const f of reels) {
    const reel = JSON.parse(fs.readFileSync(path.join(OUT, f), "utf8"));
    for (const filter of f.startsWith("circles") ? [true] : [true, false]) {
      for (const scale of [1, 2]) {
        const r = await chrome.evaluate(`bench(${js(reel)}, ${scale}, ${draws}, ${js({ filter })})`);
        console.log(`${named(f, filter).padEnd(30)}${String(scale).padStart(5)}${n(r.prepare)}${n(r.first)}${n(r.draw)}${n(r.flush)}`);
      }
    }
  }
}

// --frames: drawn on every animation frame for --seconds, and the time between frames.
async function everyFrame() {
  console.log(`painter: ${path.relative(ROOT, paint)}; ${visible ? "visible" : "headless"} Chrome; every frame for ${seconds} s; ms`);
  console.log("reel                          scale frames    fps    p50    p95    p99    max   draw  dpr");
  for (const f of [null, ...reels]) {
    const reel = f && JSON.parse(fs.readFileSync(path.join(OUT, f), "utf8"));
    for (const filter of f && !f.startsWith("circles") ? [true, false] : [true]) {
      for (const scale of [1, 2]) {
        const r = await chrome.evaluate(`loop(${reel ? js(reel) : "null"}, ${scale}, ${seconds}, ${js({ filter })})`);
        console.log(`${(f ? named(f, filter) : "nothing").padEnd(30)}${String(scale).padStart(5)}${String(r.frames).padStart(7)}` +
                    `${n(r.fps)}${n(r.p50)}${n(r.p95)}${n(r.p99)}${n(r.max)}${n(r.draw)}${String(r.dpr).padStart(5)}`);
      }
    }
  }
}

try {
  await chrome.goto("file://" + path.join(work, "page.html"));
  await (frames ? everyFrame() : drawTimes());
} finally {
  chrome.close();
  fs.rmSync(work, { recursive: true, force: true });
}
