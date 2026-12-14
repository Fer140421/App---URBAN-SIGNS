import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';
import 'package:image_picker/image_picker.dart';

import '../core/config/app_config.dart';
import '../models/pedido.dart';
import 'api_exception.dart';
import 'preferences_service.dart';

class ApiService {
  ApiService({required this.config, required this.preferences});

  /// El backend en Render (plan gratuito) puede tardar ~1 minuto en despertar.
  static const _timeoutNormal = Duration(seconds: 60);
  static const _timeoutSubida = Duration(seconds: 120);

  AppConfig config;
  final PreferencesService preferences;
  String? _token;
  String? _refreshToken;
  String? _currentUser;
  List<String> _currentRoles = [];
  Future<bool>? _renovacionEnCurso;

  /// Se llama cuando la sesión venció y no se pudo renovar.
  void Function()? onSessionExpired;

  String get baseUrl => config.baseUrl;
  String? get token => _token;
  String? get currentUser => _currentUser;
  List<String> get currentRoles => _currentRoles;
  bool get isAuthenticated => _token != null && _token!.isNotEmpty;

  Future<void> init() async {
    _token = await preferences.getAuthToken();
    _refreshToken = await preferences.getRefreshToken();
    _currentUser = await preferences.getUserEmail();
    _currentRoles = await preferences.getUserRoles() ?? [];
  }

  void updateBaseUrl(String newUrl) {
    config = config.copyWith(baseUrl: newUrl);
  }

  Map<String, String> _headers({bool jsonContent = true}) {
    final headers = <String, String>{};
    if (jsonContent) {
      headers['Content-Type'] = 'application/json';
      headers['Accept'] = 'application/json';
    }
    if (_token != null && _token!.isNotEmpty) {
      headers['Authorization'] = 'Bearer $_token';
    }
    return headers;
  }

  /// Ejecuta la petición y convierte los fallos de red en [ApiException].
  Future<http.Response> _send(
    Future<http.Response> Function() request, {
    Duration timeout = _timeoutNormal,
  }) async {
    try {
      return await request().timeout(timeout);
    } catch (e) {
      throw ApiException.desdeExcepcion(e);
    }
  }

  /// Petición autenticada: si el token de acceso venció (15 min), lo renueva
  /// una vez con el refresh token y reintenta. Si no se puede, cierra la sesión.
  Future<http.Response> _authed(
    Future<http.Response> Function() request, {
    Duration timeout = _timeoutNormal,
  }) async {
    var response = await _send(request, timeout: timeout);
    if (response.statusCode == 401 && await _renovarSesion()) {
      response = await _send(request, timeout: timeout);
    }
    if (response.statusCode == 401) {
      await logout();
      onSessionExpired?.call();
      throw const ApiException(
        ApiErrorType.sesionExpirada,
        ApiException.mensajeSesionExpirada,
      );
    }
    return response;
  }

  Future<bool> _renovarSesion() {
    return _renovacionEnCurso ??= _hacerRenovacion().whenComplete(
      () => _renovacionEnCurso = null,
    );
  }

  Future<bool> _hacerRenovacion() async {
    final refresh = _refreshToken;
    if (refresh == null || refresh.isEmpty) return false;

    final response = await _send(
      () => http.post(
        Uri.parse('$baseUrl/users/refresh'),
        headers: {
          'Accept': 'application/json',
          'Cookie': 'refresh-token=$refresh',
        },
      ),
    );
    if (response.statusCode != 200) return false;

    final nuevoAcceso = _leerCookie(response, 'jwt-token');
    if (nuevoAcceso == null) return false;
    await _guardarTokens(
      acceso: nuevoAcceso,
      refresh: _leerCookie(response, 'refresh-token'),
    );
    return true;
  }

  static String? _leerCookie(http.Response response, String nombre) {
    final raw = response.headers['set-cookie'];
    if (raw == null) return null;
    final match = RegExp(
      '(?:^|[\\s,;])${RegExp.escape(nombre)}=([^;,\\s]+)',
    ).firstMatch(raw);
    return match?.group(1);
  }

  Future<void> _guardarTokens({required String acceso, String? refresh}) async {
    _token = acceso;
    await preferences.setAuthToken(acceso);
    if (refresh != null && refresh.isNotEmpty) {
      _refreshToken = refresh;
      await preferences.setRefreshToken(refresh);
    }
  }

  Future<Map<String, dynamic>> login({
    required String userAcces,
    required String passwordAcces,
  }) async {
    if (config.demoMode) {
      _token = 'demo-jwt-token';
      _currentUser = userAcces;
      _currentRoles = ['ROLE_TALLER'];
      await preferences.setAuthToken(_token!);
      await preferences.setUserEmail(_currentUser!);
      await preferences.setUserRoles(_currentRoles);
      return {
        'success': true,
        'message': 'Ingreso en modo demo',
        'usuario': userAcces,
        'roles': _currentRoles,
      };
    }

    final response = await _send(
      () => http.post(
        Uri.parse('$baseUrl/v1/user/login'),
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({
          'userAcces': userAcces.trim(),
          'passwordAcces': passwordAcces,
        }),
      ),
    );

    if (response.statusCode != 200) throw _errorDeLogin(response);

    final data = ApiException.jsonDe(response) ?? <String, dynamic>{};
    final bodyToken = data['token']?.toString();
    final accessToken = (bodyToken != null && bodyToken.isNotEmpty)
        ? bodyToken
        : _leerCookie(response, 'jwt-token');
    if (accessToken == null || accessToken.isEmpty) {
      throw const ApiException(
        ApiErrorType.desconocido,
        'No se pudo iniciar sesión. Intenta nuevamente.',
      );
    }

    await _guardarTokens(
      acceso: accessToken,
      refresh: _leerCookie(response, 'refresh-token'),
    );
    _currentUser = data['usuario']?.toString() ?? userAcces;
    _currentRoles = data['roles'] is List
        ? (data['roles'] as List).map((e) => e.toString()).toList()
        : <String>[];
    await preferences.setUserEmail(_currentUser!);
    await preferences.setUserRoles(_currentRoles);
    return data;
  }

  ApiException _errorDeLogin(http.Response response) {
    final status = response.statusCode;
    final body = ApiException.jsonDe(response);

    if (status == 423) {
      final segundos =
          int.tryParse('${body?['retryAfterSeconds'] ?? ''}') ??
          int.tryParse(response.headers['retry-after'] ?? '');
      final mensaje = body?['message']?.toString();
      return ApiException(
        ApiErrorType.cuentaBloqueada,
        (mensaje != null && mensaje.isNotEmpty)
            ? mensaje
            : 'Cuenta bloqueada temporalmente por varios intentos fallidos.',
        retryAfterSeconds: segundos,
      );
    }
    if (status == 401 || status == 403 || status == 400) {
      return const ApiException(
        ApiErrorType.credencialesInvalidas,
        'Usuario o contraseña incorrectos.',
      );
    }
    if (status == 429) {
      return const ApiException(
        ApiErrorType.cuentaBloqueada,
        'Demasiados intentos. Espera un momento e intenta nuevamente.',
      );
    }
    if (status >= 500) {
      return const ApiException(
        ApiErrorType.servidorNoDisponible,
        ApiException.mensajeServidor,
      );
    }
    return const ApiException(
      ApiErrorType.desconocido,
      'No se pudo iniciar sesión. Intenta nuevamente.',
    );
  }

  Future<void> logout() async {
    _token = null;
    _refreshToken = null;
    _currentUser = null;
    _currentRoles = [];
    await preferences.clearAuth();
  }

  Future<List<Pedido>> getPedidosListosParaEntrega() async {
    if (config.demoMode) return _demoPedidos();

    final url = Uri.parse('$baseUrl/pedidos/listos-para-entrega');
    final response = await _authed(() => http.get(url, headers: _headers()));

    if (response.statusCode != 200) {
      throw ApiException.desdeRespuesta(
        response,
        accion: 'cargar los pedidos listos para entrega',
      );
    }
    final list = jsonDecode(utf8.decode(response.bodyBytes)) as List<dynamic>;
    return list
        .map((item) => Pedido.fromMap(item as Map<String, dynamic>))
        .toList();
  }

  Future<List<Pedido>> getTodosLosPedidos({String? estado}) async {
    if (config.demoMode) return _demoPedidos();

    var path =
        '$baseUrl/pedidos/listPedidos?size=50&sortBy=idPedido&sortDir=desc';
    if (estado != null && estado.isNotEmpty && estado != 'TODOS') {
      path += '&estado=$estado';
    }

    final url = Uri.parse(path);
    final response = await _authed(() => http.get(url, headers: _headers()));

    if (response.statusCode != 200) {
      throw ApiException.desdeRespuesta(response, accion: 'cargar los pedidos');
    }
    final data =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final content = data['content'] as List<dynamic>? ?? [];
    return content
        .map((item) => Pedido.fromMap(item as Map<String, dynamic>))
        .toList();
  }

  Future<Pedido> getDetallePedido(int idPedido) async {
    if (config.demoMode) {
      final list = _demoPedidos();
      return list.firstWhere(
        (p) => p.idPedido == idPedido,
        orElse: () => list.first,
      );
    }

    final url = Uri.parse('$baseUrl/pedidos/detalle-pedido/$idPedido');
    final response = await _authed(() => http.get(url, headers: _headers()));

    if (response.statusCode != 200) {
      throw ApiException.desdeRespuesta(
        response,
        accion: 'cargar el detalle del pedido',
      );
    }
    final data =
        jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    return Pedido.fromMap(data);
  }

  Future<Map<String, dynamic>> registrarEntrega({
    required int idPedido,
    List<XFile> fotos = const [],
    double? latitud,
    double? longitud,
    String? observacion,
    double? monto,
    String? metodoPago,
    int? idEmpleado,
  }) async {
    if (config.demoMode) {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      return {
        'success': true,
        'message': 'Entrega registrada en modo demo',
        'idPedido': idPedido,
        'estadoPedido': 'ENTREGADO',
      };
    }

    final url = Uri.parse('$baseUrl/pedidos/$idPedido/registrar-entrega');
    final archivos = <({String nombre, List<int> bytes})>[];
    for (var i = 0; i < fotos.length; i++) {
      final f = fotos[i];
      archivos.add((
        nombre: f.name.isNotEmpty
            ? f.name
            : 'evidencia_${idPedido}_${i + 1}.jpg',
        bytes: await f.readAsBytes(),
      ));
    }

    // Un MultipartRequest solo se puede enviar una vez: se arma de nuevo
    // si hay que reintentar tras renovar la sesión.
    Future<http.Response> enviar() async {
      final request = http.MultipartRequest('POST', url);
      if (_token != null && _token!.isNotEmpty) {
        request.headers['Authorization'] = 'Bearer $_token';
      }
      if (latitud != null) request.fields['latitud'] = latitud.toString();
      if (longitud != null) request.fields['longitud'] = longitud.toString();
      if (observacion != null && observacion.trim().isNotEmpty) {
        request.fields['observacion'] = observacion.trim();
      }
      if (monto != null && monto > 0) {
        request.fields['monto'] = monto.toStringAsFixed(2);
        request.fields['metodoPago'] = metodoPago ?? 'EFECTIVO';
      }
      if (idEmpleado != null) {
        request.fields['idEmpleado'] = idEmpleado.toString();
      }
      for (final a in archivos) {
        request.files.add(
          http.MultipartFile.fromBytes(
            'foto',
            a.bytes,
            filename: a.nombre,
            contentType: tipoDeImagen(a.bytes),
          ),
        );
      }
      return http.Response.fromStream(await request.send());
    }

    final response = await _authed(enviar, timeout: _timeoutSubida);

    if (response.statusCode != 200) {
      throw ApiException.desdeRespuesta(
        response,
        accion: 'registrar la entrega',
      );
    }
    return jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
  }

  Future<bool> checkConnection() async {
    try {
      final url = Uri.parse('$baseUrl/pedidos/listos-para-entrega');
      final res = await http
          .get(url, headers: _headers())
          .timeout(const Duration(seconds: 10));
      return res.statusCode < 500;
    } catch (_) {
      return false;
    }
  }

  List<Pedido> _demoPedidos() {
    return [
      Pedido(
        idPedido: 101,
        codCotizacion: 'COT-2026-001',
        nombreCliente: 'Farmacias San Agustín',
        telefonoCliente: '+591 78219920',
        direccionCliente: 'Av. Las Panosas #450, Centro',
        fechaPedido: DateTime.now().subtract(const Duration(days: 2)),
        estadoPedido: 'FINALIZADO',
        estadoPago: 'ANTICIPO_PAGADO',
        total: 1850.0,
        anticipo: 1000.0,
        saldoPendiente: 850.0,
        descripcionTrabajos: [
          'Letrero Luminoso Acrílico 3.2 x 1.2 m con iluminación LED blanca',
          'Rotulación de vinilo adhesivo microperforado en ventanas laterales',
        ],
        latitud: -21.5342,
        longitud: -64.7310,
      ),
      Pedido(
        idPedido: 102,
        codCotizacion: 'COT-2026-004',
        nombreCliente: 'Café & Bistro Central',
        telefonoCliente: '+591 76192834',
        direccionCliente: 'Calle General Trigo esq. Madrid',
        fechaPedido: DateTime.now().subtract(const Duration(days: 1)),
        estadoPedido: 'FINALIZADO',
        estadoPago: 'ANTICIPO_PAGADO',
        total: 2400.0,
        anticipo: 1200.0,
        saldoPendiente: 1200.0,
        descripcionTrabajos: [
          'Letras corpóreas de aluminio con neón flex cálido sobre fachada exterior',
        ],
        latitud: -21.5328,
        longitud: -64.7292,
      ),
      Pedido(
        idPedido: 103,
        codCotizacion: 'COT-2026-007',
        nombreCliente: 'Gimnasio Titanes Fitness',
        telefonoCliente: '+591 71894012',
        direccionCliente: 'Av. La Paz #1120',
        fechaPedido: DateTime.now().subtract(const Duration(days: 3)),
        estadoPedido: 'EN_PROCESO',
        estadoPago: 'ANTICIPO_PAGADO',
        total: 3100.0,
        anticipo: 1500.0,
        saldoPendiente: 1600.0,
        descripcionTrabajos: [
          'Gigantografía en lona frontlight 6.0 x 3.0 m con bastidor metálico',
        ],
        latitud: -21.5395,
        longitud: -64.7265,
      ),
      Pedido(
        idPedido: 98,
        codCotizacion: 'COT-2026-000',
        nombreCliente: 'Óptica Santa Lucía',
        telefonoCliente: '+591 65807763',
        direccionCliente: 'Calle Sucre #220',
        fechaPedido: DateTime.now().subtract(const Duration(days: 5)),
        estadoPedido: 'ENTREGADO',
        estadoPago: 'PAGADO_TOTAL',
        total: 950.0,
        anticipo: 950.0,
        saldoPendiente: 0.0,
        descripcionTrabajos: [
          'Totem publicitario vertical de PVC espumado y vinilo reflectivo',
        ],
        latitud: -21.5312,
        longitud: -64.7335,
        fotoEvidencia:
            'https://res.cloudinary.com/didpv0w7x/image/upload/v1764270359/trabajos/2025-11-27/77d359b4-7339-4dd0-9440-d4f48a617125.jpg',
        observacionEntrega:
            'Instalado satisfactoriamente en entrada principal con anclaje a piso.',
        fechaEntregaReal: DateTime.now().subtract(const Duration(days: 1)),
      ),
    ];
  }
}

/// Tipo MIME de una foto según sus primeros bytes. El backend solo acepta
/// JPEG, PNG, WEBP o GIF; image_picker entrega JPEG al comprimir.
MediaType tipoDeImagen(List<int> b) {
  if (b.length >= 8 &&
      b[0] == 0x89 &&
      b[1] == 0x50 &&
      b[2] == 0x4E &&
      b[3] == 0x47) {
    return MediaType('image', 'png');
  }
  if (b.length >= 12 &&
      b[0] == 0x52 &&
      b[1] == 0x49 &&
      b[2] == 0x46 &&
      b[3] == 0x46 &&
      b[8] == 0x57 &&
      b[9] == 0x45 &&
      b[10] == 0x42 &&
      b[11] == 0x50) {
    return MediaType('image', 'webp');
  }
  if (b.length >= 6 && b[0] == 0x47 && b[1] == 0x49 && b[2] == 0x46) {
    return MediaType('image', 'gif');
  }
  return MediaType('image', 'jpeg');
}
