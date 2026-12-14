#!/usr/bin/env node
// Checks lib/asobi/web/screen.js in headless Chrome (DESIGN.md section 16, "④ の細部"),
// on a page under the site's Content-Security-Policy (screen-page.mjs):
//
//   node test/web/screen-check.mjs [path/to/screen.js]
//
// Each effect at a few strengths, with a fixed t, step and seed, on a smooth test
// pattern (a transparent border shows the background laid under it), is compared
// pixel by pixel with a reference written here in plain JS: the formulas of
// "④ の細部" worked out again on the CPU, sampling as WebGL's LINEAR filter does and
// rounding to 8 bits after each pass. Every pixel must be within 2/255, except where
// the reference itself moves more than 6/255 when the pixel moves a quarter pixel
// (an edge: there GPU rounding may fall either way); those are counted, not compared.
// Also: drawing twice gives the same pixels; all strengths 0 give the source's pixels
// with no WebGL work; the passes run in the fixed order (all five against the reference
// in that order, which differs from the reverse order); two targets of different
// sizes share the context and keep their own feedback; reset() forgets it; a lost
// context makes draw() answer false and works again once restored; crt's band moves
// with t and comes round every 7 s; chromatic's curve k(s) = 0.8 s + 0.8 s^3 gives A's
// look at 0.5 and 1.6 times A's 1 at 1; under prefers-reduced-motion glitch is a quarter
// as strong and its pattern changes at most twice a second, and crt's band stays away
// (another t, the same pixels); and without WebGL, AsobiScreen.ok is false and target()
// is null.
//
// Prints a JSON report, then one "ok" / "FAIL" line per check. Exit code 0 when all
// pass, 1 on a failure, 2 without Chrome, 3 without WebGL (the Ruby test skips).
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { findChrome, launch } from "./chrome-lib.mjs";
import { open, serve, WEB } from "./screen-page.mjs";

const SCREEN = path.resolve(process.argv[2] || path.join(WEB, "screen.js"));

// ---- the page's part: the reference and the checks -----------------------------
const PAGE = String.raw`
"use strict";
document.addEventListener("securitypolicyviolation", function () { window.__refused = (window.__refused || 0) + 1; });
var SEED = 7, NAMES = ["feedback", "pixelated", "glitch", "chromatic", "crt"];

// Images: premultiplied RGBA 0..1, the top row first (as the textures keep them).
function Im(w, h) { this.w = w; this.h = h; this.d = new Float64Array(4 * w * h); }
function q8(im) { for (var d = im.d, i = 0; i < d.length; i++) d[i] = Math.round(Math.min(1, Math.max(0, d[i])) * 255) / 255; return im; }
function clamp(x, a, b) { return x < a ? a : x > b ? b : x; }
function smooth(a, b, x) { var t = clamp((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t); }
function fract(x) { return x - Math.floor(x); }
function mix(a, b, t) { return a + (b - a) * t; }
function px(im, x, y, c) { x = clamp(x, 0, im.w - 1); y = clamp(y, 0, im.h - 1); return im.d[4 * (y * im.w + x) + c]; }
// LINEAR filtering at texture coordinates (u, v), CLAMP_TO_EDGE.
function tex(im, u, v) {
  var x = u * im.w - 0.5, y = v * im.h - 0.5, x0 = Math.floor(x), y0 = Math.floor(y), fx = x - x0, fy = y - y0, r = [0, 0, 0, 0];
  for (var c = 0; c < 4; c++) {
    var a = px(im, x0, y0, c) + (px(im, x0 + 1, y0, c) - px(im, x0, y0, c)) * fx;
    var b = px(im, x0, y0 + 1, c) + (px(im, x0 + 1, y0 + 1, c) - px(im, x0, y0 + 1, c)) * fx;
    r[c] = a + (b - a) * fy;
  }
  return r;
}
// T(): the input with U laid under it.
function T(im, u, v, U) { var c = tex(im, u, v); return [0, 1, 2, 3].map(function (i) { return c[i] + U[i] * (1 - c[3]); }); }
// A pass drawn into w x h: f(vx, vy) at each pixel's centre, then 8 bits.
function render(w, h, f) {
  var im = new Im(w, h), x, y, c;
  for (y = 0; y < h; y++) for (x = 0; x < w; x++) { c = f((x + 0.5) / w, (y + 0.5) / h); im.d.set(c, 4 * (y * w + x)); }
  return q8(im);
}

// ---- the passes, as the shaders say them
var PASS = {
  copy: function (A, U) { return function (x, y) { return T(A, x, y, U); }; },
  feedback: function (A, B, U, C) {
    return function (vx, vy) {
      var n = T(A, vx, vy, U).map(function (c, i) { return c - U[i]; }), a = n.map(Math.abs);
      var qx = (vx - 0.5) * A.w, qy = (vy - 0.5) * A.h, wx = (C[0] * qx - C[1] * qy) / A.w + 0.5, wy = (C[1] * qx + C[0] * qy) / A.h + 0.5;
      var e = clamp(Math.min(wx, 1 - wx) * A.w + 0.5, 0, 1) * clamp(Math.min(wy, 1 - wy) * A.h + 0.5, 0, 1);
      var k = 1 - smooth(0.1, 0.6, Math.max(a[0], a[1], a[2], a[3]));
      return tex(B, wx, wy).map(function (c, i) {
        var p = (c - U[i]) * e;
        p = Math.sign(p) * Math.max(Math.abs(p) * C[2] - C[3], 0) * k;
        return U[i] + (Math.abs(p) >= a[i] ? p : n[i]);
      });
    };
  },
  // The cells: drawn n x m into a w x h texture (the rest left as it was).
  cells: function (A, U, C, into) {
    var w = A.w, h = A.h, nx = Math.ceil((w - C[1]) / C[0]), ny = Math.ceil((h - C[2]) / C[0]), i, j, x, y;
    for (j = 0; j < ny; j++) for (i = 0; i < nx; i++) {
      var ox = C[1] + i * C[0], oy = C[2] + j * C[0], lx = Math.max(ox, 0), ly = Math.max(oy, 0);
      var nw = Math.min(ox + C[0], w) - lx, nh = Math.min(oy + C[0], h) - ly, kx = Math.min(Math.ceil(nw / 2), 16), ky = Math.min(Math.ceil(nh / 2), 16), s = [0, 0, 0, 0];
      for (y = 0; y < ky; y++) for (x = 0; x < kx; x++) {
        var c = T(A, (lx + (x + 0.5) * nw / kx) / w, (ly + (y + 0.5) * nh / ky) / h, U);
        for (var k = 0; k < 4; k++) s[k] += c[k];
      }
      into.d.set(s.map(function (v) { return Math.round(clamp(v / (kx * ky), 0, 1) * 255) / 255; }), 4 * (j * w + i));
    }
    return into;
  },
  blocks: function (A, C) {
    return function (vx, vy) { return tex(A, (Math.floor((vx * A.w - C[1]) / C[0]) + 0.5) / A.w, (Math.floor((vy * A.h - C[2]) / C[0]) + 0.5) / A.h); };
  },
  glitch: function (A, U, g) {
    var w = A.w, h = A.h, G = function (x, y) { return T(A, fract(x / w), fract(y / h), U); };
    return function (vx, vy) {
      var x = vx * w, y = vy * h, qx = x, qy = y, s = g.D[0], sw = 0, i;
      for (i = 0; i < 12; i++) if (y >= g.L[4 * i] && y < g.L[4 * i + 1]) { qx += g.L[4 * i + 2]; s += g.L[4 * i + 3]; }
      for (i = 0; i < 6; i++) if (x >= g.K[4 * i] && y >= g.K[4 * i + 1] && x < g.K[4 * i + 2] && y < g.K[4 * i + 3]) {
        qx += g.O[4 * i]; qy += g.O[4 * i + 1];
        if (g.O[4 * i + 2] > 0.5) qy = g.K[4 * i + 1] + g.O[4 * i + 1] + 0.5;
        sw = g.O[4 * i + 3];
      }
      var r = G(qx + s, qy), c = G(qx, qy), b = G(qx - s, qy), o = [r[0], c[1], b[2], Math.max(r[3], c[3], b[3])];
      return sw > 0.5 ? [o[1], o[2], o[0], o[3]] : o;
    };
  },
  // red from v - o, green at v, blue from v + o: o = C[0] px outward (C[1]: the core's px,
  // squared) + C[2] per px out
  chromatic: function (A, U, C) {
    return function (vx, vy) {
      var w = A.w, h = A.h, x = (vx - 0.5) * w, y = (vy - 0.5) * h, n = C[0] / Math.sqrt(x * x + y * y + C[1]) + C[2];
      var ox = n * x / w, oy = n * y / h, r = T(A, vx - ox, vy - oy, U), c = T(A, vx, vy, U), b = T(A, vx + ox, vy + oy, U);
      return [r[0], c[1], b[2], Math.max(r[3], c[3], b[3])];
    };
  },
  down: function (A, U, F, gw, gh) {
    var im = new Im(gw, gh), k = Math.ceil(F / 2), st = F / k, i, j, x, y;
    for (j = 0; j < gh; j++) for (i = 0; i < gw; i++) {
      var s = [0, 0, 0, 0];
      for (y = 0; y < k; y++) for (x = 0; x < k; x++) {
        var c = T(A, (i * F + (x + 0.5) * st) / A.w, (j * F + (y + 0.5) * st) / A.h, U);
        for (var n = 0; n < 4; n++) s[n] += c[n];
      }
      im.d.set(s.map(function (v) { return v / (k * k); }), 4 * (j * gw + i));
    }
    return q8(im);
  },
  blur: function (A, dx, dy) {
    var t = function (x, y, o) { var a = tex(A, x + dx * o, y + dy * o), b = tex(A, x - dx * o, y - dy * o); return a.map(function (c, i) { return c + b[i]; }); };
    return function (x, y) {
      var c = tex(A, x, y), a = t(x, y, 1.4403), b = t(x, y, 3.3636), d = t(x, y, 5.292);
      return c.map(function (v, i) { return v * 0.161 + a[i] * 0.2655 + b[i] * 0.1232 + d[i] * 0.0308; });
    };
  },
  // the tube in its bezel. C = (strength, u, line period px, the band's centre); the
  // aperture grille by the pixel's column (gl_FragCoord.x = vx * w)
  crt: function (A, B, U, C) {
    return function (vx, vy) {
      var w = A.w, h = A.h, hx = w / 2, hy = h / 2, m = Math.min(hx, hy), s = C[0], L = s * (2 - s), e = Math.max(1, 1.5 * C[1]);
      var z = 3.1416 / C[2], r = 0.2 * s * m, qx = (vx * w - hx) / m, qy = (vy * h - hy) / m, i;
      var ax = qx * (1 + 0.12 * s * qy * qy) * (1 + 0.06 * s), ay = qy * (1 + 0.12 * s * qx * qx) * (1 + 0.06 * s);
      var px_ = ax * m + hx, py = ay * m + hy, ux = px_ / w, uy = py / h, ex = Math.abs(px_ - hx) - hx + r, ey = Math.abs(py - hy) - hy + r;
      var d = Math.hypot(Math.max(ex, 0), Math.max(ey, 0)) + Math.min(Math.max(ex, ey), 0) - r, k = clamp(1 - d / e, 0, 1);
      var f = 4 * C[1] * s / w, c = T(A, ux, uy, U), g = tex(B, ux, uy), t = [0.8, 0.93, 1];
      c[0] = T(A, ux + f, uy, U)[0]; c[2] = T(A, ux - f, uy, U)[2];
      for (i = 0; i < 3; i++) c[i] = 1 - (1 - c[i]) * (1 - g[i] * s) * (1 - 0.045 * L * t[i]);
      var l = 0.3 * c[0] + 0.59 * c[1] + 0.11 * c[2];
      var y = 0.5 + 0.5 * Math.sin(z) / z * Math.cos(6.2832 * mix(vy * h, py, clamp(C[2] / 1.5 - 2, 0, 1)) / C[2]);
      var col = Math.floor(fract(vx * w / 3) * 3), n = 0.4 * s * Math.min(1, C[1]) * (1 - 0.6 * l), a = uy - C[3], b = 0.16 * s * Math.exp(-69.4 * a * a);
      var rim = (d + 2 * e) / e, line = (1 - s + s * Math.pow(y, mix(1, 1.2 / (0.4 + l), clamp(C[2] / 3 - 1, 0, 1)))) * (1 + 0.5 * s);
      var vig = Math.pow(clamp(16 * ux * uy * (1 - ux) * (1 - uy), 0, 1), 0.44 * s) * (1 + b);
      var glass = 0.04 * L * (1 - 0.5 * (ax * ax + ay * ay) * m * m / (hx * hx + hy * hy)) + 0.3 * b + 0.12 * s * Math.exp(-rim * rim);
      for (i = 0; i < 3; i++) {
        c[i] *= line * (1 - n + 3 * n * Math.max(1 - Math.abs(col - i), 0)) * vig;
        c[i] += glass * t[i] * (1 - c[i]);
      }
      var top = Math.max(c[3], c[0], c[1], c[2]);
      return [c[0] * k, c[1] * k, c[2] * k, (1 - k) + k * top];
    };
  },
};

// ---- glitch's pattern and numbers, as "④ の細部" says them
function mulberry(s) {
  return function () {
    s = (s + 0x6d2b79f5) | 0;
    var x = Math.imul(s ^ (s >>> 15), 1 | s);
    x = (x + Math.imul(x ^ (x >>> 7), 61 | x)) ^ x;
    return ((x ^ (x >>> 14)) >>> 0) / 4294967296;
  };
}
function glitchNumbers(a, n, w, h, u) {
  var r = mulberry((Math.imul(n | 0, 0x9e3779b1) ^ SEED) >>> 0), e = r(), i, bands = [], boxes = [];
  for (i = 0; i < 12; i++) bands.push([r(), r() < 0.7 ? 0.003 + 0.02 * r() : 0.03 + 0.12 * r(), 2 * r() - 1, 2 * r() - 1]);
  for (i = 0; i < 6; i++) boxes.push([r(), r(), 1 + 3 * r(), 1 + 2 * r(), 2 * r() - 1, 2 * r() - 1, r(), r()]);
  var burst = clamp((e - 1 + a) / 0.3, 0, 1), m = (2 + 10 * burst) * a, cell = Math.round(16 * u) || 1, L = [], K = [], O = [];
  bands.forEach(function (b, i) {
    var on = clamp(m - i, 0, 1), y = Math.round(b[0] * h);
    L.push(y, y + Math.max(1, Math.round(b[1] * h)), Math.round(b[2] * Math.abs(b[2]) * w * a * (0.02 + 0.1 * burst) * on), Math.round(b[3] * u * a * (3 + 12 * burst) * on));
  });
  var nb = Math.round(6 * burst * a);
  boxes.forEach(function (c, i) {
    if (i >= nb) { K.push(-1, 0, -1, 0); O.push(0, 0, 0, 0); return; }
    var x0 = Math.floor(c[0] * w / cell) * cell, y0 = Math.floor(c[1] * h / cell) * cell;
    K.push(x0, y0, x0 + Math.round(c[2]) * 2 * cell, y0 + Math.round(c[3]) * cell);
    O.push(Math.round(c[4] * 8) * cell, Math.round(c[5] * 2) * cell, c[6] < 0.35 ? 1 : 0, c[7] < 0.3 ? 1 : 0);
  });
  return { L: L, K: K, O: O, D: [Math.round(u * a * 4 * burst)], burst: burst };
}

// ---- the reference: a target's draw on the CPU. state: { has, t0, t1, hist } (feedback).
// Answers { im, last } (last: the final pass, for the quarter-pixel test), or { copy: true }.
function reference(state, src, levels, t, step, frame, calm) {
  var L = {}, any = false, w = src.w, h = src.h;
  NAMES.forEach(function (n) { var x = +(levels && levels[n]); L[n] = x > 0 ? Math.min(1, x) : 0; if (x > 0) any = true; });
  if (calm) L.glitch /= 4;
  if (!L.feedback) state.has = false;
  frame = frame || {};
  var side = frame.side > 0 ? frame.side : Math.min(w, h), u = side / 1080, todo = [];
  var cell = Math.max(1, Math.round((1 + 47 * L.pixelated * L.pixelated) * u));
  if (cell > 1) todo.push("pixelated");
  ["glitch", "chromatic", "crt"].forEach(function (n) { if (L[n]) todo.push(n); });
  if (!any || !todo.length && !L.feedback) return { copy: true };
  var U = frame.under ? [0, 1, 2].map(function (i) { return frame.under[i] / 255 * frame.under[3]; }).concat(frame.under[3]) : [0, 0, 0, 0];
  var Z0 = [0, 0, 0, 0], input = src, last = null, f, i;
  if (L.feedback) {
    t = +t || 0;
    if (!state.has) { state.t0 = state.t1 = t; state.hist = new Im(w, h); state.from = false; }
    else if (t !== state.t1) { state.t0 = state.t1; state.t1 = t; state.hist = state.next; state.from = true; }
    f = L.feedback;
    var dt = clamp(state.t1 - state.t0, 0, 0.1), z = Math.exp(-0.9 * f * dt), th = 0.35 * f * dt;
    last = PASS.feedback(input, state.hist, U, [Math.cos(th) * z, Math.sin(th) * z, state.from ? Math.pow(2, -dt / (0.04 + 0.5 * f * f)) : 0, dt * 60 / 255]);
    input = state.next = render(w, h, last);
    state.has = true;
    U = Z0;
    if (!todo.length) last = PASS.copy(input, U);
  }
  for (i = 0; i < todo.length; i++) {
    var n = todo[i];
    if (n === "pixelated") {
      var C = [cell, 0, 0];
      C[1] = Math.floor(w / 2) - Math.ceil(Math.floor(w / 2) / cell) * cell; C[2] = Math.floor(h / 2) - Math.ceil(Math.floor(h / 2) / cell) * cell;
      last = PASS.blocks(PASS.cells(input, U, C, new Im(w, h)), C);
    } else if (n === "glitch") {
      last = PASS.glitch(input, U, glitchNumbers(L.glitch, calm ? Math.floor(step / 6) : step, w, h, u));
    } else if (n === "chromatic") {
      var k = 0.8 * L.chromatic * (1 + L.chromatic * L.chromatic);
      last = PASS.chromatic(input, U, [12 * u * k, 900 * u * u, k / 67.5]);
    } else {
      var F = clamp(Math.round(4 * u), 1, 8), gw = Math.ceil(w / F), gh = Math.ceil(h / F);
      var g = PASS.down(input, U, F, gw, gh);
      g = render(gw, gh, PASS.blur(g, 2 / gw, 0));
      g = render(gw, gh, PASS.blur(g, 0, 2 / gh));
      last = PASS.crt(input, g, U, [L.crt, u, Math.max(3, 4.5 * u), calm ? 9 : (+t || 0) % 7 * 0.2286 - 0.3]);
    }
    if (i < todo.length - 1) { input = render(w, h, last); U = Z0; }
  }
  return { im: render(w, h, last), last: last };
}

// ---- the test pattern: smooth colours, a transparent border of b pixels; phase moves it
function pattern(w, h, b, phase) {
  var c = document.createElement("canvas"), x = c.getContext("2d", { willReadFrequently: true }), d = x.createImageData(w, h), im = new Im(w, h), i, j;
  c.width = w; c.height = h;
  for (j = 0; j < h; j++) for (i = 0; i < w; i++) {
    var k = 4 * (j * w + i), X = i + 7 * (phase || 0), on = i >= b && j >= b && i < w - b && j < h - b;
    var v = [0.5 + 0.38 * Math.sin(2 * Math.PI * (X / 41 + j / 67)), 0.5 + 0.38 * Math.sin(2 * Math.PI * (X / 59 - j / 37) + 1), 0.5 + 0.38 * Math.cos(2 * Math.PI * (X + 2 * j) / 73)];
    for (var n = 0; n < 3; n++) { d.data[k + n] = on ? Math.round(v[n] * 255) : 0; im.d[k + n] = d.data[k + n] / 255; }
    d.data[k + 3] = on ? 255 : 0; im.d[k + 3] = on ? 1 : 0;
  }
  x.putImageData(d, 0, 0);
  return { canvas: c, im: im };
}

var outs = {};
function out(w, h) {
  var k = w + "x" + h;
  if (!outs[k]) { var c = document.createElement("canvas"); c.width = w; c.height = h; outs[k] = c.getContext("2d", { willReadFrequently: true }); }
  return outs[k];
}
function gpu(target, src, levels, t, step, frame) {
  var w = src.canvas.width, h = src.canvas.height, o = out(w, h);
  o.clearRect(0, 0, w, h);
  var ok = target.draw(src.canvas, o, levels, t, step, frame);
  return { ok: ok, data: o.getImageData(0, 0, w, h).data };
}

// Compares the page's pixels with the reference: the largest difference (of 255) over
// the pixels compared, and how many were left out as edges.
function compare(data, ref) {
  var im = ref.im, w = im.w, h = im.h, max = 0, edges = 0, at = null, x, y, c, d = 0.25;
  for (y = 0; y < h; y++) for (x = 0; x < w; x++) {
    var k = 4 * (y * w + x), a = im.d[k + 3], got = [], want = [];
    for (c = 0; c < 4; c++) { got.push(data[k + c]); want.push(c < 3 ? (a > 0 ? Math.round(im.d[k + c] / a * 255) : 0) : Math.round(a * 255)); }
    if (a < 1) { got = got.map(function (v, i) { return i < 3 ? v * data[k + 3] / 255 : v; }); want = [0, 1, 2].map(function (i) { return im.d[k + i] * 255; }).concat(want[3]); }
    var e = 0;
    for (c = 0; c < 4; c++) e = Math.max(e, Math.abs(got[c] - want[c]));
    if (e <= 2) { if (e > max) max = e; continue; }
    // an edge? the reference a quarter pixel away
    var vx = (x + 0.5) / w, vy = (y + 0.5) / h, base = ref.last(vx, vy), moved = 0;
    [[d, 0], [-d, 0], [0, d], [0, -d]].forEach(function (o) {
      var v = ref.last(vx + o[0] / w, vy + o[1] / h);
      for (c = 0; c < 4; c++) moved = Math.max(moved, Math.abs(v[c] - base[c]) * 255);
    });
    if (moved > 6) { edges++; continue; }
    if (e > max) { max = e; at = [x, y, got.map(Math.round), want.map(Math.round)]; }
  }
  return { max: max, edges: edges, at: at };
}

function same(a, b) { if (a.length !== b.length) return false; for (var i = 0; i < a.length; i++) if (a[i] !== b[i]) return false; return true; }
function source(src) { return src.canvas.getContext("2d").getImageData(0, 0, src.canvas.width, src.canvas.height).data; }

var W = 96, H = 64, FRAME = { under: [20, 40, 90, 1], side: 1080 }, T0 = 2.5, STEP = 30;

// The page's pixels as an image (premultiplied, as the history texture keeps them).
function image(data, w, h) {
  var im = new Im(w, h);
  for (var i = 0; i < data.length; i += 4) for (var c = 0; c < 4; c++) im.d[i + c] = c < 3 ? data[i + c] * data[i + 3] / 65025 : data[i + 3] / 255;
  return im;
}

// One effect (or several) drawn as frames (each { phase, t, step, w, h }) on a fresh
// target (or the one given, with the reference's state for it), against the reference:
// each frame (the worst of them). With feedback alone, the page's last frame is the
// history the reference goes on from (one step at a time: GPU rounding does not add up).
function check(levels, frames, frame, calm, target, state) {
  var own = !target, res = { ok: true, max: 0, edges: 0, at: null }, alone = Object.keys(levels).every(function (k) { return k === "feedback" || !levels[k]; });
  target = target || AsobiScreen.target();
  state = state || {};
  frames.forEach(function (f) {
    var src = pattern(f.w || W, f.h || H, 4, f.phase), got = gpu(target, src, levels, f.t, f.step, frame);
    var ref = reference(state, src.im, levels, f.t, f.step, frame, calm);
    var r = ref.copy ? { max: same(got.data, source(src)) ? 0 : 255, edges: 0 } : compare(got.data, ref);
    if (alone && !ref.copy) state.next = image(got.data, src.im.w, src.im.h);
    res.ok = res.ok && got.ok;
    if (r.max >= res.max) { res.max = r.max; res.at = r.at; }
    res.edges = Math.max(res.edges, r.edges);
  });
  if (own) target.free();
  return res;
}
var ONE = [{ phase: 0, t: T0, step: STEP }];
var THREE = [{ phase: 0, t: T0 - 2 / 60, step: STEP }, { phase: 1, t: T0 - 1 / 60, step: STEP }, { phase: 2, t: T0, step: STEP }];

window.checks = async function () {
  var R = [], put = function (name, pass, detail) { R.push({ name: name, ok: !!pass, detail: detail }); };
  put("one WebGL context, a target from it", AsobiScreen.ok && AsobiScreen.target() !== null && AsobiScreen._gl() instanceof WebGLRenderingContext);

  // each effect alone at a few strengths (glitch at a few steps; feedback over 3 frames)
  [0.25, 0.6, 1].forEach(function (s) {
    NAMES.forEach(function (n) {
      var levels = {}; levels[n] = s;
      (n === "glitch" ? [3, 30, 41] : [STEP]).forEach(function (step) {
        var r = check(levels, n === "feedback" ? THREE : ONE.map(function (f) { return Object.assign({}, f, { step: step }); }), FRAME);
        put(n + " " + s + (n === "glitch" ? " step " + step : "") + " matches the reference", r.ok && r.max <= 2 && r.edges < W * H / 20, r);
      });
    });
  });
  // the canvas's own shorter side, and no background under (an opaque picture)
  var r = check({ crt: 0.6, chromatic: 0.5 }, ONE, {});
  put("crt and chromatic with no frame given match the reference", r.ok && r.max <= 2 && r.edges < W * H / 20, r);

  // the fixed order: all five, against the reference (which runs them in order)
  var all = { crt: 0.6, chromatic: 0.35, glitch: 0.8, pixelated: 0.5, feedback: 0.5 };
  r = check(all, THREE, FRAME);
  put("all five match the reference in the fixed order", r.ok && r.max <= 2 && r.edges < W * H / 10, r);
  r = check({ pixelated: 0.5, chromatic: 1 }, ONE, FRAME);
  put("pixelated then chromatic match the reference", r.ok && r.max <= 2 && r.edges < W * H / 10, r);
  // ... and the other order is something else (so the check above can tell)
  var src = pattern(W, H, 4, 0), t1 = AsobiScreen.target(), got = gpu(t1, src, { pixelated: 0.5, chromatic: 1 }, T0, STEP, FRAME).data;
  var other = reference({}, reference({}, src.im, { chromatic: 1 }, T0, STEP, FRAME).im, { pixelated: 0.5 }, T0, STEP, { side: 1080 });
  var far = 0;
  for (var i = 0; i < got.length; i++) if (Math.abs(got[i] - Math.round(other.im.d[i] * 255)) > 8) far++;
  put("the other order (chromatic, then pixelated) differs", far > got.length / 20, { pixelsOver8: far / 4 });

  // crt's band moves with t and comes round every 7 s (each t as the reference)
  var tb = AsobiScreen.target(), b1 = gpu(tb, src, { crt: 1 }, 1.0, STEP, FRAME).data, b4 = gpu(tb, src, { crt: 1 }, 4.0, STEP, FRAME).data;
  var b8 = gpu(tb, src, { crt: 1 }, 8.0, STEP, FRAME).data;
  tb.free();
  r = check({ crt: 1 }, [{ phase: 0, t: 4.0, step: STEP }, { phase: 0, t: 6.5, step: STEP }], FRAME);
  put("crt: the band moves with t, comes round every 7 s, and matches the reference", !same(b1, b4) && same(b1, b8) && r.ok && r.max <= 2 && r.edges < W * H / 20, r);

  // chromatic's curve k(s) = 0.8 s + 0.8 s^3: 0.5 draws A's look (12 px out from just off the
  // centre + 8 px per 540 px out, times 0.5), 1 draws it 3.2 times as far (1.6 times A's 1)
  var UB = [20, 40, 90].map(function (c) { return c / 255; }).concat(1), moved = [];
  [[0.5, 0.5], [1, 1.6]].forEach(function (c) {
    var tc = AsobiScreen.target(), got = gpu(tc, src, { chromatic: c[0] }, T0, STEP, FRAME).data, lastA = PASS.chromatic(src.im, UB, [12 * c[1], 900, c[1] / 67.5]);
    var ra = compare(got, { im: render(W, H, lastA), last: lastA }), p = src.im.d, far = 0;
    // how far red and blue are from the picture laid on the background (the mean, of 255)
    for (var i = 0; i < got.length; i += 4) {
      far += Math.abs(got[i] - 255 * (p[i] + UB[0] * (1 - p[i + 3]))) + Math.abs(got[i + 2] - 255 * (p[i + 2] + UB[2] * (1 - p[i + 3])));
    }
    moved.push(+(far / got.length * 2).toFixed(2));
    tc.free();
    put("chromatic " + c[0] + ": A's look at " + c[1] + " (k(s) = 0.8 s + 0.8 s^3)", ra.max <= 2 && ra.edges < W * H / 20, ra);
  });
  put("chromatic 1 is stronger than 0.5 (red and blue move half as far again, at least)", moved[1] > moved[0] * 1.5, { moved: moved });

  // drawing twice gives the same pixels (also feedback at the same t)
  var a = gpu(t1, src, all, T0, STEP, FRAME).data, b = gpu(t1, src, all, T0, STEP, FRAME).data;
  put("drawing twice gives the same pixels", same(a, b));
  t1.free();

  // all strengths 0: the source as it is, no WebGL work
  var gl = AsobiScreen._gl(), calls = 0, draw0 = gl.drawArrays;
  gl.drawArrays = function () { calls++; return draw0.apply(gl, arguments); };
  var t2 = AsobiScreen.target(), zero = gpu(t2, src, { crt: 0, chromatic: 0, glitch: 0, pixelated: 0, feedback: 0 }, T0, STEP, FRAME);
  var none = gpu(t2, src, {}, T0, STEP, FRAME);
  put("all 0 gives the source's pixels with no WebGL work", zero.ok && none.ok && same(zero.data, source(src)) && same(none.data, source(src)) && calls === 0, { calls: calls });
  var one = gpu(t2, src, { crt: 0.6 }, T0, STEP, FRAME).data, oneMore = gpu(t2, src, { crt: 0.6, glitch: 0, pixelated: 0 }, T0, STEP, FRAME).data;
  put("a strength 0 skips its pass", same(one, oneMore) && calls > 0);
  gl.drawArrays = draw0;
  t2.free();

  // glitch: the pattern comes from the step only
  var t3 = AsobiScreen.target(), g1 = gpu(t3, src, { glitch: 1 }, 1.0, 17, FRAME).data, g2 = gpu(t3, src, { glitch: 1 }, 7.3, 17, FRAME).data;
  var g3 = gpu(t3, src, { glitch: 1 }, 1.0, 18, FRAME).data;
  put("glitch: the same step at another t gives the same pixels, another step others", same(g1, g2) && !same(g1, g3));
  t3.free();

  // two targets of different sizes on the one context, each with its own feedback (drawn in turn)
  var A = AsobiScreen.target(), B = AsobiScreen.target(), sa = {}, sb = {}, worst = 0, ok2 = true;
  for (var f = 0; f < 6; f++) {
    var ca = check({ feedback: 0.7 }, [{ phase: f, t: T0 + f / 60, step: STEP }], FRAME, false, A, sa);
    var cb = check({ feedback: 0.4 }, [{ phase: -f, t: T0 + f / 60, step: STEP, w: 64, h: 80 }], FRAME, false, B, sb);
    ok2 = ok2 && ca.ok && cb.ok;
    worst = Math.max(worst, ca.max, cb.max);
  }
  put("two targets of different sizes keep their own feedback", ok2 && worst <= 2, { max: worst });

  // reset() forgets the feedback: the next frame is as the first
  A.reset();
  var p5 = pattern(96, 64, 4, 9), g5 = gpu(A, p5, { feedback: 0.7 }, T0 + 1, STEP, FRAME), r5 = reference({}, p5.im, { feedback: 0.7 }, T0 + 1, STEP, FRAME);
  var c5 = compare(g5.data, r5);
  put("reset() forgets the feedback", g5.ok && c5.max <= 2, c5);
  A.free(); B.free();

  // a lost context: draw answers false; restored, it draws again
  var lose = gl.getExtension("WEBGL_lose_context"), t4 = AsobiScreen.target();
  gpu(t4, src, { crt: 0.6 }, T0, STEP, FRAME);
  var lost = new Promise(function (y) { gl.canvas.addEventListener("webglcontextlost", y, { once: true }); });
  lose.loseContext();
  await lost;
  await new Promise(function (y) { setTimeout(y, 20); }); // Chrome allows the restore once the event is done
  var during = gpu(t4, src, { crt: 0.6 }, T0, STEP, FRAME);
  var back = new Promise(function (y, n) { gl.canvas.addEventListener("webglcontextrestored", y, { once: true }); setTimeout(function () { n(new Error("not restored in 3 s")); }, 3000); });
  lose.restoreContext();
  await back;
  var after = gpu(t4, src, { crt: 0.6 }, T0, STEP, FRAME), ca2 = compare(after.data, reference({}, src.im, { crt: 0.6 }, T0, STEP, FRAME));
  put("a lost context: draw answers false, and works again when restored", during.ok === false && after.ok === true && ca2.max <= 2, { during: during.ok, after: after.ok, max: ca2.max });
  t4.free();
  return R;
};

// Under prefers-reduced-motion (the Node side turns it on): a quarter of the strength,
// and the pattern of step floor(step / 6) (so at most twice a second at 12 steps a second).
window.calmChecks = function () {
  var R = [], put = function (name, pass, detail) { R.push({ name: name, ok: !!pass, detail: detail }); };
  put("AsobiScreen.calm follows prefers-reduced-motion", AsobiScreen.calm === true);
  [[0.8, 30], [1, 41]].forEach(function (c) {
    var r = check({ glitch: c[0] }, [{ phase: 0, t: T0, step: c[1] }], FRAME, true);
    put("calm: glitch " + c[0] + " step " + c[1] + " is the reference at " + c[0] / 4 + ", pattern " + Math.floor(c[1] / 6), r.ok && r.max <= 2 && r.edges < W * H / 20, r);
  });
  var t = AsobiScreen.target(), src = pattern(W, H, 4, 0), first = null, changes = 0, prev = null;
  for (var step = 36; step < 48; step++) { // one second at 12 steps a second
    var d = gpu(t, src, { glitch: 1 }, step / 12, step, FRAME).data;
    if (prev && !same(prev, d)) changes++;
    prev = d;
  }
  put("calm: the pattern changes at most twice a second", changes <= 2, { changes: changes });
  // crt's band stays away: another t gives the same pixels, as the reference without the band
  var c1 = gpu(t, src, { crt: 1 }, 1.0, STEP, FRAME).data, c4 = gpu(t, src, { crt: 1 }, 4.0, STEP, FRAME).data;
  var rc = check({ crt: 1 }, [{ phase: 0, t: 4.0, step: STEP }], FRAME, true);
  put("calm: crt's band stays away (another t, the same pixels) and matches the reference", same(c1, c4) && rc.ok && rc.max <= 2 && rc.edges < W * H / 20, rc);
  t.free();
  return R;
};
window.READY = true;
`;

function report(results) {
  console.log(JSON.stringify(results, null, 1));
  for (const r of results) console.log(`${r.ok ? "ok  " : "FAIL"} ${r.name}`);
  const failed = results.filter((r) => !r.ok).length;
  console.log(failed ? `${failed} of ${results.length} failed` : `all ${results.length} passed`);
  return failed;
}

if (!findChrome()) { console.error("Chrome not found (set CHROME=/path/to/chrome)"); process.exit(2); }
const files = { "/check-page.js": { body: PAGE, type: "text/javascript" }, "/screen.js": SCREEN }; // the page's watch first
const page = await open(files, { width: 400, height: 300 });
let failed = 0;
try {
  if (!page.gl) { console.error("no WebGL in this Chrome"); process.exit(3); }
  const results = [{ name: `WebGL: ${page.gl}`, ok: true }];
  results.push(...await page.chrome.evaluate("checks()"));
  await page.chrome.send("Emulation.setEmulatedMedia", { features: [{ name: "prefers-reduced-motion", value: "reduce" }] });
  results.push(...await page.chrome.evaluate("calmChecks()"));
  await page.chrome.send("Emulation.setEmulatedMedia", { features: [] });
  // The page's CSP let it all run (no eval, no blob: worker): nothing was refused.
  const refused = await page.chrome.evaluate("window.__refused || 0");
  results.push({ name: "nothing was refused by the site's Content-Security-Policy", ok: refused === 0, detail: { refused } });
  failed = report(results);
} finally {
  page.close();
}
// Without WebGL: AsobiScreen.ok is false and target() is null (the player draws without effects).
{
  const server = await serve({ "/screen.js": SCREEN });
  const chrome = await launch({ headless: true, width: 200, height: 200, extraArgs: ["--disable-webgl", "--disable-3d-apis"] });
  try {
    await chrome.goto(server.base + "/");
    const r = await chrome.evaluate("({ ok: AsobiScreen.ok, target: AsobiScreen.target(), calm: AsobiScreen.calm })");
    const pass = r.ok === false && r.target === null && r.calm === false;
    console.log(`${pass ? "ok  " : "FAIL"} without WebGL: AsobiScreen.ok is false and target() is null ${JSON.stringify(r)}`);
    if (!pass) failed++;
  } finally {
    chrome.close();
    server.close();
  }
}
process.exit(failed ? 1 : 0);
