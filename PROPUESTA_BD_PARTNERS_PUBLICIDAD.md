# Propuesta de base de datos: Umarket Partners y Publicidad

**Estado:** propuesta para revisar. No se creó ninguna tabla, no se corrió ninguna migración y no se tocó Supabase de producción.
**Fecha:** 3 de diciembre de 2026
**Base revisada:** las 73 migraciones de `Backend/supabase/migrations` (de `20260726120000` a `20261125150000`).

La app ya tiene las dos funciones andando con datos simulados en memoria (`RegistroPartners`, `ControladorPublicidad`). Este documento dice qué tablas, reglas y funciones harían falta para conectarlas, reutilizando todo lo que ya existe.

---

## 1. Qué hay hoy y qué se reutiliza

| Ya existe | Para qué sirve aquí | Cambio propuesto |
|---|---|---|
| `profiles` (`full_name`, `career`) | Nombre y carrera del Partner. No se copian. | Ninguno, salvo `university_id` (ver §2). |
| `stores` (`owner_id`) | El local que contrata y el que anuncia. `owner_id` es la base de todos los permisos. | `university_id` (ver §2). |
| `products` | Producto que se asigna a una jornada o que se anuncia. | Ninguno. |
| `quick_sales` | Ventas en mano. Ya guarda una foto del producto y del precio. | Agregar `jornada_id` y `metodo_pago`. Las ventas del Partner van aquí. |
| `mensajes_pedido` + `enviar_mensaje()` | El chat y su filtro de contenido. Partners usa la misma pantalla. | Permitir hilos que no son de un pedido (§4.4). |
| `notifications` (`order_id`, `store_id`, `product_id`) | La bandeja general. | Nuevos tipos, `acuerdo_id`, `campana_id` y una clave para no repetir (§6). |
| `institutional_domains` | Dominio de correo por institución. | Pasa a apuntar a una universidad (§2). |
| `advertisements` | Banners que publica un administrador. | **No se reutiliza.** Tiene otra vida (sin créditos, sin franjas, sin dueño local). Mezclarlas complica sus políticas. Las campañas de los locales van aparte. |
| `soy_administrador()` | Chequeo de admin. | Se usa en las políticas de moderación. |
| `pg_cron` (ya en uso) | Avisos programados. | Un trabajo por minuto (§6). |

Tablas nuevas: **13**. Cada una se justifica en su sección. Ninguna se duplica por universidad.

---

## 2. Varias universidades sin tablas duplicadas

Hoy el sistema distingue instituciones solo por `institutional_domains.domain`. Para crecer sin copiar tablas, una columna `university_id` alcanza.

```sql
create table public.universities (
  id         uuid primary key default gen_random_uuid(),
  slug       text not null unique,          -- 'upsa'
  name       text not null,
  timezone   text not null default 'America/La_Paz',
  is_active  boolean not null default true,
  created_at timestamptz not null default now()
);

alter table public.institutional_domains add column university_id uuid references public.universities(id);
alter table public.profiles add column university_id uuid references public.universities(id);
alter table public.stores   add column university_id uuid references public.universities(id);

create index profiles_university_idx on public.profiles (university_id);
create index stores_university_idx   on public.stores (university_id) where is_active;
```

- `profiles.university_id` se llena al completar el onboarding, a partir del dominio del correo. El usuario no la elige ni la edita.
- `stores.university_id` se copia del dueño al crear el local con un trigger. Así se filtra sin hacer un join a `profiles`.
- El directorio de Partners, la capacidad de publicidad y las estadísticas filtran por `university_id`. Una universidad nunca ve los datos de otra.
- `timezone` importa: "hoy", "esta hora" y "la jornada empieza" se calculan en la hora de cada campus, no en UTC.

Migración de datos: crear `upsa`, asignarla a los dominios actuales y llenar `profiles` y `stores` con un `update`. Hecho eso, `not null`.

---

## 3. Umarket Partners

### 3.1 Perfil del Partner

Una fila por estudiante inscrito. Nombre y carrera salen de `profiles`.

```sql
create table public.partner_perfiles (
  user_id           uuid primary key references public.profiles(id) on delete cascade,
  university_id     uuid not null references public.universities(id),
  foto_path         text not null,                 -- bucket privado 'partners'
  presentacion      text not null check (length(trim(presentacion)) between 1 and 240),
  experiencia       text not null default '' check (length(experiencia) <= 240),
  habilidades       text[] not null check (
                      cardinality(habilidades) between 1 and 7
                      and habilidades <@ array['ventas','comunicacion','atencion',
                        'marketing','publicidad','videos','redes']),
  otras_habilidades text not null default '' check (length(otras_habilidades) <= 80),
  pago_diario_bs    numeric(10,2) not null check (pago_diario_bs > 0),
  activo            boolean not null default true,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now()
);

create index partner_perfiles_directorio_idx
  on public.partner_perfiles (university_id) where activo;
```

- `habilidades` va como `text[]` con una lista cerrada. Son siete etiquetas fijas, así que una tabla puente no aporta nada.
- La foto va a un bucket **privado** `partners`. Solo la leen el propio Partner y los dueños de un local de su universidad, con URLs firmadas. La app no la analiza ni deduce nada de ella.
- Los textos pasan por el mismo filtro de contenido que el resto (`filtrar_contenido` o el equivalente que hoy usa `enviar_mensaje`).

### 3.2 Disponibilidad semanal declarada

```sql
create extension if not exists btree_gist;   -- = en exclusiones junto a &&

create table public.partner_disponibilidad (
  id         uuid primary key default gen_random_uuid(),
  partner_id uuid not null references public.partner_perfiles(user_id) on delete cascade,
  dia_semana smallint not null check (dia_semana between 1 and 7),   -- 1 = lunes
  horas      int4range not null check (
               not isempty(horas) and lower(horas) >= 0 and upper(horas) <= 24),
  exclude using gist (partner_id with =, dia_semana with =, horas with &&)
);
```

- `int4range` en horas enteras, `[8,13)`: lo mismo que `Intervalo(8, 13)` en la app.
- La exclusión impide declarar dos tramos que se pisan el mismo día.
- La disponibilidad **libre** no se guarda. Se calcula: lo declarado menos lo comprometido (§3.4). Así nunca queda desfasada.

### 3.3 Acuerdos (invitación y aceptación de las dos partes)

```sql
create type public.estado_acuerdo as enum
  ('invitada', 'aceptada', 'rechazada', 'cancelada', 'finalizada');

create table public.partner_acuerdos (
  id             uuid primary key default gen_random_uuid(),
  university_id  uuid not null references public.universities(id),
  store_id       uuid not null references public.stores(id) on delete cascade,
  partner_id     uuid not null references public.partner_perfiles(user_id) on delete cascade,
  invitado_por   uuid not null references public.profiles(id),
  inicio         date not null,
  fin            date,                                 -- null = cada semana
  dias           smallint[] not null check (
                   cardinality(dias) between 1 and 7 and dias <@ array[1,2,3,4,5,6,7]::smallint[]),
  horas          int4range not null check (not isempty(horas) and lower(horas) >= 0 and upper(horas) <= 24),
  pago_diario_bs numeric(10,2) not null check (pago_diario_bs > 0),
  estado         public.estado_acuerdo not null default 'invitada',
  respondido_en  timestamptz,
  terminado_por  uuid references public.profiles(id),
  created_at     timestamptz not null default now(),
  check (fin is null or fin >= inicio)
);

create index partner_acuerdos_store_idx   on public.partner_acuerdos (store_id, estado);
create index partner_acuerdos_partner_idx on public.partner_acuerdos (partner_id, estado);
create index partner_acuerdos_vigentes_idx on public.partner_acuerdos (store_id)
  where estado = 'aceptada';                           -- insignia pública
```

La invitación lleva **solo** lo que pidieron: local, inicio, días, horas, pago por día y fin (o semanal). No guarda tipo de actividad, ubicación ni jornada completa.

Las transiciones válidas las controla una función, nunca un `update` directo:

| Desde | Hacia | Quién |
|---|---|---|
| `invitada` | `aceptada` / `rechazada` | Solo el Partner |
| `aceptada` | `cancelada` | El Partner |
| `aceptada` | `finalizada` | El dueño del local |
| `aceptada` con `fin < hoy` | se muestra como terminada | Nadie: se calcula (`vigente = estado = 'aceptada' and (fin is null or fin >= hoy)`) |

### 3.4 Prevención de choques, también en acuerdos semanales

Un acuerdo cubre un día de la semana dentro de un rango de fechas, a ciertas horas. Esta tabla expande cada acuerdo **aceptado** a un renglón por día de la semana, para que Postgres rechace los choques por sí mismo:

```sql
create table public.partner_compromisos (
  acuerdo_id  uuid not null references public.partner_acuerdos(id) on delete cascade,
  partner_id  uuid not null,
  dia_semana  smallint not null check (dia_semana between 1 and 7),
  horas       int4range not null,
  vigencia    daterange not null,     -- '[inicio, fin]' o '[inicio,)' si es semanal
  primary key (acuerdo_id, dia_semana),
  exclude using gist (
    partner_id with =, dia_semana with =, horas with &&, vigencia with &&)
);
```

- Ana contratada lunes y martes de 08:00 a 12:00 crea dos filas (`1` y `2`). Sigue disponible el miércoles, y el lunes de 12:00 a 13:00, igual que en la simulación.
- Al **aceptar**, `responder_invitacion()` inserta las filas. Si otra aceptación ganó primero, la exclusión falla con `23P01` y la función devuelve `choca`. Eso cubre la carrera que el chequeo en el cliente no puede cubrir.
- Al **cancelar o finalizar**, se recorta el final de `vigencia` a hoy, o se borran las filas si el acuerdo no empezó. Las horas vuelven a estar libres sin hacer nada más.
- Además, al invitar y al aceptar se valida que cada día pedido esté **dentro** de `partner_disponibilidad`. Ese caso es "fuera de horario", distinto de un choque.

Disponibilidad libre de una fecha, la misma regla que `RegistroPartners.libresEn`:

```sql
-- declarado(dia) − compromisos que cubren esa fecha
select d.horas - c.horas ...   -- con range_agg/multirange (Postgres 14+)
```

Con `int4multirange` queda en una sola expresión: `range_agg(declarado) - range_agg(comprometido)`.

### 3.5 Jornadas, inventario asignado y cierre de caja

```sql
create table public.partner_jornadas (
  id                 uuid primary key default gen_random_uuid(),
  acuerdo_id         uuid not null references public.partner_acuerdos(id) on delete cascade,
  store_id           uuid not null references public.stores(id) on delete cascade,
  partner_id         uuid not null references public.partner_perfiles(user_id),
  fecha              date not null,
  estado             text not null default 'abierta' check (estado in ('abierta','cerrada')),
  efectivo_esperado  numeric(10,2),
  efectivo_contado   numeric(10,2),
  qr_total           numeric(10,2),
  cerrada_en         timestamptz,
  unique (acuerdo_id, fecha)
);
create index partner_jornadas_store_fecha_idx on public.partner_jornadas (store_id, fecha);
create index partner_jornadas_partner_fecha_idx on public.partner_jornadas (partner_id, fecha);

create table public.partner_jornada_productos (
  jornada_id      uuid not null references public.partner_jornadas(id) on delete cascade,
  product_id      uuid references public.products(id) on delete set null,
  product_name    text not null,            -- foto del momento, como quick_sales
  product_emoji   text not null default '🛍️',
  precio_unitario numeric(10,2) not null check (precio_unitario >= 0),
  entregadas      integer not null check (entregadas >= 0),
  devueltas       integer check (devueltas >= 0),
  primary key (jornada_id, product_id)
);

alter table public.quick_sales
  add column jornada_id  uuid references public.partner_jornadas(id) on delete set null,
  add column metodo_pago text check (metodo_pago in ('qr','efectivo'));
create index quick_sales_jornada_idx on public.quick_sales (jornada_id) where jornada_id is not null;
```

Las ventas del Partner son `quick_sales` con `seller_id = partner` y `jornada_id`. Mis finanzas las suma sin cambios.

### 3.6 Reputación privada

```sql
create table public.partner_valoraciones (
  jornada_id  uuid primary key references public.partner_jornadas(id) on delete cascade,
  store_id    uuid not null references public.stores(id) on delete cascade,
  partner_id  uuid not null references public.partner_perfiles(user_id) on delete cascade,
  puntualidad smallint not null check (puntualidad between 1 and 5),
  trato       smallint not null check (trato between 1 and 5),
  ventas      smallint not null check (ventas between 1 and 5),
  created_at  timestamptz not null default now()
);
create index partner_valoraciones_partner_idx on public.partner_valoraciones (partner_id);
```

- **Sin columna de comentarios.** Solo hay notas numéricas.
- Una valoración por jornada cerrada, la pone el dueño de ese local.
- Nadie lee la tabla directamente. El directorio usa `resumen_partner(partner_id)`, que devuelve solo promedios y cantidad, y solo si quien pregunta es dueño de un local activo de la misma universidad. **El Partner nunca recibe su propio puntaje ni el de otros**, ni siquiera por la API.

---

## 4. Permisos (RLS) y funciones

Pautas de todas las políticas: `(select auth.uid())` en vez de `auth.uid()` por fila; índices en las columnas que usan las políticas; `to authenticated` siempre junto a un chequeo de dueño. Las escrituras con reglas pasan por funciones.

### 4.1 Funciones auxiliares (esquema `private`, no expuesto)

```sql
create schema if not exists private;

create function private.soy_dueno(p_store uuid) returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.stores s
                 where s.id = p_store and s.owner_id = (select auth.uid()) and s.is_active);
$$;

create function private.tengo_local_en(p_university uuid) returns boolean ...;
create function private.mi_universidad() returns uuid ...;   -- de profiles
```

Van en `private` porque una función `security definer` en `public` queda expuesta a cualquier rol. Se revoca `execute` de `public`.

### 4.2 Políticas por tabla

| Tabla | select | insert / update / delete |
|---|---|---|
| `partner_perfiles` | Propio; o dueño de un local de la misma universidad (`private.tengo_local_en`) | Solo el propio (`user_id = (select auth.uid())`), con `using` y `with check` |
| `partner_disponibilidad` | Igual que el perfil | Solo el propio |
| `partner_acuerdos` | Las dos partes: el Partner o el dueño de `store_id` | Ninguna directa: `invitar_partner`, `responder_invitacion`, `cancelar_acuerdo`, `terminar_acuerdo` |
| `partner_compromisos` | Ninguna (solo funciones) | Ninguna directa |
| `partner_jornadas` / `_productos` | Las dos partes | Solo por funciones |
| `partner_valoraciones` | **Ninguna** | `valorar_jornada()` |
| `quick_sales` | Ya existe `seller_id = auth.uid()`. Agregar: dueño del local ve las de su `store_id` | Solo por funciones |

### 4.3 Permisos temporales del Partner

El Partner **no** recibe permisos sobre `products`, `stores` ni stock. Mientras dura su jornada puede llamar solo a estas funciones:

```sql
-- Vale solo si: el que llama es el Partner de esa jornada, el acuerdo está
-- aceptado, la jornada está abierta, es hoy (hora del campus) y la hora
-- actual cae en el horario acordado (con 30 min de margen).
create function private.puede_vender(p_jornada uuid) returns boolean ...;

create function public.registrar_venta_partner(
  p_jornada uuid, p_product uuid, p_cantidad int, p_metodo text) returns uuid
language plpgsql security definer set search_path = '' as $$
begin
  if not private.puede_vender(p_jornada) then raise exception 'SIN_PERMISO'; end if;
  -- cantidad <= entregadas − vendidas (con for update sobre la fila del producto)
  -- inserta en quick_sales con el precio de partner_jornada_productos
end $$;

create function public.cerrar_jornada(p_jornada uuid, p_efectivo_contado numeric) ...;
-- calcula esperado y QR desde quick_sales, guarda devueltas, estado 'cerrada'.
-- Solo el Partner o el dueño. Una vez cerrada, puede_vender() da false.
```

La app hoy **simula** estos límites ocultando botones. Con backend, el servidor tiene que hacerlos cumplir.

### 4.4 Chat: la misma tabla y el mismo filtro

`mensajes_pedido.order_id` hoy es `not null`. Propuesta mínima:

```sql
create table public.partner_conversaciones (
  id         uuid primary key default gen_random_uuid(),
  store_id   uuid not null references public.stores(id) on delete cascade,
  partner_id uuid not null references public.partner_perfiles(user_id) on delete cascade,
  created_at timestamptz not null default now(),
  unique (store_id, partner_id)
);

alter table public.mensajes_pedido
  alter column order_id drop not null,
  add column conversacion_id uuid references public.partner_conversaciones(id) on delete cascade,
  add column acuerdo_id      uuid references public.partner_acuerdos(id) on delete set null,
  add constraint mensaje_de_un_hilo check (num_nonnulls(order_id, conversacion_id) = 1);

create index mensajes_conversacion_idx
  on public.mensajes_pedido (conversacion_id, creado_en) where conversacion_id is not null;
```

- `enviar_mensaje_partner(p_conversacion, p_cuerpo)` reutiliza el mismo filtro de contenido que `enviar_mensaje`.
- Un mensaje con `acuerdo_id` es la invitación. La app ya lo dibuja como tarjeta (`mensajeEspecial`).
- Solo el dueño del local puede **abrir** una conversación nueva, desde el perfil, con "Contactar". El Partner contesta pero no inicia. Así nadie recibe mensajes de desconocidos.
- Hace falta revisar las políticas `mensajes_lectura` y `mensajes_marcar_leido` para que también acepten las dos partes de una conversación.

---

## 5. Publicidad

### 5.1 Campañas y franjas

```sql
create type public.destino_anuncio as enum ('local','producto','enlace');

create table public.campanas_locales (
  id             uuid primary key default gen_random_uuid(),
  university_id  uuid not null references public.universities(id),
  store_id       uuid not null references public.stores(id) on delete cascade,
  nombre         text not null check (length(trim(nombre)) between 1 and 60),
  medio_path     text not null,                -- bucket 'anuncios', foto o video elegido
  medio_tipo     text not null check (medio_tipo in ('foto','video')),
  anunciado      text not null check (length(trim(anunciado)) between 1 and 80),
  categoria_id   text not null references public.categories(id),
  subcategoria   text not null,
  destino        public.destino_anuncio not null,
  product_id     uuid references public.products(id) on delete set null,
  enlace_url     text check (enlace_url is null or enlace_url ~ '^https://[^\s/]+\.[^\s]+$'),
  dia            date not null,                -- un solo día, no pasa al siguiente
  costo_creditos integer not null check (costo_creditos > 0),
  pausada        boolean not null default false,
  created_at     timestamptz not null default now(),
  check ((destino = 'producto') = (product_id is not null)),
  check ((destino = 'enlace')   = (enlace_url is not null))
);
create index campanas_store_dia_idx on public.campanas_locales (store_id, dia desc);

create table public.publicidad_config (
  university_id      uuid primary key references public.universities(id),
  capacidad_por_hora smallint not null default 4 check (capacidad_por_hora > 0),
  hora_apertura      smallint not null default 7,
  hora_cierre        smallint not null default 22
);

create table public.campana_franjas (
  campana_id    uuid not null references public.campanas_locales(id) on delete cascade,
  university_id uuid not null,
  dia           date not null,
  hora          smallint not null check (hora between 0 and 23),
  posicion      smallint not null,             -- 1..capacidad_por_hora
  primary key (campana_id, hora),
  unique (university_id, dia, hora, posicion)  -- nunca más anuncios que lugares
);
create index campana_franjas_servir_idx on public.campana_franjas (university_id, dia, hora);
```

- **El estado no se guarda.** Esperando, en circulación, en pausa y finalizada salen de `dia`, las horas y `pausada`, igual que `Campana.estadoEn` en la app.
- El `unique (university_id, dia, hora, posicion)` es lo que garantiza la capacidad. Dos locales que reservan a la vez no pueden pasarse.
- El contenido es el archivo que eligió el local. No existe columna de "imagen de categoría", así que no hay forma de reemplazarlo por una genérica.

### 5.2 Smart Timing sin algoritmos complejos

```sql
create table public.publicidad_curvas (
  categoria_id text not null references public.categories(id),
  subcategoria text not null default '*',
  hora         smallint not null check (hora between 0 and 23),
  puntaje      real not null check (puntaje between 0 and 1),
  primary key (categoria_id, subcategoria, hora)
);
```

`programar_campana()`:

1. Calcula las horas libres de hoy: después de la hora actual, dentro del horario del campus y del producto, y con lugar.
2. Las ordena por `puntaje` y toma las mejores.
3. **Recorta las horas pedidas a las que se pueden entregar** antes de cobrar.

Las curvas empiezan con los valores de la simulación y después se ajustan a mano con `anuncio_estadisticas_hora`. No hay aprendizaje automático.

### 5.3 Créditos, reservas y movimientos

```sql
create table public.creditos_saldos (
  store_id  uuid primary key references public.stores(id) on delete cascade,
  saldo     integer not null default 0 check (saldo >= 0),
  reservado integer not null default 0 check (reservado >= 0 and reservado <= saldo)
);

create type public.motivo_credito as enum ('recarga','reserva','consumo','liberacion','ajuste');

create table public.creditos_movimientos (
  id         uuid primary key default gen_random_uuid(),
  store_id   uuid not null references public.stores(id) on delete cascade,
  motivo     public.motivo_credito not null,
  cantidad   integer not null check (cantidad <> 0),    -- + entra, − sale
  campana_id uuid references public.campanas_locales(id) on delete set null,
  pago_ref   text,                                      -- id del proveedor de pagos, el día que exista
  created_at timestamptz not null default now()
);
create index creditos_movimientos_store_idx on public.creditos_movimientos (store_id, created_at desc);

create table public.paquetes_creditos (
  id          smallint primary key,
  creditos    integer not null check (creditos > 0),
  regalo      integer not null default 0,
  precio_bs   numeric(10,2) not null check (precio_bs > 0),
  recomendado boolean not null default false,
  activo      boolean not null default true
);

create table public.tarifas_publicidad (
  horas    smallint primary key check (horas > 0),
  creditos integer not null check (creditos > 0)
);   -- 1→7, 2→12, 3→15... la misma tabla que TarifasPublicidad
```

- `programar_campana()` hace todo en **una transacción corta**: bloquea `creditos_saldos` (`for update`), revisa que `saldo − reservado >= costo`, reserva, inserta la campaña y las franjas, y registra el movimiento `reserva`. Si una franja choca, todo vuelve atrás y no se cobra nada.
- Cuando la campaña termina, un trabajo de `pg_cron` pasa la reserva a `consumo`.
- **Para decidir:** la app dice hoy que las horas pausadas no se recuperan. Si se quiere devolverlas, el mismo trabajo registra `liberacion` por las horas que no circularon.
- Recargas: hoy son simuladas. Una recarga real la insertaría solo el webhook del proveedor de pagos con `service_role`, nunca la app.
- Lectura: el dueño ve su saldo y sus movimientos. Ninguna escritura directa.

### 5.4 Eventos y estadísticas

```sql
create table public.anuncio_eventos (
  id          bigint generated always as identity primary key,
  campana_id  uuid not null references public.campanas_locales(id) on delete cascade,
  tipo        text not null check (tipo in ('impresion','toque','pedido')),
  user_id     uuid references public.profiles(id) on delete set null,
  order_id    uuid references public.orders(id) on delete set null,
  created_at  timestamptz not null default now()
);
create index anuncio_eventos_fecha_brin on public.anuncio_eventos using brin (created_at);

create table public.anuncio_estadisticas_hora (
  campana_id   uuid not null references public.campanas_locales(id) on delete cascade,
  hora         timestamptz not null,
  impresiones  integer not null default 0,
  toques       integer not null default 0,
  pedidos      integer not null default 0,
  ventas_bs    numeric(12,2) not null default 0,
  primary key (campana_id, hora)
);
```

- Los eventos crudos solo se insertan por `registrar_evento_anuncio()`. Las impresiones se mandan en lote desde la app, cada 30 segundos o al salir, para no hacer una llamada por anuncio visto.
- Un trabajo agrega por hora con `insert ... on conflict do update`, y los eventos se borran pasados 90 días. Si crecen mucho, se particiona `anuncio_eventos` por mes.
- Mis finanzas lee **solo** las agregadas: `ResultadosCampana` sale de una suma sobre `anuncio_estadisticas_hora`.
- Un pedido cuenta para un anuncio si llega con `campana_id` en el contexto. Habría que agregar la columna a `orders`, nula y sin índice hasta que se use.

---

## 6. Notificaciones

Todo va por la tabla `notifications` de siempre:

```sql
alter type public.tipo_notificacion add value if not exists 'partners_invitacion';
alter type public.tipo_notificacion add value if not exists 'partners_respuesta';
alter type public.tipo_notificacion add value if not exists 'partners_jornada';
alter type public.tipo_notificacion add value if not exists 'anuncio_proximo';
alter type public.tipo_notificacion add value if not exists 'anuncio_inicio';
alter type public.tipo_notificacion add value if not exists 'anuncio_resultados';

alter table public.notifications
  add column acuerdo_id uuid references public.partner_acuerdos(id) on delete cascade,
  add column campana_id uuid references public.campanas_locales(id) on delete cascade,
  add column clave      text;

create unique index notifications_sin_repetir
  on public.notifications (user_id, clave) where clave is not null;
```

- `clave` es la misma que usa la app (`anuncio:<id>`, `partners:<id>`, `partners:jornada:<id>:<fecha>`). Con `insert ... on conflict (user_id, clave) where clave is not null do update`, un aviso nuevo **reemplaza** al anterior del mismo tema. No hay duplicados.
- Disparadores:
  - En la misma transacción: invitación recibida, aceptada o rechazada (`responder_invitacion`) y anuncio programado.
  - Por `pg_cron` cada minuto: jornada por empezar (30 min antes), anuncio por empezar (15 min antes), anuncio circulando y anuncio terminado con resultados. Cada trabajo consulta solo las franjas de la hora siguiente, con el índice `campana_franjas_servir_idx`.
- El push web que ya existe sale de esa misma tabla, así que no se suma un canal nuevo.
- La app ya abre cada aviso en su contexto: el chat del acuerdo o el detalle de la campaña.

---

## 7. Orden sugerido para implementarlo

1. `universities` y `university_id` (§2). Es lo único que toca tablas existentes con datos.
2. Partners: perfiles, disponibilidad, acuerdos, compromisos y las funciones de invitar y responder. Después, el chat (§4.4).
3. Jornadas, ventas y cierre, reutilizando `quick_sales`.
4. Publicidad: créditos (todavía sin pagos reales), campañas, franjas y `programar_campana`.
5. Eventos y estadísticas, notificaciones y trabajos de `pg_cron`.
6. Antes de cada migración, correr los advisors de Supabase y probar las políticas con dos usuarios de prueba: el dueño del local y el Partner.

## 8. Decisiones abiertas

- ¿Se devuelven los créditos de las horas pausadas? (§5.3)
- ¿Capacidad por hora fija por universidad, o también por ubicación en la app? (§5.1)
- ¿Cuánto margen tiene un Partner para registrar ventas fuera de su horario? Se propuso 30 minutos. (§4.3)
- ¿Un Partner puede trabajar para locales de **otra** universidad? Esta propuesta dice que no.
- ¿Hace falta confirmar la identidad del estudiante (por ejemplo, con el código de alumno) antes de que aparezca en el directorio?
