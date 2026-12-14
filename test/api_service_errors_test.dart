import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:urban_signs_app/core/config/app_config.dart';
import 'package:urban_signs_app/services/api_exception.dart';
import 'package:urban_signs_app/services/api_service.dart';
import 'package:urban_signs_app/services/preferences_service.dart';

/// Preferencias en memoria para no depender del almacenamiento del dispositivo.
class _PrefsEnMemoria implements PreferencesService {
  final Map<String, Object> datos = {};

  @override
  Future<String?> getAuthToken() async => datos['token'] as String?;
  @override
  Future<void> setAuthToken(String token) async => datos['token'] = token;
  @override
  Future<String?> getRefreshToken() async => datos['refresh'] as String?;
  @override
  Future<void> setRefreshToken(String token) async => datos['refresh'] = token;
  @override
  Future<String?> getUserEmail() async => datos['email'] as String?;
  @override
  Future<void> setUserEmail(String email) async => datos['email'] = email;
  @override
  Future<List<String>?> getUserRoles() async => datos['roles'] as List<String>?;
  @override
  Future<void> setUserRoles(List<String> roles) async => datos['roles'] = roles;
  @override
  Future<void> clearAuth() async => datos.clear();
  @override
  Future<bool> getDarkMode() async => true;
  @override
  Future<void> setDarkMode(bool value) async {}
  @override
  Future<String?> getApiBaseUrl() async => null;
  @override
  Future<void> setApiBaseUrl(String url) async {}
}

http.Response _json(
  int status,
  Object body, {
  Map<String, String> headers = const {},
}) {
  return http.Response(
    jsonEncode(body),
    status,
    headers: {'content-type': 'application/json; charset=utf-8', ...headers},
  );
}

/// Ejecuta [f] y devuelve el error lanzado (o null si no falló).
Future<Object?> _capturar(Future<Object?> Function() f) async {
  try {
    await f();
    return null;
  } catch (e) {
    return e;
  }
}

void main() {
  late _PrefsEnMemoria prefs;
  late ApiService api;

  setUp(() {
    prefs = _PrefsEnMemoria();
    api = ApiService(
      config: const AppConfig(baseUrl: 'https://api.test'),
      preferences: prefs,
    );
  });

  Future<T> conServidor<T>(
    Future<http.Response> Function(http.Request) handler,
    Future<T> Function() body,
  ) {
    return http.runWithClient(body, () => MockClient(handler));
  }

  group('login', () {
    test(
      'contraseña incorrecta muestra mensaje claro sin URL ni código HTTP',
      () async {
        final error = await conServidor(
          (_) async => _json(401, {
            'success': false,
            'message': 'Credenciales inválidas',
            'error': 'Bad credentials',
          }),
          () => _capturar(
            () => api.login(userAcces: 'x@y.com', passwordAcces: 'mala'),
          ),
        );
        expect(error, isA<ApiException>());
        final e = error as ApiException;
        expect(e.type, ApiErrorType.credencialesInvalidas);
        expect(e.message, 'Usuario o contraseña incorrectos.');
        expect(e.message.contains('http'), isFalse);
      },
    );

    test('cuenta bloqueada (423) devuelve los segundos de espera', () async {
      final error =
          await conServidor(
                (_) async => _json(
                  423,
                  {
                    'message':
                        'Cuenta bloqueada temporalmente. Intenta nuevamente en 5 minuto(s).',
                    'code': 'ACCOUNT_TEMPORARILY_LOCKED',
                    'retryAfterSeconds': 290,
                  },
                  headers: {'retry-after': '290'},
                ),
                () => _capturar(
                  () => api.login(userAcces: 'x@y.com', passwordAcces: 'mala'),
                ),
              )
              as ApiException;
      expect(error.type, ApiErrorType.cuentaBloqueada);
      expect(error.retryAfterSeconds, 290);
      expect(error.message, contains('bloqueada'));
    });

    test('sin internet muestra mensaje de conexión', () async {
      final error =
          await conServidor(
                (_) async => throw const SocketException('Failed host lookup'),
                () => _capturar(
                  () => api.login(userAcces: 'x@y.com', passwordAcces: 'a'),
                ),
              )
              as ApiException;
      expect(error.type, ApiErrorType.sinConexion);
      expect(error.message, ApiException.mensajeSinConexion);
    });

    test('error 500 no expone detalles técnicos', () async {
      final error =
          await conServidor(
                (_) async =>
                    http.Response('java.lang.NullPointerException at ...', 500),
                () => _capturar(
                  () => api.login(userAcces: 'x@y.com', passwordAcces: 'a'),
                ),
              )
              as ApiException;
      expect(error.type, ApiErrorType.servidorNoDisponible);
      expect(error.message.contains('java'), isFalse);
    });

    test('login correcto guarda token de acceso y refresh token', () async {
      await conServidor(
        (_) async => _json(
          200,
          {
            'success': true,
            'token': 'acceso-1',
            'usuario': 'taller@x.com',
            'roles': ['ROLE_TALLER'],
          },
          headers: {
            'set-cookie':
                'jwt-token=acceso-1; Max-Age=900; Path=/; HttpOnly,refresh-token=refresh-1; Max-Age=1209600; Path=/; HttpOnly',
          },
        ),
        () => api.login(userAcces: 'taller@x.com', passwordAcces: 'ok'),
      );
      expect(api.isAuthenticated, isTrue);
      expect(prefs.datos['token'], 'acceso-1');
      expect(prefs.datos['refresh'], 'refresh-1');
    });
  });

  group('sesión', () {
    setUp(() async {
      await prefs.setAuthToken('acceso-viejo');
      await prefs.setRefreshToken('refresh-1');
      await api.init();
    });

    test('token vencido se renueva solo y reintenta la petición', () async {
      final llamadas = <String>[];
      final pedidos = await conServidor((req) async {
        llamadas.add(
          '${req.method} ${req.url.path} ${req.headers['authorization'] ?? req.headers['cookie']}',
        );
        if (req.url.path == '/users/refresh') {
          expect(req.headers['cookie'], 'refresh-token=refresh-1');
          return _json(
            200,
            {'success': true},
            headers: {
              'set-cookie':
                  'jwt-token=acceso-nuevo; Max-Age=900; Path=/; HttpOnly,refresh-token=refresh-2; Max-Age=1209600; Path=/; HttpOnly',
            },
          );
        }
        if (req.headers['authorization'] == 'Bearer acceso-nuevo') {
          return _json(200, []);
        }
        return _json(401, {'message': 'Token expirado'});
      }, () => api.getPedidosListosParaEntrega());

      expect(pedidos, isEmpty);
      expect(llamadas, [
        'GET /pedidos/listos-para-entrega Bearer acceso-viejo',
        'POST /users/refresh refresh-token=refresh-1',
        'GET /pedidos/listos-para-entrega Bearer acceso-nuevo',
      ]);
      expect(prefs.datos['token'], 'acceso-nuevo');
      expect(prefs.datos['refresh'], 'refresh-2');
    });

    test('si no se puede renovar, cierra sesión y avisa', () async {
      var avisos = 0;
      api.onSessionExpired = () => avisos++;
      final error =
          await conServidor(
                (req) async => _json(401, {'error': 'Sesión expirada'}),
                () => _capturar(() => api.getTodosLosPedidos()),
              )
              as ApiException;

      expect(error.type, ApiErrorType.sesionExpirada);
      expect(error.message, ApiException.mensajeSesionExpirada);
      expect(api.isAuthenticated, isFalse);
      expect(prefs.datos, isEmpty);
      expect(avisos, 1);
    });

    test('error de negocio del backend se muestra tal cual', () async {
      final error =
          await conServidor(
                (req) async =>
                    _json(400, {'message': 'El pedido ya fue entregado.'}),
                () => _capturar(() => api.getDetallePedido(5)),
              )
              as ApiException;
      expect(error.message, 'El pedido ya fue entregado.');
    });
  });

  test('registrar entrega envía varias fotos en el campo foto', () async {
    await prefs.setAuthToken('acceso');
    await api.init();
    late http.Request recibido;
    await http.runWithClient(
      () => api.registrarEntrega(
        idPedido: 7,
        fotos: [
          XFile.fromData(Uint8List.fromList([1, 2]), name: 'a.jpg'),
          XFile.fromData(Uint8List.fromList([3]), name: 'b.jpg'),
        ],
      ),
      () => MockClient((req) async {
        recibido = req;
        return _json(200, {'success': true, 'fotoEvidencia': 'u1'});
      }),
    );
    final cuerpo = latin1.decode(recibido.bodyBytes);
    expect(RegExp('name="foto"').allMatches(cuerpo).length, 2);
    expect(cuerpo, contains('filename='));
    expect(cuerpo, contains('content-type: image/jpeg'));
  });
}
