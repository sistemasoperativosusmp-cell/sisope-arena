-- =====================================================================
-- SISOPE Arena · Script 41 · Duelos entre compañeros
-- Se puede volver a ejecutar: no borra duelos ni respuestas.
--   · Un alumno RETA a un compañero de su aula; el duelo queda "programado" para la siguiente clase.
--   · En clase la docente lo abre y proyecta: 3 rondas, la misma pregunta para los dos, cada uno responde desde su móvil.
--   · Gana quien acierte más. Empate = nadie pierde nada. El perdedor paga la apuesta (0.5 por defecto) al ganador.
--   · Los puntos quedan PENDIENTES: la docente los aprueba o rechaza en Progreso (no se mueven solos).
--   · Las preguntas salen del banco "Quiz de misión" (Ajustes). La respuesta correcta nunca llega al móvil antes de revelarse.
--   · Reglas anti-abuso: 1 reto por semana, no repetir al mismo rival en 4 semanas, un compañero admite máx. 2 duelos pendientes.
-- Ajustes opcionales en la tabla config: DueloApuesta (0.5) y DueloSegundos (25).
-- =====================================================================
insert into public.config (clave, valor, descripcion) values
  ('DueloApuesta', '0.5', 'Puntos que se juegan en cada duelo (el perdedor se los paga al ganador, si la docente lo aprueba)'),
  ('DueloSegundos', '25', 'Segundos para responder cada ronda del duelo')
on conflict (clave) do nothing;

create table if not exists public.duelos (
  id            bigint generated always as identity primary key,
  seccion_id    int  not null references public.secciones(id) on delete cascade,
  retador_id    uuid not null references public.jugadores(id) on delete cascade,
  retado_id     uuid not null references public.jugadores(id) on delete cascade,
  semana        int  not null,
  apuesta       numeric(3,1) not null default 0.5 check (apuesta between 0 and 3),
  estado        text not null default 'programado' check (estado in ('programado', 'en_curso', 'terminado', 'cancelado')),
  preguntas     bigint[] not null default '{}',
  ronda         int  not null default 0 check (ronda between 0 and 3),   -- 0 = sala de espera (VS), 1..3 = rondas
  ronda_abre    timestamptz,
  acierta_retador int,
  acierta_retado  int,
  ganador_id    uuid references public.jugadores(id) on delete set null,
  puntos_estado text not null default 'pendiente' check (puntos_estado in ('pendiente', 'aprobado', 'rechazado', 'sin_cambio')),
  creado        timestamptz not null default now(),
  jugado        timestamptz,
  check (retador_id <> retado_id)
);
create index if not exists duelos_seccion_idx on public.duelos (seccion_id, estado);
create index if not exists duelos_retador_idx on public.duelos (retador_id);
create index if not exists duelos_retado_idx on public.duelos (retado_id);

create table if not exists public.duelo_respuestas (
  id         bigint generated always as identity primary key,
  duelo_id   bigint not null references public.duelos(id) on delete cascade,
  ronda      int  not null check (ronda between 1 and 3),
  jugador_id uuid not null references public.jugadores(id) on delete cascade,
  op         int  not null check (op between 0 and 3),
  ok         boolean not null,
  ms         int  not null default 0,
  f          int  not null default 0,      -- veces que salió de la pantalla durante la ronda
  creado     timestamptz not null default now(),
  unique (duelo_id, ronda, jugador_id)
);

alter table public.duelos enable row level security;
alter table public.duelo_respuestas enable row level security;
drop policy if exists duelos_ver on public.duelos;
create policy duelos_ver on public.duelos for select to authenticated
  using (public.es_docente() or retador_id = public.mi_jugador_id() or retado_id = public.mi_jugador_id());
drop policy if exists duelos_doc on public.duelos;
create policy duelos_doc on public.duelos for all to authenticated using (public.es_docente()) with check (public.es_docente());
drop policy if exists duelo_resp_doc on public.duelo_respuestas;
create policy duelo_resp_doc on public.duelo_respuestas for all to authenticated using (public.es_docente()) with check (public.es_docente());
grant select, insert, update, delete on public.duelos, public.duelo_respuestas to authenticated;
revoke all on public.duelos, public.duelo_respuestas from anon;

-- ---------- Auxiliares (solo los usa la base) ----------
create or replace function public.duelo_seg() returns int language sql stable security definer set search_path = public as $$
  select greatest(10, least(120, public.cfg_num('DueloSegundos', 25)::int))
$$;

-- Fase calculada: programado | lobby | respondiendo | revelada | terminado | cancelado
create or replace function public.duelo_fase(p_id bigint) returns text language sql stable security definer set search_path = public as $$
  select case
    when d.estado <> 'en_curso' then d.estado
    when d.ronda = 0 then 'lobby'
    when (select count(*) from public.duelo_respuestas r where r.duelo_id = d.id and r.ronda = d.ronda) >= 2
      or now() > d.ronda_abre + make_interval(secs => public.duelo_seg() + 2) then 'revelada'
    else 'respondiendo' end
  from public.duelos d where d.id = p_id
$$;

create or replace function public.duelo_cerrar(p_id bigint) returns void language plpgsql security definer set search_path = public as $$
declare d public.duelos%rowtype; a int; b int; g uuid; v_rival text;
begin
  select * into d from public.duelos where id = p_id for update;
  select count(*) filter (where jugador_id = d.retador_id and ok), count(*) filter (where jugador_id = d.retado_id and ok)
    into a, b from public.duelo_respuestas where duelo_id = p_id;
  g := case when a > b then d.retador_id when b > a then d.retado_id end;
  update public.duelos set estado = 'terminado', acierta_retador = a, acierta_retado = b, ganador_id = g,
    puntos_estado = case when g is null then 'sin_cambio' else 'pendiente' end, jugado = now() where id = p_id;
  if g is not null then
    select alias into v_rival from public.jugadores where id = case when g = d.retador_id then d.retado_id else d.retador_id end;
    insert into public.medallas (jugador_id, semana, tipo, nota) values (g, d.semana, 'duelo', 'Duelo ganado a ' || coalesce(v_rival, 'un compañero'));
  end if;
end $$;

-- ---------- Alumno: compañeros a los que puede retar ----------
drop function if exists public.companeros_duelo();
create function public.companeros_duelo()
returns table (id uuid, alias text, avatar_url text, reciente boolean, pendientes int)
language plpgsql stable security definer set search_path = public as $$
declare v_me uuid := public.mi_jugador_id(); v_sec int; v_sem int;
begin
  if v_me is null then raise exception 'Solo para alumnos'; end if;
  select j.seccion_id, coalesce(s.semana_actual, 1) into v_sec, v_sem from public.jugadores j left join public.secciones s on s.id = j.seccion_id where j.id = v_me;
  return query
    select j.id, j.alias::text, j.avatar_url::text,
      exists (select 1 from public.duelos d where d.estado <> 'cancelado' and d.semana > v_sem - 4
              and ((d.retador_id = v_me and d.retado_id = j.id) or (d.retador_id = j.id and d.retado_id = v_me))),
      (select count(*)::int from public.duelos d where d.retado_id = j.id and d.estado = 'programado')
    from public.jugadores j where j.activo and j.seccion_id = v_sec and j.id <> v_me order by j.alias;
end $$;

-- ---------- Alumno: retar ----------
drop function if exists public.duelo_retar(uuid);
create function public.duelo_retar(p_retado uuid) returns bigint language plpgsql security definer set search_path = public as $$
declare v_me uuid := public.mi_jugador_id(); v_sec int; v_sem int; v_id bigint;
begin
  if v_me is null then raise exception 'Solo para alumnos'; end if;
  select j.seccion_id, coalesce(s.semana_actual, 1) into v_sec, v_sem from public.jugadores j left join public.secciones s on s.id = j.seccion_id where j.id = v_me;
  if v_sec is null then raise exception 'Todavía no tienes aula asignada'; end if;
  if p_retado is null or p_retado = v_me then raise exception 'Elige a un compañero'; end if;
  if not exists (select 1 from public.jugadores where id = p_retado and activo and seccion_id = v_sec) then raise exception 'Ese compañero no es de tu aula'; end if;
  if exists (select 1 from public.duelos where retador_id = v_me and semana = v_sem and estado <> 'cancelado') then raise exception 'Ya retaste a alguien esta semana: un duelo por semana'; end if;
  if exists (select 1 from public.duelos d where d.estado <> 'cancelado' and d.semana > v_sem - 4
             and ((d.retador_id = v_me and d.retado_id = p_retado) or (d.retador_id = p_retado and d.retado_id = v_me))) then
    raise exception 'Ya se enfrentaron hace poco: reta a otro compañero';
  end if;
  if (select count(*) from public.duelos where retado_id = p_retado and estado = 'programado') >= 2 then raise exception 'Ese compañero ya tiene 2 duelos pendientes: reta a otro'; end if;
  insert into public.duelos (seccion_id, retador_id, retado_id, semana, apuesta)
  values (v_sec, v_me, p_retado, v_sem, public.cfg_num('DueloApuesta', 0.5)) returning id into v_id;
  return v_id;
end $$;

-- ---------- Alumno: mis duelos ----------
drop function if exists public.mis_duelos();
create function public.mis_duelos()
returns table (id bigint, estado text, semana int, apuesta numeric, soy_retador boolean, rival_alias text, rival_avatar text,
               ganador text, mis_aciertos int, rival_aciertos int, puntos_estado text, creado timestamptz)
language plpgsql stable security definer set search_path = public as $$
declare v_me uuid := public.mi_jugador_id();
begin
  if v_me is null then raise exception 'Solo para alumnos'; end if;
  return query
    select d.id, d.estado::text, d.semana, d.apuesta, d.retador_id = v_me,
      r.alias::text, r.avatar_url::text,
      (case when d.estado <> 'terminado' then null when d.ganador_id is null then 'empate' when d.ganador_id = v_me then 'yo' else 'rival' end)::text,
      (case when d.retador_id = v_me then d.acierta_retador else d.acierta_retado end),
      (case when d.retador_id = v_me then d.acierta_retado else d.acierta_retador end),
      d.puntos_estado::text, d.creado
    from public.duelos d join public.jugadores r on r.id = case when d.retador_id = v_me then d.retado_id else d.retador_id end
    where d.retador_id = v_me or d.retado_id = v_me
    order by d.creado desc limit 40;
end $$;

-- ---------- Alumno: cancelar mi reto (antes de la clase) · Docente: cancelar cualquiera ----------
drop function if exists public.duelo_cancelar(bigint);
create function public.duelo_cancelar(p_id bigint) returns void language plpgsql security definer set search_path = public as $$
declare d public.duelos%rowtype;
begin
  select * into d from public.duelos where id = p_id for update;
  if not found then raise exception 'Duelo no encontrado'; end if;
  if public.es_docente() then
    if d.estado not in ('programado', 'en_curso') then raise exception 'Este duelo ya terminó'; end if;
  elsif d.retador_id = public.mi_jugador_id() then
    if d.estado <> 'programado' then raise exception 'Solo se cancela antes de empezar'; end if;
  else raise exception 'No puedes cancelar este duelo'; end if;
  update public.duelos set estado = 'cancelado' where id = p_id;
end $$;

-- ---------- Docente: lista de duelos (p_seccion nulo = todas las aulas) ----------
drop function if exists public.duelos_docente(int);
create function public.duelos_docente(p_seccion int default null)
returns table (id bigint, seccion_id int, estado text, semana int, apuesta numeric,
               retador_id uuid, retador_alias text, retador_nombre text, retado_id uuid, retado_alias text, retado_nombre text,
               ronda int, ganador_id uuid, acierta_retador int, acierta_retado int, puntos_estado text, creado timestamptz, jugado timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.es_docente() then raise exception 'Solo docentes'; end if;
  return query
    select d.id, d.seccion_id, d.estado::text, d.semana, d.apuesta,
      a.id, a.alias::text, a.nombre::text, b.id, b.alias::text, b.nombre::text,
      d.ronda, d.ganador_id, d.acierta_retador, d.acierta_retado, d.puntos_estado::text, d.creado, d.jugado
    from public.duelos d join public.jugadores a on a.id = d.retador_id join public.jugadores b on b.id = d.retado_id
    where p_seccion is null or d.seccion_id = p_seccion
    order by d.creado desc limit 300;
end $$;

-- ---------- Docente: conducir el duelo en clase ----------
drop function if exists public.duelo_abrir(bigint);
create function public.duelo_abrir(p_id bigint) returns void language plpgsql security definer set search_path = public as $$
declare d public.duelos%rowtype; v_sem int; v_ids bigint[];
begin
  if not public.es_docente() then raise exception 'Solo docentes'; end if;
  select * into d from public.duelos where id = p_id for update;
  if not found then raise exception 'Duelo no encontrado'; end if;
  if d.estado = 'en_curso' then return; end if;
  if d.estado <> 'programado' then raise exception 'Este duelo ya no se puede abrir'; end if;
  if exists (select 1 from public.duelos where seccion_id = d.seccion_id and estado = 'en_curso') then raise exception 'Ya hay un duelo en curso en esta aula: termínalo o cancélalo'; end if;
  select coalesce(semana_actual, 1) into v_sem from public.secciones where id = d.seccion_id;
  select array_agg(x.id) into v_ids from (
    select q.id from public.mq_preguntas q where q.activa and (q.semana is null or q.semana <= coalesce(v_sem, 20)) order by random() limit 3) x;
  if coalesce(array_length(v_ids, 1), 0) < 3 then raise exception 'Faltan preguntas: carga al menos 3 en Ajustes → Quiz de misión'; end if;
  update public.duelos set estado = 'en_curso', preguntas = v_ids, ronda = 0, ronda_abre = now() where id = p_id;
end $$;

drop function if exists public.duelo_siguiente(bigint);
create function public.duelo_siguiente(p_id bigint) returns void language plpgsql security definer set search_path = public as $$
declare d public.duelos%rowtype; v_fase text;
begin
  if not public.es_docente() then raise exception 'Solo docentes'; end if;
  select * into d from public.duelos where id = p_id for update;
  if not found or d.estado <> 'en_curso' then raise exception 'El duelo no está en curso'; end if;
  v_fase := public.duelo_fase(p_id);
  if v_fase = 'respondiendo' then raise exception 'Espera a que respondan o toca Revelar'; end if;
  if d.ronda < 3 then
    update public.duelos set ronda = d.ronda + 1, ronda_abre = now() where id = p_id;
  else
    perform public.duelo_cerrar(p_id);
  end if;
end $$;

drop function if exists public.duelo_revelar(bigint);
create function public.duelo_revelar(p_id bigint) returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.es_docente() then raise exception 'Solo docentes'; end if;
  if public.duelo_fase(p_id) = 'respondiendo' then
    update public.duelos set ronda_abre = now() - make_interval(secs => public.duelo_seg() + 5) where id = p_id;
  end if;
end $$;

-- Docente: aprobar o rechazar los puntos de un duelo ya terminado
drop function if exists public.duelo_puntos(bigint, text);
create function public.duelo_puntos(p_id bigint, p_estado text) returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.es_docente() then raise exception 'Solo docentes'; end if;
  if p_estado not in ('pendiente', 'aprobado', 'rechazado') then raise exception 'Estado no válido'; end if;
  update public.duelos set puntos_estado = p_estado where id = p_id and estado = 'terminado' and ganador_id is not null;
  if not found then raise exception 'Ese duelo no tiene puntos que decidir'; end if;
end $$;

-- ---------- Estado en vivo (lo consultan la pantalla proyectada y los móviles de los dos duelistas) ----------
drop function if exists public.duelo_estado(bigint);
create function public.duelo_estado(p_id bigint) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  d public.duelos%rowtype; v_me uuid := public.mi_jugador_id(); v_soy text; v_fase text; v_seg int := public.duelo_seg();
  a public.jugadores%rowtype; b public.jugadores%rowtype; q record; v_rev boolean; v_ma int; v_mb int;
  v_pre jsonb := null; v_rest numeric := null; v_cor int := null;
  v_oa int := null; v_ob int := null; v_ya boolean := false; v_yb boolean := false;
begin
  select * into d from public.duelos where id = p_id;
  if not found then raise exception 'Duelo no encontrado'; end if;
  if public.es_docente() then v_soy := 'docente';
  elsif d.retador_id = v_me then v_soy := 'retador';
  elsif d.retado_id = v_me then v_soy := 'retado';
  else raise exception 'No participas en este duelo'; end if;
  v_fase := public.duelo_fase(p_id);
  v_rev := v_fase in ('revelada', 'terminado');
  select * into a from public.jugadores where id = d.retador_id;
  select * into b from public.jugadores where id = d.retado_id;
  select count(*) filter (where r.jugador_id = d.retador_id and r.ok), count(*) filter (where r.jugador_id = d.retado_id and r.ok)
    into v_ma, v_mb from public.duelo_respuestas r where r.duelo_id = d.id and (r.ronda < d.ronda or v_rev or d.estado = 'terminado');
  if d.estado = 'en_curso' and d.ronda >= 1 then
    select qq.texto, qq.opciones, qq.correcta into q from public.mq_preguntas qq where qq.id = d.preguntas[d.ronda];
    v_pre := jsonb_build_object('texto', q.texto, 'opciones', q.opciones);
    if v_fase = 'respondiendo' then v_rest := greatest(0, round((v_seg - extract(epoch from (now() - d.ronda_abre)))::numeric, 1)); end if;
    if v_fase = 'revelada' then v_cor := q.correcta; end if;
    select r.op, true into v_oa, v_ya from public.duelo_respuestas r where r.duelo_id = d.id and r.ronda = d.ronda and r.jugador_id = d.retador_id;
    select r.op, true into v_ob, v_yb from public.duelo_respuestas r where r.duelo_id = d.id and r.ronda = d.ronda and r.jugador_id = d.retado_id;
    v_ya := coalesce(v_ya, false); v_yb := coalesce(v_yb, false);
  end if;
  return jsonb_build_object(
    'id', d.id, 'soy', v_soy, 'estado', d.estado, 'fase', v_fase, 'ronda', d.ronda, 'rondas', 3, 'seg', v_seg, 'restante', v_rest,
    'apuesta', d.apuesta,
    'retador', jsonb_build_object('alias', a.alias, 'avatar', a.avatar_url, 'aciertos', v_ma),
    'retado', jsonb_build_object('alias', b.alias, 'avatar', b.avatar_url, 'aciertos', v_mb),
    'pregunta', v_pre,
    'respondio', jsonb_build_object('retador', v_ya, 'retado', v_yb),
    'mi_op', case v_soy when 'retador' then v_oa when 'retado' then v_ob else null end,
    'correcta', v_cor,
    'op_retador', case when v_fase = 'revelada' then v_oa end,
    'op_retado', case when v_fase = 'revelada' then v_ob end,
    'ganador', case when d.estado <> 'terminado' then null when d.ganador_id is null then 'empate' when d.ganador_id = d.retador_id then 'retador' else 'retado' end,
    'puntos_estado', d.puntos_estado
  );
end $$;

-- ---------- Duelista: responder la ronda en curso (se califica en el servidor) ----------
drop function if exists public.duelo_responder(bigint, int, int);
create function public.duelo_responder(p_id bigint, p_op int, p_f int default 0) returns void language plpgsql security definer set search_path = public as $$
declare d public.duelos%rowtype; v_me uuid := public.mi_jugador_id(); v_cor int;
begin
  select * into d from public.duelos where id = p_id for update;
  if not found or v_me is null or v_me not in (d.retador_id, d.retado_id) then raise exception 'No participas en este duelo'; end if;
  if d.estado <> 'en_curso' or d.ronda < 1 then raise exception 'El duelo no está en curso'; end if;
  if public.duelo_fase(p_id) <> 'respondiendo' then raise exception 'Se acabó el tiempo de esta ronda'; end if;
  if p_op is null or p_op not between 0 and 3 then raise exception 'Respuesta no válida'; end if;
  select correcta into v_cor from public.mq_preguntas where id = d.preguntas[d.ronda];
  insert into public.duelo_respuestas (duelo_id, ronda, jugador_id, op, ok, ms, f)
  values (d.id, d.ronda, v_me, p_op, p_op = v_cor, least(greatest((extract(epoch from (now() - d.ronda_abre)) * 1000)::int, 0), 600000), least(greatest(coalesce(p_f, 0), 0), 99))
  on conflict (duelo_id, ronda, jugador_id) do nothing;
  if not found then raise exception 'Ya respondiste esta ronda'; end if;
end $$;

revoke execute on function public.duelo_seg(), public.duelo_fase(bigint), public.duelo_cerrar(bigint) from anon, authenticated, public;
revoke execute on function public.companeros_duelo(), public.duelo_retar(uuid), public.mis_duelos(), public.duelo_cancelar(bigint), public.duelos_docente(int),
  public.duelo_abrir(bigint), public.duelo_siguiente(bigint), public.duelo_revelar(bigint), public.duelo_puntos(bigint, text),
  public.duelo_estado(bigint), public.duelo_responder(bigint, int, int) from anon, public;
grant execute on function public.companeros_duelo(), public.duelo_retar(uuid), public.mis_duelos(), public.duelo_cancelar(bigint), public.duelos_docente(int),
  public.duelo_abrir(bigint), public.duelo_siguiente(bigint), public.duelo_revelar(bigint), public.duelo_puntos(bigint, text),
  public.duelo_estado(bigint), public.duelo_responder(bigint, int, int) to authenticated;
notify pgrst, 'reload schema';
