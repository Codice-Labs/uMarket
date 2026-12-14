import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show DateUtils;

import '../../../notificaciones/modelos/notificacion.dart';
import '../../../pedidos/pantalla/pantalla_chat_pedido.dart' show FuenteChat;
import '../datos/fotos_partners.dart';
import '../datos/fuente_partners.dart';
import '../datos/repositorio_partners.dart';
import '../modelos/modelos_partners.dart';
import '../modelos/modelos_servidor_partners.dart';
import '../modelos/problema_partners.dart';
import 'acciones_unicas.dart';
import 'chat_partners_servidor.dart';
import 'controlador_jornada.dart';
import 'controlador_jornada_servidor.dart';
import 'errores_partners.dart';
import 'fecha_la_paz.dart';
import 'insignias_partners.dart';
import 'recarga_por_avisos.dart';

/// Partners contra el servidor: lo que las pantallas leen vive aquí, en
/// memoria, y se llena pidiéndolo ([cargarEstudiante], [cargarLocal],
/// [recargar]).
///
/// El servidor tiene siempre la última palabra: esta clase no decide si algo
/// cabe ni quién puede qué, solo guarda lo que el servidor devolvió. Si una
/// acción falla, lo guardado no cambia (un CHOCA al aceptar deja la
/// invitación como estaba).
///
/// Hay una instancia que se reutiliza entre cuentas: [limpiar] la vacía al
/// salir, y lo que estaba en camino de la cuenta anterior se descarta.
class ControladorPartners extends ChangeNotifier implements FuentePartners {
  ControladorPartners({
    required this.repositorio,
    required this.fotos,
    DateTime Function()? reloj,
    InsigniasPartners? insignias,
    this.sondeoJornada = const Duration(seconds: 15),
    Listenable? avisos,
    Iterable<Notificacion> Function()? leerAvisos,
  }) : reloj = reloj ?? DateTime.now {
    this.insignias =
        insignias ??
        InsigniasPartners(
          consultar: repositorio.localesConPartner,
          reloj: this.reloj,
        );
    this.insignias.addListener(_alCambiarInsignias);
    // Un aviso nuevo de Partners es que algo cambió en el servidor.
    if (avisos != null && leerAvisos != null) {
      _recargaPorAvisos = RecargaPorAvisos(
        avisos: avisos,
        leer: leerAvisos,
        alLlegar: ({required hayMensaje}) =>
            unawaited(alLlegarAviso(hayMensaje: hayMensaje)),
      );
    }
  }

  final RepositorioPartners repositorio;
  final FotosPartners fotos;
  final DateTime Function() reloj;
  final Duration sondeoJornada;

  @override
  late final InsigniasPartners insignias;

  final _acciones = AccionesUnicas();
  RecargaPorAvisos? _recargaPorAvisos;
  var _bandejaPedida = false;

  // ---------------------------------------------------------------- Caché
  EstadoPartner? _estado;
  final _acuerdosPorLocal = <String, List<Acuerdo>>{};
  final _acuerdosSueltos = <String, Acuerdo>{};
  final _perfiles = <String, PerfilPartner>{};
  var _directorio = <PerfilPartner>[];
  final _jornadas = <String, ControladorJornadaServidor>{};
  var _conversaciones = <ConversacionPartners>[];

  // ---------------------------------------------------------------- Carga
  var _cargando = false;
  FalloPartners? _falloCarga;
  var _estudianteCargado = false;
  LocalContratante? _local;
  var _generacion = 0;
  var _desechado = false;

  // ================================================================ Estado

  @override
  bool get esSimulado => false;

  @override
  String get miId => repositorio.miId ?? '';

  @override
  bool get cargando => _cargando;

  @override
  FalloPartners? get falloCarga => _falloCarga;

  @override
  bool accionEnCurso(String clave) => _acciones.enCurso(clave);

  /// Si el estudiante se dio de baja: el perfil sigue, pero no está activo.
  @override
  bool get deBaja => _estado?.deBaja ?? false;

  /// Las conversaciones de la bandeja, la más reciente primero.
  @override
  List<ConversacionPartners> get conversaciones =>
      List.unmodifiable(_conversaciones);

  /// Cuántos mensajes sin leer hay en total.
  @override
  int get sinLeer => _conversaciones.fold(0, (s, c) => s + c.sinLeer);

  // ---------------------------------------------------------------- Fotos
  final _fotosPorFirmar = <String>{};
  Future<void>? _firmando;

  @override
  String? urlFoto(String ruta) => fotos.urlEnCache(ruta);

  /// Junta lo que se pide en el mismo instante (una tarjeta por foto) y lo
  /// firma en una sola llamada. Avisa solo si llegó alguna URL nueva.
  @override
  Future<void> firmarFotos(Iterable<String> rutas) {
    for (final r in rutas) {
      if (r.isNotEmpty && fotos.urlEnCache(r) == null) _fotosPorFirmar.add(r);
    }
    if (_fotosPorFirmar.isEmpty) return _firmando ?? Future.value();
    return _firmando ??= Future<void>.delayed(Duration.zero, () async {
      final lote = _fotosPorFirmar.toList();
      _fotosPorFirmar.clear();
      final generacion = _generacion;
      try {
        final urls = await fotos.urls(lote);
        if (generacion == _generacion && !_desechado && urls.isNotEmpty) {
          _avisar();
        }
      } finally {
        _firmando = null;
      }
    });
  }

  void _alCambiarInsignias() => _avisar();

  void _avisar() {
    if (!_desechado) notifyListeners();
  }

  // ================================================================ Carga

  @override
  Future<void> cargarEstudiante() => _cargar('estudiante', () async {
    _estudianteCargado = true;
    final estado = await repositorio.miEstado();
    return () => _guardarEstado(estado);
  });

  @override
  Future<void> cargarLocal(LocalContratante local) =>
      _cargar('local:${local.id}', () async {
        _local = local;
        final (acuerdos, directorio) = await (
          repositorio.delLocal(local.id),
          repositorio.directorio(local.id),
        ).wait;
        return () {
          _acuerdosPorLocal[local.id] = acuerdos;
          _directorio = directorio;
          for (final p in directorio) {
            _perfiles[p.id] = p;
          }
        };
      });

  /// Pide lo que ya se había cargado: el estudiante y el último local.
  @override
  Future<void> recargar() async {
    final local = _local;
    await Future.wait([
      if (_estudianteCargado) cargarEstudiante(),
      if (local != null) cargarLocal(local),
    ]);
  }

  /// Corre una carga: marca [cargando] solo si todavía no hay datos, y deja
  /// el fallo en [falloCarga] en vez de lanzarlo. [pedir] devuelve lo que hay
  /// que guardar si la cuenta no cambió mientras tanto.
  Future<void> _cargar(
    String clave,
    Future<void Function()> Function() pedir,
  ) => _acciones.unaVez('cargar:$clave', () async {
    final generacion = _generacion;
    final primera = !_hayDatos;
    if (primera) {
      _cargando = true;
      _avisar();
    }
    try {
      final guardar = await pedir();
      if (generacion != _generacion || _desechado) return;
      guardar();
      _falloCarga = null;
    } catch (error) {
      if (generacion != _generacion || _desechado) return;
      _falloCarga = FalloPartners(traducirErrorPartners(error));
    } finally {
      if (generacion == _generacion) {
        _cargando = false;
        _avisar();
      }
    }
  });

  bool get _hayDatos =>
      _estado != null || _acuerdosPorLocal.isNotEmpty || _directorio.isNotEmpty;

  void _guardarEstado(EstadoPartner estado) {
    _estado = estado;
    if (estado.perfil case final p?) _perfiles[p.id] = p;
  }

  Future<void> _refrescarEstudiante() async {
    final generacion = _generacion;
    try {
      final estado = await repositorio.miEstado();
      if (generacion != _generacion || _desechado) return;
      _guardarEstado(estado);
      _avisar();
    } catch (_) {
      // Es un refresco después de una acción que ya salió bien.
    }
  }

  Future<void> _refrescarLocal(String localId) async {
    final generacion = _generacion;
    try {
      final acuerdos = await repositorio.delLocal(localId);
      if (generacion != _generacion || _desechado) return;
      _acuerdosPorLocal[localId] = acuerdos;
      _avisar();
    } catch (_) {
      // Ídem.
    }
  }

  /// Vuelve a leer sin avisar de errores, lo que haya cargado. Para cuando el
  /// servidor dice "esto ya cambió".
  Future<void> _refrescarTodo() async {
    final local = _local;
    await Future.wait([
      if (_estudianteCargado) _refrescarEstudiante(),
      if (local != null) _refrescarLocal(local.id),
    ]);
  }

  /// Llegó un aviso de Partners: vuelve a leer, sin molestar, lo que ya
  /// estaba cargado (acuerdos del estudiante, del local y, si alguien la
  /// abrió, la bandeja). No carga nada que nadie haya pedido.
  Future<void> alLlegarAviso({bool hayMensaje = false}) async {
    await Future.wait([
      _refrescarTodo(),
      if (hayMensaje && _bandejaPedida) cargarBandeja(),
    ]);
  }

  /// Un Partner suelto, visto por un local (para uno que ya no está en el
  /// directorio). Null si no se pudo.
  Future<PerfilPartner?> cargarPerfil(String localId, String partnerId) async {
    final ya = _perfiles[partnerId];
    if (ya != null) return ya;
    try {
      final perfil = await repositorio.perfil(localId, partnerId);
      _perfiles[perfil.id] = perfil;
      _avisar();
      return perfil;
    } catch (_) {
      return null;
    }
  }

  /// Las conversaciones de la bandeja y cuántos mensajes sin leer hay.
  @override
  Future<void> cargarBandeja() async {
    _bandejaPedida = true;
    final generacion = _generacion;
    try {
      final lista = await repositorio.misConversaciones();
      if (generacion != _generacion || _desechado) return;
      _conversaciones = lista;
      _avisar();
    } catch (error) {
      if (generacion != _generacion || _desechado) return;
      _falloCarga = FalloPartners(traducirErrorPartners(error));
      _avisar();
    }
  }

  /// La bandeja en vivo, para la pantalla de conversaciones: cada cambio
  /// queda en [conversaciones] y avisa.
  @override
  Stream<List<ConversacionPartners>> escucharBandeja() {
    _bandejaPedida = true;
    final generacion = _generacion;
    return repositorio.escucharConversaciones().map((lista) {
      if (generacion == _generacion && !_desechado) {
        _conversaciones = lista;
        _avisar();
      }
      return lista;
    });
  }

  /// Vacía todo (al cambiar de cuenta). La instancia sigue siendo la misma;
  /// lo que estaba en camino de la cuenta anterior se descarta al llegar.
  void limpiar() {
    _generacion++;
    _estado = null;
    _acuerdosPorLocal.clear();
    _acuerdosSueltos.clear();
    _perfiles.clear();
    _directorio = [];
    _conversaciones = [];
    for (final j in _jornadas.values) {
      j.dispose();
    }
    _jornadas.clear();
    _cargando = false;
    _falloCarga = null;
    _estudianteCargado = false;
    _bandejaPedida = false;
    _local = null;
    _acciones.limpiar();
    _recargaPorAvisos?.limpiar();
    insignias.limpiar();
    fotos.limpiar();
    _avisar();
  }

  // ================================================================ Lecturas

  @override
  DateTime get hoy => FechaLaPaz.hoy(reloj());

  @override
  List<PerfilPartner> get directorio => List.unmodifiable(_directorio);

  @override
  PerfilPartner? get miPerfil => _estado?.perfil;

  @override
  bool get estoyInscrito => _estado?.inscrito ?? false;

  @override
  PerfilPartner? perfil(String id) => id == miId ? miPerfil : _perfiles[id];

  @override
  Acuerdo? acuerdo(String id) {
    for (final a in _estado?.acuerdos ?? const <Acuerdo>[]) {
      if (a.id == id) return a;
    }
    for (final lista in _acuerdosPorLocal.values) {
      for (final a in lista) {
        if (a.id == id) return a;
      }
    }
    return _acuerdosSueltos[id];
  }

  @override
  Future<Acuerdo?> cargarAcuerdo(String id) async {
    final ya = acuerdo(id);
    if (ya != null) return ya;
    final generacion = _generacion;
    try {
      final a = await repositorio.acuerdo(id);
      if (generacion != _generacion || _desechado) return null;
      _guardarAcuerdo(a);
      _avisar();
      return a;
    } catch (error) {
      final e = traducirErrorPartners(error);
      if (e.esDeInfraestructura) throw FalloPartners(e);
      // No existe o no es de esta cuenta (un aviso viejo).
      return null;
    }
  }

  @override
  bool vigente(Acuerdo a) => a.vigenteEn(hoy);

  @override
  EstadoAcuerdo estadoVisible(Acuerdo a) =>
      a.estadoVisible ??
      (a.estado == EstadoAcuerdo.aceptada && !vigente(a)
          ? EstadoAcuerdo.finalizada
          : a.estado);

  @override
  List<Acuerdo> delLocal(String localId) =>
      List.unmodifiable(_acuerdosPorLocal[localId] ?? const <Acuerdo>[]);

  @override
  List<Acuerdo> delPartner(String partnerId) {
    if (partnerId == miId) {
      return List.unmodifiable(_estado?.acuerdos ?? const <Acuerdo>[]);
    }
    return [
      for (final lista in _acuerdosPorLocal.values)
        for (final a in lista)
          if (a.partnerId == partnerId) a,
    ];
  }

  @override
  bool tienePartner(String localId) => insignias.tiene(localId);

  @override
  List<Intervalo> libresEn(String partnerId, DateTime fecha) {
    final p = perfil(partnerId);
    if (p == null) return const [];
    final dia = DateUtils.dateOnly(fecha);
    for (final (f, tramos)
        in p.libres ?? const <(DateTime, List<Intervalo>)>[]) {
      if (f == dia) return tramos;
    }
    // Fuera de los siete días que manda el servidor no se sabe qué hay
    // comprometido: queda lo declarado, y el servidor decide al invitar.
    return [...?p.disponibilidad[dia.weekday]];
  }

  @override
  List<(DateTime, List<Intervalo>)> proximaSemana(String partnerId) {
    final p = perfil(partnerId);
    if (p?.libres case final libres?) return libres;
    final h = hoy;
    return [
      for (var i = 0; i < 7; i++)
        (
          DateTime(h.year, h.month, h.day + i),
          libresEn(partnerId, DateTime(h.year, h.month, h.day + i)),
        ),
    ];
  }

  @override
  int horasLibresSemana(String partnerId) =>
      perfil(partnerId)?.horasLibresSemana ??
      proximaSemana(
        partnerId,
      ).fold(0, (s, d) => s + d.$2.fold(0, (t, i) => t + i.horas));

  /// Una revisión previa con lo que se ve: lo declarado por día y lo libre de
  /// los próximos siete días. El servidor revisa todo de nuevo al invitar.
  @override
  ProblemaAcuerdo? revisar(Acuerdo propuesta) {
    final p = perfil(propuesta.partnerId);
    if (p == null) return ProblemaAcuerdo.noEsPartner;
    if (propuesta.dias.isEmpty) return ProblemaAcuerdo.sinDias;
    final fin = propuesta.fin;
    if (fin != null && fin.isBefore(propuesta.inicio)) {
      return ProblemaAcuerdo.fechas;
    }
    // Los días que de verdad caen en el tramo, mirando hasta una semana.
    final tope = DateTime(
      propuesta.inicio.year,
      propuesta.inicio.month,
      propuesta.inicio.day + 6,
    );
    final hasta = fin != null && fin.isBefore(tope) ? fin : tope;
    var hayDia = false;
    for (
      var d = propuesta.inicio;
      !d.isAfter(hasta);
      d = DateTime(d.year, d.month, d.day + 1)
    ) {
      if (!propuesta.dias.contains(d.weekday)) continue;
      hayDia = true;
      final declarado = p.disponibilidad[d.weekday] ?? const <Intervalo>[];
      if (!declarado.any((i) => i.contiene(propuesta.horario))) {
        return ProblemaAcuerdo.fueraDeHorario;
      }
      if (!libresEn(p.id, d).any((i) => i.contiene(propuesta.horario))) {
        return ProblemaAcuerdo.choca;
      }
    }
    return hayDia ? null : ProblemaAcuerdo.diasFueraDeRango;
  }

  @override
  Acuerdo? jornadaDeHoy({String? localId, String? partnerId}) {
    final lista = jornadasDeHoy(localId: localId, partnerId: partnerId);
    return lista.isEmpty ? null : lista.first;
  }

  /// Los acuerdos con jornada hoy: un local puede tener varias, una por
  /// Partner. Van por hora de inicio.
  @override
  List<Acuerdo> jornadasDeHoy({String? localId, String? partnerId}) {
    final candidatos = <String, Acuerdo>{};
    for (final a in _estado?.acuerdos ?? const <Acuerdo>[]) {
      candidatos[a.id] = a;
    }
    for (final lista in _acuerdosPorLocal.values) {
      for (final a in lista) {
        candidatos[a.id] = a;
      }
    }
    final h = hoy;
    return [
      for (final a in candidatos.values)
        if (estadoVisible(a) == EstadoAcuerdo.aceptada &&
            a.cubre(h) &&
            (localId == null || a.local.id == localId) &&
            (partnerId == null || a.partnerId == partnerId))
          a,
    ]..sort((a, b) => a.horario.desde.compareTo(b.horario.desde));
  }

  @override
  ControladorJornada jornada(Acuerdo a) => jornadaServidor(a);

  /// La jornada de hoy de un acuerdo, con sus acciones asíncronas.
  ControladorJornadaServidor jornadaServidor(Acuerdo a) {
    final existente = _jornadas[a.id];
    if (existente != null) {
      existente.jornadaId ??= a.jornadaHoyId;
      return existente;
    }
    return _jornadas[a.id] = ControladorJornadaServidor(
      repositorio: repositorio,
      acuerdoId: a.id,
      jornadaId: a.jornadaHoyId,
      sondeo: sondeoJornada,
      reloj: reloj,
      buscarJornadaId: () async {
        final actual = await repositorio.acuerdo(a.id);
        _guardarAcuerdo(actual);
        return actual.jornadaHoyId;
      },
      alCambiar: () => unawaited(_refrescarTrasJornada(a)),
    );
  }

  Future<void> _refrescarTrasJornada(Acuerdo a) async {
    try {
      _guardarAcuerdo(await repositorio.acuerdo(a.id));
      _avisar();
    } catch (_) {
      // Es un refresco.
    }
  }

  /// Solo simulación.
  @override
  List<MensajePartners> mensajes(String localId, String partnerId) => const [];

  /// Solo simulación: con servidor se escribe por [fuenteChat].
  @override
  FutureOr<void> escribir({
    required String localId,
    required String partnerId,
    required String autorId,
    required String autorNombre,
    required String texto,
  }) => throw UnsupportedError('Con servidor se escribe por fuenteChat().');

  @override
  FuenteChat? fuenteChat({
    required LocalContratante local,
    required String partnerId,
    String? conversacionId,
  }) => FuenteChatPartnersServidor(
    repositorio: repositorio,
    localId: local.id,
    partnerId: partnerId,
    // Solo el dueño abre conversaciones; el Partner entra por la del
    // acuerdo o la bandeja.
    puedeContactar: partnerId != miId,
    miId: miId,
    conversacionId: conversacionId,
    alLeer: () => unawaited(cargarBandeja()),
  );

  // ================================================================ Acciones

  /// Guarda un acuerdo que devolvió el servidor, donde corresponde.
  void _guardarAcuerdo(Acuerdo a) {
    _acuerdosSueltos[a.id] = a;
    final mios = _estado?.acuerdos;
    if (mios != null) {
      final i = mios.indexWhere((x) => x.id == a.id);
      if (i >= 0) {
        _estado = EstadoPartner(
          inscrito: _estado!.inscrito,
          hoy: _estado!.hoy,
          perfil: _estado!.perfil,
          jornadaHoy: _estado!.jornadaHoy,
          acuerdos: [...mios]..[i] = a,
        );
      }
    }
    final lista = _acuerdosPorLocal[a.local.id];
    if (lista != null) {
      final i = lista.indexWhere((x) => x.id == a.id);
      _acuerdosPorLocal[a.local.id] = i >= 0
          ? ([...lista]..[i] = a)
          : [a, ...lista];
    }
  }

  /// Corre una acción: lo conocido se devuelve como [ProblemaAcuerdo]; un
  /// fallo del camino se lanza como [FalloPartners].
  Future<ProblemaAcuerdo?> _accion(
    String clave,
    Future<void> Function() cuerpo,
  ) => _acciones.unaVez(clave, () async {
    final generacion = _generacion;
    try {
      await cuerpo();
      return null;
    } catch (error) {
      if (generacion != _generacion) return null;
      final e = traducirErrorPartners(error);
      if (e.esDeInfraestructura) throw FalloPartners(e);
      if (e.problema.recargar || e.problema == ProblemaAcuerdo.vencida) {
        await _refrescarTodo();
      }
      return e.problema;
    }
  });

  @override
  FutureOr<ProblemaAcuerdo?> invitar({
    required LocalContratante local,
    required String partnerId,
    required DateTime inicio,
    required DateTime? fin,
    required Set<int> dias,
    required Intervalo horario,
    required double pagoDiarioBs,
  }) {
    final clave =
        'invitar:${local.id}:$partnerId:${FechaLaPaz.paraServidor(inicio)}:'
        '${fin == null ? '' : FechaLaPaz.paraServidor(fin)}:'
        '${_textoDias(dias)}:${horario.desde}-${horario.hasta}';
    return _accion(clave, () async {
      final id = await repositorio.invitar(
        localId: local.id,
        partnerId: partnerId,
        inicio: inicio,
        fin: fin,
        dias: dias,
        horario: horario,
        pagoDiarioBs: pagoDiarioBs,
      );
      // La invitación ya existe; si pedirla de vuelta falla, se relee la
      // lista y no se le dice a la persona que falló.
      try {
        _guardarAcuerdo(await repositorio.acuerdo(id));
        _avisar();
      } catch (_) {
        await _refrescarLocal(local.id);
      }
    });
  }

  @override
  FutureOr<ProblemaAcuerdo?> responder(
    String acuerdoId, {
    required bool acepta,
  }) => _accion('responder:$acuerdoId', () async {
    final a = await repositorio.responder(acuerdoId, acepta: acepta);
    _guardarAcuerdo(a);
    insignias.invalidar(a.local.id);
    // Aceptar cambia lo que hay hoy: la jornada del Partner.
    await _refrescarEstudiante();
    _avisar();
  });

  @override
  FutureOr<ProblemaAcuerdo?> cancelar(String acuerdoId) =>
      _accion('cancelar:$acuerdoId', () async {
        final a = await repositorio.cancelar(acuerdoId);
        _guardarAcuerdo(a);
        insignias.invalidar(a.local.id);
        await _refrescarEstudiante();
        _avisar();
      });

  @override
  FutureOr<ProblemaAcuerdo?> terminar(String acuerdoId) =>
      _accion('terminar:$acuerdoId', () async {
        final a = await repositorio.terminar(acuerdoId);
        _guardarAcuerdo(a);
        insignias.invalidar(a.local.id);
        _avisar();
      });

  @override
  FutureOr<ProblemaAcuerdo?> retirarInvitacion(String acuerdoId) =>
      _accion('retirar:$acuerdoId', () async {
        final a = await repositorio.retirarInvitacion(acuerdoId);
        _guardarAcuerdo(a);
        _avisar();
      });

  /// Se inscribe o cambia su perfil.
  ///
  /// Con una foto nueva (bytes) se sube primero; si la inscripción falla se
  /// borra lo subido, y si sale bien se borra la foto anterior. Con la foto
  /// que ya tenía (remota) se reutiliza la misma ruta.
  @override
  FutureOr<ProblemaAcuerdo?> inscribir(PerfilPartner perfil) => _accion(
    'inscribir',
    () async {
      final anterior = miPerfil?.foto.ruta;
      final String ruta;
      final bool subida;
      if (perfil.foto.bytes case final bytes?) {
        ruta = await fotos.subir(bytes);
        subida = true;
      } else if (perfil.foto.ruta case final existente?
          when existente.isNotEmpty) {
        ruta = existente;
        subida = false;
      } else {
        throw const FalloPartners(ErrorPartners(ProblemaAcuerdo.fotoInvalida));
      }
      final EstadoPartner estado;
      try {
        estado = await repositorio.inscribirme(
          fotoPath: ruta,
          presentacion: perfil.presentacion,
          experiencia: perfil.experiencia,
          habilidades: perfil.habilidades,
          otras: perfil.otrasHabilidades,
          pagoDiarioBs: perfil.pagoDiarioBs,
          disponibilidad: perfil.disponibilidad,
        );
      } catch (_) {
        if (subida) await fotos.borrar(ruta);
        rethrow;
      }
      _guardarEstado(estado);
      _estudianteCargado = true;
      if (subida && anterior != null && anterior != ruta) {
        unawaited(fotos.borrar(anterior));
      }
      _avisar();
    },
  );

  /// Cambia lo que declara. Devuelve los acuerdos que quedarían fuera (y no
  /// guarda nada); vacío es "guardado". Cualquier otro problema se lanza como
  /// [FalloPartners] con su mensaje.
  @override
  Future<List<Acuerdo>> cambiarDisponibilidad(DisponibilidadSemanal nueva) =>
      _acciones.unaVez('disponibilidad', () async {
        try {
          final afuera = await repositorio.guardarDisponibilidad(nueva);
          if (afuera.isEmpty) await _refrescarEstudiante();
          return afuera;
        } catch (error) {
          throw FalloPartners(traducirErrorPartners(error));
        }
      });

  @override
  FutureOr<ProblemaAcuerdo?> darmeDeBaja() => _accion('baja', () async {
    _guardarEstado(await repositorio.darmeDeBaja());
    _avisar();
  });

  @override
  FutureOr<ProblemaAcuerdo?> reactivar() => _accion('reactivar', () async {
    _guardarEstado(await repositorio.reactivar());
    _avisar();
  });

  // ================================================================ Jornada

  @override
  Future<List<ProductoEntregable>> productosParaEntregar(String localId) async {
    try {
      return await repositorio.productosParaEntregar(localId);
    } catch (error) {
      throw FalloPartners(traducirErrorPartners(error));
    }
  }

  @override
  FutureOr<ProblemaAcuerdo?> entregarProductos(
    Acuerdo acuerdo,
    List<ItemEntrega> items,
  ) => jornadaServidor(acuerdo).entregar(items);

  @override
  FutureOr<ProblemaAcuerdo?> valorar(
    String jornadaId, {
    required int puntualidad,
    required int trato,
    required int ventas,
  }) => _accion('valorar:$jornadaId', () async {
    try {
      await repositorio.valorarJornada(
        jornadaId,
        puntualidad: puntualidad,
        trato: trato,
        ventas: ventas,
      );
    } catch (error) {
      // Ya valorada es lo que se quería.
      if (traducirErrorPartners(error).problema != ProblemaAcuerdo.yaValorada) {
        rethrow;
      }
    }
    for (final j in _jornadas.values) {
      if (j.jornadaId == jornadaId) unawaited(j.cargar());
    }
  });

  @override
  Future<List<ResumenJornada>> misJornadas({
    String? localId,
    int dias = 30,
  }) async {
    try {
      return await repositorio.misJornadas(localId: localId, dias: dias);
    } catch (error) {
      throw FalloPartners(traducirErrorPartners(error));
    }
  }

  // ================================================================ Fin

  @override
  void dispose() {
    _desechado = true;
    _recargaPorAvisos?.dispose();
    insignias
      ..removeListener(_alCambiarInsignias)
      ..dispose();
    for (final j in _jornadas.values) {
      j.dispose();
    }
    _jornadas.clear();
    _acciones.limpiar();
    super.dispose();
  }
}

/// El texto de un conjunto de días, ordenado, para armar claves.
String _textoDias(Set<int> dias) => (dias.toList()..sort()).join(',');
