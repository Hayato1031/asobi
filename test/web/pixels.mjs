#!/usr/bin/env node
// Compares two pictures pixel by pixel in headless Chrome.
//
//   node test/web/pixels.mjs A B [options]
//
// A and B are one of:
//   file.svg            an SVG file
//   reel.json[@N]       frame N (default 0) of a reel JSON, drawn the way the
//                       player draws it: the frame inside the reel's view box,
//                       on the reel's background (see lib/asobi/web/player.js)
//   X.canvas.json       a Canvas reel (DESIGN.md section 16), painted by
//                       lib/asobi/web/paint.js as the player paints it, over
//                       the reel's background (as a page lays it under the canvas)
//   svg:PATH, reel:PATH[@N], canvas:PATH   the same, with the kind spelled out
//
// Options:
//   --size WxH        CSS size to draw at (default 512x512)
//   --scale N         device scale factor (default 1; pixels are size x scale)
//   --threshold N     a pixel passes when its largest channel difference <= N (0-255, default 8)
//   --required P      percent of pixels that must pass (default 99.5)
//   --background C    colour under an SVG file (default: the Canvas reel's background
//                     when the other picture is one, else white; a reel uses its own)
//   --grain on|off    paint a Canvas reel's grain (default on, as the player does)
//   --filter on|off   blur a Canvas reel with ctx.filter where the browser has it
//                     (default on), or as where it is missing (off)
//   --paint PATH      another painter for Canvas reels (default lib/asobi/web/paint.js)
//   --between N       paint B once at device scale N between A and B: what the painter
//                     keeps from a picture (its layers, as big as it needed) must not
//                     change the next one (default 0: not)
//   --amp N           how much the diff map amplifies a difference (default 32)
//   --report PATH     HTML report with A, B and the diff map (default tmp/pixels/report.html)
//
// Prints a JSON summary. Exit code 0 when the passing fraction is at least
// --required, 1 when it is below, 2 on bad input or no Chrome.
//
// To add a kind of picture, add one entry to LOAD (Node: reads the file into
// a spec) and one to DRAW (page: draws that spec into a canvas context).
// test/web/pixels-corpus.mjs uses the same page for every Canvas reel of
// tmp/canvas (rake pixels).
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { launch } from "./chrome-lib.mjs";

const here = path.dirname(fileURLToPath(import.meta.url));
export const ROOT = path.resolve(here, "../..");
const PAINT = path.join(ROOT, "lib/asobi/web/paint.js");
const CHECK = path.join(ROOT, "lib/asobi/web/check.js");

// A colour of a Canvas reel ([r, g, b, alpha]) as CSS.
export const rgba = (c) => `rgba(${c[0]},${c[1]},${c[2]},${c[3]})`;

// ---- kinds, Node side: turn a file into a plain spec the page can draw --------
export const LOAD = {
  svg: (file) => ({ kind: "svg", text: fs.readFileSync(file, "utf8") }),
  reel: (file, frame) => {
    const reel = JSON.parse(fs.readFileSync(file, "utf8"));
    const n = frame === undefined ? 0 : +frame;
    if (!Array.isArray(reel.frames) || !(n >= 0 && n < reel.frames.length)) throw new Error(`${file}: no frame ${n} (reel has ${reel.frames?.length ?? 0})`);
    const v = Array.isArray(reel.view) && reel.view.length === 4 && reel.view[2] > 0 && reel.view[3] > 0 ? reel.view : [0, 0, 100, 100];
    return { kind: "reel", frame: reel.frames[n], view: v, background: reel.background || "white" };
  },
  canvas: (file) => {
    const reel = JSON.parse(fs.readFileSync(file, "utf8"));
    if (reel.asobi !== "canvas") throw new Error(`${file}: not a Canvas reel`);
    return { kind: "canvas", reel, background: rgba(reel.background) };
  },
};

export function parseInput(arg) {
  let kind, rest = arg;
  const m = /^(svg|reel|canvas):(.*)$/.exec(arg);
  if (m) { kind = m[1]; rest = m[2]; }
  let frame;
  const f = /^(.*)@(\d+)$/.exec(rest);
  if (f && (kind === "reel" || (!kind && /\.json$/i.test(f[1])))) { rest = f[1]; frame = f[2]; }
  if (!kind) kind = /\.canvas\.json$/i.test(rest) ? "canvas" : /\.json$/i.test(rest) ? "reel" : /\.svg$/i.test(rest) ? "svg" : null;
  if (!kind) throw new Error(`${arg}: cannot tell the kind (use .svg, .json, .canvas.json, or svg:/reel:/canvas: in front)`);
  if (!LOAD[kind]) throw new Error(`unknown kind ${kind}`);
  if (!fs.existsSync(rest)) throw new Error(`${rest}: no such file`);
  const spec = LOAD[kind](rest, frame);
  spec.label = arg;
  return spec;
}

// ---- the page: draws each spec into a canvas and compares ----------------------
// The check and the painter are put into the page as they are (classic scripts, as a saved .html does).
export function page(paint = PAINT) {
  const script = (file) => `<script>${fs.readFileSync(file, "utf8").replace(/<\/(script)/gi, "<\\/$1")}</script>`;
  return `<!doctype html><meta charset=utf-8><body style="margin:0">
${script(CHECK)}
${script(paint)}
<script>${PAGE_SCRIPT}</script>`;
}

const PAGE_SCRIPT = String.raw`
// Every canvas in software, as the SVG is drawn here. Once a canvas on the GPU (a
// photo's) is drawn into one of the painter's layers, Chrome keeps that layer on the
// GPU, and smooths the edges of every later picture in another way.
const getContext = HTMLCanvasElement.prototype.getContext;
HTMLCanvasElement.prototype.getContext = function (kind, o) { return getContext.call(this, kind, { ...o, willReadFrequently: true }); };

// Kinds, page side: draw one spec into ctx. W and H are device pixels.
const DRAW = {
  svg: async (ctx, spec, W, H, o) => {
    ctx.fillStyle = o.background; ctx.fillRect(0, 0, W, H);
    const doc = new DOMParser().parseFromString(spec.text, "image/svg+xml");
    const root = doc.documentElement;
    if (root.nodeName === "parsererror" || doc.querySelector("parsererror")) throw new Error(spec.label + ": not valid SVG");
    // Fit the picture to the canvas: keep its own box (viewBox, else width/height) and let it scale.
    const num = (a) => { const x = parseFloat(root.getAttribute(a)); return Number.isFinite(x) ? x : null; };
    const ow = num("width"), oh = num("height");
    if (!root.hasAttribute("viewBox") && ow && oh) root.setAttribute("viewBox", "0 0 " + ow + " " + oh);
    root.setAttribute("width", W); root.setAttribute("height", H);
    await drawSvgText(ctx, new XMLSerializer().serializeToString(root), W, H);
  },
  // The way player.js draws: an <svg> with the reel's view box, round joins and caps,
  // a background rect, and the frame inside.
  reel: async (ctx, spec, W, H) => {
    ctx.fillStyle = spec.background; ctx.fillRect(0, 0, W, H);
    const v = spec.view;
    await drawSvgText(ctx, '<svg xmlns="http://www.w3.org/2000/svg" width="' + W + '" height="' + H + '" viewBox="' + v.join(" ") +
      '" preserveAspectRatio="xMidYMid meet" stroke-linejoin="round" stroke-linecap="round"><rect x="' + v[0] + '" y="' + v[1] +
      '" width="' + v[2] + '" height="' + v[3] + '" fill="' + spec.background + '"/><g>' + spec.frame + '</g></svg>', W, H);
  },
  // A Canvas reel, painted by lib/asobi/web/paint.js (AsobiPaint) as the player paints it,
  // then its background laid under it, as a page lays it under the player's canvas
  // (paint.js colours only the reel's view, as svg.rb's background rect). A moving
  // one (spec.kept: a reel passed to keep) at the page's clock o.t, its value
  // reacts at o.value and the others at rest.
  canvas: async (ctx, spec, W, H, o) => {
    const picture = spec.kept ? KEPT.get(spec.kept) : await ready(spec.reel);
    if (!picture) throw new Error(spec.label + ": not kept");
    const drive = picture.reacts.map((r) => (r.turn === "value" ? +o.value || 0 : 0));
    picture.draw(ctx, W, H, { grain: o.grain !== "off", filter: o.filter !== "off", t: +o.t || 0, drive });
    ctx.globalCompositeOperation = "destination-over";
    ctx.fillStyle = spec.background; ctx.fillRect(0, 0, W, H);
    ctx.globalCompositeOperation = "source-over";
  },
};

// A Canvas reel made ready to draw, once its photos are there.
async function ready(reel) {
  const picture = AsobiPaint.prepare(reel);
  for (const photo of picture.photos || []) {
    if (photo.c.length) continue;
    await new Promise((there, no) => { photo.addEventListener("load", there); photo.addEventListener("error", () => no(new Error("a photo cannot be read"))); });
  }
  return picture;
}

// A Canvas reel kept prepared under a name (one at a time), as the player
// keeps it: through AsobiCheck.reel first. Answers null, or why it was refused.
const KEPT = new Map();
window.keep = async (name, reel) => {
  KEPT.clear();
  try { KEPT.set(name, await ready(AsobiCheck.reel(reel))); return null; } catch (e) { return String((e && e.message) || e); }
};

async function drawSvgText(ctx, svgText, W, H) {
  // A Blob URL made in this page keeps the canvas clean (a file:// <img> would taint it).
  const url = URL.createObjectURL(new Blob([svgText], { type: "image/svg+xml" }));
  try {
    const img = new Image();
    img.src = url;
    await img.decode();
    ctx.drawImage(img, 0, 0, W, H);
  } finally { URL.revokeObjectURL(url); }
}

async function paint(spec, W, H, o) {
  const canvas = document.createElement("canvas");
  canvas.width = W; canvas.height = H;
  const ctx = canvas.getContext("2d");
  if (!DRAW[spec.kind]) throw new Error("no way to draw kind " + spec.kind);
  await DRAW[spec.kind](ctx, spec, W, H, { ...o, ...spec.options });
  try { ctx.getImageData(0, 0, 1, 1); } catch (e) { throw new Error(spec.label + ": canvas is tainted, cannot read pixels (" + e.message + ")"); }
  return { canvas, data: ctx.getImageData(0, 0, W, H).data };
}

// o: width, height (CSS px), scale, threshold, amp, background, and images: false
// for the numbers alone.
window.compare = async (a, b, o) => {
  const W = Math.round(o.width * o.scale), H = Math.round(o.height * o.scale);
  const A = await paint(a, W, H, o);
  if (o.between) await paint(b, Math.round(o.width * o.between), Math.round(o.height * o.between), o);
  const B = await paint(b, W, H, o);
  const diff = o.images === false ? null : document.createElement("canvas");
  const n = W * H;
  let out = null;
  if (diff) { diff.width = W; diff.height = H; out = diff.getContext("2d").createImageData(W, H); }
  let over = 0, max = 0, sum = 0, x0 = W, y0 = H, x1 = -1, y1 = -1;
  for (let i = 0; i < n; i++) {
    const j = i * 4;
    const d = Math.max(Math.abs(A.data[j] - B.data[j]), Math.abs(A.data[j + 1] - B.data[j + 1]), Math.abs(A.data[j + 2] - B.data[j + 2]), Math.abs(A.data[j + 3] - B.data[j + 3]));
    sum += d;
    if (d > max) max = d;
    if (d > o.threshold) {
      over++;
      const x = i % W, y = (i - x) / W;
      if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y;
    }
    if (!out) continue;
    // Diff map: white where equal, deeper red the larger the (amplified) difference.
    // Pixels over the threshold never fade below a visible red.
    let v = Math.min(255, d * o.amp);
    if (d > o.threshold) v = Math.max(v, 160);
    out.data[j] = 255; out.data[j + 1] = 255 - v; out.data[j + 2] = 255 - v; out.data[j + 3] = 255;
  }
  if (out) diff.getContext("2d").putImageData(out, 0, 0);
  return {
    summary: {
      width: W, height: H, pixels: n,
      overThreshold: over,
      fractionWithin: (n - over) / n,
      maxDiff: max,
      meanDiff: sum / n,
      bboxOver: over ? [x0, y0, x1, y1] : null,
    },
    images: out ? { a: A.canvas.toDataURL("image/png"), b: B.canvas.toDataURL("image/png"), diff: diff.toDataURL("image/png") } : null,
  };
};

// The grain of two ways of drawing a picture: each pair is the picture with
// and without its grain, and the grain is what it adds to each pixel (the mean
// of r, g and b, 0-255). Answers the mean and standard deviation of each.
window.grainStats = async (pairs, o) => {
  const W = Math.round(o.width * o.scale), H = Math.round(o.height * o.scale);
  const stats = [];
  for (const [withGrain, without] of pairs) {
    const A = (await paint(withGrain, W, H, o)).data, B = (await paint(without, W, H, o)).data;
    let s = 0, s2 = 0;
    const n = W * H;
    for (let j = 0; j < 4 * n; j += 4) {
      const v = (A[j] - B[j] + A[j + 1] - B[j + 1] + A[j + 2] - B[j + 2]) / 3;
      s += v; s2 += v * v;
    }
    const mean = s / n;
    stats.push({ mean, sd: Math.sqrt(Math.max(0, s2 / n - mean * mean)) });
  }
  return stats;
};
window.READY = true;
`;

// ---- command line ---------------------------------------------------------------
function parseArgs(argv) {
  const o = { size: "512x512", scale: 1, threshold: 8, required: 99.5, background: null, grain: "on", filter: "on", paint: PAINT, amp: 32, between: 0,
    report: path.resolve(here, "../../tmp/pixels/report.html") };
  const files = [];
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a.startsWith("--")) {
      const key = a.slice(2);
      if (!(key in o)) throw new Error(`unknown option ${a}`);
      const val = argv[++i];
      if (val === undefined) throw new Error(`${a} needs a value`);
      o[key] = typeof o[key] === "number" ? +val : val;
      if (key === "report" || key === "paint") o[key] = path.resolve(val);
      if (typeof o[key] === "number" && Number.isNaN(o[key])) throw new Error(`${a}: not a number`);
    } else files.push(a);
  }
  return { o, files };
}

export function esc(t) { return String(t).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c])); }

function reportHtml(res, specs, o, passed) {
  const s = res.summary, cssW = o.width, cssH = o.height;
  const cell = (title, src) => `<figure><figcaption>${esc(title)}</figcaption><img src="${src}" width="${cssW}" height="${cssH}"></figure>`;
  return `<!doctype html><meta charset=utf-8><title>asobi pixel comparison</title>
<style>body{font:14px/1.5 system-ui,sans-serif;margin:20px;color:#222}h1{font-size:18px}
.row{display:flex;gap:16px;flex-wrap:wrap}figure{margin:0}figcaption{font-weight:600;margin-bottom:4px;word-break:break-all;max-width:${cssW}px}
img{display:block;border:1px solid #ccc;image-rendering:pixelated;background:#fff}
table{border-collapse:collapse;margin:12px 0}td{padding:2px 14px 2px 0}.pass{color:#0a7a2f}.fail{color:#b00020}</style>
<h1>asobi pixel comparison: <span class="${passed ? "pass" : "fail"}">${passed ? "PASS" : "FAIL"}</span></h1>
<table>
<tr><td>size</td><td>${s.width} x ${s.height} px (${cssW} x ${cssH} CSS, scale ${o.scale})</td></tr>
<tr><td>within threshold (${o.threshold}/255)</td><td>${(s.fractionWithin * 100).toFixed(4)} % (required ${o.required} %)</td></tr>
<tr><td>over threshold</td><td>${s.overThreshold} of ${s.pixels} pixels${s.bboxOver ? ", box " + s.bboxOver.join(", ") : ""}</td></tr>
<tr><td>max / mean difference</td><td>${s.maxDiff} / ${s.meanDiff.toFixed(4)} (of 255)</td></tr>
<tr><td>diff map</td><td>white = same; red = different, amplified x${o.amp}; anything over the threshold is at least mid red</td></tr>
</table>
<div class="row">${cell("A: " + specs[0].label, res.images.a)}${cell("B: " + specs[1].label, res.images.b)}${cell("difference", res.images.diff)}</div>`;
}

// Writes the page (with the painter at +paint+) into +dir+ and opens it in +chrome+.
export async function openPage(chrome, dir, paint) {
  fs.mkdirSync(dir, { recursive: true });
  const file = path.join(dir, "page.html");
  fs.writeFileSync(file, page(paint));
  await chrome.goto("file://" + file);
}

// Spec JSON for Runtime.evaluate (no "</" for an HTML parser to see).
export const js = (x) => JSON.stringify(x).replace(/</g, "\\u003c");

async function main() {
  let parsed;
  try { parsed = parseArgs(process.argv.slice(2)); } catch (e) { console.error(e.message); process.exit(2); }
  const { o, files } = parsed;
  if (files.length !== 2) { console.error(fs.readFileSync(fileURLToPath(import.meta.url), "utf8").split("\n").slice(1, 37).map((l) => l.replace(/^\/\/ ?/, "")).join("\n")); process.exit(2); }
  const m = /^(\d+)x(\d+)$/.exec(o.size);
  if (!m) { console.error("--size must look like 512x512"); process.exit(2); }
  o.width = +m[1]; o.height = +m[2];
  let specs;
  try { specs = files.map(parseInput); } catch (e) { console.error(e.message); process.exit(2); }
  o.background ??= specs.find((s) => s.kind === "canvas")?.background || "white";

  const work = fs.mkdtempSync(path.join(fs.realpathSync(process.env.TMPDIR || "/tmp"), "asobi-pixels-"));
  let chrome;
  try {
    chrome = await launch({ headless: true, width: Math.max(200, o.width), height: Math.max(200, o.height), scale: 1 });
    await openPage(chrome, work, o.paint);
    const res = await chrome.evaluate(`compare(${js(specs[0])}, ${js(specs[1])}, ${js(o)})`);
    const passed = res.summary.fractionWithin * 100 >= o.required;
    fs.mkdirSync(path.dirname(o.report), { recursive: true });
    fs.writeFileSync(o.report, reportHtml(res, specs, o, passed));
    console.log(JSON.stringify({ a: specs[0].label, b: specs[1].label, ...res.summary, threshold: o.threshold, required: o.required, passed, report: o.report }, null, 2));
    chrome.close();
    process.exitCode = passed ? 0 : 1;
  } catch (e) {
    console.error(e.message);
    process.exitCode = 2;
  } finally {
    chrome?.close();
    fs.rmSync(work, { recursive: true, force: true });
  }
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  await main();
  process.exit(process.exitCode ?? 0);
}
