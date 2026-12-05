-- SISOPE Arena · Script 46 · Los sets de Kahoot quedan asociados al plan de semanas (Ajustes → Semanas y temas)
-- Se puede volver a ejecutar. Si algún set tenía una semana que no existe en el plan, queda "sin semana" para que la elijas.
update public.kh_sets set semana = null where semana is not null and semana not in (select semana from public.semanas);
alter table public.kh_sets drop constraint if exists kh_sets_semana_fk;
alter table public.kh_sets add constraint kh_sets_semana_fk foreign key (semana) references public.semanas(semana) on update cascade on delete set null;
notify pgrst, 'reload schema';
