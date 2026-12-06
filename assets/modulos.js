// Módulos experimentales que el docente enciende/apaga en Ajustes → Módulos (config: ModuloEntrenamiento / ModuloDuelos = 'Si' | 'No').
// Si la clave no existe, el módulo está APAGADO.
(function () {
  const C = window.SISOPE_CONFIG;
  window.MODULOS_DEF = { ModuloEntrenamiento: ['🏋️ Entrenamiento', 'Memoria Técnica, Pupiletras y el top de entrenamiento del alumno'], ModuloDuelos: ['⚔️ Duelos', 'Retos 1 contra 1 entre alumnos y el panel de duelos del docente'] };
  window.exigirModulo = async function (clave) {
    try {
      const c = window.supabase.createClient(C.SUPABASE_URL, C.SUPABASE_KEY);
      const { data } = await c.from('config').select('valor').eq('clave', clave).maybeSingle();
      if (data && data.valor === 'Si') return true;
    } catch (e) {}
    const doc = /docente|ajustes/.test(location.pathname), nom = window.MODULOS_DEF[clave][0];
    const d = document.createElement('div');
    d.style.cssText = 'position:fixed;inset:0;z-index:99999;background:#0b1230;color:#fff;display:flex;align-items:center;justify-content:center;padding:24px;text-align:center;font-family:Inter,system-ui,sans-serif';
    d.innerHTML = `<div style="max-width:420px"><div style="font-size:54px">🚧</div><h2 style="margin:8px 0">${nom} está desactivado</h2><p style="color:#b8c4ee">El sistema está en etapa experimental y este módulo no está disponible por ahora.</p><a href="${doc ? 'ajustes.html#modulos' : 'alumno.html'}" style="display:inline-block;margin-top:14px;background:#39ff14;color:#062000;font-weight:800;padding:12px 22px;border-radius:12px;text-decoration:none">${doc ? 'Ir a Ajustes → Módulos' : 'Volver a la Arena'}</a></div>`;
    document.body.appendChild(d); document.body.style.overflow = 'hidden';
    return false;
  };
})();
