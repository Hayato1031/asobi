// Rebuild the GIFs of the pictures that follow the pointer and the music, with
// Node 22+, Ruby, Chrome and ffmpeg:
//   node docs/readme/tools/react.mjs bloom marbles harp
// No hand is on the pointer here and no song plays, so each picture has its own
// below: a path for the pointer and a loudness for the notes, over one loop.
// The Canvas player's own painter draws every frame, as in the playground.
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, statSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { launch } from "../../../test/web/chrome-lib.mjs";

const root = fileURLToPath(new URL("../../../", import.meta.url));
const wave = (turns, late = 0) => (f) => 0.5 + 0.5 * Math.sin(2 * Math.PI * (turns * f + late));
// A kick on every beat: loud at once, then away.
const kick = (beats) => (f) => Math.max(0, 1 - 1.6 * ((f * beats) % 1)) ** 2;

// seconds: one loop. values: what by(...) gives at each place (0 to 1) of the
// loop. hits: when the pointer comes over the nth of `count` things.
const PIECES = {
  bloom: {
    seconds: 6, colors: 96,
    values: { mouse_x: wave(1), mouse_y: wave(2, 0.25), "music low": kick(12), "music high": (f) => 0.85 * kick(24)(f + 1 / 24) },
  },
  // Every point of a photo moves: fewer frames and colors keep it light.
  marbles: {
    seconds: 4, colors: 96, fps: 20,
    values: { mouse_x: wave(1), "music low": kick(8) },
  },
  harp: {
    seconds: 5, colors: 64,
    // To the right in one stroke, and back a little slower.
    hits: (n, count) => [0.3 + 0.9 * (n / count), 2.5 + 1.2 * (1 - n / count)],
  },
};

// In the page: draws the frame at `fraction` of the loop, twice as large, and scales it down.
async function prepare(reel, seconds) {
  const art = await new Promise((ready) => { // once its photos have come
    let waiting = (reel.images ?? []).length;
    const art = AsobiPaint.prepare(AsobiCheck.reel(reel), null, () => { if (--waiting === 0) ready(art); });
    if (waiting === 0) ready(art);
  });
  const width = 480, height = Math.round(width * reel.view[3] / reel.view[2]);
  const large = Object.assign(document.createElement("canvas"), { width: width * 2, height: height * 2 });
  const small = Object.assign(document.createElement("canvas"), { width, height });
  const layer = large.getContext("2d"), ctx = small.getContext("2d", { alpha: false, willReadFrequently: true });
  ctx.imageSmoothingQuality = "high";
  window.render = (t, drive) => {
    art.draw(layer, large.width, large.height, { t, drive: Float64Array.from(drive) });
    ctx.drawImage(large, 0, 0, width, height);
    return small.toDataURL().split(",")[1];
  };
  render(0, art.reacts.map(() => 0));
  return art.reacts.map(({ turn, from, what, length }) => ({ turn, from, what, length }));
}

// Each react's place at `t` seconds: a value, or the seconds since the last hit.
function drives(piece, reacts, t) {
  return reacts.map((r, n) => {
    if (r.turn === "value") return piece.values[r.what ? `${r.from} ${r.what}` : r.from]((t / piece.seconds) % 1);
    const since = Math.min(...piece.hits(n, reacts.length).map((hit) => (t - hit + piece.seconds) % piece.seconds));
    return since < r.length ? since : 0;
  });
}

for (const name of process.argv.slice(2)) {
  const piece = PIECES[name], fps = piece?.fps ?? 25;
  if (!piece) throw new Error(`no ${name}: ${Object.keys(PIECES).join(", ")}`);
  const reel = execFileSync("ruby", ["-Ilib", "-rasobi", "-e", `
    reel = Asobi::Sketch.evaluate(ARGV.fetch(0))
    abort reel["error"].to_s if reel["error"]
    reel["images"]&.map! { |image| image.merge("src" => Asobi::ImageFile.find(image["id"]).data_uri) }
    print Asobi::Reel.json(reel)
  `, `examples/reactions/${name}.rb`], { cwd: root, encoding: "utf8", maxBuffer: 1 << 28, env: { ...process.env, ASOBI_LIVE: "0" } });
  const dir = mkdtempSync(join(tmpdir(), "react-"));
  const browser = await launch({ extraArgs: ["--disable-background-networking"] });
  try {
    for (const file of ["check.js", "paint.js"]) {
      await browser.evaluate(readFileSync(join(root, "lib/asobi/web", file), "utf8"));
    }
    const reacts = await browser.evaluate(`(${prepare})(${reel}, ${piece.seconds})`);
    const frames = Math.round(piece.seconds * fps);
    for (let i = 0; i < frames; i++) {
      const png = await browser.evaluate(`render(${i / fps}, ${JSON.stringify(drives(piece, reacts, i / fps))})`);
      writeFileSync(join(dir, i + ".png"), Buffer.from(png, "base64"));
    }
    const out = join(root, "docs/readme/media", name + ".gif");
    const palette = `split[a][b];[a]palettegen=max_colors=${piece.colors}:reserve_transparent=0:stats_mode=full[p];[b][p]paletteuse=dither=none`;
    execFileSync("ffmpeg", ["-v", "error", "-framerate", String(fps), "-i", join(dir, "%d.png"),
      "-filter_complex", palette, "-gifflags", "-transdiff", "-loop", "0", "-y", out]);
    console.log(`${out}: ${frames} frames, ${Math.round(statSync(out).size / 1000)} KB`);
  } finally {
    browser.close();
    rmSync(dir, { recursive: true, force: true });
  }
}
process.exit(0);
