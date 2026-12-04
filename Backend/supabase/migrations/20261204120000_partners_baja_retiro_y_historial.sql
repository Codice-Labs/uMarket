-- ============================================================================
-- Partners: darse de baja, retirar una invitacion y el historial de jornadas
-- ============================================================================
-- Cierra tres huecos que quedaron al planear la app de Partners:
--
--   1. DARSE DE BAJA. Un Partner puede dejar de serlo sin perder su perfil:
--      `partners_darme_de_baja()` lo pone en activo = false (desaparece del
--      directorio, no se le puede invitar ni contactar) y cierra sus
--      invitaciones pendientes (quedan 'rechazada', con un mensaje en el chat y
--      un aviso al local). Si tiene una colaboracion aceptada vigente o una
--      jornada abierta NO se da de baja: TIENE_ACUERDOS_VIGENTES, que cancele
--      antes. `partners_mi_estado` sigue devolviendo su perfil, ahora con
--      `activo`, para que la app ofrezca "volver a ser Partner".
--      `partners_reactivar()` solo vuelve a activo = true, sin tocar datos
--      (inscribirse de nuevo tambien lo reactiva, pero reescribe el perfil).
--
--   2. RETIRAR UNA INVITACION. `partners_retirar_invitacion(p_acuerdo)`: el
--      dueño del local la cancela mientras sigue sin respuesta, con aviso al
--      Partner (reemplaza al aviso de la invitacion) y un mensaje en el chat.
--      Ademas las invitaciones ya no bloquean al local para siempre: una
--      invitacion sin respuesta VENCE cuando su fecha de inicio ya paso o
--      cuando lleva mas de 14 dias sin respuesta. Una vencida ya no cuenta para
--      el tope de 10 (DEMASIADAS_INVITACIONES), se ve 'cancelada' y el Partner
--      que intenta aceptarla recibe VENCIDA. El cron diario que ya existe
--      (partners-autocierre) tambien las marca 'cancelada' de verdad; no se
--      crea otro cron.
--
--   3. HISTORIAL DE JORNADAS. `partners_mis_jornadas(p_local, p_dias)`: el
--      dueño (con p_local) ve las jornadas de su local; el Partner (sin
--      p_local) las suyas. El dueño ademas sabe cuales puede valorar todavia;
--      el Partner NUNCA recibe nada de valoraciones.
--
-- Reemplaza (create or replace, mismas firmas) cinco funciones de
-- 20261203130200_partners.sql y 20261203130400_partners_jornadas.sql:
-- partners_acuerdo_json, partners_mi_estado_en, partners_invitar_en,
-- partners_responder_en y partners_autocierre. Agrega partners_estado_visible
-- de cinco argumentos (la de tres sigue ahi).
--
-- Requiere 20261203130200, 20261203130300 y 20261203130400 aplicadas antes. Se
-- puede aplicar dos veces. Termina con pruebas dentro de la misma transaccion:
-- si algo no da lo esperado, no se aplica nada.
-- ============================================================================

begin;

-- ----------------------------------------------------------------------------
-- 1 · Cuando vence una invitacion
-- ----------------------------------------------------------------------------
-- Vencida: su fecha de inicio ya paso, o llego hace mas de 14 dias (por fecha
-- de Bolivia) y nadie respondio. Solo tiene sentido para estado = 'invitada'.
create or replace function public.partners_invitacion_vencida(
  p_inicio date, p_creado timestamptz, p_hoy date
)
returns boolean
language sql
stable
set search_path = public
as $$
  select p_inicio < p_hoy
      or (p_creado at time zone 'America/La_Paz')::date + 14 < p_hoy;
$$;

-- Lo que se ve de un acuerdo, con el fin del tiempo: un aceptado cuya fecha de
-- fin ya paso termino, y una invitacion sin responder que vencio se da por
-- cancelada. (La de tres argumentos de 20261203130200 queda sin usar.)
create or replace function public.partners_estado_visible(
  p_estado text, p_fin date, p_hoy date, p_inicio date, p_creado timestamptz
)
returns text
language sql
stable
set search_path = public
as $$
  select case
           when p_estado = 'aceptada' and p_fin is not null and p_fin < p_hoy
             then 'finalizada'
           when p_estado = 'invitada'
                and ((p_fin is not null and p_fin < p_hoy)
                     or public.partners_invitacion_vencida(p_inicio, p_creado, p_hoy))
             then 'cancelada'
           else p_estado
         end;
$$;

-- ----------------------------------------------------------------------------
-- 2 · Las funciones de antes que cambian
-- ----------------------------------------------------------------------------
-- El acuerdo usa el estado visible nuevo.
create or replace function public.partners_acuerdo_json(
  a public.partner_acuerdos, p_hoy date
)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'id', a.id,
    'local', (select jsonb_build_object('id', s.id, 'nombre', s.name)
                from public.stores s where s.id = a.store_id),
    'partner_id', a.partner_id,
    'partner_nombre', (select pr.full_name from public.profiles pr where pr.id = a.partner_id),
    'partner_foto_path', (select pp.foto_path from public.partner_perfiles pp
                           where pp.user_id = a.partner_id),
    'inicio', a.inicio,
    'fin', a.fin,
    'dias', (select to_jsonb(array_agg(d order by d)) from unnest(a.dias) d),
    'desde', lower(a.horas),
    'hasta', upper(a.horas),
    'pago_diario_bs', a.pago_diario_bs,
    'estado', a.estado,
    'estado_visible', public.partners_estado_visible(
      a.estado, a.fin, p_hoy, a.inicio, a.created_at),
    'creado_en', a.created_at,
    'conversacion_id', (select c.id from public.partner_conversaciones c
                         where c.store_id = a.store_id and c.partner_id = a.partner_id),
    'jornada_hoy_id', public.partners_jornada_id(a.id, p_hoy)
  );
$$;

-- El perfil que ve el propio Partner dice si esta activo.
create or replace function public.partners_mi_estado_en(p_ahora timestamptz)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_hoy date := public.partners_hoy(p_ahora);
begin
  if v_uid is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;

  return jsonb_build_object(
    'inscrito', exists (select 1 from public.partner_perfiles pp
                         where pp.user_id = v_uid and pp.activo),
    'hoy', v_hoy,
    -- El perfil dice si esta activo: de baja sigue ahi, para volver.
    'perfil', public.partners_perfil_json(v_uid, v_hoy, false)
              || jsonb_build_object(
                   'activo', (select pp.activo from public.partner_perfiles pp
                               where pp.user_id = v_uid)),
    'acuerdos', coalesce(
      (select jsonb_agg(public.partners_acuerdo_json(a, v_hoy) order by a.created_at desc)
         from public.partner_acuerdos a
        where a.id in (select x.id from public.partner_acuerdos x
                        where x.partner_id = v_uid
                        order by x.created_at desc limit 100)),
      '[]'::jsonb),
    'jornada_hoy', (
      select jsonb_build_object(
               'acuerdo_id', a.id,
               'jornada_id', public.partners_jornada_id(a.id, v_hoy))
        from public.partner_acuerdos a
       where a.partner_id = v_uid
         and a.estado = 'aceptada'
         and public.partners_acuerdo_cubre(a.id, v_hoy)
       order by lower(a.horas)
       limit 1)
  );
end;
$$;

-- El tope de 10 invitaciones solo cuenta las que siguen vigentes.
create or replace function public.partners_invitar_en(
  p_local   uuid,
  p_partner uuid,
  p_inicio  date,
  p_fin     date,
  p_dias    smallint[],
  p_desde   integer,
  p_hasta   integer,
  p_pago    numeric,
  p_ahora   timestamptz
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid      uuid := auth.uid();
  v_hoy      date := public.partners_hoy(p_ahora);
  v_dias     smallint[];
  v_efectivos smallint[];
  v_horas    int4range;
  v_local    text;
  v_id       uuid;
  v_conv     uuid;
begin
  perform public.partners_exigir_dueno(p_local);
  if p_partner = v_uid then
    raise exception 'ES_TU_LOCAL' using errcode = '22023';
  end if;

  -- Bloquea al Partner: invitar, responder y cambiar su disponibilidad
  -- hacen cola.
  perform 1 from public.partner_perfiles pp
   where pp.user_id = p_partner and pp.activo for update;
  if not found then
    raise exception 'NO_ES_PARTNER' using errcode = '22023';
  end if;

  if p_dias is null or cardinality(p_dias) = 0 then
    raise exception 'SIN_DIAS' using errcode = '22023';
  end if;
  if exists (select 1 from unnest(p_dias) d where d is null or d not between 1 and 7) then
    raise exception 'DIAS_INVALIDOS' using errcode = '22023';
  end if;
  select array_agg(distinct d order by d) into v_dias from unnest(p_dias) d;

  if p_inicio is null or (p_fin is not null and p_fin < p_inicio) then
    raise exception 'FECHAS' using errcode = '22023';
  end if;
  if p_inicio < v_hoy then
    raise exception 'INICIO_PASADO' using errcode = '22023';
  end if;

  if p_desde is null or p_hasta is null or p_desde >= p_hasta then
    raise exception 'HORARIO_INVALIDO' using errcode = '22023';
  end if;
  if p_pago is null or p_pago <= 0 or p_pago > 1000 then
    raise exception 'PAGO_INVALIDO' using errcode = '22023';
  end if;

  -- Solo cuentan los dias que de verdad caen entre el inicio y el fin.
  select array_agg(f.dia order by f.dia) into v_efectivos
    from public.partners_filas_acuerdo(p_inicio, p_fin, v_dias) f;
  if v_efectivos is null then
    raise exception 'SIN_DIAS' using errcode = '22023';
  end if;

  -- Dentro de lo que declaro para cada dia.
  if p_desde < 6 or p_hasta > 22 then
    raise exception 'FUERA_DE_HORARIO' using errcode = '22023';
  end if;
  v_horas := int4range(p_desde, p_hasta);
  if exists (
    select 1 from public.partners_filas_acuerdo(p_inicio, p_fin, v_dias) f
     where not (v_horas <@ coalesce(
             (select d.horas from public.partner_disponibilidad d
               where d.partner_id = p_partner and d.dia_semana = f.dia),
             '{}'::int4multirange))
  ) then
    raise exception 'FUERA_DE_HORARIO' using errcode = '22023';
  end if;

  -- Sin pisar otro acuerdo aceptado.
  if exists (
    select 1 from public.partners_filas_acuerdo(p_inicio, p_fin, v_dias) f
      join public.partner_compromisos c
        on c.partner_id = p_partner and c.dia_semana = f.dia
       and c.horas && v_horas and c.vigencia && f.vigencia
  ) then
    raise exception 'CHOCA' using errcode = '22023';
  end if;

  -- Solo cuentan las que siguen vigentes: una vencida no bloquea al local.
  if (select count(*) from public.partner_acuerdos a
       where a.store_id = p_local and a.estado = 'invitada'
         and not public.partners_invitacion_vencida(a.inicio, a.created_at, v_hoy)) >= 10 then
    raise exception 'DEMASIADAS_INVITACIONES' using errcode = '22023';
  end if;

  insert into public.partner_acuerdos (store_id, partner_id, inicio, fin, dias, horas,
                                       pago_diario_bs, created_at)
  values (p_local, p_partner, p_inicio, p_fin, v_efectivos, v_horas,
          round(p_pago, 2), p_ahora)
  returning id into v_id;

  -- La invitacion llega al chat como un mensaje especial.
  v_conv := public.partners_conversacion(p_local, p_partner, p_ahora);
  perform public.partners_poner_mensaje(
    v_conv, v_uid, 'Invitación a colaborar', v_id, p_ahora);

  select s.name into v_local from public.stores s where s.id = p_local;
  perform public.avisar_con_clave(
    p_partner, 'partners:' || v_id, 'partners_invitacion',
    'Te invitaron a colaborar',
    v_local || ': ' || public.partners_resumen(v_efectivos, p_desde, p_hasta) || '.',
    v_id);

  return v_id;
end;
$$;

-- Aceptar o rechazar una invitacion vencida da VENCIDA.
create or replace function public.partners_responder_en(
  p_acuerdo uuid, p_acepta boolean, p_ahora timestamptz
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid       uuid := auth.uid();
  v_hoy       date := public.partners_hoy(p_ahora);
  v_a         public.partner_acuerdos%rowtype;
  v_inicio    date;
  v_efectivos smallint[];
  v_conv      uuid;
  v_dueno     uuid;
  v_nombre    text;
  v_dia_min   smallint;
  v_nombres   constant text[] := array['lunes', 'martes', 'miércoles', 'jueves',
                                       'viernes', 'sábado', 'domingo'];
begin
  if v_uid is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;

  select * into v_a from public.partner_acuerdos where id = p_acuerdo;
  if not found then
    raise exception 'ACUERDO_INEXISTENTE' using errcode = '22023';
  end if;
  if v_a.partner_id <> v_uid then
    raise exception 'SIN_PERMISO' using errcode = '42501';
  end if;

  -- Siempre en el mismo orden: primero el Partner, despues el acuerdo.
  perform 1 from public.partner_perfiles pp where pp.user_id = v_uid for update;
  select * into v_a from public.partner_acuerdos where id = p_acuerdo for update;
  if v_a.estado <> 'invitada' then
    raise exception 'ESTADO_INVALIDO' using errcode = '22023';
  end if;
  -- Sin respuesta pasado su inicio o 14 dias: ya no se acepta ni se rechaza.
  if public.partners_invitacion_vencida(v_a.inicio, v_a.created_at, v_hoy) then
    raise exception 'VENCIDA' using errcode = '22023';
  end if;

  if p_acepta then
    v_inicio := greatest(v_a.inicio, v_hoy);
    select array_agg(f.dia order by f.dia) into v_efectivos
      from public.partners_filas_acuerdo(v_inicio, v_a.fin, v_a.dias) f;
    if v_efectivos is null then
      raise exception 'VENCIDA' using errcode = '22023';
    end if;

    if exists (
      select 1 from public.partners_filas_acuerdo(v_inicio, v_a.fin, v_a.dias) f
       where not (v_a.horas <@ coalesce(
               (select d.horas from public.partner_disponibilidad d
                 where d.partner_id = v_uid and d.dia_semana = f.dia),
               '{}'::int4multirange))
    ) then
      raise exception 'FUERA_DE_HORARIO' using errcode = '22023';
    end if;

    if exists (
      select 1 from public.partners_filas_acuerdo(v_inicio, v_a.fin, v_a.dias) f
        join public.partner_compromisos c
          on c.partner_id = v_uid and c.dia_semana = f.dia
         and c.horas && v_a.horas and c.vigencia && f.vigencia
    ) then
      raise exception 'CHOCA' using errcode = '22023';
    end if;

    begin
      insert into public.partner_compromisos (acuerdo_id, partner_id, dia_semana,
                                              horas, vigencia)
      select v_a.id, v_uid, f.dia, v_a.horas, f.vigencia
        from public.partners_filas_acuerdo(v_inicio, v_a.fin, v_a.dias) f;
    exception when exclusion_violation then
      -- Lo que el chequeo de arriba no vio: otra aceptacion ganada a la vez.
      raise exception 'CHOCA' using errcode = '22023';
    end;

    update public.partner_acuerdos
       set estado = 'aceptada', respondido_en = p_ahora, dias = v_efectivos
     where id = v_a.id
    returning * into v_a;
  else
    update public.partner_acuerdos
       set estado = 'rechazada', respondido_en = p_ahora
     where id = v_a.id
    returning * into v_a;
  end if;

  -- El mensaje en el chat y el aviso para el local.
  v_conv := public.partners_conversacion(v_a.store_id, v_uid, p_ahora);
  select min(d) into v_dia_min from unnest(v_a.dias) d;
  perform public.partners_poner_mensaje(
    v_conv, v_uid,
    case when p_acepta
         then '¡Acepto! Nos vemos el ' || v_nombres[v_dia_min] || '.'
         else 'Esta vez no puedo, gracias.' end,
    null, p_ahora);

  select s.owner_id into v_dueno from public.stores s where s.id = v_a.store_id;
  v_nombre := public.partners_primer_nombre(v_uid);
  perform public.avisar_con_clave(
    v_dueno, 'partners:' || v_a.id, 'partners_respuesta',
    case when p_acepta then v_nombre || ' aceptó tu invitación'
         else v_nombre || ' no aceptó tu invitación' end,
    case when p_acepta
         then 'Ya está en Mis Partners: '
              || public.partners_resumen(v_a.dias, lower(v_a.horas), upper(v_a.horas)) || '.'
         else 'Puedes escribirle para proponer otro horario.' end,
    v_a.id);

  return public.partners_acuerdo_json(v_a, v_hoy);
end;
$$;

-- El cron diario ademas limpia las invitaciones vencidas (ver mas abajo).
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
  -- El mismo cron diario limpia las invitaciones que vencieron. Lo que
  -- devuelve sigue siendo cuantas jornadas se cerraron.
  perform public.partners_limpiar_invitaciones(p_ahora);
  return v_n;
end;
$$;

-- ----------------------------------------------------------------------------
-- 3 · Limpiar las invitaciones vencidas (cron)
-- ----------------------------------------------------------------------------
-- Las marca 'cancelada' de verdad (sin aviso: ya se veian canceladas). Devuelve
-- cuantas. La llama partners_autocierre, o sea el cron partners-autocierre que
-- ya corre a las 00:05 de Bolivia.
create or replace function public.partners_limpiar_invitaciones(p_ahora timestamptz)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_hoy date := public.partners_hoy(p_ahora);
  v_n   integer;
begin
  update public.partner_acuerdos a
     set estado = 'cancelada'
   where a.estado = 'invitada'
     and public.partners_invitacion_vencida(a.inicio, a.created_at, v_hoy);
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

-- ----------------------------------------------------------------------------
-- 4 · Retirar una invitacion (el dueño del local)
-- ----------------------------------------------------------------------------
-- Solo mientras esta 'invitada': pasa a 'cancelada'. No toca compromisos (una
-- invitada todavia no los tiene). Avisa al Partner (la clave es la misma de la
-- invitacion, asi reemplaza ese aviso) y lo deja dicho en el chat. Errores:
-- ACUERDO_INEXISTENTE, SIN_PERMISO, ESTADO_INVALIDO.
create or replace function public.partners_retirar_invitacion_en(
  p_acuerdo uuid, p_ahora timestamptz
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid   uuid := auth.uid();
  v_hoy   date := public.partners_hoy(p_ahora);
  v_a     public.partner_acuerdos%rowtype;
  v_local text;
  v_conv  uuid;
begin
  if v_uid is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;
  select * into v_a from public.partner_acuerdos where id = p_acuerdo for update;
  if not found then
    raise exception 'ACUERDO_INEXISTENTE' using errcode = '22023';
  end if;
  if not exists (select 1 from public.stores s
                  where s.id = v_a.store_id and s.owner_id = v_uid) then
    raise exception 'SIN_PERMISO' using errcode = '42501';
  end if;
  if v_a.estado <> 'invitada' then
    raise exception 'ESTADO_INVALIDO' using errcode = '22023';
  end if;

  update public.partner_acuerdos
     set estado = 'cancelada', terminado_por = v_uid
   where id = v_a.id
  returning * into v_a;

  v_conv := public.partners_conversacion(v_a.store_id, v_a.partner_id, p_ahora);
  perform public.partners_poner_mensaje(
    v_conv, v_uid, 'Retiré la invitación.', null, p_ahora);

  select s.name into v_local from public.stores s where s.id = v_a.store_id;
  perform public.avisar_con_clave(
    v_a.partner_id, 'partners:' || v_a.id, 'partners_respuesta',
    v_local || ' retiró su invitación',
    public.partners_resumen(v_a.dias, lower(v_a.horas), upper(v_a.horas)) || '.',
    v_a.id);

  return public.partners_acuerdo_json(v_a, v_hoy);
end;
$$;

create or replace function public.partners_retirar_invitacion(p_acuerdo uuid)
returns jsonb
language sql
security definer
set search_path = public
as $$
  select public.partners_retirar_invitacion_en(p_acuerdo, now());
$$;

-- ----------------------------------------------------------------------------
-- 5 · Darse de baja y volver (el Partner)
-- ----------------------------------------------------------------------------
-- Pone activo = false. El perfil, la foto y la disponibilidad se conservan. Las
-- invitaciones pendientes quedan 'rechazada' (con un mensaje y un aviso a cada
-- local). Si ya estaba de baja no hace nada. Devuelve partners_mi_estado.
-- Errores: NO_INSCRITO, TIENE_ACUERDOS_VIGENTES (una colaboracion aceptada que
-- no termino, o una jornada sin cerrar).
create or replace function public.partners_darme_de_baja_en(p_ahora timestamptz)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid    uuid := auth.uid();
  v_hoy    date := public.partners_hoy(p_ahora);
  v_perfil public.partner_perfiles%rowtype;
  v_a      public.partner_acuerdos%rowtype;
  v_conv   uuid;
  v_dueno  uuid;
  v_nombre text;
begin
  if v_uid is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;

  -- El mismo bloqueo que toman invitar y responder: una aceptacion que llega a
  -- la vez se espera, y despues ya no hay invitacion que aceptar.
  select * into v_perfil from public.partner_perfiles pp
   where pp.user_id = v_uid for update;
  if not found then
    raise exception 'NO_INSCRITO' using errcode = '22023';
  end if;
  if not v_perfil.activo then
    return public.partners_mi_estado_en(p_ahora);
  end if;

  if exists (select 1 from public.partner_acuerdos a
              where a.partner_id = v_uid and a.estado = 'aceptada'
                and (a.fin is null or a.fin >= v_hoy))
     or exists (select 1 from public.partner_jornadas j
                 where j.partner_id = v_uid and j.estado = 'abierta') then
    raise exception 'TIENE_ACUERDOS_VIGENTES' using errcode = '22023';
  end if;

  v_nombre := public.partners_primer_nombre(v_uid);
  for v_a in
    select * from public.partner_acuerdos a
     where a.partner_id = v_uid and a.estado = 'invitada'
     order by a.created_at, a.id
       for update
  loop
    update public.partner_acuerdos
       set estado = 'rechazada', respondido_en = p_ahora
     where id = v_a.id;

    v_conv := public.partners_conversacion(v_a.store_id, v_uid, p_ahora);
    perform public.partners_poner_mensaje(
      v_conv, v_uid, 'Ya no estoy disponible como Partner, gracias.', null, p_ahora);

    select s.owner_id into v_dueno from public.stores s where s.id = v_a.store_id;
    perform public.avisar_con_clave(
      v_dueno, 'partners:' || v_a.id, 'partners_respuesta',
      v_nombre || ' ya no está disponible',
      'Su invitación quedó cerrada: '
        || public.partners_resumen(v_a.dias, lower(v_a.horas), upper(v_a.horas)) || '.',
      v_a.id);
  end loop;

  update public.partner_perfiles
     set activo = false, updated_at = p_ahora
   where user_id = v_uid;

  return public.partners_mi_estado_en(p_ahora);
end;
$$;

create or replace function public.partners_darme_de_baja()
returns jsonb
language sql
security definer
set search_path = public
as $$
  select public.partners_darme_de_baja_en(now());
$$;

-- Vuelve a activo = true sin tocar nada mas. Si ya estaba activo no hace nada.
-- Error: NO_INSCRITO (nunca se inscribio).
create or replace function public.partners_reactivar_en(p_ahora timestamptz)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;
  perform 1 from public.partner_perfiles pp where pp.user_id = v_uid for update;
  if not found then
    raise exception 'NO_INSCRITO' using errcode = '22023';
  end if;
  update public.partner_perfiles
     set activo = true, updated_at = p_ahora
   where user_id = v_uid and not activo;
  return public.partners_mi_estado_en(p_ahora);
end;
$$;

create or replace function public.partners_reactivar()
returns jsonb
language sql
security definer
set search_path = public
as $$
  select public.partners_reactivar_en(now());
$$;

-- ----------------------------------------------------------------------------
-- 6 · El historial de jornadas
-- ----------------------------------------------------------------------------
-- Con p_local: el dueño de ese local ve las jornadas de los ultimos p_dias dias
-- (por omision 30, tope 60), con `valorable` (cerrada, sin valorar y dentro de
-- los 14 dias para valorar) y `valorada`. Sin p_local: el Partner ve las suyas,
-- SIN esas dos claves ni nada de valoraciones. Mas nuevas primero, hasta 100.
-- Errores: NO_AUTENTICADO, LOCAL_AJENO.
--   [{jornada_id, acuerdo_id, fecha, estado, local{id,nombre},
--     partner{id,nombre,foto_path}, ventas_bs, qr_bs, efectivo_esperado,
--     efectivo_contado, diferencia, autocerrada [, valorable, valorada]}]
create or replace function public.partners_mis_jornadas_en(
  p_local uuid, p_dias integer, p_ahora timestamptz
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_uid   uuid := auth.uid();
  v_hoy   date := public.partners_hoy(p_ahora);
  v_dias  integer := greatest(1, least(coalesce(p_dias, 30), 60));
  v_dueno boolean := p_local is not null;
begin
  if v_uid is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;
  if v_dueno then
    perform public.partners_exigir_dueno(p_local);
  end if;

  return coalesce(
    (select jsonb_agg(x.j order by x.fecha desc, x.creada desc, x.id)
       from (
         select j.id, j.fecha, j.created_at as creada,
                jsonb_build_object(
                  'jornada_id', j.id,
                  'acuerdo_id', j.acuerdo_id,
                  'fecha', j.fecha,
                  'estado', j.estado,
                  'local', (select jsonb_build_object('id', s.id, 'nombre', s.name)
                              from public.stores s where s.id = j.store_id),
                  'partner', (select jsonb_build_object(
                                       'id', pr.id,
                                       'nombre', pr.full_name,
                                       'foto_path', pp.foto_path)
                                from public.profiles pr
                                left join public.partner_perfiles pp on pp.user_id = pr.id
                               where pr.id = j.partner_id),
                  'ventas_bs', (select coalesce(sum(q.total), 0)
                                  from public.quick_sales q where q.jornada_id = j.id),
                  'qr_bs', (select coalesce(sum(q.total), 0)
                              from public.quick_sales q
                             where q.jornada_id = j.id and q.metodo_pago = 'qr'),
                  'efectivo_esperado', j.efectivo_esperado,
                  'efectivo_contado', j.efectivo_contado,
                  'diferencia', j.diferencia,
                  'autocerrada', j.autocerrada
                )
                -- Valorar es cosa del dueño: el Partner no recibe ni la clave.
                || case when v_dueno then jsonb_build_object(
                     'valorable', j.estado = 'cerrada'
                                  and v_hoy - j.fecha <= 14
                                  and not exists (select 1 from public.partner_valoraciones v
                                                   where v.jornada_id = j.id),
                     'valorada', exists (select 1 from public.partner_valoraciones v
                                          where v.jornada_id = j.id))
                   else '{}'::jsonb end as j
           from public.partner_jornadas j
          where j.fecha > v_hoy - v_dias
            and j.fecha <= v_hoy
            and case when v_dueno then j.store_id = p_local
                     else j.partner_id = v_uid end
          order by j.fecha desc, j.created_at desc, j.id
          limit 100) x),
    '[]'::jsonb);
end;
$$;

create or replace function public.partners_mis_jornadas(
  p_local uuid default null, p_dias integer default 30
)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select public.partners_mis_jornadas_en(p_local, p_dias, now());
$$;

-- ----------------------------------------------------------------------------
-- 7 · Permisos
-- ----------------------------------------------------------------------------
-- Lo nuevo se cierra (solo lo que todavia tiene los permisos de fabrica) y se
-- abre unicamente lo que llama la app.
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

grant execute on function public.partners_darme_de_baja() to authenticated;
grant execute on function public.partners_reactivar() to authenticated;
grant execute on function public.partners_retirar_invitacion(uuid) to authenticated;
grant execute on function public.partners_mis_jornadas(uuid, integer) to authenticated;

-- ----------------------------------------------------------------------------
-- 8 · Pruebas: si algo no da lo esperado, no se aplica nada
-- ----------------------------------------------------------------------------
-- El reloj de las pruebas es el jueves 3 de diciembre de 2026 en La Paz, como
-- en las migraciones anteriores de Partners.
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

-- Una fila del historial por su fecha: {"fecha": "2026-12-03", ...}.
create or replace function pg_temp.fila_de(p_json jsonb, p_fecha text)
returns jsonb language sql as $$
  select e from jsonb_array_elements(p_json) e where e ->> 'fecha' = p_fecha;
$$;

-- Cuantos estan en ese estado guardado y ese estado visible, en una lista de acuerdos.
create or replace function pg_temp.cuantos(p_json jsonb, p_estado text, p_visible text)
returns integer language sql as $$
  select count(*)::integer from jsonb_array_elements(p_json) e
   where e ->> 'estado' = p_estado and e ->> 'estado_visible' = p_visible;
$$;

do $$
declare
  v_antes  timestamptz := '2026-11-27 10:00-04';
  v_hoy    timestamptz := '2026-12-03 10:00-04';
  v_hoy2   timestamptz := '2026-12-03 11:20-04';
  v_manana timestamptz := '2026-12-04 10:00-04';
  v_d1 uuid; v_l1 uuid; v_d2 uuid; v_l2 uuid; v_d3 uuid; v_l3 uuid;
  v_d4 uuid; v_l4 uuid; v_d5 uuid; v_l5 uuid; v_x uuid;
  v_bea uuid; v_carla uuid; v_dana uuid; v_eli uuid; v_fabio uuid; v_gina uuid;
  v_hugo uuid; v_iris uuid; v_jaime uuid;
  v_a1 uuid; v_a2 uuid; v_a3 uuid; v_a2c uuid; v_ac uuid; v_ad uuid; v_r uuid;
  v_g uuid; v_vieja uuid; v_ah uuid; v_ai uuid; v_aj uuid;
  v_prod uuid; v_jd uuid; v_j1 uuid; v_j2 uuid; v_j4 uuid; v_j5 uuid; v_jp uuid;
  v_json jsonb;
  v_n integer;
  i integer;
begin
  begin
    v_d1 := pg_temp.nuevo('Dueno Baja');     v_l1 := pg_temp.nuevo_local(v_d1, 'Local Baja');
    v_d2 := pg_temp.nuevo('Dueno Segundo');  v_l2 := pg_temp.nuevo_local(v_d2, 'Local Segundo');
    v_d3 := pg_temp.nuevo('Dueno Vence');    v_l3 := pg_temp.nuevo_local(v_d3, 'Local Vence');
    v_d4 := pg_temp.nuevo('Dueno Historia'); v_l4 := pg_temp.nuevo_local(v_d4, 'Local Historia');
    v_d5 := pg_temp.nuevo('Dueno Ajeno');    v_l5 := pg_temp.nuevo_local(v_d5, 'Local Ajeno');
    v_x  := pg_temp.nuevo('Extrano');
    v_bea   := pg_temp.nuevo_partner('Bea Baja', 1);
    v_carla := pg_temp.nuevo_partner('Carla Acuerdo', 4);
    v_dana  := pg_temp.nuevo_partner('Dana Jornada', 4);
    v_eli   := pg_temp.nuevo_partner('Eli Retiro', 1);
    v_fabio := pg_temp.nuevo_partner('Fabio Vence', 1);
    v_gina  := pg_temp.nuevo_partner('Gina Catorce', 1);
    v_hugo  := pg_temp.nuevo_partner('Hugo Historia', 4);
    v_iris  := pg_temp.nuevo_partner('Iris Otra', 4);
    v_jaime := pg_temp.nuevo_partner('Jaime Cien', 4);

    -- --- Darse de baja ------------------------------------------------------
    raise notice '--- Darse de baja';
    perform pg_temp.como_interno(v_d1);
    v_a1 := public.partners_invitar_en(v_l1, v_bea, '2026-12-07', null,
                                       array[1]::smallint[], 8, 12, 40, v_hoy);
    perform pg_temp.como_interno(v_d2);
    v_a2 := public.partners_invitar_en(v_l2, v_bea, '2026-12-14', null,
                                       array[1]::smallint[], 9, 11, 40, v_hoy);
    perform pg_temp.como_interno(v_bea);
    v_json := public.partners_darme_de_baja_en(v_hoy);
    perform pg_temp.afirmar(
      (v_json -> 'perfil' ->> 'activo')::boolean is false
      and not (v_json ->> 'inscrito')::boolean
      and v_json -> 'perfil' ->> 'nombre' = 'Bea Baja'
      and v_json -> 'perfil' ->> 'presentacion' = 'Hola',
      'Darse de baja: partners_mi_estado sigue trayendo su perfil, con activo = false (la app ofrece volver)');
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select count(*) from public.partner_acuerdos
        where id in (v_a1, v_a2) and estado = 'rechazada' and respondido_en is not null) = 2
      and not exists (select 1 from public.partner_compromisos where partner_id = v_bea),
      'La baja cierra las dos invitaciones pendientes (quedan rechazadas) y no toca compromisos');
    perform pg_temp.afirmar(
      exists (select 1 from public.notifications
               where user_id = v_d1 and clave = 'partners:' || v_a1
                 and type = 'partners_respuesta' and title = 'Bea ya no está disponible'
                 and acuerdo_id = v_a1 and read_at is null)
      and exists (select 1 from public.notifications
                   where user_id = v_d2 and clave = 'partners:' || v_a2
                     and type = 'partners_respuesta' and acuerdo_id = v_a2),
      'Cada local recibe un aviso con clave de su invitacion cerrada');
    perform pg_temp.afirmar(
      (select count(*) from public.partner_mensajes
        where autor_id = v_bea
          and cuerpo = 'Ya no estoy disponible como Partner, gracias.') = 2,
      'Y un mensaje en el chat de cada local');
    perform pg_temp.como_interno(v_d1);
    v_json := public.partners_directorio_en(v_l1, v_hoy);
    perform pg_temp.afirmar(
      not exists (select 1 from jsonb_array_elements(v_json) e where e ->> 'id' = v_bea::text),
      'Una Partner de baja desaparece del directorio');
    perform pg_temp.espera(format(
      'select public.partners_invitar_en(%L, %L, %L, null, array[1]::smallint[], 8, 10, 40, %L)',
      v_l1, v_bea, '2026-12-21', v_hoy), 'NO_ES_PARTNER', 'No se invita a quien esta de baja');
    perform pg_temp.espera(format('select public.partners_perfil_en(%L, %L, %L)', v_l1, v_bea, v_hoy),
      'NO_ES_PARTNER', 'Ni se abre su perfil');
    perform pg_temp.espera(format('select public.partners_contactar_en(%L, %L, %L)', v_l1, v_bea, v_hoy),
      'NO_ES_PARTNER', 'Ni se le escribe de nuevo');
    perform pg_temp.como_interno(v_bea);
    perform pg_temp.afirmar(
      (public.partners_darme_de_baja_en(v_hoy) -> 'perfil' ->> 'activo')::boolean is false,
      'Darse de baja dos veces no da error: queda igual');
    perform pg_temp.como(v_bea);
    perform pg_temp.afirmar(
      (public.partners_mi_estado() -> 'perfil' ->> 'activo')::boolean is false
      and not (public.partners_mi_estado() ->> 'inscrito')::boolean,
      'Con la sesion de la app, partners_mi_estado ya la muestra de baja');

    -- Volver: reactivar no toca nada mas.
    perform pg_temp.como_interno(v_bea);
    v_json := public.partners_reactivar_en(v_hoy);
    perform pg_temp.afirmar(
      (v_json -> 'perfil' ->> 'activo')::boolean and (v_json ->> 'inscrito')::boolean
      and v_json -> 'perfil' ->> 'presentacion' = 'Hola'
      and (v_json -> 'perfil' -> 'disponibilidad') ? '1',
      'Reactivar la devuelve a activo con su perfil y su disponibilidad intactos');
    perform pg_temp.afirmar(
      (public.partners_reactivar_en(v_hoy) -> 'perfil' ->> 'activo')::boolean,
      'Reactivar estando activa no hace nada');
    perform pg_temp.como_interno(v_d1);
    v_json := public.partners_directorio_en(v_l1, v_hoy);
    v_a3 := public.partners_invitar_en(v_l1, v_bea, '2026-12-21', null,
                                       array[1]::smallint[], 8, 10, 40, v_hoy);
    perform pg_temp.afirmar(
      exists (select 1 from jsonb_array_elements(v_json) e where e ->> 'id' = v_bea::text)
      and v_a3 is not null,
      'Reactivada, vuelve al directorio y se la puede invitar');

    -- Inscribirse de nuevo tambien la reactiva, con los datos nuevos.
    perform pg_temp.como(v_bea);
    perform public.partners_darme_de_baja();
    v_json := public.partners_inscribirme(
      v_bea || '/foto.jpg', 'Vuelvo con mas ganas', '', array['ventas', 'redes'], '', 70,
      '{"1":[[8,13]]}');
    perform pg_temp.afirmar(
      (v_json -> 'perfil' ->> 'activo')::boolean and (v_json ->> 'inscrito')::boolean
      and v_json -> 'perfil' ->> 'foto_path' = v_bea || '/foto.jpg'
      and v_json -> 'perfil' ->> 'presentacion' = 'Vuelvo con mas ganas'
      and (v_json -> 'perfil' ->> 'pago_diario_bs')::numeric = 70,
      'Volver a inscribirse la reactiva con foto y datos nuevos');
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select estado from public.partner_acuerdos where id = v_a3) = 'rechazada',
      'La baja del medio cerro tambien la invitacion que tenia en ese momento');
    perform pg_temp.como(v_bea);
    perform public.partners_darme_de_baja();
    perform pg_temp.afirmar(
      (public.partners_reactivar() -> 'perfil' ->> 'activo')::boolean,
      'Con la sesion de la app: darse de baja y reactivar funcionan');
    perform pg_temp.como(v_x);
    perform pg_temp.espera('select public.partners_darme_de_baja()', 'NO_INSCRITO',
      'Quien nunca se inscribio no se da de baja');
    perform pg_temp.espera('select public.partners_reactivar()', 'NO_INSCRITO',
      'Ni se reactiva');

    -- --- La baja que no se deja ------------------------------------------------
    raise notice '--- La baja que no se deja';
    v_ac := pg_temp.acuerdo_de_hoy(v_d1, v_l1, v_carla, 11, 15);
    perform pg_temp.como_interno(v_d2);
    v_a2c := public.partners_invitar_en(v_l2, v_carla, '2026-12-10', null,
                                        array[4]::smallint[], 8, 10, 40, v_hoy);
    perform pg_temp.como_interno(v_carla);
    perform pg_temp.espera(format('select public.partners_darme_de_baja_en(%L)', v_hoy),
      'TIENE_ACUERDOS_VIGENTES', 'Con una colaboracion aceptada vigente no se da de baja');
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select activo from public.partner_perfiles where user_id = v_carla)
      and (select estado from public.partner_acuerdos where id = v_a2c) = 'invitada',
      'Y no cambio nada: sigue activa y su invitacion pendiente sigue pendiente');

    -- Una jornada sin cerrar tampoco la deja, aunque el acuerdo ya termino.
    v_ad := pg_temp.acuerdo_de_hoy(v_d1, v_l1, v_dana, 11, 15);
    v_prod := pg_temp.nuevo_producto(v_l1, 'Brownie', 8, 10);
    perform pg_temp.como_interno(v_d1);
    v_jd := public.partners_entregar_productos_en(
      v_ad, json_build_array(json_build_object('product_id', v_prod, 'cantidad', 3))::jsonb, v_hoy2);
    perform pg_temp.como_interno(v_dana);
    perform pg_temp.espera(format('select public.partners_darme_de_baja_en(%L)', v_manana),
      'TIENE_ACUERDOS_VIGENTES', 'Con una jornada sin cerrar tampoco se da de baja');
    perform pg_temp.como_admin();
    v_n := public.partners_autocierre('2026-12-04 00:05-04');
    perform pg_temp.afirmar(
      v_n >= 1
      and (select estado from public.partner_jornadas where id = v_jd) = 'cerrada',
      'El cron de las 00:05 cierra la jornada que quedo abierta');
    perform pg_temp.como_interno(v_dana);
    v_json := public.partners_darme_de_baja_en(v_manana);
    perform pg_temp.afirmar(
      (v_json -> 'perfil' ->> 'activo')::boolean is false,
      'Cerrada la jornada y con el acuerdo terminado, ya se da de baja');
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select estado from public.partner_acuerdos where id = v_ad) = 'aceptada'
      and (select count(*) from public.partner_compromisos where acuerdo_id = v_ad) = 1
      and (select count(*) from public.partner_jornadas where id = v_jd) = 1,
      'Su acuerdo aceptado y su jornada de antes no se rompen con la baja');

    -- Carla: su acuerdo era de hoy; manana ya termino y se puede dar de baja.
    perform pg_temp.como_interno(v_carla);
    perform pg_temp.afirmar(
      (public.partners_darme_de_baja_en(v_manana) -> 'perfil' ->> 'activo')::boolean is false,
      'Un acuerdo aceptado que ya paso su fecha de fin no impide la baja');
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select estado from public.partner_acuerdos where id = v_a2c) = 'rechazada'
      and (select estado from public.partner_acuerdos where id = v_ac) = 'aceptada',
      'La baja cerro su invitacion pendiente y dejo el acuerdo viejo como estaba');

    -- --- Retirar una invitacion -----------------------------------------------
    raise notice '--- Retirar una invitacion';
    perform pg_temp.como_interno(v_d1);
    v_r := public.partners_invitar_en(v_l1, v_eli, '2026-12-07', null,
                                      array[1]::smallint[], 8, 12, 40, v_hoy);
    perform pg_temp.como_interno(v_eli);
    perform pg_temp.espera(format('select public.partners_retirar_invitacion_en(%L, %L)', v_r, v_hoy),
      'SIN_PERMISO', 'El Partner no retira la invitacion que recibio');
    perform pg_temp.como_interno(v_x);
    perform pg_temp.espera(format('select public.partners_retirar_invitacion_en(%L, %L)', v_r, v_hoy),
      'SIN_PERMISO', 'Un tercero no la retira');
    perform pg_temp.como_interno(v_d2);
    perform pg_temp.espera(format('select public.partners_retirar_invitacion_en(%L, %L)', v_r, v_hoy),
      'SIN_PERMISO', 'Ni el dueño de otro local');
    perform pg_temp.como_interno(v_d1);
    perform pg_temp.espera(format('select public.partners_retirar_invitacion_en(%L, %L)',
                                  gen_random_uuid(), v_hoy),
      'ACUERDO_INEXISTENTE', 'Una invitacion que no existe');
    v_json := public.partners_retirar_invitacion_en(v_r, v_hoy);
    perform pg_temp.afirmar(
      v_json ->> 'estado' = 'cancelada' and v_json ->> 'estado_visible' = 'cancelada'
      and v_json ->> 'id' = v_r::text,
      'El dueño retira la invitacion: queda cancelada');
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select terminado_por from public.partner_acuerdos where id = v_r) = v_d1
      and not exists (select 1 from public.partner_compromisos where acuerdo_id = v_r),
      'Queda anotado quien la retiro y no hay compromisos que tocar');
    perform pg_temp.afirmar(
      (select count(*) from public.notifications where user_id = v_eli and clave = 'partners:' || v_r) = 1
      and exists (select 1 from public.notifications
                   where user_id = v_eli and clave = 'partners:' || v_r
                     and type = 'partners_respuesta' and title = 'Local Baja retiró su invitación'
                     and acuerdo_id = v_r and read_at is null)
      and not exists (select 1 from public.notifications
                       where user_id = v_eli and acuerdo_id = v_r and type = 'partners_invitacion'),
      'Avisa al Partner con la misma clave: reemplaza el aviso de la invitacion, no se acumula');
    perform pg_temp.afirmar(
      exists (select 1 from public.partner_mensajes m
                join public.partner_conversaciones c on c.id = m.conversacion_id
               where c.store_id = v_l1 and c.partner_id = v_eli
                 and m.autor_id = v_d1 and m.cuerpo = 'Retiré la invitación.'),
      'Y deja un mensaje en el chat');
    perform pg_temp.como_interno(v_d1);
    perform pg_temp.espera(format('select public.partners_retirar_invitacion_en(%L, %L)', v_r, v_hoy),
      'ESTADO_INVALIDO', 'Una ya retirada no se retira otra vez');
    perform pg_temp.espera(format('select public.partners_retirar_invitacion_en(%L, %L)', v_ac, v_hoy),
      'ESTADO_INVALIDO', 'Una invitacion ya aceptada no se retira (se termina)');
    perform pg_temp.espera(format('select public.partners_retirar_invitacion_en(%L, %L)', v_a1, v_hoy),
      'ESTADO_INVALIDO', 'Ni una que ya se rechazo');
    perform pg_temp.como_interno(v_eli);
    perform pg_temp.espera(format('select public.partners_responder_en(%L, true, %L)', v_r, v_hoy),
      'ESTADO_INVALIDO', 'El Partner ya no puede aceptar la que retiraron');

    -- --- Invitaciones que vencen ---------------------------------------------
    raise notice '--- Invitaciones que vencen';
    perform pg_temp.como_interno(v_d3);
    for i in 1..10 loop
      perform public.partners_invitar_en(v_l3, v_fabio, '2026-11-30', null,
                                         array[1]::smallint[], 8, 10, 40, v_antes);
    end loop;
    perform pg_temp.espera(format(
      'select public.partners_invitar_en(%L, %L, %L, null, array[1]::smallint[], 8, 10, 40, %L)',
      v_l3, v_fabio, '2026-11-30', v_antes), 'DEMASIADAS_INVITACIONES',
      'Con 10 invitaciones vigentes la 11 no entra');
    v_json := public.partners_del_local_en(v_l3, v_hoy);
    perform pg_temp.afirmar(
      pg_temp.cuantos(v_json, 'invitada', 'cancelada') = 10,
      'Pasado su dia de inicio, las 10 se ven canceladas aunque sigan guardadas como invitadas');
    v_a1 := public.partners_invitar_en(v_l3, v_fabio, '2026-12-07', null,
                                       array[1]::smallint[], 8, 10, 40, v_hoy);
    perform pg_temp.afirmar(v_a1 is not null,
      'Las 10 vencidas no cuentan para el tope: la 11 entra');
    for i in 2..10 loop
      perform public.partners_invitar_en(v_l3, v_fabio, '2026-12-07', null,
                                         array[1]::smallint[], 8, 10, 40, v_hoy);
    end loop;
    perform pg_temp.espera(format(
      'select public.partners_invitar_en(%L, %L, %L, null, array[1]::smallint[], 8, 10, 40, %L)',
      v_l3, v_fabio, '2026-12-07', v_hoy), 'DEMASIADAS_INVITACIONES',
      'Pero 10 vigentes siguen siendo el tope');
    select a.id into v_vieja from public.partner_acuerdos a
     where a.store_id = v_l3 and a.inicio = '2026-11-30' limit 1;
    perform pg_temp.como_interno(v_fabio);
    perform pg_temp.espera(format('select public.partners_responder_en(%L, true, %L)', v_vieja, v_hoy),
      'VENCIDA', 'Aceptar una invitacion vencida da VENCIDA');
    perform pg_temp.espera(format('select public.partners_responder_en(%L, false, %L)', v_vieja, v_hoy),
      'VENCIDA', 'Y rechazarla tambien');
    perform pg_temp.como_admin();
    v_n := public.partners_autocierre('2026-12-04 00:05-04');
    perform pg_temp.afirmar(
      (select count(*) from public.partner_acuerdos
        where store_id = v_l3 and inicio = '2026-11-30' and estado = 'cancelada') = 10
      and (select count(*) from public.partner_acuerdos
            where store_id = v_l3 and inicio = '2026-12-07' and estado = 'invitada') = 10,
      'El cron diario marca cancelada de verdad las 10 vencidas y deja las 10 vigentes');
    perform pg_temp.afirmar(
      public.partners_limpiar_invitaciones('2026-12-04 00:06-04') = 0,
      'Y una segunda pasada no encuentra nada que limpiar');
    perform pg_temp.afirmar(
      (select count(*) from cron.job
        where jobname = 'partners-autocierre' and schedule = '5 4 * * *') = 1
      and (select count(*) from cron.job where command like '%partners_limpiar_invitaciones%') = 0,
      'No hay un cron nuevo: la limpieza va dentro del partners-autocierre de siempre');

    -- A los 14 dias sin respuesta tambien vence, aunque el inicio sea lejano.
    perform pg_temp.como_interno(v_d2);
    v_g := public.partners_invitar_en(v_l2, v_gina, '2026-12-21', null,
                                      array[1]::smallint[], 8, 10, 40, '2026-11-20 10:00-04');
    perform pg_temp.afirmar(
      public.partners_acuerdo_en(v_g, '2026-12-04 10:00-04') ->> 'estado_visible' = 'invitada',
      'Con 14 dias exactos sin respuesta todavia se ve invitada');
    perform pg_temp.afirmar(
      public.partners_acuerdo_en(v_g, '2026-12-05 10:00-04') ->> 'estado_visible' = 'cancelada',
      'Al dia 15 sin respuesta se ve cancelada aunque empiece el 21');
    perform pg_temp.como_interno(v_gina);
    perform pg_temp.espera(format('select public.partners_responder_en(%L, true, %L)', v_g,
                                  '2026-12-05 10:00-04'),
      'VENCIDA', 'Y ya no se puede aceptar');
    perform pg_temp.como_admin();
    v_n := public.partners_limpiar_invitaciones('2026-12-05 00:05-04');
    perform pg_temp.afirmar(
      v_n >= 1
      and (select estado from public.partner_acuerdos where id = v_g) = 'cancelada',
      'La limpieza tambien cierra la de 14 dias');

    -- --- El historial de jornadas ---------------------------------------------
    raise notice '--- El historial de jornadas';
    v_ah := pg_temp.acuerdo_de_hoy(v_d4, v_l4, v_hugo, 11, 15);
    v_aj := pg_temp.acuerdo_de_hoy(v_d4, v_l4, v_jaime, 11, 15);
    v_ai := pg_temp.acuerdo_de_hoy(v_d5, v_l5, v_iris, 11, 15);
    v_prod := pg_temp.nuevo_producto(v_l4, 'Brownie', 8, 10);

    -- La de hoy, completa: entregar, vender 2 en efectivo y 1 por QR, cerrar contando 10.
    perform pg_temp.como_interno(v_d4);
    v_j1 := public.partners_entregar_productos_en(
      v_ah, json_build_array(json_build_object('product_id', v_prod, 'cantidad', 3))::jsonb, v_hoy2);
    select id into v_jp from public.partner_jornada_productos where jornada_id = v_j1;
    perform pg_temp.como_interno(v_hugo);
    perform public.partners_registrar_venta_en(v_j1, v_jp, 2, 'efectivo', null, v_hoy2);
    perform public.partners_registrar_venta_en(v_j1, v_jp, 1, 'qr', null, v_hoy2);
    perform public.partners_cerrar_jornada_en(v_j1, 10, v_hoy2);

    -- Las de otros dias, directo en la tabla.
    perform pg_temp.como_admin();
    insert into public.partner_jornadas (acuerdo_id, store_id, partner_id, fecha, estado,
                                         efectivo_esperado, efectivo_contado, qr_total,
                                         diferencia, cerrada_en, autocerrada)
    select v_ah, v_l4, v_hugo, f.fecha, f.estado,
           case when f.estado = 'cerrada' then 20 end,
           case when f.estado = 'cerrada' then 20 end,
           case when f.estado = 'cerrada' then 0 end,
           case when f.estado = 'cerrada' then 0 end,
           case when f.estado = 'cerrada' then f.fecha + time '15:00' end, false
      from (values (date '2026-12-02', 'cerrada'), (date '2026-12-01', 'abierta'),
                   (date '2026-11-19', 'cerrada'), (date '2026-11-18', 'cerrada'),
                   (date '2026-10-20', 'cerrada'), (date '2026-09-30', 'cerrada'))
           as f(fecha, estado);
    select id into v_j2 from public.partner_jornadas where acuerdo_id = v_ah and fecha = '2026-12-02';
    select id into v_j4 from public.partner_jornadas where acuerdo_id = v_ah and fecha = '2026-11-19';
    select id into v_j5 from public.partner_jornadas where acuerdo_id = v_ah and fecha = '2026-11-18';
    insert into public.partner_jornadas (acuerdo_id, store_id, partner_id, fecha, estado,
                                         efectivo_esperado, efectivo_contado, qr_total, diferencia)
    values (v_ai, v_l5, v_iris, '2026-12-03', 'cerrada', 5, 5, 0, 0);

    perform pg_temp.como_interno(v_d4);
    v_json := public.partners_mis_jornadas_en(v_l4, 30, v_hoy2);
    perform pg_temp.afirmar(
      (select array_agg(e ->> 'fecha' order by o)
         from jsonb_array_elements(v_json) with ordinality t(e, o))
        = array['2026-12-03', '2026-12-02', '2026-12-01', '2026-11-19', '2026-11-18'],
      'El dueño ve las jornadas de los ultimos 30 dias, las mas nuevas primero (y no las de hace 44)');
    perform pg_temp.afirmar(
      (pg_temp.fila_de(v_json, '2026-12-03') ->> 'jornada_id') = v_j1::text
      and (pg_temp.fila_de(v_json, '2026-12-03') ->> 'acuerdo_id') = v_ah::text
      and (pg_temp.fila_de(v_json, '2026-12-03') ->> 'estado') = 'cerrada'
      and (pg_temp.fila_de(v_json, '2026-12-03') -> 'partner' ->> 'nombre') = 'Hugo Historia'
      and (pg_temp.fila_de(v_json, '2026-12-03') -> 'partner' ->> 'id') = v_hugo::text
      and (pg_temp.fila_de(v_json, '2026-12-03') -> 'partner' ->> 'foto_path') = v_hugo || '/foto.jpg'
      and (pg_temp.fila_de(v_json, '2026-12-03') -> 'local' ->> 'nombre') = 'Local Historia',
      'Cada fila trae jornada, acuerdo, fecha, estado, Partner (con foto) y local');
    perform pg_temp.afirmar(
      (pg_temp.fila_de(v_json, '2026-12-03') ->> 'ventas_bs')::numeric = 24
      and (pg_temp.fila_de(v_json, '2026-12-03') ->> 'qr_bs')::numeric = 8
      and (pg_temp.fila_de(v_json, '2026-12-03') ->> 'efectivo_esperado')::numeric = 16
      and (pg_temp.fila_de(v_json, '2026-12-03') ->> 'efectivo_contado')::numeric = 10
      and (pg_temp.fila_de(v_json, '2026-12-03') ->> 'diferencia')::numeric = -6
      and (pg_temp.fila_de(v_json, '2026-12-03') ->> 'autocerrada')::boolean is false,
      'La de hoy: ventas Bs 24 (QR 8), efectivo esperado 16, contado 10, diferencia -6');
    perform pg_temp.afirmar(
      (pg_temp.fila_de(v_json, '2026-12-03') ->> 'valorable')::boolean
      and not (pg_temp.fila_de(v_json, '2026-12-03') ->> 'valorada')::boolean
      and (pg_temp.fila_de(v_json, '2026-12-02') ->> 'valorable')::boolean,
      'Una cerrada reciente y sin valorar es valorable');
    perform pg_temp.afirmar(
      not (pg_temp.fila_de(v_json, '2026-12-01') ->> 'valorable')::boolean
      and pg_temp.fila_de(v_json, '2026-12-01') ->> 'estado' = 'abierta',
      'Una abierta no es valorable');
    perform pg_temp.afirmar(
      (pg_temp.fila_de(v_json, '2026-11-19') ->> 'valorable')::boolean
      and not (pg_temp.fila_de(v_json, '2026-11-18') ->> 'valorable')::boolean,
      'Hace 14 dias todavia se puede valorar; hace 15 ya no');

    -- Valorar una jornada de ayer funciona; y la de 14 dias; la de 15 no.
    perform public.partners_valorar_jornada_en(v_j2, 5, 4, 5, v_hoy2);
    perform public.partners_valorar_jornada_en(v_j4, 4, 4, 4, v_hoy2);
    perform pg_temp.espera(format('select public.partners_valorar_jornada_en(%L, 5, 5, 5, %L)', v_j5, v_hoy2),
      'VALORACION_VENCIDA', 'La de hace 15 dias ya no se valora');
    v_json := public.partners_mis_jornadas_en(v_l4, 30, v_hoy2);
    perform pg_temp.afirmar(
      (pg_temp.fila_de(v_json, '2026-12-02') ->> 'valorada')::boolean
      and not (pg_temp.fila_de(v_json, '2026-12-02') ->> 'valorable')::boolean
      and (pg_temp.fila_de(v_json, '2026-11-19') ->> 'valorada')::boolean
      and not (pg_temp.fila_de(v_json, '2026-12-03') ->> 'valorada')::boolean,
      'Valorar la de ayer (y la de 14 dias) funciona: pasan a valorada y dejan de ser valorables');

    -- El autocierre la deja cerrada sin contar, y valorable.
    perform pg_temp.como_admin();
    perform public.partners_autocierre('2026-12-04 00:05-04');
    perform pg_temp.como_interno(v_d4);
    v_json := public.partners_mis_jornadas_en(v_l4, 30, v_hoy2);
    perform pg_temp.afirmar(
      pg_temp.fila_de(v_json, '2026-12-01') ->> 'estado' = 'cerrada'
      and (pg_temp.fila_de(v_json, '2026-12-01') ->> 'autocerrada')::boolean
      and pg_temp.fila_de(v_json, '2026-12-01') -> 'efectivo_contado' = 'null'::jsonb
      and (pg_temp.fila_de(v_json, '2026-12-01') ->> 'valorable')::boolean,
      'La que cerro el cron sale autocerrada, sin efectivo contado, y se puede valorar');

    -- Los dias de la ventana.
    perform pg_temp.afirmar(
      jsonb_array_length(public.partners_mis_jornadas_en(v_l4, 60, v_hoy2)) = 6
      and jsonb_array_length(public.partners_mis_jornadas_en(v_l4, 1000, v_hoy2)) = 6
      and jsonb_array_length(public.partners_mis_jornadas_en(v_l4, 5, v_hoy2)) = 3
      and jsonb_array_length(public.partners_mis_jornadas_en(v_l4, 1, v_hoy2)) = 1
      and jsonb_array_length(public.partners_mis_jornadas_en(v_l4, null, v_hoy2)) = 5
      and jsonb_array_length(public.partners_mis_jornadas_en(v_l4, 0, v_hoy2)) = 1,
      'Los dias: 60 trae 6, el tope es 60 (1000 tambien 6), 5 trae 3, null usa 30');

    -- Solo del dueño del local.
    perform pg_temp.como_interno(v_d5);
    perform pg_temp.espera(format('select public.partners_mis_jornadas_en(%L, 30, %L)', v_l4, v_hoy2),
      'LOCAL_AJENO', 'El dueño de otro local no ve este historial');
    v_json := public.partners_mis_jornadas_en(v_l5, 30, v_hoy2);
    perform pg_temp.afirmar(
      jsonb_array_length(v_json) = 1
      and (v_json -> 0 -> 'partner' ->> 'id') = v_iris::text,
      'Cada dueño ve solo las jornadas de su local');
    perform pg_temp.como_interno(v_x);
    perform pg_temp.espera(format('select public.partners_mis_jornadas_en(%L, 30, %L)', v_l4, v_hoy2),
      'LOCAL_AJENO', 'Un tercero tampoco');
    perform pg_temp.afirmar(
      public.partners_mis_jornadas_en(null, 30, v_hoy2) = '[]'::jsonb,
      'Y sin local ve su propio historial de Partner: vacio');

    -- El Partner: las suyas, sin nada de valoraciones.
    perform pg_temp.como_interno(v_hugo);
    v_json := public.partners_mis_jornadas_en(null, 30, v_hoy2);
    perform pg_temp.afirmar(
      jsonb_array_length(v_json) = 5
      and not exists (select 1 from jsonb_array_elements(v_json) e
                       where e ? 'valorable' or e ? 'valorada' or e ? 'valoracion'
                          or e ? 'valoraciones' or e ? 'puntualidad')
      and not v_json::text like '%puntualidad%' and not v_json::text like '%valor%'
      and not exists (select 1 from jsonb_array_elements(v_json) e
                       where e -> 'partner' ->> 'id' <> v_hugo::text)
      and (pg_temp.fila_de(v_json, '2026-12-03') ->> 'ventas_bs')::numeric = 24
      and (pg_temp.fila_de(v_json, '2026-12-03') -> 'local' ->> 'nombre') = 'Local Historia',
      'El Partner ve sus 5 jornadas SIN valorable, valorada ni valoraciones (aunque el dueño ya valoro dos)');
    perform pg_temp.como_interno(v_iris);
    perform pg_temp.afirmar(
      jsonb_array_length(public.partners_mis_jornadas_en(null, 30, v_hoy2)) = 1,
      'Otro Partner ve solo la suya');

    -- Con la sesion de la app (las funciones publicas).
    perform pg_temp.como(v_x);
    perform pg_temp.afirmar(
      public.partners_mis_jornadas() = '[]'::jsonb,
      'Con la sesion de la app: sin local y sin jornadas, lista vacia');
    perform pg_temp.espera(format('select public.partners_mis_jornadas(%L, 30)', v_l4),
      'LOCAL_AJENO', 'Con la sesion de la app: tampoco el historial de un local ajeno');
    perform pg_temp.como(v_d4);
    perform pg_temp.afirmar(
      jsonb_typeof(public.partners_mis_jornadas(v_l4)) = 'array',
      'Con la sesion de la app el dueño llama solo con su local (30 dias por omision)');
    perform pg_temp.como_admin();
    perform pg_temp.espera('select public.partners_mis_jornadas()', 'NO_AUTENTICADO',
      'Sin sesion no hay historial');

    -- El tope de 100 filas.
    insert into public.partner_jornadas (acuerdo_id, store_id, partner_id, fecha, estado,
                                         efectivo_esperado, efectivo_contado, qr_total, diferencia)
    select a.id, v_l4, a.partner_id, '2026-12-03'::date - g, 'cerrada', 0, 0, 0, 0
      from public.partner_acuerdos a cross join generate_series(0, 59) g
     where a.id in (v_ah, v_aj)
    on conflict (acuerdo_id, fecha) do nothing;
    perform pg_temp.como_interno(v_d4);
    perform pg_temp.afirmar(
      jsonb_array_length(public.partners_mis_jornadas_en(v_l4, 60, v_hoy2)) = 100,
      'Nunca trae mas de 100 filas');

    -- --- Permisos ---------------------------------------------------------------
    raise notice '--- Permisos';
    perform pg_temp.afirmar(
      has_function_privilege('authenticated', 'public.partners_darme_de_baja()', 'execute')
      and has_function_privilege('authenticated', 'public.partners_reactivar()', 'execute')
      and has_function_privilege('authenticated', 'public.partners_retirar_invitacion(uuid)', 'execute')
      and has_function_privilege('authenticated', 'public.partners_mis_jornadas(uuid,integer)', 'execute'),
      'La app ejecuta las cuatro funciones nuevas');
    perform pg_temp.afirmar(
      not has_function_privilege('anon', 'public.partners_darme_de_baja()', 'execute')
      and not has_function_privilege('anon', 'public.partners_reactivar()', 'execute')
      and not has_function_privilege('anon', 'public.partners_retirar_invitacion(uuid)', 'execute')
      and not has_function_privilege('anon', 'public.partners_mis_jornadas(uuid,integer)', 'execute'),
      'Sin sesion (anon) no ejecuta ninguna');
    perform pg_temp.afirmar(
      not has_function_privilege('authenticated', 'public.partners_darme_de_baja_en(timestamptz)', 'execute')
      and not has_function_privilege('authenticated', 'public.partners_reactivar_en(timestamptz)', 'execute')
      and not has_function_privilege('authenticated', 'public.partners_retirar_invitacion_en(uuid,timestamptz)', 'execute')
      and not has_function_privilege('authenticated', 'public.partners_mis_jornadas_en(uuid,integer,timestamptz)', 'execute')
      and not has_function_privilege('authenticated', 'public.partners_limpiar_invitaciones(timestamptz)', 'execute')
      and not has_function_privilege('authenticated', 'public.partners_invitacion_vencida(date,timestamptz,date)', 'execute')
      and not has_function_privilege('authenticated',
            'public.partners_estado_visible(text,date,date,date,timestamptz)', 'execute'),
      'Los relojes de prueba y las piezas internas NO las ejecuta la app');
    perform pg_temp.como(v_d4);
    perform pg_temp.espera_sin_permiso('select public.partners_limpiar_invitaciones(now())',
      'La app no dispara la limpieza');
    perform pg_temp.espera_sin_permiso('select public.partners_retirar_invitacion_en(gen_random_uuid(), now())',
      'Ni usa el reloj de prueba');
    perform pg_temp.como_admin();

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
  raise notice 'Baja, retiro de invitaciones y historial de Partners probados: todo bien.';
end;
$$;

notify pgrst, 'reload schema';

commit;
