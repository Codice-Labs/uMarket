import 'package:flutter/material.dart';

import '../../../elementos_compartidos/imagenes/ancho_para_cubrir.dart';
import '../../../elementos_compartidos/imagenes/foto_red.dart';
import '../../../elementos_compartidos/insignias/insignia_egresado.dart';
import '../../../elementos_compartidos/insignias/insignia_pro.dart';
import '../modelos/usuario_upsa.dart';
import '../pantalla/pantalla_editar_perfil.dart';
import '../../../configuracion_aplicacion/configuracion_tema.dart';

/// Encabezado de perfil centrado de la pantalla de ajustes.
class TarjetaPerfilUsuario extends StatelessWidget {
  const TarjetaPerfilUsuario({required this.usuario, super.key});

  final UsuarioUpsa usuario;

  void _editar(BuildContext context) => Navigator.of(
    context,
  ).push(MaterialPageRoute<void>(builder: (_) => const PantallaEditarPerfil()));

  @override
  Widget build(BuildContext context) {
    final esOscuro = Theme.of(context).brightness == Brightness.dark;
    final colorTexto = esOscuro ? Color(0xFFE6E1D5) : const Color(0xFF474646);
    final textoSecundario = esOscuro
        ? const Color(0xFFBBBCA7)
        : const Color(0xFF848381);

    return Column(
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            ListenableBuilder(
              listenable: InsigniasPro.instancia,
              builder: (context, foto) => AnilloPro(
                activo: InsigniasPro.instancia.esPro(usuarioActualId()),
                grosor: 3.5,
                child: foto!,
              ),
              child: Container(
                width: 132,
                height: 132,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: esOscuro
                      ? ConfiguracionTema.superficieOscuraAlta
                      : const Color(0xFFE6E1D5),
                  shape: BoxShape.circle,
                ),
                child: switch (usuario.avatarUrl) {
                  final String url => FotoRed(
                    url: url,
                    anchoVisible: anchoVisibleCubriendo(132, 132),
                    marcador: const SizedBox.shrink(),
                    alFallar: _Inicial(usuario: usuario),
                    fundido: false,
                    calidadFiltro: FilterQuality.medium,
                  ),
                  _ => _Inicial(usuario: usuario),
                },
              ),
            ),
            Positioned(
              right: -3,
              bottom: 5,
              child: Material(
                color: esOscuro
                    ? ConfiguracionTema.superficieOscuraAlta
                    : Color(0xFFE6E1D5),
                shape: const CircleBorder(),
                elevation: 2,
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => _editar(context),
                  child: SizedBox(
                    width: 42,
                    height: 42,
                    child: Icon(
                      Icons.camera_alt_rounded,
                      size: 21,
                      color: esOscuro ? Color(0xFFE6E1D5) : colorTexto,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        NombreConInsignia(
          usuario.nombre,
          egresado: usuario.esEgresadoVerificado,
          usuarioId: usuarioActualId(),
          textAlign: TextAlign.center,
          estilo: TextStyle(
            color: colorTexto,
            fontSize: 30,
            fontWeight: FontWeight.w900,
            letterSpacing: -.8,
          ),
        ),
        const SizedBox(height: 7),
        Text(
          usuario.correo,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: textoSecundario,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (usuario.carrera.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            usuario.carrera,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: textoSecundario, fontSize: 13),
          ),
        ],
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: () => _editar(context),
          style: OutlinedButton.styleFrom(
            foregroundColor: colorTexto,
            backgroundColor: esOscuro
                ? ConfiguracionTema.superficieOscuraAlta
                : const Color(0xFFE6E1D5),
            side: BorderSide(
              color: esOscuro
                  ? ConfiguracionTema.superficieOscuraAlta
                  : const Color(0xFFE6E1D5),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
            shape: const StadiumBorder(),
          ),
          icon: const Icon(Icons.edit_outlined, size: 17),
          label: const Text(
            'Editar perfil',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }
}

class _Inicial extends StatelessWidget {
  const _Inicial({required this.usuario});

  final UsuarioUpsa usuario;

  @override
  Widget build(BuildContext context) => Center(
    child: Text(
      usuario.inicial,
      style: TextStyle(
        color: Theme.of(context).brightness == Brightness.dark
            ? Color(0xFFE6E1D5)
            : const Color(0xFF474646),
        fontSize: 54,
        fontWeight: FontWeight.w900,
      ),
    ),
  );
}
