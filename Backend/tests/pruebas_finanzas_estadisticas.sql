-- ============================================================================
-- PRUEBAS · Mis finanzas: Estadisticas (gratis) e Inventario (Pro)
--
-- COMO EJECUTAR: python Backend/tests/correr_pruebas.py (corre todos los
-- pruebas_*.sql). Todo va dentro de una transaccion que se revierte.
--
-- Las funciones que dependen del reloj se prueban por su version interna
-- (`finanzas_..._en(..., p_ahora)`), que las pruebas pueden ejecutar porque
-- corren como el dueño de la base y solo fijan el usuario con el JWT. El
-- calendario es el del test del cliente: jueves 3 de diciembre de 2026, 10:00
-- en La Paz.
--
-- Esto repite, tal cual, las pruebas que lleva dentro
-- 20261203130800_finanzas_estadisticas (para poder volver a correrlas sobre una
-- base ya migrada) y agrega los casos de borde de abajo. Si cambias las de la
-- migracion, cambia tambien aqui.
-- ============================================================================

begin;

-- El reloj de las pruebas es el jueves 3 de diciembre de 2026, 10:00 en La Paz.
create or replace function pg_temp.fin_como(p_user uuid)
returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
                     json_build_object('sub', p_user::text)::text, true);
  perform set_config('role', 'authenticated', true);
end;
$$;

-- Con sesion pero sin el rol de la API: para llamar a las internas.
create or replace function pg_temp.fin_como_interno(p_user uuid)
returns void language plpgsql as $$
begin
  perform set_config('role', 'postgres', true);
  perform set_config('request.jwt.claims',
                     json_build_object('sub', p_user::text)::text, true);
end;
$$;

create or replace function pg_temp.fin_como_admin()
returns void language plpgsql as $$
begin
  perform set_config('role', 'postgres', true);
  perform set_config('request.jwt.claims', '', true);
end;
$$;

create or replace function pg_temp.fin_afirmar(p_condicion boolean, p_mensaje text)
returns void language plpgsql as $$
begin
  if p_condicion is true then
    raise notice '  OK   %', p_mensaje;
  else
    raise exception 'FALLO: %', p_mensaje;
  end if;
end;
$$;

create or replace function pg_temp.fin_espera(p_sql text, p_fragmento text, p_mensaje text)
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

create or replace function pg_temp.fin_espera_sin_permiso(p_sql text, p_mensaje text)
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

create or replace function pg_temp.fin_nuevo(p_nombre text)
returns uuid language plpgsql as $$
declare
  v_id      uuid := gen_random_uuid();
  v_carrera text;
begin
  perform pg_temp.fin_como_admin();
  insert into public.institutional_domains (domain, label)
  values ('estudiantes.upsa.edu.bo', 'Estudiantes UPSA')
  on conflict (domain) do nothing;
  select id into v_carrera from public.careers where is_active order by sort_order limit 1;
  if v_carrera is null then
    insert into public.careers (id, name, faculty)
    values ('prueba_finanzas', 'Carrera de prueba', 'Prueba')
    returning id into v_carrera;
  end if;
  insert into auth.users (id, email, raw_user_meta_data, instance_id, aud, role,
                          created_at, updated_at)
  values (v_id, 'prueba.finanzas.' || v_id || '@estudiantes.upsa.edu.bo',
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

create or replace function pg_temp.fin_local(p_dueno uuid, p_nombre text)
returns uuid language plpgsql as $$
declare
  v_categoria text;
  v_id        uuid;
begin
  perform pg_temp.fin_como_admin();
  select id into v_categoria from public.categories order by sort_order limit 1;
  if v_categoria is null then
    insert into public.categories (id, name, icon_name)
    values ('prueba_finanzas', 'Prueba', 'storefront')
    returning id into v_categoria;
  end if;
  insert into public.stores (owner_id, name, description, category_id, is_personal)
  values (p_dueno, p_nombre, 'Local de prueba', v_categoria, true)
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function pg_temp.fin_producto(
  p_local uuid, p_nombre text, p_emoji text, p_precio numeric, p_stock integer
)
returns uuid language plpgsql as $$
declare
  v_id uuid;
begin
  perform pg_temp.fin_como_admin();
  insert into public.products (store_id, name, description, price, emoji, stock, kind)
  values (p_local, p_nombre, 'Prueba', p_precio, p_emoji, p_stock, 'producto')
  returning id into v_id;
  return v_id;
end;
$$;

-- Un pedido con sus productos, directo en las tablas y con su fecha:
-- p_items = [{"p": <producto>, "q": cantidad}, ...] al precio del producto.
create or replace function pg_temp.fin_pedido(
  p_comprador uuid, p_local uuid, p_estado text, p_creado timestamptz,
  p_items jsonb, p_envio numeric default 0
)
returns uuid language plpgsql as $$
declare
  v_id       uuid;
  v_subtotal numeric;
begin
  perform pg_temp.fin_como_admin();
  select sum(pr.price * (e ->> 'q')::integer) into v_subtotal
    from jsonb_array_elements(p_items) e
    join public.products pr on pr.id = (e ->> 'p')::uuid;
  insert into public.orders (buyer_id, store_id, seller_id, status, subtotal,
                             delivery_cost, total, expires_at, created_at)
  select p_comprador, s.id, s.owner_id, p_estado::public.estado_pedido, v_subtotal,
         p_envio, v_subtotal + p_envio, p_creado + interval '1 day', p_creado
    from public.stores s where s.id = p_local
  returning id into v_id;
  insert into public.order_items (order_id, product_id, product_name, product_emoji,
                                  unit_price, quantity)
  select v_id, pr.id, pr.name, pr.emoji, pr.price, (e ->> 'q')::integer
    from jsonb_array_elements(p_items) e
    join public.products pr on pr.id = (e ->> 'p')::uuid;
  return v_id;
end;
$$;

-- Una venta en mano, con su fecha.
create or replace function pg_temp.fin_en_mano(
  p_dueno uuid, p_local uuid, p_producto uuid, p_cantidad integer, p_creada timestamptz
)
returns void language plpgsql as $$
begin
  perform pg_temp.fin_como_admin();
  insert into public.quick_sales (store_id, seller_id, product_id, product_name,
                                  product_emoji, unit_price, quantity, created_at)
  select p_local, p_dueno, pr.id, pr.name, pr.emoji, pr.price, p_cantidad, p_creada
    from public.products pr where pr.id = p_producto;
end;
$$;

do $$
declare
  v_d1 uuid; v_d2 uuid; v_d3 uuid; v_ana uuid; v_beto uuid;
  v_l1 uuid; v_l2 uuid; v_l3 uuid;
  v_saltena uuid; v_menu uuid; v_cafe uuid; v_brownie uuid;
  v_s3 uuid; v_m3 uuid; v_b3 uuid; v_c3 uuid; v_j3 uuid;
  v_camp uuid; v_camp2 uuid;
  v_json jsonb;
  v_mes jsonb;
begin
  begin
    v_d1 := pg_temp.fin_nuevo('Dueno Uno');      -- Pro
    v_d2 := pg_temp.fin_nuevo('Dueno Dos');      -- sin Pro
    v_d3 := pg_temp.fin_nuevo('Dueno Tres');     -- Pro
    v_ana := pg_temp.fin_nuevo('Ana');
    v_beto := pg_temp.fin_nuevo('Beto');
    v_l1 := pg_temp.fin_local(v_d1, 'Saltenas Dona Rosa');
    v_l2 := pg_temp.fin_local(v_d2, 'Cafe Altura');
    v_l3 := pg_temp.fin_local(v_d3, 'Dulce Campus');
    insert into public.pro_miembros (user_id, origen, vence_en)
    values (v_d1, 'regalo', null), (v_d3, 'regalo', null);

    v_saltena := pg_temp.fin_producto(v_l1, 'Salteña de pollo', '🥟', 5, 7);
    v_menu    := pg_temp.fin_producto(v_l1, 'Menú del día', '🍛', 25, 2);
    v_cafe    := pg_temp.fin_producto(v_l1, 'Café americano', '☕', 6, 40);
    v_brownie := pg_temp.fin_producto(v_l1, 'Brownie', '🍫', 8, 9);

    -- --- Lo vendido -----------------------------------------------------------
    raise notice '--- Estadisticas';
    -- Semana del lunes 30 de noviembre al domingo 6 de diciembre.
    perform pg_temp.fin_pedido(v_beto, v_l1, 'entregado', '2026-11-30 08:00-04',
              jsonb_build_array(jsonb_build_object('p', v_saltena, 'q', 4)));      -- 20
    perform pg_temp.fin_pedido(v_ana, v_l1, 'entregado', '2026-12-01 12:30-04',
              jsonb_build_array(jsonb_build_object('p', v_menu, 'q', 2)), 2);      -- 52 con envio
    perform pg_temp.fin_pedido(v_ana, v_l1, 'solicitado', '2026-12-01 15:00-04',
              jsonb_build_array(jsonb_build_object('p', v_menu, 'q', 1)));         -- no cuenta
    perform pg_temp.fin_en_mano(v_d1, v_l1, v_brownie, 3, '2026-12-02 19:00-04');  -- 24
    perform pg_temp.fin_pedido(v_ana, v_l1, 'entregado', '2026-12-03 09:00-04',
              jsonb_build_array(jsonb_build_object('p', v_saltena, 'q', 3),
                                jsonb_build_object('p', v_cafe, 'q', 1)));         -- 21
    perform pg_temp.fin_en_mano(v_d1, v_l1, v_saltena, 2, '2026-12-03 08:30-04');  -- 10
    -- La semana pasada: un martes de 100.
    perform pg_temp.fin_pedido(v_beto, v_l1, 'entregado', '2026-11-24 10:00-04',
              jsonb_build_array(jsonb_build_object('p', v_saltena, 'q', 20)));
    -- Lo que NO es de este local ni esta entregado.
    perform pg_temp.fin_pedido(v_beto, v_l2, 'entregado', '2026-12-02 10:00-04',
              jsonb_build_array(jsonb_build_object('p',
                pg_temp.fin_producto(v_l2, 'Cafe solo', '☕', 9, 5), 'q', 1)));
    perform pg_temp.fin_pedido(v_beto, v_l1, 'rechazado', '2026-12-02 10:00-04',
              jsonb_build_array(jsonb_build_object('p', v_menu, 'q', 3)));

    -- Anuncios del martes 1: uno en las horas 11 y 12 (12 creditos) y otro a las
    -- 14 (7). Ana toca el primero a las 11:10 y el segundo a las 14:05, asi que
    -- su pedido entregado de las 12:30 y el de las 15:00 (aun en curso) vinieron
    -- de un anuncio, cada uno una sola vez aunque haya dos anuncios. El del jueves,
    -- no: ese dia no toco nada. Y uno de hoy (7 creditos).
    perform pg_temp.fin_como_admin();
    insert into storage.objects (bucket_id, name, owner)
    values ('anuncios', v_d1 || '/menu.jpg', v_d1);
    perform pg_temp.fin_como_interno(v_d1);
    v_camp := (public.publicidad_programar_en(
      v_l1, 'Menu del dia', v_d1 || '/menu.jpg', 'foto', 'menu.jpg', 'menu', 'comida',
      'Snacks', 'local', null, null, array[11, 12]::smallint[], 12, null,
      '2026-12-01 06:00-04') -> 'campana' ->> 'id')::uuid;
    v_camp2 := (public.publicidad_programar_en(
      v_l1, 'Cafe de la tarde', v_d1 || '/menu.jpg', 'foto', 'menu.jpg', 'cafe',
      'comida', 'Snacks', 'local', null, null, array[14]::smallint[], 7, null,
      '2026-12-01 06:00-04') -> 'campana' ->> 'id')::uuid;
    perform public.publicidad_programar_en(
      v_l1, 'Brownies de hoy', v_d1 || '/menu.jpg', 'foto', 'menu.jpg', 'brownies',
      'comida', 'Snacks', 'local', null, null, array[15]::smallint[], 7, null,
      '2026-12-03 10:00-04');
    perform pg_temp.fin_como_admin();
    insert into public.publicidad_vistas (campana_id, user_id, hora, toco,
                                          primer_toque_en, creado_en)
    values (v_camp, v_ana, 11, true, '2026-12-01 11:10-04', '2026-12-01 11:10-04'),
           (v_camp, v_beto, 11, false, null, '2026-12-01 11:20-04'),
           (v_camp2, v_ana, 14, true, '2026-12-01 14:05-04', '2026-12-01 14:05-04');

    -- --- Semana --------------------------------------------------------------
    perform pg_temp.fin_como_interno(v_d1);
    v_json := public.finanzas_estadisticas_en(v_l1, 'semana', '2026-12-03 10:00-04');
    perform pg_temp.fin_afirmar(
      v_json ->> 'periodo' = 'semana' and v_json ->> 'desde' = '2026-11-30'
      and v_json ->> 'hasta' = '2026-12-06',
      'La semana va del lunes 30 de noviembre al domingo 6 de diciembre');
    perform pg_temp.fin_afirmar(
      (v_json ->> 'ventas_bs')::numeric = 127
      and (v_json ->> 'pedidos_app')::integer = 3
      and (v_json ->> 'ventas_en_mano')::integer = 2
      and (v_json ->> 'pedidos')::integer = 5
      and (v_json ->> 'pedidos')::integer
          = (v_json ->> 'pedidos_app')::integer + (v_json ->> 'ventas_en_mano')::integer,
      'Suma: 3 pedidos entregados + 2 ventas en mano = 5, y Bs 127 (envio incluido; ni el solicitado, ni el rechazado, ni el de otro local)');
    perform pg_temp.fin_afirmar(
      v_json -> 'ventas' = '[20, 52, 24, 31, 0, 0, 0]'::jsonb
      and (select sum(x::numeric) from jsonb_array_elements_text(v_json -> 'ventas') x)
          = (v_json ->> 'ventas_bs')::numeric
      and v_json -> 'etiquetas' = '["L", "M", "X", "J", "V", "S", "D"]'::jsonb,
      'Las barras de la semana suman lo mismo que el total: L 20, M 52, X 24, J 31');
    perform pg_temp.fin_afirmar(
      (v_json ->> 'ventas_anteriores_bs')::numeric = 100
      and v_json -> 'ventas_anteriores' = '[0, 100, 0, 0, 0, 0, 0]'::jsonb,
      'La semana pasada: Bs 100, un martes');
    perform pg_temp.fin_afirmar(
      (select jsonb_agg(b ->> 'nombre') from jsonb_array_elements(v_json -> 'por_horario') b)
        = '["Mañana", "Mediodía", "Tarde", "Noche"]'::jsonb
      and (select jsonb_agg(b ->> 'horas') from jsonb_array_elements(v_json -> 'por_horario') b)
        = '["7 a 11", "11 a 14", "14 a 18", "18 a 22"]'::jsonb
      and (select jsonb_agg((b ->> 'ventas_bs')::numeric) from jsonb_array_elements(v_json -> 'por_horario') b)
        = '[51, 52, 0, 24]'::jsonb,
      'Por horario, en los 4 bloques 7-11, 11-14, 14-18 y 18-22: 51, 52, 0 y 24');
    perform pg_temp.fin_afirmar(
      jsonb_array_length(v_json -> 'mas_vendidos') = 3
      and (v_json -> 'mas_vendidos' -> 0 ->> 'nombre') = 'Salteña de pollo'
      and (v_json -> 'mas_vendidos' -> 0 ->> 'unidades')::integer = 9
      and (v_json -> 'mas_vendidos' -> 0 ->> 'emoji') = '🥟'
      and (v_json -> 'mas_vendidos' -> 1 ->> 'nombre') = 'Brownie'
      and (v_json -> 'mas_vendidos' -> 1 ->> 'unidades')::integer = 3
      and (v_json -> 'mas_vendidos' -> 2 ->> 'nombre') = 'Menú del día'
      and (v_json -> 'mas_vendidos' -> 2 ->> 'unidades')::integer = 2,
      'Los 3 mas vendidos, de mayor a menor (pedidos y ventas en mano juntos): salteña 9, brownie 3, menu 2; el cafe (1) queda fuera');
    perform pg_temp.fin_afirmar(
      (v_json ->> 'pedidos_por_publicidad')::integer = 1
      and (v_json ->> 'pedidos_por_publicidad_total')::integer = 2
      and (v_json ->> 'ventas_por_publicidad_bs')::numeric = 52
      and (v_json ->> 'inversion_creditos')::integer = 26,
      'Publicidad: 1 pedido entregado (Bs 52) por anuncio, 2 contando el que sigue en curso (sin repetir con dos anuncios); se invirtieron 26 creditos');

    -- --- Mes -----------------------------------------------------------------
    v_mes := public.finanzas_estadisticas_en(v_l1, 'mes', '2026-12-03 10:00-04');
    perform pg_temp.fin_afirmar(
      v_mes ->> 'desde' = '2026-12-01' and v_mes ->> 'hasta' = '2026-12-31'
      and (v_mes ->> 'ventas_bs')::numeric = 107
      and (v_mes ->> 'pedidos')::integer = 4
      and v_mes -> 'ventas' = '[107, 0, 0, 0]'::jsonb
      and v_mes -> 'etiquetas' = '["Sem 1", "Sem 2", "Sem 3", "Sem 4"]'::jsonb,
      'El mes de diciembre: Bs 107 en 4 ventas (lo del 30 de noviembre no cuenta), todo en la Sem 1');
    perform pg_temp.fin_afirmar(
      (v_mes ->> 'ventas_anteriores_bs')::numeric = 120
      and v_mes -> 'ventas_anteriores' = '[0, 0, 0, 120]'::jsonb,
      'El mes pasado: Bs 120 en la Sem 4 (del 22 al 30 de noviembre)');
    perform pg_temp.fin_afirmar(
      (select jsonb_agg((b ->> 'ventas_bs')::numeric) from jsonb_array_elements(v_mes -> 'por_horario') b)
        = '[31, 52, 0, 24]'::jsonb
      and (v_mes -> 'mas_vendidos' -> 0 ->> 'unidades')::integer = 5
      and (v_mes -> 'mas_vendidos' -> 2 ->> 'nombre') = 'Menú del día'
      and (v_mes ->> 'pedidos_por_publicidad')::integer = 1
      and (v_mes ->> 'inversion_creditos')::integer = 26,
      'El mes tambien trae horarios, lo mas vendido (salteña 5) y la publicidad');

    -- --- Quien puede ----------------------------------------------------------
    raise notice '--- Permisos y reglas';
    perform pg_temp.fin_como_interno(v_d2);
    v_json := public.finanzas_estadisticas_en(v_l2, 'semana', '2026-12-03 10:00-04');
    perform pg_temp.fin_afirmar(
      (v_json ->> 'ventas_bs')::numeric = 9 and (v_json ->> 'pedidos')::integer = 1,
      'Un dueño sin Pro ve sus estadisticas (solo las de su local)');
    perform pg_temp.fin_espera(
      format('select public.finanzas_estadisticas_en(%L, ''semana'', now())', v_l1),
      'LOCAL_AJENO_O_INEXISTENTE', 'Sin ser el dueño no se ven las estadisticas de otro local');
    perform pg_temp.fin_como_interno(v_d1);
    perform pg_temp.fin_espera(
      format('select public.finanzas_estadisticas_en(%L, ''semana'', now())', v_l2),
      'LOCAL_AJENO_O_INEXISTENTE', 'Ni con Pro');
    perform pg_temp.fin_espera(
      format('select public.finanzas_inventario_en(%L, now())', v_l2),
      'LOCAL_AJENO_O_INEXISTENTE', 'Ni el inventario de otro local');
    perform pg_temp.fin_espera(
      format('select public.finanzas_estadisticas_en(%L, ''año'', now())', v_l1),
      'PERIODO_INVALIDO', 'Un periodo desconocido da error');
    perform pg_temp.fin_como_admin();
    perform pg_temp.fin_espera(
      format('select public.finanzas_estadisticas_en(%L, ''semana'', now())', v_l1),
      'NO_AUTENTICADO', 'Sin sesion no se ve nada');
    perform pg_temp.fin_como_interno(v_d2);
    perform pg_temp.fin_espera(
      format('select public.finanzas_inventario_en(%L, now())', v_l2),
      'SIN_PRO', 'Sin Pro no hay inventario, ni del local propio');
    perform pg_temp.fin_como(v_d1);
    perform pg_temp.fin_afirmar(
      jsonb_typeof(public.finanzas_estadisticas(v_l1, 'semana')) = 'object'
      and jsonb_typeof(public.finanzas_inventario(v_l1)) = 'object',
      'Las dos funciones de la app responden con el reloj del servidor');

    -- --- Inventario -----------------------------------------------------------
    raise notice '--- Inventario';
    v_s3 := pg_temp.fin_producto(v_l3, 'Salteña de pollo', '🥟', 5, 7);
    v_m3 := pg_temp.fin_producto(v_l3, 'Menú del día', '🍛', 25, 2);
    v_b3 := pg_temp.fin_producto(v_l3, 'Brownie', '🍫', 8, 9);
    v_c3 := pg_temp.fin_producto(v_l3, 'Café americano', '☕', 6, 40);
    v_j3 := pg_temp.fin_producto(v_l3, 'Jugo', '🧃', 5, 0);
    -- Los 4 viernes anteriores (mañana es viernes 4): salteña 8 cada uno, menu
    -- 2+3+2+2, brownie 3+5+4+4. Un jueves de 50 salteñas que no debe contar.
    perform pg_temp.fin_en_mano(v_d3, v_l3, v_s3, 8, '2026-11-06 12:00-04');
    perform pg_temp.fin_en_mano(v_d3, v_l3, v_s3, 8, '2026-11-13 12:00-04');
    perform pg_temp.fin_en_mano(v_d3, v_l3, v_s3, 8, '2026-11-20 12:00-04');
    perform pg_temp.fin_en_mano(v_d3, v_l3, v_s3, 8, '2026-11-27 12:00-04');
    perform pg_temp.fin_en_mano(v_d3, v_l3, v_s3, 50, '2026-11-26 12:00-04');
    perform pg_temp.fin_en_mano(v_d3, v_l3, v_m3, 2, '2026-11-06 13:00-04');
    perform pg_temp.fin_en_mano(v_d3, v_l3, v_m3, 3, '2026-11-13 13:00-04');
    perform pg_temp.fin_en_mano(v_d3, v_l3, v_m3, 2, '2026-11-20 13:00-04');
    perform pg_temp.fin_en_mano(v_d3, v_l3, v_m3, 2, '2026-11-27 13:00-04');
    perform pg_temp.fin_en_mano(v_d3, v_l3, v_b3, 3, '2026-11-06 16:00-04');
    perform pg_temp.fin_en_mano(v_d3, v_l3, v_b3, 5, '2026-11-13 16:00-04');
    perform pg_temp.fin_en_mano(v_d3, v_l3, v_b3, 4, '2026-11-20 16:00-04');
    perform pg_temp.fin_en_mano(v_d3, v_l3, v_b3, 4, '2026-11-27 16:00-04');
    -- Hoy: 3 salteñas por la app, 2 en mano y 1 cafe en mano; un pedido de 10
    -- que sigue solicitado y no cuenta.
    perform pg_temp.fin_pedido(v_ana, v_l3, 'entregado', '2026-12-03 08:00-04',
              jsonb_build_array(jsonb_build_object('p', v_s3, 'q', 3)));
    perform pg_temp.fin_pedido(v_ana, v_l3, 'solicitado', '2026-12-03 09:30-04',
              jsonb_build_array(jsonb_build_object('p', v_s3, 'q', 10)));
    perform pg_temp.fin_en_mano(v_d3, v_l3, v_s3, 2, '2026-12-03 09:00-04');
    perform pg_temp.fin_en_mano(v_d3, v_l3, v_c3, 1, '2026-12-03 09:30-04');

    perform pg_temp.fin_como_interno(v_d3);
    v_json := public.finanzas_inventario_en(v_l3, '2026-12-03 10:00-04');
    perform pg_temp.fin_afirmar(
      (v_json ->> 'dia')::integer = 5 and v_json ->> 'dia_manana' = 'viernes'
      and jsonb_array_length(v_json -> 'items') = 4,
      'Mañana es viernes; el jugo (sin stock ni ventas) no aparece');
    perform pg_temp.fin_afirmar(
      (select jsonb_agg(i ->> 'nombre') from jsonb_array_elements(v_json -> 'items') i)
        = '["Salteña de pollo", "Café americano", "Brownie", "Menú del día"]'::jsonb,
      'Primero lo que mas se vendio hoy');
    perform pg_temp.fin_afirmar(
      (select (i ->> 'existencias')::integer = 7 and (i ->> 'vendidas')::integer = 5
          and (i ->> 'preparadas')::integer = 12
          and (i ->> 'promedio_manana')::numeric = 8
          and (i ->> 'objetivo_manana')::integer = 10
          and (i ->> 'recomendado_manana')::integer = 3
         from jsonb_array_elements(v_json -> 'items') i where i ->> 'id' = v_s3::text),
      'Salteña: quedan 7, vendio 5 hoy (3 por la app + 2 en mano) = 12 preparadas; promedio 8, techo(8 x 1,15) = 10, menos 7 = 3');
    perform pg_temp.fin_afirmar(
      (select (i ->> 'promedio_manana')::numeric = 2.3
          and (i ->> 'objetivo_manana')::integer = 3
          and (i ->> 'recomendado_manana')::integer = 1
         from jsonb_array_elements(v_json -> 'items') i where i ->> 'id' = v_m3::text),
      'Menu: (2+3+2+2)/4 = 2,25; techo(2,25 x 1,15) = 3; menos 2 = 1');
    perform pg_temp.fin_afirmar(
      (select (i ->> 'promedio_manana')::numeric = 4
          and (i ->> 'objetivo_manana')::integer = 5
          and (i ->> 'recomendado_manana')::integer = 0
         from jsonb_array_elements(v_json -> 'items') i where i ->> 'id' = v_b3::text),
      'Brownie: promedio 4, techo(4,6) = 5, pero ya hay 9: recomienda 0 (nunca negativo)');
    perform pg_temp.fin_afirmar(
      (select (i ->> 'existencias')::integer = 40 and (i ->> 'preparadas')::integer = 41
          and (i ->> 'recomendado_manana')::integer = 0
         from jsonb_array_elements(v_json -> 'items') i where i ->> 'id' = v_c3::text),
      'Cafe: sin historial de viernes, no recomienda nada');

    -- --- Permisos de las funciones -------------------------------------------------
    perform pg_temp.fin_como_admin();
    perform pg_temp.fin_afirmar(
      has_function_privilege('authenticated', 'public.finanzas_estadisticas(uuid,text)', 'execute')
      and has_function_privilege('authenticated', 'public.finanzas_inventario(uuid)', 'execute')
      and not has_function_privilege('anon', 'public.finanzas_estadisticas(uuid,text)', 'execute')
      and not has_function_privilege('anon', 'public.finanzas_inventario(uuid)', 'execute'),
      'La app ejecuta estadisticas e inventario; sin sesion, nada');
    perform pg_temp.fin_afirmar(
      not has_function_privilege('authenticated', 'public.finanzas_estadisticas_en(uuid,text,timestamptz)', 'execute')
      and not has_function_privilege('authenticated', 'public.finanzas_inventario_en(uuid,timestamptz)', 'execute')
      and not has_function_privilege('authenticated', 'public.finanzas_publicidad_del_periodo(uuid,date,date)', 'execute')
      and not has_function_privilege('authenticated', 'public.finanzas_exigir_dueno(uuid)', 'execute'),
      'Los relojes de prueba y las piezas internas NO las ejecuta la app');

    raise exception 'PRUEBAS_OK';
  exception when raise_exception then
    if sqlerrm <> 'PRUEBAS_OK' then
      raise exception 'No se aplico nada. %', sqlerrm;
    end if;
  end;

  perform pg_temp.fin_como_admin();
  if exists (select 1 from auth.users where email like 'prueba.finanzas.%') then
    raise exception 'quedaron datos de prueba';
  end if;
  raise notice 'Finanzas (estadisticas e inventario) probadas: todo bien.';
end;
$$;

-- ==========================================================================
-- Casos de borde (solo aqui, no en la migracion)
-- ==========================================================================
-- Un pedido de un solo producto.
create or replace function pg_temp.fin_uno(
  p_comprador uuid, p_local uuid, p_estado text, p_creado timestamptz,
  p_producto uuid, p_q integer default 1
)
returns uuid language sql as $$
  select pg_temp.fin_pedido(p_comprador, p_local, p_estado, p_creado,
           jsonb_build_array(jsonb_build_object('p', p_producto, 'q', p_q)));
$$;

do $$
declare
  v_ana uuid; v_beto uuid; v_carla uuid;
  v_dv uuid; v_lv uuid;                       -- local sin ventas
  v_db uuid; v_lb uuid; v_pan_b uuid;         -- frontera de semana
  v_dc uuid; v_lc uuid; v_te_c uuid;          -- bloques horarios
  v_dd uuid; v_ld uuid; v_te_d uuid;          -- frontera de mes
  v_de uuid; v_le uuid;                       -- empates y producto borrado
  v_pe1 uuid; v_pe2 uuid; v_pe3 uuid; v_pe4 uuid; v_pe5 uuid;
  v_df uuid; v_lf uuid; v_dg uuid; v_lg uuid; v_pf uuid; -- atribucion
  v_cf uuid; v_cg uuid;
  v_dh uuid; v_lh uuid;                       -- local desactivado
  v_dp uuid; v_lp uuid;                       -- Pro vencido
  v_da uuid; v_la uuid;                       -- administrador
  v_di uuid; v_li uuid;                       -- inventario
  v_pan_i uuid; v_viejo uuid; v_hoy23 uuid; v_manana uuid;
  v_json jsonb;
  v_dias text[] := '{}';
  v_t timestamptz;
begin
  begin
    v_ana := pg_temp.fin_nuevo('Ana');
    v_beto := pg_temp.fin_nuevo('Beto');
    v_carla := pg_temp.fin_nuevo('Carla');

    -- --- Un local sin ventas ------------------------------------------------
    raise notice '--- Borde: sin ventas';
    v_dv := pg_temp.fin_nuevo('Dueno Vacio');
    v_lv := pg_temp.fin_local(v_dv, 'Local Vacio');
    insert into public.pro_miembros (user_id, origen, vence_en) values (v_dv, 'regalo', null);
    perform pg_temp.fin_como_interno(v_dv);
    v_json := public.finanzas_estadisticas_en(v_lv, 'semana', '2026-12-03 10:00-04');
    perform pg_temp.fin_afirmar(
      (v_json ->> 'ventas_bs')::numeric = 0 and (v_json ->> 'pedidos')::integer = 0
      and v_json -> 'ventas' = '[0, 0, 0, 0, 0, 0, 0]'::jsonb
      and v_json -> 'ventas_anteriores' = '[0, 0, 0, 0, 0, 0, 0]'::jsonb
      and v_json -> 'mas_vendidos' = '[]'::jsonb
      and jsonb_array_length(v_json -> 'por_horario') = 4
      and (select bool_and((b ->> 'ventas_bs')::numeric = 0)
             from jsonb_array_elements(v_json -> 'por_horario') b)
      and (v_json ->> 'pedidos_por_publicidad')::integer = 0
      and (v_json ->> 'inversion_creditos')::integer = 0,
      'Un local sin ventas: todo en cero, 7 barras, 4 bloques y ningun producto');
    v_json := public.finanzas_estadisticas_en(v_lv, 'mes', '2026-12-03 10:00-04');
    perform pg_temp.fin_afirmar(
      jsonb_array_length(v_json -> 'ventas') = 4
      and jsonb_array_length(v_json -> 'ventas_anteriores') = 4,
      'Y el mes, 4 barras');
    perform pg_temp.fin_afirmar(
      public.finanzas_inventario_en(v_lv, '2026-12-03 10:00-04') -> 'items' = '[]'::jsonb,
      'Sin productos, el inventario esta vacio (y no falla)');

    -- --- Frontera de semana: domingo 23:30 y lunes 00:10, hora de La Paz --------
    raise notice '--- Borde: domingo y lunes';
    v_db := pg_temp.fin_nuevo('Dueno Semana');
    v_lb := pg_temp.fin_local(v_db, 'Local Semana');
    v_pan_b := pg_temp.fin_producto(v_lb, 'Pan', '🥖', 10, 50);
    perform pg_temp.fin_uno(v_ana, v_lb, 'entregado', '2026-12-06 23:30-04', v_pan_b, 1);  -- 10
    perform pg_temp.fin_uno(v_ana, v_lb, 'entregado', '2026-12-07 00:10-04', v_pan_b, 2);  -- 20
    perform pg_temp.fin_como_interno(v_db);
    v_json := public.finanzas_estadisticas_en(v_lb, 'semana', '2026-12-07 09:00-04');
    perform pg_temp.fin_afirmar(
      v_json ->> 'desde' = '2026-12-07' and v_json ->> 'hasta' = '2026-12-13'
      and (v_json ->> 'ventas_bs')::numeric = 20
      and v_json -> 'ventas' = '[20, 0, 0, 0, 0, 0, 0]'::jsonb
      and (v_json ->> 'ventas_anteriores_bs')::numeric = 10
      and v_json -> 'ventas_anteriores' = '[0, 0, 0, 0, 0, 0, 10]'::jsonb,
      'El domingo 23:30 (hora de La Paz) es de la semana pasada y el lunes 00:10 de esta');

    -- --- Los bloques horarios: justo en sus bordes -------------------------------
    raise notice '--- Borde: bloques horarios';
    v_dc := pg_temp.fin_nuevo('Dueno Bloques');
    v_lc := pg_temp.fin_local(v_dc, 'Local Bloques');
    v_te_c := pg_temp.fin_producto(v_lc, 'Te', '🍵', 4, 50);
    foreach v_t in array array[
      '2026-12-09 06:59-04', '2026-12-09 07:00-04', '2026-12-09 10:59-04',
      '2026-12-09 11:00-04', '2026-12-09 13:59-04', '2026-12-09 14:00-04',
      '2026-12-09 17:59-04', '2026-12-09 18:00-04', '2026-12-09 21:59-04',
      '2026-12-09 22:00-04']::timestamptz[]
    loop
      perform pg_temp.fin_uno(v_ana, v_lc, 'entregado', v_t, v_te_c, 1);
    end loop;
    perform pg_temp.fin_como_interno(v_dc);
    v_json := public.finanzas_estadisticas_en(v_lc, 'semana', '2026-12-09 12:00-04');
    perform pg_temp.fin_afirmar(
      (select jsonb_agg((b ->> 'ventas_bs')::numeric) from jsonb_array_elements(v_json -> 'por_horario') b)
        = '[8, 8, 8, 8]'::jsonb
      and (v_json ->> 'ventas_bs')::numeric = 40
      and (v_json ->> 'pedidos')::integer = 10
      and v_json -> 'ventas' = '[0, 0, 40, 0, 0, 0, 0]'::jsonb,
      'Bloques [inicio, fin): 7:00 y 10:59 son de Mañana, 11:00 y 13:59 de Mediodía, 14:00 y 17:59 de Tarde, 18:00 y 21:59 de Noche');
    perform pg_temp.fin_afirmar(
      (select sum((b ->> 'ventas_bs')::numeric) from jsonb_array_elements(v_json -> 'por_horario') b)
        = (v_json ->> 'ventas_bs')::numeric - 8,
      'Lo vendido a las 6:59 y a las 22:00 cuenta en el total y en el dia, pero en ningun bloque');

    -- --- Frontera de mes ----------------------------------------------------------
    raise notice '--- Borde: semanas del mes';
    v_dd := pg_temp.fin_nuevo('Dueno Mes');
    v_ld := pg_temp.fin_local(v_dd, 'Local Mes');
    v_te_d := pg_temp.fin_producto(v_ld, 'Te', '🍵', 4, 50);
    foreach v_t in array array[
      '2026-12-07 12:00-04', '2026-12-08 12:00-04', '2026-12-21 12:00-04',
      '2026-12-22 12:00-04', '2026-12-31 23:30-04',
      '2027-01-01 00:10-04',                                    -- enero: no
      '2026-11-30 23:30-04', '2026-11-01 12:00-04',             -- noviembre
      '2026-10-31 23:30-04']::timestamptz[]                      -- octubre: no
    loop
      perform pg_temp.fin_uno(v_ana, v_ld, 'entregado', v_t, v_te_d, 1);
    end loop;
    perform pg_temp.fin_como_interno(v_dd);
    v_json := public.finanzas_estadisticas_en(v_ld, 'mes', '2026-12-15 12:00-04');
    perform pg_temp.fin_afirmar(
      v_json -> 'ventas' = '[4, 4, 4, 8]'::jsonb
      and (v_json ->> 'ventas_bs')::numeric = 20
      and (v_json ->> 'pedidos')::integer = 5
      and v_json ->> 'hasta' = '2026-12-31',
      'Semanas del mes: dias 1-7, 8-14, 15-21 y 22-31 (el 31 a las 23:30 cuenta; el 1 de enero no)');
    perform pg_temp.fin_afirmar(
      v_json -> 'ventas_anteriores' = '[4, 0, 0, 4]'::jsonb
      and (v_json ->> 'ventas_anteriores_bs')::numeric = 8,
      'El mes anterior es solo noviembre (el 30 a las 23:30 y el 1), sin octubre');

    -- --- Empates y un producto borrado ---------------------------------------------
    raise notice '--- Borde: lo mas vendido';
    v_de := pg_temp.fin_nuevo('Dueno Empates');
    v_le := pg_temp.fin_local(v_de, 'Local Empates');
    v_pe1 := pg_temp.fin_producto(v_le, 'Zeta', '🍕', 3, 10);
    v_pe2 := pg_temp.fin_producto(v_le, 'Alfa', '🍔', 3, 10);
    v_pe3 := pg_temp.fin_producto(v_le, 'Beta', '🌭', 3, 10);
    v_pe4 := pg_temp.fin_producto(v_le, 'Gama', '🌮', 3, 10);
    v_pe5 := pg_temp.fin_producto(v_le, 'Borrado', '🥪', 3, 10);
    perform pg_temp.fin_uno(v_ana, v_le, 'entregado', '2026-12-02 10:00-04', v_pe1, 2);
    perform pg_temp.fin_uno(v_ana, v_le, 'entregado', '2026-12-02 10:01-04', v_pe2, 2);
    perform pg_temp.fin_uno(v_ana, v_le, 'entregado', '2026-12-02 10:02-04', v_pe3, 2);
    perform pg_temp.fin_uno(v_ana, v_le, 'entregado', '2026-12-02 10:03-04', v_pe4, 2);
    perform pg_temp.fin_uno(v_ana, v_le, 'entregado', '2026-12-02 10:04-04', v_pe5, 2);
    perform pg_temp.fin_como_admin();
    delete from public.products where id = v_pe5;
    perform pg_temp.fin_como_interno(v_de);
    v_json := public.finanzas_estadisticas_en(v_le, 'semana', '2026-12-03 10:00-04');
    perform pg_temp.fin_afirmar(
      (select jsonb_agg(m ->> 'nombre') from jsonb_array_elements(v_json -> 'mas_vendidos') m)
        = '["Alfa", "Beta", "Borrado"]'::jsonb
      and (v_json ->> 'pedidos')::integer = 5,
      'Con 5 empatados en 2 unidades, salen 3 por nombre; el producto borrado cuenta por su nombre (la venta sigue ahi)');

    -- --- Que viene de un anuncio y que no -------------------------------------------
    raise notice '--- Borde: atribucion a un anuncio';
    v_df := pg_temp.fin_nuevo('Dueno Anuncio');
    v_lf := pg_temp.fin_local(v_df, 'Local Anuncio');
    v_dg := pg_temp.fin_nuevo('Dueno Otro');
    v_lg := pg_temp.fin_local(v_dg, 'Local Otro');
    v_pf := pg_temp.fin_producto(v_lf, 'Brownie', '🍫', 10, 50);
    perform pg_temp.fin_como_admin();
    insert into storage.objects (bucket_id, name, owner)
    values ('anuncios', v_df || '/a.jpg', v_df), ('anuncios', v_dg || '/a.jpg', v_dg);
    perform pg_temp.fin_como_interno(v_df);
    v_cf := (public.publicidad_programar_en(
      v_lf, 'Brownies', v_df || '/a.jpg', 'foto', 'a.jpg', 'brownies', 'comida',
      'Snacks', 'local', null, null, array[11]::smallint[], 7, null,
      '2026-12-01 06:00-04') -> 'campana' ->> 'id')::uuid;
    perform pg_temp.fin_como_interno(v_dg);
    v_cg := (public.publicidad_programar_en(
      v_lg, 'Otro local', v_dg || '/a.jpg', 'foto', 'a.jpg', 'cosas', 'comida',
      'Snacks', 'local', null, null, array[11]::smallint[], 7, null,
      '2026-12-01 06:00-04') -> 'campana' ->> 'id')::uuid;
    perform pg_temp.fin_como_admin();
    insert into public.publicidad_vistas (campana_id, user_id, hora, toco,
                                          primer_toque_en, creado_en)
    values (v_cf, v_ana, 11, true, '2026-12-01 11:10-04', '2026-12-01 11:10-04'),
           (v_cf, v_beto, 11, false, null, '2026-12-01 11:12-04'),
           (v_cg, v_carla, 11, true, '2026-12-01 11:15-04', '2026-12-01 11:15-04');
    perform pg_temp.fin_uno(v_ana, v_lf, 'entregado', '2026-12-01 10:00-04', v_pf, 1);  -- antes del toque
    perform pg_temp.fin_uno(v_ana, v_lf, 'entregado', '2026-12-01 12:00-04', v_pf, 3);  -- SI (30)
    perform pg_temp.fin_uno(v_ana, v_lf, 'rechazado', '2026-12-01 13:00-04', v_pf, 1);
    perform pg_temp.fin_uno(v_ana, v_lf, 'cancelado', '2026-12-01 13:30-04', v_pf, 1);
    perform pg_temp.fin_uno(v_ana, v_lf, 'entregado', '2026-12-02 00:30-04', v_pf, 1);  -- otro dia
    perform pg_temp.fin_uno(v_beto, v_lf, 'entregado', '2026-12-01 12:00-04', v_pf, 1); -- solo miro
    perform pg_temp.fin_uno(v_carla, v_lf, 'entregado', '2026-12-01 12:00-04', v_pf, 1); -- toco otro local
    perform pg_temp.fin_como_interno(v_df);
    v_json := public.finanzas_estadisticas_en(v_lf, 'semana', '2026-12-03 10:00-04');
    perform pg_temp.fin_afirmar(
      (v_json ->> 'pedidos')::integer = 5
      and (v_json ->> 'pedidos_por_publicidad')::integer = 1
      and (v_json ->> 'pedidos_por_publicidad_total')::integer = 1
      and (v_json ->> 'ventas_por_publicidad_bs')::numeric = 30
      and (v_json ->> 'inversion_creditos')::integer = 7,
      'Solo cuenta el pedido de quien toco el anuncio, despues del toque y ese dia, no rechazado ni cancelado: 1 de 5 pedidos, Bs 30, 7 creditos');
    -- El de otro local no ve nada de esto.
    perform pg_temp.fin_como_interno(v_dg);
    v_json := public.finanzas_estadisticas_en(v_lg, 'semana', '2026-12-03 10:00-04');
    perform pg_temp.fin_afirmar(
      (v_json ->> 'pedidos_por_publicidad')::integer = 0
      and (v_json ->> 'inversion_creditos')::integer = 7
      and (v_json ->> 'pedidos')::integer = 0,
      'Cada local cuenta lo suyo: el otro invirtio 7 y no trajo pedidos');

    -- --- Local desactivado, Pro vencido y administrador -----------------------------
    raise notice '--- Borde: quien entra';
    v_dh := pg_temp.fin_nuevo('Dueno Inactivo');
    v_lh := pg_temp.fin_local(v_dh, 'Local Inactivo');
    perform pg_temp.fin_como_admin();
    update public.stores set is_active = false where id = v_lh;
    perform pg_temp.fin_como_interno(v_dh);
    perform pg_temp.fin_afirmar(
      jsonb_typeof(public.finanzas_estadisticas_en(v_lh, 'semana', '2026-12-03 10:00-04')) = 'object',
      'Un local desactivado igual ve sus estadisticas');

    v_dp := pg_temp.fin_nuevo('Dueno Pro Vencido');
    v_lp := pg_temp.fin_local(v_dp, 'Local Pro Vencido');
    insert into public.pro_miembros (user_id, origen, vence_en)
    values (v_dp, 'prueba', now() - interval '1 day');
    perform pg_temp.fin_como_interno(v_dp);
    perform pg_temp.fin_espera(
      format('select public.finanzas_inventario_en(%L, now())', v_lp),
      'SIN_PRO', 'Con Pro vencido tampoco hay inventario');
    perform pg_temp.fin_afirmar(
      jsonb_typeof(public.finanzas_estadisticas_en(v_lp, 'mes', now())) = 'object',
      'Pero las estadisticas siguen siendo suyas');

    v_da := pg_temp.fin_nuevo('Creador');
    v_la := pg_temp.fin_local(v_da, 'Local del Creador');
    insert into public.administradores (user_id, nota) values (v_da, 'fundador');
    perform pg_temp.fin_como_interno(v_da);
    perform pg_temp.fin_afirmar(
      jsonb_typeof(public.finanzas_inventario_en(v_la, now())) = 'object',
      'Un administrador (creador) tiene Pro: ve el inventario');

    -- --- Inventario en sus bordes ---------------------------------------------------
    raise notice '--- Borde: inventario';
    v_di := pg_temp.fin_nuevo('Dueno Inventario');
    v_li := pg_temp.fin_local(v_di, 'Local Inventario');
    insert into public.pro_miembros (user_id, origen, vence_en) values (v_di, 'regalo', null);
    v_pan_i := pg_temp.fin_producto(v_li, 'Pan', '🥖', 5, 0);
    v_viejo := pg_temp.fin_producto(v_li, 'Viejo', '📦', 5, 0);
    v_hoy23 := pg_temp.fin_producto(v_li, 'Hoy 23:59', '🌙', 5, 0);
    v_manana := pg_temp.fin_producto(v_li, 'Mañana 00:00', '🌅', 5, 5);
    -- Pan: 20 cada uno de los 4 viernes (promedio 20: 20 x 1,15 = 23 justo, no 24).
    perform pg_temp.fin_en_mano(v_di, v_li, v_pan_i, 20, '2026-11-06 12:00-04');
    perform pg_temp.fin_en_mano(v_di, v_li, v_pan_i, 20, '2026-11-13 12:00-04');
    perform pg_temp.fin_en_mano(v_di, v_li, v_pan_i, 20, '2026-11-20 12:00-04');
    perform pg_temp.fin_en_mano(v_di, v_li, v_pan_i, 20, '2026-11-27 12:00-04');
    -- Un viernes de hace 5 semanas: fuera de la ventana de 4.
    perform pg_temp.fin_en_mano(v_di, v_li, v_viejo, 30, '2026-10-30 12:00-04');
    -- Hoy a las 23:59 es de hoy; mañana a las 00:00 ya no.
    perform pg_temp.fin_en_mano(v_di, v_li, v_hoy23, 1, '2026-12-03 23:59-04');
    perform pg_temp.fin_en_mano(v_di, v_li, v_manana, 9, '2026-12-04 00:00-04');
    perform pg_temp.fin_como_interno(v_di);
    v_json := public.finanzas_inventario_en(v_li, '2026-12-03 10:00-04');
    perform pg_temp.fin_afirmar(
      (select (i ->> 'promedio_manana')::numeric = 20
          and (i ->> 'objetivo_manana')::integer = 23
          and (i ->> 'recomendado_manana')::integer = 23
         from jsonb_array_elements(v_json -> 'items') i where i ->> 'id' = v_pan_i::text),
      'Promedio 20: el 15 % de colchon da exactamente 23 (sin errores de redondeo), y no hay nada en stock');
    perform pg_temp.fin_afirmar(
      not exists (select 1 from jsonb_array_elements(v_json -> 'items') i
                   where i ->> 'id' = v_viejo::text),
      'Lo vendido hace mas de 4 semanas no cuenta (y sin stock no aparece)');
    perform pg_temp.fin_afirmar(
      (select (i ->> 'vendidas')::integer = 1 and (i ->> 'preparadas')::integer = 1
         from jsonb_array_elements(v_json -> 'items') i where i ->> 'id' = v_hoy23::text),
      'Lo de hoy a las 23:59 cuenta como vendido hoy');
    perform pg_temp.fin_afirmar(
      (select (i ->> 'vendidas')::integer = 0 and (i ->> 'preparadas')::integer = 5
         from jsonb_array_elements(v_json -> 'items') i where i ->> 'id' = v_manana::text),
      'Lo de mañana a las 00:00 no cuenta como vendido hoy');

    -- El dia de mañana, en español, para cada dia de la semana.
    for v_t in select '2026-12-06 10:00-04'::timestamptz + (k || ' days')::interval
                 from generate_series(0, 6) k
    loop
      v_dias := v_dias || (public.finanzas_inventario_en(v_li, v_t) ->> 'dia_manana');
    end loop;
    perform pg_temp.fin_afirmar(
      v_dias = array['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'],
      'El dia de mañana sale en español, de domingo a sabado: lunes, martes, miercoles, jueves, viernes, sabado, domingo');

    raise exception 'PRUEBAS_OK';
  exception when raise_exception then
    if sqlerrm <> 'PRUEBAS_OK' then
      raise exception 'No se aplico nada. %', sqlerrm;
    end if;
  end;

  perform pg_temp.fin_como_admin();
  if exists (select 1 from auth.users where email like 'prueba.finanzas.%') then
    raise exception 'quedaron datos de prueba';
  end if;
  raise notice 'Casos de borde de Finanzas probados: todo bien.';
end;
$$;

rollback;
