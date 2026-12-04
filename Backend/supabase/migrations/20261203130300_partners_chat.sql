-- ============================================================================
-- Chat entre un local y un Partner
-- ============================================================================
-- Las tablas (partner_conversaciones y partner_mensajes) las crea
-- 20261203130200_partners.sql, porque invitar y responder ya escriben en
-- ellas. Aqui van la lectura, el tiempo real y las funciones del chat.
--
-- EN QUE SE PARECE AL CHAT DEL PEDIDO (20260806130000_chat_del_pedido.sql)
--   · Se escribe solo por funcion, que pasa el texto por el mismo filtro de
--     contenido (termino_ofensivo). Un insert directo se saltaria el filtro.
--   · Un aviso por rafaga: si ya hay algo mio sin leer, la otra persona ya fue
--     avisada y repetirselo con cada linea solo consigue que silencie la app.
--   · Se lee por politica (solo las dos partes), con tiempo real.
--
-- EN QUE SE DIFERENCIA
--   · No esta pegado a un pedido sino a la pareja local-Partner, y no se cierra
--     mientras exista: es una conversacion de trabajo.
--   · Solo el DUEÑO del local abre una conversacion (Contactar, desde el
--     perfil). El Partner contesta pero no inicia: asi nadie recibe mensajes de
--     desconocidos. Maximo 30 conversaciones nuevas por dia por local.
--   · La invitacion es un mensaje especial que lleva su acuerdo_id.
--   · Moderacion: dos funciones solo para administradores, igual que
--     20260828130000_chats_para_moderacion.sql. La conversacion no es secreta:
--     se conserva y alguien puede leerla si hay un problema.
--
-- Requiere 20261203130200_partners.sql aplicada antes.
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- 1 · Lectura (con tiempo real) y nada mas
-- ----------------------------------------------------------------------------
-- Las politicas usan (select auth.uid()) para que se calcule una vez y no por
-- fila. Escribir NO tiene politica: pasa por las funciones de abajo.
grant select on public.partner_conversaciones, public.partner_mensajes to authenticated;

drop policy if exists partner_conversaciones_lectura on public.partner_conversaciones;
create policy partner_conversaciones_lectura on public.partner_conversaciones
  for select to authenticated
  using (dueno_id = (select auth.uid()) or partner_id = (select auth.uid()));

drop policy if exists partner_mensajes_lectura on public.partner_mensajes;
create policy partner_mensajes_lectura on public.partner_mensajes
  for select to authenticated
  using (
    exists (
      select 1 from public.partner_conversaciones c
       where c.id = partner_mensajes.conversacion_id
         and (c.dueno_id = (select auth.uid()) or c.partner_id = (select auth.uid()))
    )
  );

-- REPLICA IDENTITY FULL es obligatorio con RLS: sin la fila vieja completa, la
-- politica no puede evaluar los UPDATE y el evento no llega.
alter table public.partner_conversaciones replica identity full;
alter table public.partner_mensajes       replica identity full;

do $$
begin
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime' and schemaname = 'public'
       and tablename = 'partner_mensajes'
  ) then
    alter publication supabase_realtime add table public.partner_mensajes;
  end if;
  if not exists (
    select 1 from pg_publication_tables
     where pubname = 'supabase_realtime' and schemaname = 'public'
       and tablename = 'partner_conversaciones'
  ) then
    alter publication supabase_realtime add table public.partner_conversaciones;
  end if;
end;
$$;

-- ----------------------------------------------------------------------------
-- 2 · Abrir una conversacion (solo el dueño del local)
-- ----------------------------------------------------------------------------
-- Si ya existe, devuelve la misma. Errores: LOCAL_AJENO (tambien lo que recibe
-- un Partner que intenta abrir una), ES_TU_LOCAL, NO_ES_PARTNER,
-- DEMASIADAS_CONVERSACIONES.
create or replace function public.partners_contactar_en(
  p_local uuid, p_partner uuid, p_ahora timestamptz
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id     uuid;
  v_inicio timestamptz;
begin
  perform public.partners_exigir_dueno(p_local);
  if p_partner = auth.uid() then
    raise exception 'ES_TU_LOCAL' using errcode = '22023';
  end if;
  if not exists (select 1 from public.partner_perfiles pp
                  where pp.user_id = p_partner and pp.activo) then
    raise exception 'NO_ES_PARTNER' using errcode = '22023';
  end if;

  -- Dos Contactar a la vez del mismo local se esperan: el tope se cuenta bien.
  perform pg_advisory_xact_lock(hashtextextended('partners:contactar:' || p_local, 0));

  select c.id into v_id from public.partner_conversaciones c
   where c.store_id = p_local and c.partner_id = p_partner;
  if found then
    return v_id;
  end if;

  v_inicio := (public.partners_hoy(p_ahora)::timestamp) at time zone 'America/La_Paz';
  if (select count(*) from public.partner_conversaciones c
       where c.store_id = p_local and c.creada_en >= v_inicio) >= 30 then
    raise exception 'DEMASIADAS_CONVERSACIONES' using errcode = '22023';
  end if;

  return public.partners_conversacion(p_local, p_partner, p_ahora);
end;
$$;

create or replace function public.partners_contactar(p_local uuid, p_partner uuid)
returns uuid
language sql
security definer
set search_path = public
as $$
  select public.partners_contactar_en(p_local, p_partner, now());
$$;

-- ----------------------------------------------------------------------------
-- 3 · Escribir
-- ----------------------------------------------------------------------------
-- Devuelve el mensaje. Errores: MENSAJE_VACIO, MENSAJE_MUY_LARGO,
-- CONTENIDO_NO_PERMITIDO, NO_PARTICIPAS (42501).
create or replace function public.partners_enviar_mensaje(
  p_conv uuid, p_cuerpo text
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid      uuid := auth.uid();
  v_texto    text := btrim(coalesce(p_cuerpo, ''));
  v_conv     public.partner_conversaciones%rowtype;
  v_otro     uuid;
  v_id       uuid;
  v_pendiente integer;
  v_titulo   text;
  v_acuerdo  uuid;
  -- clock_timestamp y no now(): dos mensajes seguidos en la misma transaccion
  -- (las pruebas) tienen que quedar en orden.
  v_ahora    timestamptz := clock_timestamp();
begin
  if v_uid is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;
  if length(v_texto) = 0 then
    raise exception 'MENSAJE_VACIO' using errcode = '22023';
  end if;
  if length(v_texto) > 1000 then
    raise exception 'MENSAJE_MUY_LARGO' using errcode = '22023';
  end if;

  select * into v_conv from public.partner_conversaciones where id = p_conv;
  if not found or v_uid not in (v_conv.dueno_id, v_conv.partner_id) then
    raise exception 'NO_PARTICIPAS' using errcode = '42501';
  end if;

  -- El mismo filtro que el resto de la aplicacion.
  if public.termino_ofensivo(v_texto) is not null then
    raise exception 'CONTENIDO_NO_PERMITIDO' using errcode = '22023';
  end if;

  v_otro := case when v_uid = v_conv.dueno_id then v_conv.partner_id
                 else v_conv.dueno_id end;

  -- Lo mio sin leer, ANTES de este mensaje: si hay algo, ya se le aviso.
  select count(*) into v_pendiente
    from public.partner_mensajes m
   where m.conversacion_id = p_conv and m.autor_id = v_uid and m.leido_en is null;

  v_id := public.partners_poner_mensaje(p_conv, v_uid, v_texto, null, v_ahora);

  if v_pendiente = 0 then
    -- Al tocar el aviso la app abre el chat del ultimo acuerdo de la pareja.
    select a.id into v_acuerdo
      from public.partner_acuerdos a
     where a.store_id = v_conv.store_id and a.partner_id = v_conv.partner_id
     order by a.created_at desc limit 1;

    v_titulo := case
      when v_uid = v_conv.dueno_id
        then (select s.name from public.stores s where s.id = v_conv.store_id)
             || ' te escribió'
      else public.partners_primer_nombre(v_uid) || ' te escribió'
    end;

    perform public.avisar_con_clave(
      v_otro, 'partners:chat:' || p_conv, 'partners_mensaje', v_titulo,
      left(v_texto, 80) || case when length(v_texto) > 80 then '…' else '' end,
      v_acuerdo);
  end if;

  return jsonb_build_object(
    'id', v_id,
    'autor_id', v_uid,
    'autor_nombre', (select pr.full_name from public.profiles pr where pr.id = v_uid),
    'mio', true,
    'cuerpo', v_texto,
    'creado_en', v_ahora,
    'leido_en', null,
    'acuerdo_id', null);
end;
$$;

-- ----------------------------------------------------------------------------
-- 4 · Leer
-- ----------------------------------------------------------------------------
-- La RLS de profiles solo deja leer la fila propia: el nombre del otro sale
-- por aqui. Los ultimos 500 mensajes, del mas viejo al mas nuevo.
create or replace function public.partners_leer_chat(p_conv uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if not exists (select 1 from public.partner_conversaciones c
                  where c.id = p_conv
                    and (c.dueno_id = v_uid or c.partner_id = v_uid)) then
    raise exception 'NO_PARTICIPAS' using errcode = '42501';
  end if;

  return coalesce(
    (select jsonb_agg(jsonb_build_object(
              'id', t.id,
              'autor_id', t.autor_id,
              'autor_nombre', t.nombre,
              'mio', t.autor_id = v_uid,
              'cuerpo', t.cuerpo,
              'creado_en', t.creado_en,
              'leido_en', t.leido_en,
              'acuerdo_id', t.acuerdo_id) order by t.creado_en, t.id)
       from (select m.id, m.autor_id, pr.full_name as nombre, m.cuerpo, m.creado_en,
                    m.leido_en, m.acuerdo_id
               from public.partner_mensajes m
               join public.profiles pr on pr.id = m.autor_id
              where m.conversacion_id = p_conv
              order by m.creado_en desc, m.id desc
              limit 500) t),
    '[]'::jsonb);
end;
$$;

-- Solo lo del otro: marcar lo propio no significa nada.
create or replace function public.partners_marcar_leidos(p_conv uuid)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  update public.partner_mensajes m
     set leido_en = now()
   where m.conversacion_id = p_conv
     and m.autor_id <> v_uid
     and m.leido_en is null
     and exists (select 1 from public.partner_conversaciones c
                  where c.id = p_conv
                    and (c.dueno_id = v_uid or c.partner_id = v_uid));
end;
$$;

-- Cuantos sin leer por conversacion, para pintar el distintivo sin traerse los
-- mensajes.
create or replace function public.partners_mensajes_sin_leer()
returns table (conversacion_id uuid, local_id uuid, partner_id uuid, sin_leer bigint)
language sql
stable
security definer
set search_path = public
as $$
  select c.id, c.store_id, c.partner_id, count(*)
    from public.partner_mensajes m
    join public.partner_conversaciones c on c.id = m.conversacion_id
   where m.leido_en is null
     and m.autor_id <> auth.uid()
     and (c.dueno_id = auth.uid() or c.partner_id = auth.uid())
   group by c.id, c.store_id, c.partner_id;
$$;

-- La bandeja: mis conversaciones, la mas reciente primero.
create or replace function public.partners_mis_conversaciones()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;
  return coalesce(
    (select jsonb_agg(jsonb_build_object(
              'id', c.id,
              'local', jsonb_build_object('id', s.id, 'nombre', s.name),
              'partner', jsonb_build_object(
                           'id', c.partner_id,
                           'nombre', pr.full_name,
                           'foto_path', pp.foto_path),
              'ultimo_mensaje_en', c.ultimo_mensaje_en,
              'ultimo_cuerpo', (select m.cuerpo from public.partner_mensajes m
                                 where m.conversacion_id = c.id
                                 order by m.creado_en desc, m.id desc limit 1),
              'sin_leer', (select count(*) from public.partner_mensajes m
                            where m.conversacion_id = c.id and m.leido_en is null
                              and m.autor_id <> v_uid))
            order by c.ultimo_mensaje_en desc nulls last)
       from (select x.* from public.partner_conversaciones x
              where x.dueno_id = v_uid or x.partner_id = v_uid
              order by x.ultimo_mensaje_en desc nulls last limit 100) c
       join public.stores s on s.id = c.store_id
       join public.profiles pr on pr.id = c.partner_id
       join public.partner_perfiles pp on pp.user_id = c.partner_id),
    '[]'::jsonb);
end;
$$;

-- ----------------------------------------------------------------------------
-- 5 · Moderacion: solo administradores
-- ----------------------------------------------------------------------------
create or replace function public.listar_chats_partners_moderacion(
  p_limite integer default 50
)
returns table (
  conversacion_id uuid,
  local           text,
  dueno           text,
  partner         text,
  mensajes        bigint,
  primero_en      timestamptz,
  ultimo_en       timestamptz
)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.soy_administrador() then
    raise exception 'SOLO_ADMINISTRADORES' using errcode = '42501';
  end if;

  return query
    select c.id, s.name, du.full_name, pa.full_name,
           count(m.id), min(m.creado_en), max(m.creado_en)
      from public.partner_conversaciones c
      join public.partner_mensajes m on m.conversacion_id = c.id
      join public.stores s on s.id = c.store_id
      join public.profiles du on du.id = c.dueno_id
      join public.profiles pa on pa.id = c.partner_id
     group by c.id, s.name, du.full_name, pa.full_name
     order by max(m.creado_en) desc
     limit greatest(p_limite, 1);
end;
$$;

create or replace function public.leer_chat_partners_moderacion(p_conv uuid)
returns table (
  autor_id    uuid,
  autor       text,
  es_local    boolean,
  cuerpo      text,
  creado_en   timestamptz,
  leido_en    timestamptz,
  acuerdo_id  uuid
)
language plpgsql
stable
security definer
set search_path = public
as $$
begin
  if not public.soy_administrador() then
    raise exception 'SOLO_ADMINISTRADORES' using errcode = '42501';
  end if;

  return query
    select m.autor_id, pr.full_name, m.autor_id = c.dueno_id, m.cuerpo,
           m.creado_en, m.leido_en, m.acuerdo_id
      from public.partner_mensajes m
      join public.partner_conversaciones c on c.id = m.conversacion_id
      join public.profiles pr on pr.id = m.autor_id
     where m.conversacion_id = p_conv
     order by m.creado_en;
end;
$$;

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
       and (p.proname like 'partners\_%'
            or p.proname = 'leer_chat_partners_moderacion'
            or p.proname = 'listar_chats_partners_moderacion')
       and p.proacl is null
  loop
    execute format('revoke all on function %s from public, anon, authenticated', v_f.firma);
  end loop;
end;
$$;

grant execute on function public.partners_contactar(uuid, uuid) to authenticated;
grant execute on function public.partners_enviar_mensaje(uuid, text) to authenticated;
grant execute on function public.partners_leer_chat(uuid) to authenticated;
grant execute on function public.partners_marcar_leidos(uuid) to authenticated;
grant execute on function public.partners_mensajes_sin_leer() to authenticated;
grant execute on function public.partners_mis_conversaciones() to authenticated;
grant execute on function public.listar_chats_partners_moderacion(integer) to authenticated;
grant execute on function public.leer_chat_partners_moderacion(uuid) to authenticated;

-- ----------------------------------------------------------------------------
-- 7 · Pruebas: si algo no da lo esperado, no se aplica nada
-- ----------------------------------------------------------------------------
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

-- Un Partner de prueba, ya inscrito (directo en la tabla: la inscripcion se
-- prueba en 20261203130200).
create or replace function pg_temp.nuevo_partner(p_nombre text)
returns uuid language plpgsql as $$
declare
  v_id uuid := pg_temp.nuevo(p_nombre);
begin
  insert into public.partner_perfiles (user_id, foto_path, presentacion, habilidades,
                                       pago_diario_bs)
  values (v_id, v_id || '/foto.jpg', 'Hola', array['ventas'], 50);
  insert into public.partner_disponibilidad (partner_id, dia_semana, horas)
  values (v_id, 1, int4multirange(int4range(8, 13)));
  return v_id;
end;
$$;

do $$
declare
  v_ahora timestamptz := '2026-12-03 10:00-04';
  v_dueno uuid; v_local uuid; v_ana uuid; v_tercero uuid; v_admin uuid;
  v_conv uuid; v_otra uuid; v_acuerdo uuid; v_aviso uuid;
  v_json jsonb;
  v_n integer;
begin
  begin
    v_dueno := pg_temp.nuevo('Dueno Chat');   v_local := pg_temp.nuevo_local(v_dueno, 'Local Chat');
    v_ana := pg_temp.nuevo_partner('Ana Rojas');
    v_tercero := pg_temp.nuevo('Tercero Curioso');
    v_admin := pg_temp.nuevo('Admin Chat');
    insert into public.administradores (user_id, nota) values (v_admin, 'prueba');

    -- El Partner no abre conversacion.
    perform pg_temp.como(v_ana);
    perform pg_temp.espera(format('select public.partners_contactar(%L, %L)', v_local, v_ana),
      'LOCAL_AJENO', 'El Partner no abre una conversacion');
    perform pg_temp.como(v_tercero);
    perform pg_temp.espera(format('select public.partners_contactar(%L, %L)', v_local, v_ana),
      'LOCAL_AJENO', 'Un tercero tampoco');

    -- El dueño si; y la segunda vez devuelve la misma.
    perform pg_temp.como(v_dueno);
    v_conv := public.partners_contactar(v_local, v_ana);
    perform pg_temp.afirmar(
      v_conv is not null and public.partners_contactar(v_local, v_ana) = v_conv,
      'El dueño abre la conversacion, y abrirla de nuevo devuelve la misma');

    -- Un aviso por rafaga.
    perform public.partners_enviar_mensaje(v_conv, 'Hola Ana, ¿puedes el lunes?');
    perform public.partners_enviar_mensaje(v_conv, 'Es por la feria');
    perform public.partners_enviar_mensaje(v_conv, '¿Me avisas?');
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select count(*) from public.notifications
        where user_id = v_ana and type = 'partners_mensaje') = 1
      and (select count(*) from public.partner_mensajes where conversacion_id = v_conv) = 3,
      'Tres mensajes seguidos dejan un solo aviso');
    perform pg_temp.como(v_ana);
    perform public.partners_enviar_mensaje(v_conv, 'Si, puedo');
    perform public.partners_enviar_mensaje(v_conv, 'Gracias por pensar en mi');
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select count(*) from public.notifications
        where user_id = v_dueno and type = 'partners_mensaje') = 1,
      'La respuesta avisa al dueño, una sola vez aunque sean dos mensajes');

    -- Cuando la otra persona lee, la siguiente rafaga avisa de nuevo y el aviso
    -- viejo se reemplaza.
    select id into v_aviso from public.notifications
     where user_id = v_ana and type = 'partners_mensaje';
    perform pg_temp.como(v_ana);
    perform public.partners_marcar_leidos(v_conv);
    perform pg_temp.como(v_dueno);
    perform public.partners_marcar_leidos(v_conv);
    perform public.partners_enviar_mensaje(v_conv, 'Perfecto');
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select count(*) from public.notifications
        where user_id = v_ana and type = 'partners_mensaje') = 1
      and (select id from public.notifications
            where user_id = v_ana and type = 'partners_mensaje') <> v_aviso
      and (select clave from public.notifications
            where user_id = v_ana and type = 'partners_mensaje') = 'partners:chat:' || v_conv,
      'Nueva rafaga despues de leer: avisa otra vez, y sigue habiendo un solo aviso');

    -- Leer.
    perform pg_temp.como(v_ana);
    v_json := public.partners_leer_chat(v_conv);
    perform pg_temp.afirmar(
      jsonb_array_length(v_json) = 6
      and v_json -> 0 ->> 'cuerpo' = 'Hola Ana, ¿puedes el lunes?'
      and (v_json -> 0 ->> 'mio')::boolean = false
      and (v_json -> 3 ->> 'mio')::boolean = true,
      'El Partner lee los 6 mensajes en orden, sabiendo cuales son suyos');
    perform pg_temp.afirmar(
      (select sin_leer from public.partners_mensajes_sin_leer() where conversacion_id = v_conv) = 1,
      'Tiene 1 sin leer');
    perform public.partners_marcar_leidos(v_conv);
    perform pg_temp.afirmar(
      not exists (select 1 from public.partners_mensajes_sin_leer()),
      'Marcar leidos deja el contador en cero');
    perform pg_temp.afirmar(
      public.partners_mis_conversaciones() -> 0 ->> 'ultimo_cuerpo' = 'Perfecto'
      and public.partners_mis_conversaciones() -> 0 -> 'local' ->> 'nombre' = 'Local Chat',
      'La bandeja trae la conversacion con su ultimo mensaje');

    -- La invitacion lleva su acuerdo.
    perform pg_temp.como_interno(v_dueno);
    v_acuerdo := public.partners_invitar_en(
      v_local, v_ana, '2026-12-07', null, array[1]::smallint[], 8, 10, 50, v_ahora);
    perform pg_temp.como(v_ana);
    v_json := public.partners_leer_chat(v_conv);
    perform pg_temp.afirmar(
      jsonb_array_length(v_json) = 7
      and exists (select 1 from jsonb_array_elements(v_json) e
                   where (e ->> 'acuerdo_id')::uuid = v_acuerdo
                     and e ->> 'cuerpo' = 'Invitación a colaborar'),
      'La invitacion llega al chat como un mensaje con su acuerdo_id');

    -- Quien no debe.
    perform pg_temp.como(v_tercero);
    perform pg_temp.espera(format('select public.partners_enviar_mensaje(%L, ''hola'')', v_conv),
      'NO_PARTICIPAS', 'Un tercero no escribe en la conversacion');
    perform pg_temp.espera(format('select public.partners_leer_chat(%L)', v_conv),
      'NO_PARTICIPAS', 'Ni la lee por la funcion');
    perform pg_temp.afirmar(
      (select count(*) from public.partner_mensajes) = 0
      and (select count(*) from public.partner_conversaciones) = 0,
      'Ni la lee directo: la politica le da 0 filas');
    perform pg_temp.espera_sin_permiso(format(
      'insert into public.partner_mensajes (conversacion_id, autor_id, cuerpo) values (%L, %L, ''x'')',
      v_conv, v_tercero), 'Ni escribe directo en la tabla');
    perform pg_temp.como(v_ana);
    perform pg_temp.espera_sin_permiso(format(
      'insert into public.partner_mensajes (conversacion_id, autor_id, cuerpo) values (%L, %L, ''x'')',
      v_conv, v_ana), 'Ni las partes: escribir es por la funcion, que filtra');
    perform pg_temp.afirmar(
      (select count(*) from public.partner_mensajes where conversacion_id = v_conv) = 7,
      'Las dos partes leen los mensajes de su conversacion por la politica');
    perform pg_temp.espera_sin_permiso(format(
      'update public.partner_mensajes set cuerpo = ''editado'' where conversacion_id = %L', v_conv),
      'Nadie edita un mensaje');

    -- El filtro de contenido y los limites.
    perform pg_temp.como_admin();
    insert into public.terminos_bloqueados (termino) values ('zzprueba')
    on conflict (termino) do nothing;
    perform pg_temp.como(v_dueno);
    perform pg_temp.espera(format('select public.partners_enviar_mensaje(%L, ''eres un zzprueba'')', v_conv),
      'CONTENIDO_NO_PERMITIDO', 'El filtro rechaza un mensaje ofensivo');
    perform pg_temp.espera(format('select public.partners_enviar_mensaje(%L, ''   '')', v_conv),
      'MENSAJE_VACIO', 'Un mensaje vacio no se envia');
    perform pg_temp.espera(format('select public.partners_enviar_mensaje(%L, %L)', v_conv, repeat('x', 1001)),
      'MENSAJE_MUY_LARGO', 'Ni uno de mas de 1000 caracteres');

    -- El tope de conversaciones nuevas por dia. La de Ana se abrio con el reloj
    -- real: se manda a otro dia para que el conteo no dependa de cuando corre.
    perform pg_temp.como_admin();
    update public.partner_conversaciones
       set creada_en = v_ahora - interval '10 days' where id = v_conv;
    for v_n in 1..29 loop
      v_otra := pg_temp.nuevo_partner('Partner ' || v_n);
      insert into public.partner_conversaciones (store_id, dueno_id, partner_id, creada_en)
      values (v_local, v_dueno, v_otra, v_ahora);
    end loop;
    v_otra := pg_temp.nuevo_partner('Partner 30');
    perform pg_temp.como_interno(v_dueno);
    perform pg_temp.afirmar(
      public.partners_contactar_en(v_local, v_otra, v_ahora) is not null,
      'La conversacion numero 30 del dia si se abre');
    v_otra := pg_temp.nuevo_partner('Partner 31');
    perform pg_temp.espera(format(
      'select public.partners_contactar_en(%L, %L, %L)', v_local, v_otra, v_ahora),
      'DEMASIADAS_CONVERSACIONES', 'La 31 del mismo dia no');
    perform pg_temp.afirmar(
      public.partners_contactar_en(v_local, v_otra, v_ahora + interval '1 day') is not null,
      'Al dia siguiente se puede de nuevo');

    -- Tiempo real.
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select count(*) from pg_publication_tables
        where pubname = 'supabase_realtime' and schemaname = 'public'
          and tablename in ('partner_mensajes', 'partner_conversaciones')) = 2
      and (select relreplident from pg_class where oid = 'public.partner_mensajes'::regclass) = 'f',
      'Las tablas del chat estan en supabase_realtime, con replica identity full');

    -- Moderacion.
    perform pg_temp.como(v_dueno);
    perform pg_temp.espera('select * from public.listar_chats_partners_moderacion(10)',
      'SOLO_ADMINISTRADORES', 'Listar chats exige ser administrador');
    perform pg_temp.espera(format('select * from public.leer_chat_partners_moderacion(%L)', v_conv),
      'SOLO_ADMINISTRADORES', 'Leer un chat tambien');
    perform pg_temp.como(v_admin);
    perform pg_temp.afirmar(
      (select count(*) from public.listar_chats_partners_moderacion(10) where conversacion_id = v_conv) = 1
      and (select count(*) from public.leer_chat_partners_moderacion(v_conv)) = 7
      and (select es_local from public.leer_chat_partners_moderacion(v_conv) order by creado_en limit 1),
      'Un administrador lista y lee los 7 mensajes, distinguiendo al local');

    -- Permisos de las internas.
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      has_function_privilege('authenticated', 'public.partners_enviar_mensaje(uuid,text)', 'execute')
      and not has_function_privilege('authenticated',
            'public.partners_contactar_en(uuid,uuid,timestamptz)', 'execute')
      and not has_function_privilege('anon', 'public.partners_leer_chat(uuid)', 'execute'),
      'La app ejecuta el chat; el reloj de prueba y las internas no, y sin sesion nada');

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
  raise notice 'Chat de Partners probado: todo bien.';
end;
$$;

notify pgrst, 'reload schema';

commit;
