-- ============================================================================
-- Mis finanzas: Estadisticas (gratis) e Inventario (Pro)
-- ============================================================================
-- Reemplaza los datos de ejemplo de las pestañas Estadisticas e Inventario de
-- Mis finanzas (Frontend/.../herramientas_comerciales/finanzas/
-- datos_finanzas_simuladas.dart). Dos lecturas, las dos solo para el DUEÑO del
-- local:
--
--   · finanzas_estadisticas(p_local, p_periodo)  p_periodo: 'semana' | 'mes'.
--     NO exige Pro. Devuelve lo que lee EstadisticasVentas:
--       - la semana (lunes a domingo, en hora de Bolivia, con barras L M X J V S
--         D) o el mes (4 barras: dias 1-7, 8-14, 15-21 y 22 al ultimo), mas lo
--         mismo del periodo anterior para compararlo;
--       - las ventas por horario (7-11, 11-14, 14-18 y 18-22);
--       - los 3 productos mas vendidos;
--       - cuantos pedidos y cuantas ventas llegaron por un anuncio, y cuantos
--         creditos se invirtieron.
--   · finanzas_inventario(p_local)  SOLO Pro. "Que preparar mañana": por
--     producto, lo que queda, lo que se preparo hoy, lo vendido hoy, lo que se
--     suele vender el mismo dia de la semana que mañana y lo que conviene
--     preparar. Es la regla de pro_sugerencias: el promedio de los ultimos 4
--     mismos dias de la semana, mas un 15 % de colchon, menos lo que ya hay.
--
-- LO QUE SE CUENTA. Se reutiliza pro_lineas_de_venta: pedidos ENTREGADOS (con
-- el envio cobrado) y ventas en mano (quick_sales, que incluye las de los
-- Partners). `pedidos` = pedidos entregados + ventas en mano; y las ventas en
-- Bs son la suma de sus lineas, igual que el Resumen de Mis finanzas.
--
-- PUBLICIDAD. Un pedido llego "por un anuncio" con la misma regla de
-- 20261203130600_publicidad_en_circulacion.sql: es de ese local, lo hizo alguien
-- que TOCO un anuncio del local ese dia, despues del primer toque y antes de que
-- acabe el dia, y no esta rechazado, cancelado ni vencido. Aqui, para que
-- cuadre con `pedidos`, se cuentan los ENTREGADOS (pedidos_por_publicidad) y su
-- total en Bs; los que siguen en curso van aparte (pedidos_por_publicidad_total).
-- Si el local tuvo dos anuncios el mismo dia, un pedido cuenta una sola vez. La
-- inversion son los creditos cobrados (publicidad_movimientos) por campañas de
-- esos dias; solo hasta hoy: lo ya contratado para mañana no se compara con
-- pedidos que aun no existen.
--
-- Todo en hora de Bolivia (America/La_Paz). Las funciones con reloj tienen su
-- version interna con `p_ahora` (..._en), que la app no puede ejecutar: es la
-- que prueban las pruebas.
--
-- Requiere 20261125120100_u_market_pro.sql (pro_lineas_de_venta, pro_exigir_local)
-- y 20261203130600_publicidad_en_circulacion.sql (vistas) aplicadas antes.
-- Termina con pruebas dentro de la misma transaccion: si algo no da lo esperado,
-- no se aplica nada.
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- 1 · La puerta: ser dueño del local (sin pedir Pro)
-- ----------------------------------------------------------------------------
-- Un local desactivado tambien puede ver sus numeros.
create or replace function public.finanzas_exigir_dueno(p_local uuid)
returns void
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if auth.uid() is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;
  if not exists (select 1 from public.stores s
                  where s.id = p_local and s.owner_id = auth.uid()) then
    raise exception 'LOCAL_AJENO_O_INEXISTENTE' using errcode = '42501';
  end if;
end;
$$;

-- ----------------------------------------------------------------------------
-- 2 · Lo que llego por un anuncio
-- ----------------------------------------------------------------------------
-- p_desde y p_hasta son dias de Bolivia, los dos incluidos. Devuelve
--   pedidos        entregados que llegaron por un anuncio
--   pedidos_total  esos mas los que siguen en curso (aceptado, en camino, etc.)
--   ventas_bs      total de los entregados
--   inversion      creditos cobrados por las campañas de esos dias
create or replace function public.finanzas_publicidad_del_periodo(
  p_local uuid,
  p_desde date,
  p_hasta date
)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  with campanas as (
    select c.id, c.dia
      from public.publicidad_campanas c
     where c.local_id = p_local
       and c.dia between p_desde and p_hasta
  ),
  -- Cada persona, el primer toque de ese dia (a cualquier anuncio del local).
  toques as (
    select c.dia, v.user_id,
           min(coalesce(v.primer_toque_en, v.creado_en)) as desde
      from campanas c
      join public.publicidad_vistas v on v.campana_id = c.id and v.toco
     group by c.dia, v.user_id
  ),
  atribuidos as (
    select distinct o.id, o.total, o.status
      from toques t
      join public.orders o
        on o.store_id = p_local
       and o.buyer_id = t.user_id
       and o.created_at >= t.desde
       and o.created_at < ((t.dia + 1)::timestamp at time zone 'America/La_Paz')
     where o.status not in ('rechazado', 'cancelado', 'vencido')
  )
  select jsonb_build_object(
    'pedidos', (select count(*) from atribuidos where status = 'entregado'),
    'pedidos_total', (select count(*) from atribuidos),
    'ventas_bs', coalesce((select sum(total) from atribuidos
                            where status = 'entregado'), 0),
    'inversion', coalesce((
      select sum(-m.cantidad)
        from public.publicidad_movimientos m
        join campanas c on c.id = m.campana_id
       where m.local_id = p_local and m.tipo = 'campana'), 0)::integer
  );
$$;

-- ----------------------------------------------------------------------------
-- 3 · Estadisticas
-- ----------------------------------------------------------------------------
create or replace function public.finanzas_estadisticas_en(
  p_local   uuid,
  p_periodo text,
  p_ahora   timestamptz
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_hoy        date := (p_ahora at time zone 'America/La_Paz')::date;
  v_semana     boolean;
  v_n          integer;   -- barras: 7 dias o 4 semanas
  v_desde      date;      -- primer dia del periodo
  v_fin        date;      -- primer dia DESPUES del periodo
  v_previo     date;      -- primer dia del periodo anterior
  v_publicidad jsonb;
  v_resultado  jsonb;
begin
  perform public.finanzas_exigir_dueno(p_local);

  if p_periodo = 'semana' then
    v_semana := true;
    v_n := 7;
    v_desde := date_trunc('week', v_hoy::timestamp)::date;   -- el lunes
    v_fin := v_desde + 7;
    v_previo := v_desde - 7;
  elsif p_periodo = 'mes' then
    v_semana := false;
    v_n := 4;
    v_desde := date_trunc('month', v_hoy::timestamp)::date;
    v_fin := (v_desde + interval '1 month')::date;
    v_previo := (v_desde - interval '1 month')::date;
  else
    raise exception 'PERIODO_INVALIDO' using errcode = '22023';
  end if;

  v_publicidad := public.finanzas_publicidad_del_periodo(
                    p_local, v_desde, least(v_fin - 1, v_hoy));

  with lineas as (
    select l.canal, l.venta_id, l.product_id, l.producto, l.emoji, l.cantidad,
           l.ingresos, l.momento,
           (l.momento at time zone 'America/La_Paz')::date as dia,
           extract(hour from (l.momento at time zone 'America/La_Paz'))::integer as hora
      from public.pro_lineas_de_venta(
             p_local,
             (v_previo::timestamp at time zone 'America/La_Paz'),
             (v_fin::timestamp at time zone 'America/La_Paz')) l
  ),
  -- actual = del periodo; si no, del anterior. cubeta = la barra donde cae.
  marcadas as (
    select l.*,
           l.dia >= v_desde as actual,
           case when v_semana
                then extract(isodow from l.dia)::integer
                else least((extract(day from l.dia)::integer - 1) / 7, 3) + 1
           end as cubeta
      from lineas l
  )
  select jsonb_build_object(
    'periodo', p_periodo,
    'desde', to_char(v_desde, 'YYYY-MM-DD'),
    'hasta', to_char(v_fin - 1, 'YYYY-MM-DD'),
    'ventas_bs', (select coalesce(sum(ingresos), 0) from marcadas where actual),
    'ventas_anteriores_bs', (select coalesce(sum(ingresos), 0) from marcadas where not actual),
    'pedidos', (select count(distinct venta_id) from marcadas
                 where actual and canal <> 'envio'),
    'pedidos_app', (select count(distinct venta_id) from marcadas
                     where actual and canal = 'pedido'),
    'ventas_en_mano', (select count(distinct venta_id) from marcadas
                        where actual and canal = 'en_mano'),
    'etiquetas', case when v_semana
                      then '["L","M","X","J","V","S","D"]'::jsonb
                      else '["Sem 1","Sem 2","Sem 3","Sem 4"]'::jsonb end,
    'ventas', (
      select jsonb_agg(coalesce(s.total, 0) order by g.n)
        from generate_series(1, v_n) g(n)
        left join (select cubeta, sum(ingresos) as total
                     from marcadas where actual group by cubeta) s on s.cubeta = g.n
    ),
    'ventas_anteriores', (
      select jsonb_agg(coalesce(s.total, 0) order by g.n)
        from generate_series(1, v_n) g(n)
        left join (select cubeta, sum(ingresos) as total
                     from marcadas where not actual group by cubeta) s on s.cubeta = g.n
    ),
    'por_horario', (
      select jsonb_agg(jsonb_build_object(
               'nombre', b.nombre,
               'horas', b.desde || ' a ' || b.hasta,
               'ventas_bs', coalesce((select sum(m.ingresos) from marcadas m
                                       where m.actual
                                         and m.hora >= b.desde and m.hora < b.hasta), 0))
             order by b.orden)
        from (values (1, 'Mañana', 7, 11), (2, 'Mediodía', 11, 14),
                     (3, 'Tarde', 14, 18), (4, 'Noche', 18, 22))
             as b(orden, nombre, desde, hasta)
    ),
    'mas_vendidos', coalesce((
      select jsonb_agg(jsonb_build_object(
               'nombre', t.nombre, 'emoji', t.emoji, 'unidades', t.unidades)
             order by t.unidades desc, t.nombre)
        from (select g.*
                from (select (array_agg(m.producto order by m.momento desc))[1] as nombre,
                             (array_agg(m.emoji order by m.momento desc))[1] as emoji,
                             sum(m.cantidad)::integer as unidades
                        from marcadas m
                       where m.actual and m.canal <> 'envio'
                       group by m.product_id,
                                case when m.product_id is null then m.producto end) g
               order by g.unidades desc, g.nombre
               limit 3) t
    ), '[]'::jsonb),
    'pedidos_por_publicidad', (v_publicidad ->> 'pedidos')::integer,
    'pedidos_por_publicidad_total', (v_publicidad ->> 'pedidos_total')::integer,
    'ventas_por_publicidad_bs', (v_publicidad ->> 'ventas_bs')::numeric,
    'inversion_creditos', (v_publicidad ->> 'inversion')::integer
  )
  into v_resultado;

  return v_resultado;
end;
$$;

create or replace function public.finanzas_estadisticas(
  p_local   uuid,
  p_periodo text
)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select public.finanzas_estadisticas_en(p_local, p_periodo, now());
$$;

-- ----------------------------------------------------------------------------
-- 4 · Inventario: que preparar mañana (solo Pro)
-- ----------------------------------------------------------------------------
-- Por producto del local que tenga stock, que se haya vendido hoy o que se haya
-- vendido en alguno de los ultimos 4 mismos dias de la semana que mañana:
--   existencias         lo que queda ahora (products.stock)
--   vendidas            lo vendido hoy (pedidos entregados + ventas en mano)
--   preparadas          existencias + vendidas: lo que habia al empezar el dia
--   promedio_manana     lo vendido esos 4 dias, entre 4 (un decimal)
--   objetivo_manana     techo(promedio * 1.15): lo que conviene tener
--   recomendado_manana  objetivo - existencias, sin bajar de 0: lo que falta
--                       preparar (la misma cuenta de pro_sugerencias)
-- Primero los que mas se vendieron hoy.
create or replace function public.finanzas_inventario_en(
  p_local uuid,
  p_ahora timestamptz
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_hoy    date := (p_ahora at time zone 'America/La_Paz')::date;
  v_manana date := v_hoy + 1;
  v_dia    integer := extract(isodow from v_manana)::integer;
  v_nombres text[] := array['lunes', 'martes', 'miércoles', 'jueves', 'viernes',
                            'sábado', 'domingo'];
begin
  perform public.pro_exigir_local(p_local);

  return jsonb_build_object(
    'dia', v_dia,
    'dia_manana', v_nombres[v_dia],
    'items', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', b.id,
               'nombre', b.nombre,
               'emoji', b.emoji,
               'existencias', b.stock,
               'preparadas', b.stock + b.vendidas,
               'vendidas', b.vendidas,
               'promedio_manana', round(b.historial / 4.0, 1),
               'objetivo_manana', ceil(b.historial / 4.0 * 1.15)::integer,
               'recomendado_manana',
                 greatest(0, ceil(b.historial / 4.0 * 1.15)::integer - b.stock))
             order by b.vendidas desc, b.historial desc, b.nombre)
        from (
          select p.id, p.name as nombre, p.emoji, p.stock,
                 coalesce(hoy.unidades, 0)::integer as vendidas,
                 coalesce(h.unidades, 0)::integer as historial
            from public.products p
            left join (
              select l.product_id, sum(l.cantidad) as unidades
                from public.pro_lineas_de_venta(
                       p_local,
                       (v_hoy::timestamp at time zone 'America/La_Paz'),
                       (v_manana::timestamp at time zone 'America/La_Paz')) l
               where l.product_id is not null
               group by l.product_id
            ) hoy on hoy.product_id = p.id
            left join (
              select l.product_id, sum(l.cantidad) as unidades
                from public.pro_lineas_de_venta(
                       p_local,
                       ((v_hoy - 28)::timestamp at time zone 'America/La_Paz'),
                       (v_hoy::timestamp at time zone 'America/La_Paz')) l
               where l.product_id is not null
                 and extract(isodow from (l.momento at time zone 'America/La_Paz'))
                     = v_dia
               group by l.product_id
            ) h on h.product_id = p.id
           where p.store_id = p_local
             and (p.stock > 0
                  or coalesce(hoy.unidades, 0) > 0
                  or coalesce(h.unidades, 0) > 0)
        ) b
    ), '[]'::jsonb)
  );
end;
$$;

create or replace function public.finanzas_inventario(p_local uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select public.finanzas_inventario_en(p_local, now());
$$;

-- ----------------------------------------------------------------------------
-- 5 · Permisos: la app llama solo a las dos publicas
-- ----------------------------------------------------------------------------
revoke all on function public.finanzas_exigir_dueno(uuid) from public, anon, authenticated;
revoke all on function public.finanzas_publicidad_del_periodo(uuid, date, date)
  from public, anon, authenticated;
revoke all on function public.finanzas_estadisticas_en(uuid, text, timestamptz)
  from public, anon, authenticated;
revoke all on function public.finanzas_inventario_en(uuid, timestamptz)
  from public, anon, authenticated;

revoke all on function public.finanzas_estadisticas(uuid, text) from public, anon;
revoke all on function public.finanzas_inventario(uuid) from public, anon;
grant execute on function public.finanzas_estadisticas(uuid, text) to authenticated;
grant execute on function public.finanzas_inventario(uuid) to authenticated;

-- ----------------------------------------------------------------------------
-- 6 · Pruebas: si algo no da lo esperado, no se aplica nada
-- ----------------------------------------------------------------------------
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

notify pgrst, 'reload schema';

commit;
