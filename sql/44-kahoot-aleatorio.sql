-- SISOPE Arena · Script 44 · Kahoot interno: el orden de las preguntas se sortea en cada partida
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

revoke execute on function public.kh_crear(bigint, int, int) from anon, public;
grant execute on function public.kh_crear(bigint, int, int) to authenticated;
notify pgrst, 'reload schema';
