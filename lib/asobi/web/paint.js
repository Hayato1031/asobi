/* asobi paint: draws a Canvas reel on a 2D canvas as lib/asobi/svg.rb draws it in
 * SVG. How and why: DESIGN.md section 16, "Canvas の描き手".
 *
 *   var picture = AsobiPaint.prepare(reel);             // a reel AsobiCheck.reel let through
 *   picture.draw(ctx, width, height, { grain: true });  // view: [x, y, w, h] to fit, not the reel's; filter: false blurs as without ctx.filter
 *   AsobiPaint.fit(view, width, height);                // [scale, x, y]: SVG's xMidYMid meet
 */
(function (global) {
"use strict";

var TAU = 2 * Math.PI, GROUP = 0, DRAW = 1, MOVE = 2, LOOK = 3, ROOM = 16; // layers in use: ROOM canvases' pixels
var SMALL = 4; // the fallback blurs a copy made small enough to blur by SMALL pixels
var GENERIC = /^(serif|sans-serif|monospace|cursive|fantasy|system-ui|ui-.*)$/;
var CMDS = ["moveTo", "lineTo", "bezierCurveTo", "quadraticCurveTo", "closePath"], ARGS = [2, 2, 6, 4, 0];
var POOLS = [[], []], POOL, M = new Float64Array(6), BOX = [0, 0, 0, 0], tile, filterBlurs;

// ---- prepare: the reel's tables, and its scene as nodes { k: kind, ... }

function Picture(reel) {
  var p = this, css = (c) => "rgba(" + c + ")";
  p.reel = reel; p.view = reel.view; p.shapes = reel.shapes; p.bg = css(reel.background); p.colors = reel.colors.map(css);
  p.looks = reel.looks.map((l) => ({ // colours as CSS, gradients as their numbers
    f: l.fill >= 0 ? p.colors[l.fill] : l.fill_gradient >= 0 ? l.fill_gradient : null,
    s: l.stroke >= 0 ? p.colors[l.stroke] : l.stroke_gradient >= 0 ? l.stroke_gradient : null, w: l.width }));
  p.families = reel.fonts.map((names) => names.map((n) => (GENERIC.test(n) ? n : '"' + n + '"')).join(", "));
  p.paths = []; p.words = []; p.shared = [];
  reel.shared.forEach((n) => p.shared.push(p.compile(n)));
  p.scene = p.compile(reel.scene);
}

// A transform is multiplied into the shape or transform below it; a part
// (use) gets one of its own, as the part is shared.
Picture.prototype.compile = function (n) {
  var p = this, o = n[1], r;
  switch (n[0]) {
    case "draw": return { k: DRAW, s: o, l: n[2], a: 1, b: 0, c: 0, d: 1, e: 0, f: 0, box: null };
    case "group": r = o.map(p.compile, p); return r.length === 1 ? r[0] : { k: GROUP, list: r, box: null };
    case "move": return place([1, 0, 0, 1, o, n[2]], p.compile(n[3]));
    case "place": return place(o, p.compile(n[2]));
    case "use": return wrap(p.shared[o]);
    case "tiles": return { k: LOOK, n: { k: GROUP, list: o.map(p.compile, p), box: null }, alpha: 1, fx: [], op: "lighter", box: null };
  }
  r = o.region; // a look
  return { k: LOOK, n: p.compile(n[2]), alpha: o.alpha || 1, sheet: o.sheet, blend: o.blend, box: r ? [r[0], r[1], r[0] + r[2], r[1] + r[3]] : null,
    fx: (o.effects || []).map((x) => (x[0] === "clip" || x[0] === "tile" ? [x[0], p.compile(x[1])] : x)) };
};

function wrap(n) { return { k: MOVE, a: 1, b: 0, c: 0, d: 1, e: 0, f: 0, n: n, box: null }; }

function place(m, n) {
  if (n.k !== DRAW && n.k !== MOVE) n = wrap(n);
  var a = n.a, b = n.b, c = n.c, d = n.d, e = n.e, f = n.f;
  n.a = m[0] * a + m[2] * b; n.b = m[1] * a + m[3] * b; n.c = m[0] * c + m[2] * d; n.d = m[1] * c + m[3] * d;
  n.e = m[0] * e + m[2] * f + m[4]; n.f = m[1] * e + m[3] * f + m[5];
  return n;
}

// The box [x0, y0, x1, y1] node n draws in, in its parent's coordinates.
function bounds(p, n) {
  if (n.box) return n.box;
  var box = [Infinity, Infinity, -Infinity, -Infinity], i;
  if (n.k === LOOK) box = bounds(p, n.n);
  else if (n.k === GROUP) for (i = 0; i < n.list.length; i++) spread(box, bounds(p, n.list[i]), 1, 0, 0, 1, 0, 0);
  else spread(box, n.k === MOVE ? bounds(p, n.n) : extent(p.shapes[n.s], p.looks[n.l]), n.a, n.b, n.c, n.d, n.e, n.f);
  return (n.box = box);
}

// Grows box by the corners of q under the matrix a ... f.
function spread(box, q, a, b, c, d, e, f) {
  for (var i = 0; i < 4 && q[0] <= q[2]; i++) grow(box, q[i & 1 ? 2 : 0], q[i & 2 ? 3 : 1], a, b, c, d, e, f);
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
  var r = sh[1], w = look.s === null ? 0 : look.w / 2, q = [Infinity, Infinity, -Infinity, -Infinity], i, j;
  if (sh[0] === "path") {
    for (i = 0; i < r.length; i += 1 + ARGS[r[i]]) for (j = i + 1; j < i + ARGS[r[i]]; j += 2) grow(q, r[j], r[j + 1]);
  } else if (sh[0] === "rect") q = [r, sh[2], r + sh[3], sh[2] + sh[4]];
  else if (sh[0] === "text") { i = r.length * sh[2] * 1.2; q = [sh[5] - i, sh[6] - 1.5 * sh[2], sh[5] + i, sh[6] + 1.5 * sh[2]]; }
  else q = [-r, -(sh[2] || r), r, sh[2] || r]; // a circle or an ellipse
  return [q[0] - w, q[1] - w, q[2] + w, q[3] + w];
}

Picture.prototype.path = function (s) {
  var sh = this.shapes[s], P = this.paths[s], r = sh[1], i, j;
  if (P) return P;
  P = this.paths[s] = new Path2D();
  P.rule = sh[2] === "evenodd" ? "evenodd" : "nonzero";
  if (sh[0] === "circle") P.arc(0, 0, r, 0, TAU);
  else if (sh[0] === "ellipse") P.ellipse(0, 0, r, sh[2], 0, 0, TAU);
  else if (sh[0] === "rect") P.rect(r, sh[2], sh[3], sh[4]);
  else for (i = 0; i < r.length; i = j) { j = i + 1 + ARGS[r[i]]; P[CMDS[r[i]]].apply(P, r.slice(i + 1, j)); }
  return P;
};

// ---- draw

// A context, what was last set on it (to set nothing twice), and where its
// pixel 0, 0 lies on the canvas.
function Target(ctx) { this.ctx = ctx; this.ox = this.oy = 0; this.op = "source-over"; fresh(this); }
function fresh(t) {
  t.fill = t.stroke = t.font = t.align = null; t.width = -1; t.flat = false;
  t.ctx.lineJoin = t.ctx.lineCap = "round"; t.ctx.textBaseline = "alphabetic"; t.ctx.direction = "ltr";
}
function home(t) { t.ctx.setTransform(1, 0, 0, 1, 0, 0); t.flat = true; }
function mode(t, op) { t.ctx.globalCompositeOperation = op; }

Picture.prototype.draw = function (ctx, width, height, options) {
  var p = this, o = options || {}, v = o.view || p.view, k = fit(v, width, height), at = ctx.getContextAttributes && ctx.getContextAttributes();
  var t = p.t && p.t.ctx === ctx ? p.t : (p.t = new Target(ctx)), w = p.view;
  POOL = POOLS[at && at.willReadFrequently ? 1 : 0]; // layers drawn where the canvas is
  p.W = width; p.H = height; p.far = Math.hypot(width, height); p.room = ROOM * width * height; p.m = 0;
  p.filter = o.filter !== false && blurs();
  ctx.save();
  fresh(t); home(t);
  ctx.globalAlpha = 1; mode(t, "source-over");
  ctx.clearRect(0, 0, width, height);
  if (Math.min(v[2], v[3], w[2], w[3]) > 0 && isFinite(k[0] + k[1] + k[2])) { // an empty view: nothing (as in SVG)
    ctx.fillStyle = p.bg; // on the reel's view only (svg.rb's rect)
    ctx.fillRect(w[0] * k[0] + k[1], w[1] * k[0] + k[2], w[2] * k[0], w[3] * k[0]);
    walk(p, p.scene, k[0], 0, 0, k[0], k[1], k[2], t);
    if (o.grain && p.reel.grain > 0) grain(p, t, k[0]);
  }
  ctx.restore();
};

function fit(view, width, height) {
  var k = Math.min(width / view[2], height / view[3]);
  return [k, (width - view[2] * k) / 2 - view[0] * k, (height - view[3] * k) / 2 - view[1] * k];
}

// Draws node n on target t under the matrix a ... f (from n's coordinates to the canvas's pixels).
function walk(p, n, a, b, c, d, e, f, t) {
  if (n.k === DRAW) shape(p, n, a, b, c, d, e, f, t);
  else if (n.k === MOVE) walk(p, n.n, a * n.a + c * n.b, b * n.a + d * n.b, a * n.c + c * n.d, b * n.c + d * n.d,
    a * n.e + c * n.f + e, b * n.e + d * n.f + f, t);
  else if (n.k === LOOK) look(p, n, a, b, c, d, e, f, t);
  else for (var i = 0; i < n.list.length; i++) walk(p, n.list[i], a, b, c, d, e, f, t);
}

// Shape n's matrix on target t, into M: false when it is flat or too large (SVG draws nothing then).
function under(n, a, b, c, d, e, f, t) {
  var A = M[0] = a * n.a + c * n.b, B = M[1] = b * n.a + d * n.b, C = M[2] = a * n.c + c * n.d, D = M[3] = b * n.c + d * n.d;
  M[4] = a * n.e + c * n.f + e - t.ox; M[5] = b * n.e + d * n.f + f - t.oy;
  return A * D - B * C !== 0 && isFinite(A * D - B * C + M[4] + M[5]);
}

function shape(p, n, a, b, c, d, e, f, t) {
  if (!under(n, a, b, c, d, e, f, t)) return;
  var ctx = t.ctx, look = p.looks[n.l], sh = p.shapes[n.s], kind = sh[0], A = M[0], D = M[3], path;
  if (!M[1] && !M[2] && A > 0 && D > 0 && look.s === null && typeof look.f === "string" && (kind === "rect" || kind === "circle" && A === D)) {
    if (!t.flat) home(t); // only moved and sized, in one colour: drawn where it lands
    fill(p, t, look.f);
    if (kind === "rect") { // (what a size makes too large to be a number is not drawn)
      if (isFinite(M[4] + sh[1] * A + M[5] + sh[2] * D + sh[3] * A + sh[4] * D)) ctx.fillRect(M[4] + sh[1] * A, M[5] + sh[2] * D, sh[3] * A, sh[4] * D);
    } else if (isFinite(sh[1] * A)) { ctx.beginPath(); ctx.arc(M[4], M[5], sh[1] * A, 0, TAU); ctx.fill(); }
    return;
  }
  ctx.setTransform(A, M[1], M[2], D, M[4], M[5]);
  t.flat = false;
  if (kind === "text") return words(p, n.s, look, t, Math.sqrt((A * A + M[1] * M[1] + M[2] * M[2] + D * D) / 2));
  path = kind === "rect" || p.path(n.s); // a rect as SVG draws one: fillRect
  if (look.f !== null) {
    fill(p, t, look.f);
    if (path === true) ctx.fillRect(sh[1], sh[2], sh[3], sh[4]);
    else ctx.fill(path, path.rule);
  }
  if (look.s !== null) {
    stroke(p, t, look);
    if (path === true) ctx.strokeRect(sh[1], sh[2], sh[3], sh[4]);
    else ctx.stroke(path);
  }
}

function fill(p, t, v) {
  if (typeof v === "number") v = gradient(p, t, v);
  if (t.fill !== v) t.ctx.fillStyle = t.fill = v;
}

function stroke(p, t, look) {
  var v = typeof look.s === "number" ? gradient(p, t, look.s) : look.s;
  if (t.stroke !== v) t.ctx.strokeStyle = t.stroke = v;
  if (t.width !== look.w) t.ctx.lineWidth = t.width = look.w;
}

// A gradient of the reel, made once for a context; with no length, its last colour (as in SVG).
function gradient(p, t, i) {
  if (t.pic !== p) { t.pic = p; t.grads = []; }
  var g = t.grads[i], d = p.reel.gradients[i], stops = d[d.length - 1], j;
  if (g) return g;
  if (d[0] === "radial" ? !(d[3] > 0) : d[1] === d[3] && d[2] === d[4]) g = p.colors[stops[stops.length - 1]];
  else {
    g = d[0] === "radial" ? t.ctx.createRadialGradient(d[1], d[2], 0, d[1], d[2], d[3]) : t.ctx.createLinearGradient(d[1], d[2], d[3], d[4]);
    for (j = 0; j < stops.length; j++) g.addColorStop(j / (stops.length - 1), p.colors[stops[j]]);
  }
  return (t.grads[i] = g);
}

// Words: the baseline moves by the font's top and bottom lines measured at its
// size on the canvas (k pixels to a unit), in whole pixels, as Chrome's SVG does.
function words(p, s, look, t, k) {
  var ctx = t.ctx, sh = p.shapes[s], o = sh[4], w = p.words[s], m, up, down;
  if (!w || w[0] !== k) {
    ctx.font = sh[2] * k + "px " + p.families[sh[3]];
    t.font = null;
    m = ctx.measureText(sh[1]);
    up = Math.round(m.fontBoundingBoxAscent); down = Math.round(m.fontBoundingBoxDescent);
    w = p.words[s] = [k, (/^top/.test(o) ? up : /^bottom/.test(o) ? 0 : (up - down) / 2) / k,
      /left/.test(o) ? "left" : /right/.test(o) ? "right" : "center", sh[2] + "px " + p.families[sh[3]]];
  }
  if (t.font !== w[3]) ctx.font = t.font = w[3];
  if (t.align !== w[2]) ctx.textAlign = t.align = w[2];
  if (look.f !== null) { fill(p, t, look.f); ctx.fillText(sh[1], sh[5], sh[6] + w[1]); }
  if (look.s !== null) { stroke(p, t, look); ctx.strokeText(sh[1], sh[5], sh[6] + w[1]); }
}

// ---- layers

// A clear layer for the canvas pixels x, y, w, h, from the pool (null past the room).
function acquire(p, x, y, w, h) {
  var L = null, i, c;
  if (w * h > p.room) return null;
  p.room -= w * h;
  for (i = POOL.length - 1; i >= 0 && !L; i--) {
    c = POOL[i].canvas;
    if (!i || c.width >= w && c.height >= h) { L = POOL[i]; POOL[i] = POOL[POOL.length - 1]; POOL.pop(); }
  }
  if (!L) { c = canvas(1, 1); L = new Target(c.getContext("2d", { willReadFrequently: POOL === POOLS[1] })); L.canvas = c; }
  c = L.canvas;
  if (c.width < w || c.height < h) {
    c.width = Math.max(c.width, Math.ceil(w / 64) * 64); c.height = Math.max(c.height, Math.ceil(h / 64) * 64);
    fresh(L);
  }
  L.ox = x; L.oy = y; L.w = w; L.h = h;
  home(L);
  mode(L, L.op = "source-over");
  L.ctx.clearRect(0, 0, w, h);
  return L;
}

function release(p, L) { p.room += L.w * L.h; POOL.push(L); return null; }

// A layer for box (under the matrix) cut to the canvas grown by more pixels,
// or as far as the layer around it, at most a quarter of the longer side.
function layer(p, box, more, a, b, c, d, e, f) {
  var q = BOX, m = Math.min(Math.max(more, p.m), Math.max(p.W, p.H) / 4), x, y, w, h, L;
  q[0] = q[1] = Infinity; q[2] = q[3] = -Infinity;
  spread(q, box, a, b, c, d, e, f);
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

// A look in SVG's order: what is inside (or its sheet) in a layer of its own,
// then alpha, then each effect in order, then the blend.
function look(p, n, a, b, c, d, e, f, t) {
  var fx = n.fx, keep = p.m, more = 0, alpha = n.alpha, L, x, i, first;
  for (i = 0; i < fx.length; i++) {
    x = fx[i];
    more += x[0] === "shadow" ? 3 * x[3] + Math.abs(x[1]) + Math.abs(x[2]) : x[0] === "glow" || x[0] === "blur" ? 3 * x[1] : 0;
  }
  L = layer(p, bounds(p, n), more * Math.sqrt(a * a + b * b + c * c + d * d), a, b, c, d, e, f);
  if (!L) return;
  p.m = L.m;
  if (n.op) mode(L, L.op = n.op);
  first = fx.length && !n.sheet && cuts(p, fx[0]) ? 1 : 0; // a window first cuts while drawing, as SVG's clip-path
  if (first) cut(p, fx[0][1], L, a, b, c, d, e, f);
  walk(p, n.n, a, b, c, d, e, f, L);
  if (first) uncut(L);
  if ((x = n.sheet)) {
    L.ctx.setTransform(a, b, c, d, e - L.ox, f - L.oy);
    L.flat = false;
    cover(p, L, "source-in", x[0], x[1], x[2], x[3], x[4]);
  }
  if (fx.length && alpha < 1) { home(L); cover(p, L, "destination-in", "rgba(0,0,0," + alpha + ")", 0, 0, L.w, L.h); alpha = 1; }
  for (i = first; i < fx.length && L; i++) L = effect(p, fx[i], L, a, b, c, d, e, f);
  p.m = keep;
  if (!L) return;
  home(t);
  t.ctx.globalAlpha = alpha; mode(t, n.blend || t.op);
  copy(t, L);
  t.ctx.globalAlpha = 1; mode(t, t.op);
  release(p, L);
}

// A window of one shape that is not words: the canvas cuts with its outline.
function cuts(p, x) { return (x[0] === "clip" || x[0] === "tile") && x[1].k === DRAW && p.shapes[x[1].s][0] !== "text"; }

function cut(p, w, L, a, b, c, d, e, f) {
  var ctx = L.ctx, P = p.path(w.s);
  ctx.save();
  L.flat = false;
  if (!under(w, a, b, c, d, e, f, L)) { ctx.beginPath(); ctx.clip(); return; }
  ctx.setTransform(M[0], M[1], M[2], M[3], M[4], M[5]);
  ctx.clip(P, P.rule);
}

function uncut(L) { L.ctx.restore(); fresh(L); }

// One effect on layer L, into a new layer it answers (null when there is no
// room). Lengths grow with the matrix, offsets turn with it.
function effect(p, x, L, a, b, c, d, e, f) {
  var O = acquire(p, L.ox, L.oy, L.w, L.h), o, kind = x[0], shadow = kind === "shadow", off = L.w + L.h + 64, sd, color;
  if (!O) return release(p, L);
  o = O.ctx;
  if (cuts(p, x)) { cut(p, x[1], O, a, b, c, d, e, f); home(O); copy(O, L); uncut(O); } // through the window's outline
  else if (kind === "clip" || kind === "tile") { // where the window is
    walk(p, x[1], a, b, c, d, e, f, O);
    home(O);
    mode(O, "source-in"); copy(O, L); mode(O, "source-over");
  } else {
    sd = Math.min(x[shadow ? 3 : 1] * Math.sqrt(Math.abs(a * d - b * c)), p.far) || 0;
    color = p.colors[x[shadow ? 4 : 2]];
    if (color) { // a canvas shadow (shadowBlur is twice sd) of the picture drawn off the layer
      o.shadowColor = color; o.shadowBlur = 2 * sd;
      o.shadowOffsetX = off + (shadow ? clamp(a * x[1] + c * x[2], p.far) : 0);
      o.shadowOffsetY = shadow ? clamp(b * x[1] + d * x[2], p.far) : 0;
      o.drawImage(L.canvas, 0, 0, L.w, L.h, -off, 0, L.w, L.h);
      o.shadowColor = "rgba(0,0,0,0)";
    } else if (p.filter) {
      o.filter = "blur(" + sd + "px)";
      copy(O, L);
      o.filter = "none";
    } else soften(p, O, L, sd);
    if (kind === "glow") copy(O, O); // SVG's glow merges the blur twice, then the picture
    if (kind !== "blur") copy(O, L);
  }
  release(p, L);
  return O;
}

function clamp(v, m) { return v > m ? m : v < -m ? -m : v || 0; }

// L blurred by sd into O as SVG 1.1 says a Gaussian blur may be done: three box
// blurs each way on colours times alpha, d wide (when d is even, two d wide
// half a pixel to either side, then one d + 1 wide), on a copy 1/s the size.
function soften(p, O, L, sd) {
  var s = Math.max(1, sd / SMALL), S = s > 1 && acquire(p, 0, 0, Math.ceil(L.w / s) + 2, Math.ceil(L.h / s) + 2) || O, i;
  if (S === O) s = 1;
  else { home(L); L.ctx.clearRect(L.w, 0, s + 1, L.h + s + 1); L.ctx.clearRect(0, L.h, L.w, s + 1); } // no old pixels by the picture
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

// Three box blurs along count lines of len pixels (step apart in v, lines next
// apart), on the four channels at once, through a copy of each line with d + 1
// clear pixels around it.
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
      var ctx = canvas(5, 1).getContext("2d");
      ctx.filter = "blur(1px)";
      ctx.fillRect(2, 0, 1, 1);
      filterBlurs = ctx.getImageData(0, 0, 1, 1).data[3] > 0;
    } catch (e) { filterBlurs = false; }
  }
  return filterBlurs;
}

// ---- grain: svg.rb's, 540 cells along the view's longer side, from a tile made once for a size

function grain(p, t, k) {
  var v = p.view, freq = Math.round(540000 / Math.max(v[2], v[3])) / 1000 / k, key = p.reel.grain + " " + freq;
  if (!tile || tile.key !== key) tile = { key: key, canvas: noise(freq, 4 * p.reel.grain) };
  if (t.tile !== tile) { t.tile = tile; t.pattern = t.ctx.createPattern(tile.canvas, "repeat"); }
  home(t);
  t.ctx.fillStyle = t.fill = t.pattern;
  t.ctx.fillRect(0, 0, p.W, p.H);
}

// The alpha of <feTurbulence type="fractalNoise" numOctaves="2" seed="7"
// stitchTiles="stitch"> (SVG 1.1's code), freq cells a pixel, through svg.rb's
// colour matrices: black of alpha k(A - 1/2) where A is high, white of k(1/2 - A) where low.
function noise(freq, k) {
  var sel = new Int32Array(514), gx = new Float64Array(514), gy = new Float64Array(514), seed = 7, i, j, s, x, y, w, c, img;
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
  w = Math.round(256 * freq);
  function dot(b, x, y) { return x * gx[b] + y * gy[b]; }
  function mix(a, b, t) { return a + t * (b - a); }
  function at(x, y, w) { // one octave, wrapping after w cells
    var X = Math.floor(x), Y = Math.floor(y), rx = x - X, ry = y - Y, sx = rx * rx * (3 - 2 * rx);
    var i = sel[X & 255], j = sel[(X + 1) % w & 255], Y0 = Y & 255, Y1 = (Y + 1) % w & 255;
    return mix(mix(dot(sel[i + Y0], rx, ry), dot(sel[j + Y0], rx - 1, ry), sx),
      mix(dot(sel[i + Y1], rx, ry - 1), dot(sel[j + Y1], rx - 1, ry - 1), sx), ry * ry * (3 - 2 * ry));
  }
  c = canvas(256, 256); img = c.getContext("2d").createImageData(256, 256);
  for (i = 0; i < 65536; i++) {
    x = (i & 255) * freq; y = (i >> 8) * freq;
    s = Math.round(255 * k * (Math.min(1, Math.max(0, (at(x, y, w) + at(2 * x, 2 * y, 2 * w) / 2 + 1) / 2)) - 0.5));
    img.data[4 * i] = img.data[4 * i + 1] = img.data[4 * i + 2] = s > 0 ? 0 : 255;
    img.data[4 * i + 3] = Math.abs(s);
  }
  c.getContext("2d").putImageData(img, 0, 0);
  return c;
}

function canvas(w, h) { // off the page, in a page or in a worker
  var c = typeof document !== "undefined" ? document.createElement("canvas") : new OffscreenCanvas(w, h);
  c.width = w; c.height = h;
  return c;
}

global.AsobiPaint = { prepare: (reel) => new Picture(reel), fit: fit };
})(typeof window !== "undefined" ? window : globalThis);
