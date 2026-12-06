-- 50 · Respuestas a la clienta por habilidad (Proyecto grupal)
-- Se puede ejecutar varias veces. Requiere los scripts 48 y 49.
-- Las respuestas a la clienta ahora se califican por habilidad, cada una de 0 a 1 (0, 0.5 o 1): máximo 3 en total.
--   pf_r_tecnico = Skill técnico · pf_r_analisis = Análisis crítico · pf_r_investigo = Investigó más
-- La columna pf_respuestas (0 a 3 de antes) no se borra: si ya tenías notas ahí, se siguen sumando hasta que las quites.

alter table public.detalle add column if not exists pf_r_tecnico numeric(2,1);
alter table public.detalle add column if not exists pf_r_analisis numeric(2,1);
alter table public.detalle add column if not exists pf_r_investigo numeric(2,1);
alter table public.detalle drop constraint if exists detalle_pf_r_rangos;
alter table public.detalle add constraint detalle_pf_r_rangos check (
  (pf_r_tecnico is null or pf_r_tecnico between 0 and 1) and (pf_r_analisis is null or pf_r_analisis between 0 and 1)
  and (pf_r_investigo is null or pf_r_investigo between 0 and 1));

create or replace function public.puntos(d public.detalle) returns numeric language sql stable set search_path = public as $$ select least(coalesce(d.lab, 0), public.lab_tope(d.unidad)) + d.lab_bonus + coalesce(d.quiz, 0) + coalesce(d.foro_tecnico, 0) + coalesce(d.foro_analisis, 0) + d.foro_bonus + case when d.asistencia = 'Ausente' then 0 else case d.kahoot_pos when 1 then public.cfg_num('KahootP1', 2) when 2 then public.cfg_num('KahootP2', 1) when 3 then public.cfg_num('KahootP3', 0.5) else case when d.kahoot_pos <= coalesce((select ss.kahoot_podio from public.sesiones ss join public.jugadores j on j.seccion_id = ss.seccion_id where j.id = d.jugador_id and ss.semana = d.semana), 3) then public.cfg_num('KahootExtra', 0.5) else 0 end end end + d.jm_aciertos * public.cfg_num('JMAcierto', 0.5) - d.jm_fallos * public.cfg_num('JMFallo', 0.5) + coalesce(d.gr_comunicacion, 0) + coalesce(d.gr_tecnico, 0) + coalesce(d.gr_analisis, 0) + d.avance + coalesce(d.pf_solucion, 0) + coalesce(d.pf_costos, 0) + coalesce(d.pf_rol, 0) + coalesce(d.pf_respuestas, 0) + coalesce(d.pf_r_tecnico, 0) + coalesce(d.pf_r_analisis, 0) + coalesce(d.pf_r_investigo, 0) + d.extra - d.falta $$;

create or replace function public.hist_interno(v uuid) returns table (fecha date, semana int, concepto text, pts numeric)
language sql stable security definer set search_path = public as $$
  with b as (
    select d.*, coalesce(d.fecha, (select se.fecha from public.sesiones se join public.jugadores jj on jj.seccion_id = se.seccion_id where jj.id = d.jugador_id and se.semana = d.semana), s.fecha) as f,
      (select coalesce(sum(case when u.ganador_id = d.jugador_id then u.pts_aplicado else -u.pts_aplicado end), 0) from public.duelos u
        where u.pts_aplicado <> 0 and u.semana = d.semana and d.jugador_id in (u.retador_id, u.retado_id)) as due,
      case when d.asistencia = 'Ausente' then 0 else case d.kahoot_pos when 1 then public.cfg_num('KahootP1', 2) when 2 then public.cfg_num('KahootP2', 1) when 3 then public.cfg_num('KahootP3', 0.5)
        else case when d.kahoot_pos <= coalesce((select ss.kahoot_podio from public.sesiones ss join public.jugadores j on j.seccion_id = ss.seccion_id where j.id = d.jugador_id and ss.semana = d.semana), 3)
          then public.cfg_num('KahootExtra', 0.5) else 0 end end end as kah
    from public.detalle d left join public.semanas s on s.semana = d.semana where d.jugador_id = v)
  select x.f, x.sem, x.c, x.p from b cross join lateral (values
    (b.f, b.semana, 'Laboratorio', least(coalesce(b.lab, 0), public.lab_tope(b.unidad))::numeric),
    (b.f, b.semana, 'Bonus de laboratorio', b.lab_bonus::numeric),
    (b.f, b.semana, 'Quiz', coalesce(b.quiz, 0)::numeric),
    (b.f, b.semana, 'Foro técnico', coalesce(b.foro_tecnico, 0)::numeric),
    (b.f, b.semana, 'Foro de análisis', coalesce(b.foro_analisis, 0)::numeric),
    (b.f, b.semana, 'Bonus de foro', b.foro_bonus::numeric),
    (b.f, b.semana, 'Kahoot · ' || case b.kahoot_pos when 1 then '1.er puesto' when 2 then '2.º puesto' when 3 then '3.er puesto' else 'podio' end, b.kah::numeric),
    (b.f, b.semana, 'Juego del Miedo · ' || b.jm_aciertos || ' acierto(s)', (b.jm_aciertos * public.cfg_num('JMAcierto', 0.5))::numeric),
    (b.f, b.semana, 'Juego del Miedo · ' || b.jm_fallos || ' fallo(s)', (-b.jm_fallos * public.cfg_num('JMFallo', 0.5))::numeric),
    (b.f, b.semana, 'Trabajo grupal', (coalesce(b.gr_comunicacion, 0) + coalesce(b.gr_tecnico, 0) + coalesce(b.gr_analisis, 0))::numeric),
    (b.f, b.semana, 'Avance del equipo', b.avance::numeric),
    (b.f, b.semana, 'Proyecto final · Solución integral', coalesce(b.pf_solucion, 0)::numeric),
    (b.f, b.semana, 'Proyecto final · Costos', coalesce(b.pf_costos, 0)::numeric),
    (b.f, b.semana, 'Proyecto final · Juego de rol (exposición)', coalesce(b.pf_rol, 0)::numeric),
    (b.f, b.semana, 'Proyecto final · Respuestas a la clienta (antes)', coalesce(b.pf_respuestas, 0)::numeric),
    (b.f, b.semana, 'Proyecto final · Respuesta técnica', coalesce(b.pf_r_tecnico, 0)::numeric),
    (b.f, b.semana, 'Proyecto final · Respuesta de análisis crítico', coalesce(b.pf_r_analisis, 0)::numeric),
    (b.f, b.semana, 'Proyecto final · Respondió e investigó más', coalesce(b.pf_r_investigo, 0)::numeric),
    (b.f, b.semana, case when b.extra - b.due < 0 then 'Descuento del docente' else 'Bonus del docente' end, (b.extra - b.due)::numeric),
    (b.f, b.semana, 'Falta o tardanza', (-b.falta)::numeric)
  ) as x(f, sem, c, p) where x.p <> 0
  union all
  select (coalesce(u.jugado, u.creado) at time zone 'America/Lima')::date, u.semana,
    'Duelo contra ' || r.alias || case when u.ganador_id = v then ' (ganó)' else ' (perdió)' end,
    (case when u.ganador_id = v then u.pts_aplicado else -u.pts_aplicado end)::numeric
  from public.duelos u join public.jugadores r on r.id = case when u.retador_id = v then u.retado_id else u.retador_id end
  where u.pts_aplicado <> 0 and v in (u.retador_id, u.retado_id)
$$;

revoke execute on function public.hist_interno(uuid) from anon, authenticated, public;
notify pgrst, 'reload schema';
