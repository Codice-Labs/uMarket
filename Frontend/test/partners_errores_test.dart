import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/logica/errores_partners.dart';
import 'package:upsa_eat/funcionalidades/herramientas_comerciales/partners/modelos/problema_partners.dart';

PostgrestException _pg(String mensaje, {String? code}) =>
    PostgrestException(message: mensaje, code: code ?? '22023');

void main() {
  const generico = 'No se pudo. Intenta de nuevo.';

  group('traducir códigos del servidor', () {
    const esperados = <String, ProblemaAcuerdo>{
      'SIN_DIAS': ProblemaAcuerdo.diasFueraDeRango,
      'DIAS_INVALIDOS': ProblemaAcuerdo.diasFueraDeRango,
      'FECHAS': ProblemaAcuerdo.fechas,
      'FUERA_DE_HORARIO': ProblemaAcuerdo.fueraDeHorario,
      'HORARIO_INVALIDO': ProblemaAcuerdo.fueraDeHorario,
      'CHOCA': ProblemaAcuerdo.choca,
      'NO_ES_PARTNER': ProblemaAcuerdo.noEsPartner,
      'INICIO_PASADO': ProblemaAcuerdo.inicioPasado,
      'ES_TU_LOCAL': ProblemaAcuerdo.esTuLocal,
      'LOCAL_AJENO': ProblemaAcuerdo.localAjeno,
      'DEMASIADAS_INVITACIONES': ProblemaAcuerdo.demasiadasInvitaciones,
      'VENCIDA': ProblemaAcuerdo.vencida,
      'ESTADO_INVALIDO': ProblemaAcuerdo.estadoInvalido,
      'ACUERDO_INEXISTENTE': ProblemaAcuerdo.sinPermiso,
      'SIN_PERMISO': ProblemaAcuerdo.sinPermiso,
      'NO_PARTICIPAS': ProblemaAcuerdo.sinPermiso,
      'PAGO_INVALIDO': ProblemaAcuerdo.pagoInvalido,
      'SOLO_ESTUDIANTES': ProblemaAcuerdo.soloEstudiantes,
      'REGISTRO_INCOMPLETO': ProblemaAcuerdo.registroIncompleto,
      'FOTO_INVALIDA': ProblemaAcuerdo.fotoInvalida,
      'CONTENIDO_NO_PERMITIDO': ProblemaAcuerdo.contenidoNoPermitido,
      'PRESENTACION_INVALIDA': ProblemaAcuerdo.presentacionInvalida,
      'EXPERIENCIA_INVALIDA': ProblemaAcuerdo.experienciaInvalida,
      'OTRAS_INVALIDAS': ProblemaAcuerdo.otrasInvalidas,
      'HABILIDADES_INVALIDAS': ProblemaAcuerdo.habilidadesInvalidas,
      'SIN_DISPONIBILIDAD': ProblemaAcuerdo.sinDisponibilidad,
      'DISPONIBILIDAD_INVALIDA': ProblemaAcuerdo.sinDisponibilidad,
      'DISPONIBILIDAD_COMPROMETIDA': ProblemaAcuerdo.disponibilidadComprometida,
      'NO_INSCRITO': ProblemaAcuerdo.noInscrito,
      'TIENE_ACUERDOS_VIGENTES': ProblemaAcuerdo.tieneAcuerdosVigentes,
      'DEMASIADAS_CONVERSACIONES': ProblemaAcuerdo.demasiadasConversaciones,
      'MENSAJE_VACIO': ProblemaAcuerdo.mensajeVacio,
      'MENSAJE_MUY_LARGO': ProblemaAcuerdo.mensajeMuyLargo,
      'SIN_ACUERDO_HOY': ProblemaAcuerdo.sinAcuerdoHoy,
      'JORNADA_CERRADA': ProblemaAcuerdo.jornadaCerrada,
      'JORNADA_INEXISTENTE': ProblemaAcuerdo.jornadaInexistente,
      'ITEMS_INVALIDOS': ProblemaAcuerdo.itemsInvalidos,
      'PRODUCTO_AJENO': ProblemaAcuerdo.productoNoDisponible,
      'PRODUCTO_INEXISTENTE': ProblemaAcuerdo.productoNoDisponible,
      'SIN_UNIDADES': ProblemaAcuerdo.sinUnidades,
      'CANTIDAD_INVALIDA': ProblemaAcuerdo.cantidadInvalida,
      'METODO_INVALIDO': ProblemaAcuerdo.metodoInvalido,
      'CONTADO_INVALIDO': ProblemaAcuerdo.contadoInvalido,
      'JORNADA_ABIERTA': ProblemaAcuerdo.jornadaAbierta,
      'VALORACION_VENCIDA': ProblemaAcuerdo.valoracionVencida,
      'VALORACION_INVALIDA': ProblemaAcuerdo.valoracionInvalida,
      'YA_VALORADA': ProblemaAcuerdo.yaValorada,
      'NO_AUTENTICADO': ProblemaAcuerdo.sesionVencida,
    };

    test('cada código da su problema y un texto distinto del genérico', () {
      for (final e in esperados.entries) {
        final r = traducirErrorPartners(_pg(e.key, code: '42501'));
        expect(r.problema, e.value, reason: e.key);
        expect(r.texto, isNot(generico), reason: e.key);
        expect(r.texto, isNotEmpty, reason: e.key);
      }
      // Y la tabla del código no tiene códigos de más ni de menos.
      expect(codigosConocidosPartners.toSet(), esperados.keys.toSet());
    });

    test('los códigos de las migraciones están todos traducidos', () {
      // Se leen de las migraciones reales: si el backend suma un error
      // nuevo, esta prueba avisa antes de que la app muestre el genérico.
      final carpeta = Directory('../Backend/supabase/migrations');
      if (!carpeta.existsSync()) {
        markTestSkipped('No está la carpeta del backend.');
        return;
      }
      const migraciones = [
        '20261203130200_partners.sql',
        '20261203130300_partners_chat.sql',
        '20261203130400_partners_jornadas.sql',
        '20261204120000_partners_baja_retiro_y_historial.sql',
      ];
      // Los de las pruebas de las propias migraciones y los que solo ve un
      // administrador o la capa interna.
      const noSeMuestran = {
        'CODIGO',
        'FALLO',
        'N',
        'PRUEBAS_OK',
        'SOLO_ADMINISTRADORES',
        'DEMASIADOS_LOCALES',
      };
      final patron = RegExp(r"raise exception '([A-Z_]+)");
      final codigos = <String>{};
      for (final nombre in migraciones) {
        final archivo = File('${carpeta.path}/$nombre');
        if (!archivo.existsSync()) continue;
        codigos.addAll(
          patron.allMatches(archivo.readAsStringSync()).map((m) => m.group(1)!),
        );
      }
      expect(codigos, isNotEmpty);
      final sinTraducir = [
        for (final c in codigos)
          if (!noSeMuestran.contains(c) &&
              traducirErrorPartners(_pg(c)).problema == ProblemaAcuerdo.otro)
            c,
      ];
      expect(sinTraducir, isEmpty);
    });

    test('el código es lo que va antes del primer ":" y se compara exacto', () {
      expect(
        codigoDeMensaje('STOCK_INSUFICIENTE: quedan 3'),
        'STOCK_INSUFICIENTE',
      );
      expect(codigoDeMensaje('CHOCA'), 'CHOCA');
      // Un mensaje que solo contiene el código no cuenta.
      expect(
        traducirErrorPartners(_pg('error: CHOCA')).problema,
        ProblemaAcuerdo.otro,
      );
      expect(
        traducirErrorPartners(_pg('choca')).problema,
        ProblemaAcuerdo.otro,
      );
    });

    test('el stock dice cuántas quedan', () {
      final r = traducirErrorPartners(
        _pg('STOCK_INSUFICIENTE: quedan 3', code: '22023'),
      );
      expect(r.problema, ProblemaAcuerdo.stockInsuficiente);
      expect(r.texto, 'Solo te quedan 3.');
      expect(r.problema.recargar, isTrue);
    });

    test('SIN_PERMISO al vender es la ventana de la jornada', () {
      final r = traducirErrorPartners(_pg('SIN_PERMISO'), alVender: true);
      expect(r.problema, ProblemaAcuerdo.ventaFueraDeHora);
      expect(r.texto, contains('media hora antes'));
      expect(
        traducirErrorPartners(_pg('SIN_PERMISO')).problema,
        ProblemaAcuerdo.sinPermiso,
      );
    });

    test('un estado que ya cambió pide recargar', () {
      expect(ProblemaAcuerdo.estadoInvalido.recargar, isTrue);
      expect(ProblemaAcuerdo.sinUnidades.recargar, isTrue);
      expect(ProblemaAcuerdo.choca.recargar, isFalse);
    });
  });

  group('infraestructura', () {
    test('función que no existe: Partners aún no está disponible', () {
      final r = traducirErrorPartners(
        _pg('Could not find the function', code: 'PGRST202'),
      );
      expect(r.problema, ProblemaAcuerdo.noDisponible);
      expect(r.texto, 'Partners aún no está disponible.');
      expect(r.esDeInfraestructura, isTrue);
    });

    test('sesión vencida: JWT o NO_AUTENTICADO', () {
      for (final e in [
        _pg('JWT expired', code: 'PGRST301'),
        _pg('JWT expired'),
        _pg('NO_AUTENTICADO', code: '42501'),
        const AuthException('sesión', statusCode: '401'),
      ]) {
        final r = traducirErrorPartners(e);
        expect(r.problema, ProblemaAcuerdo.sesionVencida, reason: '$e');
        expect(r.esDeInfraestructura, isTrue);
      }
    });

    test('sin red: socket, timeout y "Failed to fetch"', () {
      for (final e in <Object>[
        const SocketException('sin red'),
        TimeoutException('lento'),
        Exception('ClientException: Failed to fetch'),
      ]) {
        final r = traducirErrorPartners(e);
        expect(r.problema, ProblemaAcuerdo.sinConexion, reason: '$e');
        expect(r.esDeInfraestructura, isTrue);
      }
    });

    test('lo desconocido nunca se muestra tal cual', () {
      final r = traducirErrorPartners(StateError('detalle técnico'));
      expect(r.problema, ProblemaAcuerdo.otro);
      expect(r.texto, generico);
      expect(r.texto, isNot(contains('técnico')));
      expect(traducirErrorPartners(_pg('INVENTADO: algo')).texto, generico);
    });

    test('los conocidos se devuelven, no son de infraestructura', () {
      expect(traducirErrorPartners(_pg('CHOCA')).esDeInfraestructura, isFalse);
    });

    test('un FalloPartners ya traducido pasa tal cual', () {
      const f = FalloPartners(ErrorPartners(ProblemaAcuerdo.sinConexion));
      expect(traducirErrorPartners(f).problema, ProblemaAcuerdo.sinConexion);
      expect(f.mensaje, ProblemaAcuerdo.sinConexion.texto);
    });
  });
}
