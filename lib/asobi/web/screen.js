/* asobi screen: the screen effects of a Canvas reel (DESIGN.md section 16,
 * "画面効果(D3)" and "④ の細部"), with one WebGL context for the whole page.
 *
 *   var target = AsobiScreen.target();  // null without WebGL (AsobiScreen.ok)
 *   target.draw(source, out, levels, t, step, frame); // false: draw the source as is
 *   target.reset();  // forget the feedback (a new reel, a jump in the clock)
 *   target.free();   // give its textures back
 *
 * source: a canvas with the picture as painted. out: the 2D context of the canvas
 * to fill (drawn to its size: smoothed when it is bigger than the source).
 * levels: { feedback, pixelated, glitch, chromatic, crt }, each 0..1 (missing: 0),
 * always applied in that order. t: the reel's clock (s). step: glitch's pattern
 * number (floor(t * 12), or the latest beat's time * 12, floored).
 * frame (optional): { under: the reel's background [r, g, b, a] (laid under the
 * picture, so the effects cover the whole canvas), side: the picture's shorter
 * side in pixels (lengths are for 1080; default: the canvas's shorter side) }.
 * All levels 0: out gets the source as it is, with no WebGL work.
 * AsobiScreen.calm (prefers-reduced-motion): glitch at a quarter, its pattern
 * changing at most twice a second; crt without its moving band. Each target
 * keeps its own feedback.
 *
 * For asobi's player (player.js), a canvas's screen (one for its canvas, one
 * for a recording), which paints the picture itself:
 *
 *   var screen = AsobiScreen.player(value, beats, lang, say);
 *   screen.paint(out, w, h, picture, options, reel, due, running);
 *   screen.free();
 *
 * value(head, t): a value head's 0..1 at t (the player's own); beats: { mic, music },
 * each sound's latest beat (s on the clock). paint draws AsobiPaint's picture at
 * options.t on out (w by h) through reel.screen: when due, when a strength changed
 * and, when running (not paused), while glitch, feedback or crt (its band; not
 * calm) is on. The effects work on at most MAX pixels (1920 x 1080's): a bigger
 * canvas gets the picture painted smaller, and the result drawn up over it. A new
 * reel or a jump in the clock (back over 0.25 s, or a second on) forgets the feedback. Without
 * WebGL (or lost) it draws the picture as it is, and once calls say with a notice
 * in lang ("en", "ja").
 */
(function (g) {
"use strict";

var SEED = 7, gl = null, cv, tried = false, ready = false, gen = 0, P, quad, motion, pat = { n: NaN };
var NAMES = ["feedback", "pixelated", "glitch", "chromatic", "crt"];

// ---- shaders: fixed text; the reel gives only numbers (uniforms)

var VERT = "attribute vec2 a;uniform float Y;varying vec2 v;" +
  "void main(){v=a*.5+.5;v.y=mix(v.y,1.-v.y,Y);gl_Position=vec4(a,0.,1.);}";
// v: where the pixel is (0..1, y down: textures keep the canvas's top row first;
// Y = 1 for the last pass, into the drawing buffer). A: the input, S: its size in
// pixels. T() lays U (the background, premultiplied; 0 after the first pass) under it.
var HEAD = "#ifdef GL_FRAGMENT_PRECISION_HIGH\nprecision highp float;\n#else\nprecision mediump float;\n#endif\n" +
  "varying vec2 v;uniform sampler2D A,B;uniform vec2 S;uniform vec4 U,C,D;" +
  "vec4 T(vec2 p){vec4 c=texture2D(A,p);return c+U*(1.-c.a);}";
var FRAG = {
  copy: "void main(){gl_FragColor=T(v);}",
  // The last output, turned by C.xy (cos, sin over the zoom) and faded toward the
  // background (times C.z, less C.w), under the new frame (a luma key: the new frame
  // hides it by how far it is from the background, its farthest channel from .1 to .6);
  // where it shows through, each channel is the one farther from the background.
  feedback: "void main(){vec4 n=T(v)-U,a=abs(n);vec2 q=(v-.5)*S,w=vec2(C.x*q.x-C.y*q.y,C.y*q.x+C.x*q.y)/S+.5;" +
    "vec2 e=clamp(min(w,1.-w)*S+.5,0.,1.);vec4 p=(texture2D(B,w)-U)*e.x*e.y;" +
    "p=sign(p)*max(abs(p)*C.z-C.w,0.)*(1.-smoothstep(.1,.6,max(max(a.r,a.g),max(a.b,a.a))));" +
    "gl_FragColor=U+mix(n,p,step(a,abs(p)));}",
  // Each cell's mean (C.x: its side, C.yz: the first cell's corner), one cell a pixel.
  cells: "void main(){vec2 o=C.yz+floor(gl_FragCoord.xy)*C.x,l=max(o,0.),n=min(o+C.x,S)-l,k=min(ceil(n*.5),16.),s=n/k;" +
    "vec4 c=vec4(0.);for(int y=0;y<16;y++){if(float(y)>=k.y)break;for(int x=0;x<16;x++){if(float(x)>=k.x)break;" +
    "c+=T((l+(vec2(x,y)+.5)*s)/S);}}gl_FragColor=c/(k.x*k.y);}",
  blocks: "void main(){gl_FragColor=texture2D(A,(floor((v*S-C.yz)/C.x)+.5)/S);}",
  // Bands L (top, bottom, shift, split) and blocks K (box) moved by O (x, y, smear, swap); D.x: a split everywhere.
  glitch: "uniform vec4 L[12],K[6],O[6];vec4 G(vec2 p){return T(fract(p/S));}" +
    "void main(){vec2 p=v*S,q=p;float s=D.x,w=0.;" +
    "for(int i=0;i<12;i++)if(p.y>=L[i].x&&p.y<L[i].y){q.x+=L[i].z;s+=L[i].w;}" +
    "for(int i=0;i<6;i++)if(p.x>=K[i].x&&p.y>=K[i].y&&p.x<K[i].z&&p.y<K[i].w){q+=O[i].xy;if(O[i].z>.5)q.y=K[i].y+O[i].y+.5;w=O[i].w;}" +
    "vec4 r=G(q+vec2(s,0.)),c=G(q),b=G(q-vec2(s,0.));c=vec4(r.r,c.g,b.b,max(max(r.a,c.a),b.a));" +
    "gl_FragColor=w>.5?c.gbra:c;}",
  // Red from v - o, blue from v + o: o = C.x px outward (C.y: the core's px, squared) + C.z per px out.
  chromatic: "void main(){vec2 p=(v-.5)*S,o=(C.x*p/sqrt(dot(p,p)+C.y)+C.z*p)/S;" +
    "vec4 r=T(v-o),c=T(v),b=T(v+o);gl_FragColor=vec4(r.r,c.g,b.b,max(max(r.a,c.a),b.a));}",
  // The glow: each pixel the mean of C.x by C.x input pixels, then a gaussian (D: its step).
  down: "void main(){vec2 o=floor(gl_FragCoord.xy)*C.x;float k=ceil(C.x*.5),s=C.x/k;vec4 c=vec4(0.);" +
    "for(int y=0;y<4;y++){if(float(y)>=k)break;for(int x=0;x<4;x++){if(float(x)>=k)break;" +
    "c+=T((o+(vec2(x,y)+.5)*s)/S);}}gl_FragColor=c/(k*k);}",
  blur: "vec4 t(float o){return texture2D(A,v+D.xy*o)+texture2D(A,v-D.xy*o);}" +
    "void main(){gl_FragColor=texture2D(A,v)*.161+t(1.4403)*.2655+t(3.3636)*.1232+t(5.292)*.0308;}",
  // The tube. C = (strength, u, line period px: 240 lines on 1080, never under 3, the band's centre:
  // 0..1 down, once every 7 s; 9 when calm), B: the glow.
  crt: "void main(){vec2 h=S*.5;float m=min(h.x,h.y),s=C.x,L=s*(2.-s),w=max(1.,1.5*C.y),z=3.1416/C.z,r=.2*s*m;vec2 q=(v*S-h)/m;" +
    "q*=(1.+.12*s*q.yx*q.yx)*(1.+.06*s);vec2 p=q*m+h,u=p/S,e=abs(p-h)-h+r,f=vec2(4.*C.y*s/S.x,0.);" +
    "float d=length(max(e,0.))+min(max(e.x,e.y),0.)-r,k=clamp(1.-d/w,0.,1.);vec4 c=T(u);c.r=T(u+f).r;c.b=T(u-f).b;" +
    "vec3 g=texture2D(B,u).rgb*s,t=vec3(.8,.93,1.);c.rgb=1.-(1.-c.rgb)*(1.-g)*(1.-.045*L*t);float l=dot(c.rgb,vec3(.3,.59,.11))," +
    "y=.5+.5*sin(z)/z*cos(6.2832*mix(v.y*S.y,p.y,clamp(C.z/1.5-2.,0.,1.))/C.z),x=floor(mod(gl_FragCoord.x,3.))," +
    "n=.4*s*min(1.,C.y)*(1.-.6*l),a=u.y-C.w,b=.16*s*exp(-69.4*a*a);d=(d+2.*w)/w;" +
    "c.rgb*=(1.-s+s*pow(y,mix(1.,1.2/(.4+l),clamp(C.z/3.-1.,0.,1.))))*(1.+.5*s)*(1.-n+3.*n*max(1.-abs(x-vec3(0.,1.,2.)),0.))*" +
    "pow(clamp(16.*u.x*u.y*(1.-u.x)*(1.-u.y),0.,1.),.44*s)*(1.+b);" +
    "c.rgb+=(.04*L*(1.-.5*dot(q,q)*m*m/dot(h,h))+.3*b+.12*s*exp(-d*d))*t*(1.-c.rgb);" +
    "gl_FragColor=vec4(c.rgb*k,mix(1.,max(c.a,max(c.r,max(c.g,c.b))),k));}"
};

// ---- the page's one context

function make() {
  if (tried) return gl;
  tried = true;
  try {
    cv = document.createElement("canvas");
    gl = cv.getContext("webgl", { alpha: true, premultipliedAlpha: true, antialias: false, depth: false, stencil: false });
  } catch (e) { gl = null; }
  if (!gl) return null;
  cv.addEventListener("webglcontextlost", function (e) { e.preventDefault(); ready = false; gen++; });
  cv.addEventListener("webglcontextrestored", build);
  build();
  if (!ready) gl = null; // the shaders did not compile here: no effects
  return gl;
}

function build() {
  gen++;
  P = {};
  for (var name in FRAG) if (!(P[name] = program(HEAD + FRAG[name]))) return;
  quad = gl.createBuffer();
  gl.bindBuffer(gl.ARRAY_BUFFER, quad);
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 3, -1, -1, 3]), gl.STATIC_DRAW);
  gl.enableVertexAttribArray(0);
  gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);
  gl.pixelStorei(gl.UNPACK_PREMULTIPLY_ALPHA_WEBGL, true); // as a 2D canvas keeps it: no conversion
  gl.pixelStorei(gl.UNPACK_COLORSPACE_CONVERSION_WEBGL, gl.NONE);
  gl.disable(gl.BLEND);
  ready = true;
}

// A program and its uniforms' places by name (arrays without [0]).
function program(src) {
  var p = gl.createProgram(), u = {}, i, n;
  [[gl.VERTEX_SHADER, VERT], [gl.FRAGMENT_SHADER, src]].forEach(function (s) {
    var sh = gl.createShader(s[0]);
    gl.shaderSource(sh, s[1]);
    gl.compileShader(sh);
    gl.attachShader(p, sh);
  });
  gl.bindAttribLocation(p, 0, "a");
  gl.linkProgram(p);
  if (!gl.getProgramParameter(p, gl.LINK_STATUS)) return null;
  for (i = gl.getProgramParameter(p, gl.ACTIVE_UNIFORMS); i--; ) {
    n = gl.getActiveUniform(p, i).name.replace("[0]", "");
    u[n] = gl.getUniformLocation(p, n);
  }
  gl.useProgram(p);
  if (u.B) gl.uniform1i(u.B, 1);
  return { p: p, u: u };
}

// A texture to draw into, w by h.
function texture(w, h) {
  var t = gl.createTexture(), f = gl.createFramebuffer(), T2 = gl.TEXTURE_2D;
  gl.bindTexture(T2, t);
  gl.texParameteri(T2, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
  gl.texParameteri(T2, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
  gl.texParameteri(T2, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
  gl.texParameteri(T2, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
  gl.texImage2D(T2, 0, gl.RGBA, w, h, 0, gl.RGBA, gl.UNSIGNED_BYTE, null);
  gl.bindFramebuffer(gl.FRAMEBUFFER, f);
  gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, t, 0);
  return { t: t, f: f, w: w, h: h };
}

// One pass: program name, into (a texture, or null: the drawing buffer, w by h),
// from texture a (and b), with uniforms u (numbers, or arrays of 2 or 4n).
function pass(name, into, w, h, a, b, u) {
  var p = P[name], k, x, l;
  gl.bindFramebuffer(gl.FRAMEBUFFER, into ? into.f : null);
  gl.viewport(0, 0, w, h);
  gl.useProgram(p.p);
  gl.activeTexture(gl.TEXTURE1);
  gl.bindTexture(gl.TEXTURE_2D, b ? b.t : null);
  gl.activeTexture(gl.TEXTURE0);
  gl.bindTexture(gl.TEXTURE_2D, a.t);
  u.Y = into ? 0 : 1;
  u.S = u.S || [a.w, a.h];
  u.U = u.U || [0, 0, 0, 0];
  for (k in u) {
    if (!(l = p.u[k])) continue;
    x = u[k];
    if (typeof x === "number") gl.uniform1f(l, x);
    else if (x.length === 2) gl.uniform2fv(l, x);
    else gl.uniform4fv(l, x);
  }
  gl.drawArrays(gl.TRIANGLES, 0, 3);
}

// ---- glitch's pattern: from the step and SEED only (mulberry32)

function pattern(n) {
  if (pat.n === n) return pat;
  var s = (Math.imul(n | 0, 0x9e3779b1) ^ SEED) >>> 0, r = function () {
    s = (s + 0x6d2b79f5) | 0;
    var x = Math.imul(s ^ (s >>> 15), 1 | s);
    x = (x + Math.imul(x ^ (x >>> 7), 61 | x)) ^ x;
    return ((x ^ (x >>> 14)) >>> 0) / 4294967296;
  };
  var e = r(), b = [], k = [], i;
  for (i = 0; i < 12; i++) b.push(r(), r() < 0.7 ? 0.003 + 0.02 * r() : 0.03 + 0.12 * r(), 2 * r() - 1, 2 * r() - 1);
  for (i = 0; i < 6; i++) k.push(r(), r(), 1 + 3 * r(), 1 + 2 * r(), 2 * r() - 1, 2 * r() - 1, r(), r());
  return (pat = { n: n, e: e, b: b, k: k });
}

// The glitch's uniforms at strength a for pattern p on a w by h canvas (u: one pixel of 1080).
function glitch(a, p, w, h, u) {
  var L = new Float32Array(48), K = new Float32Array(24), O = new Float32Array(24), i, j, y;
  var burst = Math.min(1, Math.max(0, (p.e - 1 + a) / 0.3)), m = (2 + 10 * burst) * a, cell = Math.round(16 * u) || 1;
  for (i = 0; i < 12; i++) {
    var on = Math.min(1, Math.max(0, m - i)), b = p.b.slice(4 * i, 4 * i + 4);
    y = Math.round(b[0] * h);
    L[4 * i] = y; L[4 * i + 1] = y + Math.max(1, Math.round(b[1] * h));
    L[4 * i + 2] = Math.round(b[2] * Math.abs(b[2]) * w * a * (0.02 + 0.1 * burst) * on);
    L[4 * i + 3] = Math.round(b[3] * u * a * (3 + 12 * burst) * on);
  }
  for (i = 0, m = Math.round(6 * burst * a); i < 6; i++) {
    var c = p.k.slice(8 * i, 8 * i + 8), x0 = Math.floor(c[0] * w / cell) * cell, y0 = Math.floor(c[1] * h / cell) * cell;
    if (i >= m) { K[4 * i] = K[4 * i + 2] = -1; continue; } // no box
    K.set([x0, y0, x0 + Math.round(c[2]) * 2 * cell, y0 + Math.round(c[3]) * cell], 4 * i);
    O.set([Math.round(c[4] * 8) * cell, Math.round(c[5] * 2) * cell, c[6] < 0.35 ? 1 : 0, c[7] < 0.3 ? 1 : 0], 4 * i);
  }
  return { L: L, K: K, O: O, D: [Math.round(u * a * 4 * burst), 0, 0, 0] };
}

// ---- targets

function Target() { this.gen = -1; this.w = this.h = 0; this.has = false; }

Target.prototype.free = function () {
  var o = this.o, k;
  if (o && this.gen === gen) for (k in o) { gl.deleteTexture(o[k].t); gl.deleteFramebuffer(o[k].f); }
  this.o = null; this.gen = -1; this.has = false;
};

Target.prototype.reset = function () { this.has = false; };

Target.prototype.draw = function (source, out, levels, t, step, frame) {
  var w = source.width, h = source.height, L = {}, any = false, i, k, x;
  frame = frame || {};
  for (i = 0; i < 5; i++) {
    x = +(levels && levels[NAMES[i]]);
    L[NAMES[i]] = x > 0 ? Math.min(1, x) : 0;
    if (x > 0) any = true;
  }
  if (AsobiScreen.calm) L.glitch /= 4;
  if (!L.feedback) this.has = false; // trails start afresh when feedback comes back
  var side = frame.side > 0 ? frame.side : Math.min(w, h), u = side / 1080, todo = [], last;
  var cell = Math.max(1, Math.round((1 + 47 * L.pixelated * L.pixelated) * u));
  if (cell > 1) todo.push("pixelated");
  if (L.glitch) todo.push("glitch");
  if (L.chromatic) todo.push("chromatic");
  if (L.crt) todo.push("crt");
  last = todo[todo.length - 1];
  if (!any || !last && !L.feedback) { put(out, source, 0, 0, w, h); return true; }
  if (!make() || !ready || gl.isContextLost() || w < 1 || h < 1) return false;
  if (this.gen !== gen || this.w !== w || this.h !== h) {
    this.free();
    this.gen = gen; this.w = w; this.h = h;
    this.o = { src: texture(w, h), a: texture(w, h), b: texture(w, h) };
  }
  if (cv.width < w || cv.height < h) { cv.width = Math.max(cv.width, w); cv.height = Math.max(cv.height, h); }
  var o = this.o;
  var U = frame.under ? frame.under.slice(0, 3).map(function (c) { return c / 255 * frame.under[3]; }).concat(frame.under[3]) : [0, 0, 0, 0];
  gl.bindTexture(gl.TEXTURE_2D, o.src.t);
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, source);
  var input = o.src, spare = function (n) { return n === o.a ? o.b : o.a; }, into, n;

  if (L.feedback) {
    // Ping-pong between two histories; the same t again draws from the same one as before
    // (from: there was one under it), so drawing twice gives the same pixels.
    if (!o.h0) { o.h0 = texture(w, h); o.h1 = texture(w, h); }
    t = +t || 0;
    if (!this.has) { this.t0 = this.t1 = t; this.cur = 0; this.from = false; }
    else if (t !== this.t1) { this.t0 = this.t1; this.t1 = t; this.cur ^= 1; this.from = true; }
    var f = L.feedback, dt = Math.min(0.1, Math.max(0, this.t1 - this.t0)), z = Math.exp(-0.9 * f * dt), th = 0.35 * f * dt;
    var hist = this.cur ? o.h0 : o.h1, next = this.cur ? o.h1 : o.h0;
    pass("feedback", next, w, h, input, hist, { U: U, C: [Math.cos(th) * z, Math.sin(th) * z,
      this.from ? Math.pow(2, -dt / (0.04 + 0.5 * f * f)) : 0, 1 / 255 * dt * 60] });
    this.has = true;
    input = next; U = null;
    if (!last) { pass("copy", null, w, h, input, null, {}); }
  }
  for (i = 0; i < todo.length; i++) {
    n = todo[i];
    into = n === last ? null : spare(input);
    if (n === "pixelated") {
      var c0 = [Math.floor(w / 2), Math.floor(h / 2)], org = c0.map(function (c) { return c - Math.ceil(c / cell) * cell; });
      var C = [cell, org[0], org[1], 0], mid = spare(input);
      pass("cells", mid, Math.ceil((w - org[0]) / cell), Math.ceil((h - org[1]) / cell), input, null, { U: U, C: C, S: [w, h] });
      into = n === last ? null : spare(mid);
      pass("blocks", into, w, h, mid, null, { C: C });
    } else if (n === "glitch") {
      var gp = glitch(L.glitch, pattern(AsobiScreen.calm ? Math.floor(step / 6) : step), w, h, u);
      gp.U = U;
      pass("glitch", into, w, h, input, null, gp);
    } else if (n === "chromatic") {
      var c = L.chromatic, k = 0.8 * c * (1 + c * c); // k(s) = 0.8 s + 0.8 s^3: 0.5 at 0.5, 1.6 at 1
      pass("chromatic", into, w, h, input, null, { U: U, C: [12 * u * k, 900 * u * u, k / 67.5, 0] });
    } else {
      var s = L.crt, F = Math.min(8, Math.max(1, Math.round(4 * u))), gw = Math.ceil(w / F), gh = Math.ceil(h / F);
      if (!o.g0 || o.g0.w !== gw || o.g0.h !== gh) {
        if (o.g0) [o.g0, o.g1].forEach(function (x) { gl.deleteTexture(x.t); gl.deleteFramebuffer(x.f); });
        o.g0 = texture(gw, gh); o.g1 = texture(gw, gh);
      }
      pass("down", o.g0, gw, gh, input, null, { U: U, C: [F, 0, 0, 0], S: [w, h] });
      pass("blur", o.g1, gw, gh, o.g0, null, { D: [2 / gw, 0, 0, 0] }); // two texels a step: a wide glow
      pass("blur", o.g0, gw, gh, o.g1, null, { D: [0, 2 / gh, 0, 0] });
      pass("crt", into, w, h, input, o.g0, { U: U, C: [s, u, Math.max(3, 4.5 * u), AsobiScreen.calm ? 9 : (+t || 0) % 7 * .2286 - .3] });
    }
    if (into) { input = into; U = null; }
  }
  put(out, cv, 0, cv.height - h, w, h);
  return !gl.isContextLost();
};

// out's pixels become image's (x, y, w, h), drawn to out's size.
function put(out, image, x, y, w, h) {
  out.save();
  out.setTransform(1, 0, 0, 1, 0, 0);
  out.globalAlpha = 1;
  out.globalCompositeOperation = "copy";
  out.imageSmoothingEnabled = true;
  out.imageSmoothingQuality = "high";
  out.drawImage(image, x, y, w, h, 0, 0, out.canvas.width, out.canvas.height);
  out.restore();
}

// ---- for asobi's player

var MAX = 1920 * 1080, NOTE = { en: "No WebGL: the picture is drawn without its screen effects.",
  ja: "WebGL が使えないため、画面効果なしで描いています。" };

function Screen(value, beats, lang, say) { this.v = value; this.b = beats; this.l = lang; this.s = say; }

Screen.prototype.paint = function (out, w, h, pic, opt, reel, due, running) {
  var s = reel.screen, t = +opt.t || 0, L = {}, on = false, n, x, c, z, sw, sh, v, V, g;
  for (n in s) {
    x = s[n];
    x = L[n] = Math.min(1, Math.max(0, typeof x === "number" ? x : +this.v(x, t) || 0));
    if (x > 0) on = true;
  }
  n = JSON.stringify(L);
  if (!due && n === this.k && !(running && (L.glitch || L.feedback || L.crt && !AsobiScreen.calm))) return;
  this.k = n;
  if (reel !== this.r || !(t > this.t - .25 && t < this.t + 1) || !on) this.reset();
  this.r = reel; this.t = t;
  if (on && (this.g || (this.g = AsobiScreen.target()))) {
    z = Math.min(1, Math.sqrt(MAX / (w * h)));
    sw = Math.max(1, Math.floor(w * z)); sh = Math.max(1, Math.floor(h * z));
    c = this.c || (this.c = document.createElement("canvas"));
    if (c.width !== sw || c.height !== sh) { c.width = sw; c.height = sh; }
    pic.draw(c.getContext("2d"), sw, sh, opt);
    v = reel.view; V = opt.view || v; g = s.glitch;
    if (this.g.draw(c, out, L, t, Math.floor((g && g.beat ? this.b[g.beat] : t) * 12),
      { under: reel.background, side: Math.min(v[2], v[3]) * Math.min(sw / V[2], sh / V[3]) })) return;
  }
  pic.draw(out, w, h, opt);
  if (on && !this.n && this.s) this.s(this.n = NOTE[this.l] || NOTE.en);
};

Screen.prototype.reset = function () { if (this.g) this.g.reset(); };

Screen.prototype.free = function () {
  if (this.g) this.g.free();
  if (this.c) this.c.width = 0;
  this.g = this.c = null;
};

var AsobiScreen = g.AsobiScreen = {
  get ok() { return !!make(); },
  get calm() {
    if (motion === undefined) motion = g.matchMedia ? g.matchMedia("(prefers-reduced-motion: reduce)") : null;
    return !!(motion && motion.matches);
  },
  target: function () { return make() ? new Target() : null; },
  player: function (value, beats, lang, say) { return new Screen(value, beats, lang, say); },
  _gl: function () { return gl; } // for tests: the shared context
};
})(typeof window !== "undefined" ? window : globalThis);
