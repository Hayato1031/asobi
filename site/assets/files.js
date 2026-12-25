/* asobi site: a person's own files on the pages that run sketches, the
 * playground and the page a shared link opens: a song for play "..." and a
 * photo or a logo for image "...".
 *
 * A file never leaves the tab: nothing is uploaded or stored. The Ruby that
 * runs sketches is told only its name, its id and, for a picture, its size
 * (Asobi::Web.offer_song and offer_photo), and a Reel names it "user/<id>".
 * Only this page turns that into the file (a blob: URL), and only for a file it
 * was given: a link's code can write "user/<any id>", but then nothing plays
 * and nothing shows. The blob: URL never goes to Ruby, into the address or into
 * a Reel.
 *
 * A song plays from its file. A picture never shows from its file: the page
 * shows, saves and hands on only the copy asobi makes of it, without what the
 * camera wrote down, like the place (AsobiSketch.photos).
 *
 *   var files = AsobiFiles(cfg, tell)
 *       cfg: the page's config (PageView#engine_config in site/build.rb).
 *       tell(offer): something new that a sketch can use: for engine.offer.
 *   files.kindOf(file) -> "song", "photo", or null: no file for a sketch
 *   files.keep(list) -> a promise of what became of these files, in order:
 *       { name, kind, id }, or { name, error } (a sentence for the person).
 *       A new file takes the place of an old one with its name. The same file
 *       again is the same song, which goes on playing.
 *   files.offers() -> all of them, oldest first, for an engine that has just started
 *   files.rename(kept, name): offers it under this name, too
 *   files.has(kind, name) -> can a sketch use this name now?
 *   files.songUrl(src), files.photoUrl(src) -> where a Reel's song or picture is
 *       here, or null: the player's song and image options
 *   files.song(src), files.photo(src) -> { name, file, type } of one the person
 *       gave (a picture's file is its copy), or null
 *   files.songData(src), files.photoData(src) -> a promise of it as a data URI,
 *       for a saved page, or null when it is not here
 *   files.takeDrops(where, box, take): files dropped on where go to take(list);
 *       box has the class "dropping" meanwhile
 */
window.AsobiFiles = function (cfg, tell) {
  "use strict";
  var U = cfg.ui, MIB = 1024 * 1024;
  var kinds = { song: cfg.songKinds, photo: cfg.photoKinds }; // ending -> MIME type
  var kept = { song: Object.create(null), photo: Object.create(null) }; // id -> { name, file, type, url }
  var offered = [];

  // A UI text with each %s filled in, in order (a value is taken as it is).
  function fill(text) {
    var values = Array.prototype.slice.call(arguments, 1);
    return String(text).replace(/%s/g, function () { return values.length ? String(values.shift()) : "%s"; });
  }

  // The file's name as play and image take it: the last part only (no
  // folders), without line breaks or other control characters
  // (Asobi::Web.file_name? refuses them).
  function nameOf(file) {
    var name = String((file && file.name) || "").replace(/[\u0000-\u001f\u007f]/g, "");
    return name.split(/[\/\\]/).pop().trim();
  }

  // Like Ruby's File.extname: dots at the start are no ending.
  function ending(name) {
    var m = /^\.*[^.][\s\S]*(\.[^.]+)$/.exec(name);
    return m ? m[1].toLowerCase() : "";
  }
  function typeOf(kind, name) {
    var end = ending(name);
    return Object.prototype.hasOwnProperty.call(kinds[kind], end) ? kinds[kind][end] : null;
  }
  function kindOf(file) {
    var name = nameOf(file);
    if (!name || name.length > 255) return null;
    return typeOf("song", name) ? "song" : typeOf("photo", name) ? "photo" : null;
  }

  function same(a, b) { return a.type === b.type && a.name === b.name; }
  function offer(o) {
    offered = offered.filter(function (was) { return !same(was, o); });
    offered.push(o);
    tell(o);
  }

  function readBytes(blob) {
    if (typeof blob.arrayBuffer === "function") {
      return blob.arrayBuffer().then(function (b) { return new Uint8Array(b); });
    }
    return new Promise(function (resolve, reject) {
      var reader = new FileReader();
      reader.onload = function () { resolve(new Uint8Array(reader.result)); };
      reader.onerror = function () { reject(reader.error || new Error("could not read the file")); };
      reader.readAsArrayBuffer(blob);
    });
  }

  function put(kind, id, name, file, type) {
    if (!kept[kind][id]) kept[kind][id] = { name: name, file: file, type: type, url: URL.createObjectURL(file) };
    return { name: name, kind: kind, id: id };
  }

  // (A blob: URL of the File itself: the bytes stay in the file, not in
  // memory, so it lasts the tab and the code can switch back.)
  function keepSong(name, file) {
    return songId(file).then(function (id) {
      var song = put("song", id, name, file, typeOf("song", name));
      offer({ type: "song", name: name, id: id });
      return song;
    });
  }

  function keepPhoto(name, file, reader) {
    if (file.size > cfg.photoLimit) {
      return Promise.resolve({ name: name, error: fill(U.photo_too_big, name, (file.size / MIB).toFixed(1)) });
    }
    return Promise.all([readBytes(file), reader()]).then(function (both) {
      return both[1].read(name, both[0], cfg.lang);
    }).then(function (photo) {
      if (photo.error) return { name: name, error: photo.error };
      var type = kinds.photo["." + photo.kind], copy = new Blob([photo.bytes], { type: type });
      delete photo.bytes;
      offer({ type: "photo", name: name, photo: photo });
      return put("photo", photo.id, name, copy, type);
    });
  }

  // One after the other: a photo can be 10 MB.
  function keep(list) {
    var started = null, out = [];
    function reader() { return started = started || AsobiSketch.photos(cfg); }
    return Array.prototype.reduce.call(list, function (before, file) {
      return before.then(function () {
        var name = nameOf(file), kind = kindOf(file);
        if (!kind) return { name: name, error: fill(U.file_kind, name || "?") };
        return kind === "song" ? keepSong(name, file) : keepPhoto(name, file, reader);
      }).catch(function (e) {
        if (window.console) console.error("asobi:", e);
        return { name: nameOf(file), error: fill(U.file_unread, nameOf(file)) };
      }).then(function (one) { out.push(one); });
    }, Promise.resolve()).then(function () {
      if (started) started.then(function (r) { r.stop(); }, function () {});
      return out;
    });
  }

  function rename(one, name) {
    var o = offered.filter(function (was) { return was.type === one.kind && was.name === one.name; })[0];
    if (o) offer(Object.assign({}, o, { name: name }));
  }

  function has(kind, name) {
    return (kind === "photo" && cfg.photos.indexOf(name) >= 0) || offered.some(function (o) { return o.type === kind && o.name === name; });
  }

  // ---- where they are ----
  // A checked Reel names a file in one of two ways (check.js and AsobiSafeReel
  // let no other through, and it keeps the src it was checked with):
  //   "assets/<name>": the site's own, from this page's assets folder (/ja/ too)
  //   "user/<id>":     one the person gave
  var ASSET = /^assets\/[A-Za-z0-9_-][A-Za-z0-9._-]{0,254}$/;
  var USER = /^user\/([0-9a-f]{12})$/;
  function given(kind, src) {
    var user = typeof src === "string" ? USER.exec(src) : null;
    return (user && kept[kind][user[1]]) || null;
  }
  function url(kind, src) {
    if (typeof src === "string" && ASSET.test(src)) return cfg.assets + src.slice(7);
    var one = given(kind, src);
    return one && one.url;
  }

  // A file the person gave is read whole only here, when a page is saved. The
  // type is the one asobi gives its kind (check.js knows no other).
  var fetched = {};
  function data(kind, src) {
    var one = given(kind, src), from = url(kind, src), type = typeOf(kind, String(src));
    if (one) return dataUri(one.file, one.type);
    if (!from || !type) return Promise.resolve(null);
    return fetched[from] = fetched[from] || fetch(from).then(function (r) {
      if (!r.ok) throw new Error(from + ": " + r.status);
      return r.arrayBuffer();
    }).then(function (buf) {
      var bytes = new Uint8Array(buf), bin = "";
      for (var i = 0; i < bytes.length; i += 0x8000) bin += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
      return "data:" + type + ";base64," + btoa(bin);
    }).catch(function (e) { delete fetched[from]; throw e; });
  }
  function dataUri(file, type) {
    return new Promise(function (resolve, reject) {
      var reader = new FileReader();
      reader.onload = function () {
        var text = String(reader.result), comma = text.indexOf(",");
        resolve("data:" + type + ";base64," + (comma < 0 ? "" : text.slice(comma + 1)));
      };
      reader.onerror = function () { reject(reader.error || new Error("could not read the file")); };
      reader.readAsDataURL(file);
    });
  }

  // ---- dropping ----
  // Only a drag that carries files is taken: dragging selected text works as usual.
  function takeDrops(where, box, take) {
    var depth = 0; // dragenter and dragleave come for every element inside
    function on(type, fn) {
      where.addEventListener(type, function (e) {
        var types = e.dataTransfer && e.dataTransfer.types;
        if (!types || Array.prototype.indexOf.call(types, "Files") === -1) return;
        fn(e);
        box.classList.toggle("dropping", depth > 0);
      });
    }
    on("dragenter", function (e) { e.preventDefault(); depth++; });
    on("dragover", function (e) { e.preventDefault(); e.dataTransfer.dropEffect = "copy"; }); // or the browser would open the file instead
    on("dragleave", function () { depth = Math.max(0, depth - 1); });
    on("drop", function (e) { e.preventDefault(); depth = 0; take(e.dataTransfer.files); });
  }

  // ---- the id of a song ----
  // The first 12 hex digits of the SHA-256 of its size (as decimal digits), its
  // first MiB and its last MiB (the whole file up to 2 MiB). The same file
  // always gets the same id, so the song goes on while the code changes, and an
  // hour-long file is not read whole just to name it. (A picture's id is made
  // by Ruby, of the whole file.)
  function songId(file) {
    var size = file.size;
    var pieces = size <= 2 * MIB ? [file] : [file.slice(0, MIB), file.slice(size - MIB, size)];
    return Promise.all(pieces.map(readBytes)).then(function (chunks) {
      var digits = String(size), total = digits.length, at = 0, i;
      chunks.forEach(function (c) { total += c.length; });
      var bytes = new Uint8Array(total);
      for (i = 0; i < digits.length; i++) bytes[at++] = digits.charCodeAt(i);
      chunks.forEach(function (c) { bytes.set(c, at); at += c.length; });
      return sha256(bytes);
    }).then(function (hex) { return hex.slice(0, 12); });
  }

  function hexOf(bytes) {
    var out = "";
    for (var i = 0; i < bytes.length; i++) out += (bytes[i] < 16 ? "0" : "") + bytes[i].toString(16);
    return out;
  }

  // SHA-256 as hex. The browser's own (crypto.subtle) where there is one;
  // a page that is not a secure context (http:// on a home network, say)
  // has none, so the same SHA-256 is written out below: both give the same
  // id for the same bytes.
  function sha256(bytes) {
    var subtle = window.crypto && window.crypto.subtle;
    if (!subtle || typeof subtle.digest !== "function") return Promise.resolve(sha256Js(bytes));
    return Promise.resolve().then(function () { return subtle.digest("SHA-256", bytes); }).then(
      function (buf) { return hexOf(new Uint8Array(buf)); },
      function () { return sha256Js(bytes); }
    );
  }

  // SHA-256 (FIPS 180-4) of a Uint8Array, as hex.
  var SHA_K = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
  ];
  function sha256Js(data) {
    var h = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19];
    var n = data.length, end = Math.ceil((n + 9) / 64) * 64, p = new Uint8Array(end), w = new Int32Array(64);
    var hi = Math.floor(n / 0x20000000), lo = (n * 8) >>> 0, i, t, j;
    p.set(data);
    p[n] = 0x80;
    for (i = 0; i < 4; i++) {                // the length in bits, big-endian, in the last 8 bytes
      p[end - 1 - i] = (lo >>> (8 * i)) & 255;
      p[end - 5 - i] = (hi >>> (8 * i)) & 255;
    }
    for (var off = 0; off < end; off += 64) {
      for (t = 0; t < 16; t++) {
        j = off + 4 * t;
        w[t] = (p[j] << 24) | (p[j + 1] << 16) | (p[j + 2] << 8) | p[j + 3];
      }
      for (t = 16; t < 64; t++) {
        var x = w[t - 15], y = w[t - 2];
        w[t] = (((x >>> 7) | (x << 25)) ^ ((x >>> 18) | (x << 14)) ^ (x >>> 3)) +
               (((y >>> 17) | (y << 15)) ^ ((y >>> 19) | (y << 13)) ^ (y >>> 10)) + w[t - 16] + w[t - 7] | 0;
      }
      var a = h[0], b = h[1], c = h[2], d = h[3], e = h[4], f = h[5], g = h[6], k = h[7];
      for (t = 0; t < 64; t++) {
        var t1 = k + (((e >>> 6) | (e << 26)) ^ ((e >>> 11) | (e << 21)) ^ ((e >>> 25) | (e << 7))) +
                 ((e & f) ^ (~e & g)) + SHA_K[t] + w[t] | 0;
        var t2 = (((a >>> 2) | (a << 30)) ^ ((a >>> 13) | (a << 19)) ^ ((a >>> 22) | (a << 10))) +
                 ((a & b) ^ (a & c) ^ (b & c)) | 0;
        k = g; g = f; f = e; e = d + t1 | 0; d = c; c = b; b = a; a = t1 + t2 | 0;
      }
      h[0] = h[0] + a | 0; h[1] = h[1] + b | 0; h[2] = h[2] + c | 0; h[3] = h[3] + d | 0;
      h[4] = h[4] + e | 0; h[5] = h[5] + f | 0; h[6] = h[6] + g | 0; h[7] = h[7] + k | 0;
    }
    var out = "";
    for (i = 0; i < 8; i++) out += ("0000000" + (h[i] >>> 0).toString(16)).slice(-8);
    return out;
  }

  return {
    kindOf: kindOf, keep: keep, offers: function () { return offered.slice(); }, rename: rename, has: has,
    songUrl: function (src) { return url("song", src); }, photoUrl: function (src) { return url("photo", src); },
    song: function (src) { return given("song", src); }, photo: function (src) { return given("photo", src); },
    songData: function (src) { return data("song", src); }, photoData: function (src) { return data("photo", src); },
    takeDrops: takeDrops, fill: fill
  };
};
