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
  var player = null, onScreen = null;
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
    if (!player) {
      stage.hidden = false;
      // No buttons: a sketch's own sliders, keys, clicks and sound work.
      player = AsobiPlayer.mount(stage, { controls: false, knobs: true, keys: true, code: false,
                                         language: cfg.lang, song: AsobiSite.fileUrl, image: AsobiSite.fileUrl });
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
    if (player) { player.update({ error: message, code: code }); return; }
    errorBox.textContent = message;
    errorBox.hidden = false;
    done();
  }

  // An engine's answer (JSON): checked, then shown.
  function answer(json) {
    var value = null;
    try { value = JSON.parse(json); } catch (e) { value = null; }
    var reel = AsobiSketch.checked(value);
    if (!reel) fail(U.blocked);
    else if (reel.error) fail(String(reel.error));
    else show(reel);
  }

  function runRuby() {
    statusEl.textContent = U.loading_ruby;
    AsobiSketch.start(cfg, {
      lost: function () {}, // Ruby broke: the run says so below, and there is nothing else to run
      progress: function (part) { bar.style.transform = "scaleX(" + part + ")"; }
    }).then(function (engine) {
      bar.style.transform = "scaleX(1)";
      statusEl.textContent = U.running;
      return engine.run(code, cfg.lang, answer).then(function (json) { if (json !== null) answer(json); }, function (e) {
        if (e && e.timeout) fail(e.previewed ? U.too_slow_whole : U.too_slow);
        else if (e && e.crashed) fail(U.view_crashed);
        else fail(String((e && e.message) || e));
      });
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
