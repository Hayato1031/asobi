// Where the ink of pictures is, painted in headless Chrome:
//
//   node test/web/word-areas-check.mjs pictures.json
//
// pictures.json is a list of specs as pixels.mjs paints them (an SVG, a frame
// of a reel, or a Canvas reel, each with a label), all on white paper of
// +size+ [width, height]: { size, pictures }. One with draws is drawn as often
// before it is looked at (letters that stay are copied from a sheet then). Prints, for each, the edges
// [left, top, right, bottom] of the pixels that are not white, in pixels;
// null when there are none. test/word_areas_test.rb compares words with an
// effect with the same words without it: only the browser knows how wide its
// font is. Exits with 2 when there is no Chrome (chrome-lib.mjs).
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { launch } from "./chrome-lib.mjs";
import { openPage, js } from "./pixels.mjs";

const { size, pictures } = JSON.parse(fs.readFileSync(process.argv[2], "utf8"));
const FAINT = 24; // of 255: the soft edge of a letter, and of a small blur, counts as ink from here on

// A Canvas reel goes through its check first, as in the player (the numbers
// that change in it are read there).
const ink = `async (spec, W, H) => {
  if (spec.reel) {
    const refused = await keep("reel", spec.reel);
    if (refused) throw new Error(spec.label + ": " + refused);
    spec.kept = "reel";
  }
  for (let i = 1; i < spec.draws; i++) await paint(spec, W, H, { background: "white" });
  const { data } = await paint(spec, W, H, { background: "white" });
  let x0 = W, y0 = H, x1 = -1, y1 = -1;
  for (let i = 0; i < W * H; i++) {
    if (255 - Math.min(data[4 * i], data[4 * i + 1], data[4 * i + 2]) < ${FAINT}) continue;
    const x = i % W, y = (i - x) / W;
    if (x < x0) x0 = x; if (x > x1) x1 = x; if (y < y0) y0 = y; if (y > y1) y1 = y;
  }
  return x1 < 0 ? null : [x0, y0, x1, y1];
}`;

const work = fs.mkdtempSync(path.join(fs.realpathSync(os.tmpdir()), "asobi-words-"));
let chrome;
try {
  chrome = await launch({ width: size[0], height: size[1] });
  await openPage(chrome, work);
  const found = [];
  for (const spec of pictures) found.push(await chrome.evaluate(`(${ink})(${js(spec)}, ${size.join(", ")})`));
  console.log(JSON.stringify(found));
} catch (e) {
  console.error(e.message);
  process.exitCode = 1;
} finally {
  chrome?.close();
  fs.rmSync(work, { recursive: true, force: true });
}
process.exit(process.exitCode ?? 0);
