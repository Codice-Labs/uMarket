import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'almacen_casino.dart';
import 'casino.dart';

/// Lo que dice el servidor de la billetera de alguien.
class SaldoCasino {
  const SaldoCasino({required this.fichas, this.enMesa = 0, this.mesa});

  factory SaldoCasino.desdeMapa(Map<String, dynamic> datos) => SaldoCasino(
    fichas: (datos['fichas'] as num?)?.toInt() ?? 0,
    enMesa: (datos['en_mesa'] as num?)?.toInt() ?? 0,
    mesa: datos['mesa'] as String?,
  );

  /// Las que se pueden usar en cualquier mesa.
  final int fichas;

  /// Las que estan sentadas en una mesa de poker, y en cual.
  final int enMesa;
  final String? mesa;
}

/// A donde va cada cambio de la billetera.
abstract interface class ServidorBilletera {
  /// Manda lo que cambio ([delta]) con su [lote], que el servidor cuenta una
  /// sola vez aunque llegue dos, y devuelve cuantas hay. La primera vez,
  /// [inicial] son las que tenia guardadas el telefono.
  Future<SaldoCasino> sincronizar({
    required String lote,
    required int delta,
    int? inicial,
  });
}

class ServidorBilleteraSupabase implements ServidorBilletera {
  const ServidorBilleteraSupabase();

  @override
  Future<SaldoCasino> sincronizar({
    required String lote,
    required int delta,
    int? inicial,
  }) async {
    final datos = await Supabase.instance.client.rpc(
      'casino_sincronizar',
      params: {'p_lote': lote, 'p_delta': delta, 'p_inicial': inicial},
    );
    return SaldoCasino.desdeMapa((datos as Map).cast<String, dynamic>());
  }
}

/// Las fichas del casino, en la cuenta: las mismas en la ruleta, el
/// blackjack y el poker, y en cualquier telefono.
///
/// La ruleta y el blackjack juegan con una copia en el telefono, asi andan
/// sin red. Cada cambio viaja al servidor como un lote: lo que se gano o
/// perdio desde lo ultimo que vio la mesa, no el total. El total pisaba lo
/// que hubiera pasado mientras tanto en el poker (las fichas que vuelven al
/// levantarse, incluso desde otro telefono). Si se corta la red, el lote
/// queda guardado y sale la proxima vez; si llega dos veces, el servidor lo
/// cuenta una.
class AlmacenCasinoServidor implements AlmacenCasino {
  AlmacenCasinoServidor(
    this.cuenta, {
    this.servidor = const ServidorBilleteraSupabase(),
    this.espera = const Duration(seconds: 3),
  }) : _local = AlmacenCasinoLocal(cuenta);

  final String cuenta;
  final ServidorBilletera servidor;

  /// La copia: sus fichas son las del servidor mas lo que todavia no viajo.
  /// Lo de cada juego y el sonido viven solo aca.
  final AlmacenCasinoLocal _local;

  /// Cuanto se espera al servidor antes de seguir con la copia: sin red, la
  /// entrada al casino no se queda colgada.
  final Duration espera;

  String get _prefijo => 'macias.$cuenta.casino';

  // Pueden existir dos mesas de la misma cuenta durante un cambio de ruta.
  // Esta cola sólo protege lecturas y escrituras locales; jamás espera a la red.
  static Future<void> _colaLocal = Future.value();
  int? _visto;
  Future<void>? _envio;
  bool _solicitado = false;
  ({int fichas, String? mesa}) _enPoker = (fichas: 0, mesa: null);

  @override
  ({int fichas, String? mesa}) get enPoker => _enPoker;

  Future<T> _enLocal<T>(Future<T> Function(_EstadoBilletera) operar) {
    final trabajo = _colaLocal.then((_) async {
      final prefs = await SharedPreferences.getInstance();
      final texto = prefs.getString('$_prefijo.estado.v1');
      final estado = texto != null
          ? _EstadoBilletera.desdeJson(
              jsonDecode(texto) as Map<String, dynamic>,
            )
          : _EstadoBilletera(
              fichas: await _local.fichas(),
              pendiente: prefs.getInt('$_prefijo.pendiente') ?? 0,
              migrada: prefs.getBool('$_prefijo.migrada') ?? false,
              lote: _loteAnterior(prefs),
            );
      return operar(estado);
    });
    _colaLocal = trabajo.then<void>((_) {}, onError: (Object _) {});
    return trabajo;
  }

  _Lote? _loteAnterior(SharedPreferences prefs) {
    final texto = prefs.getString('$_prefijo.lote');
    if (texto == null) return null;
    return _Lote.desdeJson(jsonDecode(texto) as Map<String, dynamic>);
  }

  Future<void> _persistir(_EstadoBilletera estado) async {
    final prefs = await SharedPreferences.getInstance();
    // Saldo, movimientos pendientes y recibo de envío cambian juntos.
    // El lote del formato anterior conserva exactamente su UUID.
    try {
      final ok = await prefs.setString(
        '$_prefijo.estado.v1',
        jsonEncode(estado),
      );
      if (!ok) throw StateError('No se pudo guardar la billetera.');
    } catch (_) {
      // SharedPreferences actualiza su caché antes de escribir en disco.
      await prefs.reload();
      rethrow;
    }
  }

  @override
  Future<int?> fichas() async {
    await _solicitarEnvio().timeout(espera, onTimeout: () {});
    return _enLocal((estado) async {
      _visto = estado.fichas ?? Casino.fichasIniciales;
      return estado.fichas;
    });
  }

  @override
  Future<void> guardarFichas(int fichas) async {
    await _enLocal((estado) async {
      final copia = estado.fichas ?? Casino.fichasIniciales;
      final delta = fichas - (_visto ?? copia);
      if (delta != 0) {
        estado.fichas = math.max(0, copia + delta);
        estado.pendiente += delta;
        await _persistir(estado);
      }
      _visto = fichas;
    });
    unawaited(_solicitarEnvio());
  }

  Future<void> _solicitarEnvio() {
    _solicitado = true;
    return _envio ??= _enviar().whenComplete(() => _envio = null);
  }

  Future<void> _enviar() async {
    while (_solicitado) {
      _solicitado = false;
      try {
        final lote = await _enLocal((estado) async {
          if (estado.lote case final anterior?) return anterior;
          final nuevo = _Lote(
            nuevoLote(),
            estado.pendiente,
            estado.migrada ? null : estado.fichas,
          );
          estado.lote = nuevo;
          estado.pendiente = 0;
          await _persistir(estado);
          return nuevo;
        });
        final saldo = await servidor
            .sincronizar(
              lote: lote.id,
              delta: lote.delta,
              inicial: lote.inicial,
            )
            .timeout(espera);
        await _enLocal((estado) async {
          // Otra instancia puede haber confirmado el mismo lote mientras
          // esperábamos. Una respuesta vieja no debe reemplazar un saldo nuevo.
          if (estado.lote?.id != lote.id) return;
          estado.fichas = math.max(0, saldo.fichas + estado.pendiente);
          estado.migrada = true;
          estado.lote = null;
          await _persistir(estado);
          _enPoker = (fichas: saldo.enMesa, mesa: saldo.mesa);
          if (estado.pendiente != 0) _solicitado = true;
        });
      } catch (_) {
        // Conserva el lote para un reintento, incluso si el servidor lo aplicó.
      }
    }
  }

  @override
  Future<Map<String, dynamic>?> juego(String nombre) => _local.juego(nombre);

  @override
  Future<void> guardarJuego(String nombre, Map<String, dynamic> datos) =>
      _local.guardarJuego(nombre, datos);

  @override
  Future<bool> conSonido() => _local.conSonido();

  @override
  Future<void> guardarSonido(bool activo) => _local.guardarSonido(activo);
}

class _Lote {
  const _Lote(this.id, this.delta, this.inicial);
  factory _Lote.desdeJson(Map<String, dynamic> json) => _Lote(
    json['id'] as String,
    json['delta'] as int,
    json['inicial'] as int?,
  );

  final String id;
  final int delta;
  final int? inicial;

  Map<String, dynamic> toJson() => {
    'id': id,
    'delta': delta,
    'inicial': inicial,
  };
}

class _EstadoBilletera {
  _EstadoBilletera({
    this.fichas,
    required this.pendiente,
    required this.migrada,
    this.lote,
  });
  factory _EstadoBilletera.desdeJson(Map<String, dynamic> json) =>
      _EstadoBilletera(
        fichas: json['fichas'] as int?,
        pendiente: json['pendiente'] as int,
        migrada: json['migrada'] as bool,
        lote: json['lote'] == null
            ? null
            : _Lote.desdeJson(json['lote'] as Map<String, dynamic>),
      );
  int? fichas;
  int pendiente;
  bool migrada;
  _Lote? lote;

  Map<String, dynamic> toJson() => {
    'fichas': fichas,
    'pendiente': pendiente,
    'migrada': migrada,
    'lote': lote,
  };
}

final _azar = math.Random.secure();

/// Un uuid v4: el nombre de un lote.
String nuevoLote() {
  final b = List<int>.generate(16, (_) => _azar.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-'
      '${h.substring(16, 20)}-${h.substring(20)}';
}
