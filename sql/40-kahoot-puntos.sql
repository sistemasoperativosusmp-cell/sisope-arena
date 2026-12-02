-- SISOPE Arena · Script 40 · Kahoot: 1° = 1 punto, 2° = 0.5, 3° y demás = 0 (el 2° y 3° quedan como medalla 🥈🥉 en Progreso)
update public.config set valor = '1'   where clave = 'KahootP1';
update public.config set valor = '0.5' where clave = 'KahootP2';
update public.config set valor = '0'   where clave = 'KahootP3';
update public.config set valor = '0'   where clave = 'KahootExtra';
notify pgrst, 'reload schema';
select clave, valor from public.config where clave like 'Kahoot%' order by clave;
