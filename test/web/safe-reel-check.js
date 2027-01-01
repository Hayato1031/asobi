// Checks the playground's checker for what an engine sends
// (site/assets/safe-reel.js), in plain Node.
//
//   node test/web/safe-reel-check.js _site/assets/VERSION/safe-reel.js _site/reels [nested.json]
//
// Every Reel the site built from its own examples must pass, with the same
// frames and parts, and so must every Reel in nested.json ([{ name, reel }],
// reacting parts inside reacting parts, made by asobi); a list of attacks
// must not. Prints a JSON object with the answers (test/site_test.rb checks
// them); exits 1 with a message when the script itself cannot run.
"use strict";
const fs = require("fs");
const path = require("path");

const [safeJs, reelsDir, nestedJson] = process.argv.slice(2);
const Safe = require(path.resolve(safeJs));

const result = {};

// The same frames and parts, nothing left out?
const sameReel = (value, safe) => {
  const partsIn = Object.keys(value.parts || {}), partsOut = Object.keys(safe.parts || {});
  return safe.frames.length === value.frames.length && partsIn.length === partsOut.length &&
    partsIn.every((id) => safe.parts[id] && safe.parts[id].frames.length === value.parts[id].frames.length);
};

// (a) the site's own Reels: a Canvas reel goes through check.js (beside the
// checker in the built site), an SVG reel through the checker.
const checkJs = path.join(path.dirname(path.resolve(safeJs)), "check.js");
const Check = fs.existsSync(checkJs) ? require(checkJs) : null;
result.reels = { count: 0, canvas: 0, rejected: [], changed: [] };
for (const file of fs.readdirSync(reelsDir).filter((f) => f.endsWith(".js")).sort()) {
  const text = fs.readFileSync(path.join(reelsDir, file), "utf8");
  const m = /^asobiReel\("([^"]+)",\s*([\s\S]*)\);\s*$/.exec(text);
  if (!m) { console.error("not a reel file: " + file); process.exit(1); }
  const value = JSON.parse(m[2]);
  result.reels.count++;
  if (value.asobi === "canvas") {
    result.reels.canvas++;
    try {
      const copy = Check.reel(value);
      if (JSON.stringify(copy) !== JSON.stringify(value)) result.reels.changed.push(file);
    } catch (e) { result.reels.rejected.push({ file, frame: String(e && e.message).slice(0, 300) }); }
    continue;
  }
  const safe = Safe.reel(value);
  if (!safe) {
    const bad = (value.frames || []).find((f) => !Safe.markup(f));
    result.reels.rejected.push({ file, frame: bad === undefined ? null : String(bad).slice(0, 300) });
    continue;
  }
  if (!sameReel(value, safe)) result.reels.changed.push(file);
}

// (a2) reacting parts inside reacting parts, made by asobi (test/site_test.rb)
if (nestedJson) {
  result.nested = { count: 0, rejected: [], changed: [] };
  for (const { name, reel } of JSON.parse(fs.readFileSync(nestedJson, "utf8"))) {
    const safe = Safe.reel(reel);
    result.nested.count++;
    if (!safe) result.nested.rejected.push(name);
    else if (!sameReel(reel, safe)) result.nested.changed.push(name);
  }
}

// (b) markup that is not asobi's own
const attacks = [
  '<image href="x:" onerror="alert(1)"/>',
  "<script>alert(1)</script>",
  '<g onclick="alert(1)">',
  "<foreignObject><img src=x onerror=alert(1)></foreignObject>",
  '<a href="javascript:alert(1)">',
  '<use href="#x"/>',
  '<animate attributeName="href"/>',
  "<set/>",
  "<style>*{}</style>",
  '<svg onload="alert(1)">',
  '<G ONCLICK="alert(1)">',
  '<g\tonclick="alert(1)">',
  "<g onclick=alert(1)>",
  "<g fill='red'>",
  '<rect fill="url(https://example.com/x.svg#a)"/>',
  '<rect fill="u\\72l(https://example.com/x)"/>',
  "<rect mask=\"image-set('https://example.com/x.png' 1x)\"/>",
  '<g style="background:url(https://example.com/x)">',
  '<g id="code">',
  "<!-- x -->",
  "<!--asobi:__proto__-->",
  "<![CDATA[x]]>",
  "<?xml?>",
  "<g ",
  "a > b",
  '<circle r="1"//>',
  '<g  fill="red">',
  // entities that would spell "(" or "\" once the page reads them
  '<rect fill="url&#40;https://example.com/x)"/>',
  '<rect fill="url&lpar;https://example.com/x)"/>',
  '<rect fill="u&#92;72l(https://example.com/x)"/>',
  // a "(" after a name that only ends like an allowed one
  '<rect fill="xrgb(1,2,3)"/>',
  '<rect fill="-rgb(1,2,3)"/>',
  '<g transform="aaaaaaaaaaaaaaaatranslate(1 2)">',
  '<g style="mix-blend-mode:url(x)">',
  '<g mask="url(#asobi-a) url(https://example.com/x)">',
  // <use> copies only asobi's own definitions in the same frame: href="#asobi-..." and nothing else
  ...[
    '<use href="https://example.com/x.svg#asobi-a"/>',
    '<use href="//example.com/x.svg#asobi-a"/>',
    '<use href="data:image/svg+xml,%3Csvg%3E%3C/svg%3E#asobi-a"/>',
    '<use href="javascript:alert(1)"/>',
    '<use href="#code"/>',
    '<use href="#asobi-A"/>',
    '<use href="#asobi-а"/>', // a Cyrillic letter that looks like "a"
    '<use href=" #asobi-a"/>',
    '<use xlink:href="#asobi-a"/>',
    '<use href="#asobi-a" xlink:href="https://example.com/x.svg"/>',
    '<use href="#asobi-&#97;"/>',
    '<use href="&#35;asobi-a"/>',
    '<use href="#asobi-a&#10;"/>',
    '<g href="#asobi-a"/>',
    '<circle r="1" href="#asobi-a"/>',
    '<USE href="#asobi-a"/>',
    '<Use href="#asobi-a"/>',
    '<use HREF="#asobi-a"/>',
    '<use href="#asobi-a" x="5"/>',
    '<use href="#asobi-a" onload="alert(1)"/>',
    '<use href="#asobi-a"></use>',
    '<use href="#asobi-a" href="#asobi-a"/>',
    '<use/>'
  ].map((use) => '<defs><g id="asobi-a"><circle r="1"/></g></defs>' + use),
  '<use href="#asobi-nowhere"/>', // not in the frame
  '<defs><mask id="asobi-m"><circle r="1"/></mask></defs><use href="#asobi-m"/>', // not a <g> definition
  '<defs><g id="asobi-a"><use href="#asobi-a"/></g></defs><use href="#asobi-a"/>', // copies itself
  '<defs><g id="asobi-a"><use href="#asobi-b"/></g><g id="asobi-b"><use href="#asobi-a"/></g></defs><use href="#asobi-a"/>',
  '<defs><g id="asobi-a"><circle r="1"/></defs><use href="#asobi-a"/>', // tags out of balance
  '<defs><g id="asobi-a"><circle r="1"/></g><g id="asobi-a"><circle r="2"/></g></defs><use href="#asobi-a"/>', // one id, two pictures
  // copies of copies: a few hundred bytes asking for a million elements
  (() => {
    const defs = ['<g id="asobi-a0"><circle r="1"/></g>'];
    for (let k = 1; k <= 20; k++) defs.push(`<g id="asobi-a${k}"><use href="#asobi-a${k - 1}"/><use href="#asobi-a${k - 1}"/></g>`);
    return "<defs>" + defs.join("") + '</defs><use href="#asobi-a20"/>';
  })(),
  (() => {
    const hundred = (id) => `<use href="#${id}"/>`.repeat(100);
    return '<defs><g id="asobi-c0"><circle r="1"/></g>' + `<g id="asobi-c1">${hundred("asobi-c0")}</g>` +
      `<g id="asobi-c2">${hundred("asobi-c1")}</g><g id="asobi-c3">${hundred("asobi-c2")}</g></defs><use href="#asobi-c3"/>`;
  })(),
  // a definition no <use> in the frame reaches still counts (a part could reach it)
  (() => {
    const defs = ['<g id="asobi-d0"><circle r="1"/></g>'];
    for (let k = 1; k <= 20; k++) defs.push(`<g id="asobi-d${k}"><use href="#asobi-d${k - 1}"/><use href="#asobi-d${k - 1}"/></g>`);
    return "<defs>" + defs.join("") + "</defs>";
  })(),
  // a definition written inside another: a copy of the outer one holds the inner one's copies
  (() => {
    const defs = ['<g id="asobi-e0"><circle r="1"/></g>'];
    for (let k = 1; k <= 20; k++) defs.push(`<g id="asobi-e${k}"><g id="asobi-f${k}"><use href="#asobi-e${k - 1}"/><use href="#asobi-e${k - 1}"/></g></g>`);
    return "<defs>" + defs.join("") + '</defs><use href="#asobi-e20"/>';
  })(),
  // definitions drawn where they stand (outside <defs>): the <use>s in them count too
  (() => {
    const defs = ['<g id="asobi-g0"><circle r="1"/></g>'];
    for (let k = 1; k <= 12; k++) defs.push(`<g id="asobi-g${k}"><use href="#asobi-g${k - 1}"/><use href="#asobi-g${k - 1}"/></g>`);
    let drawn = "";
    for (let i = 0; i < 100; i++) drawn += `<g id="asobi-h${i}"><use href="#asobi-g12"/></g>`;
    return "<defs>" + defs.join("") + "</defs>" + drawn;
  })(),
  // a definition's id on another element: a <use> takes the first one, which was not measured
  (() => {
    const defs = ['<g id="asobi-c0"><circle r="1"/></g>'];
    for (let k = 1; k <= 10; k++) defs.push(`<g id="asobi-c${k}"><use href="#asobi-c${k - 1}"/><use href="#asobi-c${k - 1}"/></g>`);
    return '<text id="asobi-y">' + '<use href="#asobi-c10"/>'.repeat(50) + "</text><defs>" + defs.join("") +
      '<g id="asobi-y"><circle r="1"/></g></defs>' + '<use href="#asobi-y"/>'.repeat(1000);
  })(),
  '<defs><mask id="asobi-a"><circle r="1"/></mask><g id="asobi-a"><circle r="1"/></g></defs><use href="#asobi-a"/>',
  '<g id="asobi-a"/><defs><g id="asobi-a"><circle r="1"/></g></defs><use href="#asobi-a"/>',
  // few elements, much text: 65,536 copies of a path of 120 KB
  (() => {
    const defs = [`<g id="asobi-l0"><path d="M 0 0${" L 1 1".repeat(20000)}"/></g>`];
    for (let k = 1; k <= 16; k++) defs.push(`<g id="asobi-l${k}"><use href="#asobi-l${k - 1}"/><use href="#asobi-l${k - 1}"/></g>`);
    return "<defs>" + defs.join("") + '</defs><use href="#asobi-l16"/>';
  })(),
  // a part marker inside a definition: a <use> would copy the part
  '<defs><g id="asobi-a"><circle r="1"/><!--asobi:p1--></g></defs><use href="#asobi-a"/>',
  '<defs><g id="asobi-a"><g><!--asobi:p1--></g></g></defs>',
  '<g shape-rendering="geometricPrecision"><path d="M 0 0 L 1 1"/></g>',
  '<g shape-rendering="crispEdges;fill:url(https://example.com/x)">',
  // a kaleidoscope's windows: clip-path="url(#asobi-...)" and nothing else
  '<g clip-path="url(https://example.com/x.svg#asobi-a)"><circle r="1"/></g>',
  '<g clip-path="url(#x)"><circle r="1"/></g>',
  '<g clip-path="url(#asobi-a) url(https://example.com/x)"><circle r="1"/></g>',
  '<g clip-path="url(&#35;asobi-a)"><circle r="1"/></g>',
  '<g clip-path="inset(10px)"><circle r="1"/></g>',
  '<g clip-path="circle(10px)"><circle r="1"/></g>',
  '<g clip-path="polygon(0 0, 1 1, 0 1)"><circle r="1"/></g>',
  '<g clip-path="border-box"><circle r="1"/></g>',
  '<defs><clipPath id="asobi-c" clipPathUnits="objectBoundingBox"><path d="M 0 0 L 1 1 Z"/></clipPath></defs>',
  '<defs><clipPath id="asobi-c" onload="alert(1)"><path d="M 0 0 L 1 1 Z"/></clipPath></defs>',
  '<defs><clipPath id="code"><path d="M 0 0 L 1 1 Z"/></clipPath></defs>',
  '<defs><ClipPath id="asobi-c"><path d="M 0 0 L 1 1 Z"/></ClipPath></defs>',
  '<defs><clipPath id="asobi-c"><path d="M 0 0 L 1 1 Z"/></clipPath></defs><use href="#asobi-c"/>', // not a <g> definition
  '<g style="isolation:isolate;background:url(https://example.com/x)">',
  '<g style="isolation:isolate; mix-blend-mode:plus-lighter">',
  '<g style="isolation:url(x)">'
];
result.attacks = attacks.length;
result.attacksPassed = attacks.filter((a) => Safe.markup(a) !== false);

// markup asobi does write
const fine = [
  "",
  '<g fill="gold"><circle r="10"/></g>',
  '<g transform="matrix(0.999 0.052 -0.052 0.999 20 0)"><rect x="-1" y="-1" width="2" height="2"/></g>',
  '<g fill="hsl(200, 80%, 50%)"><text text-anchor="middle" dominant-baseline="central" xml:space="preserve" font-family="&quot;a&quot; &amp; b" font-size="12">1 &lt; 2 &amp; 3</text></g>',
  '<text x="6" text-anchor="middle" dominant-baseline="central" xml:space="preserve" font-family="sans-serif" font-size="64" font-weight="700" letter-spacing="12">asobi</text>',
  '<defs><mask id="asobi-1x2y" maskUnits="userSpaceOnUse" style="mask-type:alpha" x="0" y="0" width="1" height="1"></mask></defs><rect fill="url(#asobi-ab12)" mask="url(#asobi-1x2y)"/>',
  '<g style="mix-blend-mode:screen"><!--asobi:p12--></g>',
  // a kaleidoscope: a window for each slice, the shared picture once, a <use> for each slice,
  // the slices added up in a group of their own
  '<defs><clipPath id="asobi-w1"><path d="M 0 -11.951 L 6.9 -11.951 L 0 0 Z"/></clipPath>' +
    '<g id="asobi-s1"><g><g fill="crimson"><path d="M 0 -10 L 2.6 -3.6 L 0 0 Z"/></g></g></g>' +
    '<clipPath id="asobi-w2"><path d="M 10.35 -5.976 L 6.9 -11.951 L 0 0 Z"/></clipPath></defs>' +
    '<g style="isolation:isolate"><g style="mix-blend-mode:plus-lighter"><g clip-path="url(#asobi-w1)">' +
    '<g style="isolation:isolate"><use href="#asobi-s1"/></g></g></g>' +
    '<g style="mix-blend-mode:plus-lighter"><g clip-path="url(#asobi-w2)"><g style="isolation:isolate">' +
    '<g transform="matrix(-0.5 -0.866 -0.866 0.5 0 0)"><use href="#asobi-s1"/></g></g></g></g></g>',
  // a window that tiles but is not one plain shape: a mask with exact edges
  '<defs><mask id="asobi-m1" maskUnits="userSpaceOnUse" style="mask-type:alpha" x="-1.6" y="-13.5" width="10.1" height="15.1">' +
    '<g shape-rendering="crispEdges"><path d="M 0 -11.951 L 6.9 -11.951 L 0 0 Z"/></g></mask>' +
    '<mask id="asobi-m2" maskUnits="userSpaceOnUse" style="mask-type:alpha" x="-1.6" y="-13.5" width="13.5" height="15.1">' +
    '<g shape-rendering="crispEdges"><path d="M 10.35 -5.976 L 6.9 -11.951 L 0 0 Z"/></g></mask>' +
    '<g id="asobi-s1"><g><g fill="crimson"><path d="M 0 -10 L 2.6 -3.6 L 0 0 Z"/></g></g></g></defs>' +
    '<g mask="url(#asobi-m1)"><use href="#asobi-s1"/></g>' +
    '<g mask="url(#asobi-m2)"><g transform="matrix(-0.5 -0.866 -0.866 0.5 0 0)"><use href="#asobi-s1"/></g></g>',
  // a kaleidoscope of a kaleidoscope: a definition that copies another
  '<defs><g id="asobi-in"><circle r="2"/></g></defs><defs><g id="asobi-out"><g><use href="#asobi-in"/>' +
    '<g transform="matrix(-1 0 0 1 0 0)"><use href="#asobi-in"/></g></g></g></defs>' +
    '<use href="#asobi-out"/><g transform="matrix(-1 0 0 -1 0 0)"><use href="#asobi-out"/></g>',
  // the same definition twice in one frame (two groups each gathered their own)
  '<defs><g id="asobi-s"><circle r="1"/></g></defs><g><defs><g id="asobi-s"><circle r="1"/></g></defs><use href="#asobi-s"/></g>'
];
result.fineRejected = fine.filter((f) => Safe.markup(f) !== true);

// (c) Reels that are not
const ok = { frames: ['<circle r="1"/>'], fps: 30, view: [0, 0, 1, 1], background: "white", code: "show circle", error: null };
const withBad = (extra) => Object.assign({}, ok, extra);
result.reelRejects = {
  notObject: Safe.reel("frames") === null && Safe.reel(null) === null && Safe.reel([ok]) === null,
  noFrames: Safe.reel(withBad({ frames: undefined })) === null && Safe.reel(withBad({ frames: [] })) === null,
  badFrame: Safe.reel(withBad({ frames: ['<g onclick="x">'] })) === null,
  protoPart: Safe.parse('{"frames":["<g/>"],"fps":30,"view":[0,0,1,1],"parts":{"__proto__":{"frames":["<g/>"]}}}') === null,
  badPartFrame: Safe.reel(withBad({ parts: { p1: { frames: ["<script>x</script>"] } } })) === null,
  urlBackground: Safe.reel(withBad({ background: "url(https://example.com/x)" })) === null,
  stringInView: Safe.reel(withBad({ view: [0, "0", 1, 1] })) === null,
  badFps: Safe.reel(withBad({ fps: 0 })) === null,
  notJson: Safe.parse("{") === null && Safe.parse(42) === null,
  throwing: (() => {
    const evil = {};
    Object.defineProperty(evil, "frames", { get() { throw new Error("no"); }, enumerable: true });
    try { return Safe.reel(evil) === null; } catch (e) { return false; }
  })(),
  // one id, one definition in the whole Reel: a <use> takes the first element with its id,
  // so another frame, or a part put inside the frame, must not name another picture with it
  ...(() => {
    const small = '<defs><g id="asobi-x"><circle r="1"/></g></defs><use href="#asobi-x"/>';
    const other = '<defs><g id="asobi-x"><rect width="9" height="9"/></g></defs>';
    return {
      useIdTwoPictures: Safe.reel(withBad({ frames: [small, other] })) === null,
      useIdInAPart: Safe.reel(withBad({ frames: [small + "<!--asobi:p1-->"], parts: { p1: { frames: [other], turn: "click" } } })) === null,
      useIdSamePicture: Safe.reel(withBad({ frames: [small, small] })) !== null // the same picture again is fine
    };
  })()
};
const proto = Object.prototype.frames;
result.prototypeClean = proto === undefined && ({}).p1 === undefined;

// (c2) reacting parts: the player draws a marker as a copy of its part's
// frame, and copies inside copies multiply. A Reel whose copies could add
// more than 200,000 elements or 20,000,000 characters to a frame is refused.
const reelWith = (frames, parts) => Safe.reel(withBad({ frames, parts }));
const marks = (id, n) => `<!--asobi:${id}-->`.repeat(n);
const part = (frames) => ({ frames, turn: "click" });
result.partRejects = {
  // depth 20, two markers a level: a million copies from a few hundred bytes
  doubling: (() => {
    const parts = { p0: part(['<circle r="1"/>']) };
    for (let k = 1; k <= 20; k++) parts["p" + k] = part([marks("p" + (k - 1), 2)]);
    return reelWith([marks("p20", 1)], parts) === null;
  })(),
  // three levels of 100 markers: a million circles
  wide: reelWith([marks("p3", 100)], { p1: part(['<circle r="1"/>'.repeat(100)]), p2: part([marks("p1", 100)]), p3: part([marks("p2", 100)]) }) === null,
  // a part counts with its frame that adds the most (here its second)
  worstFrame: reelWith([marks("p1", 1000)], { p1: part(['<circle r="1"/>', '<circle r="1"/>'.repeat(300)]) }) === null,
  // a part that holds itself never ends (the player would double it 32 levels deep)
  holdsItself: reelWith([marks("p1", 1)], { p1: part([marks("p1", 2)]) }) === null,
  holdsItselfThroughAnother: reelWith([marks("p1", 1)], { p1: part([marks("p2", 1)]), p2: part(['<circle r="1"/>', marks("p1", 1)]) }) === null,
  shownNowhere: reelWith(['<circle r="1"/>'], { p1: part([marks("p1", 1)]) }) === null,
  // few elements, much text: 100 copies of a path of 600 KB
  longText: reelWith([marks("p1", 100)], { p1: part([`<path d="M 0 0${" L 1 1".repeat(100000)}"/>`]) }) === null,
  // what a part's own <use>s add counts in every copy of it
  copiesInAPart: (() => {
    const defs = ['<g id="asobi-k0"><circle r="1"/></g>'];
    for (let k = 1; k <= 12; k++) defs.push(`<g id="asobi-k${k}"><use href="#asobi-k${k - 1}"/><use href="#asobi-k${k - 1}"/></g>`);
    return reelWith([marks("p1", 20)], { p1: part(["<defs>" + defs.join("") + '</defs><use href="#asobi-k12"/>']) }) === null;
  })(),
  // a part must not bring another element with a definition's id
  definitionIdInAPart: reelWith(['<defs><g id="asobi-x"><circle r="1"/></g></defs><use href="#asobi-x"/>' + marks("p1", 1)],
    { p1: part(['<defs><mask id="asobi-x"><circle r="1"/></mask></defs>']) }) === null
};
// Right at the limits a Reel passes; one copy more and it does not. One copy
// of a part adds its <g>, the elements and markers its frame spells out, and
// the frame's text: a circle adds 2 elements, a path of 1,000,000 characters
// adds 1,000,000 characters.
const longPath = `<path d="${"M 0 0".padEnd(999988, " ")}"/>`;
// n parts, each holding the next: the player goes 32 parts deep
const chain = (n) => {
  const parts = {};
  for (let k = 1; k <= n; k++) parts["p" + k] = part([k < n ? marks("p" + (k + 1), 1) : '<circle r="1"/>']);
  return reelWith([marks("p1", 1)], parts);
};
result.partEdges = {
  elements: [100000, 100001].map((n) => reelWith([marks("p1", n)], { p1: part(['<circle r="1"/>']) }) !== null),
  text: [20, 21].map((n) => reelWith([marks("p1", n)], { p1: part([longPath]) }) !== null),
  depth: [32, 33].map((n) => chain(n) !== null)
};

// (d) songs: only the site's own
const foreign = Safe.reel(withBad({ song: { id: "x", src: "https://example.com/a.mp3" } }));
result.foreignSong = foreign ? { kept: true, song: foreign.song || null } : { kept: false };
const own = Safe.reel(withBad({ song: { id: "3ff79180f05b", src: "assets/beat.wav", volume: 0.5 } }));
result.ownSong = own ? own.song || null : null;

// a song chosen on the playground page: "user/<id>" with that same id, nothing else
const songOf = (song) => { const r = Safe.reel(withBad({ song })); return r ? r.song || null : "reel rejected"; };
result.userSong = songOf({ id: "0123456789ab", src: "user/0123456789ab", volume: 0.5 });
result.userSongRejects = {
  otherId: songOf({ id: "0123456789ac", src: "user/0123456789ab" }),
  noId: songOf({ src: "user/0123456789ab" }),
  notHex: songOf({ id: "0123456789ag", src: "user/0123456789ag" }),
  upperHex: songOf({ id: "0123456789AB", src: "user/0123456789AB" }),
  short: songOf({ id: "0123456789a", src: "user/0123456789a" }),
  long: songOf({ id: "0123456789abc", src: "user/0123456789abc" }),
  traversal: songOf({ id: "..", src: "user/../x" }),
  traversalAfter: songOf({ id: "0123456789ab", src: "user/0123456789ab/../x" }),
  newline: songOf({ id: "0123456789ab", src: "user/0123456789ab\n" }),
  blob: songOf({ id: "0123456789ab", src: "blob:https://asobi.myura.me/0123456789ab" }),
  https: songOf({ id: "0123456789ab", src: "https://example.com/user/0123456789ab" }),
  protocolRelative: songOf({ id: "0123456789ab", src: "//example.com/user/0123456789ab" }),
  data: songOf({ id: "0123456789ab", src: "data:audio/wav;base64,UklGRg==" }),
  javascript: songOf({ id: "0123456789ab", src: "javascript:alert(1)" }),
  rooted: songOf({ id: "0123456789ab", src: "/user/0123456789ab" }),
  notString: songOf({ id: "0123456789ab", src: ["user/0123456789ab"] })
};

// (e) an error Reel keeps only error and code
result.errorReel = Safe.reel({ error: "boom", code: "show x", frames: ["<script>x</script>"], song: { src: "assets/a.wav" }, extra: 1 });

// a Reel that passes keeps only known fields
const parts = Safe.reel(withBad({ parts: { p1: { frames: ["<g/>"], turn: "click", sound: "pop", fps: 30, nope: "x", what: { a: 1 } } }, extra: "x", controls: false, pending: "yes" }));
result.partsCopy = parts ? { keys: Object.keys(parts).sort(), p1: parts.parts.p1 } : null;

console.log(JSON.stringify(result));
