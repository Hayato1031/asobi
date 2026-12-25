// The art in 3D for a Canvas reel (DESIGN.md section 16, 別ウィンドウと3D舞台):
// drawn straight into its texture, nothing baked ahead. A player of the
// site's own (player.js), hidden and with nothing of its own (no controls,
// keys, sound or grain: the grain is drawn on the GPU, pieces.js), draws the
// reel on its canvas, and that canvas is the art's texture
// (THREE.CanvasTexture), uploaded in every 3D frame (where the player drew
// nothing new, the pixels are the same). The player follows the playground
// (main.js hands it the playground's clock, values, sound and reacts, which
// player.follow checks), so a click, a slider or a beat reaches the art in
// the frame it reaches the player. The screen effects (crt, glitch, ...) are
// the player's too (screen.js on the page): they are in the texture, as in
// the flat views.
//
// The player is there while the 3D view runs (stage3d.js start and stop; the
// flat views have a player of their own), mounted just before the view's
// animation frames start: so in every frame it draws first and the texture
// is uploaded after. While the art shows something else (an SVG Reel's
// frames), it is given a reel that draws nothing, and keeps its place.
//
// It gets a copy of the checked reel in which only numbers differ
// (reel-tools.js stageCopy): the view is the reel's extent (extent.js: the
// paper and what is drawn past it) and, with B off, the background is
// [0, 0, 0, 0]. It checks the copy again (AsobiCheck) before drawing it, and
// its reacts, sliders and toggles stay across that update (player.js).
//
// Its box is laid out but never seen (visibility: hidden), so the player
// measures it and draws: the texture's pixels over the player's pixel ratio
// (min(devicePixelRatio, 2), as player.js takes it), in CSS pixels. The
// texture's longer side is the frames' (frames.js): 384 to 1600, from the
// art's size on screen, changed only when that moves by a fifth (a change is
// a new texture, and the canvas drawn anew).
import * as THREE from "./vendor/three/build/three.module.js";
import { stageCopy } from "./reel-tools.js";

const MIN_SIDE = 384;  // the texture's longer side, as the frames' (frames.js)
const MAX_SIDE = 1600;
const SLACK = 0.2;     // a size is kept until the art's moves by more than this

// A Canvas reel that draws nothing: the player's while the art shows something else.
const nothing = () => ({ asobi: "canvas", v: 1, view: [0, 0, 1, 1], background: [0, 0, 0, 0], fps: 60, colors: [], gradients: [],
  looks: [], shapes: [], fonts: [], shared: [], scene: ["group", []], code: "", error: null });

export class CanvasArt {
  constructor() {
    this.lang = "en";
    this.imageUrl = null;      // the player's image option (main.js sets it)
    this.host = null;
    this.player = null;
    this.canvas = null;
    this.reel = null;          // the checked reel on the art (null: none)
    this.extent = null;        // its extent (extent.js): the view it is drawn over
    this.withBackground = true;
    this.side = 0;             // the texture's longer side (0: not aimed yet)
    this.ratio = 1;            // the player's pixel ratio
    this.texture = null;
  }

  // The hidden player, mounted just before the 3D view's animation frames start.
  wake() {
    if (this.player) return;
    const host = (this.host = document.createElement("div"));
    host.className = "stage-art";
    host.setAttribute("aria-hidden", "true");
    host.style.cssText = "position:fixed;left:0;top:0;width:1px;height:1px;overflow:hidden;visibility:hidden;pointer-events:none";
    document.body.append(host);
    this.player = AsobiPlayer.mount(host, { controls: false, keys: false, sound: false, grain: false, language: this.lang, image: this.imageUrl });
    this.canvas = host.querySelector("canvas.asobi-canvas");
    this.show();
  }

  // The 3D view stopped: the player goes (the flat views draw with their own).
  // The texture on show stays with the stage until something replaces it.
  sleep() {
    if (!this.player) return;
    this.player.destroy();
    this.host.remove();
    this.player = this.host = this.canvas = this.texture = null;
  }

  // A checked Canvas reel to draw over its extent; null: none.
  play(reel, extent) {
    this.reel = reel;
    this.extent = reel ? extent : null;
    this.show();
  }

  // With the picture's own background (true), or without it (the B key).
  setBackground(on) {
    if (on === this.withBackground) return;
    this.withBackground = on;
    this.refresh();
  }

  // Drawn again (screen.js came: a still picture gets its effects).
  refresh() { if (this.reel) this.show(); }

  show() {
    if (!this.player) return;
    this.layout();
    this.player.update(this.reel ? stageCopy(this.reel, this.extent.box, this.withBackground) : nothing());
  }

  // The art's longer side on screen, in device pixels (stage3d.js artPixels).
  aim(px) {
    const side = Math.max(MIN_SIDE, Math.min(MAX_SIDE, Math.round(px)));
    const ratio = Math.min(window.devicePixelRatio || 1, 2);
    if (ratio === this.ratio && this.side && Math.abs(side / this.side - 1) < SLACK) return;
    this.side = side;
    this.layout();
  }

  // The player's box: the texture's size in CSS pixels (1 x 1 with nothing to draw).
  layout() {
    if (!this.host) return;
    this.ratio = Math.min(window.devicePixelRatio || 1, 2);
    let w = 1, h = 1;
    if (this.reel) {
      const b = this.extent.box, a = b[2] / b[3], long = this.side || 1024;
      [w, h] = a >= 1 ? [long, Math.max(1, Math.round(long / a))] : [Math.max(1, Math.round(long * a)), long];
    }
    this.host.style.width = `${w / this.ratio}px`;
    this.host.style.height = `${h / this.ratio}px`;
  }

  // The texture for this frame, to upload: the player's canvas, at the size
  // it has (after a change of size the player draws at the new one in its
  // next frame). Null while there is no reel or no pixels. A new size is a
  // new texture (GPU storage is made once per texture).
  frame() {
    const c = this.canvas, w = c ? c.width : 0, h = c ? c.height : 0;
    if (!this.reel || !w || !h) return null;
    let t = this.texture;
    if (!t || t.userData.w !== w || t.userData.h !== h) {
      t = this.texture = new THREE.CanvasTexture(c);
      t.colorSpace = THREE.NoColorSpace; // sRGB values, decoded in the shader
      t.premultiplyAlpha = true;         // as the frames are: edges blend right
      t.generateMipmaps = false;         // drawn at about the size it is shown, as the frames
      t.minFilter = THREE.LinearFilter;
    }
    const e = this.extent;
    t.userData = { w, h, box: e.box, paper: e.paper, bands: e.bands };
    t.needsUpdate = true;
    return t;
  }
}
