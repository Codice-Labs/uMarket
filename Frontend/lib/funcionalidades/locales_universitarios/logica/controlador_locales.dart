import 'package:flutter/foundation.dart';

import '../../../elementos_compartidos/tiempo_real/escucha_tabla.dart';
import '../../inicio_marketplace/datos/repositorio_inicio_marketplace.dart';
import '../../inicio_marketplace/modelos/categoria_marketplace.dart';
import '../../inicio_marketplace/modelos/local_universitario.dart';

/// Catalogo de negocios del campus.
///
/// Vive aparte del feed del inicio: ahi se mezclan publicaciones sueltas de
/// todos, y aqui se listan los negocios para entrar a ver su catalogo.
class ControladorLocales extends ChangeNotifier {
  ControladorLocales([
    this._repositorio = const RepositorioInicioMarketplace(),
  ]);

  final RepositorioInicioMarketplace _repositorio;

  List<LocalUniversitario> locales = const [];
  List<CategoriaMarketplace> categorias = const [];
  String categoriaId = 'todas';
  String busqueda = '';
  bool soloDestacados = false;
  bool cargando = true;
  String? error;

  List<LocalUniversitario> _todos = const [];

  /// Catálogo base para el panel flotante del buscador.
  List<LocalUniversitario> get catalogoCompleto =>
      List.unmodifiable(_todos.where((local) => !local.esPersonal));

  /// Cada visita a un local tambien cambia `stores` (su contador), asi que
  /// los avisos se juntan: los numeros se ponen al dia igual, sin redibujar
  /// la lista por cada persona que entra a un local.
  late final _escucha = EscuchaTabla(
    tabla: 'stores',
    alCambiar: _recargarEnSilencio,
    minimoEntreAvisos: const Duration(seconds: 8),
  );

  void iniciarTiempoReal() => _escucha.iniciar();

  @override
  void dispose() {
    _escucha.detener();
    super.dispose();
  }

  Future<void> cargar() async {
    cargando = true;
    error = null;
    notifyListeners();
    final esperaVisual = Future<void>.delayed(
      const Duration(milliseconds: 900),
    );

    try {
      categorias = await _repositorio.obtenerCategorias();
      _todos = await _repositorio.obtenerLocales();
      locales = _filtrar();
    } catch (_) {
      error = 'No se pudieron cargar los locales.';
    } finally {
      await esperaVisual;
      cargando = false;
      notifyListeners();
    }
  }

  Future<void> _recargarEnSilencio() async {
    try {
      _todos = await _repositorio.obtenerLocales();
      locales = _filtrar();
      notifyListeners();
    } catch (_) {
      // Se reintenta en el siguiente evento o sondeo.
    }
  }

  void seleccionarCategoria(String valor) {
    soloDestacados = false;
    categoriaId = valor;
    locales = _filtrar();
    notifyListeners();
  }

  void buscar(String texto) {
    soloDestacados = false;
    busqueda = texto.trim().toLowerCase();
    locales = _filtrar();
    notifyListeners();
  }

  void mostrarSoloDestacados() {
    if (_todos.isEmpty && locales.isNotEmpty) _todos = List.of(locales);
    soloDestacados = true;
    categoriaId = 'todas';
    busqueda = '';
    locales = _filtrar();
    notifyListeners();
  }

  void mostrarTodos() {
    soloDestacados = false;
    categoriaId = 'todas';
    busqueda = '';
    locales = _filtrar();
    notifyListeners();
  }

  /// Mantiene el catálogo de diseño sincronizado con el local recién creado.
  ///
  /// En producción los eventos de Supabase recargan esta información. En el
  /// modo local no existe ese evento, así que se replica aquí explícitamente.
  void actualizarLocalDePrueba(LocalUniversitario local) {
    _todos = [local, ..._todos.where((existente) => existente.id != local.id)];
    locales = _filtrar();
    notifyListeners();
  }

  /// Retira inmediatamente un negocio que acaba de cerrarse en este cliente.
  /// La recarga de Supabase lo confirma después, pero la interfaz no conserva
  /// una tarjeta obsoleta mientras llega el evento en tiempo real.
  void quitarLocal(String localId) {
    _todos = _todos.where((local) => local.id != localId).toList();
    locales = _filtrar();
    notifyListeners();
  }

  List<LocalUniversitario> _filtrar() {
    final resultado = _todos.where((local) {
      // Los espacios personales no son negocios: quedan fuera de esta seccion,
      // aunque sus publicaciones si aparecen en el inicio.
      if (local.esPersonal) return false;

      final coincideCategoria =
          categoriaId == 'todas' || local.categoriaId == categoriaId;
      final coincideTexto =
          busqueda.isEmpty ||
          local.nombre.toLowerCase().contains(busqueda) ||
          local.descripcion.toLowerCase().contains(busqueda);

      return coincideCategoria && coincideTexto;
    }).toList();

    if (!soloDestacados) return resultado;
    resultado.sort((a, b) => b.vistas.compareTo(a.vistas));
    return resultado.take(8).toList(growable: false);
  }
}
