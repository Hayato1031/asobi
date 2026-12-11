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
  // a font too), and a song's src: 20 MB as a data URI.
  var api = { MAX_NODES: 200000, MAX_DEPTH: 1000, MAX_WORK: 20000000, MAX_CHARS: 20000000,
    MAX_TEXT: 10000, MAX_FONT: 100, MAX_NAMES: 32, MAX_SONG: 28000000 };

  var number = (v) => typeof v === "number" && isFinite(v);
  var index = (v, n) => number(v) && v % 1 === 0 && v >= 0 && v < n;
  var word = (re) => (v) => typeof v === "string" && re.test(v);

  // Types are letters. A plain one answers true for a value to copy as it is:
  // c g l s f are indices into colors, gradients, looks, shapes and fonts, W
  // a text's words, m a font's name, Z the code, I and Y a song's id and src.
  // The others are in check and items; several letters are a list of them,
  // "*" and a type a table.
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
    Y: (v) => typeof v === "string" && v.length <= api.MAX_SONG
  };

  // Lists that start with their kind: the types of the items after it (a
  // glow may leave out its colour).
  var NODES = { __proto__: null, draw: "sl", group: "K", tiles: "K", move: "nnN", place: "MN", look: "LN", use: "U" };
  var SHAPES = { __proto__: null, circle: "p", ellipse: "pp", rect: "nnpp", path: "PR", text: "WpfOnn" };
  var GRADIENTS = { __proto__: null, linear: "nnnnC", radial: "nnzC" };
  var EFFECTS = { __proto__: null, glow: "zc", blur: "z", shadow: "nnzc", clip: "N", tile: "N" };

  // Objects: the types of their fields ("?" may be left out, "=" is CONSTANT's).
  var TOP = { __proto__: null, asobi: "=", v: "=", view: "nnzz", background: "bbba", fps: "=", colors: "*bbba",
    gradients: "*G", looks: "*Q", shapes: "*H", fonts: "*F", shared: "*S", scene: "X", grain: "?a", code: "Z",
    error: "=", controls: "?=", song: "?J" };
  var CONSTANT = { __proto__: null, asobi: "canvas", v: 1, fps: 60, error: null, controls: false };
  var LOOK = { __proto__: null, fill: "?c", fill_gradient: "?g", stroke: "?c", stroke_gradient: "?g", width: "?p" };
  var LAYER = { __proto__: null, alpha: "?A", sheet: "?gnnpp", effects: "?E", blend: "?B", region: "?nnpp" };
  var SONG = { __proto__: null, id: "I", src: "Y", volume: "?a" };
  var SONG_SRC = /^(assets\/[\w-][\w.-]{0,254}|data:audio\/(mpeg|wav|mp4|aac|ogg|flac|webm);base64,[A-Za-z0-9+\/]*={0,2})$/;

  var size, total, limit, deepest, drawn, parts, counts, depths, works, costs, sizes, pending;

  function fail(why) {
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
    if ((total += n) > limit) fail("more than " + api.MAX_NODES + " nodes");
  }

  function reach(level) {
    if (level > api.MAX_DEPTH) fail("deeper than " + api.MAX_DEPTH);
    if (level > deepest) deepest = level;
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

  // A checked copy of v of type t, at a node's level.
  function check(v, t, level) {
    if (t[0] === "*") {
      t = t.slice(1);
      return each(list(v, 0, Infinity, "table"), (x) => check(x, t, 0));
    }
    if (t.length > 1) return items(v, t, 0, level, "list");
    if (PLAIN[t]) {
      if (!PLAIN[t](v)) fail("bad value (" + t + ")");
      if (typeof v === "string" && t !== "Y") spend(v.length);
      return v;
    }
    switch (t) {
      case "U": return use(v, level);
      case "M": return items(v, "nnnnnn", 0, level, "matrix");
      case "P": return path(v);
      case "C": return each(list(v, 2, 16, "gradient"), (x) => check(x, "c"));
      case "E": return each(list(v, 1, 4, "effects"), (x) => tagged(x, EFFECTS, level, "effect"));
      case "F": return each(list(v, 1, api.MAX_NAMES, "font"), (x) => check(x, "m"));
      case "G": return tagged(v, GRADIENTS, level, "gradient");
      case "H": return shape(tagged(v, SHAPES, level, "shape"));
      case "Q": return look(v);
      case "L": return layer(v, level);
      case "J": return song(v);
      case "S": return root(v);
      case "X": // ["group", []] only here: a picture that draws nothing
        return Array.isArray(v) && v.length === 2 && v[0] === "group" && Array.isArray(v[1]) && !v[1].length
          ? ["group", []] : root(v);
    }
  }

  // A copy of list x: its kind (from 1), then an item of each type in types.
  // Nodes in it are counted now and checked later (see root).
  function items(x, types, from, level, what) {
    list(x, types.length + from, types.length + from, what);
    var out = x.slice(0, from), t, v, nodes;
    for (var i = 0; i < types.length; i++) {
      t = types[i];
      v = x[i + from];
      if (t === "N") later(out, v, level + 1);
      else if (t === "K") {
        out.push(nodes = []);
        each(list(v, 2, Infinity, "group"), (y) => later(nodes, y, level + 1));
      } else out.push(check(v, t, level));
    }
    return out;
  }

  // A list that starts with its kind, a key of map.
  function tagged(x, map, level, what) {
    if (!Array.isArray(x) || typeof x[0] !== "string" || typeof map[x[0]] !== "string") fail("bad " + what);
    return items(x, x[0] === "glow" && x.length === 2 ? "z" : map[x[0]], 1, level, x[0]);
  }

  // A shape, and what drawing it once costs: a path's numbers, a text's characters.
  function shape(s) {
    costs.push(s[0] === "path" || s[0] === "text" ? s[1].length : 0);
    return s;
  }

  // A shared part or the scene, node by node (not by recursion: a reel may
  // be 1,000 deep), counted as canvas.rb counts: each node 1, a use 1 more
  // than its part, a window one level under its look; a draw costs its
  // shape, a use what its part draws.
  function root(x) {
    var start = total, top = [], n, node;
    parts = counts.length; // a shared part uses only those before it
    limit = start + api.MAX_NODES;
    deepest = drawn = 0;
    later(top, x, 1);
    while ((n = pending.pop())) {
      reach(n.level);
      node = n.into[n.at] = tagged(n.node, NODES, n.level, "node");
      if (node[0] === "draw") draws(costs[node[1]]);
    }
    counts.push(total - start);
    depths.push(deepest);
    works.push(drawn);
    return top[0];
  }

  // Counts node x and leaves it to be checked into list into.
  function later(into, x, level) {
    grow(1);
    pending.push({ into: into, at: into.push(null) - 1, node: x, level: level });
  }

  function use(v, level) {
    if (!index(v, parts)) fail("bad use");
    grow(counts[v]);
    reach(level + depths[v]);
    draws(works[v]);
    return v;
  }

  // A copy of object v with the fields of map, in map's order.
  function object(v, map, level, what) {
    if (!v || typeof v !== "object" || Array.isArray(v)) fail(what + " is not an object");
    var keys = Object.keys(v), out = {}, k, t;
    keys.forEach((k) => { if (typeof map[k] !== "string") fail("an unknown field in " + what); });
    spend(keys.length);
    for (k in map) {
      t = map[k].replace("?", "");
      if (keys.includes(k)) out[k] = t !== "=" ? check(v[k], t, level) : v[k] === CONSTANT[k] ? v[k] : fail("bad " + k);
      else if (t === map[k]) fail("no " + k + " in " + what);
    }
    return out;
  }

  // A look: a fill, a line (with its width) or both, each a colour or a gradient.
  function look(x) {
    var o = object(x, LOOK, 0, "a look"), line = "stroke" in o || "stroke_gradient" in o;
    if (!(line || "fill" in o || "fill_gradient" in o) || line !== ("width" in o) ||
        "fill" in o && "fill_gradient" in o || "stroke" in o && "stroke_gradient" in o) fail("bad look");
    return o;
  }

  // A look node's look: a region exactly when it has a sheet or effects.
  function layer(x, level) {
    var o = object(x, LAYER, level, "a look node");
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
    size = total = 0;
    counts = [];
    depths = [];
    works = [];
    costs = [];
    pending = [];
    sizes = {}; // every table is checked whole before a copy is answered
    ["colors", "gradients", "looks", "shapes", "fonts"].forEach((k) => {
      sizes[k] = v && Array.isArray(v[k]) ? v[k].length : 0;
    });
    return object(v, TOP, 0, "the reel");
  }

  api.reel = reel;
  g.AsobiCheck = Object.freeze(api);
  if (typeof module !== "undefined" && module.exports) module.exports = api;
})(typeof self !== "undefined" ? self : this);
