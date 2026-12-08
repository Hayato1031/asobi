// asobi's grain over the whole window, for the flat and side views. SVG.grain
// (lib/asobi/svg.rb) ends every frame with a noise filter on a rect: costly
// (feTurbulence at a few megapixels, every frame) and with an edge where the
// rect stops. So it is hidden in the picture (flat.css; a recording keeps it)
// and this layer, above the art and below the code, draws the same recipe
// (fractal noise, two octaves, seed 7; dark specks where the noise is high,
// light where low) once into a tile, repeated as a plain image. The specks are
// their size in the picture: 540 cells along the paper's longer side as shown.
// The tile is built from numbers alone.
const TILE = 512;          // CSS px: big enough that the repeat never shows in fine noise
const CELLS = 540;         // asobi: baseFrequency = 0.9 * 600 / the view's longer side
const KEEP = 4;            // tiles kept (flat and side differ in scale: switching back costs nothing)
const SETTLE_MS = 150;     // a new scale while a tile is on show (a resize drag): wait for it to settle

// The grain fragment SVG.grain writes:
//   <defs><filter id="asobi-…" …>…<feTurbulence…</filter></defs><rect …filter="url(#asobi-…)"…/>
// (…></rect> in a picture the page serialised). Its strength: the black
// specks' alpha row of the first feColorMatrix ("... K 0 0 0 -K/2").
export const STRENGTH = /values="0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 ([0-9.]+) 0 0 0 -/;
const START = '<defs><filter id="asobi-';
const NEEDS = "<feTurbulence";
const CLOSE = "</filter>";
const RECT = "</defs><rect ";

// The length of the grain fragment that starts at +at+, or -1. Plain string
// searches, each forward from the last, so the time only grows with the text
// (a regular expression around <feTurbulence went back over the whole filter
// for every <feTurbulence in it: a frame of 240 KB took 4 s).
function grainAt(s, at) {
  if (!s.startsWith(START, at)) return -1;
  const from = at + START.length - 6; // the id, "asobi-..."
  let q = from + 6, c;
  while (((c = s.charCodeAt(q)) >= 48 && c <= 57) || (c >= 97 && c <= 122)) q++; // [0-9a-z]
  if (q === from + 6 || s[q] !== '"') return -1;
  const id = s.slice(from, q);
  const body = s.indexOf(">", q + 1) + 1;                     // the rest of the opening tag
  const close = body > 0 ? s.indexOf(CLOSE, body) : -1;      // the filter ends at the first </filter>
  if (close < 0) return -1;
  const noise = s.indexOf(NEEDS, body);
  if (noise < 0 || noise > close || !s.startsWith(RECT, close + CLOSE.length)) return -1;
  const tag = close + CLOSE.length + RECT.length, end = s.indexOf(">", tag);
  const ref = end < 0 ? -1 : s.indexOf(`filter="url(#${id})"`, tag);
  if (ref < 0 || ref + id.length + 15 > end) return -1;       // inside the <rect …> tag
  if (s[end - 1] === "/") return end + 1 - at;                // …/>
  return s.startsWith("></rect>", end) ? end + 8 - at : -1;   // …></rect>
}

// asobi's grain where SVG.grain puts it: at the very end of a frame (or, in a
// mirrored picture, followed only by closing tags). Found from the tail, so a
// big frame is never scanned. Answers { at, length, grain } or null.
const ONLY_CLOSING = /^(?:\s*<\/[A-Za-z]+>)*\s*$/;
export function grainAtEnd(markup) {
  const at = markup.lastIndexOf(START);
  const length = at < 0 ? -1 : grainAt(markup, at);
  if (length < 0 || !ONLY_CLOSING.test(markup.slice(at + length))) return null;
  const k = STRENGTH.exec(markup.slice(at, at + length));
  return { at, length, grain: k ? Number(k[1]) / 4 : 0.12 };
}

export class WindowGrain {
  constructor(el) {
    this.el = el;
    this.key = "";            // the tile wanted
    this.tiles = new Map();   // key -> { url, size } (most recent last)
    this.timer = 0;
    this.stats = { tiles: 0, lastMs: 0, drawMs: 0, bitmap: false };
  }

  // strength: asobi's (0..1; 0 for none). long: the paper's longer side on screen, CSS px.
  set(strength, long) {
    if (!(strength > 0) || !(long > 0)) {
      this.el.hidden = true;
      return;
    }
    const ratio = window.devicePixelRatio || 1;
    const freq = Number((CELLS / long).toPrecision(3)); // per CSS px; small changes keep the tile
    const key = `${strength}|${freq}|${ratio}`;
    const first = this.el.hidden || !this.key;
    this.el.hidden = false;
    if (key === this.key) return;
    this.key = key;
    clearTimeout(this.timer);
    if (this.tiles.has(key)) { this.apply(key); return; }
    if (first) this.make(strength, freq, ratio, key);
    else this.timer = setTimeout(() => this.make(strength, freq, ratio, key), SETTLE_MS);
  }

  apply(key) {
    const t = this.tiles.get(key);
    this.tiles.delete(key);
    this.tiles.set(key, t); // most recent last
    this.el.style.backgroundImage = `url("${t.url}")`;
    this.el.style.backgroundSize = `${t.size}px ${t.size}px`;
  }

  async make(strength, freq, ratio, key) {
    if (key !== this.key || this.tiles.has(key)) return;
    const t0 = performance.now();
    const px = Math.round(TILE * ratio);
    const k = strength * 4;
    const n = (x) => String(Math.round(x * 1e4) / 1e4);
    // User units are CSS px (freq is per CSS px), drawn at the screen's own density.
    const svg =
      `<svg xmlns="http://www.w3.org/2000/svg" width="${px}" height="${px}" viewBox="0 0 ${TILE} ${TILE}">` +
      `<filter id="g" x="0" y="0" width="1" height="1" color-interpolation-filters="sRGB">` +
      `<feTurbulence type="fractalNoise" baseFrequency="${n(freq)}" numOctaves="2" seed="7" stitchTiles="stitch" result="n"/>` +
      `<feColorMatrix in="n" values="0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 ${n(k)} 0 0 0 -${n(k / 2)}" result="d"/>` +
      `<feColorMatrix in="n" values="0 0 0 0 1 0 0 0 0 1 0 0 0 0 1 -${n(k)} 0 0 0 ${n(k / 2)}" result="l"/>` +
      `<feMerge><feMergeNode in="d"/><feMergeNode in="l"/></feMerge></filter>` +
      `<rect width="${TILE}" height="${TILE}" filter="url(#g)"/></svg>`;
    const source = URL.createObjectURL(new Blob([svg], { type: "image/svg+xml" }));
    let url = source, bitmap = false;
    try {
      const img = new Image();
      img.src = source;
      await img.decode();
      // Into a bitmap once, so the filter never runs again (an SVG background
      // could be re-filtered whenever the layer is painted).
      const c = document.createElement("canvas");
      c.width = c.height = px;
      const d0 = performance.now();
      c.getContext("2d").drawImage(img, 0, 0, px, px);
      this.stats.drawMs = performance.now() - d0;
      const blob = await new Promise((done) => c.toBlob(done, "image/png"));
      if (blob) { url = URL.createObjectURL(blob); bitmap = true; URL.revokeObjectURL(source); }
    } catch {
      // Keep the SVG itself as the tile: the same specks, only drawn by the filter.
    }
    this.tiles.set(key, { url, size: px / ratio });
    // Only a few kept; never the one on show.
    for (const [old, t] of this.tiles) {
      if (this.tiles.size <= KEEP) break;
      if (old === this.key) continue;
      this.tiles.delete(old);
      requestAnimationFrame(() => URL.revokeObjectURL(t.url));
    }
    this.stats.tiles++;
    this.stats.lastMs = performance.now() - t0;
    this.stats.bitmap = bitmap;
    if (key === this.key) this.apply(key);
  }
}
