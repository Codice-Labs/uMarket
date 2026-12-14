-- ============================================================================
-- PRUEBAS · Publicidad (campañas por hora, creditos, circulacion y resultados)
--
-- COMO EJECUTAR: python Backend/tests/correr_pruebas.py (corre todos los
-- pruebas_*.sql y despues las de concurrencia C4 y C6, que un .sql no puede
-- hacer). Todo va dentro de una transaccion que se revierte.
--
-- Las funciones que dependen del reloj se prueban por su version interna
-- (`publicidad_..._en(..., p_ahora)`), que las pruebas pueden ejecutar porque
-- corren como el dueño de la base y solo fijan el usuario con el JWT. El
-- calendario de las pruebas es el del test del cliente
-- (Frontend/test/herramientas_comerciales_test.dart): jueves 3 de diciembre
-- de 2026, 10:00 en La Paz.
--
-- Esto repite, tal cual, las pruebas que llevan dentro 20261203130500_publicidad,
-- 20261203130600_publicidad_en_circulacion y 20261203130700_push_con_destino_comercial
-- (para poder volver a correrlas sobre una base ya migrada) y agrega los casos
-- de borde de abajo. Si cambias las de una migracion, cambia tambien aqui.
-- ============================================================================

begin;

-- ==========================================================================
-- 20261203130500_publicidad: catalogo, saldo, programar y pausar
-- ==========================================================================
create or replace function pg_temp.como(p_user uuid)
returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
                     json_build_object('sub', p_user::text)::text, true);
  perform set_config('role', 'authenticated', true);
end;
$$;

-- Con sesion pero sin el rol de la API: para llamar a las internas.
create or replace function pg_temp.como_interno(p_user uuid)
returns void language plpgsql as $$
begin
  perform set_config('role', 'postgres', true);
  perform set_config('request.jwt.claims',
                     json_build_object('sub', p_user::text)::text, true);
end;
$$;

create or replace function pg_temp.como_admin()
returns void language plpgsql as $$
begin
  perform set_config('role', 'postgres', true);
  perform set_config('request.jwt.claims', '', true);
end;
$$;

create or replace function pg_temp.afirmar(p_condicion boolean, p_mensaje text)
returns void language plpgsql as $$
begin
  if p_condicion is true then
    raise notice '  OK   %', p_mensaje;
  else
    raise exception 'FALLO: %', p_mensaje;
  end if;
end;
$$;

create or replace function pg_temp.espera(p_sql text, p_fragmento text, p_mensaje text)
returns void language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    if position(p_fragmento in sqlerrm) > 0 then
      raise notice '  OK   % (rechazado: %)', p_mensaje, p_fragmento;
      return;
    end if;
    raise exception 'FALLO: % -> error inesperado: %', p_mensaje, sqlerrm;
  end;
  raise exception 'FALLO: % -> NO fue rechazado', p_mensaje;
end;
$$;

create or replace function pg_temp.espera_sin_permiso(p_sql text, p_mensaje text)
returns void language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when insufficient_privilege then
    raise notice '  OK   % (rechazado: sin permiso)', p_mensaje;
    return;
  end;
  raise exception 'FALLO: % -> NO fue rechazado', p_mensaje;
end;
$$;

create or replace function pg_temp.nuevo(p_nombre text)
returns uuid language plpgsql as $$
declare
  v_id      uuid := gen_random_uuid();
  v_carrera text;
begin
  perform pg_temp.como_admin();
  insert into public.institutional_domains (domain, label)
  values ('estudiantes.upsa.edu.bo', 'Estudiantes UPSA')
  on conflict (domain) do nothing;
  select id into v_carrera from public.careers where is_active order by sort_order limit 1;
  if v_carrera is null then
    insert into public.careers (id, name, faculty)
    values ('prueba_publicidad', 'Carrera de prueba', 'Prueba')
    returning id into v_carrera;
  end if;
  insert into auth.users (id, email, raw_user_meta_data, instance_id, aud, role,
                          created_at, updated_at)
  values (v_id, 'prueba.publicidad.' || v_id || '@estudiantes.upsa.edu.bo',
          json_build_object('full_name', p_nombre)::jsonb,
          '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
          now(), now());
  update public.profiles
     set full_name = p_nombre, whatsapp = '59170000000', career_id = v_carrera,
         onboarding_completed = true
   where id = v_id;
  return v_id;
end;
$$;

create or replace function pg_temp.nuevo_local(p_dueno uuid, p_nombre text)
returns uuid language plpgsql as $$
declare
  v_categoria text;
  v_id        uuid;
begin
  perform pg_temp.como_admin();
  select id into v_categoria from public.categories order by sort_order limit 1;
  if v_categoria is null then
    insert into public.categories (id, name, icon_name)
    values ('prueba_publicidad', 'Prueba', 'storefront')
    returning id into v_categoria;
  end if;
  insert into public.stores (owner_id, name, description, category_id, is_personal)
  values (p_dueno, p_nombre, 'Local de prueba', v_categoria, true)
  returning id into v_id;
  return v_id;
end;
$$;

-- Un archivo subido al bucket `anuncios` en la carpeta de ese usuario.
create or replace function pg_temp.medio(p_user uuid)
returns text language plpgsql as $$
declare
  v_path text := p_user || '/' || gen_random_uuid() || '.jpg';
begin
  perform pg_temp.como_admin();
  insert into storage.objects (bucket_id, name, owner)
  values ('anuncios', v_path, p_user);
  return v_path;
end;
$$;

create or replace function pg_temp.producto(p_local uuid, p_nombre text)
returns uuid language plpgsql as $$
declare
  v_id uuid;
begin
  perform pg_temp.como_admin();
  insert into public.products (store_id, name, description, price, emoji, stock, kind)
  values (p_local, p_nombre, 'Prueba', 10, '🍫', 5, 'producto')
  returning id into v_id;
  return v_id;
end;
$$;

-- Programa como ese dueño, con el reloj dado. Quien llama pasa lo que le
-- importa; lo demas es un anuncio de brownies que lleva al local.
create or replace function pg_temp.programar(
  p_dueno    uuid,
  p_local    uuid,
  p_horas    smallint[],
  p_costo    integer default null,
  p_clave    uuid default null,
  p_destino  text default 'local',
  p_producto uuid default null,
  p_enlace   text default null,
  p_nombre   text default 'Brownies',
  p_medio    text default null,
  p_ahora    timestamptz default '2026-12-03 10:00-04',
  p_categoria text default 'postres',
  p_sub      text default 'Repostería'
)
returns jsonb language plpgsql as $$
declare
  v_medio text := coalesce(p_medio, pg_temp.medio(p_dueno));
begin
  perform pg_temp.como_interno(p_dueno);
  return public.publicidad_programar_en(
    p_local, p_nombre, v_medio, 'foto', 'brownies.jpg', 'brownies', p_categoria,
    p_sub, p_destino, p_producto, p_enlace, p_horas,
    coalesce(p_costo, public.publicidad_costo(cardinality(p_horas))), p_clave, p_ahora);
end;
$$;

do $$
declare
  v_ahora timestamptz := '2026-12-03 10:00-04';
  v_d1 uuid; v_d2 uuid; v_d3 uuid; v_d4 uuid; v_d5 uuid; v_d6 uuid; v_d7 uuid;
  v_l1 uuid; v_l2 uuid; v_l3 uuid; v_l4 uuid; v_l5 uuid; v_l6 uuid; v_l7 uuid;
  v_json jsonb;
  v_res jsonb;
  v_c1 uuid; v_c2 uuid; v_c3 uuid;
  v_p1 uuid; v_p2 uuid; v_p3 uuid;
  v_clave uuid := gen_random_uuid();
  v_medio text;
  v_total integer;
  v_antes integer;
  v_saldo integer;
begin
  begin
    v_d1 := pg_temp.nuevo('Dueno Uno');
    v_d2 := pg_temp.nuevo('Dueno Dos');
    v_d3 := pg_temp.nuevo('Dueno Tres');
    v_d4 := pg_temp.nuevo('Dueno Cuatro');
    v_d5 := pg_temp.nuevo('Dueno Cinco');
    v_d6 := pg_temp.nuevo('Dueno Seis');
    v_d7 := pg_temp.nuevo('Dueno Siete');
    v_l7 := pg_temp.nuevo_local(v_d7, 'Local Siete');
    v_l1 := pg_temp.nuevo_local(v_d1, 'Saltenas Dona Rosa');
    v_l2 := pg_temp.nuevo_local(v_d2, 'Cafe Altura');
    v_l3 := pg_temp.nuevo_local(v_d3, 'Dulce Campus');
    v_l4 := pg_temp.nuevo_local(v_d4, 'Local Cuatro');
    v_l5 := pg_temp.nuevo_local(v_d5, 'Local Cinco');
    v_l6 := pg_temp.nuevo_local(v_d6, 'Local Seis');

    -- --- Tarifas -------------------------------------------------------------
    raise notice '--- Tarifas';
    perform pg_temp.afirmar(
      public.publicidad_costo(0) = 0 and public.publicidad_costo(1) = 7
      and public.publicidad_costo(3) = 15 and public.publicidad_costo(6) = 26
      and public.publicidad_costo(8) = 34,
      'Los costos de 0, 1, 3, 6 y 8 horas son 0, 7, 15, 26 y 34');
    perform pg_temp.afirmar(
      public.publicidad_costo(2) = 12 and public.publicidad_costo(4) = 19
      and public.publicidad_costo(5) = 23 and public.publicidad_costo(7) = 30,
      'Y los demas escalones de la tabla de tarifas');
    perform pg_temp.espera(
      'select public.publicidad_costo(2, ''nada'')', 'FORMATO_INVALIDO',
      'Un formato que no existe no tiene tarifa');

    -- --- Catalogo ------------------------------------------------------------
    raise notice '--- Catalogo';
    perform pg_temp.como(v_d1);
    v_json := public.publicidad_catalogo();
    perform pg_temp.afirmar(
      (v_json -> 'config' ->> 'hora_apertura')::integer = 7
      and (v_json -> 'config' ->> 'hora_cierre')::integer = 22
      and (v_json -> 'config' ->> 'lugares_por_hora')::integer = 4
      and (v_json -> 'config' ->> 'max_por_local_por_hora')::integer = 1,
      'El catalogo trae el horario (7 a 22) y los lugares (4 por hora, 1 por local)');
    perform pg_temp.afirmar(
      jsonb_array_length(v_json -> 'categorias') = 6
      and (select count(*) from jsonb_array_elements(v_json -> 'categorias') c,
                jsonb_array_elements_text(c -> 'subcategorias')) = 15
      and v_json -> 'categorias' -> 0 ->> 'id' = 'comida',
      'Seis categorias con sus quince subcategorias, con la taxonomia propia de Publicidad');
    perform pg_temp.afirmar(
      jsonb_array_length(v_json -> 'curvas') = 15
      and not exists (select 1 from jsonb_array_elements(v_json -> 'curvas') c
                       where jsonb_array_length(c -> 'horas') <> 15
                          or (c -> 'horas' -> 0 ->> 'hora')::integer <> 7
                          or (c -> 'horas' -> 14 ->> 'hora')::integer <> 21),
      'Una curva por subcategoria, con las horas 7 a 21');
    perform pg_temp.afirmar(
      v_json -> 'tarifas' -> 'directa' ->> 'por_hora_extra' = '4'
      and jsonb_array_length(v_json -> 'tarifas' -> 'directa' -> 'tabla') = 6
      and v_json -> 'tarifas' -> 'directa' -> 'tabla' -> 2 = '{"horas": 3, "creditos": 15}'::jsonb
      and jsonb_array_length(v_json -> 'paquetes') = 3
      and v_json -> 'formatos' -> 0 ->> 'id' = 'directa',
      'Las tarifas (tabla y hora extra), los paquetes y el formato directa');
    -- La curva copiada del simulado: los postres pican a las 17, el cafe a las 8:30.
    perform pg_temp.afirmar(
      (select (h ->> 'puntaje')::numeric
         from jsonb_array_elements(v_json -> 'curvas') c,
              jsonb_array_elements(c -> 'horas') h
        where c ->> 'categoria' = 'postres' and c ->> 'subcategoria' = 'Repostería'
          and (h ->> 'hora')::integer = 17) = 1.0
      and (select h ->> 'motivo'
             from jsonb_array_elements(v_json -> 'curvas') c,
                  jsonb_array_elements(c -> 'horas') h
            where c ->> 'categoria' = 'bebidas' and c ->> 'subcategoria' = 'Café'
              and (h ->> 'hora')::integer = 8) = 'el café antes de clases'
      and (select h ->> 'motivo'
             from jsonb_array_elements(v_json -> 'curvas') c,
                  jsonb_array_elements(c -> 'horas') h
            where c ->> 'categoria' = 'comida' and c ->> 'subcategoria' = 'Almuerzo'
              and (h ->> 'hora')::integer = 12) = 'la salida del mediodía',
      'Las curvas y los motivos de Smart Timing son los del simulado');
    -- Smart Timing cambia segun lo anunciado: las 3 mejores horas de un postre
    -- y de un cafe no son las mismas.
    perform pg_temp.afirmar(
      (select array_agg((h ->> 'hora')::integer order by (h ->> 'puntaje')::numeric desc)
         from (select h from jsonb_array_elements(v_json -> 'curvas') c,
                            jsonb_array_elements(c -> 'horas') h
                where c ->> 'subcategoria' = 'Repostería'
                order by (h ->> 'puntaje')::numeric desc limit 3) t)
      is distinct from
      (select array_agg((h ->> 'hora')::integer order by (h ->> 'puntaje')::numeric desc)
         from (select h from jsonb_array_elements(v_json -> 'curvas') c,
                            jsonb_array_elements(c -> 'horas') h
                where c ->> 'subcategoria' = 'Café'
                order by (h ->> 'puntaje')::numeric desc limit 3) t)
      and not exists (select 1 from jsonb_array_elements(v_json -> 'curvas') c,
                                    jsonb_array_elements(c -> 'horas') h
                       where length(h ->> 'motivo') = 0),
      'Smart Timing cambia segun lo anunciado, y cada hora trae su motivo');
    perform pg_temp.como_admin();
    perform pg_temp.espera('select public.publicidad_catalogo()', 'NO_AUTENTICADO',
      'Sin sesion no se lee el catalogo');

    -- --- Bienvenida y estado -------------------------------------------------
    raise notice '--- Bienvenida y estado';
    perform pg_temp.como_interno(v_d1);
    v_json := public.publicidad_estado_en(v_l1, v_ahora);
    perform pg_temp.afirmar(
      (v_json ->> 'saldo')::integer = 150
      and (select count(*) from public.publicidad_movimientos
            where local_id = v_l1 and tipo = 'bienvenida') = 1
      and v_json -> 'movimientos' -> 0 ->> 'concepto' = 'Créditos de bienvenida',
      'La primera vez que abre Publicidad el local recibe 150 creditos de bienvenida');
    v_json := public.publicidad_estado_en(v_l1, v_ahora);
    perform pg_temp.como(v_d1);
    v_json := public.publicidad_estado(v_l1);
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (v_json ->> 'saldo')::integer = 150
      and (select count(*) from public.publicidad_movimientos
            where local_id = v_l1 and tipo = 'bienvenida') = 1,
      'La bienvenida es una sola vez, por mas que abra Publicidad mil veces');
    perform pg_temp.afirmar(
      v_json ? 'ahora' and v_json ? 'hoy' and v_json ? 'horas_llenas'
      and v_json ? 'horas_del_local' and v_json ? 'inventario'
      and jsonb_array_length(v_json -> 'campanas') = 0
      and jsonb_array_length(v_json -> 'movimientos') = 1,
      'El estado trae la hora del servidor, las horas llenas, el inventario y los movimientos');
    -- Configurable: 0 la apaga.
    perform pg_temp.como_admin();
    update public.publicidad_config set creditos_bienvenida = 0;
    perform pg_temp.como_interno(v_d7);
    v_json := public.publicidad_estado_en(v_l7, v_ahora);
    perform pg_temp.afirmar(
      (v_json ->> 'saldo')::integer = 0
      and not exists (select 1 from public.publicidad_movimientos where local_id = v_l7),
      'Con la bienvenida en 0 un local nuevo empieza sin creditos');
    perform pg_temp.como_admin();
    update public.publicidad_config set creditos_bienvenida = 150;
    -- El local de "sin saldo": recibe su bienvenida y gasta casi todo (le quedan 3).
    perform pg_temp.como_interno(v_d6);
    perform public.publicidad_estado_en(v_l6, v_ahora);
    perform pg_temp.como_admin();
    perform public.publicidad_acreditar(v_l6, -147, 'ajuste', 'Para la prueba');

    -- --- Programar -----------------------------------------------------------
    raise notice '--- Programar';
    v_res := pg_temp.programar(v_d1, v_l1, array[11, 14, 15]::smallint[]);
    v_c1 := (v_res -> 'campana' ->> 'id')::uuid;
    perform pg_temp.afirmar(
      (v_res ->> 'saldo')::integer = 135
      and (v_res -> 'campana' ->> 'costo')::integer = 15
      and v_res -> 'campana' -> 'franjas' = '[11, 14, 15]'::jsonb
      and v_res -> 'campana' ->> 'estado' = 'esperando'
      and v_res -> 'campana' ->> 'dia' = '2026-12-03'
      and not (v_res ->> 'repetida')::boolean,
      'Programar 3 horas cobra 15 creditos y la campaña espera su horario');
    perform pg_temp.afirmar(
      (select saldo from public.publicidad_saldos where local_id = v_l1)
        = (select sum(cantidad) from public.publicidad_movimientos where local_id = v_l1)
      and (select cantidad from public.publicidad_movimientos
            where local_id = v_l1 and tipo = 'campana') = -15
      and (select concepto from public.publicidad_movimientos
            where local_id = v_l1 and tipo = 'campana') = 'Campaña «Brownies»',
      'El saldo es la suma de los movimientos');
    perform pg_temp.afirmar(
      (select count(*) from public.notifications
        where user_id = v_d1 and clave = 'anuncio:' || v_c1
          and type = 'anuncio_proximo' and campana_id = v_c1
          and store_id is null and product_id is null and title = 'Anuncio programado') = 1,
      'Programar deja un aviso con la clave de la campaña y su destino, sin local ni producto');
    perform pg_temp.como_interno(v_d1);
    v_json := public.publicidad_estado_en(v_l1, v_ahora);
    perform pg_temp.afirmar(
      v_json -> 'horas_del_local' = '[11, 14, 15]'::jsonb
      and jsonb_array_length(v_json -> 'campanas') = 1
      and v_json -> 'campanas' -> 0 ->> 'nombre' = 'Brownies'
      and v_json -> 'campanas' -> 0 -> 'medio' ->> 'nombre' = 'brownies.jpg'
      and v_json -> 'campanas' -> 0 -> 'clasificacion' ->> 'subcategoria' = 'Repostería'
      and v_json -> 'campanas' -> 0 -> 'resultados' ->> 'toques' = '0',
      'El estado trae la campaña con su medio, su clasificacion, sus horas y sus resultados');

    -- Lo que no se acepta.
    perform pg_temp.como_admin();
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16]::smallint[], 6)', v_d1, v_l1),
      'COSTO_CAMBIO', 'Si el costo cambio, no se programa');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16]::smallint[], 7, null, ''enlace'', null, ''http://inseguro.com'')',
      v_d1, v_l1), 'ENLACE_INVALIDO', 'Un enlace http:// no se acepta');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16]::smallint[], 7, null, ''enlace'', null, ''https://local'')',
      v_d1, v_l1), 'ENLACE_INVALIDO', 'Ni un enlace https sin dominio');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16]::smallint[], 7, null, ''enlace'', null, ''https://a b.com'')',
      v_d1, v_l1), 'ENLACE_INVALIDO', 'Ni con espacios');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[9]::smallint[])', v_d1, v_l1),
      'HORA_PASADA', 'Una hora que ya paso no se contrata');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[10]::smallint[])', v_d1, v_l1),
      'HORA_PASADA', 'Ni la hora en curso');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[22]::smallint[])', v_d1, v_l1),
      'FUERA_DE_HORARIO', 'Fuera del horario (a las 22 ya no se anuncia)');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[6]::smallint[], null, null, ''local'', null, null, ''Mi anuncio'', null, ''2026-12-03 05:00-04'')',
      v_d1, v_l1), 'FUERA_DE_HORARIO', 'Ni antes de abrir (6)');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[]::smallint[])', v_d1, v_l1),
      'SIN_HORAS', 'Sin horas no hay campaña');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16, 16]::smallint[], 12)', v_d1, v_l1),
      'HORAS_REPETIDAS', 'Una hora repetida se rechaza');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16]::smallint[], 7, null, ''local'', null, null, '''')',
      v_d1, v_l1), 'NOMBRE_INVALIDO', 'La campaña lleva nombre');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16]::smallint[], 7, null, ''local'', null, null, ''Mi anuncio'', null, ''2026-12-03 10:00-04'', ''comida'', ''Cafe'')',
      v_d1, v_l1), 'CATEGORIA_INVALIDA', 'La subcategoria tiene que ser de la categoria');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16]::smallint[], 7, null, ''local'', null, null, ''Mi anuncio'', null, ''2026-12-03 10:00-04'', ''bebidas'', ''Cafe'')',
      v_d1, v_l1), 'CATEGORIA_INVALIDA', 'Y existir (Cafe sin tilde no es Café)');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16]::smallint[], 7, null, ''otro'')', v_d1, v_l1),
      'DESTINO_INVALIDO', 'El destino es local, producto o enlace');
    perform pg_temp.afirmar(
      (select saldo from public.publicidad_saldos where local_id = v_l1) = 135
      and (select count(*) from public.publicidad_campanas where local_id = v_l1) = 1
      and not exists (select 1 from public.publicidad_ocupacion where hora = 16),
      'Nada de eso cobro ni reservo nada');

    -- El medio.
    v_medio := pg_temp.medio(v_d2);
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16]::smallint[], 7, null, ''local'', null, null, ''Mi anuncio'', %L)',
      v_d1, v_l1, v_medio), 'MEDIO_AJENO', 'El medio de otro usuario no se usa');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16]::smallint[], 7, null, ''local'', null, null, ''Mi anuncio'', %L)',
      v_d1, v_l1, v_d1 || '/no_existe.jpg'), 'MEDIO_AJENO',
      'Ni uno que no existe en el bucket');
    v_medio := pg_temp.medio(v_d1);
    perform pg_temp.como_interno(v_d1);
    perform pg_temp.espera(format(
      'select public.publicidad_programar_en(%L, ''Mi anuncio'', %L, ''gif'', ''a.gif'', ''Mi anuncio'', ''postres'', ''Repostería'', ''local'', null, null, array[16]::smallint[], 7, null, %L::timestamptz)',
      v_l1, v_medio, v_ahora), 'MEDIO_INVALIDO',
      'El medio es foto o video');
    perform pg_temp.como_admin();

    -- El filtro de contenido.
    insert into public.terminos_bloqueados (termino) values ('zzprueba')
    on conflict (termino) do nothing;
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16]::smallint[], 7, null, ''local'', null, null, ''eres un zzprueba'')',
      v_d1, v_l1), 'CONTENIDO_NO_PERMITIDO', 'El filtro rechaza un nombre ofensivo');

    -- Quien programa.
    perform pg_temp.como(v_d2);
    perform pg_temp.espera(format('select public.publicidad_estado(%L)', v_l1),
      'LOCAL_AJENO', 'Nadie ve la Publicidad de un local ajeno');
    perform pg_temp.espera(format(
      'select public.publicidad_programar(%L, ''Mi anuncio'', ''a/b.jpg'', ''foto'', ''b.jpg'', ''Mi anuncio'', ''postres'', ''Repostería'', ''local'', null, null, array[16]::smallint[], 7, null)',
      v_l1), 'LOCAL_AJENO', 'Ni programa en el');
    perform pg_temp.como_admin();
    perform pg_temp.espera(format('select public.publicidad_estado(%L)', v_l1),
      'NO_AUTENTICADO', 'Sin sesion no hay estado');

    -- --- Sin saldo -----------------------------------------------------------
    raise notice '--- Saldo';
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16]::smallint[])', v_d6, v_l6),
      'SALDO_INSUFICIENTE', 'Con 3 creditos no se programa una hora de 7');
    perform pg_temp.afirmar(
      (select saldo from public.publicidad_saldos where local_id = v_l6) = 3
      and not exists (select 1 from public.publicidad_campanas where local_id = v_l6)
      and not exists (select 1 from public.publicidad_ocupacion where hora = 16),
      'Y no cambio nada: ni saldo, ni campaña, ni lugar reservado');

    -- --- Capacidad por hora ----------------------------------------------------
    raise notice '--- Capacidad';
    -- Cuatro locales entran en las 18.
    perform pg_temp.programar(v_d1, v_l1, array[18]::smallint[]);
    perform pg_temp.programar(v_d2, v_l2, array[18]::smallint[]);
    perform pg_temp.programar(v_d3, v_l3, array[18]::smallint[]);
    perform pg_temp.programar(v_d4, v_l4, array[18]::smallint[]);
    perform pg_temp.afirmar(
      (select usados from public.publicidad_ocupacion
        where dia = '2026-12-03' and hora = 18) = 4,
      'Cuatro locales entran en una hora');
    perform pg_temp.como_admin();
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[18]::smallint[])', v_d5, v_l5),
      'HORA_LLENA:18', 'El quinto local en la misma hora recibe HORA_LLENA');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[17, 18]::smallint[])', v_d5, v_l5),
      'HORA_LLENA:18', 'Todo o nada: pidiendo 17 y 18 tampoco se queda con la 17');
    perform pg_temp.afirmar(
      not exists (select 1 from public.publicidad_ocupacion where dia = '2026-12-03' and hora = 17)
      and (select usados from public.publicidad_ocupacion
            where dia = '2026-12-03' and hora = 18) = 4
      and not exists (select 1 from public.publicidad_campanas where local_id = v_l5)
      and coalesce((select saldo from public.publicidad_saldos where local_id = v_l5), 150) = 150,
      'El que no entro no cobro, no reservo y no dejo campaña');
    perform pg_temp.como_interno(v_d5);
    v_json := public.publicidad_estado_en(v_l5, v_ahora);
    perform pg_temp.afirmar(
      v_json -> 'horas_llenas' = '[18]'::jsonb and (v_json ->> 'saldo')::integer = 150,
      'El estado muestra la hora 18 como llena');
    -- Un local no repite hora.
    perform pg_temp.como_admin();
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[11]::smallint[])', v_d1, v_l1),
      'HORA_YA_CONTRATADA', 'El mismo local en la misma hora (11) da error');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[12, 14]::smallint[])', v_d1, v_l1),
      'HORA_YA_CONTRATADA', 'Aunque la otra hora este libre');
    perform pg_temp.afirmar(
      not exists (select 1 from public.publicidad_ocupacion where dia = '2026-12-03' and hora = 12),
      'Y no deja la 12 reservada');

    -- --- La clave ------------------------------------------------------------
    raise notice '--- Clave de la campaña';
    v_res := pg_temp.programar(v_d3, v_l3, array[19]::smallint[], null, v_clave);
    v_c3 := (v_res -> 'campana' ->> 'id')::uuid;
    v_saldo := (v_res ->> 'saldo')::integer;
    v_res := pg_temp.programar(v_d3, v_l3, array[19]::smallint[], null, v_clave);
    perform pg_temp.afirmar(
      (v_res -> 'campana' ->> 'id')::uuid = v_c3
      and (v_res ->> 'repetida')::boolean
      and (v_res ->> 'saldo')::integer = v_saldo
      and (select count(*) from public.publicidad_campanas
            where local_id = v_l3 and clave = v_clave) = 1
      and (select count(*) from public.publicidad_movimientos
            where local_id = v_l3 and campana_id = v_c3) = 1,
      'La misma clave no duplica la campaña ni el cobro');
    -- Aunque la hora ya no sirva, repetir lo mismo devuelve lo mismo.
    v_res := pg_temp.programar(v_d3, v_l3, array[19]::smallint[], null, v_clave,
                               p_ahora => '2026-12-03 20:30-04');
    perform pg_temp.afirmar(
      (v_res ->> 'repetida')::boolean and (v_res -> 'campana' ->> 'id')::uuid = v_c3,
      'Un reintento tardio (la hora ya paso) devuelve la campaña de siempre');

    -- --- Pausar ------------------------------------------------------------------
    raise notice '--- Pausar';
    perform pg_temp.como_interno(v_d1);
    select saldo into v_antes from public.publicidad_saldos where local_id = v_l1;
    v_json := public.publicidad_pausar_en(v_c1, true, v_ahora);
    perform pg_temp.afirmar(
      (v_json ->> 'pausada')::boolean and v_json ->> 'estado' = 'pausada'
      and (select saldo from public.publicidad_saldos where local_id = v_l1) = v_antes
      and (select usados from public.publicidad_ocupacion
            where dia = '2026-12-03' and hora = 11) = 1,
      'Pausar no devuelve creditos ni libera los lugares');
    v_json := public.publicidad_pausar_en(v_c1, false, v_ahora);
    perform pg_temp.afirmar(
      not (v_json ->> 'pausada')::boolean and v_json ->> 'estado' = 'esperando',
      'Reanudar la deja esperando su horario');
    perform pg_temp.como(v_d2);
    perform pg_temp.espera(format('select public.publicidad_pausar(%L, true)', v_c1),
      'CAMPANA_AJENA', 'Nadie pausa la campaña de otro local');
    perform pg_temp.como_interno(v_d1);
    perform pg_temp.espera(format(
      'select public.publicidad_pausar_en(%L, true, ''2026-12-03 23:00-04'')', v_c1),
      'CAMPANA_FINALIZADA', 'Una campaña que ya termino no se pausa');
    perform pg_temp.como_admin();
    perform pg_temp.espera(format('select public.publicidad_pausar(%L, true)', v_c1),
      'NO_AUTENTICADO', 'Sin sesion no se pausa');

    -- --- Productos -------------------------------------------------------------
    raise notice '--- Productos';
    v_p1 := pg_temp.producto(v_l4, 'Brownie del dia');
    v_p2 := pg_temp.producto(v_l4, 'Cafe americano');
    v_p3 := pg_temp.producto(v_l1, 'Salteña');
    perform pg_temp.como_interno(v_d4);
    v_json := public.publicidad_estado_en(v_l4, v_ahora);
    perform pg_temp.afirmar(
      jsonb_array_length(v_json -> 'inventario') = 2
      and v_json -> 'inventario' -> 0 ->> 'nombre' = 'Brownie del dia'
      and v_json -> 'inventario' -> 0 ? 'emoji',
      'El inventario del estado son los productos del local');
    perform pg_temp.como_admin();
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[20]::smallint[], null, null, ''producto'', %L)',
      v_d4, v_l4, v_p3), 'PRODUCTO_AJENO', 'Un producto de otro local no se anuncia');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[20]::smallint[], null, null, ''producto'', null)',
      v_d4, v_l4), 'PRODUCTO_AJENO', 'El destino producto lleva un producto');
    v_res := pg_temp.programar(v_d4, v_l4, array[20]::smallint[], null, null, 'producto', v_p1);
    v_c2 := (v_res -> 'campana' ->> 'id')::uuid;
    perform pg_temp.afirmar(
      v_res -> 'campana' -> 'destino' -> 'producto' ->> 'nombre' = 'Brownie del dia'
      and v_res -> 'campana' -> 'destino' ->> 'tipo' = 'producto',
      'La campaña de un producto lo trae en su destino');
    -- BORRAR UN PRODUCTO CON CAMPAÑA FUNCIONA (por el dueño, como en la app).
    perform pg_temp.como(v_d4);
    delete from public.products where id = v_p1;
    get diagnostics v_total = row_count;
    perform pg_temp.afirmar(
      v_total = 1
      and not exists (select 1 from public.products where id = v_p1),
      'Borrar un producto que tiene una campaña funciona');
    perform pg_temp.como_interno(v_d4);
    v_json := public.publicidad_estado_en(v_l4, v_ahora);
    perform pg_temp.afirmar(
      exists (select 1 from public.publicidad_campanas where id = v_c2 and product_id is null)
      and (select c -> 'destino' ->> 'producto_borrado'
             from jsonb_array_elements(v_json -> 'campanas') c
            where c ->> 'id' = v_c2::text) = 'true',
      'La campaña sigue, sin producto, y el estado lo dice');
    -- Lo mismo si lo borra la limpieza o la moderacion (como administrador).
    v_res := pg_temp.programar(v_d4, v_l4, array[21]::smallint[], null, null, 'producto', v_p2);
    perform pg_temp.como_admin();
    delete from public.products where id = v_p2;
    perform pg_temp.afirmar(
      exists (select 1 from public.publicidad_campanas
               where id = (v_res -> 'campana' ->> 'id')::uuid and product_id is null),
      'Y si lo borra la limpieza o la moderacion');
    -- Un enlace valido sirve.
    v_res := pg_temp.programar(v_d5, v_l5, array[16]::smallint[], null, null, 'enlace', null,
                               'https://instagram.com/torneo.upsa');
    perform pg_temp.afirmar(
      v_res -> 'campana' -> 'destino' ->> 'enlace' = 'https://instagram.com/torneo.upsa',
      'Un enlace https con dominio se acepta');

    -- --- Recargas, solo a mano -----------------------------------------------------
    raise notice '--- Recargas';
    perform pg_temp.como_admin();
    select saldo into v_antes from public.publicidad_saldos where local_id = v_l2;
    v_saldo := public.publicidad_acreditar(v_l2, 50, 'recarga', 'Recarga de 50 créditos');
    perform pg_temp.afirmar(
      v_saldo = v_antes + 50
      and (select concepto from public.publicidad_movimientos
            where local_id = v_l2 and tipo = 'recarga') = 'Recarga de 50 créditos'
      and (select saldo from public.publicidad_saldos where local_id = v_l2)
        = (select sum(cantidad) from public.publicidad_movimientos where local_id = v_l2),
      'Un administrador acredita una recarga y el saldo sigue siendo la suma de los movimientos');
    perform pg_temp.espera(format(
      'select public.publicidad_acreditar(%L, -5, ''recarga'', ''x'')', v_l2),
      'CANTIDAD_INVALIDA', 'Una recarga no resta');
    perform pg_temp.espera(format(
      'select public.publicidad_acreditar(%L, -5000, ''ajuste'', ''x'')', v_l2),
      'SALDO_INSUFICIENTE', 'Un ajuste no deja el saldo en negativo');
    perform pg_temp.espera(format(
      'select public.publicidad_acreditar(%L, 5, ''regalo'', ''x'')', v_l2),
      'MOTIVO_INVALIDO', 'El motivo es recarga o ajuste');
    perform pg_temp.como(v_d2);
    perform pg_temp.espera_sin_permiso(format(
      'select public.publicidad_acreditar(%L, 50, ''recarga'', ''x'')', v_l2),
      'La app no se acredita creditos a si misma');
    perform pg_temp.como_admin();

    -- --- Estado: 30 dias y 50 movimientos ------------------------------------------
    raise notice '--- Historial';
    insert into public.publicidad_campanas
      (local_id, dia, nombre, medio_path, medio_tipo, medio_nombre, anunciado,
       categoria, subcategoria, destino, costo)
    select v_l5, d, 'Vieja ' || d, v_d5 || '/v.jpg', 'foto', 'v.jpg', 'algo',
           'comida', 'Snacks', 'local', 7
      from (values (date '2026-12-03' - 5), (date '2026-12-03' - 40)) t(d);
    insert into public.publicidad_franjas (campana_id, local_id, dia, hora)
    select id, local_id, dia, 9 from public.publicidad_campanas
     where local_id = v_l5 and nombre like 'Vieja %';
    insert into public.publicidad_movimientos
      (local_id, tipo, cantidad, saldo_despues, concepto, creado_en)
    select v_l5, 'ajuste', 1, 200 + n, 'Movimiento ' || n,
           '2026-12-03 11:00-04'::timestamptz + n * interval '1 minute'
      from generate_series(1, 55) n;
    perform pg_temp.como_interno(v_d5);
    v_json := public.publicidad_estado_en(v_l5, v_ahora);
    perform pg_temp.afirmar(
      (select count(*) from jsonb_array_elements(v_json -> 'campanas') c
        where c ->> 'nombre' like 'Vieja %') = 1
      and exists (select 1 from jsonb_array_elements(v_json -> 'campanas') c
                   where c ->> 'nombre' = 'Vieja 2026-11-28' and c ->> 'estado' = 'finalizada'),
      'El estado trae las campañas de los ultimos 30 dias (la de hace 40 no)');
    perform pg_temp.afirmar(
      jsonb_array_length(v_json -> 'movimientos') = 50
      and v_json -> 'movimientos' -> 0 ->> 'concepto' = 'Movimiento 55',
      'Y los ultimos 50 movimientos, el mas nuevo primero');

    -- --- Lo que no se puede -------------------------------------------------------
    raise notice '--- Reglas de la base';
    perform pg_temp.como_admin();
    perform pg_temp.espera(format(
      'update public.publicidad_campanas set detalles = ''[]''::jsonb where id = %L', v_c1),
      'publicidad_detalles_objeto', 'Los detalles de una campaña son un objeto');
    perform pg_temp.espera(format(
      'update public.publicidad_campanas set formato = ''otro'' where id = %L', v_c1),
      'publicidad_campanas_formato_fkey', 'El formato tiene que existir');
    perform pg_temp.espera(format(
      'update public.publicidad_saldos set saldo = -1 where local_id = %L', v_l1),
      'publicidad_saldos_saldo_check', 'El saldo no puede ser negativo');
    perform pg_temp.espera(format(
      'insert into public.publicidad_campanas (local_id, dia, nombre, medio_path, medio_tipo, medio_nombre, anunciado, categoria, subcategoria, destino, product_id, costo) '
      || 'values (%L, ''2026-12-03'', ''x'', ''abc'', ''foto'', ''x'', ''x'', ''comida'', ''Snacks'', ''local'', %L, 7)',
      v_l1, v_p3),
      'publicidad_producto_solo_de_producto', 'Un producto solo va con el destino producto');

    -- Borrar una campaña se lleva su aviso.
    select count(*) into v_total from public.notifications where campana_id = v_c3;
    delete from public.publicidad_campanas where id = v_c3;
    perform pg_temp.afirmar(
      v_total = 1 and not exists (select 1 from public.notifications where campana_id = v_c3)
      and not exists (select 1 from public.publicidad_franjas where campana_id = v_c3),
      'Borrar una campaña se lleva sus horas y su aviso (los movimientos se quedan)');

    -- --- Permisos -------------------------------------------------------------------
    raise notice '--- Permisos';
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      has_function_privilege('authenticated', 'public.publicidad_catalogo()', 'execute')
      and has_function_privilege('authenticated', 'public.publicidad_estado(uuid)', 'execute')
      and has_function_privilege('authenticated',
            'public.publicidad_programar(uuid,text,text,text,text,text,text,text,text,uuid,text,smallint[],integer,uuid,date)',
            'execute')
      and has_function_privilege('authenticated', 'public.publicidad_pausar(uuid,boolean)', 'execute'),
      'La app ejecuta el catalogo, el estado, programar y pausar');
    perform pg_temp.afirmar(
      not has_function_privilege('authenticated',
            'public.publicidad_acreditar(uuid,integer,text,text)', 'execute')
      and not has_function_privilege('anon',
            'public.publicidad_acreditar(uuid,integer,text,text)', 'execute')
      and not has_function_privilege('authenticated', 'public.publicidad_costo(integer,text)', 'execute')
      and not has_function_privilege('authenticated',
            'public.publicidad_estado_en(uuid,timestamptz)', 'execute')
      and not has_function_privilege('authenticated',
            'public.publicidad_programar_en(uuid,text,text,text,text,text,text,text,text,uuid,text,smallint[],integer,uuid,timestamptz,date)',
            'execute')
      and not has_function_privilege('authenticated',
            'public.publicidad_pausar_en(uuid,boolean,timestamptz)', 'execute')
      and not has_function_privilege('authenticated',
            'public.publicidad_asegurar_local(uuid,timestamptz)', 'execute')
      and not has_function_privilege('authenticated',
            'public.publicidad_saldo_bloqueado(uuid)', 'execute')
      and not has_function_privilege('anon', 'public.publicidad_catalogo()', 'execute')
      and not has_function_privilege('anon', 'public.publicidad_estado(uuid)', 'execute'),
      'Las internas, los relojes de prueba y publicidad_acreditar NO los ejecuta la app');
    perform pg_temp.como(v_d1);
    perform pg_temp.espera_sin_permiso('select count(*) from public.publicidad_saldos',
      'authenticated no lee los saldos directo');
    perform pg_temp.espera_sin_permiso('select count(*) from public.publicidad_movimientos',
      'ni los movimientos');
    perform pg_temp.espera_sin_permiso('select count(*) from public.publicidad_campanas',
      'ni las campañas');
    perform pg_temp.espera_sin_permiso('select count(*) from public.publicidad_franjas',
      'ni las horas');
    perform pg_temp.espera_sin_permiso('select count(*) from public.publicidad_ocupacion',
      'ni la ocupacion');
    perform pg_temp.espera_sin_permiso('select count(*) from public.publicidad_curvas',
      'ni las curvas (van por el catalogo)');
    perform pg_temp.espera_sin_permiso(
      'update public.publicidad_saldos set saldo = 99999',
      'ni se pone creditos a mano');
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      exists (select 1 from storage.buckets
               where id = 'anuncios' and public and file_size_limit is not null
                 and allowed_mime_types @> array['image/jpeg', 'video/mp4'])
      and (select count(*) from pg_policies
            where schemaname = 'storage' and tablename = 'objects'
              and policyname like 'anuncios\_%') = 4,
      'El bucket anuncios es publico, con limite de tamaño, tipos cerrados y 4 politicas');

    raise exception 'PRUEBAS_OK';
  exception when raise_exception then
    if sqlerrm <> 'PRUEBAS_OK' then
      raise exception 'No se aplico nada. %', sqlerrm;
    end if;
  end;

  perform pg_temp.como_admin();
  if exists (select 1 from auth.users where email like 'prueba.publicidad.%') then
    raise exception 'quedaron datos de prueba';
  end if;
  raise notice 'Publicidad (catalogo, saldo, programar y pausar) probada: todo bien.';
end;
$$;

-- ==========================================================================
-- 20261203130600_publicidad_en_circulacion: vistas, avisos y cierre
-- ==========================================================================
create or replace function pg_temp.como(p_user uuid)
returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
                     json_build_object('sub', p_user::text)::text, true);
  perform set_config('role', 'authenticated', true);
end;
$$;

-- Con sesion pero sin el rol de la API: para llamar a las internas.
create or replace function pg_temp.como_interno(p_user uuid)
returns void language plpgsql as $$
begin
  perform set_config('role', 'postgres', true);
  perform set_config('request.jwt.claims',
                     json_build_object('sub', p_user::text)::text, true);
end;
$$;

create or replace function pg_temp.como_admin()
returns void language plpgsql as $$
begin
  perform set_config('role', 'postgres', true);
  perform set_config('request.jwt.claims', '', true);
end;
$$;

create or replace function pg_temp.afirmar(p_condicion boolean, p_mensaje text)
returns void language plpgsql as $$
begin
  if p_condicion is true then
    raise notice '  OK   %', p_mensaje;
  else
    raise exception 'FALLO: %', p_mensaje;
  end if;
end;
$$;

create or replace function pg_temp.espera(p_sql text, p_fragmento text, p_mensaje text)
returns void language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    if position(p_fragmento in sqlerrm) > 0 then
      raise notice '  OK   % (rechazado: %)', p_mensaje, p_fragmento;
      return;
    end if;
    raise exception 'FALLO: % -> error inesperado: %', p_mensaje, sqlerrm;
  end;
  raise exception 'FALLO: % -> NO fue rechazado', p_mensaje;
end;
$$;

create or replace function pg_temp.espera_sin_permiso(p_sql text, p_mensaje text)
returns void language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when insufficient_privilege then
    raise notice '  OK   % (rechazado: sin permiso)', p_mensaje;
    return;
  end;
  raise exception 'FALLO: % -> NO fue rechazado', p_mensaje;
end;
$$;

create or replace function pg_temp.nuevo(p_nombre text)
returns uuid language plpgsql as $$
declare
  v_id      uuid := gen_random_uuid();
  v_carrera text;
begin
  perform pg_temp.como_admin();
  insert into public.institutional_domains (domain, label)
  values ('estudiantes.upsa.edu.bo', 'Estudiantes UPSA')
  on conflict (domain) do nothing;
  select id into v_carrera from public.careers where is_active order by sort_order limit 1;
  if v_carrera is null then
    insert into public.careers (id, name, faculty)
    values ('prueba_publicidad', 'Carrera de prueba', 'Prueba')
    returning id into v_carrera;
  end if;
  insert into auth.users (id, email, raw_user_meta_data, instance_id, aud, role,
                          created_at, updated_at)
  values (v_id, 'prueba.publicidad.' || v_id || '@estudiantes.upsa.edu.bo',
          json_build_object('full_name', p_nombre)::jsonb,
          '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
          now(), now());
  update public.profiles
     set full_name = p_nombre, whatsapp = '59170000000', career_id = v_carrera,
         onboarding_completed = true
   where id = v_id;
  return v_id;
end;
$$;

create or replace function pg_temp.nuevo_local(p_dueno uuid, p_nombre text)
returns uuid language plpgsql as $$
declare
  v_categoria text;
  v_id        uuid;
begin
  perform pg_temp.como_admin();
  select id into v_categoria from public.categories order by sort_order limit 1;
  if v_categoria is null then
    insert into public.categories (id, name, icon_name)
    values ('prueba_publicidad', 'Prueba', 'storefront')
    returning id into v_categoria;
  end if;
  insert into public.stores (owner_id, name, description, category_id, is_personal)
  values (p_dueno, p_nombre, 'Local de prueba', v_categoria, true)
  returning id into v_id;
  return v_id;
end;
$$;

-- Un archivo subido al bucket `anuncios` en la carpeta de ese usuario.
create or replace function pg_temp.medio(p_user uuid)
returns text language plpgsql as $$
declare
  v_path text := p_user || '/' || gen_random_uuid() || '.jpg';
begin
  perform pg_temp.como_admin();
  insert into storage.objects (bucket_id, name, owner)
  values ('anuncios', v_path, p_user);
  return v_path;
end;
$$;

create or replace function pg_temp.producto(p_local uuid, p_nombre text)
returns uuid language plpgsql as $$
declare
  v_id uuid;
begin
  perform pg_temp.como_admin();
  insert into public.products (store_id, name, description, price, emoji, stock, kind)
  values (p_local, p_nombre, 'Prueba', 10, '🍫', 5, 'producto')
  returning id into v_id;
  return v_id;
end;
$$;

-- Programa como ese dueño, con el reloj dado. Quien llama pasa lo que le
-- importa; lo demas es un anuncio de brownies que lleva al local.
create or replace function pg_temp.programar(
  p_dueno    uuid,
  p_local    uuid,
  p_horas    smallint[],
  p_costo    integer default null,
  p_clave    uuid default null,
  p_destino  text default 'local',
  p_producto uuid default null,
  p_enlace   text default null,
  p_nombre   text default 'Brownies',
  p_medio    text default null,
  p_ahora    timestamptz default '2026-12-03 10:00-04',
  p_categoria text default 'postres',
  p_sub      text default 'Repostería'
)
returns jsonb language plpgsql as $$
declare
  v_medio text := coalesce(p_medio, pg_temp.medio(p_dueno));
begin
  perform pg_temp.como_interno(p_dueno);
  return public.publicidad_programar_en(
    p_local, p_nombre, v_medio, 'foto', 'brownies.jpg', 'brownies', p_categoria,
    p_sub, p_destino, p_producto, p_enlace, p_horas,
    coalesce(p_costo, public.publicidad_costo(cardinality(p_horas))), p_clave, p_ahora);
end;
$$;

-- Una persona que mira (o toca) anuncios, con el reloj dado.
create or replace function pg_temp.ver(
  p_user uuid, p_campana uuid, p_hora integer, p_toco boolean, p_ahora timestamptz
)
returns integer language plpgsql as $$
begin
  perform pg_temp.como_interno(p_user);
  return public.publicidad_registrar_vistas_en(
    jsonb_build_array(jsonb_build_object('campana', p_campana, 'hora', p_hora, 'toco', p_toco)),
    p_ahora);
end;
$$;

-- Un pedido de prueba (directo en la tabla, con su fecha).
create or replace function pg_temp.pedido(
  p_comprador uuid, p_local uuid, p_estado text, p_total numeric, p_creado timestamptz
)
returns uuid language plpgsql as $$
declare
  v_id uuid;
begin
  perform pg_temp.como_admin();
  insert into public.orders (buyer_id, store_id, seller_id, status, subtotal,
                             delivery_cost, total, expires_at, created_at)
  select p_comprador, s.id, s.owner_id, p_estado::public.estado_pedido, p_total, 0,
         p_total, p_creado + interval '1 day', p_creado
    from public.stores s where s.id = p_local
  returning id into v_id;
  return v_id;
end;
$$;

do $$
declare
  v_d1 uuid; v_d2 uuid; v_d3 uuid; v_d4 uuid;
  v_l1 uuid; v_l2 uuid; v_l3 uuid; v_l4 uuid;
  v_u1 uuid; v_u2 uuid; v_u3 uuid;
  v_ca uuid; v_cb uuid; v_cc uuid; v_cd uuid; v_ce uuid; v_cviejo uuid;
  v_p1 uuid;
  v_res jsonb;
  v_json jsonb;
  v_aviso uuid;
  v_aviso2 uuid;
  v_n integer;
  v_n2 integer;
  v_o5 uuid;
begin
  begin
    v_d1 := pg_temp.nuevo('Dueno Uno');   v_l1 := pg_temp.nuevo_local(v_d1, 'Saltenas Dona Rosa');
    v_d2 := pg_temp.nuevo('Dueno Dos');   v_l2 := pg_temp.nuevo_local(v_d2, 'Cafe Altura');
    v_d3 := pg_temp.nuevo('Dueno Tres');  v_l3 := pg_temp.nuevo_local(v_d3, 'Dulce Campus');
    v_d4 := pg_temp.nuevo('Dueno Cuatro'); v_l4 := pg_temp.nuevo_local(v_d4, 'Local Cuatro');
    v_u1 := pg_temp.nuevo('Ana');  v_u2 := pg_temp.nuevo('Beto');  v_u3 := pg_temp.nuevo('Cecilia');

    -- Las campañas de hoy se programan a las 8 de la mañana.
    v_ca := (pg_temp.programar(v_d1, v_l1, array[11, 12]::smallint[], null, null, 'local',
               null, null, 'Salteñas calientes', null, '2026-12-03 08:00-04',
               'comida', 'Snacks') -> 'campana' ->> 'id')::uuid;
    v_cb := (pg_temp.programar(v_d2, v_l2, array[11]::smallint[], null, null, 'local',
               null, null, 'Café del parcial', null, '2026-12-03 08:00-04',
               'bebidas', 'Café') -> 'campana' ->> 'id')::uuid;
    v_cc := (pg_temp.programar(v_d3, v_l3, array[20]::smallint[], null, null, 'local',
               null, null, 'Postres de la noche', null, '2026-12-03 08:00-04')
             -> 'campana' ->> 'id')::uuid;
    v_p1 := pg_temp.producto(v_l4, 'Brownie del dia');
    v_ce := (pg_temp.programar(v_d4, v_l4, array[15]::smallint[], null, null, 'producto',
               v_p1, null, 'Brownies', null, '2026-12-03 08:00-04')
             -> 'campana' ->> 'id')::uuid;
    -- La de ayer, para el cierre.
    v_cd := (pg_temp.programar(v_d1, v_l1, array[8, 9]::smallint[], null, null, 'local',
               null, null, 'Desayuno de ayer', null, '2026-12-02 06:00-04',
               'comida', 'Desayuno') -> 'campana' ->> 'id')::uuid;

    -- --- Lo que circula --------------------------------------------------------
    raise notice '--- En circulacion';
    perform pg_temp.como_interno(v_u1);
    perform pg_temp.afirmar(
      public.publicidad_en_circulacion_en(array['directa'], '2026-12-03 10:59-04') = '[]'::jsonb,
      'Antes de las 11 no circula nada');
    v_json := public.publicidad_en_circulacion_en(array['directa'], '2026-12-03 11:30-04');
    perform pg_temp.afirmar(
      jsonb_array_length(v_json) = 2
      and exists (select 1 from jsonb_array_elements(v_json) a where a ->> 'id' = v_ca::text)
      and exists (select 1 from jsonb_array_elements(v_json) a where a ->> 'id' = v_cb::text)
      and exists (select 1 from jsonb_array_elements(v_json) a
                   where a ->> 'id' = v_ca::text
                     and a ->> 'hora' = '11'
                     and a -> 'local' ->> 'nombre' = 'Saltenas Dona Rosa'
                     and a -> 'destino' ->> 'tipo' = 'local'
                     and a -> 'medio' ? 'path'
                     and a ->> 'termina_en' is not null),
      'A las 11:30 circulan los dos anuncios de las 11, con su local, su medio y su destino');
    perform pg_temp.afirmar(
      jsonb_array_length(public.publicidad_en_circulacion_en(array['directa'], '2026-12-03 12:10-04')) = 1
      and public.publicidad_en_circulacion_en(array['directa'], '2026-12-03 12:10-04') -> 0 ->> 'id'
          = v_ca::text,
      'A las 12 solo queda el que tiene la hora 12');
    perform pg_temp.afirmar(
      public.publicidad_en_circulacion_en(array['cuenta_regresiva'], '2026-12-03 11:30-04') = '[]'::jsonb
      and jsonb_array_length(public.publicidad_en_circulacion_en(null, '2026-12-03 11:30-04')) = 2,
      'Se filtra por formato (sin decir, el de promocion directa)');
    perform pg_temp.como_interno(v_d2);
    perform pg_temp.afirmar(
      (public.publicidad_pausar_en(v_cb, true, '2026-12-03 10:40-04') ->> 'pausada')::boolean,
      'El dueño pausa su anuncio');
    perform pg_temp.como_interno(v_u1);
    v_json := public.publicidad_en_circulacion_en(array['directa'], '2026-12-03 11:30-04');
    perform pg_temp.afirmar(
      jsonb_array_length(v_json) = 1 and v_json -> 0 ->> 'id' = v_ca::text,
      'Una campaña pausada no circula');
    -- Un local inactivo no circula.
    perform pg_temp.afirmar(
      jsonb_array_length(public.publicidad_en_circulacion_en(array['directa'], '2026-12-03 20:30-04')) = 1,
      'A las 20 circula el de Dulce Campus');
    perform pg_temp.como_admin();
    update public.stores set is_active = false where id = v_l3;
    perform pg_temp.como_interno(v_u1);
    perform pg_temp.afirmar(
      public.publicidad_en_circulacion_en(array['directa'], '2026-12-03 20:30-04') = '[]'::jsonb,
      'Un local inactivo no circula');
    -- Un anuncio de producto lleva al producto; si lo borran, al local.
    v_json := public.publicidad_en_circulacion_en(array['directa'], '2026-12-03 15:30-04');
    perform pg_temp.afirmar(
      v_json -> 0 -> 'destino' ->> 'tipo' = 'producto'
      and v_json -> 0 -> 'destino' -> 'producto' ->> 'nombre' = 'Brownie del dia',
      'Un anuncio de producto lleva al producto');
    perform pg_temp.como_admin();
    delete from public.products where id = v_p1;
    perform pg_temp.como_interno(v_u1);
    v_json := public.publicidad_en_circulacion_en(array['directa'], '2026-12-03 15:30-04');
    perform pg_temp.afirmar(
      jsonb_array_length(v_json) = 1
      and v_json -> 0 -> 'destino' ->> 'tipo' = 'local'
      and v_json -> 0 -> 'destino' -> 'producto' = 'null'::jsonb,
      'Si borran el producto, el anuncio sigue y lleva al local');
    perform pg_temp.como_admin();
    perform pg_temp.espera('select public.publicidad_en_circulacion()', 'NO_AUTENTICADO',
      'Sin sesion no se ve lo que circula');

    -- --- Vistas y toques ---------------------------------------------------------
    raise notice '--- Vistas y toques';
    v_n := pg_temp.ver(v_u1, v_ca, 11, false, '2026-12-03 11:05-04');
    v_n2 := pg_temp.ver(v_u1, v_ca, 11, false, '2026-12-03 11:06-04');
    perform pg_temp.afirmar(
      v_n = 1 and v_n2 = 1
      and (select count(*) from public.publicidad_vistas where campana_id = v_ca) = 1,
      'Una vista por persona y hora: mirar el mismo anuncio dos veces cuenta una');
    v_n := pg_temp.ver(v_u2, v_ca, 11, false, '2026-12-03 11:10-04');
    perform pg_temp.afirmar(
      v_n = 1
      and (select count(*) from public.publicidad_vistas where campana_id = v_ca) = 2,
      'Otra persona suma otra vista');
    v_n := pg_temp.ver(v_d1, v_ca, 11, false, '2026-12-03 11:11-04');
    perform pg_temp.afirmar(
      v_n = 0
      and (select count(*) from public.publicidad_vistas where campana_id = v_ca) = 2,
      'Las vistas del dueño del anuncio no cuentan');
    v_n := pg_temp.ver(v_u1, v_ca, 11, true, '2026-12-03 11:20-04');
    v_n2 := pg_temp.ver(v_u1, v_ca, 11, true, '2026-12-03 11:40-04');
    perform pg_temp.afirmar(
      v_n = 1 and v_n2 = 1
      and (select toco from public.publicidad_vistas where campana_id = v_ca and user_id = v_u1)
      and (select primer_toque_en from public.publicidad_vistas
            where campana_id = v_ca and user_id = v_u1) = '2026-12-03 11:20-04'
      and (select count(*) from public.publicidad_vistas where campana_id = v_ca) = 2,
      'Un toque queda marcado con el momento del PRIMER toque, y no suma otra vista');
    v_n := pg_temp.ver(v_u2, v_ca, 12, false, '2026-12-03 11:30-04')
         + pg_temp.ver(v_u3, v_ca, 11, false, '2026-12-03 13:10-04')
         + pg_temp.ver(v_u3, v_cb, 12, false, '2026-12-03 12:10-04');
    perform pg_temp.afirmar(
      v_n = 0
      and (select count(*) from public.publicidad_vistas where campana_id = v_ca) = 2,
      'Solo cuenta la hora actual o la anterior, y de una hora que la campaña tiene');
    v_n := pg_temp.ver(v_u3, v_ca, 11, false, '2026-12-03 12:10-04');
    perform pg_temp.afirmar(
      v_n = 1
      and (select count(*) from public.publicidad_vistas where campana_id = v_ca) = 3,
      'La app puede mandar la vista de la hora anterior con un poco de retraso');
    perform pg_temp.como_interno(v_u2);
    v_n := public.publicidad_registrar_vistas_en(
      jsonb_build_array(jsonb_build_object('campana', 'no-es-un-uuid', 'hora', 11),
                        jsonb_build_object('campana', v_ca, 'hora', 'once'),
                        'texto suelto'),
      '2026-12-03 11:30-04');
    perform pg_temp.afirmar(v_n = 0, 'Los eventos mal formados se ignoran sin tumbar el lote');
    perform pg_temp.espera(format(
      'select public.publicidad_registrar_vistas_en((select jsonb_agg(jsonb_build_object(''campana'', %L, ''hora'', 11)) from generate_series(1, 101)), ''2026-12-03 11:30-04'')',
      v_ca), 'DEMASIADOS_EVENTOS', 'Hasta 100 eventos por envio');
    perform pg_temp.espera(
      'select public.publicidad_registrar_vistas_en(''{"a": 1}''::jsonb, ''2026-12-03 11:30-04'')',
      'EVENTOS_INVALIDOS', 'Los eventos son una lista');
    perform pg_temp.como_admin();
    perform pg_temp.espera(
      'select public.publicidad_registrar_vistas(''[]''::jsonb)', 'NO_AUTENTICADO',
      'Sin sesion no se cuenta nada');

    -- --- Avisos: pronto, circula y fin, una vez cada uno ------------------------------
    raise notice '--- Avisos';
    -- 10:30: nadie esta por salir; solo se avisa lo que termino ayer (cD).
    v_n := public.publicidad_avisos_cron('2026-12-03 10:30-04');
    perform pg_temp.afirmar(
      v_n = 1
      and (select type from public.notifications
            where user_id = v_d1 and clave = 'anuncio:' || v_cd) = 'anuncio_resultados',
      'La campaña de ayer avisa sus resultados (una vez)');
    select id into v_aviso from public.notifications
     where user_id = v_d1 and clave = 'anuncio:' || v_ca;
    perform pg_temp.afirmar(
      (select title from public.notifications where id = v_aviso) = 'Anuncio programado',
      'Antes de la hora queda el aviso de "Anuncio programado"');
    -- 10:45: faltan 15 minutos (el pausado no avisa).
    v_n := public.publicidad_avisos_cron('2026-12-03 10:45-04');
    perform pg_temp.afirmar(v_n = 1, 'A 15 minutos de salir se avisa (una campaña pausada no)');
    select id into v_aviso2 from public.notifications
     where user_id = v_d1 and clave = 'anuncio:' || v_ca;
    perform pg_temp.afirmar(
      v_aviso2 <> v_aviso
      and (select type from public.notifications where id = v_aviso2) = 'anuncio_proximo'
      and (select title from public.notifications where id = v_aviso2) = 'Tu anuncio empieza pronto'
      and (select body from public.notifications where id = v_aviso2) like '%circula a las 11:00%'
      and (select count(*) from public.notifications
            where user_id = v_d1 and clave = 'anuncio:' || v_ca) = 1,
      'Dice "empieza pronto" y reemplaza al aviso anterior de la misma campaña');
    v_n := public.publicidad_avisos_cron('2026-12-03 10:46-04');
    perform pg_temp.afirmar(
      v_n = 0
      and (select id from public.notifications
            where user_id = v_d1 and clave = 'anuncio:' || v_ca) = v_aviso2,
      'Al minuto siguiente no se repite: es un solo aviso por cambio');
    -- 11:00: sale.
    v_n := public.publicidad_avisos_cron('2026-12-03 11:00-04');
    perform pg_temp.afirmar(
      v_n = 1
      and (select type from public.notifications
            where user_id = v_d1 and clave = 'anuncio:' || v_ca) = 'anuncio_inicio'
      and (select id from public.notifications
            where user_id = v_d1 and clave = 'anuncio:' || v_ca) <> v_aviso2,
      'A la hora en punto avisa que esta circulando (un aviso nuevo, para que llegue el push)');
    v_n := public.publicidad_avisos_cron('2026-12-03 11:05-04')
         + public.publicidad_avisos_cron('2026-12-03 11:30-04');
    perform pg_temp.afirmar(v_n = 0, 'Mientras circula no se repite');
    -- Reanudar el pausado: avisa que circula.
    perform pg_temp.como_interno(v_d2);
    perform public.publicidad_pausar_en(v_cb, false, '2026-12-03 11:10-04');
    perform pg_temp.como_admin();
    v_n := public.publicidad_avisos_cron('2026-12-03 11:10-04');
    perform pg_temp.afirmar(
      v_n = 1
      and (select type from public.notifications
            where user_id = v_d2 and clave = 'anuncio:' || v_cb) = 'anuncio_inicio',
      'Al reanudar una campaña en su hora, avisa que circula');
    -- 12:00: la de las 11 y 12 pasa a la 12 (aviso), la de las 11 termina.
    v_n := public.publicidad_avisos_cron('2026-12-03 12:00-04');
    perform pg_temp.afirmar(
      v_n = 2
      and (select type from public.notifications
            where user_id = v_d2 and clave = 'anuncio:' || v_cb) = 'anuncio_resultados',
      'Cada cambio se avisa una vez: la siguiente hora y el fin de la que termino');
    -- 13:00: termina la otra.
    v_n := public.publicidad_avisos_cron('2026-12-03 13:00-04');
    v_n2 := public.publicidad_avisos_cron('2026-12-03 13:05-04');
    perform pg_temp.afirmar(
      v_n = 1 and v_n2 = 0
      and (select type from public.notifications
            where user_id = v_d1 and clave = 'anuncio:' || v_ca) = 'anuncio_resultados'
      and (select count(*) from public.notifications
            where user_id = v_d1 and clave = 'anuncio:' || v_ca) = 1
      and (select ultimo_aviso from public.publicidad_campanas where id = v_ca) = 'fin',
      'Al terminar avisa los resultados, una sola vez, y la campaña recuerda que ya lo hizo');
    perform pg_temp.afirmar(
      (select count(*) from public.notifications
        where campana_id in (v_ca, v_cb, v_cc, v_cd, v_ce)
          and store_id is null and product_id is null) = 5,
      'Los avisos de publicidad no llevan local ni producto: llevan la campaña');

    -- --- El cierre del dia: la atribucion ------------------------------------------------
    raise notice '--- Cierre y atribucion';
    -- Ayer, de 8 a 10 (campaña de v_l1, dueño v_d1): Ana toca, Beto solo mira, Cecilia toca.
    v_n := pg_temp.ver(v_u1, v_cd, 8, false, '2026-12-02 08:10-04')
         + pg_temp.ver(v_u1, v_cd, 8, true, '2026-12-02 08:15-04')
         + pg_temp.ver(v_u2, v_cd, 8, false, '2026-12-02 08:20-04')
         + pg_temp.ver(v_u3, v_cd, 9, true, '2026-12-02 09:20-04');
    perform pg_temp.afirmar(v_n = 4, 'Ayer: Ana vio y toco, Beto solo vio, Cecilia toco');
    perform pg_temp.pedido(v_u1, v_l1, 'entregado', 40, '2026-12-02 08:30-04');   -- cuenta
    perform pg_temp.pedido(v_u1, v_l1, 'entregado', 99, '2026-12-02 07:00-04');   -- antes del toque
    perform pg_temp.pedido(v_u1, v_l1, 'rechazado', 30, '2026-12-02 08:40-04');   -- rechazado
    perform pg_temp.pedido(v_u1, v_l1, 'entregado', 55, '2026-12-03 00:30-04');   -- otro dia
    v_o5 := pg_temp.pedido(v_u3, v_l1, 'solicitado', 25, '2026-12-02 09:30-04');  -- cuenta, sin venta
    perform pg_temp.pedido(v_u2, v_l1, 'entregado', 60, '2026-12-02 08:30-04');   -- solo miro
    perform pg_temp.pedido(v_u1, v_l2, 'entregado', 70, '2026-12-02 08:30-04');   -- otro local
    -- Lo viejo que el cierre borra: una vista de hace dos meses y una ocupacion vieja.
    v_cviejo := gen_random_uuid();
    insert into public.publicidad_campanas
      (id, local_id, dia, nombre, medio_path, medio_tipo, medio_nombre, anunciado,
       categoria, subcategoria, destino, costo, ultimo_aviso)
    values (v_cviejo, v_l1, '2026-10-01', 'Vieja', v_d1 || '/v.jpg', 'foto', 'v.jpg', 'algo',
            'comida', 'Snacks', 'local', 7, 'fin');
    insert into public.publicidad_franjas (campana_id, local_id, dia, hora)
    values (v_cviejo, v_l1, '2026-10-01', 9);
    insert into public.publicidad_vistas (campana_id, user_id, hora, creado_en)
    values (v_cviejo, v_u1, 9, '2026-10-01 09:10-04');
    insert into public.publicidad_ocupacion (dia, hora, usados) values ('2026-11-01', 9, 2);

    v_n := public.publicidad_cierre_diario('2026-12-03 00:10-04');
    perform pg_temp.afirmar(
      v_n = 1
      and (select count(*) from public.publicidad_resultados) = 1,
      'El cierre calcula la campaña de ayer (la de hoy todavia no)');
    perform pg_temp.afirmar(
      (select veces_mostrada from public.publicidad_resultados where campana_id = v_cd) = 3
      and (select toques from public.publicidad_resultados where campana_id = v_cd) = 2
      and (select pedidos from public.publicidad_resultados where campana_id = v_cd) = 2
      and (select ventas_bs from public.publicidad_resultados where campana_id = v_cd) = 40,
      'Atribucion: 3 vistas, 2 toques, 2 pedidos y Bs 40 de ventas (solo lo que vino del anuncio)');
    perform pg_temp.afirmar(
      not exists (select 1 from public.publicidad_vistas where campana_id = v_cviejo)
      and not exists (select 1 from public.publicidad_ocupacion where dia = '2026-11-01')
      and (select count(*) from public.publicidad_vistas where campana_id = v_cd) = 3
      and (select count(*) from public.publicidad_vistas where campana_id = v_ca) = 3,
      'El cierre borra las vistas de mas de 30 dias y la ocupacion vieja, y deja lo reciente');
    v_n := public.publicidad_cierre_diario('2026-12-03 00:11-04');
    perform pg_temp.afirmar(
      v_n = 1
      and (select ventas_bs from public.publicidad_resultados where campana_id = v_cd) = 40
      and (select count(*) from public.publicidad_resultados) = 1,
      'Correr el cierre otra vez da lo mismo (una sola fila por campaña)');
    perform pg_temp.como_interno(v_d1);
    v_json := public.publicidad_estado_en(v_l1, '2026-12-03 14:00-04');
    perform pg_temp.afirmar(
      (select c -> 'resultados' ->> 'toques' from jsonb_array_elements(v_json -> 'campanas') c
        where c ->> 'id' = v_cd::text) = '2'
      and (select (c -> 'resultados' ->> 'ventas_bs')::numeric
             from jsonb_array_elements(v_json -> 'campanas') c
            where c ->> 'id' = v_cd::text) = 40
      and (select c ->> 'estado' from jsonb_array_elements(v_json -> 'campanas') c
            where c ->> 'id' = v_cd::text) = 'finalizada',
      'El estado muestra los resultados guardados de la campaña terminada');
    perform pg_temp.afirmar(
      (select (c -> 'resultados' ->> 'veces_mostrada')::integer
         from jsonb_array_elements(v_json -> 'campanas') c where c ->> 'id' = v_ca::text) = 3,
      'Y la de hoy, calculada en vivo');
    -- Una entrega que llega tarde cuenta en el siguiente cierre.
    perform pg_temp.como_admin();
    update public.orders set status = 'entregado' where id = v_o5;
    v_n := public.publicidad_cierre_diario('2026-12-04 00:10-04');
    perform pg_temp.afirmar(
      v_n >= 1
      and (select ventas_bs from public.publicidad_resultados where campana_id = v_cd) = 65,
      'Una entrega que llega tarde (Bs 25) se suma en el cierre siguiente');
    -- Pasados 3 dias, los resultados quedan como estan.
    perform pg_temp.pedido(v_u1, v_l1, 'entregado', 10, '2026-12-02 08:50-04');
    v_n := public.publicidad_cierre_diario('2026-12-06 00:10-04');
    perform pg_temp.afirmar(
      (select ventas_bs from public.publicidad_resultados where campana_id = v_cd) = 65,
      'Pasados 3 dias los resultados quedan congelados');

    -- --- Permisos -------------------------------------------------------------------
    raise notice '--- Permisos';
    perform pg_temp.afirmar(
      has_function_privilege('authenticated', 'public.publicidad_en_circulacion(text[])', 'execute')
      and has_function_privilege('authenticated', 'public.publicidad_registrar_vistas(jsonb)', 'execute')
      and not has_function_privilege('anon', 'public.publicidad_en_circulacion(text[])', 'execute')
      and not has_function_privilege('anon', 'public.publicidad_registrar_vistas(jsonb)', 'execute'),
      'La app ejecuta lo que circula y el registro de vistas; sin sesion, nada');
    perform pg_temp.afirmar(
      not has_function_privilege('authenticated', 'public.publicidad_avisos_cron(timestamptz)', 'execute')
      and not has_function_privilege('authenticated', 'public.publicidad_cierre_diario(timestamptz)', 'execute')
      and not has_function_privilege('authenticated',
            'public.publicidad_registrar_vistas_en(jsonb,timestamptz)', 'execute')
      and not has_function_privilege('authenticated',
            'public.publicidad_en_circulacion_en(text[],timestamptz)', 'execute')
      and not has_function_privilege('authenticated',
            'public.publicidad_calcular_resultados(uuid)', 'execute')
      and not has_function_privilege('authenticated', 'public.publicidad_resultados_de(uuid)', 'execute'),
      'Los crons, el calculo y los relojes de prueba NO los ejecuta la app');
    perform pg_temp.como(v_u1);
    perform pg_temp.espera_sin_permiso('select count(*) from public.publicidad_vistas',
      'authenticated no lee las vistas directo');
    perform pg_temp.espera_sin_permiso('select count(*) from public.publicidad_resultados',
      'ni los resultados');
    perform pg_temp.espera_sin_permiso(
      'insert into public.publicidad_vistas (campana_id, user_id, hora) select campana_id, user_id, 11 from public.publicidad_vistas',
      'ni inventa vistas');
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select count(*) from cron.job
        where (jobname = 'publicidad-avisos' and schedule = '* * * * *')
           or (jobname = 'publicidad-cierre' and schedule = '10 4 * * *')) = 2,
      'Los dos crons quedaron programados (cada minuto, y 04:10 UTC = 00:10 en Bolivia)');

    -- Borrar una campaña se lleva sus vistas y sus resultados.
    delete from public.publicidad_campanas where id = v_cd;
    perform pg_temp.afirmar(
      not exists (select 1 from public.publicidad_vistas where campana_id = v_cd)
      and not exists (select 1 from public.publicidad_resultados where campana_id = v_cd),
      'Borrar una campaña se lleva sus vistas y sus resultados');

    raise exception 'PRUEBAS_OK';
  exception when raise_exception then
    if sqlerrm <> 'PRUEBAS_OK' then
      raise exception 'No se aplico nada. %', sqlerrm;
    end if;
  end;

  perform pg_temp.como_admin();
  if exists (select 1 from auth.users where email like 'prueba.publicidad.%') then
    raise exception 'quedaron datos de prueba';
  end if;
  raise notice 'Publicidad en circulacion (vistas, avisos y cierre) probada: todo bien.';
end;
$$;

-- ==========================================================================
-- 20261203130700_push_con_destino_comercial: el cuerpo del push
-- ==========================================================================
create or replace function pg_temp.como(p_user uuid)
returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
                     json_build_object('sub', p_user::text)::text, true);
  perform set_config('role', 'authenticated', true);
end;
$$;

-- Con sesion pero sin el rol de la API: para llamar a las internas.
create or replace function pg_temp.como_interno(p_user uuid)
returns void language plpgsql as $$
begin
  perform set_config('role', 'postgres', true);
  perform set_config('request.jwt.claims',
                     json_build_object('sub', p_user::text)::text, true);
end;
$$;

create or replace function pg_temp.como_admin()
returns void language plpgsql as $$
begin
  perform set_config('role', 'postgres', true);
  perform set_config('request.jwt.claims', '', true);
end;
$$;

create or replace function pg_temp.afirmar(p_condicion boolean, p_mensaje text)
returns void language plpgsql as $$
begin
  if p_condicion is true then
    raise notice '  OK   %', p_mensaje;
  else
    raise exception 'FALLO: %', p_mensaje;
  end if;
end;
$$;

create or replace function pg_temp.espera(p_sql text, p_fragmento text, p_mensaje text)
returns void language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when others then
    if position(p_fragmento in sqlerrm) > 0 then
      raise notice '  OK   % (rechazado: %)', p_mensaje, p_fragmento;
      return;
    end if;
    raise exception 'FALLO: % -> error inesperado: %', p_mensaje, sqlerrm;
  end;
  raise exception 'FALLO: % -> NO fue rechazado', p_mensaje;
end;
$$;

create or replace function pg_temp.espera_sin_permiso(p_sql text, p_mensaje text)
returns void language plpgsql as $$
begin
  begin
    execute p_sql;
  exception when insufficient_privilege then
    raise notice '  OK   % (rechazado: sin permiso)', p_mensaje;
    return;
  end;
  raise exception 'FALLO: % -> NO fue rechazado', p_mensaje;
end;
$$;

create or replace function pg_temp.nuevo(p_nombre text)
returns uuid language plpgsql as $$
declare
  v_id      uuid := gen_random_uuid();
  v_carrera text;
begin
  perform pg_temp.como_admin();
  insert into public.institutional_domains (domain, label)
  values ('estudiantes.upsa.edu.bo', 'Estudiantes UPSA')
  on conflict (domain) do nothing;
  select id into v_carrera from public.careers where is_active order by sort_order limit 1;
  if v_carrera is null then
    insert into public.careers (id, name, faculty)
    values ('prueba_publicidad', 'Carrera de prueba', 'Prueba')
    returning id into v_carrera;
  end if;
  insert into auth.users (id, email, raw_user_meta_data, instance_id, aud, role,
                          created_at, updated_at)
  values (v_id, 'prueba.publicidad.' || v_id || '@estudiantes.upsa.edu.bo',
          json_build_object('full_name', p_nombre)::jsonb,
          '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
          now(), now());
  update public.profiles
     set full_name = p_nombre, whatsapp = '59170000000', career_id = v_carrera,
         onboarding_completed = true
   where id = v_id;
  return v_id;
end;
$$;

create or replace function pg_temp.nuevo_local(p_dueno uuid, p_nombre text)
returns uuid language plpgsql as $$
declare
  v_categoria text;
  v_id        uuid;
begin
  perform pg_temp.como_admin();
  select id into v_categoria from public.categories order by sort_order limit 1;
  if v_categoria is null then
    insert into public.categories (id, name, icon_name)
    values ('prueba_publicidad', 'Prueba', 'storefront')
    returning id into v_categoria;
  end if;
  insert into public.stores (owner_id, name, description, category_id, is_personal)
  values (p_dueno, p_nombre, 'Local de prueba', v_categoria, true)
  returning id into v_id;
  return v_id;
end;
$$;

-- Un archivo subido al bucket `anuncios` en la carpeta de ese usuario.
create or replace function pg_temp.medio(p_user uuid)
returns text language plpgsql as $$
declare
  v_path text := p_user || '/' || gen_random_uuid() || '.jpg';
begin
  perform pg_temp.como_admin();
  insert into storage.objects (bucket_id, name, owner)
  values ('anuncios', v_path, p_user);
  return v_path;
end;
$$;

create or replace function pg_temp.producto(p_local uuid, p_nombre text)
returns uuid language plpgsql as $$
declare
  v_id uuid;
begin
  perform pg_temp.como_admin();
  insert into public.products (store_id, name, description, price, emoji, stock, kind)
  values (p_local, p_nombre, 'Prueba', 10, '🍫', 5, 'producto')
  returning id into v_id;
  return v_id;
end;
$$;

-- Programa como ese dueño, con el reloj dado. Quien llama pasa lo que le
-- importa; lo demas es un anuncio de brownies que lleva al local.
create or replace function pg_temp.programar(
  p_dueno    uuid,
  p_local    uuid,
  p_horas    smallint[],
  p_costo    integer default null,
  p_clave    uuid default null,
  p_destino  text default 'local',
  p_producto uuid default null,
  p_enlace   text default null,
  p_nombre   text default 'Brownies',
  p_medio    text default null,
  p_ahora    timestamptz default '2026-12-03 10:00-04',
  p_categoria text default 'postres',
  p_sub      text default 'Repostería'
)
returns jsonb language plpgsql as $$
declare
  v_medio text := coalesce(p_medio, pg_temp.medio(p_dueno));
begin
  perform pg_temp.como_interno(p_dueno);
  return public.publicidad_programar_en(
    p_local, p_nombre, v_medio, 'foto', 'brownies.jpg', 'brownies', p_categoria,
    p_sub, p_destino, p_producto, p_enlace, p_horas,
    coalesce(p_costo, public.publicidad_costo(cardinality(p_horas))), p_clave, p_ahora);
end;
$$;

do $$
declare
  -- La definicion con los espacios juntos, para no depender de como la alinea Postgres.
  v_def  text := lower(regexp_replace(
                   pg_get_functiondef('public.disparar_push()'::regprocedure), '\s+', ' ', 'g'));
  v_user uuid;
  v_id   uuid;
begin
  begin
    -- El cuerpo del push: lo de siempre y los tres datos nuevos.
    perform pg_temp.afirmar(
      v_def like '%''user_id'', new.user_id%' and v_def like '%''title'', new.title%'
      and v_def like '%''body'', new.body%' and v_def like '%''order_id'', new.order_id%'
      and v_def like '%''store_id'', new.store_id%'
      and v_def like '%''product_id'', new.product_id%',
      'El push sigue llevando usuario, titulo, texto, pedido, local y producto');
    perform pg_temp.afirmar(
      v_def like '%''type'', new.type::text%'
      and v_def like '%''acuerdo_id'', new.acuerdo_id%'
      and v_def like '%''campana_id'', new.campana_id%',
      'Y ahora lleva tambien el tipo, el acuerdo y la campaña');
    perform pg_temp.afirmar(
      v_def like '%security definer%' and v_def like '%search_path%extensions%'
      and v_def like '%configuracion_push%',
      'Sigue siendo security definer, con el mismo search_path y la misma configuracion');

    perform pg_temp.afirmar(
      not has_function_privilege('anon', 'public.disparar_push()', 'execute')
      and not has_function_privilege('authenticated', 'public.disparar_push()', 'execute'),
      'La funcion del trigger no la ejecuta la app');

    -- El trigger sigue, encendido, y un aviso nuevo no falla.
    perform pg_temp.afirmar(
      (select count(*) from pg_trigger t
        where t.tgrelid = 'public.notifications'::regclass
          and t.tgname = 'enviar_push_al_notificar'
          and t.tgenabled <> 'D' and not t.tgisinternal
          and t.tgfoid = 'public.disparar_push()'::regprocedure) = 1,
      'El trigger enviar_push_al_notificar sigue ahi, encendido y apuntando a disparar_push');

    v_user := pg_temp.nuevo('Quien recibe');
    perform pg_temp.como_admin();
    insert into public.notifications (user_id, type, title, body)
    values (v_user, 'stock_bajo', 'Un aviso de siempre', 'Sin destino nuevo')
    returning id into v_id;
    perform pg_temp.afirmar(v_id is not null, 'Un aviso de siempre se inserta sin fallar');
    v_id := public.avisar_con_clave(
      v_user, 'anuncio:prueba7', 'anuncio_proximo', 'Anuncio programado', 'Hoy a las 11:00.');
    perform pg_temp.afirmar(v_id is not null,
      'Y uno de publicidad con clave tambien (el push no tumba el insert)');
    v_id := public.avisar_con_clave(
      v_user, 'partners:prueba7', 'partners_invitacion', 'Te invitaron', 'Un local te invito.');
    perform pg_temp.afirmar(v_id is not null, 'Y uno de Partners');

    raise exception 'PRUEBAS_OK';
  exception when raise_exception then
    if sqlerrm <> 'PRUEBAS_OK' then
      raise exception 'No se aplico nada. %', sqlerrm;
    end if;
  end;

  perform pg_temp.como_admin();
  if exists (select 1 from auth.users where email like 'prueba.publicidad.%') then
    raise exception 'quedaron datos de prueba';
  end if;
  raise notice 'Push con destino comercial probado: todo bien.';
end;
$$;

-- ==========================================================================
-- Casos de borde que no caben en las migraciones
-- ==========================================================================
do $$
declare
  v_d    uuid;
  v_l    uuid;
  v_p    uuid;
  v_res  jsonb;
  v_c    uuid;
  v_log  jsonb;
  v_n    integer;
begin
  begin
    v_d := pg_temp.nuevo('Dueno Extra');
    v_l := pg_temp.nuevo_local(v_d, 'Local Extra');

    -- --- Lo que borra la limpieza diaria -----------------------------------------
    raise notice '--- La limpieza de publicaciones';
    v_p := pg_temp.producto(v_l, 'Torta vieja');
    v_res := pg_temp.programar(v_d, v_l, array[14]::smallint[], null, null, 'producto', v_p);
    v_c := (v_res -> 'campana' ->> 'id')::uuid;
    perform pg_temp.como_admin();
    update public.products
       set is_available = false, sold_at = now() - interval '8 days'
     where id = v_p;
    select count(*) into v_n from public.limpiar_publicaciones_vencidas(500);
    perform pg_temp.afirmar(
      v_n >= 1
      and not exists (select 1 from public.products where id = v_p)
      and exists (select 1 from public.publicidad_campanas where id = v_c and product_id is null),
      'La limpieza diaria borra la publicacion vendida y la campaña sigue, sin producto');

    -- --- El push lleva el destino --------------------------------------------------
    -- Solo aqui, en el arnes: se cambia net.http_post por una que anota lo que
    -- le mandan (la transaccion se revierte y todo vuelve a su lugar).
    raise notice '--- El cuerpo del push';
    if exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                where n.nspname = 'net' and p.proname = 'http_post') then
      create temp table push_log (body jsonb);
      create or replace function net.http_post(
        url text, body jsonb default '{}'::jsonb, params jsonb default '{}'::jsonb,
        headers jsonb default '{"Content-Type": "application/json"}'::jsonb,
        timeout_milliseconds integer default 5000
      ) returns bigint language plpgsql as $f$
      begin
        insert into pg_temp.push_log (body) values (body);
        return 0;
      end;
      $f$;
      insert into public.configuracion_push (id, url_funcion, clave_servicio)
      values (true, 'https://ejemplo.invalid/push', 'clave-de-prueba')
      on conflict (id) do update
        set url_funcion = excluded.url_funcion, clave_servicio = excluded.clave_servicio;

      -- Un aviso de publicidad: lleva el tipo y la campaña.
      v_res := pg_temp.programar(v_d, v_l, array[15]::smallint[]);
      v_c := (v_res -> 'campana' ->> 'id')::uuid;
      perform pg_temp.como_admin();
      select body into v_log from pg_temp.push_log
       where body ->> 'campana_id' = v_c::text;
      perform pg_temp.afirmar(
        v_log ->> 'type' = 'anuncio_proximo'
        and v_log ->> 'user_id' = v_d::text
        and v_log ->> 'title' = 'Anuncio programado'
        and v_log -> 'acuerdo_id' = 'null'::jsonb
        and v_log -> 'store_id' = 'null'::jsonb
        and v_log -> 'order_id' = 'null'::jsonb,
        'El push de un anuncio lleva su tipo, el usuario, el titulo y la campaña');

      -- Un aviso de siempre: lleva lo de siempre y el tipo, sin campaña ni acuerdo.
      delete from pg_temp.push_log;
      insert into public.notifications (user_id, type, title, body, store_id)
      values (v_d, 'nuevo_local', 'Nuevo local', 'Abrio uno', v_l);
      select body into v_log from pg_temp.push_log limit 1;
      perform pg_temp.afirmar(
        v_log ->> 'type' = 'nuevo_local'
        and v_log ->> 'store_id' = v_l::text
        and v_log -> 'campana_id' = 'null'::jsonb
        and v_log -> 'acuerdo_id' = 'null'::jsonb
        and v_log ? 'product_id' and v_log ? 'order_id',
        'El push de un aviso de siempre sigue llevando su local, y ahora el tipo');

      -- Sin configurar, el aviso se inserta y no sale nada.
      delete from public.configuracion_push;
      delete from pg_temp.push_log;
      insert into public.notifications (user_id, type, title, body)
      values (v_d, 'stock_bajo', 'Sin push', 'Sin configurar');
      perform pg_temp.afirmar(
        not exists (select 1 from pg_temp.push_log),
        'Sin configuracion de push el aviso se guarda y no sale nada');
    else
      raise notice '  (sin net.http_post: se omite la prueba del cuerpo del push)';
    end if;

    raise exception 'PRUEBAS_OK';
  exception when raise_exception then
    if sqlerrm <> 'PRUEBAS_OK' then
      raise exception 'No se aplico nada. %', sqlerrm;
    end if;
  end;

  perform pg_temp.como_admin();
  if exists (select 1 from auth.users where email like 'prueba.publicidad.%') then
    raise exception 'quedaron datos de prueba';
  end if;
  raise notice 'Casos de borde de Publicidad probados: todo bien.';
end;
$$;

rollback;
