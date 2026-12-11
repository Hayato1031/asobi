#!/usr/bin/env node
// Every Canvas reel of tmp/canvas (rake canvas_fixtures) painted by
// lib/asobi/web/paint.js and compared with the SVG of the same picture, at
// device scale 1 and 2, in one headless Chrome (rake pixels).
//
//   node test/web/pixels-corpus.mjs [--moving] [--only TEXT] [--scales 1,2] [--size 512x512]
//                                   [--fallback on|off] [--images N] [--paint PATH]
//
// --moving compares the moving and reacting pictures instead (DESIGN.md
// section 16, "動く絵の画素と速さ"): each reel of tmp/canvas/moving, through
// check.js, painted at the page's clock t = 0, every / 3 and 7.77 s with its
// reacts at rest (and its value reacts at 0.5 where Ruby has a value
// reaction), against the picture Ruby's at(t) draws then, in the same view
// (test/web/pixels-moving.rb writes those into tmp/canvas/moving-svg, and
// runs first when they are missing or older than the reels). A form the SVG
// reel cannot draw (D13) is skipped and listed. Into tmp/pixels/moving/.
//
// Each picture gets the criterion of what it has (DESIGN.md section 16):
//   text      99 % of the pixels within 32/255 (words anywhere in it)
//   effects   99 % within 16/255 (glow, blur or shadow, no words)
//   shapes    99.5 % within 8/255 (the rest)
// A picture with grain is compared without it (X.nograin.svg against the
// painter with grain off), and its grain alone (with minus without) must have
// a mean within 2/255 and a standard deviation within 25 % of the SVG's.
// --fallback on (the default) also paints every effects picture as where
// ctx.filter is missing (canvas shadows, and the painter's own blur), and
// reports it against the same criterion. --paint tries another painter.
//
// Writes tmp/pixels/summary.json and tmp/pixels/report.html (every result,
// worst first, with A, B and the diff map of the --images worst pictures, each
// once at its worst; default 16).
// Exit code 0 when every picture meets its criterion, 1 when not, 2 when it
// could not run.
import fs from "node:fs";
import path from "node:path";
import { spawnSync } from "node:child_process";
import { launch } from "./chrome-lib.mjs";
import { LOAD, ROOT, esc, js, openPage, rgba } from "./pixels.mjs";

const DIRS = ["tmp/canvas/kinds", "tmp/canvas/corpus"].map((d) => path.join(ROOT, d));
const MOVING = path.join(ROOT, "tmp/canvas/moving"), MOVING_SVG = path.join(ROOT, "tmp/canvas/moving-svg");
let OUT = path.join(ROOT, "tmp/pixels");
const CRITERIA = {
  shapes: { threshold: 8, required: 99.5 },
  text: { threshold: 32, required: 99 },
  effects: { threshold: 16, required: 99 },
};
const GRAIN = { mean: 2, sd: 0.25 };

function parseArgs(argv) {
  const o = { only: "", scales: "1,2", size: "512x512", fallback: "on", images: 16, paint: undefined, moving: false };
  for (let i = 0; i < argv.length; i += 2) {
    if (argv[i] === "--moving") { o.moving = true; i--; continue; }
    const key = argv[i].replace(/^--/, "");
    if (!(key in o) || argv[i + 1] === undefined) throw new Error(`unknown option or no value: ${argv[i]}`);
    o[key] = typeof o[key] === "number" ? +argv[i + 1] : key === "paint" ? path.resolve(argv[i + 1]) : argv[i + 1];
  }
  const m = /^(\d+)x(\d+)$/.exec(o.size);
  if (!m) throw new Error("--size must look like 512x512");
  o.width = +m[1];
  o.height = +m[2];
  o.scales = o.scales.split(",").map(Number);
  return o;
}

// What a reel has: words, effects that blur, grain.
function kindOf(reel) {
  let effects = false;
  const visit = (n) => {
    if (!Array.isArray(n)) return;
    if (n[0] === "look" && (n[1].effects || []).some((x) => ["glow", "blur", "shadow"].includes(x[0]))) effects = true;
    for (const c of n) if (Array.isArray(c)) visit(c);
  };
  visit(reel.scene);
  (reel.shared || []).forEach(visit);
  const text = (reel.shapes || []).some((s) => s[0] === "text");
  return { category: text ? "text" : effects ? "effects" : "shapes", grain: reel.grain > 0 };
}

function items(only) {
  const out = [];
  for (const dir of DIRS) {
    if (!fs.existsSync(dir)) throw new Error(`${path.relative(ROOT, dir)} is missing: run rake canvas_fixtures first`);
    for (const f of fs.readdirSync(dir).filter((f) => f.endsWith(".canvas.json")).sort()) {
      const name = f.replace(/\.canvas\.json$/, "");
      const id = `${path.basename(dir)}/${name}`;
      if (only && !id.includes(only)) continue;
      const canvas = LOAD.canvas(path.join(dir, f));
      const kind = kindOf(canvas.reel);
      const svgFile = path.join(dir, kind.grain ? `${name}.nograin.svg` : `${name}.svg`);
      const svg = { ...LOAD.svg(svgFile), label: path.relative(ROOT, svgFile), options: { background: canvas.background } };
      canvas.label = path.relative(ROOT, path.join(dir, f));
      if (kind.grain) canvas.options = { grain: "off" };
      const item = { id, ...kind, blur: hasBlur(canvas.reel), svg, canvas };
      if (kind.grain) item.grained = { ...LOAD.svg(path.join(dir, `${name}.svg`)), label: `${name}.svg`, options: { background: canvas.background } };
      out.push(item);
    }
  }
  return out;
}

// The moving pictures' cases (see --moving), and the reels left out: [items, left].
function movingItems(only) {
  if (!fs.existsSync(MOVING)) throw new Error("tmp/canvas/moving is missing: run rake canvas_fixtures first");
  const manifest = path.join(MOVING_SVG, "manifest.json"), made = path.join(ROOT, "tmp/canvas/moving.json");
  if (!fs.existsSync(manifest) || (fs.existsSync(made) && fs.statSync(manifest).mtimeMs < fs.statSync(made).mtimeMs)) {
    const ruby = spawnSync("ruby", ["-Ilib", "test/web/pixels-moving.rb"], { cwd: ROOT, stdio: "inherit" });
    if (ruby.status !== 0) throw new Error("test/web/pixels-moving.rb failed");
  }
  const out = [], left = [];
  for (const m of JSON.parse(fs.readFileSync(manifest, "utf8"))) {
    if (only && !m.id.includes(only)) continue;
    if (m.skipped || m.failed) { left.push({ id: m.id, why: m.skipped ? `skipped (D13): ${m.skipped}` : `Ruby failed: ${m.failed}` }); continue; }
    const file = path.join(MOVING, `${m.name}.canvas.json`), reel = JSON.parse(fs.readFileSync(file, "utf8"));
    const kind = kindOf(reel), background = rgba(reel.background);
    for (const c of m.cases) {
      const svgFile = path.join(MOVING_SVG, kind.grain ? c.nograin || c.svg : c.svg);
      const options = { t: c.t, value: c.value, ...(kind.grain ? { grain: "off" } : {}) };
      const item = { id: `${m.id} t=${c.t}${c.value === null ? "" : ` v=${c.value}`}`, ...kind, blur: hasBlur(reel), reel: { name: m.name, file },
        svg: { ...LOAD.svg(svgFile), label: path.relative(ROOT, svgFile), options: { background } },
        canvas: { kind: "canvas", kept: m.name, background, label: `${path.relative(ROOT, file)} at ${c.t} s`, options } };
      if (kind.grain) item.grained = { ...LOAD.svg(path.join(MOVING_SVG, c.svg)), label: c.svg, options: { background } };
      out.push(item);
    }
  }
  return [out, left];
}

const pct = (x) => (x * 100).toFixed(3);
const margin = (r) => r.fractionWithin * 100 - r.required;

async function main() {
  const o = parseArgs(process.argv.slice(2));
  const [list, left] = o.moving ? movingItems(o.only) : [items(o.only), []];
  if (!list.length) throw new Error("no pictures to compare");
  if (o.moving) OUT = path.join(OUT, "moving");
  fs.mkdirSync(OUT, { recursive: true });
  const chrome = await launch({ headless: true, width: Math.max(200, o.width), height: Math.max(200, o.height), profileIn: OUT });
  const work = fs.mkdtempSync(path.join(OUT, "work-"));
  const results = [];
  try {
    await openPage(chrome, work, o.paint);
    const compare = (a, b, scale, crit, images = false, extra = {}) =>
      chrome.evaluate(`compare(${js({ ...a, options: { ...a.options, ...extra } })}, ${js({ ...b, options: { ...b.options, ...extra } })}, ${js({ width: o.width, height: o.height, scale, ...crit, amp: 32, background: "white", images })})`);
    // A moving reel goes into the page once for all its cases (keep: check.js, then prepare).
    let kept = null, refused = null;
    const keep = async (item) => {
      if (!item.reel || kept === item.reel.name) return refused;
      kept = item.reel.name;
      refused = await chrome.evaluate(`keep(${js(kept)}, ${fs.readFileSync(item.reel.file, "utf8").replace(/</g, "\\u003c")})`);
      return refused;
    };
    const started = Date.now();
    for (const item of list) {
      const no = await keep(item);
      if (no) { left.push({ id: item.id, why: `check.js refused it: ${no}` }); continue; }
      for (const scale of o.scales) {
        const crit = CRITERIA[item.category];
        const r = { id: item.id, category: item.category, grain: item.grain, scale, ...crit };
        Object.assign(r, (await compare(item.svg, item.canvas, scale, crit)).summary);
        r.passed = r.fractionWithin * 100 >= crit.required;
        if (o.fallback === "on" && item.category !== "shapes" && item.blur) {
          const f = (await compare(item.svg, item.canvas, scale, crit, false, { filter: "off" })).summary;
          r.fallback = { fractionWithin: f.fractionWithin, maxDiff: f.maxDiff, meanDiff: f.meanDiff, passed: f.fractionWithin * 100 >= crit.required };
        }
        if (item.grain) {
          const on = { ...item.canvas, options: { ...item.canvas.options, grain: "on" } };
          const [svg, canvas] = await chrome.evaluate(`grainStats([[${js(item.grained)}, ${js(item.svg)}], [${js(on)}, ${js(item.canvas)}]], ${js({ width: o.width, height: o.height, scale })})`);
          const ok = Math.abs(canvas.mean - svg.mean) <= GRAIN.mean && Math.abs(canvas.sd / svg.sd - 1) <= GRAIN.sd;
          r.grainStats = { svg, canvas, passed: ok };
          r.passed &&= ok;
        }
        results.push(r);
      }
    }
    const seconds = (Date.now() - started) / 1000;

    // The worst first: failures, then the smallest margin over the criterion.
    results.sort((a, b) => (a.passed - b.passed) || (margin(a) - margin(b)));
    const seen = new Set(); // each picture once, at its worst (time and scale)
    const shown = results.filter((r) => !seen.has(r.id.replace(/ t=.*/, "")) && seen.add(r.id.replace(/ t=.*/, ""))).slice(0, o.images);
    for (const r of shown) {
      const item = list.find((i) => i.id === r.id);
      await keep(item);
      r.images = (await compare(item.svg, item.canvas, r.scale, { threshold: r.threshold, required: r.required }, true)).images;
    }
    const summary = { ...summarize(results, o, seconds), left };
    fs.writeFileSync(path.join(OUT, "summary.json"), JSON.stringify({ ...summary, results: results.map(({ images, ...r }) => r) }, null, 1));
    fs.writeFileSync(path.join(OUT, "report.html"), report(results, summary, o));
    print(summary, results);
    return summary.failed === 0 && !left.some((l) => l.why.startsWith("check.js")) ? 0 : 1;
  } finally {
    chrome.close();
    fs.rmSync(work, { recursive: true, force: true });
  }
}

function hasBlur(reel) { return kindOf({ ...reel, shapes: [] }).category === "effects"; }

function summarize(results, o, seconds) {
  const by = {};
  for (const r of results) {
    const key = `${r.category} @${r.scale}`;
    by[key] ||= { pictures: 0, passed: 0, worst: null };
    by[key].pictures++;
    if (r.passed) by[key].passed++;
    if (!by[key].worst || margin(r) < margin(by[key].worst)) by[key].worst = r;
  }
  for (const k in by) {
    const w = by[k].worst;
    by[k].worst = { id: w.id, fractionWithin: w.fractionWithin, maxDiff: w.maxDiff };
  }
  const fallback = results.filter((r) => r.fallback);
  return {
    criteria: CRITERIA, grain: GRAIN, size: [o.width, o.height], scales: o.scales, seconds,
    pictures: results.length, failed: results.filter((r) => !r.passed).length,
    byCategory: by,
    fallback: fallback.length ? {
      pictures: fallback.length, passed: fallback.filter((r) => r.fallback.passed).length,
      worst: fallback.reduce((w, r) => (r.fallback.fractionWithin < w.fallback.fractionWithin ? r : w)).id,
      worstFraction: Math.min(...fallback.map((r) => r.fallback.fractionWithin)),
    } : null,
  };
}

function print(summary, results) {
  console.log(`${summary.pictures} comparisons in ${summary.seconds.toFixed(0)} s, ${summary.failed} below their criterion`);
  for (const l of summary.left) console.log(`  left out: ${l.id}: ${l.why}`);
  for (const [k, v] of Object.entries(summary.byCategory)) {
    console.log(`  ${k.padEnd(12)} ${v.passed}/${v.pictures} pass; worst ${v.worst.id} ${pct(v.worst.fractionWithin)} % (max ${v.worst.maxDiff})`);
  }
  if (summary.fallback) console.log(`  without ctx.filter: ${summary.fallback.passed}/${summary.fallback.pictures} pass; worst ${summary.fallback.worst} ${pct(summary.fallback.worstFraction)} %`);
  for (const r of results.filter((r) => !r.passed)) {
    console.log(`  FAIL ${r.id} @${r.scale} (${r.category}): ${pct(r.fractionWithin)} % within ${r.threshold}, max ${r.maxDiff}${r.grainStats ? `, grain ${JSON.stringify(r.grainStats)}` : ""}`);
  }
  console.log(`report: ${path.relative(ROOT, path.join(OUT, "report.html"))}, summary: ${path.relative(ROOT, path.join(OUT, "summary.json"))}`);
}

function report(results, summary, o) {
  const num = (x) => (x === undefined ? "" : typeof x === "number" ? (Number.isInteger(x) ? x : x.toFixed(4)) : esc(x));
  const rows = results.map((r) => `<tr class="${r.passed ? "" : "fail"}"><td>${esc(r.id)}</td><td>${r.scale}</td><td>${r.category}${r.grain ? " + grain" : ""}</td>
<td>${pct(r.fractionWithin)} % (${r.required} % within ${r.threshold})</td><td>${r.maxDiff}</td><td>${num(r.meanDiff)}</td>
<td>${r.fallback ? `${pct(r.fallback.fractionWithin)} %, max ${r.fallback.maxDiff}` : ""}</td>
<td>${r.grainStats ? `SVG ${num(r.grainStats.svg.mean)} / ${num(r.grainStats.svg.sd)}, Canvas ${num(r.grainStats.canvas.mean)} / ${num(r.grainStats.canvas.sd)}` : ""}</td>
<td>${r.passed ? "pass" : "FAIL"}</td></tr>`).join("\n");
  const shots = results.filter((r) => r.images).map((r) => `<h3>${esc(r.id)} @${r.scale}: ${pct(r.fractionWithin)} % within ${r.threshold}, max ${r.maxDiff}</h3>
<div class="row">${["SVG", "Canvas", "difference"].map((t, i) => `<figure><figcaption>${t}</figcaption><img src="${[r.images.a, r.images.b, r.images.diff][i]}" width="${o.width}" height="${o.height}"></figure>`).join("")}</div>`).join("\n");
  const cats = Object.entries(summary.byCategory).map(([k, v]) => `<tr><td>${k}</td><td>${v.passed} / ${v.pictures}</td><td>${esc(v.worst.id)} ${pct(v.worst.fractionWithin)} %, max ${v.worst.maxDiff}</td></tr>`).join("");
  const left = summary.left.length ? `<h2>Left out</h2><ul>${summary.left.map((l) => `<li>${esc(l.id)}: ${esc(l.why)}</li>`).join("")}</ul>` : "";
  return `<!doctype html><meta charset=utf-8><title>asobi Canvas painter against SVG</title>
<style>body{font:13px/1.5 system-ui,sans-serif;margin:20px;color:#222}table{border-collapse:collapse;margin:10px 0}
td,th{padding:2px 10px 2px 0;text-align:left;vertical-align:top}tr.fail td{color:#b00020}
.row{display:flex;gap:12px;flex-wrap:wrap}figure{margin:0}img{display:block;border:1px solid #ccc;image-rendering:pixelated}</style>
<h1>${o.moving ? "Moving pictures: " : ""}Canvas painter against SVG: ${summary.pictures - summary.failed} / ${summary.pictures} pass</h1>
<p>${o.moving ? "Each moving reel at the page's clock t = 0, every / 3 and 7.77 s, its reacts at rest (v=0.5: its value reacts at 0.5), against Ruby's at(t) in the same view. " : ""}${summary.size.join(" x ")} CSS pixels at device scale ${summary.scales.join(" and ")}; ${summary.seconds.toFixed(0)} s.
Criteria: shapes ${CRITERIA.shapes.required} % within ${CRITERIA.shapes.threshold}/255, text ${CRITERIA.text.required} % within ${CRITERIA.text.threshold}, glow, blur and shadow ${CRITERIA.effects.required} % within ${CRITERIA.effects.threshold};
grain: picture without it, and its mean within ${GRAIN.mean}/255 and standard deviation within ${GRAIN.sd * 100} % of the SVG's.
"No filter" paints as where ctx.filter is missing.</p>
<table><tr><th>kind</th><th>pass</th><th>worst</th></tr>${cats}</table>
${left}
<table><tr><th>picture</th><th>scale</th><th>kind</th><th>within</th><th>max</th><th>mean</th><th>no filter</th><th>grain mean / sd</th><th></th></tr>
${rows}</table>
<h2>The ${results.filter((r) => r.images).length} worst pictures, each at its worst: SVG, Canvas, difference (white same, red different, x32)</h2>
${shots}`;
}

main().then((code) => process.exit(code), (e) => { console.error(e.message); process.exit(2); });
