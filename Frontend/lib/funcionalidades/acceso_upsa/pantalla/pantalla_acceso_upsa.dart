import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';

import '../../../elementos_compartidos/marca/marca_u_market.dart';
import '../datos/codigo_pendiente.dart';
import '../datos/cuentas_recordadas.dart';
import '../datos/servicio_autenticacion_correo.dart';
import '../diseno/boton_acceso_correo.dart';
import '../diseno/campo_codigo_verificacion.dart';
import '../diseno/cuentas_guardadas.dart';
import '../datos/repositorio_acceso_upsa.dart';
import '../diseno/encabezado_acceso_upsa.dart';
import '../diseno/campo_correo_personal.dart';
import '../diseno/formulario_correo_upsa.dart';
import '../diseno/mensaje_acceso_exclusivo.dart';
import '../../../configuracion_aplicacion/configuracion_tema.dart';

/// Acceso institucional minimalista y responsivo.
class PantallaAccesoUpsa extends StatefulWidget {
  const PantallaAccesoUpsa({
    required this.repositorio,
    this.alAccederLocal,
    super.key,
  });

  final RepositorioAccesoUpsa repositorio;
  final VoidCallback? alAccederLocal;

  @override
  State<PantallaAccesoUpsa> createState() => _PantallaAccesoUpsaState();
}

class _PantallaAccesoUpsaState extends State<PantallaAccesoUpsa>
    with WidgetsBindingObserver {
  bool _cargando = false;

  /// Hay un pedido de codigo en camino (no una verificacion).
  bool _enviando = false;
  String _digitos = '';
  String _codigo = '';
  final _registro = TextEditingController();

  /// Docentes y unidades de la UPSA entran con su correo, no con un numero.
  bool _modoPersonal = false;
  final _correoPersonal = TextEditingController();
  String _localPersonal = '';

  /// Lo que salio mal, en rojo.
  String? _error;

  /// Como seguir cuando no es un error: no se sabe si el correo salio, o
  /// ya habia un codigo en camino.
  String? _aviso;

  /// El servidor rechazo el codigo escrito: las casillas se ponen en rojo.
  /// Un corte de red no las pinta, porque el codigo puede estar bien.
  bool _codigoRechazado = false;

  /// Cambia cuando sale un codigo nuevo, para vaciar las casillas: el
  /// anterior ya no sirve.
  int _tandaCodigo = 0;

  /// Correo al que se mandó el código. Mientras sea null se está en el
  /// primer paso; en cuanto tiene valor, la pantalla pide el código.
  String? _correoPendiente;

  /// El servidor confirmo que el codigo salio. Mientras no, la pantalla no
  /// dice "te enviamos" y deja pedir otro sin esperar.
  bool _envioConfirmado = false;

  List<String> _cuentas = const [];

  /// Segundos que faltan para poder pedir otro codigo.
  ///
  /// El servidor rechaza las peticiones seguidas, asi que sin esta cuenta
  /// atras el boton de reenviar invita a pulsar y responde con un error. Es
  /// mejor decir cuanto falta que dejar tropezar.
  int _esperaReenvio = 0;
  Timer? _cronometro;
  bool _verificacionAutomaticaProgramada = false;

  static const _segundosEntreCodigos = 60;

  /// Un corte de red mas rapido que esto se reintenta solo, una vez. Solo
  /// si fue rapido: pasado el minuto, un segundo pedido si mandaria otro
  /// codigo y dejaria sin valor el que ya estaba en el correo.
  static const _reintentarSiFallaAntesDe = Duration(seconds: 15);
  static const _pausaAntesDeReintentar = Duration(milliseconds: 1200);

  static const _avisoSinConfirmar =
      'Se cortó la conexión y no sabemos si el correo salió. Si te llegó el '
      'código, escríbelo; si no, toca Reenviar código.';
  static const _avisoServidor =
      'El servidor no confirmó el envío. Si en un minuto no te llega el '
      'correo, toca Reenviar código.';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cargarCuentas();
    _recuperarPendiente();
  }

  /// Al volver de segundo plano se recalcula la espera con la hora real.
  ///
  /// El navegador frena los temporizadores de una pestaña que no se ve, asi
  /// que el contador se quedaba congelado en el segundo en que se salio y
  /// pedia esperar de nuevo lo que ya habia pasado.
  @override
  void didChangeAppLifecycleState(AppLifecycleState estado) {
    if (estado != AppLifecycleState.resumed) return;
    _recuperarPendiente();
  }

  /// Vuelve al paso del codigo si habia uno esperando.
  ///
  /// Salir a leer el correo devolvia la pantalla al principio: el estado
  /// vivia solo en memoria y una PWA en segundo plano puede descartarse.
  /// Al volver parecia que el codigo habia caducado, cuando lo perdido era
  /// la pantalla.
  Future<void> _recuperarPendiente() async {
    final pendiente = await CodigoPendiente.leer();
    // Con un pedido en curso manda lo que conteste el servidor, no lo
    // guardado.
    if (pendiente == null || !mounted || _cargando) return;

    setState(() {
      _correoPendiente = pendiente.correo;
      _envioConfirmado = pendiente.confirmado;
      if (!pendiente.confirmado && _error == null) {
        _aviso ??= _avisoSinConfirmar;
      }
    });
    _iniciarEspera(pendiente.esperaRestante(_segundosEntreCodigos));
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cronometro?.cancel();
    _registro.dispose();
    _correoPersonal.dispose();
    super.dispose();
  }

  void _iniciarEspera([int? desde]) {
    _cronometro?.cancel();
    setState(() => _esperaReenvio = desde ?? _segundosEntreCodigos);
    if (_esperaReenvio <= 0) return;

    _cronometro = Timer.periodic(const Duration(seconds: 1), (cronometro) {
      if (!mounted) {
        cronometro.cancel();
        return;
      }
      setState(() => _esperaReenvio--);
      if (_esperaReenvio <= 0) cronometro.cancel();
    });
  }

  Future<void> _cargarCuentas() async {
    final guardadas = await CuentasRecordadas.leer();
    if (mounted) setState(() => _cuentas = guardadas);
  }

  /// Diez digitos que empiezan con un año posible: corta inventos como
  /// "8382848283" sin dejar afuera a los egresados de antes.
  bool get _registroCompleto =>
      ServicioAutenticacionCorreo.registroValido(_digitos);

  bool get _correoPersonalValido =>
      ServicioAutenticacionCorreo.normalizarCorreoPersonal(_localPersonal) !=
      null;

  bool get _codigoCompleto => _codigo.length == CampoCodigoVerificacion.largo;

  bool get _esperandoCodigo => _correoPendiente != null;

  bool get _accesoDirecto => widget.alAccederLocal != null;

  /// Al completar los seis dígitos se consulta al servidor sin exigir otro
  /// toque. Solo una respuesta correcta abre la sesión; si el código falla,
  /// la pantalla permanece aquí y muestra el error habitual.
  void _alCambiarCodigo(String valor) {
    setState(() {
      _codigo = valor;
      if (!_codigoCompleto) {
        _error = null;
        _codigoRechazado = false;
      }
    });

    if (!_codigoCompleto) {
      _verificacionAutomaticaProgramada = false;
      return;
    }
    if (_cargando || _verificacionAutomaticaProgramada) return;

    _verificacionAutomaticaProgramada = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _verificacionAutomaticaProgramada = false;
      if (!mounted || !_codigoCompleto || _cargando) return;
      unawaited(_verificar());
    });
  }

  /// Pide el código al buzón institucional.
  Future<void> _pedirCodigo([String? correoDirecto]) async {
    // Una pulsacion adicional mientras la red responde no debe iniciar otra
    // solicitud ni mandar varios codigos al mismo correo.
    if (_cargando) return;

    final correo =
        correoDirecto ??
        (_modoPersonal
            ? ServicioAutenticacionCorreo.normalizarCorreoPersonal(
                _localPersonal,
              )
            : ServicioAutenticacionCorreo.normalizarCorreo(_digitos));
    if (correo == null) return;

    if (widget.alAccederLocal != null) {
      await CuentasRecordadas.recordar(correo);
      widget.alAccederLocal!();
      return;
    }

    // Pedir otro desde el paso del codigo: el que ya estaba en camino sigue
    // valiendo hasta que el servidor confirme uno nuevo.
    final reenvio = _correoPendiente == correo;
    setState(() {
      _cargando = true;
      _enviando = true;
      _error = null;
      _aviso = null;
      // La pantalla de ingreso del codigo aparece en el primer toque; no
      // espera a que termine la llamada de red para dar respuesta visual.
      _correoPendiente = correo;
      if (!reenvio) {
        _codigo = '';
        _codigoRechazado = false;
        _envioConfirmado = false;
      }
    });

    // Se guarda ANTES de esperar al servidor: quien sale a mirar el correo
    // apenas toca el boton puede volver a una aplicacion que el telefono
    // descarto mientras tanto, y tiene que encontrarla en el paso del codigo.
    if (!reenvio) await CodigoPendiente.guardar(correo, confirmado: false);

    final inicio = DateTime.now();
    var resultado = await widget.repositorio.enviarCodigo(correo);
    // Un corte rapido suele ser un parpadeo de la señal: se prueba otra vez
    // sin molestar a nadie.
    if (resultado case EnvioSinConfirmar(
      porRed: true,
    ) when DateTime.now().difference(inicio) < _reintentarSiFallaAntesDe) {
      await Future<void>.delayed(_pausaAntesDeReintentar);
      if (!mounted) return;
      resultado = await widget.repositorio.enviarCodigo(correo);
    }
    if (!mounted) return;
    await _alResponderEnvio(correo, resultado, reenvio: reenvio);
  }

  /// Antes, cualquier fallo devolvia al primer paso. Pero si se corto la red
  /// el correo pudo salir igual, y si el servidor frena es porque ya salio
  /// uno: en los dos casos la persona tiene que poder escribir el codigo.
  Future<void> _alResponderEnvio(
    String correo,
    EnvioCodigo resultado, {
    required bool reenvio,
  }) async {
    switch (resultado) {
      case CodigoEnviado():
        // Se recuerda el paso para poder volver a el si la aplicacion se
        // descarta mientras se lee el correo.
        await CodigoPendiente.guardar(correo);
        if (!mounted) return;
        setState(() {
          _terminarEnvio();
          _envioConfirmado = true;
          if (reenvio) {
            // El nuevo deja sin valor al anterior: casillas vacias.
            _codigo = '';
            _codigoRechazado = false;
            _tandaCodigo++;
            _aviso = 'Te mandamos uno nuevo: usa el del último correo.';
          }
        });
        _iniciarEspera();

      case CodigoReciente(:final segundos):
        // No manda otro porque ya salio uno hace menos de un minuto: ese es
        // el bueno, y la espera es la que dice el servidor.
        final espera = (segundos ?? _segundosEntreCodigos).clamp(
          0,
          _segundosEntreCodigos,
        );
        await CodigoPendiente.guardar(
          correo,
          enviadoEn: DateTime.now().subtract(
            Duration(seconds: _segundosEntreCodigos - espera),
          ),
        );
        if (!mounted) return;
        setState(() {
          _terminarEnvio();
          _envioConfirmado = true;
          _aviso =
              'Ya te mandamos un código hace un momento y sigue sirviendo. '
              'Búscalo en tu correo (mira también en Spam).';
        });
        _iniciarEspera(espera);

      case EnvioSinConfirmar(:final porRed):
        setState(() {
          _terminarEnvio();
          _aviso = porRed ? _avisoSinConfirmar : _avisoServidor;
        });
        // Pedir otro queda libre enseguida: si el correo si salio, el
        // servidor lo dira y no se gasta el codigo que ya llego.
        _iniciarEspera(0);

      case EnvioRechazado(:final motivo):
        // Un reenvio rechazado no borra el codigo que ya habia salido.
        if (reenvio && _envioConfirmado) {
          setState(() {
            _terminarEnvio();
            _error = motivo;
          });
          return;
        }
        await CodigoPendiente.olvidar();
        if (!mounted) return;
        setState(() {
          _terminarEnvio();
          _error = motivo;
          _correoPendiente = null;
          _envioConfirmado = false;
        });
    }
  }

  void _terminarEnvio() {
    _cargando = false;
    _enviando = false;
  }

  /// Canjea el código por una sesión.
  Future<void> _verificar() async {
    final correo = _correoPendiente;
    if (_cargando || correo == null || !_codigoCompleto) return;

    setState(() {
      _cargando = true;
      _error = null;
      _aviso = null;
    });

    final fallo = await widget.repositorio.verificarCodigo(
      correo: correo,
      codigo: _codigo,
    );
    if (!mounted) return;

    if (fallo == null) {
      // Solo se recuerda cuando la sesión llegó a abrirse: guardar antes
      // llenaría la lista de correos que ni siquiera existen.
      await CuentasRecordadas.recordar(correo);
      // Ya se uso: dejarlo guardado devolveria a pedir codigo al salir.
      await CodigoPendiente.olvidar();
      // No se navega desde aquí: PortonAutenticacion escucha el cambio de
      // sesión y cambia de pantalla solo.
      return;
    }

    setState(() {
      _cargando = false;
      _error = fallo.mensaje;
      _codigoRechazado = fallo.codigoMalo;
    });
  }

  Future<void> _volverAlCorreo() async {
    await CodigoPendiente.olvidar();
    if (!mounted) return;
    _cronometro?.cancel();
    setState(() {
      _correoPendiente = null;
      _envioConfirmado = false;
      _codigo = '';
      _codigoRechazado = false;
      _error = null;
      _aviso = null;
      _esperaReenvio = 0;
    });
  }

  Future<void> _olvidarCuenta(String correo) async {
    await CuentasRecordadas.olvidar(correo);
    await _cargarCuentas();
  }

  /// Negro en claro, como siempre; crema en oscuro.
  Widget _marca() => MarcaUMarket(
    textAlign: TextAlign.center,
    colorU: context.segunTema(Colors.black, ConfiguracionTema.crema),
    colorMarket: context.segunTema(Colors.black, ConfiguracionTema.crema),
    style: TextStyle(
      color: context.segunTema(Colors.black, ConfiguracionTema.crema),
      fontFamily: 'Nunito',
      fontSize: 40,
      letterSpacing: -1.4,
    ),
  );

  Widget _contenidoAcceso({required bool escritorio}) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: TextScaler.linear(escritorio ? 1.12 : 1)),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const EncabezadoAccesoUpsa(),
        SizedBox(height: escritorio ? 22 : 28),
        if (_esperandoCodigo) ...[
          _AvisoCodigoEnviado(
            correo: _correoPendiente!,
            titulo: _envioConfirmado
                ? 'Te enviamos un código a'
                : _enviando
                ? 'Enviando un código a'
                : 'Pedimos un código para',
          ),
          const SizedBox(height: 16),
          CampoCodigoVerificacion(
            key: ValueKey(_tandaCodigo),
            esValido: _codigoCompleto,
            hayError: _codigoRechazado,
            alCambiar: _alCambiarCodigo,
            alEnviar: _verificar,
          ),
        ] else ...[
          CuentasGuardadas(
            cuentas: _cuentas,
            alElegir: _pedirCodigo,
            alOlvidar: _olvidarCuenta,
          ),
          if (_cuentas.isEmpty && _modoPersonal)
            CampoCorreoPersonal(
              controlador: _correoPersonal,
              esValido: _correoPersonalValido,
              alCambiar: (valor) => setState(() => _localPersonal = valor),
            )
          else if (_cuentas.isEmpty)
            FormularioCorreoUpsa(
              controlador: _registro,
              esValido: _registroCompleto,
              digitos: _digitos,
              alCambiar: (valor) => setState(
                () => _digitos = valor.replaceAll(RegExp(r'\D'), ''),
              ),
            ),
        ],
        if (_error case final String mensaje) ...[
          const SizedBox(height: 12),
          Text(
            mensaje,
            textAlign: TextAlign.center,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ],
        if (_aviso case final String mensaje) ...[
          const SizedBox(height: 12),
          Text(
            mensaje,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Theme.of(context).textTheme.bodyMedium?.color,
              height: 1.35,
            ),
          ),
        ],
        const SizedBox(height: 14),
        if (_esperandoCodigo || _cuentas.isEmpty)
          BotonAccesoCorreo(
            habilitado: _esperandoCodigo
                ? _codigoCompleto
                : _modoPersonal
                ? _correoPersonalValido
                : _registroCompleto,
            cargando: _cargando,
            texto: _esperandoCodigo
                ? 'Verificar e ingresar'
                : _accesoDirecto
                ? 'Ingresar'
                : 'Enviarme el código',
            icono: _esperandoCodigo
                ? Icons.login_rounded
                : _accesoDirecto
                ? Icons.login_rounded
                : Icons.mark_email_unread_outlined,
            alPresionar: _esperandoCodigo ? _verificar : _pedirCodigo,
          ),
        if (_esperandoCodigo) ...[
          const SizedBox(height: 4),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              TextButton(
                onPressed: _cargando ? null : _volverAlCorreo,
                child: const Text('Cambiar de cuenta'),
              ),
              TextButton(
                onPressed: _cargando || _esperaReenvio > 0
                    ? null
                    : () => _pedirCodigo(_correoPendiente),
                child: Text(
                  _esperaReenvio > 0
                      ? 'Reenviar en ${_esperaReenvio}s'
                      : 'Reenviar código',
                ),
              ),
            ],
          ),
        ],
        if (!_esperandoCodigo && _cuentas.isEmpty) ...[
          const SizedBox(height: 4),
          Center(
            child: TextButton(
              onPressed: _cargando
                  ? null
                  : () => setState(() {
                      _modoPersonal = !_modoPersonal;
                      _error = null;
                    }),
              child: Text(
                _modoPersonal
                    ? '¿Eres estudiante o egresado? Entra con tu número de '
                          'registro'
                    : '¿Eres docente o personal de la UPSA? Entra con tu '
                          'correo',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ],
        const SizedBox(height: 18),
        const MensajeAccesoExclusivo(),
        const SizedBox(height: 24),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, restricciones) {
          final escritorio = restricciones.maxWidth >= 900;
          return Stack(
            children: [
              const _FormasDecorativas(),
              if (escritorio) ...[
                Positioned(
                  top: 25,
                  left: 0,
                  right: 0,
                  child: _BuhosAnimados(ancho: restricciones.maxWidth),
                ),
                Positioned(top: 18, left: 40, right: 40, child: _marca()),
                Positioned(
                  left: restricciones.maxWidth * .07,
                  top: restricciones.maxHeight * .24,
                  width: (restricciones.maxWidth * .38).clamp(430, 560),
                  bottom: 16,
                  child: SingleChildScrollView(
                    child: _contenidoAcceso(escritorio: true),
                  ),
                ),
              ] else
                SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: restricciones.maxHeight,
                      maxWidth: double.infinity,
                    ),
                    child: Center(
                      child: SizedBox(
                        width: 430,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              height: 25,
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  Positioned(
                                    left: 0,
                                    top: -30,
                                    child: _marca(),
                                  ),
                                ],
                              ),
                            ),
                            _BuhosAnimados(ancho: restricciones.maxWidth),
                            const SizedBox(height: 4),
                            _contenidoAcceso(escritorio: false),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    ),
  );
}

/// Búhos de bienvenida sobre una rama que cruza la pantalla de lado a lado.
///
/// Se mide por el ancho, nunca por el alto ni con desplazamientos en pixeles.
/// Un `Offset` fijo cuadra solo en el telefono donde se probo: en el resto la
/// escena sale corrida y con un buho cortado. Y salir del alto disponible
/// hace que abrir el teclado encoja la pantalla, achique la animacion y todo
/// el formulario de un salto.
class _BuhosAnimados extends StatelessWidget {
  const _BuhosAnimados({required this.ancho});

  /// Ancho completo de la pantalla, sin el padding del formulario.
  final double ancho;

  // ================================================================
  // MODIFICA SOLAMENTE ESTOS TRES VALORES
  // ================================================================
  // Tamaño: 1.0 normal, 1.5 más grande, 0.7 más pequeño.
  static double tamanoBuhos = 0.7;

  // El archivo Lottie tiene espacio transparente después de la rama.
  // Este porcentaje lo saca fuera de pantalla para que la punta negra sea
  // la que toque la pared. Es proporcional y funciona igual en móvil y PC.
  static double compensacionBordeDerecho = 0.15;

  // Posición: negativo mueve hacia arriba; positivo, hacia abajo.
  static double posicionVerticalBuhos = 0;

  /// La rama no llega a los bordes de su propio lienzo, asi que a tamaño
  /// exacto termina antes que la pantalla y parece un palo flotando.
  /// Ampliarla y recortar hace que las puntas salgan por los costados en
  /// cualquier ancho, que es como se lee una rama de verdad. El escalado va
  /// desde el centro, asi que aleja las dos puntas por igual.
  /// Banda visible del lienzo: recorta el aire de arriba y abajo para que la
  /// escena no se coma media pantalla en telefonos angostos.
  static const _proporcionAlto = .38;

  @override
  Widget build(BuildContext context) {
    final alto = ancho * _proporcionAlto;

    return IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          child: SizedBox(
            height: alto,
            // El formulario lleva padding lateral y un ancho maximo; la rama
            // no debe respetarlos, o volveria a terminar antes del borde.
            child: OverflowBox(
              // El formulario mide como máximo 430 px y está centrado. El
              // lienzo, en cambio, mide todo el viewport: centrarlo aquí hace
              // que sus bordes coincidan con las paredes reales de pantalla.
              alignment: Alignment.center,
              minWidth: ancho,
              maxWidth: ancho,
              minHeight: alto,
              maxHeight: alto,
              child: SizedBox(
                width: ancho,
                height: alto,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Positioned(
                      // El espacio transparente del Lottie también crece o
                      // disminuye con la escala. Compensarlo con el tamaño
                      // mantiene la punta de la rama pegada al borde.
                      right: -(ancho * compensacionBordeDerecho * tamanoBuhos),
                      top: posicionVerticalBuhos,
                      width: ancho,
                      height: alto,
                      child: Transform.scale(
                        scale: tamanoBuhos,
                        alignment: Alignment.centerRight,
                        child: Lottie.asset(
                          'assets/animations/owls.json',
                          fit: BoxFit.cover,
                          repeat: true,
                          frameRate: const FrameRate(24),
                          filterQuality: FilterQuality.low,
                          backgroundLoading: true,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Manchas suaves que conservan el gran espacio en blanco de la referencia.
class _FormasDecorativas extends StatelessWidget {
  const _FormasDecorativas();

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Stack(
      children: [
        Positioned(
          top: 150,
          right: -28,
          child: Transform.rotate(angle: .24, child: _forma(context, 105, 92)),
        ),
        Positioned(
          top: 290,
          left: -36,
          child: Transform.rotate(angle: -.22, child: _forma(context, 112, 94)),
        ),
        Positioned(
          top: 355,
          right: -20,
          child: Transform.rotate(angle: .3, child: _forma(context, 92, 82)),
        ),
      ],
    ),
  );

  Widget _forma(BuildContext context, double ancho, double alto) => Container(
    width: ancho,
    height: alto,
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.primary.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(24),
    ),
  );
}

/// Confirma de forma breve a qué correo se envió el código.
///
/// Solo dice "te enviamos" cuando el servidor lo confirmo: decirlo antes
/// invitaba a salir a mirar el correo con el pedido todavia en camino.
class _AvisoCodigoEnviado extends StatelessWidget {
  const _AvisoCodigoEnviado({required this.correo, required this.titulo});

  final String correo;
  final String titulo;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);

    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.mark_email_read_outlined,
              size: 21,
              color: tema.colorScheme.primary,
            ),
            const SizedBox(width: 8),
            // En un telefono angosto parte la linea en vez de desbordarse.
            Flexible(
              child: Text(
                titulo,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: tema.textTheme.bodyMedium?.color,
                  fontSize: 16,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        // En una sola linea, achicandose si hace falta: partido quedaba
        // "...upsa.edu.b" arriba y una "o" sola abajo.
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            correo,
            maxLines: 1,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: tema.textTheme.bodyMedium?.color,
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }
}
