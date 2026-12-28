// Draws reels two by two with the browser painter, on the fake canvases of
// paint-check.js, and finds where they differ: a reel of items and tracks and
// the same in whole frames ask for the same shapes, transforms and colours.
//
//   node test/web/same-check.js lib/asobi/web/paint.js lib/asobi/web/check.js < pairs.json
//
// pairs.json: [{ name, a, b, moments: [{ t, drive }], hits: [[x, y], ...], reacts }].
// Both go through AsobiCheck.reel, are drawn at each moment (drive: each
// react's seconds or value, or one for them all) in 400 by 300 pixels, and
// asked for a hit at each point. With reacts, their reacts are the same (what
// they are, how long, which one a hit answers), else a hit answers as many.
// Prints { name: { calls, hits, layers: [...], differ: [...] } }: how many calls
// were compared, how many reacts hit, the layers each moment drew on, and the
// first that differ (numbers to the last bit: a track's are the ones JSON has,
// multiplied in the same order). Words that stay where they are through all
// frames are level in a and lean in b, where each frame is on its own and may
// have them elsewhere: those are the same when they are less than a pixel apart.
"use strict";
const fs = require("fs");
const vm = require("vm");
const { Canvas, load, leaning, record } = require("./paint-check.js");

const page = load(process.argv[2], process.argv[3], undefined, undefined, leaning); // (which words move is not the same in a and b)
const parse = vm.runInContext("JSON.parse", page);
const prepare = (reel) => page.AsobiPaint.prepare(page.AsobiCheck.reel(parse(JSON.stringify(reel))));

// The first place where a and b differ, or null.
function differ(a, b, at = "") {
  if (typeof a === "number" && typeof b === "number") return a === b || a !== a && b !== b ? null : `${at}: ${a} and ${b}`;
  if (a === null || b === null || typeof a !== "object" || typeof b !== "object") return a === b ? null : `${at}: ${JSON.stringify(a)} and ${JSON.stringify(b)}`;
  const keys = [...new Set([...Object.keys(a), ...Object.keys(b)])];
  for (const k of keys) {
    const d = differ(a[k], b[k], `${at}.${k}`);
    if (d) return d;
  }
  return null;
}

// Level words of a that b leans, as b has them.
function leaned(x, y) {
  return x.map((call, i) => {
    const [c, name, args, m, fields] = call, other = y[i];
    if (!/^(fill|stroke)Text$/.test(name) || !other || other[1] !== name || m[1] !== 0 || other[3][1] !== 5e-4) return call;
    if (Math.abs(args[2] - other[2][2]) * Math.abs(m[3]) >= 1) return call;
    return [c, name, [args[0], args[1], other[2][2], ...args.slice(3)], [m[0], 5e-4, ...m.slice(2)], fields];
  });
}

// Calls with the canvases numbered as they come, a layer anew each time it is
// cleared and cut to its size: which of the free ones it is says nothing. A
// painted photo's (the photo goes onto it, then the paint) is what it is
// painted with, whichever draw did that.
const painted = new Map();
function numbered(calls) {
  const names = new Map();
  let count = 0;
  return calls.flatMap(([c, name, args, ...rest], i) => {
    const next = calls[i + 1], taken = name === "clearRect" && next && next[1] === "clip" && next[0].canvas === c.canvas;
    if (name === "drawImage" && args.length === 3) painted.set(c.canvas, JSON.stringify(next.slice(1)));
    if (painted.has(c.canvas)) return [];
    if (taken || !names.has(c.canvas)) names.set(c.canvas, count++);
    return [[names.get(c.canvas), name, args.map((v) => (v && v.canvas !== undefined ? painted.get(v.canvas) || names.get(v.canvas) : v)), ...rest]];
  });
}

function draw(picture, canvas, { t, drive }) {
  const drives = typeof drive === "number" ? picture.reacts.map(() => drive) : drive || [];
  return numbered(record(() => picture.draw(canvas.getContext("2d"), 400, 300, { t, drive: drives })));
}

if (require.main === module) {
  const out = {};
  for (const { name, a, b, moments, hits = [], reacts } of JSON.parse(fs.readFileSync(0, "utf8"))) {
    const result = out[name] = { calls: 0, hits: 0, layers: [], differ: [] };
    try {
      const pictures = [a, b].map(prepare), canvases = [Canvas(), Canvas()];
      pictures.forEach((p, i) => draw(p, canvases[i], moments[0])); // what a first draw finds out once (does a filter blur?)
      const [r, s] = pictures.map((p) => ({ moving: p.moving, ...(reacts ? { reacts: p.reacts.map(({ is, ...react }) => react) } : {}) })), other = differ(r, s);
      if (other) result.differ.push(other);
      for (const moment of moments) {
        const [x, y] = pictures.map((p, i) => draw(p, canvases[i], moment)), found = differ(leaned(x, y), y);
        result.calls += x.length;
        result.layers.push(new Set(x.map((call) => call[0])).size - 1);
        if (found) result.differ.push(`at ${JSON.stringify(moment)}: ${found}`);
        for (const [px, py] of hits) {
          const [h, g] = pictures.map((p) => Array.from(p.hit(px, py)));
          result.hits += h.length;
          if (differ(reacts ? h : h.length, reacts ? g : g.length)) result.differ.push(`a hit at ${px}, ${py}, ${JSON.stringify(moment)}: ${JSON.stringify(h)} and ${JSON.stringify(g)}`);
        }
      }
    } catch (e) {
      result.differ.push(String(e && e.stack || e));
    }
    result.differ = result.differ.slice(0, 5);
  }
  process.stdout.write(JSON.stringify(out));
}
