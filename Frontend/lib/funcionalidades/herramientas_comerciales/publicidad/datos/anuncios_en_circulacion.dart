import 'package:flutter/foundation.dart' show immutable;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../logica/reloj_publicidad.dart';
import '../modelos/modelos_publicidad.dart';
import 'json_publicidad.dart';
import 'medios_publicidad.dart';

/// Un anuncio de un local que circula AHORA, tal como lo ven los compradores
/// (`publicidad_en_circulacion`). Solo trae lo que hace falta para dibujarlo
/// y para llevar al destino: nada del dinero ni de los resultados del dueño.
@immutable
class AnuncioEnCirculacion {
  const AnuncioEnCirculacion({
    required this.id,
    required this.nombre,
    required this.urlImagen,
    required this.localId,
    required this.localNombre,
    required this.destino,
    required this.hora,
    required this.terminaEn,
    this.productoId,
    this.enlace,
  });

  /// El id de la campaña (lo que se cuenta en las vistas).
  final String id;
  final String nombre;
  final String urlImagen;
  final String localId;
  final String localNombre;
  final TipoDestino destino;

  /// Con [TipoDestino.producto]: el producto que se abre.
  final String? productoId;

  /// Con [TipoDestino.enlace]: una dirección https.
  final String? enlace;

  /// La hora (de Bolivia) en que circula: la que se informa en las vistas.
  final int hora;

  /// Cuándo termina esa hora (instante absoluto): pasado esto ya no se
  /// muestra.
  final DateTime terminaEn;

  bool vigenteEn(DateTime ahora) => ahora.toUtc().isBefore(terminaEn.toUtc());

  /// Lee un anuncio de `publicidad_en_circulacion`. Devuelve null si le falta
  /// algo que no se puede mostrar sin él (la foto, el id), o si es un video
  /// (por ahora solo fotos).
  static AnuncioEnCirculacion? desdeJson(
    Map<String, dynamic> json, {
    required String Function(String ruta) urlPublica,
  }) {
    final id = '${json['id'] ?? ''}';
    final medio = json['medio'] is Map
        ? JsonPublicidad.mapa(json['medio'])
        : {};
    final ruta = '${medio['path'] ?? ''}';
    if (id.isEmpty || ruta.isEmpty || medio['tipo'] == 'video') return null;
    final local = json['local'] is Map
        ? JsonPublicidad.mapa(json['local'])
        : <String, dynamic>{};
    final localId = '${local['id'] ?? ''}';
    if (localId.isEmpty) return null;

    var tipo = TipoDestino.local;
    String? productoId;
    String? enlace;
    if (json['destino'] is Map) {
      final d = JsonPublicidad.mapa(json['destino']);
      final candidato = TipoDestino.values.where((t) => t.name == d['tipo']);
      if (candidato.isNotEmpty) tipo = candidato.first;
      if (tipo == TipoDestino.producto) {
        final p = d['producto'];
        productoId = p is Map ? '${p['id'] ?? ''}' : '';
        // Sin producto (se borró o ya no está a la venta): lleva al local.
        if (productoId.isEmpty) {
          tipo = TipoDestino.local;
          productoId = null;
        }
      } else if (tipo == TipoDestino.enlace) {
        enlace = '${d['enlace'] ?? ''}';
        if (!DestinoAnuncio.enlaceValido(enlace)) {
          tipo = TipoDestino.local;
          enlace = null;
        }
      }
    }
    final termina = DateTime.tryParse('${json['termina_en']}');
    final hora = json['hora'] == null
        ? null
        : JsonPublicidad.entero(json['hora']);
    if (termina == null || hora == null) return null;
    return AnuncioEnCirculacion(
      id: id,
      nombre: '${json['nombre'] ?? ''}',
      urlImagen: urlPublica(ruta),
      localId: localId,
      localNombre: '${local['nombre'] ?? ''}',
      destino: tipo,
      productoId: productoId,
      enlace: enlace,
      hora: hora,
      terminaEn: termina,
    );
  }
}

/// Una vista o un toque que se le cuenta al servidor.
@immutable
class EventoVista {
  const EventoVista({
    required this.campana,
    required this.hora,
    this.toco = false,
  });

  final String campana;
  final int hora;
  final bool toco;

  Map<String, Object?> aJson() => {
    'campana': campana,
    'hora': hora,
    'toco': toco,
  };
}

/// Lo que los compradores le piden al servidor: qué anuncios circulan ahora
/// y contar las vistas. Los errores salen tal cual: quien llama los silencia
/// (esto nunca debe estorbar al Inicio).
class RepositorioAnunciosCirculacion {
  RepositorioAnunciosCirculacion({SupabaseClient? cliente, this.urlPublicaDe})
    : _clienteDado = cliente;

  /// El servidor acepta hasta 100 eventos por llamada.
  static const maximoPorLote = 100;

  final SupabaseClient? _clienteDado;

  /// Cómo se arma la dirección de una foto (en las pruebas, a mano).
  final String Function(String ruta)? urlPublicaDe;

  SupabaseClient get _cliente => _clienteDado ?? Supabase.instance.client;

  String _url(String ruta) =>
      (urlPublicaDe ??
      (r) => MediosPublicidad(cliente: _clienteDado).urlPublica(r))(ruta);

  /// `publicidad_en_circulacion(p_formatos := ['directa'])`: lo que circula
  /// esta hora, solo en formato directo (el del banner de Inicio).
  Future<List<AnuncioEnCirculacion>> enCirculacion() async {
    final filas = await _cliente.rpc(
      'publicidad_en_circulacion',
      params: {
        'p_formatos': ['directa'],
      },
    );
    final lista = <AnuncioEnCirculacion>[];
    for (final f in (filas as List?) ?? const []) {
      try {
        final a = AnuncioEnCirculacion.desdeJson(
          JsonPublicidad.mapa(f),
          urlPublica: _url,
        );
        if (a != null) lista.add(a);
      } catch (_) {
        // Un anuncio mal formado no tumba a los demás.
      }
    }
    return lista;
  }

  /// `publicidad_registrar_vistas(p_eventos)`: hasta 100 eventos. Devuelve
  /// cuántos tomó el servidor (lo demás lo ignora sin error).
  Future<int> registrarVistas(List<EventoVista> eventos) async {
    if (eventos.isEmpty) return 0;
    final n = await _cliente.rpc(
      'publicidad_registrar_vistas',
      params: {
        'p_eventos': [for (final e in eventos.take(maximoPorLote)) e.aJson()],
      },
    );
    return n is num ? n.toInt() : 0;
  }

  /// La hora de Bolivia de un instante (para saber si la hora cambió).
  static int horaLaPaz(DateTime instante) =>
      RelojPublicidad.paredLaPaz(instante).hour;
}
