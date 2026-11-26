-- ============================================================================
-- El buscador encuentra negocios y personas, aunque no tengan publicaciones
-- ============================================================================
-- Hasta ahora los locales y las personas del buscador salian de las
-- publicaciones: un local sin nada publicado, o alguien que todavia no
-- publico, no se podia encontrar. Con el catalogo vacio no se encontraba a
-- nadie. Estas dos funciones buscan directo:
--
--   · buscar_locales: en `locales_publicos`, por nombre, descripcion,
--     categoria o nombre de quien lo tiene.
--   · buscar_personas: en `perfiles_publicos`, por nombre.
--
-- Igual que buscar_publicaciones: sin distinguir mayusculas ni acentos
-- (texto_buscable), desde dos letras, y solo para cuentas con sesion.
-- Invoker: devuelven filas de las vistas publicas, que ya dejan salir solo
-- lo que cualquiera puede ver (el whatsapp no esta ahi).
-- ============================================================================

begin;

create or replace function public.buscar_locales(p_texto text)
returns setof public.locales_publicos
language sql
stable
security invoker
set search_path = ''
as $$
  with consulta as (
    select public.texto_buscable(btrim(p_texto)) as texto
  )
  select l.*
    from public.locales_publicos l
    cross join consulta c
   where char_length(c.texto) >= 2
     and (
          strpos(public.texto_buscable(l.name), c.texto) > 0
       or strpos(public.texto_buscable(l.description), c.texto) > 0
       or strpos(public.texto_buscable(l.categoria_nombre), c.texto) > 0
       or strpos(public.texto_buscable(l.vendedor_nombre), c.texto) > 0
     )
   order by l.is_open desc, l.view_count desc nulls last, l.name
   limit 30;
$$;

revoke execute on function public.buscar_locales(text) from public, anon;
grant execute on function public.buscar_locales(text) to authenticated;

create or replace function public.buscar_personas(p_texto text)
returns setof public.perfiles_publicos
language sql
stable
security invoker
set search_path = ''
as $$
  with consulta as (
    select public.texto_buscable(btrim(p_texto)) as texto
  )
  select p.*
    from public.perfiles_publicos p
    cross join consulta c
   where char_length(c.texto) >= 2
     and coalesce(btrim(p.full_name), '') <> ''
     and strpos(public.texto_buscable(p.full_name), c.texto) > 0
   order by
     -- Primero quien empieza con lo buscado ("ana" antes que "mariana").
     strpos(public.texto_buscable(p.full_name), c.texto) = 1 desc,
     p.full_name
   limit 20;
$$;

revoke execute on function public.buscar_personas(text) from public, anon;
grant execute on function public.buscar_personas(text) to authenticated;

-- Pruebas: si algo no da lo esperado, no se aplica nada.
do $$
begin
  if exists (select 1 from public.buscar_locales('a')) then
    raise exception 'FALLO: una letra sola no busca en la base';
  end if;
  if exists (select 1 from public.buscar_personas(' ')) then
    raise exception 'FALLO: un texto vacio no encuentra a nadie';
  end if;
end;
$$;

commit;

-- Que la API vea las funciones nuevas sin esperar.
notify pgrst, 'reload schema';
