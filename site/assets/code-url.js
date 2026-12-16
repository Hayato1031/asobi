/* asobi: code <-> URL fragment, and the key of a pre-rendered picture.
 * The same rules as site/build.rb (AsobiSite.encode_code / code_key):
 *   encode: base64url (no padding) of the UTF-8 bytes
 *   key:    "r" + FNV-1a 32-bit hex of the UTF-8 bytes
 * And the addresses the playground's Share menu sends a sketch to (postOnX,
 * submitArt): they use nothing but their arguments, so test/site_test.rb
 * checks them in plain Node.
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
  function submitArt(form, code, max, note) {
    var url = form + "&code=" + encodeURIComponent(code);
    return url.length <= max ? { url: url, filled: true } : { url: form + "&code=" + encodeURIComponent(note), filled: false };
  }

  var api = { encode: encode, decode: decode, key: key, fromHash: fromHash, postOnX: postOnX, submitArt: submitArt };
  g.AsobiCodeURL = api;
  if (typeof module !== "undefined" && module.exports) module.exports = api;
})(typeof self !== "undefined" ? self : this);
