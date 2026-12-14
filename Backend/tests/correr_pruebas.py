"""Corre las pruebas de la logica de pedidos en un Postgres local, sin tocar
Supabase.

Arma una base nueva con TODAS las migraciones en orden (y seed.sql, como
`supabase db reset`), y sobre ella corre:

  1. Cada pruebas_*.sql de esta carpeta (pedidos, errores de la app, Pro,
     Partners, Publicidad y Mis finanzas), cada uno dentro de una transaccion
     que se revierte. Uno nuevo se corre solo, sin tocar este archivo.
  2. Las pruebas de concurrencia, que un .sql no puede hacer: dos conexiones
     aceptando A LA VEZ. Una sola conexion es secuencial por definicion, asi
     que ahi la sobreventa nunca se ve aunque exista. C1 y C2 son de pedidos;
     C3 (dos aceptaciones de Partners que chocan) y C5 (dos ventas de la
     ultima unidad de una jornada) son de Partners; C4 (dos locales por el
     ultimo lugar de una hora) y C6 (la misma clave de campaña dos veces) son
     de Publicidad; C7 (dos pedidos de creditos del mismo dia) y C8 (la misma
     clave de pedido dos veces) son del regalo de MacIAs.

Uso, antes de subir cambios de SQL:

    python Backend/tests/correr_pruebas.py

Con --seed-antes el seed (y unos datos de antes de Partners y Publicidad: una
cuenta, un local, un producto y un aviso) se cargan ANTES de esas migraciones
en vez de despues, para probar que corren sobre una base con datos. Se corre una vez de cada manera.

Necesita Python 3.11+ y psycopg (`pip install "psycopg[binary]"`). La primera
vez baja Postgres 17 portatil de Maven Central (unos 22 MB, verificado por
sha1) a Backend/tests/.postgres/, que git ignora. La base vive en una carpeta
temporal y se borra al terminar.

Supabase trae cosas que un Postgres pelado no tiene (auth, storage, pg_cron,
pg_net, los roles, la publicacion de realtime): aqui van imitaciones minimas,
lo justo para que las migraciones corran. Lo que se prueba es la logica de
pedidos, no esas piezas.
"""

from __future__ import annotations

import contextlib
import hashlib
import io
import json
import platform
import re
import shutil
import socket
import subprocess
import sys
import tarfile
import tempfile
import threading
import time
import urllib.request
import uuid
import zipfile
from pathlib import Path

import psycopg

AQUI = Path(__file__).resolve().parent
MIGRACIONES = AQUI.parent / 'supabase' / 'migrations'
SEED = AQUI.parent / 'supabase' / 'seed.sql'
CACHE = AQUI / '.postgres'
VERSION = '17.6.0'
# La primera migracion de Partners/Publicidad: con --seed-antes, el seed y los
# datos de antes se cargan justo antes de ella.
PRIMERA_DE_PARTNERS = '20261203130000'

# ----------------------------------------------------------------------------
# Lo que Supabase trae y un Postgres pelado no
# ----------------------------------------------------------------------------
IMITACION_SUPABASE = r"""
create role anon nologin noinherit;
create role authenticated nologin noinherit;
create role service_role nologin noinherit bypassrls;
create role supabase_auth_admin nologin noinherit;
create role authenticator login noinherit;
grant anon, authenticated, service_role to authenticator;

-- Como en Supabase: las tablas nuevas de public quedan abiertas a los roles
-- de la API y la RLS es la que decide. Sin esto, una tabla sin politica de
-- UPDATE daria "permiso denegado" en vez de 0 filas.
--
-- Las FUNCIONES no: en este proyecto se ejecutan por el permiso de PUBLIC,
-- y un `revoke ... from public` las cierra. Comprobado el 2026-11-11 contra
-- produccion: sin sesion, restituir_stock responde "permission denied". Con
-- el permiso explicito que trae un Supabase recien creado, esta base diria
-- que media API esta abierta cuando no lo esta.
grant usage on schema public to anon, authenticated, service_role;
alter default privileges in schema public
  grant all on tables to anon, authenticated, service_role;
alter default privileges in schema public
  grant all on sequences to anon, authenticated, service_role;

create schema extensions;
grant usage on schema extensions to anon, authenticated, service_role;
create extension pgcrypto with schema extensions;

-- auth -----------------------------------------------------------------------
create schema auth;
grant usage on schema auth to anon, authenticated, service_role;
create table auth.users (
  instance_id uuid, id uuid primary key, aud varchar(255), role varchar(255),
  email varchar(255), encrypted_password varchar(255),
  email_confirmed_at timestamptz, invited_at timestamptz,
  confirmation_token varchar(255), confirmation_sent_at timestamptz,
  recovery_token varchar(255), recovery_sent_at timestamptz,
  email_change_token_new varchar(255), email_change varchar(255),
  email_change_sent_at timestamptz, last_sign_in_at timestamptz,
  raw_app_meta_data jsonb, raw_user_meta_data jsonb, is_super_admin boolean,
  created_at timestamptz, updated_at timestamptz, phone text,
  phone_confirmed_at timestamptz, banned_until timestamptz,
  deleted_at timestamptz, is_anonymous boolean not null default false
);
create table auth.identities (
  id uuid primary key default gen_random_uuid(), user_id uuid not null,
  provider text, provider_id text, identity_data jsonb, email text,
  created_at timestamptz default now(), updated_at timestamptz default now()
);
create function auth.uid() returns uuid language sql stable as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim.sub', true), ''),
    nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub'
  )::uuid
$$;
create function auth.role() returns text language sql stable as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim.role', true), ''),
    nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'role'
  )
$$;
create function auth.jwt() returns jsonb language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb
$$;
create function auth.email() returns text language sql stable as $$
  select auth.jwt() ->> 'email'
$$;
grant execute on all functions in schema auth to anon, authenticated, service_role;

-- storage --------------------------------------------------------------------
create schema storage;
grant usage on schema storage to anon, authenticated, service_role;
create table storage.buckets (
  id text primary key, name text not null, owner uuid,
  public boolean default false, avif_autodetection boolean default false,
  file_size_limit bigint, allowed_mime_types text[],
  created_at timestamptz default now(), updated_at timestamptz default now()
);
create table storage.objects (
  id uuid primary key default gen_random_uuid(),
  bucket_id text references storage.buckets(id), name text, owner uuid,
  owner_id text, metadata jsonb, version text,
  created_at timestamptz default now(), updated_at timestamptz default now(),
  last_accessed_at timestamptz default now(),
  path_tokens text[] generated always as (string_to_array(name, '/')) stored
);
alter table storage.objects enable row level security;
grant all on storage.buckets, storage.objects to anon, authenticated, service_role;
create function storage.foldername(name text) returns text[]
language sql immutable as $$
  select (string_to_array(name, '/'))[1:array_length(string_to_array(name, '/'), 1) - 1]
$$;
create function storage.filename(name text) returns text
language sql immutable as $$
  select (string_to_array(name, '/'))[array_length(string_to_array(name, '/'), 1)]
$$;
create function storage.extension(name text) returns text
language sql immutable as $$
  select reverse(split_part(reverse(storage.filename(name)), '.', 1))
$$;

-- pg_cron: se anota, no se corre ---------------------------------------------
create schema cron;
create table cron.job (
  jobid bigserial primary key, schedule text, command text,
  nodename text default 'localhost', nodeport integer default 5432,
  database text default current_database(), username text default current_user,
  active boolean default true, jobname text
);
create function cron.schedule(job_name text, schedule text, command text)
returns bigint language sql as $$
  insert into cron.job (jobname, schedule, command)
  values (job_name, schedule, command) returning jobid
$$;
create function cron.schedule(schedule text, command text)
returns bigint language sql as $$
  insert into cron.job (schedule, command) values (schedule, command)
  returning jobid
$$;
create function cron.unschedule(job_name text) returns boolean
language sql as $$
  with borrados as (delete from cron.job where jobname = job_name returning 1)
  select exists (select 1 from borrados)
$$;
create function cron.unschedule(job_id bigint) returns boolean
language sql as $$
  with borrados as (delete from cron.job where jobid = job_id returning 1)
  select exists (select 1 from borrados)
$$;

-- pg_net: no sale nada a la red ------------------------------------------------
create schema net;
create function net.http_post(
  url text, body jsonb default '{}'::jsonb, params jsonb default '{}'::jsonb,
  headers jsonb default '{"Content-Type": "application/json"}'::jsonb,
  timeout_milliseconds integer default 5000
) returns bigint language sql as $$ select 0::bigint $$;
create function net.http_get(
  url text, params jsonb default '{}'::jsonb,
  headers jsonb default '{}'::jsonb, timeout_milliseconds integer default 5000
) returns bigint language sql as $$ select 0::bigint $$;
grant usage on schema net to anon, authenticated, service_role;

create publication supabase_realtime;
"""

# Las extensiones que Supabase trae y aqui se imitan arriba.
_EXTENSIONES_IMITADAS = re.compile(
    r'create\s+extension\s+if\s+not\s+exists\s+"?(pg_cron|pg_net)"?[^;]*;',
    re.IGNORECASE,
)


def _binarios() -> Path:
    """La carpeta bin/ de Postgres; la baja la primera vez."""
    maquina = platform.machine().lower()
    if sys.platform == 'win32':
        sistema = 'windows-amd64'
    elif sys.platform == 'darwin':
        sistema = 'darwin-arm64v8' if maquina == 'arm64' else 'darwin-amd64'
    else:
        sistema = 'linux-arm64v8' if maquina in ('aarch64', 'arm64') else 'linux-amd64'
    destino = CACHE / f'{VERSION}-{sistema}'
    ejecutable = 'initdb.exe' if sys.platform == 'win32' else 'initdb'
    encontrados = list(destino.rglob(ejecutable)) if destino.exists() else []
    if encontrados:
        return encontrados[0].parent

    artefacto = f'embedded-postgres-binaries-{sistema}'
    url = (f'https://repo1.maven.org/maven2/io/zonky/test/postgres/'
           f'{artefacto}/{VERSION}/{artefacto}-{VERSION}.jar')
    print(f'Bajando Postgres {VERSION} ({sistema})...')
    with urllib.request.urlopen(url) as respuesta:
        jar = respuesta.read()
    with urllib.request.urlopen(url + '.sha1') as respuesta:
        esperado = respuesta.read().decode().split()[0]
    real = hashlib.sha1(jar).hexdigest()
    if real != esperado:
        sys.exit(f'El sha1 de Postgres no coincide ({real} != {esperado})')
    with zipfile.ZipFile(io.BytesIO(jar)) as z:
        nombre = next(n for n in z.namelist() if n.endswith('.txz'))
        comprimido = z.read(nombre)
    destino.mkdir(parents=True, exist_ok=True)
    with tarfile.open(fileobj=io.BytesIO(comprimido), mode='r:xz') as t:
        t.extractall(destino, filter='data')
    return next(destino.rglob(ejecutable)).parent


def _puerto_libre() -> int:
    with socket.socket() as s:
        s.bind(('localhost', 0))
        return s.getsockname()[1]


class Fallo(Exception):
    pass


def afirmar(condicion: bool, mensaje: str) -> None:
    if not condicion:
        raise Fallo(mensaje)
    print(f'  OK   {mensaje}')


# ----------------------------------------------------------------------------
# Montaje de la base
# ----------------------------------------------------------------------------
def armar_base(con: psycopg.Connection, seed_antes: bool = False) -> None:
    con.execute(IMITACION_SUPABASE)
    archivos = sorted(MIGRACIONES.glob('*.sql'))
    sembrado = False
    anteriores = None
    for archivo in archivos:
        if seed_antes and not sembrado and archivo.name >= PRIMERA_DE_PARTNERS:
            sembrado = True
            _cargar_seed(con)
            anteriores = _datos_anteriores(con)
        sql = _EXTENSIONES_IMITADAS.sub('', archivo.read_text(encoding='utf-8'))
        try:
            con.execute(sql)
        except psycopg.Error as error:
            raise Fallo(f'La migracion {archivo.name} no corre: {error}') from error
    print(f'  OK   {len(archivos)} migraciones aplicadas en orden')
    if not sembrado:
        _cargar_seed(con)
    if anteriores is not None:
        _revisar_datos_anteriores(con, anteriores)


def _cargar_seed(con: psycopg.Connection) -> None:
    if SEED.exists():
        con.execute(SEED.read_text(encoding='utf-8'))
        print('  OK   seed.sql')


def _datos_anteriores(con: psycopg.Connection):
    """Lo que una base real ya tendria cuando llega Partners: una cuenta con
    su local, un producto y un aviso."""
    usuario = _usuario(con, 90)
    local = con.execute(
        """insert into public.stores (owner_id, name, description, category_id,
                                      emoji, delivery_cost, is_open, is_active)
           values (%s, 'Local de antes', 'Ya existia', 'comida', '🍽️', 0, true, true)
           returning id""",
        (usuario,),
    ).fetchone()[0]
    con.execute(
        """insert into public.products (store_id, name, description, price,
                                        emoji, stock, kind)
           values (%s, 'Producto de antes', 'Ya existia', 10, '🥪', 3, 'producto')""",
        (local,),
    )
    aviso = con.execute(
        """insert into public.notifications (user_id, type, title, body)
           values (%s, 'stock_bajo', 'Aviso de antes', 'Ya existia')
           returning id""",
        (usuario,),
    ).fetchone()[0]
    print('  OK   datos de antes de Partners y Publicidad (cuenta, local, producto y aviso)')
    return usuario, local, aviso


def _revisar_datos_anteriores(con: psycopg.Connection, anteriores) -> None:
    usuario, local, aviso = anteriores
    fila = con.execute(
        'select clave, acuerdo_id, campana_id from public.notifications where id = %s',
        (aviso,),
    ).fetchone()
    afirmar(fila == (None, None, None),
            'el aviso de antes sigue ahi, sin clave ni destino nuevo')
    afirmar(
        con.execute('select stock from public.products where store_id = %s',
                    (local,)).fetchone()[0] == 3,
        'el producto de antes sigue con su stock')
    afirmar(
        con.execute('select count(*) from public.stores where owner_id = %s',
                    (usuario,)).fetchone()[0] == 1,
        'el local de antes sigue ahi')
    # Publicidad sobre un local que ya existia: la primera vez que abre recibe
    # la bienvenida (una sola), y borrar su producto con una campaña funciona.
    estado = _como_en_transaccion(
        con, usuario, 'select public.publicidad_estado(%s)', (local,))[0]
    otra_vez = _como_en_transaccion(
        con, usuario, 'select public.publicidad_estado(%s)', (local,))[0]
    afirmar(estado['saldo'] == 150 and otra_vez['saldo'] == 150
            and con.execute(
                "select count(*) from public.publicidad_movimientos"
                " where local_id = %s and tipo = 'bienvenida'",
                (local,)).fetchone()[0] == 1,
            'el local de antes recibe 150 creditos de bienvenida, una sola vez')
    producto = con.execute('select id from public.products where store_id = %s',
                           (local,)).fetchone()[0]
    ruta = _medio(con, usuario)
    campana = _como_en_transaccion(
        con, usuario,
        'select public.publicidad_programar_en(%s, %s, %s, %s, %s, %s, %s, %s,'
        ' %s, %s, %s, %s::smallint[], %s, %s, %s::timestamptz)',
        (local, 'Producto de antes', ruta, 'foto', 'a.jpg', 'algo', 'comida',
         'Snacks', 'producto', producto, None, [15], 7, None,
         '2031-03-06 08:00-04'), rol='postgres')[0]['campana']['id']
    with con.transaction():
        _como(con, usuario)
        con.execute('delete from public.products where id = %s', (producto,))
    afirmar(
        con.execute('select product_id from public.publicidad_campanas'
                    ' where id = %s', (campana,)).fetchone()[0] is None,
        'borrar el producto de antes con una campaña funciona')
    # Para que las pruebas que siguen encuentren la base como siempre.
    con.execute('delete from auth.users where id = %s', (usuario,))


def correr_pruebas_sql(con: psycopg.Connection) -> None:
    """Cada pruebas_*.sql de esta carpeta, en orden."""
    for archivo in sorted(AQUI.glob('pruebas_*.sql')):
        # Las lineas de psql (\set ...) no son SQL.
        sql = '\n'.join(
            linea for linea in archivo.read_text(encoding='utf-8').splitlines()
            if not linea.lstrip().startswith('\\')
        )
        try:
            con.execute(sql)
        except psycopg.Error as error:
            raise Fallo(f'{archivo.name}: {error}') from error


# ----------------------------------------------------------------------------
# Concurrencia: dos conexiones a la vez
# ----------------------------------------------------------------------------
def _como(con: psycopg.Connection, usuario: uuid.UUID,
          rol: str = 'authenticated') -> None:
    """Lo que hace el JWT en produccion, dentro de la transaccion abierta.
    Con rol='postgres' solo fija la sesion: para llamar a las funciones
    internas con reloj (..._en), que la app no puede ejecutar."""
    con.execute(
        "select set_config('request.jwt.claims', %s, true),"
        " set_config('role', %s, true)",
        (json.dumps({'sub': str(usuario)}), rol),
    )


def _como_en_transaccion(con, usuario, sql, parametros=(), rol='authenticated'):
    with con.transaction():
        _como(con, usuario, rol)
        return con.execute(sql, parametros).fetchone()


def _usuario(admin: psycopg.Connection, numero: int) -> uuid.UUID:
    id_ = uuid.uuid4()
    admin.execute(
        """insert into auth.users (id, email, raw_user_meta_data, instance_id,
                                   aud, role, created_at, updated_at)
           values (%s, %s, %s, '00000000-0000-0000-0000-000000000000',
                   'authenticated', 'authenticated', now(), now())""",
        (id_, f'a20209{numero:05d}@estudiantes.upsa.edu.bo',
         json.dumps({'full_name': f'Persona {numero}'})),
    )
    admin.execute(
        """update public.profiles
              set full_name = 'Persona de prueba', whatsapp = '59170000000',
                  career_id = (select id from public.careers order by id limit 1),
                  onboarding_completed = true
            where id = %s""",
        (id_,),
    )
    return id_


def _a_la_vez(dsn: str, admin, vendedor, pedido_1, pedido_2) -> str | None:
    """El vendedor acepta [pedido_1] y, sin que esa transaccion termine,
    [pedido_2] desde otra conexion. Devuelve el error del segundo (o None)."""
    primera = psycopg.connect(dsn)
    segunda = psycopg.connect(dsn)
    try:
        _como(primera, vendedor)
        primera.execute('select public.aceptar_pedido(%s)', (pedido_1,))

        pid = segunda.info.backend_pid
        resultado: dict[str, str | None] = {}

        def aceptar_la_segunda():
            try:
                _como(segunda, vendedor)
                segunda.execute('select public.aceptar_pedido(%s)', (pedido_2,))
                segunda.commit()
                resultado['error'] = None
            except psycopg.Error as error:
                segunda.rollback()
                resultado['error'] = str(error)

        hilo = threading.Thread(target=aceptar_la_segunda)
        hilo.start()
        # Que la segunda de verdad este esperando a la primera: si llegara
        # despues de que la primera termine, la prueba seria secuencial.
        esperando = False
        for _ in range(200):
            fila = admin.execute(
                'select wait_event_type from pg_stat_activity where pid = %s',
                (pid,),
            ).fetchone()
            if fila and fila[0] == 'Lock':
                esperando = True
                break
            time.sleep(0.025)
        afirmar(esperando, 'la segunda aceptacion quedo esperando a la primera')
        primera.commit()
        hilo.join(15)
        afirmar(not hilo.is_alive(), 'la segunda aceptacion termino')
        return resultado['error']
    finally:
        primera.close()
        segunda.close()


def _dos_a_la_vez(dsn: str, admin, usuario, consulta_1, consulta_2,
                  rol: str = 'authenticated', usuario_2=None) -> str | None:
    """El mismo usuario (o [usuario_2], si se da) ejecuta [consulta_1] y, sin
    que esa transaccion termine, [consulta_2] desde otra conexion. Cada
    consulta es (sql, parametros). Devuelve el error de la segunda (o None).

    Es lo mismo que _a_la_vez, pero para cualquier funcion: la segunda tiene
    que quedar ESPERANDO a la primera, si no la prueba seria secuencial."""
    primera = psycopg.connect(dsn)
    segunda = psycopg.connect(dsn)
    try:
        _como(primera, usuario, rol)
        primera.execute(*consulta_1)

        pid = segunda.info.backend_pid
        resultado: dict[str, str | None] = {}

        def ejecutar_la_segunda():
            try:
                _como(segunda, usuario_2 or usuario, rol)
                segunda.execute(*consulta_2)
                segunda.commit()
                resultado['error'] = None
            except psycopg.Error as error:
                segunda.rollback()
                resultado['error'] = str(error)

        hilo = threading.Thread(target=ejecutar_la_segunda)
        hilo.start()
        esperando = False
        for _ in range(200):
            fila = admin.execute(
                'select wait_event_type from pg_stat_activity where pid = %s',
                (pid,),
            ).fetchone()
            if fila and fila[0] == 'Lock':
                esperando = True
                break
            time.sleep(0.025)
        afirmar(esperando, 'la segunda operacion quedo esperando a la primera')
        primera.commit()
        hilo.join(15)
        afirmar(not hilo.is_alive(), 'la segunda operacion termino')
        return resultado['error']
    finally:
        primera.close()
        segunda.close()


def _local(admin: psycopg.Connection, dueno: uuid.UUID, nombre: str) -> uuid.UUID:
    return admin.execute(
        """insert into public.stores (owner_id, name, description, category_id,
                                      emoji, delivery_cost, is_open, is_active,
                                      is_personal)
           values (%s, %s, 'Pruebas', 'comida', '🍽️', 0, true, true, true)
           returning id""",
        (dueno, nombre),
    ).fetchone()[0]


def _partner(admin: psycopg.Connection, usuario: uuid.UUID) -> uuid.UUID:
    """Inscrito como Partner, con todos los dias de 6 a 22 declarados."""
    admin.execute(
        """insert into public.partner_perfiles (user_id, foto_path, presentacion,
                                                habilidades, pago_diario_bs)
           values (%s, %s, 'Hola', array['ventas'], 50)""",
        (usuario, f'{usuario}/foto.jpg'),
    )
    admin.execute(
        """insert into public.partner_disponibilidad (partner_id, dia_semana, horas)
           select %s, d, int4multirange(int4range(6, 22))
             from generate_series(1, 7) d""",
        (usuario,),
    )
    return usuario


def _medio(admin: psycopg.Connection, dueno: uuid.UUID) -> str:
    """Un archivo ya subido al bucket `anuncios`, en la carpeta de ese dueño."""
    ruta = f'{dueno}/{uuid.uuid4()}.jpg'
    admin.execute(
        "insert into storage.objects (bucket_id, name, owner)"
        " values ('anuncios', %s, %s)", (ruta, dueno))
    return ruta


# Cuanto cuesta contratar 1, 2 o 3 horas (la tabla de tarifas).
_COSTO_HORAS = {1: 7, 2: 12, 3: 15}


def _programar(local, medio: str, horas: list[int], ahora: str,
               clave: uuid.UUID | None = None):
    """La llamada a publicidad_programar_en (la interna, con reloj): (sql,
    parametros) para _como_en_transaccion y _dos_a_la_vez."""
    return (
        'select public.publicidad_programar_en(%s, %s, %s, %s, %s, %s, %s, %s,'
        ' %s, %s, %s, %s::smallint[], %s, %s, %s::timestamptz)',
        (local, 'Brownies', medio, 'foto', 'brownies.jpg', 'brownies', 'postres',
         'Repostería', 'local', None, None, horas, _COSTO_HORAS[len(horas)],
         clave, ahora),
    )


def correr_pruebas_concurrencia(dsn: str, admin: psycopg.Connection) -> None:
    vendedor = _usuario(admin, 1)
    compradora = _usuario(admin, 2)
    comprador = _usuario(admin, 3)
    local = admin.execute(
        """insert into public.stores (owner_id, name, description, category_id,
                                      emoji, delivery_cost, is_open, is_active)
           values (%s, 'Local concurrente', 'Pruebas', 'comida', '🍽️', 0, true, true)
           returning id""",
        (vendedor,),
    ).fetchone()[0]

    def producto(stock):
        return admin.execute(
            """insert into public.products (store_id, name, description, price,
                                            emoji, stock, kind)
               values (%s, 'Sandwich', 'Pruebas', 10, '🥪', %s, 'producto')
               returning id""",
            (local, stock),
        ).fetchone()[0]

    def pedido(comprador_id, producto_id, cantidad):
        items = json.dumps([{'product_id': str(producto_id), 'quantity': cantidad}])
        return _como_en_transaccion(
            admin, comprador_id, 'select public.crear_pedido(%s::jsonb)', (items,)
        )[0]

    def stock(producto_id):
        return admin.execute(
            'select stock from public.products where id = %s', (producto_id,)
        ).fetchone()[0]

    def estado(pedido_id):
        return admin.execute(
            'select status::text from public.orders where id = %s', (pedido_id,)
        ).fetchone()[0]

    print()
    print('=== C1 · DOS PEDIDOS DEL ULTIMO ITEM, ACEPTADOS A LA VEZ ===')
    ultimo = producto(1)
    pedido_a = pedido(compradora, ultimo, 1)
    pedido_b = pedido(comprador, ultimo, 1)
    error = _a_la_vez(dsn, admin, vendedor, pedido_a, pedido_b)
    afirmar(error is not None and 'STOCK_INSUFICIENTE_AL_ACEPTAR' in error,
            'la segunda NO se acepta: no hay sobreventa')
    afirmar(stock(ultimo) == 0, 'el stock quedo en 0, no en -1')
    afirmar(estado(pedido_b) == 'solicitado', 'el segundo pedido sigue solicitado')

    print()
    print('=== C2 · EL MISMO PEDIDO ACEPTADO DOS VECES A LA VEZ (doble toque) ===')
    cinco = producto(5)
    pedido_c = pedido(compradora, cinco, 2)
    error = _a_la_vez(dsn, admin, vendedor, pedido_c, pedido_c)
    afirmar(error is not None and 'ESTADO_INVALIDO' in error,
            'la segunda aceptacion del mismo pedido se rechaza')
    afirmar(stock(cinco) == 3, 'el stock se desconto una sola vez (5 - 2 = 3)')

    print()
    print('=== C3 · DOS ACEPTACIONES DE PARTNERS QUE CHOCAN, A LA VEZ ===')
    # Dos locales invitan al mismo Partner a horas que se pisan (9-11 y 10-12,
    # el mismo dia de dentro de dos semanas). Las dos invitaciones caben; solo
    # una aceptacion puede ganar, y la otra se queda esperando al bloqueo del
    # Partner y despues ve la de la primera.
    partner = _partner(admin, _usuario(admin, 4))
    dueno_a, dueno_b = _usuario(admin, 5), _usuario(admin, 6)
    local_a = _local(admin, dueno_a, 'Local C3 A')
    local_b = _local(admin, dueno_b, 'Local C3 B')
    inicio, dia = admin.execute(
        """select (now() at time zone 'America/La_Paz')::date + 14,
                  extract(isodow from (now() at time zone 'America/La_Paz')::date + 14)::int"""
    ).fetchone()

    def invitar(dueno, local, desde, hasta):
        return _como_en_transaccion(
            admin, dueno,
            'select public.partners_invitar(%s, %s, %s, null, %s::smallint[], %s, %s, 50)',
            (local, partner, inicio, [dia], desde, hasta),
        )[0]

    def estado_acuerdo(acuerdo):
        return admin.execute(
            'select estado from public.partner_acuerdos where id = %s', (acuerdo,)
        ).fetchone()[0]

    acuerdo_a = invitar(dueno_a, local_a, 9, 11)
    acuerdo_b = invitar(dueno_b, local_b, 10, 12)
    error = _dos_a_la_vez(
        dsn, admin, partner,
        ('select public.partners_responder(%s, true)', (acuerdo_a,)),
        ('select public.partners_responder(%s, true)', (acuerdo_b,)),
    )
    afirmar(error is not None and 'CHOCA' in error,
            'la segunda aceptacion da CHOCA')
    afirmar(estado_acuerdo(acuerdo_a) == 'aceptada',
            'la primera quedo aceptada')
    afirmar(estado_acuerdo(acuerdo_b) == 'invitada',
            'la segunda sigue invitada')
    afirmar(
        admin.execute('select count(*) from public.partner_compromisos'
                      ' where partner_id = %s', (partner,)).fetchone()[0] == 1,
        'el Partner tiene un solo compromiso: nunca esta en dos lugares a la vez')

    print()
    print('=== C5 · DOS VENTAS DE LA ULTIMA UNIDAD DE UNA JORNADA, A LA VEZ ===')
    # Una jornada de un dia fijo (miercoles 6 de marzo de 2030) con UN producto
    # entregado. Se usan las funciones con reloj (..._en) para que la prueba no
    # dependa de la hora a la que corre.
    dueno = _usuario(admin, 7)
    partner_5 = _partner(admin, _usuario(admin, 8))
    local = _local(admin, dueno, 'Local C5')
    producto_5 = admin.execute(
        """insert into public.products (store_id, name, description, price, emoji,
                                        stock, kind)
           values (%s, 'Brownie', 'Pruebas', 8, '🍫', 5, 'producto') returning id""",
        (local,),
    ).fetchone()[0]
    antes, ese_dia = '2030-02-27 10:00-04', '2030-03-06 11:20-04'
    acuerdo = _como_en_transaccion(
        admin, dueno,
        'select public.partners_invitar_en(%s, %s, %s, %s, %s::smallint[], 11, 15, 55,'
        ' %s::timestamptz)',
        (local, partner_5, '2030-03-06', '2030-03-06', [3], antes), rol='postgres',
    )[0]
    _como_en_transaccion(
        admin, partner_5,
        'select public.partners_responder_en(%s, true, %s::timestamptz)',
        (acuerdo, antes), rol='postgres',
    )
    jornada = _como_en_transaccion(
        admin, dueno,
        'select public.partners_entregar_productos_en(%s, %s::jsonb, %s::timestamptz)',
        (acuerdo, json.dumps([{'product_id': str(producto_5), 'cantidad': 1}]), ese_dia),
        rol='postgres',
    )[0]
    renglon = admin.execute(
        'select id from public.partner_jornada_productos where jornada_id = %s',
        (jornada,),
    ).fetchone()[0]
    venta = ('select public.partners_registrar_venta_en(%s, %s, 1, %s, null,'
             ' %s::timestamptz)', (jornada, renglon, 'qr', ese_dia))
    error = _dos_a_la_vez(dsn, admin, partner_5, venta, venta, rol='postgres')
    afirmar(error is not None and 'SIN_UNIDADES' in error,
            'la segunda venta de la ultima unidad da SIN_UNIDADES')
    afirmar(
        admin.execute('select vendidas from public.partner_jornada_productos'
                      ' where id = %s', (renglon,)).fetchone()[0] == 1,
        'se vendio una sola unidad (no 2 de 1 entregada)')
    afirmar(
        admin.execute('select count(*) from public.quick_sales'
                      ' where jornada_id = %s', (jornada,)).fetchone()[0] == 1,
        'queda una sola venta en mano')

    # Publicidad: un miercoles de 2030 a las 8:00 (las funciones con reloj, para
    # que la prueba no dependa de la hora a la que corre).
    ahora = '2030-03-06 08:00-04'

    print()
    print('=== C4 · DOS LOCALES POR EL ULTIMO LUGAR DE UNA HORA, A LA VEZ ===')
    # Hay 4 lugares por hora. Tres locales ya tomaron las 15; los dos que
    # faltan piden el ultimo a la vez. Uno entra y el otro recibe HORA_LLENA.
    for n in range(3):
        dueno_n = _usuario(admin, 20 + n)
        local_n = _local(admin, dueno_n, f'Local C4 relleno {n}')
        sql, parametros = _programar(local_n, _medio(admin, dueno_n), [15], ahora)
        _como_en_transaccion(admin, dueno_n, sql, parametros, rol='postgres')
    dueno_a, dueno_b = _usuario(admin, 30), _usuario(admin, 31)
    local_a = _local(admin, dueno_a, 'Local C4 A')
    local_b = _local(admin, dueno_b, 'Local C4 B')
    error = _dos_a_la_vez(
        dsn, admin, dueno_a,
        _programar(local_a, _medio(admin, dueno_a), [15], ahora),
        _programar(local_b, _medio(admin, dueno_b), [15], ahora),
        rol='postgres', usuario_2=dueno_b)
    afirmar(error is not None and 'HORA_LLENA' in error,
            'el segundo local recibe HORA_LLENA')
    afirmar(
        admin.execute("select usados from public.publicidad_ocupacion"
                      " where dia = '2030-03-06' and hora = 15").fetchone()[0] == 4,
        'la hora quedo con 4 lugares, no con 5')
    afirmar(
        admin.execute("select count(*) from public.publicidad_franjas"
                      " where dia = '2030-03-06' and hora = 15").fetchone()[0] == 4,
        'hay 4 anuncios en esa hora')
    afirmar(
        admin.execute('select count(*) from public.publicidad_campanas'
                      ' where local_id = %s', (local_b,)).fetchone()[0] == 0
        and admin.execute('select count(*) from public.publicidad_movimientos'
                          ' where local_id = %s', (local_b,)).fetchone()[0] == 0,
        'el que no entro no dejo campaña ni cobro (ni bienvenida: todo se deshizo)')

    print()
    print('=== C6 · LA MISMA CLAVE DE CAMPAÑA DOS VECES, A LA VEZ ===')
    # Un reintento por mala señal: la misma clave llega dos veces casi juntas.
    # Se programa una sola campaña y se cobra una sola vez.
    dueno_c = _usuario(admin, 40)
    local_c = _local(admin, dueno_c, 'Local C6')
    medio_c = _medio(admin, dueno_c)
    clave = uuid.uuid4()
    intento = _programar(local_c, medio_c, [16], ahora, clave)
    error = _dos_a_la_vez(dsn, admin, dueno_c, intento, intento, rol='postgres')
    afirmar(error is None, 'el segundo intento no falla: devuelve la campaña ya hecha')
    afirmar(
        admin.execute('select count(*) from public.publicidad_campanas'
                      ' where local_id = %s and clave = %s',
                      (local_c, clave)).fetchone()[0] == 1,
        'queda una sola campaña con esa clave')
    afirmar(
        admin.execute("select count(*) from public.publicidad_movimientos"
                      " where local_id = %s and tipo = 'campana'",
                      (local_c,)).fetchone()[0] == 1
        and admin.execute("select count(*) from public.publicidad_movimientos"
                          " where local_id = %s and tipo = 'bienvenida'",
                          (local_c,)).fetchone()[0] == 1,
        'un solo cobro y una sola bienvenida')
    afirmar(
        admin.execute('select saldo from public.publicidad_saldos'
                      ' where local_id = %s', (local_c,)).fetchone()[0] == 150 - 7,
        'el saldo bajo una sola vez (150 - 7 = 143)')

    def pedir_creditos(local, clave, ahora):
        """publicidad_pedir_creditos_en (la interna, con reloj)."""
        return ('select public.publicidad_pedir_creditos_en(%s, %s, %s::timestamptz)',
                (local, clave, ahora))

    def regalo_sin_saldo(dueno, nombre):
        """Un local sin creditos (se le quita la bienvenida): puede pedir."""
        local_x = _local(admin, dueno, nombre)
        admin.execute('select public.publicidad_asegurar_local(%s, now())', (local_x,))
        admin.execute("select public.publicidad_acreditar(%s, -150, 'ajuste', 'Prueba')",
                      (local_x,))
        return local_x

    print()
    print('=== C7 · DOS PEDIDOS DE CREDITOS DEL MISMO DIA, A LA VEZ ===')
    # Dos toques (o dos telefonos) con claves distintas: uno recibe los 15
    # creditos y el otro, que se queda esperando al bloqueo del saldo, ve el
    # regalo del primero y recibe YA_PEDIDO_HOY.
    dueno_d = _usuario(admin, 50)
    local_d = regalo_sin_saldo(dueno_d, 'Local C7')
    error = _dos_a_la_vez(
        dsn, admin, dueno_d,
        pedir_creditos(local_d, uuid.uuid4(), ahora),
        pedir_creditos(local_d, uuid.uuid4(), ahora),
        rol='postgres')
    afirmar(error is not None and 'YA_PEDIDO_HOY:2030-03-07T04:00:00Z' in error,
            'el segundo pedido da YA_PEDIDO_HOY con la fecha de vuelta')
    afirmar(
        admin.execute("select count(*) from public.publicidad_movimientos"
                      " where local_id = %s and tipo = 'regalo'",
                      (local_d,)).fetchone()[0] == 1
        and admin.execute('select count(*) from public.publicidad_regalos'
                          ' where local_id = %s', (local_d,)).fetchone()[0] == 1,
        'queda un solo regalo en el libro')
    afirmar(
        admin.execute('select saldo from public.publicidad_saldos'
                      ' where local_id = %s', (local_d,)).fetchone()[0] == 15,
        'el saldo subio una sola vez (0 + 15 = 15)')

    print()
    print('=== C8 · LA MISMA CLAVE DE PEDIDO DOS VECES, A LA VEZ ===')
    # Un reintento por mala señal: la misma clave llega dos veces casi juntas.
    # Se regala una sola vez y las dos respuestas son buenas.
    dueno_e = _usuario(admin, 51)
    local_e = regalo_sin_saldo(dueno_e, 'Local C8')
    intento = pedir_creditos(local_e, uuid.uuid4(), ahora)
    error = _dos_a_la_vez(dsn, admin, dueno_e, intento, intento, rol='postgres')
    afirmar(error is None, 'el segundo intento no falla: devuelve el regalo ya hecho')
    afirmar(
        admin.execute("select count(*) from public.publicidad_movimientos"
                      " where local_id = %s and tipo = 'regalo'",
                      (local_e,)).fetchone()[0] == 1
        and admin.execute('select saldo from public.publicidad_saldos'
                          ' where local_id = %s', (local_e,)).fetchone()[0] == 15,
        'un solo regalo y el saldo en 15, no en 30')


# ----------------------------------------------------------------------------
@contextlib.contextmanager
def base_local(seed_antes: bool = False):
    """Una base nueva con todas las migraciones; se borra al salir.
    Entrega (dsn, conexion de admin)."""
    bin_ = _binarios()
    exe = '.exe' if sys.platform == 'win32' else ''
    datos = Path(tempfile.mkdtemp(prefix='pruebas_pg_'))
    puerto = _puerto_libre()
    dsn = f'host=localhost port={puerto} user=postgres dbname=postgres'
    subprocess.run(
        [str(bin_ / f'initdb{exe}'), '-D', str(datos / 'base'), '-U', 'postgres',
         '-E', 'UTF8', '--locale-provider=builtin', '--builtin-locale=C.UTF-8',
         '--auth=trust'],
        check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    opciones = f'-p {puerto} -c listen_addresses=localhost'
    if sys.platform != 'win32':
        # El socket va en la carpeta temporal: el lugar de fabrica
        # (/var/run/postgresql) puede no existir o no ser escribible.
        opciones += f' -k {datos}'
    # Sin tuberias: el servidor hereda la salida, y con una tuberia abierta
    # quien lo lanzo se quedaria esperando a que termine.
    arranque = subprocess.run(
        [str(bin_ / f'pg_ctl{exe}'), '-D', str(datos / 'base'), '-l',
         str(datos / 'servidor.log'), '-o', opciones, '-w', 'start'],
        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
    )
    if arranque.returncode != 0:
        registro = datos / 'servidor.log'
        print(registro.read_text(errors='replace') if registro.exists() else '')
        shutil.rmtree(datos, ignore_errors=True)
        raise Fallo('Postgres no arranco (arriba, su registro)')
    try:
        with psycopg.connect(dsn, autocommit=True) as admin:
            admin.add_notice_handler(
                lambda aviso: print(aviso.message_primary)
                if aviso.message_primary else None
            )
            print('=== BASE LOCAL ===')
            armar_base(admin, seed_antes)
            yield dsn, admin
    finally:
        subprocess.run(
            [str(bin_ / f'pg_ctl{exe}'), '-D', str(datos / 'base'), 'stop', '-m', 'fast'],
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
        shutil.rmtree(datos, ignore_errors=True)


def main() -> int:
    try:
        with base_local('--seed-antes' in sys.argv[1:]) as (dsn, admin):
            correr_pruebas_sql(admin)
            correr_pruebas_concurrencia(dsn, admin)
        print()
        print('TODAS LAS PRUEBAS PASARON')
        return 0
    except Fallo as fallo:
        print()
        print(f'FALLO: {fallo}')
        return 1


if __name__ == '__main__':
    sys.exit(main())
