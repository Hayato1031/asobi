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
  // a font too; frames in a part and in all, numbers in tracks, bands), and a
  // song's src: 20 MB as a data URI.
  var api = { MAX_NODES: 200000, MAX_DEPTH: 1000, MAX_WORK: 20000000, MAX_CHARS: 20000000, MAX_TEXT: 10000, MAX_FONT: 100,
    MAX_NAMES: 32, MAX_SONG: 28000000, MAX_FRAMES: 3600, MAX_ALL_FRAMES: 7200, MAX_TRACKED: 8000000, MAX_BANDS: 64 };

  var number = (v) => typeof v === "number" && v - v === 0;
  var index = (v, n) => typeof v === "number" && (v >>> 0) === v && v < n;
  var word = (re, n) => (v) => typeof v === "string" && !(v.length > n) && re.test(v);

  // Types are letters. A plain one answers true for a value to copy as it is:
  // c g f are indices into colors, gradients and fonts, W a text's words, m a
  // font's name, Z the code, I and Y a song's id and src, w a name looked up
  // before, k a key, d a band, q a note, r a slider's name, v an ease, / an
  // OSC address, # a track.
  // The others are in check and items; several letters are a list of them,
  // "*" and a type a table.
  var PLAIN = {
    n: number,
    p: (v) => number(v) && v > 0,
    z: (v) => number(v) && v >= 0,
    a: (v) => number(v) && v >= 0 && v <= 1,
    A: (v) => number(v) && v > 0 && v < 1,
    b: (v) => index(v, 256),
    c: (v) => index(v, sizes.colors) && joins(lives.bbba[v]),
    g: (v) => index(v, sizes.gradients) && joins(lives.G[v]),
    f: (v) => index(v, sizes.fonts),
    O: word(/^(center|left|right|top|bottom|(top|bottom)_(left|right))$/),
    R: word(/^(nonzero|evenodd)$/),
    B: word(/^(screen|multiply|overlay|lighten|darken|difference)$/),
    W: word(/./su, api.MAX_TEXT),
    m: word(/^[\p{L}\p{M}\p{Nd} _.-]+$/u, api.MAX_FONT),
    Z: (v) => v === null || typeof v === "string",
    I: word(/^[0-9a-f]{12}$/),
    Y: word(/(?:)/, api.MAX_SONG),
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
    j: (v) => index(v, api.MAX_BANDS + 1) && v > 0,
    r: word(/^(?!.* $)\p{L}[\p{L}\p{M}\p{Nd} _-]*$/u, 32),
    v: word(/^(smooth|linear|snap|bounce)$/),
    "/": word(/^\/[\w.\/-]{1,63}$/),
    "#": (v) => typeof v === "string" && /^[0-5][ !#-;=?-\[\]-~]+$/.test(v) && track(v)
  };

  // "name:type ...": kinds of lists and their items' types (a glow may leave out
  // its colour; more nodes in root); objects' fields ("?" optional, "=" CONSTANT's).
  var NODES = fields("place:MN look:LN use:U later:pN");
  var SHAPES = fields("circle:p ellipse:pp rect:nnpp path:PR text:WpfOnn");
  var GRADIENTS = fields("linear:nnnnC radial:nnzC");
  var EFFECTS = fields("glow:zc blur:z shadow:nnzc clip:N tile:N");
  var TOP = fields("asobi:= v:= view:nnzz background:bbba fps:= tracks:?*# colors:*bbba gradients:*G looks:*Q shapes:*H fonts:*F " +
    "shared:*S frames:?T scene:X values:?V grain:?a screen:?i code:Z error:= controls:?= song:?J pending:?=");
  var PART = fields("n:n items:$ between:?t");
  var CONSTANT = { asobi: "canvas", v: 1, fps: 60, error: null, controls: false, pending: true };
  var LOOK = fields("fill:?c fill_gradient:?g fill_shift:?t stroke:?c stroke_gradient:?g stroke_shift:?t width:?p");
  var LAYER = fields("alpha:?A sheet:?gnnpp effects:?E blend:?B region:?nnpp");
  var SONG = fields("id:I src:Y volume:?a");
  var VALUES = fields("sliders:?D toggles:?K bands:?j osc:?@");
  var SCREEN = fields("feedback:?y pixelated:?y glitch:?y chromatic:?y crt:?y");
  var WORDS = { __proto__: null, spin: "clockwise:?x", pulse: "to:z height:?z", sway: "by:n", orbit: "radius:z", fade: "from:?a to:a",
    flash: "from:a to:a", bounce: "height:n", drift: "dx:n dy:n", shift_color: "from:c to:c more:?*c" };
  var TURNS = { __proto__: null, click: "", hover: "", key: "key:?k", beat: "from:e", osc: "osc:/",
    value: "key:?k from:?u slider:?r beat:?e what:?h band:?d osc:?/ lo:?n hi:?n hit:?t" };
  for (var k in WORDS) WORDS[k] = fields("is:w every:p delay:?p peak:?p ease:?v " + WORDS[k]);
  for (k in TURNS) TURNS[k] = fields("turn:w " + TURNS[k] + " toggle:?t" + (k === "value" ? "" : " sound:?o note:?q"));
  var SONG_SRC = /^(assets\/[\w-][\w.-]{0,254}|data:audio\/(mpeg|wav|mp4|aac|ogg|flac|webm);base64,[A-Za-z0-9+\/]*={0,2})$/;

  // A check's state (S: see root, pts: use, fp and sums: frames, life and lives: joins).
  var S = [], MARK = [], sp = 0, size, total, deepest, drawn, holes, hdeep, bare, needs, parts, sharing, sizes, bands,
    banded, costs, shifts, pts, framesIn, framesOut, fdone, fp, sums, used, sc, tracks, counted, life, lives;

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

  function plain(v, p, t) {
    if (!p(v)) return tracked(v, p, t);
    if (typeof v === "string" && t !== "Y") spend(v.length);
    return v;
  }

  // [k] for a number: track k, its least and its most good there (r g b: whole ones).
  function tracked(v, p, t) {
    var T = Array.isArray(v) && v.length < 2 && index(v[0], tracks.length) && tracks[v[0]];
    if (!T || !/[npzaAb]/.test(t) || !p(T.lo) || !p(T.hi) || t === "b" && T.u > 1) fail("bad value (" + t + ")");
    spend(1);
    return joins(T.length) && [v[0]];
  }

  // Tracks n long (0: none) are all as long as the life of what they are in: an
  // item's frames; in a table's entry 0 until its first (then in lives); -1: none may be.
  function joins(n) { return !n || n === life || (life ? fail("a track out of place") : life = n); }

  // Reads track s (docs/canvas-reel-v1.md, "Tracks"): T.u times its numbers, counted before they take memory.
  function track(s) {
    for (var way = s.charCodeAt(0) % 3, T, i, n, a, b, c, d, v, m, x, lo, hi; ; T = new Int32Array(n), lo = 1 / 0, hi = -lo) {
      for (i = 1, n = a = b = 0; i < s.length; ) {
        x = s[i] === " " && i++; // the last difference, v times more
        for (v = 0, m = 1; c = s.charCodeAt(i++), c -= 33 + (c > 34) + (c > 60) + (c > 62) + (c > 92), c > 44; m *= 45) v += (c - 45) * m;
        v += c < 0 ? NaN : c * m; // (NaN: cut short, refused below)
        if (!x) d = v % 2 ? (v + 1) / -2 : v / 2, v = 1;
        if (!T) n += v + d * 0; // (NaN too: no difference before the space)
        else for (; v--; b = a, a = T[n++] = x) {
          x = way > 1 ? 2 * a - b + d : way ? a + d : d;
          if (x !== (x | 0)) return;
          if (x < lo) lo = x;
          if (x > hi) hi = x;
        }
      }
      if (T) return T.u = s < "3" ? 1000 : 1, T.lo = lo / T.u, T.hi = hi / T.u, life = T;
      if (!n) return;
      if ((counted += n) > api.MAX_TRACKED) fail("more than " + api.MAX_TRACKED + " numbers in tracks");
    }
  }

  // A checked copy of v of type t, at a node's lv (see root).
  function check(v, t, lv) {
    if (PLAIN[t]) return plain(v, PLAIN[t], t);
    if (t[0] === "*") {
      var L = lives[t = t.slice(1)];
      return each(list(v, +(t === "#"), Infinity, "table"), (x) => {
        life = L ? 0 : -1;
        x = check(x, t, 0);
        if (L) L.push(life), life = -1;
        return x;
      });
    }
    if (t.length > 1) return items(v, t, 0, lv, "list");
    switch (t) {
      case "U": return use(v, lv);
      case "M": return items(v, "nnnnnn", 0, lv, "matrix");
      case "P": return path(v);
      case "C": return each(list(v, 2, 16, "gradient"), (x) => check(x, "c"));
      case "E": return each(list(v, 1, 4, "effects"), (x) => tagged(x, EFFECTS, lv, "effect"));
      case "F": return each(list(v, 1, api.MAX_NAMES, "font"), (x) => check(x, "m"));
      case "G": return tagged(v, GRADIENTS, lv, "gradient");
      case "H": return shape(tagged(v, SHAPES, lv, "shape"));
      case "Q": return look(v);
      case "L": return layer(v, lv);
      case "J": return song(v);
      case "V": return object(v, VALUES, "values");
      case "i": return sc;
      case "y": return PLAIN.a(v) ? v : (v = head(v)).turn === "value" ? v : fail("bad screen");
      case "D": // sliders, toggles, OSC addresses (@): each one a react uses, once
      case "K":
      case "@":
        return each(list(v, 1, 16, "values"), (x) => used.delete(t + check(x, t < "D" ? "/" : t < "K" ? "r" : "k")) ? x : fail("bad values"));
      case "S": // a shared part, by itself within the limits
        sharing = true;
        v = root([v], 0)[0];
        sharing = false;
        parts = pts.push([total, deepest, drawn, needs]);
        return v;
      case "T": // the frames parts no shared part used
        while (fdone < framesIn.length) frames(fdone);
        return framesOut;
      case "$":
        return each(list(v, 0, Infinity, "items"), (x) => {
          var a = list(x, 3, 3, "item")[0], z = x[1];
          if (!index(z, sums[0].length - 1) || !index(a, z + 1)) fail("bad item");
          life = z - a + 1;
          return [a, z, live([x[2]], a, z)[0]];
        });
      case "X": // ["group", []] only here: a picture that draws nothing
        if (Array.isArray(v) && v.length === 2 && v[0] === "group" && Array.isArray(v[1]) && !v[1].length) return ["group", []];
        v = root([v], 0)[0];
        if (needs) fail("a shift look outside shift_color");
        return v;
    }
  }

  // A copy of list x: its kind (from 1), then an item of each type (N: a
  // window, a node one level under its look).
  function items(x, types, from, lv, what) {
    list(x, types.length + from, types.length + from, what);
    for (var out = x.slice(0, from), i = 0; i < types.length; i++) {
      if (types[i] === "N") later(out, out.push(null) - 1, x[i + from], lv + 4);
      else out.push(check(x[i + from], types[i], lv));
    }
    return out;
  }

  // A list that starts with its kind, one of f's.
  function tagged(x, f, lv, what) {
    var t = Array.isArray(x) && typeof x[0] === "string" && f.t[f.at[x[0]]] || fail("bad " + what);
    return items(x, x[0] === "glow" && x.length === 2 ? "z" : t, 1, lv, x[0]);
  }

  function room(v) {
    return Array.isArray(v) && v.length === 4 && number(v[0]) && number(v[1]) && PLAIN.z(v[2]) && PLAIN.z(v[3])
      ? (spend(4), [v[0], v[1], v[2], v[3]]) : fail("bad room");
  }

  // A shape, and what drawing it once costs: a path's numbers, a text's characters.
  function shape(s) {
    costs.push(s[0] === "path" || s[0] === "text" ? s[1].length : 0);
    return s;
  }

  // Node x at lv, its copy to go in into[at] (at -n: n nodes x, theirs in into,
  // the last first): counted now, checked from S.
  function later(into, at, x, lv) {
    S[sp++] = x, S[sp++] = into, S[sp++] = at, S[sp++] = lv;
    grow(at < 0 ? -at : 1);
  }

  // The nodes of a shared part, a frame or the scene, from level 1, one at a
  // time from the stack S (a reel may be 1,000 deep), counted as canvas.rb
  // counts. lv: a node's level << 2, | 1 under a shift_color word, | 2 where
  // a hole may be. An only child (k) is next.
  function root(nodes, flags) {
    var base = sp, out = nodes.slice(), i, x, y, k = 0, c, into, at, lv, level;
    total = drawn = holes = 0;
    if (!flags) deepest = hdeep = bare = needs = 0;
    if (nodes.length) later(out, -nodes.length, nodes, 4 | flags);
    while (k || sp > base) {
      if (k) into = y, at = k, x = x[k], lv += 4;
      else {
        lv = S[--sp], at = S[--sp], into = S[--sp], x = S[--sp];
        if (x === MARK) { // a frames node's child (if any) done: the biggest frame, its holes drawing the child
          c = total - at;
          grow(best(fp[into][0], c) - c);
          c = drawn - lv;
          draws(best(fp[into][1], c) - c);
          continue;
        }
        if (at < 0) { // a list's next node
          if (at < -1) S[sp + 2] = at + 1, sp += 4;
          x = x[at = -1 - at];
        }
      }
      reach(level = lv >> 2);
      k = 0;
      switch (Array.isArray(x) && x[0]) {
        case "draw":
          if (!index(c = list(x, 3, 3, "draw")[1], sizes.shapes) || !index(i = x[2], sizes.looks)) fail("bad draw");
          joins(lives.H[c]), joins(lives.Q[i]);
          draws(costs[c]);
          if (shifts[i] && !(lv & 1)) needs = 1;
          y = ["draw", c, i];
          break;
        case "move":
          y = ["move", plain(list(x, 4, 4, "move")[1], number, "n"), plain(x[2], number, "n"), null];
          k = 3;
          break;
        case "group":
        case "tiles":
          c = list(list(x, 2, 2, x[0])[1], 2, Infinity, x[0]);
          y = [x[0], c.slice()];
          later(y[1], -c.length, c, lv + 4);
          break;
        case "word": // its fields by its name, its child, its room
          c = list(x, 4, 4, "word")[1];
          i = life, life = -1;
          y = ["word", object(c, WORDS[c && c.is] || fail("bad word"), "a word"), null, null];
          life = i;
          if (y[1].peak > y[1].every) fail("bad word");
          later(y, 2, x[2], lv + 4 | (c.is === "shift_color"));
          y[3] = room(x[3]);
          break;
        case "react":
          i = life, life = -1;
          y = ["react", head(list(x, 3, 3, "react")[1]), null];
          life = i;
          k = 2;
          break;
        case "frames": // a part of the frames table, counted at MARK; a hole in it draws the child
          c = list(x, 5, 6, "frames node")[1];
          if (!index(c, framesIn.length) || !PLAIN.p(x[2]) || !PLAIN.z(x[3])) fail("bad frames node");
          if (c >= fdone) sharing ? need(c) : fail("bad frames node");
          if (!fp[c][3] !== (x.length === 5)) fail("bad frames node"); // a child exactly when its frames have holes
          reach(level + fp[c][2]);
          if (fp[c][5] && !(lv & 1)) needs = 1;
          y = ["frames", c, x[2], x[3], room(x[4])];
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
          if (x[0] === "later" && !number(x[1])) fail("bad later");
      }
      into[at] = y;
      if (k) grow(1);
    }
    return out;
  }

  // A react's head (a screen effect's too) by its turn: a sound or a note, a part or band of the
  // mic or music, one source, an address's lo and hi (both, apart) or hit, a toggle's key.
  function head(c) {
    c = object(c, TURNS[c && c.turn] || fail("bad react"), "a react");
    if ("sound" in c && "note" in c || "what" in c && "band" in c || ("what" in c || "band" in c) && !PLAIN.e(c.from) ||
      c.turn === "value" && !c.from + !c.slider + !c.key + !c.beat + !c.osc !== 4 ||
      ("lo" in c || "hi" in c) && !(c.lo - c.hi && c.osc && !c.hit) || c.hit && !c.osc) fail("bad react");
    c.slider && used.add("D" + c.slider);
    c.osc && used.add("@" + c.osc);
    c.toggle && (c.key ? used.add("K" + c.key) : c.turn === "click" || fail("bad react"));
    return c;
  }

  // A shared part before this one: its nodes, depth and work, each use; its
  // shift looks need a shift_color word above the use.
  function use(v, lv) {
    var p = index(v, parts) ? pts[v] : fail("bad use");
    joins(lives.S[v]);
    grow(p[0]);
    reach((lv >> 2) + p[1]);
    draws(p[2]);
    if (p[3] && !(lv & 1)) needs = 1;
    return v;
  }

  // Frames part m, its frames or items, each frame by itself within the limits
  // (a hole 1 node). fp[m]: the hulls of its frames' nodes and works by their
  // holes, its depth, deepest hole, a hole outside shift_color, a shift look needing one.
  function frames(m) {
    var p = framesIn[m], i = 0, old = Array.isArray(p), h, n, w;
    [h, n, w] = sums = [0, 0, 0].map(() => Array((old ? p.length : p.n) + 1).fill(0));
    life = -1;
    deepest = hdeep = bare = needs = 0;
    framesOut[m] = old ? each(p, (f) => live(list(f, 0, Infinity, "frame"), i, i++)) : object(p, PART, "a frames part");
    life = -1;
    for (i = 0; i < h.length - 1; i++) {
      total = drawn = 0;
      grow(n[i]), draws(w[i]);
      sums.forEach((s) => s[i + 1] += s[i]);
    }
    fp[m] = [hull(h, n), hull(h, w), deepest, hdeep, bare, needs];
    fdone = m + 1;
  }

  // Nodes x, alive from frame a to z: their holes, nodes and work are in sums from a on, and out after z.
  function live(x, a, z) {
    x = root(x, 2);
    [holes, total, drawn].forEach((c, k) => { sums[k][a] += c, sums[k][z + 1] -= c; });
    return x;
  }

  // Frames parts up to k now, for the shared part being checked: they use
  // only the shared parts before it.
  function need(k) {
    var keep = [total, deepest, drawn, needs, life];
    sharing = false;
    while (fdone <= k) frames(fdone);
    sharing = true;
    [total, deepest, drawn, needs, life] = keep;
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

  // "name:type ..." made once: at[name] its place; names k, types t, plain
  // types' tests p; o: the optional ones' bits.
  function fields(spec) {
    var f = { at: { __proto__: null }, k: [], t: [], p: [], o: 0 };
    spec.match(/\S+/g).forEach((x, i) => {
      x = x.split(":");
      f.at[f.k[i] = x[0]] = i;
      f.p[i] = PLAIN[f.t[i] = x[1].replace("?", "")];
      f.o |= (x[1][0] === "?") << i;
    });
    return f;
  }

  // A copy of object v with fields f, in their order.
  function object(v, f, what, lv) {
    if (!v || typeof v !== "object" || Array.isArray(v)) fail(what + " is not an object");
    var keys = Object.keys(v), out = {}, seen = 0, i, k, t;
    for (i = 0; i < keys.length; i++) if ((k = f.at[keys[i]]) >= 0) seen |= 1 << k; else fail("an unknown field in " + what);
    spend(keys.length || fail(what + " is empty"));
    for (i = 0; i < f.k.length; i++) {
      k = f.k[i], t = f.t[i];
      if (!(seen >> i & 1)) f.o >> i & 1 || fail("no " + k + " in " + what);
      else if (t === "=") out[k] = v[k] === CONSTANT[k] ? v[k] : fail("bad " + k);
      else out[k] = f.p[i] ? plain(v[k], f.p[i], t) : check(v[k], t, lv);
    }
    return out;
  }

  // A look: a fill, a line (with its width) or both, each a colour, a
  // gradient or shift_color's colour.
  function look(x) {
    var o = object(x, LOOK, "a look"), k = Object.keys(o).join(" ");
    if (!/^(fill\w*)?( ?stroke\w* width)?$/.test(k)) fail("bad look");
    shifts.push(/shift/.test(k));
    return o;
  }

  // A look node's look: a region exactly when it has a sheet or effects.
  function layer(x, lv) {
    var o = object(x, LAYER, "a look node", lv);
    if (("sheet" in o || "effects" in o) !== ("region" in o)) fail("bad look node");
    return o;
  }

  // Path numbers: a command (M L C Q Z: 0 to 4), its numbers, the next command...
  function path(p) {
    p = list(p, 1, Infinity, "path").slice();
    for (var i = 0, n; i < p.length; i += n + 1) {
      if (!index(p[i], 5) || i + (n = [2, 2, 6, 4, 0][p[i]]) >= p.length) fail("bad path");
      for (var j = i + 1; j <= i + n; j++) if (!number(p[j])) p[j] = tracked(p[j], number, "n");
    }
    return p;
  }

  // A song's src: the live view's, the playground's, the site's or a data URI.
  function song(s) {
    var o = object(s, SONG, "the song");
    if (o.src !== "/song/" + o.id && o.src !== "user/" + o.id && !SONG_SRC.test(o.src)) fail("bad song");
    return o;
  }

  function reel(v) {
    if (v && v.error) fail("an error reel");
    var own = (k) => Object.prototype.propertyIsEnumerable.call(v, k), out, all = 0, o; // a field Object.keys sees
    size = sp = fdone = parts = counted = 0;
    life = -1, lives = { "#": tracks = [], bbba: [], G: [], Q: [], H: [], S: [] };
    banded = sharing = false;
    costs = [], shifts = [], pts = [], framesOut = [], fp = [], used = new Set;
    sizes = {}; // every table is checked whole before a copy is answered
    "colors gradients looks shapes fonts".split(" ").forEach((k) => sizes[k] = v && Array.isArray(v[k]) ? v[k].length : 0);
    bands = v && own("values") && v.values && PLAIN.j(v.values.bands) ? v.values.bands : 0; // checked in its turn
    framesIn = v && own("frames") ? list(v.frames, 1, Infinity, "frames") : [];
    each(framesIn, (p) => {
      if ((all += !Array.isArray(p) && p && index(p.n, api.MAX_FRAMES + 1) && p.n || list(p, 1, api.MAX_FRAMES, "frames").length) > api.MAX_ALL_FRAMES)
        fail("more than 7200 frames");
    });
    sc = v && own("screen") && object(v.screen, SCREEN, "the screen"); // first: its names used before values
    out = object(v, TOP, "the reel");
    if (used.size || (o = out.values) && banded !== "bands" in o) fail("bad values");
    S.length = 0;
    return Object.defineProperty(out, "T", { value: lives }); // for paint.js (no field: in no copy of it)
  }

  api.reel = reel;
  g.AsobiCheck = Object.freeze(api);
  if (typeof module !== "undefined" && module.exports) module.exports = api;
})(typeof self !== "undefined" ? self : this);
