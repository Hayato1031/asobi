/* asobi: code <-> URL fragment, and the key of a pre-rendered picture.
 * The same rules as site/build.rb (AsobiSite.encode_code / code_key):
 *   encode: base64url (no padding) of the UTF-8 bytes
 *   key:    "r" + FNV-1a 32-bit hex of the UTF-8 bytes
 * After the code, a link can say how the sketch is set (settings, withSettings):
 *   #code=<base64url>&set=<base64url of JSON>
 *   { "s": { slider's name: 0 to 1 }, "k": [keys switched on], "p": [pads
 *     clicked on: 0 is the sketch's first] }
 * Only what is not at its start is in it, so a sketch nobody touched has the
 * link it always had, and a page that knows no "set" still finds the code.
 * And the addresses the playground's Share menu sends a sketch to (postOnX,
 * submitArt): they use nothing but their arguments, so test/site_test.rb
 * checks them in plain Node. Every page of the site loads this file: site.js
 * makes links to the playground with it.
 */
(function (g) {
  "use strict";
  function bytes(text) { return new TextEncoder().encode(String(text)); }

  function encode(text) {
    var b = bytes(text), s = "";
    for (var i = 0; i < b.length; i += 0x8000) s += String.fromCharCode.apply(null, b.subarray(i, i + 0x8000));
    return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  }

  function decode(text) {
    var s = String(text).replace(/-/g, "+").replace(/_/g, "/");
    while (s.length % 4) s += "=";
    var bin = atob(s), b = new Uint8Array(bin.length);
    for (var i = 0; i < bin.length; i++) b[i] = bin.charCodeAt(i);
    return new TextDecoder("utf-8", { fatal: true }).decode(b);
  }

  function key(text) {
    var b = bytes(text), h = 0x811c9dc5;
    for (var i = 0; i < b.length; i++) { h ^= b[i]; h = Math.imul(h, 0x01000193) >>> 0; }
    return "r" + ("0000000" + h.toString(16)).slice(-8);
  }

  // "#code=..." -> code, or null
  function fromHash(hash) {
    var m = /(?:^#|&)code=([A-Za-z0-9_-]*)/.exec(hash || "");
    if (!m) return null;
    try { return decode(m[1]); } catch (e) { return null; }
  }

  // "...&set=..." -> { s, k, p }, or null when the link has none. Anyone can
  // write a link: only numbers from 0 to 1, texts and whole numbers come out
  // (sketch-engine.js then looks for the names the sketch itself has).
  function settings(hash) {
    var m = /&set=([A-Za-z0-9_-]+)/.exec(hash || ""), out = { s: Object.create(null), k: [], p: [] }, v, s;
    if (!m) return null;
    try { v = Object(JSON.parse(decode(m[1]))); } catch (e) { return null; }
    s = Object(v.s);
    Object.keys(s).forEach(function (name) { if (typeof s[name] === "number" && s[name] >= 0 && s[name] <= 1) out.s[name] = s[name]; });
    if (Array.isArray(v.k)) out.k = v.k.filter(function (k) { return typeof k === "string"; });
    if (Array.isArray(v.p)) out.p = v.p.filter(function (i) { return Number.isInteger(i) && i >= 0; });
    return out;
  }

  // The same link with these settings in place of its own (null: with none).
  function withSettings(hash, set) {
    return hash.replace(/&set=[^&]*/g, "") + (set ? "&set=" + encode(JSON.stringify(set)) : "");
  }

  // X's page for writing a post (base: its web intent, site/build.rb's
  // X_POST_URL) with the text, the link and the tags filled in. X's names:
  // text, url, and hashtags as a comma-separated list without "#".
  function postOnX(base, text, link, tags) {
    return base + "?text=" + encodeURIComponent(text) + "&url=" + encodeURIComponent(link) +
      "&hashtags=" + tags.map(encodeURIComponent).join(",");
  }

  // The issue form for "Made with asobi" (form: site/build.rb's
  // SUBMIT_ART_URL, which already has a "?") with its Code field filled in.
  // Where that address would be longer than max characters, the Code field
  // gets the one-line note instead (filled: false): the playground then puts
  // the code on the clipboard, and the note says to paste it there.
  // set: how the sketch is set, as in its link (null: all at its start). The
  // form has a field of its own for it: the JSON itself, so that it can be
  // read there and copied into site/data/community.yml.
  function submitArt(form, code, max, note, set) {
    var settings = set ? "&settings=" + encodeURIComponent(JSON.stringify(set)) : "";
    var url = form + "&code=" + encodeURIComponent(code) + settings, noted = form + "&code=" + encodeURIComponent(note);
    if (url.length <= max) return { url: url, filled: true };
    return { url: (noted + settings).length <= max ? noted + settings : noted, filled: false };
  }

  var api = { encode: encode, decode: decode, key: key, fromHash: fromHash, settings: settings, withSettings: withSettings, postOnX: postOnX, submitArt: submitArt };
  g.AsobiCodeURL = api;
  if (typeof module !== "undefined" && module.exports) module.exports = api;
})(typeof self !== "undefined" ? self : this);
