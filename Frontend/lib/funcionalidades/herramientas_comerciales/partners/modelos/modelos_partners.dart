import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

// ============================================================ Horarios

/// Un tramo de horas en punto: [desde, hasta).
@immutable
class Intervalo {
  const Intervalo(this.desde, this.hasta) : assert(desde < hasta);

  final int desde;
  final int hasta;

  int get horas => hasta - desde;

  bool solapa(Intervalo otro) => desde < otro.hasta && otro.desde < hasta;

  bool contiene(Intervalo otro) => desde <= otro.desde && otro.hasta <= hasta;

  /// Lo que queda de este tramo sin [otro]: cero, uno o dos tramos.
  List<Intervalo> menos(Intervalo otro) {
    if (!solapa(otro)) return [this];
    return [
      if (otro.desde > desde) Intervalo(desde, otro.desde),
      if (otro.hasta < hasta) Intervalo(otro.hasta, hasta),
    ];
  }

  String get texto =>
      '${desde.toString().padLeft(2, '0')}:00 a '
      '${hasta.toString().padLeft(2, '0')}:00';

  @override
  bool operator ==(Object other) =>
      other is Intervalo && other.desde == desde && other.hasta == hasta;

  @override
  int get hashCode => Object.hash(desde, hasta);
}

/// Lo que un Partner declara: por día de la semana (1 = lunes), sus tramos.
typedef DisponibilidadSemanal = Map<int, List<Intervalo>>;

const nombresDia = [
  'lunes',
  'martes',
  'miércoles',
  'jueves',
  'viernes',
  'sábado',
  'domingo',
];
const letrasDia = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];

// ============================================================ Perfil

enum Habilidad {
  ventas('Ventas'),
  comunicacion('Comunicación'),
  atencion('Atención al cliente'),
  marketing('Marketing'),
  publicidad('Publicidad'),
  videos('Creación de videos'),
  redes('Redes sociales');

  const Habilidad(this.texto);
  final String texto;
}

/// La foto tipo carnet. Los perfiles de ejemplo no tienen foto real: se
/// dibuja una silueta marcada como demostración.
@immutable
class FotoPartner {
  const FotoPartner.real(Uint8List foto)
    : bytes = foto,
      color = null,
      ruta = null;
  const FotoPartner.demo(Color fondo)
    : color = fondo,
      bytes = null,
      ruta = null;

  /// Una foto que vive en el bucket privado `partners`: se muestra con una
  /// URL firmada, nunca con la ruta.
  const FotoPartner.remota(String this.ruta) : bytes = null, color = null;

  final Uint8List? bytes;
  final Color? color;

  /// Ruta dentro del bucket `partners` (`<uid>/carnet_<millis>.jpg`).
  final String? ruta;

  bool get esDemo => bytes == null && ruta == null;
}

/// Valoraciones agregadas, de 1 a 5. Solo las ve un local; nunca hay
/// comentarios públicos.
@immutable
class Valoraciones {
  const Valoraciones({
    required this.puntualidad,
    required this.trato,
    required this.ventas,
    required this.cantidad,
  });

  final double puntualidad;
  final double trato;
  final double ventas;

  /// De cuántas jornadas valoradas salen.
  final int cantidad;

  double get promedio => (puntualidad + trato + ventas) / 3;
}

/// El currículum comercial breve de un Partner.
///
/// [valoraciones] solo se muestra en la vista de un local. La vista del
/// estudiante no las dibuja nunca, ni las propias ni las de otros. Hoy es
/// una decisión de la interfaz: con backend, el servidor no debe enviarlas.
@immutable
class PerfilPartner {
  const PerfilPartner({
    required this.id,
    required this.nombre,
    required this.carrera,
    required this.foto,
    required this.presentacion,
    required this.experiencia,
    required this.habilidades,
    required this.disponibilidad,
    required this.pagoDiarioBs,
    this.otrasHabilidades = '',
    this.jornadas = 0,
    this.valoraciones,
    this.activo = true,
    this.libres,
    this.horasLibresSemana,
  });

  final String id;
  final String nombre;
  final String carrera;
  final FotoPartner foto;
  final String presentacion;
  final String experiencia;
  final Set<Habilidad> habilidades;
  final String otrasHabilidades;
  final DisponibilidadSemanal disponibilidad;

  /// Lo que espera ganar por día.
  final double pagoDiarioBs;
  final int jornadas;
  final Valoraciones? valoraciones;

  /// Solo con servidor: false si se dio de baja (el perfil se conserva para
  /// poder volver).
  final bool activo;

  /// Solo con servidor: lo libre de los próximos siete días (hoy incluido),
  /// ya descontado lo comprometido. null en los perfiles de ejemplo.
  final List<(DateTime, List<Intervalo>)>? libres;

  /// Solo con servidor: la suma de horas de [libres].
  final int? horasLibresSemana;

  String get primerNombre => nombre.trim().split(RegExp(r'\s+')).first;

  PerfilPartner con({DisponibilidadSemanal? disponibilidad}) => PerfilPartner(
    id: id,
    nombre: nombre,
    carrera: carrera,
    foto: foto,
    presentacion: presentacion,
    experiencia: experiencia,
    habilidades: habilidades,
    otrasHabilidades: otrasHabilidades,
    disponibilidad: disponibilidad ?? this.disponibilidad,
    pagoDiarioBs: pagoDiarioBs,
    jornadas: jornadas,
    valoraciones: valoraciones,
    activo: activo,
    libres: libres,
    horasLibresSemana: horasLibresSemana,
  );
}

// ============================================================ Acuerdos

@immutable
class LocalContratante {
  const LocalContratante(this.id, this.nombre);

  final String id;
  final String nombre;
}

enum EstadoAcuerdo {
  /// Enviada; falta que la otra persona acepte.
  invitada('Esperando respuesta'),
  aceptada('Vigente'),
  rechazada('No aceptada'),
  cancelada('Cancelada'),
  finalizada('Terminada');

  const EstadoAcuerdo(this.etiqueta);
  final String etiqueta;
}

/// Una colaboración: un local, un Partner, días, horario y pago.
///
/// Sin [fin] es semanal: se repite cada semana hasta que alguien la termine.
@immutable
class Acuerdo {
  const Acuerdo({
    required this.id,
    required this.partnerId,
    required this.partnerNombre,
    required this.local,
    required this.inicio,
    required this.dias,
    required this.horario,
    required this.pagoDiarioBs,
    required this.estado,
    this.fin,
    this.estadoVisible,
    this.conversacionId,
    this.jornadaHoyId,
    this.partnerFotoPath,
    this.creadoEn,
  });

  final String id;
  final String partnerId;
  final String partnerNombre;
  final LocalContratante local;

  /// Solo con servidor: el estado que se ve (una invitación vencida figura
  /// cancelada; un acuerdo con el fin pasado, terminado). Las pantallas
  /// filtran por este, no por [estado].
  final EstadoAcuerdo? estadoVisible;

  /// Solo con servidor: la conversación de este local con este Partner.
  final String? conversacionId;

  /// Solo con servidor: la jornada de hoy de este acuerdo, si ya existe.
  final String? jornadaHoyId;

  /// Solo con servidor: la foto del Partner dentro del bucket `partners`.
  final String? partnerFotoPath;
  final DateTime? creadoEn;

  /// Desde qué día (sin hora).
  final DateTime inicio;

  /// Hasta qué día, incluido. null: cada semana, sin fecha de fin.
  final DateTime? fin;

  /// Días de la semana (1 = lunes).
  final Set<int> dias;
  final Intervalo horario;
  final double pagoDiarioBs;
  final EstadoAcuerdo estado;

  bool get esSemanal => fin == null;

  /// Si ese día (sin hora) cae dentro del acuerdo.
  bool cubre(DateTime dia) {
    final d = DateUtils.dateOnly(dia);
    return !d.isBefore(inicio) &&
        (fin == null || !d.isAfter(fin!)) &&
        dias.contains(d.weekday);
  }

  /// Vigente: aceptado y sin terminar a esa fecha.
  bool vigenteEn(DateTime dia) =>
      estado == EstadoAcuerdo.aceptada &&
      (fin == null || !DateUtils.dateOnly(dia).isAfter(fin!));

  /// Si este acuerdo y [otro] piden al mismo Partner a la misma hora algún
  /// día real. Se revisa día por día dentro del tramo en común (alcanza con
  /// una semana: después se repite).
  bool chocaCon(Acuerdo otro) {
    if (!horario.solapa(otro.horario)) return false;
    if (dias.intersection(otro.dias).isEmpty) return false;
    final desde = inicio.isAfter(otro.inicio) ? inicio : otro.inicio;
    final finA = fin;
    final finB = otro.fin;
    DateTime? hasta = finA == null
        ? finB
        : finB == null
        ? finA
        : (finA.isBefore(finB) ? finA : finB);
    final tope = desde.add(const Duration(days: 6));
    if (hasta == null || hasta.isAfter(tope)) hasta = tope;
    for (
      var d = desde;
      !d.isAfter(hasta);
      d = DateTime(d.year, d.month, d.day + 1)
    ) {
      if (cubre(d) && otro.cubre(d)) return true;
    }
    return false;
  }

  Acuerdo con(EstadoAcuerdo nuevo, {DateTime? fin}) => Acuerdo(
    id: id,
    partnerId: partnerId,
    partnerNombre: partnerNombre,
    local: local,
    inicio: inicio,
    dias: dias,
    horario: horario,
    pagoDiarioBs: pagoDiarioBs,
    estado: nuevo,
    fin: fin ?? this.fin,
    // [estadoVisible] queda sin dato: ya no describe este estado.
    conversacionId: conversacionId,
    jornadaHoyId: jornadaHoyId,
    partnerFotoPath: partnerFotoPath,
    creadoEn: creadoEn,
  );

  /// "Lunes y martes, 08:00 a 12:00".
  String get resumen {
    final orden = dias.toList()..sort();
    final nombres = [for (final d in orden) nombresDia[d - 1]];
    final lista = nombres.length == 1
        ? nombres.first
        : '${nombres.take(nombres.length - 1).join(', ')} y ${nombres.last}';
    return '${lista[0].toUpperCase()}${lista.substring(1)}, ${horario.texto}';
  }
}

// ============================================================ Chat

/// Un mensaje de la conversación entre un local y un Partner. Se muestra
/// con el mismo chat de los pedidos; la invitación es un mensaje especial.
@immutable
class MensajePartners {
  const MensajePartners({
    required this.id,
    required this.autorId,
    required this.autorNombre,
    required this.cuerpo,
    required this.creadoEn,
    this.acuerdoId,
    this.mio,
    this.leidoEn,
  });

  final String id;
  final String autorId;
  final String autorNombre;
  final String cuerpo;
  final DateTime creadoEn;

  /// Solo con servidor: si es mío, lo decide el servidor (no se compara
  /// [autorId] contra la sesión).
  final bool? mio;
  final DateTime? leidoEn;

  /// Si es una invitación formal, cuál.
  final String? acuerdoId;
}

// ============================================================ Jornada

enum MetodoPago {
  qr('QR', Icons.qr_code_2_rounded),
  efectivo('Efectivo', Icons.payments_outlined);

  const MetodoPago(this.texto, this.icono);
  final String texto;
  final IconData icono;
}

@immutable
class ProductoAsignado {
  const ProductoAsignado({
    required this.id,
    required this.nombre,
    required this.emoji,
    required this.precioBs,
    required this.entregadas,
    this.productId,
  });

  /// Con servidor, el id de la fila de la jornada (`partner_jornada_productos`),
  /// no el del producto: es el que se manda al vender.
  final String id;

  /// Con servidor, el producto del catálogo; null si ya se borró.
  final String? productId;
  final String nombre;
  final String emoji;
  final double precioBs;

  /// Lo que el local le entregó al Partner al empezar.
  final int entregadas;
}

@immutable
class VentaJornada {
  const VentaJornada({
    required this.productoId,
    required this.cantidad,
    required this.totalBs,
    required this.metodo,
    required this.hora,
    this.id,
    this.productoNombre,
  });

  /// Con servidor puede ser null: el producto de la jornada se borró. No
  /// buscarlo con `firstWhere`.
  final String? productoId;
  final String? id;
  final String? productoNombre;
  final int cantidad;
  final double totalBs;
  final MetodoPago metodo;
  final DateTime hora;
}

@immutable
class CierreJornada {
  const CierreJornada({
    required this.efectivoEsperadoBs,
    required this.efectivoContadoBs,
    required this.qrBs,
    required this.devueltas,
    this.autocerrada = false,
    this.cerradaEn,
  });

  /// Solo con servidor: la jornada se cerró sola a medianoche y nadie contó
  /// el efectivo. [efectivoContadoBs] vale entonces lo esperado: no hay
  /// diferencia que mostrar.
  final bool autocerrada;
  final DateTime? cerradaEn;

  final double efectivoEsperadoBs;
  final double efectivoContadoBs;
  final double qrBs;

  /// Unidades que vuelven al local, por producto.
  final Map<String, int> devueltas;

  double get diferenciaBs => efectivoContadoBs - efectivoEsperadoBs;
}
