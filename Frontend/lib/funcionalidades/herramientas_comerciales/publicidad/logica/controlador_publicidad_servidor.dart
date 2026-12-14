import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../notificaciones/modelos/notificacion.dart';
import '../../partners/logica/acciones_unicas.dart';
import '../datos/fuente_publicidad.dart';
import '../datos/medios_publicidad.dart';
import '../datos/repositorio_publicidad_supabase.dart';
import '../modelos/catalogo_publicidad.dart';
import '../modelos/modelos_publicidad.dart';
import 'clave_publicidad.dart';
import 'errores_publicidad.dart';
import 'recarga_por_anuncios.dart';

/// Publicidad contra el servidor: lo que las pantallas leen vive aquí, en
/// memoria, y se llena pidiéndolo ([asegurarCarga], [cargar]).
///
/// El servidor tiene siempre la última palabra: esta clase no decide si una
/// hora está libre ni cuánto cuesta, solo guarda lo que el servidor devolvió
/// y prepara la siguiente pantalla cuando él rechaza algo. No hay avisador
/// local ni revisión de estados: los avisos (al programar, 15 minutos antes,
/// al empezar y al terminar) los manda el servidor y llegan por las
/// notificaciones de siempre.
///
/// Hay una instancia que se reutiliza entre cuentas: [limpiar] la vacía al
/// salir, y lo que estaba en camino de la cuenta anterior se descarta.
class ControladorPublicidadServidor extends ChangeNotifier
    implements FuentePublicidad {
  ControladorPublicidadServidor({
    required this.repositorio,
    DateTime Function()? reloj,
    this.tope = const Duration(seconds: 20),
    this.vigencia = const Duration(seconds: 60),
    Future<String?> Function()? resolverLocal,
    String Function()? generarClave,
    Listenable? avisos,
    Iterable<Notificacion> Function()? leerAvisos,
  }) : _reloj = reloj ?? DateTime.now,
       _resolverLocal = resolverLocal ?? repositorio.localDelDueno,
       _generarClave = generarClave ?? uuidV4 {
    // Un aviso nuevo de un anuncio es que algo cambió en el servidor.
    if (avisos != null && leerAvisos != null) {
      _recargaPorAnuncios = RecargaPorAnuncios(
        avisos: avisos,
        leer: leerAvisos,
        alLlegar: () => unawaited(refrescarEnSilencio()),
      );
    }
  }

  @override
  final RepositorioPublicidadSupabase repositorio;

  /// Lo máximo que se espera al servidor al cargar.
  final Duration tope;

  /// Cuánto valen los datos antes de que [asegurarCarga] los vuelva a pedir.
  final Duration vigencia;

  final DateTime Function() _reloj;
  final Future<String?> Function() _resolverLocal;
  final String Function() _generarClave;

  final _acciones = AccionesUnicas();
  RecargaPorAnuncios? _recargaPorAnuncios;

  // ---------------------------------------------------------------- Caché
  var _saldo = 0;
  var _movimientos = <MovimientoCredito>[];
  var _campanas = <Campana>[];
  String? _localId;
  var _hayDatos = false;
  DateTime? _ultimaCarga;

  // ---------------------------------------------------------------- Regalo
  bool? _puedePedirServidor;
  DateTime? _proximoPedido;
  int? _regaloCreditos;
  int? _regaloSaldoMaximo;

  /// La clave del intento de pedir créditos que sigue en duda (sin red): el
  /// reintento la reusa para que no se regale dos veces.
  String? _clavePedido;

  // ---------------------------------------------------------------- Carga
  var _cargando = false;
  FalloPublicidad? _error;
  var _generacion = 0;
  var _desechado = false;

  // ---------------------------------------------------------------- Foto
  /// La foto que ya se subió para el intento en curso, para no subirla de
  /// nuevo en un reintento. [contenido] es lo que la persona eligió.
  ({ContenidoAnuncio contenido, String ruta})? _medioSubido;

  /// Si el último intento de programar terminó en un rechazo del servidor
  /// (seguro que no se programó) y no en una duda por la red.
  var _ultimoFueRechazo = false;

  /// Lo que hay que decirle a la persona tras programar, si no es lo normal.
  /// "Ya estaba programada; no se cobró de nuevo." cuando la respuesta vino
  /// repetida; null en una programación nueva.
  String? avisoDeProgramar;

  // ================================================================ Estado

  /// El local que se está viendo (null mientras no se sabe).
  String? get localId => _localId;

  @override
  bool get cargando => _cargando;

  @override
  Object? get error => _error;

  @override
  int get saldo => _saldo;

  @override
  List<MovimientoCredito> get movimientos => List.unmodifiable(_movimientos);

  @override
  bool get recargaEnApp => false;

  /// Con servidor no se recarga desde la app: los créditos los acredita un
  /// administrador.
  @override
  void recargarSimulado(PaqueteCreditos p) {}

  @override
  bool accionEnCurso(String clave) => _acciones.enCurso(clave);

  // ================================================================ Regalo

  @override
  int get regaloCreditos => _regaloCreditos ?? ReglasRegalo.creditos;

  @override
  int get regaloSaldoMaximo => _regaloSaldoMaximo ?? ReglasRegalo.saldoMaximo;

  @override
  DateTime? get proximoPedido {
    final proximo = _proximoPedido;
    if (proximo == null || !repositorio.ahora().isBefore(proximo)) return null;
    return proximo;
  }

  /// El servidor dice si se puede (`puede_pedir_creditos`); si no lo dice,
  /// se calcula con las mismas reglas: no pidió hoy y tiene menos del tope.
  @override
  bool get puedePedirCreditos {
    if (regaloCreditos <= 0 || _localId == null) return false;
    if (proximoPedido != null) return false;
    // Ya pasó la medianoche de su pedido: el dato del servidor es de ayer.
    final delServidor = _proximoPedido == null ? _puedePedirServidor : null;
    return delServidor ?? _saldo < regaloSaldoMaximo;
  }

  /// Pide el regalo de MacIAs. Un doble toque comparte la llamada; si queda
  /// en duda por la red, el reintento usa la misma clave (no se regala dos
  /// veces). Lanza [FalloPublicidad] con el motivo.
  @override
  Future<ResultadoRegalo> pedirCreditos() {
    final local = _localId;
    if (local == null) {
      return Future.error(
        const FalloPublicidad(ErrorPublicidad(ProblemaPublicidad.localAjeno)),
      );
    }
    final clave = _clavePedido ??= _generarClave();
    return _acciones.unaVez('pedir:$clave', () => _pedirCreditos(local, clave));
  }

  Future<ResultadoRegalo> _pedirCreditos(String local, String clave) async {
    final generacion = _generacion;
    final ResultadoRegalo r;
    try {
      r = await repositorio.pedirCreditos(localId: local, clave: clave);
    } catch (error) {
      var e = traducirErrorPublicidad(error);
      // Una respuesta del servidor cierra el intento; una duda de red no.
      if (e.esDeNegocio && generacion == _generacion) _clavePedido = null;
      if (e.problema == ProblemaPublicidad.yaPedidoHoy && e.fecha != null) {
        _proximoPedido = e.fecha;
        _puedePedirServidor = false;
      }
      if (e.problema.refrescarEstado) await refrescarEnSilencio();
      if (e.esDeConexion) {
        e = e.conDetalle(
          'No se pudo confirmar. Vuelve a tocar Pedir créditos: no se '
          'regala dos veces.',
        );
      }
      _avisar();
      throw FalloPublicidad(e);
    }
    if (generacion != _generacion || _desechado) return r;
    _clavePedido = null;
    _saldo = r.saldo;
    // Hoy ya no se puede pedir más: vuelve a poder mañana a medianoche.
    _proximoPedido = r.proximoEn ?? _medianocheDeHoy();
    _puedePedirServidor = false;
    if (!r.repetida) {
      _movimientos = [
        MovimientoCredito(
          tipo: 'regalo',
          concepto: 'Regalo de MacIAs',
          cantidad: r.regalo,
          fecha: repositorio.ahora(),
        ),
        ..._movimientos,
      ];
    }
    _ultimaCarga = _reloj();
    _avisar();
    unawaited(refrescarEnSilencio());
    return r;
  }

  /// La próxima medianoche de Bolivia, si el servidor no la dijo.
  DateTime _medianocheDeHoy() {
    final t = repositorio.ahora();
    return DateTime(t.year, t.month, t.day + 1);
  }

  void _avisar() {
    if (!_desechado) notifyListeners();
  }

  // ================================================================ Carga

  /// Cambia el local. Si es otro, vacía lo del anterior y vuelve a pedir.
  void usarLocal(String localId) {
    if (_localId == localId) return;
    _vaciarDatos();
    _localId = localId;
    repositorio.usarLocal(localId);
    _avisar();
    unawaited(cargar());
  }

  @override
  Future<void> asegurarCarga() {
    final ultima = _ultimaCarga;
    final vigente =
        _hayDatos &&
        _error == null &&
        ultima != null &&
        _reloj().difference(ultima) <= vigencia;
    return vigente ? Future.value() : cargar();
  }

  /// Pide el catálogo (la primera vez) y el estado del local. El esqueleto
  /// ([cargando]) solo se muestra mientras no hay datos; una recarga con
  /// datos no lo muestra. Un fallo queda en [error] en vez de lanzarse.
  @override
  Future<void> cargar() => _acciones.unaVez('cargar', () async {
    final generacion = _generacion;
    if (!_hayDatos) {
      _cargando = true;
      _avisar();
    }
    try {
      await _pedir().timeout(tope);
      if (generacion != _generacion || _desechado) return;
      _error = null;
    } catch (e) {
      if (generacion != _generacion || _desechado) return;
      _error = FalloPublicidad(traducirErrorPublicidad(e));
    } finally {
      if (generacion == _generacion) {
        _cargando = false;
        _avisar();
      }
    }
  });

  /// Pide lo que falta y lo guarda. Lanza si algo falla.
  Future<void> _pedir() async {
    final generacion = _generacion;
    final local = _localId ??= await _resolverLocal();
    if (generacion != _generacion) return;
    if (local == null) {
      throw const FalloPublicidad(
        ErrorPublicidad(ProblemaPublicidad.localAjeno),
      );
    }
    repositorio.usarLocal(local);
    final estado = await (
      repositorio.catalogo == null
          ? repositorio.cargarCatalogo()
          : Future<void>.value(),
      repositorio.cargarEstado(local),
    ).wait.then((r) => r.$2);
    if (generacion != _generacion || _desechado) return;
    _guardar(estado);
  }

  void _guardar(EstadoServidorPublicidad estado) {
    _saldo = estado.saldo;
    _campanas = estado.campanas;
    _movimientos = estado.movimientos;
    // Lo del regalo es opcional: sin él (servidor sin la migración) se queda
    // lo que ya se sabía y el resto se calcula con las reglas de siempre.
    if (estado.puedePedirCreditos != null) {
      _puedePedirServidor = estado.puedePedirCreditos;
      _proximoPedido = estado.proximoPedido;
    }
    _regaloCreditos = estado.regaloCreditos ?? _regaloCreditos;
    _regaloSaldoMaximo = estado.regaloSaldoMaximo ?? _regaloSaldoMaximo;
    _hayDatos = true;
    _ultimaCarga = _reloj();
  }

  /// Vuelve a leer el estado sin esqueleto y sin avisar de errores (después
  /// de una acción, al llegar un aviso o al volver a primer plano). No hace
  /// nada si todavía no se cargó nada.
  Future<void> refrescarEnSilencio() => _acciones.unaVez('refrescar', () async {
    final local = _localId;
    if (local == null || !_hayDatos) return;
    final generacion = _generacion;
    try {
      final estado = await repositorio.cargarEstado(local).timeout(tope);
      if (generacion != _generacion || _desechado) return;
      _guardar(estado);
      _error = null;
      _avisar();
    } catch (_) {
      // Es un refresco: lo que ya se ve sigue valiendo.
    }
  });

  /// Vacía todo (al cambiar de cuenta). La instancia sigue siendo la misma;
  /// lo que estaba en camino de la cuenta anterior se descarta al llegar.
  void limpiar() {
    _generacion++;
    _vaciarDatos();
    _localId = null;
    repositorio.limpiar();
    _recargaPorAnuncios?.limpiar();
    _avisar();
  }

  void _vaciarDatos() {
    _generacion++;
    // Lo que estaba en camino se descarta al llegar; la clave queda libre
    // para que la carga nueva no se confunda con la vieja.
    _acciones.limpiar();
    _saldo = 0;
    _movimientos = [];
    _campanas = [];
    _puedePedirServidor = null;
    _proximoPedido = null;
    _regaloCreditos = null;
    _regaloSaldoMaximo = null;
    _clavePedido = null;
    _hayDatos = false;
    _ultimaCarga = null;
    _cargando = false;
    _error = null;
    _medioSubido = null;
    _ultimoFueRechazo = false;
    avisoDeProgramar = null;
  }

  // ================================================================ Lecturas

  @override
  List<Campana> misAnuncios([DateTime? ahora]) {
    final t = ahora ?? repositorio.ahora();
    int orden(Campana c) => switch (c.estadoEn(t)) {
      EstadoCampana.circulando => 0,
      EstadoCampana.esperando => 1,
      EstadoCampana.pausada => 2,
      EstadoCampana.finalizada => 3,
    };
    // La próxima hora cuenta con su día: una de mañana va después de las de hoy.
    DateTime proxima(Campana c) {
      final h = c.proximaFranja(t);
      return h == null ? DateTime(9999) : c.inicioDe(h);
    }

    return [
      for (final c in _campanas)
        if (c.estadoEn(t) != EstadoCampana.finalizada) c,
    ]..sort((a, b) {
      final porEstado = orden(a).compareTo(orden(b));
      if (porEstado != 0) return porEstado;
      return proxima(a).compareTo(proxima(b));
    });
  }

  @override
  List<Campana> get finalizadas {
    final t = repositorio.ahora();
    return [
      for (final c in _campanas)
        if (c.estadoEn(t) == EstadoCampana.finalizada) c,
    ];
  }

  @override
  Campana? campana(String id) {
    for (final c in _campanas) {
      if (c.id == id) return c;
    }
    return null;
  }

  @override
  int costoDe(int horas) => repositorio.costoDe(horas);

  @override
  List<int> horasLibres(BorradorCampana b) =>
      repositorio.horasLibresEn(b.dia, producto: b.destino.producto);

  @override
  bool get permiteManana => repositorio.mananaDisponible;

  @override
  DateTime get manana => repositorio.manana();

  @override
  void asignarHoras(BorradorCampana b) {
    final libres = horasLibres(b);
    if (b.horas > libres.length) b.horas = libres.length;
    b.franjas = b.clasificacion == null
        ? const []
        : repositorio.mejoresHoras(
            clasificacion: b.clasificacion!,
            libres: libres,
            cantidad: b.horas,
          );
    if (b.franjas.length < b.horas) b.horas = b.franjas.length;
  }

  // ================================================================ Programar

  /// Programa la campaña del borrador.
  ///
  /// Orden: validaciones locales -> clave del intento (la misma en todos los
  /// reintentos) -> una sola vez por clave (el doble toque comparte la
  /// llamada) -> sube la foto si todavía no está subida -> la función del
  /// servidor -> aplica la campaña, el saldo y las horas -> refresca en
  /// silencio.
  ///
  /// Lanza [FalloPublicidad] con el motivo si algo no cabe o falla. Un
  /// rechazo del servidor deja el borrador listo para el siguiente intento:
  /// con las horas reasignadas si hacía falta, y con la misma clave.
  @override
  Future<Campana?> programar(
    BorradorCampana b, {
    required String nombre,
  }) async {
    final contenido = b.contenido;
    final clasificacion = b.clasificacion;
    final costo = costoDe(b.horas);
    final libres = horasLibres(b).toSet();
    final horas = [for (final f in b.franjas) f.hora]..sort();
    if (contenido == null ||
        clasificacion == null ||
        b.anunciado.trim().isEmpty ||
        !b.destino.completo ||
        horas.isEmpty ||
        horas.length != b.horas) {
      throw const FalloPublicidad(
        ErrorPublicidad(ProblemaPublicidad.errorDeLaApp),
      );
    }
    if (b.dia == DiaCampana.manana && !permiteManana) {
      // El servidor todavía no sabe programar para mañana.
      throw const FalloPublicidad(
        ErrorPublicidad(ProblemaPublicidad.noDisponibleAhora),
      );
    }
    if (!horas.every(libres.contains)) {
      asignarHoras(b);
      throw const FalloPublicidad(
        ErrorPublicidad(
          ProblemaPublicidad.horaLlena,
          detalle: 'Una de las horas ya no está libre. Te propusimos otra.',
        ),
      );
    }
    if (costo > _saldo) {
      throw FalloPublicidad(
        ErrorPublicidad(
          ProblemaPublicidad.saldoInsuficiente,
          detalle: 'Te faltan ${costo - _saldo} créditos.',
        ),
      );
    }
    final clave = b.clave ??= _generarClave();
    return _acciones.unaVez(
      'programar:$clave',
      () => _programar(
        b,
        nombre: nombre,
        clave: clave,
        contenido: contenido,
        clasificacion: clasificacion,
        horas: horas,
        costo: costo,
      ),
    );
  }

  Future<Campana?> _programar(
    BorradorCampana b, {
    required String nombre,
    required String clave,
    required ContenidoAnuncio contenido,
    required Clasificacion clasificacion,
    required List<int> horas,
    required int costo,
  }) async {
    final generacion = _generacion;
    final local = _localId;
    if (local == null) {
      throw const FalloPublicidad(
        ErrorPublicidad(ProblemaPublicidad.localAjeno),
      );
    }
    avisoDeProgramar = null;

    // 1) La foto. Si falla aquí no se programó nada ni se cobró nada.
    final String ruta;
    try {
      ruta = await _asegurarMedio(contenido);
    } catch (e) {
      throw FalloPublicidad(traducirErrorPublicidad(e));
    }

    // 2) El servidor.
    final ResultadoProgramar r;
    try {
      r = await repositorio.programar(
        localId: local,
        nombre: _recortar(nombre, 60),
        medioPath: ruta,
        medioNombre: MediosPublicidad.nombreParaServidor(
          contenido.nombreArchivo,
        ),
        anunciado: _recortar(b.anunciado, 80),
        clasificacion: clasificacion,
        destino: b.destino,
        horas: horas,
        costoEsperado: costo,
        clave: clave,
        dia: b.dia,
      );
    } catch (e) {
      throw await _alRechazar(e, b, costo: costo);
    }

    // 3) Salió bien.
    _ultimoFueRechazo = false;
    _medioSubido = null;
    if (generacion != _generacion || _desechado) return r.campana;
    _aplicarProgramada(r, nombre: nombre, dia: b.dia);
    unawaited(refrescarEnSilencio());
    return r.campana;
  }

  void _aplicarProgramada(
    ResultadoProgramar r, {
    required String nombre,
    required DiaCampana dia,
  }) {
    _saldo = r.saldo;
    final c = r.campana;
    final ya = _campanas.any((x) => x.id == c.id);
    _campanas = ya
        ? [for (final x in _campanas) x.id == c.id ? c : x]
        : [c, ..._campanas];
    repositorio.agregarHorasDelLocal(c.franjas, dia: dia);
    if (r.repetida) {
      avisoDeProgramar = 'Ya estaba programada; no se cobró de nuevo.';
    } else {
      _movimientos = [
        MovimientoCredito(
          tipo: 'campana',
          concepto: 'Campaña «${c.nombre}»',
          cantidad: -c.costo,
          fecha: repositorio.ahora(),
        ),
        ..._movimientos,
      ];
    }
    _ultimaCarga = _reloj();
    _avisar();
  }

  /// Prepara lo que haga falta tras un rechazo y devuelve el fallo que se
  /// le muestra a la persona. Nada de esto reintenta la llamada: hay
  /// créditos de por medio, y el reintento lo decide la persona (con la
  /// misma clave).
  Future<FalloPublicidad> _alRechazar(
    Object error,
    BorradorCampana b, {
    required int costo,
  }) async {
    var e = traducirErrorPublicidad(error);
    _ultimoFueRechazo = e.esDeNegocio;
    final p = e.problema;

    if (p.recargarCatalogo) {
      try {
        await repositorio.cargarCatalogo().timeout(tope);
      } catch (_) {
        // Sin catálogo nuevo queda el anterior.
      }
    }
    // Si el servidor dice qué hora se llenó, se anota antes de refrescar: así
    // no se vuelve a proponer aunque el refresco falle por la red.
    if (p == ProblemaPublicidad.horaLlena && e.hora != null) {
      repositorio.agregarHorasLlenas([e.hora!], dia: b.dia);
    }
    if (p.refrescarEstado) await refrescarEnSilencio();
    if (p.resubirMedio) _medioSubido = null;
    if (p.reasignarHoras) asignarHoras(b);

    if (p == ProblemaPublicidad.saldoInsuficiente) {
      final falta = costo - _saldo;
      if (falta > 0) e = e.conDetalle('Te faltan $falta créditos.');
    } else if (p == ProblemaPublicidad.costoCambio) {
      e = e.conDetalle(
        'El precio cambió: ahora son ${costoDe(b.horas)} créditos.',
      );
    } else if (e.esDeConexion) {
      e = e.conDetalle(
        'No se pudo confirmar. Vuelve a tocar Programar: no se cobra dos '
        'veces.',
      );
    }
    _avisar();
    return FalloPublicidad(e);
  }

  /// La ruta de la foto en el servidor: la que ya se subió para este mismo
  /// contenido, o una nueva. Si se cambió la foto, intenta borrar la
  /// anterior, pero solo cuando se sabe que no quedó en ninguna campaña.
  Future<String> _asegurarMedio(ContenidoAnuncio contenido) async {
    final ya = contenido.ruta;
    if (ya != null && contenido.bytes == null) return ya;
    final subido = _medioSubido;
    if (subido != null) {
      if (_mismoContenido(subido.contenido, contenido)) return subido.ruta;
      if (_ultimoFueRechazo) {
        unawaited(repositorio.medios.borrar(subido.ruta));
      }
      _medioSubido = null;
    }
    final bytes = contenido.bytes;
    if (bytes == null) {
      throw const FalloPublicidad(
        ErrorPublicidad(ProblemaPublicidad.soloFotos),
      );
    }
    final ruta = await repositorio.medios.subir(bytes);
    _medioSubido = (contenido: contenido, ruta: ruta);
    return ruta;
  }

  static bool _mismoContenido(ContenidoAnuncio a, ContenidoAnuncio b) =>
      identical(a, b) || (a.bytes != null && identical(a.bytes, b.bytes));

  /// Al cerrar el flujo sin programar: borra la foto que se subió, pero solo
  /// si el último intento fue un rechazo del servidor. Si quedó en duda por
  /// la red, la campaña pudo haberse programado y la foto es suya.
  Future<void> descartarMedioSubido() async {
    final subido = _medioSubido;
    if (subido == null) return;
    if (!_ultimoFueRechazo) return;
    _medioSubido = null;
    await repositorio.medios.borrar(subido.ruta);
  }

  /// Corta a [max] letras sin dejar espacios al final. El servidor rechaza
  /// lo que pase del límite, y el nombre por defecto puede pasarse.
  static String _recortar(String texto, int max) {
    final t = texto.trim();
    return t.length <= max ? t : t.substring(0, max).trimRight();
  }

  // ================================================================ Pausar

  @override
  Future<void> pausar(String id) => _cambiarPausa(id, true);

  @override
  Future<void> reanudar(String id) => _cambiarPausa(id, false);

  Future<void> _cambiarPausa(String id, bool pausada) {
    final actual = campana(id);
    if (actual == null || actual.pausada == pausada) return Future.value();
    return _acciones.unaVez('pausa:$id', () async {
      final generacion = _generacion;
      try {
        final c = await repositorio.pausar(id, pausada);
        if (generacion != _generacion || _desechado) return;
        _campanas = [for (final x in _campanas) x.id == id ? c : x];
        _avisar();
      } catch (error) {
        final e = traducirErrorPublicidad(error);
        if (e.problema.refrescarEstado) await refrescarEnSilencio();
        throw FalloPublicidad(e);
      }
    });
  }

  @override
  void dispose() {
    _desechado = true;
    _recargaPorAnuncios?.dispose();
    super.dispose();
  }
}
