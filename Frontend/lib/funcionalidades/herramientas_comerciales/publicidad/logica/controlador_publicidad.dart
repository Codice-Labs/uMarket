import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../comun/avisos_comerciales.dart';
import '../datos/fuente_publicidad.dart';
import '../datos/repositorio_publicidad.dart';
import '../modelos/catalogo_publicidad.dart';
import '../modelos/modelos_publicidad.dart';
import 'errores_publicidad.dart';

/// El estado de Publicidad: saldo, campañas y movimientos, en memoria.
///
/// Los avisos (por empezar, empezó, resultados) salen por las
/// notificaciones generales y llevan una sola clave por campaña: cada uno
/// reemplaza al anterior, así nunca se acumulan repetidos.
class ControladorPublicidad extends ChangeNotifier implements FuentePublicidad {
  ControladorPublicidad(
    this.repositorio, {
    this.avisador = const AvisadorNotificaciones(),
    this.abrirCampana,
    Duration? revisarCada,
  }) {
    if (revisarCada != null) {
      _revision = Timer.periodic(revisarCada, (_) => revisarEstados());
    }
  }

  @override
  final RepositorioPublicidad repositorio;
  final AvisadorComercial avisador;

  /// Abre el detalle de una campaña desde un aviso.
  final void Function(BuildContext context, String id)? abrirCampana;

  @override
  bool cargando = true;
  @override
  Object? error;
  @override
  int saldo = 0;

  /// Se conservan aunque hoy no tengan pantalla propia.
  @override
  List<MovimientoCredito> movimientos = [];
  List<Campana> _campanas = [];
  Timer? _revision;
  var _desechado = false;
  var _siguienteId = 100;
  Future<void>? _carga;

  /// Lo último que se avisó de cada campaña, para no repetirlo.
  final _avisado = <String, String>{};

  /// Carga una sola vez aunque varias pantallas lo pidan.
  @override
  Future<void> asegurarCarga() => _carga ??= cargar();

  @override
  Future<void> cargar() async {
    cargando = true;
    _avisar();
    try {
      final estado = await repositorio.cargar();
      saldo = estado.saldo;
      _campanas = estado.campanas;
      movimientos = estado.movimientos;
      error = null;
      // Lo que ya estaba en curso al abrir no se avisa de nuevo.
      final ahora = repositorio.ahora();
      for (final c in _campanas) {
        _avisado[c.id] = _momento(c, ahora);
      }
    } catch (e) {
      error = e;
    }
    cargando = false;
    _avisar();
  }

  // ------------------------------------------------------------ Lecturas

  /// Pendientes y activas, juntas: primero lo que circula, después por la
  /// próxima hora.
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

  /// Para Mis finanzas, donde se ven los resultados.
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

  // ------------------------------------------------------------ Acciones

  @override
  bool get recargaEnApp => true;

  /// En la simulación cada acción termina al instante: no hay nada en curso.
  @override
  bool accionEnCurso(String clave) => false;

  /// Recarga de mentira: suma los créditos sin cobrar nada.
  @override
  void recargarSimulado(PaqueteCreditos paquete) {
    saldo += paquete.total;
    movimientos = [
      MovimientoCredito(
        concepto: 'Recarga de ${paquete.creditos} créditos (simulada)',
        cantidad: paquete.total,
        fecha: repositorio.ahora(),
      ),
      ...movimientos,
    ];
    _avisar();
  }

  // ------------------------------------------------ Regalo de MacIAs
  //
  // La simulación se porta igual que el servidor: 15 créditos, una vez al día
  // y solo con menos de 30.

  /// El día (sin hora) en que ya pidió el regalo.
  DateTime? _pidioEl;

  @override
  int get regaloCreditos => ReglasRegalo.creditos;

  @override
  int get regaloSaldoMaximo => ReglasRegalo.saldoMaximo;

  @override
  DateTime? get proximoPedido {
    final dia = _pidioEl;
    if (dia == null) return null;
    final medianoche = DateTime(dia.year, dia.month, dia.day + 1);
    return repositorio.ahora().isBefore(medianoche) ? medianoche : null;
  }

  @override
  bool get puedePedirCreditos =>
      proximoPedido == null && saldo < regaloSaldoMaximo;

  @override
  ResultadoRegalo pedirCreditos() {
    final proximo = proximoPedido;
    if (proximo != null) {
      throw FalloPublicidad(
        ErrorPublicidad(ProblemaPublicidad.yaPedidoHoy, fecha: proximo),
      );
    }
    if (saldo >= regaloSaldoMaximo) {
      throw const FalloPublicidad(
        ErrorPublicidad(ProblemaPublicidad.saldoSuficiente),
      );
    }
    final t = repositorio.ahora();
    saldo += regaloCreditos;
    _pidioEl = DateTime(t.year, t.month, t.day);
    movimientos = [
      MovimientoCredito(
        tipo: 'regalo',
        concepto: 'Regalo de MacIAs',
        cantidad: regaloCreditos,
        fecha: t,
      ),
      ...movimientos,
    ];
    _avisar();
    return ResultadoRegalo(
      regalo: regaloCreditos,
      saldo: saldo,
      repetida: false,
      proximoEn: DateTime(t.year, t.month, t.day + 1),
    );
  }

  @override
  int costoDe(int horas) => TarifasPublicidad.costo(horas);

  /// Las horas que se pueden contratar en el día del borrador para ese
  /// destino. Mañana vale todo el horario, salvo lo que este local ya
  /// contrató para mañana.
  @override
  List<int> horasLibres(BorradorCampana b) {
    final libres = repositorio.horasLibresEn(
      b.dia,
      producto: b.destino.producto,
    );
    if (b.dia == DiaCampana.hoy) return libres;
    final t = repositorio.ahora();
    final propias = {
      for (final c in _campanas)
        if (c.diasDesde(t) == 1) ...c.franjas,
    };
    return [
      for (final h in libres)
        if (!propias.contains(h)) h,
    ];
  }

  /// La simulación siempre deja programar para mañana.
  @override
  bool get permiteManana => true;

  @override
  DateTime get manana => repositorio.manana();

  /// Smart Timing: elige las horas del borrador. Si hoy no alcanzan, baja
  /// las horas a las que sí se pueden entregar: nunca se cobra de más.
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

  /// Programa la campaña del borrador. Devuelve null si falta algo, si
  /// alguna hora ya no está libre o si no alcanza el saldo.
  @override
  Campana? programar(BorradorCampana b, {required String nombre}) {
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
        horas.length != b.horas ||
        !horas.every(libres.contains) ||
        costo > saldo) {
      return null;
    }
    final t = repositorio.ahora();
    final campana = Campana(
      id: 'n${_siguienteId++}',
      nombre: nombre,
      contenido: contenido,
      anunciado: b.anunciado.trim(),
      clasificacion: clasificacion,
      destino: b.destino,
      dia: b.dia == DiaCampana.manana
          ? repositorio.manana()
          : DateTime(t.year, t.month, t.day),
      franjas: horas,
      costo: costo,
    );
    saldo -= costo;
    _campanas = [campana, ..._campanas];
    movimientos = [
      MovimientoCredito(
        concepto: 'Campaña «$nombre»',
        cantidad: -costo,
        fecha: t,
      ),
      ...movimientos,
    ];
    _avisado[campana.id] = _momento(campana, t);
    _avisarCampana(
      campana,
      tipo: 'anuncio_proximo',
      titulo: 'Anuncio programado',
      cuerpo:
          '«$nombre» empieza '
          '${b.dia == DiaCampana.manana ? 'mañana' : 'hoy'} a las '
          '${_hora(horas.first)}.',
    );
    _avisar();
    return campana;
  }

  @override
  void pausar(String id) => _cambiarPausa(id, true);
  @override
  void reanudar(String id) => _cambiarPausa(id, false);

  void _cambiarPausa(String id, bool pausada) {
    final actual = campana(id);
    if (actual == null || actual.pausada == pausada) return;
    _campanas = [
      for (final c in _campanas) c.id == id ? c.conPausa(pausada) : c,
    ];
    _avisar();
  }

  /// Revisa si alguna campaña empezó, está por empezar o terminó, y avisa
  /// una vez por cada cambio. Barato: solo compara horas en memoria.
  void revisarEstados([DateTime? ahora]) {
    final t = ahora ?? repositorio.ahora();
    for (final c in _campanas) {
      final momento = _momento(c, t);
      if (_avisado[c.id] == momento) continue;
      _avisado[c.id] = momento;
      final nombre = c.nombre;
      switch (momento.split(':').first) {
        case 'pronto':
          _avisarCampana(
            c,
            tipo: 'anuncio_proximo',
            titulo: 'Tu anuncio empieza pronto',
            cuerpo: '«$nombre» circula a las ${_hora(c.proximaFranja(t)!)}.',
          );
        case 'circula':
          _avisarCampana(
            c,
            tipo: 'anuncio_inicio',
            titulo: 'Tu anuncio está circulando',
            cuerpo:
                '«$nombre» se muestra hasta las '
                '${_hora(c.franjaActual(t)! + 1)}.',
          );
        case 'fin':
          _avisarCampana(
            c,
            tipo: 'anuncio_resultados',
            titulo: 'Resultados de tu anuncio',
            cuerpo: '«$nombre» terminó. Mira cómo le fue en Mis finanzas.',
          );
      }
    }
    _avisar();
  }

  /// En qué punto está una campaña, en una palabra y su hora.
  static String _momento(Campana c, DateTime t) {
    switch (c.estadoEn(t)) {
      case EstadoCampana.finalizada:
        return 'fin';
      case EstadoCampana.circulando:
        return 'circula:${c.franjaActual(t)}';
      case EstadoCampana.pausada:
        return 'pausa';
      case EstadoCampana.esperando:
        final proxima = c.proximaFranja(t);
        if (proxima != null &&
            c.inicioDe(proxima).difference(t) <= const Duration(minutes: 15)) {
          return 'pronto:$proxima';
        }
        return 'espera';
    }
  }

  void _avisarCampana(
    Campana c, {
    required String tipo,
    required String titulo,
    required String cuerpo,
  }) => avisador.avisar(
    clave: 'anuncio:${c.id}',
    tipo: tipo,
    titulo: titulo,
    cuerpo: cuerpo,
    abrir: (context) => abrirCampana?.call(context, c.id),
  );

  static String _hora(int h) => '${h.toString().padLeft(2, '0')}:00';

  void _avisar() {
    if (!_desechado) notifyListeners();
  }

  @override
  void dispose() {
    _desechado = true;
    _revision?.cancel();
    super.dispose();
  }
}
