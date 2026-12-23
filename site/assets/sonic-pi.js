/* The Sonic Pi page: three pads and a beat that stand in for Sonic Pi.
 *
 * A hit does here what the message does in the live view: it goes to the
 * picture's player as OSC (player.osc), and one of asobi's own drum sounds
 * plays. site.js mounts the player while the picture is on screen; with
 * reduced motion it mounts none, so this does on the first hit, which asks
 * for the movement.
 */
(function () {
  "use strict";
  var site = window.AsobiSite;
  var pic = document.querySelector(".sp-top .pic[data-reel]"), button = document.querySelector("[data-beat]");
  var pads = {}, asked = false;
  if (!site || !pic || !button) return;
  Array.prototype.forEach.call(document.querySelectorAll("[data-osc]"), function (el) { pads[el.getAttribute("data-osc")] = el; });

  function show(address) {
    if (pic._player) return pic._player.osc({ a: address });
    if (!site.still || asked) return;
    asked = true;
    site.loadReel(pic.getAttribute("data-reel"), function (reel) {
      var host = document.createElement("div");
      host.className = "pic-live";
      host.setAttribute("aria-hidden", "true");
      pic.appendChild(host);
      pic._player = site.mount(host);
      pic._player.update(reel);
      pic.classList.add("is-live");
      pic._player.osc({ a: address });
    }, function () { asked = false; });
  }

  // The sound starts with the first press (browsers ask for one). Without
  // Web Audio the picture still moves.
  var audio = null, out = null;
  function wake() {
    var AC = window.AudioContext || window.webkitAudioContext;
    if (!audio && AC) {
      audio = new AC();
      out = audio.createDynamicsCompressor();
      var volume = audio.createGain();
      volume.gain.value = 0.5;
      out.connect(volume); volume.connect(audio.destination);
    }
    if (audio && audio.state !== "running") audio.resume();
  }

  // One drum in +wait+ seconds: its sound on the audio clock, then the
  // picture and the pad's lamp when that sound comes out of the speaker.
  function hit(address, wait) {
    var late = 0;
    if (audio) {
      AsobiPlayer._internals.synth(audio, out, audio.currentTime + wait, { sound: address.slice(1) });
      late = audio.outputLatency || 0;
    }
    return setTimeout(function () {
      var pad = pads[address];
      show(address);
      pad.classList.remove("on");
      void pad.offsetWidth; // so the lamp's fade starts again
      pad.classList.add("on");
    }, (wait + late) * 1000);
  }

  Object.keys(pads).forEach(function (address) {
    var pressed = false; // a mouse plays when it goes down, a finger or a key with the click
    pads[address].addEventListener("pointerdown", function (e) {
      if (e.pointerType !== "mouse" || e.button !== 0) return;
      pressed = true; wake(); hit(address, 0);
    });
    pads[address].addEventListener("click", function () {
      if (!pressed) { wake(); hit(address, 0); }
      pressed = false;
    });
  });

  // The beat of the Sonic Pi code: 120 bpm, in half beats, two beats round.
  var HALF = 0.25, BEAT = [["/kick", "/hat"], ["/hat"], ["/kick", "/snare", "/hat"], ["/hat"]];
  var timer = 0, step = 0, next = 0, due = [], play = button.textContent;
  function now() { return audio ? audio.currentTime : performance.now() / 1000; }
  // Hits are set a little ahead of their time, so a slow moment is not heard.
  function ahead() {
    if (next < now()) next = now(); // the page slept, or the sound has only just started
    while (next < now() + 0.15) {
      BEAT[step % BEAT.length].forEach(function (address) { due.push(hit(address, next - now())); });
      due = due.slice(-12);
      step += 1; next += HALF;
    }
  }
  function set(on) {
    clearInterval(timer); timer = 0;
    due.forEach(clearTimeout); due = [];
    button.classList.toggle("playing", on);
    button.textContent = on ? button.getAttribute("data-stop") : play;
    if (!on) return;
    wake();
    step = 0; next = now() + 0.05;
    timer = setInterval(ahead, 40);
    ahead();
  }
  button.addEventListener("click", function () { set(!timer); });
  document.addEventListener("visibilitychange", function () { if (document.hidden && timer) set(false); });
  window.addEventListener("pagehide", function () { if (timer) set(false); });
})();
