import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/publicidad/logica/errores_publicidad.dart';

PostgrestException _pg(String mensaje, {String code = '22023'}) =>
    PostgrestException(message: mensaje, code: code);

void main() {
  group('traducirErrorPublicidad', () {
    test('cada código de las migraciones mapea a algo distinto de "otro"', () {
      // Lo que lanzan las migraciones de Publicidad (a mano, por si el
      // archivo no está a mano en otra máquina).
      const codigos = [
        'ANUNCIADO_INVALIDO',
        'CAMPANA_AJENA',
        'CAMPANA_FINALIZADA',
        'CANTIDAD_INVALIDA',
        'CATEGORIA_INVALIDA',
        'CONCEPTO_INVALIDO',
        'CONTENIDO_NO_PERMITIDO',
        'COSTO_CAMBIO',
        'DEMASIADOS_EVENTOS',
        'DESTINO_INVALIDO',
        'ENLACE_INVALIDO',
        'EVENTOS_INVALIDOS',
        'FORMATO_INVALIDO',
        'FUERA_DE_HORARIO',
        'HORAS_INVALIDAS',
        'HORAS_REPETIDAS',
        'HORA_LLENA:11',
        'HORA_PASADA',
        'HORA_YA_CONTRATADA',
        'LOCAL_AJENO',
        'LOCAL_INEXISTENTE',
        'MEDIO_AJENO',
        'MEDIO_INVALIDO',
        'MOTIVO_INVALIDO',
        'NOMBRE_INVALIDO',
        'NO_AUTENTICADO',
        'PAUSA_INVALIDA',
        'PRODUCTO_AJENO',
        'PRODUCTO_NO_DISPONIBLE',
        'SALDO_INSUFICIENTE',
        'SIN_HORAS',
        'TARIFA_INEXISTENTE',
      ];
      for (final c in codigos) {
        final e = traducirErrorPublicidad(_pg(c));
        expect(e.problema, isNot(ProblemaPublicidad.otro), reason: c);
      }
    });

    test('todo código que lanzan las migraciones de Publicidad se conoce', () {
      final carpeta = Directory('../Backend/supabase/migrations');
      if (!carpeta.existsSync()) {
        markTestSkipped('No están las migraciones en esta máquina.');
        return;
      }
      final patron = RegExp(r"raise exception '([A-Z][A-Z_]+)[':]");
      const ajenos = {'FALLO', 'PRUEBAS_OK', 'CODIGO'};
      final encontrados = <String>{};
      for (final f in carpeta.listSync().whereType<File>()) {
        final nombre = f.uri.pathSegments.last;
        if (!nombre.startsWith('20261203130500_') &&
            !nombre.startsWith('20261203130600_') &&
            !nombre.startsWith('20261203130700_')) {
          continue;
        }
        for (final m in patron.allMatches(f.readAsStringSync())) {
          encontrados.add(m.group(1)!);
        }
      }
      encontrados.removeAll(ajenos);
      expect(encontrados, isNotEmpty);
      final sinTraducir = encontrados.difference(
        codigosConocidosPublicidad.toSet(),
      );
      expect(sinTraducir, isEmpty, reason: 'Falta traducir: $sinTraducir');
    });

    test('HORA_LLENA:11 da la hora 11 y lo dice', () {
      final e = traducirErrorPublicidad(_pg('HORA_LLENA:11'));
      expect(e.problema, ProblemaPublicidad.horaLlena);
      expect(e.hora, 11);
      expect(e.texto, contains('11:00'));
      expect(e.problema.reasignarHoras, isTrue);
      expect(e.problema.refrescarEstado, isTrue);
    });

    test('HORA_LLENA:9 se escribe con dos cifras', () {
      final e = traducirErrorPublicidad(_pg('HORA_LLENA:9'));
      expect(e.hora, 9);
      expect(e.texto, contains('09:00'));
    });

    test('HORA_LLENA sin hora usa el texto general', () {
      final e = traducirErrorPublicidad(_pg('HORA_LLENA'));
      expect(e.hora, isNull);
      expect(e.texto, ProblemaPublicidad.horaLlena.texto);
    });

    test('el código se compara exacto: uno parecido no cuenta', () {
      expect(
        traducirErrorPublicidad(_pg('SALDO_INSUFICIENTES')).problema,
        ProblemaPublicidad.otro,
      );
      expect(
        traducirErrorPublicidad(_pg('saldo_insuficiente')).problema,
        ProblemaPublicidad.otro,
      );
    });

    test('lo desconocido nunca se muestra tal cual', () {
      final e = traducirErrorPublicidad(
        _pg('relation "x" does not exist', code: '42P01'),
      );
      expect(e.problema, ProblemaPublicidad.otro);
      expect(e.texto, 'No se pudo. Intenta de nuevo.');
      expect(e.texto, isNot(contains('relation')));
    });

    test('los textos de las reglas de negocio', () {
      String texto(String c) => traducirErrorPublicidad(_pg(c)).texto;
      expect(texto('HORA_YA_CONTRATADA'), 'Ya tienes un anuncio a esa hora.');
      expect(texto('HORA_PASADA'), 'Una de las horas ya empezó.');
      expect(texto('FUERA_DE_HORARIO'), 'El horario de publicidad cambió.');
      expect(
        texto('ENLACE_INVALIDO'),
        'Usa una dirección https completa, como '
        'https://instagram.com/tu_local.',
      );
      expect(
        texto('PRODUCTO_AJENO'),
        'Ese producto ya no está a la venta. Elige otro o lleva a tu local.',
      );
      expect(texto('PRODUCTO_NO_DISPONIBLE'), texto('PRODUCTO_AJENO'));
      expect(
        texto('MEDIO_AJENO'),
        'No pudimos guardar la foto. Vuelve a intentarlo.',
      );
      expect(texto('MEDIO_INVALIDO'), texto('MEDIO_AJENO'));
      expect(
        texto('CATEGORIA_INVALIDA'),
        'Actualizamos las categorías. Revisa qué anuncias.',
      );
      expect(
        texto('CONTENIDO_NO_PERMITIDO'),
        'El nombre o lo que anuncias tiene palabras no permitidas.',
      );
      expect(texto('CAMPANA_FINALIZADA'), 'Esta campaña ya terminó.');
      expect(texto('CAMPANA_AJENA'), 'Este local no es tuyo o está cerrado.');
      expect(texto('LOCAL_AJENO'), texto('CAMPANA_AJENA'));
      expect(texto('FORMATO_INVALIDO'), 'Publicidad no está disponible ahora.');
      expect(texto('TARIFA_INEXISTENTE'), texto('FORMATO_INVALIDO'));
    });

    test('qué hay que hacer después de cada rechazo', () {
      ProblemaPublicidad p(String c) =>
          traducirErrorPublicidad(_pg(c)).problema;
      expect(p('COSTO_CAMBIO').recargarCatalogo, isTrue);
      expect(p('CATEGORIA_INVALIDA').recargarCatalogo, isTrue);
      expect(p('FUERA_DE_HORARIO').recargarCatalogo, isTrue);
      expect(p('FUERA_DE_HORARIO').reasignarHoras, isTrue);
      expect(p('HORA_YA_CONTRATADA').reasignarHoras, isTrue);
      expect(p('HORA_PASADA').reasignarHoras, isTrue);
      expect(p('SALDO_INSUFICIENTE').refrescarEstado, isTrue);
      expect(p('SALDO_INSUFICIENTE').ofrecePedirCreditos, isTrue);
      expect(p('CAMPANA_FINALIZADA').refrescarEstado, isTrue);
      expect(p('MEDIO_AJENO').resubirMedio, isTrue);
      expect(p('MEDIO_INVALIDO').resubirMedio, isTrue);
      expect(p('ENLACE_INVALIDO').recargarCatalogo, isFalse);
    });

    test('EVENTOS_INVALIDOS y DEMASIADOS_EVENTOS nunca se muestran', () {
      for (final c in ['EVENTOS_INVALIDOS', 'DEMASIADOS_EVENTOS']) {
        final e = traducirErrorPublicidad(_pg(c));
        expect(e.problema, ProblemaPublicidad.silencioso);
        expect(e.texto, isEmpty);
      }
    });

    test('SIN_HORAS y compañía son errores de la app, no del usuario', () {
      for (final c in [
        'SIN_HORAS',
        'HORAS_INVALIDAS',
        'HORAS_REPETIDAS',
        'DESTINO_INVALIDO',
        'PAUSA_INVALIDA',
      ]) {
        expect(
          traducirErrorPublicidad(_pg(c)).problema,
          ProblemaPublicidad.errorDeLaApp,
          reason: c,
        );
      }
    });

    test('la sesión vencida sale de varios caminos', () {
      expect(
        traducirErrorPublicidad(_pg('NO_AUTENTICADO', code: '42501')).problema,
        ProblemaPublicidad.sesionVencida,
      );
      expect(
        traducirErrorPublicidad(_pg('lo que sea', code: 'PGRST301')).problema,
        ProblemaPublicidad.sesionVencida,
      );
      expect(
        traducirErrorPublicidad(_pg('lo que sea', code: 'PGRST303')).problema,
        ProblemaPublicidad.sesionVencida,
      );
      expect(
        traducirErrorPublicidad(_pg('JWT expired', code: '401')).problema,
        ProblemaPublicidad.sesionVencida,
      );
      expect(
        traducirErrorPublicidad(const AuthException('no')).problema,
        ProblemaPublicidad.sesionVencida,
      );
    });

    test(
      'función inexistente o sin permiso: Publicidad no está disponible',
      () {
        expect(
          traducirErrorPublicidad(
            _pg('Could not find the function', code: 'PGRST202'),
          ).problema,
          ProblemaPublicidad.noDisponible,
        );
        final sinPermiso = traducirErrorPublicidad(
          _pg(
            'permission denied for function publicidad_catalogo',
            code: '42501',
          ),
        );
        expect(sinPermiso.problema, ProblemaPublicidad.noDisponible);
        expect(
          sinPermiso.texto,
          'Publicidad no está disponible. Actualiza la app.',
        );
      },
    );

    test('sin red y tiempo agotado: Sin conexión', () {
      expect(
        traducirErrorPublicidad(TimeoutException('tarda')).problema,
        ProblemaPublicidad.sinConexion,
      );
      expect(
        traducirErrorPublicidad(const SocketException('sin red')).problema,
        ProblemaPublicidad.sinConexion,
      );
      expect(
        traducirErrorPublicidad(Exception('Failed to fetch')).problema,
        ProblemaPublicidad.sinConexion,
      );
      expect(
        traducirErrorPublicidad(Exception('algo raro')).problema,
        ProblemaPublicidad.otro,
      );
    });

    test('Storage: foto pesada, tipo y sesión', () {
      expect(
        traducirErrorPublicidad(
          const StorageException(
            'The object exceeded the maximum allowed size',
            statusCode: '413',
          ),
        ).problema,
        ProblemaPublicidad.fotoPesada,
      );
      expect(
        traducirErrorPublicidad(
          const StorageException(
            'mime type image/gif is not supported',
            error: 'invalid_mime_type',
            statusCode: '415',
          ),
        ).problema,
        ProblemaPublicidad.fotoTipo,
      );
      expect(
        traducirErrorPublicidad(
          const StorageException('Unauthorized', statusCode: '403'),
        ).problema,
        ProblemaPublicidad.sesionVencida,
      );
      expect(
        traducirErrorPublicidad(
          const StorageException('boom', statusCode: '500'),
        ).problema,
        ProblemaPublicidad.otro,
      );
    });

    test('esDeNegocio: lo del servidor sí, lo de la red no', () {
      expect(
        traducirErrorPublicidad(_pg('SALDO_INSUFICIENTE')).esDeNegocio,
        isTrue,
      );
      expect(
        traducirErrorPublicidad(TimeoutException('x')).esDeNegocio,
        isFalse,
      );
      expect(
        traducirErrorPublicidad(TimeoutException('x')).esDeConexion,
        isTrue,
      );
    });

    test('un FalloPublicidad se traduce a sí mismo', () {
      const e = ErrorPublicidad(
        ProblemaPublicidad.saldoInsuficiente,
        detalle: 'Te faltan 5 créditos.',
      );
      final t = traducirErrorPublicidad(const FalloPublicidad(e));
      expect(t.texto, 'Te faltan 5 créditos.');
      expect(const FalloPublicidad(e).mensaje, 'Te faltan 5 créditos.');
    });
  });
}
