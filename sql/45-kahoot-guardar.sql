-- SISOPE Arena · Script 45 · Kahoot interno: guardar puntaje con avisos claros (semana sin registros / nadie presente)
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

revoke execute on function public.kh_guardar(bigint, int) from anon, public;
grant execute on function public.kh_guardar(bigint, int) to authenticated;
notify pgrst, 'reload schema';
