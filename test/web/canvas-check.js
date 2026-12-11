// Checks the check every Canvas reel passes before the browser draws it
// (lib/asobi/web/check.js), in plain Node.
//
//   node test/web/canvas-check.js lib/asobi/web/check.js DIR [MORE_DIR...]
//
// DIR (test/canvas_check_test.rb writes it) holds:
//   good/NAME.json  reels asobi made: each passes, and its copy is the same
//                   reel in fresh plain objects
//   base.json       a reel with every kind of thing in it, broken below in
//                   many ways (ATTACKS): none passes, and nothing else breaks
//   fonts.json      [[name, Ruby's answer]]: check.js answers the same
//   cases.jsonl     reels broken a little at random (test/web/canvas-fuzz.rb):
//                   each passes or is refused with the check's own error,
//                   soon; what passes passes again, every index in range
// and each MORE_DIR (tmp/canvas/corpus, rake canvas_fixtures) more reels
// asobi made, NAME.canvas.json, checked as good/ is.
// Prints a JSON object with the answers; exits 1 when it cannot run.
"use strict";
const fs = require("fs");
const path = require("path");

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
for (const name of ["MAX_NODES", "MAX_DEPTH", "MAX_WORK", "MAX_CHARS", "MAX_TEXT", "MAX_FONT", "MAX_NAMES", "MAX_SONG"]) {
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

// Every node of reel r: the scene's, the shared parts' and the windows'.
function nodes(r) {
  const out = [];
  const stack = [r.scene, ...r.shared];
  while (stack.length) {
    const n = stack.pop();
    out.push(n);
    if (n[0] === "group" || n[0] === "tiles") stack.push(...n[1]);
    if (n[0] === "move") stack.push(n[3]);
    if (n[0] === "place" || n[0] === "look") stack.push(n[2]);
    if (n[0] === "look") (n[1].effects || []).forEach((e) => (e[0] === "clip" || e[0] === "tile") && stack.push(e[1]));
  }
  return out;
}

function first(list, test, what) {
  const found = list.find(test);
  if (!found) throw new Error(`no ${what} in base.json`);
  return found;
}

const node = (r, kind, test = () => true) => first(nodes(r), (n) => n[0] === kind && test(n), `${kind} node`);
const shape = (r, kind) => first(r.shapes, (s) => s[0] === kind, `${kind} shape`);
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
  ["an unknown shape", (r) => { r.shapes.push(["image", 1]); }],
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
  ["a group of one", (r) => { r.scene = ["group", [["draw", 0, 0]]]; }],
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
  ["pending", (r) => { r.pending = true; }],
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

result.attacks = { count: ATTACKS.length, passed: [], odd: [], broken: [], slowest: 0 };
for (const [name, make] of ATTACKS) {
  let value = JSON.parse(baseText);
  try {
    const made = make(value);
    if (made !== undefined) value = made && made.json !== undefined ? JSON.parse(made.json) : made;
  } catch (e) {
    result.attacks.broken.push(`${name}: ${e.message}`); // the attack itself (base.json changed?)
    continue;
  }
  const r = run(value);
  result.attacks.slowest = Math.max(result.attacks.slowest, r.ms);
  if (r.ok) result.attacks.passed.push(name);
  else if (r.name !== "AsobiCheckError") result.attacks.odd.push(`${name}: ${r.name}: ${r.message}`);
}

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
  }))
};

// (e) font names: the same answers as canvas.rb's rule
result.fonts = { count: 0, differ: [] };
for (const [name, ruby] of JSON.parse(fs.readFileSync(path.join(dir, "fonts.json"), "utf8"))) {
  const r = tiny(["draw", 0, 0]);
  r.fonts = [[name]];
  const js = run(r).ok;
  result.fonts.count++;
  if (js !== ruby) result.fonts.differ.push({ name, ruby, js });
}

// (f) reels broken at random

// Every number finite, every kind known and every index into its table,
// as a second opinion (simpler than check.js, recursive: these are small).
function wrong(r) {
  const problems = [];
  const within = (i, size, what) => {
    if (!(Number.isInteger(i) && i >= 0 && i < size)) problems.push(`${what} ${i}`);
  };
  const numbers = (v) => {
    if (typeof v === "number" && !isFinite(v)) problems.push(`the number ${v}`);
    if (v && typeof v === "object") Object.values(v).forEach(numbers);
  };
  numbers(r);
  r.gradients.forEach((g) => g[g.length - 1].forEach((c) => within(c, r.colors.length, "colour")));
  r.looks.forEach((l) => {
    ["fill", "stroke"].forEach((k) => {
      if (k in l) within(l[k], r.colors.length, "colour");
      if (`${k}_gradient` in l) within(l[`${k}_gradient`], r.gradients.length, "gradient");
    });
  });
  r.shapes.forEach((s) => {
    if (!["circle", "ellipse", "rect", "path", "text"].includes(s[0])) problems.push(`a shape ${s[0]}`);
    if (s[0] === "text") within(s[3], r.fonts.length, "font");
  });
  const walk = (n, parts) => {
    if (n[0] === "draw") {
      within(n[1], r.shapes.length, "shape");
      within(n[2], r.looks.length, "look");
    } else if (n[0] === "group" || n[0] === "tiles") n[1].forEach((c) => walk(c, parts));
    else if (n[0] === "move") walk(n[3], parts);
    else if (n[0] === "place") walk(n[2], parts);
    else if (n[0] === "use") within(n[1], parts, "use");
    else if (n[0] === "look") {
      if (n[1].sheet) within(n[1].sheet[0], r.gradients.length, "gradient");
      (n[1].effects || []).forEach((e) => {
        if (e[0] === "clip" || e[0] === "tile") walk(e[1], parts);
        else if (e[0] === "shadow" || (e[0] === "glow" && e.length === 3)) within(e[e.length - 1], r.colors.length, "colour");
      });
      walk(n[2], parts);
    } else problems.push(`a node ${n[0]}`);
  };
  r.shared.forEach((part, i) => walk(part, i));
  walk(r.scene, r.shared.length);
  return problems;
}

result.fuzz = { count: 0, passed: 0, refused: 0, odd: [], again: [], wrong: [], slowest: 0 };
const lines = fs.readFileSync(path.join(dir, "cases.jsonl"), "utf8").split("\n").filter((line) => line);
lines.forEach((line, i) => {
  const r = run(JSON.parse(line));
  result.fuzz.count++;
  result.fuzz.slowest = Math.max(result.fuzz.slowest, r.ms);
  if (!r.ok) {
    if (r.name === "AsobiCheckError") result.fuzz.refused++;
    else result.fuzz.odd.push(`case ${i + 1}: ${r.name}: ${r.message}`);
    return;
  }
  result.fuzz.passed++;
  const again = run(JSON.parse(JSON.stringify(r.copy)));
  if (!again.ok || JSON.stringify(again.copy) !== JSON.stringify(r.copy)) result.fuzz.again.push(i + 1);
  const problems = wrong(r.copy);
  if (problems.length) result.fuzz.wrong.push(`case ${i + 1}: ${problems[0]}`);
});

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
  song20MB: time(Object.assign(tiny(["draw", 0, 0]), { song: { id: ID, src: "data:audio/mpeg;base64," + "A".repeat(27962028) } }), 3)
};

result.polluted = prototypes() !== before || ({}).polluted !== undefined || [].polluted !== undefined;
process.stdout.write(JSON.stringify(result));
