-- ============================================================================
-- Publicidad: "Pedir creditos a MacIAs" (regalo diario de creditos virtuales)
-- ============================================================================
-- Un dueño de local con pocos creditos puede pedirle a MacIAs un regalo de
-- creditos VIRTUALES de Publicidad. No hay cobro real ni compra: es una
-- cortesia para que un local sin saldo no se quede sin poder anunciarse.
--
--   · publicidad_pedir_creditos(p_local, p_clave) -> {regalo, saldo, repetida,
--     proximo_en}. Una vez por dia calendario de La Paz (UTC-4) y por local, y
--     solo si el saldo es MENOR que el tope (regalo_saldo_maximo).
--   · Los valores viven en publicidad_config (una sola fila) y se cambian desde
--     el SQL Editor, sin tocar codigo:
--         regalo_creditos      15   creditos que se regalan (0 apaga el regalo)
--         regalo_saldo_maximo  30   solo se regala si el saldo es menor que esto
--   · Cada regalo queda en el libro de creditos (publicidad_movimientos, tipo
--     nuevo 'regalo') y en publicidad_regalos, que ademas hace cumplir "uno por
--     dia y local" con un indice unico (aunque el bloqueo fallara).
--   · publicidad_estado suma campos OPCIONALES (los anteriores no cambian):
--     puede_pedir_creditos, proximo_pedido, regalo_creditos, regalo_saldo_maximo.
--
-- Los creditos de Publicidad NO tienen nada que ver con las fichas del casino:
-- esta migracion no lee ni escribe ninguna tabla del casino.
--
-- Mismo patron que 20261203130500_publicidad.sql: lo que depende del reloj
-- tiene la version interna `publicidad_pedir_creditos_en(..., p_ahora)` (las
-- pruebas fijan la fecha; la app no la ejecuta); el bloqueo del saldo del local
-- (publicidad_asegurar_local) hace cola a dos llamadas simultaneas; la misma
-- p_clave dos veces regala una sola vez.
--
-- Errores (raise exception 'CODIGO'; 22023 es validacion y 42501 permisos):
--   NO_AUTENTICADO          sin sesion.
--   LOCAL_AJENO             no es tu local, o el local esta dado de baja.
--   REGALO_NO_DISPONIBLE    el regalo esta apagado (regalo_creditos = 0).
--   YA_PEDIDO_HOY:<fecha>   ya pidio hoy; <fecha> es cuando puede volver a
--                           pedir, en ISO UTC (ej. 2026-12-15T04:00:00Z, que es
--                           la medianoche de La Paz).
--   SALDO_SUFICIENTE        todavia tiene creditos (saldo >= regalo_saldo_maximo).
--
-- Requiere 20261203130500 y 20261203130600 aplicadas antes. Se puede aplicar dos
-- veces. Termina con pruebas dentro de la misma transaccion: si algo no da lo
-- esperado, no se aplica nada.
--
-- FALTA APLICAR: se aplica a mano en el SQL Editor de Supabase.
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- 1 · Configuracion y tipo de movimiento nuevo
-- ----------------------------------------------------------------------------
alter table public.publicidad_config
  add column if not exists regalo_creditos integer not null default 15
    check (regalo_creditos >= 0);
alter table public.publicidad_config
  add column if not exists regalo_saldo_maximo integer not null default 30
    check (regalo_saldo_maximo >= 1);

-- El libro de creditos admite el tipo 'regalo'. La restriccion de tipo se busca
-- por lo que dice (el nombre lo puso Postgres) y se vuelve a crear con el tipo
-- nuevo.
do $$
declare
  v_k record;
begin
  for v_k in
    select c.conname
      from pg_constraint c
     where c.conrelid = 'public.publicidad_movimientos'::regclass
       and c.contype = 'c'
       and pg_get_constraintdef(c.oid) like '%bienvenida%'
  loop
    execute format('alter table public.publicidad_movimientos drop constraint %I',
                   v_k.conname);
  end loop;
end;
$$;

alter table public.publicidad_movimientos
  add constraint publicidad_movimientos_tipo_check
  check (tipo in ('bienvenida', 'recarga', 'campana', 'ajuste', 'regalo'));

-- ----------------------------------------------------------------------------
-- 2 · Los regalos: uno por local y dia (de La Paz)
-- ----------------------------------------------------------------------------
create table if not exists public.publicidad_regalos (
  id            uuid primary key default gen_random_uuid(),
  local_id      uuid not null references public.stores(id) on delete cascade,
  -- El dia de La Paz en que se pidio.
  dia           date not null,
  cantidad      integer not null check (cantidad > 0),
  saldo_despues integer not null check (saldo_despues >= 0),
  clave         uuid,
  creado_en     timestamptz not null default now()
);

-- "Una vez al dia por local": lo dice la base, no solo la funcion.
create unique index if not exists publicidad_regalos_dia_idx
  on public.publicidad_regalos (local_id, dia);
-- La misma clave dos veces en un local es el mismo regalo.
create unique index if not exists publicidad_regalos_clave_idx
  on public.publicidad_regalos (local_id, clave) where clave is not null;

alter table public.publicidad_regalos enable row level security;
revoke all on public.publicidad_regalos from anon, authenticated;

-- ----------------------------------------------------------------------------
-- 3 · Pedir creditos
-- ----------------------------------------------------------------------------
-- La medianoche de La Paz del dia siguiente a p_dia: cuando se puede volver a
-- pedir. Interna.
create or replace function public.publicidad_proximo_pedido(p_dia date)
returns timestamptz
language sql
stable
set search_path = public
as $$
  select ((p_dia + 1)::timestamp at time zone 'America/La_Paz');
$$;

-- Devuelve {regalo, saldo, repetida, proximo_en}. Ver los errores arriba.
create or replace function public.publicidad_pedir_creditos_en(
  p_local uuid,
  p_clave uuid,
  p_ahora timestamptz
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_hoy     date := public.publicidad_hoy(p_ahora);
  v_cfg     public.publicidad_config%rowtype;
  v_saldo   integer;
  v_previo  public.publicidad_regalos%rowtype;
  v_ultimo  date;
begin
  perform public.publicidad_exigir_dueno(p_local);

  -- El saldo del local queda bloqueado desde aqui: dos llamadas a la vez (dos
  -- toques, dos telefonos) se hacen cola y la segunda ve lo que hizo la primera.
  v_saldo := public.publicidad_asegurar_local(p_local, p_ahora);

  -- La misma clave: es el mismo intento. No se regala otra vez.
  if p_clave is not null then
    select * into v_previo
      from public.publicidad_regalos r
     where r.local_id = p_local and r.clave = p_clave;
    if found then
      return jsonb_build_object(
        'regalo', v_previo.cantidad,
        'saldo', v_saldo,
        'repetida', true,
        'proximo_en', public.publicidad_proximo_pedido(
          (select max(r.dia) from public.publicidad_regalos r
            where r.local_id = p_local)));
    end if;
  end if;

  select * into v_cfg from public.publicidad_config;
  if v_cfg.regalo_creditos <= 0 then
    raise exception 'REGALO_NO_DISPONIBLE' using errcode = '22023';
  end if;

  -- Una vez por dia calendario de La Paz.
  select max(r.dia) into v_ultimo
    from public.publicidad_regalos r
   where r.local_id = p_local and r.dia >= v_hoy;
  if v_ultimo is not null then
    raise exception 'YA_PEDIDO_HOY:%',
      to_char(public.publicidad_proximo_pedido(v_hoy) at time zone 'UTC',
              'YYYY-MM-DD"T"HH24:MI:SS"Z"')
      using errcode = '22023';
  end if;

  if v_saldo >= v_cfg.regalo_saldo_maximo then
    raise exception 'SALDO_SUFICIENTE' using errcode = '22023';
  end if;

  v_saldo := v_saldo + v_cfg.regalo_creditos;
  update public.publicidad_saldos
     set saldo = v_saldo, actualizado_en = p_ahora
   where local_id = p_local;
  insert into public.publicidad_movimientos
    (local_id, tipo, cantidad, saldo_despues, concepto, creado_en)
  values (p_local, 'regalo', v_cfg.regalo_creditos, v_saldo,
          'Regalo de MacIAs', p_ahora);
  insert into public.publicidad_regalos
    (local_id, dia, cantidad, saldo_despues, clave, creado_en)
  values (p_local, v_hoy, v_cfg.regalo_creditos, v_saldo, p_clave, p_ahora);

  return jsonb_build_object(
    'regalo', v_cfg.regalo_creditos,
    'saldo', v_saldo,
    'repetida', false,
    'proximo_en', public.publicidad_proximo_pedido(v_hoy));
end;
$$;

create or replace function public.publicidad_pedir_creditos(
  p_local uuid,
  p_clave uuid
)
returns jsonb
language sql
security definer
set search_path = public
as $$
  select public.publicidad_pedir_creditos_en(p_local, p_clave, now());
$$;

-- ----------------------------------------------------------------------------
-- 4 · publicidad_estado: los campos nuevos (opcionales; los de antes, iguales)
-- ----------------------------------------------------------------------------
-- Es publicidad_estado_en de 20261203130500 con cuatro claves mas al final:
--   puede_pedir_creditos  true si pedir_creditos funcionaria ahora.
--   proximo_pedido        cuando puede volver a pedir si ya pidio hoy; si no, null.
--   regalo_creditos       cuanto regala MacIAs (para el texto de la app).
--   regalo_saldo_maximo   con cuanto saldo ya no se regala.
create or replace function public.publicidad_estado_en(p_local uuid, p_ahora timestamptz)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_hoy        date := public.publicidad_hoy(p_ahora);
  v_c          public.publicidad_config%rowtype;
  v_saldo      integer;
  v_pidio_hoy  boolean;
begin
  perform public.publicidad_exigir_dueno(p_local);
  select * into v_c from public.publicidad_config;

  -- Casi siempre esto no escribe nada: solo la primera vez del local.
  if not exists (select 1 from public.publicidad_saldos s where s.local_id = p_local)
     or (v_c.creditos_bienvenida > 0
         and not exists (select 1 from public.publicidad_movimientos m
                          where m.local_id = p_local and m.tipo = 'bienvenida')) then
    perform public.publicidad_asegurar_local(p_local, p_ahora);
  end if;

  v_saldo := coalesce((select s.saldo from public.publicidad_saldos s
                        where s.local_id = p_local), 0);
  v_pidio_hoy := exists (select 1 from public.publicidad_regalos r
                          where r.local_id = p_local and r.dia >= v_hoy);

  return jsonb_build_object(
    'ahora', p_ahora,
    'hoy', v_hoy,
    'saldo', v_saldo,
    'horas_llenas', coalesce((
      select jsonb_agg(o.hora order by o.hora)
        from public.publicidad_ocupacion o
       where o.dia = v_hoy and o.usados >= v_c.lugares_por_hora), '[]'::jsonb),
    'horas_del_local', coalesce((
      select jsonb_agg(f.hora order by f.hora)
        from public.publicidad_franjas f
       where f.local_id = p_local and f.dia = v_hoy), '[]'::jsonb),
    'inventario', coalesce((
      select jsonb_agg(jsonb_build_object('id', i.id, 'nombre', i.name, 'emoji', i.emoji)
                       order by i.name, i.id)
        from (select p.id, p.name, p.emoji from public.products p
               where p.store_id = p_local and p.is_available
               order by p.name, p.id limit 200) i), '[]'::jsonb),
    'campanas', coalesce((
      select jsonb_agg(public.publicidad_campana_json(k, p_ahora)
                       order by k.dia desc, k.creada_en desc, k.id)
        from public.publicidad_campanas k
       where k.local_id = p_local and k.dia >= v_hoy - 30), '[]'::jsonb),
    'movimientos', coalesce((
      select jsonb_agg(jsonb_build_object(
               'tipo', m.tipo, 'concepto', m.concepto,
               'cantidad', m.cantidad, 'fecha', m.creado_en
             ) order by m.creado_en desc, m.id)
        from (select * from public.publicidad_movimientos x
               where x.local_id = p_local
               order by x.creado_en desc, x.id limit 50) m), '[]'::jsonb),
    'puede_pedir_creditos',
      (v_c.regalo_creditos > 0 and not v_pidio_hoy
       and v_saldo < v_c.regalo_saldo_maximo),
    'proximo_pedido',
      case when v_pidio_hoy then public.publicidad_proximo_pedido(v_hoy) end,
    'regalo_creditos', v_c.regalo_creditos,
    'regalo_saldo_maximo', v_c.regalo_saldo_maximo
  );
end;
$$;

-- ----------------------------------------------------------------------------
-- 5 · Permisos
-- ----------------------------------------------------------------------------
-- Igual que en las migraciones de Publicidad: se cierra lo que todavia tiene los
-- permisos de fabrica y se abre solo lo que llama la app.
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

grant execute on function public.publicidad_pedir_creditos(uuid, uuid) to authenticated;

-- ----------------------------------------------------------------------------
-- 6 · Pruebas: si algo no da lo esperado, no se aplica nada
-- ----------------------------------------------------------------------------
-- El reloj de las pruebas es el lunes 14 de diciembre de 2026, 10:00 en La Paz.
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

create or replace function pg_temp.nuevo_local_de(
  p_dueno uuid, p_nombre text, p_personal boolean default true
)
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
  values (p_dueno, p_nombre, 'Local de prueba', v_categoria, p_personal)
  returning id into v_id;
  return v_id;
end;
$$;

-- Pide creditos como ese dueño, con el reloj dado (la interna).
create or replace function pg_temp.pedir(
  p_dueno uuid, p_local uuid, p_clave uuid, p_ahora timestamptz
)
returns jsonb language plpgsql as $$
begin
  perform pg_temp.como_interno(p_dueno);
  return public.publicidad_pedir_creditos_en(p_local, p_clave, p_ahora);
end;
$$;

create or replace function pg_temp.saldo(p_local uuid)
returns integer language plpgsql as $$
begin
  perform pg_temp.como_admin();
  return (select s.saldo from public.publicidad_saldos s where s.local_id = p_local);
end;
$$;

do $$
declare
  v_t     constant timestamptz := '2026-12-14 10:00-04';
  v_d1    uuid;
  v_d2    uuid;
  v_l1    uuid;
  v_l2    uuid;
  v_l3    uuid;
  v_c1    uuid := gen_random_uuid();
  v_c2    uuid := gen_random_uuid();
  v_j     jsonb;
begin
  begin
    v_d1 := pg_temp.nuevo('Dueño uno');
    v_d2 := pg_temp.nuevo('Dueña dos');
    v_l1 := pg_temp.nuevo_local_de(v_d1, 'Local de regalo');
    v_l2 := pg_temp.nuevo_local_de(v_d2, 'Otro local');

    -- --- Configuracion --------------------------------------------------------
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select column_default from information_schema.columns
        where table_schema = 'public' and table_name = 'publicidad_config'
          and column_name = 'regalo_creditos') = '15'
      and (select column_default from information_schema.columns
            where table_schema = 'public' and table_name = 'publicidad_config'
              and column_name = 'regalo_saldo_maximo') = '30',
      'Por defecto se regalan 15 creditos y solo si el saldo es menor que 30');
    -- Sin bienvenida para partir de saldo 0, con los valores de siempre.
    update public.publicidad_config
       set creditos_bienvenida = 0, regalo_creditos = 15, regalo_saldo_maximo = 30;

    -- --- Estado antes de pedir ---------------------------------------------------
    perform pg_temp.como_interno(v_d1);
    v_j := public.publicidad_estado_en(v_l1, v_t);
    perform pg_temp.afirmar(
      (v_j ->> 'saldo')::integer = 0
      and (v_j ->> 'puede_pedir_creditos')::boolean
      and jsonb_typeof(v_j -> 'proximo_pedido') = 'null'
      and (v_j ->> 'regalo_creditos')::integer = 15
      and (v_j ->> 'regalo_saldo_maximo')::integer = 30,
      'El estado dice que puede pedir (saldo 0), sin proximo_pedido');
    perform pg_temp.afirmar(
      v_j ? 'horas_llenas' and v_j ? 'horas_del_local' and v_j ? 'inventario'
      and v_j ? 'campanas' and v_j ? 'movimientos' and v_j ? 'hoy' and v_j ? 'ahora',
      'El estado conserva todos sus campos de antes');

    -- --- Pedir con saldo 0: +15 --------------------------------------------------
    v_j := pg_temp.pedir(v_d1, v_l1, v_c1, v_t);
    perform pg_temp.afirmar(
      (v_j ->> 'regalo')::integer = 15 and (v_j ->> 'saldo')::integer = 15
      and not (v_j ->> 'repetida')::boolean
      and (v_j ->> 'proximo_en')::timestamptz = '2026-12-15 00:00-04',
      'Con saldo 0 se regalan 15 y el proximo pedido es la medianoche de La Paz');
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select count(*) from public.publicidad_movimientos
        where local_id = v_l1 and tipo = 'regalo' and cantidad = 15
          and saldo_despues = 15 and concepto = 'Regalo de MacIAs') = 1
      and (select count(*) from public.publicidad_regalos
            where local_id = v_l1 and dia = '2026-12-14' and clave = v_c1) = 1,
      'El regalo queda en el libro de creditos y en publicidad_regalos');

    -- --- La misma clave no regala dos veces ----------------------------------------
    v_j := pg_temp.pedir(v_d1, v_l1, v_c1, v_t + interval '5 minutes');
    perform pg_temp.afirmar(
      (v_j ->> 'repetida')::boolean and (v_j ->> 'regalo')::integer = 15
      and (v_j ->> 'saldo')::integer = 15
      and (v_j ->> 'proximo_en')::timestamptz = '2026-12-15 00:00-04'
      and pg_temp.saldo(v_l1) = 15
      and (select count(*) from public.publicidad_movimientos
            where local_id = v_l1 and tipo = 'regalo') = 1,
      'La misma clave devuelve repetida = true y no acredita de nuevo');

    -- --- Segundo pedido el mismo dia ---------------------------------------------------
    perform pg_temp.como_interno(v_d1);
    perform pg_temp.espera(
      format('select public.publicidad_pedir_creditos_en(%L, %L, %L)',
             v_l1, v_c2, v_t + interval '1 hour'),
      'YA_PEDIDO_HOY:2026-12-15T04:00:00Z',
      'Otra clave el mismo dia da YA_PEDIDO_HOY con la fecha de vuelta');
    perform pg_temp.espera(
      format('select public.publicidad_pedir_creditos_en(%L, null, %L)',
             v_l1, '2026-12-14 23:59-04'::timestamptz),
      'YA_PEDIDO_HOY:2026-12-15T04:00:00Z',
      'A las 23:59 de La Paz sigue siendo el mismo dia');
    -- 21:30 en La Paz ya es el dia siguiente en UTC: el dia es el de La Paz.
    perform pg_temp.espera(
      format('select public.publicidad_pedir_creditos_en(%L, null, %L)',
             v_l1, '2026-12-14 21:30-04'::timestamptz),
      'YA_PEDIDO_HOY',
      'El dia se cuenta con la hora de La Paz, no con la de UTC');
    v_j := public.publicidad_estado_en(v_l1, v_t + interval '1 hour');
    perform pg_temp.afirmar(
      not (v_j ->> 'puede_pedir_creditos')::boolean
      and (v_j ->> 'proximo_pedido')::timestamptz = '2026-12-15 00:00-04',
      'El estado dice que hoy ya no puede pedir y cuando vuelve');
    perform pg_temp.afirmar(pg_temp.saldo(v_l1) = 15,
      'Los pedidos rechazados no tocaron el saldo');

    -- --- Dia siguiente con saldo < 30: +15 ----------------------------------------------
    v_j := pg_temp.pedir(v_d1, v_l1, null, '2026-12-15 00:00-04');
    perform pg_temp.afirmar(
      (v_j ->> 'regalo')::integer = 15 and (v_j ->> 'saldo')::integer = 30
      and (v_j ->> 'proximo_en')::timestamptz = '2026-12-16 00:00-04',
      'A la medianoche de La Paz ya se puede pedir otra vez (+15 = 30)');

    -- --- Saldo >= 30: no ------------------------------------------------------------------
    perform pg_temp.como_interno(v_d1);
    perform pg_temp.espera(
      format('select public.publicidad_pedir_creditos_en(%L, null, %L)',
             v_l1, '2026-12-16 09:00-04'::timestamptz),
      'SALDO_SUFICIENTE', 'Con 30 creditos ya no se regala (todavia tienes creditos)');
    v_j := public.publicidad_estado_en(v_l1, '2026-12-16 09:00-04');
    perform pg_temp.afirmar(
      not (v_j ->> 'puede_pedir_creditos')::boolean
      and jsonb_typeof(v_j -> 'proximo_pedido') = 'null',
      'Con saldo suficiente el estado no ofrece pedir ni da fecha');
    -- Con 29 si.
    perform pg_temp.como_admin();
    perform public.publicidad_acreditar(v_l1, -1, 'ajuste', 'Prueba');
    v_j := pg_temp.pedir(v_d1, v_l1, null, '2026-12-16 09:00-04');
    perform pg_temp.afirmar(
      (v_j ->> 'saldo')::integer = 44,
      'Con 29 creditos si se regala (44); el tope es "menor que 30"');

    -- --- El saldo cuadra con el libro ---------------------------------------------------------
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select sum(cantidad) from public.publicidad_movimientos where local_id = v_l1)
        = pg_temp.saldo(v_l1)
      and (select saldo_despues from public.publicidad_movimientos
            where local_id = v_l1 order by creado_en desc, id desc limit 1)
        = pg_temp.saldo(v_l1)
      and (select count(*) from public.publicidad_movimientos
            where local_id = v_l1 and tipo = 'regalo') = 3,
      'El saldo es la suma de los movimientos (3 regalos y un ajuste)');

    -- --- Ajeno, sin sesion, local dado de baja ----------------------------------------------------
    perform pg_temp.como_interno(v_d2);
    perform pg_temp.espera(
      format('select public.publicidad_pedir_creditos_en(%L, null, %L)', v_l1, v_t),
      'LOCAL_AJENO', 'No se piden creditos para el local de otro');
    perform pg_temp.como_admin();
    perform pg_temp.espera(
      format('select public.publicidad_pedir_creditos_en(%L, null, %L)', v_l1, v_t),
      'NO_AUTENTICADO', 'Sin sesion no se piden creditos');
    update public.stores set is_active = false where id = v_l2;
    perform pg_temp.como_interno(v_d2);
    perform pg_temp.espera(
      format('select public.publicidad_pedir_creditos_en(%L, null, %L)', v_l2, v_t),
      'LOCAL_AJENO', 'Un local dado de baja no pide creditos');
    perform pg_temp.como_admin();
    update public.stores set is_active = true where id = v_l2;

    -- --- Con la bienvenida de verdad: 150 > 30 ------------------------------------------------------
    update public.publicidad_config set creditos_bienvenida = 150;
    perform pg_temp.como_interno(v_d2);
    perform pg_temp.espera(
      format('select public.publicidad_pedir_creditos_en(%L, null, %L)', v_l2, v_t),
      'SALDO_SUFICIENTE', 'Un local con la bienvenida de 150 todavia tiene creditos');

    -- --- Los valores se cambian en la configuracion -----------------------------------------------------
    perform pg_temp.como_admin();
    update public.publicidad_config set regalo_creditos = 20, regalo_saldo_maximo = 1000;
    v_j := pg_temp.pedir(v_d2, v_l2, null, v_t);
    perform pg_temp.afirmar(
      (v_j ->> 'regalo')::integer = 20 and (v_j ->> 'saldo')::integer = 170,
      'El regalo y el tope salen de publicidad_config (20 con tope 1000)');
    perform pg_temp.como_admin();
    update public.publicidad_config set regalo_creditos = 0;
    perform pg_temp.como_interno(v_d2);
    perform pg_temp.espera(
      format('select public.publicidad_pedir_creditos_en(%L, null, %L)',
             v_l2, '2026-12-20 10:00-04'::timestamptz),
      'REGALO_NO_DISPONIBLE', 'Con regalo_creditos = 0 el regalo esta apagado');
    perform pg_temp.como_admin();
    update public.publicidad_config
       set creditos_bienvenida = 0, regalo_creditos = 15, regalo_saldo_maximo = 30;

    -- --- Permisos: la app solo ejecuta la publica -----------------------------------------------------------
    perform pg_temp.afirmar(
      has_function_privilege('authenticated',
        'public.publicidad_pedir_creditos(uuid,uuid)', 'execute')
      and not has_function_privilege('anon',
        'public.publicidad_pedir_creditos(uuid,uuid)', 'execute')
      and not has_function_privilege('authenticated',
        'public.publicidad_pedir_creditos_en(uuid,uuid,timestamptz)', 'execute')
      and not has_function_privilege('anon',
        'public.publicidad_pedir_creditos_en(uuid,uuid,timestamptz)', 'execute')
      and not has_function_privilege('authenticated',
        'public.publicidad_proximo_pedido(date)', 'execute'),
      'La app ejecuta publicidad_pedir_creditos y no la version con reloj ni la interna');
    perform pg_temp.como(v_d1);
    perform pg_temp.espera_sin_permiso(
      format('select public.publicidad_pedir_creditos_en(%L, null, now())', v_l1),
      'La version con reloj no se ejecuta desde la app');
    perform pg_temp.espera_sin_permiso('select count(*) from public.publicidad_regalos',
      'La tabla de regalos esta cerrada');
    perform pg_temp.como_admin();
    v_l3 := pg_temp.nuevo_local_de(v_d1, 'Local con reloj de verdad', false);
    perform pg_temp.como(v_d1);
    v_j := public.publicidad_pedir_creditos(v_l3, gen_random_uuid());
    perform pg_temp.afirmar(
      (v_j ->> 'regalo')::integer = 15 and (v_j ->> 'saldo')::integer = 15,
      'Un dueño pide creditos con la funcion publica');
    perform pg_temp.espera('select public.publicidad_pedir_creditos(''' || v_l3 || ''', null)',
      'YA_PEDIDO_HOY', 'Y la funcion publica tambien da un solo regalo por dia');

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
  raise notice 'Pedir creditos a MacIAs probado: todo bien.';
end;
$$;

notify pgrst, 'reload schema';

commit;
