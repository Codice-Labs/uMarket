import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../pedidos/pantalla/pantalla_chat_pedido.dart' show FuenteChat;
import '../logica/controlador_jornada.dart';
import '../modelos/modelos_partners.dart';
import '../modelos/modelos_servidor_partners.dart';
import '../modelos/problema_partners.dart';

/// Lo que las pantallas de Partners le piden a "los datos de Partners".
///
/// Hay dos: `RegistroPartners` (la simulación en memoria, con datos de
/// ejemplo) y `ControladorPartners` (el servidor real). Las pantallas solo
/// conocen esta fachada.
///
/// LECTURAS: siempre síncronas, desde lo ya cargado. Con servidor, la carga
/// la piden las pantallas ([cargarEstudiante], [cargarLocal], [recargar]) y
/// esperan [cargando] / [falloCarga].
///
/// ACCIONES: devuelven `FutureOr<ProblemaAcuerdo?>`: la simulación contesta
/// al instante (síncrono) y el servidor con un `Future`. Null es "hecho". Un
/// problema conocido (choca, venció...) se devuelve; un fallo del camino (sin
/// red, sesión vencida) se lanza como `FalloPartners`.
abstract class FuentePartners implements Listenable {
  // ================================================================ Estado

  /// Si son los datos de ejemplo. Solo entonces las pantallas avisan "datos
  /// de ejemplo" y "Foto demo".
  bool get esSimulado;

  /// El id de la cuenta de esta sesión ('yo' en la simulación).
  String get miId;

  /// Mientras se piden los datos por primera vez.
  bool get cargando;

  /// Por qué no se pudieron cargar (un `FalloPartners`), o null.
  Object? get falloCarga;

  /// Carga lo del estudiante: su estado, sus acuerdos y su perfil.
  Future<void> cargarEstudiante();

  /// Carga lo de un local: sus acuerdos y el directorio.
  Future<void> cargarLocal(LocalContratante local);

  /// Vuelve a pedir lo que se cargó (tirar para refrescar, "Reintentar").
  Future<void> recargar();

  /// Quién tiene la insignia de Partners: se redibuja cuando llega la
  /// respuesta (que se pide en lote, no por tarjeta).
  Listenable get insignias;

  /// Si ya hay una acción corriendo con esa clave (doble toque): la segunda
  /// no se repite, devuelve lo mismo que la primera.
  bool accionEnCurso(String clave);

  /// El estudiante se dio de baja: su perfil sigue guardado y puede volver.
  bool get deBaja;

  /// La URL firmada de una foto del bucket privado, si ya se firmó. Null en
  /// la simulación y mientras no hay firma (la pantalla dibuja una silueta).
  String? urlFoto(String ruta);

  /// Pide firmar esas fotos (en lote). Se redibuja cuando llegan.
  Future<void> firmarFotos(Iterable<String> rutas);

  /// La bandeja de conversaciones (la más reciente primero) y cuántos
  /// mensajes sin leer hay en total.
  List<ConversacionPartners> get conversaciones;
  int get sinLeer;
  Future<void> cargarBandeja();

  /// Mantiene la bandeja al día mientras alguien la mira. La pantalla solo
  /// se suscribe; lo que llega se lee de [conversaciones].
  Stream<List<ConversacionPartners>> escucharBandeja();

  // ================================================================ Lecturas

  /// Hoy (sin hora), en la hora de Bolivia.
  DateTime get hoy;

  /// Los Partners que un local puede contratar. Nunca incluye a quien
  /// llama.
  List<PerfilPartner> get directorio;

  PerfilPartner? get miPerfil;
  bool get estoyInscrito;

  PerfilPartner? perfil(String id);
  Acuerdo? acuerdo(String id);

  /// El acuerdo de ese id, pidiéndolo al servidor si todavía no se cargó (un
  /// aviso apunta a un acuerdo que la pantalla quizá nunca abrió). Null si no
  /// existe o no se puede ver; un fallo del camino se lanza.
  Future<Acuerdo?> cargarAcuerdo(String id);

  /// Aceptado y sin pasar su fecha de fin.
  bool vigente(Acuerdo a);

  /// Lo que se ve: una invitación vencida figura cancelada; un aceptado con
  /// el fin pasado, terminado.
  EstadoAcuerdo estadoVisible(Acuerdo a);

  List<Acuerdo> delLocal(String localId);
  List<Acuerdo> delPartner(String partnerId);

  /// Para la insignia pública: el local tiene al menos un Partner vigente.
  bool tienePartner(String localId);

  List<Intervalo> libresEn(String partnerId, DateTime fecha);
  List<(DateTime, List<Intervalo>)> proximaSemana(String partnerId);
  int horasLibresSemana(String partnerId);

  /// null si la propuesta cabe. Con servidor solo revisa lo que se ve de la
  /// próxima semana; la palabra final la tiene el servidor al invitar.
  ProblemaAcuerdo? revisar(Acuerdo propuesta);

  /// El acuerdo que tiene jornada hoy, para ese local o ese Partner.
  Acuerdo? jornadaDeHoy({String? localId, String? partnerId});

  /// Todos los acuerdos con jornada hoy: un local tiene una por Partner. Van
  /// por hora de inicio.
  List<Acuerdo> jornadasDeHoy({String? localId, String? partnerId});

  ControladorJornada jornada(Acuerdo a);

  /// Solo simulación: los mensajes de una conversación. Con servidor el chat
  /// va por [fuenteChat].
  List<MensajePartners> mensajes(String localId, String partnerId);

  /// El chat contra el servidor, o null en la simulación (la pantalla arma
  /// el suyo con los mensajes de ejemplo).
  FuenteChat? fuenteChat({
    required LocalContratante local,
    required String partnerId,
    String? conversacionId,
  });

  // ================================================================ Acciones

  FutureOr<ProblemaAcuerdo?> invitar({
    required LocalContratante local,
    required String partnerId,
    required DateTime inicio,
    required DateTime? fin,
    required Set<int> dias,
    required Intervalo horario,
    required double pagoDiarioBs,
  });

  FutureOr<ProblemaAcuerdo?> responder(
    String acuerdoId, {
    required bool acepta,
  });
  FutureOr<ProblemaAcuerdo?> cancelar(String acuerdoId);
  FutureOr<ProblemaAcuerdo?> terminar(String acuerdoId);

  /// El dueño retira una invitación que sigue sin respuesta.
  FutureOr<ProblemaAcuerdo?> retirarInvitacion(String acuerdoId);

  /// Se inscribe o cambia su perfil. Con `perfil.foto` real (bytes) se
  /// sube; con una foto remota se conserva la que ya está.
  FutureOr<ProblemaAcuerdo?> inscribir(PerfilPartner perfil);

  /// Los acuerdos que quedarían fuera si se quitan esas horas; vacío es
  /// "guardado".
  FutureOr<List<Acuerdo>> cambiarDisponibilidad(DisponibilidadSemanal nueva);

  FutureOr<ProblemaAcuerdo?> darmeDeBaja();
  FutureOr<ProblemaAcuerdo?> reactivar();

  /// Solo simulación: escribe en una conversación de ejemplo.
  FutureOr<void> escribir({
    required String localId,
    required String partnerId,
    required String autorId,
    required String autorNombre,
    required String texto,
  });

  // ================================================================ Jornada

  /// Los productos del local con stock, para entregarlos.
  Future<List<ProductoEntregable>> productosParaEntregar(String localId);

  /// Entrega productos al Partner del acuerdo (descuenta el stock del
  /// local). Abre la jornada de hoy si no existía.
  FutureOr<ProblemaAcuerdo?> entregarProductos(
    Acuerdo acuerdo,
    List<ItemEntrega> items,
  );

  /// El dueño valora una jornada cerrada (de 1 a 5 en cada rubro).
  FutureOr<ProblemaAcuerdo?> valorar(
    String jornadaId, {
    required int puntualidad,
    required int trato,
    required int ventas,
  });

  /// Con [localId] (dueño) las jornadas de su local, con `valorable`; sin él
  /// (Partner) las propias, sin nada de valoraciones.
  Future<List<ResumenJornada>> misJornadas({String? localId, int dias = 30});
}
