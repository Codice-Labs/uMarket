-- ============================================================================
-- Partners: la jornada, las ventas y el cierre de caja
-- ============================================================================
-- Un dia con un Partner trabajando es una JORNADA. El dueño del local le
-- entrega productos (salen del stock), el Partner registra lo que vende (QR o
-- efectivo) y al final se cierra la caja: el efectivo contado contra el
-- esperado, y lo que sobro vuelve al stock. El dueño valora la jornada.
--
-- LO QUE EL SERVIDOR HACE CUMPLIR (la app solo lo muestra)
--   · El Partner no toca productos, precios ni stock: vende SOLO lo que se le
--     entrego, al precio que se le entrego. `update ... where entregadas -
--     vendidas >= cantidad` es lo que impide vender de mas aunque dos ventas
--     lleguen a la vez.
--   · Solo vende el dia de la jornada, desde 30 minutos antes de su horario
--     hasta 30 minutos despues, y con la jornada abierta. Cerrada, no se vende.
--   · Las ventas del Partner son `quick_sales` (las "ventas en mano" de Pro)
--     con seller_id = el DUEÑO del local: asi Mis finanzas las suma sin
--     cambiar nada, y el dueño las ve con la politica de siempre. vendido_por
--     dice quien las hizo. No se cambian politicas ni se da acceso al Partner.
--   · La clave (uuid) de una venta la hace idempotente: reenviarla por mala
--     senal no la duplica.
--   · El cierre es libre el dia de la jornada. A las 00:05 (hora de Bolivia) un
--     cron cierra lo que se quedo abierto de ayer, sin efectivo contado.
--   · La valoracion (puntualidad, trato, ventas, de 1 a 5, sin comentarios) es
--     solo del dueño, una vez por jornada cerrada y hasta 14 dias despues.
--     NADIE lee la tabla: el dueño solo ve promedios y cantidad en el
--     directorio. El Partner NUNCA recibe valoraciones.
--
-- Reemplaza tres funciones que 20261203130200_partners.sql dejo vacias hasta
-- que existieran las jornadas: partners_reputacion, partners_jornada_id y
-- partners_jornada_abierta_hoy.
--
-- Requiere 20261203130200 y 20261203130300 aplicadas antes. Termina con
-- pruebas dentro de la misma transaccion. Los crons (partners-avisos cada
-- minuto y partners-autocierre a las 04:05 UTC = 00:05 en Bolivia) quedan
-- anotados en pg_cron; las pruebas llaman a las funciones que ellos llaman.
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- 1 · Tablas
-- ----------------------------------------------------------------------------
create table if not exists public.partner_jornadas (
  id                uuid primary key default gen_random_uuid(),
  acuerdo_id        uuid not null references public.partner_acuerdos(id) on delete cascade,
  store_id          uuid not null references public.stores(id) on delete cascade,
  partner_id        uuid not null references public.partner_perfiles(user_id) on delete cascade,
  fecha             date not null,
  estado            text not null default 'abierta' check (estado in ('abierta', 'cerrada')),
  efectivo_esperado numeric(10,2),
  efectivo_contado  numeric(10,2),
  qr_total          numeric(10,2),
  diferencia        numeric(10,2),
  cerrada_en        timestamptz,
  cerrada_por       uuid references public.profiles(id) on delete set null,
  autocerrada       boolean not null default false,
  created_at        timestamptz not null default now(),
  unique (acuerdo_id, fecha)
);

create index if not exists partner_jornadas_local_idx
  on public.partner_jornadas (store_id, fecha);
create index if not exists partner_jornadas_partner_idx
  on public.partner_jornadas (partner_id, fecha);
create index if not exists partner_jornadas_abiertas_idx
  on public.partner_jornadas (fecha) where estado = 'abierta';

-- Lo entregado. El nombre, el emoji y el precio son una foto del momento (como
-- en quick_sales): si el producto se edita o se borra, la jornada se lee igual.
-- Una PK propia y product_id nulo-able: si el producto se borra, la fila queda.
create table if not exists public.partner_jornada_productos (
  id              uuid primary key default gen_random_uuid(),
  jornada_id      uuid not null references public.partner_jornadas(id) on delete cascade,
  product_id      uuid references public.products(id) on delete set null,
  product_name    text not null,
  product_emoji   text not null default '🛍️',
  precio_unitario numeric(10,2) not null check (precio_unitario >= 0),
  entregadas      integer not null check (entregadas > 0),
  vendidas        integer not null default 0 check (vendidas >= 0),
  devueltas       integer check (devueltas >= 0),
  -- La red de seguridad de "no vender mas de lo entregado".
  check (vendidas <= entregadas)
);

create unique index if not exists partner_jornada_productos_unico_idx
  on public.partner_jornada_productos (jornada_id, product_id) where product_id is not null;
create index if not exists partner_jornada_productos_producto_idx
  on public.partner_jornada_productos (product_id) where product_id is not null;

-- Una por jornada cerrada. Sin comentarios: solo notas.
create table if not exists public.partner_valoraciones (
  jornada_id  uuid primary key references public.partner_jornadas(id) on delete cascade,
  store_id    uuid not null references public.stores(id) on delete cascade,
  partner_id  uuid not null references public.partner_perfiles(user_id) on delete cascade,
  puntualidad smallint not null check (puntualidad between 1 and 5),
  trato       smallint not null check (trato between 1 and 5),
  ventas      smallint not null check (ventas between 1 and 5),
  created_at  timestamptz not null default now()
);

create index if not exists partner_valoraciones_partner_idx
  on public.partner_valoraciones (partner_id);

alter table public.partner_jornadas          enable row level security;
alter table public.partner_jornada_productos enable row level security;
alter table public.partner_valoraciones      enable row level security;

revoke all on public.partner_jornadas, public.partner_jornada_productos,
              public.partner_valoraciones
  from anon, authenticated;

-- Las ventas en mano que hace un Partner: seller_id sigue siendo el dueño.
alter table public.quick_sales
  add column if not exists vendido_por         uuid references public.profiles(id) on delete set null,
  add column if not exists jornada_id          uuid references public.partner_jornadas(id) on delete set null,
  add column if not exists jornada_producto_id uuid references public.partner_jornada_productos(id) on delete set null,
  add column if not exists metodo_pago         text check (metodo_pago in ('qr', 'efectivo')),
  add column if not exists clave               uuid;

create index if not exists quick_sales_jornada_idx
  on public.quick_sales (jornada_id) where jornada_id is not null;
create unique index if not exists quick_sales_clave_idx
  on public.quick_sales (vendido_por, clave) where clave is not null;

-- ----------------------------------------------------------------------------
-- 2 · Lo que 20261203130200 dejo vacio
-- ----------------------------------------------------------------------------
-- Las jornadas hechas y las valoraciones (promedio por rubro y cuantas). Solo
-- las ve el dueño de un local: partners_perfil_json las agrega unicamente para
-- el directorio y el perfil que mira un local.
create or replace function public.partners_reputacion(p_partner uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'jornadas', (select count(*) from public.partner_jornadas j
                  where j.partner_id = p_partner and j.estado = 'cerrada'),
    'valoraciones', (
      select jsonb_build_object(
               'puntualidad', round(avg(v.puntualidad), 1),
               'trato', round(avg(v.trato), 1),
               'ventas', round(avg(v.ventas), 1),
               'cantidad', count(*))
        from public.partner_valoraciones v
       where v.partner_id = p_partner
      having count(*) > 0));
$$;

create or replace function public.partners_jornada_id(p_acuerdo uuid, p_hoy date)
returns uuid
language sql
stable
security definer
set search_path = public
as $$
  select j.id from public.partner_jornadas j
   where j.acuerdo_id = p_acuerdo and j.fecha = p_hoy;
$$;

create or replace function public.partners_jornada_abierta_hoy(p_acuerdo uuid, p_hoy date)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.partner_jornadas j
     where j.acuerdo_id = p_acuerdo and j.fecha = p_hoy and j.estado = 'abierta');
$$;

-- ----------------------------------------------------------------------------
-- 3 · La jornada como la ve la app
-- ----------------------------------------------------------------------------
create or replace function public.partners_jornada_json(p_jornada uuid, p_es_dueno boolean)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
           'id', j.id,
           'acuerdo_id', j.acuerdo_id,
           'fecha', j.fecha,
           'estado', j.estado,
           'local', (select jsonb_build_object('id', s.id, 'nombre', s.name)
                       from public.stores s where s.id = j.store_id),
           'partner', (select jsonb_build_object('id', pr.id, 'nombre', pr.full_name)
                         from public.profiles pr where pr.id = j.partner_id),
           'desde', lower(a.horas),
           'hasta', upper(a.horas),
           'productos', coalesce(
             (select jsonb_agg(jsonb_build_object(
                       'id', jp.id,
                       'product_id', jp.product_id,
                       'nombre', jp.product_name,
                       'emoji', jp.product_emoji,
                       'precio_bs', jp.precio_unitario,
                       'entregadas', jp.entregadas,
                       'vendidas', jp.vendidas,
                       'quedan', jp.entregadas - jp.vendidas)
                     order by jp.product_name, jp.id)
                from public.partner_jornada_productos jp where jp.jornada_id = j.id),
             '[]'::jsonb),
           'ventas', coalesce(
             (select jsonb_agg(jsonb_build_object(
                       'id', q.id,
                       'jornada_producto_id', q.jornada_producto_id,
                       'producto', q.product_name,
                       'cantidad', q.quantity,
                       'total_bs', q.total,
                       'metodo', q.metodo_pago,
                       'hora', q.created_at)
                     order by q.created_at, q.id)
                from public.quick_sales q where q.jornada_id = j.id),
             '[]'::jsonb),
           'total_qr', (select coalesce(sum(q.total), 0) from public.quick_sales q
                         where q.jornada_id = j.id and q.metodo_pago = 'qr'),
           'total_efectivo', (select coalesce(sum(q.total), 0) from public.quick_sales q
                               where q.jornada_id = j.id and q.metodo_pago = 'efectivo'),
           'cierre', case when j.estado = 'cerrada' then jsonb_build_object(
               'efectivo_esperado', j.efectivo_esperado,
               'efectivo_contado', j.efectivo_contado,
               'qr', j.qr_total,
               'diferencia', j.diferencia,
               'autocerrada', j.autocerrada,
               'cerrada_en', j.cerrada_en,
               'devueltas', coalesce(
                 (select jsonb_object_agg(jp.id::text, jp.devueltas)
                    from public.partner_jornada_productos jp where jp.jornada_id = j.id),
                 '{}'::jsonb))
             else null end
         )
         -- Que ya valoro es cosa del dueño: el Partner no recibe ni la clave.
         || case when p_es_dueno then jsonb_build_object(
              'valorada', exists (select 1 from public.partner_valoraciones v
                                   where v.jornada_id = j.id))
            else '{}'::jsonb end
    from public.partner_jornadas j
    join public.partner_acuerdos a on a.id = j.acuerdo_id
   where j.id = p_jornada;
$$;

create or replace function public.partners_jornada_en(p_jornada uuid, p_ahora timestamptz)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_j   public.partner_jornadas%rowtype;
  v_dueno boolean;
begin
  if v_uid is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;
  select * into v_j from public.partner_jornadas where id = p_jornada;
  if not found then
    raise exception 'JORNADA_INEXISTENTE' using errcode = '22023';
  end if;
  v_dueno := exists (select 1 from public.stores s
                      where s.id = v_j.store_id and s.owner_id = v_uid);
  if not v_dueno and v_j.partner_id <> v_uid then
    raise exception 'SIN_PERMISO' using errcode = '42501';
  end if;
  return public.partners_jornada_json(p_jornada, v_dueno);
end;
$$;

create or replace function public.partners_jornada(p_jornada uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select public.partners_jornada_en(p_jornada, now());
$$;

-- ----------------------------------------------------------------------------
-- 4 · Entregar productos (el dueño)
-- ----------------------------------------------------------------------------
-- p_items: [{"product_id": "...", "cantidad": 3}, ...]. Crea la jornada de hoy
-- (o suma a la que ya esta abierta), descuenta el stock y devuelve su id.
-- Errores: LOCAL_AJENO, SIN_ACUERDO_HOY, JORNADA_CERRADA, ITEMS_INVALIDOS,
-- PRODUCTO_AJENO, STOCK_INSUFICIENTE.
create or replace function public.partners_entregar_productos_en(
  p_acuerdo uuid, p_items jsonb, p_ahora timestamptz
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_hoy  date := public.partners_hoy(p_ahora);
  v_a    public.partner_acuerdos%rowtype;
  v_j    public.partner_jornadas%rowtype;
  v_e    jsonb;
  v_pid  uuid;
  v_q    integer;
  v_p    public.products%rowtype;
begin
  select * into v_a from public.partner_acuerdos where id = p_acuerdo;
  if not found then
    raise exception 'ACUERDO_INEXISTENTE' using errcode = '22023';
  end if;
  perform public.partners_exigir_dueno(v_a.store_id);
  if v_a.estado <> 'aceptada' or not public.partners_acuerdo_cubre(v_a.id, v_hoy) then
    raise exception 'SIN_ACUERDO_HOY' using errcode = '22023';
  end if;

  if p_items is null or jsonb_typeof(p_items) <> 'array'
     or jsonb_array_length(p_items) not between 1 and 30 then
    raise exception 'ITEMS_INVALIDOS' using errcode = '22023';
  end if;
  for v_e in select e.value from jsonb_array_elements(p_items) e loop
    if jsonb_typeof(v_e) <> 'object'
       or jsonb_typeof(v_e -> 'product_id') <> 'string'
       or (v_e ->> 'product_id') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       or jsonb_typeof(v_e -> 'cantidad') <> 'number'
       or (v_e ->> 'cantidad')::numeric <> trunc((v_e ->> 'cantidad')::numeric)
       or (v_e ->> 'cantidad')::numeric not between 1 and 1000 then
      raise exception 'ITEMS_INVALIDOS' using errcode = '22023';
    end if;
  end loop;

  insert into public.partner_jornadas (acuerdo_id, store_id, partner_id, fecha, created_at)
  values (v_a.id, v_a.store_id, v_a.partner_id, v_hoy, p_ahora)
  on conflict (acuerdo_id, fecha) do nothing;
  select * into v_j from public.partner_jornadas
   where acuerdo_id = v_a.id and fecha = v_hoy for update;
  if v_j.estado <> 'abierta' then
    raise exception 'JORNADA_CERRADA' using errcode = '22023';
  end if;

  -- En orden de producto: dos entregas a la vez no se bloquean en cruz.
  for v_pid, v_q in
    select (e.value ->> 'product_id')::uuid,
           sum((e.value ->> 'cantidad')::numeric)::integer
      from jsonb_array_elements(p_items) e
     group by 1 order by 1
  loop
    select * into v_p from public.products p
     where p.id = v_pid and p.store_id = v_a.store_id for update;
    if not found then
      raise exception 'PRODUCTO_AJENO' using errcode = '42501';
    end if;
    if v_p.stock < v_q then
      raise exception 'STOCK_INSUFICIENTE: quedan %', v_p.stock using errcode = '22023';
    end if;

    update public.products set stock = stock - v_q where id = v_p.id;

    insert into public.partner_jornada_productos (jornada_id, product_id, product_name,
                                                  product_emoji, precio_unitario, entregadas)
    values (v_j.id, v_p.id, v_p.name, v_p.emoji, v_p.price, v_q)
    on conflict (jornada_id, product_id) where product_id is not null
      do update set entregadas = public.partner_jornada_productos.entregadas
                                 + excluded.entregadas;
  end loop;

  return v_j.id;
end;
$$;

create or replace function public.partners_entregar_productos(p_acuerdo uuid, p_items jsonb)
returns uuid
language sql
security definer
set search_path = public
as $$
  select public.partners_entregar_productos_en(p_acuerdo, p_items, now());
$$;

-- ----------------------------------------------------------------------------
-- 5 · Vender (el Partner)
-- ----------------------------------------------------------------------------
-- Devuelve el id de la venta (la misma si la clave ya se uso). Errores:
-- SIN_PERMISO, JORNADA_CERRADA, CANTIDAD_INVALIDA, METODO_INVALIDO,
-- PRODUCTO_INEXISTENTE, SIN_UNIDADES.
create or replace function public.partners_registrar_venta_en(
  p_jornada          uuid,
  p_jornada_producto uuid,
  p_cantidad         integer,
  p_metodo           text,
  p_clave            uuid,
  p_ahora            timestamptz
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid    uuid := auth.uid();
  v_hoy    date := public.partners_hoy(p_ahora);
  v_j      public.partner_jornadas%rowtype;
  v_horas  int4range;
  v_dueno  uuid;
  v_local  timestamp := p_ahora at time zone 'America/La_Paz';
  v_inicio timestamp;
  v_fin    timestamp;
  v_jp     record;
  v_id     uuid;
begin
  if v_uid is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;

  select j.* into v_j from public.partner_jornadas j where j.id = p_jornada;
  if not found or v_j.partner_id <> v_uid then
    raise exception 'SIN_PERMISO' using errcode = '42501';
  end if;

  -- Cierre y venta no se cruzan: vender toma la jornada "para leer" y cerrar la
  -- toma "para escribir". Dos ventas entre si no se esperan en esta fila.
  select j.* into v_j from public.partner_jornadas j where j.id = p_jornada for share;

  -- Reenviar la misma venta (mala senal) devuelve la que ya se hizo.
  if p_clave is not null then
    select q.id into v_id from public.quick_sales q
     where q.vendido_por = v_uid and q.clave = p_clave;
    if found then
      return v_id;
    end if;
  end if;

  if v_j.estado <> 'abierta' then
    raise exception 'JORNADA_CERRADA' using errcode = '22023';
  end if;

  -- El dia de la jornada, de 30 minutos antes a 30 minutos despues.
  select a.horas into v_horas from public.partner_acuerdos a where a.id = v_j.acuerdo_id;
  v_inicio := v_j.fecha::timestamp + make_interval(hours => lower(v_horas));
  v_fin    := v_j.fecha::timestamp + make_interval(hours => upper(v_horas));
  if v_j.fecha <> v_hoy
     or v_local < v_inicio - interval '30 minutes'
     or v_local > v_fin + interval '30 minutes' then
    raise exception 'SIN_PERMISO' using errcode = '42501';
  end if;

  if p_cantidad is null or p_cantidad < 1 or p_cantidad > 1000 then
    raise exception 'CANTIDAD_INVALIDA' using errcode = '22023';
  end if;
  if p_metodo is null or p_metodo not in ('qr', 'efectivo') then
    raise exception 'METODO_INVALIDO' using errcode = '22023';
  end if;

  select s.owner_id into v_dueno from public.stores s where s.id = v_j.store_id;

  begin
    -- La unica puerta de las unidades: si no alcanzan, no actualiza ninguna fila.
    update public.partner_jornada_productos jp
       set vendidas = jp.vendidas + p_cantidad
     where jp.id = p_jornada_producto
       and jp.jornada_id = p_jornada
       and jp.entregadas - jp.vendidas >= p_cantidad
    returning jp.product_id, jp.product_name, jp.product_emoji, jp.precio_unitario
      into v_jp;
    if not found then
      if exists (select 1 from public.partner_jornada_productos jp
                  where jp.id = p_jornada_producto and jp.jornada_id = p_jornada) then
        raise exception 'SIN_UNIDADES' using errcode = '22023';
      end if;
      raise exception 'PRODUCTO_INEXISTENTE' using errcode = '22023';
    end if;

    insert into public.quick_sales (store_id, seller_id, product_id, product_name,
                                    product_emoji, unit_price, quantity, unit_cost,
                                    created_at, vendido_por, jornada_id,
                                    jornada_producto_id, metodo_pago, clave)
    values (v_j.store_id, v_dueno, v_jp.product_id, v_jp.product_name, v_jp.product_emoji,
            v_jp.precio_unitario, p_cantidad,
            case when v_jp.product_id is null then null
                 else public.pro_costo_unitario(v_jp.product_id) end,
            p_ahora, v_uid, p_jornada, p_jornada_producto, p_metodo, p_clave)
    returning id into v_id;
  exception when unique_violation then
    -- Dos envios de la misma clave a la vez: gana uno y el otro lo devuelve.
    select q.id into v_id from public.quick_sales q
     where q.vendido_por = v_uid and q.clave = p_clave;
    if not found then
      raise;
    end if;
  end;

  return v_id;
end;
$$;

create or replace function public.partners_registrar_venta(
  p_jornada uuid, p_jornada_producto uuid, p_cantidad integer, p_metodo text, p_clave uuid
)
returns uuid
language sql
security definer
set search_path = public
as $$
  select public.partners_registrar_venta_en(p_jornada, p_jornada_producto, p_cantidad,
                                            p_metodo, p_clave, now());
$$;

-- ----------------------------------------------------------------------------
-- 6 · Cerrar la caja
-- ----------------------------------------------------------------------------
-- El trabajo de cerrar, sin permisos: lo usan el cierre de las dos partes y el
-- autocierre. Si ya estaba cerrada no hace nada (idempotente).
create or replace function public.partners_cerrar_jornada_core(
  p_jornada uuid, p_contado numeric, p_quien uuid, p_auto boolean, p_ahora timestamptz
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_j        public.partner_jornadas%rowtype;
  v_esperado numeric(10,2);
  v_qr       numeric(10,2);
begin
  select * into v_j from public.partner_jornadas where id = p_jornada for update;
  if not found or v_j.estado = 'cerrada' then
    return;
  end if;

  select coalesce(sum(q.total) filter (where q.metodo_pago = 'efectivo'), 0),
         coalesce(sum(q.total) filter (where q.metodo_pago = 'qr'), 0)
    into v_esperado, v_qr
    from public.quick_sales q where q.jornada_id = p_jornada;

  -- Lo que sobro vuelve al local.
  update public.partner_jornada_productos jp
     set devueltas = jp.entregadas - jp.vendidas
   where jp.jornada_id = p_jornada;
  update public.products p
     set stock = p.stock + jp.devueltas
    from public.partner_jornada_productos jp
   where jp.jornada_id = p_jornada and jp.product_id = p.id and jp.devueltas > 0;

  update public.partner_jornadas
     set estado = 'cerrada',
         efectivo_esperado = v_esperado,
         efectivo_contado = round(p_contado, 2),
         qr_total = v_qr,
         diferencia = case when p_contado is null then null
                           else round(p_contado, 2) - v_esperado end,
         cerrada_en = p_ahora,
         cerrada_por = p_quien,
         autocerrada = p_auto
   where id = p_jornada;
end;
$$;

-- Cualquiera de las dos partes, en cualquier momento. Si ya estaba cerrada
-- devuelve el cierre que quedo, sin volver a contar. Errores: SIN_PERMISO,
-- CONTADO_INVALIDO.
create or replace function public.partners_cerrar_jornada_en(
  p_jornada uuid, p_efectivo_contado numeric, p_ahora timestamptz
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid   uuid := auth.uid();
  v_j     public.partner_jornadas%rowtype;
  v_dueno boolean;
begin
  if v_uid is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;
  select * into v_j from public.partner_jornadas where id = p_jornada;
  if not found then
    raise exception 'JORNADA_INEXISTENTE' using errcode = '22023';
  end if;
  v_dueno := exists (select 1 from public.stores s
                      where s.id = v_j.store_id and s.owner_id = v_uid);
  if not v_dueno and v_j.partner_id <> v_uid then
    raise exception 'SIN_PERMISO' using errcode = '42501';
  end if;
  if p_efectivo_contado is null or p_efectivo_contado < 0 or p_efectivo_contado > 100000 then
    raise exception 'CONTADO_INVALIDO' using errcode = '22023';
  end if;

  perform public.partners_cerrar_jornada_core(p_jornada, p_efectivo_contado, v_uid, false, p_ahora);
  return public.partners_jornada_json(p_jornada, v_dueno);
end;
$$;

create or replace function public.partners_cerrar_jornada(
  p_jornada uuid, p_efectivo_contado numeric
)
returns jsonb
language sql
security definer
set search_path = public
as $$
  select public.partners_cerrar_jornada_en(p_jornada, p_efectivo_contado, now());
$$;

-- ----------------------------------------------------------------------------
-- 7 · Valorar (solo el dueño, una vez, sin comentarios)
-- ----------------------------------------------------------------------------
-- Errores: SIN_PERMISO, JORNADA_ABIERTA, VALORACION_VENCIDA (14 dias),
-- VALORACION_INVALIDA, YA_VALORADA.
create or replace function public.partners_valorar_jornada_en(
  p_jornada uuid, p_puntualidad integer, p_trato integer, p_ventas integer,
  p_ahora timestamptz
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_hoy date := public.partners_hoy(p_ahora);
  v_j   public.partner_jornadas%rowtype;
begin
  if v_uid is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;
  select * into v_j from public.partner_jornadas where id = p_jornada;
  if not found or not exists (select 1 from public.stores s
                               where s.id = v_j.store_id and s.owner_id = v_uid) then
    raise exception 'SIN_PERMISO' using errcode = '42501';
  end if;
  if v_j.estado <> 'cerrada' then
    raise exception 'JORNADA_ABIERTA' using errcode = '22023';
  end if;
  if v_hoy - v_j.fecha > 14 then
    raise exception 'VALORACION_VENCIDA' using errcode = '22023';
  end if;
  if p_puntualidad is null or p_trato is null or p_ventas is null
     or least(p_puntualidad, p_trato, p_ventas) < 1
     or greatest(p_puntualidad, p_trato, p_ventas) > 5 then
    raise exception 'VALORACION_INVALIDA' using errcode = '22023';
  end if;

  begin
    insert into public.partner_valoraciones (jornada_id, store_id, partner_id, puntualidad,
                                             trato, ventas, created_at)
    values (v_j.id, v_j.store_id, v_j.partner_id, p_puntualidad, p_trato, p_ventas, p_ahora);
  exception when unique_violation then
    raise exception 'YA_VALORADA' using errcode = '22023';
  end;
end;
$$;

create or replace function public.partners_valorar_jornada(
  p_jornada uuid, p_puntualidad integer, p_trato integer, p_ventas integer
)
returns void
language sql
security definer
set search_path = public
as $$
  select public.partners_valorar_jornada_en(p_jornada, p_puntualidad, p_trato, p_ventas, now());
$$;

-- ----------------------------------------------------------------------------
-- 8 · Lo que corre solo (cron): avisos y autocierre
-- ----------------------------------------------------------------------------
-- Avisa a las dos partes 30 minutos antes de que empiece una jornada. Una sola
-- vez por jornada y por persona (no se reemplaza el aviso: si ya existe, no se
-- vuelve a mandar cada minuto). Devuelve cuantos avisos nuevos salieron.
create or replace function public.partners_avisos_cron(p_ahora timestamptz)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_hoy   date := public.partners_hoy(p_ahora);
  v_local timestamp := p_ahora at time zone 'America/La_Paz';
  v_n     integer := 0;
  v_f     record;
  v_clave text;
  v_hora  text;
begin
  for v_f in
    select a.id, a.partner_id, s.owner_id, s.name as local_nombre, lower(a.horas) as desde
      from public.partner_compromisos c
      join public.partner_acuerdos a on a.id = c.acuerdo_id
      join public.stores s on s.id = a.store_id
     where c.dia_semana = extract(isodow from v_hoy)::integer
       and c.vigencia @> v_hoy
       and a.estado = 'aceptada'
       and (v_hoy::timestamp + make_interval(hours => lower(c.horas)))
             between v_local and v_local + interval '30 minutes'
  loop
    v_clave := 'partners:jornada:' || v_f.id || ':' || v_hoy;
    v_hora := lpad(v_f.desde::text, 2, '0') || ':00';

    if not exists (select 1 from public.notifications n
                    where n.user_id = v_f.partner_id and n.clave = v_clave) then
      perform public.avisar_con_clave(
        v_f.partner_id, v_clave, 'partners_jornada', 'Tu jornada empieza pronto',
        v_f.local_nombre || ', a las ' || v_hora || '.', v_f.id);
      v_n := v_n + 1;
    end if;
    if not exists (select 1 from public.notifications n
                    where n.user_id = v_f.owner_id and n.clave = v_clave) then
      perform public.avisar_con_clave(
        v_f.owner_id, v_clave, 'partners_jornada',
        'La jornada de ' || public.partners_primer_nombre(v_f.partner_id) || ' empieza pronto',
        'Hoy a las ' || v_hora || '.', v_f.id);
      v_n := v_n + 1;
    end if;
  end loop;
  return v_n;
end;
$$;

-- Cierra lo que se quedo abierto de dias anteriores, sin efectivo contado: no
-- se inventa lo que nadie conto. Lo que sobro vuelve al stock. Devuelve cuantas.
create or replace function public.partners_autocierre(p_ahora timestamptz)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_hoy date := public.partners_hoy(p_ahora);
  v_id  uuid;
  v_n   integer := 0;
begin
  for v_id in
    select j.id from public.partner_jornadas j
     where j.estado = 'abierta' and j.fecha < v_hoy
     order by j.fecha, j.id
  loop
    perform public.partners_cerrar_jornada_core(v_id, null, null, true, p_ahora);
    v_n := v_n + 1;
  end loop;
  return v_n;
end;
$$;

-- Los trabajos de pg_cron. Se desprograma el anterior si ya existia, para poder
-- volver a correr esta migracion. Las horas de pg_cron son UTC: 04:05 UTC es
-- las 00:05 en Bolivia.
select cron.unschedule('partners-avisos')
 where exists (select 1 from cron.job where jobname = 'partners-avisos');
select cron.schedule(
  'partners-avisos',
  '* * * * *',
  $$ select public.partners_avisos_cron(now()); $$
);

select cron.unschedule('partners-autocierre')
 where exists (select 1 from cron.job where jobname = 'partners-autocierre');
select cron.schedule(
  'partners-autocierre',
  '5 4 * * *',
  $$ select public.partners_autocierre(now()); $$
);

-- ----------------------------------------------------------------------------
-- 9 · Permisos
-- ----------------------------------------------------------------------------
do $$
declare
  v_f record;
begin
  for v_f in
    select p.oid::regprocedure as firma
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and p.proname like 'partners\_%'
       and p.proacl is null
  loop
    execute format('revoke all on function %s from public, anon, authenticated', v_f.firma);
  end loop;
end;
$$;

grant execute on function public.partners_entregar_productos(uuid, jsonb) to authenticated;
grant execute on function public.partners_jornada(uuid) to authenticated;
grant execute on function public.partners_registrar_venta(uuid, uuid, integer, text, uuid)
  to authenticated;
grant execute on function public.partners_cerrar_jornada(uuid, numeric) to authenticated;
grant execute on function public.partners_valorar_jornada(uuid, integer, integer, integer)
  to authenticated;

-- ----------------------------------------------------------------------------
-- 10 · Pruebas: si algo no da lo esperado, no se aplica nada
-- ----------------------------------------------------------------------------
-- El reloj de las pruebas es el jueves 3 de diciembre de 2026, en La Paz.
create or replace function pg_temp.como(p_user uuid)
returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims',
                     json_build_object('sub', p_user::text)::text, true);
  perform set_config('role', 'authenticated', true);
end;
$$;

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
  insert into public.institutional_domains (domain, label)
  values ('estudiantes.upsa.edu.bo', 'Estudiantes UPSA')
  on conflict (domain) do nothing;
  select id into v_carrera from public.careers where is_active order by sort_order limit 1;
  if v_carrera is null then
    insert into public.careers (id, name, faculty)
    values ('prueba_partners', 'Carrera de prueba', 'Prueba')
    returning id into v_carrera;
  end if;
  insert into auth.users (id, email, raw_user_meta_data, instance_id, aud, role,
                          created_at, updated_at)
  values (v_id, 'prueba.partners.' || v_id || '@estudiantes.upsa.edu.bo',
          json_build_object('full_name', p_nombre)::jsonb,
          '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
          now(), now());
  update public.profiles
     set full_name = p_nombre, whatsapp = '59170000000', career_id = v_carrera,
         onboarding_completed = true
   where id = v_id;
  insert into storage.objects (bucket_id, name, owner)
  values ('partners', v_id || '/foto.jpg', v_id);
  return v_id;
end;
$$;

create or replace function pg_temp.nuevo_local(p_dueno uuid, p_nombre text)
returns uuid language plpgsql as $$
declare
  v_categoria text;
  v_id        uuid;
begin
  select id into v_categoria from public.categories order by sort_order limit 1;
  if v_categoria is null then
    insert into public.categories (id, name, icon_name)
    values ('prueba_partners', 'Prueba', 'storefront')
    returning id into v_categoria;
  end if;
  insert into public.stores (owner_id, name, description, category_id, is_personal)
  values (p_dueno, p_nombre, 'Local de prueba', v_categoria, true)
  returning id into v_id;
  return v_id;
end;
$$;

-- Un Partner inscrito que puede ese dia de la semana todo el dia.
create or replace function pg_temp.nuevo_partner(p_nombre text, p_dia integer)
returns uuid language plpgsql as $$
declare
  v_id uuid := pg_temp.nuevo(p_nombre);
begin
  insert into public.partner_perfiles (user_id, foto_path, presentacion, habilidades,
                                       pago_diario_bs)
  values (v_id, v_id || '/foto.jpg', 'Hola', array['ventas'], 50);
  insert into public.partner_disponibilidad (partner_id, dia_semana, horas)
  values (v_id, p_dia, int4multirange(int4range(6, 22)));
  return v_id;
end;
$$;

create or replace function pg_temp.nuevo_producto(p_local uuid, p_nombre text, p_precio numeric, p_stock integer)
returns uuid language plpgsql as $$
declare
  v_id uuid;
begin
  insert into public.products (store_id, name, description, price, emoji, stock, kind)
  values (p_local, p_nombre, 'Producto de prueba', p_precio, '🍫', p_stock, 'producto')
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function pg_temp.stock(p_producto uuid)
returns integer language sql as $$
  select stock from public.products where id = p_producto;
$$;

-- Un acuerdo aceptado para hoy (jueves 3), de 11 a 15.
create or replace function pg_temp.acuerdo_de_hoy(
  p_dueno uuid, p_local uuid, p_partner uuid, p_desde integer, p_hasta integer
)
returns uuid language plpgsql as $$
declare
  v_id uuid;
begin
  perform pg_temp.como_interno(p_dueno);
  v_id := public.partners_invitar_en(p_local, p_partner, '2026-12-03', '2026-12-03',
                                     array[4]::smallint[], p_desde, p_hasta, 55,
                                     '2026-11-27 10:00-04');
  perform pg_temp.como_interno(p_partner);
  perform public.partners_responder_en(v_id, true, '2026-11-27 10:00-04');
  perform pg_temp.como_admin();
  return v_id;
end;
$$;

do $$
declare
  v_hoy timestamptz := '2026-12-03 11:20-04';
  v_dueno uuid; v_local uuid; v_diego uuid; v_ana uuid; v_extrano uuid;
  v_brownie uuid; v_jugo uuid;
  v_acuerdo uuid; v_acuerdo2 uuid;
  v_j uuid; v_j2 uuid; v_jp_brownie uuid; v_jp2 uuid;
  v_venta uuid; v_venta2 uuid; v_otra uuid;
  v_json jsonb;
  v_n integer;
begin
  begin
    v_dueno := pg_temp.nuevo('Dueno Jornada');  v_local := pg_temp.nuevo_local(v_dueno, 'Local Jornada');
    v_diego := pg_temp.nuevo_partner('Diego Vargas', 4);
    v_ana := pg_temp.nuevo_partner('Ana Rojas', 4);
    v_extrano := pg_temp.nuevo('Extrano');
    v_brownie := pg_temp.nuevo_producto(v_local, 'Brownie', 8, 10);
    v_jugo := pg_temp.nuevo_producto(v_local, 'Jugo de naranja', 7, 5);

    v_acuerdo := pg_temp.acuerdo_de_hoy(v_dueno, v_local, v_diego, 11, 15);
    v_acuerdo2 := pg_temp.acuerdo_de_hoy(v_dueno, v_local, v_ana, 11, 15);

    -- --- Entregar --------------------------------------------------------------
    raise notice '--- Entregar';
    perform pg_temp.como_interno(v_dueno);
    perform pg_temp.espera(format(
      'select public.partners_entregar_productos_en(%L, %L::jsonb, %L)',
      v_acuerdo, json_build_array(json_build_object('product_id', v_brownie, 'cantidad', 11)),
      v_hoy), 'STOCK_INSUFICIENTE', 'Entregar mas de lo que hay en stock');
    perform pg_temp.afirmar(pg_temp.stock(v_brownie) = 10,
      'Y el stock no se movio');
    v_j := public.partners_entregar_productos_en(
      v_acuerdo, json_build_array(json_build_object('product_id', v_brownie, 'cantidad', 3))::jsonb,
      v_hoy);
    perform pg_temp.afirmar(
      pg_temp.stock(v_brownie) = 7
      and (select entregadas from public.partner_jornada_productos
            where jornada_id = v_j and product_id = v_brownie) = 3,
      'Entregar 3 brownies descuenta el stock (10 a 7) y los suma a la jornada');
    v_j2 := public.partners_entregar_productos_en(
      v_acuerdo, json_build_array(json_build_object('product_id', v_brownie, 'cantidad', 1))::jsonb,
      v_hoy);
    perform pg_temp.afirmar(
      v_j2 = v_j and pg_temp.stock(v_brownie) = 6
      and (select entregadas from public.partner_jornada_productos
            where jornada_id = v_j and product_id = v_brownie) = 4,
      'Entregar mas el mismo dia suma a la misma jornada (4 entregados, stock 6)');
    -- Se devuelve uno: asi quedan 3 de 3 como en el caso del cliente.
    update public.partner_jornada_productos set entregadas = 3
     where jornada_id = v_j and product_id = v_brownie;
    update public.products set stock = 7 where id = v_brownie;
    select id into v_jp_brownie from public.partner_jornada_productos
     where jornada_id = v_j and product_id = v_brownie;

    perform pg_temp.espera(format(
      'select public.partners_entregar_productos_en(%L, %L::jsonb, %L)',
      v_acuerdo, json_build_array(json_build_object('product_id', v_brownie, 'cantidad', 1)),
      '2026-12-04 11:00-04'), 'SIN_ACUERDO_HOY', 'Solo se entrega el dia del acuerdo');
    perform pg_temp.como_interno(v_extrano);
    perform pg_temp.espera(format(
      'select public.partners_entregar_productos_en(%L, %L::jsonb, %L)',
      v_acuerdo, json_build_array(json_build_object('product_id', v_brownie, 'cantidad', 1)),
      v_hoy), 'LOCAL_AJENO', 'Solo el dueño entrega');
    perform pg_temp.como_interno(v_dueno);
    perform pg_temp.espera(format(
      'select public.partners_entregar_productos_en(%L, ''[]''::jsonb, %L)', v_acuerdo, v_hoy),
      'ITEMS_INVALIDOS', 'Sin productos no hay entrega');

    -- --- Vender ----------------------------------------------------------------
    raise notice '--- Vender';
    perform pg_temp.como_interno(v_diego);
    perform pg_temp.espera(format(
      'select public.partners_registrar_venta_en(%L, %L, 4, ''qr'', null, %L)',
      v_j, v_jp_brownie, v_hoy), 'SIN_UNIDADES', 'Vender 4 cuando quedan 3');
    perform pg_temp.espera(format(
      'select public.partners_registrar_venta_en(%L, %L, 1, ''qr'', null, %L)',
      v_j, v_jp_brownie, '2026-12-03 10:29-04'), 'SIN_PERMISO',
      'Vender mas de 30 minutos antes del horario');
    perform pg_temp.espera(format(
      'select public.partners_registrar_venta_en(%L, %L, 1, ''qr'', null, %L)',
      v_j, v_jp_brownie, '2026-12-03 15:31-04'), 'SIN_PERMISO',
      'Vender mas de 30 minutos despues del horario');
    perform pg_temp.espera(format(
      'select public.partners_registrar_venta_en(%L, %L, 1, ''qr'', null, %L)',
      v_j, v_jp_brownie, '2026-12-04 12:00-04'), 'SIN_PERMISO',
      'Vender otro dia');
    perform pg_temp.como_interno(v_ana);
    perform pg_temp.espera(format(
      'select public.partners_registrar_venta_en(%L, %L, 1, ''qr'', null, %L)',
      v_j, v_jp_brownie, v_hoy), 'SIN_PERMISO', 'Otro Partner no vende en mi jornada');
    perform pg_temp.como_interno(v_dueno);
    perform pg_temp.espera(format(
      'select public.partners_registrar_venta_en(%L, %L, 1, ''qr'', null, %L)',
      v_j, v_jp_brownie, v_hoy), 'SIN_PERMISO', 'Ni el dueño vende como Partner');
    perform pg_temp.como_interno(v_diego);
    perform pg_temp.espera(format(
      'select public.partners_registrar_venta_en(%L, %L, 1, ''tarjeta'', null, %L)',
      v_j, v_jp_brownie, v_hoy), 'METODO_INVALIDO', 'Solo QR o efectivo');
    perform pg_temp.espera(format(
      'select public.partners_registrar_venta_en(%L, %L, 0, ''qr'', null, %L)',
      v_j, v_jp_brownie, v_hoy), 'CANTIDAD_INVALIDA', 'Ni cero unidades');

    -- Dos brownies en efectivo a Bs 8 (el caso del cliente).
    v_venta := public.partners_registrar_venta_en(
      v_j, v_jp_brownie, 2, 'efectivo', gen_random_uuid(), v_hoy);
    perform pg_temp.afirmar(
      (select vendidas from public.partner_jornada_productos where id = v_jp_brownie) = 2
      and (select total from public.quick_sales where id = v_venta) = 16,
      '2 brownies en efectivo a Bs 8: vendidas 2, total Bs 16');

    -- La misma clave no duplica.
    v_otra := gen_random_uuid();
    v_venta2 := public.partners_registrar_venta_en(v_j, v_jp_brownie, 1, 'qr', v_otra, v_hoy);
    perform pg_temp.afirmar(
      public.partners_registrar_venta_en(v_j, v_jp_brownie, 1, 'qr', v_otra, v_hoy) = v_venta2
      and (select count(*) from public.quick_sales where clave = v_otra) = 1
      and (select vendidas from public.partner_jornada_productos where id = v_jp_brownie) = 3,
      'Reenviar la misma venta (misma clave) no la duplica ni gasta otra unidad');
    -- Vendio 3 de 3: ahora no queda nada.
    perform pg_temp.espera(format(
      'select public.partners_registrar_venta_en(%L, %L, 1, ''qr'', null, %L)',
      v_j, v_jp_brownie, v_hoy), 'SIN_UNIDADES', 'Ya no queda ninguno');

    -- Lo que ven los dos.
    perform pg_temp.como(v_dueno);
    perform pg_temp.afirmar(
      (select count(*) from public.quick_sales where jornada_id = v_j) = 2
      and (select vendido_por from public.quick_sales where id = v_venta) = v_diego
      and (select seller_id from public.quick_sales where id = v_venta) = v_dueno,
      'El dueño ve las ventas de su Partner en quick_sales, con su propia sesion');
    perform pg_temp.como(v_diego);
    perform pg_temp.afirmar(
      (select count(*) from public.quick_sales) = 0,
      'El Partner no lee quick_sales: no es el dueño');
    v_json := public.partners_jornada(v_j);
    perform pg_temp.afirmar(
      (v_json ->> 'total_efectivo')::numeric = 16 and (v_json ->> 'total_qr')::numeric = 8
      and (v_json -> 'productos' -> 0 ->> 'quedan')::integer = 0
      and jsonb_array_length(v_json -> 'ventas') = 2
      and not v_json ? 'valorada',
      'La jornada trae productos, ventas y totales (Bs 16 efectivo, Bs 8 QR) y al Partner no le dice si lo valoraron');
    perform pg_temp.como(v_extrano);
    perform pg_temp.espera(format('select public.partners_jornada(%L)', v_j),
      'SIN_PERMISO', 'Un tercero no ve la jornada');

    -- --- Los avisos de antes de empezar ------------------------------------------
    raise notice '--- Avisos y cierre';
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      public.partners_avisos_cron('2026-12-03 09:00-04') = 0
      and public.partners_avisos_cron('2026-12-03 11:05-04') = 0,
      'Faltando mas de media hora, o ya empezada, no hay aviso');
    perform pg_temp.afirmar(
      public.partners_avisos_cron('2026-12-03 10:40-04') = 4,
      'Faltando 20 minutos avisa a las dos partes de los dos acuerdos (4 avisos)');
    v_n := public.partners_avisos_cron('2026-12-03 10:41-04');
    perform pg_temp.afirmar(
      v_n = 0
      and (select count(*) from public.notifications
            where type = 'partners_jornada' and user_id in (v_diego, v_ana, v_dueno)) = 4
      and exists (select 1 from public.notifications
                   where user_id = v_diego and clave = 'partners:jornada:' || v_acuerdo || ':2026-12-03'
                     and title = 'Tu jornada empieza pronto' and body = 'Local Jornada, a las 11:00.'),
      'Un minuto despues no se repite, y el aviso lleva la clave con la fecha');

    -- --- Cerrar ----------------------------------------------------------------
    perform pg_temp.como_interno(v_diego);
    perform pg_temp.espera(format(
      'select public.partners_cerrar_jornada_en(%L, -1, %L)', v_j, v_hoy),
      'CONTADO_INVALIDO', 'El efectivo contado no es negativo');
    perform pg_temp.como_interno(v_extrano);
    perform pg_temp.espera(format(
      'select public.partners_cerrar_jornada_en(%L, 10, %L)', v_j, v_hoy),
      'SIN_PERMISO', 'Un tercero no cierra la caja');
    -- Para la prueba del stock devuelto: lo vendido en la jornada son 3 de 3, asi
    -- que se agrega un jugo entregado y sin vender.
    perform pg_temp.como_interno(v_dueno);
    perform public.partners_entregar_productos_en(
      v_acuerdo, json_build_array(json_build_object('product_id', v_jugo, 'cantidad', 2))::jsonb,
      v_hoy);
    perform pg_temp.afirmar(pg_temp.stock(v_jugo) = 3, 'Se entregaron 2 jugos (stock 5 a 3)');
    perform pg_temp.como_interno(v_diego);
    v_json := public.partners_cerrar_jornada_en(v_j, 10, v_hoy);
    perform pg_temp.afirmar(
      (v_json -> 'cierre' ->> 'efectivo_esperado')::numeric = 16
      and (v_json -> 'cierre' ->> 'efectivo_contado')::numeric = 10
      and (v_json -> 'cierre' ->> 'diferencia')::numeric = -6
      and (v_json -> 'cierre' ->> 'qr')::numeric = 8,
      'Cerrar contando Bs 10 con Bs 16 esperados: diferencia -6');
    perform pg_temp.afirmar(
      pg_temp.stock(v_jugo) = 5 and pg_temp.stock(v_brownie) = 7,
      'Cerrar devuelve al stock lo que sobro (los 2 jugos) y no mueve lo vendido');
    v_json := public.partners_cerrar_jornada_en(v_j, 99, v_hoy);
    perform pg_temp.afirmar(
      (v_json -> 'cierre' ->> 'efectivo_contado')::numeric = 10
      and pg_temp.stock(v_jugo) = 5,
      'Cerrar de nuevo es idempotente: no vuelve a contar ni a devolver');
    perform pg_temp.espera(format(
      'select public.partners_registrar_venta_en(%L, %L, 1, ''qr'', null, %L)',
      v_j, v_jp_brownie, v_hoy), 'JORNADA_CERRADA', 'Vender despues del cierre');
    perform pg_temp.como_interno(v_dueno);
    perform pg_temp.espera(format(
      'select public.partners_entregar_productos_en(%L, %L::jsonb, %L)',
      v_acuerdo, json_build_array(json_build_object('product_id', v_brownie, 'cantidad', 1)),
      v_hoy), 'JORNADA_CERRADA', 'Ni entregar mas');
    -- Una venta reenviada despues del cierre devuelve la que ya estaba.
    perform pg_temp.como_interno(v_diego);
    perform pg_temp.afirmar(
      public.partners_registrar_venta_en(v_j, v_jp_brownie, 1, 'qr', v_otra, v_hoy) is not null,
      'Pero reenviar una venta ya hecha, con su clave, sigue respondiendo lo mismo');

    -- --- Valorar ---------------------------------------------------------------
    raise notice '--- Valorar';
    perform pg_temp.como_interno(v_diego);
    perform pg_temp.espera(format('select public.partners_valorar_jornada_en(%L, 5, 5, 5, %L)', v_j, v_hoy),
      'SIN_PERMISO', 'El Partner no valora');
    perform pg_temp.como_interno(v_dueno);
    perform pg_temp.espera(format('select public.partners_valorar_jornada_en(%L, 5, 6, 5, %L)', v_j, v_hoy),
      'VALORACION_INVALIDA', 'Las notas van de 1 a 5');
    perform pg_temp.espera(format('select public.partners_valorar_jornada_en(%L, 5, 5, 5, %L)', v_j, '2026-12-18 10:00-04'),
      'VALORACION_VENCIDA', 'Pasados 14 dias ya no se valora');
    perform pg_temp.espera(format(
      'select public.partners_valorar_jornada_en(%L, 5, 5, 5, %L)',
      (select id from public.partner_jornadas where acuerdo_id = v_acuerdo2), v_hoy),
      'SIN_PERMISO', 'Una jornada que no existe no se valora');
    perform public.partners_valorar_jornada_en(v_j, 5, 4, 5, v_hoy);
    perform pg_temp.espera(format('select public.partners_valorar_jornada_en(%L, 1, 1, 1, %L)', v_j, v_hoy),
      'YA_VALORADA', 'Solo una valoracion por jornada');
    v_json := public.partners_perfil_en(v_local, v_diego, v_hoy);
    perform pg_temp.afirmar(
      (v_json ->> 'jornadas')::integer = 1
      and (v_json -> 'valoraciones' ->> 'cantidad')::integer = 1
      and (v_json -> 'valoraciones' ->> 'puntualidad')::numeric = 5
      and (v_json -> 'valoraciones' ->> 'trato')::numeric = 4,
      'El dueño ve en el perfil las jornadas y las notas promedio');
    v_json := public.partners_jornada_en(v_j, v_hoy);
    perform pg_temp.afirmar((v_json ->> 'valorada')::boolean,
      'Y la jornada le dice que ya la valoro');
    perform pg_temp.como_interno(v_diego);
    v_json := public.partners_mi_estado_en(v_hoy);
    perform pg_temp.afirmar(
      not (v_json -> 'perfil') ? 'valoraciones' and not (v_json -> 'perfil') ? 'jornadas'
      and not v_json::text like '%puntualidad%',
      'La respuesta al Partner NO trae valoraciones, ni las suyas');
    perform pg_temp.como(v_diego);
    perform pg_temp.espera_sin_permiso('select count(*) from public.partner_valoraciones',
      'Nadie lee la tabla de valoraciones');

    -- --- Autocierre -------------------------------------------------------------
    raise notice '--- Autocierre';
    -- Ana no cerro su jornada: vendio 1 brownie en efectivo y entrego 2 jugos.
    perform pg_temp.como_interno(v_dueno);
    v_j2 := public.partners_entregar_productos_en(
      v_acuerdo2,
      json_build_array(json_build_object('product_id', v_brownie, 'cantidad', 3),
                       json_build_object('product_id', v_jugo, 'cantidad', 2))::jsonb,
      v_hoy);
    select id into v_jp2 from public.partner_jornada_productos
     where jornada_id = v_j2 and product_id = v_brownie;
    perform pg_temp.como_interno(v_ana);
    perform public.partners_registrar_venta_en(v_j2, v_jp2, 1, 'efectivo', null, v_hoy);
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      pg_temp.stock(v_brownie) = 4 and pg_temp.stock(v_jugo) = 3,
      'La jornada de Ana quedo abierta con 3 brownies y 2 jugos entregados');
    v_n := public.partners_autocierre('2026-12-03 23:59-04');
    perform pg_temp.afirmar(
      v_n = 0
      and (select estado from public.partner_jornadas where id = v_j2) = 'abierta',
      'El mismo dia, el autocierre no toca nada');
    v_n := public.partners_autocierre('2026-12-04 00:05-04');
    perform pg_temp.afirmar(
      v_n = 1
      and (select estado from public.partner_jornadas where id = v_j2) = 'cerrada'
      and (select autocerrada from public.partner_jornadas where id = v_j2)
      and (select efectivo_contado from public.partner_jornadas where id = v_j2) is null
      and (select diferencia from public.partner_jornadas where id = v_j2) is null
      and (select efectivo_esperado from public.partner_jornadas where id = v_j2) = 8
      and pg_temp.stock(v_brownie) = 6 and pg_temp.stock(v_jugo) = 5,
      'A las 00:05 el autocierre cierra la de ayer sin efectivo contado y devuelve el stock (2 brownies, 2 jugos)');
    v_n := public.partners_autocierre('2026-12-04 00:06-04');
    perform pg_temp.afirmar(v_n = 0, 'Y no vuelve a cerrar lo cerrado');

    -- --- Permisos --------------------------------------------------------------
    raise notice '--- Permisos';
    perform pg_temp.afirmar(
      has_function_privilege('authenticated', 'public.partners_registrar_venta(uuid,uuid,integer,text,uuid)', 'execute')
      and has_function_privilege('authenticated', 'public.partners_entregar_productos(uuid,jsonb)', 'execute')
      and has_function_privilege('authenticated', 'public.partners_cerrar_jornada(uuid,numeric)', 'execute')
      and has_function_privilege('authenticated', 'public.partners_valorar_jornada(uuid,integer,integer,integer)', 'execute')
      and has_function_privilege('authenticated', 'public.partners_jornada(uuid)', 'execute'),
      'La app ejecuta las funciones de la jornada');
    perform pg_temp.afirmar(
      not has_function_privilege('authenticated', 'public.partners_avisos_cron(timestamptz)', 'execute')
      and not has_function_privilege('authenticated', 'public.partners_autocierre(timestamptz)', 'execute')
      and not has_function_privilege('authenticated',
            'public.partners_cerrar_jornada_core(uuid,numeric,uuid,boolean,timestamptz)', 'execute')
      and not has_function_privilege('authenticated',
            'public.partners_registrar_venta_en(uuid,uuid,integer,text,uuid,timestamptz)', 'execute')
      and not has_function_privilege('authenticated', 'public.partners_reputacion(uuid)', 'execute')
      and not has_function_privilege('anon', 'public.partners_jornada(uuid)', 'execute'),
      'Los crons, el cierre interno y los relojes de prueba NO los ejecuta la app');
    perform pg_temp.como(v_dueno);
    perform pg_temp.espera_sin_permiso('select count(*) from public.partner_jornadas',
      'authenticated no lee las jornadas directo');
    perform pg_temp.espera_sin_permiso('select count(*) from public.partner_jornada_productos',
      'ni lo entregado');
    perform pg_temp.espera_sin_permiso(
      'insert into public.quick_sales (store_id, seller_id, product_name, unit_price, quantity) '
      || 'select store_id, seller_id, product_name, unit_price, quantity from public.quick_sales',
      'ni inventa ventas en mano');
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select count(*) from cron.job
        where (jobname = 'partners-avisos' and schedule = '* * * * *')
           or (jobname = 'partners-autocierre' and schedule = '5 4 * * *')) = 2,
      'Los dos crons quedaron programados (cada minuto, y 04:05 UTC = 00:05 en Bolivia)');

    -- Borrar un producto entregado no rompe la jornada.
    delete from public.products where id = v_brownie;
    perform pg_temp.afirmar(
      (select count(*) from public.partner_jornada_productos
        where jornada_id = v_j and product_id is null and product_name = 'Brownie') = 1
      and (select count(*) from public.quick_sales
            where jornada_id = v_j and product_id is null) = 2,
      'Borrar un producto no borra la jornada ni sus ventas: quedan con su nombre y precio');

    raise exception 'PRUEBAS_OK';
  exception when raise_exception then
    if sqlerrm <> 'PRUEBAS_OK' then
      raise exception 'No se aplico nada. %', sqlerrm;
    end if;
  end;

  perform pg_temp.como_admin();
  if exists (select 1 from auth.users where email like 'prueba.partners.%') then
    raise exception 'quedaron datos de prueba';
  end if;
  raise notice 'Jornadas de Partners probadas: todo bien.';
end;
$$;

notify pgrst, 'reload schema';

commit;
