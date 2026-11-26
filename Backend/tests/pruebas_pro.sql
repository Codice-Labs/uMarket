-- ============================================================================
-- PRUEBAS · U market Pro (ganancias, inventario, insumos y ventas en mano)
--
-- COMO EJECUTAR: python Backend/tests/correr_pruebas.py (corre todos los
-- pruebas_*.sql). Todo va dentro de una transaccion que se revierte.
--
-- Dentro de una transaccion now() no avanza: las ventas "de otros dias" se
-- insertan a mano con su fecha.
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

create or replace function pg_temp.actuar_como_admin()
returns void language plpgsql as $$
begin
  perform set_config('role', 'postgres', true);
  perform set_config('request.jwt.claims', '', true);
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

create or replace function pg_temp.afirmar_error(p_sql text, p_fragmento text, p_mensaje text)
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

create or replace function pg_temp.afirmar_sin_permiso(p_sql text, p_mensaje text)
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

create or replace function pg_temp.costo_de(p_producto uuid)
returns numeric language plpgsql as $$
declare
  v_rol   text := current_setting('role');
  v_costo numeric;
begin
  -- pro_costo_unitario es interna: la app no la puede llamar, la prueba si.
  perform set_config('role', 'postgres', true);
  v_costo := public.pro_costo_unitario(p_producto);
  perform set_config('role', v_rol, true);
  return v_costo;
end;
$$;

do $$
declare
  v_creador   uuid := gen_random_uuid();
  v_vendedor  uuid := gen_random_uuid();
  v_comprador uuid := gen_random_uuid();
  v_regalo    uuid := gen_random_uuid();
  v_vencido   uuid := gen_random_uuid();
  v_local     uuid;
  v_ajeno     uuid;
  v_cunape    uuid;
  v_empanada  uuid;
  v_jugo      uuid;
  v_otro_prod uuid;
  v_queso     uuid;
  v_almidon   uuid;
  v_insumo_ajeno uuid;
  v_pedido    uuid;
  v_doble     uuid;
  v_tanda     jsonb;
  v_json      jsonb;
  v_n         integer;
  v_num       numeric;
  v_manana    date := (now() at time zone 'America/La_Paz')::date + 1;
begin
  raise notice '';
  raise notice '=== U MARKET PRO ===';

  insert into auth.users (id, email, raw_user_meta_data, instance_id,
                          aud, role, created_at, updated_at)
  values
    (v_creador,   'a2020000401@estudiantes.upsa.edu.bo', '{"full_name":"Creador"}',
     '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', now(), now()),
    (v_vendedor,  'a2020000402@estudiantes.upsa.edu.bo', '{"full_name":"Vendedor"}',
     '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', now(), now()),
    (v_comprador, 'a2020000403@estudiantes.upsa.edu.bo', '{"full_name":"Comprador"}',
     '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', now(), now()),
    (v_regalo,    'a2020000404@estudiantes.upsa.edu.bo', '{"full_name":"Regalo"}',
     '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', now(), now()),
    (v_vencido,   'a2020000405@estudiantes.upsa.edu.bo', '{"full_name":"Vencido"}',
     '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated', now(), now());
  update public.profiles
     set full_name = 'Usuario Demo', whatsapp = '59170000400',
         career_id = (select id from public.careers order by id limit 1),
         onboarding_completed = true
   where id in (v_creador, v_vendedor, v_comprador, v_regalo, v_vencido);

  insert into public.administradores (user_id, nota) values (v_creador, 'fundador');
  insert into public.pro_miembros (user_id, origen, vence_en)
  values (v_regalo, 'regalo', now() + interval '30 days'),
         (v_vencido, 'prueba', now() - interval '1 day');

  insert into public.stores (owner_id, name, description, category_id, emoji,
                             delivery_cost, is_open, is_active, is_personal)
  values (v_creador, 'Cunapes del Creador', 'Local de pruebas', 'comida', '🧀',
          0, true, true, false)
  returning id into v_local;
  insert into public.stores (owner_id, name, description, category_id, emoji,
                             delivery_cost, is_open, is_active, is_personal)
  values (v_vendedor, 'Local del Vendedor', 'Local de pruebas', 'comida', '🍽️',
          0, true, true, false)
  returning id into v_ajeno;

  -- --------------------------------------------------------------------------
  raise notice '--- Quien tiene Pro';
  perform pg_temp.actuar_como(v_creador);
  perform pg_temp.afirmar(public.tengo_pro(), 'Un creador (administrador) tiene Pro');
  perform pg_temp.actuar_como(v_regalo);
  perform pg_temp.afirmar(public.tengo_pro(), 'Un regalo vigente tiene Pro');
  perform pg_temp.actuar_como(v_vencido);
  perform pg_temp.afirmar(not public.tengo_pro(), 'Uno vencido ya no');
  perform pg_temp.actuar_como(v_vendedor);
  perform pg_temp.afirmar(not public.tengo_pro(), 'Una cuenta comun no');

  perform pg_temp.afirmar_error(
    format('select public.pro_resumen(%L, now() - interval ''1 day'', now())', v_ajeno),
    'SIN_PRO', 'Sin Pro no se ve el resumen, ni del local propio');
  perform pg_temp.afirmar_error(
    format('select public.pro_productos(%L)', v_ajeno),
    'SIN_PRO', 'Ni los productos con costos');

  perform pg_temp.actuar_como(v_creador);
  perform pg_temp.afirmar_error(
    format('select public.pro_resumen(%L, now() - interval ''1 day'', now())', v_ajeno),
    'LOCAL_AJENO_O_INEXISTENTE', 'Con Pro, tampoco se ve un local ajeno');

  -- --------------------------------------------------------------------------
  raise notice '--- Costos y minimos';
  insert into public.products (store_id, name, price, stock, emoji)
  values (v_local, 'Cunape', 3, 10, '🧀') returning id into v_cunape;
  insert into public.products (store_id, name, price, stock, emoji)
  values (v_local, 'Empanada', 6, 7, '🥟') returning id into v_empanada;
  insert into public.products (store_id, name, price, stock, emoji)
  values (v_local, 'Jugo', 5, 10, '🧃') returning id into v_jugo;

  perform public.pro_guardar_producto(v_cunape, 1.5, null);
  perform public.pro_guardar_producto(v_empanada, 2.5, 5);
  perform pg_temp.afirmar(
    pg_temp.costo_de(v_cunape) = 1.5
    and pg_temp.costo_de(v_jugo) is null,
    'El costo anotado a mano, y nulo si no se anoto');
  perform pg_temp.afirmar_error(
    format('select public.pro_guardar_producto(%L, -1, null)', v_cunape),
    'COSTO_INVALIDO', 'Un costo negativo no');

  perform pg_temp.actuar_como(v_vendedor);
  insert into public.products (store_id, name, price, stock)
  values (v_ajeno, 'Sandwich', 8, 5) returning id into v_otro_prod;
  perform pg_temp.actuar_como(v_creador);
  perform pg_temp.afirmar_error(
    format('select public.pro_guardar_producto(%L, 1, null)', v_otro_prod),
    'PRODUCTO_AJENO_O_INEXISTENTE', 'Nadie anota el costo de un producto ajeno');

  perform pg_temp.afirmar_sin_permiso(
    'select * from public.costos_producto',
    'Los costos no se leen directo: solo por las funciones');

  -- --------------------------------------------------------------------------
  raise notice '--- Insumos y receta';
  v_queso := public.pro_guardar_insumo(v_local, null, 'Queso', 'kg', 2, 60, 0.5);
  v_almidon := public.pro_guardar_insumo(v_local, null, 'Almidon', 'kg', 3, 20, null);
  perform pg_temp.afirmar_error(
    format('select public.pro_guardar_insumo(%L, null, '' queso '', ''kg'', 1, 50, null)', v_local),
    'INSUMO_REPETIDO', 'Dos insumos con el mismo nombre no');
  perform pg_temp.afirmar_error(
    format('select public.pro_guardar_insumo(%L, null, ''Leche'', ''taza'', 1, 5, null)', v_local),
    'UNIDAD_INVALIDA', 'La unidad tiene que ser una conocida');

  perform public.pro_guardar_receta(v_cunape, 40, jsonb_build_array(
    jsonb_build_object('insumo_id', v_queso, 'cantidad', 1),
    jsonb_build_object('insumo_id', v_almidon, 'cantidad', 0.5)));
  perform pg_temp.afirmar(
    pg_temp.costo_de(v_cunape) = 1.75,
    'Con receta manda la receta: (1 kg x 60 + 0.5 kg x 20) / 40 = 1.75');

  v_json := public.pro_productos(v_local);
  perform pg_temp.afirmar(
    (select (e ->> 'costo')::numeric = 1.75
            and (e ->> 'costo_manual')::numeric = 1.5
            and (e ->> 'tandas_posibles')::int = 2
            and jsonb_array_length(e -> 'receta') = 2
       from jsonb_array_elements(v_json) e where e ->> 'id' = v_cunape::text),
    'pro_productos trae costo, receta y cuantas tandas alcanzan (2 por el queso)');

  perform pg_temp.actuar_como(v_vendedor);
  perform pg_temp.afirmar_error(
    format('select public.pro_insumos(%L)', v_ajeno),
    'SIN_PRO', 'Sin Pro no hay insumos');
  perform pg_temp.actuar_como(v_regalo);
  perform pg_temp.afirmar_error(
    format('select public.pro_guardar_receta(%L, 10, %L::jsonb)', v_cunape,
           jsonb_build_array(jsonb_build_object('insumo_id', v_queso, 'cantidad', 1))),
    'PRODUCTO_AJENO_O_INEXISTENTE', 'Con Pro, tampoco la receta de otro');
  perform pg_temp.actuar_como_admin();
  insert into public.insumos (store_id, nombre, unidad, cantidad, costo_por_unidad)
  values (v_ajeno, 'Pan', 'unidad', 10, 1) returning id into v_insumo_ajeno;
  perform pg_temp.actuar_como(v_creador);
  perform pg_temp.afirmar_error(
    format('select public.pro_guardar_receta(%L, 10, %L::jsonb)', v_cunape,
           jsonb_build_array(jsonb_build_object('insumo_id', v_insumo_ajeno, 'cantidad', 1))),
    'INSUMO_AJENO_O_INEXISTENTE', 'Una receta no usa insumos de otro local');

  -- --------------------------------------------------------------------------
  raise notice '--- Preparar una tanda';
  perform pg_temp.afirmar_error(
    format('select public.pro_registrar_tanda(%L, 3)', v_cunape),
    'INSUMOS_INSUFICIENTES', 'Tres tandas no alcanzan con 2 kg de queso');
  perform pg_temp.afirmar(
    (select stock from public.products where id = v_cunape) = 10,
    'Y si no alcanza, no se toca nada');
  perform pg_temp.afirmar_error(
    format('select public.pro_registrar_tanda(%L, 1)', v_empanada),
    'SIN_RECETA', 'Sin receta no hay tanda');

  v_tanda := public.pro_registrar_tanda(v_cunape, 2);
  perform pg_temp.afirmar(
    (v_tanda ->> 'unidades')::int = 80 and (v_tanda ->> 'costo')::numeric = 140
    and (v_tanda ->> 'stock')::int = 90
    and (select stock from public.products where id = v_cunape) = 90,
    'Dos tandas suman 80 al stock y cuestan 140');
  -- Las tablas de Pro no se leen directo: se mira como administrador.
  perform pg_temp.actuar_como_admin();
  perform pg_temp.afirmar(
    (select cantidad from public.insumos where id = v_queso) = 0
    and (select cantidad from public.insumos where id = v_almidon) = 2,
    'Y descuentan los insumos');
  perform pg_temp.actuar_como(v_creador);
  perform pg_temp.afirmar(
    (select count(*) from public.notifications
      where user_id = v_creador and type = 'insumo_bajo' and store_id = v_local) = 1,
    'El queso cruzo su minimo: un aviso de insumo bajo (el almidon no tiene minimo)');
  perform pg_temp.afirmar(
    (select body from public.notifications
      where user_id = v_creador and type = 'insumo_bajo') like 'Te quedan 0 kg%',
    'El aviso dice cuanto queda, sin ceros de mas');

  -- --------------------------------------------------------------------------
  raise notice '--- Ventas en mano';
  perform pg_temp.afirmar(
    (select count(*) from public.list_quick_sale_products()) = 3,
    'El atajo lista los productos con stock de su local');
  perform public.register_quick_sale(v_cunape, 5);
  perform pg_temp.afirmar(
    (select stock from public.products where id = v_cunape) = 85,
    'Vender en mano descuenta el stock');
  perform pg_temp.afirmar(
    (select unit_cost = 1.75 and total = 15 and unit_price = 3
       from public.quick_sales where product_id = v_cunape),
    'La venta guarda precio, total y el costo de ese momento');
  perform pg_temp.afirmar_error(
    format('select public.register_quick_sale(%L, 100)', v_cunape),
    'STOCK_INSUFICIENTE', 'No se vende mas de lo que hay');
  perform pg_temp.afirmar_error(
    format('select public.register_quick_sale(%L, 0)', v_cunape),
    'CANTIDAD_INVALIDA', 'Ni cero');

  insert into public.product_variants (product_id, name, price)
  values (v_cunape, 'Doble queso', 4) returning id into v_doble;
  perform public.register_quick_sale(v_cunape, 2, 'Doble queso');
  perform pg_temp.afirmar(
    (select unit_price = 4 and variant_name = 'Doble queso'
       from public.quick_sales where variant_name is not null),
    'Una variante con precio propio se cobra a su precio');
  perform pg_temp.afirmar_error(
    format('select public.register_quick_sale(%L, 1, ''Triple'')', v_cunape),
    'VARIANTE_INEXISTENTE', 'Una variante que no existe no');

  perform public.register_quick_sale(v_jugo, 2);

  perform pg_temp.actuar_como(v_vendedor);
  perform pg_temp.afirmar_error(
    format('select public.register_quick_sale(%L, 1)', v_cunape),
    'SIN_PRO', 'Sin Pro no se vende en mano');
  perform pg_temp.actuar_como(v_comprador);
  perform pg_temp.afirmar(
    (select count(*) from public.quick_sales) = 0,
    'Las ventas en mano de otro no se ven');
  perform pg_temp.actuar_como(v_creador);
  perform pg_temp.afirmar(
    (select count(*) from public.quick_sales where store_id = v_local) = 3,
    'Las propias si (las lee la pantalla de finanzas)');

  -- --------------------------------------------------------------------------
  raise notice '--- Stock bajo';
  perform public.register_quick_sale(v_empanada, 2);
  perform pg_temp.afirmar(
    (select count(*) from public.notifications
      where user_id = v_creador and type = 'stock_bajo' and product_id = v_empanada) = 1,
    'De 7 a 5 cruza el minimo (5): un aviso');
  perform public.register_quick_sale(v_empanada, 1);
  perform pg_temp.afirmar(
    (select count(*) from public.notifications
      where user_id = v_creador and type = 'stock_bajo' and product_id = v_empanada) = 1,
    'Seguir bajando por debajo no repite el aviso');
  perform public.register_quick_sale(v_empanada, 4);
  perform pg_temp.afirmar(
    (select count(*) from public.notifications
      where user_id = v_creador and type = 'stock_bajo' and product_id = v_empanada) = 1
    and (select stock from public.products where id = v_empanada) = 0,
    'Llegar a cero tampoco repite: ya estaba en su minimo');

  -- --------------------------------------------------------------------------
  raise notice '--- Un pedido entregado guarda su costo';
  perform pg_temp.actuar_como(v_comprador);
  v_pedido := public.crear_pedido(
    jsonb_build_array(jsonb_build_object('product_id', v_cunape, 'variant_id', v_doble,
                                         'quantity', 4)));
  perform pg_temp.actuar_como(v_creador);
  perform public.aceptar_pedido(v_pedido);
  perform public.marcar_entregado(v_pedido);
  perform pg_temp.actuar_como(v_comprador);
  perform public.confirmar_entrega(v_pedido);
  perform pg_temp.actuar_como_admin();
  perform pg_temp.afirmar(
    (select cv.unit_cost from public.costos_venta cv
       join public.order_items oi on oi.id = cv.order_item_id
      where oi.order_id = v_pedido) = 1.75,
    'Al entregarse queda anotado lo que costaba');

  -- Despues sube el queso: lo ya vendido no cambia de ganancia.
  perform pg_temp.actuar_como(v_creador);
  perform public.pro_comprar_insumo(v_queso, 2, 140);
  perform pg_temp.actuar_como_admin();
  perform pg_temp.afirmar(
    (select cantidad = 2 and costo_por_unidad = 70 from public.insumos where id = v_queso),
    'Comprar suma y promedia el costo (no habia queso: queda a 70)');
  perform pg_temp.actuar_como(v_creador);
  perform pg_temp.afirmar(
    pg_temp.costo_de(v_cunape) = 2.00,
    'El costo de hoy sube: (70 + 10) / 40 = 2');

  -- --------------------------------------------------------------------------
  raise notice '--- El resumen';
  v_json := public.pro_resumen(v_local, now() - interval '1 day', now() + interval '1 minute');
  -- Ventas: cunape 5x3=15 + 2x4=8 (costo 1.75 c/u), jugo 2x5=10 (sin costo),
  -- empanada 7x6=42 (costo 2.5), pedido 4 cunapes doble queso x4=16 (costo 1.75).
  perform pg_temp.afirmar(
    (v_json -> 'totales' ->> 'ingresos')::numeric = 91,
    'Ingresos: 15 + 8 + 10 + 42 + 16 = 91');
  perform pg_temp.afirmar(
    (v_json -> 'totales' ->> 'ingresos_sin_costo')::numeric = 10,
    'El jugo no tiene costo: va aparte');
  v_num := (15 - 5 * 1.75) + (8 - 2 * 1.75) + (42 - 7 * 2.5) + (16 - 4 * 1.75);
  perform pg_temp.afirmar(
    (v_json -> 'totales' ->> 'ganancia')::numeric = v_num,
    format('Ganancia de lo que tiene costo, con el costo del momento: %s', v_num));
  perform pg_temp.afirmar(
    (v_json -> 'totales' ->> 'ventas')::int = 7
    and (v_json -> 'totales' ->> 'unidades')::int = 20,
    '7 ventas (6 en mano y un pedido) y 20 unidades');
  perform pg_temp.afirmar(
    (v_json -> 'por_canal' ->> 'pedidos')::numeric = 16
    and (v_json -> 'por_canal' ->> 'en_mano')::numeric = 75,
    'Separa lo vendido por la app de lo vendido en mano');
  perform pg_temp.afirmar(
    (select (e ->> 'unidades')::int = 11 and (e ->> 'con_costo')::boolean
       from jsonb_array_elements(v_json -> 'por_producto') e
      where e ->> 'id' = v_cunape::text),
    'Por producto: 11 cunapes, todos con costo');
  perform pg_temp.afirmar(
    (select (e ->> 'ganancia') is null
       from jsonb_array_elements(v_json -> 'por_producto') e
      where e ->> 'id' = v_jugo::text),
    'El jugo, sin costo, no inventa ganancia');
  perform pg_temp.afirmar(
    jsonb_array_length(v_json -> 'por_dia') = 1
    and jsonb_array_length(v_json -> 'por_hora') >= 1,
    'Trae los dias y las horas');
  perform pg_temp.afirmar_error(
    format('select public.pro_resumen(%L, now(), now() - interval ''1 day'')', v_local),
    'PERIODO_INVALIDO', 'Un periodo al reves no');

  v_json := public.pro_ventas_detalle(v_local, now() - interval '1 day', now() + interval '1 minute');
  perform pg_temp.afirmar(
    jsonb_array_length(v_json) = 7
    and (select bool_and(e ->> 'fecha' ~ '^\d{4}-\d{2}-\d{2} \d{2}:\d{2}$')
           from jsonb_array_elements(v_json) e),
    'El detalle para exportar: una fila por linea, con fecha de Bolivia');

  -- --------------------------------------------------------------------------
  raise notice '--- Cuanto preparar';
  -- Cuatro "mananas" pasadas: el mismo dia de la semana que manana.
  perform pg_temp.actuar_como_admin();
  insert into public.quick_sales (store_id, seller_id, product_id, product_name,
                                  product_emoji, unit_price, quantity, unit_cost,
                                  created_at)
  select v_local, v_creador, v_jugo, 'Jugo', '🧃', 5, 10, null,
         ((v_manana - 7 * k)::timestamp + interval '12 hours') at time zone 'America/La_Paz'
    from generate_series(1, 4) k;
  perform pg_temp.actuar_como(v_creador);
  v_json := public.pro_sugerencias(v_local);
  perform pg_temp.afirmar(
    (v_json ->> 'dia')::int = extract(isodow from v_manana)::int,
    'Sugiere para manana');
  perform pg_temp.afirmar(
    (select (e ->> 'promedio')::numeric = 10 and (e ->> 'preparar')::int = 12 - 8
       from jsonb_array_elements(v_json -> 'productos') e
      where e ->> 'id' = v_jugo::text),
    'Se vendieron 10 cada uno de esos dias: con 15% de colchon son 12, menos 8 que hay');
  perform pg_temp.afirmar(
    exists (select 1 from jsonb_array_elements(v_json -> 'productos') e
             where e ->> 'id' = v_empanada::text),
    'La empanada aparece porque esta en su minimo, aunque no se venda ese dia');

  -- --------------------------------------------------------------------------
  raise notice '--- Quien puede';
  perform pg_temp.actuar_como(v_comprador);
  perform pg_temp.afirmar_error(
    format('select public.pro_sugerencias(%L)', v_local),
    'SIN_PRO', 'Un comprador sin Pro no ve las sugerencias de nadie');
  perform set_config('role', 'anon', true);
  perform pg_temp.afirmar_sin_permiso('select public.tengo_pro()',
    'Sin sesion ni siquiera se pregunta');
  perform pg_temp.actuar_como(v_creador);
  perform pg_temp.afirmar_sin_permiso('select public.tiene_pro(gen_random_uuid())',
    'Nadie pregunta por el Pro de otro');
  perform pg_temp.afirmar_sin_permiso(
    format('select * from public.pro_lineas_de_venta(%L, now() - interval ''1 day'', now())', v_local),
    'Las lineas de venta crudas no se llaman directo');

  -- --------------------------------------------------------------------------
  raise notice '--- La insignia, a la vista';
  perform pg_temp.actuar_como(v_comprador);
  perform pg_temp.afirmar(
    (select array_agg(u order by u) from unnest(public.quienes_son_pro(
       array[v_creador, v_vendedor, v_regalo, v_vencido, v_creador])) u)
    = (select array_agg(u order by u) from unnest(array[v_creador, v_regalo]) u),
    'Cualquiera ve quien es Pro (el creador y el regalo vigente), sin repetir');
  perform set_config('role', 'anon', true);
  perform pg_temp.afirmar_sin_permiso(
    format('select public.quienes_son_pro(array[%L]::uuid[])', v_creador),
    'Sin sesion no se pregunta');

  perform pg_temp.actuar_como(v_creador);
  perform public.pro_borrar_insumo(v_almidon);
  perform pg_temp.actuar_como_admin();
  perform pg_temp.afirmar(
    (select count(*) from public.recetas where product_id = v_cunape) = 1,
    'Borrar un insumo lo saca de las recetas');
  perform pg_temp.actuar_como(v_creador);
  perform public.pro_guardar_receta(v_cunape, null, '[]'::jsonb);
  perform pg_temp.afirmar(
    pg_temp.costo_de(v_cunape) = 1.5,
    'Sin receta vuelve al costo anotado a mano');
end;
$$;

rollback;
