/* asobi: the page a shared link opens (view#code=<base64url>). It only shows
 * the sketch: the code while Ruby comes down, then the picture over the whole
 * window, set as the link says (its sliders and switches), and Remix, which
 * opens the same code in the playground, set as it is here by then. The link
 * stays as it was made: nothing here writes to the address.
 *
 * Anyone can write the code in a link, so a Reel is checked exactly as the
 * playground does (sketch-engine.js) before the player sees it. A sketch that
 * is one of the site's own examples was drawn when the site was built: its
 * picture shows at once and Ruby is never loaded.
 *
 * A link carries only the code. A sketch that names a photo or a song of the
 * person who made it stops with a message that says so, and this page takes one
 * in its place (see "a file that is not here" below).
 */
(function () {
  "use strict";
  // The count of steps (steps.js). Without it, the page works the same.
  var Steps = window.AsobiSteps || { took: function () {}, shared: function () {}, hands: function () {}, over: function () {} };
  var cfg = JSON.parse(document.getElementById("view-config").textContent);
  var U = cfg.ui;
  var code = AsobiCodeURL.fromHash(location.hash);
  // Nothing to show (no sketch in the link, or one that cannot be read).
  if (code === null) { location.replace(cfg.playground); return; }

  var waitBox = document.getElementById("view-wait");
  var errorBox = document.getElementById("view-error");
  var stage = document.getElementById("stage");
  var statusEl = document.getElementById("status");
  var bar = document.getElementById("view-bar");
  var remix = document.getElementById("remix");
  var choose = document.getElementById("choose");
  var fileInput = document.getElementById("file");
  var engine = null, player = null, onScreen = null;
  var set = AsobiCodeURL.settings(location.hash); // until the whole picture has it

  document.getElementById("view-code").innerHTML = AsobiTint(code, cfg.words);
  // All of the link as it came, but for what a hand has set here since.
  function carry() {
    remix.hash = onScreen && !set ? AsobiCodeURL.withSettings(location.hash, AsobiSketch.settings(player, onScreen)) : location.hash;
  }
  carry();
  // (pointerdown: for a new tab, or the link copied from its menu, too)
  remix.addEventListener("pointerdown", carry);
  remix.addEventListener("click", carry);
  // Another link opened in this same tab.
  window.addEventListener("hashchange", function () { Steps.over(); location.reload(); });

  function done() {
    bar.hidden = true;
    remix.hidden = false;
    statusEl.textContent = "";
  }

  function show(reel) {
    stage.hidden = false;
    if (!player) {
      // No buttons: a sketch's own sliders, keys, clicks and sound work.
      player = AsobiPlayer.mount(stage, {
        controls: false, knobs: true, keys: true, code: false, language: cfg.lang,
        song: function (src) { return files ? files.songUrl(src) : AsobiSite.fileUrl(src); },
        image: function (src) { return AsobiSketch.photoUrl(src); }
      });
      Steps.hands(stage, function () { return AsobiSketch.settings(player, onScreen); });
      Steps.took("view");
    }
    onScreen = reel;
    player.update(reel);
    if (set) AsobiSketch.setTo(player, stage, reel, set);
    if (!reel.pending) set = null; // (a motion's first look: the whole one comes)
    waitBox.hidden = true;
    if (reel.screen && !window.AsobiScreen) {
      // Drawn without its effects until screen.js is here, then once more with them.
      AsobiSketch.loadScreen(cfg.parts).then(function () { if (window.AsobiScreen && onScreen === reel) player.update(reel); });
    }
    done();
  }

  // Over the picture when there is one (a motion whose preview came), else under the code.
  function fail(message) {
    if (!stage.hidden) player.update({ error: message, code: code });
    else {
      errorBox.textContent = message;
      errorBox.hidden = false;
    }
    done();
  }

  // An engine's answer (JSON): checked, then shown.
  function answer(json) {
    var value = null;
    try { value = JSON.parse(json); } catch (e) { value = null; }
    var reel = AsobiSketch.checked(value);
    if (!reel) fail(U.blocked);
    else if (reel.missing) want(reel.missing, reel.error);
    else if (reel.error) fail(reel.error);
    else show(reel);
  }

  function run() {
    statusEl.textContent = U.running;
    return engine.run(code, cfg.lang, answer).then(function (json) { if (json !== null) answer(json); }, function (e) {
      if (e && e.timeout) fail(e.previewed ? U.too_slow_whole : U.too_slow);
      else if (e && (e.crashed || e.restart)) fail(U.view_crashed);
      else fail(String((e && e.message) || e));
    });
  }

  // ---- a file that is not here ------------------------------------------------
  // The sketch names a photo or a song nobody has given this page. The code
  // comes back with the message, and with a button to choose a file (on a phone
  // nothing can be dropped). Any file of that kind will do: it is offered under
  // the name in the code, which stays as the link has it. A file given too soon
  // waits for the next name that is not here; one dropped over the picture
  // takes the place of the last.
  var files = null;             // files.js, from the first such name on
  var wanted = null, says = ""; // the { kind, name } the sketch stopped at, and its message
  var asked = {};               // the last name of each kind it stopped at: { photo: "cat.jpg" }
  var waiting = [];             // what files.keep said of files with no place yet, the newest first

  function want(missing, message) {
    wanted = missing;
    says = message;
    asked[missing.kind] = missing.name;
    stage.hidden = true;
    waitBox.hidden = false;
    if (files) { give(); return; }
    AsobiSketch.load(cfg, "files.js").then(function () {
      files = AsobiFiles(cfg, function (offer) { engine.offer(offer); });
      AsobiSketch.photoUrl = files.photoUrl;
      files.takeDrops(document, document.body, take);
      choose.addEventListener("click", function () { fileInput.click(); });
      fileInput.addEventListener("change", function () {
        take(fileInput.files);
        fileInput.value = ""; // so choosing the same file again is a change too
      });
      give();
    }, function () { fail(message); });
  }

  // The wanted file from those waiting, or the message (or what is wrong with one that came).
  function give(wrong) {
    var able = waiting.filter(function (f) { return f.kind === wanted.kind; });
    var file = able.filter(function (f) { return f.name === wanted.name; })[0] || able[0];
    if (!file) { choose.hidden = false; fail(wrong || says); return; }
    waiting.splice(waiting.indexOf(file), 1);
    files.rename(file, wanted.name);
    wanted = null;
    run();
  }

  function take(list) {
    if (!list.length) return;
    errorBox.hidden = choose.hidden = true;
    bar.hidden = false;
    files.keep(Array.prototype.slice.call(list)).then(function (all) {
      var able = all.filter(function (f) { return !f.error; }), wrong = all.filter(function (f) { return f.error; })[0];
      if (wanted) {
        waiting = able.concat(waiting);
        give(wrong && wrong.error);
      } else if (able.length) {
        able.reverse().forEach(function (f) { if (asked[f.kind]) files.rename(f, asked[f.kind]); });
        run();
      } else { // over the picture, for a while
        fail(wrong.error);
        setTimeout(function () { if (!wanted) player.update(onScreen); }, 15000);
      }
    });
  }

  function runRuby() {
    statusEl.textContent = U.loading_ruby;
    AsobiSketch.start(cfg, {
      lost: function () {}, // Ruby broke: the run says so below, and there is nothing else to run
      progress: function (part) { bar.style.transform = "scaleX(" + part + ")"; }
    }).then(function (e) {
      engine = e;
      bar.style.transform = "scaleX(1)";
      return run();
    }, function (e) {
      fail(U.ruby_failed);
      if (window.console) console.error("asobi view:", e);
    });
  }

  AsobiSite.loadReel(AsobiCodeURL.key(code), function (value) {
    var reel = AsobiSketch.checked(value);
    if (reel && !reel.error) show(reel); else runRuby();
  }, runRuby);
})();
