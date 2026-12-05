// Sonidos divertidos sintetizados con WebAudio (sin archivos). Se activan tras el primer toque/clic.
const SND = (() => {
  let ctx = null, on = true; try { on = localStorage.getItem('sisope_snd') !== '0'; } catch (e) {}
  const AC = () => { if (!ctx) { const C = window.AudioContext || window.webkitAudioContext; if (!C) return null; ctx = window.__sctx || (window.__sctx = new C()); } if (ctx.state === 'suspended') ctx.resume(); return ctx; };
  const nota = (f, t0, dur, tipo = 'square', vol = 0.08, f2) => {
    const c = AC(); if (!c || !on) return; const o = c.createOscillator(), g = c.createGain(), t = c.currentTime + t0;
    o.type = tipo; o.frequency.setValueAtTime(f, t); if (f2) o.frequency.exponentialRampToValueAtTime(f2, t + dur);
    g.gain.setValueAtTime(0.0001, t); g.gain.exponentialRampToValueAtTime(vol, t + 0.015); g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
    o.connect(g); g.connect(c.destination); o.start(t); o.stop(t + dur + 0.02);
  };
  const seq = (arr, paso = 0.11, tipo = 'square', vol = 0.08) => arr.forEach((f, i) => f && nota(f, i * paso, paso * 1.6, tipo, vol));
  return {
    get activo() { return on; },
    alternar() { on = !on; try { localStorage.setItem('sisope_snd', on ? '1' : '0'); } catch (e) {} if (on) this.pop(); return on; },
    desbloquear() { AC(); },
    pop() { nota(660, 0, 0.09, 'sine', 0.1, 990); },                                   // alguien entra / envías respuesta
    inicio() { seq([392, 523, 659, 784, 1047], 0.09, 'square', 0.07); },                // empieza la partida
    pregunta() { seq([523, 659, 784], 0.08, 'triangle', 0.09); },                       // nueva pregunta
    tic(urgente) { nota(urgente ? 1100 : 800, 0, 0.06, 'square', urgente ? 0.07 : 0.045); }, // cuenta regresiva
    correcto() { seq([523, 659, 784, 1047], 0.08, 'triangle', 0.12); },                 // ¡acertaste!
    incorrecto() { nota(300, 0, 0.35, 'sawtooth', 0.07, 110); },                        // fallaste (trombón triste)
    revelar() { nota(440, 0, 0.12, 'triangle', 0.09); nota(880, 0.1, 0.18, 'triangle', 0.09); },
    fanfarria() { seq([523, 523, 523, 659, 784, 0, 659, 784, 1047, 0, 1047, 1319], 0.13, 'square', 0.08); nota(262, 0, 1.6, 'triangle', 0.08); nota(392, 0.5, 1.4, 'triangle', 0.07); },
    tambor() { for (let i = 0; i < 10; i++) nota(120 + i * 6, i * 0.07, 0.08, 'triangle', 0.1); }, // redoble antes del podio
  };
})();
document.addEventListener('pointerdown', () => SND.desbloquear(), { once: true });

// Música de fondo estilo videojuego (chiptune en bucle). Modos: lobby (relajado), pregunta (tenso y rápido), podio (victoria).
const MUS = (() => {
  let timer = null, modo = null, paso = 0, prox = 0, bus = null, ruido = null, on = true;
  try { on = localStorage.getItem('sisope_mus') !== '0'; } catch (e) {}
  const mf = m => 440 * Math.pow(2, (m - 69) / 12);
  const MEN = [0, 3, 7, 12], MAY = [0, 4, 7, 12];
  const M = {
    lobby:   { bpm: 112, raices: [57, 53, 60, 55], acorde: MEN, vol: 0.8, bajo: 4, arp: 2, patada: false, hat: false, tipoLead: 'square',
               lead: [[81,0,76,0,79,0,76,0],[77,0,72,0,77,0,81,0],[79,0,76,0,72,0,76,0],[74,0,79,0,83,0,79,0]] },
    pregunta:{ bpm: 156, raices: [57, 53, 60, 55], acorde: MEN, vol: 1, bajo: 2, arp: 1, patada: true, hat: true, tipoLead: 'square',
               lead: [[81,81,0,76,81,0,84,0],[77,77,0,72,77,0,81,0],[79,79,0,76,79,0,84,0],[74,74,0,71,74,79,83,0]] },
    podio:   { bpm: 136, raices: [60, 65, 67, 60], acorde: MAY, vol: 1, bajo: 2, arp: 1, patada: true, hat: true, tipoLead: 'square',
               lead: [[84,0,79,84,88,0,86,84],[89,0,84,89,93,0,91,89],[91,0,86,91,95,0,93,91],[88,86,84,0,79,0,84,0]] },
  };
  const ctx = () => { const C = window.AudioContext || window.webkitAudioContext; if (!C) return null; if (!window.__sctx) window.__sctx = new C(); if (window.__sctx.state === 'suspended') window.__sctx.resume(); return window.__sctx; };
  function nota(c, t, f, dur, tipo, vol, f2) {
    const o = c.createOscillator(), g = c.createGain(); o.type = tipo; o.frequency.setValueAtTime(f, t); if (f2) o.frequency.exponentialRampToValueAtTime(f2, t + dur);
    g.gain.setValueAtTime(0.0001, t); g.gain.exponentialRampToValueAtTime(vol, t + 0.01); g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
    o.connect(g); g.connect(bus); o.start(t); o.stop(t + dur + 0.02);
  }
  function hat(c, t) {
    if (!ruido) { ruido = c.createBuffer(1, c.sampleRate * 0.1, c.sampleRate); const d = ruido.getChannelData(0); for (let i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1; }
    const src = c.createBufferSource(), g = c.createGain(), f = c.createBiquadFilter(); src.buffer = ruido; f.type = 'highpass'; f.frequency.value = 7000;
    g.gain.setValueAtTime(0.18, t); g.gain.exponentialRampToValueAtTime(0.0001, t + 0.05); src.connect(f); f.connect(g); g.connect(bus); src.start(t); src.stop(t + 0.06);
  }
  function programar(c, t, m, s) {
    const sd = 60 / m.bpm / 4, bar = Math.floor(s / 16) % 4, i = s % 16, raiz = m.raices[bar], d = sd * 1.7;
    if (i % m.bajo === 0) nota(c, t, mf(raiz - 12), sd * m.bajo * 0.9, 'triangle', 0.55);
    if (i % m.arp === 0) { const k = i / m.arp, sec = [0, 1, 2, 3, 2, 1][k % 6]; nota(c, t, mf(raiz + m.acorde[sec]), d, 'square', 0.16); }
    if (i % 2 === 0) { const l = m.lead[bar][i / 2]; if (l) nota(c, t, mf(l), sd * 3.2, m.tipoLead, 0.2); }
    if (m.patada && i % 4 === 0) nota(c, t, 150, 0.14, 'sine', 0.7, 45);
    if (m.hat && i % 2 === 1) hat(c, t);
  }
  function tick() {
    const c = ctx(), m = M[modo]; if (!c || !m) return;
    if (prox < c.currentTime) prox = c.currentTime + 0.05;
    while (prox < c.currentTime + 0.35) { programar(c, prox, m, paso); prox += 60 / m.bpm / 4; paso = (paso + 1) % 64; }
  }
  function detener() { clearInterval(timer); timer = null; modo = null; if (bus) { const c = ctx(); bus.gain.cancelScheduledValues(c.currentTime); bus.gain.setTargetAtTime(0.0001, c.currentTime, 0.15); const b = bus; setTimeout(() => { try { b.disconnect(); } catch (e) {} }, 600); bus = null; } }
  return {
    get activo() { return on; },
    get modo() { return modo; },
    play(m) {
      if (!on || !M[m] || modo === m) return; const c = ctx(); if (!c) return;
      detener(); modo = m; paso = 0; prox = c.currentTime + 0.1;
      bus = c.createGain(); bus.gain.value = 0.0001; bus.connect(c.destination); bus.gain.setTargetAtTime(0.055 * M[m].vol, c.currentTime, 0.3);
      timer = setInterval(tick, 120); tick();
    },
    stop() { detener(); },
    alternar(actual) { on = !on; try { localStorage.setItem('sisope_mus', on ? '1' : '0'); } catch (e) {} if (!on) detener(); return on; },
  };
})();
