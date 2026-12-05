-- SISOPE Arena · Script 47 · Coherencia del puntaje + Historial de puntos por alumno + Auditoría
-- Se puede volver a ejecutar.
--  1) Los duelos APROBADOS ahora sí suman/restan: al aprobar, el ganador recibe +apuesta y el perdedor −apuesta en "Extra" de la
--     semana del duelo (así Ranking, Notas, Mis puntajes y Progreso quedan sincronizados). Al rechazar o deshacer, se revierte.
--  2) historial_puntos(): lista por fecha cada punto ganado o perdido (laboratorio, quiz, foro, kahoot, juego del miedo, duelo…).
--  3) auditoria_puntos(): revisa que todo cuadre (solo docente).
alter table public.duelos add column if not exists pts_aplicado numeric(3,1) not null default 0;

-- Interna: aplica (p_aplicar = true) o revierte (false) los puntos de un duelo en "Extra"
create or replace function public.duelo_mover(p_id bigint, p_aplicar boolean) returns void language plpgsql security definer set search_path = public as $$
declare d public.duelos%rowtype; v_perd uuid;
begin
  select * into d from public.duelos where id = p_id and estado = 'terminado' and ganador_id is not null for update;
  if not found then raise exception 'Ese duelo no tiene puntos que decidir'; end if;
  v_perd := case when d.ganador_id = d.retador_id then d.retado_id else d.retador_id end;
  if p_aplicar then
    if d.pts_aplicado <> 0 or d.apuesta <= 0 then return; end if;
    if (select count(*) from public.detalle where semana = d.semana and jugador_id in (d.ganador_id, v_perd)) < 2 then
      raise exception 'La semana % no tiene registro para los dos duelistas. Abre esa semana en Inicio y vuelve a aprobar', d.semana;
    end if;
    update public.detalle set extra = extra + d.apuesta where jugador_id = d.ganador_id and semana = d.semana;
    update public.detalle set extra = extra - d.apuesta where jugador_id = v_perd and semana = d.semana;
    update public.duelos set pts_aplicado = d.apuesta where id = p_id;
  else
    if d.pts_aplicado = 0 then return; end if;
    update public.detalle set extra = extra - d.pts_aplicado where jugador_id = d.ganador_id and semana = d.semana;
    update public.detalle set extra = extra + d.pts_aplicado where jugador_id = v_perd and semana = d.semana;
    update public.duelos set pts_aplicado = 0 where id = p_id;
  end if;
end $$;

drop function if exists public.duelo_puntos(bigint, text);
create function public.duelo_puntos(p_id bigint, p_estado text) returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.es_docente() then raise exception 'Solo docentes'; end if;
  if p_estado not in ('pendiente', 'aprobado', 'rechazado') then raise exception 'Estado no válido'; end if;
  perform public.duelo_mover(p_id, p_estado = 'aprobado');
  update public.duelos set puntos_estado = p_estado where id = p_id and estado = 'terminado' and ganador_id is not null;
end $$;

-- Duelos que ya estaban aprobados antes de este script: se aplican ahora (si su semana no tiene registro quedan para la auditoría)
do $$ declare r record; begin
  for r in select id from public.duelos where puntos_estado = 'aprobado' and pts_aplicado = 0 and ganador_id is not null and estado = 'terminado' loop
    begin perform public.duelo_mover(r.id, true); exception when others then null; end;
  end loop;
end $$;

-- ---------- Historial de puntos (misma regla que puntos(d), línea por línea) ----------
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
    (b.f, b.semana, 'Laboratorio', coalesce(b.lab, 0)::numeric),
    (b.f, b.semana, 'Bonus de laboratorio', b.lab_bonus::numeric),
    (b.f, b.semana, 'Quiz', coalesce(b.quiz, 0)::numeric),
    (b.f, b.semana, 'Foro técnico', coalesce(b.foro_tecnico, 0)::numeric),
    (b.f, b.semana, 'Foro de análisis', coalesce(b.foro_analisis, 0)::numeric),
    (b.f, b.semana, 'Bonus de foro', b.foro_bonus::numeric),
    (b.f, b.semana, 'Kahoot · ' || case b.kahoot_pos when 1 then '1.er puesto' when 2 then '2.º puesto' when 3 then '3.er puesto' else 'podio' end, b.kah::numeric),
    (b.f, b.semana, 'Juego del Miedo · ' || b.jm_aciertos || ' acierto(s)', (b.jm_aciertos * public.cfg_num('JMAcierto', 0.5))::numeric),
    (b.f, b.semana, 'Juego del Miedo · ' || b.jm_fallos || ' fallo(s)', (-b.jm_fallos * public.cfg_num('JMFallo', 0.5))::numeric),
    (b.f, b.semana, 'Trabajo grupal', (coalesce(b.gr_comunicacion, 0) + coalesce(b.gr_tecnico, 0) + coalesce(b.gr_analisis, 0))::numeric),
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

drop function if exists public.historial_puntos(uuid);
create function public.historial_puntos(p_jugador uuid default null) returns table (fecha date, semana int, concepto text, pts numeric)
language plpgsql stable security definer set search_path = public as $$
declare v uuid;
begin
  v := case when public.es_docente() then p_jugador else public.mi_jugador_id() end;
  if v is null then raise exception 'Jugador no indicado'; end if;
  return query select h.fecha, h.semana, h.concepto, h.pts from public.hist_interno(v) h order by h.fecha desc nulls last, h.semana desc, h.pts desc, h.concepto;
end $$;

-- ---------- Auditoría: ¿todo cuadra? ----------
drop function if exists public.auditoria_puntos();
create function public.auditoria_puntos() returns table (chequeo text, nivel text, n int, detalle text)
language plpgsql stable security definer set search_path = public as $$
declare v int; t text;
begin
  if not public.es_docente() then raise exception 'Solo docentes'; end if;

  select count(*), string_agg(alias, ', ') into v, t from (
    select j.alias, round(coalesce((select sum(h.pts) from public.hist_interno(j.id) h), 0), 2) as hist,
           round(coalesce((select sum(public.puntos(d)) from public.detalle d where d.jugador_id = j.id), 0), 2) as tot
    from public.jugadores j where j.activo) z where hist <> tot;
  return query select 'El historial suma lo mismo que el puntaje de cada alumno', case when v = 0 then 'ok' else 'error' end, v, coalesce('Descuadre en: ' || left(t, 200), 'Todos cuadran');

  select count(*) into v from public.duelos where puntos_estado = 'aprobado' and ganador_id is not null and pts_aplicado = 0 and apuesta > 0;
  return query select 'Duelos aprobados con sus puntos aplicados', case when v = 0 then 'ok' else 'error' end, v, case when v = 0 then 'Todos aplicados' else 'Hay duelos aprobados sin aplicar: desaprueba y vuelve a aprobar (revisa que la semana tenga registros)' end;

  select count(*) into v from public.duelos where puntos_estado <> 'aprobado' and pts_aplicado <> 0;
  return query select 'Duelos no aprobados sin puntos aplicados', case when v = 0 then 'ok' else 'error' end, v, case when v = 0 then 'Correcto' else 'Hay puntos aplicados de duelos que no están aprobados' end;

  select count(*) into v from public.duelos where puntos_estado = 'pendiente' and estado = 'terminado' and ganador_id is not null;
  return query select 'Duelos terminados esperando tu decisión', case when v = 0 then 'ok' else 'aviso' end, v, case when v = 0 then 'Ninguno pendiente' else 'Apruébalos o recházalos en Progreso → Duelos' end;

  select count(*) into v from (select j.seccion_id, d.semana, d.kahoot_pos from public.detalle d join public.jugadores j on j.id = d.jugador_id
    where d.kahoot_pos between 1 and 3 group by 1, 2, 3 having count(*) > 1) z;
  return query select 'Un solo alumno por puesto 1.º, 2.º y 3.º del Kahoot', case when v = 0 then 'ok' else 'error' end, v, case when v = 0 then 'Sin repetidos' else 'Hay puestos repetidos en la misma semana y aula' end;

  select count(*) into v from public.detalle where asistencia = 'Ausente' and kahoot_pos is not null;
  return query select 'Kahoot solo para presentes', case when v = 0 then 'ok' else 'error' end, v, case when v = 0 then 'Sin ausentes con puesto' else 'Hay ausentes con puesto de Kahoot' end;

  select count(*) into v from public.kh_juegos where estado = 'terminado' and guardado is null;
  return query select 'Kahoot internos terminados con puntaje guardado', case when v = 0 then 'ok' else 'aviso' end, v, case when v = 0 then 'Todos guardados' else 'Hay partidas terminadas sin guardar: ábrelas en Kahoot en vivo → Historial' end;

  select count(*) into v from public.kh_sets where semana is null;
  return query select 'Sets de Kahoot con semana asignada', case when v = 0 then 'ok' else 'aviso' end, v, case when v = 0 then 'Todos tienen semana' else 'Hay sets sin semana: no guardarían puntaje' end;

  select count(*) into v from public.detalle d join public.semanas s on s.semana = d.semana where d.practica is distinct from s.practica or d.unidad is distinct from s.unidad;
  return query select 'Registros alineados al plan de semanas (práctica y unidad)', case when v = 0 then 'ok' else 'aviso' end, v, case when v = 0 then 'Alineados' else 'Hay registros cuya práctica o unidad difiere del plan de Ajustes' end;

  select count(*) into v from public.secciones s where s.activa and not exists (select 1 from public.detalle d join public.jugadores j on j.id = d.jugador_id where j.seccion_id = s.id and d.semana = s.semana_actual);
  return query select 'Cada aula tiene registros en su semana actual', case when v = 0 then 'ok' else 'aviso' end, v, case when v = 0 then 'Todas tienen' else 'Hay aulas cuya semana actual no tiene registros: inicia la sesión en Inicio' end;

  select count(*) into v from public.config where clave in ('KahootP1', 'KahootP2', 'KahootP3') and false;
  return query select 'Kahoot: puntos 1.º ≥ 2.º ≥ 3.º', case when public.cfg_num('KahootP1', 1) >= public.cfg_num('KahootP2', 0.5) and public.cfg_num('KahootP2', 0.5) >= public.cfg_num('KahootP3', 0) then 'ok' else 'aviso' end, 0,
    '1.º = ' || public.cfg_num('KahootP1', 1) || ' · 2.º = ' || public.cfg_num('KahootP2', 0.5) || ' · 3.º = ' || public.cfg_num('KahootP3', 0);
end $$;

revoke execute on function public.duelo_mover(bigint, boolean), public.hist_interno(uuid) from anon, authenticated, public;
revoke execute on function public.duelo_puntos(bigint, text), public.historial_puntos(uuid), public.auditoria_puntos() from anon, public;
grant execute on function public.duelo_puntos(bigint, text), public.historial_puntos(uuid), public.auditoria_puntos() to authenticated;
notify pgrst, 'reload schema';
