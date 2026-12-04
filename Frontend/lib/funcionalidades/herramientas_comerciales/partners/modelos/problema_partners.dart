/// Por qué no se puede hacer algo en Partners, con el texto que se le dice a
/// la persona.
///
/// Los cinco primeros vienen de la simulación y no cambian. El resto son los
/// errores que devuelve el servidor (ver `errores_partners.dart`): cada uno
/// con su mensaje en español y sin jerga.
enum ProblemaAcuerdo {
  // ------------------------------------------------------------ Acuerdos
  sinDias('Elige al menos un día.'),
  fechas('La fecha de fin es anterior al inicio.'),
  fueraDeHorario('Ese horario no está en lo que declaró para esos días.'),
  choca('Ya tiene una colaboración a esa hora.'),
  noEsPartner('Esa persona ya no está en Partners.'),

  /// Servidor: SIN_DIAS y DIAS_INVALIDOS (ningún día cae entre el inicio y el
  /// fin).
  diasFueraDeRango('Elige al menos un día que caiga entre el inicio y el fin.'),
  inicioPasado('Esa fecha ya pasó: elige desde hoy.'),
  esTuLocal('No puedes invitarte a ti mismo.'),
  localAjeno('Este local no es tuyo o está cerrado.'),
  demasiadasInvitaciones(
    'Tienes 10 invitaciones sin respuesta; espera antes de mandar otra.',
  ),
  vencida('Esta invitación venció; pide una nueva.'),
  estadoInvalido(
    'Esto ya cambió. Se actualizó la información.',
    recargar: true,
  ),
  sinPermiso('No puedes hacer esto.'),
  pagoInvalido('El pago por día va de más de Bs 0 hasta Bs 1000.'),

  // ------------------------------------------------------------ Inscripción
  soloEstudiantes('Partners es para cuentas de estudiante.'),
  registroIncompleto('Termina tu registro primero.'),
  fotoInvalida('Vuelve a elegir la foto.'),
  contenidoNoPermitido(
    'Hay palabras que no se permiten en un texto. Revísalo y vuelve a '
    'intentar.',
  ),
  presentacionInvalida('La presentación va de 1 a 240 caracteres.'),
  experienciaInvalida('La experiencia puede tener hasta 240 caracteres.'),
  otrasInvalidas('Otras habilidades puede tener hasta 80 caracteres.'),
  habilidadesInvalidas('Elige al menos una habilidad.'),
  sinDisponibilidad('Elige al menos un día.'),
  disponibilidadComprometida(
    'Tienes colaboraciones en esas horas; cancélalas antes.',
  ),
  noInscrito('Todavía no estás inscrito en Partners.'),
  tieneAcuerdosVigentes(
    'Tienes colaboraciones o una jornada abierta; termínalas antes de darte '
    'de baja.',
  ),

  // ------------------------------------------------------------ Chat
  demasiadasConversaciones('Hoy ya abriste 30 conversaciones nuevas.'),
  mensajeVacio('Escribe algo antes de enviar.'),
  mensajeMuyLargo('El mensaje es muy largo.'),

  // ------------------------------------------------------------ Jornada
  sinAcuerdoHoy('Hoy no hay una colaboración vigente con esa persona.'),
  jornadaCerrada('La jornada ya se cerró.', recargar: true),
  jornadaInexistente('No encontramos esa jornada.'),
  itemsInvalidos('Elige de 1 a 30 productos, de 1 a 1000 unidades cada uno.'),
  productoNoDisponible('Ese producto ya no está disponible.'),

  /// STOCK_INSUFICIENTE: el servidor dice cuántas quedan ("quedan N"); ese
  /// número está en `ErrorPartners.texto`.
  stockInsuficiente('No hay tantas unidades en el stock.', recargar: true),
  sinUnidades('No quedan tantas unidades.', recargar: true),
  cantidadInvalida('La cantidad va de 1 a 1000.'),
  metodoInvalido('Elige cómo te pagaron: QR o efectivo.'),
  contadoInvalido('El efectivo contado no es válido.'),

  /// SIN_PERMISO al registrar una venta: fuera de la ventana de la jornada.
  ventaFueraDeHora(
    'Solo puedes vender hoy, de media hora antes a media hora después de tu '
    'horario.',
  ),

  // ------------------------------------------------------------ Valorar
  jornadaAbierta('Primero cierren la jornada.'),
  valoracionVencida('Ya pasaron más de 14 días: no se puede valorar.'),
  valoracionInvalida('Cada nota va de 1 a 5 estrellas.'),
  yaValorada('Ya valoraste esa jornada.'),

  // ------------------------------------------------------------ Infraestructura
  sesionVencida('Tu sesión venció. Vuelve a entrar.'),
  noDisponible('Partners aún no está disponible.'),
  sinConexion('Sin conexión. Revisa tu internet e intenta de nuevo.'),
  otro('No se pudo. Intenta de nuevo.');

  const ProblemaAcuerdo(this.texto, {this.recargar = false});

  final String texto;

  /// Si después de mostrar el mensaje conviene volver a pedir los datos al
  /// servidor (lo que la persona ve ya cambió).
  final bool recargar;
}
