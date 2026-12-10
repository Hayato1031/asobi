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
//   svg:PATH, reel:PATH[@N]   the same, with the kind spelled out
//
// Options:
//   --size WxH        CSS size to draw at (default 512x512)
//   --scale N         device scale factor (default 1; pixels are size x scale)
//   --threshold N     a pixel passes when its largest channel difference <= N (0-255, default 8)
//   --required P      percent of pixels that must pass (default 99.5)
//   --background C    colour under an SVG file (default white; a reel uses its own)
//   --amp N           how much the diff map amplifies a difference (default 32)
//   --report PATH     HTML report with A, B and the diff map (default tmp/pixels/report.html)
//
// Prints a JSON summary. Exit code 0 when the passing fraction is at least
// --required, 1 when it is below, 2 on bad input or no Chrome.
//
// To add a kind of picture (say "a Canvas reel drawn by a new painter"), add one
// entry to LOAD (Node: reads the file into a spec) and one to DRAW (page: draws
// that spec into a canvas context). Nothing else changes.
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { launch } from "./chrome-lib.mjs";

const here = path.dirname(fileURLToPath(import.meta.url));

// ---- kinds, Node side: turn a file into a plain spec the page can draw --------
const LOAD = {
  svg: (file) => ({ kind: "svg", text: fs.readFileSync(file, "utf8") }),
  reel: (file, frame) => {
    const reel = JSON.parse(fs.readFileSync(file, "utf8"));
    const n = frame === undefined ? 0 : +frame;
    if (!Array.isArray(reel.frames) || !(n >= 0 && n < reel.frames.length)) throw new Error(`${file}: no frame ${n} (reel has ${reel.frames?.length ?? 0})`);
    const v = Array.isArray(reel.view) && reel.view.length === 4 && reel.view[2] > 0 && reel.view[3] > 0 ? reel.view : [0, 0, 100, 100];
    return { kind: "reel", frame: reel.frames[n], view: v, background: reel.background || "white" };
  },
};

function parseInput(arg) {
  let kind, rest = arg;
  const m = /^(svg|reel):(.*)$/.exec(arg);
  if (m) { kind = m[1]; rest = m[2]; }
  let frame;
  const f = /^(.*)@(\d+)$/.exec(rest);
  if (f && (kind === "reel" || (!kind && /\.json$/i.test(f[1])))) { rest = f[1]; frame = f[2]; }
  if (!kind) kind = /\.json$/i.test(rest) ? "reel" : /\.svg$/i.test(rest) ? "svg" : null;
  if (!kind) throw new Error(`${arg}: cannot tell the kind (use .svg, .json, or svg:/reel: in front)`);
  if (!LOAD[kind]) throw new Error(`unknown kind ${kind}`);
  if (!fs.existsSync(rest)) throw new Error(`${rest}: no such file`);
  const spec = LOAD[kind](rest, frame);
  spec.label = arg;
  return spec;
}

// ---- the page: draws each spec into a canvas and compares ----------------------
const PAGE = `<!doctype html><meta charset=utf-8><body style="margin:0">
<script>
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
  // A future kind goes here, e.g. canvasReel: async (ctx, spec, W, H) => { ...call the new painter... }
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
  const ctx = canvas.getContext("2d", { willReadFrequently: true });
  if (!DRAW[spec.kind]) throw new Error("no way to draw kind " + spec.kind);
  await DRAW[spec.kind](ctx, spec, W, H, o);
  try { ctx.getImageData(0, 0, 1, 1); } catch (e) { throw new Error(spec.label + ": canvas is tainted, cannot read pixels (" + e.message + ")"); }
  return { canvas, data: ctx.getImageData(0, 0, W, H).data };
}

window.compare = async (a, b, o) => {
  const W = Math.round(o.width * o.scale), H = Math.round(o.height * o.scale);
  const A = await paint(a, W, H, o), B = await paint(b, W, H, o);
  const diff = document.createElement("canvas");
  diff.width = W; diff.height = H;
  const dctx = diff.getContext("2d");
  const out = dctx.createImageData(W, H);
  const n = W * H;
  let over = 0, max = 0, sum = 0, x0 = W, y0 = H, x1 = -1, y1 = -1;
  const hist = {};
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
    // Diff map: white where equal, deeper red the larger the (amplified) difference.
    // Pixels over the threshold never fade below a visible red.
    let v = Math.min(255, d * o.amp);
    if (d > o.threshold) v = Math.max(v, 160);
    out.data[j] = 255; out.data[j + 1] = 255 - v; out.data[j + 2] = 255 - v; out.data[j + 3] = 255;
  }
  dctx.putImageData(out, 0, 0);
  return {
    summary: {
      width: W, height: H, pixels: n,
      overThreshold: over,
      fractionWithin: (n - over) / n,
      maxDiff: max,
      meanDiff: sum / n,
      bboxOver: over ? [x0, y0, x1, y1] : null,
    },
    images: { a: A.canvas.toDataURL("image/png"), b: B.canvas.toDataURL("image/png"), diff: diff.toDataURL("image/png") },
  };
};
window.READY = true;
</script>`;

// ---- command line ---------------------------------------------------------------
function parseArgs(argv) {
  const o = { size: "512x512", scale: 1, threshold: 8, required: 99.5, background: "white", amp: 32, report: path.resolve(here, "../../tmp/pixels/report.html") };
  const files = [];
  for (let i = 0; i < argv.length; i++) {
    const a = argv[i];
    if (a.startsWith("--")) {
      const key = a.slice(2);
      if (!(key in o)) throw new Error(`unknown option ${a}`);
      const val = argv[++i];
      if (val === undefined) throw new Error(`${a} needs a value`);
      o[key] = typeof o[key] === "number" ? +val : val;
      if (key === "report") o.report = path.resolve(val);
      if (typeof o[key] === "number" && Number.isNaN(o[key])) throw new Error(`${a}: not a number`);
    } else files.push(a);
  }
  return { o, files };
}

function reportHtml(res, specs, o, passed) {
  const s = res.summary, cssW = o.width, cssH = o.height;
  const esc = (t) => String(t).replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" }[c]));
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

async function main() {
  let parsed;
  try { parsed = parseArgs(process.argv.slice(2)); } catch (e) { console.error(e.message); process.exit(2); }
  const { o, files } = parsed;
  if (files.length !== 2) { console.error(fs.readFileSync(fileURLToPath(import.meta.url), "utf8").split("\n").slice(1, 28).map((l) => l.replace(/^\/\/ ?/, "")).join("\n")); process.exit(2); }
  const m = /^(\d+)x(\d+)$/.exec(o.size);
  if (!m) { console.error("--size must look like 512x512"); process.exit(2); }
  o.width = +m[1]; o.height = +m[2];
  let specs;
  try { specs = files.map(parseInput); } catch (e) { console.error(e.message); process.exit(2); }

  const work = fs.mkdtempSync(path.join(fs.realpathSync(process.env.TMPDIR || "/tmp"), "asobi-pixels-"));
  fs.writeFileSync(path.join(work, "page.html"), PAGE);
  let chrome;
  try {
    chrome = await launch({ headless: true, width: Math.max(200, o.width), height: Math.max(200, o.height), scale: 1 });
    await chrome.goto("file://" + path.join(work, "page.html"));
    const res = await chrome.evaluate(`compare(${JSON.stringify(specs[0]).replace(/</g, "\\u003c")}, ${JSON.stringify(specs[1]).replace(/</g, "\\u003c")}, ${JSON.stringify(o)})`);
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
await main();
process.exit(process.exitCode ?? 0);
