import '../modelos/modelos_partners.dart';
import '../modelos/modelos_servidor_partners.dart';

/// Todo lo que Partners le pide al servidor.
///
/// Cada método es una llamada. Los errores salen tal cual los lanza el
/// servidor (`PostgrestException`, red caída): quien los traduce es
/// `traducirErrorPartners`, para que haya un solo lugar donde decidir qué se
/// le dice a la persona.
abstract interface class RepositorioPartners {
  /// El id de la cuenta con la que se entró, o null sin sesión.
  String? get miId;

  // ---------------------------------------------------------------- Partner

  /// El estado del estudiante: perfil, acuerdos y jornada de hoy.
  Future<EstadoPartner> miEstado();

  /// Se inscribe o cambia su perfil. [fotoPath] ya está subida al bucket.
  Future<EstadoPartner> inscribirme({
    required String fotoPath,
    required String presentacion,
    required String experiencia,
    required Set<Habilidad> habilidades,
    required String otras,
    required double pagoDiarioBs,
    required DisponibilidadSemanal disponibilidad,
  });

  /// Cambia lo que declara. Una lista vacía quiere decir que se guardó; si
  /// no, son los acuerdos que quedarían fuera y no se guardó nada.
  Future<List<Acuerdo>> guardarDisponibilidad(
    DisponibilidadSemanal disponibilidad,
  );

  Future<EstadoPartner> darmeDeBaja();
  Future<EstadoPartner> reactivar();

  // ---------------------------------------------------------------- Local

  Future<List<Acuerdo>> delLocal(String localId);
  Future<List<PerfilPartner>> directorio(String localId);
  Future<PerfilPartner> perfil(String localId, String partnerId);

  /// Los productos del local con stock, para entregarlos en una jornada.
  Future<List<ProductoEntregable>> productosParaEntregar(String localId);

  // ---------------------------------------------------------------- Acuerdos

  Future<Acuerdo> acuerdo(String acuerdoId);

  /// Devuelve solo el id del acuerdo: quien llama pide el acuerdo completo.
  Future<String> invitar({
    required String localId,
    required String partnerId,
    required DateTime inicio,
    required DateTime? fin,
    required Set<int> dias,
    required Intervalo horario,
    required double pagoDiarioBs,
  });

  Future<Acuerdo> responder(String acuerdoId, {required bool acepta});
  Future<Acuerdo> cancelar(String acuerdoId);
  Future<Acuerdo> terminar(String acuerdoId);
  Future<Acuerdo> retirarInvitacion(String acuerdoId);

  /// De esos locales, los que tienen un Partner vigente (hasta 500).
  Future<Set<String>> localesConPartner(List<String> localIds);

  // ---------------------------------------------------------------- Chat

  /// Abre (o encuentra) la conversación. Solo el dueño del local.
  Future<String> contactar(String localId, String partnerId);
  Future<List<MensajePartners>> leerChat(String conversacionId);
  Future<MensajePartners> enviarMensaje(String conversacionId, String texto);
  Future<void> marcarLeidos(String conversacionId);
  Future<List<ConversacionPartners>> misConversaciones();

  /// Conversación -> cuántos mensajes sin leer.
  Future<Map<String, int>> mensajesSinLeer();

  /// El hilo entero cada vez que cambia: en vivo y con un sondeo de respaldo.
  Stream<List<MensajePartners>> escucharChat(String conversacionId);

  /// La bandeja entera cada vez que cambia.
  Stream<List<ConversacionPartners>> escucharConversaciones();

  // ---------------------------------------------------------------- Jornada

  /// Devuelve el id de la jornada de hoy (se crea con la primera entrega).
  Future<String> entregarProductos(String acuerdoId, List<ItemEntrega> items);

  Future<JornadaPartners> jornada(String jornadaId);

  /// Devuelve el id de la venta; con la misma [clave] devuelve la misma venta.
  Future<String> registrarVenta({
    required String jornadaId,
    required String jornadaProductoId,
    required int cantidad,
    required MetodoPago metodo,
    required String clave,
  });

  Future<JornadaPartners> cerrarJornada(
    String jornadaId,
    double efectivoContadoBs,
  );

  Future<void> valorarJornada(
    String jornadaId, {
    required int puntualidad,
    required int trato,
    required int ventas,
  });

  /// Con [localId] (dueño) trae las jornadas de su local con `valorable`; sin
  /// él (Partner), las propias sin nada de valoraciones.
  Future<List<ResumenJornada>> misJornadas({String? localId, int dias = 30});
}
