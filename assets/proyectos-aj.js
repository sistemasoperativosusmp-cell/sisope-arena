// Ajustes → Proyectos por unidad (docente): temas por semana, publicar y controlar la elección de las consultoras
const PU = { unidad: 'UNIDAD I', sems: [], ops: [], rondas: [], cargado: false };
const PU_UN = [['UNIDAD I', 'I', 1], ['UNIDAD II', 'II', 2], ['UNIDAD III', 'III', 3], ['UNIDAD IV', 'IV', 4]];
const puStars = d => '★'.repeat(d) + '☆'.repeat(3 - d);
const puFalta = m => /proy_|schema cache|does not exist/i.test(m || '') ? 'Falta ejecutar el script 52 en Supabase (SQL Editor).' : m;
async function cargarProy(soloVivo) {
  if (!SECC) { PU.esp = (PU.esp || 0) + 1; if (PU.esp < 30) setTimeout(() => cargarProy(soloVivo), 400); else $('#proyCuerpo').innerHTML = '<div class="empty">Crea una sección primero.</div>'; return; }
  const [{ data: s }, { data: o, error }, { data: r, error: er2 }] = await Promise.all([
    sb.from('semanas').select('semana, tema, unidad').order('semana'), sb.from('proy_opciones').select('*').order('orden').order('id'), sb.rpc('proy_estado', { p_seccion: SECC.id })]);
  if (error || er2) { $('#proyCuerpo').innerHTML = `<div class="empty">${esc(puFalta((error || er2).message))}</div>`; return; }
  PU.sems = s || []; PU.ops = o || []; PU.rondas = r || [];
  if (!PU.cargado) { PU.cargado = true; PU.unidad = PU.sems.find(x => x.semana === (SECC.semana_actual || 1))?.unidad || 'UNIDAD I'; }
  if (soloVivo) { PU.sems.filter(x => x.unidad === PU.unidad).forEach(w => { const el = document.getElementById('puLive' + w.semana); if (el) el.innerHTML = puVivo(w.semana); }); return; }
  pintarProy();
}
function puUnidad(u) { PU.unidad = u; pintarProy(); }
function pintarProy() {
  const k = PU_UN.find(x => x[0] === PU.unidad)[2], sems = PU.sems.filter(x => x.unidad === PU.unidad);
  $('#proyUnd').innerHTML = PU_UN.map(([u, r, i]) => `<button class="u${i} ${u === PU.unidad ? 'on' : ''}" onclick="puUnidad('${u}')">Unidad ${r}</button>`).join('');
  $('#proyCuerpo').style.setProperty('--uc', ['', '#7b3fe4', '#1f9d3a', '#c99500', '#2d6ee0'][k]);
  $('#proyCuerpo').innerHTML = sems.length ? sems.map(w => {
    const ops = PU.ops.filter(x => x.semana === w.semana), ron = PU.rondas.find(x => x.semana === w.semana);
    return `<div class="pgbox puw"><div class="puh"><h3 class="pix">SEMANA ${w.semana} · ${esc(w.tema || 'sin tema')}</h3>${ron ? `<span class="tg ${ron.estado === 'abierta' ? 'g' : ''}">${ron.estado === 'abierta' ? '🟢 Abierta' : '🔒 Cerrada'} · ${ron.modo === 'velocidad' ? '⚡ velocidad' : '🏆 por ranking'}</span>` : '<span class="tg">Sin publicar</span>'}</div>
      <div class="puop head"><div>Tema que elegirán</div><div>Dificultad</div><div>Descripción</div><div></div></div>
      ${ops.map(o => `<div class="puop"><input value="${esc(o.nombre)}" maxlength="80" onchange="puEdit(${o.id}, 'nombre', this.value)" placeholder="Nombre del tema">
        <select onchange="puEdit(${o.id}, 'dificultad', Number(this.value))">${[1, 2, 3].map(d => `<option value="${d}" ${o.dificultad === d ? 'selected' : ''}>${puStars(d)} ${['Fácil', 'Media', 'Difícil'][d - 1]}</option>`).join('')}</select>
        <textarea rows="2" maxlength="600" onchange="puEdit(${o.id}, 'descripcion', this.value)" placeholder="Descripción breve para el alumno">${esc(o.descripcion || '')}</textarea>
        <button class="sbtn mini" title="Borrar tema" onclick="puDel(${o.id})">🗑</button></div>`).join('') || '<div class="empty" style="padding:10px">Aún no hay temas para esta semana.</div>'}
      <div class="puacc"><button class="btn green" onclick="puAdd(${w.semana})">+ Agregar tema</button>
        <span class="pupub">Aula: <b>${esc(SECC.nombre)}</b>
        ${ron ? `${ron.estado === 'abierta' ? `<button class="sbtn" onclick="puEstado(${ron.ronda_id}, 'cerrada')">🔒 Cerrar elección</button>` : `<button class="sbtn" onclick="puEstado(${ron.ronda_id}, 'abierta')">🔓 Reabrir</button>`}<button class="sbtn peligro" onclick="puRetirar(${ron.ronda_id})">Retirar publicación</button>`
          : `<select id="puModo${w.semana}" title="Automático: la primera ronda del aula es por velocidad y las siguientes por ranking"><option value="">Modo automático</option><option value="velocidad">⚡ Por velocidad</option><option value="ranking">🏆 Por ranking</option></select><button class="btn" style="background:#7b3fe4;color:#fff" onclick="puPublicar(${w.semana})">📣 Publicar</button>`}</span></div>
      <div id="puLive${w.semana}">${puVivo(w.semana)}</div></div>`;
  }).join('') : '<div class="empty">Esta unidad aún no tiene semanas en el plan (Semanas y temas).</div>';
}
function puVivo(sem) {
  const r = PU.rondas.find(x => x.semana === sem); if (!r) return '';
  const libres = r.opciones.filter(o => !o.tomada_por), sin = r.orden.filter(x => !x.eleccion_id);
  return `<div class="pulive"><div class="puinfo">${r.modo === 'ranking' ? (r.turno ? `Turno de <b>${esc(r.turno)}</b>` : (sin.length ? 'Elección cerrada' : 'Todas ya eligieron')) : '⚡ Cualquier consultora puede elegir ya'} · ${libres.length} tema(s) libre(s)</div>
    ${r.orden.map((x, i) => `<div class="purow ${r.turno === x.consultora ? 'turno' : ''}"><span class="n">${i + 1}</span><b>${esc(x.consultora)}</b><span>${x.eleccion_id ? `✅ ${esc(x.tema)}${x.manual ? ' <small>(asignado por ti)</small>' : ''}` : '<span style="color:#8a94b0">sin elegir</span>'}</span>
      ${x.eleccion_id ? `<button class="sbtn mini" title="Deshacer esta elección" onclick="puDeshacer(${x.eleccion_id})">↩ Deshacer</button>` : `<select id="puAs${r.ronda_id}_${i}"><option value="">Asignar tema…</option>${libres.map(o => `<option value="${o.id}">${esc(o.nombre)}</option>`).join('')}</select><button class="sbtn mini" onclick="puAsignar(${r.ronda_id}, ${JSON.stringify(x.consultora).replace(/"/g, '&quot;')}, 'puAs${r.ronda_id}_${i}')">Asignar</button>`}</div>`).join('')}
    ${r.modo === 'ranking' && r.turno ? `<button class="sbtn" style="margin-top:8px" onclick="puSaltar(${r.ronda_id})">⏭ Saltar el turno de ${esc(r.turno)} (pasa al final)</button>` : ''}</div>`;
}
async function puRpc(fn, args, ok) {
  const { error } = await sb.rpc(fn, args); if (error) { toast(puFalta(error.message), true); return false; }
  if (ok) toast(ok); await cargarProy(); return true;
}
const puPublicar = sem => puRpc('proy_publicar', { p_seccion: SECC.id, p_semana: sem, p_modo: $('#puModo' + sem)?.value || null }, `Publicado para ${SECC.nombre}: ya pueden elegir`);
const puEstado = (id, e) => puRpc('proy_estado_ronda', { p_ronda: id, p_estado: e }, e === 'cerrada' ? 'Elección cerrada' : 'Elección reabierta');
const puRetirar = id => confirm('¿Retirar la publicación? Se borran las elecciones ya hechas y el tema de grupo que se había asignado.') && puRpc('proy_retirar', { p_ronda: id }, 'Publicación retirada');
const puSaltar = id => puRpc('proy_saltar', { p_ronda: id }, 'Turno saltado');
const puDeshacer = id => confirm('¿Deshacer esta elección? La consultora podrá elegir de nuevo.') && puRpc('proy_deshacer', { p_eleccion: id }, 'Elección deshecha');
function puAsignar(rid, cons, selId) { const v = Number($('#' + selId).value); if (!v) { toast('Elige el tema que le vas a asignar', true); return; } return puRpc('proy_asignar', { p_ronda: rid, p_consultora: cons, p_opcion: v }, `Tema asignado a ${cons}`); }
async function puAdd(sem) {
  const orden = Math.max(0, ...PU.ops.filter(x => x.semana === sem).map(x => x.orden)) + 1;
  const { error } = await sb.from('proy_opciones').insert({ semana: sem, nombre: 'Nuevo tema', dificultad: 2, orden });
  if (error) { toast(puFalta(error.message), true); return; } await cargarProy();
}
async function puEdit(id, campo, valor) {
  if (campo === 'nombre' && String(valor).trim().length < 2) { toast('El nombre debe tener al menos 2 letras', true); await cargarProy(); return; }
  const { error } = await sb.from('proy_opciones').update({ [campo]: campo === 'descripcion' ? (String(valor).trim() || null) : valor }).eq('id', id);
  if (error) toast(puFalta(error.message), true); else toast('Guardado');
  const o = PU.ops.find(x => x.id === id); if (o && !error) o[campo] = valor;
}
async function puDel(id) {
  if (!confirm('¿Borrar este tema? Si alguna consultora ya lo eligió, también se quita su elección.')) return;
  const { error } = await sb.from('proy_opciones').delete().eq('id', id); if (error) { toast(puFalta(error.message), true); return; } await cargarProy();
}
document.querySelector('.subtabs button[data-s="sProy"]')?.addEventListener('click', () => { cargarProy(); });
setInterval(() => { if (document.visibilityState === 'visible' && !document.getElementById('sProy')?.classList.contains('hide') && PU.cargado) cargarProy(true); }, 4000);
