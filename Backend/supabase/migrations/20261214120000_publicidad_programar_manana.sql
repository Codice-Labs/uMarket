-- ============================================================================
-- Publicidad: programar una campaña para HOY o para MAÑANA
-- ============================================================================
-- Hasta ahora una campaña solo se podia programar para hoy (publicidad_programar_en
-- usaba la fecha de hoy y rechazaba las horas ya pasadas). De noche, pasadas las
-- 21:00 de La Paz, ya no quedan horas y el dueño no podia hacer nada. Ahora puede
-- elegir el dia: hoy o mañana.
--
-- Lo que cambia (aditivo: el cliente de antes sigue funcionando sin tocar nada)
--   · publicidad_programar(..., p_clave, p_dia date default null): p_dia es el dia
--     de La Paz. null = hoy (como siempre). Solo se admite hoy o mañana; cualquier
--     otro da DIA_INVALIDO. Para MAÑANA no hay HORA_PASADA (valen todas las horas
--     del horario), y los lugares (4 por hora) y "un anuncio por local y hora" se
--     cuentan CON EL DIA ELEGIDO: llenar las 15:00 de mañana no toca las de hoy. El
--     costo es el mismo. La misma p_clave sigue devolviendo la campaña original sin
--     cobrar, aunque cambie p_dia.
--   · publicidad_estado suma tres claves AL FINAL (las de antes no cambian):
--       manana                  el dia de mañana (date, La Paz)
--       horas_llenas_manana     horas de mañana sin lugar (como horas_llenas)
--       horas_del_local_manana  horas de mañana que el local ya contrato
--   · publicidad_avisos_cron mira tambien las campañas de mañana, para avisar
--     "empieza pronto" 15 minutos antes de su primera hora aunque esa hora sea la
--     de las 00:00 (con el horario de hoy, 7 a 22, ese aviso ya salia el mismo dia
--     de la campaña; esto cubre un horario que abra a las 0). El aviso de "Anuncio
--     programado" dice "empieza mañana a las HH:00" cuando es de mañana.
--
-- Lo que ya se portaba bien con una campaña de mañana (y las pruebas lo cubren)
--   · publicidad_en_circulacion y registrar_vistas filtran por dia = hoy: la de
--     mañana no circula hoy, y mañana circula en su hora.
--   · publicidad_cierre_diario solo cierra dia < hoy: no calcula resultados ni
--     avisa "resultados" de una campaña de mañana.
--   · publicidad_momento da 'espera' (nunca 'fin'), asi que el estado visible es
--     'esperando', se puede pausar y reanudar, y aparece en `campanas` del estado.
--   · Mis finanzas cuenta una campaña en el dia de la campaña (inversion y
--     pedidos del dia): la de mañana entra en las cifras mañana, no hoy.
--
-- Como el cliente llama por nombre de parametro (PostgREST), una funcion con dos
-- firmas daria llamadas ambiguas: se borran las firmas anteriores de
-- publicidad_programar (14 parametros) y de publicidad_programar_en (15) y se
-- crean las nuevas. publicidad_programar_en lleva p_dia DESPUES de p_ahora y con
-- valor por defecto, asi las llamadas de antes (15 argumentos) siguen sirviendo.
--
-- Errores nuevos: DIA_INVALIDO (el dia no es hoy ni mañana; 22023). Los de antes
-- no cambian: HORA_PASADA solo aplica al programar para hoy.
--
-- Requiere 20261203130500, 20261203130600 y 20261213120000 aplicadas antes. Se
-- puede aplicar dos veces. Termina con pruebas dentro de la misma transaccion: si
-- algo no da lo esperado, no se aplica nada.
--
-- FALTA APLICAR: se aplica a mano en el SQL Editor de Supabase.
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- 1 · Programar para hoy o para mañana
-- ----------------------------------------------------------------------------
-- Las firmas anteriores se borran (ver arriba). Los permisos de la nueva se
-- dan en la seccion 4.
drop function if exists public.publicidad_programar(
  uuid, text, text, text, text, text, text, text, text, uuid, text, smallint[],
  integer, uuid);
drop function if exists public.publicidad_programar_en(
  uuid, text, text, text, text, text, text, text, text, uuid, text, smallint[],
  integer, uuid, timestamptz);

-- Es publicidad_programar_en de 20261203130500 con p_dia. Devuelve
-- {campana, saldo, repetida}. Errores: NO_AUTENTICADO, LOCAL_AJENO, DIA_INVALIDO,
-- NOMBRE_INVALIDO, ANUNCIADO_INVALIDO, CONTENIDO_NO_PERMITIDO, MEDIO_INVALIDO,
-- MEDIO_AJENO, CATEGORIA_INVALIDA, DESTINO_INVALIDO, PRODUCTO_AJENO,
-- PRODUCTO_NO_DISPONIBLE, ENLACE_INVALIDO, SIN_HORAS, HORAS_INVALIDAS,
-- HORAS_REPETIDAS, FUERA_DE_HORARIO, HORA_PASADA (solo para hoy), COSTO_CAMBIO,
-- SALDO_INSUFICIENTE, HORA_YA_CONTRATADA, HORA_LLENA:<hora>.
create or replace function public.publicidad_programar_en(
  p_local          uuid,
  p_nombre         text,
  p_medio_path     text,
  p_medio_tipo     text,
  p_medio_nombre   text,
  p_anunciado      text,
  p_categoria      text,
  p_subcategoria   text,
  p_destino        text,
  p_product_id     uuid,
  p_enlace         text,
  p_horas          smallint[],
  p_costo_esperado integer,
  p_clave          uuid,
  p_ahora          timestamptz,
  p_dia            date default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid          uuid := auth.uid();
  v_cfg          public.publicidad_config%rowtype;
  v_hoy          date := public.publicidad_hoy(p_ahora);
  -- El dia de la campaña: hoy si no se dice nada.
  v_dia          date := coalesce(p_dia, public.publicidad_hoy(p_ahora));
  v_hora_actual  integer := public.publicidad_hora(p_ahora);
  v_nombre       text := btrim(coalesce(p_nombre, ''));
  v_anunciado    text := btrim(coalesce(p_anunciado, ''));
  v_medio_nombre text := btrim(coalesce(p_medio_nombre, ''));
  v_enlace       text := btrim(coalesce(p_enlace, ''));
  v_formato      text := 'directa';
  v_horas        smallint[];
  v_producto     uuid;
  v_costo        integer;
  v_saldo        integer;
  v_h            smallint;
  v_usados       smallint;
  v_previa       public.publicidad_campanas%rowtype;
  v_campana      public.publicidad_campanas%rowtype;
begin
  perform public.publicidad_exigir_dueno(p_local);

  -- El saldo del local queda bloqueado desde aqui: todo lo que sigue (la clave,
  -- el cobro) es de una persona a la vez por local.
  v_saldo := public.publicidad_asegurar_local(p_local, p_ahora);

  -- La misma clave: es el mismo intento. No se cobra otra vez (aunque el dia que
  -- llegue ahora ya no sea valido: se devuelve lo de siempre).
  if p_clave is not null then
    select * into v_previa
      from public.publicidad_campanas c
     where c.local_id = p_local and c.clave = p_clave;
    if found then
      return jsonb_build_object(
        'campana', public.publicidad_campana_json(v_previa, p_ahora),
        'saldo', v_saldo,
        'repetida', true);
    end if;
  end if;

  -- Solo hoy o mañana (el dia de La Paz).
  if v_dia not in (v_hoy, v_hoy + 1) then
    raise exception 'DIA_INVALIDO' using errcode = '22023';
  end if;

  select * into v_cfg from public.publicidad_config;

  -- Textos.
  if length(v_nombre) not between 1 and 60 then
    raise exception 'NOMBRE_INVALIDO' using errcode = '22023';
  end if;
  if length(v_anunciado) not between 1 and 80 then
    raise exception 'ANUNCIADO_INVALIDO' using errcode = '22023';
  end if;
  if public.termino_ofensivo(concat_ws(' ', v_nombre, v_anunciado)) is not null then
    raise exception 'CONTENIDO_NO_PERMITIDO' using errcode = '22023';
  end if;

  -- El medio: foto o video, en la carpeta de quien programa y subido de verdad.
  if p_medio_tipo is null or p_medio_tipo not in ('foto', 'video')
     or length(v_medio_nombre) not between 1 and 100 then
    raise exception 'MEDIO_INVALIDO' using errcode = '22023';
  end if;
  if p_medio_path is null
     or length(p_medio_path) > 200
     or left(p_medio_path, length(v_uid::text) + 1) <> v_uid::text || '/'
     or not exists (select 1 from storage.objects o
                     where o.bucket_id = 'anuncios' and o.name = p_medio_path) then
    raise exception 'MEDIO_AJENO' using errcode = '22023';
  end if;

  -- Lo anunciado, clasificado con la taxonomia de Publicidad.
  if not exists (select 1 from public.publicidad_subcategorias s
                  where s.categoria_id = p_categoria and s.nombre = p_subcategoria) then
    raise exception 'CATEGORIA_INVALIDA' using errcode = '22023';
  end if;

  if not exists (select 1 from public.publicidad_formatos f
                  where f.id = v_formato and f.activo) then
    raise exception 'FORMATO_INVALIDO' using errcode = '22023';
  end if;

  -- A donde lleva.
  if p_destino is null or p_destino not in ('local', 'producto', 'enlace') then
    raise exception 'DESTINO_INVALIDO' using errcode = '22023';
  end if;
  if p_destino = 'producto' then
    select p.id into v_producto
      from public.products p where p.id = p_product_id and p.store_id = p_local;
    if v_producto is null then
      raise exception 'PRODUCTO_AJENO' using errcode = '22023';
    end if;
    if not exists (select 1 from public.products p
                    where p.id = v_producto and p.is_available) then
      raise exception 'PRODUCTO_NO_DISPONIBLE' using errcode = '22023';
    end if;
  elsif p_destino = 'enlace' then
    -- Solo https, con dominio y sin espacios (lo mismo que enlaceValido).
    if length(v_enlace) > 300
       or v_enlace !~* '^https://[^[:space:]/?#:@.]+(\.[^[:space:]/?#:@.]+)+(:[0-9]{1,5})?([/?#][^[:space:]]*)?$' then
      raise exception 'ENLACE_INVALIDO' using errcode = '22023';
    end if;
  end if;

  -- Las horas: dentro del horario; si son de hoy, posteriores a la actual. Las
  -- de mañana valen todas.
  if p_horas is null or cardinality(p_horas) = 0 then
    raise exception 'SIN_HORAS' using errcode = '22023';
  end if;
  if exists (select 1 from unnest(p_horas) h where h is null) then
    raise exception 'HORAS_INVALIDAS' using errcode = '22023';
  end if;
  select array_agg(distinct h order by h) into v_horas from unnest(p_horas) h;
  if cardinality(v_horas) <> cardinality(p_horas) then
    raise exception 'HORAS_REPETIDAS' using errcode = '22023';
  end if;
  if exists (select 1 from unnest(v_horas) h
              where h < v_cfg.hora_apertura or h >= v_cfg.hora_cierre) then
    raise exception 'FUERA_DE_HORARIO' using errcode = '22023';
  end if;
  if v_dia = v_hoy
     and exists (select 1 from unnest(v_horas) h where h <= v_hora_actual) then
    raise exception 'HORA_PASADA' using errcode = '22023';
  end if;

  -- El costo lo calcula el servidor; la app dice cuanto esperaba pagar. Es el
  -- mismo para hoy y para mañana.
  v_costo := public.publicidad_costo(cardinality(v_horas), v_formato);
  if p_costo_esperado is distinct from v_costo then
    raise exception 'COSTO_CAMBIO' using errcode = '22023';
  end if;
  if v_saldo < v_costo then
    raise exception 'SALDO_INSUFICIENTE' using errcode = '22023';
  end if;

  -- Un anuncio por local, dia y hora (el indice unico de franjas es la red de
  -- seguridad; el saldo bloqueado ya hace cola a este local).
  if exists (select 1 from public.publicidad_franjas f
              where f.local_id = p_local and f.dia = v_dia and f.hora = any(v_horas)) then
    raise exception 'HORA_YA_CONTRATADA' using errcode = '22023';
  end if;

  -- Los lugares de cada hora DE ESE DIA, en orden ascendente (asi dos locales
  -- que piden horas distintas nunca se bloquean entre si). Si una hora esta
  -- llena, el error deshace las que ya se tomaron.
  foreach v_h in array v_horas loop
    insert into public.publicidad_ocupacion as o (dia, hora, usados)
    values (v_dia, v_h, 1)
    on conflict (dia, hora) do update
      set usados = o.usados + 1
      where o.usados < v_cfg.lugares_por_hora
    returning o.usados into v_usados;
    if v_usados is null then
      raise exception 'HORA_LLENA:%', v_h using errcode = '22023';
    end if;
  end loop;

  insert into public.publicidad_campanas
    (local_id, dia, nombre, medio_path, medio_tipo, medio_nombre, anunciado,
     categoria, subcategoria, destino, product_id, enlace, formato, costo,
     ultimo_aviso, clave, creada_en)
  values
    (p_local, v_dia, v_nombre, p_medio_path, p_medio_tipo, v_medio_nombre,
     v_anunciado, p_categoria, p_subcategoria, p_destino,
     case when p_destino = 'producto' then v_producto end,
     case when p_destino = 'enlace' then v_enlace end,
     v_formato, v_costo,
     public.publicidad_momento(v_dia, v_horas, false, p_ahora), p_clave, p_ahora)
  returning * into v_campana;

  insert into public.publicidad_franjas (campana_id, local_id, dia, hora)
  select v_campana.id, p_local, v_dia, h from unnest(v_horas) h;

  v_saldo := v_saldo - v_costo;
  update public.publicidad_saldos
     set saldo = v_saldo, actualizado_en = p_ahora
   where local_id = p_local;
  insert into public.publicidad_movimientos
    (local_id, tipo, cantidad, saldo_despues, concepto, campana_id, creado_en)
  values (p_local, 'campana', -v_costo, v_saldo,
          'Campaña «' || v_nombre || '»', v_campana.id, p_ahora);

  -- Un solo aviso por campaña (clave anuncio:<id>): los siguientes lo reemplazan.
  perform public.avisar_con_clave(
    v_uid, 'anuncio:' || v_campana.id, 'anuncio_proximo', 'Anuncio programado',
    '«' || v_nombre || '» empieza ' || case when v_dia = v_hoy then 'hoy' else 'mañana' end
      || ' a las ' || lpad(v_horas[1]::text, 2, '0') || ':00.',
    null, v_campana.id);

  return jsonb_build_object(
    'campana', public.publicidad_campana_json(v_campana, p_ahora),
    'saldo', v_saldo,
    'repetida', false);
end;
$$;

-- La que llama la app. p_dia va al final y es opcional: sin el, es hoy.
create or replace function public.publicidad_programar(
  p_local          uuid,
  p_nombre         text,
  p_medio_path     text,
  p_medio_tipo     text,
  p_medio_nombre   text,
  p_anunciado      text,
  p_categoria      text,
  p_subcategoria   text,
  p_destino        text,
  p_product_id     uuid,
  p_enlace         text,
  p_horas          smallint[],
  p_costo_esperado integer,
  p_clave          uuid,
  p_dia            date default null
)
returns jsonb
language sql
security definer
set search_path = public
as $$
  select public.publicidad_programar_en(
    p_local, p_nombre, p_medio_path, p_medio_tipo, p_medio_nombre, p_anunciado,
    p_categoria, p_subcategoria, p_destino, p_product_id, p_enlace, p_horas,
    p_costo_esperado, p_clave, now(), p_dia);
$$;

-- ----------------------------------------------------------------------------
-- 2 · publicidad_estado: las claves de mañana (las de antes, iguales)
-- ----------------------------------------------------------------------------
-- Es publicidad_estado_en de 20261213120000 con tres claves mas al final:
--   manana                  el dia de mañana (date).
--   horas_llenas_manana     horas de mañana sin lugar (como horas_llenas).
--   horas_del_local_manana  horas de mañana que el local ya contrato.
create or replace function public.publicidad_estado_en(p_local uuid, p_ahora timestamptz)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_hoy        date := public.publicidad_hoy(p_ahora);
  v_manana     date := public.publicidad_hoy(p_ahora) + 1;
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
    'regalo_saldo_maximo', v_c.regalo_saldo_maximo,
    'manana', v_manana,
    'horas_llenas_manana', coalesce((
      select jsonb_agg(o.hora order by o.hora)
        from public.publicidad_ocupacion o
       where o.dia = v_manana and o.usados >= v_c.lugares_por_hora), '[]'::jsonb),
    'horas_del_local_manana', coalesce((
      select jsonb_agg(f.hora order by f.hora)
        from public.publicidad_franjas f
       where f.local_id = p_local and f.dia = v_manana), '[]'::jsonb)
  );
end;
$$;

-- ----------------------------------------------------------------------------
-- 3 · Avisos: tambien las campañas de mañana
-- ----------------------------------------------------------------------------
-- Es publicidad_avisos_cron de 20261203130600 con una sola diferencia: mira los
-- dias entre ayer y MAÑANA (antes, entre ayer y hoy). Una campaña de mañana esta
-- 'esperando' y no avisa nada hasta que falten 15 minutos para su primera hora;
-- si el horario abre a las 00:00, ese momento cae el dia anterior.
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
     where c.dia between v_hoy - 1 and v_hoy + 1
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

-- ----------------------------------------------------------------------------
-- 4 · Permisos
-- ----------------------------------------------------------------------------
-- Igual que en las migraciones de Publicidad: se cierra lo que todavia tiene los
-- permisos de fabrica (las funciones nuevas) y se abre solo lo que llama la app.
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

grant execute on function public.publicidad_programar(
  uuid, text, text, text, text, text, text, text, text, uuid, text, smallint[],
  integer, uuid, date) to authenticated;

-- ----------------------------------------------------------------------------
-- 5 · Pruebas: si algo no da lo esperado, no se aplica nada
-- ----------------------------------------------------------------------------
-- INICIO PRUEBAS (Backend/tests/pruebas_publicidad_manana.sql las repite)
-- El reloj de las pruebas es el lunes 9 de junio de 2031: a las 22:40 de La Paz
-- para "ya no quedan horas" y a las 10:00 para lo de hoy. Mañana es el martes 10.
-- Es una fecha lejana a proposito: asi no se cruza con campañas reales que ya
-- esten en la base. Se usan las versiones internas con reloj
-- (`..._en(..., p_ahora)`).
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

-- Programa como ese dueño (un anuncio de brownies que lleva al local), con el
-- reloj y el dia dados. Por defecto: lunes 9, 22:40, sin dia (hoy).
create or replace function pg_temp.man_programar(
  p_dueno uuid,
  p_local uuid,
  p_horas smallint[],
  p_ahora timestamptz default '2031-06-09 22:40-04',
  p_dia   date default null,
  p_clave uuid default null,
  p_costo integer default null
)
returns jsonb language plpgsql as $$
declare
  v_medio text := pg_temp.medio(p_dueno);
begin
  perform pg_temp.como_interno(p_dueno);
  return public.publicidad_programar_en(
    p_local, 'Brownies', v_medio, 'foto', 'brownies.jpg', 'brownies', 'postres',
    'Repostería', 'local', null, null, p_horas,
    coalesce(p_costo, public.publicidad_costo(cardinality(p_horas))), p_clave,
    p_ahora, p_dia);
end;
$$;

-- El aviso de una campaña (uno solo por clave anuncio:<id>).
create or replace function pg_temp.man_aviso(p_campana uuid)
returns table (tipo text, titulo text, cuerpo text) language plpgsql as $$
begin
  perform pg_temp.como_admin();
  return query
    select n.type::text, n.title, n.body
      from public.notifications n where n.clave = 'anuncio:' || p_campana;
end;
$$;

do $$
declare
  v_t22   constant timestamptz := '2031-06-09 22:40-04';
  v_t10   constant timestamptz := '2031-06-09 10:00-04';
  v_manana constant date := '2031-06-10';
  v_d1 uuid; v_d2 uuid; v_d3 uuid; v_d4 uuid; v_d5 uuid; v_d6 uuid; v_d7 uuid;
  v_l1 uuid; v_l2 uuid; v_l3 uuid; v_l4 uuid; v_l5 uuid; v_l6 uuid; v_l7 uuid;
  v_json  jsonb;
  v_res   jsonb;
  v_c1    uuid;
  v_c7    uuid;
  v_c0    uuid;
  v_ch    uuid;
  v_clave uuid := gen_random_uuid();
  v_n     integer;
  v_hr    integer;
  v_av    record;
  v_medio text;
begin
  begin
    v_d1 := pg_temp.nuevo('Dueno Uno');
    v_d2 := pg_temp.nuevo('Dueno Dos');
    v_d3 := pg_temp.nuevo('Dueno Tres');
    v_d4 := pg_temp.nuevo('Dueno Cuatro');
    v_d5 := pg_temp.nuevo('Dueno Cinco');
    v_d6 := pg_temp.nuevo('Dueno Seis');
    v_d7 := pg_temp.nuevo('Dueno Siete');
    v_l1 := pg_temp.nuevo_local(v_d1, 'Local Uno');
    v_l2 := pg_temp.nuevo_local(v_d2, 'Local Dos');
    v_l3 := pg_temp.nuevo_local(v_d3, 'Local Tres');
    v_l4 := pg_temp.nuevo_local(v_d4, 'Local Cuatro');
    v_l5 := pg_temp.nuevo_local(v_d5, 'Local Cinco');
    v_l6 := pg_temp.nuevo_local(v_d6, 'Local Seis');
    v_l7 := pg_temp.nuevo_local(v_d7, 'Local Siete');

    -- Partimos del horario y la bienvenida de siempre.
    perform pg_temp.como_admin();
    update public.publicidad_config
       set hora_apertura = 7, hora_cierre = 22, lugares_por_hora = 4,
           creditos_bienvenida = 150;

    -- --- El estado trae las claves de mañana ---------------------------------
    raise notice '--- Estado a las 22:40';
    perform pg_temp.como_interno(v_d1);
    v_json := public.publicidad_estado_en(v_l1, v_t22);
    perform pg_temp.afirmar(
      v_json ? 'ahora' and v_json ? 'hoy' and v_json ? 'saldo'
      and v_json ? 'horas_llenas' and v_json ? 'horas_del_local'
      and v_json ? 'inventario' and v_json ? 'campanas' and v_json ? 'movimientos'
      and v_json ? 'puede_pedir_creditos' and v_json ? 'proximo_pedido'
      and v_json ? 'regalo_creditos' and v_json ? 'regalo_saldo_maximo'
      and v_json ->> 'hoy' = '2031-06-09' and (v_json ->> 'saldo')::integer = 150,
      'El estado conserva sus 12 claves de antes');
    perform pg_temp.afirmar(
      (select count(*) from jsonb_object_keys(v_json)) = 15
      and v_json ->> 'manana' = '2031-06-10'
      and v_json -> 'horas_llenas_manana' = '[]'::jsonb
      and v_json -> 'horas_del_local_manana' = '[]'::jsonb,
      'Y suma manana, horas_llenas_manana y horas_del_local_manana (15 claves en total)');

    -- --- Hoy a las 22:40 no hay horas; mañana si ---------------------------------
    raise notice '--- Programar a las 22:40';
    perform pg_temp.como_admin();
    perform pg_temp.espera(format(
      'select pg_temp.man_programar(%L, %L, array[8]::smallint[])', v_d1, v_l1),
      'HORA_PASADA', 'Sin dia (hoy) a las 22:40 la hora 8 ya paso');
    perform pg_temp.espera(format(
      'select pg_temp.man_programar(%L, %L, array[21]::smallint[])', v_d1, v_l1),
      'HORA_PASADA', 'Ni la 21: de noche no queda ninguna hora de hoy');
    perform pg_temp.espera(format(
      'select pg_temp.man_programar(%L, %L, array[8]::smallint[], %L, ''2031-06-09'')',
      v_d1, v_l1, v_t22),
      'HORA_PASADA', 'Pedir "hoy" expresamente es lo mismo que no decir el dia');
    perform pg_temp.espera(format(
      'select pg_temp.man_programar(%L, %L, array[8]::smallint[], %L, ''2031-06-11'')',
      v_d1, v_l1, v_t22),
      'DIA_INVALIDO', 'Pasado mañana no se puede programar');
    perform pg_temp.espera(format(
      'select pg_temp.man_programar(%L, %L, array[8]::smallint[], %L, ''2031-06-08'')',
      v_d1, v_l1, v_t22),
      'DIA_INVALIDO', 'Ayer tampoco');
    perform pg_temp.espera(format(
      'select pg_temp.man_programar(%L, %L, array[22]::smallint[], %L, ''2031-06-10'')',
      v_d1, v_l1, v_t22),
      'FUERA_DE_HORARIO', 'Mañana tambien se respeta el horario: a las 22 ya no se anuncia');
    perform pg_temp.espera(format(
      'select pg_temp.man_programar(%L, %L, array[6]::smallint[], %L, ''2031-06-10'')',
      v_d1, v_l1, v_t22),
      'FUERA_DE_HORARIO', 'Ni antes de abrir (6)');
    perform pg_temp.espera(format(
      'select pg_temp.man_programar(%L, %L, array[8]::smallint[], %L, ''2031-06-10'', null, 6)',
      v_d1, v_l1, v_t22),
      'COSTO_CAMBIO', 'El costo de mañana es el de siempre (si cambio, no se programa)');
    perform pg_temp.afirmar(
      coalesce((select saldo from public.publicidad_saldos where local_id = v_l1), 150) = 150
      and not exists (select 1 from public.publicidad_campanas where local_id = v_l1)
      and not exists (select 1 from public.publicidad_ocupacion
                       where dia in ('2031-06-09', '2031-06-10')),
      'Nada de eso cobro, dejo campaña ni reservo lugares');

    v_res := pg_temp.man_programar(v_d1, v_l1, array[8]::smallint[], v_t22,
                                   v_manana, v_clave);
    v_c1 := (v_res -> 'campana' ->> 'id')::uuid;
    perform pg_temp.afirmar(
      (v_res ->> 'saldo')::integer = 143
      and (v_res -> 'campana' ->> 'costo')::integer = 7
      and v_res -> 'campana' ->> 'dia' = '2031-06-10'
      and v_res -> 'campana' ->> 'estado' = 'esperando'
      and v_res -> 'campana' -> 'franjas' = '[8]'::jsonb
      and not (v_res ->> 'repetida')::boolean,
      'Mañana a las 8: se cobran 7 creditos, queda esperando y su dia es el de mañana');
    perform pg_temp.afirmar(
      (select usados from public.publicidad_ocupacion
        where dia = '2031-06-10' and hora = 8) = 1
      and not exists (select 1 from public.publicidad_ocupacion where dia = '2031-06-09')
      and (select dia from public.publicidad_franjas where campana_id = v_c1) = '2031-06-10'
      and (select ultimo_aviso from public.publicidad_campanas where id = v_c1) = 'espera'
      and (select cantidad from public.publicidad_movimientos
            where local_id = v_l1 and tipo = 'campana') = -7
      and (select saldo from public.publicidad_saldos where local_id = v_l1)
        = (select sum(cantidad) from public.publicidad_movimientos where local_id = v_l1),
      'El lugar es de mañana (no de hoy) y el saldo sigue siendo la suma de los movimientos');
    select * into v_av from pg_temp.man_aviso(v_c1);
    perform pg_temp.afirmar(
      v_av.tipo = 'anuncio_proximo' and v_av.titulo = 'Anuncio programado'
      and v_av.cuerpo like '%empieza mañana a las 08:00%',
      'El aviso dice "empieza mañana a las 08:00"');
    -- La hora de apertura (7) tambien vale mañana.
    v_res := pg_temp.man_programar(v_d7, v_l7, array[7]::smallint[], v_t22, v_manana);
    v_c7 := (v_res -> 'campana' ->> 'id')::uuid;
    perform pg_temp.afirmar(
      v_res -> 'campana' ->> 'estado' = 'esperando',
      'Mañana vale desde la hora de apertura (7)');

    -- --- Estado y lista de campañas ---------------------------------------------
    raise notice '--- Estado con una campaña de mañana';
    perform pg_temp.como_interno(v_d1);
    v_json := public.publicidad_estado_en(v_l1, v_t22);
    perform pg_temp.afirmar(
      v_json -> 'horas_del_local_manana' = '[8]'::jsonb
      and v_json -> 'horas_del_local' = '[]'::jsonb
      and v_json -> 'horas_llenas_manana' = '[]'::jsonb
      and jsonb_array_length(v_json -> 'campanas') = 1
      and v_json -> 'campanas' -> 0 ->> 'id' = v_c1::text
      and v_json -> 'campanas' -> 0 ->> 'dia' = '2031-06-10'
      and v_json -> 'campanas' -> 0 ->> 'estado' = 'esperando',
      'La campaña de mañana sale en horas_del_local_manana y en la lista, como esperando');

    -- --- La misma clave ----------------------------------------------------------
    raise notice '--- Clave de la campaña';
    v_res := pg_temp.man_programar(v_d1, v_l1, array[8]::smallint[], v_t22,
                                   v_manana, v_clave);
    perform pg_temp.afirmar(
      (v_res ->> 'repetida')::boolean and (v_res -> 'campana' ->> 'id')::uuid = v_c1
      and (v_res ->> 'saldo')::integer = 143
      and (select count(*) from public.publicidad_movimientos
            where local_id = v_l1 and tipo = 'campana') = 1
      and (select count(*) from public.publicidad_campanas where local_id = v_l1) = 1,
      'La misma clave devuelve la campaña de mañana sin cobrar otra vez');
    v_res := pg_temp.man_programar(v_d1, v_l1, array[9]::smallint[], v_t22,
                                   '2031-06-11', v_clave);
    perform pg_temp.afirmar(
      (v_res ->> 'repetida')::boolean and (v_res -> 'campana' ->> 'id')::uuid = v_c1
      and (select count(*) from public.publicidad_movimientos
            where local_id = v_l1 and tipo = 'campana') = 1,
      'Aunque el reintento traiga otro dia (incluso uno invalido), es la misma campaña');
    v_res := pg_temp.man_programar(v_d1, v_l1, array[8]::smallint[], v_t22,
                                   null, v_clave);
    perform pg_temp.afirmar(
      (v_res ->> 'repetida')::boolean and (v_res -> 'campana' ->> 'id')::uuid = v_c1
      and (v_res ->> 'saldo')::integer = 143,
      'Ni sin dia (que seria hoy, con la hora pasada): devuelve la de siempre');

    -- --- Un anuncio por local, dia y hora --------------------------------------
    raise notice '--- Un local, una hora';
    perform pg_temp.como_admin();
    perform pg_temp.espera(format(
      'select pg_temp.man_programar(%L, %L, array[8]::smallint[], %L, ''2031-06-10'')',
      v_d1, v_l1, v_t22),
      'HORA_YA_CONTRATADA', 'El mismo local en la misma hora de mañana da error');
    perform pg_temp.espera(format(
      'select pg_temp.man_programar(%L, %L, array[9, 8]::smallint[], %L, ''2031-06-10'')',
      v_d1, v_l1, v_t22),
      'HORA_YA_CONTRATADA', 'Aunque la otra hora este libre');
    perform pg_temp.afirmar(
      not exists (select 1 from public.publicidad_ocupacion
                   where dia = '2031-06-10' and hora = 9)
      and (select saldo from public.publicidad_saldos where local_id = v_l1) = 143,
      'Y no deja la 9 reservada ni cobra');

    -- --- Los lugares de mañana no son los de hoy --------------------------------
    raise notice '--- Lugares por hora';
    perform pg_temp.man_programar(v_d2, v_l2, array[15]::smallint[], v_t22, v_manana);
    perform pg_temp.man_programar(v_d3, v_l3, array[15]::smallint[], v_t22, v_manana);
    perform pg_temp.man_programar(v_d4, v_l4, array[15]::smallint[], v_t22, v_manana);
    perform pg_temp.man_programar(v_d5, v_l5, array[15]::smallint[], v_t22, v_manana);
    perform pg_temp.afirmar(
      (select usados from public.publicidad_ocupacion
        where dia = '2031-06-10' and hora = 15) = 4
      and not exists (select 1 from public.publicidad_ocupacion where dia = '2031-06-09'),
      'Cuatro locales llenan las 15:00 de mañana y hoy no se toca');
    perform pg_temp.como_admin();
    perform pg_temp.espera(format(
      'select pg_temp.man_programar(%L, %L, array[15]::smallint[], %L, ''2031-06-10'')',
      v_d6, v_l6, v_t22),
      'HORA_LLENA:15', 'El quinto local en las 15:00 de mañana recibe HORA_LLENA');
    perform pg_temp.espera(format(
      'select pg_temp.man_programar(%L, %L, array[14, 15]::smallint[], %L, ''2031-06-10'')',
      v_d6, v_l6, v_t22),
      'HORA_LLENA:15', 'Todo o nada: pidiendo 14 y 15 tampoco se queda con la 14');
    perform pg_temp.afirmar(
      not exists (select 1 from public.publicidad_ocupacion
                   where dia = '2031-06-10' and hora = 14)
      and not exists (select 1 from public.publicidad_campanas where local_id = v_l6)
      and coalesce((select saldo from public.publicidad_saldos where local_id = v_l6), 150) = 150,
      'El que no entro no cobro, no reservo y no dejo campaña');
    -- A las 10 de hoy las 15:00 de hoy estan libres, para el local que no entro
    -- y tambien para uno que ya tiene las 15:00 de mañana.
    perform pg_temp.man_programar(v_d6, v_l6, array[15]::smallint[], v_t10);
    perform pg_temp.man_programar(v_d2, v_l2, array[15]::smallint[], v_t10);
    perform pg_temp.afirmar(
      (select usados from public.publicidad_ocupacion
        where dia = '2031-06-09' and hora = 15) = 2
      and (select usados from public.publicidad_ocupacion
            where dia = '2031-06-10' and hora = 15) = 4,
      'Las 15:00 de hoy tienen 2 lugares y las de mañana siguen en 4');
    perform pg_temp.como_interno(v_d6);
    v_json := public.publicidad_estado_en(v_l6, v_t10);
    perform pg_temp.afirmar(
      v_json -> 'horas_llenas' = '[]'::jsonb
      and v_json -> 'horas_llenas_manana' = '[15]'::jsonb
      and v_json -> 'horas_del_local' = '[15]'::jsonb
      and v_json -> 'horas_del_local_manana' = '[]'::jsonb
      and v_json ->> 'manana' = '2031-06-10',
      'El estado separa hoy y mañana: las 15 de mañana llenas, las de hoy no');
    perform pg_temp.como_interno(v_d2);
    v_json := public.publicidad_estado_en(v_l2, v_t10);
    perform pg_temp.afirmar(
      v_json -> 'horas_del_local' = '[15]'::jsonb
      and v_json -> 'horas_del_local_manana' = '[15]'::jsonb
      and jsonb_array_length(v_json -> 'campanas') = 2,
      'Un local puede tener la misma hora hoy y mañana (son dos campañas)');
    v_ch := (pg_temp.man_programar(v_d1, v_l1, array[12]::smallint[], v_t10)
             -> 'campana' ->> 'id')::uuid;

    -- --- Circulacion: la de mañana no sale hoy --------------------------------
    raise notice '--- Circulacion';
    perform pg_temp.como_interno(v_d3);
    v_json := public.publicidad_en_circulacion_en(array['directa'], '2031-06-09 08:10-04');
    perform pg_temp.afirmar(
      not exists (select 1 from jsonb_array_elements(v_json) e where e ->> 'id' = v_c1::text),
      'A las 8 de hoy no circula la campaña de mañana');
    v_json := public.publicidad_en_circulacion_en(array['directa'], '2031-06-09 15:10-04');
    perform pg_temp.afirmar(
      jsonb_array_length(v_json) = 2
      and not exists (select 1 from jsonb_array_elements(v_json) e
                       where e ->> 'id' in (select id::text from public.publicidad_campanas
                                             where dia = '2031-06-10')),
      'A las 15 de hoy circulan solo las 2 de hoy, no las 4 de mañana');
    v_json := public.publicidad_en_circulacion_en(array['directa'], '2031-06-09 12:10-04');
    perform pg_temp.afirmar(
      jsonb_array_length(v_json) = 1 and v_json -> 0 ->> 'id' = v_ch::text,
      'A las 12 de hoy circula la de hoy');
    perform pg_temp.como_interno(v_d3);
    v_n := public.publicidad_registrar_vistas_en(
      jsonb_build_array(jsonb_build_object('campana', v_c1, 'hora', 8, 'toco', false)),
      '2031-06-09 08:10-04');
    perform pg_temp.afirmar(v_n = 0, 'Hoy no se cuentan vistas de la campaña de mañana');
    -- Pausar y reanudar la de mañana.
    perform pg_temp.como_interno(v_d1);
    v_json := public.publicidad_pausar_en(v_c1, true, v_t22);
    perform pg_temp.afirmar(
      (v_json ->> 'pausada')::boolean and v_json ->> 'estado' = 'pausada'
      and (select saldo from public.publicidad_saldos where local_id = v_l1) = 143 - 7
      and (select usados from public.publicidad_ocupacion
            where dia = '2031-06-10' and hora = 8) = 1,
      'Se puede pausar la campaña de mañana; no devuelve creditos ni libera el lugar');
    perform pg_temp.como_interno(v_d3);
    v_json := public.publicidad_en_circulacion_en(array['directa'], '2031-06-10 08:10-04');
    perform pg_temp.afirmar(
      not exists (select 1 from jsonb_array_elements(v_json) e where e ->> 'id' = v_c1::text),
      'Pausada, no circula mañana a su hora');
    perform pg_temp.como_interno(v_d1);
    v_json := public.publicidad_pausar_en(v_c1, false, v_t22);
    perform pg_temp.afirmar(
      not (v_json ->> 'pausada')::boolean and v_json ->> 'estado' = 'esperando',
      'Reanudarla la deja esperando');
    perform pg_temp.como(v_d2);
    perform pg_temp.espera(format('select public.publicidad_pausar(%L, true)', v_c1),
      'CAMPANA_AJENA', 'Nadie pausa la campaña de mañana de otro local');
    -- Mañana, a su hora, si circula.
    perform pg_temp.como_interno(v_d3);
    v_json := public.publicidad_en_circulacion_en(array['directa'], '2031-06-10 08:10-04');
    perform pg_temp.afirmar(
      jsonb_array_length(v_json) = 1 and v_json -> 0 ->> 'id' = v_c1::text
      and (v_json -> 0 ->> 'hora')::integer = 8
      and (v_json -> 0 ->> 'termina_en')::timestamptz = '2031-06-10 09:00-04',
      'Al dia siguiente, a las 8, la campaña circula (y termina a las 9)');
    v_n := public.publicidad_registrar_vistas_en(
      jsonb_build_array(jsonb_build_object('campana', v_c1, 'hora', 8, 'toco', true)),
      '2031-06-10 08:10-04');
    perform pg_temp.afirmar(v_n = 1, 'Y ya cuenta vistas');
    v_json := public.publicidad_en_circulacion_en(array['directa'], '2031-06-10 15:10-04');
    perform pg_temp.afirmar(
      jsonb_array_length(v_json) = 4,
      'A las 15 de mañana circulan las 4 que contrataron esa hora');

    -- --- Avisos del cron -------------------------------------------------------
    raise notice '--- Avisos';
    perform pg_temp.como_admin();
    perform public.publicidad_avisos_cron('2031-06-09 23:00-04');
    select * into v_av from pg_temp.man_aviso(v_c1);
    perform pg_temp.afirmar(
      v_av.tipo = 'anuncio_proximo' and v_av.titulo = 'Anuncio programado'
      and (select ultimo_aviso from public.publicidad_campanas where id = v_c1) = 'espera',
      'El cron de la noche anterior no avisa nada de la campaña de mañana');
    -- Un horario que abre a las 00:00: el "pronto" de la primera hora cae la
    -- noche anterior, con la campaña todavia siendo de mañana.
    update public.publicidad_config set hora_apertura = 0;
    v_c0 := (pg_temp.man_programar(v_d4, v_l4, array[0]::smallint[], v_t22, v_manana)
             -> 'campana' ->> 'id')::uuid;
    perform pg_temp.como_admin();
    perform public.publicidad_avisos_cron('2031-06-09 23:44-04');
    perform pg_temp.afirmar(
      (select ultimo_aviso from public.publicidad_campanas where id = v_c0) = 'espera',
      'A las 23:44 la campaña de las 00:00 de mañana todavia espera');
    perform public.publicidad_avisos_cron('2031-06-09 23:45-04');
    select * into v_av from pg_temp.man_aviso(v_c0);
    perform pg_temp.afirmar(
      v_av.tipo = 'anuncio_proximo' and v_av.titulo = 'Tu anuncio empieza pronto'
      and v_av.cuerpo like '%circula a las 00:00%',
      'A las 23:45 avisa "empieza pronto" una campaña de mañana a las 00:00');
    update public.publicidad_config set hora_apertura = 7;
    -- El cierre de las 00:10 del dia de la campaña (martes 10) no la toca: solo
    -- cierra dias anteriores.
    raise notice '--- Cierre diario';
    perform public.publicidad_cierre_diario('2031-06-10 00:10-04');
    perform pg_temp.afirmar(
      not exists (select 1 from public.publicidad_resultados
                   where campana_id in (v_c1, v_c0, v_c7))
      and (select count(*) from public.publicidad_resultados r
            join public.publicidad_campanas k on k.id = r.campana_id
           where k.dia = '2031-06-09') = 3,
      'El cierre de las 00:10 del martes solo calcula las 3 de hoy (lunes), no las de mañana');
    -- El dia de la campaña, a su hora.
    perform public.publicidad_avisos_cron('2031-06-10 07:44-04');
    perform pg_temp.afirmar(
      (select ultimo_aviso from public.publicidad_campanas where id = v_c1) = 'espera'
      and (select title from public.notifications where clave = 'anuncio:' || v_c1)
        = 'Anuncio programado',
      'A 16 minutos de salir todavia no avisa');
    perform public.publicidad_avisos_cron('2031-06-10 07:45-04');
    select * into v_av from pg_temp.man_aviso(v_c1);
    perform pg_temp.afirmar(
      v_av.tipo = 'anuncio_proximo' and v_av.titulo = 'Tu anuncio empieza pronto'
      and v_av.cuerpo like '%circula a las 08:00%',
      'A 15 minutos de su primera hora (el dia de la campaña) avisa que empieza pronto');
    perform public.publicidad_avisos_cron('2031-06-10 08:00-04');
    select * into v_av from pg_temp.man_aviso(v_c1);
    perform pg_temp.afirmar(
      v_av.tipo = 'anuncio_inicio' and v_av.cuerpo like '%hasta las 09:00%',
      'A las 8 en punto avisa que esta circulando');
    perform pg_temp.como_interno(v_d1);
    v_json := public.publicidad_estado_en(v_l1, '2031-06-09 23:59-04');
    perform pg_temp.afirmar(
      (select c ->> 'estado' from jsonb_array_elements(v_json -> 'campanas') c
        where c ->> 'id' = v_c1::text) = 'esperando',
      'Hasta las 23:59 de hoy la campaña de mañana sigue esperando, no finalizada');
    v_json := public.publicidad_estado_en(v_l1, '2031-06-10 08:30-04');
    perform pg_temp.afirmar(
      (select c ->> 'estado' from jsonb_array_elements(v_json -> 'campanas') c
        where c ->> 'id' = v_c1::text) = 'circulando',
      'A las 8:30 de mañana esta circulando');
    perform pg_temp.como_admin();
    perform public.publicidad_cierre_diario('2031-06-11 00:10-04');
    perform pg_temp.afirmar(
      (select veces_mostrada from public.publicidad_resultados where campana_id = v_c1) = 1
      and (select toques from public.publicidad_resultados where campana_id = v_c1) = 1,
      'El cierre del dia siguiente si la calcula (1 vista, 1 toque)');
    perform public.publicidad_avisos_cron('2031-06-10 09:00-04');
    select * into v_av from pg_temp.man_aviso(v_c1);
    perform pg_temp.afirmar(
      v_av.tipo = 'anuncio_resultados',
      'Al terminar su dia avisa los resultados');
    perform pg_temp.como_interno(v_d1);
    perform pg_temp.espera(format(
      'select public.publicidad_pausar_en(%L, true, %L::timestamptz)',
      v_c1, '2031-06-10 23:00-04'),
      'CAMPANA_FINALIZADA', 'Terminado su dia, ya no se pausa');

    -- --- La funcion de la app y los permisos -------------------------------------
    raise notice '--- Funcion publica y permisos';
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
        where n.nspname = 'public' and p.proname = 'publicidad_programar') = 1
      and (select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
            where n.nspname = 'public' and p.proname = 'publicidad_programar_en') = 1
      and to_regprocedure(
            'public.publicidad_programar(uuid,text,text,text,text,text,text,text,text,uuid,text,smallint[],integer,uuid)')
          is null
      and to_regprocedure(
            'public.publicidad_programar_en(uuid,text,text,text,text,text,text,text,text,uuid,text,smallint[],integer,uuid,timestamptz)')
          is null,
      'Cada funcion tiene una sola firma: no quedan las anteriores (sin llamadas ambiguas)');
    perform pg_temp.afirmar(
      has_function_privilege('authenticated',
        'public.publicidad_programar(uuid,text,text,text,text,text,text,text,text,uuid,text,smallint[],integer,uuid,date)',
        'execute')
      and not has_function_privilege('anon',
        'public.publicidad_programar(uuid,text,text,text,text,text,text,text,text,uuid,text,smallint[],integer,uuid,date)',
        'execute')
      and not has_function_privilege('authenticated',
        'public.publicidad_programar_en(uuid,text,text,text,text,text,text,text,text,uuid,text,smallint[],integer,uuid,timestamptz,date)',
        'execute')
      and not has_function_privilege('anon',
        'public.publicidad_programar_en(uuid,text,text,text,text,text,text,text,text,uuid,text,smallint[],integer,uuid,timestamptz,date)',
        'execute')
      and has_function_privilege('authenticated', 'public.publicidad_estado(uuid)', 'execute')
      and not has_function_privilege('authenticated',
        'public.publicidad_estado_en(uuid,timestamptz)', 'execute')
      and not has_function_privilege('authenticated',
        'public.publicidad_avisos_cron(timestamptz)', 'execute'),
      'La app ejecuta publicidad_programar (con p_dia) y no la version con reloj');
    -- La funcion publica con el reloj de verdad: sin p_dia sigue siendo hoy (aqui,
    -- sin horas), con p_dia lejano da DIA_INVALIDO y con mañana programa.
    v_medio := pg_temp.medio(v_d4);
    -- Una hora de mañana (de verdad) que nadie haya llenado, por si la base ya
    -- tiene campañas reales.
    select h into v_hr from generate_series(7, 21) h
     where not exists (select 1 from public.publicidad_ocupacion o
                        where o.dia = (now() at time zone 'America/La_Paz')::date + 1
                          and o.hora = h)
     order by h limit 1;
    perform pg_temp.como(v_d4);
    perform pg_temp.espera(format(
      'select public.publicidad_programar(%L, ''Brownies'', %L, ''foto'', ''b.jpg'', ''brownies'', ''postres'', ''Repostería'', ''local'', null, null, array[]::smallint[], 7, null)',
      v_l4, v_medio),
      'SIN_HORAS', 'La llamada de 14 argumentos de antes sigue funcionando (p_dia es opcional)');
    perform pg_temp.espera(format(
      'select public.publicidad_programar(%L, ''Brownies'', %L, ''foto'', ''b.jpg'', ''brownies'', ''postres'', ''Repostería'', ''local'', null, null, array[8]::smallint[], 7, null, %L::date)',
      v_l4, v_medio, ((now() at time zone 'America/La_Paz')::date + 2)::text),
      'DIA_INVALIDO', 'La funcion publica rechaza pasado mañana');
    v_res := public.publicidad_programar(
      v_l4, 'Brownies', v_medio, 'foto', 'b.jpg', 'brownies', 'postres', 'Repostería',
      'local', null, null, array[v_hr]::smallint[], 7, null,
      (now() at time zone 'America/La_Paz')::date + 1);
    perform pg_temp.afirmar(
      v_res -> 'campana' ->> 'dia'
        = ((now() at time zone 'America/La_Paz')::date + 1)::text
      and v_res -> 'campana' ->> 'estado' = 'esperando',
      'La funcion publica programa para mañana (con el reloj de verdad)');
    v_json := public.publicidad_estado(v_l4);
    perform pg_temp.afirmar(
      v_json ->> 'manana' = ((now() at time zone 'America/La_Paz')::date + 1)::text
      and v_json -> 'horas_del_local_manana' = jsonb_build_array(v_hr),
      'Y publicidad_estado trae las claves de mañana');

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
  raise notice 'Programar para mañana probado: todo bien.';
end;
$$;
-- FIN PRUEBAS

notify pgrst, 'reload schema';

commit;
