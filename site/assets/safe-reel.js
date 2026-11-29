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
    "text-anchor dominant-baseline xml:space font-family font-size transform id gradientUnits x1 y1 x2 y2 cx cy " +
    "offset stop-color maskUnits filterUnits color-interpolation-filters flood-color flood-opacity in in2 " +
    "operator result stdDeviation dx dy type baseFrequency numOctaves seed stitchTiles values shape-rendering");
  var FUNCTIONS = set("rgb rgba hsl hsla translate matrix");
  var HREF = /^#asobi-[a-z0-9]+$/;
  // A <use> copies a picture written once in the frame (a kaleidoscope's
  // slices). Copies of copies multiply, and a browser draws every copy: a
  // frame of 2 KB could ask for a million and stop the page. asobi's own
  // frames copy a few thousand elements at most.
  var COPY_LIMIT = 200000;

  // One piece of a frame: text, a part marker, a closing tag, or an opening
  // (or self-closing) tag with its attributes.
  var TOKEN = /([^<>]+)|(<!--asobi:p[0-9]+-->)|<\/([A-Za-z]+)>|<([A-Za-z]+)((?: [A-Za-z0-9:-]+="[^"<>]*")*)\/?>/g;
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

  function attributesOk(text) {
    var m;
    ATTRIBUTE.lastIndex = 0;
    while ((m = ATTRIBUTE.exec(text))) {
      if (!ATTRIBUTES[m[1]] || !valueOk(m[1], m[2])) return false;
    }
    return true;
  }

  // <use href="#asobi-..."/>, as asobi writes it, and nothing more: the
  // id it points at (or null).
  function useOk(text, tag) {
    var m = /^ href="([^"]*)"$/.exec(text);
    return m && HREF.test(m[1]) && /\/>$/.test(tag) ? m[1].slice(1) : null;
  }

  // The frame, checked: null when it is not asobi's own SVG, otherwise
  // the <g id> definitions in it (id -> their markup), which a Reel keeps
  // the same in all its frames (see sameDefinitions).
  //
  // A frame with <use> or a <g id> is checked further: every <use> points
  // at a <g id> in the same frame, the tags are balanced, no definition
  // copies itself, and the frame copies at most COPY_LIMIT elements in all
  // (a copy of a definition is all the elements in it, copies included).
  var G_ID = /<g(?: [A-Za-z0-9:-]+="[^"<>]*")* id="/;
  function check(text) {
    if (typeof text !== "string") return null;
    var deep = text.indexOf("<use") !== -1 || G_ID.test(text);
    var defs = Object.create(null), stack = [], owners = [], top = [], count = 0, pos = 0, m;
    TOKEN.lastIndex = 0;
    while (pos < text.length) {
      m = TOKEN.exec(text);
      if (!m || m.index !== pos) return null;
      pos = TOKEN.lastIndex;
      if (m[3] !== undefined) {
        if (!NAMES[m[3]]) return null;
        if (!deep) continue;
        var open = stack.pop();
        if (!open || open.name !== m[3]) return null;
        if (open.id) {
          owners.pop();
          var markup = text.slice(open.at, pos);
          if (defs[open.id] && defs[open.id].markup !== markup) return null;
          defs[open.id] = { markup: markup, count: count - open.count, uses: open.uses };
        }
        continue;
      }
      if (m[4] === undefined) continue;
      if (!NAMES[m[4]]) return null;
      var to = null;
      if (m[4] === "use") {
        if (!(to = useOk(m[5], m[0]))) return null;
      } else if (!attributesOk(m[5])) return null;
      if (!deep) continue;
      count++;
      if (to) (owners.length ? owners[owners.length - 1].uses : top).push(to); // its nearest definition, or the frame
      if (/\/>$/.test(m[0])) continue;
      var id = m[4] === "g" ? / id="([^"]*)"/.exec(m[5]) : null;
      var entry = { name: m[4], id: id && id[1], at: m.index, count: count, uses: [] };
      stack.push(entry);
      if (entry.id) owners.push(entry);
    }
    if (!deep) return defs;
    return stack.length === 0 && copiesOk(defs, top) ? defs : null;
  }

  // Every <use> points at a definition in the frame, none copies itself,
  // and all the copies come to at most COPY_LIMIT elements.
  function copiesOk(defs, top) {
    var size = Object.create(null), busy = Object.create(null);
    function sizeOf(id) {
      if (!defs[id]) return Infinity; // not in this frame
      if (size[id] !== undefined) return size[id];
      if (busy[id]) return Infinity; // it copies itself
      busy[id] = true;
      var d = defs[id], n = d.count;
      for (var j = 0; j < d.uses.length && n <= COPY_LIMIT; j++) n += sizeOf(d.uses[j]);
      busy[id] = false;
      size[id] = n;
      return n;
    }
    var total = 0;
    for (var i = 0; i < top.length && total <= COPY_LIMIT; i++) total += sizeOf(top[i]);
    // A definition no <use> reaches from the frame may still point anywhere.
    for (var id in defs) if (sizeOf(id) > COPY_LIMIT) return false;
    return total <= COPY_LIMIT;
  }

  function markup(text) {
    return check(text) !== null;
  }

  // One id is one definition in the whole Reel: the player puts a part's
  // frames into the frame around them, and a <use> takes the first
  // element with its id, so a part must not bring another picture under
  // an id the frame already checked. (asobi makes every id from what it
  // names, so its own Reels always pass.)
  function sameDefinitions(all, defs) {
    for (var id in defs) {
      if (all[id] !== undefined && all[id] !== defs[id].markup) return false;
      all[id] = defs[id].markup;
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

  // +all+ gathers the definitions of every frame of the Reel (see
  // sameDefinitions).
  function frames(list, all) {
    if (!Array.isArray(list) || list.length === 0) return null;
    var out = [];
    for (var i = 0; i < list.length; i++) {
      var defs = check(list[i]);
      if (!defs || !sameDefinitions(all, defs)) return null;
      out.push(list[i]);
    }
    return out;
  }

  var PART_FIELDS = ["turn", "from", "fps", "sound", "what", "note", "key"];

  function parts(value, all) {
    if (!plain(value)) return null;
    var out = Object.create(null), keys = Object.keys(value);
    for (var i = 0; i < keys.length; i++) {
      var id = keys[i], d = value[id];
      if (!/^p[0-9]+$/.test(id) || !plain(d)) return null;
      var f = frames(d.frames, all);
      if (!f) return null;
      var copy = { frames: f };
      PART_FIELDS.forEach(function (k) {
        var v = own(d, k) ? d[k] : undefined;
        if (typeof v === "string" || typeof v === "boolean" || finite(v)) copy[k] = v;
      });
      out[id] = copy;
    }
    return out;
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

    var all = Object.create(null);
    var f = frames(value.frames, all);
    if (!f) return null;
    var out = { frames: f };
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
      var p = parts(value.parts, all);
      if (!p) return null;
      out.parts = p;
    }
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
