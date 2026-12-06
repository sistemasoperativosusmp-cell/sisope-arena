-- 52 · Proyectos por unidad: temas semanales que cada consultora elige
-- Se puede ejecutar varias veces sin problema.
--
-- Cómo funciona
--  · La docente carga los temas (opciones) de cada semana en Ajustes → Proyectos por unidad y los PUBLICA para un aula.
--  · Primera ronda publicada de un aula = modo "velocidad": elige la consultora que toque primero la opción.
--  · Las siguientes rondas = modo "ranking": el orden de turnos se congela al publicar, según el XP de cada consultora
--    (la que va primera elige primero, luego sigue la segunda y así).
--  · Basta con que UN integrante de la consultora elija. Una consultora elige un solo tema por ronda y un tema solo lo tiene una consultora.
--  · Al elegir se guarda como tema del grupo (detalle.tema_grupal) de esa semana para todos los integrantes.

create table if not exists public.proy_opciones (
  id bigint generated always as identity primary key,
  semana int not null references public.semanas(semana) on delete cascade on update cascade,
  nombre text not null check (length(btrim(nombre)) between 2 and 80),
  descripcion text check (descripcion is null or length(descripcion) <= 600),
  dificultad int not null default 2 check (dificultad between 1 and 3),
  orden int not null default 0,
  creado timestamptz not null default now()
);
create index if not exists proy_opciones_semana on public.proy_opciones (semana, orden);

create table if not exists public.proy_rondas (
  id bigint generated always as identity primary key,
  seccion_id int not null references public.secciones(id) on delete cascade,
  semana int not null references public.semanas(semana) on delete cascade on update cascade,
  estado text not null default 'abierta' check (estado in ('abierta', 'cerrada')),
  modo text not null check (modo in ('velocidad', 'ranking')),
  orden jsonb not null default '[]'::jsonb,
  creado timestamptz not null default now(),
  unique (seccion_id, semana)
);

create table if not exists public.proy_elecciones (
  id bigint generated always as identity primary key,
  ronda_id bigint not null references public.proy_rondas(id) on delete cascade,
  opcion_id bigint not null references public.proy_opciones(id) on delete cascade,
  consultora text not null,
  jugador_id uuid references public.jugadores(id) on delete set null,
  manual boolean not null default false,
  creado timestamptz not null default now(),
  unique (ronda_id, opcion_id),
  unique (ronda_id, consultora)
);

alter table public.proy_opciones enable row level security;
alter table public.proy_rondas enable row level security;
alter table public.proy_elecciones enable row level security;

drop policy if exists po_docente on public.proy_opciones;
create policy po_docente on public.proy_opciones for all to authenticated using (public.es_docente()) with check (public.es_docente());
drop policy if exists po_alumno on public.proy_opciones;
create policy po_alumno on public.proy_opciones for select to authenticated
  using (exists (select 1 from public.proy_rondas r where r.semana = proy_opciones.semana and r.seccion_id = public.mi_seccion()));
drop policy if exists pr_docente on public.proy_rondas;
create policy pr_docente on public.proy_rondas for all to authenticated using (public.es_docente()) with check (public.es_docente());
drop policy if exists pr_alumno on public.proy_rondas;
create policy pr_alumno on public.proy_rondas for select to authenticated using (seccion_id = public.mi_seccion());
drop policy if exists pe_docente on public.proy_elecciones;
create policy pe_docente on public.proy_elecciones for all to authenticated using (public.es_docente()) with check (public.es_docente());
drop policy if exists pe_alumno on public.proy_elecciones;
create policy pe_alumno on public.proy_elecciones for select to authenticated
  using (exists (select 1 from public.proy_rondas r where r.id = proy_elecciones.ronda_id and r.seccion_id = public.mi_seccion()));

grant select, insert, update, delete on public.proy_opciones, public.proy_rondas, public.proy_elecciones to authenticated;
grant usage, select on all sequences in schema public to authenticated;
revoke all on public.proy_opciones, public.proy_rondas, public.proy_elecciones from anon;

-- Turno actual (solo modo ranking): primera consultora del orden que aún no eligió
create or replace function public.proy_turno(p_ronda bigint) returns text language sql stable security definer set search_path = public as $$
  select x.v from public.proy_rondas r cross join lateral jsonb_array_elements_text(r.orden) with ordinality as x(v, i)
  where r.id = p_ronda and r.modo = 'ranking' and r.estado = 'abierta'
    and not exists (select 1 from public.proy_elecciones e where e.ronda_id = r.id and e.consultora = x.v)
  order by x.i limit 1 $$;

-- Guarda la elección como tema del grupo de esa semana
create or replace function public.proy_aplicar_tema(p_ronda bigint, p_consultora text, p_tema text) returns void language sql security definer set search_path = public as $$
  update public.detalle d set tema_grupal = p_tema
  from public.proy_rondas r, public.jugadores j
  where r.id = p_ronda and d.semana = r.semana and d.jugador_id = j.id and j.seccion_id = r.seccion_id and j.consultora = p_consultora $$;

-- Docente: publicar (o reabrir) la ronda de una semana para un aula
create or replace function public.proy_publicar(p_seccion int, p_semana int, p_modo text default null) returns bigint
language plpgsql security definer set search_path = public as $$
declare v_id bigint; v_modo text; v_orden jsonb;
begin
  if not public.es_docente() then raise exception 'Solo la docente puede publicar'; end if;
  if not exists (select 1 from public.proy_opciones where semana = p_semana) then raise exception 'Primero agrega al menos un tema a la semana %', p_semana; end if;
  select id into v_id from public.proy_rondas where seccion_id = p_seccion and semana = p_semana;
  if v_id is not null then update public.proy_rondas set estado = 'abierta' where id = v_id; return v_id; end if;
  v_modo := coalesce(nullif(p_modo, ''), case when exists (select 1 from public.proy_rondas where seccion_id = p_seccion) then 'ranking' else 'velocidad' end);
  if v_modo not in ('velocidad', 'ranking') then raise exception 'Modo no válido'; end if;
  select coalesce(jsonb_agg(t.c order by t.xp desc, t.c), '[]'::jsonb) into v_orden from (
    select j.consultora as c, coalesce(sum(public.puntos(d)), 0) as xp
    from public.jugadores j left join public.detalle d on d.jugador_id = j.id
    where j.seccion_id = p_seccion and j.activo and j.consultora is not null group by j.consultora) t;
  if jsonb_array_length(v_orden) = 0 then raise exception 'Esta aula aún no tiene consultoras armadas'; end if;
  insert into public.proy_rondas (seccion_id, semana, modo, orden) values (p_seccion, p_semana, v_modo, v_orden) returning id into v_id;
  return v_id;
end $$;

-- Docente: cerrar / reabrir
create or replace function public.proy_estado_ronda(p_ronda bigint, p_estado text) returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.es_docente() then raise exception 'Solo la docente'; end if;
  if p_estado not in ('abierta', 'cerrada') then raise exception 'Estado no válido'; end if;
  update public.proy_rondas set estado = p_estado where id = p_ronda;
end $$;

-- Docente: retirar la publicación (borra la ronda y los temas que ya se habían asignado)
create or replace function public.proy_retirar(p_ronda bigint) returns void language plpgsql security definer set search_path = public as $$
declare e record;
begin
  if not public.es_docente() then raise exception 'Solo la docente'; end if;
  for e in select pe.consultora, o.nombre from public.proy_elecciones pe join public.proy_opciones o on o.id = pe.opcion_id where pe.ronda_id = p_ronda loop
    perform public.proy_aplicar_tema(p_ronda, e.consultora, null);
  end loop;
  delete from public.proy_rondas where id = p_ronda;
end $$;

-- Docente: saltar el turno actual (esa consultora pasa al final de la cola)
create or replace function public.proy_saltar(p_ronda bigint) returns void language plpgsql security definer set search_path = public as $$
declare t text;
begin
  if not public.es_docente() then raise exception 'Solo la docente'; end if;
  t := public.proy_turno(p_ronda); if t is null then raise exception 'No hay turno que saltar'; end if;
  update public.proy_rondas r set orden = (select jsonb_agg(x.v order by (x.v = t), x.i) from jsonb_array_elements_text(r.orden) with ordinality x(v, i)) where r.id = p_ronda;
end $$;

-- Docente: asignar un tema a una consultora (por si no alcanzó a elegir)
create or replace function public.proy_asignar(p_ronda bigint, p_consultora text, p_opcion bigint) returns void language plpgsql security definer set search_path = public as $$
declare r public.proy_rondas; o public.proy_opciones;
begin
  if not public.es_docente() then raise exception 'Solo la docente'; end if;
  select * into r from public.proy_rondas where id = p_ronda; if r.id is null then raise exception 'Ronda no encontrada'; end if;
  select * into o from public.proy_opciones where id = p_opcion and semana = r.semana; if o.id is null then raise exception 'Ese tema no es de esta semana'; end if;
  if exists (select 1 from public.proy_elecciones where ronda_id = p_ronda and consultora = p_consultora) then raise exception '% ya tiene tema; deshaz su elección primero', p_consultora; end if;
  if exists (select 1 from public.proy_elecciones where ronda_id = p_ronda and opcion_id = p_opcion) then raise exception 'Ese tema ya fue tomado'; end if;
  insert into public.proy_elecciones (ronda_id, opcion_id, consultora, manual) values (p_ronda, p_opcion, p_consultora, true);
  perform public.proy_aplicar_tema(p_ronda, p_consultora, o.nombre);
end $$;

-- Docente: deshacer una elección
create or replace function public.proy_deshacer(p_eleccion bigint) returns void language plpgsql security definer set search_path = public as $$
declare e public.proy_elecciones;
begin
  if not public.es_docente() then raise exception 'Solo la docente'; end if;
  select * into e from public.proy_elecciones where id = p_eleccion; if e.id is null then return; end if;
  delete from public.proy_elecciones where id = p_eleccion;
  perform public.proy_aplicar_tema(e.ronda_id, e.consultora, null);
end $$;

-- Alumno: elegir el tema para su consultora (atómico)
create or replace function public.proy_elegir(p_ronda bigint, p_opcion bigint) returns text language plpgsql security definer set search_path = public as $$
declare me public.jugadores; r public.proy_rondas; o public.proy_opciones; t text;
begin
  select * into me from public.jugadores where id = public.mi_jugador_id() and activo;
  if me.id is null then raise exception 'Tu cuenta no está vinculada a un jugador'; end if;
  if me.consultora is null then raise exception 'Aún no perteneces a una consultora'; end if;
  select * into r from public.proy_rondas where id = p_ronda and seccion_id = me.seccion_id for update;
  if r.id is null then raise exception 'Esta ronda no es de tu aula'; end if;
  if r.estado <> 'abierta' then raise exception 'La elección ya está cerrada'; end if;
  if exists (select 1 from public.proy_elecciones where ronda_id = r.id and consultora = me.consultora) then raise exception 'Tu consultora ya eligió su tema'; end if;
  if r.modo = 'ranking' then
    t := public.proy_turno(r.id);
    if t is distinct from me.consultora then raise exception 'Aún no es el turno de tu consultora (turno de %)', coalesce(t, '—'); end if;
  end if;
  select * into o from public.proy_opciones where id = p_opcion and semana = r.semana; if o.id is null then raise exception 'Ese tema no es de esta ronda'; end if;
  if exists (select 1 from public.proy_elecciones where ronda_id = r.id and opcion_id = p_opcion) then raise exception 'Ese tema ya fue tomado por otra consultora'; end if;
  insert into public.proy_elecciones (ronda_id, opcion_id, consultora, jugador_id) values (r.id, p_opcion, me.consultora, me.id);
  perform public.proy_aplicar_tema(r.id, me.consultora, o.nombre);
  return o.nombre;
end $$;

-- Estado de las rondas de un aula (alumno: la suya; docente: la que indique)
create or replace function public.proy_estado(p_seccion int default null) returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_sec int; me public.jugadores; res jsonb;
begin
  select * into me from public.jugadores where id = public.mi_jugador_id();
  v_sec := case when public.es_docente() and p_seccion is not null then p_seccion else me.seccion_id end;
  if v_sec is null then return '[]'::jsonb; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
    'ronda_id', r.id, 'semana', r.semana, 'estado', r.estado, 'modo', r.modo,
    'tema_semana', s.tema, 'unidad', s.unidad,
    'turno', public.proy_turno(r.id),
    'mi_consultora', case when public.es_docente() and p_seccion is not null then null else me.consultora end,
    'orden', (select coalesce(jsonb_agg(jsonb_build_object('consultora', x.v, 'eleccion_id', e.id, 'tema', o.nombre, 'manual', e.manual) order by x.i), '[]'::jsonb)
              from jsonb_array_elements_text(r.orden) with ordinality x(v, i)
              left join public.proy_elecciones e on e.ronda_id = r.id and e.consultora = x.v left join public.proy_opciones o on o.id = e.opcion_id),
    'opciones', (select coalesce(jsonb_agg(jsonb_build_object('id', o.id, 'nombre', o.nombre, 'descripcion', o.descripcion, 'dificultad', o.dificultad, 'tomada_por', e.consultora) order by o.orden, o.id), '[]'::jsonb)
                 from public.proy_opciones o left join public.proy_elecciones e on e.ronda_id = r.id and e.opcion_id = o.id where o.semana = r.semana)
  ) order by r.semana desc), '[]'::jsonb) into res
  from public.proy_rondas r join public.semanas s on s.semana = r.semana where r.seccion_id = v_sec;
  return res;
end $$;

-- Si un equipo cambia el nombre de su consultora, su elección y el orden de turnos lo acompañan
create or replace function public.proy_renombrar() returns trigger language plpgsql security definer set search_path = public as $$
begin
  if old.consultora is not null and new.consultora is distinct from old.consultora
     and not exists (select 1 from public.jugadores where seccion_id = new.seccion_id and consultora = old.consultora and activo and id <> new.id) then
    update public.proy_elecciones e set consultora = new.consultora from public.proy_rondas r where e.ronda_id = r.id and r.seccion_id = new.seccion_id and e.consultora = old.consultora;
    update public.proy_rondas r set orden = (select coalesce(jsonb_agg(case when x.v = old.consultora then new.consultora else x.v end order by x.i), '[]'::jsonb) from jsonb_array_elements_text(r.orden) with ordinality x(v, i))
      where r.seccion_id = new.seccion_id and r.orden ? old.consultora;
  end if;
  return new;
end $$;
drop trigger if exists trg_proy_renombrar on public.jugadores;
create trigger trg_proy_renombrar after update of consultora on public.jugadores for each row execute function public.proy_renombrar();

revoke execute on function public.proy_turno(bigint), public.proy_aplicar_tema(bigint, text, text), public.proy_renombrar() from anon, authenticated, public;
revoke execute on function public.proy_publicar(int, int, text), public.proy_estado_ronda(bigint, text), public.proy_retirar(bigint), public.proy_saltar(bigint),
  public.proy_asignar(bigint, text, bigint), public.proy_deshacer(bigint), public.proy_elegir(bigint, bigint), public.proy_estado(int) from anon, public;
grant execute on function public.proy_publicar(int, int, text), public.proy_estado_ronda(bigint, text), public.proy_retirar(bigint), public.proy_saltar(bigint),
  public.proy_asignar(bigint, text, bigint), public.proy_deshacer(bigint), public.proy_elegir(bigint, bigint), public.proy_estado(int) to authenticated;
notify pgrst, 'reload schema';
