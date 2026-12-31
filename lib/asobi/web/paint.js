/* asobi paint: draws a Canvas reel on a 2D canvas as lib/asobi/svg.rb draws it in
 * SVG. How and why: DESIGN.md section 16, "Canvas の描き手".
 *
 *   var picture = AsobiPaint.prepare(reel, image, came);   // a reel AsobiCheck.reel let through
 *   picture.draw(ctx, width, height, { grain: true, t: 12.5, drive: drive });
 *   picture.moving, picture.reacts, picture.hit(x, y);  // x, y in the last draw's W by H
 *   AsobiPaint.fit(view, width, height);  // [scale, x, y]: SVG's xMidYMid meet
 *
 * image(src): a photo's URL; came(event): one came, or cannot be read. draw's options:
 * view to fit instead of the reel's; filter: false blurs as without ctx.filter; t, the page's
 * clock; drive, each react's seconds or value; halt, when each toggle went off (Infinity, none: on);
 * beat, these three by an outside beat, for parts in beats (none: the same).
 */
(function (global) {
"use strict";

var TAU = 2 * Math.PI, GROUP = 0, DRAW = 1, MOVE = 2, LOOK = 3, WORD = 4, FRAMES = 5, REACT = 6, LATER = 7, HOLE = 8;
var ROOM = 16; // layers in use: ROOM canvases' pixels
var SMALL = 4; // the fallback blurs a copy made small enough to blur by SMALL pixels
var SIDE = 2048, MANY = 256, FONTS = 0; // for still letters
var FEW = 8; // words that move on layers of their own
var GENERIC = /^(serif|sans-serif|monospace|cursive|fantasy|system-ui|ui-.*)$/;
var CMDS = ["moveTo", "lineTo", "bezierCurveTo", "quadraticCurveTo", "closePath"], ARGS = [2, 2, 6, 4, 0];
var POOLS = [[], []], PHOTOS = [], POOL, M = new Float64Array(6), BOX = [0, 0, 0, 0], HOME = { ox: 0, oy: 0 }, BLACK = "rgba(0,0,0,1)", NONE = Object.freeze([]), HC, tile, filterBlurs;
var CALM = global.matchMedia && matchMedia("(prefers-reduced-motion: reduce)"), FACES = (global.document || global).fonts;
if (FACES) FACES.addEventListener("loadingdone", () => FONTS++);
var T, X, V = 0; // the reel's tracks, the frame of its life an item is in, tracks read so far

// ---- prepare: the reel's tables, and its scene as nodes { k: kind, ... }

function Picture(reel, image, came) {
  var p = this;
  p.paths = []; p.words = []; p.parts = []; p.tables = []; p.reacts = []; p.stack = []; p.res = []; p.tints = [];
  p.reel = reel; p.view = reel.view;
  start(p);
  PHOTOS = p.photos = (reel.images || []).map((o) => photo(o, image ? image(o.src) : o.src, came));
  p.shapes = reel.shapes.map(framed); p.bg = css(reel.background); p.looks = reel.looks.map((l) => dress(p, l));
  p.families = reel.fonts.map((names) => names.map((n) => (GENERIC.test(n) ? n : '"' + n + '"')).join(", "));
  p.cs = new Map(); p.K = new Float64Array(3); p.moving = false; p.ev = 2e5; p.nt = 0;
  p.scene = p.compile(reel.scene, null);
  p.reacts.forEach((r) => r.everys && (r.everys = [...r.everys]));
  p.at = [0, 0]; p.hv = []; p.drv = p.at.map(() => new Float64Array(p.reacts.length)); // the page's clock, the beat's
  p.hits = p.reacts.some((r) => r.turn === "click" || r.turn === "hover");
}

// A number, or track [k]'s at X: what has one is made anew for each X.
function num(v) {
  if (!Array.isArray(v) || v.length > 1) return v;
  var t = T["#"][v[0]], i = X | 0;
  V++;
  return (t[i] + ((t[i + 1] || 0) - t[i]) * (X - i)) / t.u;
}

function css(c) { return "rgba(" + c.map(num) + ")"; }
function hue(p, i) { return i >= 0 && css(p.reel.colors[i]); }

// A look: colours as CSS, gradients as their numbers, a shifting colour as true, a photo's own: false.
function dress(p, l) {
  var side = (k, g = l[k + "_gradient"]) => hue(p, l[k]) || (g >= 0 ? g : l[k + "_shift"] || null);
  return { f: !l.own && side("fill"), s: side("stroke"), w: num(l.width), x: X };
}

function framed(s) { return s[0] === "image" ? ["rect", s[2] / -2, s[3] / -2, s[2], s[3], 0, 0, s[1]] : s; }

// Photo o, read once (PHOTOS: the last picture's): turned, SIDE long at most, then half
// that and so on (a canvas drawn much smaller is jagged).
function photo(o, url, came) {
  var n = o.turn, k = url + n, q = PHOTOS.find((q) => q.k === k);
  if (!q) {
    q = new Image(); q.k = k; q.id = o.id; q.c = [];
    q.onload = () => {
      var i = q, s = Math.min(1, SIDE / i.width, SIDE / i.height), w, h, x, a, d, u;
      do {
        w = Math.ceil(i.width * s) || 1; h = Math.ceil(i.height * s) || 1; a = 1 - (n & 2); d = 1 - (n - 1 & 2); u = n > 4;
        x = u ? paper(h, w) : paper(w, h);
        x.imageSmoothingQuality = "high";
        x.setTransform(a * !u, d * u, a * u, d * !u, (u ? h : w) / 2, (u ? w : h) / 2);
        x.drawImage(i, w / -2, h / -2, w, h);
        q.c.push(i = x.canvas); n = 1; s = 0.5;
      } while (w * h > 999);
    };
    q.onerror = () => { q.no = 1; console.warn("asobi cannot read photo " + o.id); };
    if (url) q.src = url;
  }
  for (k of ["load", "error"]) q.addEventListener(k, came);
  if (q.no && came) setTimeout(came, 0, { target: q });
  return q;
}

// Node n for X: its transform, its shape and look.
function now(p, n) {
  var s = n.s, l = n.l, x;
  if (n.m) reset(n).m.forEach((m) => times(n, m));
  if (!T || n.k !== DRAW) return;
  if (T.Q[l] && ++V && p.looks[l].x !== X) p.looks[l] = dress(p, p.reel.looks[l]);
  if (T.H[s] && ++V && p.shapes[s].x !== X) {
    x = p.shapes[s] = framed(p.reel.shapes[s].map(num)); x.x = X; p.paths[s] = p.words[s] = 0;
    if (x[1].map) x[1] = x[1].map(num);
  }
}

// A transform is multiplied into the shape or transform below it; a part
// (use) gets one of its own. Marks as scan does (R as there).
Picture.prototype.compile = function (n, R) {
  var p = this, o = n[1], r;
  switch (n[0]) {
    case "draw": return reset({ k: DRAW, s: o, l: n[2], one: simple(p, o, n[2]) });
    case "group": for (r = []; r.length < o.length; ) r.push(p.compile(o[r.length], R)); return { k: GROUP, list: r };
    case "move": return place(p.compile(n[3], R), [1, 0, 0, 1, o, n[2]]);
    case "place": return place(p.compile(n[2], R), o);
    case "use": scan(p, (r = p.part(o)), R); return wrap(r);
    case "tiles": return { k: LOOK, n: p.compile(["group", o], R), alpha: 1, fx: [], op: "lighter" };
    case "later": return { k: LATER, s: o, n: p.compile(n[2], R) };
    case "hole": return { k: HOLE };
    case "react": // in a frames table, the same at the same place in each frame
      if ((r = p.fo && p.fo[p.fj++]) == null) r = p.reacts.push({ ...o, length: 0, everys: o.toggle && new Set, get is() { return told(p.reel, n[2]); } }) - 1, p.fo && (p.fo[p.fj - 1] = r);
      return { k: REACT, r: r, n: p.compile(n[2], p.reacts[r]) };
    case "frames": scan(p, (r = timed(p, { k: FRAMES, every: n[2], delay: n[3], room: n[4], T: p.table(o), x: n[5] && p.compile(n[5]) })), R); return r;
    case "word":
      lengthen(p, R, (r = timed(p, { k: WORD, o: o, every: o.every, delay: o.delay || 0, peak: o.peak, n: p.compile(n[2], null), room: n[3] })).every, r.w);
      if (o.is === "shift_color") r.C = [o.from, o.to, ...o.more || []].map((k) => ends(p, p.reel.colors[k]));
      return r;
  }
  return { k: LOOK, thin: !(o.effects || o.sheet || o.blend), n: p.compile(n[2], R), alpha: o.alpha || 1, sheet: o.sheet, blend: o.blend, room: o.region, // a look
    fx: (o.effects || []).map((x) => (cuts(p, x, 1) ? [x[0], p.compile(x[1], R)] : x)) };
};

// Node n's times in seconds: beats are of the reel's tempo, and by the beat's clock (w: 1).
function timed(p, n) {
  var b = n.every.beats, m = b && p.reel.tempo.bpm;
  n.w = b ? 1 : 0;
  if (b) n.every = b * 60 / m, n.delay = n.delay * 60 / m, n.peak = n.peak * 60 / m;
  return n;
}

// Node n's looks and motion in words, no table places.
function told(r, n) {
  var left = 99;
  return JSON.stringify(n, (k, v) => {
    var [a, b, c, d, , e] = v && v.map ? v : [];
    return /^(fill|stroke)$/.test(k) ? r.colors[v] : /effects|region|sheet|_/.test(k) || a >= 0 && b == null ? 0 :
      a === "draw" ? [r.shapes[b], r.looks[c]] : a === "use" ? left-- > 0 && [r.shared[b]] :
      a === "react" || a === "frames" ? [c, d, e] : v && v.is === "shift_color" ? 0 : v;
  });
}

// A shared part, made when first used (nothing where it uses itself).
Picture.prototype.part = function (i) {
  var p = this, s = p.parts[i], k = p.fo;
  if (!s) { p.parts[i] = { k: GROUP, list: [] }; p.fo = null; s = p.parts[i] = p.compile(p.reel.shared[i]); p.fo = k; }
  return s;
};

// A frames part's items, nodes there from frame a to z (a whole frame is one). A
// react is the one at its place in frame a (N: each frame's so far).
Picture.prototype.table = function (i) {
  var p = this, T = p.tables[i], k = p.fo, j = p.fj, f = p.reel.frames[i], N;
  if (T) return T;
  p.tables[i] = T = { n: f.n || f.length, on: f.between, items: [], at: [] }; p.fo = []; N = Array(T.n).fill(0);
  (f.items || f.map((x, i) => [i, i, x.length === 1 ? x[0] : ["group", x]])).forEach(([a, z, x]) => {
    p.fj = N[a];
    T.items.push({ a, z, n: p.compile(x) });
    for (x = p.fj - N[a]; x && a <= z; a++) N[a] += x;
  });
  p.fo = k; p.fj = j;
  return T;
};

function reset(n) { n.a = n.d = 1; n.b = n.c = n.e = n.f = 0; return n; }
function wrap(n) { return reset({ k: MOVE, n }); }

// Node n under transform m (n.m: all of them, for each X, when one has tracks).
function place(n, m) {
  if (n.k !== DRAW && n.k !== MOVE) n = wrap(n);
  if (n.m || m.some(Array.isArray)) (n.m = n.m || [[n.a, n.b, n.c, n.d, n.e, n.f]]).push(m);
  else times(n, m);
  return n;
}

function times(n, m) {
  var { a, b, c, d, e, f } = n, A = num(m[0]), B = num(m[1]), C = num(m[2]), D = num(m[3]);
  n.a = A * a + C * b; n.b = B * a + D * b; n.c = A * c + C * d; n.d = B * c + D * d;
  n.e = A * e + C * f + num(m[4]); n.f = B * e + D * f + num(m[5]);
}

// Is shape s (2; of words, one letter with no accent: true) filled or lined in one colour?
function simple(p, s, l) {
  l = p.looks[l]; s = p.shapes[s];
  return (l.f === null) !== (l.s === null) && typeof (l.f === null ? l.s : l.f) !== "number" &&
    (s[0] !== "text" ? 2 : s[1].length === 1 && !/[^\P{M}\u3099\u309a]/u.test(s[1].normalize("NFD")));
}

// Does n, see-through, need a layer? Not one simple shape, nor some 2 pixels apart (none is drawn on
// twice), nor what moves them, nor frames (walk asks again below).
function thick(p, n, a, b, c, d) {
  var m = n;
  while (m.n && (m.k !== LOOK || m.thin)) m = m.n;
  return m.k ? m.k === DRAW && !m.one : !(gap(p, m) > (m === n ? 1.5 * Math.hypot(a, b, c, d) / Math.abs(a * d - b * c) : 0));
}

// The least distance between group n's shapes, in its units, kept with its box; 0: they may touch, or it
// is not known (over 64, not simple, words).
function gap(p, n) {
  var box = bounds(p, n), L = n.list, g = 0, i, j;
  if (!box || box.gap >= 0) return box && box.gap;
  if (L.length <= 64 && L.every((x) => x.one > 1)) {
    L = L.map((x) => { now(p, x); // their boxes, turned: the centre, half of each side
      var q = extent(p.shapes[x.s], p.looks[x.l]), u = (q[0] + q[2]) / 2, v = (q[1] + q[3]) / 2, w = q[2] - u, h = q[3] - v;
      return [x.a * u + x.c * v + x.e, x.b * u + x.d * v + x.f, x.a * w, x.b * w, x.c * h, x.d * h];
    });
    for (g = Infinity, i = L.length; i--; ) for (j = i; g && j--; ) g = Math.min(g, apart(L[i], L[j]));
  }
  return (box.gap = g);
}

// The distance between boxes q and r, seen along their sides.
function apart(q, r) {
  var S = [...q.slice(2), ...r.slice(2)], m = 0, i, j, w, wide = (x, y) => Math.abs(x * S[i + 1] - y * S[i]);
  for (i = 0; i < 8; i += 2) {
    w = wide(q[0] - r[0], q[1] - r[1]);
    for (j = 0; j < 8; j += 2) w -= wide(S[j], S[j + 1]);
    m = Math.max(m, w / Math.hypot(S[i], S[i + 1]) || 0);
  }
  return m;
}

// Marks p.moving and each react's length (the longest every it drives; beats, of those in
// beats; a toggle's everys, those below 0, 200,000 in all). R: the react above (undefined: not
// known yet), or for a frames node's child, the reacts around its holes (each once).
function scan(p, n, R) {
  var k = n.k, x = n.fx, T = n.T, q;
  if (k === DRAW || n.sc === R) return;
  n.sc = R;
  if (k === WORD || k === FRAMES) { lengthen(p, R, n.every, n.w); R = null; }
  if (k === REACT) R = p.reacts[n.r];
  if (k === HOLE && (q = p.ft)) { if (R) q.hr.add(R); else q.hn = 1; }
  if (T && !T.hr) { T.hr = new Set; q = p.ft; p.ft = T; T.items.forEach((f) => scan(p, f.n, null)); p.ft = q; }
  if (T && n.x) { if (T.hn) scan(p, n.x, null); if (T.hr.size) scan(p, n.x, { length: 0, of: T.hr, everys: [...T.hr].some((r) => r.everys) && new Set }); }
  if (x) x.forEach((e) => e[1].k >= 0 && scan(p, e[1], R));
  if (n.list) n.list.forEach((c) => scan(p, c, R));
  if (n.n) scan(p, n.n, R);
}

function lengthen(p, R, e, w) { // (e as it is: a new one is slow)
  var s = R && p.ev > 0 && R.everys, f = w ? "beats" : "length", k = w ? -e : e;
  if (R === null) p.moving = true;
  else if (R && (!(R[f] >= e) || s && !s.has(k))) {
    if (!(R[f] >= e)) R[f] = e;
    if (s) s.add(k), p.ev--;
    if (R.of) R.of.forEach((r) => lengthen(p, r, e, w));
  }
}

// The box [x0, y0, x1, y1] node n draws in at X, in its parent's coordinates (null: not known).
function bounds(p, n) {
  var v = V, k = n.k, box = n.box, q = n.room, i;
  if (box !== undefined && (!n.v || n.x0 === X)) { V += n.v; return box; } // (v: the tracks it read)
  now(p, n); box = nowhere();
  if (q) q = q.map(num), box = [q[0], q[1], q[0] + q[2], q[1] + q[3]];
  else if (k === GROUP) for (i = 0; i < n.list.length && box; i++) box = (q = bounds(p, n.list[i])) && spread(box, q, 1, 0, 0, 1, 0, 0);
  else if (k === DRAW) spread(box, extent(p.shapes[n.s], p.looks[n.l]), n.a, n.b, n.c, n.d, n.e, n.f);
  else if (k === MOVE) box = (q = bounds(p, n.n)) && spread(box, q, n.a, n.b, n.c, n.d, n.e, n.f);
  else box = k === HOLE ? null : bounds(p, n.n);
  n.x0 = X; n.v = V - v;
  return (n.box = box);
}

function nowhere() { return [Infinity, Infinity, -Infinity, -Infinity]; }

// Grows box by the corners of q under the matrix a ... f.
function spread(box, q, a, b, c, d, e, f) {
  for (var i = 0; i < 4 && q[0] <= q[2]; i++) grow(box, q[i & 1 ? 2 : 0], q[i & 2 ? 3 : 1], a, b, c, d, e, f);
  return box;
}

function grow(box, x, y, a, b, c, d, e, f) {
  if (a !== undefined) { var X = a * x + c * y + e; y = b * x + d * y + f; x = X; }
  if (x < box[0]) box[0] = x;
  if (x > box[2]) box[2] = x;
  if (y < box[1]) box[1] = y;
  if (y > box[3]) box[3] = y;
}

// A shape's box with half its line around; words are guessed large.
function extent(sh, look) {
  var r = sh[1], w = look.s === null ? 0 : look.w / 2, q = nowhere(), i, j;
  if (sh[0] === "path") {
    for (i = 0; i < r.length; i += 1 + ARGS[r[i]]) for (j = i + 1; j < i + ARGS[r[i]]; j += 2) grow(q, r[j], r[j + 1]);
  } else if (sh[0] === "rect") q = [r, sh[2], r + sh[3], sh[2] + sh[4]];
  else if (sh[0] === "text") { i = r.length * (sh[2] * 1.3 + Math.abs(sh[8] || 0)); q = [sh[5] - i, sh[6] - 1.5 * sh[2], sh[5] + i, sh[6] + 1.5 * sh[2]]; }
  else q = [-r, -(sh[2] || r), r, sh[2] || r]; // a circle or an ellipse
  return [q[0] - w, q[1] - w, q[2] + w, q[3] + w];
}

Picture.prototype.path = function (s) {
  var sh = this.shapes[s], P = this.paths[s], r = sh[1], i, j;
  if (P) return P;
  P = this.paths[s] = new Path2D();
  P.rule = sh[2] === "evenodd" ? "evenodd" : "nonzero";
  if (sh[0] === "circle") { P.arc(0, 0, r, 0, TAU); P.closePath(); } // closed, as SVG's circle is, so a thin line is the same hairline
  else if (sh[0] === "ellipse") { P.ellipse(0, 0, r, sh[2], 0, 0, TAU); P.closePath(); }
  else if (sh[0] === "rect") P.rect(r, sh[2], sh[3], sh[4]);
  else for (i = 0; i < r.length; i = j) { j = i + 1 + ARGS[r[i]]; P[CMDS[r[i]]].apply(P, r.slice(i + 1, j)); }
  return P;
};

// ---- the clock (DESIGN.md section 16, "時計の部品"): Ruby's formulas, in Ruby's order

// Where part n is in its loop (Motion.phase): on the page clock less the laters
// above, or as the react above drives it less the laters between.
function phase(p, n) {
  var r = p.rd, R = p.reacts[r], k = n.w, v = p.drv[k][r], L = p.lag - p.rl, q;
  if (r < 0) q = p.at[k] - p.lag;
  else if (R.turn === "value") { q = v * (n.peak || n.every) - L; if (!n.delay && !L) return q / n.every; }
  else if (R.toggle) q = (v >= Math.ceil(p.hv[k][r] / n.every - 1e-9) * n.every ? 0 : v) - L; // on, or off to its loop's end
  else q = (R.turn === "hover" && !R.once || v <= n.every ? v : 0) - L; // click, key and beat: once, then at rest
  q = (q - n.delay) / n.every;
  q -= Math.floor(q);
  return q >= 1e-9 && q <= 1 - 1e-9 ? q : 0;
}

// The frame shown: floor(phase x count), a value's phase x (count - 1), not yet rounded. The
// 1e-6: at the time a frame was made for, that frame, not the one before.
function frame(p, n, count) {
  var r = p.rd, u = phase(p, n); u = r >= 0 && p.reacts[r].turn === "value" ? u * (count - 1) : Math.floor(u * count + 1e-6);
  return u > 0 ? Math.min(u, count - 1) : 0;
}

function swell(u) { return (1 - Math.cos(TAU * u)) / 2; }

// ease: how far a leg has gone at x (0 to 1), by name; trip: out and back.
function ease(k, x) {
  return k === "linear" ? x : k === "snap" ? 1 - (1 - Math.min(1, 4 * x)) ** 3 : k === "bounce" ? (x *= 2.75) < 1 ? x * x
    : x < 2 ? (x -= 1.5) * x + 0.75 : x < 2.5 ? (x -= 2.25) * x + 0.9375 : (x -= 2.625) * x + 0.984375 : (1 - Math.cos(Math.PI * x)) / 2;
}
function trip(k, u) { return u < 0.5 ? ease(k, 2 * u) : 1 - ease(k, 2 * u - 1); }
function tidy(v) { return Math.abs(v) < 1e-12 ? 0 : v; }

// A word: its picture under [A, B, -B, A, X, Y], see-through or in a colour.
function word(p, n, a, b, c, d, e, f, t) {
  var o = n.o, u = phase(p, n), k = o.ease, keep = p.rd, A = 1, B = 0, D, X = 0, Y = 0, g = 0, s;
  p.rd = -1; // below a part: the page clock
  switch (o.is) {
    case "spin": g = (o.clockwise === false ? -360 : 360) * (k ? ease(k, u) : u); break;
    case "sway": g = o.by * (k ? 2 * trip(k, u) - 1 : Math.sin(TAU * u)); break;
    case "pulse": s = k ? trip(k, u) : swell(u); A = 1 + (o.to - 1) * s; if (o.height !== undefined) D = 1 + (o.height - 1) * s; break;
    case "orbit": s = 360 * (k ? ease(k, u) : u) * Math.PI / 180; X = tidy(o.radius * Math.sin(s)); Y = tidy(-o.radius * Math.cos(s)); break;
    case "bounce": Y = k ? -o.height * trip(k, u) : -o.height * 4 * u * (1 - u); break;
    case "drift": s = k ? trip(k, u) : swell(u); X = o.dx * s; Y = o.dy * s; break;
    case "shift_color": // out and back; with more colours, each to the next in turn
      s = p.sh; D = n.C; g = D.length;
      p.sh = g > 2 ? (u *= g, B = Math.min(u | 0, g - 1), mix(p, D[B], D[(B + 1) % g], ease(k, u - B))) : mix(p, D[0], D[1], k ? trip(k, u) : swell(u));
      walk(p, n.n, a, b, c, d, e, f, t); p.sh = s; p.rd = keep; return;
    default: // fade and flash, rounded as Ruby rounds them (CALM: a flash a quarter as far, from its bright side)
      s = o.is === "flash" ? (s = u === 0 ? o.from : o.from + (o.to - o.from) * (k ? 1 - ease(k, u) : (1 - u) ** 2), CALM && CALM.matches ? (s + 3 * Math.max(o.from, o.to)) / 4 : s)
        : (s = k ? trip(k, u) : swell(u), o.from === undefined ? 1 - (1 - o.to) * s : o.from + (o.to - o.from) * s);
      alpha(p, n, Math.round(s * 1e9) / 1e9, a, b, c, d, e, f, t);
      p.rd = keep;
      return;
  }
  if (g) { g = g * Math.PI / 180; A = tidy(Math.cos(g)); B = tidy(Math.sin(g)); }
  if (D === undefined) D = A;
  s = p.go; p.go = true;
  walk(p, n.n, a * A + c * B, b * A + d * B, c * D - a * B, d * D - b * B, a * X + c * Y + e, b * X + d * Y + f, t);
  p.go = s; p.rd = keep;
}

// Node n's child see-through by s: what it draws gets it (p.al); nothing at 0.
function alpha(p, n, s, a, b, c, d, e, f, t) {
  var al = p.al;
  if (t && !(s > 0)) return;
  p.al = al * s; walk(p, n.n, a, b, c, d, e, f, t); p.al = al;
  if (t && t.ga !== al) t.ctx.globalAlpha = t.ga = al;
}

// Color.mix (color.rb) of colours A and B at u.
function mix(p, A, B, u) {
  var wa = (1 - u) * A[3], wb = u * B[3], l, c, h, x, y, z;
  if (u <= 0 || u >= 1) return (u <= 0 ? A : B)[7];
  if (!(wa + wb > 0)) { wa = 1 - u; wb = u; }
  l = (wa * A[4] + wb * B[4]) / (wa + wb);
  z = wa * A[5] + wb * B[5]; c = z / (wa + wb);
  h = B[6] - A[6]; // the short way round
  if (h > Math.PI) h -= TAU;
  if (h <= -Math.PI) h += TAU;
  h = z > 0 ? A[6] + h * wb * B[5] / z : A[6];
  x = c * Math.cos(h); y = c * Math.sin(h);
  c = (l + 0.3963377774 * x + 0.2158037573 * y) ** 3; h = (l - 0.1055613458 * x - 0.0638541728 * y) ** 3; z = (l - 0.0894841775 * x - 1.291485548 * y) ** 3;
  return color(p, srgb(4.0767416621 * c - 3.3077115913 * h + 0.2309699292 * z), srgb(-1.2684380046 * c + 2.6097574011 * h - 0.3413193965 * z),
    srgb(-0.0041960863 * c - 0.7034186147 * h + 1.707614701 * z), A[3] + (B[3] - A[3]) * u);
}

function srgb(v) { v = Math.min(1, Math.max(0, v)); return (v <= 0.0031308 ? 12.92 * v : 1.055 * v ** (1 / 2.4) - 0.055) * 255; }
function linear(v) { return v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4; }

// A colour: [r, g, b, a, Oklab's L, C, h, CSS].
function ends(p, k) {
  var r = linear(k[0] / 255), g = linear(k[1] / 255), b = linear(k[2] / 255);
  var l = Math.cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b), m = Math.cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b),
    s = Math.cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b), x = 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s,
    y = 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s;
  return [...k, 0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s, Math.hypot(x, y), Math.atan2(y, x), color(p, ...k)];
}

// A colour as CSS, rounded as Ruby writes it, made once.
function color(p, r, g, b, a) {
  r = Math.round(r); g = Math.round(g); b = Math.round(b); a = a < 1 ? Math.round(a * 1000) : 1000;
  var k = (r * 256 + g) * 256 + b, m = p.cs.get(k), s;
  if (!m) { if (p.cs.size > 4095) p.cs.clear(); p.cs.set(k, (m = new Map())); }
  if (!(s = m.get(a))) m.set(a, (s = "rgba(" + r + "," + g + "," + b + "," + a / 1000 + ")"));
  return s;
}

// ---- draw

// A context, what was last set on it (to set nothing twice), and where its
// pixel 0, 0 lies on the canvas.
function Target(ctx) { this.ctx = ctx; this.canvas = ctx.canvas; this.ox = this.oy = 0; this.op = "source-over"; fresh(this); }
function fresh(t) {
  t.fill = t.stroke = t.font = t.align = t.gap = null; t.width = -1; t.flat = false;
  t.ctx.lineJoin = t.ctx.lineCap = "round"; t.ctx.textBaseline = "alphabetic"; t.ctx.direction = "ltr"; t.ctx.globalAlpha = t.ga = 1;
}
function home(t) { t.ctx.setTransform(1, 0, 0, 1, 0, 0); t.flat = true; }
function mode(t, op) { t.ctx.globalCompositeOperation = op; }

// The walk's state at the scene.
function start(p) {
  X = 0; T = p.reel.T; p.lag = p.rl = 0; p.rd = -1; p.al = 1; p.sh = BLACK; p.fr = null; p.go = p.win = p.got = false; p.stack.length = 0;
  if (p.came !== FONTS) { p.came = FONTS; p.words = []; p.sheet = null; } // as another font had them
}

Picture.prototype.draw = function (ctx, width, height, options) {
  var p = this, o = options || {}, v = o.view || p.view, w = p.view, K = p.K, i, at;
  var t = p.T && p.T.ctx === ctx ? p.T : (p.T = new Target(ctx));
  if (t.rf === undefined) t.rf = (at = ctx.getContextAttributes && ctx.getContextAttributes()) && at.willReadFrequently ? 1 : 0;
  POOL = POOLS[t.rf]; // layers drawn where the canvas is
  fit(v, width, height, K);
  p.W = width; p.H = height; p.far = Math.hypot(width, height); p.room = ROOM * width * height; p.m = 0;
  p.few = !(p.slid > FEW); p.slid = 0;
  p.filter = o.filter !== false && blurs();
  [o, o.beat || o].forEach((o, k) => {
    p.at[k] = +o.t || 0; p.hv[k] = o.halt || NONE;
    for (i = p.reacts.length; i--; ) p.drv[k][i] = o.drive && +o.drive[i] || 0;
  });
  p.ok = Math.min(v[2], v[3], w[2], w[3]) > 0 && isFinite(K[0] + K[1] + K[2]); // an empty view: nothing (as in SVG)
  start(p);
  ctx.save();
  fresh(t); home(t);
  mode(t, "source-over");
  ctx.clearRect(0, 0, width, height);
  if (p.ok) {
    ctx.fillStyle = p.bg; // on the reel's view only (svg.rb's rect)
    ctx.fillRect(w[0] * K[0] + K[1], w[1] * K[0] + K[2], w[2] * K[0], w[3] * K[0]);
    walk(p, p.scene, K[0], 0, 0, K[0], K[1], K[2], t);
    keep(p, K[0]);
    if (o.grain && p.reel.grain > 0) grain(p, t, K[0]);
  }
  ctx.restore();
};

// The reacts around the topmost shape drawn at x, y (what plays once: at rest), inside out (section 16).
Picture.prototype.hit = function (x, y) {
  var p = this, K = p.K;
  p.res.length = 0;
  if (p.ok && p.hits) { start(p); p.reacts.forEach((r, i) => r.once && (p.drv[0][i] = p.drv[1][i] = 0)); p.hx = x; p.hy = y; walk(p, p.scene, K[0], 0, 0, K[0], K[1], K[2], null); }
  return p.res.length ? p.res.slice() : NONE;
};

function fit(view, width, height, k) {
  k = k || [];
  k[0] = Math.min(width / view[2], height / view[3]);
  k[1] = (width - view[2] * k[0]) / 2 - view[0] * k[0]; k[2] = (height - view[3] * k[0]) / 2 - view[1] * k[0];
  return k;
}

// Draws node n on target t under the matrix a ... f (to the canvas's pixels); with no target, looks for a hit.
function walk(p, n, a, b, c, d, e, f, t) {
  var k = n.k, i, q, s, r, u, g = p.go;
  if (!t && (p.got || (q = bounds(p, n)) && !over(p, q, a, b, c, d, e, f))) return;
  now(p, n);
  if (t && p.al < 1 && thick(p, n, a, b, c, d)) return look(p, { n, alpha: 1, fx: NONE }, a, b, c, d, e, f, t);
  if (k === DRAW) return t ? shape(p, n, a, b, c, d, e, f, t) : test(p, n, a, b, c, d, e, f);
  if (k === MOVE) {
    p.go = g || n.m;
    walk(p, n.n, a * n.a + c * n.b, b * n.a + d * n.b, a * n.c + c * n.d, b * n.c + d * n.d, a * n.e + c * n.f + e, b * n.e + d * n.f + f, t);
    return void (p.go = g);
  }
  if (k === GROUP) { for (q = n.list, i = q.length; i-- && !p.got; ) walk(p, q[t ? q.length - 1 - i : i], a, b, c, d, e, f, t); return; }
  if (k === LOOK) return look(p, n, a, b, c, d, e, f, t);
  if (k === WORD) return word(p, n, a, b, c, d, e, f, t);
  if (k === LATER) { s = p.lag; p.lag = s + n.s; walk(p, n.n, a, b, c, d, e, f, t); p.lag = s; return; }
  if (k === REACT) { // the first words and frames below it are its parts
    s = p.rd; r = p.rl; p.rd = n.r; p.rl = p.lag; p.stack.push(n.r);
    walk(p, n.n, a, b, c, d, e, f, t);
    p.stack.pop(); p.rd = s; p.rl = r;
    return;
  }
  if (k === FRAMES) {
    r = n.T; u = frame(p, n, r.n); k = Math.round(u); if (!r.on) u = k;
    i = k >> 6; // 64 frames' items
    q = (r.at[i] || (r.at[i] = r.items.filter((x) => x.a >> 6 <= i && x.z >> 6 >= i))).filter((x) => x.a <= k && x.z >= k);
    if (t && p.al < 1 && q.length > 1) return look(p, { n, alpha: 1, fx: NONE }, a, b, c, d, e, f, t);
    s = p.rd; p.rd = -1; n.up = p.fr; p.fr = n; n.X = X;
    if (!t) q.reverse();
    for (r of q) if (!p.got) X = Math.min(Math.max(u, r.a), r.z) - r.a, p.go = g || r.z - r.a < n.T.n - 1, walk(p, r.n, a, b, c, d, e, f, t);
    p.go = g; p.fr = n.up; p.rd = s; X = n.X;
    return;
  }
  if ((q = p.fr) && q.x) { s = X; X = q.X; p.fr = q.up; walk(p, q.x, a, b, c, d, e, f, t); p.fr = q; X = s; } // a hole: the frames node's child
}

// Shape n's matrix on target t, into M: false when it is flat or too large (SVG draws nothing then).
function under(n, a, b, c, d, e, f, t) {
  var A = M[0] = a * n.a + c * n.b, B = M[1] = b * n.a + d * n.b, C = M[2] = a * n.c + c * n.d, D = M[3] = b * n.c + d * n.d;
  M[4] = a * n.e + c * n.f + e - t.ox; M[5] = b * n.e + d * n.f + f - t.oy;
  return A * D - B * C !== 0 && isFinite(A * D - B * C + M[4] + M[5]);
}

function shape(p, n, a, b, c, d, e, f, t) {
  if (!under(n, a, b, c, d, e, f, t)) return;
  var ctx = t.ctx, look = p.looks[n.l], sh = p.shapes[n.s], kind = sh[0], A = M[0], B = M[1], C = M[2], D = M[3], r = sh[1], rect = kind === "rect", path;
  var F = look.f === true ? p.sh : look.f, S = look.s === true ? p.sh : look.s, q = rect && F !== null && p.photos[sh[7]];
  if (q && !(q = q.c.filter((c, i) => !i || Math.min(c.width / sh[3], c.height / sh[4]) >= size(M)).pop())) return; // on its way
  if (t.ga !== p.al) ctx.globalAlpha = t.ga = p.al;
  if (S === null && !q && typeof F === "string" && (kind === "circle" ? A === D && B === -C : rect && !B && !C && A > 0 && D > 0)) {
    if (!t.flat) home(t); // only moved, sized and turned, in one colour: drawn where it lands
    fill(p, t, F);
    if (rect) { // (what a size makes too large to be a number is not drawn)
      if (isFinite(M[4] + r * A + M[5] + sh[2] * D + sh[3] * A + sh[4] * D)) ctx.fillRect(M[4] + r * A, M[5] + sh[2] * D, sh[3] * A, sh[4] * D);
    } else if (isFinite((r *= B ? Math.sqrt(A * A + B * B) : Math.abs(A)))) { ctx.beginPath(); ctx.arc(M[4], M[5], r, 0, TAU); ctx.fill(); }
    return;
  }
  if (kind === "text" && still(p, n, t, F, S)) return;
  if (kind === "text" && goes(p, n)) return slide(p, n.s, t, M, F, S, look.w);
  ctx.setTransform(A, B, C, D, M[4], M[5]);
  t.flat = false;
  if (kind === "text") return words(p, n.s, t, size(M), F, S, look.w);
  path = rect || p.path(n.s); // a rect as SVG draws one: fillRect
  if (q) ctx.drawImage(F === false ? q : tint(p, q, F, sh), r, sh[2], sh[3], sh[4]);
  else if (F !== null) {
    fill(p, t, F);
    if (path === true) ctx.fillRect(r, sh[2], sh[3], sh[4]);
    else ctx.fill(path, path.rule);
  }
  if (S !== null) {
    stroke(p, t, S, look.w);
    if (path === true) ctx.strokeRect(r, sh[2], sh[3], sh[4]);
    else ctx.stroke(path);
  }
}

// Canvas q in F, a colour or shape sh's gradient: 8 are kept.
function tint(p, q, F, sh) {
  var L = p.tints, g = F >= 0 && sh, t, c;
  if (g) F = gradient(p, p.T, F);
  t = L.find((t) => t.q === q && t.F === F && t.g === g);
  if (!t) {
    L.push(t = L[7] ? L.shift() : new Target(paper(1, 1)));
    c = t.canvas; c.width = q.width; c.height = q.height; fresh(t);
    t.q = q; t.F = F; t.g = g;
    t.ctx.drawImage(q, 0, 0);
    t.ctx.setTransform(c.width / sh[3], 0, 0, c.height / sh[4], c.width / 2, c.height / 2);
    cover(p, t, "source-in", F, ...sh.slice(1, 5));
  }
  return t.canvas;
}

function fill(p, t, v) {
  if (typeof v === "number") v = gradient(p, t, v);
  if (t.fill !== v) t.ctx.fillStyle = t.fill = v;
}

function stroke(p, t, v, w) {
  if (typeof v === "number") v = gradient(p, t, v);
  if (t.stroke !== v) t.ctx.strokeStyle = t.stroke = v;
  if (t.width !== w) t.ctx.lineWidth = t.width = w;
}

// A gradient of the reel, made once for a context (and X); with no length, its last colour (as in SVG).
function gradient(p, t, i) {
  if (t.pic !== p) { t.pic = p; t.grads = []; }
  var g = t.grads[i], d, stops, j;
  if (g && (!T || !T.G[i] || g.x === X)) return g;
  d = p.reel.gradients[i].map(num); stops = d[d.length - 1];
  if (d[0] === "radial" ? !(d[3] > 0) : d[1] === d[3] && d[2] === d[4]) g = hue(p, stops[stops.length - 1]);
  else {
    g = d[0] === "radial" ? t.ctx.createRadialGradient(d[1], d[2], 0, d[1], d[2], d[3]) : t.ctx.createLinearGradient(d[1], d[2], d[3], d[4]);
    for (j = 0; j < stops.length; j++) g.addColorStop(j / (stops.length - 1), hue(p, stops[j]));
    g.x = X;
  }
  return (t.grads[i] = g);
}

function size(m) { return Math.sqrt((m[0] * m[0] + m[1] * m[1] + m[2] * m[2] + m[3] * m[3]) / 2); }

// v more between letters, which a new font does not take back (Safari before 18.4 has none).
function space(t, v) { if (t.gap !== (v = v || 0)) t.ctx.letterSpacing = (t.gap = v) + "px"; }

// Words s at k pixels a unit, measured once: [k, the baseline's move (by the font's lines in whole pixels, as
// Chrome's SVG), align, font, width, ascent, descent, the ink's box, how much wider or not it is drawn, that width].
function metrics(p, s, k, t) {
  var sh = p.shapes[s], o = sh[4], w = p.words[s], m, up, down, x = sh[5], y, z = w && w[9], h;
  if (!w || w[0] !== k) {
    t.font = null; h = sh[7] ? sh[7] + " " : "";
    t.ctx.font = h + sh[2] * k + "px " + p.families[sh[3]];
    space(t, sh[8] * k);
    t.ctx.textAlign = t.align = /left/.test(o) ? "left" : /right/.test(o) ? "right" : "center";
    m = t.ctx.measureText(sh[1]);
    up = Math.round(m.fontBoundingBoxAscent); down = Math.round(m.fontBoundingBoxDescent);
    o = (/^top/.test(o) ? up : /^bottom/.test(o) ? 0 : (up - down) / 2) / k; y = sh[6] + o;
    w = p.words[s] = [k, o, t.align, h + sh[2] + "px " + p.families[sh[3]], m.width / k, up / k, down / k,
      [x - m.actualBoundingBoxLeft / k, y - m.actualBoundingBoxAscent / k, x + m.actualBoundingBoxRight / k, y + m.actualBoundingBoxDescent / k]];
    if (!z) t.ctx.font = w[3], space(t, sh[8]), z = t.ctx.measureText(sh[1]).width;
    w[8] = Math.abs(z - w[4]); w[9] = z;
  }
  return w;
}

function words(p, s, t, k, F, S, lw) {
  var ctx = t.ctx, sh = p.shapes[s], w = metrics(p, s, k, t);
  if (t.font !== w[3]) ctx.font = t.font = w[3];
  if (t.align !== w[2]) ctx.textAlign = t.align = w[2];
  space(t, sh[8]);
  if (F !== null) { fill(p, t, F); ctx.fillText(sh[1], sh[5], sh[6] + w[1]); }
  if (S !== null) { stroke(p, t, S, lw); ctx.strokeText(sh[1], sh[5], sh[6] + w[1]); }
}

function goes(p, n) { return p.go || n.m || T && T.H[n.s]; } // do words n move?

// Words s that move, under m. Chrome puts level ones (leaning less than 1 in 2048) on whole pixels,
// hopping. A FEW go there on a layer, and it the rest of the way (0.1 ms each); more lean, and hop by quarters.
function slide(p, s, t, m, F, S, lw) {
  var sh = p.shapes[s], k = 999 / sh[2], w = metrics(p, s, k, t), y = sh[6] + w[1], [a, b, c, d, e, f] = m, L, g, u, v;
  e += t.ox; f += t.oy;
  if (Math.min(Math.abs(a), Math.abs(b)) < 5e-4) {
    if (p.slid++ < FEW && p.few) {
      g = (S === null ? 0 : lw / 2) + 2 / size(m) + w[8];
      L = layer(p, w[7].map((v, i) => i < 2 ? v - g : v + g), 0, a, b, c, d, e, f);
    }
    if (L) {
      u = Math.abs(b) < 5e-4 ? 0 : a * sh[5] + c * y + e; v = Math.abs(a) < 5e-4 ? 0 : b * sh[5] + d * y + f;
      e -= u -= Math.round(u); f -= v -= Math.round(v);
    } else if (size(m) < 0.1); // (seen)
    else if (Math.abs(a) < 5e-4) a = 5e-4;
    else b = 5e-4;
  }
  g = L || t;
  g.ctx.setTransform(a, b, c, d, e - g.ox, f - g.oy);
  g.flat = false;
  words(p, s, g, k, F, S, lw);
  if (L) { L.ox += u; L.oy += v; home(t); copy(t, L); release(p, L); }
}

// ---- still letters, copied from a sheet (DESIGN.md section 18): in Chrome one at its own angle takes 50 us

// Copies words n (under M) from the sheet; false: to be drawn (and as the last time: they go on it after
// the frame). Counts words at another angle or size than the last.
function still(p, n, t, F, S) {
  var o = p.sheet, s = p.shapes[n.s], i, v, x, same;
  if (S !== null || typeof F !== "string") return false;
  if (M[0] !== p.A) { p.A = M[0]; p.nt++; }
  if (!o) return false;
  v = n.at || (n.at = { m: [], wait: 0 }); same = v.F === F && v.s === s;
  for (i = 0; i < 6; i++) {
    x = M[i] + (i > 4 ? t.oy : i > 3 ? t.ox : 0); // on the canvas, whatever the layer
    if (v.m[i] !== x) { v.m[i] = x; same = false; }
  }
  if (!same) {
    if (v.on === o) { o.gone++; if (v.seen) v.wait++; } // never copied: must stay longer next time
    v.F = F; v.s = s; v.on = v.seen = 0; v.go = goes(p, n);
  } else if (v.on === o) {
    v.seen = v.wait = 0;
    if (!t.flat) home(t);
    t.ctx.drawImage(p.L.canvas, v.x, v.y, v.w, v.h, v.X - t.ox, v.Y - t.oy, v.w, v.h);
  } else if (++v.seen > v.wait && o.y < SIDE) o.next.push(n);
  return v.on === o;
}

// After a frame at k pixels a unit (Chrome copies whole a sheet changed between copies): a sheet if it had
// MANY, another at a new size and when full of words gone. Those that stayed go on it in rows, as far from
// whole pixels as on the canvas; not large ones, nor small ones the browser draws wider than measured.
function keep(p, k) {
  var o = p.sheet, L = p.L, r = p.slid, n, v, m, s, q, d, X, Y, w, h;
  if (p.nt >= MANY && (!o || o.k !== k || o.y >= SIDE && 2 * o.gone > o.n)) o = p.sheet = { k: k, next: [], x: 0, y: 0, row: 0, n: 0, gone: 0 };
  p.nt = 0;
  if (o && !o.n && o.next.length) { // the first
    if (L) release(p, L);
    p.room = Infinity; // (draw sets it)
    L = p.L = acquire(p, 0, 0, SIDE, SIDE);
    L.canvas.oncontextlost = L.canvas.oncontextrestored = () => (p.sheet = null); // (blank then)
  }
  p.slid = FEW; // on the sheet all lean: a layer ends where the canvas does
  while (o && (n = o.next.pop())) {
    v = n.at; m = v.m; s = v.s; d = size(m); k = v.go ? 999 / s[2] : d; q = metrics(p, n.s, k, L);
    d *= q[8];
    q = spread(nowhere(), q[7], ...m);
    X = Math.floor(q[0]) - 2; Y = Math.floor(q[1]) - 2; w = Math.ceil(q[2]) + 2 - X; h = Math.ceil(q[3]) + 2 - Y;
    if (!(v.seen && d < 1 && w > 0 && w <= 256 && h <= 256)) { v.seen = -Infinity; continue; }
    if (o.x + w > SIDE) { o.x = 0; o.y += o.row; o.row = 0; }
    if (o.y + h > SIDE) { o.y = SIDE; continue; }
    m = [m[0], m[1], m[2], m[3], m[4] - X + o.x, m[5] - Y + o.y];
    L.ctx.setTransform(...m);
    if (v.go) slide(p, n.s, L, m, v.F, null, 0); else
    words(p, n.s, L, k, v.F, null);
    v.on = o; v.X = X; v.Y = Y; v.x = o.x; v.y = o.y; v.w = w; v.h = h;
    o.x += w; o.row = Math.max(o.row, h); o.n++;
  }
  p.slid = r;
}

// ---- hits

// Is the hit point in box q under the matrix?
function over(p, q, a, b, c, d, e, f) {
  var det = a * d - b * c, x = p.hx - e, y = p.hy - f, u = (d * x - c * y) / det, v = (a * y - b * x) / det;
  return u >= q[0] && u <= q[2] && v >= q[1] && v <= q[3];
}

// Is the hit point in shape n's fill or on its line, or in words' box? A hit keeps the reacts around it.
function test(p, n, a, b, c, d, e, f) {
  if (!under(n, a, b, c, d, e, f, HOME)) return;
  var look = p.looks[n.l], sh = p.shapes[n.s], kind = sh[0], r = sh[1], A = M[0], B = M[1], C = M[2], D = M[3], x = p.hx - M[4], y = p.hy - M[5];
  var det = A * D - B * C, u = (D * x - C * y) / det, v = (A * y - B * x) / det, fill = look.f !== null, w = look.s === null ? -1 : look.w / 2, z, i;
  if (!HC) HC = new Target(paper(1, 1)); // round joins and caps
  if (kind === "circle") { z = Math.hypot(u, v); z = fill && z <= r || Math.abs(z - r) <= w; }
  else if (kind === "rect") { // how far out of it along x and y
    x = Math.max(r - u, u - r - sh[3]); y = Math.max(sh[2] - v, v - sh[2] - sh[4]);
    z = x <= 0 && y <= 0 ? fill || -Math.max(x, y) <= w : Math.hypot(Math.max(x, 0), Math.max(y, 0)) <= w;
  } else if (kind === "text") {
    z = metrics(p, n.s, 999 / sh[2], HC);
    x = sh[5] - (z[2] === "left" ? 0 : z[2] === "right" ? z[4] : z[4] / 2); y = sh[6] + z[1];
    i = sh[8] ? z[7] : [x, 0, x + z[4]]; // (the spacing after the last letter is no part of them)
    z = u >= i[0] && u <= i[2] && v >= y - z[5] && v <= y + z[6];
  } else {
    r = p.path(n.s); x = HC.ctx;
    x.setTransform(A, B, C, D, M[4], M[5]);
    z = fill && x.isPointInPath(r, p.hx, p.hy, r.rule) || w >= 0 && (x.lineWidth = 2 * w, x.isPointInStroke(r, p.hx, p.hy));
  }
  if ((p.got = z) && !p.win) for (i = p.stack.length; i--; ) p.res.push(p.stack[i]);
}

// Is the hit point where window w draws?
function inside(p, w, a, b, c, d, e, f) {
  var win = p.win, got = p.got, z;
  p.win = true; p.got = false;
  walk(p, w, a, b, c, d, e, f, null);
  z = p.got; p.win = win; p.got = got;
  return z;
}

// ---- layers

// A clear layer for the canvas pixels x, y, w, h, from the pool (null past the room),
// as new and cut at w, h (where a canvas cuts a curve moves its pixels).
function acquire(p, x, y, w, h) {
  var L = null, i, c;
  if (w * h > p.room) return null;
  p.room -= w * h;
  for (i = POOL.length - 1; i >= 0 && !L; i--) {
    c = POOL[i].canvas;
    if (!i || c.width >= w && c.height >= h) { L = POOL[i]; POOL[i] = POOL[POOL.length - 1]; POOL.pop(); }
  }
  if (!L) L = new Target(paper(1, 1, { willReadFrequently: POOL === POOLS[1] }));
  L.ox = x; L.oy = y; L.w = w; L.h = h; c = L.canvas;
  if (c.width < w || c.height < h) {
    w = Math.max(c.width, Math.ceil(w / 64) * 64); h = Math.max(c.height, Math.ceil(h / 64) * 64);
    if (w * h > 4 * Math.max(p.W * p.H, L.w * L.h)) w = L.w, h = L.h;
    c.width = w; c.height = h; w = L.w; h = L.h;
  }
  (c = L.ctx).restore(); c.save(); fresh(L); home(L);
  c.clearRect(0, 0, w + 1, h + 1); // (seen when drawn between pixels)
  (i = new Path2D()).rect(0, 0, w, h); c.clip(i);
  mode(L, L.op = "source-over");
  return L;
}

function release(p, L) { p.room += L.w * L.h; POOL.push(L); return null; }

// A layer for box (under the matrix; null: anywhere) cut to the canvas grown by more pixels, or as the
// layer around it, at most a quarter of the longer side.
function layer(p, box, more, a, b, c, d, e, f) {
  var q = BOX, m = Math.min(Math.max(more, p.m), Math.max(p.W, p.H) / 4), x, y, w, h, L;
  q[0] = q[1] = box ? Infinity : -Infinity; q[2] = q[3] = -q[0];
  if (box) spread(q, box, a, b, c, d, e, f);
  x = Math.floor(Math.max(q[0], -m)); y = Math.floor(Math.max(q[1], -m));
  w = Math.ceil(Math.min(q[2], p.W + m)) - x; h = Math.ceil(Math.min(q[3], p.H + m)) - y;
  if (w > 0 && h > 0 && (L = acquire(p, x, y, w, h))) L.m = m;
  return L || null;
}

// Copies layer L onto T where it lies on the canvas.
function copy(T, L) { T.ctx.drawImage(L.canvas, 0, 0, L.w, L.h, L.ox - T.ox, L.oy - T.oy, L.w, L.h); }

// Fills x, y, w, h of layer L with v in the way op.
function cover(p, L, op, v, x, y, w, h) {
  mode(L, op);
  fill(p, L, v);
  L.ctx.fillRect(x, y, w, h);
  mode(L, L.op);
}

// A look in SVG's order: what is inside (or its sheet) in a layer, alpha, each effect, the blend. Hits: in its windows.
function look(p, n, a, b, c, d, e, f, t) {
  var fx = n.fx, keep = p.m, al = p.al, more = 0, see = num(n.alpha), L, x, i, first;
  for (i = 0; i < fx.length; i++) {
    x = fx[i];
    if (!t) { if (cuts(p, x, 1) && !inside(p, x[1], a, b, c, d, e, f)) return; continue; }
    more += x[0] === "shadow" ? 3 * num(x[3]) + Math.abs(num(x[1])) + Math.abs(num(x[2])) : x[1].k >= 0 ? 0 : 3 * num(x[1]);
  }
  if (!t || n.thin) return alpha(p, n, see, a, b, c, d, e, f, t);
  L = layer(p, bounds(p, n), more * Math.hypot(a, b, c, d), a, b, c, d, e, f);
  if (!L) return;
  p.m = L.m; p.al = 1; see *= al;
  if (n.op) mode(L, L.op = n.op);
  first = fx.length && !n.sheet && cuts(p, fx[0]) ? 1 : 0; // a window first cuts while drawing, as SVG's clip-path
  if (first) cut(p, fx[0][1], L, a, b, c, d, e, f);
  walk(p, n.n, a, b, c, d, e, f, L);
  if (first) uncut(L);
  if ((x = n.sheet)) {
    L.ctx.setTransform(a, b, c, d, e - L.ox, f - L.oy);
    L.flat = false;
    cover(p, L, "source-in", ...x.map(num));
  }
  if (fx.length && see < 1) { home(L); cover(p, L, "destination-in", "rgba(0,0,0," + see + ")", 0, 0, L.w, L.h); see = 1; }
  for (i = first; i < fx.length && L; i++) L = effect(p, fx[i], L, a, b, c, d, e, f);
  p.m = keep; p.al = al;
  if (!L) return;
  home(t);
  t.ctx.globalAlpha = see; mode(t, n.blend || t.op);
  copy(t, L);
  t.ctx.globalAlpha = t.ga = 1; mode(t, t.op);
  release(p, L);
}

// A window of one shape filled in full, not words or a photo (or any): the canvas cuts with its outline.
function cuts(p, x, any) { return /clip|tile/.test(x[0]) && (any || x[1].k === DRAW && !/text|image/.test(p.reel.shapes[x[1].s][0]) && full(p, x[1])); }

// Does shape n cover just what is in its outline: no line, and a colour nothing shows through?
function full(p, n) { now(p, n); n = p.looks[n.l]; return n.s === null && /,1\)$/.test(n.f); }

function cut(p, w, L, a, b, c, d, e, f) {
  var ctx = L.ctx, P = (now(p, w), p.path(w.s));
  ctx.save();
  L.flat = false;
  if (!under(w, a, b, c, d, e, f, L)) { ctx.beginPath(); ctx.clip(); return; }
  ctx.setTransform(M[0], M[1], M[2], M[3], M[4], M[5]);
  ctx.clip(P, P.rule);
}

function uncut(L) { L.ctx.restore(); fresh(L); }

// One effect on layer L, into a new layer it answers (null: no room). Lengths grow with the matrix, offsets turn
// with it. A canvas blurs as far every way: under another matrix, a copy with that undone (E), stretched back.
function effect(p, x, L, a, b, c, d, e, f) {
  var O = acquire(p, L.ox, L.oy, L.w, L.h), o, kind = x[0], shadow = kind === "shadow", sd, color, E, A = L, P = O, dx = 0, dy = 0, off;
  if (!O) return release(p, L);
  o = O.ctx;
  if (cuts(p, x)) { cut(p, x[1], O, a, b, c, d, e, f); home(O); copy(O, L); uncut(O); } // through the window's outline
  else if (x[1].k >= 0) { // where the window is
    walk(p, x[1], a, b, c, d, e, f, O);
    home(O);
    mode(O, "source-in"); copy(O, L); mode(O, "source-over");
  } else {
    sd = Math.min(num(x[shadow ? 3 : 1]) * Math.sqrt(Math.abs(a * d - b * c)), p.far) || 0;
    color = hue(p, x[shadow ? 4 : 2]);
    if (shadow) dx = clamp(a * num(x[1]) + c * num(x[2]), p.far), dy = clamp(b * num(x[1]) + d * num(x[2]), p.far);
    if (sd && (E = evened(p, L, a, b, c, d))) A = E, P = E.to, o = P.ctx, sd *= E.z;
    off = A.w + A.h + 64;
    if (color) { // a canvas shadow (shadowBlur is twice sd) of the picture drawn off the layer
      o.shadowColor = color; o.shadowBlur = 2 * sd;
      o.shadowOffsetX = E ? off : off + dx; o.shadowOffsetY = E ? 0 : dy;
      o.drawImage(A.canvas, 0, 0, A.w, A.h, -off, 0, A.w, A.h);
      o.shadowColor = "rgba(0,0,0,0)";
    } else if (p.filter) {
      o.filter = "blur(" + sd + "px)";
      copy(P, A);
      o.filter = "none";
    } else soften(p, P, A, sd);
    if (E) {
      O.ctx.setTransform(...E.back, dx, dy);
      O.ctx.drawImage(P.canvas, 0, 0, P.w, P.h, P.ox, P.oy, P.w, P.h);
      home(O); release(p, E); release(p, P);
    }
    if (kind === "glow") copy(O, O); // SVG's glow merges the blur twice, then the picture
    if (kind !== "blur") copy(O, L);
  }
  release(p, L);
  return O;
}

// Layer L turned the way the matrix stretches most, with that undone (r * r, at most 64) and grown by z (thin
// lines are lost below half their size; H: a canvas can be so long), a layer as large (to), and the way back.
function evened(p, L, a, b, c, d) {
  var u = a * a + c * c, v = b * b + d * d, h = u + v, w = 2 * (a * b + c * d), m = Math.hypot(u -= v, w), H = 16384 / (L.w + L.h);
  var r = Math.min(8, H, ((h + m) / Math.max(h - m, 1e-9)) ** 0.25), z = Math.max(1, Math.min(r, 2 * H / r, Math.sqrt(p.room / L.w / L.h) / 2) / 2), s, t, q, E, P;
  if (!(r > 1.02)) return;
  m = Math.atan2(w, u) / 2; s = Math.sin(m); t = Math.cos(m); u = z / r; v = z * r;
  m = [u * t, -v * s, u * s, v * t];
  q = spread(nowhere(), [0, 0, L.w, L.h], ...m, 0, 0).map(Math.floor);
  if (!(E = acquire(p, q[0], q[1], q[2] - q[0] + 1, q[3] - q[1] + 1))) return;
  if (!(P = E.to = acquire(p, E.ox, E.oy, E.w, E.h))) return void release(p, E);
  E.ctx.setTransform(...m, -E.ox, -E.oy);
  E.ctx.drawImage(L.canvas, 0, 0, L.w, L.h, 0, 0, L.w, L.h);
  home(E);
  E.back = [t / u, s / u, -s / v, t / v]; E.z = z;
  return E;
}

function clamp(v, m) { return v > m ? m : v < -m ? -m : v || 0; }

// L blurred by sd into O as SVG 1.1 may: three box blurs each way on colours times alpha, d wide (d even: two
// half a pixel to either side, then one d + 1 wide), on a copy 1/s the size.
function soften(p, O, L, sd) {
  var s = Math.max(1, sd / SMALL), S = s > 1 && acquire(p, 0, 0, Math.ceil(L.w / s) + 2, Math.ceil(L.h / s) + 2) || O, i;
  if (S === O) s = 1;
  else { L.ctx.restore(); home(L); L.ctx.clearRect(L.w, 0, s + 1, L.h + s + 1); L.ctx.clearRect(0, L.h, L.w, s + 1); } // uncut: no old pixels by the picture
  S.ctx.imageSmoothingQuality = "high";
  S.ctx.drawImage(L.canvas, 0, 0, L.w, L.h, 0, 0, L.w / s, L.h / s);
  var w = S.w, h = S.h, img = S.ctx.getImageData(0, 0, w, h), px = img.data, v = new Float32Array(px.length);
  var d = Math.floor(sd / s * 3 * Math.sqrt(TAU) / 4 + 0.5);
  for (i = 0; i < px.length; i++) v[i] = (i & 3) === 3 ? px[i] : px[i] * px[i | 3] / 255;
  if (d > 1) { boxes(v, w, h, 4, 4 * w, d); boxes(v, h, w, 4 * w, 4, d); }
  for (i = 0; i < px.length; i++) px[i] = (i & 3) === 3 ? v[i] : v[i | 3] > 0 ? v[i] * 255 / v[i | 3] : 0;
  S.ctx.putImageData(img, 0, 0);
  if (S !== O) { O.ctx.drawImage(S.canvas, 0, 0, L.w / s, L.h / s, 0, 0, L.w, L.h); release(p, S); }
}

// Three box blurs along count lines (next apart) of len pixels (step apart in v), four channels at once,
// through a copy of each with d + 1 clear pixels around it.
function boxes(v, len, count, step, next, d) {
  var pad = d + 1, T = new Float32Array(4 * (len + 2 * pad)), r = d >> 1, j, pass, x, i, k, lo, size, a, b, c, e;
  for (j = 0; j < count; j++) for (pass = 0; pass < 3; pass++) {
    for (x = 0, i = 4 * pad, k = j * next; x < len; x++, i += 4, k += step) { T[i] = v[k]; T[i + 1] = v[k + 1]; T[i + 2] = v[k + 2]; T[i + 3] = v[k + 3]; }
    lo = d & 1 || pass !== 1 ? -r : 1 - r; size = d & 1 || pass !== 2 ? d : d + 1;
    a = b = c = e = 0;
    for (i = 4 * (pad + lo); i < 4 * (pad + lo + size); i += 4) { a += T[i]; b += T[i + 1]; c += T[i + 2]; e += T[i + 3]; }
    for (x = 0, k = j * next, i = 4 * (pad + lo); x < len; x++, k += step, i += 4) {
      v[k] = a / size; v[k + 1] = b / size; v[k + 2] = c / size; v[k + 3] = e / size;
      a += T[i + 4 * size] - T[i]; b += T[i + 4 * size + 1] - T[i + 1]; c += T[i + 4 * size + 2] - T[i + 2]; e += T[i + 4 * size + 3] - T[i + 3];
    }
  }
}

// Does ctx.filter blur here? A dot blurred by 1px shows next to itself.
function blurs() {
  if (filterBlurs === undefined) {
    try {
      var ctx = paper(5, 1);
      ctx.filter = "blur(1px)";
      ctx.fillRect(2, 0, 1, 1);
      filterBlurs = ctx.getImageData(0, 0, 1, 1).data[3] > 0;
    } catch (e) { filterBlurs = false; }
  }
  return filterBlurs;
}

// ---- grain: svg.rb's, 540 cells along the view's longer side, from a tile each target keeps for its size

function grain(p, t, k) {
  var v = p.view, freq = Math.round(540000 / Math.max(v[2], v[3])) / 1000 / k, key = p.reel.grain + " " + freq;
  if ((t.tile || 0).key !== key) {
    if ((tile || 0).key !== key) tile = { key: key, canvas: noise(freq, 4 * p.reel.grain) };
    t.tile = tile; t.pattern = t.ctx.createPattern(tile.canvas, "repeat");
  }
  home(t);
  t.ctx.fillStyle = t.fill = t.pattern;
  t.ctx.fillRect(0, 0, p.W, p.H);
}

// The alpha A of svg.rb's <feTurbulence> (SVG 1.1's code), freq cells a pixel, through its colour matrices:
// black of alpha k(A - 1/2) where A is high, white of k(1/2 - A) where low.
function noise(freq, k) {
  var sel = new Int32Array(514), gx = new Float64Array(514), gy = new Float64Array(514), seed = 7, i, j, s, x, y, w, c, o, img;
  var rand = () => (seed = 16807 * (seed % 127773) - 2836 * Math.floor(seed / 127773)) > 0 ? seed : (seed += 2147483647);
  for (j = 0; j < 1024; j++) { // the gradients of r, g, b, then a's, which stay
    sel[i = j & 255] = i;
    x = rand() % 512 / 256 - 1; y = rand() % 512 / 256 - 1; s = Math.hypot(x, y) || 1;
    gx[i] = x / s; gy[i] = y / s;
  }
  for (i = 255; i > 0; i--) { j = rand() % 256; s = sel[i]; sel[i] = sel[j]; sel[j] = s; }
  for (i = 0; i < 258; i++) { sel[256 + i] = sel[i]; gx[256 + i] = gx[i]; gy[256 + i] = gy[i]; }
  x = Math.floor(256 * freq) / 256; y = Math.ceil(256 * freq) / 256;
  freq = x > 0 && freq / x < y / freq ? x : y; // whole cells in a tile
  w = Math.round(256 * freq); o = !(freq % 1) / 4; // (each cell's corner is 0)
  function dot(b, x, y) { return x * gx[b] + y * gy[b]; }
  function mix(a, b, t) { return a + t * (b - a); }
  function at(x, y, w) { // one octave, wrapping after w cells
    var X = Math.floor(x), Y = Math.floor(y), rx = x - X, ry = y - Y, sx = rx * rx * (3 - 2 * rx);
    var i = sel[X & 255], j = sel[(X + 1) % w & 255], Y0 = Y & 255, Y1 = (Y + 1) % w & 255;
    return mix(mix(dot(sel[i + Y0], rx, ry), dot(sel[j + Y0], rx - 1, ry), sx),
      mix(dot(sel[i + Y1], rx, ry - 1), dot(sel[j + Y1], rx - 1, ry - 1), sx), ry * ry * (3 - 2 * ry));
  }
  c = paper(256, 256); img = c.createImageData(256, 256);
  for (i = 0; i < 65536; i++) {
    x = (i & 255) * freq + o; y = (i >> 8) * freq + o;
    s = Math.round(255 * k * (Math.min(1, Math.max(0, (at(x, y, w) + at(2 * x, 2 * y, 2 * w) / 2 + 1) / 2)) - 0.5));
    img.data[4 * i] = img.data[4 * i + 1] = img.data[4 * i + 2] = s > 0 ? 0 : 255;
    img.data[4 * i + 3] = Math.abs(s);
  }
  c.putImageData(img, 0, 0);
  return c.canvas;
}

function paper(w, h, how) { // a canvas's context, off the page, in a page or in a worker
  var c = typeof document !== "undefined" ? document.createElement("canvas") : new OffscreenCanvas(w, h);
  c.width = w; c.height = h;
  return c.getContext("2d", how);
}

global.AsobiPaint = { prepare: (...a) => new Picture(...a), fit: fit };
})(typeof window !== "undefined" ? window : globalThis);
