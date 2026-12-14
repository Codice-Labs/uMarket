/// Posiciones de la barra inferior y de las páginas del PageView.
///
/// Hay dos numeraciones y conviene no confundirlas:
///
/// * El **índice** es el de la barra y el del `ControladorNavegacionPrincipal`:
///   -1 es la cámara (que no está en la barra) y 0 a 4 son los cinco botones,
///   de izquierda a derecha. [publicar] ocupa el centro pero no es una
///   sección: abre la hoja de publicar y nunca queda seleccionado.
/// * La **página** es la del PageView: 0 es la cámara y 1 a 4 son las cuatro
///   secciones reales. Como Publicar no es página, el PageView no tiene hueco
///   donde está ese botón y al deslizar se salta solo.
abstract final class IndicesNavegacion {
  static const camara = -1;
  static const inicio = 0;
  static const locales = 1;
  static const publicar = 2;
  static const partners = 3;
  static const perfil = 4;

  /// Botones de la barra, contando Publicar.
  static const botones = 5;

  /// Secciones con página propia (Inicio, Locales, Partners y Perfil).
  static const secciones = 4;

  /// Página del PageView que corresponde a un índice de la barra.
  static int paginaDeIndice(int indice) => indice < 0
      ? 0
      : indice >= partners
      ? indice
      : indice + 1;

  /// Índice de la barra que corresponde a una página del PageView.
  static int indiceDePagina(int pagina) => pagina == 0
      ? camara
      : pagina <= 2
      ? pagina - 1
      : pagina;

  /// De la posición fraccionaria del PageView (1,0 = Inicio, 2,0 = Locales...)
  /// a la de las cuatro secciones: 0,0 = Inicio ... 3,0 = Perfil. La cámara,
  /// que queda a la izquierda de Inicio, se queda en 0 porque la barra se
  /// retira al llegar a ella.
  static double seccionFraccionaria(double pagina) =>
      (pagina - 1).clamp(0, secciones - 1).toDouble();
}
