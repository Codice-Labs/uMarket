-- ============================================================================
-- PRUEBAS - Publicidad: pedir creditos a MacIAs (regalo diario)
--
-- COMO EJECUTAR: python Backend/tests/correr_pruebas.py (corre todos los
-- pruebas_*.sql y despues las de concurrencia C7 y C8, que un .sql no puede
-- hacer). Todo va dentro de una transaccion que se revierte.
--
-- Esto repite, tal cual, las pruebas que lleva dentro
-- 20261213120000_publicidad_pedir_creditos (para poder volver a correrlas sobre
-- una base ya migrada) y agrega los casos de borde de abajo. Si cambias las de
-- la migracion, cambia tambien aqui. El reloj es el lunes 14 de diciembre de
-- 2026, 10:00 en La Paz, con las versiones internas `..._en(..., p_ahora)`.
-- ============================================================================

begin;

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

-- ==========================================================================
-- Casos de borde (solo aqui; la migracion lleva los de arriba)
-- ==========================================================================
do $$
declare
  v_t     constant timestamptz := '2026-12-14 10:00-04';
  v_d1    uuid;
  v_d2    uuid;
  v_l1    uuid;
  v_l2    uuid;
  v_l3    uuid;
  v_c1    uuid := gen_random_uuid();
  v_j     jsonb;
begin
  begin
    v_d1 := pg_temp.nuevo('Dueño uno');
    v_d2 := pg_temp.nuevo('Dueña dos');
    v_l1 := pg_temp.nuevo_local_de(v_d1, 'Local A');
    v_l2 := pg_temp.nuevo_local_de(v_d1, 'Local B del mismo dueño', false);
    v_l3 := pg_temp.nuevo_local_de(v_d2, 'Local C');
    perform pg_temp.como_admin();
    update public.publicidad_config
       set creditos_bienvenida = 0, regalo_creditos = 15, regalo_saldo_maximo = 30;

    -- El estado conserva sus 8 campos de antes y suma 4 opcionales (y, desde
    -- 20261214120000, 3 de mañana: 15 en total).
    perform pg_temp.como_interno(v_d1);
    v_j := public.publicidad_estado_en(v_l1, v_t);
    perform pg_temp.afirmar(
      (select count(*) from jsonb_object_keys(v_j)) = 15
      and v_j ?& array['ahora', 'hoy', 'saldo', 'horas_llenas', 'horas_del_local',
                       'inventario', 'campanas', 'movimientos',
                       'puede_pedir_creditos', 'proximo_pedido',
                       'regalo_creditos', 'regalo_saldo_maximo',
                       'manana', 'horas_llenas_manana', 'horas_del_local_manana'],
      'publicidad_estado tiene los 8 campos de siempre, 4 de regalo y 3 de mañana (15 en total)');

    -- El limite es por LOCAL, no por dueño ni por clave.
    v_j := pg_temp.pedir(v_d1, v_l1, v_c1, v_t);
    perform pg_temp.afirmar((v_j ->> 'saldo')::integer = 15, 'El local A recibe sus 15');
    v_j := pg_temp.pedir(v_d1, v_l2, v_c1, v_t);
    perform pg_temp.afirmar(
      (v_j ->> 'saldo')::integer = 15 and not (v_j ->> 'repetida')::boolean,
      'El local B del mismo dueño pide el mismo dia, aunque use la misma clave');
    v_j := pg_temp.pedir(v_d2, v_l3, null, v_t);
    perform pg_temp.afirmar((v_j ->> 'saldo')::integer = 15,
      'Un local de otro dueño tambien pide el mismo dia (sin clave)');

    -- La clave de un dia pasado repite el resultado, no regala.
    v_j := pg_temp.pedir(v_d1, v_l1, v_c1, '2026-12-25 10:00-04');
    perform pg_temp.afirmar(
      (v_j ->> 'repetida')::boolean and (v_j ->> 'saldo')::integer = 15
      and (v_j ->> 'proximo_en')::timestamptz = '2026-12-15 00:00-04',
      'La clave de un pedido anterior repite aunque ya sea otro dia');
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select count(*) from public.publicidad_regalos where local_id = v_l1) = 1,
      'Y no dejo un segundo regalo');

    -- La base misma impide dos regalos el mismo dia (aunque fallara el bloqueo).
    perform pg_temp.espera(
      format('insert into public.publicidad_regalos (local_id, dia, cantidad, saldo_despues)
              values (%L, ''2026-12-14'', 15, 30)', v_l1),
      'publicidad_regalos_dia_idx', 'El indice unico impide dos regalos el mismo dia');
    perform pg_temp.espera(
      format('insert into public.publicidad_movimientos
                (local_id, tipo, cantidad, saldo_despues, concepto)
              values (%L, ''inventado'', 5, 5, ''x'')', v_l1),
      'publicidad_movimientos_tipo_check', 'El libro solo admite los tipos conocidos');

    -- Fin de mes y de año: 31 de diciembre -> 1 de enero.
    v_j := pg_temp.pedir(v_d1, v_l2, null, '2026-12-31 23:30-04');
    perform pg_temp.afirmar(
      (v_j ->> 'proximo_en')::timestamptz = '2027-01-01 00:00-04',
      'El 31 de diciembre vuelve el 1 de enero a la medianoche de La Paz');

    -- Se acredita un saldo grande a mano: no se regala. Se gasta: se vuelve a poder.
    perform pg_temp.como_admin();
    perform public.publicidad_acreditar(v_l3, 100, 'recarga', 'Recarga de prueba');
    perform pg_temp.como_interno(v_d2);
    perform pg_temp.espera(
      format('select public.publicidad_pedir_creditos_en(%L, null, %L)',
             v_l3, '2026-12-16 10:00-04'::timestamptz),
      'SALDO_SUFICIENTE', 'Con una recarga de 100 el regalo no aplica');
    perform pg_temp.como_admin();
    perform public.publicidad_acreditar(v_l3, -100, 'ajuste', 'Gasto');
    v_j := pg_temp.pedir(v_d2, v_l3, null, '2026-12-16 10:00-04');
    perform pg_temp.afirmar((v_j ->> 'saldo')::integer = 30,
      'Gastado el saldo, el regalo vuelve (15 + 15 = 30)');

    -- El regalo es del libro de Publicidad: el cuadre vale para todos los locales.
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      not exists (
        select 1 from public.publicidad_saldos s
         where s.local_id in (v_l1, v_l2, v_l3)
           and s.saldo <> coalesce((select sum(m.cantidad) from public.publicidad_movimientos m
                                     where m.local_id = s.local_id), 0)),
      'En cada local el saldo es la suma de sus movimientos');

    -- Borrar el local se lleva sus regalos.
    delete from public.stores where id = v_l2;
    perform pg_temp.afirmar(
      not exists (select 1 from public.publicidad_regalos where local_id = v_l2),
      'Borrar un local borra sus regalos');

    -- La funcion no toca nada del casino: ni las lee ni las escribe.
    perform pg_temp.afirmar(
      not exists (
        select 1 from pg_proc p
         where p.proname in ('publicidad_pedir_creditos', 'publicidad_pedir_creditos_en')
           and p.prosrc ~* 'casino|ficha'),
      'Las funciones de pedir creditos no mencionan el casino ni las fichas');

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
  raise notice 'Casos de borde de pedir creditos probados: todo bien.';
end;
$$;

rollback;
