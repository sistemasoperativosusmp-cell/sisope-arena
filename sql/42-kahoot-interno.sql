-- =====================================================================
-- SISOPE Arena · Script 42 · Kahoot interno (en vivo, solo alumnos con cuenta)
-- Se puede volver a ejecutar: no borra sets, preguntas ni partidas.
--   · La docente arma "sets" de preguntas (Kahoot interno → Banco). Tipos: una opción, verdadero/falso
--     (el motor ya admite también selección múltiple y ordenamiento para la fase 2).
--   · En clase inicia un set para su aula: el alumno entra desde su portal y responde desde el móvil.
--   · Puntos como Kahoot: acertar da 500–1000 según la rapidez. El podio sale del total.
--   · Al terminar, "Guardar en la semana" pasa el podio al registro de siempre: 1.º, 2.º, 3.º y el resto "participó".
--   · La respuesta correcta nunca llega al móvil antes de revelarse; todo se califica en el servidor.
-- =====================================================================
create table if not exists public.kh_sets (
  id     bigint generated always as identity primary key,
  nombre text not null,
  semana int,
  creado timestamptz not null default now()
);
create table if not exists public.kh_preguntas (
  id       bigint generated always as identity primary key,
  set_id   bigint not null references public.kh_sets(id) on delete cascade,
  orden    int not null default 0,
  tipo     text not null default 'unica' check (tipo in ('unica', 'vf', 'multi', 'orden')),
  texto    text not null,
  opciones jsonb not null,        -- ["A","B","C","D"]  ·  vf: ["Verdadero","Falso"]
  correcta jsonb not null,        -- unica/vf: 0..3 · multi: [0,2] · orden: [2,0,1,3] (orden correcto de los índices)
  activa   boolean not null default true
);
create index if not exists kh_preg_set_idx on public.kh_preguntas (set_id, orden);

create table if not exists public.kh_juegos (
  id         bigint generated always as identity primary key,
  seccion_id int not null references public.secciones(id) on delete cascade,
  set_id     bigint references public.kh_sets(id) on delete set null,
  nombre     text not null,
  estado     text not null default 'en_curso' check (estado in ('en_curso', 'terminado', 'cancelado')),
  preguntas  bigint[] not null,
  ronda      int not null default 0,          -- 0 = sala de espera, 1..N = preguntas
  ronda_abre timestamptz,
  seg        int not null default 20,
  creado     timestamptz not null default now(),
  jugado     timestamptz
);
alter table public.kh_juegos add column if not exists semana int;          -- semana del set (el puntaje se guarda ahí)
alter table public.kh_juegos add column if not exists guardado timestamptz; -- cuándo se pasó el podio al registro
create index if not exists kh_juegos_sec_idx on public.kh_juegos (seccion_id, estado);
create table if not exists public.kh_jugadores (
  juego_id   bigint not null references public.kh_juegos(id) on delete cascade,
  jugador_id uuid not null references public.jugadores(id) on delete cascade,
  unido      timestamptz not null default now(),
  primary key (juego_id, jugador_id)
);
create table if not exists public.kh_respuestas (
  id         bigint generated always as identity primary key,
  juego_id   bigint not null references public.kh_juegos(id) on delete cascade,
  ronda      int not null,
  jugador_id uuid not null references public.jugadores(id) on delete cascade,
  resp       jsonb not null,
  ok         boolean not null,
  pts        int not null default 0,
  ms         int not null default 0,
  f          int not null default 0,          -- veces que salió de la pantalla durante la pregunta
  creado     timestamptz not null default now(),
  unique (juego_id, ronda, jugador_id)
);

-- Todo es solo de la docente por tabla; el alumno entra únicamente por las funciones de abajo
do $$ declare t text; begin
  foreach t in array array['kh_sets', 'kh_preguntas', 'kh_juegos', 'kh_jugadores', 'kh_respuestas'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('drop policy if exists %I on public.%I', t || '_doc', t);
    execute format('create policy %I on public.%I for all to authenticated using (public.es_docente()) with check (public.es_docente())', t || '_doc', t);
    execute format('grant select, insert, update, delete on public.%I to authenticated', t);
    execute format('revoke all on public.%I from anon', t);
  end loop;
end $$;

-- ---------- Auxiliares (solo los usa la base) ----------
create or replace function public.kh_norm(p_tipo text, j jsonb) returns jsonb language sql immutable as $$
  select case when p_tipo = 'multi' and jsonb_typeof(j) = 'array'
    then coalesce((select jsonb_agg(x order by x) from jsonb_array_elements_text(j) t(x)), '[]'::jsonb) else j end
$$;

create or replace function public.kh_fase(p_id bigint) returns text language sql stable security definer set search_path = public as $$
  select case
    when g.estado <> 'en_curso' then g.estado
    when g.ronda = 0 then 'lobby'
    when ((select count(*) from public.kh_respuestas r where r.juego_id = g.id and r.ronda = g.ronda) >= (select count(*) from public.kh_jugadores j where j.juego_id = g.id)
          and exists (select 1 from public.kh_jugadores j where j.juego_id = g.id))
      or now() > g.ronda_abre + make_interval(secs => g.seg + 2) then 'revelada'
    else 'respondiendo' end
  from public.kh_juegos g where g.id = p_id
$$;

-- Ranking acumulado hasta la ronda p_hasta (incluye a quien aún no suma)
create or replace function public.kh_ranking(p_id bigint, p_hasta int)
returns table (jugador_id uuid, alias text, avatar_url text, pts bigint, ms bigint, pos int)
language sql stable security definer set search_path = public as $$
  select x.jugador_id, x.alias, x.avatar_url, x.pts, x.ms, (row_number() over (order by x.pts desc, x.ms asc, x.alias))::int
  from (
    select j.id as jugador_id, j.alias::text as alias, j.avatar_url::text as avatar_url,
           coalesce(sum(r.pts), 0)::bigint as pts, coalesce(sum(r.ms) filter (where r.ok), 0)::bigint as ms
    from public.kh_jugadores kj join public.jugadores j on j.id = kj.jugador_id
    left join public.kh_respuestas r on r.juego_id = kj.juego_id and r.jugador_id = kj.jugador_id and r.ronda <= p_hasta
    where kj.juego_id = p_id group by j.id, j.alias, j.avatar_url) x
$$;

-- ---------- Docente: crear y conducir ----------
drop function if exists public.kh_crear(bigint, int, int);
create function public.kh_crear(p_set bigint, p_seccion int, p_seg int default 20) returns bigint language plpgsql security definer set search_path = public as $$
declare v_ids bigint[]; v_nom text; v_id bigint; v_sem int;
begin
  if not public.es_docente() then raise exception 'Solo docentes'; end if;
  if exists (select 1 from public.kh_juegos where seccion_id = p_seccion and estado = 'en_curso') then raise exception 'Ya hay un Kahoot en curso en esta aula: termínalo o cancélalo'; end if;
  select nombre, semana into v_nom, v_sem from public.kh_sets where id = p_set;
  if v_nom is null then raise exception 'Set no encontrado'; end if;
  select array_agg(id order by random()) into v_ids from public.kh_preguntas where set_id = p_set and activa;
  if coalesce(array_length(v_ids, 1), 0) < 1 then raise exception 'Este set no tiene preguntas activas'; end if;
  insert into public.kh_juegos (seccion_id, set_id, nombre, preguntas, seg, semana) values (p_seccion, p_set, v_nom, v_ids, greatest(8, least(90, coalesce(p_seg, 20))), v_sem) returning id into v_id;
  return v_id;
end $$;

drop function if exists public.kh_siguiente(bigint);
create function public.kh_siguiente(p_id bigint) returns void language plpgsql security definer set search_path = public as $$
declare g public.kh_juegos%rowtype;
begin
  if not public.es_docente() then raise exception 'Solo docentes'; end if;
  select * into g from public.kh_juegos where id = p_id for update;
  if not found or g.estado <> 'en_curso' then raise exception 'El Kahoot no está en curso'; end if;
  if g.ronda = 0 and not exists (select 1 from public.kh_jugadores where juego_id = p_id) then raise exception 'Aún no entra ningún alumno'; end if;
  if public.kh_fase(p_id) = 'respondiendo' then raise exception 'Espera a que respondan o toca Revelar'; end if;
  if g.ronda < array_length(g.preguntas, 1) then
    update public.kh_juegos set ronda = g.ronda + 1, ronda_abre = now() where id = p_id;
  else
    update public.kh_juegos set estado = 'terminado', jugado = now() where id = p_id;
  end if;
end $$;

drop function if exists public.kh_revelar(bigint);
create function public.kh_revelar(p_id bigint) returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.es_docente() then raise exception 'Solo docentes'; end if;
  if public.kh_fase(p_id) = 'respondiendo' then
    update public.kh_juegos set ronda_abre = now() - make_interval(secs => seg + 5) where id = p_id;
  end if;
end $$;

drop function if exists public.kh_cancelar(bigint);
create function public.kh_cancelar(p_id bigint) returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.es_docente() then raise exception 'Solo docentes'; end if;
  update public.kh_juegos set estado = 'cancelado' where id = p_id and estado = 'en_curso';
end $$;

-- Pasa el podio al registro de siempre (detalle.kahoot_pos): 1.º, 2.º, 3.º; el resto que jugó = participó (99). Ausentes quedan fuera.
drop function if exists public.kh_guardar(bigint, int);
create function public.kh_guardar(p_id bigint, p_semana int default null) returns int language plpgsql security definer set search_path = public as $$
declare g public.kh_juegos%rowtype; v_n int; v_sem int; v_tot int;
begin
  if not public.es_docente() then raise exception 'Solo docentes'; end if;
  select * into g from public.kh_juegos where id = p_id;
  if not found or g.estado <> 'terminado' then raise exception 'El Kahoot aún no termina'; end if;
  v_sem := coalesce(p_semana, g.semana);
  if v_sem is null then raise exception 'Elige la semana donde se guarda el puntaje'; end if;
  select count(*) into v_tot from public.detalle d join public.jugadores j on j.id = d.jugador_id where j.seccion_id = g.seccion_id and d.semana = v_sem;
  if v_tot = 0 then raise exception 'La semana % no tiene registros en esta aula. Abre esa semana en Inicio (o elige otra semana) y guarda de nuevo', v_sem; end if;
  with rk as (select * from public.kh_ranking(p_id, array_length(g.preguntas, 1)))
  update public.detalle d set kahoot_pos = case when rk.pos <= 3 and rk.pts > 0 then rk.pos else 99 end
    from rk where d.jugador_id = rk.jugador_id and d.semana = v_sem and d.asistencia <> 'Ausente';
  get diagnostics v_n = row_count;
  if v_n = 0 then raise exception 'Ninguno de los que jugaron figura como presente en la semana %. Revisa la asistencia de esa semana', v_sem; end if;
  update public.kh_juegos set semana = v_sem, guardado = now() where id = p_id;
  return v_n;
end $$;

drop function if exists public.kh_juego_activo();
create function public.kh_juego_activo() returns table (id bigint, nombre text) language plpgsql stable security definer set search_path = public as $$
declare v_me uuid := public.mi_jugador_id();
begin
  if v_me is null then raise exception 'Solo para alumnos'; end if;
  return query select g.id, g.nombre::text from public.kh_juegos g where g.estado = 'en_curso'
    and g.seccion_id = (select j.seccion_id from public.jugadores j where j.id = v_me) order by g.id desc limit 1;
end $$;

drop function if exists public.kh_unirse(bigint);
create function public.kh_unirse(p_id bigint) returns void language plpgsql security definer set search_path = public as $$
declare v_me uuid := public.mi_jugador_id(); g public.kh_juegos%rowtype;
begin
  if v_me is null then raise exception 'Solo para alumnos'; end if;
  select * into g from public.kh_juegos where id = p_id;
  if not found or g.estado <> 'en_curso' then raise exception 'Este Kahoot ya no está abierto'; end if;
  if g.seccion_id <> (select j.seccion_id from public.jugadores j where j.id = v_me) then raise exception 'Este Kahoot es de otra aula'; end if;
  insert into public.kh_jugadores (juego_id, jugador_id) values (p_id, v_me) on conflict do nothing;
end $$;

drop function if exists public.kh_responder(bigint, jsonb, int);
create function public.kh_responder(p_id bigint, p_resp jsonb, p_f int default 0) returns void language plpgsql security definer set search_path = public as $$
declare v_me uuid := public.mi_jugador_id(); g public.kh_juegos%rowtype; q public.kh_preguntas%rowtype; v_ms int; v_ok boolean; v_n int;
begin
  select * into g from public.kh_juegos where id = p_id for update;
  if not found or v_me is null or not exists (select 1 from public.kh_jugadores where juego_id = p_id and jugador_id = v_me) then raise exception 'No estás en este Kahoot'; end if;
  if g.estado <> 'en_curso' or g.ronda < 1 then raise exception 'El Kahoot no está en curso'; end if;
  if public.kh_fase(p_id) <> 'respondiendo' then raise exception 'Se acabó el tiempo de esta pregunta'; end if;
  select * into q from public.kh_preguntas where id = g.preguntas[g.ronda];
  v_n := jsonb_array_length(q.opciones);
  if q.tipo in ('unica', 'vf') then
    if jsonb_typeof(p_resp) <> 'number' or (p_resp #>> '{}')::int not between 0 and v_n - 1 then raise exception 'Respuesta no válida'; end if;
  elsif q.tipo = 'multi' then
    if jsonb_typeof(p_resp) <> 'array' or jsonb_array_length(p_resp) = 0 or exists (select 1 from jsonb_array_elements_text(p_resp) t(x) where x::int not between 0 and v_n - 1) then raise exception 'Respuesta no válida'; end if;
  else
    if jsonb_typeof(p_resp) <> 'array' or jsonb_array_length(p_resp) <> v_n then raise exception 'Respuesta no válida'; end if;
  end if;
  v_ok := public.kh_norm(q.tipo, p_resp) = public.kh_norm(q.tipo, q.correcta);
  v_ms := least(greatest((extract(epoch from (now() - g.ronda_abre)) * 1000)::int, 0), g.seg * 1000);
  insert into public.kh_respuestas (juego_id, ronda, jugador_id, resp, ok, pts, ms, f)
  values (p_id, g.ronda, v_me, p_resp, v_ok, case when v_ok then round(1000 * (1 - 0.5 * v_ms::numeric / (g.seg * 1000)))::int else 0 end, v_ms, least(greatest(coalesce(p_f, 0), 0), 99))
  on conflict (juego_id, ronda, jugador_id) do nothing;
  if not found then raise exception 'Ya respondiste esta pregunta'; end if;
end $$;

-- ---------- Estado en vivo (docente proyectando y móviles de los alumnos) ----------
drop function if exists public.kh_estado(bigint);
create function public.kh_estado(p_id bigint) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare
  g public.kh_juegos%rowtype; v_me uuid := public.mi_jugador_id(); v_doc boolean := public.es_docente(); v_fase text; v_n int;
  q public.kh_preguntas%rowtype; v_hasta int; v_rev boolean; v_pre jsonb := null; v_cor jsonb := null; v_dist jsonb := null; v_rest numeric := null;
  v_rank jsonb := null; v_top jsonb := null; v_yo jsonb := null; v_un jsonb := null; v_nun int; v_nre int; y record; v_resp jsonb; v_ok boolean; v_pts int;
begin
  select * into g from public.kh_juegos where id = p_id;
  if not found then raise exception 'Kahoot no encontrado'; end if;
  if not v_doc then
    if v_me is null or g.seccion_id <> (select j.seccion_id from public.jugadores j where j.id = v_me) then raise exception 'Este Kahoot es de otra aula'; end if;
  end if;
  v_fase := public.kh_fase(p_id); v_n := array_length(g.preguntas, 1); v_rev := v_fase in ('revelada', 'terminado');
  v_hasta := case v_fase when 'terminado' then v_n when 'revelada' then g.ronda else g.ronda - 1 end;
  select count(*) into v_nun from public.kh_jugadores where juego_id = p_id;
  select count(*) into v_nre from public.kh_respuestas where juego_id = p_id and ronda = g.ronda;
  if g.estado = 'en_curso' and g.ronda >= 1 then
    select * into q from public.kh_preguntas where id = g.preguntas[g.ronda];
    v_pre := jsonb_build_object('id', q.id, 'tipo', q.tipo, 'texto', q.texto, 'opciones', q.opciones);
    if v_fase = 'respondiendo' then v_rest := greatest(0, round((g.seg - extract(epoch from (now() - g.ronda_abre)))::numeric, 1)); end if;
    if v_fase = 'revelada' then
      v_cor := q.correcta;
      if q.tipo in ('unica', 'vf', 'multi') then
        select coalesce(jsonb_agg(c order by i), '[]'::jsonb) into v_dist from (
          select i, (select count(*) from public.kh_respuestas r where r.juego_id = p_id and r.ronda = g.ronda
            and (case when q.tipo = 'multi' then r.resp @> to_jsonb(i) else r.resp = to_jsonb(i) end)) as c
          from generate_series(0, jsonb_array_length(q.opciones) - 1) i) d;
      end if;
    end if;
  end if;
  if g.ronda = 0 and g.estado = 'en_curso' then
    select coalesce(jsonb_agg(jsonb_build_object('alias', a, 'avatar', av) order by a), '[]'::jsonb) into v_un from (select j.alias::text as a, j.avatar_url::text as av from public.kh_jugadores kj join public.jugadores j on j.id = kj.jugador_id where kj.juego_id = p_id) z;
  end if;
  if v_rev then
    select coalesce(jsonb_agg(jsonb_build_object('pos', pos, 'alias', alias, 'avatar', avatar_url, 'pts', pts) order by pos), '[]'::jsonb) into v_rank from public.kh_ranking(p_id, v_hasta) where pos <= 10;
    v_top := (select jsonb_agg(e) from (select e from jsonb_array_elements(v_rank) e limit 5) w);
  end if;
  if not v_doc then
    select * into y from public.kh_ranking(p_id, v_hasta) where jugador_id = v_me;
    select resp, ok, pts into v_resp, v_ok, v_pts from public.kh_respuestas where juego_id = p_id and ronda = g.ronda and jugador_id = v_me;
    v_yo := jsonb_build_object('pos', y.pos, 'total', y.pts, 'respondio', v_resp is not null, 'resp', v_resp,
      'ok', case when v_rev then v_ok end, 'pts', case when v_rev then coalesce(v_pts, 0) end, 'unido', y.jugador_id is not null);
  end if;
  return jsonb_build_object('id', g.id, 'nombre', g.nombre, 'semana', g.semana, 'guardado', g.guardado, 'estado', g.estado, 'fase', v_fase, 'ronda', g.ronda, 'total', v_n, 'seg', g.seg, 'restante', v_rest,
    'soy', case when v_doc then 'docente' else 'alumno' end, 'unidos', v_nun, 'respondieron', v_nre, 'alias_unidos', v_un,
    'pregunta', v_pre, 'correcta', v_cor, 'dist', v_dist, 'ranking', case when v_fase = 'terminado' then v_rank else v_top end, 'yo', v_yo);
end $$;

revoke execute on function public.kh_norm(text, jsonb), public.kh_fase(bigint), public.kh_ranking(bigint, int) from anon, authenticated, public;
revoke execute on function public.kh_crear(bigint, int, int), public.kh_siguiente(bigint), public.kh_revelar(bigint), public.kh_cancelar(bigint), public.kh_guardar(bigint, int),
  public.kh_juego_activo(), public.kh_unirse(bigint), public.kh_responder(bigint, jsonb, int), public.kh_estado(bigint) from anon, public;
grant execute on function public.kh_crear(bigint, int, int), public.kh_siguiente(bigint), public.kh_revelar(bigint), public.kh_cancelar(bigint), public.kh_guardar(bigint, int),
  public.kh_juego_activo(), public.kh_unirse(bigint), public.kh_responder(bigint, jsonb, int), public.kh_estado(bigint) to authenticated;
notify pgrst, 'reload schema';
