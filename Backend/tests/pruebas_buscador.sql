-- ============================================================================
-- PRUEBAS · el buscador encuentra negocios y personas sin publicaciones
--
-- COMO EJECUTAR: python Backend/tests/correr_pruebas.py (corre todos los
-- pruebas_*.sql). Todo va dentro de una transaccion que se revierte.
-- ============================================================================

begin;

create or replace function pg_temp.actuar_como(p_user uuid)
returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
                     json_build_object('sub', p_user::text)::text, true);
  perform set_config('role', 'authenticated', true);
end;
$$;

create or replace function pg_temp.afirmar(p_condicion boolean, p_mensaje text)
returns void language plpgsql as $$
begin
  if p_condicion then
    raise notice '  OK   %', p_mensaje;
  else
    raise exception 'FALLO: %', p_mensaje;
  end if;
end;
$$;

do $$
declare
  v_ana    uuid := gen_random_uuid();
  v_mario  uuid := gen_random_uuid();
  v_quien  uuid := gen_random_uuid();
  v_local  uuid;
begin
  raise notice '';
  raise notice '=== BUSCADOR: NEGOCIOS Y PERSONAS ===';

  insert into auth.users (id, email, raw_user_meta_data, instance_id,
                          aud, role, created_at, updated_at)
  values
    (v_ana,   'a2020000501@estudiantes.upsa.edu.bo', '{"full_name":"Ana Pérez"}',
     '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', now(), now()),
    (v_mario, 'a2020000502@estudiantes.upsa.edu.bo', '{"full_name":"Mariana Soliz"}',
     '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', now(), now()),
    (v_quien, 'a2020000503@estudiantes.upsa.edu.bo', '{"full_name":"Quien Busca"}',
     '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', now(), now());
  update public.profiles set full_name = 'Ana Pérez' where id = v_ana;
  update public.profiles set full_name = 'Mariana Soliz' where id = v_mario;
  update public.profiles set full_name = 'Quien Busca' where id = v_quien;

  -- Un negocio sin ninguna publicacion.
  insert into public.stores (owner_id, name, description, category_id, emoji,
                             delivery_cost, is_open, is_active, is_personal)
  values (v_ana, 'Cuñapés del Bloque C', 'Recién horneados', 'comida', '🧀',
          0, true, true, false)
  returning id into v_local;

  perform pg_temp.actuar_como(v_quien);
  -- texto_buscable quita las tildes pero deja la ñ: "año" no es "ano".
  perform pg_temp.afirmar(
    exists (select 1 from public.buscar_locales('cuñapes') where id = v_local),
    'Un local sin publicaciones se encuentra, y sin tildes ("cuñapes")');
  perform pg_temp.afirmar(
    exists (select 1 from public.buscar_locales('BLOQUE c') where id = v_local),
    'Sin distinguir mayusculas');
  perform pg_temp.afirmar(
    exists (select 1 from public.buscar_locales('  horneados ') where id = v_local),
    'Tambien por la descripcion, con espacios de sobra');
  perform pg_temp.afirmar(
    exists (select 1 from public.buscar_locales('ana perez') where id = v_local),
    'Tambien por el nombre de quien lo tiene');
  perform pg_temp.afirmar(
    not exists (select 1 from public.buscar_locales('c')),
    'Una letra sola no pregunta a la base');

  perform pg_temp.afirmar(
    exists (select 1 from public.buscar_personas('perez') where id = v_ana),
    'Una persona se encuentra por su nombre, sin acentos');
  perform pg_temp.afirmar(
    exists (select 1 from public.buscar_personas('soliz') where id = v_mario),
    'Tambien quien no tiene local ni publicaciones');
  perform pg_temp.afirmar(
    (select array_agg(r.id order by r.ordinality)
       from public.buscar_personas('ana') with ordinality r
      where r.id in (v_ana, v_mario)) = array[v_ana, v_mario],
    'Primero quien empieza con lo buscado (Ana antes que Mariana)');

  perform set_config('role', 'anon', true);
  begin
    perform public.buscar_personas('ana');
    raise exception 'FALLO: sin sesion se pudo buscar personas';
  exception when insufficient_privilege then
    raise notice '  OK   Sin sesion no se busca a nadie';
  end;
end;
$$;

rollback;
