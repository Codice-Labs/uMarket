import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../elementos_compartidos/estados_aplicacion/indicador_carga.dart';
import '../diseno/selector_carrera.dart';
import '../logica/controlador_onboarding.dart';
import '../../../configuracion_aplicacion/configuracion_tema.dart';

/// Completa nombre, carrera y WhatsApp antes de publicar o pedir.
class PantallaOnboarding extends StatelessWidget {
  const PantallaOnboarding({
    required this.controlador,
    required this.alCompletar,
    super.key,
  });

  final ControladorOnboarding controlador;
  final VoidCallback alCompletar;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: AnimatedBuilder(
              animation: controlador,
              builder: (context, _) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Ya casi estás',
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    controlador.esCuentaUpsa
                        ? 'Completa tu perfil del personal de la UPSA.'
                        : 'Completa tu perfil para poder publicar y pedir '
                              'dentro del campus.',
                    style: TextStyle(
                      color: context.colorTextoSuave,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 28),
                  _CampoNombre(controlador: controlador),
                  const SizedBox(height: 16),
                  // El personal no tiene carrera: pone donde trabaja.
                  if (controlador.esCuentaUpsa)
                    TextField(
                      onChanged: controlador.actualizarArea,
                      textCapitalization: TextCapitalization.sentences,
                      inputFormatters: [LengthLimitingTextInputFormatter(60)],
                      decoration: const InputDecoration(
                        labelText: 'Área o unidad',
                        hintText: 'Ej.: Incubadora de Empresas',
                        prefixIcon: Icon(Icons.account_balance_outlined),
                      ),
                    )
                  else
                    SelectorCarrera(
                      carrerasPorFacultad: controlador.carrerasPorFacultad,
                      carreraId: controlador.borrador.carreraId,
                      alSeleccionar: controlador.actualizarCarrera,
                      cargando: controlador.cargandoCarreras,
                    ),
                  const SizedBox(height: 16),
                  TextField(
                    onChanged: controlador.actualizarWhatsapp,
                    keyboardType: TextInputType.phone,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(8),
                    ],
                    decoration: InputDecoration(
                      labelText: 'WhatsApp',
                      hintText: '70012345',
                      // Bolivia: el backend antepone el 591 al guardar, para
                      // que el enlace wa.me funcione.
                      prefixText: '+591 ',
                      prefixStyle: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                      prefixIcon: Icon(Icons.chat_outlined),
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'No se muestra a nadie: los pedidos se coordinan por el '
                    'chat de la app.',
                    style: TextStyle(fontSize: 12),
                  ),
                  if (controlador.errorServidor != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      controlador.errorServidor!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                        fontSize: 12,
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  SizedBox(
                    height: 54,
                    child: FilledButton(
                      onPressed: controlador.enviando
                          ? null
                          : () async {
                              if (await controlador.enviar()) alCompletar();
                            },
                      style: FilledButton.styleFrom(
                        backgroundColor: context.colorPrincipal,
                        shape: const StadiumBorder(),
                      ),
                      child: controlador.enviando
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: IndicadorCarga(tamanio: 22),
                            )
                          : const Text('Continuar'),
                    ),
                  ),
                  // Aviso de validacion: aparece solo cuando el estudiante ya
                  // empezo a completar, para no regañar al abrir la pantalla
                  // (el nombre llega prellenado desde la cuenta institucional).
                  if ((controlador.borrador.carreraId != null ||
                          controlador.borrador.area.isNotEmpty ||
                          controlador.borrador.whatsapp.isNotEmpty) &&
                      controlador.borrador.error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      controlador.borrador.error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Nombre del estudiante.
///
/// Cuando la cuenta institucional ya lo entrega (caso normal en UPSA) se
/// muestra bloqueado: es la identidad verificada por la universidad y no
/// deberia poder falsearse en un marketplace donde la gente queda en verse.
/// Solo si Google no devolvio nombre se pide escribirlo.
class _CampoNombre extends StatelessWidget {
  const _CampoNombre({required this.controlador});

  final ControladorOnboarding controlador;

  @override
  Widget build(BuildContext context) {
    if (controlador.nombreEsEditable) {
      return TextField(
        onChanged: controlador.actualizarNombre,
        textCapitalization: TextCapitalization.words,
        decoration: InputDecoration(
          labelText: 'Nombre completo',
          // Una unidad como DABE tambien entra con su correo.
          hintText: controlador.esCuentaUpsa
              ? 'Nombre y apellido, o el de tu unidad'
              : 'Nombre y apellido',
          prefixIcon: const Icon(Icons.badge_outlined),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Solo es de solo lectura si de verdad hay un nombre detras. Al
        // entrar con codigo por correo no lo hay, y bloquear el campo
        // dejaria a la persona llamandose por su numero de registro.
        if (controlador.nombreVieneDeLaCuenta) ...[
          InputDecorator(
            decoration: InputDecoration(
              labelText: 'Nombre completo',
              prefixIcon: const Icon(Icons.badge_outlined),
              suffixIcon: Icon(
                Icons.verified_rounded,
                color: context.colorTexto,
                size: 21,
              ),
            ),
            child: Text(
              controlador.borrador.nombreCompleto,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.only(left: 20, top: 6),
            child: Text(
              'Tomado de tu cuenta institucional.',
              style: TextStyle(fontSize: 12),
            ),
          ),
        ] else ...[
          TextField(
            onChanged: controlador.actualizarNombre,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Nombre completo',
              // Decia "Como te conocen en la universidad", que es justo una
              // invitacion al apodo: alguien se registro como "MOMO".
              hintText: 'Nombre y apellido',
              prefixIcon: Icon(Icons.badge_outlined),
            ),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const Padding(
            padding: EdgeInsets.only(left: 20, top: 6),
            child: Text(
              'Tu nombre real: es con el que te van a buscar para '
              'entregarte o recibir lo que pediste. No se puede cambiar '
              'después.',
              style: TextStyle(fontSize: 12),
            ),
          ),
        ],
      ],
    );
  }
}
