import 'dart:async';

import 'package:flutter/foundation.dart' show immutable;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../modelos/problema_partners.dart';

/// Lo que se le dice a la persona cuando algo de Partners falla.
///
/// El servidor avisa con una excepción cuyo mensaje empieza con un código
/// ("CHOCA", "STOCK_INSUFICIENTE: quedan 3"). Aquí se traduce ese código, con
/// comparación exacta, a un [ProblemaAcuerdo] con su texto en español. Lo
/// desconocido nunca se muestra tal cual: sale "No se pudo. Intenta de nuevo."
@immutable
class ErrorPartners {
  const ErrorPartners(this.problema, {this.codigo = '', this.detalle});

  final ProblemaAcuerdo problema;

  /// El código del servidor, o vacío si el error no vino de él.
  final String codigo;

  /// Un texto propio que reemplaza al del [problema] (con un dato del servidor).
  final String? detalle;

  /// El mensaje: el del [problema], salvo que el servidor aporte un dato
  /// ("Solo te quedan 3.").
  String get texto => detalle ?? problema.texto;

  /// Problemas de la conexión, la sesión o la versión del servidor: no son de
  /// la acción. Esos se lanzan como [FalloPartners]; el resto se devuelve.
  bool get esDeInfraestructura => switch (problema) {
    ProblemaAcuerdo.sesionVencida ||
    ProblemaAcuerdo.noDisponible ||
    ProblemaAcuerdo.sinConexion ||
    ProblemaAcuerdo.otro => true,
    _ => false,
  };
}

/// Un fallo que no es de la regla de negocio sino del camino (sin red, sesión
/// vencida, servidor sin la migración). Lo atrapa el ayudante que muestra el
/// aviso con "Reintentar".
///
/// Única excepción: una regla de negocio cuyo mensaje lleva un dato del
/// servidor ([ErrorPartners.detalle], "Solo te quedan 2.") también viaja así,
/// porque el enum [ProblemaAcuerdo] no puede cargar ese dato.
class FalloPartners implements Exception {
  const FalloPartners(this.error);

  final ErrorPartners error;

  ProblemaAcuerdo get problema => error.problema;
  String get mensaje => error.texto;

  @override
  String toString() => 'FalloPartners(${error.problema.name})';
}

/// El código de un mensaje del servidor: lo que va antes del primer ':'.
String codigoDeMensaje(String mensaje) => mensaje.split(':').first.trim();

/// Traduce cualquier excepción de una llamada a Partners.
///
/// [alVender] cambia el sentido de SIN_PERMISO: al registrar una venta quiere
/// decir "fuera de la ventana de la jornada".
ErrorPartners traducirErrorPartners(Object error, {bool alVender = false}) {
  if (error is FalloPartners) return error.error;
  if (error is PostgrestException) return _dePostgrest(error, alVender);
  if (error is AuthException) {
    return const ErrorPartners(ProblemaAcuerdo.sesionVencida);
  }
  if (_esDeRed(error)) {
    return const ErrorPartners(ProblemaAcuerdo.sinConexion);
  }
  return const ErrorPartners(ProblemaAcuerdo.otro);
}

ErrorPartners _dePostgrest(PostgrestException error, bool alVender) {
  final mensaje = error.message;
  if (error.code == 'PGRST202') {
    return const ErrorPartners(
      ProblemaAcuerdo.noDisponible,
      codigo: 'PGRST202',
    );
  }
  // Token vencido o ausente.
  if (error.code == 'PGRST301' ||
      error.code == 'PGRST303' ||
      mensaje.toLowerCase().startsWith('jwt')) {
    return ErrorPartners(
      ProblemaAcuerdo.sesionVencida,
      codigo: '${error.code}',
    );
  }

  final codigo = codigoDeMensaje(mensaje);
  if (codigo == 'STOCK_INSUFICIENTE') {
    final quedan = RegExp(r'quedan\s+(\d+)').firstMatch(mensaje)?.group(1);
    return ErrorPartners(
      ProblemaAcuerdo.stockInsuficiente,
      codigo: codigo,
      detalle: quedan == null ? null : 'Solo te quedan $quedan.',
    );
  }
  if (codigo == 'SIN_PERMISO' && alVender) {
    return ErrorPartners(ProblemaAcuerdo.ventaFueraDeHora, codigo: codigo);
  }
  final problema = _porCodigo[codigo];
  if (problema == null) {
    return ErrorPartners(ProblemaAcuerdo.otro, codigo: codigo);
  }
  return ErrorPartners(problema, codigo: codigo);
}

bool _esDeRed(Object error) {
  if (error is TimeoutException) return true;
  // `SocketException` (dart:io) y `ClientException` (package:http) se
  // reconocen por nombre: dart:io no existe en la web y http no es una
  // dependencia de la app.
  final tipo = error.runtimeType.toString();
  if (tipo == 'SocketException' ||
      tipo == 'ClientException' ||
      tipo == 'HandshakeException' ||
      tipo == 'WebSocketException' ||
      tipo == '_ClientSocketException') {
    return true;
  }
  final texto = error.toString();
  return texto.contains('Failed to fetch') ||
      texto.contains('SocketException') ||
      texto.contains('Connection closed') ||
      texto.contains('Connection refused');
}

/// Cada código que las migraciones de Partners pueden lanzar y la app muestra.
const _porCodigo = <String, ProblemaAcuerdo>{
  // Invitar y responder.
  'SIN_DIAS': ProblemaAcuerdo.diasFueraDeRango,
  'DIAS_INVALIDOS': ProblemaAcuerdo.diasFueraDeRango,
  'FECHAS': ProblemaAcuerdo.fechas,
  'FUERA_DE_HORARIO': ProblemaAcuerdo.fueraDeHorario,
  'HORARIO_INVALIDO': ProblemaAcuerdo.fueraDeHorario,
  'CHOCA': ProblemaAcuerdo.choca,
  'NO_ES_PARTNER': ProblemaAcuerdo.noEsPartner,
  'INICIO_PASADO': ProblemaAcuerdo.inicioPasado,
  'ES_TU_LOCAL': ProblemaAcuerdo.esTuLocal,
  'LOCAL_AJENO': ProblemaAcuerdo.localAjeno,
  'DEMASIADAS_INVITACIONES': ProblemaAcuerdo.demasiadasInvitaciones,
  'VENCIDA': ProblemaAcuerdo.vencida,
  'ESTADO_INVALIDO': ProblemaAcuerdo.estadoInvalido,
  'ACUERDO_INEXISTENTE': ProblemaAcuerdo.sinPermiso,
  'SIN_PERMISO': ProblemaAcuerdo.sinPermiso,
  'NO_PARTICIPAS': ProblemaAcuerdo.sinPermiso,
  'PAGO_INVALIDO': ProblemaAcuerdo.pagoInvalido,
  // Inscripción y baja.
  'SOLO_ESTUDIANTES': ProblemaAcuerdo.soloEstudiantes,
  'REGISTRO_INCOMPLETO': ProblemaAcuerdo.registroIncompleto,
  'FOTO_INVALIDA': ProblemaAcuerdo.fotoInvalida,
  'CONTENIDO_NO_PERMITIDO': ProblemaAcuerdo.contenidoNoPermitido,
  'PRESENTACION_INVALIDA': ProblemaAcuerdo.presentacionInvalida,
  'EXPERIENCIA_INVALIDA': ProblemaAcuerdo.experienciaInvalida,
  'OTRAS_INVALIDAS': ProblemaAcuerdo.otrasInvalidas,
  'HABILIDADES_INVALIDAS': ProblemaAcuerdo.habilidadesInvalidas,
  'SIN_DISPONIBILIDAD': ProblemaAcuerdo.sinDisponibilidad,
  'DISPONIBILIDAD_INVALIDA': ProblemaAcuerdo.sinDisponibilidad,
  'DISPONIBILIDAD_COMPROMETIDA': ProblemaAcuerdo.disponibilidadComprometida,
  'NO_INSCRITO': ProblemaAcuerdo.noInscrito,
  'TIENE_ACUERDOS_VIGENTES': ProblemaAcuerdo.tieneAcuerdosVigentes,
  // Chat.
  'DEMASIADAS_CONVERSACIONES': ProblemaAcuerdo.demasiadasConversaciones,
  'MENSAJE_VACIO': ProblemaAcuerdo.mensajeVacio,
  'MENSAJE_MUY_LARGO': ProblemaAcuerdo.mensajeMuyLargo,
  // Jornada.
  'SIN_ACUERDO_HOY': ProblemaAcuerdo.sinAcuerdoHoy,
  'JORNADA_CERRADA': ProblemaAcuerdo.jornadaCerrada,
  'JORNADA_INEXISTENTE': ProblemaAcuerdo.jornadaInexistente,
  'ITEMS_INVALIDOS': ProblemaAcuerdo.itemsInvalidos,
  'PRODUCTO_AJENO': ProblemaAcuerdo.productoNoDisponible,
  'PRODUCTO_INEXISTENTE': ProblemaAcuerdo.productoNoDisponible,
  'SIN_UNIDADES': ProblemaAcuerdo.sinUnidades,
  'CANTIDAD_INVALIDA': ProblemaAcuerdo.cantidadInvalida,
  'METODO_INVALIDO': ProblemaAcuerdo.metodoInvalido,
  'CONTADO_INVALIDO': ProblemaAcuerdo.contadoInvalido,
  // Valorar.
  'JORNADA_ABIERTA': ProblemaAcuerdo.jornadaAbierta,
  'VALORACION_VENCIDA': ProblemaAcuerdo.valoracionVencida,
  'VALORACION_INVALIDA': ProblemaAcuerdo.valoracionInvalida,
  'YA_VALORADA': ProblemaAcuerdo.yaValorada,
  // Sesión.
  'NO_AUTENTICADO': ProblemaAcuerdo.sesionVencida,
};

/// Los códigos que la app sabe traducir (para las pruebas).
Iterable<String> get codigosConocidosPartners => _porCodigo.keys;
