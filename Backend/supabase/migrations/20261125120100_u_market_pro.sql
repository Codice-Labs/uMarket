-- ============================================================================
-- U market Pro: ganancias, inventario e insumos
-- ============================================================================
-- Lo que la version gratis no dice: cuanto se GANA (no solo cuanto se vende),
-- cuando conviene vender, cuanto preparar y con que.
--
--   · Quien tiene Pro: los administradores (los creadores) y quien este en
--     pro_miembros con fecha vigente. pro_miembros se llena a mano desde el
--     editor SQL, igual que administradores: hoy Pro no se vende, se usa para
--     probar y mostrar.
--   · Lo que cuesta hacer cada producto vive en costos_producto y no en
--     products, porque products es el catalogo y lo lee cualquiera: el costo
--     no lo tiene que ver nadie mas que quien vende.
--   · Insumos y recetas: "una tanda rinde 40 cuñapes y lleva 1 kg de queso".
--     De ahi sale el costo de cada unidad, y preparar una tanda suma el stock
--     del producto y descuenta los insumos.
--   · Ventas en mano (quick_sales): lo que se vende en persona, por ejemplo
--     en la feria. Descuenta stock y cuenta en las finanzas. La pantalla de
--     finanzas ya leia esta tabla, que nunca se habia creado: por eso fallaba.
--     list_quick_sale_products y register_quick_sale son los nombres que usa
--     el atajo de iPhone (ios/Runner/AtajoVentaRapida.swift).
--   · El costo de lo vendido queda anotado al entregarse cada pedido
--     (costos_venta) y en cada venta en mano: si manana sube el queso, lo que
--     ya se vendio no cambia de ganancia.
--   · Aviso de stock bajo cuando un producto cruza su minimo, y de insumo
--     bajo cuando una tanda deja un insumo en el suyo.
--
-- Todo pasa por funciones que exigen Pro y ser dueno del local. Las tablas
-- nuevas tienen RLS sin policies; solo quick_sales se lee directo (la
-- pantalla de finanzas gratis), y solo las propias.
--
-- Requiere 20261125120000_avisos_de_pro.sql aplicada antes.
-- Termina con pruebas dentro de la misma transaccion.
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- 1 · Quien tiene Pro
-- ----------------------------------------------------------------------------
create table if not exists public.pro_miembros (
  user_id   uuid primary key references public.profiles(id) on delete cascade,
  origen    text not null default 'regalo'
            check (origen in ('regalo', 'prueba', 'pago')),
  -- Nulo es "sin vencimiento".
  vence_en  timestamptz,
  nota      text,
  creado_en timestamptz not null default now()
);

alter table public.pro_miembros enable row level security;
-- Sin policies a proposito, como administradores: se toca desde el editor SQL.
revoke all on public.pro_miembros from anon, authenticated;

-- Para los disparadores, que no corren con la sesion de quien recibe el aviso.
create or replace function public.tiene_pro(p_usuario uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select p_usuario is not null and (
    exists (select 1 from public.administradores a where a.user_id = p_usuario)
    or exists (select 1 from public.pro_miembros m
                where m.user_id = p_usuario
                  and (m.vence_en is null or m.vence_en > now()))
  );
$$;

revoke all on function public.tiene_pro(uuid) from public;

-- Lo que pregunta la app. Devuelve un booleano: la app no tiene por que saber
-- por que (ni quien mas lo tiene).
create or replace function public.tengo_pro()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public.tiene_pro(auth.uid());
$$;

revoke all on function public.tengo_pro() from public;
grant execute on function public.tengo_pro() to authenticated;

-- La puerta de todas las funciones Pro de un local.
create or replace function public.pro_exigir_local(p_local uuid)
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
  if not public.tengo_pro() then
    raise exception 'SIN_PRO' using errcode = '42501';
  end if;
  if not exists (select 1 from public.stores s
                  where s.id = p_local and s.owner_id = auth.uid()) then
    raise exception 'LOCAL_AJENO_O_INEXISTENTE' using errcode = '42501';
  end if;
end;
$$;

revoke all on function public.pro_exigir_local(uuid) from public;

-- La misma puerta, entrando por un producto. Devuelve su local.
create or replace function public.pro_local_del_producto(p_producto uuid)
returns uuid
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_local uuid;
begin
  if auth.uid() is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;
  if not public.tengo_pro() then
    raise exception 'SIN_PRO' using errcode = '42501';
  end if;
  select p.store_id into v_local
    from public.products p
    join public.stores s on s.id = p.store_id
   where p.id = p_producto and s.owner_id = auth.uid();
  if v_local is null then
    raise exception 'PRODUCTO_AJENO_O_INEXISTENTE' using errcode = '42501';
  end if;
  return v_local;
end;
$$;

revoke all on function public.pro_local_del_producto(uuid) from public;

-- Un numero sin ceros de mas: 2.000 -> "2", 0.500 -> "0.5".
create or replace function public.pro_numero(p_valor numeric)
returns text
language sql
immutable
set search_path = public
as $$
  select case
           when position('.' in p_valor::text) = 0 then p_valor::text
           else rtrim(rtrim(p_valor::text, '0'), '.')
         end;
$$;

revoke all on function public.pro_numero(numeric) from public;

-- ----------------------------------------------------------------------------
-- 2 · Costos, minimos, insumos y recetas
-- ----------------------------------------------------------------------------
create table if not exists public.costos_producto (
  product_id     uuid primary key references public.products(id) on delete cascade,
  -- Lo que se anoto a mano. Si hay receta, manda la receta.
  costo_unitario numeric(10,2)
                 check (costo_unitario is null or costo_unitario >= 0),
  -- Avisar cuando el stock llegue a esto.
  stock_minimo   integer check (stock_minimo is null or stock_minimo >= 0),
  -- Cuantas unidades salen de una tanda de la receta.
  rinde_tanda    integer check (rinde_tanda is null or rinde_tanda > 0),
  actualizado_en timestamptz not null default now()
);

alter table public.costos_producto enable row level security;
revoke all on public.costos_producto from anon, authenticated;

create table if not exists public.insumos (
  id               uuid primary key default gen_random_uuid(),
  store_id         uuid not null references public.stores(id) on delete cascade,
  nombre           text not null,
  -- Una sola unidad por insumo, la que usa quien cocina: sin conversiones.
  unidad           text not null check (unidad in ('kg', 'g', 'l', 'ml', 'unidad')),
  cantidad         numeric(12,3) not null default 0 check (cantidad >= 0),
  costo_por_unidad numeric(12,4) not null default 0 check (costo_por_unidad >= 0),
  minimo           numeric(12,3) check (minimo is null or minimo >= 0),
  creado_en        timestamptz not null default now(),
  actualizado_en   timestamptz not null default now(),

  constraint insumos_nombre_valido check (length(trim(nombre)) between 1 and 40)
);

create unique index if not exists insumos_nombre_unico
  on public.insumos (store_id, lower(trim(nombre)));

alter table public.insumos enable row level security;
revoke all on public.insumos from anon, authenticated;

create table if not exists public.recetas (
  product_id         uuid not null references public.products(id) on delete cascade,
  insumo_id          uuid not null references public.insumos(id) on delete cascade,
  cantidad_por_tanda numeric(12,3) not null check (cantidad_por_tanda > 0),
  primary key (product_id, insumo_id)
);

create index if not exists recetas_insumo_idx on public.recetas (insumo_id);

alter table public.recetas enable row level security;
revoke all on public.recetas from anon, authenticated;

create table if not exists public.tandas (
  id           uuid primary key default gen_random_uuid(),
  store_id     uuid not null references public.stores(id) on delete cascade,
  product_id   uuid references public.products(id) on delete set null,
  product_name text not null,
  tandas       integer not null check (tandas > 0),
  unidades     integer not null check (unidades > 0),
  costo        numeric(10,2) not null default 0,
  creado_en    timestamptz not null default now()
);

alter table public.tandas enable row level security;
revoke all on public.tandas from anon, authenticated;

-- Lo que cuesta hacer una unidad: por la receta si tiene, si no lo anotado a
-- mano. Nulo si no se sabe.
create or replace function public.pro_costo_unitario(p_producto uuid)
returns numeric
language sql
stable
security definer
set search_path = public
as $$
  select case
           when c.rinde_tanda is not null
            and exists (select 1 from public.recetas r where r.product_id = c.product_id)
           then round(
                  (select sum(r.cantidad_por_tanda * i.costo_por_unidad)
                     from public.recetas r
                     join public.insumos i on i.id = r.insumo_id
                    where r.product_id = c.product_id) / c.rinde_tanda,
                  2)
           else c.costo_unitario
         end
    from public.costos_producto c
   where c.product_id = p_producto;
$$;

revoke all on function public.pro_costo_unitario(uuid) from public;

-- ----------------------------------------------------------------------------
-- 3 · Ventas en mano
-- ----------------------------------------------------------------------------
create table if not exists public.quick_sales (
  id            uuid primary key default gen_random_uuid(),
  store_id      uuid not null references public.stores(id) on delete cascade,
  seller_id     uuid not null references public.profiles(id) on delete cascade,
  product_id    uuid references public.products(id) on delete set null,
  -- Fotos del momento, como en order_items: si el producto se edita o se
  -- borra, la venta se sigue leyendo igual.
  product_name  text not null,
  product_emoji text not null default '🛍️',
  variant_name  text,
  unit_price    numeric(10,2) not null check (unit_price >= 0),
  quantity      integer not null check (quantity > 0),
  total         numeric(10,2) generated always as (unit_price * quantity) stored,
  -- Lo que costaba hacer una unidad al venderla. Nulo si no se sabia.
  unit_cost     numeric(10,2),
  created_at    timestamptz not null default now()
);

create index if not exists quick_sales_local_fecha_idx
  on public.quick_sales (store_id, created_at);

alter table public.quick_sales enable row level security;
revoke all on public.quick_sales from anon, authenticated;
grant select on public.quick_sales to authenticated;

drop policy if exists quick_sales_propias on public.quick_sales;
create policy quick_sales_propias on public.quick_sales
  for select to authenticated
  using (seller_id = auth.uid());

-- Lo que puede venderse en mano: lo de los locales de quien pregunta. El atajo
-- de iPhone espera exactamente estas columnas.
create or replace function public.list_quick_sale_products()
returns table (id uuid, name text, emoji text, stock integer, price numeric)
language plpgsql
stable
security definer
set search_path = public
as $$
#variable_conflict use_column
begin
  if auth.uid() is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;
  if not public.tengo_pro() then
    raise exception 'SIN_PRO' using errcode = '42501';
  end if;
  return query
    select p.id, p.name, p.emoji, p.stock, p.price
      from public.products p
      join public.stores s on s.id = p.store_id
     where s.owner_id = auth.uid()
       and s.is_active
       and p.stock > 0
     order by p.name;
end;
$$;

revoke all on function public.list_quick_sale_products() from public;
grant execute on function public.list_quick_sale_products() to authenticated;

create or replace function public.register_quick_sale(
  p_product_id uuid,
  p_quantity   integer,
  p_variant    text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_producto public.products%rowtype;
  v_precio   numeric(10,2);
  v_variante text;
  v_id       uuid;
begin
  if auth.uid() is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;
  if not public.tengo_pro() then
    raise exception 'SIN_PRO' using errcode = '42501';
  end if;
  if p_quantity is null or p_quantity < 1 then
    raise exception 'CANTIDAD_INVALIDA' using errcode = '22023';
  end if;

  -- Bloquea el producto: dos ventas a la vez no pueden dejar el stock bajo cero.
  select p.* into v_producto
    from public.products p
    join public.stores s on s.id = p.store_id
   where p.id = p_product_id and s.owner_id = auth.uid()
     for update of p;
  if not found then
    raise exception 'PRODUCTO_AJENO_O_INEXISTENTE' using errcode = '42501';
  end if;
  if v_producto.stock < p_quantity then
    raise exception 'STOCK_INSUFICIENTE: quedan %', v_producto.stock
      using errcode = '22023';
  end if;

  v_precio := v_producto.price;
  if p_variant is not null and length(trim(p_variant)) > 0 then
    select v.name, coalesce(v.price, v_producto.price)
      into v_variante, v_precio
      from public.product_variants v
     where v.product_id = p_product_id and v.name = p_variant;
    if not found then
      raise exception 'VARIANTE_INEXISTENTE' using errcode = '22023';
    end if;
  end if;

  update public.products
     set stock = stock - p_quantity
   where id = p_product_id;

  insert into public.quick_sales (store_id, seller_id, product_id, product_name,
                                  product_emoji, variant_name, unit_price,
                                  quantity, unit_cost)
  values (v_producto.store_id, auth.uid(), p_product_id, v_producto.name,
          v_producto.emoji, v_variante, v_precio, p_quantity,
          public.pro_costo_unitario(p_product_id))
  returning id into v_id;

  return v_id;
end;
$$;

revoke all on function public.register_quick_sale(uuid, integer, text) from public;
grant execute on function public.register_quick_sale(uuid, integer, text) to authenticated;

-- ----------------------------------------------------------------------------
-- 4 · El costo de lo vendido por la app, al entregarse
-- ----------------------------------------------------------------------------
create table if not exists public.costos_venta (
  order_item_id uuid primary key references public.order_items(id) on delete cascade,
  unit_cost     numeric(10,2) not null,
  registrado_en timestamptz not null default now()
);

alter table public.costos_venta enable row level security;
revoke all on public.costos_venta from anon, authenticated;

create or replace function public.anotar_costo_de_lo_vendido()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.status = 'entregado' and old.status is distinct from 'entregado' then
    insert into public.costos_venta (order_item_id, unit_cost)
    select oi.id, costo.valor
      from public.order_items oi
      cross join lateral (select public.pro_costo_unitario(oi.product_id) as valor) costo
     where oi.order_id = new.id
       and oi.product_id is not null
       and costo.valor is not null
    on conflict (order_item_id) do nothing;
  end if;
  return new;
end;
$$;

revoke all on function public.anotar_costo_de_lo_vendido() from public;

drop trigger if exists orders_anotar_costo on public.orders;
create trigger orders_anotar_costo
  after update of status on public.orders
  for each row execute function public.anotar_costo_de_lo_vendido();

-- ----------------------------------------------------------------------------
-- 5 · Aviso de stock bajo
-- ----------------------------------------------------------------------------
-- Cuando el stock BAJA y cruza el minimo (no cada vez que se mueve por
-- debajo): un aviso por cruce, no uno por cada venta.
create or replace function public.avisar_stock_bajo()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_minimo integer;
  v_dueno  uuid;
begin
  if new.stock >= old.stock then
    return new;
  end if;
  select c.stock_minimo into v_minimo
    from public.costos_producto c
   where c.product_id = new.id;
  if v_minimo is null or new.stock > v_minimo or old.stock <= v_minimo then
    return new;
  end if;
  select s.owner_id into v_dueno from public.stores s where s.id = new.store_id;
  -- Si a alguien se le vence Pro, deja de recibirlos.
  if not public.tiene_pro(v_dueno) then
    return new;
  end if;

  insert into public.notifications (user_id, type, title, body, product_id)
  values (
    v_dueno,
    'stock_bajo',
    case when new.stock = 0 then 'Se agotó: ' || new.name
         else 'Stock bajo: ' || new.name end,
    case when new.stock = 0 then 'Ya no se puede pedir. Repón el stock desde Mi local.'
         when new.stock = 1 then 'Te queda 1. Prepara más o repón el stock.'
         else 'Te quedan ' || new.stock || '. Prepara más o repón el stock.' end,
    new.id
  );
  return new;
end;
$$;

revoke all on function public.avisar_stock_bajo() from public;

drop trigger if exists products_avisar_stock_bajo on public.products;
create trigger products_avisar_stock_bajo
  after update of stock on public.products
  for each row execute function public.avisar_stock_bajo();

-- ----------------------------------------------------------------------------
-- 6 · Lo que se vendio, linea por linea
-- ----------------------------------------------------------------------------
-- Pedidos entregados, el envio cobrado y las ventas en mano, con el costo de
-- cada linea: el anotado al venderse o, si se vendio antes de anotarlo, el de
-- hoy (costo_estimado). Costo nulo es "no se sabe". Interna: la usan
-- pro_resumen, pro_sugerencias y pro_ventas_detalle, que ya validaron.
create or replace function public.pro_lineas_de_venta(
  p_local uuid,
  p_desde timestamptz,
  p_hasta timestamptz
)
returns table (
  momento        timestamptz,
  canal          text,
  venta_id       uuid,
  product_id     uuid,
  producto       text,
  emoji          text,
  variante       text,
  cantidad       integer,
  precio         numeric,
  ingresos       numeric,
  costo          numeric,
  costo_estimado boolean
)
language sql
stable
security definer
set search_path = public
as $$
  select o.created_at, 'pedido', o.id, oi.product_id, oi.product_name,
         oi.product_emoji, oi.variant_name, oi.quantity, oi.unit_price,
         oi.line_total,
         coalesce(cv.unit_cost, public.pro_costo_unitario(oi.product_id)) * oi.quantity,
         cv.unit_cost is null
    from public.orders o
    join public.order_items oi on oi.order_id = o.id
    left join public.costos_venta cv on cv.order_item_id = oi.id
   where o.store_id = p_local
     and o.status = 'entregado'
     and o.created_at >= p_desde and o.created_at < p_hasta
  union all
  select o.created_at, 'envio', o.id, null, 'Envíos', '🛵', null, 0,
         o.delivery_cost, o.delivery_cost, 0::numeric, false
    from public.orders o
   where o.store_id = p_local
     and o.status = 'entregado'
     and o.delivery_cost > 0
     and o.created_at >= p_desde and o.created_at < p_hasta
  union all
  select q.created_at, 'en_mano', q.id, q.product_id, q.product_name,
         q.product_emoji, q.variant_name, q.quantity, q.unit_price, q.total,
         coalesce(q.unit_cost, public.pro_costo_unitario(q.product_id)) * q.quantity,
         q.unit_cost is null
    from public.quick_sales q
   where q.store_id = p_local
     and q.created_at >= p_desde and q.created_at < p_hasta;
$$;

revoke all on function public.pro_lineas_de_venta(uuid, timestamptz, timestamptz) from public;

-- ----------------------------------------------------------------------------
-- 7 · Lo que lee la app
-- ----------------------------------------------------------------------------
-- El resumen de un periodo. La ganancia es la de lo que tiene costo conocido;
-- lo que no, se informa aparte (ingresos_sin_costo) para no inflarla.
-- Dias y horas en hora de Bolivia.
create or replace function public.pro_resumen(
  p_local uuid,
  p_desde timestamptz,
  p_hasta timestamptz
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_resultado jsonb;
begin
  perform public.pro_exigir_local(p_local);
  if p_desde is null or p_hasta is null or p_hasta <= p_desde then
    raise exception 'PERIODO_INVALIDO' using errcode = '22023';
  end if;

  with lineas as (
    select l.*, (l.momento at time zone 'America/La_Paz') as en_bolivia
      from public.pro_lineas_de_venta(p_local, p_desde, p_hasta) l
  ),
  previas as (
    select *
      from public.pro_lineas_de_venta(p_local, p_desde - (p_hasta - p_desde), p_desde)
  )
  select jsonb_build_object(
    'totales', (
      select jsonb_build_object(
        'ingresos', coalesce(sum(ingresos), 0),
        'ingresos_sin_costo', coalesce(sum(ingresos) filter (where costo is null), 0),
        'costo', coalesce(sum(costo), 0),
        'ganancia', coalesce(sum(ingresos - costo) filter (where costo is not null), 0),
        'ventas', count(distinct venta_id) filter (where canal <> 'envio'),
        'unidades', coalesce(sum(cantidad), 0),
        'costos_estimados', coalesce(bool_or(costo_estimado and costo is not null), false)
      )
      from lineas
    ),
    'anterior', (
      select jsonb_build_object(
        'ingresos', coalesce(sum(ingresos), 0),
        'ganancia', coalesce(sum(ingresos - costo) filter (where costo is not null), 0),
        'ventas', count(distinct venta_id) filter (where canal <> 'envio')
      )
      from previas
    ),
    'por_dia', coalesce((
      select jsonb_agg(jsonb_build_object(
               'fecha', dia, 'ingresos', ingresos, 'ganancia', ganancia)
             order by dia)
        from (select to_char(en_bolivia::date, 'YYYY-MM-DD') as dia,
                     sum(ingresos) as ingresos,
                     coalesce(sum(ingresos - costo) filter (where costo is not null), 0) as ganancia
                from lineas
               group by 1) d
    ), '[]'::jsonb),
    'por_hora', coalesce((
      select jsonb_agg(jsonb_build_object(
               'dia', dia, 'hora', hora, 'ingresos', ingresos, 'ventas', ventas)
             order by dia, hora)
        from (select extract(isodow from en_bolivia)::int as dia,
                     extract(hour from en_bolivia)::int as hora,
                     sum(ingresos) as ingresos,
                     count(distinct venta_id) filter (where canal <> 'envio') as ventas
                from lineas
               group by 1, 2) h
    ), '[]'::jsonb),
    'por_producto', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', id, 'nombre', nombre, 'emoji', emoji, 'unidades', unidades,
               'ingresos', ingresos, 'costo', costo, 'ganancia', ganancia,
               'con_costo', con_costo)
             order by ganancia desc nulls last, ingresos desc)
        from (select l.product_id as id,
                     (array_agg(l.producto order by l.momento desc))[1] as nombre,
                     (array_agg(l.emoji order by l.momento desc))[1] as emoji,
                     sum(l.cantidad) as unidades,
                     sum(l.ingresos) as ingresos,
                     sum(l.costo) as costo,
                     case when bool_and(l.costo is not null)
                          then sum(l.ingresos - l.costo) end as ganancia,
                     bool_and(l.costo is not null) as con_costo
                from lineas l
               where l.canal <> 'envio'
               group by l.product_id, case when l.product_id is null then l.producto end) p
    ), '[]'::jsonb),
    'por_canal', jsonb_build_object(
      'pedidos', (select coalesce(sum(ingresos), 0) from lineas where canal in ('pedido', 'envio')),
      'en_mano', (select coalesce(sum(ingresos), 0) from lineas where canal = 'en_mano')
    )
  )
  into v_resultado;

  return v_resultado;
end;
$$;

revoke all on function public.pro_resumen(uuid, timestamptz, timestamptz) from public;
grant execute on function public.pro_resumen(uuid, timestamptz, timestamptz) to authenticated;

-- Cada linea, para exportar a una planilla.
create or replace function public.pro_ventas_detalle(
  p_local uuid,
  p_desde timestamptz,
  p_hasta timestamptz
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform public.pro_exigir_local(p_local);
  if p_desde is null or p_hasta is null or p_hasta <= p_desde then
    raise exception 'PERIODO_INVALIDO' using errcode = '22023';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'fecha', to_char(l.momento at time zone 'America/La_Paz', 'YYYY-MM-DD HH24:MI'),
             'canal', l.canal,
             'producto', l.producto,
             'variante', l.variante,
             'cantidad', l.cantidad,
             'precio', l.precio,
             'ingresos', l.ingresos,
             'costo', l.costo,
             'ganancia', l.ingresos - l.costo)
           order by l.momento, l.producto)
      from public.pro_lineas_de_venta(p_local, p_desde, p_hasta) l
  ), '[]'::jsonb);
end;
$$;

revoke all on function public.pro_ventas_detalle(uuid, timestamptz, timestamptz) from public;
grant execute on function public.pro_ventas_detalle(uuid, timestamptz, timestamptz) to authenticated;

-- Los productos del local con todo lo de Pro.
create or replace function public.pro_productos(p_local uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform public.pro_exigir_local(p_local);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', p.id,
             'nombre', p.name,
             'emoji', p.emoji,
             'precio', p.price,
             'stock', p.stock,
             'visible', p.is_available,
             'costo_manual', c.costo_unitario,
             'costo', public.pro_costo_unitario(p.id),
             'minimo', c.stock_minimo,
             'rinde', c.rinde_tanda,
             'receta', coalesce((
               select jsonb_agg(jsonb_build_object(
                        'insumo_id', i.id,
                        'nombre', i.nombre,
                        'unidad', i.unidad,
                        'cantidad', r.cantidad_por_tanda,
                        'disponible', i.cantidad,
                        'costo_por_unidad', i.costo_por_unidad)
                      order by i.nombre)
                 from public.recetas r
                 join public.insumos i on i.id = r.insumo_id
                where r.product_id = p.id
             ), '[]'::jsonb),
             'tandas_posibles', (
               select min(floor(i.cantidad / r.cantidad_por_tanda))::int
                 from public.recetas r
                 join public.insumos i on i.id = r.insumo_id
                where r.product_id = p.id
             ),
             'variantes', coalesce((
               select jsonb_agg(jsonb_build_object(
                        'nombre', v.name, 'precio', coalesce(v.price, p.price))
                      order by v.position, v.name)
                 from public.product_variants v
                where v.product_id = p.id and v.is_available
             ), '[]'::jsonb))
           order by p.name)
      from public.products p
      left join public.costos_producto c on c.product_id = p.id
     where p.store_id = p_local
  ), '[]'::jsonb);
end;
$$;

revoke all on function public.pro_productos(uuid) from public;
grant execute on function public.pro_productos(uuid) to authenticated;

-- Cuanto preparar para manana: lo que se vendio los ultimos cuatro dias como
-- manana (cuatro jueves, si manana es jueves), mas un 15 % de colchon, menos
-- lo que ya hay. Y lo que esta en su minimo.
create or replace function public.pro_sugerencias(p_local uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_hoy    date := (now() at time zone 'America/La_Paz')::date;
  v_manana date := v_hoy + 1;
begin
  perform public.pro_exigir_local(p_local);
  return jsonb_build_object(
    'dia', extract(isodow from v_manana)::int,
    'productos', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', p.id,
               'nombre', p.name,
               'emoji', p.emoji,
               'stock', p.stock,
               'minimo', c.stock_minimo,
               'promedio', round(coalesce(h.unidades, 0) / 4.0, 1),
               'preparar', greatest(0, ceil(coalesce(h.unidades, 0) / 4.0 * 1.15) - p.stock)::int,
               'rinde', c.rinde_tanda,
               'tandas_posibles', (
                 select min(floor(i.cantidad / r.cantidad_por_tanda))::int
                   from public.recetas r
                   join public.insumos i on i.id = r.insumo_id
                  where r.product_id = p.id))
             order by coalesce(h.unidades, 0) desc, p.name)
        from public.products p
        left join public.costos_producto c on c.product_id = p.id
        left join (
          select l.product_id, sum(l.cantidad) as unidades
            from public.pro_lineas_de_venta(
                   p_local,
                   ((v_hoy - 28)::timestamp at time zone 'America/La_Paz'),
                   (v_hoy::timestamp at time zone 'America/La_Paz')) l
           where l.product_id is not null
             and extract(isodow from (l.momento at time zone 'America/La_Paz'))
                 = extract(isodow from v_manana)
           group by l.product_id
        ) h on h.product_id = p.id
       where p.store_id = p_local
         and (coalesce(h.unidades, 0) > 0
              or (c.stock_minimo is not null and p.stock <= c.stock_minimo))
    ), '[]'::jsonb),
    'insumos_bajos', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', i.id, 'nombre', i.nombre, 'unidad', i.unidad,
               'cantidad', i.cantidad, 'minimo', i.minimo)
             order by i.nombre)
        from public.insumos i
       where i.store_id = p_local and i.minimo is not null and i.cantidad <= i.minimo
    ), '[]'::jsonb)
  );
end;
$$;

revoke all on function public.pro_sugerencias(uuid) from public;
grant execute on function public.pro_sugerencias(uuid) to authenticated;

create or replace function public.pro_insumos(p_local uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  perform public.pro_exigir_local(p_local);
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', i.id,
             'nombre', i.nombre,
             'unidad', i.unidad,
             'cantidad', i.cantidad,
             'costo_por_unidad', i.costo_por_unidad,
             'minimo', i.minimo,
             'usado_en', coalesce((
               select jsonb_agg(p.name order by p.name)
                 from public.recetas r
                 join public.products p on p.id = r.product_id
                where r.insumo_id = i.id
             ), '[]'::jsonb))
           order by lower(i.nombre))
      from public.insumos i
     where i.store_id = p_local
  ), '[]'::jsonb);
end;
$$;

revoke all on function public.pro_insumos(uuid) from public;
grant execute on function public.pro_insumos(uuid) to authenticated;

-- ----------------------------------------------------------------------------
-- 8 · Lo que escribe la app
-- ----------------------------------------------------------------------------
create or replace function public.pro_guardar_producto(
  p_producto uuid,
  p_costo    numeric,
  p_minimo   integer
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  perform public.pro_local_del_producto(p_producto);
  if p_costo is not null and p_costo < 0 then
    raise exception 'COSTO_INVALIDO' using errcode = '22023';
  end if;
  if p_minimo is not null and p_minimo < 0 then
    raise exception 'CANTIDAD_INVALIDA' using errcode = '22023';
  end if;
  insert into public.costos_producto (product_id, costo_unitario, stock_minimo)
  values (p_producto, round(p_costo, 2), p_minimo)
  on conflict (product_id) do update
    set costo_unitario = excluded.costo_unitario,
        stock_minimo   = excluded.stock_minimo,
        actualizado_en = now();
end;
$$;

revoke all on function public.pro_guardar_producto(uuid, numeric, integer) from public;
grant execute on function public.pro_guardar_producto(uuid, numeric, integer) to authenticated;

create or replace function public.pro_guardar_insumo(
  p_local            uuid,
  p_id               uuid,
  p_nombre           text,
  p_unidad           text,
  p_cantidad         numeric,
  p_costo_por_unidad numeric,
  p_minimo           numeric
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
begin
  perform public.pro_exigir_local(p_local);
  if p_nombre is null or length(trim(p_nombre)) not between 1 and 40 then
    raise exception 'NOMBRE_INVALIDO' using errcode = '22023';
  end if;
  if p_unidad is null or p_unidad not in ('kg', 'g', 'l', 'ml', 'unidad') then
    raise exception 'UNIDAD_INVALIDA' using errcode = '22023';
  end if;
  if coalesce(p_cantidad, 0) < 0 or coalesce(p_minimo, 0) < 0 then
    raise exception 'CANTIDAD_INVALIDA' using errcode = '22023';
  end if;
  if coalesce(p_costo_por_unidad, 0) < 0 then
    raise exception 'COSTO_INVALIDO' using errcode = '22023';
  end if;

  begin
    if p_id is null then
      insert into public.insumos (store_id, nombre, unidad, cantidad,
                                  costo_por_unidad, minimo)
      values (p_local, trim(p_nombre), p_unidad, coalesce(p_cantidad, 0),
              coalesce(p_costo_por_unidad, 0), p_minimo)
      returning id into v_id;
    else
      update public.insumos
         set nombre = trim(p_nombre),
             unidad = p_unidad,
             cantidad = coalesce(p_cantidad, 0),
             costo_por_unidad = coalesce(p_costo_por_unidad, 0),
             minimo = p_minimo,
             actualizado_en = now()
       where id = p_id and store_id = p_local
      returning id into v_id;
      if v_id is null then
        raise exception 'INSUMO_AJENO_O_INEXISTENTE' using errcode = '42501';
      end if;
    end if;
  exception when unique_violation then
    raise exception 'INSUMO_REPETIDO' using errcode = '23505';
  end;
  return v_id;
end;
$$;

revoke all on function public.pro_guardar_insumo(uuid, uuid, text, text, numeric, numeric, numeric) from public;
grant execute on function public.pro_guardar_insumo(uuid, uuid, text, text, numeric, numeric, numeric) to authenticated;

-- "Compre 2 kg a 120 Bs": suma lo comprado y promedia el costo con lo que
-- habia, para que lo viejo no quede con el precio nuevo ni al reves.
create or replace function public.pro_comprar_insumo(
  p_id       uuid,
  p_cantidad numeric,
  p_pagado   numeric
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_insumo public.insumos%rowtype;
begin
  select i.* into v_insumo from public.insumos i where i.id = p_id for update;
  if not found then
    raise exception 'INSUMO_AJENO_O_INEXISTENTE' using errcode = '42501';
  end if;
  perform public.pro_exigir_local(v_insumo.store_id);
  if p_cantidad is null or p_cantidad <= 0 then
    raise exception 'CANTIDAD_INVALIDA' using errcode = '22023';
  end if;
  if p_pagado is null or p_pagado < 0 then
    raise exception 'COSTO_INVALIDO' using errcode = '22023';
  end if;
  update public.insumos
     set costo_por_unidad = round(
           (v_insumo.cantidad * v_insumo.costo_por_unidad + p_pagado)
             / (v_insumo.cantidad + p_cantidad), 4),
         cantidad = v_insumo.cantidad + p_cantidad,
         actualizado_en = now()
   where id = p_id;
end;
$$;

revoke all on function public.pro_comprar_insumo(uuid, numeric, numeric) from public;
grant execute on function public.pro_comprar_insumo(uuid, numeric, numeric) to authenticated;

create or replace function public.pro_borrar_insumo(p_id uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_local uuid;
begin
  select i.store_id into v_local from public.insumos i where i.id = p_id;
  if v_local is null then
    raise exception 'INSUMO_AJENO_O_INEXISTENTE' using errcode = '42501';
  end if;
  perform public.pro_exigir_local(v_local);
  delete from public.insumos where id = p_id;
end;
$$;

revoke all on function public.pro_borrar_insumo(uuid) from public;
grant execute on function public.pro_borrar_insumo(uuid) to authenticated;

-- La receta de una tanda. Sin insumos, se borra.
create or replace function public.pro_guardar_receta(
  p_producto uuid,
  p_rinde    integer,
  p_items    jsonb
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_local uuid;
begin
  v_local := public.pro_local_del_producto(p_producto);

  if p_items is null or jsonb_typeof(p_items) <> 'array'
     or jsonb_array_length(p_items) = 0 then
    delete from public.recetas where product_id = p_producto;
    update public.costos_producto
       set rinde_tanda = null, actualizado_en = now()
     where product_id = p_producto;
    return;
  end if;

  if p_rinde is null or p_rinde < 1 then
    raise exception 'RINDE_INVALIDO' using errcode = '22023';
  end if;
  if exists (
    select 1
      from jsonb_array_elements(p_items) e
      left join public.insumos i
             on i.id = (e ->> 'insumo_id')::uuid and i.store_id = v_local
     where i.id is null
  ) then
    raise exception 'INSUMO_AJENO_O_INEXISTENTE' using errcode = '42501';
  end if;
  if exists (
    select 1 from jsonb_array_elements(p_items) e
     where coalesce((e ->> 'cantidad')::numeric, 0) <= 0
  ) then
    raise exception 'CANTIDAD_INVALIDA' using errcode = '22023';
  end if;

  delete from public.recetas where product_id = p_producto;
  insert into public.recetas (product_id, insumo_id, cantidad_por_tanda)
  select p_producto, (e ->> 'insumo_id')::uuid, sum((e ->> 'cantidad')::numeric)
    from jsonb_array_elements(p_items) e
   group by 2;

  insert into public.costos_producto (product_id, rinde_tanda)
  values (p_producto, p_rinde)
  on conflict (product_id) do update
    set rinde_tanda = excluded.rinde_tanda,
        actualizado_en = now();
end;
$$;

revoke all on function public.pro_guardar_receta(uuid, integer, jsonb) from public;
grant execute on function public.pro_guardar_receta(uuid, integer, jsonb) to authenticated;

-- "Prepare 2 tandas": suma el stock y descuenta los insumos, o no hace nada
-- si alguno no alcanza.
create or replace function public.pro_registrar_tanda(
  p_producto uuid,
  p_tandas   integer
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_local  uuid;
  v_rinde  integer;
  v_falta  text;
  v_costo  numeric;
  v_nombre text;
  v_stock  integer;
begin
  v_local := public.pro_local_del_producto(p_producto);
  if p_tandas is null or p_tandas < 1 or p_tandas > 100 then
    raise exception 'CANTIDAD_INVALIDA' using errcode = '22023';
  end if;

  select c.rinde_tanda into v_rinde
    from public.costos_producto c
   where c.product_id = p_producto;
  if v_rinde is null
     or not exists (select 1 from public.recetas r where r.product_id = p_producto) then
    raise exception 'SIN_RECETA' using errcode = '22023';
  end if;

  -- Bloquea los insumos: dos tandas a la vez no pueden gastar lo mismo.
  perform 1
     from public.insumos i
     join public.recetas r on r.insumo_id = i.id
    where r.product_id = p_producto
      for update of i;

  select string_agg(i.nombre, ', ' order by i.nombre) into v_falta
    from public.recetas r
    join public.insumos i on i.id = r.insumo_id
   where r.product_id = p_producto
     and i.cantidad < r.cantidad_por_tanda * p_tandas;
  if v_falta is not null then
    raise exception 'INSUMOS_INSUFICIENTES: %', v_falta using errcode = '22023';
  end if;

  select sum(r.cantidad_por_tanda * p_tandas * i.costo_por_unidad) into v_costo
    from public.recetas r
    join public.insumos i on i.id = r.insumo_id
   where r.product_id = p_producto;

  update public.insumos i
     set cantidad = i.cantidad - r.cantidad_por_tanda * p_tandas,
         actualizado_en = now()
    from public.recetas r
   where r.insumo_id = i.id and r.product_id = p_producto;

  update public.products
     set stock = stock + v_rinde * p_tandas
   where id = p_producto
  returning name, stock into v_nombre, v_stock;

  insert into public.tandas (store_id, product_id, product_name, tandas, unidades, costo)
  values (v_local, p_producto, v_nombre, p_tandas, v_rinde * p_tandas, round(v_costo, 2));

  -- Los insumos que esta tanda dejo en su minimo (no los que ya estaban).
  insert into public.notifications (user_id, type, title, body, store_id)
  select auth.uid(),
         'insumo_bajo',
         'Se está acabando: ' || i.nombre,
         'Te quedan ' || public.pro_numero(i.cantidad) || ' '
           || case when i.unidad = 'unidad' and i.cantidad <> 1 then 'unidades'
                   else i.unidad end
           || '. Anótalo para la próxima compra.',
         v_local
    from public.recetas r
    join public.insumos i on i.id = r.insumo_id
   where r.product_id = p_producto
     and i.minimo is not null
     and i.cantidad <= i.minimo
     and i.cantidad + r.cantidad_por_tanda * p_tandas > i.minimo;

  return jsonb_build_object(
    'unidades', v_rinde * p_tandas,
    'costo', round(v_costo, 2),
    'stock', v_stock
  );
end;
$$;

revoke all on function public.pro_registrar_tanda(uuid, integer) from public;
grant execute on function public.pro_registrar_tanda(uuid, integer) to authenticated;

-- ----------------------------------------------------------------------------
-- 9 · Pruebas: si algo no da lo esperado, no se aplica nada
-- ----------------------------------------------------------------------------
do $$
begin
  if public.tiene_pro(null) then
    raise exception 'FALLO: sin usuario no hay Pro';
  end if;
  if public.pro_numero(2.000) <> '2' or public.pro_numero(0.500) <> '0.5'
     or public.pro_numero(10.000) <> '10' or public.pro_numero(15) <> '15' then
    raise exception 'FALLO: pro_numero';
  end if;
  begin
    perform public.pro_resumen(gen_random_uuid(), now() - interval '1 day', now());
    raise exception 'FALLO: pro_resumen sin sesion no se rechazo';
  exception when insufficient_privilege then
    null;
  end;
  begin
    perform public.register_quick_sale(gen_random_uuid(), 1);
    raise exception 'FALLO: register_quick_sale sin sesion no se rechazo';
  exception when insufficient_privilege then
    null;
  end;
end;
$$;

commit;
