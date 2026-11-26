import 'package:flutter/material.dart';
// SystemUiOverlayStyle vive aqui, no en material.
import 'package:flutter/services.dart' show SystemUiOverlayStyle;

/// Identidad visual terrosa y editorial de la aplicación.
///
/// La interfaz deriva de crema, gris cálido, salvia, salvia clara, grafito y
/// terracota. El azul noche identifica la cabecera, el amarillo dorado los
/// banners de búhos y el naranja coral la navegación seleccionada.
abstract final class ConfiguracionTema {
  // Paleta base
  static const Color crema = Color(0xFFE6E1D5);
  static const Color cremaSuperficie = Color(0xFFF5F4F0);
  static const Color grisCalido = Color(0xFF848381);
  static const Color salvia = Color(0xFF969A82);
  static const Color salviaClara = Color(0xFFBBBCA7);
  static const Color grafito = Color(0xFF474646);
  static const Color terracota = Color.fromARGB(255, 106, 85, 75);
  static const Color azulNoche = Color.fromARGB(255, 34, 39, 91);
  static const Color amarilloDorado = Color.fromARGB(255, 255, 168, 19);
  static const Color naranjaCoral = Color.fromRGBO(233, 80, 38, 1);
  static const Color blancoSuave = Color(0xFFF4F4F8);
  static const Color moradoPromocional = Color(0xFF4A08A1);
  static const Color interruptorActivo = Color(0xFF16A34A);
  static const Color interruptorInactivo = Color(0xFF9CA3AF);

  // Roles de marca
  static const Color primario = grafito;
  static const Color secundario = salvia;
  static const Color acento = terracota;

  // Tema claro
  static const Color texto = grafito;
  static const Color textoSecundario = grisCalido;
  static const Color superficieClara = cremaSuperficie;
  static const Color fondo = Color(0xFFFFFFFF);

  // Tema oscuro "Noche"
  //
  // Sale del azul noche del encabezado: el fondo es esa misma noche llevada
  // casi a tinta, y las tarjetas suben hacia el azul noche. Encima va el
  // crema de siempre y el naranja coral para lo activo. Con el grafito de
  // fondo (un gris medio) todo se veia apagado y generico.

  /// El fondo: azul noche casi tinta. Crema encima: 13,9:1.
  static const Color fondoOscuro = Color(0xFF11142C);

  /// Tarjetas, hojas y dialogos: un paso hacia el azul noche. Crema: 12:1.
  static const Color superficieOscura = Color(0xFF1B1F3F);

  /// Chips, campos de texto y lo que va encima de una tarjeta. Crema: 10:1.
  static const Color superficieOscuraAlta = Color(0xFF282D5A);

  /// El borde fino que separa las tarjetas del fondo.
  static const Color bordeOscuro = Color(0xFF353A6E);
  static const Color textoOscuro = crema;

  /// Letra secundaria: un gris lavanda que se lee sobre el azul (7:1).
  static const Color textoSecundarioOscuro = Color(0xFFA9ABC9);

  /// Botones principales en oscuro: crema con la letra en tinta, el reflejo
  /// del grafito con letra crema del claro.
  static const Color principalOscuro = crema;
  static const Color sobrePrincipalOscuro = fondoOscuro;

  static ThemeData get temaClaro => _construir(
    brillo: Brightness.light,
    fondoBase: fondo,
    superficie: superficieClara,
    superficieAlta: cremaSuperficie,
    colorTexto: texto,
    colorTextoSecundario: textoSecundario,
    borde: grisCalido,
    divisor: salvia,
    relleno: cremaSuperficie,
  );

  static ThemeData get temaOscuro => _construir(
    brillo: Brightness.dark,
    fondoBase: fondoOscuro,
    superficie: superficieOscura,
    superficieAlta: superficieOscuraAlta,
    colorTexto: textoOscuro,
    colorTextoSecundario: textoSecundarioOscuro,
    borde: bordeOscuro,
    divisor: bordeOscuro,
    relleno: superficieOscuraAlta,
  );

  /// Una sola definicion para ambos temas: mantenerlos separados terminaba
  /// con estilos que solo se corregian en uno de los dos.
  static ThemeData _construir({
    required Brightness brillo,
    required Color fondoBase,
    required Color superficie,
    required Color superficieAlta,
    required Color colorTexto,
    required Color colorTextoSecundario,
    required Color borde,
    required Color divisor,
    required Color relleno,
  }) {
    final esOscuro = brillo == Brightness.dark;

    return ThemeData(
      useMaterial3: true,
      brightness: brillo,
      fontFamily: 'Nunito',
      scaffoldBackgroundColor: fondoBase,
      colorScheme: ColorScheme.fromSeed(
        seedColor: primario,
        brightness: brillo,
        primary: esOscuro ? principalOscuro : primario,
        secondary: acento,
        tertiary: secundario,
        surface: superficie,
        onPrimary: esOscuro ? sobrePrincipalOscuro : crema,
        onSecondary: grafito,
        onTertiary: grafito,
        onSurface: colorTexto,
        // El terracota sobre el grafito no se leia (1,3:1): en oscuro, un
        // coral claro (4,8:1).
        error: esOscuro ? const Color(0xFFFFA08F) : terracota,
        onError: grafito,
        // En oscuro, los contenedores salen de la paleta: generados desde la
        // semilla quedaban casi negros y con tinte azul. En claro, los de
        // siempre.
        surfaceContainerLowest: esOscuro ? fondoOscuro : null,
        surfaceContainerLow: esOscuro ? superficieOscura : null,
        surfaceContainer: esOscuro ? superficieOscura : null,
        surfaceContainerHigh: esOscuro ? superficieOscuraAlta : null,
        surfaceContainerHighest: esOscuro ? superficieOscuraAlta : null,
        onSurfaceVariant: esOscuro ? textoSecundarioOscuro : null,
      ),
      textTheme: TextTheme(
        headlineLarge: TextStyle(
          color: colorTexto,
          fontWeight: FontWeight.w900,
        ),
        headlineMedium: TextStyle(
          color: colorTexto,
          fontWeight: FontWeight.w900,
        ),
        headlineSmall: TextStyle(
          color: colorTexto,
          fontWeight: FontWeight.w700,
        ),
        titleLarge: TextStyle(color: colorTexto, fontWeight: FontWeight.w700),
        titleMedium: TextStyle(color: colorTexto, fontWeight: FontWeight.w600),
        bodyLarge: TextStyle(color: colorTexto, height: 1.35),
        bodyMedium: TextStyle(color: colorTextoSecundario, height: 1.35),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: relleno,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 20,
          vertical: 18,
        ),
        hintStyle: TextStyle(color: colorTextoSecundario),
        labelStyle: TextStyle(color: colorTextoSecundario),
        border: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(24)),
          borderSide: BorderSide.none,
        ),
        enabledBorder: const OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(24)),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: const BorderRadius.all(Radius.circular(24)),
          borderSide: BorderSide(color: esOscuro ? crema : primario, width: 2),
        ),
      ),
      cardTheme: CardThemeData(
        color: superficie,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(Radius.circular(24)),
          side: BorderSide(color: borde),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: esOscuro ? principalOscuro : primario,
          foregroundColor: esOscuro ? sobrePrincipalOscuro : crema,
          disabledBackgroundColor: esOscuro ? superficieOscuraAlta : grisCalido,
          disabledForegroundColor: esOscuro ? textoSecundarioOscuro : null,
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      // La accion secundaria de un dialogo ("Descartar", "Cancelar").
      //
      // Antes era un TextButton: solo letras, sin forma, sobre el mismo fondo
      // del dialogo. Al lado del boton relleno parecia un texto y no un boton,
      // y la diferencia entre "esto confirma" y "esto se arrepiente" quedaba
      // en adivinar cual de los dos se podia tocar. Con contorno se ve que es
      // un boton y que es el secundario, con la misma forma de pildora que el
      // relleno para que los dos se lean como pareja.
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: esOscuro ? crema : grafito,
          side: BorderSide(
            color: esOscuro ? textoSecundarioOscuro : grafito,
            width: 1.2,
          ),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: superficieAlta,
        selectedColor: esOscuro ? const Color(0xFF3B4185) : salviaClara,
        side: BorderSide.none,
        shape: const StadiumBorder(),
        labelStyle: TextStyle(color: colorTexto, fontWeight: FontWeight.w600),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: superficie,
        surfaceTintColor: Colors.transparent,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: superficie,
        surfaceTintColor: Colors.transparent,
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: esOscuro ? superficieOscuraAlta : grafito,
        contentTextStyle: const TextStyle(color: crema),
        behavior: SnackBarBehavior.floating,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: fondoBase,
        foregroundColor: colorTexto,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: true,
        // Sin esto la barra de estado hereda el color del sistema y se veia
        // negra en unos telefonos y verde en otros. Los iconos se invierten
        // segun el tema para que siempre contrasten con el fondo.
        systemOverlayStyle: SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: esOscuro
              ? Brightness.light
              : Brightness.dark,
          statusBarBrightness: esOscuro ? Brightness.dark : Brightness.light,
          systemNavigationBarColor: fondoBase,
          systemNavigationBarIconBrightness: esOscuro
              ? Brightness.light
              : Brightness.dark,
        ),
        titleTextStyle: TextStyle(
          color: colorTexto,
          fontFamily: 'Nunito',
          fontSize: 17,
          fontWeight: FontWeight.w700,
        ),
      ),
      listTileTheme: ListTileThemeData(
        textColor: colorTexto,
        iconColor: esOscuro ? textoSecundarioOscuro : acento,
        subtitleTextStyle: TextStyle(color: colorTextoSecundario, fontSize: 13),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (estados) => estados.contains(WidgetState.disabled)
              ? blancoSuave.withValues(alpha: .72)
              : Colors.white,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (estados) => estados.contains(WidgetState.selected)
              ? interruptorActivo
              : interruptorInactivo,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: esOscuro ? crema : primario,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: esOscuro ? principalOscuro : primario,
        foregroundColor: esOscuro ? sobrePrincipalOscuro : crema,
        shape: const CircleBorder(),
      ),
      dividerColor: divisor,
      dividerTheme: DividerThemeData(color: divisor),
    );
  }
}

/// Los colores que cambian con el tema y que no salen solos del ThemeData.
///
/// En claro devuelven exactamente lo de siempre: el modo oscuro volvio sin
/// tocar como se ve la app en claro.
extension ColoresDelTema on BuildContext {
  bool get temaOscuro => Theme.of(this).brightness == Brightness.dark;

  /// Letra e iconos principales: grafito en claro, crema en oscuro.
  Color get colorTexto =>
      temaOscuro ? ConfiguracionTema.crema : ConfiguracionTema.grafito;

  /// Letra secundaria: gris calido en claro, lavanda en oscuro.
  Color get colorTextoSuave => temaOscuro
      ? ConfiguracionTema.textoSecundarioOscuro
      : ConfiguracionTema.grisCalido;

  /// Botones principales: grafito en claro, crema en oscuro.
  Color get colorPrincipal => temaOscuro
      ? ConfiguracionTema.principalOscuro
      : ConfiguracionTema.grafito;

  /// La letra sobre [colorPrincipal].
  Color get colorSobrePrincipal => temaOscuro
      ? ConfiguracionTema.sobrePrincipalOscuro
      : ConfiguracionTema.crema;

  /// Fondo de pantalla: blanco en claro, grafito en oscuro.
  Color get colorFondo =>
      temaOscuro ? ConfiguracionTema.fondoOscuro : ConfiguracionTema.fondo;

  /// Tarjeta sobre el fondo. En claro, la de siempre de cada pantalla.
  Color colorTarjeta([Color claro = ConfiguracionTema.cremaSuperficie]) =>
      temaOscuro ? ConfiguracionTema.superficieOscura : claro;

  /// Cualquier otro par: el de siempre y su version oscura.
  Color segunTema(Color claro, Color oscuro) => temaOscuro ? oscuro : claro;
}
