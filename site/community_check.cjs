/* The pictures of community pieces (site/data/community/<id>.json), checked
 * with the very checkers the pages use (site/build.rb, CommunityPictures):
 *
 *   node site/community_check.cjs lib/asobi/web/check.js site/assets/safe-reel.js < pictures.json
 *
 * stdin: [{ kind: "canvas" | "svg", reel, first }, ...]
 * stdout: one answer for each, in order: { reel: <the checker's fresh copy> }
 * or { error: "<why it was refused>" }.
 *
 * A Canvas reel goes through AsobiCheck.reel (a fresh copy, or it throws),
 * its first picture through AsobiSafeReel.markup (true for asobi's own SVG
 * only); a SVG reel through AsobiSafeReel.reel (a clean copy, or null),
 * which checks every frame, the first one too. Nothing here loosens or
 * repeats them: they are the project's one safety boundary.
 */
"use strict";

const fs = require("node:fs");
const path = require("node:path");

const AsobiCheck = require(path.resolve(process.argv[2]));
const AsobiSafeReel = require(path.resolve(process.argv[3]));

function answer(item) {
  if (!item || typeof item !== "object") return { error: "it is not a picture" };
  if (item.kind === "canvas") {
    let copy;
    try {
      copy = AsobiCheck.reel(item.reel);
    } catch (e) {
      return { error: "the page's Canvas reel check refuses its reel (" + String(e && e.message).slice(0, 120) + ")" };
    }
    if (AsobiSafeReel.markup(item.first) !== true) {
      return { error: "its first picture is not asobi's own SVG (the page's check of a still refuses it)" };
    }
    return { reel: copy };
  }
  if (item.kind === "svg") {
    const copy = AsobiSafeReel.reel(item.reel);
    if (copy === null || copy.error) return { error: "the page's SVG reel check refuses its reel" };
    return { reel: copy };
  }
  return { error: "it is neither a Canvas nor a SVG reel" };
}

const list = JSON.parse(fs.readFileSync(0, "utf8"));
if (!Array.isArray(list)) throw new Error("expected a list of pictures");
process.stdout.write(JSON.stringify(list.map(answer)));
