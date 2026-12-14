import 'package:flutter/foundation.dart';

import 'modelos_partners.dart';

/// Lo que solo existe con servidor: las formas que devuelven las funciones de
/// Partners y que la simulación no necesita.

/// "Hoy tengo jornada": el acuerdo y, si ya empezó, su jornada.
@immutable
class JornadaHoyRef {
  const JornadaHoyRef({required this.acuerdoId, this.jornadaId});

  final String acuerdoId;

  /// null mientras el local no le entrega productos.
  final String? jornadaId;
}

/// Todo lo del estudiante en una sola respuesta (`partners_mi_estado`).
@immutable
class EstadoPartner {
  const EstadoPartner({
    required this.inscrito,
    required this.hoy,
    required this.acuerdos,
    this.perfil,
    this.jornadaHoy,
  });

  /// Inscrito y activo. De baja es false, pero [perfil] sigue ahí (con
  /// `activo` en false) para poder volver.
  final bool inscrito;

  /// El día de hoy en Bolivia, según el servidor.
  final DateTime hoy;

  /// Null si nunca se inscribió.
  final PerfilPartner? perfil;
  final List<Acuerdo> acuerdos;
  final JornadaHoyRef? jornadaHoy;

  bool get deBaja => perfil != null && !inscrito;
}

/// Una conversación de la bandeja.
@immutable
class ConversacionPartners {
  const ConversacionPartners({
    required this.id,
    required this.local,
    required this.partnerId,
    required this.partnerNombre,
    required this.sinLeer,
    this.partnerFotoPath,
    this.ultimoMensajeEn,
    this.ultimoCuerpo,
  });

  final String id;
  final LocalContratante local;
  final String partnerId;
  final String partnerNombre;
  final String? partnerFotoPath;
  final DateTime? ultimoMensajeEn;
  final String? ultimoCuerpo;
  final int sinLeer;
}

/// Los productos del local que se pueden entregar a un Partner.
@immutable
class ProductoEntregable {
  const ProductoEntregable({
    required this.id,
    required this.nombre,
    required this.emoji,
    required this.precioBs,
    required this.stock,
  });

  final String id;
  final String nombre;
  final String emoji;
  final double precioBs;
  final int stock;
}

/// Una línea de la entrega: cuántas unidades de un producto.
@immutable
class ItemEntrega {
  const ItemEntrega({required this.productId, required this.cantidad});

  final String productId;
  final int cantidad;
}

/// La jornada de un día, como la devuelve el servidor.
@immutable
class JornadaPartners {
  const JornadaPartners({
    required this.id,
    required this.acuerdoId,
    required this.fecha,
    required this.abierta,
    required this.local,
    required this.partnerId,
    required this.partnerNombre,
    required this.horario,
    required this.productos,
    required this.ventas,
    required this.totalQrBs,
    required this.totalEfectivoBs,
    this.cierre,
    this.valorada,
  });

  final String id;
  final String acuerdoId;
  final DateTime fecha;
  final bool abierta;
  final LocalContratante local;
  final String partnerId;
  final String partnerNombre;
  final Intervalo horario;

  /// En el orden del servidor: por nombre.
  final List<ProductoAsignado> productos;

  /// De la más vieja a la más nueva.
  final List<VentaJornada> ventas;
  final double totalQrBs;
  final double totalEfectivoBs;

  /// null mientras está abierta.
  final CierreJornada? cierre;

  /// Solo el dueño del local lo recibe: null para el Partner.
  final bool? valorada;

  bool get cerrada => !abierta;
}

/// Una jornada del historial (`partners_mis_jornadas`).
@immutable
class ResumenJornada {
  const ResumenJornada({
    required this.jornadaId,
    required this.acuerdoId,
    required this.fecha,
    required this.cerrada,
    required this.local,
    required this.partnerId,
    required this.partnerNombre,
    required this.ventasBs,
    required this.qrBs,
    required this.efectivoEsperadoBs,
    required this.autocerrada,
    this.partnerFotoPath,
    this.efectivoContadoBs,
    this.diferenciaBs,
    this.valorable,
    this.valorada,
  });

  final String jornadaId;
  final String acuerdoId;
  final DateTime fecha;
  final bool cerrada;
  final LocalContratante local;
  final String partnerId;
  final String partnerNombre;
  final String? partnerFotoPath;
  final double ventasBs;
  final double qrBs;
  final double efectivoEsperadoBs;

  /// null si la jornada se cerró sola o sigue abierta.
  final double? efectivoContadoBs;
  final double? diferenciaBs;
  final bool autocerrada;

  /// Solo para el dueño: se puede valorar todavía (cerrada, sin valorar y
  /// dentro de los 14 días). null para el Partner, que nunca ve valoraciones.
  final bool? valorable;
  final bool? valorada;
}
