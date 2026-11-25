-- ============================================================================
-- Los avisos de U market Pro
-- ============================================================================
-- Van en su propio archivo: un valor nuevo de un enum no se puede usar en la
-- misma transaccion en que se agrega, y 20261125120100_u_market_pro.sql los
-- usa. Se aplica primero este y despues ese.
--
--   · stock_bajo: un producto quedo en su minimo (o se agoto).
--   · insumo_bajo: preparar una tanda dejo un insumo en su minimo.
-- ============================================================================

alter type public.tipo_notificacion add value if not exists 'stock_bajo';
alter type public.tipo_notificacion add value if not exists 'insumo_bajo';
