/* asobi: the check every Canvas reel passes before it is drawn (DESIGN.md
 * section 16, "安全の境界"). A reel may come from a stranger's link, so only
 * Canvas reel v1 as lib/asobi/canvas.rb writes it gets through, within its
 * limits, counted its way.
 *
 *   AsobiCheck.reel(value)  a fresh plain copy, or throws an AsobiCheckError
 */
(function (g) {
  "use strict";

  // canvas.rb's limits (a text's characters, a font name's and the names in
  // a font too; frames in a part and in all, bands), and a song's src:
  // 20 MB as a data URI.
  var api = { MAX_NODES: 200000, MAX_DEPTH: 1000, MAX_WORK: 20000000, MAX_CHARS: 20000000,
    MAX_TEXT: 10000, MAX_FONT: 100, MAX_NAMES: 32, MAX_SONG: 28000000, MAX_FRAMES: 3600, MAX_ALL_FRAMES: 7200,
    MAX_BANDS: 64 };

  var number = (v) => typeof v === "number" && v - v === 0;
  var index = (v, n) => typeof v === "number" && (v >>> 0) === v && v < n;
  var word = (re) => (v) => typeof v === "string" && re.test(v);

  // Types are letters. A plain one answers true for a value to copy as it is:
  // c g l s f are indices into colors, gradients, looks, shapes and fonts, W
  // a text's words, m a font's name, Z the code, I and Y a song's id and src,
  // w a name looked up before, k a key, d a band, q a note. The others are in
  // check and items; several letters are a list of them, "*" and a type a table.
  var PLAIN = {
    n: number,
    p: (v) => number(v) && v > 0,
    z: (v) => number(v) && v >= 0,
    a: (v) => number(v) && v >= 0 && v <= 1,
    A: (v) => number(v) && v > 0 && v < 1,
    b: (v) => index(v, 256),
    c: (v) => index(v, sizes.colors),
    g: (v) => index(v, sizes.gradients),
    l: (v) => index(v, sizes.looks),
    s: (v) => index(v, sizes.shapes),
    f: (v) => index(v, sizes.fonts),
    O: word(/^(center|left|right|top|bottom|(top|bottom)_(left|right))$/),
    R: word(/^(nonzero|evenodd)$/),
    B: word(/^(screen|multiply|overlay|lighten|darken|difference)$/),
    W: (v) => typeof v === "string" && v.length > 0 && v.length <= api.MAX_TEXT,
    m: (v) => typeof v === "string" && v.length <= api.MAX_FONT && /^[\p{L}\p{M}\p{Nd} _.-]+$/u.test(v),
    Z: (v) => v === null || typeof v === "string",
    I: word(/^[0-9a-f]{12}$/),
    Y: (v) => typeof v === "string" && v.length <= api.MAX_SONG,
    t: (v) => v === true,
    x: (v) => v === false,
    w: (v) => typeof v === "string",
    k: word(/^(.|[A-Za-z][A-Za-z0-9]+)$/su), // as 0.3: a character, or a key's name
    o: word(/^(pop|kick|snare|hat|clap|bell)$/),
    e: word(/^(mic|music)$/),
    u: word(/^(mouse_x|mouse_y|mic|music)$/),
    h: word(/^(low|mid|high|pitch)$/),
    d: (v) => index(v, bands) && (banded = true),
    q: (v) => index(v, 128),
    j: (v) => index(v, api.MAX_BANDS + 1) && v > 0
  };

  // Lists that start with their kind: the types of the items after it (a
  // glow may leave out its colour; more nodes are in root).
  var NODES = { __proto__: null, place: "MN", look: "LN", use: "U", react: "KN", later: "pN" };
  var SHAPES = { __proto__: null, circle: "p", ellipse: "pp", rect: "nnpp", path: "PR", text: "WpfOnn" };
  var GRADIENTS = { __proto__: null, linear: "nnnnC", radial: "nnzC" };
  var EFFECTS = { __proto__: null, glow: "zc", blur: "z", shadow: "nnzc", clip: "N", tile: "N" };

  // Objects: the types of their fields ("?" may be left out, "=" is CONSTANT's).
  var TOP = { __proto__: null, asobi: "=", v: "=", view: "nnzz", background: "bbba", fps: "=", colors: "*bbba",
    gradients: "*G", looks: "*Q", shapes: "*H", fonts: "*F", shared: "*S", frames: "?T", scene: "X", values: "?V",
    grain: "?a", code: "Z", error: "=", controls: "?=", song: "?J", pending: "?=" };
  var CONSTANT = { __proto__: null, asobi: "canvas", v: 1, fps: 60, error: null, controls: false, pending: true };
  var LOOK = { __proto__: null, fill: "?c", fill_gradient: "?g", fill_shift: "?t", stroke: "?c", stroke_gradient: "?g",
    stroke_shift: "?t", width: "?p" };
  var LAYER = { __proto__: null, alpha: "?A", sheet: "?gnnpp", effects: "?E", blend: "?B", region: "?nnpp" };
  var SONG = { __proto__: null, id: "I", src: "Y", volume: "?a" };
  var VALUES = { __proto__: null, bands: "j" };
  var WORDS = { __proto__: null, spin: { clockwise: "?x" }, pulse: { to: "z" }, sway: { by: "n" }, orbit: { radius: "z" },
    fade: { from: "?a", to: "a" }, flash: { from: "a", to: "a" }, bounce: { height: "n" }, drift: { dx: "n", dy: "n" },
    shift_color: { from: "c", to: "c" } };
  var TURNS = { __proto__: null, click: {}, hover: {}, key: { key: "?k" }, beat: { from: "e" },
    value: { from: "u", what: "?h", band: "?d" } };
  for (var k in WORDS) WORDS[k] = Object.assign({ __proto__: null, is: "w", every: "p", delay: "?p", peak: "?p" }, WORDS[k]);
  for (k in TURNS) TURNS[k] = Object.assign({ __proto__: null, turn: "w" }, TURNS[k], k === "value" ? {} : { sound: "?o", note: "?q" });
  var SONG_SRC = /^(assets\/[\w-][\w.-]{0,254}|data:audio\/(mpeg|wav|mp4|aac|ogg|flac|webm);base64,[A-Za-z0-9+\/]*={0,2})$/;

  // A check's state (S: see root, pts: use, fp: frames).
  var S = [], MARK = [], sp = 0, size, total, deepest, drawn, holes, hdeep, bare, needs, parts, sharing, sizes, bands,
    banded, costs, shifts, pts, framesIn, framesOut, fdone, fp;

  function fail(why) {
    S.length = sp = 0;
    var e = new Error("Canvas reel: " + why);
    e.name = "AsobiCheckError";
    throw e;
  }

  // Each value counted holds a character of the JSON at least, and a string
  // one more for each of its own: so the sum never passes the length
  // canvas.rb checked (a song's src aside), and it bounds the work here.
  function spend(n) {
    if ((size += n) > api.MAX_CHARS) fail("longer than " + api.MAX_CHARS + " characters");
  }

  function grow(n) {
    if ((total += n) > api.MAX_NODES) fail("more than " + api.MAX_NODES + " nodes");
  }

  function reach(level) {
    if (level > deepest && (deepest = level) > api.MAX_DEPTH) fail("deeper than " + api.MAX_DEPTH);
  }

  // What a frame draws: path numbers and text characters, every copy counted.
  function draws(n) {
    if ((drawn += n) > api.MAX_WORK) fail("more than " + api.MAX_WORK + " path numbers and characters to draw");
  }

  function list(v, min, max, what) {
    if (!Array.isArray(v) || v.length < min || v.length > max) fail("bad " + what);
    spend(v.length);
    return v;
  }

  function each(v, f) {
    for (var out = [], i = 0; i < v.length; i++) out.push(f(v[i]));
    return out;
  }

  // A checked copy of v of type t, at a node's lv (see root).
  function check(v, t, lv) {
    if (t[0] === "*") {
      t = t.slice(1);
      return each(list(v, 0, Infinity, "table"), (x) => check(x, t, 0));
    }
    if (t.length > 1) return items(v, t, 0, lv, "list");
    if (PLAIN[t]) {
      if (!PLAIN[t](v)) fail("bad value (" + t + ")");
      if (typeof v === "string" && t !== "Y") spend(v.length);
      return v;
    }
    switch (t) {
      case "U": return use(v, lv);
      case "M": return items(v, "nnnnnn", 0, lv, "matrix");
      case "r": return items(v, "nnzz", 0, lv, "room");
      case "P": return path(v);
      case "C": return each(list(v, 2, 16, "gradient"), (x) => check(x, "c"));
      case "E": return each(list(v, 1, 4, "effects"), (x) => tagged(x, EFFECTS, lv, "effect"));
      case "F": return each(list(v, 1, api.MAX_NAMES, "font"), (x) => check(x, "m"));
      case "G": return tagged(v, GRADIENTS, lv, "gradient");
      case "H": return shape(tagged(v, SHAPES, lv, "shape"));
      case "Q": return look(v);
      case "L": return layer(v, lv);
      case "J": return song(v);
      case "V": return object(v, VALUES, 0, "values");
      case "D": // a word's fields, by its name
        v = object(v, WORDS[v && v.is] || fail("bad word"), 0, "a word");
        return v.peak > v.every ? fail("bad word") : v;
      case "K": // a react's, by its turn: a sound or a note; a sound's part or a band, of the mic or the music
        v = object(v, TURNS[v && v.turn] || fail("bad react"), 0, "a react");
        return "sound" in v && "note" in v || "what" in v && "band" in v || ("what" in v || "band" in v) && v.from[1] === "o"
          ? fail("bad react") : v;
      case "S": // a shared part, by itself within the limits
        sharing = true;
        v = root([v], 0)[0];
        sharing = false;
        parts = pts.push([total, deepest, drawn, needs]);
        return v;
      case "T": // the frames parts no shared part used
        while (fdone < framesIn.length) frames(fdone);
        return framesOut;
      case "X": // ["group", []] only here: a picture that draws nothing
        if (Array.isArray(v) && v.length === 2 && v[0] === "group" && Array.isArray(v[1]) && !v[1].length) return ["group", []];
        v = root([v], 0)[0];
        if (needs) fail("a shift look outside shift_color");
        return v;
    }
  }

  // A copy of list x: its kind (from 1), then an item of each type in types
  // (N: a window, a node one level under its look).
  function items(x, types, from, lv, what) {
    list(x, types.length + from, types.length + from, what);
    for (var out = x.slice(0, from), i = 0; i < types.length; i++) {
      if (types[i] === "N") later(out, out.length, x[i + from], lv + 4);
      else out.push(check(x[i + from], types[i], lv));
    }
    return out;
  }

  // A list that starts with its kind, a key of map.
  function tagged(x, map, lv, what) {
    if (!Array.isArray(x) || typeof x[0] !== "string" || typeof map[x[0]] !== "string") fail("bad " + what);
    return items(x, x[0] === "glow" && x.length === 2 ? "z" : map[x[0]], 1, lv, x[0]);
  }

  // A shape, and what drawing it once costs: a path's numbers, a text's characters.
  function shape(s) {
    costs.push(s[0] === "path" || s[0] === "text" ? s[1].length : 0);
    return s;
  }

  // Node x at lv, its copy to go in into[at]: counted now, checked from S.
  function later(into, at, x, lv) {
    into[at] = null;
    S[sp++] = x;
    S[sp++] = into;
    S[sp++] = at;
    S[sp++] = lv;
    grow(1);
  }

  // The nodes of a shared part, a frame or the scene, from level 1, one at a
  // time from the stack S (a reel may be 1,000 deep), counted as canvas.rb
  // counts. On S with each: its copy's list and place, and lv: its level << 2,
  // | 1 under a shift_color word, | 2 where a hole may be.
  function root(nodes, flags) {
    var base = sp, out = [], i, x, y, k, c, into, at, lv, level;
    total = deepest = drawn = holes = hdeep = bare = needs = 0;
    for (i = 0; i < nodes.length; i++) later(out, i, nodes[i], 4 | flags);
    while (sp > base) {
      lv = S[--sp];
      at = S[--sp];
      into = S[--sp];
      x = S[--sp];
      if (x === MARK) { // a frames node's child (if any) done: the biggest frame, its holes drawing the child
        k = total - at;
        grow(best(fp[into][0], k) - k);
        k = drawn - lv;
        draws(best(fp[into][1], k) - k);
        continue;
      }
      reach(level = lv >> 2);
      k = 0;
      switch (Array.isArray(x) && x[0]) {
        case "draw":
          if (!index(c = list(x, 3, 3, "draw")[1], sizes.shapes) || !index(i = x[2], sizes.looks)) fail("bad draw");
          draws(costs[c]);
          if (shifts[i] && !(lv & 1)) needs = 1;
          y = ["draw", c, i];
          break;
        case "move":
          if (!number(list(x, 4, 4, "move")[1]) || !number(x[2])) fail("bad move");
          y = ["move", x[1], x[2], null];
          k = 3;
          break;
        case "group":
        case "tiles":
          c = list(list(x, 2, 2, x[0])[1], 2, Infinity, x[0]);
          y = [x[0], []];
          for (i = 0; i < c.length; i++) later(y[1], i, c[i], lv + 4);
          break;
        case "word": // its child under it
          y = items(x, "DNr", 1, lv | (x[1] && x[1].is === "shift_color"), "word");
          break;
        case "frames": // a part of the frames table, counted at MARK; a hole in it draws the child
          c = list(x, 5, 6, "frames node")[1];
          if (!index(c, framesIn.length) || !PLAIN.p(x[2]) || !PLAIN.z(x[3])) fail("bad frames node");
          if (c >= fdone) sharing ? need(c) : fail("bad frames node");
          if (!fp[c][3] !== (x.length === 5)) fail("bad frames node"); // a child exactly when its frames have holes
          reach(level + fp[c][2]);
          if (fp[c][5] && !(lv & 1)) needs = 1;
          y = ["frames", c, x[2], x[3], check(x[4], "r")];
          S[sp++] = MARK, S[sp++] = c, S[sp++] = total, S[sp++] = drawn;
          k = x.length === 6 && 5; // one under the deepest hole, where no hole may be
          lv = level + fp[c][3] << 2 | (fp[c][4] ? lv & 1 : 1);
          break;
        case "hole": // in a frame only
          if (!(list(x, 1, 1, "hole") && lv & 2)) fail("bad hole");
          holes++;
          if (level > hdeep) hdeep = level;
          if (!(lv & 1)) bare = 1;
          y = ["hole"];
          break;
        default:
          y = tagged(x, NODES, lv, "node");
      }
      if (k) later(y, k, x[k], lv + 4);
      into[at] = y;
    }
    return out;
  }

  // A shared part before this one: its nodes, depth and work, each use; its
  // shift looks need a shift_color word above the use.
  function use(v, lv) {
    var p = index(v, parts) ? pts[v] : fail("bad use");
    grow(p[0]);
    reach((lv >> 2) + p[1]);
    draws(p[2]);
    if (p[3] && !(lv & 1)) needs = 1;
    return v;
  }

  // Frames part m, frame by frame, each by itself within the limits (a hole
  // 1 node). fp[m]: the hulls of its frames' nodes and works by their holes,
  // its depth, deepest hole, a hole outside shift_color, a shift look needing one.
  function frames(m) {
    var h = [], n = [], w = [], d = 0, hd = 0, b = 0, ne = 0;
    framesOut[m] = each(framesIn[m], (f) => {
      f = root(list(f, 0, Infinity, "frame"), 2);
      h.push(holes);
      n.push(total);
      w.push(drawn);
      d = Math.max(d, deepest);
      hd = Math.max(hd, hdeep);
      b |= bare;
      ne |= needs;
      return f;
    });
    fp[m] = [hull(h, n), hull(h, w), d, hd, b, ne];
    fdone = m + 1;
  }

  // Frames parts up to k now, for the shared part being checked: they use
  // only the shared parts before it.
  function need(k) {
    var keep = [total, deepest, drawn, needs];
    sharing = false;
    while (fdone <= k) frames(fdone);
    sharing = true;
    [total, deepest, drawn, needs] = keep;
  }

  // The corners [h, n, h, n ...] of the upper hull of the points (h[i], n[i]).
  function hull(h, n) {
    var out = [], m;
    h.map((_, i) => i).sort((a, b) => h[a] - h[b] || n[a] - n[b]).forEach((i) => {
      while ((m = out.length) && (out[m - 2] === h[i] || m > 2 &&
          (out[m - 2] - out[m - 4]) * (n[i] - out[m - 3]) >= (out[m - 1] - out[m - 3]) * (h[i] - out[m - 4]))) out.length = m - 2;
      out.push(h[i], n[i]);
    });
    return out;
  }

  // The most of n + c * h on hull p: it rises along p, then falls.
  function best(p, c) {
    for (var lo = 0, hi = p.length / 2 - 1, mid; lo < hi; ) {
      mid = lo + hi >> 1;
      if (p[2 * mid + 3] + c * p[2 * mid + 2] >= p[2 * mid + 1] + c * p[2 * mid]) lo = mid + 1;
      else hi = mid;
    }
    return p[2 * lo + 1] + c * p[2 * lo];
  }

  // A copy of object v with the fields of map, in map's order.
  function object(v, map, lv, what) {
    if (!v || typeof v !== "object" || Array.isArray(v)) fail(what + " is not an object");
    var keys = Object.keys(v), out = {}, k, t;
    keys.forEach((k) => { if (typeof map[k] !== "string") fail("an unknown field in " + what); });
    spend(keys.length);
    for (k in map) {
      t = map[k].replace("?", "");
      if (keys.includes(k)) out[k] = t !== "=" ? check(v[k], t, lv) : v[k] === CONSTANT[k] ? v[k] : fail("bad " + k);
      else if (t === map[k]) fail("no " + k + " in " + what);
    }
    return out;
  }

  // A look: a fill, a line (with its width) or both, each a colour, a
  // gradient or shift_color's colour.
  function look(x) {
    var o = object(x, LOOK, 0, "a look"), k = Object.keys(o).join(" ");
    if (!k || !/^(fill\w*)?( ?stroke\w* width)?$/.test(k)) fail("bad look");
    shifts.push(/shift/.test(k));
    return o;
  }

  // A look node's look: a region exactly when it has a sheet or effects.
  function layer(x, lv) {
    var o = object(x, LAYER, lv, "a look node");
    if (!Object.keys(o).length || ("sheet" in o || "effects" in o) !== ("region" in o)) fail("bad look node");
    return o;
  }

  // Path numbers: a command (M L C Q Z: 0 to 4), its numbers, the next command...
  function path(p) {
    list(p, 1, Infinity, "path");
    for (var i = 0, n; i < p.length; i += n + 1) {
      if (!index(p[i], 5) || i + (n = [2, 2, 6, 4, 0][p[i]]) >= p.length) fail("bad path");
      for (var j = i + 1; j <= i + n; j++) if (!number(p[j])) fail("bad path");
    }
    return p.slice();
  }

  // A song's src: the live view's, the playground's, the site's or a data URI.
  function song(s) {
    var o = object(s, SONG, 0, "the song");
    if (o.src !== "/song/" + o.id && o.src !== "user/" + o.id && !SONG_SRC.test(o.src)) fail("bad song");
    return o;
  }

  function reel(v) {
    if (v && v.error) fail("an error reel");
    var own = (k) => Object.prototype.propertyIsEnumerable.call(v, k), out, all = 0; // a field Object.keys sees
    size = sp = fdone = parts = 0;
    banded = sharing = false;
    costs = [];
    shifts = [];
    pts = [];
    framesOut = [];
    fp = [];
    sizes = {}; // every table is checked whole before a copy is answered
    ["colors", "gradients", "looks", "shapes", "fonts"].forEach((k) => {
      sizes[k] = v && Array.isArray(v[k]) ? v[k].length : 0;
    });
    bands = v && own("values") && v.values && PLAIN.j(v.values.bands) ? v.values.bands : 0; // checked in its turn
    framesIn = v && own("frames") ? list(v.frames, 1, Infinity, "frames") : [];
    each(framesIn, (p) => {
      if ((all += list(p, 1, api.MAX_FRAMES, "frames").length) > api.MAX_ALL_FRAMES) fail("more than 7200 frames");
    });
    out = object(v, TOP, 0, "the reel");
    if (banded !== own("values")) fail("values exactly when a react has a band");
    S.length = 0;
    return out;
  }

  api.reel = reel;
  g.AsobiCheck = Object.freeze(api);
  if (typeof module !== "undefined" && module.exports) module.exports = api;
})(typeof self !== "undefined" ? self : this);
