// Checks the check every Canvas reel passes before the browser draws it
// (lib/asobi/web/check.js), in plain Node.
//
//   node test/web/canvas-check.js lib/asobi/web/check.js DIR [MORE_DIR...]
//   node test/web/canvas-check.js --bench [CHECK_JS]
//
// DIR (test/canvas_check_test.rb writes it) holds:
//   good/NAME.json  reels asobi made, still pictures and (built-NAME.json)
//                   moving and reacting ones, and moving-NAME.json, moving
//                   reels written by hand node for node as canvas.rb writes
//                   them (the test holds the two to one format): each
//                   passes, and its copy is the same reel in fresh plain
//                   objects
//   base.json       a reel with every kind of thing in it, broken below in
//                   many ways (ATTACKS), as the moving reels are
//                   (MOVING_ATTACKS): none passes, and nothing else breaks
//   fonts.json      [[name, Ruby's answer]]: check.js answers the same
//   sliders.json    [[name, passes]]: slider names, as DESIGN.md's table
//   cases.jsonl     reels broken a little at random (test/web/canvas-fuzz.rb):
//                   each passes or is refused with the check's own error,
//                   soon; what passes passes again and draws safely (wrong)
//   moving.jsonl    the same from the moving reels
//   values.jsonl    [passes, reel]: stage 3's fields at random, answered by
//                   its rules written again in Ruby: check.js answers the same
//   items.jsonl     the same of 0.5.0's items and tracks
//   beats.jsonl     the same of 0.6.0's tempo and beats
//   whole.json      moving-items.json with its items in whole frames: passes
// and each MORE_DIR (tmp/canvas/corpus, kinds and moving: rake
// canvas_fixtures) more reels asobi made, NAME.canvas.json, checked as
// good/ is.
// Prints a JSON object with the answers; exits 1 when it cannot run.
//
// --bench times the check (DESIGN.md section 16, "確かめ方") on reels made
// here: test/web/bench.mjs's 20,000 dots that spin, pulse or answer a hover,
// the 20,000 circles, 200,000 nodes and an LED wall in frames (2,040 lights,
// 120 frames): JSON.parse, the first check in a new process and the warm
// ones, as medians.
"use strict";
const fs = require("fs");
const path = require("path");

if (process.argv[2] === "--bench") bench(process.argv[3]);
else if (process.argv[2] === "--bench-once") fs.writeSync(1, String(bench(process.argv[3], process.argv[4])));
if (/^--bench/.test(process.argv[2])) process.exit(0);

const [checkJs, dir, ...more] = process.argv.slice(2);
const Check = require(path.resolve(checkJs));
const prototypes = () => [Object.prototype, Array.prototype].map((p) => Object.getOwnPropertyNames(p).join(" ")).join("|");
const before = prototypes();
const result = {};

// Checks value: { ok, copy, ms } or { ok: false, name, message, ms }.
function run(value) {
  const start = process.hrtime.bigint();
  try {
    const copy = Check.reel(value);
    return { ok: true, copy, ms: Number(process.hrtime.bigint() - start) / 1e6 };
  } catch (e) {
    return { ok: false, name: e.name, message: e.message, ms: Number(process.hrtime.bigint() - start) / 1e6 };
  }
}

const answer = (value) => {
  const r = run(value);
  return r.ok ? "passed" : r.name === "AsobiCheckError" ? "refused" : `${r.name}: ${r.message}`;
};

// (a) the limits, as check.js tells them
result.limits = {};
for (const name of ["MAX_NODES", "MAX_DEPTH", "MAX_WORK", "MAX_CHARS", "MAX_TEXT", "MAX_FONT", "MAX_NAMES", "MAX_SONG", "MAX_IMAGE",
  "MAX_FRAMES", "MAX_ALL_FRAMES", "MAX_TRACKED", "MAX_BANDS"]) {
  result.limits[name] = Check[name];
}
result.frozen = Object.isFrozen(Check);

// (b) the reels asobi made

// Are all the objects in copy its own (none of value's) and plain?
function fresh(copy, value) {
  const stack = [[copy, value]];
  while (stack.length) {
    const [c, v] = stack.pop();
    if (c === null || typeof c !== "object") continue;
    const proto = Object.getPrototypeOf(c);
    if (c === v || (proto !== Object.prototype && proto !== Array.prototype)) return false;
    for (const k of Object.keys(c)) stack.push([c[k], v[k]]);
  }
  return true;
}

const goodDir = path.join(dir, "good");
const good = (name) => JSON.parse(fs.readFileSync(path.join(goodDir, name), "utf8"));
result.good = { count: 0, refused: [], changed: [], shared: [], more: 0, unread: 0 };
const checkGood = (file, value) => {
  const r = run(value);
  if (!r.ok) result.good.refused.push(`${file}: ${r.message}`);
  else if (JSON.stringify(r.copy) !== JSON.stringify(value)) result.good.changed.push(file); // keys in order too
  else if (!fresh(r.copy, value)) result.good.shared.push(file);
};
for (const file of fs.readdirSync(goodDir).filter((f) => f.endsWith(".json")).sort()) {
  result.good.count++;
  checkGood(file, good(file));
}
for (const other of more) {
  for (const file of fs.readdirSync(other).filter((f) => f.endsWith(".canvas.json")).sort()) {
    let value;
    try {
      value = JSON.parse(fs.readFileSync(path.join(other, file), "utf8"));
    } catch (e) {
      result.good.unread++; // being written as we read
      continue;
    }
    result.good.more++;
    checkGood(file, value);
  }
}

// (c) attacks on base.json

const baseText = fs.readFileSync(path.join(dir, "base.json"), "utf8");

// The nodes of a frames part, whole frames or items.
const partNodes = (part) => (Array.isArray(part) ? part.flat() : part.items.map((item) => item[2]));

// Every node of reel r: the scene's, the shared parts', the frames parts'
// and the windows'.
function nodes(r) {
  const out = [];
  const stack = [r.scene, ...r.shared, ...(r.frames || []).flatMap(partNodes)];
  while (stack.length) {
    const n = stack.pop();
    out.push(n);
    if (n[0] === "group" || n[0] === "tiles") stack.push(...n[1]);
    if (n[0] === "move") stack.push(n[3]);
    if (["place", "look", "word", "react", "later"].includes(n[0])) stack.push(n[2]);
    if (n[0] === "frames" && n.length > 5) stack.push(n[5]);
    if (n[0] === "look") (n[1].effects || []).forEach((e) => (e[0] === "clip" || e[0] === "tile") && stack.push(e[1]));
  }
  return out;
}

function first(list, test, what) {
  const found = list.find(test);
  if (!found) throw new Error(`no ${what} in its base`);
  return found;
}

const node = (r, kind, test = () => true) => first(nodes(r), (n) => n[0] === kind && test(n), `${kind} node`);
const shape = (r, kind) => first(r.shapes, (s) => s[0] === kind, `${kind} shape`);
const spaced = (r) => first(r.shapes, (s) => s[0] === "text" && s.length === 9, "text with a weight and a spacing");
const layer = (r, key) => node(r, "look", (n) => key in n[1])[1];
const effects = (r) => nodes(r).filter((n) => n[0] === "look" && n[1].effects).flatMap((n) => n[1].effects);
const effect = (r, kind) => first(effects(r), (e) => e[0] === kind, `${kind} effect`);
const text = (json) => ({ json });
// The reel's JSON with the value put by set written as json instead.
const raw = (r, set, json) => {
  set("@raw@");
  return text(JSON.stringify(r).replace('"@raw@"', json));
};
const sparse = (length) => {
  const list = [];
  list.length = length;
  return list;
};
const font = (r, names) => {
  r.fonts[shape(r, "text")[3]] = names;
};
const song = (r, fields) => Object.assign(r.song, fields);
const ID = "0123456789ab";
const photo = (r, fields) => Object.assign(r.images[0], { id: ID, src: "/image/" + ID }, fields);
const own = (r) => first(r.looks, (l) => l.own && !("width" in l), "own look");

const ATTACKS = [
  // colours and numbers
  ["a colour as a string", (r) => { r.colors[0] = "red"; }],
  ["a colour as an object", (r) => { r.colors[0] = { r: 0, g: 0, b: 0, a: 1 }; }],
  ["a colour of 3", (r) => { r.colors[0] = [0, 0, 0]; }],
  ["a colour of 5", (r) => { r.colors[0] = [0, 0, 0, 1, 0]; }],
  ["a colour part 256", (r) => { r.colors[0][0] = 256; }],
  ["a colour part -1", (r) => { r.colors[0][1] = -1; }],
  ["a colour part 0.5", (r) => { r.colors[0][2] = 0.5; }],
  ["a colour part as a string", (r) => { r.colors[0][0] = "0"; }],
  ["alpha 2", (r) => { r.colors[0][3] = 2; }],
  ["alpha -0.1", (r) => { r.colors[0][3] = -0.1; }],
  ["background alpha 2", (r) => { r.background[3] = 2; }],
  ["background as a string", (r) => { r.background = "white"; }],
  ["a look node's alpha 1", (r) => { layer(r, "alpha").alpha = 1; }],
  ["a look node's alpha 0", (r) => { layer(r, "alpha").alpha = 0; }],
  ["Infinity (1e999) in the view", (r) => raw(r, (x) => { r.view[2] = x; }, "1e999")],
  ["-Infinity (-1e999) in the view", (r) => raw(r, (x) => { r.view[0] = x; }, "-1e999")],
  ["Infinity in a circle", (r) => raw(r, (x) => { shape(r, "circle")[1] = x; }, "1e999")],
  ["Infinity in a path", (r) => raw(r, (x) => { shape(r, "path")[1][1] = x; }, "1e999")],
  ["Infinity in a matrix", (r) => raw(r, (x) => { node(r, "place")[1][4] = x; }, "1e999")],
  ["Infinity in a move", (r) => raw(r, (x) => { node(r, "move")[1] = x; }, "-1e999")],
  ["Infinity as alpha", (r) => raw(r, (x) => { r.colors[0][3] = x; }, "1e999")],
  ["Infinity as grain", (r) => raw(r, (x) => { r.grain = x; }, "1e999")],
  ["Infinity as a blur", (r) => raw(r, (x) => { effect(r, "glow")[1] = x; }, "1e999")],
  ["Infinity as a volume", (r) => raw(r, (x) => { r.song.volume = x; }, "1e999")],
  ["Infinity in a region", (r) => raw(r, (x) => { layer(r, "region").region[2] = x; }, "1e999")],
  ["NaN as a radius", (r) => { shape(r, "circle")[1] = NaN; }],
  ["a radius as a string", (r) => { shape(r, "circle")[1] = "8"; }],
  ["a radius of 0", (r) => { shape(r, "circle")[1] = 0; }],
  ["a radius below 0", (r) => { shape(r, "circle")[1] = -8; }],
  ["a width below 0 in the view", (r) => { r.view[2] = -1; }],
  ["a rect 0 wide", (r) => { shape(r, "rect")[3] = 0; }],
  ["a text 0 big", (r) => { shape(r, "text")[2] = 0; }],
  ["a line 0 wide", (r) => { first(r.looks, (l) => "width" in l, "line").width = 0; }],
  ["a blur below 0", (r) => { effect(r, "blur")[1] = -1; }],
  ["a shadow's blur below 0", (r) => { effect(r, "shadow")[3] = -1; }],
  ["a radial gradient's radius below 0", (r) => { first(r.gradients, (g) => g[0] === "radial", "radial")[3] = -1; }],
  ["grain 2", (r) => { r.grain = 2; }],
  ["a volume of 2", (r) => song(r, { volume: 2 })],
  ["a sheet 0 high", (r) => { layer(r, "sheet").sheet[4] = 0; }],
  // tables and indices
  ["a colour index out of range", (r) => { r.looks[0] = { fill: r.colors.length }; }],
  ["a colour index below 0", (r) => { r.looks[0] = { fill: -1 }; }],
  ["a colour index 0.5", (r) => { r.looks[0] = { fill: 0.5 }; }],
  ["a colour index as a string", (r) => { r.looks[0] = { fill: "0" }; }],
  ["a colour index 1e20", (r) => { r.looks[0] = { fill: 1e20 }; }],
  ["a gradient's colour out of range", (r) => { r.gradients[0][r.gradients[0].length - 1][0] = r.colors.length; }],
  ["a gradient index out of range", (r) => { r.looks[0] = { fill_gradient: r.gradients.length }; }],
  ["a sheet's gradient out of range", (r) => { layer(r, "sheet").sheet[0] = r.gradients.length; }],
  ["a shape index out of range", (r) => { node(r, "draw")[1] = r.shapes.length; }],
  ["a look index out of range", (r) => { node(r, "draw")[2] = r.looks.length; }],
  ...[["0", 0], ["-1", -1], ["0.5", 0.5], ["1001", 1001], ["1000.5", 1000.5], ["bold", "bold"], ["as a string", "700"], ["null", null], ["true", true], ["as a list", [700]]]
    .map(([what, v]) => [`a weight ${what}`, (r) => { spaced(r)[7] = v; }]),
  ...[["as a string", "3"], ["3px", "3px"], ["null", null], ["true", true], ["as a list", [3]]].map(([what, v]) => [`a spacing ${what}`, (r) => { spaced(r)[8] = v; }]),
  ["Infinity as a weight", (r) => raw(r, (x) => { spaced(r)[7] = x; }, "1e999")],
  ["Infinity as a spacing", (r) => raw(r, (x) => { spaced(r)[8] = x; }, "-1e999")],
  ["a text with a weight only", (r) => { shape(r, "text").push(700); }],
  ["a text of 10", (r) => { spaced(r).push(0); }],
  ["a shape of kind text9", (r) => { spaced(r)[0] = "text9"; }],
  ["a font index out of range", (r) => { shape(r, "text")[3] = r.fonts.length; }],
  ["a glow's colour out of range", (r) => { effect(r, "glow").splice(2, 1, r.colors.length); }],
  ["a shadow's colour out of range", (r) => { effect(r, "shadow")[4] = r.colors.length; }],
  ["a use of a part not there", (r) => { node(r, "use")[1] = r.shared.length; }],
  ["a use below 0", (r) => { node(r, "use")[1] = -1; }],
  ["a shared part that uses itself", (r) => { r.shared[0] = ["use", 0]; }],
  ["a shared part that uses one after it", (r) => { r.shared[0] = ["group", [["use", 1], ["draw", 0, 0]]]; }],
  ["a use of a part from a window inside it", (r) => { r.shared.push(["look", { effects: [["clip", ["use", r.shared.length]]], region: [0, 0, 1, 1] }, ["draw", 0, 0]]); }],
  ["a hole in a table", (r) => { r.shapes = sparse(r.shapes.length); }],
  ["a shared part of a number", (r) => { r.shared[0] = 1; }],
  ["shared as an object", (r) => { r.shared = { 0: r.shared[0], length: 1 }; }],
  ["a hole in a group", (r) => { node(r, "group")[1].length += 1; }],
  // kinds
  ["a shape as a node", (r) => { r.scene = ["circle", 1]; }],
  ["an unknown node", (r) => { r.scene = ["image", "x.png"]; }],
  ["a node of kind __proto__", (r) => { r.scene = ["__proto__", 0, 0]; }],
  ["a node of kind constructor", (r) => { r.scene = ["constructor", 0]; }],
  ["a node of kind toString", (r) => { r.scene = ["toString"]; }],
  ["a node of kind hasOwnProperty", (r) => { r.scene = ["hasOwnProperty", "draw"]; }],
  ["a node as an object", (r) => { r.scene = { draw: [0, 0] }; }],
  ["a node as a number", (r) => { r.scene = 0; }],
  ["a scene of null", (r) => { r.scene = null; }],
  ["an unknown shape", (r) => { r.shapes.push(["photo", 0, 1, 1]); }],
  ["a shape of kind __proto__", (r) => { r.shapes.push(["__proto__", 1]); }],
  ["an unknown effect", (r) => { layer(r, "effects").effects[0] = ["noise", 1]; }],
  ["an effect of kind constructor", (r) => { layer(r, "effects").effects[0] = ["constructor", 1]; }],
  ["an unknown gradient", (r) => { r.gradients[0] = ["conic", 0, 0, [0, 0]]; }],
  ["an unknown fill rule", (r) => { shape(r, "path")[2] = "even-odd"; }],
  ["a fill rule in capitals", (r) => { shape(r, "path")[2] = "EVENODD"; }],
  ["an unknown origin", (r) => { shape(r, "text")[4] = "middle"; }],
  ["an origin in capitals", (r) => { shape(r, "text")[4] = "Center"; }],
  ["an origin as a list", (r) => { shape(r, "text")[4] = ["center"]; }],
  ["blend normal (asobi leaves it out)", (r) => { layer(r, "blend").blend = "normal"; }],
  ["an unknown blend", (r) => { layer(r, "blend").blend = "plus-lighter"; }],
  ["a blend with CSS after it", (r) => { layer(r, "blend").blend = "screen;background:url(x)"; }],
  ["a blend as a list", (r) => { layer(r, "blend").blend = ["screen"]; }],
  // the shape of lists and objects
  ["an empty group inside", (r) => { r.scene = ["group", [["group", []], ["draw", 0, 0]]]; }],
  ["an empty group as a shared part", (r) => { r.shared[0] = ["group", []]; }],
  ["tiles of one", (r) => { r.scene = ["tiles", [["draw", 0, 0]]]; }],
  ["a move without its node", (r) => { r.scene = ["move", 1, 2]; }],
  ["a move with one more", (r) => { r.scene = ["move", 1, 2, ["draw", 0, 0], 3]; }],
  ["a matrix of 5", (r) => { node(r, "place")[1].pop(); }],
  ["a draw of 3", (r) => { node(r, "draw").push(0); }],
  ["a circle of 2", (r) => { shape(r, "circle").push(1); }],
  ["a glow of 3", (r) => { effect(r, "glow").push(0, 0); }],
  ["no effects", (r) => { layer(r, "effects").effects = []; }],
  ["5 effects", (r) => { const l = layer(r, "effects"); l.effects = [0, 1, 2, 3, 4].map(() => ["blur", 1]); }],
  ["a clip of a number", (r) => { layer(r, "effects").effects[0] = ["clip", 0]; }],
  ["a gradient of 1 colour", (r) => { r.gradients[0][r.gradients[0].length - 1] = [0]; }],
  ["a gradient of 17 colours", (r) => { r.gradients[0][r.gradients[0].length - 1] = Array(17).fill(0); }],
  ["an empty look", (r) => { r.looks[0] = {}; }],
  ["a look as a list", (r) => { r.looks[0] = [0]; }],
  ["a look with a fill and a fill gradient", (r) => { r.looks[0] = { fill: 0, fill_gradient: 0 }; }],
  ["a look with a line and a line gradient", (r) => { r.looks[0] = { stroke: 0, stroke_gradient: 0, width: 1 }; }],
  ["a line without its width", (r) => { r.looks[0] = { stroke: 0 }; }],
  ["a width without a line", (r) => { r.looks[0] = { fill: 0, width: 1 }; }],
  ["a look node's empty look", (r) => { r.scene = ["look", {}, ["draw", 0, 0]]; }],
  ["effects without a region", (r) => { delete layer(r, "effects").region; }],
  ["a region without effects or a sheet", (r) => { r.scene = ["look", { alpha: 0.5, region: [0, 0, 1, 1] }, ["draw", 0, 0]]; }],
  ["a path of nothing", (r) => { shape(r, "path")[1] = []; }],
  ["a path command 5", (r) => { shape(r, "path")[1] = [5, 0, 0]; }],
  ["a path command as a string", (r) => { shape(r, "path")[1] = ["0", 0, 0]; }],
  ["a path cut short", (r) => { shape(r, "path")[1] = [0, 0, 0, 2, 1, 1, 1, 1]; }],
  ["a path number as a string", (r) => { shape(r, "path")[1] = [0, "1", 0]; }],
  ["a path number null", (r) => { shape(r, "path")[1] = [0, null, 0]; }],
  // fields
  ["an extra field", (r) => { r.frames = []; }],
  ["the Reel's parts", (r) => { r.parts = {}; }],
  ["pending false (only true, since stage 2)", (r) => { r.pending = false; }],
  ["a field __proto__", (r) => text(JSON.stringify(r).replace("{", '{"__proto__":{"polluted":1},'))],
  ["a field constructor", (r) => text(JSON.stringify(r).replace("{", '{"constructor":{"prototype":{"polluted":1}},'))],
  ["a look with __proto__", (r) => text(JSON.stringify(r).replace('"looks":[{', '"looks":[{"__proto__":{"polluted":1},'))],
  ["a look node with __proto__", (r) => raw(r, (x) => { layer(r, "alpha").blend = x; }, '"screen","__proto__":{"polluted":1}')],
  ["a song with __proto__", (r) => text(JSON.stringify(r).replace('"song":{', '"song":{"__proto__":{"polluted":1},'))],
  ["a look with an unknown field", (r) => { r.looks[0].x = 1; }],
  ["a look node with a filter", (r) => { layer(r, "alpha").filter = "url(https://example.com/x)"; }],
  ["a song with onload", (r) => song(r, { onload: "alert(1)" })],
  ["fields only by inheritance", (r) => Object.create(r)],
  ["the reel as a list", (r) => [r]],
  ["the reel as null", () => null],
  ["the reel as JSON text", (r) => JSON.stringify(r)],
  ["v 2", (r) => { r.v = 2; }],
  ["v as a string", (r) => { r.v = "1"; }],
  ["asobi svg", (r) => { r.asobi = "svg"; }],
  ["fps 30", (r) => { r.fps = 30; }],
  ["an error reel", (r) => { r.error = "NameError: undefined local variable"; }],
  ["error 0", (r) => { r.error = 0; }],
  ["controls true", (r) => { r.controls = true; }],
  ["code as a number", (r) => { r.code = 1; }],
  ...["asobi", "v", "view", "background", "fps", "colors", "gradients", "looks", "shapes", "fonts", "shared", "scene",
    "code", "error"].map((key) => [`no ${key}`, (r) => { delete r[key]; }]),
  // words and fonts
  ["a text over the cap", (r) => { shape(r, "text")[1] = "x".repeat(Check.MAX_TEXT + 1); }],
  ["an empty text", (r) => { shape(r, "text")[1] = ""; }],
  ["a text as a list", (r) => { shape(r, "text")[1] = ["hi"]; }],
  ...[
    'Menlo"', "'Menlo'", "Menlo;color:red", "url(https://example.com/x)", "Menlo, monospace", "a\nb", "a\tb",
    "a\u0000b", "a\u007fb", "a\\b", "a/b", "a{b}", "<b>", "a b", "a‍b", "😀", "", "x".repeat(Check.MAX_FONT + 1)
  ].map((name) => [`a font name ${JSON.stringify(name).slice(0, 30)}`, (r) => font(r, [name])]),
  ["a font name as a number", (r) => font(r, [1])],
  ["a font of no names", (r) => font(r, [])],
  ["a font as a string", (r) => font(r, "serif")],
  ["a font of too many names", (r) => font(r, Array(Check.MAX_NAMES + 1).fill("serif"))],
  // the song
  ...[
    "javascript:alert(1)", "http://example.com/a.mp3", "https://example.com/a.mp3", "//example.com/a.mp3",
    "data:text/html;base64,PHNjcmlwdD4=", "data:text/html,<script>alert(1)</script>", "data:audio/mpeg,raw",
    "data:audio/x-wav;base64,AAAA", "data:audio/mpeg;base64,AA AA", "data:audio/mpeg;base64,AAAA\n",
    "DATA:audio/mpeg;base64,AAAA", "blob:https://example.com/x", "/song/abcdefabcdef", "/song/../x",
    "/song/" + ID + "?x", "user/abcdefabcdef", "user/../" + ID, "assets/../x.mp3", "assets/a/b.mp3", "assets/.x",
    "assets/", "song.mp3", "", " /song/" + ID
  ].map((src) => [`a song from ${JSON.stringify(src).slice(0, 40)}`, (r) => song(r, { src })]),
  ["a song id in capitals", (r) => song(r, { id: ID.toUpperCase(), src: "/song/" + ID.toUpperCase() })],
  ["a song id of 11", (r) => song(r, { id: ID.slice(1), src: "/song/" + ID.slice(1) })],
  ["a song without an id", (r) => { delete r.song.id; }],
  ["a song without a src", (r) => { delete r.song.src; }],
  ["a song as a string", (r) => { r.song = "/song/" + ID; }],
  ["a song's src over the cap", (r) => song(r, { src: "data:audio/mpeg;base64," + "A".repeat(Check.MAX_SONG) })],
  // the photos
  ...[
    "javascript:alert(1)", "http://example.com/a.png", "https://example.com/a.png", "//example.com/a.png", "//image/" + ID,
    "data:text/html;base64,PHNjcmlwdD4=", "data:text/html,<script>alert(1)</script>", "data:image/svg+xml,<svg onload='alert(1)'/>",
    "data:image/svg+xml;charset=utf-8;base64,AAAA", "data:image/gif;base64,AAAA", "data:image/svg;base64,AAAA", "data:image/png,raw",
    "data:image/png;base64,AA AA", "data:image/png;base64,AAAA\n", "data:image/png;base64,AA=A", "data:image/png;base64,A===", "data:image/png;base64,AA%41",
    "data:audio/mpeg;base64,AAAA", "DATA:image/png;base64,AAAA", "blob:https://example.com/x", "file:///etc/passwd",
    "/image/abcdefabcdef", "/image/../x", "/image/" + ID + "?x", "/image/" + ID + "#x", "/image/" + ID + "/", "/image/" + ID + "\n", " /image/" + ID,
    "\n/image/" + ID, "/song/" + ID, "image/" + ID, "/user/" + ID, "user/abcdefabcdef", "user/../" + ID, "user/" + ID + ".png",
    "assets/../x.png", "assets/a/b.png", "assets/.x.png", "assets/.png", "assets/x.gif", "assets/x.mp3", "assets/x.png.html", "assets/x.svg?x", "assets/x.png ",
    "assets/x y.png", "assets/" + "x".repeat(300) + ".png", "assets/x", "assets/", "/assets/x.png", "x.png", ""
  ].map((src) => [`a photo from ${JSON.stringify(src).slice(0, 40)}`, (r) => photo(r, { src })]),
  ["a photo's id in capitals", (r) => photo(r, { id: ID.toUpperCase(), src: "/image/" + ID.toUpperCase() })],
  ["a photo's id of 11", (r) => photo(r, { id: ID.slice(1), src: "/image/" + ID.slice(1) })],
  ["a photo's id of a pattern", (r) => photo(r, { id: ".*..........", src: "/image/abcdefabcdef" })],
  ["a photo's id as a number", (r) => photo(r, { id: 123456789012, src: "/image/123456789012" })],
  ["a photo without an id", (r) => { delete r.images[0].id; }],
  ["a photo without a src", (r) => { delete r.images[0].src; }],
  ["a photo's src as a list", (r) => photo(r, { src: ["/image/" + ID] })],
  ["a photo as a string", (r) => { r.images[0] = "/image/" + ID; }],
  ["a photo's src over the cap", (r) => photo(r, { src: "data:image/png;base64," + "A".repeat(Check.MAX_IMAGE) })],
  ...[0, 1, 9, -2, 2.5, "6", null, true, [6]].map((turn) => [`a photo's turn ${JSON.stringify(turn)}`, (r) => photo(r, { turn })]),
  ["a photo with onload", (r) => photo(r, { onload: "alert(1)" })],
  ["a photo with a volume", (r) => photo(r, { volume: 1 })],
  ["a photo with __proto__", (r) => text(JSON.stringify(r).replace('"images":[{', '"images":[{"__proto__":{"polluted":1},'))],
  ["an empty table of photos", (r) => { r.images = []; }],
  ["17 photos", (r) => { r.images = Array.from({ length: 17 }, () => ({ ...r.images[0] })); }],
  ["photos as an object", (r) => { r.images = { ...r.images }; }],
  ["photos null", (r) => { r.images = null; }],
  ["a hole in the photos", (r) => { r.images.length += 1; }],
  ["a photo's shape and no photos", (r) => { delete r.images; }],
  ["a photo out of the table", (r) => { shape(r, "image")[1] = r.images.length; }],
  ["a photo below 0", (r) => { shape(r, "image")[1] = -1; }],
  ["a photo 0.5", (r) => { shape(r, "image")[1] = 0.5; }],
  ["a photo as a string", (r) => { shape(r, "image")[1] = "0"; }],
  ["a photo by its src", (r) => { shape(r, "image")[1] = "/image/" + ID; }],
  ["a photo 0 wide", (r) => { shape(r, "image")[2] = 0; }],
  ["a photo below 0 high", (r) => { shape(r, "image")[3] = -1; }],
  ["a photo infinitely wide", (r) => raw(r, (x) => { shape(r, "image")[2] = x; }, "1e999")],
  ["a photo without its height", (r) => { shape(r, "image").pop(); }],
  ["a photo with one more", (r) => { shape(r, "image").push(1); }],
  ...[false, 1, "true", null, {}].map((v) => [`own ${JSON.stringify(v)}`, (r) => { own(r).own = v; }]),
  ["own and a fill", (r) => { own(r).fill = 0; }],
  ["own and a fill gradient", (r) => { own(r).fill_gradient = 0; }],
  ["own and a width", (r) => { own(r).width = 1; }],
  ["own and a line without its width", (r) => { own(r).stroke = 0; }],
  ["own colours of a circle", (r) => { node(r, "draw", (n) => r.shapes[n[1]][0] === "circle")[2] = r.looks.indexOf(own(r)); }],
  ["own colours of words, with a line", (r) => { node(r, "draw", (n) => r.shapes[n[1]][0] === "text")[2] = r.looks.push({ own: true, stroke: 0, width: 1 }) - 1; }],
  ["own colours of a path in a shared part no one uses", (r) => { r.shared.push(["draw", r.shapes.indexOf(shape(r, "path")), r.looks.indexOf(own(r))]); }],
  // sizes
  ["a table 30,000,000 long", (r) => { r.colors = sparse(30000000); }],
  ["a table 2^32 - 1 long", (r) => { r.shapes = sparse(4294967295); }],
  ["a path 25,000,000 long", (r) => { shape(r, "path")[1] = sparse(25000000); }],
  ["a group 25,000,000 long", (r) => { r.scene = ["group", sparse(25000000)]; }],
  ["a group of 300,000", (r) => { r.scene = ["group", Array.from({ length: 300000 }, () => ["draw", 0, 0])]; }],
  ["code over 20,000,000 characters", (r) => { r.code = "x".repeat(Check.MAX_CHARS + 1); }],
  ["texts over 20,000,000 characters in all", (r) => {
    const words = "x".repeat(Check.MAX_TEXT);
    r.shapes = Array.from({ length: Check.MAX_CHARS / Check.MAX_TEXT + 1 }, () => ["text", words, 1, 0, "center", 0, 0]);
    r.fonts = [["serif"]];
  }],
  ["copies of copies (a use bomb)", (r) => {
    r.shared = [["draw", 0, 0]];
    for (let k = 1; k <= 20; k++) r.shared.push(["group", [["use", k - 1], ["use", k - 1]]]);
    r.scene = ["use", 20];
  }],
  ["copies of a heavy path (a use bomb of some 1,000 nodes)", (r) => {
    const heavy = shape(r, "path");
    heavy[1] = [0, 0, 0].concat(Array(99997).fill(4)); // 100,000 numbers, drawn 256 times
    r.shared = [["draw", r.shapes.indexOf(heavy), 0]];
    for (let k = 1; k <= 8; k++) r.shared.push(["group", [["use", k - 1], ["use", k - 1]]]);
    r.scene = ["use", 8];
  }],
  ["a scene 1,001 deep", (r) => {
    for (let i = 0; i < 1001; i++) r.scene = ["move", 0, 0, r.scene];
  }],
  ["a scene 100,000 deep", (r) => {
    let n = ["draw", 0, 0];
    for (let i = 0; i < 100000; i++) n = ["move", 0, 0, n];
    r.scene = n;
  }]
];

// Each attack [name, (base,) make] on a fresh copy of its base: { count,
// passed, odd, broken, slowest }.
function attack(list, baseOf) {
  const out = { count: list.length, passed: [], odd: [], broken: [], slowest: 0 };
  for (const [name, ...rest] of list) {
    const make = rest.pop();
    let value = JSON.parse(baseOf(...rest));
    try {
      const made = make(value);
      if (made !== undefined) value = made && made.json !== undefined ? JSON.parse(made.json) : made;
    } catch (e) {
      out.broken.push(`${name}: ${e.message}`); // the attack itself (its base changed?)
      continue;
    }
    const r = run(value);
    out.slowest = Math.max(out.slowest, r.ms);
    if (r.ok) out.passed.push(name);
    else if (r.name !== "AsobiCheckError") out.odd.push(`${name}: ${r.name}: ${r.message}`);
  }
  return out;
}
result.attacks = attack(ATTACKS, () => baseText);

// (c2) attacks on the moving reels (good/moving-BASE.json)

const movingText = {};
const moving = (base) => (movingText[base] ||= fs.readFileSync(path.join(goodDir, `moving-${base}.json`), "utf8"));
const ROOM = [0, 0, 1, 1];
const wordOf = (r, is) => node(r, "word", (n) => n[1].is === is)[1];
const reactOf = (r, turn, test = () => true) => node(r, "react", (n) => n[1].turn === turn && test(n[1]))[1];
const framesOf = (r, test) => node(r, "frames", test);
const unsent = (r) => { // without its sends, and what only they use
  delete r.sends;
  delete r.values.toggles;
  delete r.values.bands;
  r.values.sliders.pop();
  r.values.osc.pop();
  return r;
};
const push = (r, n) => { r.scene[1].push(n); };
const fields = (base, what, get, values) => values.map(([name, value]) => [`${what} ${name}`, base, (r) => {
  const [o, key] = get(r);
  if (value === undefined) delete o[key];
  else if (value && value.raw) return raw(r, (x) => { o[key] = x; }, value.raw);
  else o[key] = value;
}]);
const INF = { raw: "1e999" };
// Whole number n as a track writes one (docs/canvas-reel-v1.md, "Tracks"), and a track of list by its differences.
const LETTERS = Array.from({ length: 94 }, (_, i) => String.fromCharCode(33 + i)).filter((c) => !'"<>\\'.includes(c));
const letters = (n) => {
  let out = "";
  for (; n >= 45; n = Math.floor(n / 45)) out += LETTERS[45 + n % 45];
  return out + LETTERS[n];
};
const track = (list, unit = 1000) => (unit > 1 ? "1" : "4") + list.map((x, i) => Math.round((x - (list[i - 1] || 0)) * unit))
  .map((d) => letters(d < 0 ? -2 * d - 1 : 2 * d)).join("");

const MOVING_ATTACKS = [
  // the frames table, values and pending
  ["a frames node and no frames table", "frames", (r) => { delete r.frames; }],
  ["an empty frames table", "words", (r) => { r.frames = []; }],
  ["a frames table as an object", "frames", (r) => { r.frames = { ...r.frames }; }],
  ["an empty frames part", "frames", (r) => { r.frames.push([]); }],
  ["a frames part as an object", "frames", (r) => { r.frames[0] = { 0: r.frames[0][0] }; }],
  ["a frame of a number", "frames", (r) => { r.frames[0][0] = 1; }],
  ["a frame as an object", "frames", (r) => { r.frames[0][0] = { 0: ["draw", 0, 0] }; }],
  ["a frame of a node", "frames", (r) => { r.frames[0][0] = ["draw", 0, 0]; }],
  ["a hole in the frames table", "frames", (r) => { r.frames.length += 1; }],
  ["a hole in a frames part", "frames", (r) => { r.frames[0].length += 1; }],
  ["a hole in a frame", "frames", (r) => { r.frames[0][0].length += 1; }],
  ["a frames part of 3,601", "template", (r) => { r.frames[0] = Array(3601).fill(r.frames[0][0]); }],
  ["7,201 frames in all", "template", (r) => { r.frames.push(Array(3600).fill([]), Array(3600).fill([])); }],
  ["a frames part 2^32 - 1 long", "template", (r) => { r.frames[0] = sparse(4294967295); }],
  ["a frames table 30,000,000 long", "template", (r) => { r.frames = sparse(30000000); }],
  ["values as a list", "react", (r) => { r.values = [8]; }],
  ...fields("react", "values of", (r) => [r.values, "bands"], [["0 bands", 0], ["65 bands", 65], ["7.5 bands", 7.5],
    ["bands as a string", "8"], ["bands null", null], ["no bands", undefined], ["Infinity bands", INF]]),
  ["values with knobs", "react", (r) => { r.values.knobs = ["x"]; }],
  ["values with __proto__", "react", (r) => text(JSON.stringify(r).replace('"values":{', '"values":{"__proto__":{"polluted":1},'))],
  ["values without a band react", "react", (r) => { r.scene[1] = r.scene[1].filter((n) => !(n[0] === "react" && "band" in n[1])); }],
  ["values in a reel without reacts", "words", (r) => { r.values = { bands: 8 }; }],
  ["a band react without values", "react", (r) => { delete r.values; }],
  ...fields("react", "a band", (r) => [reactOf(r, "value", (f) => "band" in f), "band"], [["as big as bands", 8], ["of 9", 9],
    ["of -1", -1], ["of 1.5", 1.5], ["as a string", "0"], ["null", null], ["Infinity", INF]]),
  ...[false, "true", 1, null, 0, {}].map((v) => [`pending ${JSON.stringify(v)}`, "template", (r) => { r.pending = v; }]),
  // words
  ...fields("words", "a word named", (r) => [wordOf(r, "spin"), "is"], [["wobble", "wobble"], ["__proto__", "__proto__"],
    ["constructor", "constructor"], ["toString", "toString"], ["Spin", "Spin"], ["as a list", ["spin"]], ["as a number", 1],
    ["null", null], ["nothing", undefined], ["ease", "ease"], ["spin ", "spin "]]),
  ...fields("words", "a word's every", (r) => [wordOf(r, "spin"), "every"], [["0", 0], ["-1", -1], ["as a string", "7"],
    ["NaN", NaN], ["Infinity", INF], ["left out", undefined], ["null", null]]),
  ...fields("words", "a word's delay", (r) => [wordOf(r, "spin"), "delay"], [["0", 0], ["-1", -1], ["as a string", "1"],
    ["Infinity", INF], ["null", null]]),
  // beats and their tempo (0.6.0)
  ...fields("beats", "a word's every in beats", (r) => [wordOf(r, "spin"), "every"], [["0", { beats: 0 }], ["-1", { beats: -1 }], ["as a string", { beats: "8" }],
    ["null", { beats: null }], ["of nothing", {}], ["with more", { beats: 8, every: 4 }], ["as a list", [8]], ["of beats of beats", { beats: { beats: 8 } }],
    ["past the numbers", { beats: 1e308 }]]),
  ["a word's every of Infinity beats", "beats", (r) => raw(r, (x) => { wordOf(r, "spin").every = { beats: x }; }, "1e999")],
  ["a word's beats with __proto__", "beats", (r) => text(JSON.stringify(r).replace('{"beats":8}', '{"beats":8,"__proto__":{"polluted":1}}'))],
  ["a word's peak after its beats", "beats", (r) => { node(r, "word", (n) => "peak" in n[1])[1].peak = 2.5; }],
  ["a word's peak of beats", "beats", (r) => { node(r, "word", (n) => "peak" in n[1])[1].peak = { beats: 1 }; }],
  ["a word's delay of beats", "beats", (r) => { wordOf(r, "spin").delay = { beats: 1 }; }],
  ...[0, -1, "1", {}, { beats: 0 }, { beats: 1, x: 1 }, [1], null].map((v) => [`a frames node's every ${JSON.stringify(v)}`, "beats", (r) => { framesOf(r)[2] = v; }]),
  ["beats and no tempo", "beats", (r) => { delete r.tempo; delete r.values.osc; }],
  ["a tempo as a list", "beats", (r) => { r.tempo = [120]; }],
  ["a tempo of a number", "beats", (r) => { r.tempo = 120; }],
  ["a tempo null", "beats", (r) => { r.tempo = null; }],
  ...fields("beats", "a tempo's bpm", (r) => [r.tempo, "bpm"], [["0", 0], ["-120", -120], ["as a string", "120"], ["left out", undefined], ["null", null], ["Infinity", INF]]),
  ...fields("beats", "a tempo's osc", (r) => [r.tempo, "osc"], [["not declared", "/other"], ["no address", "beat"], ["null", null], ["as a list", ["/beat"]], ["left out, still declared", undefined]]),
  ...fields("beats", "a tempo with", (r) => [r.tempo, "key"], [["osc and a key", "t"]]),
  ...fields("beats", "a tempo with", (r) => [r.tempo, "midi"], [["osc and midi", "clock"]]),
  ...["start", "Clock", 1, null].map((v) => [`a tempo of midi ${JSON.stringify(v)}`, "beats", (r) => { r.tempo = { bpm: 120, midi: v }; r.values = { sliders: r.values.sliders, toggles: r.values.toggles }; }]),
  ...["", "ab-c", 1, null].map((v) => [`a tempo of a key ${JSON.stringify(v)}`, "beats", (r) => { r.tempo = { bpm: 120, key: v }; r.values = { sliders: r.values.sliders, toggles: r.values.toggles }; }]),
  ["a tempo with another field", "beats", (r) => { r.tempo.swing = 0.5; }],
  ["a tempo with __proto__", "beats", (r) => text(JSON.stringify(r).replace('"tempo":{', '"tempo":{"__proto__":{"polluted":1},'))],
  ["a tempo's osc and no values", "beats", (r) => { delete r.values.osc; }],
  ...fields("react", "a word's peak", (r) => [node(r, "word", (n) => "peak" in n[1])[1], "peak"], [["0", 0], ["-1", -1],
    ["over every", 100], ["as a string", "1"], ["null", null]]),
  ...fields("words", "a spin's clockwise", (r) => [wordOf(r, "spin"), "clockwise"], [["true", true], ["as a string", "false"],
    ["0", 0], ["null", null]]),
  ...fields("words", "a pulse's", (r) => [wordOf(r, "pulse"), "to"], [["to left out", undefined], ["to -1", -1],
    ["to Infinity", INF], ["to as a string", "2"]]),
  ...fields("words", "a sway's", (r) => [wordOf(r, "sway"), "by"], [["by left out", undefined], ["by as a string", "10"]]),
  ...fields("words", "an orbit's", (r) => [wordOf(r, "orbit"), "radius"], [["radius left out", undefined], ["radius -1", -1]]),
  ...fields("words", "a fade's", (r) => [wordOf(r, "fade"), "to"], [["to left out", undefined], ["to 2", 2], ["to -0.1", -0.1]]),
  ...fields("words", "a fade's", (r) => [node(r, "word", (n) => n[1].is === "fade" && "from" in n[1])[1], "from"],
    [["from -0.1", -0.1], ["from 1.5", 1.5], ["from as a string", "0"]]),
  ...fields("words", "a flash's", (r) => [wordOf(r, "flash"), "from"], [["from left out", undefined], ["from 2", 2]]),
  ...fields("words", "a flash's", (r) => [wordOf(r, "flash"), "to"], [["to left out", undefined], ["to 1.5", 1.5]]),
  ...fields("words", "a bounce's", (r) => [wordOf(r, "bounce"), "height"], [["height left out", undefined], ["height Infinity", INF]]),
  ...fields("words", "a drift's", (r) => [wordOf(r, "drift"), "dy"], [["dy left out", undefined], ["dy as a string", "1"]]),
  ...fields("words", "a shift_color's", (r) => [wordOf(r, "shift_color"), "to"], [["to left out", undefined],
    ["to out of range", 5], ["to 0.5", 0.5], ["to -1", -1], ["to as a string", "1"], ["to as a colour", [0, 0, 0, 1]]]),
  ...fields("words", "a shift_color's", (r) => [wordOf(r, "shift_color"), "from"], [["from left out", undefined], ["from 1e20", 1e20]]),
  // stage 5: ease (one of four names), a pulse's height, a shift_color's more (colours 3 and on)
  ...["spin", "pulse", "sway", "orbit", "fade", "flash", "bounce", "drift", "shift_color"].flatMap((is) =>
    fields("words", `a ${is}'s ease`, (r) => [wordOf(r, is), "ease"], [["Smooth", "Smooth"], ["elastic", "elastic"], ["empty", ""],
      ["with a space", "snap "], ["a number", 1], ["null", null], ["true", true], ["in a list", ["snap"]], ["__proto__", "__proto__"],
      ["constructor", "constructor"], ["BOUNCE", "BOUNCE"], ["a long name", "snap".repeat(10000)]])),
  ...fields("words", "a pulse's", (r) => [wordOf(r, "pulse"), "height"], [["height -1", -1], ["height as a string", "2"],
    ["height Infinity", INF], ["height NaN", NaN], ["height null", null], ["height as a list", [2]], ["height true", true]]),
  ...fields("words", "a shift_color's", (r) => [wordOf(r, "shift_color"), "more"], [["more out of the table", [5]],
    ["more with a good and a bad colour", [4, 5]], ["more -1", [-1]], ["more 0.5", [0.5]], ["more as strings", ["0"]],
    ["more as a number", 1], ["more as a string", "1"], ["more null", null], ["more as an object", { 0: 1 }],
    ["more of lists", [[0]]], ["more with null", [null]], ["more with Infinity", [INF]], ["more with a colour", [[0, 0, 0, 1]]]]),
  ["a more with __proto__", "words", (r) => text(JSON.stringify(r).replace('"from":4,"to":1}', '"from":4,"to":1,"more":{"__proto__":[0]}}'))],
  ...[["clockwise", "pulse", false], ["to", "spin", 1], ["radius", "pulse", 1], ["height", "drift", 1], ["dx", "bounce", 1],
    ["from", "pulse", 0], ["by", "orbit", 1], ["easing", "pulse", "linear"], ["x", "spin", 1], ["band", "spin", 0],
    ["height", "spin", 1], ["height", "shift_color", 1], ["more", "spin", [0]], ["more", "pulse", [0]], ["more", "fade", [0]]]
    .map(([key, is, v]) => [`a ${key} on a ${is}`, "words", (r) => { wordOf(r, is)[key] = v; }]),
  ["a word with __proto__", "words", (r) => text(JSON.stringify(r).replace('{"is":"spin"', '{"__proto__":{"polluted":1},"is":"spin"'))],
  ["a word with constructor", "words", (r) => text(JSON.stringify(r).replace('{"is":"spin"', '{"constructor":{"prototype":{"polluted":1}},"is":"spin"'))],
  ...[["as a list", ["spin", 7]], ["null", null], ["as a string", "spin"], ["empty", {}]]
    .map(([name, v]) => [`a word's fields ${name}`, "words", (r) => { node(r, "word")[1] = v; }]),
  ["a word node of 3", "words", (r) => { node(r, "word").pop(); }],
  ["a word node of 5", "words", (r) => { node(r, "word").push(ROOM); }],
  ["a word without its child", "words", (r) => { node(r, "word")[2] = null; }],
  ...[["of 3", [0, 0, 1]], ["of 5", [0, 0, 1, 1, 1]], ["-1 wide", [0, 0, -1, 1]], ["-1 high", [0, 0, 1, -1]],
    ["as an object", { x: 0, y: 0, width: 1, height: 1 }], ["of strings", ["0", "0", "1", "1"]], ["null", null],
    ["with NaN", [0, NaN, 1, 1]]].map(([name, v]) => [`a word's room ${name}`, "words", (r) => { node(r, "word")[3] = v; }]),
  ["a word's room with Infinity", "words", (r) => raw(r, (x) => { node(r, "word")[3][2] = x; }, "1e999")],
  // shift looks: under a shift_color word only (a shared part's where it is used, a hole's child where the hole is)
  ["a fill_shift look not under shift_color", "words", (r) => push(r, ["draw", 0, 3])],
  ["a stroke_shift look not under shift_color", "words", (r) => push(r, ["draw", 0, 5])],
  ["a shift look under a pulse", "words", (r) => push(r, ["word", { is: "pulse", every: 1, to: 2 }, ["draw", 0, 3], ROOM])],
  ["a shared part's shift look used outside shift_color", "words", (r) => push(r, ["use", 0])],
  ["a shift look in a window outside shift_color", "words", (r) => push(r, ["look", { effects: [["clip", ["draw", 0, 3]]], region: ROOM }, ["draw", 0, 0]])],
  ["a shift look in a frames part used outside shift_color", "frames", (r) => { r.frames[0][0].push(["draw", 0, 3]); }],
  ["a shift look as a child for a hole outside shift_color", "frames", (r) => { framesOf(r, (n) => n[1] === 1 && n[3] === 0.5)[5] = ["draw", 0, 3]; }],
  ["a shift look in a react outside shift_color", "words", (r) => push(r, ["react", { turn: "click" }, ["draw", 0, 4]])],
  ...fields("words", "a look's fill_shift", (r) => [r.looks[3], "fill_shift"], [["false", false], ["1", 1], ["as a string", "true"],
    ["null", null]]),
  ...fields("words", "a look's stroke_shift", (r) => [r.looks[5], "stroke_shift"], [["false", false], ["as a string", "true"]]),
  ["fill_shift and a fill", "words", (r) => { r.looks[3].fill = 0; }],
  ["fill_shift and a fill gradient", "words", (r) => { r.looks[3].fill_gradient = 0; }],
  ["stroke_shift without a width", "words", (r) => { delete r.looks[5].width; }],
  ["stroke_shift and a line", "words", (r) => { r.looks[5].stroke = 0; }],
  ["stroke_shift and a line gradient", "words", (r) => { r.looks[5].stroke_gradient = 0; }],
  ["a width with fill_shift only", "words", (r) => { r.looks[3].width = 1; }],
  // reacts
  ...fields("react", "a react's turn", (r) => [reactOf(r, "click"), "turn"], [["press", "press"], ["__proto__", "__proto__"],
    ["constructor", "constructor"], ["Click", "Click"], ["as a number", 1], ["as a list", ["click"]], ["left out", undefined],
    ["slider (stage 3)", "slider"], ["toggle (stage 3)", "toggle"]]),
  ...[["key", "a"], ["from", "mic"], ["what", "low"], ["band", 0]]
    .map(([key, v]) => [`a click with ${key}`, "react", (r) => { reactOf(r, "click")[key] = v; }]),
  ["a hover with what", "react", (r) => { reactOf(r, "hover").what = "low"; }],
  ["a hover with a band", "react", (r) => { reactOf(r, "hover").band = 0; }],
  // once: a hover's only, and true only
  ...[["false", false], ["1", 1], ["as a string", "true"], ["null", null]]
    .map(([name, once]) => [`a hover once ${name}`, "react", (r) => push(r, ["react", { turn: "hover", once }, ["draw", 0, 0]])]),
  ...[["click", {}], ["key", { key: "a" }], ["beat", { from: "mic" }], ["value", { from: "mouse_x" }], ["hover", { toggle: true }]]
    .map(([turn, more]) => [`a ${turn} once${more.toggle ? ", toggled" : ""}`, "react", (r) => push(r, ["react", { turn, ...more, once: true }, ["draw", 0, 0]])]),
  ["once on a word", "react", (r) => { wordOf(r, "pulse").once = true; }],
  ["a click with a sound and a note", "react", (r) => { reactOf(r, "click", (f) => "sound" in f).note = 60; }],
  ...fields("react", "a key", (r) => [reactOf(r, "key", (f) => f.key === "a"), "key"], [["''", ""], ["'ab-c'", "ab-c"],
    ["'1a'", "1a"], ["'Enter\\n'", "Enter\n"], ["of two emoji", "😀😀"], ["'a '", "a "], ["'é' in two", "é"],
    ["as a number", 1], ["null", null], ["as a list", ["a"]], ["'Arrow Up'", "Arrow Up"], ["'_a'", "_a"]]),
  ["a key with from", "react", (r) => { reactOf(r, "key").from = "mic"; }],
  ["a key with what", "react", (r) => { reactOf(r, "key").what = "low"; }],
  ...fields("react", "a beat", (r) => [reactOf(r, "beat"), "from"], [["without from", undefined], ["from mouse_x", "mouse_x"],
    ["from MIC", "MIC"], ["from keyboard", "keyboard"], ["from null", null]]),
  ["a beat with what", "react", (r) => { reactOf(r, "beat").what = "low"; }],
  ["a beat with a key", "react", (r) => { reactOf(r, "beat").key = "a"; }],
  ...fields("react", "a value", (r) => [reactOf(r, "value", (f) => f.from === "mouse_x"), "from"], [["without from", undefined],
    ["from keyboard", "keyboard"], ["from pointer_x", "pointer_x"]]),
  ["a value from mouse_x with what", "react", (r) => { reactOf(r, "value", (f) => f.from === "mouse_x").what = "low"; }],
  ["a value from mouse_y with a band", "react", (r) => { reactOf(r, "value", (f) => f.from === "mouse_y").band = 0; }],
  ...fields("react", "a value's what", (r) => [reactOf(r, "value", (f) => "what" in f), "what"], [["volume", "volume"],
    ["bass", "bass"], ["Low", "Low"], ["as a number", 0], ["null", null]]),
  ["a value with what and a band", "react", (r) => { reactOf(r, "value", (f) => "what" in f).band = 0; }],
  ["a value with a sound", "react", (r) => { reactOf(r, "value").sound = "pop"; }],
  ["a value with a note", "react", (r) => { reactOf(r, "value").note = 60; }],
  ["a value with a key", "react", (r) => { reactOf(r, "value").key = "a"; }],
  ...fields("react", "a sound", (r) => [reactOf(r, "click", (f) => "sound" in f), "sound"], [["boom", "boom"], ["Pop", "Pop"],
    ["as a number", 1], ["null", null], ["''", ""], ["c4", "c4"]]),
  ...fields("react", "a note", (r) => [reactOf(r, "hover", (f) => "note" in f), "note"], [["128", 128], ["-1", -1], ["60.5", 60.5],
    ["as a string", "60"], ["null", null], ["Infinity", INF]]),
  ["a react with an unknown field", "react", (r) => { reactOf(r, "click").x = 1; }],
  ["a react with __proto__", "react", (r) => text(JSON.stringify(r).replace('{"turn":"click"', '{"__proto__":{"polluted":1},"turn":"click"'))],
  ...[["as a list", ["click"]], ["null", null], ["as a string", "click"], ["empty", {}]]
    .map(([name, v]) => [`a react's fields ${name}`, "react", (r) => { node(r, "react")[1] = v; }]),
  ["a react node of 2", "react", (r) => { node(r, "react").pop(); }],
  ["a react node of 4", "react", (r) => { node(r, "react").push(["draw", 0, 0]); }],
  // stage 3 (the values reel): values exactly as the reacts use them
  ["no values", "values", (r) => { delete r.values; }],
  ["empty values", "values", (r) => { r.values = {}; }],
  ...fields("values", "values with", (r) => [r.values, "sliders"], [["no sliders", undefined], ["sliders empty", []],
    ["sliders as a string", "size"], ["sliders as an object", { 0: "size", 1: "大きさ", 2: "trail length" }], ["sliders null", null],
    ["sliders true", true], ["a slider twice", ["size", "大きさ", "trail length", "size"]], ["a slider left out", ["size", "大きさ"]],
    ["a slider no react uses", ["size", "大きさ", "trail length", "speed"]], ["a slider of 1", ["size", "大きさ", "trail length", 1]],
    ["a slider null", ["size", "大きさ", "trail length", null]], ["a slider as a list", [["size"], "大きさ", "trail length"]],
    ["a toggle's key as a slider", ["size", "大きさ", "trail length", "ArrowUp"]], ["a slider in another case", ["Size", "大きさ", "trail length"]]]),
  ...fields("values", "values with", (r) => [r.values, "toggles"], [["no toggles", undefined], ["toggles empty", []],
    ["toggles as a string", "1"], ["toggles null", null], ["a toggle twice", ["1", "ArrowUp", "2", "1"]], ["a toggle left out", ["1", "ArrowUp"]],
    ["a toggle no react uses", ["1", "ArrowUp", "2", "3"]], ["a key that is no toggle", ["1", "ArrowUp", "2", "a"]],
    ["a slider as a toggle", ["1", "ArrowUp", "2", "size"]], ["a toggle of 2", ["1", "ArrowUp", 2]], ["a toggle in another case", ["1", "arrowup", "2"]]]),
  ...fields("values", "values with", (r) => [r.values, "bands"], [["no bands", undefined]]),
  ["values with a slider as a toggle instead", "values", (r) => {
    r.values.sliders = ["大きさ", "trail length"];
    r.values.toggles.push("size");
  }],
  ["17 sliders", "values", (r) => {
    for (let i = 0; i < 14; i++) push(r, ["react", { turn: "value", slider: `s${i}` }, ["draw", 0, 0]]);
    r.values.sliders.push(...Array.from({ length: 14 }, (_, i) => `s${i}`));
  }],
  ["17 toggles", "values", (r) => {
    for (let i = 0; i < 14; i++) push(r, ["react", { turn: "key", key: `F${i + 1}`, toggle: true }, ["draw", 0, 0]]);
    r.values.toggles.push(...Array.from({ length: 14 }, (_, i) => `F${i + 1}`));
  }],
  // a toggle: true, with a key (but a click's)
  ...fields("values", "a toggle", (r) => [reactOf(r, "key", (f) => f.key === "1" && f.toggle), "toggle"], [["false", false],
    ["as a string", "true"], ["1", 1], ["null", null], ["as a list", [true]], ["as an object", {}]]),
  ...fields("values", "a click's toggle", (r) => [reactOf(r, "click", (f) => f.sound === "pop"), "toggle"], [["false", false], ["0", 0]]),
  ["a key's toggle without a key", "values", (r) => {
    delete reactOf(r, "key", (f) => f.key === "ArrowUp").key;
    r.values.toggles = ["1", "2"];
  }],
  ["a value's toggle without a key", "values", (r) => {
    const f = reactOf(r, "value", (f) => f.key === "2");
    delete f.key;
    f.slider = "size";
  }],
  ...[["a slider's", "slider", "size"], ["a beat's", "beat", "mic"], ["a band's", "band", 3]]
    .map(([name, k, v]) => [`${name} value toggled`, "values", (r) => { reactOf(r, "value", (f) => f[k] === v).toggle = true; }]),
  ["a hover toggled", "values", (r) => push(r, ["react", { turn: "hover", toggle: true }, ["draw", 0, 0]])],
  ["a beat toggled", "values", (r) => push(r, ["react", { turn: "beat", from: "mic", toggle: true }, ["draw", 0, 0]])],
  ["a click with a key toggled", "values", (r) => { reactOf(r, "click", (f) => f.sound === "pop").key = "1"; }],
  // a value's one source
  ["a value without a source", "values", (r) => { delete reactOf(r, "value", (f) => f.beat === "music").beat; }],
  ...[["slider", "size", "beat", "mic"], ["slider", "size", "key", "b"], ["slider", "size", "from", "mic"], ["beat", "music", "from", "music"],
    ["beat", "music", "key", "b"], ["beat", "mic", "slider", "size"], ["key", "a", "from", "mouse_y"], ["key", "2", "beat", "music"]]
    .map(([k, v, more, w]) => [`a value with a ${k} and a ${more}`, "values", (r) => { reactOf(r, "value", (f) => f[k] === v)[more] = w; }]),
  ...fields("values", "a value's beat", (r) => [reactOf(r, "value", (f) => f.beat === "mic"), "beat"], [["MIC", "MIC"],
    ["mouse_x", "mouse_x"], ["keyboard", "keyboard"], ["true", true], ["null", null], ["as a list", ["mic"]], ["''", ""]]),
  ...[["beat", "mic", "what", "low"], ["beat", "mic", "band", 0], ["slider", "size", "what", "low"], ["slider", "size", "band", 0],
    ["key", "a", "what", "pitch"], ["key", "2", "band", 1], ["slider", "size", "sound", "pop"], ["key", "2", "note", 60]]
    .map(([k, v, more, w]) => [`a value of a ${k} with a ${more}`, "values", (r) => { reactOf(r, "value", (f) => f[k] === v)[more] = w; }]),
  // stage 3's fields where they may not be
  ...[["click", "slider", "size"], ["click", "beat", "mic"], ["hover", "slider", "size"], ["hover", "key", "1"], ["key", "slider", "size"],
    ["key", "beat", "mic"], ["beat", "slider", "size"], ["beat", "beat", "mic"], ["beat", "key", "1"]]
    .map(([turn, k, v]) => [`a ${turn} with a ${k} (stage 3)`, "values", (r) => {
      push(r, ["react", { turn, ...(turn === "beat" ? { from: "mic" } : {}), [k]: v }, ["draw", 0, 0]]);
    }]),
  ["a slider on a word", "values", (r) => { wordOf(r, "pulse").slider = "size"; }],
  ["a toggle on a word", "values", (r) => { wordOf(r, "spin").toggle = true; }],
  ["a react with __proto__ for a slider", "values", (r) => text(JSON.stringify(r).replace('{"turn":"value","slider":"size"}',
    '{"turn":"value","__proto__":{"slider":"size"}}'))],
  // slider names and toggles' keys, where they are used and declared
  ...[["''", ""], ["'1size'", "1size"], ["'_size'", "_size"], ["'-size'", "-size"], ["'size '", "size "], ["' size'", " size"],
    ["'a<b'", "a<b"], ["'a.b'", "a.b"], ["__proto__", "__proto__"], ["of 33", "a".repeat(33)], ["of 17 𠀋", "𠀋".repeat(17)],
    ["'a\\tb'", "a\tb"], ["'a\\nb'", "a\nb"], ["of an emoji", "😀"], ["as a number", 1], ["null", null], ["as a list", ["size"]]]
    .map(([name, v]) => [`a slider named ${name}`, "values", (r) => {
      reactOf(r, "value", (f) => f.slider === "size").slider = v;
      r.values.sliders[0] = v;
    }]),
  ...[["''", ""], ["'ab-c'", "ab-c"], ["'1a'", "1a"], ["'a '", "a "], ["'Arrow Up'", "Arrow Up"], ["'_a'", "_a"],
    ["of two emoji", "😀😀"], ["as a number", 1], ["null", null]]
    .map(([name, v]) => [`a toggle's key ${name}`, "values", (r) => {
      reactOf(r, "key", (f) => f.key === "1" && f.toggle).key = v;
      r.values.toggles[0] = v;
    }]),
  // stage 4's screen effects (the screen reel): the five names, strengths 0 to 1 or a value's head
  ...[["as a list", [0.5]], ["null", null], ["empty", {}], ["0.5", 0.5], ["true", true], ["as a string", "crt"]]
    .map(([name, v]) => [`a screen ${name}`, "screen", (r) => { r.screen = v; }]),
  ...[["blur", "blur"], ["Crt", "CRT"], ["toString", "toString"], ["constructor", "constructor"], ["''", ""], ["grain", "grain"]]
    .map(([name, k]) => [`a screen effect named ${name}`, "screen", (r) => { r.screen[k] = 0.5; }]),
  ["a screen with __proto__", "screen", (r) => text(JSON.stringify(r).replace('"screen":{', '"screen":{"__proto__":{"crt":1},'))],
  ["a strength with __proto__", "screen", (r) => text(JSON.stringify(r).replace('{"turn":"value","beat":"music"}',
    '{"turn":"value","__proto__":{"beat":"music"}}'))],
  ...fields("screen", "a strength", (r) => [r.screen, "feedback"], [["-0.1", -0.1], ["1.1", 1.1], ["2", 2], ["as a string", "0.5"],
    ["true", true], ["false", false], ["null", null], ["NaN", NaN], ["Infinity", INF], ["as a list", [0.5]],
    ["of two bands", [0.5, 0.25]], ["empty", {}]]),
  ...[["a click", { turn: "click" }], ["a hover", { turn: "hover" }], ["a key's", { turn: "key", key: "c" }],
    ["a beat's", { turn: "beat", from: "mic" }], ["a value without a source", { turn: "value" }],
    ["a value of two sources", { turn: "value", slider: "pix", beat: "mic" }], ["a value of a slider not declared", { turn: "value", slider: "knob" }],
    ["a value with a sound", { turn: "value", beat: "music", sound: "pop" }], ["a value with a note", { turn: "value", beat: "music", note: 60 }],
    ["a value of mic loud", { turn: "value", from: "mic", what: "loud" }], ["a value of mouse_x low", { turn: "value", from: "mouse_x", what: "low" }],
    ["a value of a band without bands", { turn: "value", from: "music", band: 0 }], ["a slider toggled", { turn: "value", slider: "pix", toggle: true }],
    ["a value of a key toggled false", { turn: "value", key: "c", toggle: false }], ["a toggle of no key", { turn: "value", toggle: true }],
    ["a value of a slider by its key", { turn: "value", key: "pix" }], ["a value as a react node", ["react", { turn: "value", slider: "pix" }]],
    ["a value with a turn of a word", { is: "pulse", every: 1 }], ["a value with an unknown field", { turn: "value", slider: "pix", peak: 1 }]]
    .map(([name, v]) => [`a strength of ${name}`, "screen", (r) => { r.screen.pixelated = v; }]),
  ["a screen's switch not toggled (its key then no toggle)", "screen", (r) => { delete r.screen.chromatic.toggle; }],
  ["a screen's slider not declared", "screen", (r) => { r.values.sliders = ["size"]; }],
  ["a screen's switch not declared", "screen", (r) => { r.values.toggles = ["1"]; }],
  ["a screen's slider declared, its effect a number", "screen", (r) => { r.screen.pixelated = 0.3; }],
  ["a screen's switch declared, its effect a number", "screen", (r) => { r.screen.chromatic = 0.3; }],
  ["a screen's values left out", "screen", (r) => { delete r.values; }],
  ["a screen's slider renamed", "screen", (r) => { r.screen.pixelated.slider = "pix "; r.values.sliders[1] = "pix "; }],
  ["17 sliders with the screen's", "screen", (r) => {
    for (let i = 0; i < 15; i++) push(r, ["react", { turn: "value", slider: `s${i}` }, ["draw", 0, 0]]);
    r.values.sliders.push(...Array.from({ length: 15 }, (_, i) => `s${i}`));
  }],
  ["17 toggles with the screen's", "screen", (r) => {
    for (let i = 0; i < 15; i++) push(r, ["react", { turn: "key", key: `F${i + 1}`, toggle: true }, ["draw", 0, 0]]);
    r.values.toggles.push(...Array.from({ length: 15 }, (_, i) => `F${i + 1}`));
  }],
  // 0.4.1's OSC (DESIGN.md section 17): an address / then 1 to 63 of [A-Za-z0-9_./-], used and declared alike;
  // in: (lo and hi, both and apart), hit (true) on an address only; turn "osc" of one address
  ...[["__proto__", "__proto__"], ["constructor", "constructor"], ["without /", "bass"], ["/", "/"], ["of 65", "/" + "a".repeat(64)],
    ["with a space", "/ba ss"], ["with *", "/ba*"], ["with #", "/#bass"], ["with ?", "/bass?"], ["with a comma", "/a,b"],
    ["with [", "/a[1]"], ["with {", "/{a}"], ["'/bass\\n'", "/bass\n"], ["'/bass\\t'", "/bass\t"], ["with é", "/bassé"],
    ["of an emoji", "/😀"], ["with \\", "/a\\b"], ["''", ""], ["as a number", 1], ["null", null], ["true", true], ["as a list", ["/bass"]],
    ["as an object", {}]]
    .map(([name, v]) => [`an OSC address ${name}`, "osc", (r) => {
      reactOf(r, "value", (f) => f.osc === "/bass").osc = v;
      r.values.osc[0] = v;
    }]),
  ...[["__proto__", "__proto__"], ["without /", "kick"], ["of 65", "/" + "k".repeat(64)], ["as a number", 0], ["as a list", ["/kick"]]]
    .map(([name, v]) => [`a turn osc's address ${name}`, "osc", (r) => {
      reactOf(r, "osc", (f) => f.osc === "/snare").osc = v;
      r.values.osc[4] = v;
    }]),
  ["an OSC address not declared", "osc", (r) => { r.values.osc.splice(0, 1); }],
  ["an OSC address a turn osc uses, not declared", "osc", (r) => { r.values.osc.splice(4, 1); }],
  ["an OSC address only a screen effect uses, not declared", "osc", (r) => { r.values.osc.pop(); }],
  ["an OSC address declared, not used", "osc", (r) => { r.values.osc.push("/spare"); }],
  ["an OSC address declared twice", "osc", (r) => { r.values.osc.push("/bass"); }],
  ["an OSC address declared in another case", "osc", (r) => { r.values.osc[0] = "/Bass"; }],
  ["an OSC address used in another case", "osc", (r) => { reactOf(r, "value", (f) => f.osc === "/bass").osc = "/BASS"; }],
  ["an OSC address declared with a slash at the end", "osc", (r) => { r.values.osc[0] = "/bass/"; }],
  ["an OSC address declared as a slider", "osc", (r) => { r.values.sliders.push("/bass"); r.values.osc.splice(0, 1); }],
  ["a slider declared as an OSC address", "osc", (r) => { r.values.osc.push("size"); r.values.sliders = []; }],
  ["OSC addresses empty", "osc", (r) => { r.values.osc = []; }],
  ...[["as a string", "/bass"], ["null", null], ["as an object", { 0: "/bass" }], ["true", true]]
    .map(([name, v]) => [`OSC addresses ${name}`, "osc", (r) => { r.values.osc = v; }]),
  ["17 OSC addresses", "osc", (r) => {
    for (let i = 0; i < 10; i++) push(r, ["react", { turn: "value", osc: `/x${i}` }, ["draw", 0, 0]]);
    r.values.osc.push(...Array.from({ length: 10 }, (_, i) => `/x${i}`));
  }],
  ["OSC addresses with __proto__", "osc", (r) => text(JSON.stringify(r).replace('"values":{', '"values":{"__proto__":{"osc":["/bass"]},'))],
  ["a value of an address with __proto__", "osc", (r) => text(JSON.stringify(r).replace('{"turn":"value","osc":"/bass"}',
    '{"turn":"value","__proto__":{"osc":"/bass"}}'))],
  ["a turn osc with __proto__", "osc", (r) => text(JSON.stringify(r).replace('{"turn":"osc","osc":"/snare","note":60}',
    '{"turn":"osc","__proto__":{"osc":"/snare"},"note":60}'))],
  // in: and hit
  ["an OSC value's lo without hi", "osc", (r) => { delete reactOf(r, "value", (f) => f.osc === "/note").hi; }],
  ["an OSC value's hi without lo", "osc", (r) => { delete reactOf(r, "value", (f) => f.osc === "/note").lo; }],
  ["an OSC value's lo and hi the same", "osc", (r) => { reactOf(r, "value", (f) => f.osc === "/note").hi = 0; }],
  ["an OSC value's lo and hi the same, floats", "osc", (r) => Object.assign(reactOf(r, "value", (f) => f.osc === "/fader"), { lo: 0.5, hi: 0.5 })],
  ...fields("osc", "an OSC value's lo", (r) => [reactOf(r, "value", (f) => f.osc === "/note"), "lo"], [["as a string", "0"], ["null", null],
    ["true", true], ["as a list", [0]], ["NaN", NaN], ["Infinity", INF], ["-Infinity", { raw: "-1e999" }], ["as an object", {}]]),
  ...fields("osc", "an OSC value's hi", (r) => [reactOf(r, "value", (f) => f.osc === "/note"), "hi"], [["as a string", "127"], ["null", null],
    ["Infinity", INF], ["as a list", [127]]]),
  ...fields("osc", "an OSC value's hit", (r) => [reactOf(r, "value", (f) => f.osc === "/kick"), "hit"], [["false", false], ["as a string", "true"],
    ["1", 1], ["null", null], ["as a list", [true]], ["as an object", {}]]),
  ["an OSC value's hit with lo and hi", "osc", (r) => Object.assign(reactOf(r, "value", (f) => f.osc === "/kick"), { lo: 0, hi: 1 })],
  ["an OSC value's hit with lo", "osc", (r) => { reactOf(r, "value", (f) => f.osc === "/kick").lo = 0; }],
  ["an OSC value in: with hit", "osc", (r) => { reactOf(r, "value", (f) => f.osc === "/note").hit = true; }],
  ...[["slider", "size"], ["from", "mic"], ["key", "1"], ["beat", "mic"]]
    .map(([k, v]) => [`an OSC value with a ${k}`, "osc", (r) => { reactOf(r, "value", (f) => f.osc === "/bass")[k] = v; }]),
  ["a slider with an OSC address", "osc", (r) => { reactOf(r, "value", (f) => f.slider === "size").osc = "/bass"; }],
  ...[["slider", "size", "lo", 0, "hi", 1], ["slider", "size", "hit", true], ["slider", "size", "lo", 0], ["slider", "size", "hi", 1]]
    .map(([k, v, ...more]) => [`a ${k} value with ${more.filter((_, i) => i % 2 === 0).join(" and ")}`, "osc", (r) => {
      const f = reactOf(r, "value", (f) => f[k] === v);
      for (let i = 0; i < more.length; i += 2) f[more[i]] = more[i + 1];
    }]),
  ...[["what", "low"], ["band", 0], ["toggle", true], ["sound", "pop"], ["note", 60]]
    .map(([k, v]) => [`an OSC value with a ${k}`, "osc", (r) => { reactOf(r, "value", (f) => f.osc === "/bass")[k] = v; }]),
  // 0.6.0's MIDI (DESIGN.md section 19): cc:N and note:N of 0 to 127, note:* and pitch, @1 to @16 or none;
  // used and declared alike, its switches too; a pitch is a value, any key a hit, a value's toggle a hit
  ...[["__proto__", "__proto__"], ["constructor", "constructor"], ["cc:128", "cc:128"], ["cc:-1", "cc:-1"], ["cc:021", "cc:021"], ["cc:2.5", "cc:2.5"],
    ["cc:1e1", "cc:1e1"], ["cc:*", "cc:*"], ["cc:", "cc:"], ["cc", "cc"], ["CC:21", "CC:21"], ["cc: 21", "cc: 21"], ["'cc:21\\n'", "cc:21\n"], ["on channel 0", "cc:21@0"],
    ["on channel 17", "cc:21@17"], ["on channel 02", "cc:21@02"], ["on no channel", "cc:21@"], ["on two channels", "cc:21@1@2"], ["on any channel", "cc:21@*"],
    ["pitch:1", "pitch:1"], ["clock", "clock"], ["osc:1", "osc:1"], ["cc:٢١", "cc:٢١"], ["''", ""], ["as a number", 21], ["null", null], ["true", true], ["as a list", ["cc:21"]], ["as an object", {}]]
    .map(([name, v]) => [`a MIDI name ${name}`, "midi", (r) => {
      reactOf(r, "value", (f) => f.midi === "cc:21").midi = v;
      r.values.midi[0] = v;
    }]),
  ...[["of a pitch", "pitch"], ["__proto__", "__proto__"], ["cc:128", "cc:128"], ["as a list", ["note:36"]]]
    .map(([name, v]) => [`a turn midi's name ${name}`, "midi", (r) => {
      reactOf(r, "midi", (f) => f.midi === "note:*@10").midi = v;
      if (v === "pitch") r.values.midi.splice(5, 1); else r.values.midi[5] = v;
    }]),
  ["a MIDI name not declared", "midi", (r) => { r.values.midi.splice(0, 1); }],
  ["a MIDI name only a screen effect uses, not declared", "midi", (r) => { r.values.midi.pop(); }],
  ["a MIDI name declared, not used", "midi", (r) => { r.values.midi.push("cc:99"); }],
  ["a MIDI name declared twice", "midi", (r) => { r.values.midi.push("cc:21"); }],
  ["a MIDI name declared on a channel, used on any", "midi", (r) => { r.values.midi[0] = "cc:21@1"; }],
  ["a MIDI name declared as a slider", "midi", (r) => { r.values.sliders.push("pitch"); r.values.midi.splice(2, 1); }],
  ["a MIDI name declared as an OSC address", "midi", (r) => { r.values.osc = ["cc:21"]; r.values.midi.splice(0, 1); }],
  ["a MIDI clock declared", "midi", (r) => { r.tempo = { bpm: 120, midi: "clock" }; r.values.midi.push("clock"); }],
  ["MIDI names left out", "midi", (r) => { delete r.values.midi; }],
  ...[["empty", []], ["as a string", "cc:21"], ["null", null], ["as an object", { 0: "cc:21" }]].map(([name, v]) => [`MIDI names ${name}`, "midi", (r) => { r.values.midi = v; }]),
  ["33 MIDI names", "midi", (r) => {
    const more = Array.from({ length: 33 - r.values.midi.length }, (_, i) => `cc:${50 + i}`);
    more.forEach((midi) => push(r, ["react", { turn: "value", midi }, ["draw", 0, 0]]));
    r.values.midi.push(...more);
  }],
  ["a MIDI switch not declared", "midi", (r) => { r.values.toggles.pop(); }],
  ["a MIDI switch declared, not a switch", "midi", (r) => { r.values.toggles.push("note:36"); }],
  ["a MIDI switch declared as a bad name", "midi", (r) => { r.values.toggles[1] = "cc:410"; }],
  ["MIDI names with __proto__", "midi", (r) => text(JSON.stringify(r).replace('"values":{', '"values":{"__proto__":{"midi":["cc:21"]},'))],
  ["a value of a MIDI name with __proto__", "midi", (r) => text(JSON.stringify(r).replace('{"turn":"value","midi":"cc:21"}', '{"turn":"value","__proto__":{"midi":"cc:21"}}'))],
  ["a value of any key, no hit", "midi", (r) => { Object.assign(reactOf(r, "value", (f) => f.midi === "cc:21"), { midi: "note:*" }); r.values.midi.splice(0, 1); }],
  ["a value of a pitch, a hit", "midi", (r) => { reactOf(r, "value", (f) => f.midi === "pitch").hit = true; }],
  ["a MIDI value's switch, no hit", "midi", (r) => { delete reactOf(r, "value", (f) => f.midi === "note:40").hit; }],
  ...fields("midi", "a MIDI value's hit", (r) => [reactOf(r, "value", (f) => f.midi === "note:36"), "hit"], [["false", false], ["as a string", "true"], ["1", 1], ["null", null]]),
  ...[["slider", "size"], ["from", "mic"], ["key", "1"], ["beat", "mic"], ["osc", "/bass"], ["what", "low"], ["band", 0], ["lo", 0], ["hi", 1], ["sound", "pop"], ["note", 60], ["channel", 2], ["cc", 21]]
    .map(([k, v]) => [`a MIDI value with a ${k}`, "midi", (r) => { reactOf(r, "value", (f) => f.midi === "cc:21")[k] = v; }]),
  ["a MIDI value with lo and hi", "midi", (r) => Object.assign(reactOf(r, "value", (f) => f.midi === "cc:21"), { lo: 0, hi: 1 })],
  ["a turn midi without a name", "midi", (r) => { delete reactOf(r, "midi", (f) => f.midi === "note:*@10").midi; r.values.midi.splice(5, 1); }],
  ["a turn midi with a sound and a note", "midi", (r) => { reactOf(r, "midi", (f) => f.midi === "note:*@10").sound = "pop"; }],
  ...[["once", true], ["key", "1"], ["from", "mic"], ["slider", "size"], ["beat", "mic"], ["osc", "/bass"], ["hit", true], ["lo", 0], ["curve", [0, 1]], ["toggle", false], ["peak", 1]]
    .map(([k, v]) => [`a turn midi with a ${k}`, "midi", (r) => { reactOf(r, "midi", (f) => f.midi === "note:36")[k] = v; }]),
  ["a click with a MIDI name", "midi", (r) => { reactOf(r, "midi", (f) => f.midi === "note:36").turn = "click"; }],
  // turn "osc": osc, and a sound or a note, nothing else
  ["a turn osc without an address", "osc", (r) => { delete reactOf(r, "osc", (f) => f.osc === "/snare").osc; r.values.osc.splice(4, 1); }],
  ...[["toggle", true], ["once", true], ["key", "1"], ["from", "mic"], ["slider", "size"], ["beat", "mic"], ["what", "low"], ["band", 0],
    ["lo", 0], ["hi", 1], ["hit", true], ["peak", 1]]
    .map(([k, v]) => [`a turn osc with a ${k}`, "osc", (r) => { reactOf(r, "osc", (f) => f.osc === "/snare")[k] = v; }]),
  ["a turn osc with lo and hi", "osc", (r) => Object.assign(reactOf(r, "osc", (f) => f.osc === "/snare"), { lo: 0, hi: 1 })],
  ...fields("osc", "a turn osc's note", (r) => [reactOf(r, "osc", (f) => f.osc === "/snare"), "note"], [["128", 128], ["-1", -1], ["60.5", 60.5]]),
  ...fields("osc", "a turn osc's sound", (r) => [reactOf(r, "osc", (f) => f.osc === "/kick"), "sound"], [["boom", "boom"], ["''", ""], ["1", 1]]),
  ...[["click", {}], ["hover", {}], ["key", { key: "1" }], ["beat", { from: "mic" }]]
    .map(([turn, more]) => [`a ${turn} with an OSC address`, "osc", (r) => { push(r, ["react", { turn, ...more, osc: "/bass" }, ["draw", 0, 0]]); }]),
  ...[["OSC", "OSC"], ["Osc", "Osc"], ["osc ", "osc "], ["midi", "midi"]]
    .map(([name, turn]) => [`a turn ${name}`, "osc", (r) => { reactOf(r, "osc", (f) => f.osc === "/snare").turn = turn; }]),
  ["an OSC address on a word", "osc", (r) => { wordOf(r, "bounce").osc = "/bass"; }],
  ["hit on a word", "osc", (r) => { wordOf(r, "bounce").hit = true; }],
  // screen effects of OSC: a value's head, never a turn osc
  ["a screen effect of a turn osc", "osc", (r) => { r.screen.glitch = { turn: "osc", osc: "/kick" }; }],
  ["a screen effect's lo without hi", "osc", (r) => { delete r.screen.crt.hi; }],
  ["a screen effect's lo and hi the same", "osc", (r) => { r.screen.crt.hi = -1.5; }],
  ["a screen effect's hit with lo", "osc", (r) => { r.screen.glitch.lo = 0; }],
  ["a screen effect's hit false", "osc", (r) => { r.screen.glitch.hit = false; }],
  ["a screen effect of an address not declared", "osc", (r) => { r.screen.crt.osc = "/crt2"; }],
  ["a screen effect of an address without /", "osc", (r) => { r.screen.crt.osc = "crt"; r.values.osc[6] = "crt"; }],
  ["a screen effect of an OSC address and a slider", "osc", (r) => { r.screen.crt.slider = "size"; }],
  // 0.5.0's sends (DESIGN.md section 18): 1 to 16 lists, each an address and the heads of 0 to 8 values
  ...[["null", null], ["as a string", "/note"], ["as a number", 1], ["true", true], ["empty", []], ["as an object", { 0: ["/note"] }],
    ["of addresses", ["/note", "/at", "/step", "/cutoff"]]]
    .flatMap(([name, v]) => [["sends", ""], ["words", ", of no react"]].map(([base, more]) => [`sends ${name}${more}`, base, (r) => { r.sends = v; }])),
  ["no sends for a send", "sends", (r) => { unsent(r); }],
  ["17 sends", "sends", (r) => { while (r.sends.length < 17) r.sends.push(["/more"]); }],
  ["sends 30,000,000 long", "sends", (r) => { r.sends = sparse(30000000); }],
  ["a hole in sends", "sends", (r) => { r.sends.length += 1; }],
  ["sends with __proto__", "sends", (r) => text(JSON.stringify(r).replace('"sends":', '"__proto__":'))],
  ["sends of its prototype", "sends", (r) => Object.setPrototypeOf(unsent(r), { sends: [["/note"], ["/at"]] })],
  ["sends that keys do not show", "sends", (r) => Object.defineProperty(unsent(r), "sends", { value: [["/note"], ["/at"]], enumerable: false })],
  ...[["null", null], ["empty", []], ["a string", "/note"], ["an object", { 0: "/note" }], ["of 9 values", ["/note", ...Array(9).fill({ turn: "value", slider: "size" })]],
    ["of a value and no address", [{ turn: "value", slider: "size" }]], ["of its values first", [{ turn: "value", slider: "size" }, "/note"]],
    ["of two addresses", ["/note", "/note"]], ["in a list", [["/note"]]], ["with a hole", sparse(1)]]
    .map(([name, v]) => [`a send ${name}`, "sends", (r) => { r.sends[0] = v; }]),
  ["a hole in a send", "sends", (r) => { r.sends[0].length += 1; }],
  ...[["without /", "note"], ["/", "/"], ["of 65", "/" + "a".repeat(64)], ["with a space", "/no te"], ["with *", "/no*"], ["with ,", "/a,b"],
    ["with a new line", "/note\n"], ["with é", "/noté"], ["''", ""], ["__proto__", "__proto__"], ["as a number", 1], ["null", null], ["true", true],
    ["as an object", {}]]
    .map(([name, v]) => [`a send's address ${name}`, "sends", (r) => { r.sends[0][0] = v; }]),
  ...[["null", null], ["of 60", 60], ["of 0.5", 0.5], ["of a text", "piano"], ["of true", true], ["of nothing", {}], ["of a list", ["value"]],
    ["of a click", { turn: "click" }], ["of an address's turn", { turn: "osc", osc: "/kick" }], ["of a beat's turn", { turn: "beat", from: "mic" }],
    ["of a key's turn", { turn: "key", key: "c", toggle: true }], ["of __proto__", { turn: "__proto__" }], ["of no source", { turn: "value" }],
    ["of two sources", { turn: "value", slider: "size", from: "mic" }], ["of a source not there", { turn: "value", from: "keyboard" }],
    ["of a band not there", { turn: "value", from: "mic", band: 4 }], ["of an address with lo", { turn: "value", osc: "/fader", lo: 0 }],
    ["with its number", { turn: "value", slider: "size", at: 0.5 }], ["with a sound", { turn: "value", slider: "size", sound: "pop" }],
    ["with a send", { turn: "value", slider: "size", send: 0 }]]
    .map(([name, v]) => [`a send's value ${name}`, "sends", (r) => { r.sends[1][1] = v; }]),
  ["a send's value with __proto__", "sends", (r) => text(JSON.stringify(r).replace('{"turn":"value","from":"mouse_x"}',
    '{"turn":"value","__proto__":{"from":"mouse_x"}}'))],
  ["a slider only a send uses, not declared", "sends", (r) => { r.values.sliders.pop(); }],
  ["a switch only a send uses, not declared", "sends", (r) => { delete r.values.toggles; }],
  ["an OSC address only a send uses, not declared", "sends", (r) => { r.values.osc.pop(); }],
  ["bands only a send uses, not declared", "sends", (r) => { delete r.values.bands; }],
  ["the values of a send taken out", "sends", (r) => { r.sends.pop(); }],
  ["a send's address declared", "sends", (r) => { r.values.osc.push("/note"); }],
  // a react's send: the place of one of them, on any turn that happens
  ...fields("sends", "a react's send", (r) => [reactOf(r, "click"), "send"], [["as big as sends", 4], ["99", 99], ["-1", -1], ["0.5", 0.5],
    ["as a string", "0"], ["as an address", "/note"], ["null", null], ["true", true], ["in a list", [0]], ["Infinity", INF], ["1e20", 1e20]]),
  ["a react's send with no sends in the reel", "react", (r) => { reactOf(r, "click").send = 0; }],
  ["a value's send", "sends", (r) => { reactOf(r, "value").send = 0; }],
  // 0.5.0's curves (DESIGN.md section 18): 2 to 61 numbers from 0 to 1, on a value only, and on none of a send's
  ...fields("curves", "a curve", (r) => [reactOf(r, "value", (f) => f.slider === "size"), "curve"], [["empty", []], ["of 1", [1]],
    ["of 62", Array(62).fill(0.5)], ["past 1", [0, 1.001]], ["below 0", [-0.001, 1]], ["of a NaN", [0, NaN]], ["of a text", [0, "1"]],
    ["of a null", [null, 1]], ["of true", [true, 1]], ["in a list", [[0, 1]]], ["as an object", { 0: 0, 1: 1, length: 2 }], ["as a number", 1],
    ["as 0", 0], ["as a string", "01"], ["''", ""], ["true", true], ["false", false], ["null", null], ["30,000,000 long", sparse(30000000)]]),
  ["a curve to Infinity", "curves", (r) => raw(r, (x) => { reactOf(r, "value", (f) => f.slider === "size").curve[1] = x; }, "1e999")],
  ["a hole in a curve", "curves", (r) => { reactOf(r, "value", (f) => f.slider === "size").curve.length += 1; }],
  ["a curve of __proto__", "curves", (r) => text(JSON.stringify(r).replace('"curve":', '"__proto__":'))],
  ...[["click", {}], ["hover", {}], ["key", { key: "1", toggle: true }], ["beat", { from: "mic" }], ["osc", { osc: "/kick" }]]
    .map(([turn, more]) => [`a ${turn} with a curve`, "curves", (r) => { push(r, ["react", { turn, ...more, curve: [0, 1] }, ["draw", 0, 0]]); }]),
  ["a curve on a word", "curves", (r) => { wordOf(r, "pulse").curve = [0, 1]; }],
  ["a curve of no source", "curves", (r) => { push(r, ["react", { turn: "value", curve: [0, 1] }, ["draw", 0, 0]]); }],
  ...[["of 1", [1]], ["past 1", [0, 2]], ["as a number", 0.5]]
    .map(([name, v]) => [`a screen effect's curve ${name}`, "curves", (r) => { r.screen.glitch.curve = v; }]),
  ["a send's value with a curve", "sends", (r) => { r.sends[1][2].curve = [0, 0.5]; }],
  // where the sliders start (0.5.0): a number from 0 to 1 for each of them, and none without them
  ...fields("curves", "starts", (r) => [r.values, "starts"], [["of 1 for 2 sliders", [0.5]], ["of 3 for 2 sliders", [0.5, 0, 0]], ["empty", []],
    ["past 1", [0.5, 1.001]], ["below 0", [-0.001, 0]], ["of a NaN", [NaN, 0]], ["of a text", ["0.5", 0]], ["of a null", [0.5, null]],
    ["of true", [true, 0]], ["in a list", [[0.5, 0]]], ["as an object", { 0: 0.5, 1: 0, length: 2 }], ["as a number", 0.5], ["as a string", "00"],
    ["null", null], ["true", true], ["30,000,000 long", sparse(30000000)]]),
  ["starts to Infinity", "curves", (r) => raw(r, (x) => { r.values.starts[0] = x; }, "1e999")],
  ["a hole in the starts", "curves", (r) => { r.values.starts.length = 1; r.values.starts.length = 2; }],
  ["starts of a slider gone", "curves", (r) => { r.values.sliders.pop(); }],
  ...[["empty", []], ["of 1", [0.5]]].map(([name, v]) => [`starts ${name} without sliders`, "words", (r) => { r.values = { starts: v }; }]),
  ["starts instead of sliders", "react", (r) => { push(r, ["react", { turn: "value", slider: "size" }, ["draw", 0, 0]]); (r.values ||= {}).starts = [0.5]; }],
  ["a word's send", "sends", (r) => { wordOf(r, "bounce").send = 0; }],
  ["a screen effect's send", "sends", (r) => { r.screen = { crt: { turn: "value", slider: "size", send: 0 } }; }],
  // laters
  ...[["0", 0], ["-1", -1], ["as a string", "1"], ["NaN", NaN], ["null", null]]
    .map(([name, v]) => [`later ${name}`, "react", (r) => { node(r, "later")[1] = v; }]),
  ["later Infinity", "react", (r) => raw(r, (x) => { node(r, "later")[1] = x; }, "1e999")],
  ["a later of 2", "react", (r) => { node(r, "later").splice(1, 1); }],
  ["a later of 4", "react", (r) => { node(r, "later").push(1); }],
  // frames nodes
  ...[["out of range", 4], ["-1", -1], ["0.5", 0.5], ["as a string", "0"], ["1e20", 1e20], ["null", null]]
    .map(([name, v]) => [`a frames index ${name}`, "frames", (r) => { framesOf(r, (n) => n.length === 5)[1] = v; }]),
  ...[["every 0", 2, 0], ["every -1", 2, -1], ["every as a string", 2, "2"], ["delay -1", 3, -1], ["delay as a string", 3, "0"],
    ["every null", 2, null]].map(([name, i, v]) => [`a frames node's ${name}`, "frames", (r) => { framesOf(r, (n) => n.length === 5)[i] = v; }]),
  ["a frames node's delay Infinity", "frames", (r) => raw(r, (x) => { framesOf(r, (n) => n.length === 5)[3] = x; }, "1e999")],
  ["a frames node of 4", "frames", (r) => { framesOf(r, (n) => n.length === 5).pop(); }],
  ["a frames node of 7", "frames", (r) => { framesOf(r, (n) => n.length === 6).push(["draw", 0, 0]); }],
  ["a frames node without a child for holes", "frames", (r) => { framesOf(r, (n) => n.length === 6).pop(); }],
  ["a frames node with a child and no holes", "frames", (r) => { framesOf(r, (n) => n.length === 5 && n[1] === 0).push(["draw", 0, 0]); }],
  ["a frames node's room -1 wide", "frames", (r) => { framesOf(r, (n) => n.length === 5)[4] = [0, 0, -1, 1]; }],
  ["a frames node's room as an object", "frames", (r) => { framesOf(r, (n) => n.length === 5)[4] = {}; }],
  ["a frames part with itself in it", "frames", (r) => { r.frames[0][0].push(["frames", 0, 1, 0, ROOM]); }],
  ["a frames part with a later one in it", "frames", (r) => { r.frames[0][0].push(["frames", 1, 1, 0, ROOM, ["draw", 0, 0]]); }],
  ["two frames parts in each other", "frames", (r) => {
    r.frames[0][0].push(["frames", 3, 1, 0, ROOM]);
    r.frames[3][0].push(["frames", 0, 1, 0, ROOM]);
  }],
  ["a frames part using the shared part it is in", "frames", (r) => { r.frames[3][0].push(["use", 1]); }],
  ["a frames part before the one a shared part uses, using that shared part", "frames", (r) => { r.frames[0][0].push(["use", 1]); }],
  ["a shared part's frames using a shared part after it", "frames", (r) => {
    r.shared.push(["draw", 0, 0]);
    r.frames[3][0].push(["use", 2]);
  }],
  // holes: in a frame only, never in a frames node's child
  ["a hole in the scene", "frames", (r) => push(r, ["hole"])],
  ["a hole as the scene", "frames", (r) => { r.scene = ["hole"]; }],
  ["a hole in a shared part", "frames", (r) => { r.shared.push(["hole"]); }],
  ["a hole in a used shared part", "frames", (r) => { r.shared[0][1].push(["hole"]); }],
  ["a hole as a frames node's child", "frames", (r) => { framesOf(r, (n) => n.length === 6)[5] = ["hole"]; }],
  ["a hole in a frames node's child in a frame", "frames", (r) => { r.frames[2][0].push(["frames", 1, 1, 0, ROOM, ["move", 0, 0, ["hole"]]]); }],
  ["a hole in a react in the scene", "frames", (r) => push(r, ["react", { turn: "click" }, ["hole"]])],
  ["a hole in a window in the scene", "frames", (r) => push(r, ["look", { effects: [["clip", ["hole"]]], region: ROOM }, ["draw", 0, 0]])],
  ["a hole of 2", "frames", (r) => { r.frames[1][0][0][3] = ["hole", 0]; }],
  ["a hole as a string", "frames", (r) => { r.frames[1][0][0][3] = "hole"; }],
  // bombs: refused, soon
  ["frames in frames, doubling 20 times", "frames", (r) => {
    r.frames.push([[["hole"], ["hole"]]]);
    r.scene = ["draw", 0, 0];
    for (let i = 0; i < 20; i++) r.scene = ["frames", 4, 1, 0, ROOM, r.scene];
  }],
  ["frames through shared parts, doubling 20 times", "frames", (r) => {
    r.frames.push([[["hole"], ["hole"]]]);
    r.shared = [["draw", 0, 0]];
    for (let k = 1; k <= 20; k++) r.shared.push(["frames", 4, 1, 0, ROOM, ["use", k - 1]]);
    r.scene = ["use", 20];
  }],
  ["frames parts in frames parts, doubling 20 times", "template", (r) => {
    for (let k = 2; k < 22; k++) r.frames.push([[["frames", k - 1, 1, 0, ROOM], ["frames", k - 1, 1, 0, ROOM]]]);
    r.scene = ["frames", 21, 1, 0, ROOM];
  }],
  ["a heavy path drawn by 2,000 holes in 2,000 frames nodes", "template", (r) => {
    r.shapes.push(["path", [0, 0, 0].concat(Array(9997).fill(4)), "nonzero"]);
    r.frames.push([Array(2000).fill(["hole"])]);
    r.scene = ["group", Array(2000).fill(["frames", 2, 1, 0, ROOM, ["draw", 4, 0]])];
  }],
  // 0.5.0's items and tracks (DESIGN.md section 18). The tracks table (12 and 13 are 3 numbers, 15 is one no item uses)
  ...fields("items", "tracks", (r) => [r, "tracks"], [["left out", undefined], ["empty", []], ["null", null], ["as a string", "1! "],
    ["as an object", { 0: "1!" }], ["a list too long to look at", sparse(4294967295)]]),
  ...fields("items", "a track", (r) => [r.tracks, 15], [["''", ""], ["of no numbers", "1"], ["as a number", 1], ["null", null], ["as a list", [1, 2]],
    ["of way 6", "6!"], ["of way 9", "9!"], ["of way a", "a!"], ["with \"", "1!\""], ["with <", "1<"], ["with >", "1>!"], ["with \\", "1\\"],
    ["with DEL", "1\u007f"], ["with a new line", "1!\n"], ["with a new line first", "\n1!"], ["with a tab", "1!\t"], ["with é", "1é"], ["with 😀", "1😀"],
    ["with \u0000", "1\u0000"], ["cut short", "1~"], ["cut short after a number", "1!Q"], ["cut short after a space", "1! "],
    ["cut short in its times", "1! Q"], ["with two spaces", "1!  #"], ["with a space first", "1 !"], ["with a space first and times", "1 $"],
    ["with a space first and no times", "1 !#"],
    ["of only a space", "1 "], ["up to 2^31", "0" + letters(4294967296)], ["down to -2^31 - 1", "0" + letters(4294967297)],
    ["past 2^31 by its differences", "1" + letters(4294967294) + "$"], ["past 2^31 by differences of differences", "2!" + letters(2e9) + " %"],
    ["past -2^31 by its times", "1" + letters(1999999999) + " $"], ["of a number of 1,000 letters", "1" + "~".repeat(1000) + "!"],
    ["of 1,000 letters that add nothing", "1" + "Q".repeat(1000) + "!"], ["8,000,001 long", "1! " + letters(8000000)],
    ["a billion long", "1! " + letters(1e9)], ["2^60 long", "1! " + letters(2 ** 60)], ["past counting long", "1! " + "~".repeat(1000) + "!"]]),
  // [k], where a number may be one: of a track there is
  ...[["of two", [0, 1]], ["of none", []], ["-1", [-1]], ["0.5", [0.5]], ["as a string", ["0"]], ["out of range", [16]], ["null", [null]], ["in a list", [[0]]],
    ["as an object", { 0: 0 }], ["as an object with a length", { 0: 0, length: 1 }], ["as a string itself", "0"], ["1e20", [1e20]], ["true", [true]]]
    .flatMap(([name, v]) => [[`a track ${name} in a move`, (r) => [r.frames[0].items[2][2], 1]], [`a track ${name} in a circle`, (r) => [r.shapes[2], 1]],
      [`a track ${name} in a path`, (r) => [r.shapes[5][1], 1]], [`a track ${name} in a colour`, (r) => [r.colors[5], 0]],
      [`a track ${name} in a matrix`, (r) => [node(r, "place", (n) => n[2][0] === "group")[1], 0]]]
      .map(([what, get]) => [what, "items", (r) => { const [o, key] = get(r); o[key] = v; }])),
  // where a track may not be
  ...[["in the view", (r) => [r.view, 0]], ["in the background", (r) => [r.background, 3]], ["as grain", (r) => [r, "grain"]], ["as fps", (r) => [r, "fps"]],
    ["in a strength", (r) => [r.screen = {}, "crt"]], ["in a volume", (r) => [r.song = { id: ID, src: "/song/" + ID }, "volume"]],
    ["in a word's every", (r) => [wordOf(r, "spin"), "every"]], ["in a word's to", (r) => [wordOf(r, "pulse"), "to"]], ["as a word's colour", (r) => [wordOf(r, "shift_color"), "from"]],
    ["in a word's room", (r) => [node(r, "word")[3], 0]], ["as a word's room", (r) => [node(r, "word"), 3]], ["in a react", (r) => [reactOf(r, "click"), "note"], "sound"],
    ["in a later", (r) => [node(r, "later"), 1]], ["in a frames node's part", (r) => [framesOf(r), 1]], ["in a frames node's every", (r) => [framesOf(r), 2]],
    ["in a frames node's delay", (r) => [framesOf(r), 3]], ["in a frames node's room", (r) => [framesOf(r)[4], 0]], ["as a shape", (r) => [r.frames[0].items[0][2], 1]],
    ["as a look", (r) => [r.frames[0].items[0][2], 2]], ["as a shared part", (r) => [node(r, "use"), 1]], ["as a fill", (r) => [r.looks[0], "fill"]],
    ["as a fill gradient", (r) => [r.looks[7], "fill_gradient"]], ["as a gradient's colour", (r) => [r.gradients[1][5], 1]], ["as a gradient's colours", (r) => [r.gradients[1], 5]],
    ["as a glow's colour", (r) => [r.frames[0].items[6][2][1].effects[1], 2]], ["as a sheet's gradient", (r) => [r.frames[0].items[6][2][1].sheet, 0]],
    ["as a sheet", (r) => [r.frames[0].items[6][2][1], "sheet"]], ["as a region", (r) => [r.frames[0].items[6][2][1], "region"]], ["as a font", (r) => [r.shapes[6], 3]],
    ["as a text's words", (r) => [r.shapes[6], 1]], ["as a path command", (r) => [r.shapes[5][1], 0]], ["as an origin", (r) => [r.shapes[6], 4]], ["as a matrix", (r) => [node(r, "place"), 1]],
    ["as a colour", (r) => [r.colors, 5]], ["as a node", (r) => [r.frames[0].items[0], 2]], ["as an item's first frame", (r) => [r.frames[0].items[0], 0]],
    ["as an item's last frame", (r) => [r.frames[0].items[0], 1]], ["as n", (r) => [r.frames[0], "n"]], ["as an item", (r) => [r.frames[0].items, 0]],
    ["in the scene", (r) => { const n = ["move", 0, 0, ["draw", 0, 0]]; push(r, n); return [n, 1]; }],
    ["in a whole frame", (r) => { const n = ["move", 0, 0, ["draw", 0, 0]]; r.frames[1][0].push(n); return [n, 1]; }],
    ["in a frames node's child in the scene", (r) => { const n = ["move", 0, 0, ["draw", 0, 0]]; push(r, ["frames", 3, 4, 0, ROOM, n]); return [n, 1]; }]]
    .flatMap(([what, get, out]) => [0, 11, 15].map((k) => [`track ${k} ${what}`, "items", (r) => {
      const [o, key] = get(r);
      if (out) delete o[out];
      o[key] = [k];
    }])),
  ...[["a shape", ["draw", 2, 0]], ["a look", ["draw", 0, 4]], ["a look of its width", ["draw", 0, 6]], ["a look of its gradient's colours", ["draw", 0, 8]], ["a shared part", ["use", 1]],
    ["a shared part that uses one", ["use", 2]], ["a sheet's gradient", ["look", { sheet: [1, 0, 0, 1, 1], region: ROOM }, ["draw", 0, 0]]],
    ["a glow's colour", ["look", { effects: [["glow", 1, 5]], region: ROOM }, ["draw", 0, 0]]], ["a window's shape", ["look", { effects: [["clip", ["draw", 2, 0]]], region: ROOM }, ["draw", 0, 0]]],
    ["a colour of shift_color", ["word", { is: "shift_color", every: 1, from: 5, to: 0 }, ["draw", 0, 0], ROOM]],
    ["one of shift_color's more", ["word", { is: "shift_color", every: 1, from: 0, to: 1, more: [5] }, ["draw", 0, 0], ROOM]]]
    .flatMap(([what, n]) => [[`${what} with tracks in the scene`, "items", (r) => push(r, n)], [`${what} with tracks in a whole frame`, "items", (r) => { r.frames[1][1].push(n); }]]),
  ["a colour of shift_color with tracks in an item", "items", (r) => { wordOf(r, "shift_color").to = 5; }],
  // lengths: a track as long as the item it is in, all in one entry alike
  ...[["a 3 long track in an item of 4", (r) => { r.frames[0].items[8][2][2][1] = [12]; }], ["a 4 long track in an item of 3", (r) => { r.frames[0].items[2][2][1] = [0]; }],
    ["a 1 long track in an item of 4", (r) => { r.frames[0].items[8][2][2][1] = [15]; }], ["an item one frame shorter than its tracks", (r) => { r.frames[0].items[0][1] = 2; }],
    ["an item one frame longer than its tracks", (r) => { r.frames[0].items[2][0] = 0; }], ["tracks of two lengths in a shape", (r) => { r.shapes[3][2] = [13]; }],
    ["tracks of two lengths in a colour", (r) => { r.colors[5][3] = [12]; }], ["a gradient's colours of another length", (r) => { r.gradients[1][1] = [12]; r.gradients[1][2] = [12]; r.gradients[1][3] = [12]; }],
    ["a look's width of another length than its colours", (r) => { r.looks[5].width = [13]; }], ["a shared part's two lengths", (r) => { r.shared[1][1] = [12]; }],
    ["a shared part of another length", (r) => { r.shared[3][1] = 2; }], ["a shape of another length than its look", (r) => { r.frames[0].items[1][2] = ["draw", 7, 5]; }],
    ["a window of another length", (r) => { r.frames[0].items[7][2][1].effects[1][1] = ["draw", 7, 0]; }], ["a region of another length", (r) => { r.frames[0].items[7][2][1].region[1] = [12]; }],
    ["a frames node's child of another length", (r) => { r.frames[4].items[0][2][5][1] = [12]; }]]
    .map(([name, make]) => [name, "items", make]),
  // numbers out of range, by their least and their most
  ...[["a radius of 0", (r) => [r.shapes[2], 1], [4]], ["a radius below 0", (r) => [r.shapes[2], 1], [1]], ["a width of 0", (r) => [r.shapes[4], 3], [11]], ["a height below 0", (r) => [r.shapes[4], 4], [8]],
    ["a text 0 big", (r) => [r.shapes[6], 2], [11]], ["a weight of 0 at last", (r) => [r.shapes[9], 7], [18]], ["a weight over 1000", (r) => [r.shapes[9], 7], [19]], ["a weight below 0", (r) => [r.shapes[9], 7], [8]], ["a line 0 wide", (r) => [r.looks[5], "width"], [4]], ["a line below 0", (r) => [r.looks[5], "width"], [8]],
    ["an alpha of 2", (r) => [r.colors[5], 3], [7]], ["an alpha below 0", (r) => [r.colors[5], 3], [1]], ["red 256 and more", (r) => [r.colors[5], 0], [16]], ["red -1", (r) => [r.colors[5], 0], [17]],
    ["red in thousandths", (r) => [r.colors[5], 0], [0]], ["a look node's alpha at 0", (r) => [r.frames[0].items[6][2][1], "alpha"], [4]],
    ["a look node's alpha at 1", (r) => [r.frames[0].items[6][2][1], "alpha"], [5]], ["a glow below 0", (r) => [r.frames[0].items[6][2][1].effects[0], 1], [1]],
    ["a blur below 0", (r) => [r.frames[0].items[7][2][1].effects[0], 1], [8]], ["a shadow's blur below 0", (r) => [r.frames[0].items[6][2][1].effects[2], 3], [1]],
    ["a radial gradient's radius below 0", (r) => [r.gradients[2], 3], [1]], ["a sheet 0 wide", (r) => [r.frames[0].items[6][2][1].sheet, 3], [4]], ["a region 0 high", (r) => [r.frames[0].items[6][2][1].region, 3], [11]]]
    .map(([name, get, k]) => [`${name} by its track`, "items", (r) => {
      r.tracks.push(track([255, 256, 0, 1], 1), track([1, 0, -1, 3], 1), track([3, 2, 1, 0], 1), track([1000, 999, 1000.001, 1])); // 16 to 19
      const [o, key] = get(r);
      o[key] = k;
    }]),
  // a part of items
  ...fields("items", "a frames part's n", (r) => [r.frames[2], "n"], [["0", 0], ["-1", -1], ["1.5", 1.5], ["3,601", 3601], ["as a string", "3"], ["null", null], ["left out", undefined],
    ["Infinity", INF], ["2^32", 2 ** 32], ["as a list", [3]], ["true", true]]),
  ...fields("items", "a frames part's items", (r) => [r.frames[0], "items"], [["left out", undefined], ["null", null], ["as an object", { 0: [0, 3, ["draw", 0, 0]] }], ["as a number", 1], ["as a string", "items"],
    ["with a hole", sparse(3)], ["2^32 - 1 long", sparse(4294967295)], ["with null", [null]], ["with an object", [{ 0: 0, 1: 3, 2: ["draw", 0, 0], length: 3 }]], ["of nodes", [["draw", 0, 0]]]]),
  ...fields("items", "between", (r) => [r.frames[5], "between"], [["false", false], ["1", 1], ["null", null], ["as a string", "true"], ["0", 0]]),
  ["a frames part with an unknown field", "items", (r) => { r.frames[0].every = 1; }],
  ["a frames part with __proto__", "items", (r) => text(JSON.stringify(r).replace('{"n":3,"items":[]}', '{"n":3,"items":[],"__proto__":{"between":true}}'))],
  ["a frames part with items by inheritance", "items", (r) => { r.frames[2] = Object.assign(Object.create({ items: [] }), { n: 3 }); }],
  ["a list with an n", "items", (r) => { r.frames[1] = Object.assign(Array(3601).fill([]), { n: 1 }); }],
  ["an empty list with an n", "items", (r) => { r.frames[1] = Object.assign([], { n: 3 }); }],
  ["between on a list", "items", (r) => { r.frames[1] = { ...r.frames[1], between: true }; }],
  ...[["of 2", (i) => { i.pop(); }], ["of 4", (i) => { i.push(1); }], ["that starts at -1", (i) => { i[0] = -1; }], ["that starts at 0.5", (i) => { i[0] = 0.5; }], ["that starts at '0'", (i) => { i[0] = "0"; }],
    ["that starts at null", (i) => { i[0] = null; }], ["that ends before it starts", (i) => { i[0] = 3, i[1] = 2; }], ["that ends at n", (i) => { i[1] = 4; }], ["that ends at 1.5", (i) => { i[1] = 1.5; }],
    ["that ends at 2^32", (i) => { i[1] = 2 ** 32; }], ["that ends at '3'", (i) => { i[1] = "3"; }], ["of no node", (i) => { i[2] = null; }], ["of a list of nodes", (i) => { i[2] = [["draw", 0, 0]]; }],
    ["of nothing", (i) => { i[2] = ["group", []]; }]].map(([name, make]) => [`an item ${name}`, "items", (r) => { make(r.frames[0].items[4]); }]),
  // as in whole frames: a hole's child, itself in itself, a shift look
  ["a frames node without a child for its items' holes", "items", (r) => { r.frames[4].items[0][2].pop(); }],
  ["a frames node with a child and no holes in its items", "items", (r) => push(r, ["frames", 0, 2, 0, ROOM, ["draw", 0, 0]])],
  ["items with their own part in them", "items", (r) => { r.frames[0].items.push([0, 0, ["frames", 0, 1, 0, ROOM]]); }],
  ["items with a later part in them", "items", (r) => { r.frames[0].items.push([0, 0, ["frames", 2, 1, 0, ROOM]]); }],
  ["a shift look in an item outside shift_color", "items", (r) => { r.frames[0].items.push([0, 0, ["draw", 0, 3]]); }],
  ["a hole in a shared part of tracks", "items", (r) => { r.shared[1][3][1].push(["hole"]); }],
  // bombs
  ["a photo's number by a track", "items", (r) => { first(r.shapes, (s) => s[0] === "image", "photo")[1] = [9]; }],
  ["a photo's turn by a track", "items", (r) => { r.images[0].turn = [9]; }],
  ["own colours by a track", "items", (r) => { first(r.looks, (l) => l.own, "own look").own = [9]; }],
  ["own colours and a shift", "items", (r) => { first(r.looks, (l) => l.own, "own look").fill_shift = true; }],
  ["7,201 frames in all, by items", "items", (r) => { r.frames.push({ n: 3600, items: [] }, { n: 3580, items: [] }); }],
  ["200 items of 100,000 nodes in every frame", "items", (r) => {
    r.shared.push(["group", Array(99999).fill(["draw", 0, 0])]);
    r.frames.push({ n: 3600, items: Array(200).fill([0, 3599, ["use", 4]]) });
  }],
  ["frames parts of items in each other, doubling 20 times", "items", (r) => {
    for (let k = 6; k < 26; k++) r.frames.push({ n: 1, items: [[0, 0, ["frames", k - 1, 1, 0, ROOM]], [0, 0, ["frames", k - 1, 1, 0, ROOM]]] });
    push(r, ["frames", 25, 1, 0, ROOM]);
  }]
];
result.moving = attack(MOVING_ATTACKS, moving);

// (d) the limits, just inside and just over, counted as canvas.rb counts

const tiny = (scene, shared = []) => ({
  asobi: "canvas", v: 1, view: [0, 0, 10, 10], background: [255, 255, 255, 1], fps: 60, colors: [[0, 0, 0, 1]],
  gradients: [], looks: [{ fill: 0 }], shapes: [["circle", 1]], fonts: [], shared, scene, code: null, error: null
});
const moves = (depth) => {
  let n = ["draw", 0, 0];
  for (let i = 1; i < depth; i++) n = ["move", 0, 0, n];
  return n;
};
const windows = (depth) => { // a look on each level, its window one level under it
  let n = ["draw", 0, 0];
  for (let i = 1; i < depth; i++) n = ["look", { effects: [["clip", n]], region: [0, 0, 1, 1] }, ["draw", 0, 0]];
  return n;
};
// A path of n numbers drawn 2 ** k times through uses (and more nodes after it).
const doubled = (n, k, more = []) => {
  const r = tiny(null, [["draw", 1, 0]]);
  r.shapes.push(["path", [0, 0, 0].concat(Array(n - 3).fill(4)), "nonzero"], ["text", "x", 1, 0, "center", 0, 0]);
  r.fonts = [["serif"]];
  for (let i = 1; i <= k; i++) r.shared.push(["group", [["use", i - 1], ["use", i - 1]]]);
  r.scene = more.length ? ["group", [["use", k]].concat(more)] : ["use", k];
  return r;
};
const unused = (r) => { // the scene as a part no one uses (each part is counted by itself), a circle as the scene
  r.shared.push(r.scene);
  r.scene = ["draw", 0, 0];
  return r;
};
const words = (text, names = ["serif"]) => Object.assign(tiny(["draw", 1, 0]), {
  shapes: [["circle", 1], ["text", text, 1, 0, "center", 0, 0]], fonts: [names]
});
const uses = (count, draws) => tiny(["group", Array(count).fill(["use", 0]).concat(Array(draws).fill(["draw", 0, 0]))], [["draw", 0, 0]]);
const widen = (r) => {
  r.scene[1].push(["draw", 0, 0]);
  return r;
};
const pictured = (count, src = "/image/" + ID, code = null) => Object.assign(tiny(["draw", 1, 1]), { // so many photos, the last one drawn
  code, images: Array.from({ length: count }, () => ({ id: ID, src })), shapes: [["circle", 1], ["image", count - 1, 1, 1]], looks: [{ fill: 0 }, { own: true }]
});
result.edges = {
  "asobi's 200,000 nodes": answer(good("nodes-200000.json")),
  "asobi's 200,000 nodes and 1": answer(widen(good("nodes-200000.json"))),
  "asobi's 1,000 deep": answer(good("depth-1000.json")),
  "asobi's 1,000 deep and 1": answer(Object.assign(good("depth-1000.json"), { scene: ["move", 1, 1, good("depth-1000.json").scene] })),
  "200,000 nodes with uses": answer(uses(99999, 1)),
  "200,001 nodes with uses": answer(uses(99999, 2)),
  "a part of 200,000 nodes": answer(tiny(["draw", 0, 0], [["group", Array(199999).fill(["draw", 0, 0])]])),
  "a part of 200,001 nodes": answer(tiny(["draw", 0, 0], [["group", Array(200000).fill(["draw", 0, 0])]])),
  "1,000 deep": answer(tiny(moves(1000))),
  "1,001 deep": answer(tiny(moves(1001))),
  "a part 999 deep, used": answer(tiny(["use", 0], [moves(999)])),
  "a part 1,000 deep, used": answer(tiny(["use", 0], [moves(1000)])),
  "windows 1,000 deep": answer(tiny(windows(1000))),
  "windows 1,001 deep": answer(tiny(windows(1001))),
  "20,000,000 to draw": answer(doubled(78125, 8)),
  "20,000,001 to draw": answer(doubled(78125, 8, [["draw", 2, 0]])),
  "an unused part drawing 20,000,000": answer(unused(doubled(78125, 8))),
  "an unused part drawing 20,000,001": answer(unused(doubled(78125, 8, [["draw", 2, 0]]))),
  "a heavy path in 1,024 copies": answer(doubled(10000, 10)),
  "a heavy path in 2,048 copies": answer(doubled(10000, 11)),
  "a text of 10,000": answer(words("😀".repeat(5000))),
  "a text of 10,001": answer(words("😀".repeat(5000) + "x")),
  "a font name of 100": answer(words("x", ["𝒜".repeat(50)])),
  "a font name of 101": answer(words("x", ["𝒜".repeat(50) + "a"])),
  "32 names in a font": answer(words("x", Array.from({ length: 32 }, (_, i) => "f" + i))),
  "33 names in a font": answer(words("x", Array.from({ length: 33 }, (_, i) => "f" + i))),
  "20,000,000 characters": answer(Object.assign(tiny(["draw", 0, 0]), { code: "x".repeat(Check.MAX_CHARS - 1000) })),
  "a song of 20 MB inside": answer(Object.assign(tiny(["draw", 0, 0]), {
    code: "x".repeat(Check.MAX_CHARS - 1000),
    song: { id: ID, src: "data:audio/mpeg;base64," + "A".repeat(27962028) }
  })),
  "4 photos of 10 MB inside": answer(pictured(4, "data:image/svg+xml;base64," + "A".repeat(13981013) + "===".slice(1), "x".repeat(Check.MAX_CHARS - 1000))),
  "a photo of 14,000,000 characters": answer(pictured(1, "data:image/png;base64,".padEnd(14000000, "A"))),
  "a photo of 14,000,001 characters": answer(pictured(1, "data:image/png;base64,".padEnd(14000001, "A"))),
  "16 photos": answer(pictured(16)),
  "17 photos": answer(pictured(17))
};

// The moving reels' limits: frames, and frames counted by their biggest
// frame (its holes drawing the child), at each use.
const framed = (frames, scene, shared = []) => Object.assign(tiny(scene, shared), { frames });
const dots = (n) => Array(n).fill(["draw", 0, 0]);
const holes = (n) => Array(n).fill(["hole"]);
const wrap = (n, times) => {
  for (let i = 0; i < times; i++) n = ["move", 0, 0, n];
  return n;
};
const nested = (depth) => { // words, reacts and laters, each one level over the next
  let n = ["draw", 0, 0];
  for (let i = 1; i < depth; i++) n = [["later", 1, n], ["react", { turn: "click" }, n], ["word", { is: "spin", every: 1 }, n, ROOM]][i % 3];
  return n;
};
const heavy = (more) => { // a path of 10,000 numbers in 1,000 draws and drawn by 1,000 holes
  const r = framed([[holes(1000).concat(Array(1000).fill(["draw", 1, 0]), more)]], ["frames", 0, 1, 0, ROOM, ["draw", 1, 0]]);
  r.shapes.push(["path", [0, 0, 0].concat(Array(9997).fill(4)), "nonzero"], ["text", "x", 1, 0, "center", 0, 0]);
  r.fonts = [["serif"]];
  return r;
};
const banded = (bands) => Object.assign(tiny(["react", { turn: "value", from: "mic", band: bands - 1 }, ["draw", 0, 0]]), { values: { bands } });
Object.assign(result.edges, {
  "a frames part of 3,600": answer(framed([Array(3600).fill([])], ["frames", 0, 60, 0, ROOM])),
  "a frames part of 3,601": answer(framed([Array(3601).fill([])], ["frames", 0, 60, 0, ROOM])),
  "7,200 frames in all": answer(framed([Array(3600).fill([]), Array(3600).fill([])], ["frames", 0, 60, 0, ROOM])),
  "7,201 frames in all": answer(framed([Array(3600).fill([]), Array(3600).fill([]), [[]]], ["frames", 0, 60, 0, ROOM])),
  "200,000 nodes by the biggest frame": answer(framed([[[], [["group", dots(199998)]]]], ["frames", 0, 1, 0, ROOM])),
  "200,001 nodes by the biggest frame": answer(framed([[[], [["group", dots(199999)]]]], ["frames", 0, 1, 0, ROOM])),
  "200,000 nodes with holes": answer(framed([[holes(199).concat(dots(800))]], ["frames", 0, 1, 0, ROOM, ["group", dots(999)]])),
  "200,001 nodes with holes": answer(framed([[holes(199).concat(dots(801))]], ["frames", 0, 1, 0, ROOM, ["group", dots(999)]])),
  "199,999 nodes in frames used twice": answer(framed([[dots(99998)]], ["group", [["frames", 0, 1, 0, ROOM], ["frames", 0, 1, 0, ROOM]]])),
  "200,001 nodes in frames used twice": answer(framed([[dots(99999)]], ["group", [["frames", 0, 1, 0, ROOM], ["frames", 0, 1, 0, ROOM]]])),
  "an unused frame of 200,000 nodes": answer(framed([[[["group", dots(199999)]]]], ["draw", 0, 0])),
  "an unused frame of 200,001 nodes": answer(framed([[[["group", dots(200000)]]]], ["draw", 0, 0])),
  "frames 1,000 deep": answer(framed([[[moves(500)]]], wrap(["frames", 0, 1, 0, ROOM], 499))),
  "frames 1,001 deep": answer(framed([[[moves(501)]]], wrap(["frames", 0, 1, 0, ROOM], 499))),
  "an unused frame 1,001 deep": answer(framed([[[moves(1001)]]], ["draw", 0, 0])),
  "a hole's child 1,000 deep": answer(framed([[[wrap(["hole"], 299)]]], wrap(["frames", 0, 1, 0, ROOM, moves(200)], 499))),
  "a hole's child 1,001 deep": answer(framed([[[wrap(["hole"], 299)]]], wrap(["frames", 0, 1, 0, ROOM, moves(201)], 499))),
  "words, reacts and laters 1,000 deep": answer(tiny(nested(1000))),
  "words, reacts and laters 1,001 deep": answer(tiny(nested(1001))),
  "200,000 nodes with laters": answer(tiny(["group", Array(99999).fill(["later", 1, ["draw", 0, 0]]).concat(dots(1))])),
  "200,001 nodes with laters": answer(tiny(["group", Array(99999).fill(["later", 1, ["draw", 0, 0]]).concat(dots(2))])),
  "20,000,000 to draw with holes": answer(heavy([])),
  "20,000,001 to draw with holes": answer(heavy([["draw", 2, 0]])),
  "64 bands": answer(banded(64)),
  "65 bands": answer(banded(65))
});

// 0.5.0's: numbers in tracks, and each frame counted by the items alive in it.
const long = (n) => "1! " + letters(n - 1); // n times 0
const items = (list, n = 2, scene = ["frames", 0, 1, 0, ROOM]) => framed([{ n, items: list }], scene);
const holed = (more) => items([...Array(100).fill([0, 2, ["hole"]]), ...Array(99).fill([1, 1, ["hole"]]), ...Array(800 + more).fill([1, 2, ["draw", 0, 0]])],
  3, ["frames", 0, 1, 0, ROOM, ["group", dots(999)]]);
const weighty = (more, times = 1000, scene) => { // a path of 10,000 numbers drawn so often in both frames, and as often again in the second
  const r = items([...Array(times).fill([0, 1, ["draw", 1, 0]]), ...Array(times).fill([1, 1, ["draw", 1, 0]]), ...more], 2, scene);
  r.shapes.push(["path", [0, 0, 0].concat(Array(9997).fill(4)), "nonzero"], ["text", "x", 1, 0, "center", 0, 0]);
  r.fonts = [["serif"]];
  return r;
};
const beside = ["group", [["frames", 0, 1, 0, ROOM], ...Array(1000).fill(["draw", 1, 0])]]; // the frames, and the path 1,000 times
Object.assign(result.edges, {
  "8,000,000 numbers in tracks": answer(Object.assign(tiny(["draw", 0, 0]), { tracks: [long(1), long(4999999), long(3000000)] })),
  "8,000,001 numbers in tracks": answer(Object.assign(tiny(["draw", 0, 0]), { tracks: [long(1), long(4999999), long(3000001)] })),
  "an empty table of tracks": answer(Object.assign(tiny(["draw", 0, 0]), { tracks: [] })),
  "whole reds in thousandths": answer(Object.assign(items([[0, 1, ["draw", 0, 1]]]),
    { tracks: [track([255, 0])], colors: [[0, 0, 0, 1], [[0], 0, 0, 1]], looks: [{ fill: 0 }, { fill: 1 }] })),
  "x from -2^31 to 2^31 - 1": answer(Object.assign(items([[0, 1, ["move", [0], 0, ["draw", 0, 0]]]]), { tracks: ["0" + letters(4294967295) + letters(4294967294)] })),
  "items for 3,600 frames": answer(items([], 3600)),
  "items for 3,601 frames": answer(items([], 3601)),
  "items for 7,200 frames in all": answer(framed([{ n: 3600, items: [] }, Array(3599).fill([]), { n: 1, items: [] }], ["draw", 0, 0])),
  "items for 7,201 frames in all": answer(framed([{ n: 3600, items: [] }, Array(3599).fill([]), { n: 2, items: [] }], ["draw", 0, 0])),
  "200,000 nodes alive together": answer(items([[0, 0, ["group", dots(99999)]], [0, 1, ["group", dots(99999)]]], 2, ["draw", 0, 0])),
  "200,001 nodes alive together": answer(items([[0, 0, ["group", dots(99999)]], [0, 1, ["group", dots(100000)]]], 2, ["draw", 0, 0])),
  "150,000 nodes twice, not together": answer(items([[0, 0, ["group", dots(149999)]], [1, 1, ["group", dots(149999)]]])),
  "items 1,000 deep": answer(items([[0, 1, moves(999)]])),
  "items 1,001 deep": answer(items([[0, 1, moves(1000)]])),
  "items with 200,000 nodes in holes": answer(holed(0)),
  "items with 200,001 nodes in holes": answer(holed(1)),
  "20,000,000 to draw alive together": answer(weighty([])),
  "20,000,001 to draw alive together": answer(weighty([[1, 1, ["draw", 2, 0]]])),
  "20,000,000 to draw beside items": answer(weighty([], 500, beside)),
  "20,000,001 to draw beside items": answer(weighty([[1, 1, ["draw", 2, 0]]], 500, beside))
});

// Tracks too long, or that say they are, get no array: asked is the longest one
// check.js made for them (read: for a track that passes).
{
  const Real = Int32Array, tracked = (tracks) => run(Object.assign(tiny(["draw", 0, 0]), { tracks }));
  let asked = 0;
  globalThis.Int32Array = function (n) {
    asked = Math.max(asked, n);
    return new Real(n);
  };
  const runs = [long(8000001), long(1e9), long(2 ** 60), "1! " + "~".repeat(300) + "!", "0" + "! ~~~~~!".repeat(1000)].map((t) => tracked([t]));
  result.tracked = { answers: runs.map((r) => (r.ok ? "passed" : r.name === "AsobiCheckError" ? "refused" : r.name)), asked,
    slowest: Math.max(...runs.map((r) => r.ms)), read: tracked([long(1000)]).ok && asked };
  globalThis.Int32Array = Real;
}
result.numbers = Check.reel(good("moving-items.json")).T["#"].map((t) => Array.from(t, (x) => x / t.u));
result.whole = answer(JSON.parse(fs.readFileSync(path.join(dir, "whole.json"), "utf8")));

// Stage 3's: sliders and toggles' keys, 16 each (one key in two reacts counted once).
const declared = (turns, names) => Object.assign(tiny(turns.length > 1 ? ["group", turns] : turns[0]), { values: names });
const knobs = (n) => Array.from({ length: n }, (_, i) => `s${i}`);
const switches = (n) => Array.from({ length: n }, (_, i) => String.fromCharCode(97 + i));
const sliding = (names) => names.map((slider) => ["react", { turn: "value", slider }, ["draw", 0, 0]]);
const toggled = (keys) => keys.flatMap((key) => [["react", { turn: "key", key, toggle: true }, ["draw", 0, 0]],
  ["react", { turn: "value", key, toggle: true }, ["draw", 0, 0]]]);
Object.assign(result.edges, {
  "16 sliders": answer(declared(sliding(knobs(16)), { sliders: knobs(16) })),
  "17 sliders": answer(declared(sliding(knobs(17)), { sliders: knobs(17) })),
  "16 toggles": answer(declared(toggled(switches(16)), { toggles: switches(16) })),
  "17 toggles": answer(declared(toggled(switches(17)), { toggles: switches(17) })),
  "16 sliders and 16 toggles": answer(declared(sliding(knobs(16)).concat(toggled(switches(16))), { sliders: knobs(16), toggles: switches(16) })),
  "16 sliders and 17 toggles": answer(declared(sliding(knobs(16)).concat(toggled(switches(17))), { sliders: knobs(16), toggles: switches(17) }))
});
// 0.4.1's: OSC addresses, 16 (one in a value and a turn osc counted once), 1 to 63 after the /.
const addresses = (n) => Array.from({ length: n }, (_, i) => `/osc/${i}`);
const hearing = (names) => names.flatMap((osc, i) => [["react", { turn: "value", osc, ...(i % 2 ? { lo: 0, hi: 127 } : { hit: true }) }, ["draw", 0, 0]],
  ["react", { turn: "osc", osc, sound: "kick" }, ["draw", 0, 0]]]);
Object.assign(result.edges, {
  "16 OSC addresses": answer(declared(hearing(addresses(16)), { osc: addresses(16) })),
  "17 OSC addresses": answer(declared(hearing(addresses(17)), { osc: addresses(17) })),
  "16 sliders, 16 toggles and 16 OSC addresses": answer(declared(sliding(knobs(16)).concat(toggled(switches(16)), hearing(addresses(16))),
    { sliders: knobs(16), toggles: switches(16), osc: addresses(16) })),
  "16 sliders, 16 toggles and 17 OSC addresses": answer(declared(sliding(knobs(16)).concat(toggled(switches(16)), hearing(addresses(17))),
    { sliders: knobs(16), toggles: switches(16), osc: addresses(17) })),
  "an OSC address of 64": answer(declared(hearing(["/" + "a".repeat(63)]), { osc: ["/" + "a".repeat(63)] })),
  "an OSC address of 65": answer(declared(hearing(["/" + "a".repeat(64)]), { osc: ["/" + "a".repeat(64)] }))
});
// 0.5.0's: 16 messages to send, each an address and up to 8 values (one slider in all of them declared once).
const sending = (count, size) => {
  const r = tiny(["group", Array.from({ length: count }, (_, send) => ["react", { turn: "click", send }, ["draw", 0, 0]]).concat(dots(1))]);
  r.sends = Array.from({ length: count }, (_, i) => [`/send/${i}`, ...Array(size).fill({ turn: "value", slider: "size" })]);
  return size ? Object.assign(r, { values: { sliders: ["size"] } }) : r;
};
Object.assign(result.edges, {
  "16 sends": answer(sending(16, 8)),
  "17 sends": answer(sending(17, 0)),
  "a send of 0 values": answer(sending(1, 0)),
  "a send of 8 values": answer(sending(1, 8)),
  "a send of 9 values": answer(sending(1, 9))
});

// (d2) frames counted by the biggest frame for each child: parts of random
// frames (holes and draws) and children, two frames nodes and a used part
// making 200,000 nodes by counting every frame (passes), and 1 more (refused).
result.hull = { count: 0, wrong: [] };
let seed = 20261211;
const random = (n) => {
  seed = (seed * 48271) % 2147483647;
  return Math.floor((seed / 2147483647) * n);
};
const sized = (n) => (n === 1 ? ["draw", 0, 0] : n === 2 ? ["move", 0, 0, ["draw", 0, 0]] : ["group", dots(n - 1)]);
for (let trial = 0; trial < 12; trial++) {
  const part = Array.from({ length: 1 + random(40) }, (_, i) => [i === 0 ? 1 + random(60) : random(60), random(1500)]);
  const children = [1 + random(1500), 1 + random(1500)];
  const most = (c) => Math.max(...part.map(([h, d]) => h + d + h * c));
  const rest = Check.MAX_NODES - 1 - children.reduce((sum, c) => sum + 1 + most(c), 0) - 1; // the group, the frames nodes, the use
  for (const extra of [0, 1]) {
    const r = framed([part.map(([h, d]) => holes(h).concat(dots(d)))],
      ["group", children.map((c) => ["frames", 0, 1, 0, ROOM, sized(c)]).concat([["use", 0]])], [sized(rest + extra)]);
    result.hull.count++;
    if (answer(r) !== (extra ? "refused" : "passed")) result.hull.wrong.push({ trial, extra, part: part.length, children });
  }
}

// (e) font names: the same answers as canvas.rb's rule
result.fonts = { count: 0, differ: [] };
for (const [name, ruby] of JSON.parse(fs.readFileSync(path.join(dir, "fonts.json"), "utf8"))) {
  const r = tiny(["draw", 0, 0]);
  r.fonts = [[name]];
  const js = run(r).ok;
  result.fonts.count++;
  if (js !== ruby) result.fonts.differ.push({ name, ruby, js });
}

// (e2) slider names: sliders.json, [[name, passes]] (DESIGN.md section 16,
// "上限"), each used by a value and declared
result.sliders = { count: 0, differ: [] };
for (const [name, passes] of JSON.parse(fs.readFileSync(path.join(dir, "sliders.json"), "utf8"))) {
  const js = run(declared(sliding([name]), { sliders: [name] })).ok;
  result.sliders.count++;
  if (js !== passes) result.sliders.differ.push({ name, passes, js });
}

// (f) reels broken at random

// Every number finite, every kind known and every index into its table,
// each node drawn as the painter draws it (a use or frames inside itself, a
// hole with no child, a shift look outside shift_color), and stage 3's
// sliders and toggles' keys declared exactly as the reacts (and the screen
// effects, stage 4) use them, a value with one source, a strength from 0 to 1:
// a second opinion, simpler than check.js (recursive: these are small; within
// a budget). Items (0.5.0) are looked at in whole frames, which pass by themselves.
function wrong(r) {
  const problems = [];
  if (r.tracks || (r.frames || []).some((p) => !Array.isArray(p))) {
    r = whole(r, problems);
    const again = run(JSON.parse(JSON.stringify(r)));
    if (!again.ok) problems.push(`in whole frames: ${again.message}`);
  }
  const values = r.values || {}, used = { sliders: new Set(), toggles: new Set(), osc: new Set(), midi: new Set() };
  const within = (i, size, what) => {
    if (!(Number.isInteger(i) && i >= 0 && i < size)) problems.push(`${what} ${i}`);
  };
  const numbers = (v) => {
    if (typeof v === "number" && !isFinite(v)) problems.push(`the number ${v}`);
    if (v && typeof v === "object") Object.values(v).forEach(numbers);
  };
  numbers(r);
  // a react's head, or a screen effect's
  const head = (f) => {
    if ("note" in f) within(f.note, 128, "note");
    if ("band" in f) within(f.band, values.bands || 0, "band");
    if ("slider" in f) used.sliders.add(f.slider);
    if ("toggle" in f && (f.toggle !== true || !("key" in f || "midi" in f) && f.turn !== "click")) problems.push(`a toggle ${f.toggle} on ${f.turn}`);
    if (f.toggle && f.turn !== "click") used.toggles.add("key" in f ? f.key : f.midi);
    if ("midi" in f) used.midi.add(f.midi);
    if ("midi" in f || f.turn === "midi") {
      const hit = f.turn === "midi" || "hit" in f, name = /^(?:(cc|note):(\d+)|note:\*|pitch)(?:@(\d+))?$/.exec(f.midi);
      if (!name || name[2] > 127 || name[3] < 1 || name[3] > 16 || hit && f.midi.startsWith("pitch") || !hit && (f.midi.includes("*") || f.toggle)) problems.push(`a MIDI name ${f.midi} on ${f.turn}`);
    }
    if (f.turn === "value" && ["from", "slider", "key", "beat", "osc", "midi"].filter((k) => k in f).length !== 1) problems.push("a value's sources");
    if ("osc" in f) used.osc.add(f.osc);
    if (f.turn === "osc" && !("osc" in f)) problems.push("a turn osc of no address");
    if (("lo" in f || "hi" in f) && !(typeof f.lo === "number" && typeof f.hi === "number" && f.lo !== f.hi && "osc" in f)) problems.push("in: of an OSC value");
    if ("hit" in f && !(f.hit === true && ("osc" in f || "midi" in f) && !("lo" in f))) problems.push(`a hit ${f.hit}`);
    if ("curve" in f && !(f.turn === "value" && f.curve.length > 1 && f.curve.length <= 61 && f.curve.every((n) => n >= 0 && n <= 1))) problems.push("a curve");
    if ("send" in f) f.turn === "value" ? problems.push("a value's send") : within(f.send, (r.sends || []).length, "send");
  };
  const tempo = r.tempo || {}, above = (n) => typeof n === "number" && n > 0 && isFinite(n);
  if ("tempo" in r) {
    const follows = Object.keys(tempo).filter((k) => k !== "bpm");
    if (!above(tempo.bpm) || follows.length > 1 || follows.some((k) => !["osc", "midi", "key"].includes(k))) problems.push(`a tempo ${JSON.stringify(tempo)}`);
    if ("midi" in tempo && tempo.midi !== "clock") problems.push(`midi ${tempo.midi}`);
    if ("osc" in tempo) used.osc.add(tempo.osc);
  }
  // a loop: seconds, or beats of the tempo
  const every = (v) => {
    if (!above(v) && !(v && Object.keys(v).join() === "beats" && above(v.beats) && above(v.beats * 60 / tempo.bpm))) problems.push(`a loop of ${JSON.stringify(v)}`);
  };
  if ("sends" in r) {
    const sends = r.sends;
    if (!Array.isArray(sends) || !sends.length || sends.length > 16) problems.push("sends");
    else for (const [address, ...sent] of sends) {
      if (typeof address !== "string" || !/^\/[A-Za-z0-9_.\/-]{1,63}$/.test(address) || sent.length > 8) problems.push(`a send ${address}`);
      sent.forEach((f) => (f && f.turn === "value" && !("curve" in f) ? head(f) : problems.push(`a send's value ${JSON.stringify(f)}`)));
    }
  }
  if ("screen" in r) {
    const fx = r.screen;
    if (!fx || typeof fx !== "object" || Array.isArray(fx) || !Object.keys(fx).length) problems.push("a screen of no effects");
    else for (const [k, v] of Object.entries(fx)) {
      if (!["feedback", "pixelated", "glitch", "chromatic", "crt"].includes(k)) problems.push(`a screen effect ${k}`);
      if (v && v.turn === "value") head(v);
      else if (!(typeof v === "number" && v >= 0 && v <= 1)) problems.push(`a strength ${JSON.stringify(v)}`);
    }
  }
  r.gradients.forEach((g) => g[g.length - 1].forEach((c) => within(c, r.colors.length, "colour")));
  r.looks.forEach((l) => {
    ["fill", "stroke"].forEach((k) => {
      if (k in l) within(l[k], r.colors.length, "colour");
      if (`${k}_gradient` in l) within(l[`${k}_gradient`], r.gradients.length, "gradient");
    });
  });
  r.shapes.forEach((s) => {
    if (!["circle", "ellipse", "rect", "path", "text", "image"].includes(s[0])) problems.push(`a shape ${s[0]}`);
    if (s[0] === "text") within(s[3], r.fonts.length, "font");
    if (s[0] === "image") within(s[1], (r.images || []).length, "photo");
  });
  if ("images" in r && !(Array.isArray(r.images) && r.images.length > 0 && r.images.length < 17)) problems.push("photos");
  else (r.images || []).forEach(({ id, src, turn = 2 }) => {
    const [where, kind, data] = src.split(/[;,]/); // not check.js's way
    if (!([`/image/${id}`, `user/${id}`].includes(src) || /^assets\/[^./\s?#][^/\s?#]*\.(png|jpg|jpeg|svg)$/.test(src) ||
      ["data:image/png", "data:image/jpeg", "data:image/svg+xml"].includes(where) && kind === "base64" && !/[^A-Za-z0-9+/=]/.test(data))) problems.push(`a photo from ${src.slice(0, 40)}`);
    if (![2, 3, 4, 5, 6, 7, 8].includes(turn)) problems.push(`a turn ${turn}`);
  });
  const frames = r.frames || [];
  let budget = 1e6;
  // n with the parts it may use, what a hole draws (false: no hole here,
  // null: nothing), under shift_color or not, the parts and frames it is in.
  const walk = (n, parts, hole, shifted, on) => {
    if (--budget < 0) return;
    const go = (c, s = shifted) => walk(c, parts, hole, s, on);
    if (n[0] === "draw") {
      within(n[1], r.shapes.length, "shape");
      within(n[2], r.looks.length, "look");
      const look = r.looks[n[2]] || {};
      if (look.own && (look.own !== true || Object.keys(look).some((k) => /^fill/.test(k)) || (r.shapes[n[1]] || [])[0] !== "image")) problems.push("own colours of no photo");
      if ((look.fill_shift || look.stroke_shift) && !shifted) problems.push("a shift look outside shift_color");
    } else if (n[0] === "group" || n[0] === "tiles") n[1].forEach((c) => go(c));
    else if (n[0] === "move") go(n[3]);
    else if (n[0] === "place" || n[0] === "later") go(n[2]);
    else if (n[0] === "word") {
      every(n[1].every);
      if (n[1].peak > (n[1].every.beats || n[1].every)) problems.push("a peak after its loop");
      if (n[1].is === "shift_color") [n[1].from, n[1].to, ...(n[1].more || [])].forEach((c) => within(c, r.colors.length, "colour"));
      go(n[2], shifted || n[1].is === "shift_color");
    } else if (n[0] === "react") {
      head(n[1]);
      go(n[2]);
    } else if (n[0] === "use") {
      within(n[1], parts, "use");
      if (on.includes(`use ${n[1]}`)) problems.push(`use ${n[1]} inside itself`);
      else if (r.shared[n[1]]) walk(r.shared[n[1]], n[1], false, shifted, [...on, `use ${n[1]}`]);
    } else if (n[0] === "frames") {
      within(n[1], frames.length, "frames");
      every(n[2]);
      const child = n.length > 5 && ((s) => walk(n[5], parts, false, s, on));
      if (on.includes(`frames ${n[1]}`)) problems.push(`frames ${n[1]} inside themselves`);
      else (frames[n[1]] || []).flat().forEach((c) => walk(c, r.shared.length, child, shifted, [...on, `frames ${n[1]}`]));
    } else if (n[0] === "hole") {
      if (hole === false) problems.push("a hole with no child");
      else if (hole) hole(shifted);
    } else if (n[0] === "look") {
      if (n[1].sheet) within(n[1].sheet[0], r.gradients.length, "gradient");
      (n[1].effects || []).forEach((e) => {
        if (e[0] === "clip" || e[0] === "tile") go(e[1]);
        else if (e[0] === "shadow" || (e[0] === "glow" && e.length === 3)) within(e[e.length - 1], r.colors.length, "colour");
      });
      go(n[2]);
    } else problems.push(`a node ${n[0]}`);
  };
  r.shared.forEach((part, i) => walk(part, i, false, true, [`use ${i}`]));
  frames.forEach((part, m) => part.flat().forEach((c) => walk(c, r.shared.length, null, true, [`frames ${m}`])));
  walk(r.scene, r.shared.length, false, false, []);
  if (budget < 0) problems.push("too big to look through");
  if ("starts" in values && !(Array.isArray(values.starts) && values.sliders && values.starts.length === values.sliders.length &&
                              values.starts.every((n) => n >= 0 && n <= 1))) problems.push(`starts ${JSON.stringify(values.starts)}`);
  for (const k of ["sliders", "toggles", "osc"]) {
    const list = values[k] || [];
    if (list.length > 16 || new Set(list).size !== list.length || list.length !== used[k].size || !list.every((x) => used[k].has(x))) {
      problems.push(`${k} declared ${JSON.stringify(list)}, used ${JSON.stringify([...used[k]])}`);
    }
  }
  return problems;
}

// r with its items as whole frames, read by the page's rules again: a node with its tracks' numbers of each frame,
// and a table's entry with tracks as a new one for each. Tracks not as long as their item go in problems.
function whole(r, problems) {
  const tables = { colors: r.colors.slice(), gradients: r.gradients.slice(), looks: r.looks.slice(), shapes: r.shapes.slice(), shared: r.shared.slice() };
  const tracks = (r.tracks || []).map((text) => {
    const out = [], way = +text[0] % 3;
    let i = 1, a = 0, b = 0, d;
    const number = () => {
      let v = 0, m = 1, c;
      for (; (c = LETTERS.indexOf(text[i++])) >= 45; m *= 45) v += (c - 45) * m;
      return v + c * m;
    };
    while (i < text.length) {
      let times = 1;
      if (text[i] === " ") i++, times = number();
      else d = number(), d = d % 2 ? -(d + 1) / 2 : d / 2;
      for (; times > 0; times--) {
        const x = [d, a + d, 2 * a - b + d][way];
        out.push(text[0] < "3" ? x / 1000 : x), b = a, a = x;
      }
    }
    return out;
  });
  // v with the numbers of frame t of an item n long (null: of any length); the lists and objects in it too
  const plain = (v, t, n) => {
    if (Array.isArray(v) && v.length === 1 && typeof v[0] === "number") {
      const list = tracks[v[0]] || [];
      if (n !== null && list.length !== n) problems.push(`track ${v[0]} in an item of ${n}`);
      return list[t];
    }
    return Array.isArray(v) ? v.map((x) => plain(x, t, n)) : v && typeof v === "object" ? Object.fromEntries(Object.entries(v).map(([k, x]) => [k, plain(x, t, n)])) : v;
  };
  const then = (table, i, t, n) => { // entry i of table with its numbers then
    const old = r[table][i];
    if (table === "shared") return node(old, t, n);
    if (table === "gradients") return [...old.slice(0, -1).map((v) => plain(v, t, n)), old[old.length - 1].map((c) => entry("colors", c, t, n))];
    const now = plain(old, t, n);
    if (table === "looks") {
      for (const k of ["fill", "stroke"]) {
        if (k in now) now[k] = entry("colors", now[k], t, n);
        if (`${k}_gradient` in now) now[`${k}_gradient`] = entry("gradients", now[`${k}_gradient`], t, n);
      }
    }
    return now;
  };
  const made = {};
  const entry = (table, i, t, n) => { // its place: i, or a new one
    if (r[table][i] === undefined) return i;
    const now = JSON.stringify(then(table, i, t, n));
    return now === JSON.stringify(r[table][i]) ? i : (made[table + now] ??= tables[table].push(JSON.parse(now)) - 1);
  };
  const node = (x, t, n) => {
    const go = (y) => node(y, t, n);
    switch (x[0]) {
      case "draw": return ["draw", entry("shapes", x[1], t, n), entry("looks", x[2], t, n)];
      case "use": return ["use", entry("shared", x[1], t, n)];
      case "group": case "tiles": return [x[0], x[1].map(go)];
      case "move": return ["move", plain(x[1], t, n), plain(x[2], t, n), go(x[3])];
      case "place": return ["place", plain(x[1], t, n), go(x[2])];
      case "word": case "react": case "later": return [x[0], x[1], go(x[2]), ...x.slice(3)];
      case "frames": return x.length > 5 ? [...x.slice(0, 5), go(x[5])] : x;
      case "look": {
        const { sheet, effects, ...rest } = x[1], o = plain(rest, t, n);
        if (sheet) o.sheet = [entry("gradients", sheet[0], t, n), ...plain(sheet.slice(1), t, n)];
        if (effects) o.effects = effects.map((e) => (e[0] === "clip" || e[0] === "tile" ? [e[0], go(e[1])]
          : e[0] === "shadow" || (e[0] === "glow" && e.length === 3) ? [...plain(e.slice(0, -1), t, n), entry("colors", e[e.length - 1], t, n)] : plain(e, t, n)));
        return ["look", o, go(x[2])];
      }
    }
    return x;
  };
  const { tracks: _, ...out } = r;
  if (r.frames) {
    out.frames = r.frames.map((part) => {
      if (Array.isArray(part)) return part;
      const list = Array.from({ length: part.n }, () => []);
      part.items.forEach(([a, z, x]) => { for (let t = a; t <= z; t++) list[t].push(node(x, t - a, z - a + 1)); });
      return list;
    });
  }
  // no frame names an entry with tracks now: its first numbers in its place (a shared part: any other, as those it uses may be after it)
  for (const table of ["shared", "looks", "gradients", "shapes", "colors"]) {
    r[table].forEach((old, i) => {
      const now = then(table, i, 0, null);
      if (JSON.stringify(now) !== JSON.stringify(old)) tables[table][i] = table === "shared" ? ["draw", 0, 0] : now;
    });
  }
  return Object.assign(out, tables);
}

// A line of file: a reel, or [whether it passes, the reel] (differ: the
// check answers otherwise).
const fuzz = (file) => {
  const out = { count: 0, passed: 0, refused: 0, odd: [], again: [], wrong: [], differ: [], slowest: 0 };
  const lines = fs.readFileSync(path.join(dir, file), "utf8").split("\n").filter((line) => line);
  lines.forEach((line, i) => {
    let value = JSON.parse(line), passes;
    if (Array.isArray(value)) [passes, value] = value;
    const r = run(value);
    out.count++;
    out.slowest = Math.max(out.slowest, r.ms);
    if (passes !== undefined && passes !== r.ok) out.differ.push(`case ${i + 1}: ${r.ok ? "passed" : r.message}`);
    if (!r.ok) {
      if (r.name === "AsobiCheckError") out.refused++;
      else out.odd.push(`case ${i + 1}: ${r.name}: ${r.message}`);
      return;
    }
    out.passed++;
    const again = run(JSON.parse(JSON.stringify(r.copy)));
    if (!again.ok || JSON.stringify(again.copy) !== JSON.stringify(r.copy)) out.again.push(i + 1);
    const problems = wrong(r.copy);
    if (problems.length) out.wrong.push(`case ${i + 1}: ${problems[0]}`);
  });
  return out;
};
result.fuzz = fuzz("cases.jsonl");
result.movingFuzz = fuzz("moving.jsonl");
result.valuesFuzz = fuzz("values.jsonl");
result.itemsFuzz = fuzz("items.jsonl");
result.beatsFuzz = fuzz("beats.jsonl");

// (g) how long the check takes
const time = (value, times) => {
  const all = Array.from({ length: times }, () => run(value).ms).sort((a, b) => a - b);
  return Math.round(all[all.length >> 1] * 100) / 100;
};
const speed = good("speed-20000.json");
result.speed = {
  shapes: speed.scene[1].length,
  milliseconds: time(speed, 21),
  nodes200000: time(good("nodes-200000.json"), 5),
  song20MB: time(Object.assign(tiny(["draw", 0, 0]), { song: { id: ID, src: "data:audio/mpeg;base64," + "A".repeat(27962028) } }), 3),
  photos40MB: time(pictured(4, "data:image/png;base64," + "A".repeat(13981012)), 3)
};

result.polluted = prototypes() !== before || ({}).polluted !== undefined || [].polluted !== undefined;
process.stdout.write(JSON.stringify(result));

// --bench [CHECK_JS]: each reel's first check (the median of 9 new
// processes, each --bench-once CHECK_JS NAME: its milliseconds) and warm
// check (the median of 50 after 10), with the machine. The reels are made
// here, as canvas.rb would write them, and read from JSON as a page reads them.
function bench(checkJs = path.join(__dirname, "..", "..", "lib", "asobi", "web", "check.js"), once) {
  const top = (fields) => ({ asobi: "canvas", v: 1, view: [0, 0, 100, 100], background: [255, 255, 255, 1], fps: 60,
    colors: [[0, 0, 0, 1]], gradients: [], looks: [{ fill: 0 }], shapes: [["circle", 10]], fonts: [], shared: [], ...fields,
    code: null, error: null });
  const hsl = (h) => { // hsl(h, 70%, 50%)
    const f = (n) => {
      const k = (n + h / 30) % 12;
      return Math.round((0.5 - 0.35 * Math.max(-1, Math.min(k - 3, 9 - k, 1))) * 255);
    };
    return [f(0), f(8), f(4), 1];
  };
  // test/web/bench.mjs's moving(kind, n), as it is: n small circles in a grid.
  const moving = (kind, n) => {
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
  };
  const reels = {
    "moving-spin-20000": () => moving("spin", 20000),
    "moving-pulse-20000": () => moving("pulse", 20000),
    "react-hover-20000": () => moving("hover", 20000),
    "20,000 circles": () => { // test/canvas_check_test.rb's twenty_thousand
      const shapes = [], index = {};
      const scene = Array.from({ length: 20000 }, (_, i) => {
        const s = i % 2 ? ["rect", -(2 + (i % 5)) / 2, -1.5, 2 + (i % 5), 3] : ["circle", 1 + (i % 7)];
        const draw = ["draw", (index[s] ??= shapes.push(s) - 1), i % 360];
        return i ? ["move", (i % 200) * 5, Math.floor(i / 200) * 5, draw] : draw;
      });
      return top({ view: [-87.4, -87.4, 1165.8, 669.8], colors: Array.from({ length: 360 }, (_, h) => hsl(h)),
        looks: Array.from({ length: 360 }, (_, i) => ({ fill: i })), shapes, scene: ["group", scene] });
    },
    "200,000 nodes": () => top({ scene: ["group", Array.from({ length: 199999 }, () => ["draw", 0, 0])] }),
    "LED wall in frames": () => { // examples/showcase/led_wall.rb: 120 frames of 2,040 lights at their brightness
      const light = (t) => 0.07 + 0.93 * ((1 + Math.cos(2 * Math.PI * t)) / 2) ** 6;
      const frame = (k) => Array.from({ length: 2040 }, (_, i) => {
        const x = (i % 60) - 29.5, y = Math.floor(i / 60) - 16.5;
        const lag = Math.hypot(x, y) / 16 + (Math.atan2(y, x) * 3) / (2 * Math.PI);
        return ["move", x * 8, y * 8, ["draw", 0, Math.round(light(k / 120 - lag) * 100)]];
      });
      return top({ view: [-240, -135, 480, 270], background: [5, 4, 10, 1],
        colors: [[255, 20, 147, 1], [255, 215, 0, 1], ...Array.from({ length: 101 }, (_, a) => [255, 255, 255, a / 100])],
        gradients: [["linear", -240, -135, 240, 135, [0, 1]]], looks: Array.from({ length: 101 }, (_, a) => ({ fill: a + 2 })),
        shapes: [["circle", 2.8]], frames: [Array.from({ length: 120 }, (_, k) => frame(k))],
        scene: ["look", { sheet: [0, -240, -135, 480, 270], effects: [["glow", 2]], region: [-250, -145, 500, 290] },
          ["frames", 0, 2, 0, [-242.8, -138.8, 485.6, 277.6]]] });
    }
  };
  const Check = require(path.resolve(checkJs));
  const ms = (f) => {
    const start = process.hrtime.bigint();
    f();
    return Number(process.hrtime.bigint() - start) / 1e6;
  };
  if (once) {
    const value = JSON.parse(JSON.stringify(reels[once]()));
    return ms(() => Check.reel(value));
  }
  const os = require("os");
  const { execFileSync } = require("child_process");
  const median = (f, times) => Array.from({ length: times }, f).sort((a, b) => a - b)[times >> 1].toFixed(2);
  const shown = path.relative(process.cwd(), path.resolve(checkJs));
  const out = [`${shown.startsWith("..") ? path.resolve(checkJs) : shown} (${fs.statSync(checkJs).size} bytes); ` +
    `${os.cpus()[0].model} x ${os.cpus().length}, Node ${process.version}, load ${os.loadavg().map((l) => l.toFixed(2)).join(" ")}, ` +
    `${(os.freemem() / 2 ** 30).toFixed(1)} of ${(os.totalmem() / 2 ** 30).toFixed(0)} GB free`,
  "reel                 JSON      parse    first     warm  (ms; medians: first of 9 new processes, warm of 50)"];
  for (const [name, make] of Object.entries(reels)) {
    const text = JSON.stringify(make());
    const value = JSON.parse(text);
    try {
      Check.reel(JSON.parse(text)); // an older check.js may refuse it
    } catch (e) {
      out.push(`${name.padEnd(20)} ${e.message}`);
      continue;
    }
    const first = median(() => Number(execFileSync(process.execPath, [__filename, "--bench-once", checkJs, name])), 9);
    for (let i = 0; i < 10; i++) Check.reel(value);
    const warm = median(() => ms(() => Check.reel(value)), 50);
    const parse = median(() => ms(() => JSON.parse(text)), 9);
    out.push(`${name.padEnd(20)} ${(text.length / 1e6).toFixed(1).padStart(4)} MB ${parse.padStart(8)} ${first.padStart(8)} ${warm.padStart(8)}`);
  }
  fs.writeSync(1, out.join("\n") + "\n");
}
