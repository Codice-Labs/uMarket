import 'package:flutter/material.dart';

import '../../../configuracion_aplicacion/configuracion_tema.dart';
import '../modelos/pedido.dart';

/// La paleta de pedidos (tinta casi negra y grises lavanda) con su version
/// para el modo oscuro. En claro son los colores de siempre.
///
/// En oscuro los estados van en tonos claros: el verde, el rojo y el azul
/// noche de siempre sobre el grafito no llegaban a leerse (2:1 o menos).
extension ColoresPedidos on BuildContext {
  Color get tintaPedidos =>
      segunTema(const Color(0xFF10091D), ConfiguracionTema.crema);

  Color get tintaSuavePedidos => segunTema(
    const Color(0xFF625C68),
    ConfiguracionTema.textoSecundarioOscuro,
  );

  Color get fechaPedidos => segunTema(
    const Color(0xFF37323F),
    ConfiguracionTema.textoSecundarioOscuro,
  );

  Color get rellenoPedidos =>
      segunTema(const Color(0xFFF4F3F5), ConfiguracionTema.superficieOscura);

  Color get botonPedidos =>
      segunTema(const Color(0xFFF6F5F7), ConfiguracionTema.superficieOscura);

  Color get bordePedidos => segunTema(
    const Color(0xFFE7E5E9),
    ConfiguracionTema.superficieOscuraAlta,
  );

  Color get lineaPedidos =>
      segunTema(const Color(0xFFEDEBF0), ConfiguracionTema.superficieOscura);

  Color get iconoVacioPedidos =>
      segunTema(const Color(0xFFB9B5BE), const Color(0xFF6B70A8));

  /// El azul noche de los pedidos en curso.
  Color get acentoPedidos =>
      segunTema(const Color(0xFF252B68), const Color(0xFFB4BAF0));

  Color colorEstadoPedido(EstadoPedido estado) => switch (estado) {
    EstadoPedido.entregado => segunTema(
      const Color(0xFF098B67),
      const Color(0xFF5FD3A9),
    ),
    EstadoPedido.cancelado || EstadoPedido.rechazado || EstadoPedido.vencido =>
      segunTema(const Color(0xFFB2194B), const Color(0xFFFF9EB0)),
    EstadoPedido.aceptado || EstadoPedido.porConfirmar => acentoPedidos,
    EstadoPedido.solicitado => segunTema(
      const Color(0xFFE4572E),
      const Color(0xFFFF9F7A),
    ),
  };
}
