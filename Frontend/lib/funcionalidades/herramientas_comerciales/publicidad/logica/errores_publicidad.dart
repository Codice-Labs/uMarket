import 'dart:async';

import 'package:flutter/foundation.dart' show immutable;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../partners/logica/errores_partners.dart' show codigoDeMensaje;
import 'reloj_publicidad.dart';

/// Por qué falla algo de Publicidad, con el texto que se le dice a la
/// persona. Los códigos salen de `20261203130500_publicidad.sql` y
/// `20261203130600_publicidad_en_circulacion.sql`.
enum ProblemaPublicidad {
  // ------------------------------------------------------------ Dinero
  /// El texto lleva "cuántos faltan" cuando la app lo sabe (ver
  /// [ErrorPublicidad.detalle]).
  saldoInsuficiente(
    'No te alcanzan los créditos.',
    refrescarEstado: true,
    ofrecePedirCreditos: true,
  ),

  /// COSTO_CAMBIO: el precio cambió mientras se armaba la campaña.
  costoCambio(
    'El precio cambió. Revisa el costo antes de programar.',
    recargarCatalogo: true,
  ),

  // ------------------------------------------------------------ Pedir créditos
  /// `YA_PEDIDO_HOY:fecha`: el regalo es una vez al día por local. La fecha
  /// de cuándo puede volver a pedir va en [ErrorPublicidad.fecha].
  yaPedidoHoy(
    'Hoy ya recibiste tus créditos. Vuelve mañana.',
    refrescarEstado: true,
  ),

  /// SALDO_SUFICIENTE: el regalo es solo para quien tiene pocos créditos.
  saldoSuficiente(
    'Todavía tienes créditos para anunciar.',
    refrescarEstado: true,
  ),

  /// REGALO_NO_DISPONIBLE: el regalo está apagado en el servidor.
  regaloNoDisponible('Los créditos de regalo no están disponibles ahora.'),

  // ------------------------------------------------------------ Horas
  fueraDeHorario(
    'El horario de publicidad cambió.',
    recargarCatalogo: true,
    reasignarHoras: true,
  ),

  /// HORA_LLENA (con la hora tras los dos puntos): otro local ocupó el último
  /// lugar.
  horaLlena(
    'Esa hora se llenó mientras elegías. Te propusimos otra hora.',
    refrescarEstado: true,
    reasignarHoras: true,
  ),
  horaYaContratada(
    'Ya tienes un anuncio a esa hora.',
    refrescarEstado: true,
    reasignarHoras: true,
  ),

  /// HORA_PASADA: solo aplica al programar para hoy (mañana valen todas).
  horaPasada(
    'Una de las horas ya empezó.',
    refrescarEstado: true,
    reasignarHoras: true,
  ),

  /// DIA_INVALIDO: solo se programa para hoy o para mañana (por ejemplo, ya
  /// pasó la medianoche y el "mañana" elegido dejó de serlo). Se refresca el
  /// estado y la persona vuelve a elegir el día.
  diaInvalido(
    'Solo puedes programar para hoy o mañana.',
    refrescarEstado: true,
  ),

  // ------------------------------------------------------------ Qué se anuncia
  enlaceInvalido(
    'Usa una dirección https completa, como https://instagram.com/tu_local.',
  ),
  productoNoDisponible(
    'Ese producto ya no está a la venta. Elige otro o lleva a tu local.',
    refrescarEstado: true,
  ),
  medioInvalido(
    'No pudimos guardar la foto. Vuelve a intentarlo.',
    resubirMedio: true,
  ),
  categoriaInvalida(
    'Actualizamos las categorías. Revisa qué anuncias.',
    recargarCatalogo: true,
  ),
  contenidoNoPermitido(
    'El nombre o lo que anuncias tiene palabras no permitidas.',
  ),
  nombreInvalido('El nombre de la campaña va de 1 a 60 letras.'),
  anunciadoInvalido('Lo que anuncias va de 1 a 80 letras.'),

  // ------------------------------------------------------------ Campañas y local
  campanaFinalizada('Esta campaña ya terminó.', refrescarEstado: true),
  localAjeno('Este local no es tuyo o está cerrado.'),

  // ------------------------------------------------------------ Foto (Storage)
  fotoPesada('La foto pesa demasiado.'),
  fotoTipo('Elige una foto JPG o PNG.'),
  soloFotos('Por ahora solo fotos.'),

  // ------------------------------------------------------------ Infraestructura
  sesionVencida('Tu sesión venció. Vuelve a entrar.'),
  noDisponible('Publicidad no está disponible. Actualiza la app.'),
  noDisponibleAhora('Publicidad no está disponible ahora.'),
  sinConexion('Sin conexión. Revisa tu internet e intenta de nuevo.'),

  /// SIN_HORAS, HORAS_INVALIDAS, HORAS_REPETIDAS, DESTINO_INVALIDO,
  /// PAUSA_INVALIDA y los códigos internos: la app mandó algo que no debía.
  errorDeLaApp('No se pudo. Intenta de nuevo.'),

  /// EVENTOS_INVALIDOS y DEMASIADOS_EVENTOS: el conteo de vistas falla sin
  /// que la persona lo sepa; nunca se muestran.
  silencioso(''),
  otro('No se pudo. Intenta de nuevo.');

  const ProblemaPublicidad(
    this.texto, {
    this.recargarCatalogo = false,
    this.refrescarEstado = false,
    this.reasignarHoras = false,
    this.resubirMedio = false,
    this.ofrecePedirCreditos = false,
  });

  final String texto;

  /// Volver a pedir las tarifas, el horario y las categorías.
  final bool recargarCatalogo;

  /// Volver a pedir el saldo, las horas llenas y las campañas.
  final bool refrescarEstado;

  /// Volver a elegir horas con Smart Timing y llevar a esa pantalla.
  final bool reasignarHoras;

  /// Borrar la ruta guardada de la foto: hay que subirla otra vez.
  final bool resubirMedio;
  final bool ofrecePedirCreditos;
}

/// El error ya traducido: el problema, el código del servidor y, si hace
/// falta, un texto propio con un dato ("Te faltan 5 créditos.").
@immutable
class ErrorPublicidad {
  const ErrorPublicidad(
    this.problema, {
    this.codigo = '',
    this.detalle,
    this.hora,
    this.fecha,
  });

  final ProblemaPublicidad problema;

  /// El código del servidor, o vacío si el error no vino de él.
  final String codigo;
  final String? detalle;

  /// La hora que se llenó (HORA_LLENA, con la hora tras los dos puntos).
  final int? hora;

  /// Cuándo puede volver a pedir créditos (`YA_PEDIDO_HOY:fecha`), en la hora
  /// de pared de Bolivia como el resto de las fechas de Publicidad.
  final DateTime? fecha;

  String get texto => detalle ?? problema.texto;

  ErrorPublicidad conDetalle(String texto) => ErrorPublicidad(
    problema,
    codigo: codigo,
    detalle: texto,
    hora: hora,
    fecha: fecha,
  );

  /// Si el servidor rechazó por una regla de negocio. En esos casos NO se
  /// reintenta solo: hay créditos de por medio y la misma clave se reusa.
  bool get esDeNegocio => switch (problema) {
    ProblemaPublicidad.sesionVencida ||
    ProblemaPublicidad.noDisponible ||
    ProblemaPublicidad.noDisponibleAhora ||
    ProblemaPublicidad.sinConexion ||
    ProblemaPublicidad.otro => false,
    _ => true,
  };

  /// Si no se sabe si el servidor llegó a procesarlo (sin red, tiempo agotado).
  bool get esDeConexion => problema == ProblemaPublicidad.sinConexion;
}

/// Un fallo de la acción que sube hasta la pantalla, que muestra el texto
/// (con "Reintentar" si es de conexión).
class FalloPublicidad implements Exception {
  const FalloPublicidad(this.error);

  final ErrorPublicidad error;

  ProblemaPublicidad get problema => error.problema;
  String get mensaje => error.texto;

  @override
  String toString() => 'FalloPublicidad(${error.problema.name})';
}

/// Traduce cualquier excepción de una llamada a Publicidad.
ErrorPublicidad traducirErrorPublicidad(Object error) {
  if (error is FalloPublicidad) return error.error;
  if (error is PostgrestException) return _dePostgrest(error);
  if (error is StorageException) return _deStorage(error);
  if (error is AuthException) {
    return const ErrorPublicidad(ProblemaPublicidad.sesionVencida);
  }
  if (_esDeRed(error)) {
    return const ErrorPublicidad(ProblemaPublicidad.sinConexion);
  }
  return const ErrorPublicidad(ProblemaPublicidad.otro);
}

ErrorPublicidad _dePostgrest(PostgrestException error) {
  final mensaje = error.message;
  if (error.code == 'PGRST202') {
    return const ErrorPublicidad(
      ProblemaPublicidad.noDisponible,
      codigo: 'PGRST202',
    );
  }
  // Token vencido o ausente.
  if (error.code == 'PGRST301' ||
      error.code == 'PGRST303' ||
      mensaje.toLowerCase().startsWith('jwt')) {
    return ErrorPublicidad(
      ProblemaPublicidad.sesionVencida,
      codigo: '${error.code}',
    );
  }

  final codigo = codigoDeMensaje(mensaje);
  if (codigo == 'HORA_LLENA') {
    final hora = int.tryParse(
      RegExp(r'HORA_LLENA\s*:\s*(\d+)').firstMatch(mensaje)?.group(1) ?? '',
    );
    return ErrorPublicidad(
      ProblemaPublicidad.horaLlena,
      codigo: codigo,
      hora: hora,
      detalle: hora == null
          ? null
          : 'Las ${_hora(hora)} se llenaron mientras elegías. '
                'Te propusimos otra hora.',
    );
  }
  if (codigo == 'YA_PEDIDO_HOY') {
    final texto = RegExp(
      r'YA_PEDIDO_HOY\s*:\s*(\S+)',
    ).firstMatch(mensaje)?.group(1);
    final instante = texto == null ? null : DateTime.tryParse(texto);
    return ErrorPublicidad(
      ProblemaPublicidad.yaPedidoHoy,
      codigo: codigo,
      fecha: instante == null ? null : RelojPublicidad.paredLaPaz(instante),
    );
  }
  final problema = _porCodigo[codigo];
  if (problema != null) return ErrorPublicidad(problema, codigo: codigo);

  // Sin permiso para la función: esta versión del servidor no la abre.
  if (error.code == '42501' &&
      mensaje.toLowerCase().startsWith('permission denied')) {
    return const ErrorPublicidad(
      ProblemaPublicidad.noDisponible,
      codigo: '42501',
    );
  }
  return ErrorPublicidad(ProblemaPublicidad.otro, codigo: codigo);
}

ErrorPublicidad _deStorage(StorageException error) {
  final estado = error.statusCode;
  final texto = '${error.message} ${error.error}'.toLowerCase();
  if (estado == '413' || texto.contains('exceeded the maximum')) {
    return const ErrorPublicidad(ProblemaPublicidad.fotoPesada);
  }
  if (estado == '415' ||
      texto.contains('mime type') ||
      texto.contains('invalid_mime_type')) {
    return const ErrorPublicidad(ProblemaPublicidad.fotoTipo);
  }
  if (estado == '401' || estado == '403') {
    return const ErrorPublicidad(ProblemaPublicidad.sesionVencida);
  }
  if (_esDeRed(error)) {
    return const ErrorPublicidad(ProblemaPublicidad.sinConexion);
  }
  return const ErrorPublicidad(ProblemaPublicidad.otro);
}

String _hora(int h) => '${h.toString().padLeft(2, '0')}:00';

bool _esDeRed(Object error) {
  if (error is TimeoutException) return true;
  // `SocketException` (dart:io) y `ClientException` (package:http) se
  // reconocen por nombre: dart:io no existe en la web y http no es una
  // dependencia directa de esta capa.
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

/// Cada código que las migraciones de Publicidad pueden lanzar.
const _porCodigo = <String, ProblemaPublicidad>{
  // Dinero.
  'SALDO_INSUFICIENTE': ProblemaPublicidad.saldoInsuficiente,
  'COSTO_CAMBIO': ProblemaPublicidad.costoCambio,
  // Pedir créditos (YA_PEDIDO_HOY lleva la fecha y se lee aparte).
  'SALDO_SUFICIENTE': ProblemaPublicidad.saldoSuficiente,
  'REGALO_NO_DISPONIBLE': ProblemaPublicidad.regaloNoDisponible,
  // Horas.
  'FUERA_DE_HORARIO': ProblemaPublicidad.fueraDeHorario,
  'HORA_YA_CONTRATADA': ProblemaPublicidad.horaYaContratada,
  'HORA_PASADA': ProblemaPublicidad.horaPasada,
  'DIA_INVALIDO': ProblemaPublicidad.diaInvalido,
  'SIN_HORAS': ProblemaPublicidad.errorDeLaApp,
  'HORAS_INVALIDAS': ProblemaPublicidad.errorDeLaApp,
  'HORAS_REPETIDAS': ProblemaPublicidad.errorDeLaApp,
  // Qué se anuncia.
  'ENLACE_INVALIDO': ProblemaPublicidad.enlaceInvalido,
  'PRODUCTO_AJENO': ProblemaPublicidad.productoNoDisponible,
  'PRODUCTO_NO_DISPONIBLE': ProblemaPublicidad.productoNoDisponible,
  'MEDIO_AJENO': ProblemaPublicidad.medioInvalido,
  'MEDIO_INVALIDO': ProblemaPublicidad.medioInvalido,
  'CATEGORIA_INVALIDA': ProblemaPublicidad.categoriaInvalida,
  'CONTENIDO_NO_PERMITIDO': ProblemaPublicidad.contenidoNoPermitido,
  'NOMBRE_INVALIDO': ProblemaPublicidad.nombreInvalido,
  'ANUNCIADO_INVALIDO': ProblemaPublicidad.anunciadoInvalido,
  'DESTINO_INVALIDO': ProblemaPublicidad.errorDeLaApp,
  // Campañas y local.
  'CAMPANA_FINALIZADA': ProblemaPublicidad.campanaFinalizada,
  'CAMPANA_AJENA': ProblemaPublicidad.localAjeno,
  'LOCAL_AJENO': ProblemaPublicidad.localAjeno,
  'PAUSA_INVALIDA': ProblemaPublicidad.errorDeLaApp,
  // Catálogo.
  'FORMATO_INVALIDO': ProblemaPublicidad.noDisponibleAhora,
  'TARIFA_INEXISTENTE': ProblemaPublicidad.noDisponibleAhora,
  // Vistas: nunca se muestran.
  'EVENTOS_INVALIDOS': ProblemaPublicidad.silencioso,
  'DEMASIADOS_EVENTOS': ProblemaPublicidad.silencioso,
  // Internos (publicidad_acreditar): la app no los puede provocar.
  'MOTIVO_INVALIDO': ProblemaPublicidad.errorDeLaApp,
  'CANTIDAD_INVALIDA': ProblemaPublicidad.errorDeLaApp,
  'LOCAL_INEXISTENTE': ProblemaPublicidad.errorDeLaApp,
  'CONCEPTO_INVALIDO': ProblemaPublicidad.errorDeLaApp,
  // Sesión.
  'NO_AUTENTICADO': ProblemaPublicidad.sesionVencida,
};

/// Los códigos que la app sabe traducir (para las pruebas).
Iterable<String> get codigosConocidosPublicidad => [
  ..._porCodigo.keys,
  // Llevan un dato tras los dos puntos y se leen aparte.
  'HORA_LLENA',
  'YA_PEDIDO_HOY',
];
