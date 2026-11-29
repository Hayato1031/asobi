// Small tools for the SVG the stage draws.
//
// A frame of a Reel is a fragment of asobi's own SVG (already checked by
// AsobiSafeReel). The stage turns it into a standalone <svg> the same way the
// player does (a background <rect>, then the frame), with two changes:
//   - the background can be left out (the B key): only that <rect> goes, so
//     nothing the sketch drew is ever removed, whatever its colour;
//   - asobi's grain (SVG.grain in lib/asobi/svg.rb: a noise filter on a rect
//     over the whole view, at the end of every frame) is taken out and drawn
//     by the GPU instead. feTurbulence at a few megapixels is the most
//     expensive thing an SVG can ask for, and it is the same in every frame.
// The flat and side views lay the grain once over the whole window instead
// (grain.js, shared with the live view: it also finds the grain, grainAtEnd).
import { grainAtEnd } from "./grain.js";

const MAX_DEPTH = 32;
// What the copies of parts may add to one frame, in elements and in
// characters: the same numbers as the player and the playground's checker.
const COPY_LIMIT = 200000;
const COPY_TEXT = 20000000;

// The markup without the grain, and the grain's strength (0 when there is
// none). SVG.grain puts the grain at the very end of a frame (in a mirrored
// picture only closing tags follow it), so only the end is looked at: the
// time grows with the frame, never faster.
export function stripGrain(markup) {
  const g = grainAtEnd(markup);
  return g ? { markup: markup.slice(0, g.at) + markup.slice(g.at + g.length), grain: g.grain } : { markup, grain: 0 };
}

// The same, by the name the flat views use: the markup without the grain at
// its end (as it is when there is none).
export const withoutGrainAtEnd = stripGrain;

// A Reel without its grain, and the grain's strength: a shallow copy whose
// frames end before the grain (the checked Reel itself is left as it is; others
// use it). Every frame ends with the same fragment, so it is found once, in
// the first frame, and each frame is only checked for that ending: the cost
// does not grow with the frames' size.
export function reelWithoutGrain(reel) {
  const frames = reel.frames;
  const first = frames.length ? grainAtEnd(frames[0]) : null;
  if (!first) return { reel, grain: 0 };
  const tail = frames[0].slice(first.at, first.at + first.length);
  const bare = frames.map((f) => (f.endsWith(tail) ? f.slice(0, f.length - tail.length) : withoutGrainAtEnd(f).markup));
  return { reel: { ...reel, frames: bare }, grain: first.grain };
}

// A frame with every reacting part at rest (its first frame), as the player
// shows it before anyone clicks, hovers, plays or speaks. Like the player, it
// stops MAX_DEPTH deep, and where the next copy would make the copies add
// more than COPY_LIMIT elements or COPY_TEXT characters: the markers left
// stay as they are (they draw nothing). Frames drawn into one picture share
// one room (copyRoom()), so together they add no more than one frame may.
export function copyRoom() { return { cost: COPY_LIMIT, text: COPY_TEXT }; }
export function restFrame(frame, parts, room = copyRoom()) {
  if (!parts) return frame;
  const costs = new Map(); // part id -> what one copy of its first frame adds
  const costOf = (f) => 1 + (f.match(/<[A-Za-z]|<!--asobi:/g) || []).length;
  const rest = (text, depth) => text.replace(/<!--asobi:(p[0-9]+)-->/g, (all, id) => {
    const d = parts[id];
    if (!d || depth >= MAX_DEPTH || room.cost < 0) return all;
    const f = d.frames[0];
    if (!costs.has(id)) costs.set(id, costOf(f));
    const cost = costs.get(id);
    if (cost > room.cost || f.length > room.text) { room.cost = -1; return all; }
    room.cost -= cost; room.text -= f.length;
    return `<g>${rest(f, depth + 1)}</g>`;
  });
  return rest(frame, 0);
}

// A standalone <svg> of w x h pixels for one frame (already without grain).
// box: the rectangle drawn (user units), the paper (view) by default; a wider
// one shows what was drawn past the paper (extent.js). The background, when
// on, covers the whole box: the sheet is the whole picture, never a paper
// with the drawing running off it.
export function frameSvg(body, view, background, withBackground, w, h, box = view) {
  const v = box.join(" ");
  const bg = withBackground
    ? `<rect x="${box[0]}" y="${box[1]}" width="${box[2]}" height="${box[3]}" fill="${attr(background || "white")}"/>`
    : "";
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="${v}" preserveAspectRatio="xMidYMid meet" stroke-linejoin="round" stroke-linecap="round">${bg}<g>${body}</g></svg>`;
}

// A picture's root <svg> with another viewBox (numbers only; nothing else in
// the markup changes). As it was when the root has no viewBox.
const ROOT_VIEWBOX = /^(\s*<svg\b[^>]*?\sviewBox=")[^"]*(")/;
export function withViewBox(svg, box) {
  const v = Array.isArray(box) ? box.map((n) => Math.round(n * 1000) / 1000).join(" ") : String(box);
  return svg.replace(ROOT_VIEWBOX, (all, head, tail) => head + v + tail);
}

// A mirrored picture whose background <rect> (the first element inside the
// root) covers box instead of the paper: x, y, width and height only, numbers
// made here. As it was when the root does not start with a <rect>.
const FIRST_RECT = /^(\s*<svg\b[^>]*>\s*)(<rect\b[^>]*?)(\/?>)/;
export function withBackgroundBox(svg, box) {
  const n = (v) => String(Math.round(v * 1000) / 1000);
  return svg.replace(FIRST_RECT, (all, head, rect, end) => {
    let r = rect;
    for (const [name, v] of [["x", box[0]], ["y", box[1]], ["width", box[2]], ["height", box[3]]]) {
      const re = new RegExp(`\\s${name}="[^"]*"`);
      r = re.test(r) ? r.replace(re, ` ${name}="${n(v)}"`) : `${r} ${name}="${n(v)}"`;
    }
    return head + r + end;
  });
}

// A mirrored picture (the playground player's whole <svg>) without its
// background: the first element inside the root is that <rect>.
export function withoutBackground(svg) {
  return svg.replace(/^(\s*<svg\b[^>]*>)\s*<rect\b[^>]*?(?:\/>|><\/rect>)/, "$1");
}

function attr(s) { return String(s).replace(/[&"<>]/g, (c) => ({ "&": "&amp;", '"': "&quot;", "<": "&lt;", ">": "&gt;" })[c]); }
