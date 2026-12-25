/* asobi playground: the Ruby engine. Works in a Web Worker and, as a
 * fallback, on the page itself (file:// only).
 *
 * Needs, already loaded:
 *   - ruby.wasm's browser API (browser.umd.js of @ruby/wasm-wasi, which sets
 *     self["ruby-wasm-wasi"]) -- the one external resource of the site,
 *     from cdn.jsdelivr.net at a pinned version (see site/build.rb). Only
 *     the VM itself is used (DefaultRubyVM, vm.eval, call, toString): not
 *     the JS bridge.
 *   - asobi-ruby.js (sets self.ASOBI_RUBY: the library as one Ruby source).
 *
 * The js gem is never required and vm.wrap is never used: both run JS.eval
 * (Function(code)), and the site's Content-Security-Policy has no
 * 'unsafe-eval'. Strings reach Ruby as Ruby source instead (rubyString:
 * hex digits only between the quotes, so nothing in a sketch can end the
 * literal).
 *
 *   AsobiRubyEngine.boot(wasmUrl, patch, progress) -> Promise
 *       patch, if given: what to change in the file on its way in (RUBY_WASM in
 *       site/build.rb)
 *       progress(got), if given: the bytes that have come down so far (unpacked)
 *   AsobiRubyEngine.run(code, lang) -> JSON string of a Reel
 *
 * The same in two steps, so a motion can be seen at once. The sketch runs
 * only once, in start:
 *   AsobiRubyEngine.start(code, lang) -> { json, pending }
 *       json: the first Reel as a JSON string. pending: true when it is a
 *       motion's quick preview ("pending": true in the Reel) and finish has the rest.
 *   AsobiRubyEngine.finish() -> JSON string of the whole Reel, or null when
 *       nothing is waiting (start answered everything, or another run came since).
 *
 * finish in slices, so a newer run can stop it halfway:
 *   AsobiRubyEngine.step(seconds) -> about that many seconds of work, then
 *       { done: false } while the whole Reel is not ready yet,
 *       { done: true, json } at the end (json: null when nothing was waiting).
 *   AsobiRubyEngine.drop() -> forgets the half-made whole Reel.
 *
 * A song file the person chose on the page, by its name and id (see
 * Asobi::Web.offer_song in runner.rb; the file itself never reaches Ruby):
 *   AsobiRubyEngine.offerSong(name, id) -> true when Ruby took it
 * A picture file, for image "name": the same, with what readPhoto said of it
 * (Asobi::Web.offer_photo):
 *   AsobiRubyEngine.offerPhoto(name, photo) -> true when Ruby took it
 *
 * What makes that picture's copy, in a Ruby that runs no sketch (see
 * AsobiSketch.photos in sketch-engine.js, and Asobi::Web.read_photo):
 *   AsobiRubyEngine.readPhoto(name, bytes, lang)
 *       -> { id, kind, width, height, turn, size, bytes } (bytes: the copy, a
 *          Uint8Array), or { error: why image cannot take it }
 *
 * "Save SVG" of a still picture: the same code run again with the SVG
 * drawer (Asobi::Web.svg in runner.rb). It runs the sketch afresh, so a
 * motion waiting for finish is forgotten: ask only while nothing is built.
 *   AsobiRubyEngine.svg(code, lang) -> JSON string of the SVG Reel
 */
(function (g) {
  "use strict";
  var vm = null, memory = null, waiter = null, finisher = null, dropper = null;

  // A JS string as a Ruby expression for the same string:
  //   ["<hex of its UTF-8 bytes>"].pack("H*").force_encoding("UTF-8")
  function rubyString(text) {
    var bytes = new TextEncoder().encode(String(text)), hex = "";
    for (var i = 0; i < bytes.length; i++) hex += (bytes[i] < 16 ? "0" : "") + bytes[i].toString(16);
    return '["' + hex + '"].pack("H*").force_encoding("UTF-8")';
  }

  // The language as a plain literal: only "ja" or "en".
  function rubyLang(lang) { return lang === "ja" ? '"ja"' : '"en"'; }

  // Changes the bytes of patch ({ at, was, now }) in a file that comes in
  // pieces, wherever these begin and end. pass(piece) answers the pieces that
  // can go on: one with the place in it waits until all of the place is there.
  // rest(), when the file is over, answers what still waits. Only patch.was is
  // changed (in the piece itself). Anything else at the place is another file
  // than the one that was looked at: it stays as it is, and the console says so.
  function patcher(patch) {
    var was = bytesOf(patch.was), now = bytesOf(patch.now), end = patch.at + was.length;
    var got = 0, waiting = [], start = 0, done = false; // start: where the first of the waiting pieces begins
    function bytesOf(hex) { return hex.split(" ").map(function (b) { return parseInt(b, 16); }); }
    function unknown() {
      console.warn("asobi: this ruby.wasm is not the file RUBY_WASM in site/build.rb is about, so it is not changed. It may take 256 MB more memory.");
    }
    function change(piece, at) {
      if (was.every(function (b, i) { return piece[at + i] === b; })) piece.set(now, at);
      else unknown();
      return piece;
    }
    return {
      pass: function (piece) {
        if (!waiting.length) start = got;
        got += piece.length;
        if (done || got <= patch.at) return [piece];
        waiting.push(piece);
        if (got < end) return [];
        done = true;
        var all = piece, to = 0;
        if (waiting.length > 1) {
          all = new Uint8Array(got - start);
          waiting.forEach(function (p) { all.set(p, to); to += p.length; });
        }
        waiting = [];
        return [change(all, patch.at - start)];
      },
      rest: function () {
        if (!done) unknown();
        return waiting;
      }
    };
  }

  // The same answer, with the patch made in it and progress told how much has
  // come, as it comes in.
  function onItsWay(response, patch, progress) {
    if (!(patch || progress) || !response.ok || !response.body || typeof TransformStream !== "function") return response;
    var got = 0, patching = patch && patcher(patch);
    return new Response(response.body.pipeThrough(new TransformStream({
      transform: function (piece, out) {
        got += piece.length;
        if (progress) progress(got);
        (patching ? patching.pass(piece) : [piece]).forEach(function (p) { out.enqueue(p); });
      },
      flush: function (out) { if (patching) patching.rest().forEach(function (p) { out.enqueue(p); }); }
    })), { headers: { "Content-Type": response.headers.get("Content-Type") || "" } });
  }

  function boot(wasmUrl, patch, progress) {
    var api = g["ruby-wasm-wasi"];
    if (!api || !api.DefaultRubyVM) return Promise.reject(new Error("ruby.wasm API not loaded"));
    // For a browser that cannot compile it as it comes in, or not patch it then.
    function inOnePiece() {
      return fetch(wasmUrl).then(function (r) { return r.arrayBuffer(); }).then(function (b) {
        if (patch) { var patching = patcher(patch); patching.pass(new Uint8Array(b)); patching.rest(); } // (made in b itself)
        return WebAssembly.compile(b);
      });
    }
    var compiled = WebAssembly.compileStreaming && (!patch || typeof TransformStream === "function")
      ? WebAssembly.compileStreaming(fetch(wasmUrl).then(function (r) { return onItsWay(r, patch, progress); })).catch(inOnePiece)
      : inOnePiece();
    return compiled.then(function (module) {
      return api.DefaultRubyVM(module, { env: { ASOBI_LIVE: "0" }, consolePrint: false });
    }).then(function (made) {
      vm = made.vm;
      memory = made.instance.exports.memory;
      vm.eval(g.ASOBI_RUBY);
      waiter = vm.eval('-> { Asobi::Web.waiting? }');
      finisher = vm.eval('-> { Asobi::Web.finish }');
      dropper = vm.eval('-> { Asobi::Web.drop }');
    });
  }

  function ready() {
    if (!vm || !dropper) throw new Error("Ruby is not ready");
  }

  function run(code, lang) {
    ready();
    return vm.eval("Asobi::Web.run(" + rubyString(code) + ", " + rubyLang(lang) + ")").toString();
  }

  function start(code, lang) {
    ready();
    var json = vm.eval("Asobi::Web.start(" + rubyString(code) + ", " + rubyLang(lang) + ")").toString();
    return { json: json, pending: waiter.call("call").toString() === "true" };
  }

  function finish() {
    ready();
    var json = finisher.call("call").toString(); // Ruby's nil reads as ""
    return json === "" ? null : json;
  }

  function step(seconds) {
    ready();
    var n = Number(seconds);
    var json = vm.eval("Asobi::Web.finish_some(" + rubyString(String(isFinite(n) ? n : 0)) + ")").toString(); // Ruby's nil reads as ""
    if (json !== "") return { done: true, json: json };
    if (waiter.call("call").toString() === "true") return { done: false };
    return { done: true, json: null };
  }

  function drop() {
    ready();
    dropper.call("call");
  }

  function offerSong(name, id) {
    ready();
    return vm.eval("Asobi::Web.offer_song(" + rubyString(name) + ", " + rubyString(id) + ")").toString() === "true";
  }

  function offerPhoto(name, photo) {
    ready();
    return vm.eval("Asobi::Web.offer_photo(" + rubyString(name) + ", JSON.parse(" + rubyString(JSON.stringify(photo)) + "))").toString() === "true";
  }

  // The bytes go into Ruby's memory, and the copy's out of it, as they are:
  // megabytes as Ruby source take too long. (memory.buffer is another one each
  // time Ruby's memory has grown.)
  function readPhoto(name, bytes, lang) {
    ready();
    var at = Number(vm.eval("Asobi::Web.room(" + bytes.length + ")").toString());
    new Uint8Array(memory.buffer, at, bytes.length).set(bytes);
    var photo = JSON.parse(vm.eval("Asobi::Web.read_photo(" + rubyString(name) + ", " + bytes.length + ", " + rubyLang(lang) + ")").toString());
    if (photo.error) return photo;
    photo.bytes = new Uint8Array(memory.buffer, photo.at, photo.size).slice();
    delete photo.at;
    return photo;
  }

  function svg(code, lang) {
    ready();
    return vm.eval("Asobi::Web.svg(" + rubyString(code) + ", " + rubyLang(lang) + ")").toString();
  }

  g.AsobiRubyEngine = { boot: boot, run: run, start: start, finish: finish, step: step, drop: drop,
                        offerSong: offerSong, offerPhoto: offerPhoto, readPhoto: readPhoto, svg: svg };
  if (typeof module !== "undefined" && module.exports) module.exports = { rubyString: rubyString, rubyLang: rubyLang };
})(typeof self !== "undefined" ? self : this);
