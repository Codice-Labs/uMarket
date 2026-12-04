-- ============================================================================
-- Umarket Partners: perfiles, disponibilidad, acuerdos y choques
-- ============================================================================
-- Un estudiante se inscribe como Partner (una foto, una presentacion, lo que
-- sabe hacer y las horas de cada dia de la semana en que puede), y el dueño de
-- un local lo invita a colaborar: dias, horario y pago por dia. El Partner
-- acepta o no. Lo que reemplaza: RegistroPartners, que hoy vive en memoria en
-- Frontend/lib/funcionalidades/herramientas_comerciales/partners/.
--
-- LO QUE EL SERVIDOR HACE CUMPLIR (la app solo lo muestra)
--   · Nadie escribe las tablas: todo pasa por funciones. Las tablas tienen RLS
--     sin politicas y sin permisos para los roles de la API (excepto el chat,
--     que abre 20261203130300_partners_chat.sql para el tiempo real).
--   · Un Partner no puede estar en dos lugares a la misma hora. Cada acuerdo
--     ACEPTADO deja una fila por dia de la semana en partner_compromisos, con
--     las fechas RECORTADAS a la primera y la ultima vez que ese dia cae en el
--     rango real del acuerdo, y Postgres rechaza (exclude using gist) dos
--     filas que se pisan. Asi "lunes 7 al 8 de dic" y "lunes 8 al 20 de dic" NO
--     chocan: el primero es el lunes 7 y el segundo, el lunes 14.
--   · La disponibilidad declarada es un int4multirange por dia. Lo libre no se
--     guarda: es lo declarado menos lo comprometido en esa fecha.
--   · Aceptar una invitacion, guardar la disponibilidad e invitar toman el
--     bloqueo de la fila del Partner en partner_perfiles: dos aceptaciones que
--     chocan se hacen cola y la segunda recibe CHOCA.
--   · No se pueden quitar horas que ya estan comprometidas.
--   · La foto vive en el bucket PRIVADO `partners`: la sube cada uno en su
--     carpeta (<uid>/...) y la leen el dueño de la foto y quien tiene un local
--     activo. Toda ruta que llega a una funcion debe empezar por `<uid>/` y
--     existir de verdad en storage.objects.
--
-- "HOY" y "LA HORA" son las de Bolivia (America/La_Paz). Lo que depende del
-- reloj tiene una version interna `..._en(..., p_ahora)` que las pruebas usan
-- para fijar la fecha; la publica solo le pasa now(). Las internas no se
-- ejecutan desde la app.
--
-- Errores: raise exception 'CODIGO'. 22023 es validacion y 42501 es permisos.
--
-- Requiere 20261203130000 y 20261203130100 aplicadas antes. Termina con
-- pruebas dentro de la misma transaccion: si algo no da lo esperado, no se
-- aplica nada.
-- ============================================================================

begin;

-- Para que Postgres pueda rechazar que se pisen (partner = uuid, dia = smallint)
-- y (horas, fechas = rangos) en el mismo exclude.
create extension if not exists btree_gist with schema extensions;

-- ----------------------------------------------------------------------------
-- 1 · Tablas
-- ----------------------------------------------------------------------------
create table if not exists public.partner_perfiles (
  user_id           uuid primary key references public.profiles(id) on delete cascade,
  foto_path         text not null check (length(foto_path) between 3 and 200),
  presentacion      text not null check (length(trim(presentacion)) between 1 and 240),
  experiencia       text not null default '' check (length(experiencia) <= 240),
  -- Siete etiquetas cerradas: una tabla puente no aporta nada.
  habilidades       text[] not null check (
                      cardinality(habilidades) between 1 and 7
                      and habilidades <@ array['ventas', 'comunicacion', 'atencion',
                                               'marketing', 'publicidad', 'videos',
                                               'redes']::text[]),
  otras_habilidades text not null default '' check (length(otras_habilidades) <= 80),
  pago_diario_bs    numeric(10,2) not null
                      check (pago_diario_bs > 0 and pago_diario_bs <= 1000),
  activo            boolean not null default true,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);

create index if not exists partner_perfiles_directorio_idx
  on public.partner_perfiles (created_at) where activo;

-- Lo que el Partner DECLARA: por dia de la semana (1 = lunes) las horas en
-- punto en que puede. [8,13) es de 08:00 a 13:00. Un multirango junta los
-- tramos que se tocan solos: [8,10) + [10,12) queda [8,12).
create table if not exists public.partner_disponibilidad (
  partner_id uuid not null references public.partner_perfiles(user_id) on delete cascade,
  dia_semana smallint not null check (dia_semana between 1 and 7),
  horas      int4multirange not null check (
               not isempty(horas) and lower(horas) >= 6 and upper(horas) <= 22),
  primary key (partner_id, dia_semana)
);

create table if not exists public.partner_acuerdos (
  id             uuid primary key default gen_random_uuid(),
  store_id       uuid not null references public.stores(id) on delete cascade,
  partner_id     uuid not null references public.partner_perfiles(user_id) on delete cascade,
  inicio         date not null,
  fin            date,                          -- null = cada semana, sin fin
  dias           smallint[] not null check (
                   cardinality(dias) between 1 and 7
                   and dias <@ array[1, 2, 3, 4, 5, 6, 7]::smallint[]),
  horas          int4range not null check (
                   not isempty(horas) and lower(horas) >= 6 and upper(horas) <= 22),
  pago_diario_bs numeric(10,2) not null
                   check (pago_diario_bs > 0 and pago_diario_bs <= 1000),
  estado         text not null default 'invitada'
                   check (estado in ('invitada', 'aceptada', 'rechazada',
                                     'cancelada', 'finalizada')),
  respondido_en  timestamptz,
  terminado_por  uuid references public.profiles(id) on delete set null,
  created_at     timestamptz not null default now(),
  check (fin is null or fin >= inicio)
);

create index if not exists partner_acuerdos_local_idx
  on public.partner_acuerdos (store_id, estado);
create index if not exists partner_acuerdos_partner_idx
  on public.partner_acuerdos (partner_id, estado);

-- Un renglon por dia de la semana de cada acuerdo ACEPTADO. La vigencia va
-- recortada a fechas en que ese dia de la semana existe de verdad, y por eso
-- dos acuerdos se pisan si y solo si comparten un dia real.
create table if not exists public.partner_compromisos (
  acuerdo_id uuid not null references public.partner_acuerdos(id) on delete cascade,
  partner_id uuid not null references public.partner_perfiles(user_id) on delete cascade,
  dia_semana smallint not null check (dia_semana between 1 and 7),
  horas      int4range not null,
  vigencia   daterange not null,                -- '[primer dia, ultimo dia]' o '[primer dia,)'
  primary key (acuerdo_id, dia_semana),
  exclude using gist (
    partner_id with =, dia_semana with =, horas with &&, vigencia with &&)
);

create index if not exists partner_compromisos_dia_idx
  on public.partner_compromisos (dia_semana);

-- El chat entre un local y un Partner. Las tablas se crean aqui porque invitar
-- y responder escriben mensajes; las politicas, el tiempo real y las funciones
-- del chat van en 20261203130300_partners_chat.sql. dueno_id es el dueño del
-- local: se copia para que la politica de lectura no tenga que mirar stores.
create table if not exists public.partner_conversaciones (
  id                uuid primary key default gen_random_uuid(),
  store_id          uuid not null references public.stores(id) on delete cascade,
  dueno_id          uuid not null references public.profiles(id) on delete cascade,
  partner_id        uuid not null references public.partner_perfiles(user_id) on delete cascade,
  creada_en         timestamptz not null default now(),
  ultimo_mensaje_en timestamptz,
  unique (store_id, partner_id)
);

create index if not exists partner_conversaciones_dueno_idx
  on public.partner_conversaciones (dueno_id);
create index if not exists partner_conversaciones_partner_idx
  on public.partner_conversaciones (partner_id);

create table if not exists public.partner_mensajes (
  id              uuid primary key default gen_random_uuid(),
  conversacion_id uuid not null references public.partner_conversaciones(id) on delete cascade,
  autor_id        uuid not null references public.profiles(id) on delete cascade,
  cuerpo          text not null,
  creado_en       timestamptz not null default now(),
  leido_en        timestamptz,
  -- Si es una invitacion formal, cual. El mensaje sobrevive al acuerdo.
  acuerdo_id      uuid references public.partner_acuerdos(id) on delete set null,
  constraint partner_mensaje_no_vacio  check (length(trim(cuerpo)) > 0),
  constraint partner_mensaje_no_enorme check (length(cuerpo) <= 1000)
);

create index if not exists partner_mensajes_hilo_idx
  on public.partner_mensajes (conversacion_id, creado_en);
create index if not exists partner_mensajes_sin_leer_idx
  on public.partner_mensajes (conversacion_id, autor_id) where leido_en is null;

-- Cerradas: ninguna tabla se toca desde la app.
alter table public.partner_perfiles       enable row level security;
alter table public.partner_disponibilidad enable row level security;
alter table public.partner_acuerdos       enable row level security;
alter table public.partner_compromisos    enable row level security;
alter table public.partner_conversaciones enable row level security;
alter table public.partner_mensajes       enable row level security;

revoke all on public.partner_perfiles, public.partner_disponibilidad,
              public.partner_acuerdos, public.partner_compromisos,
              public.partner_conversaciones, public.partner_mensajes
  from anon, authenticated;

-- Los avisos de un acuerdo se van con el acuerdo.
alter table public.notifications drop constraint if exists notifications_acuerdo_fk;
alter table public.notifications add constraint notifications_acuerdo_fk
  foreign key (acuerdo_id) references public.partner_acuerdos(id) on delete cascade;
create index if not exists notifications_acuerdo_idx
  on public.notifications (acuerdo_id) where acuerdo_id is not null;

-- ----------------------------------------------------------------------------
-- 2 · La foto: bucket privado
-- ----------------------------------------------------------------------------
-- Una foto tipo carnet. Privado: se lee con URL firmada, y solo la ve su dueña
-- o dueño y quien tiene un local activo (los que pueden contratar).
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('partners', 'partners', false, 5242880,
        array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

create or replace function public.partners_tengo_local_activo()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.stores s
     where s.owner_id = (select auth.uid()) and s.is_active
  );
$$;

drop policy if exists partners_foto_lectura on storage.objects;
create policy partners_foto_lectura
  on storage.objects for select to authenticated
  using (
    bucket_id = 'partners'
    and (
      (storage.foldername(name))[1] = (select auth.uid())::text
      or public.partners_tengo_local_activo()
    )
  );

drop policy if exists partners_foto_subir on storage.objects;
create policy partners_foto_subir
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'partners'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

drop policy if exists partners_foto_actualizar on storage.objects;
create policy partners_foto_actualizar
  on storage.objects for update to authenticated
  using (
    bucket_id = 'partners'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  )
  with check (
    bucket_id = 'partners'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

drop policy if exists partners_foto_borrar on storage.objects;
create policy partners_foto_borrar
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'partners'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

-- ----------------------------------------------------------------------------
-- 3 · Piezas internas: fechas, horas y textos
-- ----------------------------------------------------------------------------
-- Hoy, en Bolivia.
create or replace function public.partners_hoy(p_ahora timestamptz)
returns date
language sql
stable
set search_path = public
as $$
  select (p_ahora at time zone 'America/La_Paz')::date;
$$;

-- La primera fecha >= p_desde que cae en ese dia de la semana (1 = lunes).
create or replace function public.partners_primer_dia(p_desde date, p_dia integer)
returns date
language sql
immutable
as $$
  select p_desde + ((p_dia - extract(isodow from p_desde)::integer + 7) % 7);
$$;

-- La ultima fecha <= p_hasta que cae en ese dia de la semana.
create or replace function public.partners_ultimo_dia(p_hasta date, p_dia integer)
returns date
language sql
immutable
as $$
  select p_hasta - ((extract(isodow from p_hasta)::integer - p_dia + 7) % 7);
$$;

-- Las filas de compromisos de un acuerdo: un dia de la semana con sus fechas
-- recortadas a la primera y ultima vez que ese dia existe en [inicio, fin].
-- Un dia que no cae en el rango no tiene fila.
create or replace function public.partners_filas_acuerdo(
  p_inicio date, p_fin date, p_dias smallint[]
)
returns table (dia smallint, vigencia daterange)
language sql
immutable
set search_path = public
as $$
  select d::smallint,
         case when p_fin is null
              then daterange(x.primero, null, '[)')
              else daterange(x.primero, x.ultimo, '[]') end
    from unnest(p_dias) d
   cross join lateral (
     select public.partners_primer_dia(p_inicio, d) as primero,
            case when p_fin is null then null
                 else public.partners_ultimo_dia(p_fin, d) end as ultimo
   ) x
   where p_fin is null or x.primero <= x.ultimo;
$$;

create or replace function public.partners_horas(p_horas int4multirange)
returns integer
language sql
immutable
as $$
  select coalesce((select sum(upper(r) - lower(r))::integer from unnest(p_horas) r), 0);
$$;

-- [[8,13],[15,18]]: lo mismo que la lista de Intervalo(desde, hasta) de la app.
create or replace function public.partners_tramos(p_horas int4multirange)
returns jsonb
language sql
immutable
as $$
  select coalesce(
    (select jsonb_agg(jsonb_build_array(lower(r), upper(r)) order by lower(r))
       from unnest(p_horas) r),
    '[]'::jsonb);
$$;

-- Lo libre ese dia: lo declarado menos lo comprometido en esa fecha.
create or replace function public.partners_libres(p_partner uuid, p_fecha date)
returns int4multirange
language sql
stable
set search_path = public
as $$
  select coalesce(
           (select d.horas from public.partner_disponibilidad d
             where d.partner_id = p_partner
               and d.dia_semana = extract(isodow from p_fecha)::integer),
           '{}'::int4multirange)
       - coalesce(
           (select range_agg(c.horas) from public.partner_compromisos c
             where c.partner_id = p_partner
               and c.dia_semana = extract(isodow from p_fecha)::integer
               and c.vigencia @> p_fecha),
           '{}'::int4multirange);
$$;

-- Un acuerdo aceptado cae en esa fecha (dia de la semana y rango reales).
create or replace function public.partners_acuerdo_cubre(p_acuerdo uuid, p_fecha date)
returns boolean
language sql
stable
set search_path = public
as $$
  select exists (
    select 1 from public.partner_compromisos c
     where c.acuerdo_id = p_acuerdo
       and c.dia_semana = extract(isodow from p_fecha)::integer
       and c.vigencia @> p_fecha);
$$;

-- Lo que se ve: un aceptado cuya fecha de fin ya paso terminó, y una
-- invitacion cuya fecha de fin ya paso sin responder se da por cancelada.
create or replace function public.partners_estado_visible(
  p_estado text, p_fin date, p_hoy date
)
returns text
language sql
immutable
as $$
  select case
           when p_estado = 'aceptada' and p_fin is not null and p_fin < p_hoy
             then 'finalizada'
           when p_estado = 'invitada' and p_fin is not null and p_fin < p_hoy
             then 'cancelada'
           else p_estado
         end;
$$;

create or replace function public.partners_primer_nombre(p_user uuid)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(
    nullif(split_part(btrim(regexp_replace(
      (select full_name from public.profiles where id = p_user), '\s+', ' ', 'g')), ' ', 1), ''),
    'El Partner');
$$;

-- "Lunes y martes, 08:00 a 12:00"
create or replace function public.partners_resumen(
  p_dias smallint[], p_desde integer, p_hasta integer
)
returns text
language plpgsql
immutable
as $$
declare
  v_nombres constant text[] := array['lunes', 'martes', 'miércoles', 'jueves',
                                     'viernes', 'sábado', 'domingo'];
  v_lista   text[];
  v_texto   text;
  v_n       integer;
begin
  select array_agg(v_nombres[d] order by d) into v_lista from unnest(p_dias) d;
  v_n := coalesce(cardinality(v_lista), 0);
  if v_n = 0 then
    v_texto := '';
  elsif v_n = 1 then
    v_texto := v_lista[1];
  else
    v_texto := array_to_string(v_lista[1:v_n - 1], ', ') || ' y ' || v_lista[v_n];
  end if;
  return upper(left(v_texto, 1)) || substr(v_texto, 2) || ', '
         || lpad(p_desde::text, 2, '0') || ':00 a ' || lpad(p_hasta::text, 2, '0') || ':00';
end;
$$;

-- Lo que declara el Partner, validado: {"1": [[8,12],[15,18]], "3": [[8,12]]}.
-- Una fila por dia, con los tramos que se tocan ya unidos. Un dia sin tramos
-- no sale. Horas enteras entre las 6 y las 22.
create or replace function public.partners_leer_disponibilidad(p_disp jsonb)
returns table (dia smallint, horas int4multirange)
language plpgsql
stable
set search_path = public
as $$
declare
  v_clave text;
  v_valor jsonb;
  v_tramo jsonb;
  v_desde numeric;
  v_hasta numeric;
  v_multi int4multirange;
begin
  if p_disp is null or p_disp = 'null'::jsonb then
    return;
  end if;
  if jsonb_typeof(p_disp) <> 'object' then
    raise exception 'DISPONIBILIDAD_INVALIDA' using errcode = '22023';
  end if;

  for v_clave, v_valor in select e.key, e.value from jsonb_each(p_disp) e loop
    if v_clave !~ '^[1-7]$' or jsonb_typeof(v_valor) <> 'array' then
      raise exception 'DISPONIBILIDAD_INVALIDA' using errcode = '22023';
    end if;
    v_multi := '{}'::int4multirange;
    for v_tramo in select t.value from jsonb_array_elements(v_valor) t loop
      if jsonb_typeof(v_tramo) <> 'array'
         or jsonb_array_length(v_tramo) <> 2
         or jsonb_typeof(v_tramo -> 0) <> 'number'
         or jsonb_typeof(v_tramo -> 1) <> 'number' then
        raise exception 'DISPONIBILIDAD_INVALIDA' using errcode = '22023';
      end if;
      v_desde := (v_tramo ->> 0)::numeric;
      v_hasta := (v_tramo ->> 1)::numeric;
      if v_desde <> trunc(v_desde) or v_hasta <> trunc(v_hasta)
         or v_desde < 6 or v_hasta > 22 or v_desde >= v_hasta then
        raise exception 'HORARIO_INVALIDO' using errcode = '22023';
      end if;
      v_multi := v_multi + int4multirange(int4range(v_desde::integer, v_hasta::integer));
    end loop;
    if not isempty(v_multi) then
      dia := v_clave::smallint;
      horas := v_multi;
      return next;
    end if;
  end loop;
end;
$$;

-- La puerta de todo lo que hace un dueño de local: que sea suyo y este activo.
create or replace function public.partners_exigir_dueno(p_local uuid)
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
                  where s.id = p_local and s.owner_id = auth.uid() and s.is_active) then
    raise exception 'LOCAL_AJENO' using errcode = '42501';
  end if;
end;
$$;

-- Lo que viene de las jornadas (20261203130400_partners_jornadas.sql lo
-- reemplaza): hasta que existan, nadie tiene jornadas ni valoraciones.
create or replace function public.partners_reputacion(p_partner uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object('jornadas', 0, 'valoraciones', null);
$$;

create or replace function public.partners_jornada_id(p_acuerdo uuid, p_hoy date)
returns uuid
language sql
stable
security definer
set search_path = public
as $$
  select null::uuid;
$$;

create or replace function public.partners_jornada_abierta_hoy(p_acuerdo uuid, p_hoy date)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select false;
$$;

-- ----------------------------------------------------------------------------
-- 4 · Piezas internas: como se ven las cosas (jsonb, como los modelos de la app)
-- ----------------------------------------------------------------------------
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
    'estado_visible', public.partners_estado_visible(a.estado, a.fin, p_hoy),
    'creado_en', a.created_at,
    'conversacion_id', (select c.id from public.partner_conversaciones c
                         where c.store_id = a.store_id and c.partner_id = a.partner_id),
    'jornada_hoy_id', public.partners_jornada_id(a.id, p_hoy)
  );
$$;

-- El perfil de un Partner con su disponibilidad y lo libre de los proximos
-- siete dias. p_reputacion agrega las jornadas hechas y las valoraciones: solo
-- para el dueño de un local; el Partner nunca las recibe.
create or replace function public.partners_perfil_json(
  p_partner uuid, p_hoy date, p_reputacion boolean
)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  with dias as (
    select (p_hoy + g) as fecha,
           public.partners_libres(p_partner, p_hoy + g) as libres
      from generate_series(0, 6) g
  )
  select jsonb_build_object(
           'id', pp.user_id,
           'nombre', pr.full_name,
           'carrera', ca.name,
           'foto_path', pp.foto_path,
           'presentacion', pp.presentacion,
           'experiencia', pp.experiencia,
           'habilidades', to_jsonb(pp.habilidades),
           'otras_habilidades', pp.otras_habilidades,
           'pago_diario_bs', pp.pago_diario_bs,
           'disponibilidad', coalesce(
             (select jsonb_object_agg(d.dia_semana::text, public.partners_tramos(d.horas))
                from public.partner_disponibilidad d where d.partner_id = pp.user_id),
             '{}'::jsonb),
           'libres', (select jsonb_agg(jsonb_build_object(
                               'fecha', x.fecha,
                               'tramos', public.partners_tramos(x.libres))
                             order by x.fecha)
                        from dias x),
           'horas_libres_semana', (select coalesce(sum(public.partners_horas(x.libres)), 0)::integer
                                     from dias x)
         )
         || case when p_reputacion then public.partners_reputacion(pp.user_id)
                 else '{}'::jsonb end
    from public.partner_perfiles pp
    join public.profiles pr on pr.id = pp.user_id
    left join public.careers ca on ca.id = pr.career_id
   where pp.user_id = p_partner;
$$;

-- La conversacion entre un local y un Partner: la que ya existe o una nueva.
create or replace function public.partners_conversacion(
  p_store uuid, p_partner uuid, p_ahora timestamptz
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
begin
  insert into public.partner_conversaciones (store_id, dueno_id, partner_id,
                                             creada_en, ultimo_mensaje_en)
  select s.id, s.owner_id, p_partner, p_ahora, p_ahora
    from public.stores s where s.id = p_store
  on conflict (store_id, partner_id)
    do update set ultimo_mensaje_en = excluded.ultimo_mensaje_en
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function public.partners_poner_mensaje(
  p_conv uuid, p_autor uuid, p_cuerpo text, p_acuerdo uuid, p_ahora timestamptz
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
begin
  insert into public.partner_mensajes (conversacion_id, autor_id, cuerpo, creado_en,
                                       acuerdo_id)
  values (p_conv, p_autor, p_cuerpo, p_ahora, p_acuerdo)
  returning id into v_id;
  update public.partner_conversaciones
     set ultimo_mensaje_en = p_ahora
   where id = p_conv;
  return v_id;
end;
$$;

-- Al terminar un acuerdo, sus horas vuelven a quedar libres: los compromisos
-- que no empezaron se borran y los demas se recortan hasta ayer (o hasta hoy,
-- si la jornada de hoy ya esta abierta: no se le quita el dia a quien ya
-- esta vendiendo).
create or replace function public.partners_terminar_compromisos(
  p_acuerdo uuid, p_ahora timestamptz
)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_hoy  date := public.partners_hoy(p_ahora);
  v_tope date;
begin
  v_tope := case when public.partners_jornada_abierta_hoy(p_acuerdo, v_hoy)
                 then v_hoy else v_hoy - 1 end;

  delete from public.partner_compromisos c
   where c.acuerdo_id = p_acuerdo and lower(c.vigencia) > v_tope;

  update public.partner_compromisos c
     set vigencia = daterange(lower(c.vigencia),
                              public.partners_ultimo_dia(v_tope, c.dia_semana), '[]')
   where c.acuerdo_id = p_acuerdo
     and (upper_inf(c.vigencia) or upper(c.vigencia) - 1 > v_tope);
end;
$$;

-- ----------------------------------------------------------------------------
-- 5 · Lo que ve el Partner: su estado
-- ----------------------------------------------------------------------------
-- {inscrito, hoy, perfil (sin valoraciones), acuerdos, jornada_hoy}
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
    'perfil', public.partners_perfil_json(v_uid, v_hoy, false),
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

create or replace function public.partners_mi_estado()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select public.partners_mi_estado_en(now());
$$;

-- ----------------------------------------------------------------------------
-- 6 · Inscribirse y guardar la disponibilidad
-- ----------------------------------------------------------------------------
-- Cambia lo que el Partner declara. NO deja quitar horas ya comprometidas:
-- devuelve los acuerdos que quedarian afuera y, si hay alguno, no guarda nada.
-- Una lista vacia quiere decir que se guardo.
create or replace function public.partners_guardar_disponibilidad_en(
  p_disp jsonb, p_ahora timestamptz
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid       uuid := auth.uid();
  v_hoy       date := public.partners_hoy(p_ahora);
  v_conflictos jsonb;
begin
  if v_uid is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;

  -- Lo que llega se valida entero antes de tocar nada.
  perform count(*) from public.partners_leer_disponibilidad(p_disp);

  -- El mismo bloqueo que toman invitar y responder: lo que se declara y lo
  -- que se acepta no se cruzan.
  perform 1 from public.partner_perfiles pp where pp.user_id = v_uid for update;
  if not found then
    raise exception 'NO_INSCRITO' using errcode = '22023';
  end if;

  select coalesce(jsonb_agg(public.partners_acuerdo_json(a, v_hoy) order by a.created_at),
                  '[]'::jsonb)
    into v_conflictos
    from public.partner_acuerdos a
   where a.partner_id = v_uid
     and a.estado = 'aceptada'
     and exists (
       select 1 from public.partner_compromisos c
        where c.acuerdo_id = a.id
          and (upper_inf(c.vigencia) or upper(c.vigencia) > v_hoy)
          and not (c.horas <@ coalesce(
                     (select n.horas from public.partners_leer_disponibilidad(p_disp) n
                       where n.dia = c.dia_semana),
                     '{}'::int4multirange)));

  if jsonb_array_length(v_conflictos) = 0 then
    delete from public.partner_disponibilidad where partner_id = v_uid;
    insert into public.partner_disponibilidad (partner_id, dia_semana, horas)
    select v_uid, n.dia, n.horas from public.partners_leer_disponibilidad(p_disp) n;
    update public.partner_perfiles set updated_at = p_ahora where user_id = v_uid;
  end if;

  return v_conflictos;
end;
$$;

create or replace function public.partners_guardar_disponibilidad(p_disp jsonb)
returns jsonb
language sql
security definer
set search_path = public
as $$
  select public.partners_guardar_disponibilidad_en(p_disp, now());
$$;

-- Solo estudiantes con el registro completo. Si ya estaba inscrito, esto
-- cambia su perfil (y su disponibilidad, con las mismas reglas de arriba).
create or replace function public.partners_inscribirme(
  p_foto_path       text,
  p_presentacion    text,
  p_experiencia     text,
  p_habilidades     text[],
  p_otras           text,
  p_pago            numeric,
  p_disponibilidad  jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid       uuid := auth.uid();
  v_perfil    public.profiles%rowtype;
  v_pres      text := btrim(coalesce(p_presentacion, ''));
  v_exp       text := btrim(coalesce(p_experiencia, ''));
  v_otras     text := btrim(coalesce(p_otras, ''));
  v_hab       text[];
  v_conflictos jsonb;
begin
  if v_uid is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;

  select * into v_perfil from public.profiles where id = v_uid;
  if not found or v_perfil.tipo_cuenta <> 'estudiante' then
    raise exception 'SOLO_ESTUDIANTES' using errcode = '42501';
  end if;
  if not v_perfil.onboarding_completed then
    raise exception 'REGISTRO_INCOMPLETO' using errcode = '42501';
  end if;

  if length(v_pres) not between 1 and 240 then
    raise exception 'PRESENTACION_INVALIDA' using errcode = '22023';
  end if;
  if length(v_exp) > 240 then
    raise exception 'EXPERIENCIA_INVALIDA' using errcode = '22023';
  end if;
  if length(v_otras) > 80 then
    raise exception 'OTRAS_INVALIDAS' using errcode = '22023';
  end if;
  if public.termino_ofensivo(concat_ws(' ', v_pres, v_exp, v_otras)) is not null then
    raise exception 'CONTENIDO_NO_PERMITIDO' using errcode = '22023';
  end if;

  select array_agg(distinct lower(btrim(h)) order by lower(btrim(h)))
    into v_hab from unnest(coalesce(p_habilidades, '{}')) h;
  if v_hab is null
     or not (v_hab <@ array['ventas', 'comunicacion', 'atencion', 'marketing',
                            'publicidad', 'videos', 'redes']::text[]) then
    raise exception 'HABILIDADES_INVALIDAS' using errcode = '22023';
  end if;

  if p_pago is null or p_pago <= 0 or p_pago > 1000 then
    raise exception 'PAGO_INVALIDO' using errcode = '22023';
  end if;

  if not exists (select 1 from public.partners_leer_disponibilidad(p_disponibilidad)) then
    raise exception 'SIN_DISPONIBILIDAD' using errcode = '22023';
  end if;

  -- La foto: en su carpeta y subida de verdad.
  if p_foto_path is null
     or length(p_foto_path) > 200
     or left(p_foto_path, length(v_uid::text) + 1) <> v_uid::text || '/'
     or not exists (select 1 from storage.objects o
                     where o.bucket_id = 'partners' and o.name = p_foto_path) then
    raise exception 'FOTO_INVALIDA' using errcode = '22023';
  end if;

  insert into public.partner_perfiles (user_id, foto_path, presentacion, experiencia,
                                       habilidades, otras_habilidades, pago_diario_bs)
  values (v_uid, p_foto_path, v_pres, v_exp, v_hab, v_otras, round(p_pago, 2))
  on conflict (user_id) do update
    set foto_path         = excluded.foto_path,
        presentacion      = excluded.presentacion,
        experiencia       = excluded.experiencia,
        habilidades       = excluded.habilidades,
        otras_habilidades = excluded.otras_habilidades,
        pago_diario_bs    = excluded.pago_diario_bs,
        activo            = true,
        updated_at        = now();

  v_conflictos := public.partners_guardar_disponibilidad_en(p_disponibilidad, now());
  if jsonb_array_length(v_conflictos) > 0 then
    -- Todo o nada: el insert de arriba se deshace con este error.
    raise exception 'DISPONIBILIDAD_COMPROMETIDA' using errcode = '22023';
  end if;

  return public.partners_mi_estado_en(now());
end;
$$;

-- ----------------------------------------------------------------------------
-- 7 · Invitar
-- ----------------------------------------------------------------------------
-- El dueño de un local invita a un Partner. Devuelve el id del acuerdo.
-- Errores: LOCAL_AJENO, ES_TU_LOCAL, NO_ES_PARTNER, SIN_DIAS, FECHAS,
-- INICIO_PASADO, FUERA_DE_HORARIO, CHOCA, DEMASIADAS_INVITACIONES, PAGO_INVALIDO.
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

  if (select count(*) from public.partner_acuerdos a
       where a.store_id = p_local and a.estado = 'invitada'
         and (a.fin is null or a.fin >= v_hoy)) >= 10 then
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

create or replace function public.partners_invitar(
  p_local   uuid,
  p_partner uuid,
  p_inicio  date,
  p_fin     date,
  p_dias    smallint[],
  p_desde   integer,
  p_hasta   integer,
  p_pago    numeric
)
returns uuid
language sql
security definer
set search_path = public
as $$
  select public.partners_invitar_en(p_local, p_partner, p_inicio, p_fin, p_dias,
                                    p_desde, p_hasta, p_pago, now());
$$;

-- ----------------------------------------------------------------------------
-- 8 · Responder, cancelar y terminar
-- ----------------------------------------------------------------------------
-- Solo el Partner, solo una invitacion. Aceptar revisa de nuevo que quepa
-- (entre la invitacion y la respuesta pudo aceptar otra) y guarda los
-- compromisos desde HOY: lo que ya paso no cuenta. Errores: SIN_PERMISO,
-- ESTADO_INVALIDO, VENCIDA, FUERA_DE_HORARIO, CHOCA.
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

create or replace function public.partners_responder(p_acuerdo uuid, p_acepta boolean)
returns jsonb
language sql
security definer
set search_path = public
as $$
  select public.partners_responder_en(p_acuerdo, p_acepta, now());
$$;

-- El Partner cancela una colaboracion aceptada.
create or replace function public.partners_cancelar_en(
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
  v_dueno uuid;
begin
  if v_uid is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;
  select * into v_a from public.partner_acuerdos where id = p_acuerdo for update;
  if not found then
    raise exception 'ACUERDO_INEXISTENTE' using errcode = '22023';
  end if;
  if v_a.partner_id <> v_uid then
    raise exception 'SIN_PERMISO' using errcode = '42501';
  end if;
  if v_a.estado <> 'aceptada' then
    raise exception 'ESTADO_INVALIDO' using errcode = '22023';
  end if;

  update public.partner_acuerdos
     set estado = 'cancelada', terminado_por = v_uid
   where id = v_a.id
  returning * into v_a;
  perform public.partners_terminar_compromisos(v_a.id, p_ahora);

  select s.owner_id into v_dueno from public.stores s where s.id = v_a.store_id;
  perform public.avisar_con_clave(
    v_dueno, 'partners:fin:' || v_a.id, 'partners_respuesta',
    public.partners_primer_nombre(v_uid) || ' canceló la colaboración',
    public.partners_resumen(v_a.dias, lower(v_a.horas), upper(v_a.horas)) || '.',
    v_a.id);

  return public.partners_acuerdo_json(v_a, v_hoy);
end;
$$;

create or replace function public.partners_cancelar(p_acuerdo uuid)
returns jsonb
language sql
security definer
set search_path = public
as $$
  select public.partners_cancelar_en(p_acuerdo, now());
$$;

-- El local termina una colaboracion aceptada.
create or replace function public.partners_terminar_en(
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
  if v_a.estado <> 'aceptada' then
    raise exception 'ESTADO_INVALIDO' using errcode = '22023';
  end if;

  update public.partner_acuerdos
     set estado = 'finalizada', terminado_por = v_uid
   where id = v_a.id
  returning * into v_a;
  perform public.partners_terminar_compromisos(v_a.id, p_ahora);

  select s.name into v_local from public.stores s where s.id = v_a.store_id;
  perform public.avisar_con_clave(
    v_a.partner_id, 'partners:fin:' || v_a.id, 'partners_respuesta',
    v_local || ' terminó la colaboración',
    public.partners_resumen(v_a.dias, lower(v_a.horas), upper(v_a.horas)) || '.',
    v_a.id);

  return public.partners_acuerdo_json(v_a, v_hoy);
end;
$$;

create or replace function public.partners_terminar(p_acuerdo uuid)
returns jsonb
language sql
security definer
set search_path = public
as $$
  select public.partners_terminar_en(p_acuerdo, now());
$$;

-- ----------------------------------------------------------------------------
-- 9 · Lo que ve el local
-- ----------------------------------------------------------------------------
-- Los acuerdos del local, los mas nuevos primero.
create or replace function public.partners_del_local_en(
  p_local uuid, p_ahora timestamptz
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_hoy date := public.partners_hoy(p_ahora);
begin
  perform public.partners_exigir_dueno(p_local);
  return coalesce(
    (select jsonb_agg(public.partners_acuerdo_json(a, v_hoy) order by a.created_at desc)
       from public.partner_acuerdos a
      where a.id in (select x.id from public.partner_acuerdos x
                      where x.store_id = p_local
                      order by x.created_at desc limit 200)),
    '[]'::jsonb);
end;
$$;

create or replace function public.partners_del_local(p_local uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select public.partners_del_local_en(p_local, now());
$$;

-- Los Partners que ese local puede contratar: quien llama no aparece, y van
-- primero los que mas horas libres tienen esta semana. Maximo 200.
create or replace function public.partners_directorio_en(
  p_local uuid, p_ahora timestamptz
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_hoy date := public.partners_hoy(p_ahora);
begin
  perform public.partners_exigir_dueno(p_local);
  return coalesce(
    (select jsonb_agg(t.j order by t.horas desc, t.nombre)
       from (select y.j,
                    (y.j ->> 'horas_libres_semana')::integer as horas,
                    y.j ->> 'nombre' as nombre
               from (select public.partners_perfil_json(pp.user_id, v_hoy, true) as j
                       from public.partner_perfiles pp
                      where pp.activo and pp.user_id <> auth.uid()) y
              order by 2 desc, 3
              limit 200) t),
    '[]'::jsonb);
end;
$$;

create or replace function public.partners_directorio(p_local uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select public.partners_directorio_en(p_local, now());
$$;

-- Un Partner visto por un local: con sus jornadas y valoraciones.
create or replace function public.partners_perfil_en(
  p_local uuid, p_partner uuid, p_ahora timestamptz
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_perfil jsonb;
begin
  perform public.partners_exigir_dueno(p_local);
  if p_partner = auth.uid() then
    raise exception 'ES_TU_LOCAL' using errcode = '22023';
  end if;
  v_perfil := public.partners_perfil_json(p_partner, public.partners_hoy(p_ahora), true);
  if v_perfil is null
     or not exists (select 1 from public.partner_perfiles pp
                     where pp.user_id = p_partner and pp.activo) then
    raise exception 'NO_ES_PARTNER' using errcode = '22023';
  end if;
  return v_perfil;
end;
$$;

create or replace function public.partners_perfil(p_local uuid, p_partner uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select public.partners_perfil_en(p_local, p_partner, now());
$$;

-- Un acuerdo, para sus dos partes.
create or replace function public.partners_acuerdo_en(
  p_acuerdo uuid, p_ahora timestamptz
)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_a public.partner_acuerdos%rowtype;
begin
  if auth.uid() is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;
  select * into v_a from public.partner_acuerdos where id = p_acuerdo;
  if not found then
    raise exception 'ACUERDO_INEXISTENTE' using errcode = '22023';
  end if;
  if v_a.partner_id <> auth.uid()
     and not exists (select 1 from public.stores s
                      where s.id = v_a.store_id and s.owner_id = auth.uid()) then
    raise exception 'SIN_PERMISO' using errcode = '42501';
  end if;
  return public.partners_acuerdo_json(v_a, public.partners_hoy(p_ahora));
end;
$$;

create or replace function public.partners_acuerdo(p_acuerdo uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select public.partners_acuerdo_en(p_acuerdo, now());
$$;

-- La insignia publica: de esos locales, los que tienen un Partner vigente
-- (aceptado y sin pasar su fecha de fin). Hasta 500.
create or replace function public.locales_con_partner_en(
  p_locales uuid[], p_ahora timestamptz
)
returns setof uuid
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_hoy date := public.partners_hoy(p_ahora);
begin
  if auth.uid() is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;
  if coalesce(cardinality(p_locales), 0) > 500 then
    raise exception 'DEMASIADOS_LOCALES' using errcode = '22023';
  end if;
  return query
    select distinct a.store_id
      from public.partner_acuerdos a
     where a.store_id = any (coalesce(p_locales, '{}'))
       and a.estado = 'aceptada'
       and (a.fin is null or a.fin >= v_hoy);
end;
$$;

create or replace function public.locales_con_partner(p_locales uuid[])
returns setof uuid
language sql
stable
security definer
set search_path = public
as $$
  select * from public.locales_con_partner_en(p_locales, now());
$$;

-- ----------------------------------------------------------------------------
-- 10 · Permisos
-- ----------------------------------------------------------------------------
-- Todo lo nuevo se cierra; despues se abre solo lo que llama la app. Las
-- funciones se ejecutan por PUBLIC si no se cierran: solo se cierran las que
-- todavia tienen los permisos de fabrica (proacl nulo), asi lo que ya se
-- abrio en otra migracion no se vuelve a tocar.
do $$
declare
  v_f record;
begin
  for v_f in
    select p.oid::regprocedure as firma
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public'
       and (p.proname like 'partners\_%' or p.proname = 'locales_con_partner'
            or p.proname = 'locales_con_partner_en')
       and p.proacl is null
  loop
    execute format('revoke all on function %s from public, anon, authenticated', v_f.firma);
  end loop;
end;
$$;

grant execute on function public.partners_tengo_local_activo() to authenticated;
grant execute on function public.partners_mi_estado() to authenticated;
grant execute on function public.partners_inscribirme(
  text, text, text, text[], text, numeric, jsonb) to authenticated;
grant execute on function public.partners_guardar_disponibilidad(jsonb) to authenticated;
grant execute on function public.partners_invitar(
  uuid, uuid, date, date, smallint[], integer, integer, numeric) to authenticated;
grant execute on function public.partners_responder(uuid, boolean) to authenticated;
grant execute on function public.partners_cancelar(uuid) to authenticated;
grant execute on function public.partners_terminar(uuid) to authenticated;
grant execute on function public.partners_del_local(uuid) to authenticated;
grant execute on function public.partners_directorio(uuid) to authenticated;
grant execute on function public.partners_perfil(uuid, uuid) to authenticated;
grant execute on function public.partners_acuerdo(uuid) to authenticated;
grant execute on function public.locales_con_partner(uuid[]) to authenticated;

-- ----------------------------------------------------------------------------
-- 11 · Pruebas: si algo no da lo esperado, no se aplica nada
-- ----------------------------------------------------------------------------
-- Los mismos casos de Frontend/test/herramientas_comerciales_test.dart. El
-- reloj de las pruebas es el jueves 3 de diciembre de 2026, 10:00 en La Paz,
-- como en ese test. Los datos de prueba se crean dentro de un bloque que
-- termina lanzando PRUEBAS_OK: eso deshace todo lo que crearon.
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

-- Lo libre de ese dia, como lo ve la app: [[12, 13]].
create or replace function pg_temp.libres(p_partner uuid, p_fecha date)
returns text language sql as $$
  select public.partners_tramos(public.partners_libres(p_partner, p_fecha))::text;
$$;

do $$
declare
  -- Antes (para dejar a Ana con su acuerdo "de la semana pasada") y hoy.
  v_antes timestamptz := '2026-11-27 10:00-04';
  v_hoy   timestamptz := '2026-12-03 10:00-04';
  v_d1 uuid; v_d2 uuid; v_d3 uuid; v_d4 uuid;
  v_l1 uuid; v_l2 uuid; v_l3 uuid; v_l4 uuid;
  v_ana uuid; v_lucia uuid; v_marco uuid; v_diego uuid; v_sofia uuid; v_upsa uuid;
  v_a_ana uuid; v_a1 uuid; v_a2 uuid; v_a3 uuid; v_a4 uuid;
  v_json jsonb;
  v_total integer;
begin
  begin
    v_d1 := pg_temp.nuevo('Dueno Uno');   v_l1 := pg_temp.nuevo_local(v_d1, 'Saltenas Dona Rosa');
    v_d2 := pg_temp.nuevo('Dueno Dos');   v_l2 := pg_temp.nuevo_local(v_d2, 'Cafe Altura');
    v_d3 := pg_temp.nuevo('Dueno Tres');  v_l3 := pg_temp.nuevo_local(v_d3, 'Dulce Campus');
    v_d4 := pg_temp.nuevo('Dueno Cuatro'); v_l4 := pg_temp.nuevo_local(v_d4, 'Local Cuatro');
    v_ana := pg_temp.nuevo('Ana Rojas');    v_lucia := pg_temp.nuevo('Lucia Mendez');
    v_marco := pg_temp.nuevo('Marco Suarez'); v_diego := pg_temp.nuevo('Diego Vargas');
    v_sofia := pg_temp.nuevo('Sofia Prado');  v_upsa := pg_temp.nuevo('Docente Upsa');

    -- --- Inscribirse ---------------------------------------------------------
    raise notice '--- Inscribirse';
    perform pg_temp.como(v_ana);
    perform public.partners_inscribirme(
      v_ana || '/foto.jpg', 'Me gusta el trato con la gente', 'Vendi en la feria',
      array['ventas', 'atencion', 'comunicacion'], '', 60,
      '{"1":[[8,13]],"2":[[8,13]],"3":[[8,13]],"5":[[8,13]]}');
    perform pg_temp.como(v_lucia);
    perform public.partners_inscribirme(
      v_lucia || '/foto.jpg', 'Te ayudo a vender', '', array['videos', 'redes'],
      'Edicion en Canva', 45,
      '{"1":[[9,12]],"2":[[9,12]],"3":[[9,12]],"4":[[9,12]],"5":[[9,12]]}');
    perform pg_temp.como(v_marco);
    perform public.partners_inscribirme(
      v_marco || '/foto.jpg', 'Conozco la caja', '', array['ventas'], '', 80,
      '{"5":[[8,18]],"6":[[8,18]]}');
    perform pg_temp.como(v_diego);
    perform public.partners_inscribirme(
      v_diego || '/foto.jpg', 'Busco experiencia', '', array['marketing', 'redes'], '', 55,
      '{"2":[[14,19]],"4":[[14,19]]}');
    perform pg_temp.como(v_sofia);
    perform public.partners_inscribirme(
      v_sofia || '/foto.jpg', 'Sofia', '', array['ventas'], '', 50, '{"1":[[9,12]]}');
    perform pg_temp.afirmar(
      public.partners_mi_estado() -> 'perfil' ->> 'nombre' = 'Sofia Prado'
      and (public.partners_mi_estado() ->> 'inscrito')::boolean,
      'Cada Partner ve su perfil');
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select count(*) from public.partner_perfiles) = 5,
      'Cinco Partners inscritos');

    -- Ana tiene su colaboracion "de la semana pasada": lunes y martes de 8 a 12,
    -- cada semana, desde el lunes 30 de noviembre.
    perform pg_temp.como_interno(v_d1);
    v_a_ana := public.partners_invitar_en(
      v_l1, v_ana, '2026-11-30', null, array[1, 2]::smallint[], 8, 12, 60, v_antes);
    perform pg_temp.como_interno(v_ana);
    perform public.partners_responder_en(v_a_ana, true, v_antes);
    perform pg_temp.como_admin();

    raise notice '--- Disponibilidad y acuerdos';
    perform pg_temp.afirmar(
      pg_temp.libres(v_ana, '2026-12-07') = '[[12, 13]]'
      and pg_temp.libres(v_ana, '2026-12-08') = '[[12, 13]]',
      'Ana, contratada lunes y martes de 8 a 12, queda libre de 12 a 13 esos dias');
    perform pg_temp.afirmar(
      pg_temp.libres(v_ana, '2026-12-09') = '[[8, 13]]',
      'El miercoles sigue libre de 8 a 13');
    perform pg_temp.afirmar(
      pg_temp.libres(v_ana, '2026-12-03') = '[]',
      'El jueves no lo declaro: no hay horas libres');
    perform pg_temp.como_interno(v_ana);
    v_json := public.partners_mi_estado_en(v_hoy);
    perform pg_temp.afirmar(
      jsonb_array_length(v_json -> 'perfil' -> 'libres') = 7
      and v_json -> 'perfil' -> 'libres' -> 4 ->> 'fecha' = '2026-12-07'
      and v_json -> 'perfil' -> 'libres' -> 4 -> 'tramos' = '[[12, 13]]'::jsonb
      and not (v_json -> 'perfil') ? 'valoraciones',
      'Su estado trae lo libre de los proximos 7 dias y NO trae valoraciones');

    -- No deja contratar a la misma hora dos veces.
    perform pg_temp.como_interno(v_d2);
    perform pg_temp.espera(format(
      'select public.partners_invitar_en(%L, %L, %L, null, array[1]::smallint[], 10, 13, 60, %L)',
      v_l2, v_ana, '2026-12-07', v_hoy), 'CHOCA',
      'Pedir a Ana de 10 a 13 el lunes choca con su acuerdo');
    perform pg_temp.espera(format(
      'select public.partners_invitar_en(%L, %L, %L, null, array[4]::smallint[], 8, 12, 60, %L)',
      v_l2, v_ana, '2026-12-07', v_hoy), 'FUERA_DE_HORARIO',
      'El jueves esta fuera de lo que declaro');
    perform public.partners_invitar_en(
      v_l2, v_ana, '2026-12-07', null, array[1]::smallint[], 12, 13, 60, v_hoy);
    perform public.partners_invitar_en(
      v_l2, v_ana, '2026-12-07', null, array[3]::smallint[], 8, 12, 60, v_hoy);
    perform pg_temp.afirmar(true, 'De 12 a 13 el lunes, y el miercoles de 8 a 12, si caben');

    -- Si dos invitaciones chocan, solo se puede aceptar una.
    perform pg_temp.como_interno(v_d2);
    v_a1 := public.partners_invitar_en(
      v_l2, v_diego, '2026-12-08', null, array[2]::smallint[], 15, 17, 55, v_hoy);
    perform pg_temp.como_interno(v_d3);
    v_a2 := public.partners_invitar_en(
      v_l3, v_diego, '2026-12-08', null, array[2]::smallint[], 16, 18, 55, v_hoy);
    perform pg_temp.como_interno(v_diego);
    perform public.partners_responder_en(v_a1, true, v_hoy);
    perform pg_temp.espera(format(
      'select public.partners_responder_en(%L, true, %L)', v_a2, v_hoy), 'CHOCA',
      'Aceptar la segunda invitacion, que pisa a la primera');
    perform pg_temp.afirmar(
      (select estado from public.partner_acuerdos where id = v_a2) = 'invitada',
      'La segunda queda invitada');

    -- Un acuerdo semanal se repite; uno de un dia no.
    perform pg_temp.como_interno(v_d2);
    v_a3 := public.partners_invitar_en(
      v_l2, v_lucia, '2026-12-07', null, array[1, 3]::smallint[], 9, 11, 45, v_hoy);
    perform pg_temp.como_interno(v_lucia);
    perform public.partners_responder_en(v_a3, true, v_hoy);
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      pg_temp.libres(v_lucia, '2026-12-21') = '[[11, 12]]'
      and pg_temp.libres(v_lucia, '2026-12-23') = '[[11, 12]]'
      and pg_temp.libres(v_lucia, '2026-12-22') = '[[9, 12]]',
      'Semanal: tres semanas despues sigue comprometido (lunes y miercoles de 9 a 11)');
    perform pg_temp.como_interno(v_d2);
    v_a4 := public.partners_invitar_en(
      v_l2, v_marco, '2026-12-04', '2026-12-04', array[5]::smallint[], 8, 12, 80, v_hoy);
    perform pg_temp.como_interno(v_marco);
    perform public.partners_responder_en(v_a4, true, v_hoy);
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      pg_temp.libres(v_marco, '2026-12-04') = '[[12, 18]]'
      and pg_temp.libres(v_marco, '2026-12-11') = '[[8, 18]]',
      'De un dia: el viernes 4 queda de 12 a 18 y el viernes siguiente, libre todo el dia');

    -- El falso choque: lunes del 7 al 8 y lunes del 8 al 20 no se pisan.
    perform pg_temp.como_interno(v_d2);
    v_a1 := public.partners_invitar_en(
      v_l2, v_sofia, '2026-12-07', '2026-12-08', array[1]::smallint[], 9, 11, 50, v_hoy);
    perform pg_temp.como_interno(v_d3);
    v_a2 := public.partners_invitar_en(
      v_l3, v_sofia, '2026-12-08', '2026-12-20', array[1]::smallint[], 9, 11, 50, v_hoy);
    perform pg_temp.como_interno(v_sofia);
    perform public.partners_responder_en(v_a1, true, v_hoy);
    perform public.partners_responder_en(v_a2, true, v_hoy);
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select count(*) from public.partner_compromisos where partner_id = v_sofia) = 2
      and (select vigencia from public.partner_compromisos where acuerdo_id = v_a1)
          = daterange('2026-12-07', '2026-12-07', '[]')
      and (select vigencia from public.partner_compromisos where acuerdo_id = v_a2)
          = daterange('2026-12-14', '2026-12-14', '[]'),
      'El falso choque NO choca: el primero es el lunes 7 y el segundo, el lunes 14');
    perform pg_temp.como_interno(v_d4);
    perform pg_temp.espera(format(
      'select public.partners_invitar_en(%L, %L, %L, null, array[1]::smallint[], 10, 12, 50, %L)',
      v_l4, v_sofia, '2026-12-14', v_hoy), 'CHOCA',
      'Un lunes que si cae en el rango del segundo, si choca');
    perform pg_temp.espera(format(
      'select public.partners_invitar_en(%L, %L, %L, %L, array[1]::smallint[], 9, 11, 50, %L)',
      v_l4, v_sofia, '2026-12-08', '2026-12-08', v_hoy), 'SIN_DIAS',
      'Un rango donde no cae ningun lunes no tiene dias');

    -- El Partner no puede quitar horas comprometidas.
    perform pg_temp.como(v_ana);
    v_json := public.partners_guardar_disponibilidad('{"2":[[8,13]]}');
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      jsonb_array_length(v_json) = 1
      and (select count(*) from public.partner_disponibilidad where partner_id = v_ana) = 4,
      'Quitar el lunes con una colaboracion devuelve el acuerdo y NO guarda nada');
    perform pg_temp.como(v_ana);
    v_json := public.partners_guardar_disponibilidad(
      '{"1":[[8,13]],"2":[[8,13]],"3":[[8,13]],"5":[[8,13]],"6":[[8,12]]}');
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      jsonb_array_length(v_json) = 0
      and (select count(*) from public.partner_disponibilidad where partner_id = v_ana) = 5,
      'Agregar horas si se guarda');

    -- Terminar devuelve las horas y apaga la insignia.
    perform pg_temp.como(v_d1);
    perform pg_temp.afirmar(
      v_l1 in (select public.locales_con_partner(array[v_l1, v_l3, v_l4])),
      'Con un Partner vigente, el local tiene la insignia');
    perform public.partners_terminar(v_a_ana);
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      pg_temp.libres(v_ana, '2026-12-07') = '[[8, 13]]'
      and (select estado from public.partner_acuerdos where id = v_a_ana) = 'finalizada',
      'Terminar libera las horas: el lunes 7 vuelve a estar libre de 8 a 13');
    perform pg_temp.como(v_d1);
    perform pg_temp.afirmar(
      v_l1 not in (select public.locales_con_partner(array[v_l1])),
      'Y se apaga la insignia');
    perform pg_temp.como(v_ana);
    perform pg_temp.afirmar(
      jsonb_array_length(public.partners_guardar_disponibilidad('{}')) = 0,
      'Sin colaboraciones vigentes se puede dejar la disponibilidad vacia');

    -- Los avisos del acuerdo.
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select type::text from public.notifications
        where user_id = v_diego and clave = 'partners:' || (
          select id from public.partner_acuerdos where partner_id = v_diego
           order by created_at limit 1)) = 'partners_invitacion'
      and exists (select 1 from public.notifications
                   where user_id = v_d2 and type = 'partners_respuesta'
                     and acuerdo_id = v_a3 and clave = 'partners:' || v_a3),
      'La invitacion avisa al Partner y la respuesta, al local, ambos con su clave');
    perform pg_temp.afirmar(
      (select count(*) from public.partner_mensajes m
        join public.partner_conversaciones c on c.id = m.conversacion_id
       where c.store_id = v_l2 and c.partner_id = v_lucia) = 2
      and exists (select 1 from public.partner_mensajes where acuerdo_id = v_a3),
      'La invitacion y la respuesta quedan en el chat; la invitacion lleva su acuerdo');

    -- Quien no debe.
    raise notice '--- Quien no debe';
    perform pg_temp.como(v_d1);
    perform pg_temp.espera(format(
      'select public.partners_invitar(%L, %L, %L, null, array[1]::smallint[], 8, 10, 40)',
      v_l1, v_d1, '2026-12-14'), 'ES_TU_LOCAL',
      'El dueño no se invita a si mismo');
    perform pg_temp.espera(format(
      'select public.partners_invitar(%L, %L, %L, null, array[1]::smallint[], 8, 10, 40)',
      v_l2, v_lucia, '2026-12-14'), 'LOCAL_AJENO',
      'No se invita desde el local de otro');
    perform pg_temp.espera(format(
      'select public.partners_invitar(%L, %L, %L, null, array[1]::smallint[], 8, 10, 40)',
      v_l1, v_d3, '2026-12-14'), 'NO_ES_PARTNER',
      'Quien no se inscribio no es Partner');
    perform pg_temp.espera(format(
      'select public.partners_responder(%L, true)', v_a2), 'SIN_PERMISO',
      'El local no puede aceptar por el Partner');
    perform pg_temp.como(v_lucia);
    perform pg_temp.espera(format(
      'select public.partners_terminar(%L)', v_a3), 'SIN_PERMISO',
      'El Partner no termina por el local');
    perform pg_temp.como(v_d2);
    perform pg_temp.espera(format(
      'select public.partners_directorio(%L)', v_l1), 'LOCAL_AJENO',
      'El directorio es solo del dueño del local');

    -- El directorio: sin quien llama, con lo libre, sin comentarios.
    perform pg_temp.como_interno(v_d1);
    v_json := public.partners_directorio_en(v_l1, v_hoy);
    perform pg_temp.afirmar(
      jsonb_array_length(v_json) = 5
      and not exists (select 1 from jsonb_array_elements(v_json) e
                       where e ->> 'id' = v_d1::text)
      and (v_json -> 0 ->> 'horas_libres_semana')::integer
          >= (v_json -> 4 ->> 'horas_libres_semana')::integer
      and (v_json -> 0) ? 'valoraciones',
      'El directorio trae a los 5 Partners, ordenados por horas libres');

    -- Quien se inscribe.
    perform pg_temp.como_admin();
    update public.profiles
       set tipo_cuenta = 'upsa', area_upsa = 'Compras' where id = v_upsa;
    perform pg_temp.como(v_upsa);
    perform pg_temp.espera(format(
      'select public.partners_inscribirme(%L, ''Hola'', '''', array[''ventas''], '''', 40, %L)',
      v_upsa || '/foto.jpg', '{"1":[[8,10]]}'), 'SOLO_ESTUDIANTES',
      'Una cuenta de la UPSA (docentes y personal) no se inscribe');
    perform pg_temp.como(v_d3);
    perform pg_temp.espera(format(
      'select public.partners_inscribirme(%L, ''Hola'', '''', array[''ventas''], '''', 40, %L)',
      v_lucia || '/foto.jpg', '{"1":[[8,10]]}'), 'FOTO_INVALIDA',
      'La foto tiene que estar en la carpeta de quien se inscribe');
    perform pg_temp.espera(format(
      'select public.partners_inscribirme(%L, ''Hola'', '''', array[''ventas''], '''', 40, %L)',
      v_d3 || '/no_existe.jpg', '{"1":[[8,10]]}'), 'FOTO_INVALIDA',
      'Y existir de verdad en el bucket');
    perform pg_temp.como_admin();
    insert into public.terminos_bloqueados (termino) values ('zzprueba')
    on conflict (termino) do nothing;
    perform pg_temp.como(v_d3);
    perform pg_temp.espera(format(
      'select public.partners_inscribirme(%L, ''eres un zzprueba'', '''', array[''ventas''], '''', 40, %L)',
      v_d3 || '/foto.jpg', '{"1":[[8,10]]}'), 'CONTENIDO_NO_PERMITIDO',
      'El filtro de contenido rechaza una presentacion ofensiva');
    perform pg_temp.espera(format(
      'select public.partners_inscribirme(%L, ''Hola'', '''', array[''ventas''], '''', 40, %L)',
      v_d3 || '/foto.jpg', '{"1":[[5,10]]}'), 'HORARIO_INVALIDO',
      'Las horas son entre las 6 y las 22');
    perform pg_temp.espera(format(
      'select public.partners_inscribirme(%L, ''Hola'', '''', array[''cocinar''], '''', 40, %L)',
      v_d3 || '/foto.jpg', '{"1":[[8,10]]}'), 'HABILIDADES_INVALIDAS',
      'Las habilidades son de una lista cerrada');
    perform pg_temp.espera(format(
      'select public.partners_inscribirme(%L, ''Hola'', '''', array[''ventas''], '''', 0, %L)',
      v_d3 || '/foto.jpg', '{"1":[[8,10]]}'), 'PAGO_INVALIDO',
      'El pago es mayor que cero');

    -- Permisos: la app llama a unas, a las internas no.
    raise notice '--- Permisos';
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      has_function_privilege('authenticated', 'public.partners_mi_estado()', 'execute')
      and has_function_privilege('authenticated',
            'public.partners_invitar(uuid,uuid,date,date,smallint[],integer,integer,numeric)',
            'execute')
      and has_function_privilege('authenticated', 'public.partners_responder(uuid,boolean)', 'execute')
      and has_function_privilege('authenticated', 'public.locales_con_partner(uuid[])', 'execute'),
      'La app ejecuta las funciones de Partners');
    perform pg_temp.afirmar(
      not has_function_privilege('authenticated',
            'public.partners_invitar_en(uuid,uuid,date,date,smallint[],integer,integer,numeric,timestamptz)',
            'execute')
      and not has_function_privilege('authenticated',
            'public.partners_responder_en(uuid,boolean,timestamptz)', 'execute')
      and not has_function_privilege('authenticated',
            'public.partners_libres(uuid,date)', 'execute')
      and not has_function_privilege('authenticated',
            'public.partners_poner_mensaje(uuid,uuid,text,uuid,timestamptz)', 'execute')
      and not has_function_privilege('anon', 'public.partners_mi_estado()', 'execute'),
      'Las internas y los relojes de prueba NO los ejecuta la app, y sin sesion nada');
    perform pg_temp.como(v_d1);
    perform pg_temp.espera_sin_permiso('select count(*) from public.partner_perfiles',
      'authenticated no lee los perfiles directo');
    perform pg_temp.espera_sin_permiso('select count(*) from public.partner_acuerdos',
      'ni los acuerdos');
    perform pg_temp.espera_sin_permiso('select count(*) from public.partner_compromisos',
      'ni los compromisos');
    perform pg_temp.espera_sin_permiso('select count(*) from public.partner_disponibilidad',
      'ni la disponibilidad');
    perform pg_temp.espera_sin_permiso(
      'insert into public.partner_acuerdos (store_id, partner_id, inicio, dias, horas, pago_diario_bs) '
      || 'select store_id, partner_id, inicio, dias, horas, 1 from public.partner_acuerdos',
      'ni escribe en ellos');

    -- Los carteles del aviso en cascada: borrar el acuerdo se lleva sus avisos.
    perform pg_temp.como_admin();
    select count(*) into v_total from public.notifications where acuerdo_id = v_a1;
    delete from public.partner_acuerdos where id = v_a1;
    perform pg_temp.afirmar(
      v_total > 0 and not exists (select 1 from public.notifications where acuerdo_id = v_a1),
      'Borrar un acuerdo se lleva sus avisos');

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
  raise notice 'Partners (perfiles, disponibilidad y acuerdos) probados: todo bien.';
end;
$$;

notify pgrst, 'reload schema';

commit;
