/* asobi playground: what an engine sends is checked before the page shows it.
 * The Ruby in the playground comes from the address (#code=...), so anyone
 * can write it, and it can change how asobi writes SVG. The player puts a
 * frame on the page as it is (innerHTML), so the page lets through only the
 * SVG that asobi itself writes (lib/asobi/svg.rb) and nothing else.
 *
 * This checks, it does not clean: a frame is shown exactly as it came, or
 * not at all.
 *
 *   AsobiSafeReel.markup(text)  true when the text is only asobi's own SVG
 *   AsobiSafeReel.reel(value)   a fresh Reel with only known, checked fields, or null
 *   AsobiSafeReel.parse(json)   reel(JSON.parse(json)), or null
 */
(function (g) {
  "use strict";

  function set(words) {
    var out = Object.create(null);
    words.split(" ").forEach(function (w) { out[w] = true; });
    return out;
  }

  // Every element and attribute lib/asobi/svg.rb writes inside a frame.
  // (<use> takes one attribute only, href, and only "#asobi-..." in it:
  // see useOk. No other element may have an href.)
  var NAMES = set("g circle ellipse rect path text defs linearGradient radialGradient stop mask clipPath filter " +
    "feFlood feComposite feGaussianBlur feMerge feMergeNode feOffset feTurbulence feColorMatrix use");
  var ATTRIBUTES = set("r rx ry x y width height fill stroke stroke-width opacity mask clip-path filter style d fill-rule " +
    "text-anchor dominant-baseline xml:space font-family font-size font-weight letter-spacing transform id gradientUnits x1 y1 x2 y2 cx cy " +
    "offset stop-color maskUnits filterUnits color-interpolation-filters flood-color flood-opacity in in2 " +
    "operator result stdDeviation dx dy type baseFrequency numOctaves seed stitchTiles values shape-rendering");
  var FUNCTIONS = set("rgb rgba hsl hsla translate matrix");
  var HREF = /^#asobi-[a-z0-9]+$/;
  // A frame can ask for more than it spells out. A <use> copies a picture
  // written once in the frame (a kaleidoscope's slices), and the player
  // draws each part marker as a copy of that part's frame, which may hold
  // <use>s and markers of its own. Copies of copies multiply: a frame of
  // 2 KB could ask for a million elements and stop the page. So all that
  // the copies add to a frame is counted, in elements and in characters (a
  // copy of one long path is one element, but a lot to read and draw): at
  // most COPY_LIMIT and COPY_TEXT. asobi's own frames add a few thousand
  // elements at most. The player and the stage stop at the same numbers.
  var COPY_LIMIT = 200000;
  var COPY_TEXT = 20000000;

  // One piece of a frame: text, a part marker (its id), a closing tag, or
  // an opening (or self-closing) tag with its attributes.
  var TOKEN = /([^<>]+)|<!--asobi:(p[0-9]+)-->|<\/([A-Za-z]+)>|<([A-Za-z]+)((?: [A-Za-z0-9:-]+="[^"<>]*")*)\/?>/g;
  var ATTRIBUTE = / ([A-Za-z0-9:-]+)="([^"<>]*)"/g;
  var ID = /^asobi-[a-z0-9]+$/;
  var URL_ID = /^url\(#asobi-[a-z0-9]+\)$/;
  // (isolation: a kaleidoscope's slices are added up in a group of their own)
  var STYLE = /^(?:mask-type:alpha|pointer-events:none|isolation:isolate|mix-blend-mode:[a-z-]+)$/;
  // asobi writes only these four: anything else (&#40; is "(", &lpar; too)
  // could spell what the checks below look for.
  var ENTITY = /&(?!(?:amp|lt|gt|quot);)/;

  // Every "(" comes right after one of FUNCTIONS (and not after another
  // letter or "-"): so no url(...), image-set(...), expression(...).
  function parensOk(v) {
    var i = -1;
    while ((i = v.indexOf("(", i + 1)) !== -1) {
      var before = v.slice(Math.max(0, i - 10), i);
      var name = /[A-Za-z-]*$/.exec(before)[0];
      if (name.length === before.length && i >= 10) return false; // longer than any name
      if (!FUNCTIONS[name.toLowerCase()]) return false;
    }
    return true;
  }

  function valueOk(name, v) {
    if (v.indexOf("\\") !== -1 || ENTITY.test(v)) return false;
    if (name === "id") return ID.test(v);
    if (name === "style") return STYLE.test(v);
    if (name === "clip-path") return URL_ID.test(v); // a kaleidoscope's windows: url(#asobi-...) only
    if (name === "shape-rendering") return v === "crispEdges"; // a window that is not one plain shape
    return URL_ID.test(v) || parensOk(v);
  }

  // The element's id ("" without one) when every attribute is one asobi
  // writes, with a value it could write; otherwise null. (Of two ids the
  // first counts, as for the page.)
  function attributesOf(text) {
    var m, id = "";
    ATTRIBUTE.lastIndex = 0;
    while ((m = ATTRIBUTE.exec(text))) {
      if (!ATTRIBUTES[m[1]] || !valueOk(m[1], m[2])) return null;
      if (m[1] === "id" && id === "") id = m[2];
    }
    return id;
  }

  // <use href="#asobi-..."/>, as asobi writes it, and nothing more: the
  // id it points at (or null).
  function useOk(text, tag) {
    var m = /^ href="([^"]*)"$/.exec(text);
    return m && HREF.test(m[1]) && /\/>$/.test(tag) ? m[1].slice(1) : null;
  }

  // What copies add: { elements, text } (text in characters; and for parts,
  // depth: how many parts deep they go).
  var TOO_MUCH = { elements: Infinity, text: Infinity, depth: Infinity };
  function fits(n) { return n.elements <= COPY_LIMIT && n.text <= COPY_TEXT; }
  function plus(n, more) { n.elements += more.elements; n.text += more.text; }

  // The frame, checked: null when it is not asobi's own SVG, otherwise what
  // the Reel's check needs to know of it:
  //   defs    its <g id> definitions (id -> { markup, ... }), which a Reel
  //           keeps the same in all its frames (see sameDefinitions)
  //   others  the ids on its other elements (id -> true)
  //   marks   the ids of its part markers, in order
  //   own     its elements and markers; text: its length in characters
  //   copies  what its <use>s add (see copiesOf)
  //
  // A part marker is never inside a <g id> definition (a <use> would copy
  // the part). A frame with <use> or a <g id> is checked further: every
  // <use> points at a <g id> in the same frame, the tags are balanced, no
  // definition copies itself, no other element has a definition's id, and
  // the copies fit in COPY_LIMIT and COPY_TEXT.
  var G_ID = /<g(?: [A-Za-z0-9:-]+="[^"<>]*")* id="/;
  var NO_COPIES = { elements: 0, text: 0 };
  function check(text) {
    if (typeof text !== "string") return null;
    var deep = text.indexOf("<use") !== -1 || G_ID.test(text);
    var defs = Object.create(null), others = Object.create(null), marks = [];
    var stack = [], owners = [], uses = [], count = 0, pos = 0, m;
    TOKEN.lastIndex = 0;
    while (pos < text.length) {
      m = TOKEN.exec(text);
      if (!m || m.index !== pos) return null;
      pos = TOKEN.lastIndex;
      if (m[2] !== undefined) {
        if (owners.length) return null;
        marks.push(m[2]);
        continue;
      }
      if (m[3] !== undefined) {
        if (!NAMES[m[3]]) return null;
        if (!deep) continue;
        var open = stack.pop();
        if (!open || open.name !== m[3]) return null;
        if (open.id) {
          owners.pop();
          var markup = text.slice(open.at, pos);
          if (defs[open.id] && defs[open.id].markup !== markup) return null;
          defs[open.id] = { markup: markup, count: count - open.count, uses: open.uses, inner: open.inner };
          if (owners.length) owners[owners.length - 1].inner.push(open.id); // written inside another definition
        }
        continue;
      }
      if (m[4] === undefined) continue;
      if (!NAMES[m[4]]) return null;
      var to = null, id = "";
      if (m[4] === "use") {
        if (!(to = useOk(m[5], m[0]))) return null;
      } else if ((id = attributesOf(m[5])) === null) return null;
      count++;
      var closed = m[0].charCodeAt(m[0].length - 2) === 47; // "/>"
      if (id && (m[4] !== "g" || closed)) others[id] = true; // only a <g> with something in it defines
      if (!deep) continue;
      if (to) {
        uses.push(to);
        if (owners.length) owners[owners.length - 1].uses.push(to); // its nearest definition
      }
      if (closed) continue;
      var entry = { name: m[4], id: m[4] === "g" ? id : "", at: m.index, count: count, uses: [], inner: [] };
      stack.push(entry);
      if (entry.id) owners.push(entry);
    }
    var info = { defs: defs, others: others, marks: marks, own: count + marks.length, text: text.length, copies: NO_COPIES };
    if (!deep) return info;
    if (stack.length !== 0) return null;
    for (var d in defs) if (others[d]) return null;
    info.copies = copiesOf(defs, uses);
    return info.copies ? info : null;
  }

  // What the frame's <use>s add, or null when a definition copies itself or
  // the copies do not fit. Every <use> counts, wherever it stands (a
  // definition is drawn where it stands, outside <defs>): it adds a copy of
  // its definition, the <g> and all in it, and a copy holds the copies of
  // every <use> in it (in a definition written inside it too).
  function copiesOf(defs, uses) {
    var extras = Object.create(null), busy = Object.create(null);
    function extra(id) { // what the <use>s inside one copy of a definition add
      if (extras[id]) return extras[id];
      var d = defs[id];
      if (!d || busy[id]) return TOO_MUCH; // not in this frame, or it copies itself
      busy[id] = true;
      var n = { elements: 0, text: 0 }, i;
      for (i = 0; i < d.uses.length && fits(n); i++) plus(n, copyOf(d.uses[i]));
      for (i = 0; i < d.inner.length && fits(n); i++) plus(n, extra(d.inner[i]));
      busy[id] = false;
      return (extras[id] = fits(n) ? n : TOO_MUCH);
    }
    function copyOf(id) {
      var d = defs[id], x = extra(id);
      return x === TOO_MUCH ? x : { elements: 1 + d.count + x.elements, text: d.markup.length + x.text };
    }
    var total = { elements: 0, text: 0 };
    for (var i = 0; i < uses.length && fits(total); i++) plus(total, copyOf(uses[i]));
    // A definition no <use> reaches from the frame may still point anywhere.
    for (var id in defs) if (!fits(copyOf(id))) return null;
    return fits(total) ? total : null;
  }

  function markup(text) {
    try { return check(text) !== null; } catch (e) { return false; } // too deep a chain of definitions, say
  }

  // One id is one definition in the whole Reel: the player puts a part's
  // frames into the frame around them, and a <use> takes the first
  // element with its id, so a part must not bring another picture under
  // an id the frame already checked, and no element but that definition
  // may have its id (see idsOk). (asobi makes every id from what it
  // names, so its own Reels always pass.)
  function sameDefinitions(seen, info) {
    for (var id in info.defs) {
      if (seen.defs[id] !== undefined && seen.defs[id] !== info.defs[id].markup) return false;
      seen.defs[id] = info.defs[id].markup;
    }
    for (var other in info.others) seen.others[other] = true;
    return true;
  }

  function idsOk(seen) {
    for (var id in seen.defs) if (seen.others[id]) return false;
    return true;
  }

  // The parts in a frame. The player draws each marker as a copy of its
  // part's frame, in a <g>, with that frame's own markers drawn the same way:
  // two markers of a part with two markers of a part ... is a million copies
  // at depth 20. One copy of a part adds its <g>, the elements and markers
  // its frame spells out, what that frame's <use>s add, and the copies of
  // its markers; in text, the frame's own and the same. Each part counts
  // with its frame that adds the most. Every frame of the Reel, and every
  // copy of a part, must fit in COPY_LIMIT and COPY_TEXT, no part may hold
  // itself, through other parts or not (it would never end), and parts go
  // at most MAX_DEPTH deep, where the player stops: so the player draws a
  // Reel that passes here whole.
  //   tops: what check answered for the Reel's frames; parts: part id -> the
  //   same for that part's frames
  var MAX_DEPTH = 32;
  function partsFit(tops, parts) {
    var copies = Object.create(null), busy = Object.create(null);
    function markers(n, marks) { // n.depth: how deep the deepest of them goes
      for (var i = 0; i < marks.length && fits(n); i++) {
        if (!parts[marks[i]]) continue;
        var c = copyOf(marks[i]);
        plus(n, c);
        n.depth = Math.max(n.depth, c.depth);
      }
      return n;
    }
    function copyOf(id) {
      if (copies[id]) return copies[id];
      if (busy[id]) return TOO_MUCH; // it holds itself
      busy[id] = true;
      var most = { elements: 0, text: 0, depth: 0 }, list = parts[id];
      for (var i = 0; i < list.length && fits(most); i++) {
        var f = list[i], n = markers({ elements: 1 + f.own + f.copies.elements, text: f.text + f.copies.text, depth: 0 }, f.marks);
        most.elements = Math.max(most.elements, n.elements);
        most.text = Math.max(most.text, n.text);
        most.depth = Math.max(most.depth, 1 + n.depth);
      }
      busy[id] = false;
      return (copies[id] = fits(most) && most.depth <= MAX_DEPTH ? most : TOO_MUCH);
    }
    for (var id in parts) if (copyOf(id) === TOO_MUCH) return false;
    for (var t = 0; t < tops.length; t++) {
      var n = markers({ elements: tops[t].copies.elements, text: tops[t].copies.text, depth: 0 }, tops[t].marks);
      if (!fits(n) || n.depth > MAX_DEPTH) return false;
    }
    return true;
  }

  // ---- the Reel ---------------------------------------------------------------

  function plain(v) {
    if (!v || typeof v !== "object" || Array.isArray(v)) return false;
    var p = Object.getPrototypeOf(v);
    return p === Object.prototype || p === null;
  }
  function finite(v) { return typeof v === "number" && isFinite(v); }
  function own(o, k) { return Object.prototype.hasOwnProperty.call(o, k); }

  // The frames, checked, and what partsFit needs to know of each (see check).
  // +seen+ gathers the ids of every frame of the Reel (see sameDefinitions).
  function frames(list, seen) {
    if (!Array.isArray(list) || list.length === 0) return null;
    var out = [], infos = [];
    for (var i = 0; i < list.length; i++) {
      var info = check(list[i]);
      if (!info || !sameDefinitions(seen, info)) return null;
      out.push(list[i]);
      infos.push({ marks: info.marks, own: info.own, text: info.text, copies: info.copies });
    }
    return { list: out, infos: infos };
  }

  var PART_FIELDS = ["turn", "from", "fps", "sound", "what", "note", "key"];

  // The parts, checked, and what partsFit needs to know of their frames.
  function parts(value, seen) {
    if (!plain(value)) return null;
    var out = Object.create(null), infos = Object.create(null), keys = Object.keys(value);
    for (var i = 0; i < keys.length; i++) {
      var id = keys[i], d = value[id];
      if (!/^p[0-9]+$/.test(id) || !plain(d)) return null;
      var f = frames(d.frames, seen);
      if (!f) return null;
      var copy = { frames: f.list };
      PART_FIELDS.forEach(function (k) {
        var v = own(d, k) ? d[k] : undefined;
        if (typeof v === "string" || typeof v === "boolean" || finite(v)) copy[k] = v;
      });
      out[id] = copy;
      infos[id] = f.infos;
    }
    return { parts: out, infos: infos };
  }

  function background(v) {
    return typeof v === "string" && v.length <= 64 && /^[#A-Za-z0-9(),.%\s-]+$/.test(v) && parensOk(v);
  }

  // A song is the site's own ("assets/<file>") or one the person chose on
  // the playground page ("user/<its id>", with that same id). Never a URL:
  // only the page turns "user/<id>" into a file, and only for a file it was
  // given (see playground.js).
  var SITE_SONG = /^assets\/[A-Za-z0-9._-]+$/;
  var USER_SONG = /^user\/([0-9a-f]{12})$/;

  function song(s) {
    if (!plain(s) || typeof s.src !== "string") return null;
    var id = String(own(s, "id") ? s.id : "");
    var user = USER_SONG.exec(s.src);
    if (user ? id !== user[1] : !SITE_SONG.test(s.src)) return null;
    if (!/^[A-Za-z0-9._-]{1,64}$/.test(id)) return null;
    var out = { id: id, src: s.src };
    if (own(s, "volume") && s.volume !== undefined && s.volume !== null) {
      if (!finite(s.volume)) return null;
      out.volume = s.volume;
    }
    return out;
  }

  function reelOf(value) {
    if (!plain(value)) return null;
    var code = typeof value.code === "string" ? value.code : null;
    if (typeof value.error === "string" && value.error !== "") return { error: value.error, code: code };

    var seen = { defs: Object.create(null), others: Object.create(null) };
    var f = frames(value.frames, seen);
    if (!f) return null;
    var out = { frames: f.list }, partInfos = Object.create(null);
    if (!finite(value.fps) || value.fps <= 0) return null;
    out.fps = value.fps;
    var v = value.view;
    if (!Array.isArray(v) || v.length !== 4 || !v.every(finite)) return null;
    out.view = v.slice();
    if (value.background !== undefined && value.background !== null) {
      if (!background(value.background)) return null;
      out.background = value.background;
    }
    out.code = code;
    out.error = null;
    if (typeof value.pending === "boolean") out.pending = value.pending;
    if (typeof value.controls === "boolean") out.controls = value.controls;
    if (value.parts !== undefined && value.parts !== null) {
      var p = parts(value.parts, seen);
      if (!p) return null;
      out.parts = p.parts;
      partInfos = p.infos;
    }
    if (!idsOk(seen) || !partsFit(f.infos, partInfos)) return null;
    if (value.song !== undefined && value.song !== null) {
      var s = song(value.song);
      if (s) out.song = s; // any other song is left out; the picture still shows
    }
    return out;
  }

  function reel(value) {
    try { return reelOf(value); } catch (e) { return null; }
  }

  function parse(json) {
    if (typeof json !== "string") return null;
    var value;
    try { value = JSON.parse(json); } catch (e) { return null; }
    return reel(value);
  }

  var api = { markup: markup, reel: reel, parse: parse };
  g.AsobiSafeReel = api;
  if (typeof module !== "undefined" && module.exports) module.exports = api;
})(typeof self !== "undefined" ? self : this);
