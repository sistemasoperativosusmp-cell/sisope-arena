-- 51 · Entrega final marcada en el avance semanal (Proyecto grupal)
-- Se puede ejecutar varias veces. Requiere los scripts 48, 49 y 50.
-- pf_final = true marca la semana en que la consultora cerró su entrega final. Ahí se guardan la solución integral,
-- los costos y las notas individuales de la presentación. Las notas que ya habías puesto quedan marcadas automáticamente.

alter table public.detalle add column if not exists pf_final boolean not null default false;

update public.detalle set pf_final = true
 where not pf_final and (pf_solucion is not null or pf_costos is not null or pf_rol is not null or pf_respuestas is not null
   or pf_r_tecnico is not null or pf_r_analisis is not null or pf_r_investigo is not null);

notify pgrst, 'reload schema';
