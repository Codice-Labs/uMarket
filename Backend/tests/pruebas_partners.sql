-- ============================================================================
-- PRUEBAS · Umarket Partners (perfiles, acuerdos, chat y jornadas)
--
-- COMO EJECUTAR: python Backend/tests/correr_pruebas.py (corre todos los
-- pruebas_*.sql y despues las de concurrencia C3 y C5, que un .sql no puede
-- hacer). Todo va dentro de una transaccion que se revierte.
--
-- Las funciones que dependen del reloj se prueban por su version interna
-- (`partners_..._en(..., p_ahora)`), que las pruebas pueden ejecutar porque
-- corren como el dueño de la base y solo fijan el usuario con el JWT. El
-- calendario de las pruebas es el del test del cliente
-- (Frontend/test/herramientas_comerciales_test.dart): jueves 3 de diciembre
-- de 2026, 10:00 en La Paz.
--
-- Esto repite, tal cual, las pruebas que llevan dentro 20261203130200_partners,
-- 20261203130300_partners_chat, 20261203130400_partners_jornadas y
-- 20261204120000_partners_baja_retiro_y_historial (para poder volver a
-- correrlas sobre una base ya migrada) y agrega los casos de borde de abajo.
-- Si cambias las de una migracion, cambia tambien aqui.
-- ============================================================================

begin;

-- ==========================================================================
-- 20261203130200_partners: perfiles, disponibilidad y acuerdos
-- ==========================================================================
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

-- ==========================================================================
-- 20261203130300_partners_chat: el chat
-- ==========================================================================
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

-- ==========================================================================
-- 20261203130400_partners_jornadas: jornadas, ventas y cierre de caja
-- ==========================================================================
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

-- ==========================================================================
-- 20261204120000_partners_baja_retiro_y_historial: baja, retiro e historial
-- ==========================================================================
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

-- ============================================================================
-- Casos de borde (los que no van dentro de las migraciones)
-- ============================================================================
do $$
declare
  v_hoy timestamptz := '2026-12-03 10:00-04';
  v_d1 uuid; v_l1 uuid; v_d2 uuid; v_l2 uuid;
  v_p uuid; v_q uuid; v_q2 uuid; v_r uuid; v_x uuid;
  v_a uuid; v_b uuid; v_c uuid; v_ah uuid; v_ah2 uuid; v_ar uuid; v_j uuid;
  v_producto uuid;
  v_json jsonb;
  v_n integer;
  i integer;
begin
  begin
    v_d1 := pg_temp.nuevo('Dueno A');  v_l1 := pg_temp.nuevo_local(v_d1, 'Local A');
    v_d2 := pg_temp.nuevo('Dueno B');  v_l2 := pg_temp.nuevo_local(v_d2, 'Local B');
    v_p  := pg_temp.nuevo_partner('Partner Lunes', 1);
    v_q  := pg_temp.nuevo_partner('Partner Jueves', 4);
    v_q2 := pg_temp.nuevo_partner('Partner Jueves Dos', 4);
    v_r  := pg_temp.nuevo_partner('Partner Semanal', 4);
    v_x  := pg_temp.nuevo('Extrano');
    v_producto := pg_temp.nuevo_producto(v_l1, 'Cunape', 5, 5);

    raise notice '--- Invitar: lo que se rechaza';
    perform pg_temp.como_interno(v_d1);
    perform pg_temp.espera(format(
      'select public.partners_invitar_en(%L, %L, %L, %L, array[1]::smallint[], 8, 10, 40, %L)',
      v_l1, v_p, '2026-12-14', '2026-12-07', v_hoy), 'FECHAS',
      'La fecha de fin no puede ser antes del inicio');
    perform pg_temp.espera(format(
      'select public.partners_invitar_en(%L, %L, %L, null, array[1]::smallint[], 8, 10, 40, %L)',
      v_l1, v_p, '2026-12-02', v_hoy), 'INICIO_PASADO', 'No se invita desde un dia que ya paso');
    perform pg_temp.espera(format(
      'select public.partners_invitar_en(%L, %L, %L, null, array[8]::smallint[], 8, 10, 40, %L)',
      v_l1, v_p, '2026-12-14', v_hoy), 'DIAS_INVALIDOS', 'El dia 8 no existe');
    perform pg_temp.espera(format(
      'select public.partners_invitar_en(%L, %L, %L, null, array[]::smallint[], 8, 10, 40, %L)',
      v_l1, v_p, '2026-12-14', v_hoy), 'SIN_DIAS', 'Sin dias no hay invitacion');
    perform pg_temp.espera(format(
      'select public.partners_invitar_en(%L, %L, %L, null, array[1]::smallint[], 8, 10, 0, %L)',
      v_l1, v_p, '2026-12-14', v_hoy), 'PAGO_INVALIDO', 'El pago es mayor que cero');
    perform pg_temp.espera(format(
      'select public.partners_invitar_en(%L, %L, %L, null, array[1]::smallint[], 9, 9, 40, %L)',
      v_l1, v_p, '2026-12-14', v_hoy), 'HORARIO_INVALIDO', 'De 9 a 9 no es un horario');
    perform pg_temp.espera(format(
      'select public.partners_invitar_en(%L, %L, %L, null, array[1]::smallint[], 5, 9, 40, %L)',
      v_l1, v_p, '2026-12-14', v_hoy), 'FUERA_DE_HORARIO', 'Antes de las 6 esta fuera de horario');

    raise notice '--- Responder: rechazar, vencer y cambiar la disponibilidad';
    -- Rechazar.
    v_b := public.partners_invitar_en(v_l1, v_p, '2026-12-14', null, array[1]::smallint[], 8, 10, 40, v_hoy);
    perform pg_temp.como_interno(v_p);
    perform public.partners_responder_en(v_b, false, v_hoy);
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select estado from public.partner_acuerdos where id = v_b) = 'rechazada'
      and not exists (select 1 from public.partner_compromisos where acuerdo_id = v_b)
      and exists (select 1 from public.partner_mensajes
                   where cuerpo = 'Esta vez no puedo, gracias.' and autor_id = v_p)
      and exists (select 1 from public.notifications
                   where user_id = v_d1 and type = 'partners_respuesta'
                     and clave = 'partners:' || v_b and title like '%no aceptó tu invitación'),
      'Rechazar: queda rechazada, sin compromisos, con su mensaje y su aviso al local');
    perform pg_temp.como_interno(v_p);
    perform pg_temp.espera(format('select public.partners_responder_en(%L, true, %L)', v_b, v_hoy),
      'ESTADO_INVALIDO', 'Una invitacion respondida no se responde de nuevo');

    -- Vencer: una invitacion de un dia (lunes 7) que se acepta el martes 8.
    perform pg_temp.como_interno(v_d1);
    v_a := public.partners_invitar_en(v_l1, v_p, '2026-12-07', '2026-12-07',
                                      array[1]::smallint[], 8, 10, 40, v_hoy);
    perform pg_temp.como_interno(v_p);
    perform pg_temp.espera(format('select public.partners_responder_en(%L, true, %L)',
                                  v_a, '2026-12-08 09:00-04'),
      'VENCIDA', 'Aceptar cuando ya no queda ninguna fecha por delante');
    v_json := public.partners_mi_estado_en('2026-12-08 09:00-04');
    perform pg_temp.afirmar(
      (select e ->> 'estado_visible' from jsonb_array_elements(v_json -> 'acuerdos') e
        where e ->> 'id' = v_a::text) = 'cancelada',
      'Una invitacion de fechas pasadas se ve como cancelada');

    -- Las diez pendientes de un local (aun no hay nada aceptado para este Partner).
    perform pg_temp.como_interno(v_d2);
    for i in 6..15 loop
      perform public.partners_invitar_en(v_l2, v_p, '2026-12-28', null,
                                         array[1]::smallint[], i, i + 1, 40, v_hoy);
    end loop;
    perform pg_temp.espera(format(
      'select public.partners_invitar_en(%L, %L, %L, null, array[1]::smallint[], 16, 17, 40, %L)',
      v_l2, v_p, '2026-12-28', v_hoy), 'DEMASIADAS_INVITACIONES',
      'Con 10 invitaciones sin responder no se manda la 11');
    perform pg_temp.como_interno(v_d1);

    -- Cambio la disponibilidad entre la invitacion y la respuesta.
    perform pg_temp.como_interno(v_d1);
    v_c := public.partners_invitar_en(v_l1, v_p, '2026-12-21', null, array[1]::smallint[], 9, 11, 40, v_hoy);
    perform pg_temp.como(v_p);
    perform public.partners_guardar_disponibilidad('{"2":[[8,12]]}');
    perform pg_temp.como_interno(v_p);
    perform pg_temp.espera(format('select public.partners_responder_en(%L, true, %L)', v_c, v_hoy),
      'FUERA_DE_HORARIO', 'Aceptar un lunes cuando ya no declaro los lunes');
    perform pg_temp.como(v_p);
    -- Tramos que se tocan se juntan: [8,10) + [10,12) es [8,12).
    perform public.partners_guardar_disponibilidad('{"1":[[8,10],[10,12],[14,16]]}');
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select public.partners_tramos(horas)::text from public.partner_disponibilidad
        where partner_id = v_p and dia_semana = 1) = '[[8, 12], [14, 16]]'
      and not exists (select 1 from public.partner_disponibilidad
                       where partner_id = v_p and dia_semana = 2),
      'Guardar la disponibilidad reemplaza lo anterior y junta los tramos que se tocan');
    perform pg_temp.como(v_p);
    perform pg_temp.espera('select public.partners_guardar_disponibilidad(''{"1":[[8,25]]}'')',
      'HORARIO_INVALIDO', 'Una hora de las 25 no existe');
    perform pg_temp.espera('select public.partners_guardar_disponibilidad(''[1,2]'')',
      'DISPONIBILIDAD_INVALIDA', 'La disponibilidad es un objeto por dia');
    perform public.partners_guardar_disponibilidad('{"1":[[6,22]]}');

    -- Ahora si se acepta, y se ve en las lecturas de las dos partes.
    perform pg_temp.como_interno(v_p);
    perform public.partners_responder_en(v_c, true, v_hoy);
    perform pg_temp.como(v_p);
    perform pg_temp.afirmar(public.partners_acuerdo(v_c) ->> 'estado' = 'aceptada',
      'El Partner lee su acuerdo');
    perform pg_temp.como(v_d1);
    v_json := public.partners_del_local(v_l1);
    perform pg_temp.afirmar(
      public.partners_acuerdo(v_c) -> 'local' ->> 'nombre' = 'Local A'
      and jsonb_array_length(v_json) = 3
      and exists (select 1 from jsonb_array_elements(v_json) e
                   where e ->> 'id' = v_c::text and e ->> 'estado_visible' = 'aceptada'),
      'El dueño lee el acuerdo y la lista de los acuerdos de su local');
    perform pg_temp.como(v_x);
    perform pg_temp.espera(format('select public.partners_acuerdo(%L)', v_c), 'SIN_PERMISO',
      'Un tercero no lee el acuerdo');
    perform pg_temp.espera(format('select public.partners_del_local(%L)', v_l1), 'LOCAL_AJENO',
      'Ni la lista de acuerdos de un local ajeno');

    raise notice '--- Cancelar y terminar';
    -- El Partner cancela el semanal del lunes 21.
    perform pg_temp.como(v_d1);
    perform pg_temp.espera(format('select public.partners_cancelar(%L)', v_c), 'SIN_PERMISO',
      'El local no cancela por el Partner (termina)');
    perform pg_temp.como(v_p);
    perform public.partners_cancelar(v_c);
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select estado from public.partner_acuerdos where id = v_c) = 'cancelada'
      and pg_temp.libres(v_p, '2026-12-21') = '[[6, 22]]'
      and exists (select 1 from public.notifications
                   where user_id = v_d1 and clave = 'partners:fin:' || v_c
                     and title like '% canceló la colaboración'),
      'Cancelar libera las horas y avisa al local');
    perform pg_temp.como(v_p);
    perform pg_temp.espera(format('select public.partners_cancelar(%L)', v_c), 'ESTADO_INVALIDO',
      'Cancelar dos veces no se puede');

    -- Una colaboracion de hoy (jueves 3, de 11 a 15) con jornada abierta: terminarla
    -- no le quita el dia a quien ya esta vendiendo. Sin jornada, si se lo quita.
    v_ah := pg_temp.acuerdo_de_hoy(v_d1, v_l1, v_q, 11, 15);
    v_ah2 := pg_temp.acuerdo_de_hoy(v_d1, v_l1, v_q2, 11, 15);
    perform pg_temp.como_interno(v_d1);
    perform pg_temp.afirmar(
      v_l1 in (select public.locales_con_partner_en(array[v_l1], '2026-12-03 12:00-04')),
      'Hoy, el local de una colaboracion de hoy tiene la insignia');
    perform pg_temp.afirmar(
      v_l1 not in (select public.locales_con_partner_en(array[v_l1], '2026-12-04 12:00-04')),
      'Manana, cuando su fecha de fin ya paso, no');
    v_j := public.partners_entregar_productos_en(
      v_ah, json_build_array(json_build_object('product_id', v_producto, 'cantidad', 1))::jsonb, v_hoy);
    -- Reinscribirse con cambios: no deja quitar el jueves que ya tiene comprometido
    -- (semanal, sin fin: asi no depende de que dia se corre la prueba).
    perform pg_temp.como_interno(v_d1);
    v_ar := public.partners_invitar_en(v_l1, v_r, '2026-12-03', null, array[4]::smallint[],
                                       11, 15, 55, '2026-11-27 10:00-04');
    perform pg_temp.como_interno(v_r);
    perform public.partners_responder_en(v_ar, true, '2026-11-27 10:00-04');
    perform pg_temp.como(v_r);
    perform pg_temp.espera(format(
      'select public.partners_inscribirme(%L, ''Presentacion nueva'', '''', array[''redes''], '''', 70, %L)',
      v_r || '/foto.jpg', '{"2":[[8,10]]}'), 'DISPONIBILIDAD_COMPROMETIDA',
      'Reinscribirse sin el jueves comprometido');
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select presentacion from public.partner_perfiles where user_id = v_r) = 'Hola'
      and (select count(*) from public.partner_disponibilidad where partner_id = v_r) = 1,
      'Y el perfil queda como estaba: todo o nada');
    perform pg_temp.como(v_r);
    perform public.partners_inscribirme(
      v_r || '/foto.jpg', 'Presentacion nueva', '', array['redes'], '', 70, '{"4":[[6,22]]}');
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (select presentacion from public.partner_perfiles where user_id = v_r) = 'Presentacion nueva'
      and (select pago_diario_bs from public.partner_perfiles where user_id = v_r) = 70,
      'Reinscribirse conservando el jueves si cambia el perfil');

    perform pg_temp.como_interno(v_d1);
    perform public.partners_terminar_en(v_ah, v_hoy);
    perform public.partners_terminar_en(v_ah2, v_hoy);
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      pg_temp.libres(v_q, '2026-12-03') = '[[6, 11], [15, 22]]'
      and pg_temp.libres(v_q, '2026-12-10') = '[[6, 22]]',
      'Terminar con la jornada de hoy abierta conserva hoy y libera desde manana');
    perform pg_temp.afirmar(
      pg_temp.libres(v_q2, '2026-12-03') = '[[6, 22]]'
      and not exists (select 1 from public.partner_compromisos where acuerdo_id = v_ah2),
      'Terminar sin jornada abierta libera tambien hoy');

    raise notice '--- Directorio y perfil';
    perform pg_temp.como_interno(v_d1);
    v_json := public.partners_directorio_en(v_l1, v_hoy);
    perform pg_temp.afirmar(
      jsonb_array_length(v_json) = 4
      and (v_json -> 0 ->> 'horas_libres_semana')::integer
          >= (v_json -> 3 ->> 'horas_libres_semana')::integer
      and v_json -> 0 ? 'jornadas',
      'El directorio trae a los Partners, con sus horas libres y su reputacion');
    perform pg_temp.como_admin();
    update public.partner_perfiles set activo = false where user_id = v_p;
    perform pg_temp.como_interno(v_d1);
    v_json := public.partners_directorio_en(v_l1, v_hoy);
    perform pg_temp.afirmar(
      jsonb_array_length(v_json) = 3
      and not exists (select 1 from jsonb_array_elements(v_json) e where e ->> 'id' = v_p::text),
      'Quien se dio de baja no sale en el directorio');
    perform pg_temp.espera(format('select public.partners_perfil_en(%L, %L, %L)', v_l1, v_p, v_hoy),
      'NO_ES_PARTNER', 'Ni se puede ver su perfil');
    v_json := public.partners_perfil_en(v_l1, v_q, v_hoy);
    perform pg_temp.afirmar(
      v_json ->> 'nombre' = 'Partner Jueves' and v_json ->> 'carrera' is not null
      and jsonb_array_length(v_json -> 'libres') = 7 and v_json ? 'valoraciones',
      'El perfil de un Partner trae nombre, carrera, lo libre de la semana y las valoraciones');
    perform pg_temp.como(v_d1);
    perform pg_temp.espera(format('select public.partners_perfil(%L, %L)', v_l2, v_q),
      'LOCAL_AJENO', 'Ver perfiles es cosa del dueño del local');

    raise notice '--- La insignia';
    perform pg_temp.como(v_x);
    perform pg_temp.espera(format(
      'select public.locales_con_partner(array(select gen_random_uuid() from generate_series(1, 501)))'),
      'DEMASIADOS_LOCALES', 'La insignia se pregunta por hasta 500 locales');
    perform pg_temp.afirmar(
      not exists (select 1 from public.locales_con_partner(array[v_l2])),
      'Un local sin acuerdos vigentes no tiene insignia (cualquiera con sesion lo pregunta)');
    perform pg_temp.como_admin();
    perform pg_temp.espera(format('select public.locales_con_partner(array[%L]::uuid[])', v_l1),
      'NO_AUTENTICADO', 'Sin sesion no se pregunta');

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
  raise notice 'Casos de borde de Partners probados: todo bien.';
end;
$$;

rollback;
