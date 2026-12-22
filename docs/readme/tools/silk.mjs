// Rebuild the Silk GIF with Node 22+, Ruby, Chrome and ffmpeg:
//   node docs/readme/tools/silk.mjs
// The SVG reel tool cannot drive sliders. Use the same Canvas player as the playground.
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { launch } from "../../../test/web/chrome-lib.mjs";

const root = fileURLToPath(new URL("../../../", import.meta.url));
const sketch = "examples/showcase/silk.rb";
const reel = execFileSync("ruby", ["-Ilib", "-rasobi", "-e", `
  reel = Asobi::Sketch.evaluate(ARGV.fetch(0))
  abort reel["error"] if reel["error"]
  print Asobi::Reel.json(reel)
`, sketch], { cwd: root, encoding: "utf8" });

// Draw the whole paper. The same sketch runs in the playground, where
// readers set the two sliders themselves.
function prepare(reel, duration) {
  const art = AsobiPaint.prepare(AsobiCheck.reel(reel));
  const width = 544, height = Math.round(width * reel.view[3] / reel.view[2]);
  const canvas = document.createElement("canvas");
  canvas.width = width * 3;
  canvas.height = height * 3;
  const layer = canvas.getContext("2d", { willReadFrequently: true });
  const frame = document.createElement("canvas");
  frame.width = width;
  frame.height = height;
  const ctx = frame.getContext("2d", { alpha: false, willReadFrequently: true });
  ctx.imageSmoothingQuality = "high";

  // The opening narrows as the folds sweep in, then widens again.
  window.render = fraction => {
    const a = fraction * 2 * Math.PI;
    const sliders = {
      fold: 0.228 + 0.158 * Math.sin(a) + 0.046 * Math.sin(2 * a) + 0.065 * (1 - Math.cos(a)),
      open: 0.624 + 0.376 * Math.cos(a),
    };
    const drive = Float64Array.from(art.reacts, r => sliders[r.slider]);
    art.draw(layer, canvas.width, canvas.height, { t: fraction * duration, drive });
    ctx.drawImage(canvas, 0, 0, width, height);
    return frame.toDataURL().split(",")[1];
  };
}

const duration = 6.4, fps = 25, frames = Math.round(duration * fps);
const dir = mkdtempSync(join(tmpdir(), "silk-"));
try {
  const browser = await launch({ extraArgs: ["--disable-background-networking", "--disable-gpu"] });
  try {
    for (const file of ["check.js", "paint.js"]) {
      await browser.evaluate(readFileSync(join(root, "lib/asobi/web", file), "utf8"));
    }
    await browser.evaluate(`(${prepare})(${reel}, ${duration})`);
    for (let i = 0; i < frames; i++) {
      const png = await browser.evaluate(`render(${i / frames})`);
      writeFileSync(join(dir, i + ".png"), Buffer.from(png, "base64"));
    }
  } finally {
    browser.close();
  }
  const palette = "split[a][b];[a]palettegen=max_colors=48:reserve_transparent=0[p];[b][p]paletteuse=dither=none";
  execFileSync("ffmpeg", ["-v", "error", "-framerate", String(fps), "-i", join(dir, "%d.png"),
    "-filter_complex", palette, "-gifflags", "-transdiff", "-loop", "0", "-y", join(root, "docs/readme/media/silk.gif")]);
} finally {
  rmSync(dir, { recursive: true, force: true });
}
