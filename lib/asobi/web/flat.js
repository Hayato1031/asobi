// The picture alone, filling the window (contain) over its own background,
// played by asobi's player in the art box (the side view moves that box aside).
// The page picks the player's options (a stage window: no buttons, keys or
// sound; its parts rest). What was drawn past the paper shows out to the
// window's edges; the grain lies over the whole window (grain.js).
import { paletteOn } from "./code.js";
import { WindowGrain, grainAtEnd } from "./grain.js";

// The colour a background makes on the window, [r, g, b], drawn over white
// (none, currentcolor or not a colour: white). Read with a canvas (fillStyle
// takes only a colour), never put into a style as written.
const papers = new Map();
let probe = null;
export function paperOf(background) {
  if (papers.has(background)) return papers.get(background);
  probe = probe || document.createElement("canvas").getContext("2d", { willReadFrequently: true });
  probe.clearRect(0, 0, 1, 1);
  probe.fillStyle = "#ffffff";
  probe.fillRect(0, 0, 1, 1);
  if (background && !/^\s*currentcolor\s*$/i.test(background)) {
    probe.fillStyle = background; // an invalid colour is ignored and white stays
    probe.fillRect(0, 0, 1, 1);
  }
  const d = probe.getImageData(0, 0, 1, 1).data;
  const rgb = [d[0], d[1], d[2]];
  if (papers.size > 200) papers.clear();
  papers.set(background, rgb);
  return rgb;
}

export class Flat {
  constructor(root, options) {
    this.root = root;
    this.onBackground = () => {};
    this.options = options || { controls: false, keys: false, sound: false }; // the player's
    this.background = null;  // the picture's background, as written (null: none)
    this.art = root.querySelector(".art");
    this.live = root.querySelector(".live");
    this.grain = new WindowGrain(root.querySelector(".grain"));
    this.strength = 0;       // the picture's grain (0: none)
    this.view = null;
    this.reel = null;        // the Reel the player shows
    this.player = null;
    addEventListener("resize", () => this.layout());
  }

  // False when the player kept its picture (an error, a preview held back).
  play(reel, lang) {
    this.live.hidden = false;
    if (!this.player) this.player = AsobiPlayer.mount(this.live, { language: lang, grain: false, ...this.options });
    if (this.player.update(reel) !== reel) return false;
    this.reel = reel;
    // The paper's shape, for the side view (flat.css).
    const v = reel.view;
    this.live.style.setProperty("--shape", String(Array.isArray(v) && v[2] > 0 && v[3] > 0 ? v[2] / v[3] : 1));
    this.view = v;
    // A Canvas reel (checked by the player) gives its grain and background as
    // numbers; the site's worker sends Reels without grain (reel-tools.js).
    const canvas = reel.asobi === "canvas", bare = canvas || reel.grainless, g = bare ? null : grainAtEnd(reel.frames[0]);
    this.strength = bare ? reel.grain || 0 : g ? g.grain : 0;
    this.setBackground(canvas ? `rgba(${reel.background.map(Number)})` : reel.background);
    this.placeGrain();
    return true;
  }

  // After the art's boxes changed (a resize, flat <-> side).
  layout() { this.placeGrain(); }

  // The window's grain, its specks as big as in the picture.
  placeGrain() {
    const v = this.view, w = this.art.offsetWidth, h = this.art.offsetHeight;
    const ok = this.strength > 0 && Array.isArray(v) && v[2] > 0 && v[3] > 0 && w > 0 && h > 0;
    this.grain.set(ok ? this.strength : 0, ok ? Math.max(v[2], v[3]) * Math.min(w / v[2], h / v[3]) : 0);
  }

  setBackground(background) {
    const b = typeof background === "string" && background ? background : null;
    if (b === this.background) return;
    this.background = b;
    this.onBackground(b);
  }

  // The side view on or off: the window takes the picture's colour (the art
  // boxes are see-through there) and the code (a SideCode) a palette for it.
  side(on, code) {
    const root = this.root;
    root.classList.toggle("side", on);
    if (on) {
      const rgb = paperOf(this.background);
      root.style.backgroundColor = `rgb(${rgb[0]}, ${rgb[1]}, ${rgb[2]})`;
      root.style.setProperty("--ground", root.style.backgroundColor); // the fade toward the code
      code.setPalette(paletteOn(rgb));
    } else {
      root.style.backgroundColor = "";
    }
    code.show(on);
    this.layout();
  }
}
