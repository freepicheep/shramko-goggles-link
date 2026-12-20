/// Runs in every page of the web window, before the page's own scripts. It finds a 360° film, lets it fill the
/// window and turns it with the head: YouTube by its own player's call, the FPV simulator by the event it listens
/// for, DeoVR by drawing the film itself, because its player only follows slowly and without tilt.
///
/// Conventions as in eyepiece-pc/web360/sites.py: YouTube turns left and tilts the other way for positive numbers.
/// Calls from outside: `turn`, `wider`, `play`, `pause`, `skip`, `leave`, `enter`. What it found goes to the message
/// handler `head` as {mode, note, address}, and the key R as {key: "recenter"}.
enum WebScript {
    static let source = #"""
    (() => {
      'use strict';
      if (window.__head) return;
      const tell = message => { try { webkit.messageHandlers.head.postMessage(message); } catch (e) {} };
      const films = [];     // DeoVR keeps its film out of the page
      const create = Document.prototype.createElement;
      Document.prototype.createElement = function (name, ...rest) {
        const made = create.call(this, name, ...rest);
        if (/^video$/i.test(name)) { films.push(made); if (films.length > 50) films.shift(); }
        return made;
      };

      let view = [0, 0, 0], across = 60, mode = null, note = '', trouble = '', isLeft = false, isAsked = false, address = location.href;
      const radians = degrees => degrees * Math.PI / 180;
      const simulator = () => location.protocol + '//' + location.host + location.pathname === 'https://gsfpv.flyreelstudio.eu/en/fly/';

      // ---- YouTube ----
      const player = () => document.getElementById('movie_player');
      const isYouTube = /(^|\.)youtube\.com$/.test(location.hostname);
      function youTubeIsReady() {
        const p = player();
        if (!p || p.classList.contains('ad-showing') || typeof p.getSphericalProperties !== 'function') return false;
        try { return typeof p.getSphericalProperties().yaw === 'number'; } catch (e) { return false; }
      }
      function turnYouTube() {
        const p = player();
        if (!p || p.classList.contains('ad-showing')) return;
        p.setSphericalProperties({yaw: ((-view[0] % 360) + 360) % 360, pitch: view[1], roll: -view[2], fov: across});
      }
      const fill = document.createElement('style');
      fill.textContent = '#movie_player{position:fixed!important;inset:0!important;width:100vw!important;height:100vh!important;'
        + 'z-index:2147483647!important;background:#000}html,body{overflow:hidden!important}';

      // ---- DeoVR ----
      const isDeoVR = /(^|\.)deovr\.com$/.test(location.hostname);
      const layouts = {};       // by the film's number: undefined = not asked, null = being asked or not known
      const nameParts = film => /\/(\d+)_(\d+)p\.mp4/.exec(film.currentSrc || '') || [];
      const filmNumber = film => nameParts(film)[1];
      // The small ones are previews under the mouse.
      const openFilm = () => films.filter(f => f.videoWidth > 0 && !f.error && nameParts(f)[2] >= 480).pop();
      // The page describes every film in its source: {id:"1",label:…,projectionParams:{format:2,projection:0,viewAngle:180}}
      function layoutIn(text, number) {
        const start = text.indexOf('id:"' + number + '",label:');
        if (start < 0) return null;
        const rest = text.slice(start + 4), end = rest.search(/[{,]id:"\d+",label:/);      // the next film; a channel's id has letters
        const found = /projectionParams:(?:\$R\[\d+\]=)?\{([^}]*)\}/.exec(end < 0 ? rest : rest.slice(0, end));
        if (!found) return null;
        const value = name => +(new RegExp(name + ':(\\d+)').exec(found[1]) || [0, NaN])[1];
        const [format, projection, angle] = [value('format'), value('projection'), value('viewAngle')];
        return {isKnown: projection === 0 && (angle === 180 || angle === 360) && format <= 2, half: angle === 180,
                stereo: format === 2 ? 1 : format === 1 ? 2 : 0};
      }
      async function ask(number) {
        layouts[number] = null;
        const here = [...document.scripts].map(s => s.textContent).join('\n');
        let layout = layoutIn(here, number);
        if (!layout) try { layout = layoutIn(await (await fetch(location.href)).text(), number); } catch (e) {}
        layouts[number] = layout || {isKnown: false};
      }

      let canvas = null, gl = null, place = {}, shown = -1;
      const VERTEX = `#version 300 es
        void main() { vec2 p = vec2((gl_VertexID << 1) & 2, gl_VertexID & 2); gl_Position = vec4(p * 2.0 - 1.0, 0, 1); }`;
      // The same sum as FilmProjection in swift-core/Sources/GogglesView.
      const FRAGMENT = `#version 300 es
        precision highp float; precision highp sampler2D;
        uniform sampler2D film; uniform mat3 turn; uniform vec2 size, lens; uniform int isHalf, stereo; out vec4 color;
        const float PI = 3.14159265358979;
        void main() {
          vec2 p = gl_FragCoord.xy / size;
          vec3 ray = normalize(turn * vec3((2.0 * p.x - 1.0) * lens.x, (2.0 * p.y - 1.0) * lens.y, 1.0));
          float longitude = atan(ray.x, ray.z), latitude = asin(clamp(ray.y, -1.0, 1.0));
          if (isHalf == 1 && abs(longitude) > 0.5 * PI) { color = vec4(0, 0, 0, 1); return; }
          vec2 at = vec2(0.5 + longitude / (isHalf == 1 ? PI : 2.0 * PI), 0.5 - latitude / PI);
          if (isHalf == 1 || stereo != 0) {
            if (isHalf == 0) at.x = fract(at.x);
            vec2 share = vec2(stereo == 1 ? 0.5 : 1.0, stereo == 2 ? 0.5 : 1.0), texel = 0.5 / vec2(textureSize(film, 0));
            at = clamp(at * share, texel, share - texel);
          }
          color = vec4(textureLod(film, at, 0.0).rgb, 1);
        }`;
      function openCanvas() {
        canvas = create.call(document, 'canvas');
        canvas.style.cssText = 'position:fixed;inset:0;width:100vw;height:100vh;z-index:2147483647;background:#000;cursor:none';
        gl = canvas.getContext('webgl2', {alpha: false, antialias: false, depth: false});
        if (!gl) { canvas = null; return false; }
        const program = gl.createProgram();
        if (!program) { canvas = null; gl = null; return false; }
        for (const [kind, text] of [[gl.VERTEX_SHADER, VERTEX], [gl.FRAGMENT_SHADER, FRAGMENT]]) {
          const shader = gl.createShader(kind);
          if (!shader) { canvas = null; gl = null; return false; }
          gl.shaderSource(shader, text); gl.compileShader(shader); gl.attachShader(program, shader);
        }
        gl.linkProgram(program);
        if (!gl.getProgramParameter(program, gl.LINK_STATUS)) { canvas = null; return false; }
        gl.useProgram(program);
        for (const name of ['turn', 'size', 'lens', 'isHalf', 'stereo']) place[name] = gl.getUniformLocation(program, name);
        gl.bindTexture(gl.TEXTURE_2D, gl.createTexture());
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
        gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);       // across it goes on at the other edge
        document.documentElement.append(canvas);
        shown = -1;
        return true;
      }
      function closeCanvas() {
        if (gl) (gl.getExtension('WEBGL_lose_context') || {loseContext() {}}).loseContext();
        if (canvas) canvas.remove();
        canvas = gl = null;
      }
      function draw() {
        const film = openFilm(), layout = film && layouts[filmNumber(film)];
        if (!gl || !layout) return;
        const [w, h] = [innerWidth, innerHeight].map(n => Math.round(n * devicePixelRatio));
        if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; }
        if (shown !== film.currentTime && film.readyState >= 2) {
          try { gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, film); } catch (e) { return stuck(); }
          shown = film.currentTime;
        }
        const [y, p, r] = view.map(radians), [cy, sy, cp, sp, cr, sr] = [y, p, r].flatMap(a => [Math.cos(a), Math.sin(a)]);
        // Columns of yaw · pitch · roll, as Rotation in swift-core.
        gl.uniformMatrix3fv(place.turn, false, [cy * cr + sy * sp * sr, -cp * sr, -sy * cr + cy * sp * sr,
          cy * sr - sy * sp * cr, cp * cr, -sy * sr - cy * sp * cr, sy * cp, sp, cy * cp]);
        const half = Math.tan(radians(across) / 2);
        gl.viewport(0, 0, w, h);
        gl.uniform2f(place.size, w, h);
        gl.uniform2f(place.lens, half, half * h / w);
        gl.uniform1i(place.isHalf, layout.half ? 1 : 0);
        gl.uniform1i(place.stereo, layout.stereo);
        gl.drawArrays(gl.TRIANGLES, 0, 3);
      }
      function stuck() { trouble = note = 'unreadable'; show(null); }
      const everyFrame = () => { if (mode === 'deovr') { draw(); requestAnimationFrame(everyFrame); } };

      // ---- what is there ----
      function find() {
        if (location.href !== address) { address = location.href; isLeft = isAsked = false; trouble = ''; }
        note = trouble;
        if (trouble) return null;
        if (simulator()) return 'simulator';
        if (isYouTube) return youTubeIsReady() ? 'youtube' : null;
        const film = isDeoVR && openFilm();
        // Not before it plays: until then the page's own Play button has to stay in reach.
        if (!film || mode !== 'deovr' && !isAsked && (film.paused || !film.currentTime)) return null;
        const layout = layouts[filmNumber(film)];
        if (layout === undefined) ask(filmNumber(film));
        if (!layout) return null;
        if (!layout.isKnown) note = 'layout';
        return layout.isKnown ? 'deovr' : null;
      }
      let told = '';
      function show(found) {
        if (isLeft && found !== 'simulator') found = null;
        if (found !== mode) {
          if (mode === 'youtube') { fill.remove(); dispatchEvent(new Event('resize')); }
          if (mode === 'deovr') closeCanvas();
          mode = found;
          if (mode === 'youtube') { document.head.append(fill); dispatchEvent(new Event('resize')); }
          if (mode === 'deovr') { if (openCanvas()) everyFrame(); else return stuck(); }
        }
        const now = JSON.stringify([mode, note, isLeft, address]);
        if (now !== told) { told = now; tell({mode: mode || '', note: isLeft && !note ? 'left' : note, address}); }
      }
      const look = () => show(find());
      setInterval(look, 500);

      const film = () => mode === 'youtube' ? player().querySelector('video') : mode === 'deovr' ? openFilm() : null;
      window.__head = {
        look, draw,
        turn(yaw, pitch, roll) {
          view = [yaw, pitch, roll];
          if (mode === 'youtube') turnYouTube();
          if (mode === 'simulator' && simulator()) {
            dispatchEvent(new CustomEvent('shramko-headpose', {detail: {yaw, pitch, roll, t: performance.now()}}));
          }
        },
        wider(degrees) { across = degrees; if (mode === 'youtube') turnYouTube(); },
        play() { const f = film(); if (f) f.play(); },
        pause() { const f = film(); if (f) f.pause(); },
        skip(seconds) { const f = film(); if (f) f.currentTime = Math.max(0, f.currentTime + seconds); },
        leave() { isLeft = true; isAsked = false; look(); },
        enter() { isLeft = false; isAsked = true; look(); },
      };
      addEventListener('keydown', event => {
        if (mode !== 'youtube' && mode !== 'deovr' || event.metaKey || event.ctrlKey || event.altKey) return;
        const target = event.composedPath()[0];
        if (target && (target.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(target.tagName))) return;
        if (event.key === 'Escape') __head.leave();
        else if (event.key === 'r' || event.key === 'R') tell({key: 'recenter'});
        else if (event.key === ' ' && mode === 'deovr') { const f = film(); if (f) f.paused ? f.play() : f.pause(); }
        else return;
        event.preventDefault(); event.stopImmediatePropagation();
      }, true);
    })();
    """#
}
