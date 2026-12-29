/* asobi site: runs a sketch in the browser, for the pages that do: the
 * playground (playground.js) and the page a shared link opens (view.js).
 * Ruby runs with ruby.wasm in a Web Worker (ruby-worker.js). Only on file://
 * (where a page cannot start a worker) does it run on the page itself: there
 * Ruby can reach the whole page, so a site on http/https never does that.
 *
 *   AsobiSketch.start(cfg, { lost, again, progress }) -> a promise of an engine
 *       cfg: the page's config (parts, rubyWasm, timeout,
 *       finishTimeout: see PageView#engine_config in site/build.rb).
 *       lost(): Ruby broke later on (see below); start again from there.
 *       again: true after such a crash: if that start fails too, stop there
 *       (no restart loop, no switching to the page).
 *       progress(part): how much of Ruby has come down so far, 0 to 1.
 *   AsobiSketch.photos(cfg) -> a promise of what reads picture files (below)
 *   AsobiSketch.load(cfg, name) -> a promise: this script of the site is here
 *   AsobiSketch.checked(value) -> the Reel as a page may use it, or null
 *   AsobiSketch.loadScreen(parts) -> a promise: screen.js has been asked for
 *       (window.AsobiScreen when it came)
 *   AsobiSketch.picture(reel) -> what AsobiPaint makes of a Canvas reel, to look
 *       into (what moves and reacts), not to draw
 *   AsobiSketch.photoUrl(src) -> where a Reel's photo is, as the players' image
 *       option says it: the site's own, until a page that takes files (files.js)
 *       puts its own function here
 *   AsobiSketch.settings(player, reel, back) -> how the picture on screen is
 *       set by hand (what a link keeps: see code-url.js), or null: all at its
 *       start
 *   AsobiSketch.setTo(player, box, reel, set, back): sets it so; box: where
 *       the player was mounted
 *       back(): the player's lead was used and can go back to its listener
 *       (a page with a stage window; never called when nothing had to be read)
 *   AsobiSketch.keepTime(player, other, back): the other player is at the same
 *       moment as this one, and stands still when this one does (P)
 */
(function () {
  "use strict";

  // A Reel as the page may use it, or null. A Canvas reel goes through
  // AsobiCheck (check.js): a fresh copy with only the fields it knows, or it
  // throws. Any other through AsobiSafeReel: only the SVG asobi writes, and
  // an error Reel only as its text. Without the checker nothing gets through.
  // An error Reel of a sketch that names a file nobody has given the page says
  // which: missing: { kind: "photo" or "song", name } (Asobi::Web.missing).
  function checked(value) {
    if (value && value.asobi === "canvas") {
      try { return window.AsobiCheck ? AsobiCheck.reel(value) : null; } catch (e) { return null; }
    }
    var reel = window.AsobiSafeReel ? AsobiSafeReel.reel(value) : null, m = reel && reel.error && value.missing;
    if (m && (m.kind === "photo" || m.kind === "song") && typeof m.name === "string" && m.name.length <= 255) {
      reel.missing = { kind: m.kind, name: m.name };
    }
    return reel;
  }

  // ---- the Ruby engine ------------------------------------------------------
  // Both engines (worker and page) answer  run(code, lang, onFirst):
  //   a promise of the whole Reel as a JSON string, or null when a newer run
  //   made this one out of date before its whole Reel was made.
  //   With onFirst, a motion comes in two steps: onFirst(json) gets a quick
  //   preview ("pending": true, one frame) as soon as the sketch has run.
  // and  svg(code, lang)  for "Save SVG": a promise of the same code drawn
  //   again as an SVG Reel (a JSON string). Not an edit: it waits for a
  //   whole Reel being made and never makes one out of date.
  // and  offer(file)  a file the person chose, for play "name" or image "name":
  //   { type: "song", name, id } or { type: "photo", name, photo } (files.js
  //   makes them). No answer: every run asked for after this can use it.
  // When Ruby itself breaks (a crash inside ruby.wasm), the engine cannot be
  // trusted again: the run it was working on fails with { crashed: true },
  // the other waiting runs with { restart: true }, and lost() is called once
  // so that a fresh engine can be started.

  function b64(text) { return btoa(text).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, ""); }

  function workerEngine(cfg, lost, progress) {
    return new Promise(function (resolve, reject) {
      var worker, settled = false, dead = false, runs = {}, nextId = 1, watchdog = 0;

      function waitingIds() {
        return Object.keys(runs).map(Number).sort(function (a, b) { return a - b; });
      }

      // Stop the worker for good. The oldest waiting run (the one it was
      // working on: it answers in order) fails with +why+, the rest restart.
      function stop(why) {
        clearTimeout(watchdog);
        dead = true;
        worker.terminate();
        waitingIds().forEach(function (id, i) { runs[id].rej(i === 0 ? why(runs[id]) : { restart: true }); });
        runs = {};
      }

      // Ruby broke inside the worker: throw the worker away.
      function crash(message) {
        if (dead) return;
        stop(function () { return { crashed: true, message: message }; });
        lost();
      }

      // If the worker stays silent for too long while something waits, it is
      // stuck (a loop that never ends?): stop it. While a whole Reel is made,
      // the worker says { working: true } between slices, so silence there
      // means one slice is stuck.
      function watch() {
        clearTimeout(watchdog);
        var ids = waitingIds();
        if (!ids.length) return;
        var allPreviewed = ids.every(function (id) { return runs[id].previewed; });
        watchdog = setTimeout(function () {
          stop(function (r) { return { timeout: true, previewed: r.previewed }; });
        }, allPreviewed ? cfg.finishTimeout : cfg.timeout);
      }

      var api = {
        run: function (code, lang, onFirst) {
          return new Promise(function (res, rej) {
            if (dead) { rej({ restart: true }); return; }
            var id = nextId++;
            runs[id] = { res: res, rej: rej, onFirst: onFirst, previewed: false };
            worker.postMessage(onFirst ? { id: id, code: code, lang: lang, preview: true } : { id: id, code: code, lang: lang });
            watch();
          });
        },
        offer: function (file) { if (!dead) worker.postMessage(file); }, // (it takes its messages in order)
        svg: function (code, lang) {
          return new Promise(function (res, rej) {
            if (dead) { rej({ restart: true }); return; }
            var id = nextId++;
            runs[id] = { res: res, rej: rej, onFirst: null, previewed: false };
            worker.postMessage({ type: "svg", id: id, code: code, lang: lang });
            watch();
          });
        },
        // (for photos, below)
        read: function (name, bytes, lang) {
          return new Promise(function (res, rej) {
            if (dead) { rej({ restart: true }); return; }
            var id = nextId++;
            runs[id] = { res: res, rej: rej, onFirst: null, previewed: false };
            worker.postMessage({ type: "read", id: id, name: name, bytes: bytes, lang: lang }, [bytes.buffer]);
            watch();
          });
        },
        stop: function () { if (!dead) stop(function () { return { restart: true }; }); }
      };
      try {
        var where = JSON.stringify({ api: cfg.rubyWasm.api, wasm: cfg.rubyWasm.wasm, patch: cfg.rubyWasm.patch, progress: !!progress });
        worker = new Worker(cfg.parts + "ruby-worker.js#" + b64(where));
      } catch (e) { reject(e); return; }
      worker.onmessage = function (e) {
        var m = e.data;
        if (!m || typeof m !== "object") return; // only the worker's own kind of message
        if (m.type === "loading") { if (progress) progress(Math.min(1, m.got / cfg.rubyWasm.bytes) || 0); return; }
        if (m.type === "ready") { settled = true; resolve(api); return; }
        if (m.type === "failed") { settled = true; worker.terminate(); reject(new Error(m.message)); return; }
        if (m.fatal) { crash(m.fatal); return; }
        var r = Object.prototype.hasOwnProperty.call(runs, m.id) ? runs[m.id] : null; // not "__proto__"
        if (!r) return;
        if (m.working) { watch(); return; } // still making the whole Reel
        if (m.pending) {
          r.previewed = true;
          if (r.onFirst) r.onFirst(m.json);
        } else {
          delete runs[m.id];
          r.res(m.skipped ? null : m.photo || m.json);
        }
        watch();
      };
      worker.onerror = function (e) {
        if (e && e.preventDefault) e.preventDefault();
        if (settled) { crash(String((e && e.message) || "worker error")); return; }
        settled = true;
        reject(new Error("worker"));
      };
    });
  }

  var added = {}; // each script is added to the page once, even when Ruby restarts
  function addScript(src) {
    if (added[src]) return added[src];
    return added[src] = new Promise(function (resolve, reject) {
      var s = document.createElement("script");
      s.src = src; s.async = false;
      s.onload = resolve;
      s.onerror = function () { delete added[src]; reject(new Error("could not load " + src)); };
      document.head.appendChild(s);
    });
  }

  // Fallback, on file:// only (see boot): the same engine on the page.
  // A motion's whole Reel is made in slices too, with a pause between them,
  // so the page keeps answering (and a newer run can stop the build).
  // After a crash it boots a fresh Ruby VM on the page.
  function pageEngine(cfg, lost) {
    var latest = 0;      // the number of the newest run asked for
    var building = null; // the run whose whole Reel is being made: { mine, res }
    var dead = false;
    var R;               // AsobiRubyEngine

    function stopBuilding() {
      if (!building) return;
      var b = building;
      building = null;
      b.res(null);
      R.drop();
    }

    function crash(rej, e) {
      building = null;
      dead = true;
      rej({ crashed: true, message: String((e && e.message) || e) });
      lost();
    }

    // ruby.wasm's browser API: the one external resource (pinned, cdn.jsdelivr.net).
    return addScript(cfg.rubyWasm.api)
      .then(function () { return addScript(cfg.parts + "asobi-ruby.js"); })
      .then(function () { return addScript(cfg.parts + "ruby-engine.js"); })
      .then(function () { R = window.AsobiRubyEngine; return R.boot(cfg.rubyWasm.wasm, cfg.rubyWasm.patch); })
      .then(function () {
        return {
          run: function (code, lang, onFirst) {
            var mine = ++latest;
            return new Promise(function (res, rej) {
              setTimeout(function () {
                if (dead) { rej({ restart: true }); return; }
                if (onFirst && mine !== latest) { res(null); return; } // a newer run is waiting
                try {
                  stopBuilding(); // anything newer ends the build of an older whole Reel
                  if (!onFirst) { res(R.run(code, lang)); return; }
                  var first = R.start(code, lang);
                  if (!first.pending) { res(first.json); return; }
                  onFirst(first.json);
                } catch (e) { crash(rej, e); return; }
                building = { mine: mine, res: res };
                // Give the page a moment to draw the preview (and to notice new
                // typing) before the long part.
                setTimeout(function slice() {
                  if (dead || !building || building.mine !== mine) return; // stopped (and answered) already
                  if (mine !== latest) { try { stopBuilding(); } catch (e) { crash(rej, e); } return; }
                  var done;
                  try { done = R.step(0.08); } catch (e) { crash(rej, e); return; }
                  if (!done.done) { setTimeout(slice, 0); return; }
                  building = null;
                  res(done.json);
                }, 50);
              }, 0);
            });
          },
          offer: function (file) {
            if (dead) return;
            try {
              if (file.type === "song") R.offerSong(file.name, file.id); else R.offerPhoto(file.name, file.photo);
            } catch (e) { /* not a run: if Ruby itself broke, the next run says so */ }
          },
          // (It would forget the motion whose whole Reel is being made: after that.)
          svg: function (code, lang) {
            return new Promise(function (res, rej) {
              setTimeout(function idle() {
                if (dead) { rej({ restart: true }); return; }
                if (building) { setTimeout(idle, 50); return; }
                try { res(R.svg(code, lang)); } catch (e) { crash(rej, e); }
              }, 0);
            });
          }
        };
      });
  }

  // What a page asks for later can be missing for a moment too, right after a
  // deploy (see again.js), when the page itself is fine: ask(n) is tried again
  // (n: 0, 1, 2) after a second, then after three. Not on file://: what is not
  // on the disk does not come.
  var WAITS = [1000, 3000];
  function patiently(ask, n) {
    n = n || 0;
    return ask(n).catch(function (e) {
      if (n >= WAITS.length || location.protocol === "file:") throw e;
      return new Promise(function (go) { setTimeout(go, WAITS[n]); }).then(function () { return patiently(ask, n + 1); });
    });
  }

  var onPage = false; // Ruby runs on the page (file:// only)
  function start(cfg, options) {
    if (onPage) return pageEngine(cfg, options.lost);
    function ask() { return workerEngine(cfg, options.lost, options.progress); }
    return (options.again ? ask() : patiently(ask)).catch(function (e) {
      // Ruby on the page could reach the whole page: only for file://.
      if (options.again || location.protocol !== "file:") throw e;
      onPage = true;
      return pageEngine(cfg, options.lost);
    });
  }

  // What reads the picture files a person chose, for image "name":
  //   read(name, bytes, lang) -> a promise of what readPhoto says (ruby-engine.js)
  //   stop()  when all are read
  // What a page shows and saves is only ever the copy that comes back, without
  // what the camera wrote down. So a Ruby of its own makes it, that never ran a
  // sketch: a sketch can change how Ruby works, and the one here may be a
  // stranger's, from a link. The Ruby that runs sketches never sees the file.
  // (On file:// there is only the one on the page.)
  function photos(cfg) {
    if (!onPage) return workerEngine(cfg, function () {});
    return Promise.resolve({
      read: function (name, bytes, lang) {
        return Promise.resolve().then(function () { return window.AsobiRubyEngine.readPhoto(name, bytes, lang); });
      },
      stop: function () {}
    });
  }

  // A script of the site that a page needs only at times.
  function load(cfg, name) { return patiently(function () { return addScript(cfg.parts + name); }); }

  // screen.js draws the screen effects (crt, glitch, ...). Only a Reel with
  // "screen" needs it, so the first one brings it in, once. The address is
  // whole: import() goes from this script's own.
  var screenJs = null;
  function loadScreen(parts) {
    if (!screenJs) {
      var url = new URL(parts + "screen.js", location.href).href;
      screenJs = patiently(function (n) {
        return import(n ? url + "?again=" + n : url); // some browsers keep an import that failed: another address asks afresh
      }).catch(function (e) {
        screenJs = null; // the next Reel with effects tries again
        if (window.console) console.error("asobi: screen.js", e);
      });
    }
    return screenJs;
  }

  // The painter keeps the photos of the last picture it made and reads only
  // others: one made to look into asks for them where the page's players do.
  function picture(reel) { return AsobiPaint.prepare(reel, window.AsobiSketch.photoUrl); }

  // ---- how a sketch is set: sliders, switches, pads ---------------------------
  // Read and set through what the player has for a stage window (lead and
  // follow: DESIGN.md section 16, 窓どうしのメッセージ) and its sliders' own
  // inputs, so player.js needs nothing for it. An SVG Reel has none of these.

  // The switches of a Reel, as [the react's number, its key (or MIDI name), or null (a pad)].
  var switchesOf = new WeakMap();
  function switches(reel) {
    var list = switchesOf.get(reel);
    if (!list) {
      list = [];
      try {
        picture(reel).reacts.forEach(function (r, i) {
          if (r.toggle && r.turn !== "value") list.push([i, r.turn === "click" ? null : r.key || r.midi]);
        });
      } catch (e) { list = []; } // (a Reel the player cannot draw either)
      switchesOf.set(reel, list);
    }
    return list;
  }

  // The player's clock, values and reacts now. lead() tells them at once; a
  // listener that throws is told nothing more. (It takes the place of the one
  // before, so back() puts that one back.)
  function told(player, back) {
    var got = {};
    player.lead(function (m) { got[m.type] = m; throw got; });
    if (back) back();
    return got;
  }

  // Where a Reel's slider of this name starts.
  function startOf(reel, name) {
    var values = reel.values || {};
    return (values.starts || [])[(values.sliders || []).indexOf(name)] || 0;
  }
  function thousandths(v) { return Math.round(v * 1000) / 1000; }

  function settings(player, reel, back) {
    if (!reel || reel.asobi !== "canvas") return null;
    var values = reel.values || {}, out = {}, on = {}, pad = 0;
    if (!values.sliders && !values.toggles && !switches(reel).length) return null;
    var now = told(player, back);
    if (!now.react) return null; // nothing is drawn
    (values.sliders || []).forEach(function (name) {
      var v = thousandths(now.values.sliders[name]);
      if (v !== thousandths(startOf(reel, name))) (out.s = out.s || Object.create(null))[name] = v;
    });
    var keys = (values.toggles || []).filter(function (k) { return (now.react.switches[k] || [])[0]; });
    if (keys.length) out.k = keys;
    // A play is [react, start, switched off at (null: not), on again after that round].
    now.react.plays.forEach(function (p) { on[p[0]] = p[2] === null || p[3]; });
    switches(reel).forEach(function (s) {
      if (s[1] !== null) return;
      if (on[s[0]]) (out.p = out.p || []).push(pad);
      pad++;
    });
    return out.s || out.k || out.p ? out : null;
  }

  // What set does not name goes to its start. A name the sketch does not have
  // does nothing. A switch that is on starts its motion now, without its sound.
  function setTo(player, box, reel, set, back) {
    if (!reel || reel.asobi !== "canvas") return;
    box.querySelectorAll(".asobi-knobs input").forEach(function (input) {
      var name = input.getAttribute("aria-label"), v = name in set.s ? set.s[name] : startOf(reel, name);
      if (+input.value === v) return;
      input.value = v;
      input.dispatchEvent(new Event("input"));
    });
    var keys = (reel.values || {}).toggles || [], list = switches(reel), pad = 0;
    if (!keys.length && !list.length) return;
    var now = told(player, back), clock = now.clock, react = now.react;
    if (!react || clock.paused !== null) return; // nothing is drawn, or P: nothing starts
    var c = (performance.timeOrigin + performance.now() - clock.origin) / 1000, mine = {};
    react.switches = {};
    keys.forEach(function (k) { if (set.k.indexOf(k) >= 0) react.switches[k] = [true, c, 1]; });
    list.forEach(function (s) { mine[s[0]] = s[1] === null ? set.p.indexOf(pad++) >= 0 : set.k.indexOf(s[1]) >= 0; });
    react.plays = react.plays.filter(function (p) { return !(p[0] in mine); });
    list.forEach(function (s) { if (mine[s[0]]) react.plays.push([s[0], c, null, false]); });
    // For a moment the player follows this page, as a stage window follows its lead.
    clock.hidden = false;
    clock.id = react.id = "link";
    player.follow(clock);
    player.follow(react);
    player.follow({ type: "bye", id: "link" });
  }

  // While the player stands still, the other one follows it (its clock, and the
  // sound it had then); else it follows for a moment and goes on from there.
  function keepTime(player, other, back) {
    var now = told(player, back);
    if (!now.clock) return;
    now.clock.hidden = false;
    [now.clock, now.sound].forEach(function (m) {
      if (m) { m.id = "beside"; other.follow(m); }
    });
    if (now.clock.paused === null) other.follow({ type: "bye", id: "beside" });
  }

  window.AsobiSketch = { start: start, photos: photos, load: load, checked: checked, loadScreen: loadScreen,
                         picture: picture, photoUrl: function (src) { return AsobiSite.fileUrl(src); },
                         settings: settings, setTo: setTo, keepTime: keepTime };
})();
