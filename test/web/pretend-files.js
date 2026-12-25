// What a pretend Ruby says of a sketch that names files, like Asobi::Web
// (site/playground/runner.rb): for playground-check.js in Node, and as text in
// the pretend worker of photos-check.mjs.
//
//   answer(code, songs, photos, still) -> a Reel
//     songs: { name: id }, photos: { name: what readPhoto said }, as the page
//     offered them; still: a still Canvas reel, which gets them.
//
// Every text in the code that ends like a picture's name is one for image
// (name = "cat.jpg" too); #{n} in it is 2. They are drawn side by side, each 80
// wide, 100 from one middle to the next. A line play "NAME" plays a song. A file
// that is not there: an error Reel that says which.
"use strict";
function answer(code, songs, photos, still) {
  const shipped = { "marbles.jpg": { id: "aaaaaaaaaaaa", src: "assets/marbles.jpg" }, "logo.svg": { id: "bbbbbbbbbbbb", src: "assets/logo.svg" } };
  const text = code.replace(/(^|\s)# [^\n]*/g, "$1").replace(/#\{n\}/g, "2");
  const named = (re) => [...text.matchAll(re)].map((found) => found[1].replace(/\\(.)/g, "$1"));
  const pictures = [...new Set(named(/"((?:[^"\\\n]|\\.)*\.(?:png|jpe?g|svg))"/g))], song = named(/^play "([^"\n]*)"/gm)[0];
  const gone = pictures.find((name) => !photos[name] && !shipped[name]);
  const missing = song !== undefined && !songs[song] ? { kind: "song", name: song } : gone !== undefined ? { kind: "photo", name: gone } : null;
  if (missing) return { error: `${JSON.stringify(missing.name)} is not here`, code, missing };
  const images = pictures.map((name) => {
    const { id, turn } = photos[name] || {};
    return !id ? shipped[name] : turn > 1 ? { id, src: "user/" + id, turn } : { id, src: "user/" + id };
  });
  const nodes = images.map((_, i) => ["move", 100 * i, 0, ["draw", i, 0]]);
  const drawn = images.length && { images, view: [-50, -50, 100 * images.length, 100], looks: [{ own: true }], shapes: images.map((_, i) => ["image", i, 80, 80]),
    scene: images.length > 1 ? ["group", nodes] : nodes[0] };
  return { ...still, code, ...(song && { song: { id: songs[song], src: "user/" + songs[song] } }), ...drawn };
}
module.exports = { answer };
