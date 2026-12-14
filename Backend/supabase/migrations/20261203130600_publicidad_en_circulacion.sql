-- ============================================================================
-- Publicidad: lo que circula, las vistas, los avisos y los resultados
-- ============================================================================
-- Sigue a 20261203130500_publicidad.sql (campañas, saldo, capacidad). Aqui:
--
--   · publicidad_en_circulacion: los anuncios de ESTA hora, para mostrarlos en
--     el campus. Sin pausados ni locales inactivos.
--   · publicidad_registrar_vistas: la app cuenta cada anuncio que se mostro (y
--     si lo tocaron). Una fila por PERSONA y HORA, asi que no se infla: mirar un
--     anuncio mil veces en una hora cuenta una. No cuenta al dueño del anuncio.
--   · publicidad_avisos_cron (cada minuto): avisa al dueño cuando su anuncio
--     esta por salir (15 minutos antes), sale y termino. UN aviso por cambio:
--     la campaña recuerda lo ultimo avisado (ultimo_aviso).
--   · publicidad_cierre_diario (00:10 en Bolivia): pasa lo del dia a
--     publicidad_resultados y borra las vistas de mas de 30 dias.
--
-- LA ATRIBUCION. No se guarda en el pedido (no hay orders.campana_id): un pedido
-- se atribuye al anuncio si
--   · es de ese local,
--   · lo hizo alguien que TOCO el anuncio,
--   · lo hizo entre el primer toque de esa persona y el fin del dia, y
--   · no esta rechazado, cancelado ni vencido.
-- Los pedidos son esos; las ventas son los pedidos entregados (su total). El
-- cierre vuelve a calcular los ultimos 3 dias para que una entrega que llega
-- tarde cuente.
--
-- Requiere 20261203130500_publicidad.sql aplicada antes. Termina con pruebas
-- dentro de la misma transaccion: si algo no da lo esperado, no se aplica nada.
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- 1 · Tablas
-- ----------------------------------------------------------------------------
-- Una fila por persona y hora de cada campaña. toco = alguna vez toco el
-- anuncio en esa hora; primer_toque_en = cuando fue la primera vez.
create table if not exists public.publicidad_vistas (
  campana_id      uuid not null references public.publicidad_campanas(id) on delete cascade,
  user_id         uuid not null references public.profiles(id) on delete cascade,
  hora            smallint not null check (hora between 0 and 23),
  toco            boolean not null default false,
  primer_toque_en timestamptz,
  creado_en       timestamptz not null default now(),
  primary key (campana_id, user_id, hora)
);

create index if not exists publicidad_vistas_creado_idx
  on public.publicidad_vistas (creado_en);
create index if not exists publicidad_vistas_user_idx
  on public.publicidad_vistas (user_id);

-- Lo que dejo cada campaña terminada.
create table if not exists public.publicidad_resultados (
  campana_id     uuid primary key references public.publicidad_campanas(id) on delete cascade,
  veces_mostrada integer not null default 0 check (veces_mostrada >= 0),
  toques         integer not null default 0 check (toques >= 0),
  pedidos        integer not null default 0 check (pedidos >= 0),
  ventas_bs      numeric(12,2) not null default 0 check (ventas_bs >= 0),
  calculado_en   timestamptz not null default now()
);

alter table public.publicidad_vistas     enable row level security;
alter table public.publicidad_resultados enable row level security;
revoke all on public.publicidad_vistas, public.publicidad_resultados from anon, authenticated;

-- ----------------------------------------------------------------------------
-- 2 · Resultados de una campaña
-- ----------------------------------------------------------------------------
-- Calcula en vivo lo que dejo una campaña (vistas, toques, pedidos y ventas).
-- Interna: la usan el cierre diario y publicidad_resultados_de.
create or replace function public.publicidad_calcular_resultados(p_campana uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  with c as (
    select k.id, k.local_id, k.dia
      from public.publicidad_campanas k where k.id = p_campana
  ),
  toques as (
    select v.user_id,
           min(coalesce(v.primer_toque_en, v.creado_en)) as desde
      from public.publicidad_vistas v
     where v.campana_id = p_campana and v.toco
     group by v.user_id
  ),
  pedidos as (
    select o.id, o.total, o.status
      from public.orders o
      join c on o.store_id = c.local_id
      join toques t on t.user_id = o.buyer_id
     where o.created_at >= t.desde
       and o.created_at < ((c.dia + 1)::timestamp at time zone 'America/La_Paz')
       and o.status not in ('rechazado', 'cancelado', 'vencido')
  )
  select jsonb_build_object(
    'veces_mostrada', (select count(*) from public.publicidad_vistas v
                        where v.campana_id = p_campana),
    'toques', (select count(*) from toques),
    'pedidos', (select count(*) from pedidos),
    'ventas_bs', coalesce((select sum(p.total) from pedidos p
                            where p.status = 'entregado'), 0));
$$;

-- Lo que se ve de una campaña: lo guardado por el cierre, o el calculo en vivo
-- si todavia no se cierra (la de hoy).
create or replace function public.publicidad_resultados_de(p_campana uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(
    (select jsonb_build_object(
              'veces_mostrada', r.veces_mostrada, 'toques', r.toques,
              'pedidos', r.pedidos, 'ventas_bs', r.ventas_bs)
       from public.publicidad_resultados r where r.campana_id = p_campana),
    public.publicidad_calcular_resultados(p_campana));
$$;

-- ----------------------------------------------------------------------------
-- 3 · Lo que circula ahora
-- ----------------------------------------------------------------------------
-- Los anuncios de esta hora: de hoy, con una franja en la hora en curso, sin
-- pausar, de un local activo y del formato pedido. Si el producto anunciado ya
-- no existe (o no esta a la venta), el anuncio lleva al local.
create or replace function public.publicidad_en_circulacion_en(
  p_formatos text[], p_ahora timestamptz
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_hoy  date := public.publicidad_hoy(p_ahora);
  v_hora integer := public.publicidad_hora(p_ahora);
begin
  if auth.uid() is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;

  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'id', c.id,
             'formato', c.formato,
             'nombre', c.nombre,
             'medio', jsonb_build_object(
               'path', c.medio_path, 'tipo', c.medio_tipo, 'nombre', c.medio_nombre),
             'anunciado', c.anunciado,
             'local', jsonb_build_object(
               'id', s.id, 'nombre', s.name, 'emoji', s.emoji, 'logo_path', s.logo_path),
             'destino', jsonb_build_object(
               'tipo', case when c.destino = 'producto' and pr.id is null
                            then 'local' else c.destino end,
               'producto', case when pr.id is not null
                                then jsonb_build_object(
                                       'id', pr.id, 'nombre', pr.name, 'emoji', pr.emoji) end,
               'enlace', c.enlace),
             'hora', f.hora,
             'termina_en', ((c.dia::timestamp + make_interval(hours => f.hora + 1))
                              at time zone 'America/La_Paz'),
             'detalles', c.detalles
           ) order by c.creada_en, c.id)
      from public.publicidad_campanas c
      join public.publicidad_franjas f on f.campana_id = c.id and f.hora = v_hora
      join public.stores s on s.id = c.local_id
      left join public.products pr on pr.id = c.product_id and pr.is_available
     where c.dia = v_hoy
       and not c.pausada
       and s.is_active
       and c.formato = any (coalesce(p_formatos, array['directa']))
  ), '[]'::jsonb);
end;
$$;

create or replace function public.publicidad_en_circulacion(
  p_formatos text[] default array['directa']
)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select public.publicidad_en_circulacion_en(p_formatos, now());
$$;

-- ----------------------------------------------------------------------------
-- 4 · Contar vistas y toques
-- ----------------------------------------------------------------------------
-- p_eventos: [{"campana": "<uuid>", "hora": 11, "toco": false}, ...], hasta 100.
-- Se toman los de campañas de hoy que tienen esa hora, si la hora es la actual
-- o la anterior (la app puede mandar con un poco de retraso) y la campaña no es
-- del que manda. Lo demas se ignora sin error. Una fila por (campaña, persona,
-- hora): repetir no suma. Devuelve cuantos eventos se tomaron.
create or replace function public.publicidad_registrar_vistas_en(
  p_eventos jsonb, p_ahora timestamptz
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid  uuid := auth.uid();
  v_hoy  date := public.publicidad_hoy(p_ahora);
  v_hora integer := public.publicidad_hora(p_ahora);
  v_n    integer;
begin
  if v_uid is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;
  if p_eventos is null or jsonb_typeof(p_eventos) <> 'array' then
    raise exception 'EVENTOS_INVALIDOS' using errcode = '22023';
  end if;
  if jsonb_array_length(p_eventos) > 100 then
    raise exception 'DEMASIADOS_EVENTOS' using errcode = '22023';
  end if;

  with ev as (
    select (e ->> 'campana')::uuid as campana,
           (e ->> 'hora')::integer as hora,
           (e -> 'toco') = 'true'::jsonb as toco
      from jsonb_array_elements(p_eventos) e
     where jsonb_typeof(e) = 'object'
       and (e ->> 'campana') ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       and (e ->> 'hora') ~ '^[0-9]{1,2}$'
  ),
  juntos as (
    select campana, hora, bool_or(toco) as toco from ev group by campana, hora
  ),
  validos as (
    select j.campana, j.hora, j.toco
      from juntos j
      join public.publicidad_campanas c on c.id = j.campana
      join public.publicidad_franjas f on f.campana_id = c.id and f.hora = j.hora
      join public.stores s on s.id = c.local_id
     where c.dia = v_hoy
       and j.hora in (v_hora, v_hora - 1)
       and s.owner_id <> v_uid
  )
  insert into public.publicidad_vistas as v
    (campana_id, user_id, hora, toco, primer_toque_en, creado_en)
  select campana, v_uid, hora, toco, case when toco then p_ahora end, p_ahora
    from validos
  on conflict (campana_id, user_id, hora) do update
    set toco = v.toco or excluded.toco,
        primer_toque_en = coalesce(v.primer_toque_en, excluded.primer_toque_en);
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

create or replace function public.publicidad_registrar_vistas(p_eventos jsonb)
returns integer
language sql
security definer
set search_path = public
as $$
  select public.publicidad_registrar_vistas_en(p_eventos, now());
$$;

-- ----------------------------------------------------------------------------
-- 5 · Lo que corre solo (cron): avisos y cierre del dia
-- ----------------------------------------------------------------------------
-- Cada minuto: si una campaña cambio de momento (por salir, circulando,
-- terminada), avisa al dueño UNA vez. La clave del aviso es la de la campaña
-- (anuncio:<id>): cada aviso reemplaza al anterior, asi la bandeja no se llena
-- de versiones viejas. Una campaña en pausa no avisa. Devuelve cuantos avisos
-- salieron.
create or replace function public.publicidad_avisos_cron(p_ahora timestamptz)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_hoy     date := public.publicidad_hoy(p_ahora);
  v_n       integer := 0;
  v_c       record;
  v_momento text;
  v_tipo    text;
  v_hora    integer;
begin
  for v_c in
    select c.id, c.nombre, c.dia, c.pausada, c.ultimo_aviso, s.owner_id,
           (select array_agg(f.hora order by f.hora)
              from public.publicidad_franjas f where f.campana_id = c.id) as horas
      from public.publicidad_campanas c
      join public.stores s on s.id = c.local_id
     where c.dia between v_hoy - 1 and v_hoy
       and c.ultimo_aviso is distinct from 'fin'
  loop
    v_momento := public.publicidad_momento(v_c.dia, v_c.horas, v_c.pausada, p_ahora);
    continue when v_momento is not distinct from v_c.ultimo_aviso;

    -- Quien llegue primero se lleva el cambio; si otro cron ya lo marco, nada.
    update public.publicidad_campanas
       set ultimo_aviso = v_momento
     where id = v_c.id and ultimo_aviso is not distinct from v_c.ultimo_aviso;
    continue when not found;

    v_tipo := split_part(v_momento, ':', 1);
    v_hora := nullif(split_part(v_momento, ':', 2), '')::integer;
    if v_tipo = 'pronto' then
      perform public.avisar_con_clave(
        v_c.owner_id, 'anuncio:' || v_c.id, 'anuncio_proximo',
        'Tu anuncio empieza pronto',
        '«' || v_c.nombre || '» circula a las ' || lpad(v_hora::text, 2, '0') || ':00.',
        null, v_c.id);
      v_n := v_n + 1;
    elsif v_tipo = 'circula' then
      perform public.avisar_con_clave(
        v_c.owner_id, 'anuncio:' || v_c.id, 'anuncio_inicio',
        'Tu anuncio está circulando',
        '«' || v_c.nombre || '» se muestra hasta las ' || lpad((v_hora + 1)::text, 2, '0') || ':00.',
        null, v_c.id);
      v_n := v_n + 1;
    elsif v_tipo = 'fin' then
      perform public.avisar_con_clave(
        v_c.owner_id, 'anuncio:' || v_c.id, 'anuncio_resultados',
        'Resultados de tu anuncio',
        '«' || v_c.nombre || '» terminó. Mira cómo le fue en Mis finanzas.',
        null, v_c.id);
      v_n := v_n + 1;
    end if;
  end loop;
  return v_n;
end;
$$;

-- Una vez al dia: guarda los resultados de las campañas que ya terminaron y
-- borra lo viejo. Se vuelve a calcular los ultimos 3 dias (una entrega tardia
-- cuenta); las mas viejas que no tengan resultados, una sola vez. Devuelve
-- cuantas campañas calculo.
create or replace function public.publicidad_cierre_diario(p_ahora timestamptz)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_hoy date := public.publicidad_hoy(p_ahora);
  v_n   integer;
begin
  insert into public.publicidad_resultados as r
    (campana_id, veces_mostrada, toques, pedidos, ventas_bs, calculado_en)
  select c.id,
         (x.r ->> 'veces_mostrada')::integer,
         (x.r ->> 'toques')::integer,
         (x.r ->> 'pedidos')::integer,
         (x.r ->> 'ventas_bs')::numeric,
         p_ahora
    from public.publicidad_campanas c
   cross join lateral (select public.publicidad_calcular_resultados(c.id) as r) x
   where c.dia < v_hoy
     and (c.dia >= v_hoy - 3
          or (c.dia >= v_hoy - 29
              and not exists (select 1 from public.publicidad_resultados q
                               where q.campana_id = c.id)))
  on conflict (campana_id) do update
    set veces_mostrada = excluded.veces_mostrada,
        toques         = excluded.toques,
        pedidos        = excluded.pedidos,
        ventas_bs      = excluded.ventas_bs,
        calculado_en   = excluded.calculado_en;
  get diagnostics v_n = row_count;

  delete from public.publicidad_vistas
   where creado_en < p_ahora - interval '30 days';
  delete from public.publicidad_ocupacion
   where dia < v_hoy - 7;

  return v_n;
end;
$$;

-- Los trabajos de pg_cron. Se desprograma el anterior si ya existia, para poder
-- volver a correr esta migracion. Las horas de pg_cron son UTC: 04:10 UTC es
-- las 00:10 en Bolivia.
select cron.unschedule('publicidad-avisos')
 where exists (select 1 from cron.job where jobname = 'publicidad-avisos');
select cron.schedule(
  'publicidad-avisos',
  '* * * * *',
  $$ select public.publicidad_avisos_cron(now()); $$
);

select cron.unschedule('publicidad-cierre')
 where exists (select 1 from cron.job where jobname = 'publicidad-cierre');
select cron.schedule(
  'publicidad-cierre',
  '10 4 * * *',
  $$ select public.publicidad_cierre_diario(now()); $$
);

-- ----------------------------------------------------------------------------
-- 6 · Permisos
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
       and p.proname like 'publicidad\_%'
       and p.proacl is null
  loop
    execute format('revoke all on function %s from public, anon, authenticated', v_f.firma);
  end loop;
end;
$$;

grant execute on function public.publicidad_en_circulacion(text[]) to authenticated;
grant execute on function public.publicidad_registrar_vistas(jsonb) to authenticated;

-- ----------------------------------------------------------------------------
-- 7 · Pruebas: si algo no da lo esperado, no se aplica nada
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

notify pgrst, 'reload schema';

commit;
