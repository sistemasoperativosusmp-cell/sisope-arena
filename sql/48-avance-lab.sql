-- 48 · Sistema de puntos 2027-I (parte 1): laboratorio con tope por unidad y AVANCE grupal
-- Se puede ejecutar varias veces sin problema.
--  1) Avance: puntaje GENERAL de la consultora por semana (-1, 0, 0.5 o 1). Se guarda en cada integrante y suma a su puntaje.
--  2) Laboratorio: tope por unidad. Unidad I = 2 puntos; Unidades II, III y IV = 3 (editable en config: LabTopeI, LabTopeII...).
--     Si hay notas mayores al tope, el puntaje cuenta solo hasta el tope (no se borra nada). Las "No cumplió" (negativas) siguen igual.
--  3) El historial, el ranking y la auditoria ya incluyen todo.

alter table public.detalle add column if not exists avance numeric(3,1) not null default 0;
alter table public.detalle drop constraint if exists detalle_avance_rango;
alter table public.detalle add constraint detalle_avance_rango check (avance between -1 and 1);

insert into public.config (clave, valor, descripcion) values
  ('LabTopeI', '2', 'Puntos máximos del laboratorio en la Unidad I'),
  ('LabTopeII', '3', 'Puntos máximos del laboratorio en la Unidad II'),
  ('LabTopeIII', '3', 'Puntos máximos del laboratorio en la Unidad III'),
  ('LabTopeIV', '3', 'Puntos máximos del laboratorio en la Unidad IV')
on conflict (clave) do nothing;

create or replace function public.lab_tope(p_unidad text) returns numeric language sql stable set search_path = public as $$
  select public.cfg_num('LabTope' || coalesce(nullif(btrim(replace(upper(coalesce(p_unidad, '')), 'UNIDAD', '')), ''), 'II'),
    case when upper(coalesce(p_unidad, '')) = 'UNIDAD I' then 2 else 3 end) $$;

create or replace function public.puntos(d public.detalle) returns numeric language sql stable set search_path = public as $$ select least(coalesce(d.lab, 0), public.lab_tope(d.unidad)) + d.lab_bonus + coalesce(d.quiz, 0) + coalesce(d.foro_tecnico, 0) + coalesce(d.foro_analisis, 0) + d.foro_bonus + case when d.asistencia = 'Ausente' then 0 else case d.kahoot_pos when 1 then public.cfg_num('KahootP1', 2) when 2 then public.cfg_num('KahootP2', 1) when 3 then public.cfg_num('KahootP3', 0.5) else case when d.kahoot_pos <= coalesce((select ss.kahoot_podio from public.sesiones ss join public.jugadores j on j.seccion_id = ss.seccion_id where j.id = d.jugador_id and ss.semana = d.semana), 3) then public.cfg_num('KahootExtra', 0.5) else 0 end end end + d.jm_aciertos * public.cfg_num('JMAcierto', 0.5) - d.jm_fallos * public.cfg_num('JMFallo', 0.5) + coalesce(d.gr_comunicacion, 0) + coalesce(d.gr_tecnico, 0) + coalesce(d.gr_analisis, 0) + d.avance + d.extra - d.falta $$;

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

create or replace function public.mi_equipo_semanas() returns table (semana int, tema text, equipo numeric, clase numeric, grupal_equipo numeric, grupal_clase numeric) language sql stable security definer set search_path = public as $$ with yo as (select seccion_id, consultora from public.jugadores where id = public.mi_jugador_id()), d as (select d.semana, j.consultora, public.puntos(d) as p, coalesce(d.gr_comunicacion, 0) + coalesce(d.gr_tecnico, 0) + coalesce(d.gr_analisis, 0) + d.avance + d.extra - d.falta as g, (d.gr_comunicacion is not null or d.gr_tecnico is not null or d.gr_analisis is not null) as gok from public.detalle d join public.jugadores j on j.id = d.jugador_id and j.activo join yo on j.seccion_id = yo.seccion_id) select d.semana, max(s.tema), round(avg(d.p) filter (where d.consultora = (select consultora from yo)), 2), round(avg(d.p), 2), round(avg(d.g) filter (where d.gok and d.consultora = (select consultora from yo)), 2), round(avg(d.g) filter (where d.gok), 2) from d left join public.semanas s on s.semana = d.semana where (select consultora from yo) is not null group by d.semana order by d.semana $$;

create or replace function public.ver_equipo_semanas(p_jugador uuid) returns table (semana int, tema text, equipo numeric, clase numeric, grupal_equipo numeric, grupal_clase numeric) language sql stable security definer set search_path = public as $$ with yo as (select seccion_id, consultora from public.jugadores where id = p_jugador and public.es_docente()), d as (select d.semana, j.consultora, public.puntos(d) as p, coalesce(d.gr_comunicacion, 0) + coalesce(d.gr_tecnico, 0) + coalesce(d.gr_analisis, 0) + d.avance + d.extra - d.falta as g, (d.gr_comunicacion is not null or d.gr_tecnico is not null or d.gr_analisis is not null) as gok from public.detalle d join public.jugadores j on j.id = d.jugador_id and j.activo join yo on j.seccion_id = yo.seccion_id) select d.semana, max(s.tema), round(avg(d.p) filter (where d.consultora = (select consultora from yo)), 2), round(avg(d.p), 2), round(avg(d.g) filter (where d.gok and d.consultora = (select consultora from yo)), 2), round(avg(d.g) filter (where d.gok), 2) from d left join public.semanas s on s.semana = d.semana where (select consultora from yo) is not null group by d.semana order by d.semana $$;

revoke execute on function public.lab_tope(text) from anon, public;
grant execute on function public.lab_tope(text) to authenticated;
revoke execute on function public.hist_interno(uuid) from anon, authenticated, public;
revoke execute on function public.mi_equipo_semanas(), public.ver_equipo_semanas(uuid) from anon, public;
grant execute on function public.mi_equipo_semanas(), public.ver_equipo_semanas(uuid) to authenticated;
notify pgrst, 'reload schema';
