-- ============================================================================
-- El push de los avisos de Partners y Publicidad lleva su destino
-- ============================================================================
-- `disparar_push()` es el trigger que, cada vez que se inserta un aviso en
-- notifications, le pide a la Edge Function enviar-push que lo mande como push.
-- Hoy le pasa user_id, title, body, order_id, store_id y product_id. Los avisos
-- de Partners y Publicidad llevan ademas su propio destino (acuerdo_id y
-- campana_id) y su tipo (type): sin ellos, el push no sabria a donde llevar a
-- quien lo toca.
--
-- Esta migracion SOLO agrega esos tres datos al cuerpo del push. Todo lo demas
-- queda igual: security definer, el search_path, la lectura de
-- configuracion_push, "push no configurado: la app sigue igual" y el trigger
-- enviar_push_al_notificar (que no se toca). La Edge Function enviar-push NO se
-- cambia aqui: mientras no lea los campos nuevos, los ignora.
--
-- Requiere 20261203130100 (acuerdo_id y campana_id) aplicada antes. Termina con
-- pruebas dentro de la misma transaccion: si algo no da lo esperado, no se
-- aplica nada.
-- ============================================================================

begin;

create or replace function public.disparar_push()
returns trigger
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_config public.configuracion_push%rowtype;
begin
  select * into v_config from public.configuracion_push limit 1;
  if not found then
    return new;  -- push no configurado: la app sigue funcionando igual
  end if;

  perform net.http_post(
    url     := v_config.url_funcion,
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || v_config.clave_servicio
    ),
    body    := jsonb_build_object(
      'user_id',    new.user_id,
      'title',      new.title,
      'body',       new.body,
      'order_id',   new.order_id,
      'store_id',   new.store_id,
      'product_id', new.product_id,
      'type',       new.type::text,
      'acuerdo_id', new.acuerdo_id,
      'campana_id', new.campana_id
    )
  );

  return new;
end;
$$;

-- Es la funcion de un trigger: la app nunca la llama (PostgREST la rechazaria
-- igual, "trigger functions can only be called as triggers"), pero venia
-- ejecutable por PUBLIC como las demas. Quitarlo no afecta al trigger: Postgres
-- revisa EXECUTE al crearlo, no cada vez que se dispara.
revoke all on function public.disparar_push() from public, anon, authenticated;

-- ----------------------------------------------------------------------------
-- Pruebas: si algo no da lo esperado, no se aplica nada
-- ----------------------------------------------------------------------------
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

notify pgrst, 'reload schema';

commit;
