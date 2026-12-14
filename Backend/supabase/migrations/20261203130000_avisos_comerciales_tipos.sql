-- ============================================================================
-- Los avisos de Partners y de Publicidad
-- ============================================================================
-- Van en su propio archivo, sin transaccion y sin pruebas: un valor nuevo de
-- un enum no se puede usar en la misma transaccion en que se agrega, y las
-- migraciones que siguen (20261203130100 en adelante) los usan. Se aplica
-- primero este y despues esas. Es lo mismo que se hizo con
-- 20261125120000_avisos_de_pro.sql.
--
--   · partners_invitacion: un local te invito a colaborar.
--   · partners_respuesta: aceptaron, rechazaron, cancelaron o terminaron.
--   · partners_jornada: la jornada empieza en menos de media hora.
--   · partners_mensaje: te escribieron en el chat de Partners.
--   · anuncio_proximo: tu anuncio sale en poco.
--   · anuncio_inicio: tu anuncio ya esta circulando.
--   · anuncio_resultados: tu anuncio termino y ya tiene resultados.
-- ============================================================================

alter type public.tipo_notificacion add value if not exists 'partners_invitacion';
alter type public.tipo_notificacion add value if not exists 'partners_respuesta';
alter type public.tipo_notificacion add value if not exists 'partners_jornada';
alter type public.tipo_notificacion add value if not exists 'partners_mensaje';
alter type public.tipo_notificacion add value if not exists 'anuncio_proximo';
alter type public.tipo_notificacion add value if not exists 'anuncio_inicio';
alter type public.tipo_notificacion add value if not exists 'anuncio_resultados';

notify pgrst, 'reload schema';
