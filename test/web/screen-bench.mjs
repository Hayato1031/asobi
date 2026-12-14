#!/usr/bin/env node
// The screen effects' speed (DESIGN.md section 16, "④ の細部": all five on a 1080p
// picture in at most 3 ms, in a real Chrome window):
//
//   node test/web/screen-bench.mjs              headless Chrome
//   node test/web/screen-bench.mjs --visible    a real Chrome window (headful, the real GPU)
//
// Options:
//   --frames N      frames measured for all five (default 600; each one alone: N / 5)
//   --size WxH      the picture's pixel size (default 1920x1080)
//
// Every frame a new picture is painted into a canvas of that size (not timed), then
// target.draw() lays the effects over it into another canvas, as the player will.
// "draw" is the wall time of draw() until its WebGL work is done (a one-pixel
// readPixels waits for it: gl.finish() alone does not, in Chrome); "gpu" the same
// work as the GPU's timer measures it (EXT_disjoint_timer_query, when Chrome offers
// it); both include taking the picture in (texImage2D). "frame" is the time between
// requestAnimationFrame callbacks (16.7 ms at 60 fps). "back to back" draws the
// frames one after another and waits once at the end: the time a frame costs when
// frames overlap. Headless Chrome may draw with another GPU path than a window: use
// --visible for the real numbers, and keep the window in front and untouched.
import { needChrome } from "./chrome-lib.mjs";
import { open, WEB } from "./screen-page.mjs";
import path from "node:path";

const args = process.argv.slice(2), opt = { visible: false, frames: 600, size: "1920x1080" };
for (let i = 0; i < args.length; i++) {
  const a = args[i];
  if (a === "--visible") opt.visible = true;
  else if (a === "--frames" || a === "--size") {
    const v = args[++i];
    if (v === undefined) { console.error(`${a} needs a value`); process.exit(2); }
    opt[a.slice(2)] = a === "--frames" ? Math.max(10, +v | 0) : v;
  } else { console.error(`unknown option ${a}`); process.exit(2); }
}
const sz = /^(\d+)x(\d+)$/.exec(opt.size);
if (!sz) { console.error("--size must look like 1920x1080"); process.exit(2); }
needChrome();

const PAGE = `
"use strict";
var W = ${+sz[1]}, H = ${+sz[2]}, src = document.createElement("canvas"), out = document.createElement("canvas");
src.width = out.width = W; src.height = out.height = H;
out.style.cssText = "width:100vw;height:100vh;object-fit:contain;display:block";
document.body.appendChild(out);
var pen = src.getContext("2d"), ox = out.getContext("2d"), gl = AsobiScreen.ok ? AsobiScreen._gl() : null;
var tq = gl && gl.getExtension("EXT_disjoint_timer_query"), pix = new Uint8Array(4);
function sync() { gl.readPixels(0, 0, 1, 1, gl.RGBA, gl.UNSIGNED_BYTE, pix); }

// A moving picture: rings and bars on black, every frame new.
function paint(t) {
  pen.fillStyle = "#06060c"; pen.fillRect(0, 0, W, H);
  pen.lineWidth = H / 120;
  for (var i = 0; i < 24; i++) {
    var a = t * 0.7 + i * 0.26, r = H * (0.06 + i * 0.018);
    pen.strokeStyle = "hsl(" + ((i * 23 + t * 40) % 360) + ",90%,60%)";
    pen.beginPath(); pen.arc(W / 2 + Math.cos(a) * H * 0.08, H / 2 + Math.sin(a) * H * 0.08, r, a, a + 4.5); pen.stroke();
  }
  for (i = 0; i < 12; i++) {
    pen.fillStyle = "hsla(" + (i * 30) + ",80%,55%,0.8)";
    pen.fillRect(((i * 0.083 + t * 0.05) % 1) * W, H * 0.85, W / 30, H * 0.1);
  }
}

function stats(a) {
  a = a.slice().sort(function (x, y) { return x - y; });
  var q = function (p) { return a[Math.min(a.length - 1, Math.floor(p * a.length))]; };
  return a.length ? { p50: q(0.5), p95: q(0.95), max: a[a.length - 1], n: a.length } : null;
}

// Measures n frames of these levels; answers { draw, gpu, frame } (ms).
window.run = function (levels, n) {
  return new Promise(function (done) {
    var target = AsobiScreen.target(), frame = { under: [0, 0, 0, 1], side: Math.min(W, H) };
    var draws = [], gpus = [], frames = [], pending = [], k = -10, last = null; // 10 frames to warm up
    function poll() {
      while (pending.length) {
        var q = pending[0];
        if (!tq.getQueryObjectEXT(q, tq.QUERY_RESULT_AVAILABLE_EXT)) break;
        if (!gl.getParameter(tq.GPU_DISJOINT_EXT)) gpus.push(tq.getQueryObjectEXT(q, tq.QUERY_RESULT_EXT) / 1e6);
        tq.deleteQueryEXT(q); pending.shift();
      }
    }
    function tick(now) {
      if (k >= 0 && last !== null) frames.push(now - last);
      last = now;
      var t = now / 1000;
      paint(t);
      sync();
      var q = tq && k >= 0 ? tq.createQueryEXT() : null;
      if (q) tq.beginQueryEXT(tq.TIME_ELAPSED_EXT, q);
      var t0 = performance.now();
      if (!target.draw(src, ox, levels, t, Math.floor(t * 12), frame)) throw new Error("draw failed");
      if (q) { tq.endQueryEXT(tq.TIME_ELAPSED_EXT); pending.push(q); }
      sync();
      if (k >= 0) draws.push(performance.now() - t0);
      if (tq) poll();
      if (++k < n) requestAnimationFrame(tick);
      else setTimeout(function () { if (tq) poll(); target.free(); done({ draw: stats(draws), gpu: stats(gpus), frame: stats(frames) }); }, 100);
    }
    requestAnimationFrame(tick);
  });
};
// n frames one after another, waited for once: ms a frame.
window.overlap = function (levels, n) {
  var target = AsobiScreen.target(), frame = { under: [0, 0, 0, 1], side: Math.min(W, H) }, i, t0;
  for (i = 0; i < n + 10; i++) {
    if (i === 10) { sync(); ox.getImageData(0, 0, 1, 1); t0 = performance.now(); }
    paint(i / 60);
    target.draw(src, ox, levels, i / 60, i / 5 | 0, frame);
  }
  sync(); ox.getImageData(0, 0, 1, 1);
  var ms = (performance.now() - t0) / n;
  target.free();
  return ms;
};
window.READY = true;
`;

const TRUE = { feedback: 0.5, pixelated: 0.4, glitch: 0.5, chromatic: 0.35, crt: 0.6 };
const ONE = { feedback: 1, pixelated: 1, glitch: 1, chromatic: 1, crt: 1 };
const page = await open({ "/screen.js": path.join(WEB, "screen.js"), "/bench-page.js": { body: PAGE, type: "text/javascript" } },
  { visible: opt.visible, width: 1280, height: 720 });
if (!page.gl) { console.error("no WebGL in this Chrome"); page.close(); process.exit(3); }
const fmt = (s) => s ? `${s.p50.toFixed(2).padStart(6)} ${s.p95.toFixed(2).padStart(6)} ${s.max.toFixed(2).padStart(6)}` : "     -      -      -";
console.log(`${opt.visible ? "visible" : "headless"} Chrome, ${page.gl}, picture ${opt.size}`);
console.log(`${"".padEnd(26)} ${"draw p50    p95    max".padEnd(23)} ${"gpu p50    p95    max".padEnd(22)} frame p50  p95    max   (ms)`);
const runs = [["all five at true", TRUE, opt.frames], ["all five at 1", ONE, opt.frames], ["none (all 0)", {}, opt.frames / 5 | 0]];
for (const n of Object.keys(TRUE)) runs.push([`${n} ${TRUE[n]}`, { [n]: TRUE[n] }, opt.frames / 5 | 0], [`${n} 1`, { [n]: 1 }, opt.frames / 5 | 0]);
try {
  for (const [name, levels, n] of runs) {
    const r = await page.chrome.evaluate(`run(${JSON.stringify(levels)}, ${n})`);
    console.log(`${name.padEnd(26)} ${fmt(r.draw)}  ${fmt(r.gpu)}  ${fmt(r.frame)}   (${n} frames)`);
  }
  for (const [name, levels] of [["all five at true", TRUE], ["all five at 1", ONE], ["none (all 0)", {}]]) {
    const ms = await page.chrome.evaluate(`overlap(${JSON.stringify(levels)}, 200)`);
    console.log(`back to back, ${name}: ${ms.toFixed(2)} ms a frame (200 frames)`);
  }
} finally {
  page.close();
}
