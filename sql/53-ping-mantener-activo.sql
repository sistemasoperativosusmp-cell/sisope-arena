-- 53 · Función mínima para que una tarea automática mantenga activo el proyecto (plan Free).
-- Ejecutar en Supabase → SQL Editor. Se puede repetir sin problema.
create or replace function public.ping()
returns text
language sql
stable
security invoker
as $$ select 'ok ' || now()::text $$;

grant execute on function public.ping() to anon, authenticated;
notify pgrst, 'reload schema';
