import 'package:flutter/foundation.dart';

import 'modelos_publicidad.dart';

/// Lo que el servidor fija para todos los locales: horario, lugares, tarifas,
/// curvas de Smart Timing, paquetes y formatos (`publicidad_catalogo()`).
/// Se pide una vez por sesión.

@immutable
class ConfigPublicidad {
  const ConfigPublicidad({
    required this.horaApertura,
    required this.horaCierre,
    required this.lugaresPorHora,
    this.maxPorLocalPorHora = 1,
    this.creditosBienvenida = 0,
  });

  /// Primera hora en que puede empezar un anuncio.
  final int horaApertura;

  /// Los anuncios empiezan antes de esta hora (22 = la última empieza a las 21).
  final int horaCierre;
  final int lugaresPorHora;
  final int maxPorLocalPorHora;
  final int creditosBienvenida;
}

/// Cuánta gente mira un tipo de anuncio a una hora, y por qué.
@immutable
class PuntoCurva {
  const PuntoCurva({
    required this.hora,
    required this.puntaje,
    required this.motivo,
  });

  final int hora;
  final double puntaje;
  final String motivo;
}

/// Las tarifas de un formato: una tabla por cantidad de horas y, pasada la
/// última, un extra por cada hora más.
@immutable
class TarifaFormato {
  const TarifaFormato({required this.tabla, required this.porHoraExtra});

  /// Horas contratadas -> créditos, ordenada por horas.
  final List<({int horas, int creditos})> tabla;
  final int porHoraExtra;

  /// Lo mismo que `publicidad_costo` del servidor: 0 horas cuestan 0; si la
  /// cantidad está en la tabla, ese valor; pasada la última, la última más
  /// [porHoraExtra] por cada hora de más. Sin tarifa para esa cantidad
  /// devuelve null (el servidor responde TARIFA_INEXISTENTE).
  int? costo(int horas) {
    if (horas <= 0) return 0;
    if (tabla.isEmpty) return null;
    for (final t in tabla) {
      if (t.horas == horas) return t.creditos;
    }
    final ultima = tabla.last;
    if (horas < ultima.horas) return null;
    return ultima.creditos + (horas - ultima.horas) * porHoraExtra;
  }
}

@immutable
class FormatoPublicidad {
  const FormatoPublicidad({
    required this.id,
    required this.nombre,
    this.activo = true,
  });

  final String id;
  final String nombre;
  final bool activo;
}

@immutable
class CatalogoPublicidad {
  const CatalogoPublicidad({
    required this.config,
    required this.categorias,
    required this.curvas,
    required this.tarifas,
    required this.paquetes,
    required this.formatos,
  });

  final ConfigPublicidad config;
  final List<CategoriaAnuncio> categorias;

  /// Por `categoria|subcategoria` (ver [claveCurva]).
  final Map<String, List<PuntoCurva>> curvas;

  /// Por id de formato.
  final Map<String, TarifaFormato> tarifas;
  final List<PaqueteCreditos> paquetes;
  final List<FormatoPublicidad> formatos;

  static String claveCurva(String categoria, String subcategoria) =>
      '$categoria|$subcategoria';

  List<PuntoCurva> curvaDe(Clasificacion c) =>
      curvas[claveCurva(c.categoriaId, c.subcategoria)] ?? const [];

  /// Créditos de contratar [horas] en [formato]. Sin tarifa conocida: null.
  int? costo(int horas, {String formato = 'directa'}) =>
      tarifas[formato]?.costo(horas);
}

/// Lo que devuelve `publicidad_estado(p_local)`: el estado del local hoy.
@immutable
class EstadoServidorPublicidad {
  const EstadoServidorPublicidad({
    required this.ahora,
    required this.hoy,
    required this.saldo,
    required this.horasLlenas,
    required this.horasDelLocal,
    required this.inventario,
    required this.campanas,
    required this.movimientos,
    this.puedePedirCreditos,
    this.proximoPedido,
    this.regaloCreditos,
    this.regaloSaldoMaximo,
    this.manana,
    this.horasLlenasManana = const [],
    this.horasDelLocalManana = const [],
  });

  /// El instante del servidor (para corregir el reloj del teléfono).
  final DateTime ahora;

  /// El día de hoy en Bolivia, sin hora.
  final DateTime hoy;
  final int saldo;

  /// Horas de hoy sin lugar publicitario libre.
  final List<int> horasLlenas;

  /// Horas de hoy en que este local ya tiene un anuncio.
  final List<int> horasDelLocal;
  final List<ProductoInventario> inventario;
  final List<Campana> campanas;
  final List<MovimientoCredito> movimientos;

  /// Lo del regalo de créditos de MacIAs. Son opcionales: un servidor sin la
  /// migración del regalo no los manda y quedan en null (la app lo calcula).
  final bool? puedePedirCreditos;

  /// Cuándo puede volver a pedir, si ya pidió hoy.
  final DateTime? proximoPedido;
  final int? regaloCreditos;
  final int? regaloSaldoMaximo;

  /// Programar para mañana (migración 20261214120000). [manana] es null en un
  /// servidor que todavía no la tiene: en ese caso no se ofrece mañana y las
  /// dos listas quedan vacías.
  final DateTime? manana;

  /// Horas de mañana sin lugar publicitario libre.
  final List<int> horasLlenasManana;

  /// Horas de mañana en que este local ya tiene un anuncio.
  final List<int> horasDelLocalManana;

  EstadoPublicidad aEstadoPublicidad() => EstadoPublicidad(
    saldo: saldo,
    campanas: campanas,
    movimientos: movimientos,
  );

  /// El mismo estado con las horas que se acaban de ocupar sumadas, las de
  /// hoy o las de mañana según [dia].
  EstadoServidorPublicidad conHoras({
    Iterable<int> llenas = const [],
    Iterable<int> delLocal = const [],
    DiaCampana dia = DiaCampana.hoy,
  }) {
    final esHoy = dia == DiaCampana.hoy;
    List<int> sumar(List<int> actuales, Iterable<int> nuevas) =>
        {...actuales, ...nuevas}.toList()..sort();
    return EstadoServidorPublicidad(
      ahora: ahora,
      hoy: hoy,
      saldo: saldo,
      horasLlenas: esHoy ? sumar(horasLlenas, llenas) : horasLlenas,
      horasDelLocal: esHoy ? sumar(horasDelLocal, delLocal) : horasDelLocal,
      inventario: inventario,
      campanas: campanas,
      movimientos: movimientos,
      puedePedirCreditos: puedePedirCreditos,
      proximoPedido: proximoPedido,
      regaloCreditos: regaloCreditos,
      regaloSaldoMaximo: regaloSaldoMaximo,
      manana: manana,
      horasLlenasManana: esHoy
          ? horasLlenasManana
          : sumar(horasLlenasManana, llenas),
      horasDelLocalManana: esHoy
          ? horasDelLocalManana
          : sumar(horasDelLocalManana, delLocal),
    );
  }
}

/// Lo que devuelve `publicidad_pedir_creditos`.
@immutable
class ResultadoRegalo {
  const ResultadoRegalo({
    required this.regalo,
    required this.saldo,
    required this.repetida,
    this.proximoEn,
  });

  /// Los créditos regalados.
  final int regalo;

  /// El saldo que quedó.
  final int saldo;

  /// La misma clave ya había recibido este regalo: no se regaló de nuevo.
  final bool repetida;

  /// Cuándo puede volver a pedir.
  final DateTime? proximoEn;
}

/// Las reglas del regalo cuando el servidor no las dice: 15 créditos, una vez
/// al día por local, solo con menos de 30.
abstract final class ReglasRegalo {
  static const creditos = 15;
  static const saldoMaximo = 30;
}
