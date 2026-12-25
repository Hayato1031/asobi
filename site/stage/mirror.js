// The stage window's flat and side views: Flat (flat.js, the live view's own:
// the stage's own player and the grain over the whole window), plus what only
// this window does:
//
//   show(svg, background, view): a picture mirrored from the playground (a Reel
//     with reacting parts while the playground is visible, so a click there
//     shows here). Two <img> elements take turns: the new picture loads into
//     the hidden one and only becomes visible once decoded, so nothing
//     flickers. The svg is only ever an image (a blob: URL).
//
// Whatever a sketch drew past its paper shows, as in the playground, out to
// the window's edges. The player's svg lets it out by itself; an image never
// paints past its box, so the mirrored picture's root viewBox (only that
// attribute, numbers made here) is widened to the image's whole box, the
// paper landing exactly where the player puts it. Its grain comes out of the
// picture (svgframe.js) and is laid over the whole window, as for the player.
import { Flat } from "./flat.js";
import { withoutGrainAtEnd, withViewBox } from "./svgframe.js";

export class MirrorFlat extends Flat {
  // image: the player's option of that name (main.js)
  constructor(root, onShown, image) {
    super(root, { controls: false, keys: false, sound: false, image });
    this.onShown = onShown || (() => {});
    this.observer = null;
    this.ticking = 0;        // a Canvas reel's animation frame (see watch)
    this.pics = root.querySelector(".pics");
    this.markup = null;      // the newest mirrored picture, without grain (as it came otherwise)
    this.fitBox = null;      // the viewBox that fills the image's box (null: leave the picture's own)
    this.imgs = [...this.pics.querySelectorAll("img")];
    this.urls = [null, null];
    this.front = 0;
    this.loading = null;     // the running image load, if any
    this.next = null;
  }

  // True when the player shows the Reel (flat.js).
  play(reel, lang) {
    this.pics.hidden = true;
    if (!super.play(reel, lang)) return false;
    this.watch(reel.asobi === "canvas");
    return true;
  }

  // Only to note when the picture changed (asobiStage.artTimes), once per
  // animation frame: an SVG Reel's player changes its svg then; a Canvas
  // reel's draws on its canvas in its animation frames, so each one counts.
  watch(canvas) {
    if (canvas) {
      if (this.observer) { this.observer.disconnect(); this.observer = null; }
      const tick = () => { if (this.ticking) { this.onShown(); this.ticking = requestAnimationFrame(tick); } };
      if (!this.ticking) this.ticking = requestAnimationFrame(tick);
      return;
    }
    if (this.ticking) { cancelAnimationFrame(this.ticking); this.ticking = 0; }
    if (this.observer) return;
    let queued = false;
    this.observer = new MutationObserver(() => {
      if (queued) return;
      queued = true;
      requestAnimationFrame(() => { queued = false; this.onShown(); });
    });
    this.observer.observe(this.live, { subtree: true, childList: true });
  }

  // After the art's boxes changed (a resize, flat <-> side): the grain, and the
  // mirrored picture's widened viewBox (redrawn if it changed).
  layout() {
    super.layout();
    const box = this.pics.hidden ? null : this.mirrorView();
    if (box === this.fitBox) return;
    this.fitBox = box;
    if (this.markup && !this.pics.hidden && !this.root.hidden) { this.next = this.markup; this.kick(); }
  }

  // Leaves the player (a mirrored picture or a 3D world takes over).
  stop() {
    if (this.observer) this.observer.disconnect();
    if (this.ticking) cancelAnimationFrame(this.ticking);
    if (this.player) this.player.destroy();
    this.player = this.observer = this.reel = null;
    this.ticking = 0;
    this.live.hidden = true;
  }

  // The rectangle, in the picture's user units, that the image's box (.pics)
  // covers when the paper sits where the player puts it. The player's svg
  // fills the art box (flat) or is the paper's shape in whole pixels, centred
  // in it (side: the same sums as flat.css); the paper is contained in the
  // svg. Both boxes move together (the glide), so only where one is in the
  // other counts. Answers a viewBox, or null.
  mirrorView() {
    const v = this.view;
    if (!Array.isArray(v) || !(v[2] > 0) || !(v[3] > 0)) return null;
    const a = this.art.getBoundingClientRect(), p = this.pics.getBoundingClientRect();
    if (!a.width || !a.height || !p.width || !p.height) return null;
    let sw = a.width, sh = a.height, sx = 0, sy = 0;
    if (this.root.classList.contains("side")) {
      const shape = v[2] / v[3];
      sw = Math.round(Math.min(a.width, a.height * shape));
      sh = Math.round(Math.min(a.height, a.width / shape));
      sx = Math.floor((a.width - sw) / 2);
      sy = Math.floor((a.height - sh) / 2);
    }
    const s = Math.min(sw / v[2], sh / v[3]);
    const x = v[0] + (p.left - a.left - sx - (sw - v[2] * s) / 2) / s;
    const y = v[1] + (p.top - a.top - sy - (sh - v[3] * s) / 2) / s;
    const r = (n) => Math.round(n * 1000) / 1000;
    return `${r(x)} ${r(y)} ${r(p.width / s)} ${r(p.height / s)}`;
  }

  // Answers a promise that settles once the newest picture is on show.
  show(svg, background, view) {
    this.stop();
    this.pics.hidden = false;
    // backgroundColor only takes a colour, so an odd value is simply ignored.
    this.pics.style.backgroundColor = background || "#ffffff";
    const bare = withoutGrainAtEnd(svg);
    this.strength = bare.grain;
    this.markup = this.next = bare.markup;
    // The widened viewBox depends on the view only (and on the boxes: layout()).
    if (!this.fitBox || !sameView(view, this.view)) { this.view = view; this.fitBox = this.mirrorView(); }
    this.setBackground(background);
    this.placeGrain();
    return this.kick();
  }

  kick() {
    if (!this.loading) {
      const run = (this.loading = this.load());
      run.finally(() => { if (this.loading === run) this.loading = null; });
    }
    return this.loading;
  }

  async load() {
    while (this.next) {
      const svg = this.fitBox ? withViewBox(this.next, this.fitBox) : this.next;
      this.next = null;
      const back = 1 - this.front;
      const img = this.imgs[back];
      const url = URL.createObjectURL(new Blob([svg], { type: "image/svg+xml" }));
      img.src = url;
      try {
        await img.decode();
      } catch {
        URL.revokeObjectURL(url);
        continue;
      }
      if (this.next) { URL.revokeObjectURL(url); continue; } // a newer one is waiting
      img.classList.add("front");
      this.onShown();
      this.imgs[this.front].classList.remove("front");
      const old = this.urls[this.front];
      this.urls[back] = url;
      this.front = back;
      // The old picture is no longer shown; free it once this frame is painted.
      if (old) requestAnimationFrame(() => URL.revokeObjectURL(old));
    }
  }
}

function sameView(a, b) {
  return Array.isArray(a) && Array.isArray(b) && a.length === b.length && a.every((n, i) => n === b[i]);
}
