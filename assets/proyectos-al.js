// Alumno → Equipo: botón "Proyecto de la UNIDAD X" → tarjetas que voltean → marcar → pop-up de confirmación
let PROY = [], PROY_AT = 0, PROY_SIG = '', PY_UND = null; const PY_FLIP = new Set();
const pyStars = d => '★'.repeat(d) + '☆'.repeat(3 - d);
const pyNiv = d => ['', 'Fácil', 'Media', 'Difícil'][d];
const pyU = u => ({ 'UNIDAD I': 1, 'UNIDAD II': 2, 'UNIDAD III': 3, 'UNIDAD IV': 4 })[u] || 1;
const py2 = n => String(n).padStart(2, '0');
async function cargarProyAl(forzar) {
  const caja = document.getElementById('proyAl'); if (!caja || typeof YO === 'undefined' || !YO) return;
  if (!forzar && Date.now() - PROY_AT < 2500) return; PROY_AT = Date.now();
  const { data, error } = await sb.rpc('proy_estado', { p_seccion: OBS ? YO.seccion_id : null });
  if (error) { caja.parentElement.classList.add('hide'); return; }   // sin el script 52 el panel no aparece
  PROY = (data || []).map(r => ({ ...r, mi_consultora: OBS ? YO.consultora : r.mi_consultora }));
  caja.parentElement.classList.toggle('hide', !PROY.length);
  const sig = JSON.stringify(PROY); if (sig === PROY_SIG) return; PROY_SIG = sig; pyPintar();
}
function pyPintar() {
  const caja = document.getElementById('proyAl'); if (!caja) return;
  const und = [...new Set(PROY.map(r => r.unidad))].sort((a, b) => pyU(a) - pyU(b));
  if (PY_UND && !und.includes(PY_UND)) PY_UND = null;
  caja.innerHTML = `<div class="pybtns">${und.map(u => {
    const abiertas = PROY.filter(r => r.unidad === u && r.estado === 'abierta' && !r.orden.some(x => x.consultora === r.mi_consultora && x.eleccion_id)).length;
    return `<button class="pyb u${pyU(u)} ${PY_UND === u ? 'on' : ''}" onclick="pyAbrir('${u}')">🎯 Proyecto de la ${u}${abiertas ? ' <i>¡elige!</i>' : ''}</button>`;
  }).join('')}</div>${PY_UND ? PROY.filter(r => r.unidad === PY_UND).sort((a, b) => a.semana - b.semana).map(pyRonda).join('') : '<p class="pyhint">Toca el botón de tu unidad para elegir el tema del proyecto de tu consultora.</p>'}`;
}
function pyAbrir(u) { PY_UND = PY_UND === u ? null : u; pyPintar(); }
function pyVoltear(el, rid, oid) { const k = rid + '_' + oid; PY_FLIP.has(k) ? PY_FLIP.delete(k) : PY_FLIP.add(k); el.classList.toggle('vuelta', PY_FLIP.has(k)); }
function pyRonda(r) {
  const mi = r.mi_consultora, miEl = r.orden.find(x => x.consultora === mi && x.eleccion_id), abierta = r.estado === 'abierta';
  const puede = abierta && !OBS && mi && !miEl && (r.modo === 'velocidad' || r.turno === mi);
  let aviso;
  if (miEl) aviso = `<div class="pyav ok">✅ Tu consultora eligió: <b>${esc(miEl.tema)}</b></div>`;
  else if (!abierta) aviso = '<div class="pyav">🔒 La elección está cerrada. Tu docente te asignará un tema.</div>';
  else if (!mi) aviso = '<div class="pyav">Aún no perteneces a una consultora.</div>';
  else if (r.modo === 'velocidad') aviso = '<div class="pyav go">⚡ ¡Ronda de velocidad! El primer equipo que elija se queda con el tema. Basta con que uno de ustedes lo haga.</div>';
  else if (r.turno === mi) aviso = '<div class="pyav go">🏆 ¡Es el turno de tu consultora! Elijan su tema (basta con que uno de ustedes lo haga).</div>';
  else aviso = `<div class="pyav">⏳ Turno de <b>${esc(r.turno || '—')}</b>. Ya casi llega el de tu consultora.</div>`;
  const orden = r.modo === 'ranking' ? `<div class="pyord">${r.orden.map((x, i) => `<span class="${r.turno === x.consultora ? 'turno' : ''} ${x.consultora === mi ? 'yo' : ''}"><i>${i + 1}</i> ${esc(x.consultora)}${x.eleccion_id ? ' ✅' : ''}</span>`).join('')}</div>` : '';
  return `<div class="pyr"><div class="pyh"><b>Semana ${py2(r.semana)}${r.tema_semana ? ' - ' + esc(r.tema_semana) : ''}</b><span>${r.modo === 'velocidad' ? '⚡ Por velocidad' : '🏆 Por ranking'}</span></div>
    ${miEl ? '' : '<div class="pyq">Elige tu tema:</div>'}${aviso}${orden}
    <div class="pygrid">${r.opciones.map(o => {
      const tom = o.tomada_por, mio = tom && tom === mi, vuelta = PY_FLIP.has(r.ronda_id + '_' + o.id);
      const marcar = tom ? `<div class="pyto">${mio ? '✅ Es el de tu consultora' : '🔒 Tomado por ' + esc(tom)}</div>` : puede ? `<button class="abtn" onclick="event.stopPropagation();pyMarcar(${r.ronda_id}, ${o.id})">☑ MARCAR ESTE TEMA</button>` : '';
      return `<div class="pyc ${vuelta ? 'vuelta' : ''} ${tom ? 'tomado' : ''} ${mio ? 'mio' : ''}" onclick="pyVoltear(this, ${r.ronda_id}, ${o.id})"><div class="pyin">
        <div class="pyf pyfr"><div class="pyt"><b>${esc(o.nombre)}</b></div><div class="pys">${pyStars(o.dificultad)} <small>${pyNiv(o.dificultad)}</small></div>${tom ? `<div class="pyto">${mio ? '✅ Es el de tu consultora' : '🔒 Tomado por ' + esc(tom)}</div>` : ''}<em class="pyvv">Toca para girar la tarjeta ↻</em></div>
        <div class="pyf pybk"><div class="pyt"><b>${esc(o.nombre)}</b></div><div class="pys">${pyStars(o.dificultad)} <small>${pyNiv(o.dificultad)}</small></div><p class="pydet">${esc(o.descripcion || 'Sin descripción')}</p>${marcar}<em class="pyvv">Toca para volver ↻</em></div></div></div>`;
    }).join('')}</div></div>`;
}
function pyMarcar(rid, oid) {
  if (typeof soloLectura === 'function' && soloLectura()) return;
  const r = PROY.find(x => x.ronda_id === rid), o = r && r.opciones.find(x => x.id === oid); if (!o) return;
  const m = document.createElement('div'); m.className = 'pymodal';
  m.innerHTML = `<div class="pybox"><h3>¿Elegir este tema?</h3><div class="pyn2">${esc(o.nombre)} <span>${pyStars(o.dificultad)} ${pyNiv(o.dificultad)}</span></div><p>Semana ${py2(r.semana)}. Esta elección es <b>definitiva para todo tu equipo</b>: nadie más podrá cambiarla.</p><div class="pyacc"><button class="sbtn" id="pyNo">Cancelar</button><button class="abtn" id="pySi">✔ SÍ, ELEGIR</button></div></div>`;
  document.body.appendChild(m);
  m.querySelector('#pyNo').onclick = () => m.remove();
  m.onclick = e => { if (e.target === m) m.remove(); };
  m.querySelector('#pySi').onclick = async e => {
    e.target.disabled = true;
    const { data, error } = await sb.rpc('proy_elegir', { p_ronda: rid, p_opcion: oid }); m.remove();
    if (error) { toast(error.message, true); cargarProyAl(true); return; }
    toast(`¡Listo! Tu consultora trabajará: ${data}`); if (typeof SND !== 'undefined') try { SND.correcto(); } catch (er) {}
    cargarProyAl(true);
  };
}
setInterval(() => { const v = document.getElementById('v-equipo'); if (v && !v.classList.contains('hide') && document.visibilityState === 'visible') cargarProyAl(); }, 3000);
document.addEventListener('click', e => { if (e.target.closest && e.target.closest('a,button')) setTimeout(() => { const v = document.getElementById('v-equipo'); if (v && !v.classList.contains('hide')) cargarProyAl(true); }, 350); });
