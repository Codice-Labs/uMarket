-- ============================================================================
-- Publicidad: campañas por hora, creditos y capacidad
-- ============================================================================
-- El dueño de un local contrata HORAS de hoy para que su anuncio circule por
-- el campus: sube una foto o un video, dice que anuncia, a donde lleva (su
-- local, un producto o un enlace https) y elige las horas. Se paga con
-- creditos del local. Lo que reemplaza: RepositorioPublicidadSimulado y
-- ControladorPublicidad, que hoy viven en memoria en
-- Frontend/lib/funcionalidades/herramientas_comerciales/publicidad/.
--
-- Esta migracion trae el catalogo, el saldo, programar y pausar. Lo que se ve
-- circulando, las vistas, los avisos y los resultados van en
-- 20261203130600_publicidad_en_circulacion.sql.
--
-- LO QUE EL SERVIDOR HACE CUMPLIR (la app solo lo muestra)
--   · Nadie escribe las tablas: todo pasa por funciones. Las tablas tienen RLS
--     sin politicas y sin permisos para los roles de la API.
--   · El servidor VALIDA las horas, no las elige: Smart Timing (la curva por
--     categoria y hora) vive en el catalogo y la app elige con ella. Las horas
--     tienen que ser de hoy, posteriores a la hora actual y dentro del horario.
--   · Capacidad: 4 anuncios por hora para todo el campus y 1 por local y hora.
--     La cuenta vive en publicidad_ocupacion y se toma con un insert ... on
--     conflict do update ... where usados < capacidad, siempre con las horas
--     en orden ascendente: dos locales que piden el ultimo lugar se hacen cola
--     y el segundo recibe HORA_LLENA:<hora>. Todo o nada: si una hora falla, no
--     se cobra ni se reserva ninguna.
--   · Se cobra AL PROGRAMAR (un movimiento negativo del saldo del local, con el
--     saldo bloqueado y un check saldo >= 0). No hay reservas ni consumo por
--     hora. Pausar NO devuelve creditos.
--   · La misma clave (p_clave) dos veces programa una sola campaña y cobra una
--     sola vez: un reintento por mala señal no duplica el cobro.
--   · Los 150 creditos de bienvenida se dan una sola vez por local (indice
--     unico) la primera vez que abre Publicidad. Las recargas no se compran en
--     la app: las acredita un administrador desde el SQL Editor con
--     publicidad_acreditar (interna, sin permiso para la app).
--   · El estado de una campaña (esperando, circulando, en pausa, finalizada)
--     NO se guarda: sale de la hora y de la pausa.
--   · La publicidad tiene su propia taxonomia (publicidad_categorias); no se
--     toca `categories`. Los creditos de Publicidad no tienen nada que ver con
--     las fichas del casino.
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

-- ----------------------------------------------------------------------------
-- 1 · Catalogo: categorias, curvas de Smart Timing, formatos, tarifas, paquetes
-- ----------------------------------------------------------------------------
create table if not exists public.publicidad_categorias (
  id     text primary key check (id ~ '^[a-z]+$'),
  nombre text not null check (length(nombre) between 1 and 40),
  orden  smallint not null default 0
);

create table if not exists public.publicidad_subcategorias (
  categoria_id text not null references public.publicidad_categorias(id) on delete cascade,
  nombre       text not null check (length(nombre) between 1 and 40),
  orden        smallint not null default 0,
  primary key (categoria_id, nombre)
);

-- Cuanta gente mira cada cosa a cada hora (puntaje) y por que. Es la curva de
-- Smart Timing: la app la normaliza entre las horas libres y elige las mejores.
create table if not exists public.publicidad_curvas (
  categoria_id text not null,
  subcategoria text not null,
  hora         smallint not null check (hora between 0 and 23),
  puntaje      numeric(7,4) not null check (puntaje >= 0),
  motivo       text not null check (length(motivo) between 1 and 80),
  primary key (categoria_id, subcategoria, hora),
  foreign key (categoria_id, subcategoria)
    references public.publicidad_subcategorias(categoria_id, nombre) on delete cascade
);

-- Hoy solo existe la promocion directa. Los otros formatos (cuenta regresiva,
-- proximamente, interactiva) se agregan aqui con sus tarifas y los datos que
-- les sobren van en publicidad_campanas.detalles.
create table if not exists public.publicidad_formatos (
  id             text primary key check (id ~ '^[a-z_]+$'),
  nombre         text not null check (length(nombre) between 1 and 60),
  activo         boolean not null default true,
  -- Pasadas las horas de la tabla de tarifas, cada hora extra suma esto.
  por_hora_extra integer not null check (por_hora_extra >= 0)
);

create table if not exists public.publicidad_tarifas (
  formato  text not null references public.publicidad_formatos(id) on delete cascade,
  horas    smallint not null check (horas >= 1),
  creditos integer not null check (creditos > 0),
  primary key (formato, horas)
);

-- Lo que se mostraria si algun dia se compran creditos. Hoy no hay compra en la
-- app: solo se muestran.
create table if not exists public.publicidad_paquetes (
  id          smallint primary key,
  creditos    integer not null check (creditos > 0),
  precio_bs   numeric(10,2) not null check (precio_bs > 0),
  regalo      integer not null default 0 check (regalo >= 0),
  recomendado boolean not null default false,
  activo      boolean not null default true,
  orden       smallint not null default 0
);

-- Una sola fila.
create table if not exists public.publicidad_config (
  id                  boolean primary key default true check (id),
  hora_apertura       smallint not null default 7  check (hora_apertura between 0 and 23),
  hora_cierre         smallint not null default 22 check (hora_cierre between 1 and 24),
  lugares_por_hora    smallint not null default 4  check (lugares_por_hora >= 1),
  -- 0 apaga la bienvenida.
  creditos_bienvenida integer  not null default 150 check (creditos_bienvenida >= 0),
  check (hora_apertura < hora_cierre)
);

insert into public.publicidad_config (id) values (true) on conflict (id) do nothing;

insert into public.publicidad_formatos (id, nombre, por_hora_extra)
values ('directa', 'Promoción directa', 4)
on conflict (id) do nothing;

insert into public.publicidad_tarifas (formato, horas, creditos) values
  ('directa', 1, 7), ('directa', 2, 12), ('directa', 3, 15),
  ('directa', 4, 19), ('directa', 5, 23), ('directa', 6, 26)
on conflict (formato, horas) do nothing;

insert into public.publicidad_paquetes (id, creditos, precio_bs, regalo, recomendado, orden)
values (1, 50, 20, 0, false, 1),
       (2, 120, 45, 10, true, 2),
       (3, 280, 99, 30, false, 3)
on conflict (id) do nothing;

-- Categorias, subcategorias y curvas (horas 7 a 21): copiadas de _curva y
-- _motivo de repositorio_publicidad_simulado.dart.
insert into public.publicidad_categorias (id, nombre, orden) values
  ('comida', 'Comida', 1),
  ('bebidas', 'Bebidas', 2),
  ('postres', 'Postres', 3),
  ('tecnologia', 'Tecnología', 4),
  ('servicios', 'Servicios', 5),
  ('ropa', 'Ropa y accesorios', 6)
on conflict (id) do nothing;

insert into public.publicidad_subcategorias (categoria_id, nombre, orden) values
  ('comida', 'Desayuno', 1),
  ('comida', 'Almuerzo', 2),
  ('comida', 'Snacks', 3),
  ('bebidas', 'Café', 1),
  ('bebidas', 'Jugos', 2),
  ('bebidas', 'Refrescos', 3),
  ('postres', 'Repostería', 1),
  ('postres', 'Helados', 2),
  ('tecnologia', 'Celulares', 1),
  ('tecnologia', 'Accesorios', 2),
  ('servicios', 'Tutorías', 1),
  ('servicios', 'Impresiones', 2),
  ('servicios', 'Diseño', 3),
  ('ropa', 'Ropa', 1),
  ('ropa', 'Accesorios', 2)
on conflict (categoria_id, nombre) do nothing;

insert into public.publicidad_curvas (categoria_id, subcategoria, hora, puntaje, motivo) values
  ('comida', 'Desayuno', 7, 0.7100, 'antes de la primera clase'),
  ('comida', 'Desayuno', 8, 1.0406, 'antes de la primera clase'),
  ('comida', 'Desayuno', 9, 0.8886, 'antes de la primera clase'),
  ('comida', 'Desayuno', 10, 0.5494, 'antes de la primera clase'),
  ('comida', 'Desayuno', 11, 0.2259, 'la salida del mediodía'),
  ('comida', 'Desayuno', 12, 0.0445, 'la salida del mediodía'),
  ('comida', 'Desayuno', 13, 0.0035, 'la salida del mediodía'),
  ('comida', 'Desayuno', 14, 0.0001, 'la salida del mediodía'),
  ('comida', 'Desayuno', 15, 0.0000, 'muchas personas mirando'),
  ('comida', 'Desayuno', 16, 0.0000, 'muchas personas mirando'),
  ('comida', 'Desayuno', 17, 0.0000, 'muchas personas mirando'),
  ('comida', 'Desayuno', 18, 0.0000, 'la salida de la U'),
  ('comida', 'Desayuno', 19, 0.0000, 'la salida de la U'),
  ('comida', 'Desayuno', 20, 0.0000, 'la salida de la U'),
  ('comida', 'Desayuno', 21, 0.0000, 'la salida de la U'),
  ('comida', 'Almuerzo', 7, 0.0000, 'muchas personas mirando'),
  ('comida', 'Almuerzo', 8, 0.0007, 'muchas personas mirando'),
  ('comida', 'Almuerzo', 9, 0.0145, 'muchas personas mirando'),
  ('comida', 'Almuerzo', 10, 0.1353, 'muchas personas mirando'),
  ('comida', 'Almuerzo', 11, 0.5515, 'la salida del mediodía'),
  ('comida', 'Almuerzo', 12, 0.9836, 'la salida del mediodía'),
  ('comida', 'Almuerzo', 13, 0.7676, 'la salida del mediodía'),
  ('comida', 'Almuerzo', 14, 0.2621, 'la salida del mediodía'),
  ('comida', 'Almuerzo', 15, 0.0392, 'muchas personas mirando'),
  ('comida', 'Almuerzo', 16, 0.0031, 'muchas personas mirando'),
  ('comida', 'Almuerzo', 17, 0.0111, 'muchas personas mirando'),
  ('comida', 'Almuerzo', 18, 0.0812, 'la salida de la U'),
  ('comida', 'Almuerzo', 19, 0.2206, 'la salida de la U'),
  ('comida', 'Almuerzo', 20, 0.2206, 'la salida de la U'),
  ('comida', 'Almuerzo', 21, 0.0812, 'la salida de la U'),
  ('comida', 'Snacks', 7, 0.0229, 'muchas personas mirando'),
  ('comida', 'Snacks', 8, 0.1083, 'muchas personas mirando'),
  ('comida', 'Snacks', 9, 0.3289, 'muchas personas mirando'),
  ('comida', 'Snacks', 10, 0.6406, 'muchas personas mirando'),
  ('comida', 'Snacks', 11, 0.8002, 'la salida del mediodía'),
  ('comida', 'Snacks', 12, 0.6433, 'la salida del mediodía'),
  ('comida', 'Snacks', 13, 0.3489, 'la salida del mediodía'),
  ('comida', 'Snacks', 14, 0.2030, 'la salida del mediodía'),
  ('comida', 'Snacks', 15, 0.3106, 'muchas personas mirando'),
  ('comida', 'Snacks', 16, 0.5636, 'muchas personas mirando'),
  ('comida', 'Snacks', 17, 0.7003, 'muchas personas mirando'),
  ('comida', 'Snacks', 18, 0.5605, 'la salida de la U'),
  ('comida', 'Snacks', 19, 0.2878, 'la salida de la U'),
  ('comida', 'Snacks', 20, 0.0947, 'la salida de la U'),
  ('comida', 'Snacks', 21, 0.0200, 'la salida de la U'),
  ('bebidas', 'Café', 7, 0.5139, 'el café antes de clases'),
  ('bebidas', 'Café', 8, 0.9287, 'el café antes de clases'),
  ('bebidas', 'Café', 9, 0.9287, 'el café antes de clases'),
  ('bebidas', 'Café', 10, 0.5139, 'el café antes de clases'),
  ('bebidas', 'Café', 11, 0.1580, 'muchas personas mirando'),
  ('bebidas', 'Café', 12, 0.0366, 'muchas personas mirando'),
  ('bebidas', 'Café', 13, 0.0824, 'muchas personas mirando'),
  ('bebidas', 'Café', 14, 0.3206, 'muchas personas mirando'),
  ('bebidas', 'Café', 15, 0.6418, 'muchas personas mirando'),
  ('bebidas', 'Café', 16, 0.6418, 'muchas personas mirando'),
  ('bebidas', 'Café', 17, 0.3205, 'muchas personas mirando'),
  ('bebidas', 'Café', 18, 0.0799, 'la salida de la U'),
  ('bebidas', 'Café', 19, 0.0100, 'la salida de la U'),
  ('bebidas', 'Café', 20, 0.0006, 'la salida de la U'),
  ('bebidas', 'Café', 21, 0.0000, 'la salida de la U'),
  ('bebidas', 'Jugos', 7, 0.0308, 'muchas personas mirando'),
  ('bebidas', 'Jugos', 8, 0.0947, 'muchas personas mirando'),
  ('bebidas', 'Jugos', 9, 0.2273, 'muchas personas mirando'),
  ('bebidas', 'Jugos', 10, 0.4249, 'muchas personas mirando'),
  ('bebidas', 'Jugos', 11, 0.6216, 'muchas personas mirando'),
  ('bebidas', 'Jugos', 12, 0.7286, 'muchas personas mirando'),
  ('bebidas', 'Jugos', 13, 0.7531, 'muchas personas mirando'),
  ('bebidas', 'Jugos', 14, 0.8357, 'muchas personas mirando'),
  ('bebidas', 'Jugos', 15, 1.0280, 'muchas personas mirando'),
  ('bebidas', 'Jugos', 16, 1.0947, 'muchas personas mirando'),
  ('bebidas', 'Jugos', 17, 0.8315, 'muchas personas mirando'),
  ('bebidas', 'Jugos', 18, 0.4189, 'la salida de la U'),
  ('bebidas', 'Jugos', 19, 0.1369, 'la salida de la U'),
  ('bebidas', 'Jugos', 20, 0.0288, 'la salida de la U'),
  ('bebidas', 'Jugos', 21, 0.0039, 'la salida de la U'),
  ('bebidas', 'Refrescos', 7, 0.0308, 'muchas personas mirando'),
  ('bebidas', 'Refrescos', 8, 0.0947, 'muchas personas mirando'),
  ('bebidas', 'Refrescos', 9, 0.2273, 'muchas personas mirando'),
  ('bebidas', 'Refrescos', 10, 0.4249, 'muchas personas mirando'),
  ('bebidas', 'Refrescos', 11, 0.6216, 'muchas personas mirando'),
  ('bebidas', 'Refrescos', 12, 0.7286, 'muchas personas mirando'),
  ('bebidas', 'Refrescos', 13, 0.7531, 'muchas personas mirando'),
  ('bebidas', 'Refrescos', 14, 0.8357, 'muchas personas mirando'),
  ('bebidas', 'Refrescos', 15, 1.0280, 'muchas personas mirando'),
  ('bebidas', 'Refrescos', 16, 1.0947, 'muchas personas mirando'),
  ('bebidas', 'Refrescos', 17, 0.8315, 'muchas personas mirando'),
  ('bebidas', 'Refrescos', 18, 0.4189, 'la salida de la U'),
  ('bebidas', 'Refrescos', 19, 0.1369, 'la salida de la U'),
  ('bebidas', 'Refrescos', 20, 0.0288, 'la salida de la U'),
  ('bebidas', 'Refrescos', 21, 0.0039, 'la salida de la U'),
  ('postres', 'Repostería', 7, 0.0351, 'el recreo de la mañana'),
  ('postres', 'Repostería', 8, 0.2597, 'el recreo de la mañana'),
  ('postres', 'Repostería', 9, 0.7060, 'el recreo de la mañana'),
  ('postres', 'Repostería', 10, 0.7060, 'el recreo de la mañana'),
  ('postres', 'Repostería', 11, 0.2598, 'el recreo de la mañana'),
  ('postres', 'Repostería', 12, 0.0368, 'muchas personas mirando'),
  ('postres', 'Repostería', 13, 0.0186, 'muchas personas mirando'),
  ('postres', 'Repostería', 14, 0.1007, 'muchas personas mirando'),
  ('postres', 'Repostería', 15, 0.3604, 'el antojo de la tarde'),
  ('postres', 'Repostería', 16, 0.7748, 'el antojo de la tarde'),
  ('postres', 'Repostería', 17, 1.0000, 'el antojo de la tarde'),
  ('postres', 'Repostería', 18, 0.7748, 'el antojo de la tarde'),
  ('postres', 'Repostería', 19, 0.3604, 'el antojo de la tarde'),
  ('postres', 'Repostería', 20, 0.1007, 'el antojo de la tarde'),
  ('postres', 'Repostería', 21, 0.0169, 'el antojo de la tarde'),
  ('postres', 'Helados', 7, 0.0351, 'el recreo de la mañana'),
  ('postres', 'Helados', 8, 0.2597, 'el recreo de la mañana'),
  ('postres', 'Helados', 9, 0.7060, 'el recreo de la mañana'),
  ('postres', 'Helados', 10, 0.7060, 'el recreo de la mañana'),
  ('postres', 'Helados', 11, 0.2598, 'el recreo de la mañana'),
  ('postres', 'Helados', 12, 0.0368, 'muchas personas mirando'),
  ('postres', 'Helados', 13, 0.0186, 'muchas personas mirando'),
  ('postres', 'Helados', 14, 0.1007, 'muchas personas mirando'),
  ('postres', 'Helados', 15, 0.3604, 'el antojo de la tarde'),
  ('postres', 'Helados', 16, 0.7748, 'el antojo de la tarde'),
  ('postres', 'Helados', 17, 1.0000, 'el antojo de la tarde'),
  ('postres', 'Helados', 18, 0.7748, 'el antojo de la tarde'),
  ('postres', 'Helados', 19, 0.3604, 'el antojo de la tarde'),
  ('postres', 'Helados', 20, 0.1007, 'el antojo de la tarde'),
  ('postres', 'Helados', 21, 0.0169, 'el antojo de la tarde'),
  ('tecnologia', 'Celulares', 7, 0.0067, 'muchas personas mirando'),
  ('tecnologia', 'Celulares', 8, 0.0264, 'muchas personas mirando'),
  ('tecnologia', 'Celulares', 9, 0.0812, 'muchas personas mirando'),
  ('tecnologia', 'Celulares', 10, 0.1948, 'muchas personas mirando'),
  ('tecnologia', 'Celulares', 11, 0.3640, 'muchas personas mirando'),
  ('tecnologia', 'Celulares', 12, 0.5300, 'muchas personas mirando'),
  ('tecnologia', 'Celulares', 13, 0.6039, 'muchas personas mirando'),
  ('tecnologia', 'Celulares', 14, 0.5506, 'muchas personas mirando'),
  ('tecnologia', 'Celulares', 15, 0.4486, 'muchas personas mirando'),
  ('tecnologia', 'Celulares', 16, 0.4441, 'muchas personas mirando'),
  ('tecnologia', 'Celulares', 17, 0.6206, 'muchas personas mirando'),
  ('tecnologia', 'Celulares', 18, 0.8834, 'la salida de la U'),
  ('tecnologia', 'Celulares', 19, 1.0067, 'la salida de la U'),
  ('tecnologia', 'Celulares', 20, 0.8583, 'la salida de la U'),
  ('tecnologia', 'Celulares', 21, 0.5396, 'la salida de la U'),
  ('tecnologia', 'Accesorios', 7, 0.0067, 'muchas personas mirando'),
  ('tecnologia', 'Accesorios', 8, 0.0264, 'muchas personas mirando'),
  ('tecnologia', 'Accesorios', 9, 0.0812, 'muchas personas mirando'),
  ('tecnologia', 'Accesorios', 10, 0.1948, 'muchas personas mirando'),
  ('tecnologia', 'Accesorios', 11, 0.3640, 'muchas personas mirando'),
  ('tecnologia', 'Accesorios', 12, 0.5300, 'muchas personas mirando'),
  ('tecnologia', 'Accesorios', 13, 0.6039, 'muchas personas mirando'),
  ('tecnologia', 'Accesorios', 14, 0.5506, 'muchas personas mirando'),
  ('tecnologia', 'Accesorios', 15, 0.4486, 'muchas personas mirando'),
  ('tecnologia', 'Accesorios', 16, 0.4441, 'muchas personas mirando'),
  ('tecnologia', 'Accesorios', 17, 0.6206, 'muchas personas mirando'),
  ('tecnologia', 'Accesorios', 18, 0.8834, 'la salida de la U'),
  ('tecnologia', 'Accesorios', 19, 1.0067, 'la salida de la U'),
  ('tecnologia', 'Accesorios', 20, 0.8583, 'la salida de la U'),
  ('tecnologia', 'Accesorios', 21, 0.5396, 'la salida de la U'),
  ('servicios', 'Tutorías', 7, 0.0677, 'muchas personas mirando'),
  ('servicios', 'Tutorías', 8, 0.2056, 'muchas personas mirando'),
  ('servicios', 'Tutorías', 9, 0.4004, 'muchas personas mirando'),
  ('servicios', 'Tutorías', 10, 0.5000, 'muchas personas mirando'),
  ('servicios', 'Tutorías', 11, 0.4004, 'muchas personas mirando'),
  ('servicios', 'Tutorías', 12, 0.2056, 'muchas personas mirando'),
  ('servicios', 'Tutorías', 13, 0.0686, 'muchas personas mirando'),
  ('servicios', 'Tutorías', 14, 0.0219, 'muchas personas mirando'),
  ('servicios', 'Tutorías', 15, 0.0459, 'muchas personas mirando'),
  ('servicios', 'Tutorías', 16, 0.1726, 'muchas personas mirando'),
  ('servicios', 'Tutorías', 17, 0.4578, 'muchas personas mirando'),
  ('servicios', 'Tutorías', 18, 0.8226, 'la hora de estudiar'),
  ('servicios', 'Tutorías', 19, 1.0000, 'la hora de estudiar'),
  ('servicios', 'Tutorías', 20, 0.8226, 'la hora de estudiar'),
  ('servicios', 'Tutorías', 21, 0.4578, 'la hora de estudiar'),
  ('servicios', 'Impresiones', 7, 0.2494, 'muchas personas mirando'),
  ('servicios', 'Impresiones', 8, 0.5394, 'muchas personas mirando'),
  ('servicios', 'Impresiones', 9, 0.8572, 'muchas personas mirando'),
  ('servicios', 'Impresiones', 10, 1.0023, 'muchas personas mirando'),
  ('servicios', 'Impresiones', 11, 0.8741, 'muchas personas mirando'),
  ('servicios', 'Impresiones', 12, 0.6206, 'muchas personas mirando'),
  ('servicios', 'Impresiones', 13, 0.4960, 'muchas personas mirando'),
  ('servicios', 'Impresiones', 14, 0.5651, 'muchas personas mirando'),
  ('servicios', 'Impresiones', 15, 0.6211, 'muchas personas mirando'),
  ('servicios', 'Impresiones', 16, 0.4843, 'muchas personas mirando'),
  ('servicios', 'Impresiones', 17, 0.2472, 'muchas personas mirando'),
  ('servicios', 'Impresiones', 18, 0.0813, 'la salida de la U'),
  ('servicios', 'Impresiones', 19, 0.0171, 'la salida de la U'),
  ('servicios', 'Impresiones', 20, 0.0023, 'la salida de la U'),
  ('servicios', 'Impresiones', 21, 0.0002, 'la salida de la U'),
  ('servicios', 'Diseño', 7, 0.2494, 'muchas personas mirando'),
  ('servicios', 'Diseño', 8, 0.5394, 'muchas personas mirando'),
  ('servicios', 'Diseño', 9, 0.8572, 'muchas personas mirando'),
  ('servicios', 'Diseño', 10, 1.0023, 'muchas personas mirando'),
  ('servicios', 'Diseño', 11, 0.8741, 'muchas personas mirando'),
  ('servicios', 'Diseño', 12, 0.6206, 'muchas personas mirando'),
  ('servicios', 'Diseño', 13, 0.4960, 'muchas personas mirando'),
  ('servicios', 'Diseño', 14, 0.5651, 'muchas personas mirando'),
  ('servicios', 'Diseño', 15, 0.6211, 'muchas personas mirando'),
  ('servicios', 'Diseño', 16, 0.4843, 'muchas personas mirando'),
  ('servicios', 'Diseño', 17, 0.2472, 'muchas personas mirando'),
  ('servicios', 'Diseño', 18, 0.0813, 'la salida de la U'),
  ('servicios', 'Diseño', 19, 0.0171, 'la salida de la U'),
  ('servicios', 'Diseño', 20, 0.0023, 'la salida de la U'),
  ('servicios', 'Diseño', 21, 0.0002, 'la salida de la U'),
  ('ropa', 'Ropa', 7, 0.0067, 'muchas personas mirando'),
  ('ropa', 'Ropa', 8, 0.0264, 'muchas personas mirando'),
  ('ropa', 'Ropa', 9, 0.0812, 'muchas personas mirando'),
  ('ropa', 'Ropa', 10, 0.1948, 'muchas personas mirando'),
  ('ropa', 'Ropa', 11, 0.3640, 'muchas personas mirando'),
  ('ropa', 'Ropa', 12, 0.5300, 'muchas personas mirando'),
  ('ropa', 'Ropa', 13, 0.6039, 'muchas personas mirando'),
  ('ropa', 'Ropa', 14, 0.5506, 'muchas personas mirando'),
  ('ropa', 'Ropa', 15, 0.4486, 'muchas personas mirando'),
  ('ropa', 'Ropa', 16, 0.4441, 'muchas personas mirando'),
  ('ropa', 'Ropa', 17, 0.6206, 'muchas personas mirando'),
  ('ropa', 'Ropa', 18, 0.8834, 'la salida de la U'),
  ('ropa', 'Ropa', 19, 1.0067, 'la salida de la U'),
  ('ropa', 'Ropa', 20, 0.8583, 'la salida de la U'),
  ('ropa', 'Ropa', 21, 0.5396, 'la salida de la U'),
  ('ropa', 'Accesorios', 7, 0.0067, 'muchas personas mirando'),
  ('ropa', 'Accesorios', 8, 0.0264, 'muchas personas mirando'),
  ('ropa', 'Accesorios', 9, 0.0812, 'muchas personas mirando'),
  ('ropa', 'Accesorios', 10, 0.1948, 'muchas personas mirando'),
  ('ropa', 'Accesorios', 11, 0.3640, 'muchas personas mirando'),
  ('ropa', 'Accesorios', 12, 0.5300, 'muchas personas mirando'),
  ('ropa', 'Accesorios', 13, 0.6039, 'muchas personas mirando'),
  ('ropa', 'Accesorios', 14, 0.5506, 'muchas personas mirando'),
  ('ropa', 'Accesorios', 15, 0.4486, 'muchas personas mirando'),
  ('ropa', 'Accesorios', 16, 0.4441, 'muchas personas mirando'),
  ('ropa', 'Accesorios', 17, 0.6206, 'muchas personas mirando'),
  ('ropa', 'Accesorios', 18, 0.8834, 'la salida de la U'),
  ('ropa', 'Accesorios', 19, 1.0067, 'la salida de la U'),
  ('ropa', 'Accesorios', 20, 0.8583, 'la salida de la U'),
  ('ropa', 'Accesorios', 21, 0.5396, 'la salida de la U')
on conflict (categoria_id, subcategoria, hora) do nothing;

-- ----------------------------------------------------------------------------
-- 2 · Saldo, campañas y capacidad
-- ----------------------------------------------------------------------------
create table if not exists public.publicidad_saldos (
  local_id       uuid primary key references public.stores(id) on delete cascade,
  saldo          integer not null default 0 check (saldo >= 0),
  actualizado_en timestamptz not null default now()
);

-- Una campaña: horas sueltas dentro de UN dia. El estado no se guarda.
create table if not exists public.publicidad_campanas (
  id           uuid primary key default gen_random_uuid(),
  local_id     uuid not null references public.stores(id) on delete cascade,
  dia          date not null,
  nombre       text not null check (length(nombre) between 1 and 60),
  -- La foto o el video, en el bucket publico `anuncios` (<uid>/...).
  medio_path   text not null check (length(medio_path) between 3 and 200),
  medio_tipo   text not null check (medio_tipo in ('foto', 'video')),
  medio_nombre text not null check (length(medio_nombre) between 1 and 100),
  -- Lo que se anuncia, como lo escribio el local ("brownies").
  anunciado    text not null check (length(anunciado) between 1 and 80),
  categoria    text not null,
  subcategoria text not null,
  destino      text not null check (destino in ('local', 'producto', 'enlace')),
  -- Si borran el producto la campaña sigue (apunta al local): por eso es
  -- opcional aunque el destino sea 'producto'. La exigencia va en la funcion
  -- que programa, no aqui.
  product_id   uuid references public.products(id) on delete set null,
  enlace       text check (enlace is null or length(enlace) <= 300),
  formato      text not null default 'directa' references public.publicidad_formatos(id),
  detalles     jsonb not null default '{}'::jsonb,
  costo        integer not null check (costo > 0),
  pausada      boolean not null default false,
  -- Para no repetir un aviso: 'espera', 'pronto:11', 'circula:11', 'pausa', 'fin'.
  ultimo_aviso text,
  clave        uuid,
  creada_en    timestamptz not null default now(),
  foreign key (categoria, subcategoria)
    references public.publicidad_subcategorias(categoria_id, nombre),
  constraint publicidad_producto_solo_de_producto
    check (destino = 'producto' or product_id is null),
  constraint publicidad_enlace_solo_de_enlace
    check ((destino = 'enlace') = (enlace is not null)),
  constraint publicidad_detalles_objeto
    check (jsonb_typeof(detalles) = 'object')
);

create index if not exists publicidad_campanas_local_idx
  on public.publicidad_campanas (local_id, dia desc);
create index if not exists publicidad_campanas_dia_idx
  on public.publicidad_campanas (dia);
create index if not exists publicidad_campanas_producto_idx
  on public.publicidad_campanas (product_id) where product_id is not null;
-- La misma clave dos veces en un local es la misma campaña.
create unique index if not exists publicidad_campanas_clave_idx
  on public.publicidad_campanas (local_id, clave) where clave is not null;

-- Las horas de una campaña. local_id y dia se repiten aqui para que el indice
-- unico diga "un local, una hora, un solo anuncio" sin juntar tablas.
create table if not exists public.publicidad_franjas (
  campana_id uuid not null references public.publicidad_campanas(id) on delete cascade,
  local_id   uuid not null,
  dia        date not null,
  hora       smallint not null check (hora between 0 and 23),
  primary key (campana_id, hora)
);

create unique index if not exists publicidad_franjas_local_hora_idx
  on public.publicidad_franjas (local_id, dia, hora);
create index if not exists publicidad_franjas_dia_hora_idx
  on public.publicidad_franjas (dia, hora);

-- Cuantos lugares de cada hora estan tomados. Sin columna de posicion: solo
-- importa cuantos.
create table if not exists public.publicidad_ocupacion (
  dia    date not null,
  hora   smallint not null check (hora between 0 and 23),
  usados smallint not null check (usados >= 0),
  primary key (dia, hora)
);

create table if not exists public.publicidad_movimientos (
  id            uuid primary key default gen_random_uuid(),
  local_id      uuid not null references public.stores(id) on delete cascade,
  tipo          text not null check (tipo in ('bienvenida', 'recarga', 'campana', 'ajuste')),
  cantidad      integer not null check (cantidad <> 0),
  saldo_despues integer not null check (saldo_despues >= 0),
  concepto      text not null check (length(concepto) between 1 and 200),
  campana_id    uuid references public.publicidad_campanas(id) on delete set null,
  creado_en     timestamptz not null default now()
);

create index if not exists publicidad_movimientos_local_idx
  on public.publicidad_movimientos (local_id, creado_en desc);
-- La bienvenida es una sola por local.
create unique index if not exists publicidad_bienvenida_unica_idx
  on public.publicidad_movimientos (local_id) where tipo = 'bienvenida';

-- Cerradas: ninguna tabla se toca desde la app.
alter table public.publicidad_categorias    enable row level security;
alter table public.publicidad_subcategorias enable row level security;
alter table public.publicidad_curvas        enable row level security;
alter table public.publicidad_formatos      enable row level security;
alter table public.publicidad_tarifas       enable row level security;
alter table public.publicidad_paquetes      enable row level security;
alter table public.publicidad_config        enable row level security;
alter table public.publicidad_saldos        enable row level security;
alter table public.publicidad_campanas      enable row level security;
alter table public.publicidad_franjas       enable row level security;
alter table public.publicidad_ocupacion     enable row level security;
alter table public.publicidad_movimientos   enable row level security;

revoke all on public.publicidad_categorias, public.publicidad_subcategorias,
              public.publicidad_curvas, public.publicidad_formatos,
              public.publicidad_tarifas, public.publicidad_paquetes,
              public.publicidad_config, public.publicidad_saldos,
              public.publicidad_campanas, public.publicidad_franjas,
              public.publicidad_ocupacion, public.publicidad_movimientos
  from anon, authenticated;

-- Los avisos de una campaña se van con la campaña.
alter table public.notifications drop constraint if exists notifications_campana_fk;
alter table public.notifications add constraint notifications_campana_fk
  foreign key (campana_id) references public.publicidad_campanas(id) on delete cascade;
create index if not exists notifications_campana_idx
  on public.notifications (campana_id) where campana_id is not null;

-- ----------------------------------------------------------------------------
-- 3 · El medio: bucket publico `anuncios`
-- ----------------------------------------------------------------------------
-- La foto o el video del anuncio. Publico en lectura (lo ve todo el campus y el
-- telefono lo cachea); cada quien escribe solo en su carpeta (<uid>/...). Con
-- limite de tamaño y tipos cerrados.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('anuncios', 'anuncios', true, 52428800,
        array['image/jpeg', 'image/png', 'image/webp', 'video/mp4', 'video/quicktime'])
on conflict (id) do update
  set public = excluded.public,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists anuncios_lectura on storage.objects;
create policy anuncios_lectura
  on storage.objects for select to authenticated
  using (bucket_id = 'anuncios');

drop policy if exists anuncios_subir on storage.objects;
create policy anuncios_subir
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'anuncios'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

drop policy if exists anuncios_actualizar on storage.objects;
create policy anuncios_actualizar
  on storage.objects for update to authenticated
  using (
    bucket_id = 'anuncios'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  )
  with check (
    bucket_id = 'anuncios'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

drop policy if exists anuncios_borrar on storage.objects;
create policy anuncios_borrar
  on storage.objects for delete to authenticated
  using (
    bucket_id = 'anuncios'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

-- ----------------------------------------------------------------------------
-- 4 · Piezas internas: hora, costo, momento de una campaña
-- ----------------------------------------------------------------------------
create or replace function public.publicidad_hoy(p_ahora timestamptz)
returns date
language sql
stable
set search_path = public
as $$
  select (p_ahora at time zone 'America/La_Paz')::date;
$$;

create or replace function public.publicidad_hora(p_ahora timestamptz)
returns integer
language sql
stable
set search_path = public
as $$
  select extract(hour from p_ahora at time zone 'America/La_Paz')::integer;
$$;

-- Creditos por cantidad de horas en un dia. Mas horas, mas barata cada una:
-- 1 -> 7, 2 -> 12, 3 -> 15, 4 -> 19, 5 -> 23, 6 -> 26, y pasadas las de la tabla
-- cada hora extra suma por_hora_extra (8 horas = 26 + 2 * 4 = 34). 0 horas, 0.
create or replace function public.publicidad_costo(
  p_horas integer, p_formato text default 'directa'
)
returns integer
language plpgsql
stable
set search_path = public
as $$
declare
  v_extra   integer;
  v_ultima  integer;
  v_credito integer;
begin
  if p_horas is null or p_horas <= 0 then
    return 0;
  end if;

  select f.por_hora_extra into v_extra
    from public.publicidad_formatos f where f.id = p_formato;
  if not found then
    raise exception 'FORMATO_INVALIDO' using errcode = '22023';
  end if;

  select t.creditos into v_credito
    from public.publicidad_tarifas t where t.formato = p_formato and t.horas = p_horas;
  if found then
    return v_credito;
  end if;

  select max(t.horas) into v_ultima
    from public.publicidad_tarifas t where t.formato = p_formato;
  if v_ultima is null or p_horas < v_ultima then
    raise exception 'TARIFA_INEXISTENTE' using errcode = '22023';
  end if;
  select t.creditos into v_credito
    from public.publicidad_tarifas t where t.formato = p_formato and t.horas = v_ultima;
  return v_credito + (p_horas - v_ultima) * v_extra;
end;
$$;

-- En que punto esta una campaña, en una palabra y su hora: 'fin', 'pausa',
-- 'circula:11', 'pronto:11' (empieza en 15 minutos o menos) o 'espera'. Es lo
-- mismo que _momento del controlador de la app. Las horas son de inicio.
create or replace function public.publicidad_momento(
  p_dia date, p_horas smallint[], p_pausada boolean, p_ahora timestamptz
)
returns text
language plpgsql
stable
set search_path = public
as $$
declare
  v_t      timestamp := p_ahora at time zone 'America/La_Paz';
  v_ultima integer;
  v_h      integer;
  v_inicio timestamp;
begin
  if p_horas is null or cardinality(p_horas) = 0 then
    return 'fin';
  end if;
  select max(h) into v_ultima from unnest(p_horas) h;
  if v_t >= p_dia::timestamp + make_interval(hours => v_ultima + 1) then
    return 'fin';
  end if;
  if p_pausada then
    return 'pausa';
  end if;
  for v_h in select h from unnest(p_horas) h order by h loop
    v_inicio := p_dia::timestamp + make_interval(hours => v_h);
    if v_t >= v_inicio and v_t < v_inicio + interval '1 hour' then
      return 'circula:' || v_h;
    end if;
  end loop;
  select min(h) into v_h from unnest(p_horas) h
   where p_dia::timestamp + make_interval(hours => h) > v_t;
  if v_h is not null
     and p_dia::timestamp + make_interval(hours => v_h) - v_t <= interval '15 minutes' then
    return 'pronto:' || v_h;
  end if;
  return 'espera';
end;
$$;

-- Los cuatro estados que se ven.
create or replace function public.publicidad_estado_visible(p_momento text)
returns text
language sql
immutable
as $$
  select case split_part(p_momento, ':', 1)
           when 'fin'    then 'finalizada'
           when 'pausa'  then 'pausada'
           when 'circula' then 'circulando'
           else 'esperando'
         end;
$$;

-- La puerta de todo lo que hace un dueño de local: que sea suyo y este activo.
create or replace function public.publicidad_exigir_dueno(p_local uuid)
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

-- Lo que viene de los resultados (20261203130600_publicidad_en_circulacion.sql
-- lo reemplaza): hasta que existan, nadie tiene vistas ni resultados.
create or replace function public.publicidad_resultados_de(p_campana uuid)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object('veces_mostrada', 0, 'toques', 0, 'pedidos', 0, 'ventas_bs', 0);
$$;

-- ----------------------------------------------------------------------------
-- 5 · Saldo: bloquear, bienvenida y recargas
-- ----------------------------------------------------------------------------
-- Crea la fila del saldo si no existe y la BLOQUEA hasta que termine la
-- transaccion. Todo lo que cobra o acredita pasa por aqui: dos cobros del mismo
-- local se hacen cola. Interna.
create or replace function public.publicidad_saldo_bloqueado(p_local uuid)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_saldo integer;
begin
  insert into public.publicidad_saldos (local_id) values (p_local)
  on conflict (local_id) do nothing;
  select s.saldo into v_saldo
    from public.publicidad_saldos s where s.local_id = p_local for update;
  return v_saldo;
end;
$$;

-- Bloquea el saldo y, si es la primera vez del local y la bienvenida no esta
-- apagada, la acredita. Una sola vez por local: el indice unico lo garantiza y
-- el bloqueo hace cola a quien llegue a la vez. Devuelve el saldo.
create or replace function public.publicidad_asegurar_local(
  p_local uuid, p_ahora timestamptz
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_saldo      integer := public.publicidad_saldo_bloqueado(p_local);
  v_bienvenida integer;
begin
  select c.creditos_bienvenida into v_bienvenida from public.publicidad_config c;
  if coalesce(v_bienvenida, 0) > 0
     and not exists (select 1 from public.publicidad_movimientos m
                      where m.local_id = p_local and m.tipo = 'bienvenida') then
    v_saldo := v_saldo + v_bienvenida;
    update public.publicidad_saldos
       set saldo = v_saldo, actualizado_en = p_ahora
     where local_id = p_local;
    insert into public.publicidad_movimientos
      (local_id, tipo, cantidad, saldo_despues, concepto, creado_en)
    values (p_local, 'bienvenida', v_bienvenida, v_saldo,
            'Créditos de bienvenida', p_ahora);
  end if;
  return v_saldo;
end;
$$;

-- Recarga o ajuste de creditos, a mano desde el SQL Editor. Interna: la app no
-- la ejecuta (no hay compra de creditos en la app). Devuelve el saldo nuevo.
--   select public.publicidad_acreditar('<id del local>', 50, 'recarga', 'Recarga de 50 créditos');
create or replace function public.publicidad_acreditar(
  p_local    uuid,
  p_cantidad integer,
  p_motivo   text,
  p_concepto text
)
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_saldo    integer;
  v_concepto text := btrim(coalesce(p_concepto, ''));
begin
  if p_motivo is null or p_motivo not in ('recarga', 'ajuste') then
    raise exception 'MOTIVO_INVALIDO' using errcode = '22023';
  end if;
  if p_cantidad is null or p_cantidad = 0 or (p_motivo = 'recarga' and p_cantidad < 0) then
    raise exception 'CANTIDAD_INVALIDA' using errcode = '22023';
  end if;
  if not exists (select 1 from public.stores s where s.id = p_local) then
    raise exception 'LOCAL_INEXISTENTE' using errcode = '22023';
  end if;
  if length(v_concepto) = 0 then
    v_concepto := case p_motivo when 'recarga' then 'Recarga de créditos'
                                else 'Ajuste de créditos' end;
  end if;
  if length(v_concepto) > 200 then
    raise exception 'CONCEPTO_INVALIDO' using errcode = '22023';
  end if;

  v_saldo := public.publicidad_saldo_bloqueado(p_local) + p_cantidad;
  if v_saldo < 0 then
    raise exception 'SALDO_INSUFICIENTE' using errcode = '22023';
  end if;
  update public.publicidad_saldos
     set saldo = v_saldo, actualizado_en = now()
   where local_id = p_local;
  insert into public.publicidad_movimientos
    (local_id, tipo, cantidad, saldo_despues, concepto)
  values (p_local, p_motivo, p_cantidad, v_saldo, v_concepto);
  return v_saldo;
end;
$$;

-- ----------------------------------------------------------------------------
-- 6 · Como se ve una campaña (jsonb, como el modelo Campana de la app)
-- ----------------------------------------------------------------------------
create or replace function public.publicidad_campana_json(
  c public.publicidad_campanas, p_ahora timestamptz
)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'id', c.id,
    'local_id', c.local_id,
    'nombre', c.nombre,
    'medio', jsonb_build_object(
      'path', c.medio_path, 'tipo', c.medio_tipo, 'nombre', c.medio_nombre),
    'anunciado', c.anunciado,
    'clasificacion', jsonb_build_object(
      'categoria', c.categoria, 'subcategoria', c.subcategoria),
    'destino', jsonb_build_object(
      'tipo', c.destino,
      'enlace', c.enlace,
      'producto', (select jsonb_build_object('id', p.id, 'nombre', p.name, 'emoji', p.emoji)
                     from public.products p where p.id = c.product_id),
      -- Lo borraron: la campaña sigue y lleva al local.
      'producto_borrado', c.destino = 'producto' and c.product_id is null),
    'dia', c.dia,
    'franjas', to_jsonb(f.horas),
    'costo', c.costo,
    'pausada', c.pausada,
    'estado', public.publicidad_estado_visible(
                public.publicidad_momento(c.dia, f.horas, c.pausada, p_ahora)),
    'formato', c.formato,
    'detalles', c.detalles,
    'resultados', public.publicidad_resultados_de(c.id),
    'creada_en', c.creada_en)
  from (select coalesce(array_agg(x.hora order by x.hora), '{}'::smallint[]) as horas
          from public.publicidad_franjas x where x.campana_id = c.id) f;
$$;

-- ----------------------------------------------------------------------------
-- 7 · Lo que lee la app
-- ----------------------------------------------------------------------------
-- Todo lo que no depende del local: horario, lugares, categorias con sus
-- curvas de Smart Timing, tarifas, paquetes y formatos.
create or replace function public.publicidad_catalogo()
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_c public.publicidad_config%rowtype;
begin
  if auth.uid() is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;
  select * into v_c from public.publicidad_config;

  return jsonb_build_object(
    'config', jsonb_build_object(
      'hora_apertura', v_c.hora_apertura,
      'hora_cierre', v_c.hora_cierre,
      'lugares_por_hora', v_c.lugares_por_hora,
      'max_por_local_por_hora', 1,
      'creditos_bienvenida', v_c.creditos_bienvenida),
    'categorias', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', ca.id,
               'nombre', ca.nombre,
               'subcategorias', (select coalesce(jsonb_agg(s.nombre order by s.orden, s.nombre),
                                                 '[]'::jsonb)
                                   from public.publicidad_subcategorias s
                                  where s.categoria_id = ca.id)
             ) order by ca.orden)
        from public.publicidad_categorias ca), '[]'::jsonb),
    'curvas', coalesce((
      select jsonb_agg(jsonb_build_object(
               'categoria', x.categoria_id,
               'subcategoria', x.subcategoria,
               'horas', x.horas
             ) order by x.orden_c, x.orden_s)
        from (select s.categoria_id, s.nombre as subcategoria,
                     ca.orden as orden_c, s.orden as orden_s,
                     (select jsonb_agg(jsonb_build_object(
                               'hora', cu.hora, 'puntaje', cu.puntaje, 'motivo', cu.motivo
                             ) order by cu.hora)
                        from public.publicidad_curvas cu
                       where cu.categoria_id = s.categoria_id
                         and cu.subcategoria = s.nombre) as horas
                from public.publicidad_subcategorias s
                join public.publicidad_categorias ca on ca.id = s.categoria_id) x
       where x.horas is not null), '[]'::jsonb),
    'tarifas', coalesce((
      select jsonb_object_agg(f.id, jsonb_build_object(
               'tabla', (select coalesce(jsonb_agg(jsonb_build_object(
                                  'horas', t.horas, 'creditos', t.creditos
                                ) order by t.horas), '[]'::jsonb)
                           from public.publicidad_tarifas t where t.formato = f.id),
               'por_hora_extra', f.por_hora_extra))
        from public.publicidad_formatos f), '{}'::jsonb),
    'paquetes', coalesce((
      select jsonb_agg(jsonb_build_object(
               'creditos', pq.creditos, 'precio_bs', pq.precio_bs,
               'regalo', pq.regalo, 'recomendado', pq.recomendado
             ) order by pq.orden, pq.id)
        from public.publicidad_paquetes pq where pq.activo), '[]'::jsonb),
    'formatos', coalesce((
      select jsonb_agg(jsonb_build_object(
               'id', f.id, 'nombre', f.nombre, 'activo', f.activo
             ) order by f.id)
        from public.publicidad_formatos f), '[]'::jsonb)
  );
end;
$$;

-- Todo lo que la pantalla de Publicidad necesita al abrir: la hora del
-- servidor, el saldo, las horas llenas de hoy, las que el local ya tiene, su
-- inventario, las campañas de los ultimos 30 dias y los ultimos 50
-- movimientos. La primera vez de un local acredita la bienvenida (una sola
-- vez, aunque se llame mil veces).
create or replace function public.publicidad_estado_en(p_local uuid, p_ahora timestamptz)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_hoy        date := public.publicidad_hoy(p_ahora);
  v_c          public.publicidad_config%rowtype;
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

  return jsonb_build_object(
    'ahora', p_ahora,
    'hoy', v_hoy,
    'saldo', coalesce((select s.saldo from public.publicidad_saldos s
                        where s.local_id = p_local), 0),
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
               order by x.creado_en desc, x.id limit 50) m), '[]'::jsonb)
  );
end;
$$;

create or replace function public.publicidad_estado(p_local uuid)
returns jsonb
language sql
security definer
set search_path = public
as $$
  select public.publicidad_estado_en(p_local, now());
$$;

-- ----------------------------------------------------------------------------
-- 8 · Programar una campaña
-- ----------------------------------------------------------------------------
-- VALIDA lo que la app eligio (con Smart Timing y el catalogo) y lo guarda
-- todo o nada. Devuelve {campana, saldo, repetida}. Errores: NO_AUTENTICADO,
-- LOCAL_AJENO, NOMBRE_INVALIDO, ANUNCIADO_INVALIDO, CONTENIDO_NO_PERMITIDO,
-- MEDIO_INVALIDO, MEDIO_AJENO, CATEGORIA_INVALIDA, DESTINO_INVALIDO,
-- PRODUCTO_AJENO, PRODUCTO_NO_DISPONIBLE, ENLACE_INVALIDO, SIN_HORAS,
-- HORAS_INVALIDAS, HORAS_REPETIDAS, FUERA_DE_HORARIO, HORA_PASADA, COSTO_CAMBIO,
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
  p_ahora          timestamptz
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

  -- La misma clave: es el mismo intento. No se cobra otra vez.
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

  -- Las horas: de hoy, posteriores a la actual, dentro del horario.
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
  if exists (select 1 from unnest(v_horas) h where h <= v_hora_actual) then
    raise exception 'HORA_PASADA' using errcode = '22023';
  end if;

  -- El costo lo calcula el servidor; la app dice cuanto esperaba pagar.
  v_costo := public.publicidad_costo(cardinality(v_horas), v_formato);
  if p_costo_esperado is distinct from v_costo then
    raise exception 'COSTO_CAMBIO' using errcode = '22023';
  end if;
  if v_saldo < v_costo then
    raise exception 'SALDO_INSUFICIENTE' using errcode = '22023';
  end if;

  -- Un anuncio por local y hora (el indice unico de franjas es la red de
  -- seguridad; el saldo bloqueado ya hace cola a este local).
  if exists (select 1 from public.publicidad_franjas f
              where f.local_id = p_local and f.dia = v_hoy and f.hora = any(v_horas)) then
    raise exception 'HORA_YA_CONTRATADA' using errcode = '22023';
  end if;

  -- Los lugares de cada hora, en orden ascendente (asi dos locales que piden
  -- horas distintas nunca se bloquean entre si). Si una hora esta llena, el
  -- error deshace las que ya se tomaron.
  foreach v_h in array v_horas loop
    insert into public.publicidad_ocupacion as o (dia, hora, usados)
    values (v_hoy, v_h, 1)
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
    (p_local, v_hoy, v_nombre, p_medio_path, p_medio_tipo, v_medio_nombre,
     v_anunciado, p_categoria, p_subcategoria, p_destino,
     case when p_destino = 'producto' then v_producto end,
     case when p_destino = 'enlace' then v_enlace end,
     v_formato, v_costo,
     public.publicidad_momento(v_hoy, v_horas, false, p_ahora), p_clave, p_ahora)
  returning * into v_campana;

  insert into public.publicidad_franjas (campana_id, local_id, dia, hora)
  select v_campana.id, p_local, v_hoy, h from unnest(v_horas) h;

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
    '«' || v_nombre || '» empieza hoy a las ' || lpad(v_horas[1]::text, 2, '0') || ':00.',
    null, v_campana.id);

  return jsonb_build_object(
    'campana', public.publicidad_campana_json(v_campana, p_ahora),
    'saldo', v_saldo,
    'repetida', false);
end;
$$;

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
  p_clave          uuid
)
returns jsonb
language sql
security definer
set search_path = public
as $$
  select public.publicidad_programar_en(
    p_local, p_nombre, p_medio_path, p_medio_tipo, p_medio_nombre, p_anunciado,
    p_categoria, p_subcategoria, p_destino, p_product_id, p_enlace, p_horas,
    p_costo_esperado, p_clave, now());
$$;

-- ----------------------------------------------------------------------------
-- 9 · Pausar y reanudar
-- ----------------------------------------------------------------------------
-- Pausar frena las horas que faltan. NO devuelve creditos: lo contratado ya se
-- cobro. Una campaña terminada no se pausa (CAMPANA_FINALIZADA).
create or replace function public.publicidad_pausar_en(
  p_campana uuid, p_pausada boolean, p_ahora timestamptz
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_c public.publicidad_campanas%rowtype;
begin
  if auth.uid() is null then
    raise exception 'NO_AUTENTICADO' using errcode = '42501';
  end if;
  if p_pausada is null then
    raise exception 'PAUSA_INVALIDA' using errcode = '22023';
  end if;

  select * into v_c from public.publicidad_campanas c where c.id = p_campana for update;
  if not found
     or not exists (select 1 from public.stores s
                     where s.id = v_c.local_id and s.owner_id = auth.uid() and s.is_active) then
    raise exception 'CAMPANA_AJENA' using errcode = '42501';
  end if;

  if public.publicidad_momento(
       v_c.dia,
       (select array_agg(f.hora order by f.hora) from public.publicidad_franjas f
         where f.campana_id = v_c.id),
       v_c.pausada, p_ahora) = 'fin' then
    raise exception 'CAMPANA_FINALIZADA' using errcode = '22023';
  end if;

  update public.publicidad_campanas set pausada = p_pausada
   where id = v_c.id returning * into v_c;
  return public.publicidad_campana_json(v_c, p_ahora);
end;
$$;

create or replace function public.publicidad_pausar(p_campana uuid, p_pausada boolean)
returns jsonb
language sql
security definer
set search_path = public
as $$
  select public.publicidad_pausar_en(p_campana, p_pausada, now());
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
       and p.proname like 'publicidad\_%'
       and p.proacl is null
  loop
    execute format('revoke all on function %s from public, anon, authenticated', v_f.firma);
  end loop;
end;
$$;

grant execute on function public.publicidad_catalogo() to authenticated;
grant execute on function public.publicidad_estado(uuid) to authenticated;
grant execute on function public.publicidad_programar(
  uuid, text, text, text, text, text, text, text, text, uuid, text, smallint[],
  integer, uuid) to authenticated;
grant execute on function public.publicidad_pausar(uuid, boolean) to authenticated;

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
  v_ahora timestamptz := '2026-12-03 10:00-04';
  v_d1 uuid; v_d2 uuid; v_d3 uuid; v_d4 uuid; v_d5 uuid; v_d6 uuid; v_d7 uuid;
  v_l1 uuid; v_l2 uuid; v_l3 uuid; v_l4 uuid; v_l5 uuid; v_l6 uuid; v_l7 uuid;
  v_json jsonb;
  v_res jsonb;
  v_c1 uuid; v_c2 uuid; v_c3 uuid;
  v_p1 uuid; v_p2 uuid; v_p3 uuid;
  v_clave uuid := gen_random_uuid();
  v_medio text;
  v_total integer;
  v_antes integer;
  v_saldo integer;
begin
  begin
    v_d1 := pg_temp.nuevo('Dueno Uno');
    v_d2 := pg_temp.nuevo('Dueno Dos');
    v_d3 := pg_temp.nuevo('Dueno Tres');
    v_d4 := pg_temp.nuevo('Dueno Cuatro');
    v_d5 := pg_temp.nuevo('Dueno Cinco');
    v_d6 := pg_temp.nuevo('Dueno Seis');
    v_d7 := pg_temp.nuevo('Dueno Siete');
    v_l7 := pg_temp.nuevo_local(v_d7, 'Local Siete');
    v_l1 := pg_temp.nuevo_local(v_d1, 'Saltenas Dona Rosa');
    v_l2 := pg_temp.nuevo_local(v_d2, 'Cafe Altura');
    v_l3 := pg_temp.nuevo_local(v_d3, 'Dulce Campus');
    v_l4 := pg_temp.nuevo_local(v_d4, 'Local Cuatro');
    v_l5 := pg_temp.nuevo_local(v_d5, 'Local Cinco');
    v_l6 := pg_temp.nuevo_local(v_d6, 'Local Seis');

    -- --- Tarifas -------------------------------------------------------------
    raise notice '--- Tarifas';
    perform pg_temp.afirmar(
      public.publicidad_costo(0) = 0 and public.publicidad_costo(1) = 7
      and public.publicidad_costo(3) = 15 and public.publicidad_costo(6) = 26
      and public.publicidad_costo(8) = 34,
      'Los costos de 0, 1, 3, 6 y 8 horas son 0, 7, 15, 26 y 34');
    perform pg_temp.afirmar(
      public.publicidad_costo(2) = 12 and public.publicidad_costo(4) = 19
      and public.publicidad_costo(5) = 23 and public.publicidad_costo(7) = 30,
      'Y los demas escalones de la tabla de tarifas');
    perform pg_temp.espera(
      'select public.publicidad_costo(2, ''nada'')', 'FORMATO_INVALIDO',
      'Un formato que no existe no tiene tarifa');

    -- --- Catalogo ------------------------------------------------------------
    raise notice '--- Catalogo';
    perform pg_temp.como(v_d1);
    v_json := public.publicidad_catalogo();
    perform pg_temp.afirmar(
      (v_json -> 'config' ->> 'hora_apertura')::integer = 7
      and (v_json -> 'config' ->> 'hora_cierre')::integer = 22
      and (v_json -> 'config' ->> 'lugares_por_hora')::integer = 4
      and (v_json -> 'config' ->> 'max_por_local_por_hora')::integer = 1,
      'El catalogo trae el horario (7 a 22) y los lugares (4 por hora, 1 por local)');
    perform pg_temp.afirmar(
      jsonb_array_length(v_json -> 'categorias') = 6
      and (select count(*) from jsonb_array_elements(v_json -> 'categorias') c,
                jsonb_array_elements_text(c -> 'subcategorias')) = 15
      and v_json -> 'categorias' -> 0 ->> 'id' = 'comida',
      'Seis categorias con sus quince subcategorias, con la taxonomia propia de Publicidad');
    perform pg_temp.afirmar(
      jsonb_array_length(v_json -> 'curvas') = 15
      and not exists (select 1 from jsonb_array_elements(v_json -> 'curvas') c
                       where jsonb_array_length(c -> 'horas') <> 15
                          or (c -> 'horas' -> 0 ->> 'hora')::integer <> 7
                          or (c -> 'horas' -> 14 ->> 'hora')::integer <> 21),
      'Una curva por subcategoria, con las horas 7 a 21');
    perform pg_temp.afirmar(
      v_json -> 'tarifas' -> 'directa' ->> 'por_hora_extra' = '4'
      and jsonb_array_length(v_json -> 'tarifas' -> 'directa' -> 'tabla') = 6
      and v_json -> 'tarifas' -> 'directa' -> 'tabla' -> 2 = '{"horas": 3, "creditos": 15}'::jsonb
      and jsonb_array_length(v_json -> 'paquetes') = 3
      and v_json -> 'formatos' -> 0 ->> 'id' = 'directa',
      'Las tarifas (tabla y hora extra), los paquetes y el formato directa');
    -- La curva copiada del simulado: los postres pican a las 17, el cafe a las 8:30.
    perform pg_temp.afirmar(
      (select (h ->> 'puntaje')::numeric
         from jsonb_array_elements(v_json -> 'curvas') c,
              jsonb_array_elements(c -> 'horas') h
        where c ->> 'categoria' = 'postres' and c ->> 'subcategoria' = 'Repostería'
          and (h ->> 'hora')::integer = 17) = 1.0
      and (select h ->> 'motivo'
             from jsonb_array_elements(v_json -> 'curvas') c,
                  jsonb_array_elements(c -> 'horas') h
            where c ->> 'categoria' = 'bebidas' and c ->> 'subcategoria' = 'Café'
              and (h ->> 'hora')::integer = 8) = 'el café antes de clases'
      and (select h ->> 'motivo'
             from jsonb_array_elements(v_json -> 'curvas') c,
                  jsonb_array_elements(c -> 'horas') h
            where c ->> 'categoria' = 'comida' and c ->> 'subcategoria' = 'Almuerzo'
              and (h ->> 'hora')::integer = 12) = 'la salida del mediodía',
      'Las curvas y los motivos de Smart Timing son los del simulado');
    -- Smart Timing cambia segun lo anunciado: las 3 mejores horas de un postre
    -- y de un cafe no son las mismas.
    perform pg_temp.afirmar(
      (select array_agg((h ->> 'hora')::integer order by (h ->> 'puntaje')::numeric desc)
         from (select h from jsonb_array_elements(v_json -> 'curvas') c,
                            jsonb_array_elements(c -> 'horas') h
                where c ->> 'subcategoria' = 'Repostería'
                order by (h ->> 'puntaje')::numeric desc limit 3) t)
      is distinct from
      (select array_agg((h ->> 'hora')::integer order by (h ->> 'puntaje')::numeric desc)
         from (select h from jsonb_array_elements(v_json -> 'curvas') c,
                            jsonb_array_elements(c -> 'horas') h
                where c ->> 'subcategoria' = 'Café'
                order by (h ->> 'puntaje')::numeric desc limit 3) t)
      and not exists (select 1 from jsonb_array_elements(v_json -> 'curvas') c,
                                    jsonb_array_elements(c -> 'horas') h
                       where length(h ->> 'motivo') = 0),
      'Smart Timing cambia segun lo anunciado, y cada hora trae su motivo');
    perform pg_temp.como_admin();
    perform pg_temp.espera('select public.publicidad_catalogo()', 'NO_AUTENTICADO',
      'Sin sesion no se lee el catalogo');

    -- --- Bienvenida y estado -------------------------------------------------
    raise notice '--- Bienvenida y estado';
    perform pg_temp.como_interno(v_d1);
    v_json := public.publicidad_estado_en(v_l1, v_ahora);
    perform pg_temp.afirmar(
      (v_json ->> 'saldo')::integer = 150
      and (select count(*) from public.publicidad_movimientos
            where local_id = v_l1 and tipo = 'bienvenida') = 1
      and v_json -> 'movimientos' -> 0 ->> 'concepto' = 'Créditos de bienvenida',
      'La primera vez que abre Publicidad el local recibe 150 creditos de bienvenida');
    v_json := public.publicidad_estado_en(v_l1, v_ahora);
    perform pg_temp.como(v_d1);
    v_json := public.publicidad_estado(v_l1);
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      (v_json ->> 'saldo')::integer = 150
      and (select count(*) from public.publicidad_movimientos
            where local_id = v_l1 and tipo = 'bienvenida') = 1,
      'La bienvenida es una sola vez, por mas que abra Publicidad mil veces');
    perform pg_temp.afirmar(
      v_json ? 'ahora' and v_json ? 'hoy' and v_json ? 'horas_llenas'
      and v_json ? 'horas_del_local' and v_json ? 'inventario'
      and jsonb_array_length(v_json -> 'campanas') = 0
      and jsonb_array_length(v_json -> 'movimientos') = 1,
      'El estado trae la hora del servidor, las horas llenas, el inventario y los movimientos');
    -- Configurable: 0 la apaga.
    perform pg_temp.como_admin();
    update public.publicidad_config set creditos_bienvenida = 0;
    perform pg_temp.como_interno(v_d7);
    v_json := public.publicidad_estado_en(v_l7, v_ahora);
    perform pg_temp.afirmar(
      (v_json ->> 'saldo')::integer = 0
      and not exists (select 1 from public.publicidad_movimientos where local_id = v_l7),
      'Con la bienvenida en 0 un local nuevo empieza sin creditos');
    perform pg_temp.como_admin();
    update public.publicidad_config set creditos_bienvenida = 150;
    -- El local de "sin saldo": recibe su bienvenida y gasta casi todo (le quedan 3).
    perform pg_temp.como_interno(v_d6);
    perform public.publicidad_estado_en(v_l6, v_ahora);
    perform pg_temp.como_admin();
    perform public.publicidad_acreditar(v_l6, -147, 'ajuste', 'Para la prueba');

    -- --- Programar -----------------------------------------------------------
    raise notice '--- Programar';
    v_res := pg_temp.programar(v_d1, v_l1, array[11, 14, 15]::smallint[]);
    v_c1 := (v_res -> 'campana' ->> 'id')::uuid;
    perform pg_temp.afirmar(
      (v_res ->> 'saldo')::integer = 135
      and (v_res -> 'campana' ->> 'costo')::integer = 15
      and v_res -> 'campana' -> 'franjas' = '[11, 14, 15]'::jsonb
      and v_res -> 'campana' ->> 'estado' = 'esperando'
      and v_res -> 'campana' ->> 'dia' = '2026-12-03'
      and not (v_res ->> 'repetida')::boolean,
      'Programar 3 horas cobra 15 creditos y la campaña espera su horario');
    perform pg_temp.afirmar(
      (select saldo from public.publicidad_saldos where local_id = v_l1)
        = (select sum(cantidad) from public.publicidad_movimientos where local_id = v_l1)
      and (select cantidad from public.publicidad_movimientos
            where local_id = v_l1 and tipo = 'campana') = -15
      and (select concepto from public.publicidad_movimientos
            where local_id = v_l1 and tipo = 'campana') = 'Campaña «Brownies»',
      'El saldo es la suma de los movimientos');
    perform pg_temp.afirmar(
      (select count(*) from public.notifications
        where user_id = v_d1 and clave = 'anuncio:' || v_c1
          and type = 'anuncio_proximo' and campana_id = v_c1
          and store_id is null and product_id is null and title = 'Anuncio programado') = 1,
      'Programar deja un aviso con la clave de la campaña y su destino, sin local ni producto');
    perform pg_temp.como_interno(v_d1);
    v_json := public.publicidad_estado_en(v_l1, v_ahora);
    perform pg_temp.afirmar(
      v_json -> 'horas_del_local' = '[11, 14, 15]'::jsonb
      and jsonb_array_length(v_json -> 'campanas') = 1
      and v_json -> 'campanas' -> 0 ->> 'nombre' = 'Brownies'
      and v_json -> 'campanas' -> 0 -> 'medio' ->> 'nombre' = 'brownies.jpg'
      and v_json -> 'campanas' -> 0 -> 'clasificacion' ->> 'subcategoria' = 'Repostería'
      and v_json -> 'campanas' -> 0 -> 'resultados' ->> 'toques' = '0',
      'El estado trae la campaña con su medio, su clasificacion, sus horas y sus resultados');

    -- Lo que no se acepta.
    perform pg_temp.como_admin();
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16]::smallint[], 6)', v_d1, v_l1),
      'COSTO_CAMBIO', 'Si el costo cambio, no se programa');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16]::smallint[], 7, null, ''enlace'', null, ''http://inseguro.com'')',
      v_d1, v_l1), 'ENLACE_INVALIDO', 'Un enlace http:// no se acepta');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16]::smallint[], 7, null, ''enlace'', null, ''https://local'')',
      v_d1, v_l1), 'ENLACE_INVALIDO', 'Ni un enlace https sin dominio');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16]::smallint[], 7, null, ''enlace'', null, ''https://a b.com'')',
      v_d1, v_l1), 'ENLACE_INVALIDO', 'Ni con espacios');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[9]::smallint[])', v_d1, v_l1),
      'HORA_PASADA', 'Una hora que ya paso no se contrata');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[10]::smallint[])', v_d1, v_l1),
      'HORA_PASADA', 'Ni la hora en curso');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[22]::smallint[])', v_d1, v_l1),
      'FUERA_DE_HORARIO', 'Fuera del horario (a las 22 ya no se anuncia)');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[6]::smallint[], null, null, ''local'', null, null, ''Mi anuncio'', null, ''2026-12-03 05:00-04'')',
      v_d1, v_l1), 'FUERA_DE_HORARIO', 'Ni antes de abrir (6)');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[]::smallint[])', v_d1, v_l1),
      'SIN_HORAS', 'Sin horas no hay campaña');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16, 16]::smallint[], 12)', v_d1, v_l1),
      'HORAS_REPETIDAS', 'Una hora repetida se rechaza');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16]::smallint[], 7, null, ''local'', null, null, '''')',
      v_d1, v_l1), 'NOMBRE_INVALIDO', 'La campaña lleva nombre');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16]::smallint[], 7, null, ''local'', null, null, ''Mi anuncio'', null, ''2026-12-03 10:00-04'', ''comida'', ''Cafe'')',
      v_d1, v_l1), 'CATEGORIA_INVALIDA', 'La subcategoria tiene que ser de la categoria');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16]::smallint[], 7, null, ''local'', null, null, ''Mi anuncio'', null, ''2026-12-03 10:00-04'', ''bebidas'', ''Cafe'')',
      v_d1, v_l1), 'CATEGORIA_INVALIDA', 'Y existir (Cafe sin tilde no es Café)');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16]::smallint[], 7, null, ''otro'')', v_d1, v_l1),
      'DESTINO_INVALIDO', 'El destino es local, producto o enlace');
    perform pg_temp.afirmar(
      (select saldo from public.publicidad_saldos where local_id = v_l1) = 135
      and (select count(*) from public.publicidad_campanas where local_id = v_l1) = 1
      and not exists (select 1 from public.publicidad_ocupacion where hora = 16),
      'Nada de eso cobro ni reservo nada');

    -- El medio.
    v_medio := pg_temp.medio(v_d2);
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16]::smallint[], 7, null, ''local'', null, null, ''Mi anuncio'', %L)',
      v_d1, v_l1, v_medio), 'MEDIO_AJENO', 'El medio de otro usuario no se usa');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16]::smallint[], 7, null, ''local'', null, null, ''Mi anuncio'', %L)',
      v_d1, v_l1, v_d1 || '/no_existe.jpg'), 'MEDIO_AJENO',
      'Ni uno que no existe en el bucket');
    v_medio := pg_temp.medio(v_d1);
    perform pg_temp.como_interno(v_d1);
    perform pg_temp.espera(format(
      'select public.publicidad_programar_en(%L, ''Mi anuncio'', %L, ''gif'', ''a.gif'', ''Mi anuncio'', ''postres'', ''Repostería'', ''local'', null, null, array[16]::smallint[], 7, null, %L::timestamptz)',
      v_l1, v_medio, v_ahora), 'MEDIO_INVALIDO',
      'El medio es foto o video');
    perform pg_temp.como_admin();

    -- El filtro de contenido.
    insert into public.terminos_bloqueados (termino) values ('zzprueba')
    on conflict (termino) do nothing;
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16]::smallint[], 7, null, ''local'', null, null, ''eres un zzprueba'')',
      v_d1, v_l1), 'CONTENIDO_NO_PERMITIDO', 'El filtro rechaza un nombre ofensivo');

    -- Quien programa.
    perform pg_temp.como(v_d2);
    perform pg_temp.espera(format('select public.publicidad_estado(%L)', v_l1),
      'LOCAL_AJENO', 'Nadie ve la Publicidad de un local ajeno');
    perform pg_temp.espera(format(
      'select public.publicidad_programar(%L, ''Mi anuncio'', ''a/b.jpg'', ''foto'', ''b.jpg'', ''Mi anuncio'', ''postres'', ''Repostería'', ''local'', null, null, array[16]::smallint[], 7, null)',
      v_l1), 'LOCAL_AJENO', 'Ni programa en el');
    perform pg_temp.como_admin();
    perform pg_temp.espera(format('select public.publicidad_estado(%L)', v_l1),
      'NO_AUTENTICADO', 'Sin sesion no hay estado');

    -- --- Sin saldo -----------------------------------------------------------
    raise notice '--- Saldo';
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[16]::smallint[])', v_d6, v_l6),
      'SALDO_INSUFICIENTE', 'Con 3 creditos no se programa una hora de 7');
    perform pg_temp.afirmar(
      (select saldo from public.publicidad_saldos where local_id = v_l6) = 3
      and not exists (select 1 from public.publicidad_campanas where local_id = v_l6)
      and not exists (select 1 from public.publicidad_ocupacion where hora = 16),
      'Y no cambio nada: ni saldo, ni campaña, ni lugar reservado');

    -- --- Capacidad por hora ----------------------------------------------------
    raise notice '--- Capacidad';
    -- Cuatro locales entran en las 18.
    perform pg_temp.programar(v_d1, v_l1, array[18]::smallint[]);
    perform pg_temp.programar(v_d2, v_l2, array[18]::smallint[]);
    perform pg_temp.programar(v_d3, v_l3, array[18]::smallint[]);
    perform pg_temp.programar(v_d4, v_l4, array[18]::smallint[]);
    perform pg_temp.afirmar(
      (select usados from public.publicidad_ocupacion
        where dia = '2026-12-03' and hora = 18) = 4,
      'Cuatro locales entran en una hora');
    perform pg_temp.como_admin();
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[18]::smallint[])', v_d5, v_l5),
      'HORA_LLENA:18', 'El quinto local en la misma hora recibe HORA_LLENA');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[17, 18]::smallint[])', v_d5, v_l5),
      'HORA_LLENA:18', 'Todo o nada: pidiendo 17 y 18 tampoco se queda con la 17');
    perform pg_temp.afirmar(
      not exists (select 1 from public.publicidad_ocupacion where dia = '2026-12-03' and hora = 17)
      and (select usados from public.publicidad_ocupacion
            where dia = '2026-12-03' and hora = 18) = 4
      and not exists (select 1 from public.publicidad_campanas where local_id = v_l5)
      and coalesce((select saldo from public.publicidad_saldos where local_id = v_l5), 150) = 150,
      'El que no entro no cobro, no reservo y no dejo campaña');
    perform pg_temp.como_interno(v_d5);
    v_json := public.publicidad_estado_en(v_l5, v_ahora);
    perform pg_temp.afirmar(
      v_json -> 'horas_llenas' = '[18]'::jsonb and (v_json ->> 'saldo')::integer = 150,
      'El estado muestra la hora 18 como llena');
    -- Un local no repite hora.
    perform pg_temp.como_admin();
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[11]::smallint[])', v_d1, v_l1),
      'HORA_YA_CONTRATADA', 'El mismo local en la misma hora (11) da error');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[12, 14]::smallint[])', v_d1, v_l1),
      'HORA_YA_CONTRATADA', 'Aunque la otra hora este libre');
    perform pg_temp.afirmar(
      not exists (select 1 from public.publicidad_ocupacion where dia = '2026-12-03' and hora = 12),
      'Y no deja la 12 reservada');

    -- --- La clave ------------------------------------------------------------
    raise notice '--- Clave de la campaña';
    v_res := pg_temp.programar(v_d3, v_l3, array[19]::smallint[], null, v_clave);
    v_c3 := (v_res -> 'campana' ->> 'id')::uuid;
    v_saldo := (v_res ->> 'saldo')::integer;
    v_res := pg_temp.programar(v_d3, v_l3, array[19]::smallint[], null, v_clave);
    perform pg_temp.afirmar(
      (v_res -> 'campana' ->> 'id')::uuid = v_c3
      and (v_res ->> 'repetida')::boolean
      and (v_res ->> 'saldo')::integer = v_saldo
      and (select count(*) from public.publicidad_campanas
            where local_id = v_l3 and clave = v_clave) = 1
      and (select count(*) from public.publicidad_movimientos
            where local_id = v_l3 and campana_id = v_c3) = 1,
      'La misma clave no duplica la campaña ni el cobro');
    -- Aunque la hora ya no sirva, repetir lo mismo devuelve lo mismo.
    v_res := pg_temp.programar(v_d3, v_l3, array[19]::smallint[], null, v_clave,
                               p_ahora => '2026-12-03 20:30-04');
    perform pg_temp.afirmar(
      (v_res ->> 'repetida')::boolean and (v_res -> 'campana' ->> 'id')::uuid = v_c3,
      'Un reintento tardio (la hora ya paso) devuelve la campaña de siempre');

    -- --- Pausar ------------------------------------------------------------------
    raise notice '--- Pausar';
    perform pg_temp.como_interno(v_d1);
    select saldo into v_antes from public.publicidad_saldos where local_id = v_l1;
    v_json := public.publicidad_pausar_en(v_c1, true, v_ahora);
    perform pg_temp.afirmar(
      (v_json ->> 'pausada')::boolean and v_json ->> 'estado' = 'pausada'
      and (select saldo from public.publicidad_saldos where local_id = v_l1) = v_antes
      and (select usados from public.publicidad_ocupacion
            where dia = '2026-12-03' and hora = 11) = 1,
      'Pausar no devuelve creditos ni libera los lugares');
    v_json := public.publicidad_pausar_en(v_c1, false, v_ahora);
    perform pg_temp.afirmar(
      not (v_json ->> 'pausada')::boolean and v_json ->> 'estado' = 'esperando',
      'Reanudar la deja esperando su horario');
    perform pg_temp.como(v_d2);
    perform pg_temp.espera(format('select public.publicidad_pausar(%L, true)', v_c1),
      'CAMPANA_AJENA', 'Nadie pausa la campaña de otro local');
    perform pg_temp.como_interno(v_d1);
    perform pg_temp.espera(format(
      'select public.publicidad_pausar_en(%L, true, ''2026-12-03 23:00-04'')', v_c1),
      'CAMPANA_FINALIZADA', 'Una campaña que ya termino no se pausa');
    perform pg_temp.como_admin();
    perform pg_temp.espera(format('select public.publicidad_pausar(%L, true)', v_c1),
      'NO_AUTENTICADO', 'Sin sesion no se pausa');

    -- --- Productos -------------------------------------------------------------
    raise notice '--- Productos';
    v_p1 := pg_temp.producto(v_l4, 'Brownie del dia');
    v_p2 := pg_temp.producto(v_l4, 'Cafe americano');
    v_p3 := pg_temp.producto(v_l1, 'Salteña');
    perform pg_temp.como_interno(v_d4);
    v_json := public.publicidad_estado_en(v_l4, v_ahora);
    perform pg_temp.afirmar(
      jsonb_array_length(v_json -> 'inventario') = 2
      and v_json -> 'inventario' -> 0 ->> 'nombre' = 'Brownie del dia'
      and v_json -> 'inventario' -> 0 ? 'emoji',
      'El inventario del estado son los productos del local');
    perform pg_temp.como_admin();
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[20]::smallint[], null, null, ''producto'', %L)',
      v_d4, v_l4, v_p3), 'PRODUCTO_AJENO', 'Un producto de otro local no se anuncia');
    perform pg_temp.espera(format(
      'select pg_temp.programar(%L, %L, array[20]::smallint[], null, null, ''producto'', null)',
      v_d4, v_l4), 'PRODUCTO_AJENO', 'El destino producto lleva un producto');
    v_res := pg_temp.programar(v_d4, v_l4, array[20]::smallint[], null, null, 'producto', v_p1);
    v_c2 := (v_res -> 'campana' ->> 'id')::uuid;
    perform pg_temp.afirmar(
      v_res -> 'campana' -> 'destino' -> 'producto' ->> 'nombre' = 'Brownie del dia'
      and v_res -> 'campana' -> 'destino' ->> 'tipo' = 'producto',
      'La campaña de un producto lo trae en su destino');
    -- BORRAR UN PRODUCTO CON CAMPAÑA FUNCIONA (por el dueño, como en la app).
    perform pg_temp.como(v_d4);
    delete from public.products where id = v_p1;
    get diagnostics v_total = row_count;
    perform pg_temp.afirmar(
      v_total = 1
      and not exists (select 1 from public.products where id = v_p1),
      'Borrar un producto que tiene una campaña funciona');
    perform pg_temp.como_interno(v_d4);
    v_json := public.publicidad_estado_en(v_l4, v_ahora);
    perform pg_temp.afirmar(
      exists (select 1 from public.publicidad_campanas where id = v_c2 and product_id is null)
      and (select c -> 'destino' ->> 'producto_borrado'
             from jsonb_array_elements(v_json -> 'campanas') c
            where c ->> 'id' = v_c2::text) = 'true',
      'La campaña sigue, sin producto, y el estado lo dice');
    -- Lo mismo si lo borra la limpieza o la moderacion (como administrador).
    v_res := pg_temp.programar(v_d4, v_l4, array[21]::smallint[], null, null, 'producto', v_p2);
    perform pg_temp.como_admin();
    delete from public.products where id = v_p2;
    perform pg_temp.afirmar(
      exists (select 1 from public.publicidad_campanas
               where id = (v_res -> 'campana' ->> 'id')::uuid and product_id is null),
      'Y si lo borra la limpieza o la moderacion');
    -- Un enlace valido sirve.
    v_res := pg_temp.programar(v_d5, v_l5, array[16]::smallint[], null, null, 'enlace', null,
                               'https://instagram.com/torneo.upsa');
    perform pg_temp.afirmar(
      v_res -> 'campana' -> 'destino' ->> 'enlace' = 'https://instagram.com/torneo.upsa',
      'Un enlace https con dominio se acepta');

    -- --- Recargas, solo a mano -----------------------------------------------------
    raise notice '--- Recargas';
    perform pg_temp.como_admin();
    select saldo into v_antes from public.publicidad_saldos where local_id = v_l2;
    v_saldo := public.publicidad_acreditar(v_l2, 50, 'recarga', 'Recarga de 50 créditos');
    perform pg_temp.afirmar(
      v_saldo = v_antes + 50
      and (select concepto from public.publicidad_movimientos
            where local_id = v_l2 and tipo = 'recarga') = 'Recarga de 50 créditos'
      and (select saldo from public.publicidad_saldos where local_id = v_l2)
        = (select sum(cantidad) from public.publicidad_movimientos where local_id = v_l2),
      'Un administrador acredita una recarga y el saldo sigue siendo la suma de los movimientos');
    perform pg_temp.espera(format(
      'select public.publicidad_acreditar(%L, -5, ''recarga'', ''x'')', v_l2),
      'CANTIDAD_INVALIDA', 'Una recarga no resta');
    perform pg_temp.espera(format(
      'select public.publicidad_acreditar(%L, -5000, ''ajuste'', ''x'')', v_l2),
      'SALDO_INSUFICIENTE', 'Un ajuste no deja el saldo en negativo');
    perform pg_temp.espera(format(
      'select public.publicidad_acreditar(%L, 5, ''regalo'', ''x'')', v_l2),
      'MOTIVO_INVALIDO', 'El motivo es recarga o ajuste');
    perform pg_temp.como(v_d2);
    perform pg_temp.espera_sin_permiso(format(
      'select public.publicidad_acreditar(%L, 50, ''recarga'', ''x'')', v_l2),
      'La app no se acredita creditos a si misma');
    perform pg_temp.como_admin();

    -- --- Estado: 30 dias y 50 movimientos ------------------------------------------
    raise notice '--- Historial';
    insert into public.publicidad_campanas
      (local_id, dia, nombre, medio_path, medio_tipo, medio_nombre, anunciado,
       categoria, subcategoria, destino, costo)
    select v_l5, d, 'Vieja ' || d, v_d5 || '/v.jpg', 'foto', 'v.jpg', 'algo',
           'comida', 'Snacks', 'local', 7
      from (values (date '2026-12-03' - 5), (date '2026-12-03' - 40)) t(d);
    insert into public.publicidad_franjas (campana_id, local_id, dia, hora)
    select id, local_id, dia, 9 from public.publicidad_campanas
     where local_id = v_l5 and nombre like 'Vieja %';
    insert into public.publicidad_movimientos
      (local_id, tipo, cantidad, saldo_despues, concepto, creado_en)
    select v_l5, 'ajuste', 1, 200 + n, 'Movimiento ' || n,
           '2026-12-03 11:00-04'::timestamptz + n * interval '1 minute'
      from generate_series(1, 55) n;
    perform pg_temp.como_interno(v_d5);
    v_json := public.publicidad_estado_en(v_l5, v_ahora);
    perform pg_temp.afirmar(
      (select count(*) from jsonb_array_elements(v_json -> 'campanas') c
        where c ->> 'nombre' like 'Vieja %') = 1
      and exists (select 1 from jsonb_array_elements(v_json -> 'campanas') c
                   where c ->> 'nombre' = 'Vieja 2026-11-28' and c ->> 'estado' = 'finalizada'),
      'El estado trae las campañas de los ultimos 30 dias (la de hace 40 no)');
    perform pg_temp.afirmar(
      jsonb_array_length(v_json -> 'movimientos') = 50
      and v_json -> 'movimientos' -> 0 ->> 'concepto' = 'Movimiento 55',
      'Y los ultimos 50 movimientos, el mas nuevo primero');

    -- --- Lo que no se puede -------------------------------------------------------
    raise notice '--- Reglas de la base';
    perform pg_temp.como_admin();
    perform pg_temp.espera(format(
      'update public.publicidad_campanas set detalles = ''[]''::jsonb where id = %L', v_c1),
      'publicidad_detalles_objeto', 'Los detalles de una campaña son un objeto');
    perform pg_temp.espera(format(
      'update public.publicidad_campanas set formato = ''otro'' where id = %L', v_c1),
      'publicidad_campanas_formato_fkey', 'El formato tiene que existir');
    perform pg_temp.espera(format(
      'update public.publicidad_saldos set saldo = -1 where local_id = %L', v_l1),
      'publicidad_saldos_saldo_check', 'El saldo no puede ser negativo');
    perform pg_temp.espera(format(
      'insert into public.publicidad_campanas (local_id, dia, nombre, medio_path, medio_tipo, medio_nombre, anunciado, categoria, subcategoria, destino, product_id, costo) '
      || 'values (%L, ''2026-12-03'', ''x'', ''abc'', ''foto'', ''x'', ''x'', ''comida'', ''Snacks'', ''local'', %L, 7)',
      v_l1, v_p3),
      'publicidad_producto_solo_de_producto', 'Un producto solo va con el destino producto');

    -- Borrar una campaña se lleva su aviso.
    select count(*) into v_total from public.notifications where campana_id = v_c3;
    delete from public.publicidad_campanas where id = v_c3;
    perform pg_temp.afirmar(
      v_total = 1 and not exists (select 1 from public.notifications where campana_id = v_c3)
      and not exists (select 1 from public.publicidad_franjas where campana_id = v_c3),
      'Borrar una campaña se lleva sus horas y su aviso (los movimientos se quedan)');

    -- --- Permisos -------------------------------------------------------------------
    raise notice '--- Permisos';
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      has_function_privilege('authenticated', 'public.publicidad_catalogo()', 'execute')
      and has_function_privilege('authenticated', 'public.publicidad_estado(uuid)', 'execute')
      and has_function_privilege('authenticated',
            'public.publicidad_programar(uuid,text,text,text,text,text,text,text,text,uuid,text,smallint[],integer,uuid)',
            'execute')
      and has_function_privilege('authenticated', 'public.publicidad_pausar(uuid,boolean)', 'execute'),
      'La app ejecuta el catalogo, el estado, programar y pausar');
    perform pg_temp.afirmar(
      not has_function_privilege('authenticated',
            'public.publicidad_acreditar(uuid,integer,text,text)', 'execute')
      and not has_function_privilege('anon',
            'public.publicidad_acreditar(uuid,integer,text,text)', 'execute')
      and not has_function_privilege('authenticated', 'public.publicidad_costo(integer,text)', 'execute')
      and not has_function_privilege('authenticated',
            'public.publicidad_estado_en(uuid,timestamptz)', 'execute')
      and not has_function_privilege('authenticated',
            'public.publicidad_programar_en(uuid,text,text,text,text,text,text,text,text,uuid,text,smallint[],integer,uuid,timestamptz)',
            'execute')
      and not has_function_privilege('authenticated',
            'public.publicidad_pausar_en(uuid,boolean,timestamptz)', 'execute')
      and not has_function_privilege('authenticated',
            'public.publicidad_asegurar_local(uuid,timestamptz)', 'execute')
      and not has_function_privilege('authenticated',
            'public.publicidad_saldo_bloqueado(uuid)', 'execute')
      and not has_function_privilege('anon', 'public.publicidad_catalogo()', 'execute')
      and not has_function_privilege('anon', 'public.publicidad_estado(uuid)', 'execute'),
      'Las internas, los relojes de prueba y publicidad_acreditar NO los ejecuta la app');
    perform pg_temp.como(v_d1);
    perform pg_temp.espera_sin_permiso('select count(*) from public.publicidad_saldos',
      'authenticated no lee los saldos directo');
    perform pg_temp.espera_sin_permiso('select count(*) from public.publicidad_movimientos',
      'ni los movimientos');
    perform pg_temp.espera_sin_permiso('select count(*) from public.publicidad_campanas',
      'ni las campañas');
    perform pg_temp.espera_sin_permiso('select count(*) from public.publicidad_franjas',
      'ni las horas');
    perform pg_temp.espera_sin_permiso('select count(*) from public.publicidad_ocupacion',
      'ni la ocupacion');
    perform pg_temp.espera_sin_permiso('select count(*) from public.publicidad_curvas',
      'ni las curvas (van por el catalogo)');
    perform pg_temp.espera_sin_permiso(
      'update public.publicidad_saldos set saldo = 99999',
      'ni se pone creditos a mano');
    perform pg_temp.como_admin();
    perform pg_temp.afirmar(
      exists (select 1 from storage.buckets
               where id = 'anuncios' and public and file_size_limit is not null
                 and allowed_mime_types @> array['image/jpeg', 'video/mp4'])
      and (select count(*) from pg_policies
            where schemaname = 'storage' and tablename = 'objects'
              and policyname like 'anuncios\_%') = 4,
      'El bucket anuncios es publico, con limite de tamaño, tipos cerrados y 4 politicas');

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
  raise notice 'Publicidad (catalogo, saldo, programar y pausar) probada: todo bien.';
end;
$$;

notify pgrst, 'reload schema';

commit;
