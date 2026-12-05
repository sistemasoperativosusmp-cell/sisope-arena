// Sonidos divertidos sintetizados con WebAudio (sin archivos). Se activan tras el primer toque/clic.
const SND = (() => {
  let ctx = null, on = true; try { on = localStorage.getItem('sisope_snd') !== '0'; } catch (e) {}
  const AC = () => { if (!ctx) { const C = window.AudioContext || window.webkitAudioContext; if (!C) return null; ctx = new C(); } if (ctx.state === 'suspended') ctx.resume(); return ctx; };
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
