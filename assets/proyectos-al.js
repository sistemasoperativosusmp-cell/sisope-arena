// Alumno → Equipo: elegir el tema del proyecto de la unidad (basta con que un integrante elija)
let PROY = [], PROY_AT = 0, PROY_SIG = '';
const pyStars = d => '★'.repeat(d) + '☆'.repeat(3 - d);
const pyNiv = d => ['', 'Fácil', 'Media', 'Difícil'][d];
async function cargarProyAl(forzar) {
  const caja = document.getElementById('proyAl'); if (!caja || typeof YO === 'undefined' || !YO) return;
  if (!forzar && Date.now() - PROY_AT < 2500) return; PROY_AT = Date.now();
  const { data, error } = await sb.rpc('proy_estado', { p_seccion: OBS ? YO.seccion_id : null });
  if (error) { caja.parentElement.classList.add('hide'); return; }   // sin el script 52 el panel no aparece
  PROY = (data || []).map(r => ({ ...r, mi_consultora: OBS ? YO.consultora : r.mi_consultora }));
  caja.parentElement.classList.toggle('hide', !PROY.length);
  const sig = JSON.stringify(PROY); if (sig === PROY_SIG) return; PROY_SIG = sig;
  caja.innerHTML = PROY.map(pyRonda).join('');
}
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
  return `<div class="pyr"><div class="pyh"><b>Semana ${r.semana}${r.tema_semana ? ' · ' + esc(r.tema_semana) : ''}</b><span>${r.modo === 'velocidad' ? '⚡ Por velocidad' : '🏆 Por ranking'}</span></div>${aviso}${orden}
    <div class="pygrid">${r.opciones.map(o => {
      const tom = o.tomada_por, mio = tom && tom === mi;
      return `<div class="pyc ${tom ? 'tomado' : ''} ${mio ? 'mio' : ''}"><div class="pyt"><b>${esc(o.nombre)}</b><span class="pys" title="${pyNiv(o.dificultad)}">${pyStars(o.dificultad)}</span></div><small class="pyn">${pyNiv(o.dificultad)}</small>
        <p>${esc(o.descripcion || '')}</p>
        ${tom ? `<div class="pyto">${mio ? '✅ Es el de tu consultora' : 'Tomado por ' + esc(tom)}</div>` : puede ? `<button class="abtn" onclick="elegirProy(${r.ronda_id}, ${o.id}, ${JSON.stringify(o.nombre).replace(/"/g, '&quot;')})">ELEGIR ESTE</button>` : ''}</div>`;
    }).join('')}</div></div>`;
}
async function elegirProy(rid, oid, nombre) {
  if (typeof soloLectura === 'function' && soloLectura()) return;
  if (!confirm(`¿Elegir "${nombre}" para tu consultora?\n\nEsta elección es definitiva para todo tu equipo.`)) return;
  const { data, error } = await sb.rpc('proy_elegir', { p_ronda: rid, p_opcion: oid });
  if (error) { toast(error.message, true); cargarProyAl(true); return; }
  toast(`¡Listo! Tu consultora trabajará: ${data}`); if (typeof SND !== 'undefined') try { SND.correcto(); } catch (e) {}
  cargarProyAl(true);
}
setInterval(() => { const v = document.getElementById('v-equipo'); if (v && !v.classList.contains('hide') && document.visibilityState === 'visible') cargarProyAl(); }, 3000);
document.addEventListener('click', e => { if (e.target.closest && e.target.closest('a[href="#equipo"],button,a')) setTimeout(() => { const v = document.getElementById('v-equipo'); if (v && !v.classList.contains('hide')) cargarProyAl(true); }, 350); });
