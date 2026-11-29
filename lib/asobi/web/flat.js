// The picture alone, filling the window (contain) over its own background
// colour, played by asobi's player in the art box (the side view moves that
// box aside). The page picks the player's options: a stage window's has no
// buttons, keys or sound, and its parts rest. What was drawn past the paper
// shows out to the window's edges; the grain lies over the whole window
// (grain.js). site/stage/mirror.js adds the site's mirrored pictures.
import { paletteOn } from "./code.js";
import { WindowGrain, grainAtEnd } from "./grain.js";

// The colour a background makes on the window, [r, g, b]: drawn over white
// (a see-through one as it looks over asobi's white). None, currentcolor or
// not a colour: white. Read with a canvas (fillStyle takes only a colour),
// never put into a style as written.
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
    this.background = null;  // the background of the picture on show, as written (null: none)
    this.art = root.querySelector(".art");
    this.live = root.querySelector(".live");
    this.grain = new WindowGrain(root.querySelector(".grain"));
    this.strength = 0;       // the grain of the picture on show (0: none)
    this.view = null;        // its view
    this.reel = null;        // the Reel the player shows
    this.player = null;
    addEventListener("resize", () => this.layout());
  }

  // False when the player kept its picture (an error, a preview held back).
  play(reel, lang) {
    this.live.hidden = false;
    if (!this.player) this.player = AsobiPlayer.mount(this.live, { language: lang, ...this.options });
    if (this.player.update(reel) !== reel) return false;
    this.reel = reel;
    // The paper's shape, for the side view (flat.css): once per Reel.
    const v = reel.view;
    this.live.style.setProperty("--shape", String(Array.isArray(v) && v[2] > 0 && v[3] > 0 ? v[2] / v[3] : 1));
    this.view = v;
    // The site's worker sends Reels without grain (reel-tools.js); others have it at the end of each frame.
    const g = reel.grainless ? null : grainAtEnd(reel.frames[0]);
    this.strength = reel.grainless ? reel.grain || 0 : g ? g.grain : 0;
    this.setBackground(reel.background);
    this.placeGrain();
    return true;
  }

  // After the art's boxes changed (a resize, flat <-> side).
  layout() { this.placeGrain(); }

  // The window's grain, its specks as big as in the picture: by the paper's
  // longer side as shown (contain, in the art box).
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

  // The side view on or off: the whole window in the colour of the picture
  // on show (its art boxes are see-through there), and the palette of the
  // code beside it (code: a SideCode, side.js) picked for that colour.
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
