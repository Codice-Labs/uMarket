-- ============================================================================
-- Avisos que no se repiten: la clave de un aviso
-- ============================================================================
-- Partners y Publicidad avisan cosas que pueden cambiar ("tu anuncio sale a
-- las 14:00", "la jornada de Ana empieza pronto"). Si cada cambio dejara un
-- aviso nuevo, la bandeja se llenaria de versiones viejas de lo mismo. Cada
-- aviso de ese tipo lleva una CLAVE que dice de que tema habla
-- (`anuncio:<id>`, `partners:<id>`, `partners:jornada:<acuerdo>:<fecha>`).
--
-- Como se reemplaza: se BORRA el aviso anterior de esa clave y se INSERTA uno
-- nuevo. No se actualiza el existente porque el push solo sale cuando se
-- inserta una fila, y la app de Android reconoce un aviso nuevo por su id: con
-- un update nadie se enteraria del cambio.
--
-- El indice unico (user_id, clave) es solo la red de seguridad: si alguna
-- vez un insert directo repitiera una clave, falla en vez de duplicar.
--
-- Tambien se agregan aqui las dos columnas de destino de estos avisos
-- (acuerdo_id y campana_id) para que la funcion las pueda llenar desde el
-- primer dia. Todavia no son llaves foraneas: la de acuerdo_id la pone
-- 20261203130200_partners.sql y la de campana_id la de publicidad, cada una
-- cuando existe su tabla (con on delete cascade).
--
-- Requiere 20261203130000_avisos_comerciales_tipos.sql aplicada antes.
-- ============================================================================

begin;

alter table public.notifications
  add column if not exists clave      text,
  add column if not exists acuerdo_id uuid,
  add column if not exists campana_id uuid;

alter table public.notifications drop constraint if exists notifications_clave_corta;
alter table public.notifications add constraint notifications_clave_corta
  check (clave is null or length(clave) between 1 and 120);

create unique index if not exists notifications_sin_repetir
  on public.notifications (user_id, clave) where clave is not null;

-- ----------------------------------------------------------------------------
-- Avisar con clave. Interna: la app no la llama, la llaman otras funciones
-- ----------------------------------------------------------------------------
create or replace function public.avisar_con_clave(
  p_user    uuid,
  p_clave   text,
  p_tipo    public.tipo_notificacion,
  p_titulo  text,
  p_cuerpo  text,
  p_acuerdo uuid default null,
  p_campana uuid default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
begin
  if p_user is null or p_clave is null or length(p_clave) = 0 then
    raise exception 'CLAVE_REQUERIDA' using errcode = '22023';
  end if;

  -- Dos avisos de la misma clave a la vez se esperan: sin esto, el segundo
  -- insert chocaria con el indice unico en vez de reemplazar al primero.
  perform pg_advisory_xact_lock(hashtextextended(p_user::text || '|' || p_clave, 0));

  delete from public.notifications
   where user_id = p_user and clave = p_clave;

  insert into public.notifications (user_id, type, title, body, clave,
                                    acuerdo_id, campana_id)
  values (p_user, p_tipo, p_titulo, coalesce(p_cuerpo, ''), p_clave,
          p_acuerdo, p_campana)
  returning id into v_id;

  return v_id;
end;
$$;

revoke all on function public.avisar_con_clave(
  uuid, text, public.tipo_notificacion, text, text, uuid, uuid
) from public, anon, authenticated;

-- ----------------------------------------------------------------------------
-- Pruebas: si algo no da lo esperado, no se aplica nada
-- ----------------------------------------------------------------------------
-- Los datos de prueba se crean dentro de un bloque que termina lanzando
-- PRUEBAS_OK: eso deshace todo lo que crearon. Cualquier otro error sube y
-- tumba la transaccion entera.
do $$
declare
  v_usuario uuid := gen_random_uuid();
  v_otro    uuid := gen_random_uuid();
  v_primero uuid;
  v_segundo uuid;
  v_fila    public.notifications;
  v_fallo   boolean;
begin
  begin
    insert into public.institutional_domains (domain, label)
    values ('estudiantes.upsa.edu.bo', 'Estudiantes UPSA')
    on conflict (domain) do nothing;

    insert into auth.users (id, email) values
      (v_usuario, 'prueba.avisos.1@estudiantes.upsa.edu.bo'),
      (v_otro,    'prueba.avisos.2@estudiantes.upsa.edu.bo');

    -- La misma clave dos veces: queda una sola fila, nueva y sin leer.
    v_primero := public.avisar_con_clave(
      v_usuario, 'anuncio:prueba', 'partners_respuesta', 'Primero', 'uno');
    update public.notifications set read_at = now() where id = v_primero;
    v_segundo := public.avisar_con_clave(
      v_usuario, 'anuncio:prueba', 'partners_respuesta', 'Segundo', 'dos');

    if (select count(*) from public.notifications
         where user_id = v_usuario and clave = 'anuncio:prueba') <> 1 then
      raise exception 'la misma clave dejo mas de una fila';
    end if;
    select * into v_fila from public.notifications where clave = 'anuncio:prueba'
                                                    and user_id = v_usuario;
    if v_fila.id = v_primero or v_fila.id <> v_segundo then
      raise exception 'el aviso nuevo no es una fila nueva';
    end if;
    if v_fila.read_at is not null or v_fila.title <> 'Segundo' then
      raise exception 'el aviso nuevo debia nacer sin leer y con el texto nuevo';
    end if;

    -- La clave es por persona: otra persona con la misma clave tiene la suya.
    perform public.avisar_con_clave(
      v_otro, 'anuncio:prueba', 'partners_respuesta', 'De otro', 'tres');
    if (select count(*) from public.notifications
         where clave = 'anuncio:prueba' and user_id in (v_usuario, v_otro)) <> 2 then
      raise exception 'la clave debia ser por persona';
    end if;

    -- Sin clave no se toca nada: los avisos de siempre se acumulan.
    insert into public.notifications (user_id, type, title, body)
    values (v_usuario, 'partners_respuesta', 'Sin clave', ''),
           (v_usuario, 'partners_respuesta', 'Sin clave', '');
    perform public.avisar_con_clave(
      v_usuario, 'anuncio:otro', 'partners_respuesta', 'Otro tema', '');
    if (select count(*) from public.notifications
         where user_id = v_usuario and clave is null) <> 2 then
      raise exception 'los avisos sin clave no debian tocarse';
    end if;

    -- La red de seguridad: un insert directo que repita la clave falla.
    v_fallo := false;
    begin
      insert into public.notifications (user_id, type, title, clave)
      values (v_usuario, 'partners_respuesta', 'Repetido', 'anuncio:prueba');
    exception when unique_violation then
      v_fallo := true;
    end;
    if not v_fallo then
      raise exception 'el indice unico dejo repetir una clave';
    end if;

    -- La clave no puede ser larguisima.
    v_fallo := false;
    begin
      insert into public.notifications (user_id, type, title, clave)
      values (v_usuario, 'partners_respuesta', 'Larga', repeat('x', 121));
    exception when check_violation then
      v_fallo := true;
    end;
    if not v_fallo then
      raise exception 'una clave de 121 caracteres no debia entrar';
    end if;

    -- La app no la ejecuta; es interna.
    if has_function_privilege('authenticated',
         'public.avisar_con_clave(uuid,text,public.tipo_notificacion,text,text,uuid,uuid)',
         'execute')
       or has_function_privilege('anon',
         'public.avisar_con_clave(uuid,text,public.tipo_notificacion,text,text,uuid,uuid)',
         'execute') then
      raise exception 'avisar_con_clave es interna y la app la puede ejecutar';
    end if;

    raise exception 'PRUEBAS_OK';
  exception when raise_exception then
    if sqlerrm <> 'PRUEBAS_OK' then
      raise exception 'No se aplico nada. %', sqlerrm;
    end if;
  end;

  if exists (select 1 from auth.users where email like 'prueba.avisos.%') then
    raise exception 'quedaron datos de prueba';
  end if;
  raise notice 'Avisos sin repetir probados: todo bien.';
end;
$$;

notify pgrst, 'reload schema';

commit;
