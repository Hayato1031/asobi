// Photos and logos in the browser painter (lib/asobi/web/paint.js), in plain
// Node: on paint-check.js's canvases, with pictures that come when told.
//
//   node test/web/photo-check.js lib/asobi/web/paint.js lib/asobi/web/check.js < reel.json
//
// (a reel whose photo has a size of its own in each frame). Prints a JSON
// object: what each case below saw. test/image_canvas_test.rb says what it
// should be.
"use strict";
const fs = require("fs");
const vm = require("vm");
const { Canvas, load, record } = require("./paint-check.js");

const [paint, check] = process.argv.slice(2);
const A = "a1b2c3d4e5f6", B = "0123456789ab";
const url = (id) => "/image/" + id;

// A page of its own. images: every Image it made; came(url, width, height)
// brings the ones asked for there, failed(url) says they cannot be read: each
// tells who listens once, as a browser does.
function page() {
  const images = [], said = [], window = load(paint, check);
  window.Image = class {
    constructor() { this.kind = "photo"; this.heard = { load: new Set, error: new Set }; images.push(this); }
    addEventListener(name, f) { if (f) this.heard[name].add(f); }
    tell(type) { this["on" + type](); this.heard[type].forEach((f) => f({ type, target: this })); }
  };
  window.console = { warn: (...words) => said.push(words.join(" ")) };
  const read = vm.runInContext("JSON.parse", window), asked = (src) => images.filter((i) => i.src === src);
  return {
    window, images, said, main: Canvas(),
    came(src, width, height) {
      for (const i of asked(src)) { Object.assign(i, { width, height }); i.tell("load"); }
    },
    failed(src) { asked(src).forEach((i) => i.tell("error")); },
    // The picture of a reel of these tables (checked first, as the player does).
    picture(tables, ...more) { return window.AsobiPaint.prepare(window.AsobiCheck.reel(read(JSON.stringify({ ...REEL, ...tables }))), ...more); },
    // What drawing it asks for after the background: { canvas, name, args, m, fields } each.
    draw(picture, options = {}, side = 100) {
      this.main.width = this.main.height = side;
      const calls = record(() => picture.draw(this.main.getContext("2d"), side, side, options))
        .map(([on, name, args, m, fields]) => ({ canvas: on.canvas === this.main.id ? "main" : on.canvas, name, args, m, fields }));
      return calls.slice(1 + calls.findIndex((c) => c.canvas === "main" && c.name === "fillRect"));
    }
  };
}

// 100 by 100 units, a pixel each: a photo 40 by 20 in its own colours.
const REEL = {
  asobi: "canvas", v: 1, view: [-50, -50, 100, 100], background: [255, 255, 255, 1], fps: 60, images: [{ id: A, src: url(A) }],
  colors: [[220, 20, 60, 1], [0, 0, 128, 1]], gradients: [], looks: [{ own: true }], shapes: [["image", 0, 40, 20]], fonts: [], shared: [],
  scene: ["draw", 0, 0], code: null, error: null
};
const names = (calls) => calls.map((c) => c.name);
// A call without the numbers of its canvases.
const plain = ({ canvas, name, args, m, fields: { fillStyle, globalAlpha, globalCompositeOperation } }) =>
  ({ on: canvas === "main" ? "main" : "another", name, args: args.filter((a) => typeof a === "number"), m, fill: fillStyle, alpha: globalAlpha, op: globalCompositeOperation });
const out = {};

// Nothing until it is there; then all of it, and the player hears of it once.
{
  const it = page();
  let heard = 0;
  const picture = it.picture({}, undefined, (e) => heard += e.type === "load");
  const before = [names(it.draw(picture)), heard];
  it.came(url(A), 80, 40);
  out.waits = { asked: it.images.map((i) => i.src), before, heard, after: it.draw(picture).map(plain), said: it.said };
}

// Each way a camera is held: where the first pixel of a photo stored 80 by
// 40, the end of its first row and the end of its first column land, in
// widths and heights of the canvas asobi keeps.
out.turns = [1, 2, 3, 4, 5, 6, 7, 8].map((turn) => {
  const it = page(), picture = it.picture({ images: [{ id: A, src: url(A), ...(turn > 1 ? { turn } : {}) }] });
  const [big, half] = record(() => it.came(url(A), 80, 40)), { width, height } = picture.photos[0].c[0];
  const at = ([, , [, x, y, w, h], [a, b, c, d, e, f]]) => [[x, y], [x + w, y], [x, y + h]].map(([u, v]) => [(a * u + c * v + e) / width, (b * u + d * v + f) / height]);
  return { size: [width, height], corners: at(big), again: half[3].slice(0, 4) };
});

// The sizes kept of photos of these sizes, what each is made from, and how
// wide the one is that is drawn at a scale (40 units wide).
out.sizes = Object.fromEntries([[4000, 3000], [2048, 1536], [300, 200], [1, 1], [5000, 1], [9000, 9000], [0, 0]].map(([width, height]) => {
  const at = (scale) => {
    const it = page(), picture = it.picture({ shapes: [["image", 0, 40, 30]], scene: ["place", [scale, 0, 0, scale, 0, 0], ["draw", 0, 0]] });
    const made = record(() => it.came(url(A), width, height)), calls = it.draw(picture).concat(it.draw(picture));
    return [picture.photos[0].c, made, calls];
  };
  const [kept, made] = at(1), number = (list, id) => list.findIndex((c) => c.id === id);
  return [`${width}x${height}`, {
    kept: kept.map((c) => [c.width, c.height]), from: made.map(([, , [source]]) => (source.canvas === undefined ? "photo" : number(kept, source.canvas))),
    quality: [...new Set(kept.map((c) => c.getContext("2d").imageSmoothingQuality))],
    drawn: [0.01, 0.5, 1, 2, 10, 100].map((scale) => { const [list, , calls] = at(scale); return calls.map((c) => list[number(list, c.args[0].canvas)].width); })
  }];
}));

// In its own colours, seen through, with a line, and both.
{
  const it = page(), looks = [{ own: true }, { own: true, stroke: 1, width: 2 }], alpha = (n) => ["look", { alpha: 0.5 }, n];
  const kinds = { own: ["draw", 0, 0], faded: alpha(["draw", 0, 0]), lined: ["draw", 0, 1], both: alpha(["draw", 0, 1]) };
  out.own = {};
  for (const [name, scene] of Object.entries(kinds)) {
    const picture = it.picture({ looks, scene });
    it.came(url(A), 80, 40);
    out.own[name] = it.draw(picture).map((c) => [c.canvas === "main" ? "main" : "layer", c.name, c.fields.globalAlpha]);
  }
}

// Painted: in one colour, in a gradient, in colours that move, in more
// colours than are kept, and two sizes in one gradient.
{
  const it = page(), painted = { looks: [{ fill: 0 }, { fill_gradient: 0 }], gradients: [["linear", -20, 0, 20, 0, [0, 1]]] };
  const draw = (tables, options) => {
    const picture = it.picture({ ...painted, ...tables });
    it.came(url(A), 80, 40);
    return [it.draw(picture, options), it.draw(picture, options), picture];
  };
  const [first, second] = draw({}), [shaded, still] = draw({ scene: ["draw", 0, 1] });
  out.painted = { first: first.map(plain), second: names(second), shaded: shaded.map(plain), still: names(still) };
  const sizes = draw({ shapes: [["image", 0, 40, 20], ["image", 0, 40, 80]], scene: ["group", [["draw", 0, 1], ["draw", 1, 1]]] });
  out.painted.sizes = sizes.slice(0, 2).map((calls) => calls.filter((c) => c.canvas === "main").map((c) => c.args[0].canvas));
  const colors = Array.from({ length: 12 }, (_, i) => [i, 0, 0, 1]), looks = colors.map((_, fill) => ({ fill }));
  const crowd = (n) => draw({ colors, looks, scene: ["group", Array.from({ length: n }, (_, i) => ["draw", 0, i])] });
  out.painted.crowds = [8, 12].map((n) => {
    const [, again, picture] = crowd(n);
    return { kept: picture.tints.length, canvases: new Set(again.map((c) => (c.canvas === "main" ? c.args[0].canvas : c.canvas))).size, made: again.filter((c) => c.name === "fillRect").length };
  });
  const shift = ["word", { is: "shift_color", every: 1, from: 0, to: 1 }, ["draw", 0, 0], [-20, -10, 40, 20]];
  const moving = it.picture({ looks: [{ fill_shift: true }], scene: shift });
  out.painted.shifts = [0, 0.25, 0.25].map((t) => it.draw(moving, { t }).filter((c) => c.name === "fillRect").map((c) => c.fields.fillStyle));
}

// A photo read stays while the next picture shows it, turned the same; and
// what image: answers is where it is read.
{
  const it = page(), here = [], images = (...list) => ({ images: list });
  const count = (tables, ...more) => { it.picture(tables, ...more); return it.images.length; };
  here.push(count({}), count({}), count(images({ id: A, src: url(A) }, { id: B, src: url(B) })), count({}), count(images({ id: A, src: url(A), turn: 3 })), count({}));
  const seen = [];
  const picture = it.picture({}, (src) => (seen.push(src), "blob:here"));
  it.came("blob:here", 80, 40);
  const nowhere = it.picture({}, () => null);
  out.kept = { here, seen, src: it.images.at(-2).src, drawn: names(it.draw(picture)), nowhere: [names(it.draw(nowhere)), "src" in it.images.at(-1)], said: it.said };
}

// One that cannot be read: a line in the console, a word to the player (which
// of the picture's photos it is, once though the sketch was saved again), and
// the rest of the picture. The one beside it comes as ever.
{
  const it = page(), heard = [], came = (e) => heard.push([e.type, e.target.id, picture.photos.indexOf(e.target)]);
  const tables = { images: [{ id: B, src: url(B) }, { id: A, src: url(A) }], shapes: [["image", 1, 40, 20], ["circle", 3]], looks: [{ own: true }, { fill: 0 }],
                   scene: ["group", [["draw", 0, 0], ["draw", 1, 1]]] };
  it.picture(tables, undefined, came);
  const picture = it.picture(tables, undefined, came);
  it.failed(url(A)); it.came(url(B), 80, 40);
  // A player opened later hears of it too, and one that does not ask does not mind.
  const later = [];
  it.window.setTimeout = (f, ms, ...more) => later.push([f, more]);
  let next = null;
  const told = [], nextCame = (e) => told.push([e.type === "load", e.target.id, next.photos.indexOf(e.target)]);
  next = it.picture(tables, undefined, nextCame); it.picture(tables);
  later.forEach(([f, more]) => f(...more));
  out.failed = { said: it.said, heard, drawn: names(it.draw(picture)), told };
}

// Clicks: its rectangle, there yet or not, and whatever is clear in it.
{
  const it = page(), scene = ["react", { turn: "click" }, ["place", [0, 1, -1, 0, 0, 0], ["draw", 0, 0]]]; // a quarter turned
  const picture = it.picture({ scene }), places = [[50, 50], [41, 31], [59, 69], [39, 50], [50, 29], [61, 50]];
  out.hits = [0, 1].map((there) => {
    if (there) it.came(url(A), 80, 40);
    it.draw(picture);
    return places.map((at) => picture.hit(...at).length);
  });
}

// As a window (its clear parts count, so by a layer), in a tile's, and
// through a round one (cut by its outline).
{
  const it = page(), tables = { looks: [{ own: true }, { fill: 0 }], shapes: [["image", 0, 40, 20], ["circle", 9]] };
  const through = (kind, window, inside) => ["look", { effects: [[kind, window]], region: [-20, -10, 40, 20] }, inside];
  const kinds = { photo: through("clip", ["draw", 0, 0], ["draw", 1, 1]), tile: through("tile", ["draw", 0, 0], ["draw", 1, 1]), round: through("clip", ["draw", 1, 1], ["draw", 0, 0]) };
  out.windows = Object.fromEntries(Object.entries(kinds).map(([name, scene]) => {
    const picture = it.picture({ ...tables, scene });
    it.came(url(A), 80, 40);
    const calls = it.draw(picture);
    return [name, calls.map((c) => c.fields.globalCompositeOperation).filter((op) => op && op !== "source-over")];
  }));
}

// A size of its own in each frame.
{
  const it = page(), reel = JSON.parse(fs.readFileSync(0, "utf8")), picture = it.picture(reel);
  it.came(reel.images[0].src, 80, 40);
  out.moving = [0, 0.5, 0.75].map((t) => it.draw(picture, { t }, reel.view[2]).map((c) => c.args.slice(1)));
}

process.stdout.write(JSON.stringify(out));
