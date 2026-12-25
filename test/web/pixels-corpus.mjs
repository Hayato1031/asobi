#!/usr/bin/env node
// Every Canvas reel of tmp/canvas (rake canvas_fixtures) painted by
// lib/asobi/web/paint.js and compared with the SVG of the same picture, at
// device scale 1 and 2, in one headless Chrome (rake pixels).
//
//   node test/web/pixels-corpus.mjs [--moving] [--only TEXT] [--scales 1,2] [--size 512x512]
//                                   [--fallback on|off] [--images N] [--paint PATH]
//   node test/web/pixels-corpus.mjs --site DIR [--only TEXT] [--scales 1] [--size 512x512]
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
// --site DIR does the same for a built site (rake site:pixels): for every
// picture of DIR's pages that has a player (data-reel), the first picture the
// page shows (its inline SVG, written by Ruby) against the reel of
// DIR/reels/KEY.js painted by paint.js at t = 0, reacts at rest, by the same
// criteria. A picture with grain is compared without it (the grain fragment
// is cut from the inline SVG) plus its grain statistics. Into tmp/pixels/site/
// (report.html: a row per picture on a page; summary.json). A reel that is not
// a Canvas reel, or that check.js refuses, is listed as left out and fails.
//
// Each picture gets the criterion of what it has (DESIGN.md section 16):
//   text      99 % of the pixels within 32/255 (words anywhere in it)
//   photos    the same (photos or logos, no words: a browser smooths their edges
//             one way in an SVG and another on a canvas)
//   effects   99 % within 16/255 (glow, blur or shadow, neither of those)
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
  photos: { threshold: 32, required: 99 },
  effects: { threshold: 16, required: 99 },
};
const GRAIN = { mean: 2, sd: 0.25 };

function parseArgs(argv) {
  const o = { only: "", scales: "1,2", size: "512x512", fallback: "on", images: 16, paint: undefined, moving: false, site: "" };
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
  if (o.site && !argv.includes("--scales")) o.scales = "1";
  o.scales = o.scales.split(",").map(Number);
  return o;
}

// What a reel has: words, photos, effects that blur, grain.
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
  return { category: text ? "text" : reel.images ? "photos" : effects ? "effects" : "shapes", grain: reel.grain > 0 };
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


// ---- --site: the first pictures of a built site against their Canvas reels ---------
// Known differences of --site, by reel key: one English line each. A known picture that
// fails is shown as known (with its numbers) and does not fail the run; one that passes
// is a plain pass; a key on no page any more is reported as stale.
const KNOWN = {
  r98f1bea7: "Ruby's SVG writes the pulse's matrix with 3 decimals (0.919 for 0.91869...), and paint.js draws the exact value; the difference is under a pixel.",
};

const GRAIN_FRAGMENT = /<defs><filter [^>]*><feTurbulence [\s\S]*?<\/filter><\/defs><rect [^>]*filter="url\(#[^)]*\)"[^>]*\/>(?=<\/svg>$)/;

function htmlFiles(dir) {
  const out = [];
  for (const name of fs.readdirSync(dir)) {
    if (name === "reels" || name === "assets") continue;
    const f = path.join(dir, name);
    if (fs.statSync(f).isDirectory()) out.push(...htmlFiles(f));
    else if (name.endsWith(".html")) out.push(f);
  }
  return out.sort();
}

// [{ page, key, svg }] for every picture with a player, and how many pictures have none.
export function sitePictures(dir) {
  const found = [];
  let stills = 0; // stills carry no key: the page does not say which reel they are
  for (const file of htmlFiles(dir)) {
    const page = path.relative(dir, file), seen = new Set();
    const html = fs.readFileSync(file, "utf8");
    for (const m of html.matchAll(/<div class="pic"([^>]*)>(<svg class="pic-still"[\s\S]*?<\/svg>)<\/div>/g)) {
      const key = /data-reel="([^"]+)"/.exec(m[1])?.[1];
      const svg = m[2].replace("<svg ", '<svg xmlns="http://www.w3.org/2000/svg" ');
      if (!key) { stills++; if (!seen.has(svg)) { seen.add(svg); found.push({ page, key: null, svg }); } continue; }
      if (seen.has(key)) continue;
      seen.add(key);
      found.push({ page, key, svg });
    }
  }
  return { found, stills };
}

function readSiteReel(dir, key) {
  const file = path.join(dir, "reels", `${key}.js`);
  if (!fs.existsSync(file)) return null;
  const text = fs.readFileSync(file, "utf8").trim();
  const head = `asobiReel(${JSON.stringify(key)}, `;
  if (!text.startsWith(head) || !text.endsWith(");")) return null;
  return text.slice(head.length, -2);
}

async function siteMain(o) {
  const dir = path.resolve(o.site);
  if (!fs.existsSync(dir)) throw new Error(`${o.site}: no such directory`);
  const { found, stills } = sitePictures(dir);
  const pictures = found.filter((p) => !o.only || `${p.page}#${p.key}`.includes(o.only));
  const liveKeys = new Set(found.filter((p) => p.key).map((p) => p.key));
  const stillReels = fs.readdirSync(path.join(dir, "reels")).filter((f) => f.endsWith(".js")).map((f) => f.slice(0, -3)).filter((k) => !liveKeys.has(k))
    .map((key) => { const text = readSiteReel(dir, key); return { key, text, reel: JSON.parse(text) }; });
  const matched = new Set();
  if (!pictures.length) throw new Error(`no pictures with a player in ${o.site}`);
  OUT = path.join(OUT, "site");
  fs.mkdirSync(OUT, { recursive: true });
  const chrome = await launch({ headless: true, width: Math.max(200, o.width), height: Math.max(200, o.height), profileIn: OUT });
  const work = fs.mkdtempSync(path.join(OUT, "work-"));
  const rows = [], left = [], unshown = [], cache = new Map(); // key + svg -> result (a picture shown on two pages is compared once)
  const started = Date.now();
  try {
    await openPage(chrome, work, o.paint);
    const one = async (p, key, text, reel, id) => {
      if (reel.asobi !== "canvas") return { left: "not a Canvas reel" };
      const no = await chrome.evaluate(`keep(${js(key)}, ${text.replace(/</g, "\\u003c")})`);
      if (no) return { left: `check.js refused it: ${no}` };
      const kind = kindOf(reel), background = rgba(reel.background);
      const grained = p.svg, plain = kind.grain ? p.svg.replace(GRAIN_FRAGMENT, "") : p.svg;
      if (kind.grain && plain === grained) return { left: "has grain but the inline SVG has no grain fragment to cut" };
      const svg = { kind: "svg", text: plain, label: id, options: { background } };
      const canvas = { kind: "canvas", kept: key, background, label: `${key} at 0 s`, options: { t: 0, ...(kind.grain ? { grain: "off" } : {}) } };
      const crit = CRITERIA[kind.category];
      const compare = (a, b, scale, images = false, size = [o.width, o.height]) =>
        chrome.evaluate(`compare(${js(a)}, ${js(b)}, ${js({ width: size[0], height: size[1], scale, ...crit, amp: 32, background: "white", images })})`);
      let worst = null;
      for (const scale of o.scales) {
        const r = { ...(await compare(svg, canvas, scale)).summary, scale };
        r.passed = r.fractionWithin * 100 >= crit.required;
        if (!worst || r.fractionWithin < worst.fractionWithin) worst = r;
      }
      const row = { page: p.page, id, key, category: kind.category, grain: kind.grain, ...crit, ...worst };
      if (kind.grain) {
        const on = { ...canvas, options: { ...canvas.options, grain: "on" } };
        const [gs, cs] = await chrome.evaluate(`grainStats([[${js({ ...svg, text: grained })}, ${js(svg)}], [${js(on)}, ${js(canvas)}]], ${js({ width: o.width, height: o.height, scale: o.scales[0] })})`);
        row.grainStats = { svg: gs, canvas: cs, passed: Math.abs(cs.mean - gs.mean) <= GRAIN.mean && Math.abs(cs.sd / gs.sd - 1) <= GRAIN.sd };
        row.passed &&= row.grainStats.passed;
      }
      row.images = (await compare(svg, canvas, 1, true, [120, 120])).images;
      return { row };
    };
    // A still has no key on its page: it is any still reel with its view and background
    // (the closest not yet taken).
    const nums = (t) => (t.match(/-?\d+(?:\.\d+)?(?:e-?\d+)?/gi) || []).map(Number);
    const same = (a, b) => a.length === b.length && a.every((x, i) => Math.abs(x - b[i]) < 1e-6);
    const candidates = (p) => {
      const view = nums(/viewBox="([^"]*)"/.exec(p.svg)?.[1] || ""), fill = nums(/<rect [^>]*fill="([^"]*)"/.exec(p.svg)?.[1] || "");
      return stillReels.filter((c) => same(c.reel.view || [], view) && same(Array.isArray(c.reel.background) ? c.reel.background : [], fill));
    };
    for (const p of pictures) {
      const cached = cache.get(p.key + p.svg);
      if (cached) { rows.push({ ...cached, page: p.page, id: `${p.page} ${p.key}` }); continue; }
      let got;
      if (p.key) {
        const text = readSiteReel(dir, p.key);
        got = text ? await one(p, p.key, text, JSON.parse(text), `${p.page} ${p.key}`) : { left: `reels/${p.key}.js missing or unreadable` };
        if (got.left) left.push({ id: `${p.page} ${p.key}`, why: got.left });
      } else {
        const found = candidates(p);
        // The closest of the reels not yet taken (else of all): the right one is nearly exact.
        const tried = [];
        for (const c of found) {
          const r = await one(p, c.key, c.text, c.reel, `${p.page} still ${c.key}`);
          if (!r.left) tried.push(r);
        }
        const best = (list) => list.reduce((w, r) => (!w || r.row.fractionWithin > w.row.fractionWithin ? r : w), null);
        got = best(tried.filter((r) => !matched.has(r.row.key))) || best(tried);
        if (got) { matched.add(got.row.key); got.row.candidates = found.length; }
        else left.push({ id: `${p.page} still`, why: `no still reel has its view and background (${found.length} candidates)` });
      }
      if (got?.row) { cache.set(p.key + p.svg, got.row); rows.push(got.row); }
    }
    // A reel the pages never show (no page names its key, no still looks like it) is not a picture on a page.
    for (const c of stillReels) if (!matched.has(c.key) && !o.only) unshown.push(c.key);
  } finally {
    chrome.close();
    fs.rmSync(work, { recursive: true, force: true });
  }
  const seconds = (Date.now() - started) / 1000;
  for (const r of rows) if (!r.passed && KNOWN[r.key]) r.known = KNOWN[r.key];
  const failed = rows.filter((r) => !r.passed && !r.known), known = rows.filter((r) => r.known), refused = left.length;
  const stale = Object.keys(KNOWN).filter((k) => !rows.some((r) => r.key === k));
  const keys = new Set(rows.map((r) => r.key));
  const summary = { site: o.site, seconds, criteria: CRITERIA, grain: GRAIN, pictures: rows.length, reels: keys.size + left.length + unshown.length, passed: rows.length - failed.length - known.length,
    failed: failed.length, known: known.length, stale, left, unshown, stills };
  fs.writeFileSync(path.join(OUT, "summary.json"), JSON.stringify({ ...summary, rows: rows.map(({ images, ...r }) => r) }, null, 1));
  fs.writeFileSync(path.join(OUT, "report.html"), siteReport(rows, summary, o));
  console.log(`site pixels: ${summary.pictures} pictures on pages (${keys.size} different reels), ${summary.passed} pass, ${known.length} known, ${summary.failed} fail, ${refused} left out, ${unshown.length} reels shown on no page, ${stills} page stills matched to their reels by view and background; ${seconds.toFixed(0)} s`);
  for (const l of left) console.log(`  left out: ${l.id}: ${l.why}`);
  for (const r of [...new Map(failed.map((r) => [r.key, r])).values()]) {
    console.log(`  FAIL ${r.id} (${r.category}${r.grain ? " + grain" : ""}): ${pct(r.fractionWithin)} % within ${r.threshold} (need ${r.required}), max ${r.maxDiff}${r.grainStats && !r.grainStats.passed ? `, grain ${JSON.stringify(r.grainStats)}` : ""}`);
  }
  for (const k of stale) console.log(`  stale known difference (on no page any more, remove it): ${k}`);
  console.log(`report: ${path.relative(ROOT, path.join(OUT, "report.html"))}`);
  return failed.length === 0 && refused === 0 ? 0 : 1;
}

function siteReport(rows, summary, o) {
  const num = (x) => (typeof x === "number" ? (Number.isInteger(x) ? x : x.toFixed(4)) : esc(x));
  const body = [...rows].sort((a, b) => (a.passed - b.passed) || (margin(a) - margin(b))).map((r) => `<tr class="${r.passed ? "" : r.known ? "known" : "fail"}"><td>${esc(r.page)}</td><td>${esc(r.key)}</td>
<td><img src="${r.images.a}" width="96" height="96"></td><td><img src="${r.images.b}" width="96" height="96"></td>${r.passed ? "<td></td>" : `<td><img src="${r.images.diff}" width="96" height="96"></td>`}
<td>${r.category}${r.grain ? " + grain" : ""}</td><td>${pct(r.fractionWithin)} % (${r.required} % within ${r.threshold})</td><td>${r.maxDiff}</td><td>${num(r.meanDiff)}</td>
<td>${r.grainStats ? `SVG ${num(r.grainStats.svg.mean)} / ${num(r.grainStats.svg.sd)}, Canvas ${num(r.grainStats.canvas.mean)} / ${num(r.grainStats.canvas.sd)}` : ""}</td><td>${r.passed ? "pass" : r.known ? `known: ${esc(r.known)}` : "FAIL"}</td></tr>`).join("\n");
  const left = summary.left.length ? `<h2>Left out (counted as failures)</h2><ul>${summary.left.map((l) => `<li>${esc(l.id)}: ${esc(l.why)}</li>`).join("")}</ul>` : "";
  return `<!doctype html><meta charset=utf-8><title>asobi site: first pictures against Canvas</title>
<style>body{font:13px/1.5 system-ui,sans-serif;margin:20px;color:#222}table{border-collapse:collapse;margin:10px 0}
td,th{padding:2px 10px 2px 0;text-align:left;vertical-align:top}tr.fail td{color:#b00020}tr.known td{color:#8a6d00}img{display:block;border:1px solid #ccc}</style>
<h1>Site first pictures: ${summary.passed} / ${summary.pictures} pass, ${summary.known} known, ${summary.failed} fail</h1>
<p>Stale known differences: ${summary.stale.join(", ") || "none"}.</p>\n<p>Reels shown on no page: ${summary.unshown.map(esc).join(", ") || "none"}.</p>
<p>${esc(summary.site)}: each picture's inline SVG (its first picture) against its reel painted by paint.js at t = 0, reacts at rest, ${o.width} x ${o.height} CSS pixels at device scale ${o.scales.join(" and ")} (the worse); ${summary.seconds.toFixed(0)} s.
Criteria: shapes ${CRITERIA.shapes.required} % within ${CRITERIA.shapes.threshold}/255, text ${CRITERIA.text.required} % within ${CRITERIA.text.threshold}, glow, blur and shadow ${CRITERIA.effects.required} % within ${CRITERIA.effects.threshold}; grain as in rake pixels.
Stills on pages (${summary.stills}) carry no key: each is matched to the still reel with its view and background (the closest not yet taken). Failures first, then the smallest margin. Thumbnails: SVG, Canvas, difference (failures).</p>
${left}
<table><tr><th>page</th><th>picture</th><th>SVG</th><th>Canvas</th><th>diff</th><th>kind</th><th>within</th><th>max</th><th>mean</th><th>grain mean / sd</th><th></th></tr>
${body}</table>`;
}

const pct = (x) => (x * 100).toFixed(3);
const margin = (r) => r.fractionWithin * 100 - r.required;

async function main() {
  const o = parseArgs(process.argv.slice(2));
  if (o.site) return siteMain(o);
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

function hasBlur(reel) { return kindOf({ ...reel, shapes: [], images: undefined }).category === "effects"; }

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
