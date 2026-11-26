import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../configuracion_aplicacion/configuracion_tema.dart';
import '../../../elementos_compartidos/sesion/sesion_usuario.dart';
import '../../directorio_proveedores/datos/repositorio_directorio.dart';
import '../../directorio_proveedores/diseno/opcion_directorio_proveedores.dart';
import '../../directorio_proveedores/diseno/opcion_solicitudes_egresado.dart';
import '../../instalacion_app/diseno/opcion_instalar_app.dart';
import '../../instalacion_app/logica/controlador_instalacion.dart';
import '../diseno/opcion_chats.dart';
import '../diseno/opcion_administrar_publicidad.dart';
import '../diseno/opcion_mis_publicaciones.dart';
import '../diseno/boton_cerrar_sesion.dart';
import '../diseno/opcion_acerca_de.dart';
import '../diseno/opcion_ayuda.dart';
import '../diseno/opcion_cuenta_institucional.dart';
import '../diseno/opcion_egresado.dart';
import '../diseno/opcion_notificaciones.dart';
import '../diseno/opcion_privacidad.dart';
import '../diseno/opcion_tema_aplicacion.dart';
import '../datos/repositorio_publicidad_admin.dart';

/// Perfil y preferencias organizados en tarjetas agrupadas.
class PantallaConfiguracionUsuario extends StatefulWidget {
  const PantallaConfiguracionUsuario({this.alCerrarSesion, super.key});

  final VoidCallback? alCerrarSesion;

  @override
  State<PantallaConfiguracionUsuario> createState() =>
      _PantallaConfiguracionUsuarioState();
}

class _PantallaConfiguracionUsuarioState
    extends State<PantallaConfiguracionUsuario> {
  /// Personal de la UPSA o admin. Lo decide el servidor.
  late final Future<({bool directorio, bool admin})> _permisos =
      _cargarPermisos();

  static Future<({bool directorio, bool admin})> _cargarPermisos() async {
    final respuestas = await Future.wait([
      const RepositorioDirectorio().puedoVerDirectorio(),
      const RepositorioPublicidadAdmin().esAdministrador(),
    ]);
    return (directorio: respuestas[0], admin: respuestas[1]);
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: ControladorInstalacion.instancia,
    builder: (context, _) {
      return ColoredBox(
        color: _colores(context).fondo,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 126),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                children: [
                  // Las opciones que no son para todos se ponen o no aqui,
                  // en vez de esconderse solas: el grupo traza una linea
                  // entre cada una, y una escondida dejaba dos seguidas.
                  ListenableBuilder(
                    listenable: SesionUsuario.instancia,
                    builder: (context, _) {
                      final perfil = SesionUsuario.instancia.perfil;
                      return _GrupoAjustes(
                        titulo: 'Cuenta',
                        opciones: [
                          const OpcionCuentaInstitucional(),
                          if (perfil != null &&
                              perfil.estadoEgresado != null &&
                              !perfil.esCuentaUpsa)
                            const OpcionEgresado(),
                          const OpcionPrivacidad(),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 22),
                  // Lo de la UPSA: el directorio para su personal y los
                  // admins, y las solicitudes de egresados para los admins.
                  FutureBuilder(
                    future: _permisos,
                    builder: (context, resultado) {
                      final permisos = resultado.data;
                      final opciones = [
                        if (permisos?.directorio ?? false)
                          const OpcionDirectorioProveedores(),
                        if (permisos?.admin ?? false)
                          const OpcionSolicitudesEgresado(),
                      ];
                      if (opciones.isEmpty) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 22),
                        child: _GrupoAjustes(
                          titulo: 'UPSA',
                          opciones: opciones,
                        ),
                      );
                    },
                  ),
                  _GrupoAjustes(
                    titulo: 'Preferencias',
                    opciones: [
                      // Volvio al menu: la pantalla existia pero se quedo
                      // sin acceso, asi que la unica forma de ver lo propio
                      // era el perfil.
                      const OpcionMisPublicaciones(),
                      const OpcionAdministrarPublicidad(),
                      const OpcionChats(),
                      const OpcionNotificaciones(),
                      if (ControladorInstalacion.instancia.disponible)
                        const OpcionInstalarApp(),
                      const OpcionTemaAplicacion(),
                      const OpcionAyuda(),
                      const OpcionAcercaDe(),
                    ],
                  ),
                  const SizedBox(height: 24),
                  BotonCerrarSesion(
                    alPresionar: () {
                      if (widget.alCerrarSesion != null) {
                        widget.alCerrarSesion?.call();
                        return;
                      }
                      Supabase.instance.client.auth.signOut();
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Blanco y negro en claro, como lo dejo Lucas; en oscuro, crema sobre el
/// grafito del tema.
({Color fondo, Color contenido}) _colores(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? (fondo: ConfiguracionTema.fondoOscuro, contenido: ConfiguracionTema.crema)
    : (fondo: Colors.white, contenido: Colors.black);

class _GrupoAjustes extends StatelessWidget {
  const _GrupoAjustes({required this.titulo, required this.opciones});

  final String titulo;
  final List<Widget> opciones;

  @override
  Widget build(BuildContext context) {
    final (:fondo, contenido: colorContenido) = _colores(context);

    final temaGrupo = Theme.of(context).copyWith(
      dividerColor: colorContenido,
      listTileTheme: ListTileThemeData(
        iconColor: colorContenido,
        textColor: colorContenido,
        titleTextStyle: TextStyle(
          color: colorContenido,
          fontSize: 17,
          fontWeight: FontWeight.w700,
        ),
        subtitleTextStyle: TextStyle(
          color: colorContenido,
          fontSize: 12,
          height: 1.2,
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 20),
        minLeadingWidth: 28,
        minTileHeight: 72,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: const WidgetStatePropertyAll(Colors.white),
        trackColor: WidgetStateProperty.resolveWith(
          (estados) => estados.contains(WidgetState.selected)
              ? ConfiguracionTema.interruptorActivo
              : ConfiguracionTema.interruptorInactivo,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 14, bottom: 10),
          child: Text(
            titulo.toUpperCase(),
            style: TextStyle(
              color: colorContenido,
              fontSize: 13,
              fontWeight: FontWeight.w800,
              letterSpacing: .7,
            ),
          ),
        ),
        Material(
          color: fondo,
          borderRadius: BorderRadius.circular(27),
          clipBehavior: Clip.antiAlias,
          child: Theme(
            data: temaGrupo,
            child: Column(
              children: [
                for (var i = 0; i < opciones.length; i++) ...[
                  IconTheme(
                    data: IconThemeData(color: colorContenido, size: 26),
                    child: opciones[i],
                  ),
                  if (i < opciones.length - 1)
                    const Divider(height: 1, indent: 68),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
