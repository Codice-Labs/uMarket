import 'package:flutter/foundation.dart';

/// La foto o el video que el local eligió para su anuncio.
///
/// Con backend será la ruta en Storage. Mientras tanto, lo que eligió de su
/// galería vive en memoria ([bytes]) y los anuncios de ejemplo usan un asset.
@immutable
class ContenidoAnuncio {
  const ContenidoAnuncio({
    required this.nombreArchivo,
    this.bytes,
    this.asset,
    this.esVideo = false,
    this.url,
    this.ruta,
  });

  final String nombreArchivo;

  /// Con backend: la dirección pública de lo ya subido y su ruta en Storage.
  final String? url;
  final String? ruta;

  /// Solo en fotos: un video no se carga entero en memoria.
  final Uint8List? bytes;
  final String? asset;
  final bool esVideo;
}

@immutable
class CategoriaAnuncio {
  const CategoriaAnuncio({
    required this.id,
    required this.nombre,
    required this.subcategorias,
  });

  final String id;
  final String nombre;
  final List<String> subcategorias;
}

/// Lo que Smart Timing necesita saber de lo anunciado. Se sugiere a partir
/// del texto y el local la puede corregir.
@immutable
class Clasificacion {
  const Clasificacion(this.categoriaId, this.subcategoria);

  final String categoriaId;
  final String subcategoria;

  @override
  bool operator ==(Object other) =>
      other is Clasificacion &&
      other.categoriaId == categoriaId &&
      other.subcategoria == subcategoria;

  @override
  int get hashCode => Object.hash(categoriaId, subcategoria);
}

/// Un producto del inventario del local, para "Ver un producto".
@immutable
class ProductoInventario {
  const ProductoInventario({
    required this.id,
    required this.nombre,
    required this.emoji,
    this.horaApertura = 7,
    this.horaCierre = 22,
  });

  final String id;
  final String nombre;
  final String emoji;

  /// Cuándo se vende: no tiene sentido anunciarlo fuera de ese horario.
  final int horaApertura;
  final int horaCierre;
}

enum TipoDestino {
  local('Ver mi local', 'Abre tu local con todos tus productos'),
  producto('Ver un producto', 'Abre un producto de tu inventario'),
  enlace('Enlace externo', 'Una página https, como tu Instagram');

  const TipoDestino(this.titulo, this.detalle);
  final String titulo;
  final String detalle;
}

@immutable
class DestinoAnuncio {
  const DestinoAnuncio(this.tipo, {this.producto, this.enlace});

  final TipoDestino tipo;
  final ProductoInventario? producto;
  final String? enlace;

  String get texto => switch (tipo) {
    TipoDestino.local => tipo.titulo,
    TipoDestino.producto => producto?.nombre ?? tipo.titulo,
    TipoDestino.enlace => enlace ?? '',
  };

  bool get completo => switch (tipo) {
    TipoDestino.local => true,
    TipoDestino.producto => producto != null,
    TipoDestino.enlace => enlaceValido(enlace ?? ''),
  };

  /// Solo https, con dominio y sin espacios.
  static bool enlaceValido(String texto) {
    final uri = Uri.tryParse(texto.trim());
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host.contains('.') &&
        !texto.trim().contains(' ');
  }
}

/// Los cuatro estados que se ven. No se guardan: salen de la hora.
enum EstadoCampana {
  esperando('Esperando horario'),
  circulando('En circulación'),
  pausada('En pausa'),
  finalizada('Finalizada');

  const EstadoCampana(this.etiqueta);
  final String etiqueta;
}

/// Lo que dejó una campaña.
@immutable
class ResultadosCampana {
  const ResultadosCampana({
    required this.vecesMostrada,
    required this.toques,
    required this.pedidos,
    required this.ventasBs,
  });

  final int vecesMostrada;
  final int toques;
  final int pedidos;
  final double ventasBs;

  static const vacios = ResultadosCampana(
    vecesMostrada: 0,
    toques: 0,
    pedidos: 0,
    ventasBs: 0,
  );
}

/// Una campaña: horas sueltas dentro de un solo día.
@immutable
class Campana {
  const Campana({
    required this.id,
    required this.nombre,
    required this.contenido,
    required this.anunciado,
    required this.clasificacion,
    required this.destino,
    required this.dia,
    required this.franjas,
    required this.costo,
    this.pausada = false,
    this.resultados = ResultadosCampana.vacios,
    this.formato = 'directa',
    this.detalles = const {},
  });

  final String id;
  final String nombre;
  final ContenidoAnuncio contenido;

  /// Lo que se anuncia, como lo escribió el local ("brownies").
  final String anunciado;
  final Clasificacion clasificacion;
  final DestinoAnuncio destino;

  /// El día de la campaña (sin hora). Las horas no pasan al día siguiente.
  final DateTime dia;

  /// Horas de inicio contratadas, ordenadas. Cada una dura una hora.
  final List<int> franjas;

  /// En créditos.
  final int costo;
  final bool pausada;
  final ResultadosCampana resultados;

  /// Con backend: el formato del anuncio y los datos propios de cada uno.
  final String formato;
  final Map<String, dynamic> detalles;

  int get horasContratadas => franjas.length;

  DateTime inicioDe(int hora) => DateTime(dia.year, dia.month, dia.day, hora);

  /// Cuántos días faltan para el día de la campaña según [ahora] (la hora de
  /// pared de La Paz): 0 hoy, 1 mañana.
  int diasDesde(DateTime ahora) => DateTime.utc(
    dia.year,
    dia.month,
    dia.day,
  ).difference(DateTime.utc(ahora.year, ahora.month, ahora.day)).inDays;

  /// Si es una campaña de mañana (todavía no es su día).
  bool esDeManana(DateTime ahora) => diasDesde(ahora) >= 1;

  /// La hora que está circulando ahora, si hay una.
  int? franjaActual(DateTime ahora) {
    if (pausada) return null;
    for (final h in franjas) {
      final inicio = inicioDe(h);
      if (!ahora.isBefore(inicio) &&
          ahora.isBefore(inicio.add(const Duration(hours: 1)))) {
        return h;
      }
    }
    return null;
  }

  /// La próxima hora que todavía no empezó.
  int? proximaFranja(DateTime ahora) {
    for (final h in franjas) {
      if (inicioDe(h).isAfter(ahora)) return h;
    }
    return null;
  }

  /// Lo que le falta a la hora en curso, o null si no hay una.
  Duration? restante(DateTime ahora) {
    final actual = franjaActual(ahora);
    if (actual == null) return null;
    return inicioDe(actual + 1).difference(ahora);
  }

  EstadoCampana estadoEn(DateTime ahora) {
    final fin = inicioDe(franjas.last + 1);
    if (!ahora.isBefore(fin)) return EstadoCampana.finalizada;
    if (pausada) return EstadoCampana.pausada;
    if (franjaActual(ahora) != null) return EstadoCampana.circulando;
    return EstadoCampana.esperando;
  }

  Campana conPausa(bool pausada) => Campana(
    id: id,
    nombre: nombre,
    contenido: contenido,
    anunciado: anunciado,
    clasificacion: clasificacion,
    destino: destino,
    dia: dia,
    franjas: franjas,
    costo: costo,
    pausada: pausada,
    resultados: resultados,
    formato: formato,
    detalles: detalles,
  );
}

/// El día para el que se programa: hoy, o mañana cuando de noche ya no
/// quedan horas de hoy. Solo valen esos dos.
enum DiaCampana {
  hoy('Hoy'),
  manana('Mañana');

  const DiaCampana(this.etiqueta);
  final String etiqueta;
}

/// Lo que se va armando en el flujo de creación.
class BorradorCampana {
  ContenidoAnuncio? contenido;

  /// El día de la campaña: hoy salvo que la persona elija mañana.
  DiaCampana dia = DiaCampana.hoy;
  String anunciado = '';
  Clasificacion? clasificacion;

  /// Si el local corrigió la clasificación sugerida: ya no se pisa.
  bool clasificacionManual = false;
  DestinoAnuncio destino = const DestinoAnuncio(TipoDestino.local);
  int horas = 1;

  /// Las que eligió Smart Timing.
  List<FranjaHoraria> franjas = const [];

  /// Con backend: identifica este intento de programar. Se crea la primera
  /// vez y no cambia mientras dure el flujo, así un reintento no cobra dos
  /// veces.
  String? clave;
}

/// Una hora elegida por Smart Timing, con su porqué.
@immutable
class FranjaHoraria {
  const FranjaHoraria({
    required this.hora,
    required this.puntaje,
    required this.motivo,
  });

  final int hora;

  /// De 0 a 1: cuánta gente suele mirar eso a esa hora.
  final double puntaje;
  final String motivo;
}

/// Precios de prueba, en un solo lugar. No son tarifas comerciales.
abstract final class TarifasPublicidad {
  /// Créditos por cantidad de horas en un día. Más horas, más barata cada
  /// una. Pasadas las de la tabla, cada hora extra suma [porHoraExtra].
  static const tabla = <int, int>{1: 7, 2: 12, 3: 15, 4: 19, 5: 23, 6: 26};
  static const porHoraExtra = 4;

  static int costo(int horas) {
    if (horas <= 0) return 0;
    final ultima = tabla.keys.last;
    if (horas <= ultima) return tabla[horas]!;
    return tabla[ultima]! + (horas - ultima) * porHoraExtra;
  }
}

@immutable
class PaqueteCreditos {
  const PaqueteCreditos({
    required this.creditos,
    required this.precioBs,
    this.regalo = 0,
    this.recomendado = false,
  });

  final int creditos;
  final double precioBs;
  final int regalo;
  final bool recomendado;

  int get total => creditos + regalo;
}

/// Entrada o salida de créditos. Se conserva aunque hoy no se muestre.
@immutable
class MovimientoCredito {
  const MovimientoCredito({
    required this.concepto,
    required this.cantidad,
    required this.fecha,
    this.tipo,
  });

  /// Con backend: 'bienvenida', 'campana', 'recarga'... Solo informativo.
  final String? tipo;

  final String concepto;

  /// Positivo si entra, negativo si se usa.
  final int cantidad;
  final DateTime fecha;
}

/// Todo lo que la pantalla de Publicidad necesita al abrir.
@immutable
class EstadoPublicidad {
  const EstadoPublicidad({
    required this.saldo,
    required this.campanas,
    required this.movimientos,
  });

  final int saldo;
  final List<Campana> campanas;
  final List<MovimientoCredito> movimientos;
}
