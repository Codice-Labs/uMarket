import 'dart:async';

import 'package:flutter/material.dart';

import '../../comun/avisos_comerciales.dart';
import '../logica/controlador_jornada.dart';
import '../modelos/modelos_partners.dart';
import '../modelos/modelos_servidor_partners.dart';
import '../modelos/problema_partners.dart';
import 'fuente_partners.dart';
import 'partners_simulados.dart';

export '../modelos/problema_partners.dart';

/// Todo Partners en memoria, compartido entre la pestaña del estudiante,
/// Mi local y las insignias. Es una simulación: con backend, cada regla de
/// aquí (disponibilidad, choques, quién acepta) la tiene que hacer cumplir
/// el servidor, no la app.
class RegistroPartners extends ChangeNotifier
    with PartnersSimulados
    implements FuentePartners {
  RegistroPartners({
    DateTime Function()? reloj,
    this.avisador = const AvisadorNotificaciones(),
    this.respuestaSimulada = const Duration(seconds: 4),
    this.revisarCada,
    this.abrirChat,
  }) : reloj = reloj ?? DateTime.now {
    _sembrarDirectorio();
  }

  /// Cada cuánto revisar si una jornada está por empezar. El reloj arranca
  /// recién cuando alguien usa Partners: una insignia sola no lo enciende.
  final Duration? revisarCada;

  static RegistroPartners? _instancia;

  /// La que usa la app. Las pruebas crean la suya.
  static RegistroPartners get instancia =>
      _instancia ??= RegistroPartners(revisarCada: const Duration(minutes: 1));

  final DateTime Function() reloj;
  final AvisadorComercial avisador;

  /// Cuánto tarda un Partner de ejemplo en contestar una invitación.
  /// null: no contesta solo (las pruebas llaman a [responder]).
  final Duration? respuestaSimulada;

  /// Abre la conversación de un acuerdo desde un aviso.
  void Function(BuildContext context, Acuerdo acuerdo)? abrirChat;

  static const yoId = 'yo';

  @override
  String get miId => yoId;

  final _directorio = <PerfilPartner>[];
  final _acuerdos = <Acuerdo>[];
  final _mensajes = <String, List<MensajePartners>>{};
  final _jornadas = <String, ControladorJornada>{};
  final _locales = <String, LocalContratante>{};
  final _sembrados = <String>{};
  final _avisado = <String>{};
  final _pendientes = <Timer>[];
  Timer? _revision;
  PerfilPartner? _miPerfil;
  var _siguiente = 100;
  var _desechado = false;

  @override
  DateTime get hoy => DateUtils.dateOnly(reloj());

  // ============================================================ Lecturas

  /// Los Partners que un local puede contratar. Nunca incluye al estudiante
  /// de esta sesión.
  @override
  List<PerfilPartner> get directorio => List.unmodifiable(_directorio);

  @override
  PerfilPartner? get miPerfil => _miPerfil;
  @override
  bool get estoyInscrito => _miPerfil != null && !deBaja;

  @override
  PerfilPartner? perfil(String id) {
    if (id == yoId) return _miPerfil;
    for (final p in _directorio) {
      if (p.id == id) return p;
    }
    return null;
  }

  @override
  Acuerdo? acuerdo(String id) {
    for (final a in _acuerdos) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// Aceptado y sin pasar su fecha de fin.
  @override
  bool vigente(Acuerdo a) => a.vigenteEn(hoy);

  /// Lo que se ve: un acuerdo aceptado cuya fecha de fin ya pasó, terminó.
  @override
  EstadoAcuerdo estadoVisible(Acuerdo a) =>
      a.estado == EstadoAcuerdo.aceptada && !vigente(a)
      ? EstadoAcuerdo.finalizada
      : a.estado;

  @override
  List<Acuerdo> delLocal(String localId) => [
    for (final a in _acuerdos)
      if (a.local.id == localId) a,
  ];

  @override
  List<Acuerdo> delPartner(String partnerId) => [
    for (final a in _acuerdos)
      if (a.partnerId == partnerId) a,
  ];

  /// Para la insignia pública: el local tiene al menos un Partner vigente.
  @override
  bool tienePartner(String localId) =>
      _acuerdos.any((a) => a.local.id == localId && vigente(a));

  /// Lo comprometido ese día: acuerdos aceptados que caen en esa fecha.
  List<Intervalo> ocupado(String partnerId, DateTime fecha) => [
    for (final a in _acuerdos)
      if (a.partnerId == partnerId &&
          a.estado == EstadoAcuerdo.aceptada &&
          a.cubre(fecha))
        a.horario,
  ];

  /// Lo declarado para ese día de la semana menos lo comprometido en esa
  /// fecha. Un Partner con una colaboración sigue apareciendo: solo pierde
  /// esas horas.
  @override
  List<Intervalo> libresEn(String partnerId, DateTime fecha) {
    final p = perfil(partnerId);
    if (p == null) return const [];
    var libres = [...?p.disponibilidad[fecha.weekday]];
    for (final o in ocupado(partnerId, fecha)) {
      libres = [for (final l in libres) ...l.menos(o)];
    }
    return libres;
  }

  /// Los próximos siete días, desde hoy, con lo que queda libre.
  @override
  List<(DateTime, List<Intervalo>)> proximaSemana(String partnerId) => [
    for (var i = 0; i < 7; i++)
      (
        DateTime(hoy.year, hoy.month, hoy.day + i),
        libresEn(partnerId, DateTime(hoy.year, hoy.month, hoy.day + i)),
      ),
  ];

  /// Horas libres en la próxima semana, para ordenar y resumir.
  @override
  int horasLibresSemana(String partnerId) => proximaSemana(
    partnerId,
  ).fold(0, (s, d) => s + d.$2.fold(0, (t, i) => t + i.horas));

  /// null si el acuerdo cabe: dentro de lo declarado cada día que toca y
  /// sin pisar otro acuerdo aceptado del mismo Partner.
  @override
  ProblemaAcuerdo? revisar(Acuerdo propuesta) {
    final p = perfil(propuesta.partnerId);
    if (p == null) return ProblemaAcuerdo.noEsPartner;
    if (propuesta.dias.isEmpty) return ProblemaAcuerdo.sinDias;
    if (propuesta.fin case final fin? when fin.isBefore(propuesta.inicio)) {
      return ProblemaAcuerdo.fechas;
    }
    for (final d in propuesta.dias) {
      final declarado = p.disponibilidad[d] ?? const <Intervalo>[];
      if (!declarado.any((i) => i.contiene(propuesta.horario))) {
        return ProblemaAcuerdo.fueraDeHorario;
      }
    }
    for (final a in _acuerdos) {
      if (a.id != propuesta.id &&
          a.partnerId == propuesta.partnerId &&
          a.estado == EstadoAcuerdo.aceptada &&
          vigente(a) &&
          a.chocaCon(propuesta)) {
        return ProblemaAcuerdo.choca;
      }
    }
    return null;
  }

  // ============================================================ Chat

  static String conversacion(String localId, String partnerId) =>
      '$localId|$partnerId';

  @override
  List<MensajePartners> mensajes(String localId, String partnerId) =>
      List.unmodifiable(_mensajes[conversacion(localId, partnerId)] ?? []);

  /// Las conversaciones de ejemplo, la más reciente primero. Sin "no leídos":
  /// la simulación no lleva esa cuenta.
  @override
  List<ConversacionPartners> get conversaciones {
    final lista = <ConversacionPartners>[];
    for (final e in _mensajes.entries) {
      if (e.value.isEmpty) continue;
      final [localId, partnerId] = e.key.split('|');
      final local = _locales[localId];
      if (local == null) continue;
      final ultimo = e.value.last;
      lista.add(
        ConversacionPartners(
          id: e.key,
          local: local,
          partnerId: partnerId,
          partnerNombre: perfil(partnerId)?.nombre ?? 'Tú',
          sinLeer: 0,
          ultimoMensajeEn: ultimo.creadoEn,
          ultimoCuerpo: ultimo.cuerpo,
        ),
      );
    }
    return lista..sort(
      (a, b) => (b.ultimoMensajeEn ?? DateTime(0)).compareTo(
        a.ultimoMensajeEn ?? DateTime(0),
      ),
    );
  }

  @override
  void escribir({
    required String localId,
    required String partnerId,
    required String autorId,
    required String autorNombre,
    required String texto,
  }) {
    final t = texto.trim();
    if (t.isEmpty) return;
    _agregarMensaje(
      localId,
      partnerId,
      MensajePartners(
        id: 'm${_siguiente++}',
        autorId: autorId,
        autorNombre: autorNombre,
        cuerpo: t,
        creadoEn: reloj(),
      ),
    );
    _avisar();
  }

  void _agregarMensaje(String localId, String partnerId, MensajePartners m) {
    (_mensajes[conversacion(localId, partnerId)] ??= []).add(m);
  }

  // ============================================================ Local

  /// Deja listo el local que abre Partners: la primera vez le siembra una
  /// colaboración de ejemplo (lunes y martes de 08:00 a 12:00, cada
  /// semana) y la jornada de hoy.
  @override
  void prepararLocal(LocalContratante local) {
    _encenderRevision();
    _locales[local.id] = local;
    if (!_sembrados.add(local.id)) return;
    final lunes = hoy.subtract(Duration(days: hoy.weekday - 1 + 7));
    _acuerdos.add(
      Acuerdo(
        id: 'a-ana-${local.id}',
        partnerId: 'ana',
        partnerNombre: 'Ana Rojas',
        local: local,
        inicio: lunes,
        dias: const {1, 2},
        horario: const Intervalo(8, 12),
        pagoDiarioBs: 60,
        estado: EstadoAcuerdo.aceptada,
      ),
    );
    final deHoy = Acuerdo(
      id: 'a-diego-${local.id}',
      partnerId: 'diego',
      partnerNombre: 'Diego Vargas',
      local: local,
      inicio: hoy,
      fin: hoy,
      dias: {hoy.weekday},
      horario: const Intervalo(11, 15),
      pagoDiarioBs: 55,
      estado: EstadoAcuerdo.aceptada,
    );
    _acuerdos.add(deHoy);
    _jornadas[deHoy.id] = _jornadaDeEjemplo(conVentas: true);
    _agregarMensaje(
      local.id,
      'ana',
      MensajePartners(
        id: 'm${_siguiente++}',
        autorId: 'ana',
        autorNombre: 'Ana Rojas',
        cuerpo: 'Hola, el lunes llego 07:50 para armar la mesa.',
        creadoEn: reloj().subtract(const Duration(days: 2)),
      ),
    );
    _avisar();
  }

  /// El local manda una invitación formal desde el chat. Devuelve el
  /// problema si no cabe; si cabe, queda esperando que el Partner acepte.
  @override
  ProblemaAcuerdo? invitar({
    required LocalContratante local,
    required String partnerId,
    required DateTime inicio,
    required DateTime? fin,
    required Set<int> dias,
    required Intervalo horario,
    required double pagoDiarioBs,
  }) {
    final p = perfil(partnerId);
    _locales[local.id] = local;
    final propuesta = Acuerdo(
      id: 'a${_siguiente++}',
      partnerId: partnerId,
      partnerNombre: p?.nombre ?? '',
      local: local,
      inicio: DateUtils.dateOnly(inicio),
      fin: fin == null ? null : DateUtils.dateOnly(fin),
      dias: {...dias},
      horario: horario,
      pagoDiarioBs: pagoDiarioBs,
      estado: EstadoAcuerdo.invitada,
    );
    final problema = revisar(propuesta);
    if (problema != null) return problema;
    _acuerdos.add(propuesta);
    _agregarMensaje(
      local.id,
      partnerId,
      MensajePartners(
        id: 'm${_siguiente++}',
        autorId: local.id,
        autorNombre: local.nombre,
        cuerpo: 'Invitación a colaborar',
        creadoEn: reloj(),
        acuerdoId: propuesta.id,
      ),
    );
    if (partnerId == yoId) {
      _avisarAcuerdo(
        propuesta,
        tipo: 'partners_invitacion',
        titulo: 'Te invitaron a colaborar',
        cuerpo: '${local.nombre}: ${propuesta.resumen}.',
      );
    } else if (respuestaSimulada case final espera?) {
      // El Partner de ejemplo contesta solo, como lo haría una persona.
      _pendientes.add(
        Timer(espera, () {
          if (_desechado) return;
          responder(propuesta.id, acepta: true, autorId: partnerId);
        }),
      );
    }
    _avisar();
    return null;
  }

  /// El local termina una colaboración: sus horas vuelven a estar libres.
  @override
  ProblemaAcuerdo? terminar(String acuerdoId) {
    _cambiar(acuerdoId, EstadoAcuerdo.finalizada);
    return null;
  }

  // ============================================================ Partner

  /// El estudiante de esta sesión se inscribe. Para que la pestaña tenga
  /// algo que mostrar, un local de ejemplo le manda una invitación que
  /// cabe en lo que declaró.
  @override
  ProblemaAcuerdo? inscribir(PerfilPartner perfil) {
    _encenderRevision();
    // Editar el perfil no manda otra invitación de ejemplo.
    final primera = _miPerfil == null;
    _miPerfil = perfil;
    if (deBaja) reactivar();
    final dia = primera
        ? perfil.disponibilidad.entries
              .where((e) => e.value.isNotEmpty)
              .map((e) => e.key)
              .firstOrNull
        : null;
    if (dia != null) {
      final tramo = perfil.disponibilidad[dia]!.first;
      final horario = Intervalo(
        tramo.desde,
        tramo.desde + (tramo.horas < 3 ? tramo.horas : 3),
      );
      final adelante = (dia - hoy.weekday + 7) % 7;
      invitar(
        local: const LocalContratante('demo-cafe-altura', 'Café Altura'),
        partnerId: yoId,
        inicio: hoy.add(Duration(days: adelante == 0 ? 7 : adelante)),
        fin: null,
        dias: {dia},
        horario: horario,
        pagoDiarioBs: perfil.pagoDiarioBs,
      );
    }
    _avisar();
    return null;
  }

  /// Cambia lo que declaró. No deja quitar horas ya comprometidas:
  /// devuelve los acuerdos que quedarían afuera.
  @override
  List<Acuerdo> cambiarDisponibilidad(DisponibilidadSemanal nueva) {
    final yo = _miPerfil;
    if (yo == null) return const [];
    final candidato = yo.con(disponibilidad: nueva);
    final afuera = [
      for (final a in _acuerdos)
        if (a.partnerId == yoId &&
            a.estado == EstadoAcuerdo.aceptada &&
            vigente(a) &&
            a.dias.any(
              (d) => !(nueva[d] ?? const <Intervalo>[]).any(
                (i) => i.contiene(a.horario),
              ),
            ))
          a,
    ];
    if (afuera.isEmpty) {
      _miPerfil = candidato;
      _avisar();
    }
    return afuera;
  }

  /// Aceptar o rechazar una invitación. Aceptar revisa de nuevo que
  /// quepa: entre la invitación y la respuesta pudo aceptar otra.
  @override
  ProblemaAcuerdo? responder(
    String acuerdoId, {
    required bool acepta,
    String autorId = yoId,
  }) {
    final a = acuerdo(acuerdoId);
    if (a == null || a.estado != EstadoAcuerdo.invitada) return null;
    if (acepta) {
      final problema = revisar(a);
      if (problema != null) return problema;
    }
    _cambiar(
      acuerdoId,
      acepta ? EstadoAcuerdo.aceptada : EstadoAcuerdo.rechazada,
    );
    final quien = perfil(a.partnerId)?.primerNombre ?? 'El Partner';
    _agregarMensaje(
      a.local.id,
      a.partnerId,
      MensajePartners(
        id: 'm${_siguiente++}',
        autorId: autorId,
        autorNombre: a.partnerNombre,
        cuerpo: acepta
            ? '¡Acepto! Nos vemos el ${nombresDia[a.dias.reduce((x, y) => x < y ? x : y) - 1]}.'
            : 'Esta vez no puedo, gracias.',
        creadoEn: reloj(),
      ),
    );
    if (a.partnerId != yoId) {
      _avisarAcuerdo(
        a,
        tipo: 'partners_respuesta',
        titulo: acepta
            ? '$quien aceptó tu invitación'
            : '$quien no aceptó tu invitación',
        cuerpo: acepta
            ? 'Ya está en Mis Partners: ${a.resumen}.'
            : 'Puedes escribirle para proponer otro horario.',
      );
    }
    _avisar();
    return null;
  }

  /// El Partner cancela una colaboración aceptada.
  @override
  ProblemaAcuerdo? cancelar(String acuerdoId) {
    _cambiar(acuerdoId, EstadoAcuerdo.cancelada);
    return null;
  }

  // ============================================================ Jornada

  /// El acuerdo que tiene jornada hoy, para ese local o ese Partner.
  @override
  Acuerdo? jornadaDeHoy({String? localId, String? partnerId}) =>
      jornadasDeHoy(localId: localId, partnerId: partnerId).firstOrNull;

  @override
  List<Acuerdo> jornadasDeHoy({String? localId, String? partnerId}) => [
    for (final a in _acuerdos)
      if (a.estado == EstadoAcuerdo.aceptada &&
          a.cubre(hoy) &&
          (localId == null || a.local.id == localId) &&
          (partnerId == null || a.partnerId == partnerId))
        a,
  ];

  @override
  ControladorJornada jornada(Acuerdo a) =>
      _jornadas[a.id] ??= _jornadaDeEjemplo(conVentas: false);

  ControladorJornada _jornadaDeEjemplo({required bool conVentas}) {
    final h = hoy;
    DateTime a(int hora, int min) =>
        DateTime(h.year, h.month, h.day, hora, min);
    return ControladorJornada(
      productos: const [
        ProductoAsignado(
          id: 'j1',
          nombre: 'Salteña de pollo',
          emoji: '🥟',
          precioBs: 9,
          entregadas: 30,
        ),
        ProductoAsignado(
          id: 'j2',
          nombre: 'Jugo de naranja',
          emoji: '🧃',
          precioBs: 7,
          entregadas: 20,
        ),
        ProductoAsignado(
          id: 'j3',
          nombre: 'Brownie',
          emoji: '🍫',
          precioBs: 8,
          entregadas: 12,
        ),
      ],
      ventas: conVentas
          ? [
              VentaJornada(
                productoId: 'j1',
                cantidad: 4,
                totalBs: 36,
                metodo: MetodoPago.qr,
                hora: a(11, 20),
              ),
              VentaJornada(
                productoId: 'j2',
                cantidad: 2,
                totalBs: 14,
                metodo: MetodoPago.efectivo,
                hora: a(11, 42),
              ),
              VentaJornada(
                productoId: 'j1',
                cantidad: 6,
                totalBs: 54,
                metodo: MetodoPago.efectivo,
                hora: a(12, 5),
              ),
            ]
          : const [],
      reloj: reloj,
    );
  }

  /// Avisa una vez por jornada cuando falta media hora o menos.
  void revisarJornadas([DateTime? ahora]) {
    final t = ahora ?? reloj();
    final dia = DateUtils.dateOnly(t);
    for (final a in _acuerdos) {
      if (a.estado != EstadoAcuerdo.aceptada || !a.cubre(dia)) continue;
      final inicio = DateTime(dia.year, dia.month, dia.day, a.horario.desde);
      final falta = inicio.difference(t);
      if (falta.isNegative || falta > const Duration(minutes: 30)) continue;
      final clave = '${a.id}:${dia.year}-${dia.month}-${dia.day}';
      if (!_avisado.add(clave)) continue;
      final soyYo = a.partnerId == yoId;
      _avisarAcuerdo(
        a,
        clave: 'partners:jornada:$clave',
        tipo: 'partners_jornada',
        titulo: soyYo
            ? 'Tu jornada empieza pronto'
            : 'La jornada de ${perfil(a.partnerId)?.primerNombre ?? 'tu Partner'} empieza pronto',
        cuerpo: soyYo
            ? '${a.local.nombre}, a las ${a.horario.texto.split(' ').first}.'
            : 'Hoy a las ${a.horario.texto.split(' ').first}.',
      );
    }
  }

  // ============================================================ Interno

  void _encenderRevision() {
    final cada = revisarCada;
    if (cada == null || _revision != null || _desechado) return;
    _revision = Timer.periodic(cada, (_) => revisarJornadas());
  }

  void _cambiar(String id, EstadoAcuerdo estado) {
    final i = _acuerdos.indexWhere((a) => a.id == id);
    if (i < 0) return;
    _acuerdos[i] = _acuerdos[i].con(estado);
    _avisar();
  }

  void _avisarAcuerdo(
    Acuerdo a, {
    required String tipo,
    required String titulo,
    required String cuerpo,
    String? clave,
  }) => avisador.avisar(
    clave: clave ?? 'partners:${a.id}',
    tipo: tipo,
    titulo: titulo,
    cuerpo: cuerpo,
    abrir: (context) {
      final actual = acuerdo(a.id) ?? a;
      abrirChat?.call(context, actual);
    },
  );

  void _avisar() {
    if (!_desechado) notifyListeners();
  }

  @override
  void dispose() {
    _desechado = true;
    _revision?.cancel();
    for (final t in _pendientes) {
      t.cancel();
    }
    for (final j in _jornadas.values) {
      j.dispose();
    }
    super.dispose();
  }

  // ============================================================ Ejemplo

  /// Perfiles inventados. Sin fotos reales: una silueta marcada como
  /// demostración. El de hoy (Diego) declara el día de hoy para que la
  /// jornada de ejemplo exista cualquier día que se abra.
  void _sembrarDirectorio() {
    const manana = [Intervalo(8, 13)];
    final d = hoy.weekday;
    _directorio.addAll([
      const PerfilPartner(
        id: 'ana',
        nombre: 'Ana Rojas',
        carrera: 'Administración de Empresas',
        foto: FotoPartner.demo(Color(0xFF7A5C9E)),
        presentacion:
            'Me gusta el trato con la gente y aprender cómo funciona un '
            'negocio por dentro.',
        experiencia: 'Vendí en la feria de emprendedores dos semestres.',
        habilidades: {
          Habilidad.ventas,
          Habilidad.atencion,
          Habilidad.comunicacion,
        },
        disponibilidad: {1: manana, 2: manana, 3: manana, 5: manana},
        pagoDiarioBs: 60,
        jornadas: 23,
        valoraciones: Valoraciones(
          puntualidad: 4.9,
          trato: 4.8,
          ventas: 4.7,
          cantidad: 19,
        ),
      ),
      PerfilPartner(
        id: 'diego',
        nombre: 'Diego Vargas',
        carrera: 'Ingeniería Comercial',
        foto: const FotoPartner.demo(Color(0xFF2E7D6B)),
        presentacion: 'Busco experiencia en ventas mientras estudio.',
        experiencia: 'Manejé las redes de un emprendimiento familiar.',
        habilidades: const {
          Habilidad.marketing,
          Habilidad.redes,
          Habilidad.ventas,
        },
        disponibilidad: {
          2: const [Intervalo(14, 19)],
          4: const [Intervalo(14, 19)],
          d: const [Intervalo(10, 16)],
        },
        pagoDiarioBs: 55,
        jornadas: 11,
        valoraciones: const Valoraciones(
          puntualidad: 4.4,
          trato: 4.6,
          ventas: 4.5,
          cantidad: 9,
        ),
      ),
      const PerfilPartner(
        id: 'lucia',
        nombre: 'Lucía Méndez',
        carrera: 'Diseño Gráfico',
        foto: FotoPartner.demo(Color(0xFFB05A3C)),
        presentacion: 'Puedo ayudarte a vender y a que tu local se vea bien.',
        experiencia: 'Hice fotos y videos de producto para tres locales.',
        habilidades: {Habilidad.videos, Habilidad.redes, Habilidad.publicidad},
        otrasHabilidades: 'Edición en Canva y CapCut',
        disponibilidad: {
          1: [Intervalo(9, 12)],
          2: [Intervalo(9, 12)],
          3: [Intervalo(9, 12)],
          4: [Intervalo(9, 12)],
          5: [Intervalo(9, 12)],
        },
        pagoDiarioBs: 45,
        jornadas: 4,
        valoraciones: Valoraciones(
          puntualidad: 5,
          trato: 4.9,
          ventas: 4.6,
          cantidad: 4,
        ),
      ),
      const PerfilPartner(
        id: 'marco',
        nombre: 'Marco Suárez',
        carrera: 'Gastronomía',
        foto: FotoPartner.demo(Color(0xFF3D5A99)),
        presentacion: 'Conozco la cocina y la caja; me adapto rápido.',
        experiencia: 'Un año en la caja de una cafetería.',
        habilidades: {Habilidad.ventas, Habilidad.atencion},
        disponibilidad: {
          5: [Intervalo(8, 18)],
          6: [Intervalo(8, 18)],
        },
        pagoDiarioBs: 80,
        jornadas: 31,
        valoraciones: Valoraciones(
          puntualidad: 4.6,
          trato: 4.7,
          ventas: 4.8,
          cantidad: 27,
        ),
      ),
    ]);
  }
}
