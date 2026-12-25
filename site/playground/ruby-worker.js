/* asobi playground: runs Ruby off the page, so typing never freezes.
 * Started as  new Worker("assets/<version>/ruby-worker.js#<base64url of JSON {api, wasm, patch, progress}>").
 * The site's own two scripts come from the same folder, so they are from the same build.
 *
 * Messages in:  { id, code, lang }                 one step: answers the whole Reel
 *               { id, code, lang, preview: true }  two steps: a motion's preview first
 *               { type: "song", name, id }         a song file chosen on the page, for
 *                                                  play "name" (no answer). Taken in the
 *                                                  order it came, so a run sent after it
 *                                                  can play it; it does not stop a build.
 *               { type: "photo", name, photo }     a picture file, for image "name": the same
 *               { type: "read", id, name, bytes, lang }
 *                                                  the copy of a picture file, answered
 *                                                  { id, photo } (AsobiRubyEngine.readPhoto).
 *                                                  Only to a worker that runs no sketch: see
 *                                                  AsobiSketch.photos in sketch-engine.js.
 *               { type: "svg", id, code, lang }    "Save SVG": the same code drawn again
 *                                                  as an SVG Reel, answered { id, json }.
 *                                                  Not a newer edit: it never stops a
 *                                                  build, and waits for one to end (it runs
 *                                                  the sketch afresh, which would forget the
 *                                                  motion being built).
 * Messages out: { type: "ready" } | { type: "failed", message }
 *               { type: "loading", got }     only with progress: true: the bytes of Ruby
 *                                            that have come down (ten times a second at most)
 *               { id, json }                 the whole Reel (the last answer for this id)
 *               { id, json, pending: true }  a motion's quick preview; { id, json } follows
 *               { id, working: true }        the whole Reel is still being made (sent
 *                                            between slices, many times a second)
 *               { id, skipped: true }        a newer request came first, so this one's
 *                                            (rest of the) work was not done
 *               { id, fatal }                the engine itself failed: do not trust it again
 * ids must grow: the newest request is the one with the largest id (an svg
 * request takes its id from the same count, but is never the newest edit).
 *
 * A sketch can be anybody's (a shared link), and Ruby can reach whatever this
 * worker can: its js library hands out the global object as it is (JS.global,
 * with no eval in it, so the page's policy does not stop that). See shut.
 */
(function () {
  "use strict";
  // Before the first sketch, everything goes from here that neither Ruby nor this
  // file uses any more: the channel on which the playground gives its stage window
  // the code and the photos in it (it would have answered a link opened in another
  // tab too), the network, the site's storage, more workers. By name is what stays,
  // so what browsers add one day goes as well. All a sketch has left is to answer
  // its own page, which checks every Reel. (_headers says it once more, about the
  // network: worker_policy in site/build.rb.)
  var STAYS = ("globalThis Object Function Array Number Boolean String Symbol BigInt Date Promise RegExp Math JSON Intl Reflect Proxy " +
    "Error AggregateError EvalError RangeError ReferenceError SyntaxError TypeError URIError SuppressedError " +
    "Map Set WeakMap WeakSet WeakRef FinalizationRegistry Iterator DisposableStack AsyncDisposableStack Temporal " +
    "ArrayBuffer SharedArrayBuffer Atomics DataView Int8Array Uint8Array Uint8ClampedArray Int16Array Uint16Array " +
    "Int32Array Uint32Array Float16Array Float32Array Float64Array BigInt64Array BigUint64Array " +
    "parseInt parseFloat isNaN isFinite encodeURI encodeURIComponent decodeURI decodeURIComponent escape unescape eval " +
    "WebAssembly TextEncoder TextDecoder crypto performance console self postMessage onmessage AsobiRubyEngine").split(" ");
  function shut() {
    for (var o = self; o && o !== Object.prototype; o = Object.getPrototypeOf(o)) {
      Object.getOwnPropertyNames(o).forEach(function (name) { if (STAYS.indexOf(name) < 0) Reflect.deleteProperty(o, name); });
    }
  }

  var config = JSON.parse(atob(self.location.hash.slice(1).replace(/-/g, "+").replace(/_/g, "/")));
  var ready;
  try {
    // ruby.wasm's browser API from the jsDelivr CDN (pinned version; the only external resource).
    importScripts(config.api, "asobi-ruby.js", "ruby-engine.js");
    var told = 0;
    ready = self.AsobiRubyEngine.boot(config.wasm, config.patch, config.progress === true && function (got) {
      var now = Date.now();
      if (now - told < 100) return;
      told = now;
      self.postMessage({ type: "loading", got: got });
    });
  } catch (e) {
    ready = Promise.reject(e);
  }
  ready = ready.then(shut);
  ready.then(
    function () { self.postMessage({ type: "ready" }); },
    function (e) { self.postMessage({ type: "failed", message: String(e && e.message || e) }); }
  );

  var newest = 0; // the id of the newest request that has arrived

  // Run fn after any messages that are already waiting have been received:
  // a message through a MessageChannel queues behind them.
  var later = [];
  var channel = new MessageChannel();
  channel.port1.onmessage = function () { later.shift()(); };
  function afterWaitingMessages(fn) {
    later.push(fn);
    channel.port2.postMessage(0);
  }

  function fatal(id, e) {
    self.postMessage({ id: id, fatal: String(e && e.message || e) });
  }

  function oneStep(msg) {
    try {
      self.postMessage({ id: msg.id, json: self.AsobiRubyEngine.run(msg.code, msg.lang) });
    } catch (e) { fatal(msg.id, e); }
  }

  // A motion's whole Reel is made in slices of about this many seconds. Between
  // slices, waiting messages come in, so a newer request can stop the build.
  var SLICE_SECONDS = 0.08;
  var building = 0; // the id whose whole Reel is being made, or 0

  // A newer request has come: give up the whole Reel being made.
  function stopBuilding() {
    if (!building) return;
    var id = building;
    building = 0;
    try {
      self.AsobiRubyEngine.drop();
      self.postMessage({ id: id, skipped: true });
    } catch (e) { fatal(id, e); return; }
    svgsAfterBuild();
  }

  // "Save SVG" requests that came while a whole Reel was being made: they waited
  // for it (answered or stopped), and are answered now, in the order they came.
  var svgs = [];

  function svg(msg) {
    try {
      self.postMessage({ id: msg.id, json: self.AsobiRubyEngine.svg(msg.code, msg.lang) });
    } catch (e) { fatal(msg.id, e); }
  }

  function svgsAfterBuild() {
    while (!building && svgs.length) svg(svgs.shift());
  }

  function twoSteps(msg) {
    if (msg.id < newest) { self.postMessage({ id: msg.id, skipped: true }); return; } // already out of date
    var first;
    try { first = self.AsobiRubyEngine.start(msg.code, msg.lang); } catch (e) { fatal(msg.id, e); return; }
    if (!first.pending) { self.postMessage({ id: msg.id, json: first.json }); return; }

    self.postMessage({ id: msg.id, json: first.json, pending: true });
    building = msg.id;
    afterWaitingMessages(function slice() {
      if (building !== msg.id) return;                // stopped (and answered) already
      if (msg.id < newest) { stopBuilding(); return; } // a newer edit arrived: this Reel would be stale
      var done;
      try { done = self.AsobiRubyEngine.step(SLICE_SECONDS); } catch (e) { building = 0; fatal(msg.id, e); return; }
      if (!done.done) {
        self.postMessage({ id: msg.id, working: true });
        afterWaitingMessages(slice);
        return;
      }
      building = 0;
      self.postMessage(done.json === null ? { id: msg.id, skipped: true } : { id: msg.id, json: done.json });
      svgsAfterBuild();
    });
  }

  function offer(msg) {
    try {
      if (msg.type === "song") self.AsobiRubyEngine.offerSong(msg.name, msg.id);
      else self.AsobiRubyEngine.offerPhoto(msg.name, msg.photo);
    } catch (e) { /* not a run: if Ruby itself broke, the next run says so */ }
  }

  function read(msg) {
    try {
      var photo = self.AsobiRubyEngine.readPhoto(msg.name, msg.bytes, msg.lang);
      self.postMessage({ id: msg.id, photo: photo }, photo.bytes ? [photo.bytes.buffer] : []);
    } catch (e) { fatal(msg.id, e); }
  }

  self.onmessage = function (event) {
    var msg = event.data;
    if (msg && (msg.type === "song" || msg.type === "photo")) { ready.then(function () { offer(msg); }, function () {}); return; }
    if (msg && msg.type === "read") { ready.then(function () { read(msg); }, function () {}); return; }
    if (msg && msg.type === "svg") { ready.then(function () { building ? svgs.push(msg) : svg(msg); }, function () {}); return; }
    if (msg.id > newest) newest = msg.id;
    ready.then(function () {
      stopBuilding(); // anything newer ends the build of an older whole Reel
      msg.preview ? twoSteps(msg) : oneStep(msg);
    }, function () {});
  };
})();
