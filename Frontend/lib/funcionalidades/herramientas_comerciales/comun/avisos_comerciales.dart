import 'package:flutter/widgets.dart';

import '../../notificaciones/logica/controlador_notificaciones.dart';

/// Cómo Publicidad y Partners avisan de algo: siempre por las
/// notificaciones generales de Umarket, nunca con una bandeja propia.
abstract interface class AvisadorComercial {
  /// [clave] identifica el asunto: un aviso con la misma clave reemplaza al
  /// anterior, así nunca se acumulan repetidos.
  void avisar({
    required String clave,
    required String tipo,
    required String titulo,
    required String cuerpo,
    required void Function(BuildContext context) abrir,
  });
}

/// Los avisos de la vista previa van a la campana de siempre, en memoria.
class AvisadorNotificaciones implements AvisadorComercial {
  const AvisadorNotificaciones();

  @override
  void avisar({
    required String clave,
    required String tipo,
    required String titulo,
    required String cuerpo,
    required void Function(BuildContext context) abrir,
  }) => ControladorNotificaciones.instancia.agregarSimulada(
    clave: clave,
    tipo: tipo,
    titulo: titulo,
    cuerpo: cuerpo,
    abrir: abrir,
  );
}

/// Para las pruebas: guarda los avisos con la misma regla de no repetir.
class AvisadorEnMemoria implements AvisadorComercial {
  final avisos = <String, ({String tipo, String titulo, String cuerpo})>{};

  /// Cuántas veces se llamó, para comprobar que no se repite.
  var veces = 0;

  @override
  void avisar({
    required String clave,
    required String tipo,
    required String titulo,
    required String cuerpo,
    required void Function(BuildContext context) abrir,
  }) {
    veces++;
    avisos[clave] = (tipo: tipo, titulo: titulo, cuerpo: cuerpo);
  }
}
