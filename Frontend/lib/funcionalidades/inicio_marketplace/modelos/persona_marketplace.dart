import '../../../elementos_compartidos/imagenes/servicio_imagenes.dart';
import 'local_universitario.dart';

/// Alguien con cuenta en U market, tenga o no algo publicado.
///
/// Sale de `perfiles_publicos`, que solo deja ver lo que puede ver
/// cualquiera: nunca trae el whatsapp.
class PersonaMarketplace {
  const PersonaMarketplace({
    required this.id,
    required this.nombre,
    this.carrera = '',
    this.avatarPath,
    this.avatarEmoji = '🙂',
    this.egresado = false,
    this.muestraVistas = true,
  });

  factory PersonaMarketplace.desdeMapa(Map<String, dynamic> fila) =>
      PersonaMarketplace(
        id: fila['id'] as String,
        nombre: ((fila['full_name'] as String?) ?? '').trim(),
        carrera: (fila['career'] as String?) ?? '',
        avatarPath: fila['avatar_path'] as String?,
        avatarEmoji: switch (fila['avatar_emoji']) {
          final String emoji when emoji.trim().isNotEmpty => emoji,
          _ => '🙂',
        },
        egresado: (fila['es_egresado'] as bool?) ?? false,
        muestraVistas: (fila['show_view_count'] as bool?) ?? true,
      );

  final String id;
  final String nombre;
  final String carrera;
  final String? avatarPath;

  /// Lo que se ve en su foto mientras no suba una.
  final String avatarEmoji;

  /// Egresado verificado: lleva la insignia dorada junto al nombre.
  final bool egresado;
  final bool muestraVistas;

  String? get avatarUrl => ServicioImagenes.urlPublica(avatarPath);

  /// Su perfil publico, para quien todavia no tiene local.
  ///
  /// La pantalla del perfil es de la persona, y del local solo saca quien
  /// es: su id, su nombre, su foto y sus insignias. Sin id propio a
  /// proposito: no es un local de verdad, y el perfil pide los locales
  /// reales de la persona por su cuenta.
  LocalUniversitario comoEspacio() => LocalUniversitario(
    id: '',
    nombre: '',
    categoriaId: '',
    categoria: '',
    descripcion: '',
    calificacion: 0,
    tiempoEstimado: '',
    estaAbierto: false,
    costoEntrega: 0,
    emoji: avatarEmoji,
    colorHexadecimal: 0xFFE6E1D5,
    esPersonal: true,
    vendedorNombre: nombre,
    vendedorAvatarPath: avatarPath,
    vendedorEgresado: egresado,
    muestraVistas: muestraVistas,
    duenoId: id,
  );
}
