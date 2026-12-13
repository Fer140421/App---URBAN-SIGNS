import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

/// Tipos de error que la app sabe explicar al usuario.
enum ApiErrorType {
  credencialesInvalidas,
  cuentaBloqueada,
  sesionExpirada,
  sinPermisos,
  sinConexion,
  servidorNoDisponible,
  solicitudInvalida,
  desconocido,
}

/// Error de la API con un mensaje listo para mostrar al usuario.
/// Nunca incluye URLs, códigos HTTP ni trazas técnicas.
class ApiException implements Exception {
  const ApiException(this.type, this.message, {this.retryAfterSeconds});

  final ApiErrorType type;
  final String message;

  /// Solo para [ApiErrorType.cuentaBloqueada]: segundos que faltan para reintentar.
  final int? retryAfterSeconds;

  static const mensajeSinConexion =
      'No se pudo conectar con el servidor. Revisa tu conexión a internet e intenta nuevamente.';
  static const mensajeServidor =
      'El servidor no está disponible en este momento. Intenta nuevamente en unos minutos.';
  static const mensajeSesionExpirada =
      'Tu sesión expiró. Inicia sesión nuevamente.';

  /// Convierte cualquier error capturado en un mensaje entendible.
  static String mensajeDe(Object error) {
    if (error is ApiException) return error.message;
    return desdeExcepcion(error).message;
  }

  /// Traduce errores de red (sin internet, tiempo agotado, etc.).
  static ApiException desdeExcepcion(Object error) {
    if (error is ApiException) return error;
    if (error is SocketException ||
        error is http.ClientException ||
        error is HandshakeException) {
      return const ApiException(ApiErrorType.sinConexion, mensajeSinConexion);
    }
    if (error is TimeoutException) {
      return const ApiException(
        ApiErrorType.servidorNoDisponible,
        'El servidor tardó demasiado en responder. Intenta nuevamente.',
      );
    }
    return const ApiException(
      ApiErrorType.desconocido,
      'Ocurrió un error inesperado. Intenta nuevamente.',
    );
  }

  /// Traduce una respuesta HTTP fallida. [accion] describe qué se intentaba
  /// hacer, p. ej. "cargar los pedidos", y se usa en mensajes genéricos.
  static ApiException desdeRespuesta(
    http.Response response, {
    required String accion,
  }) {
    final body = _leerJson(response);
    final mensajeBackend = _mensajeLegible(body);
    final status = response.statusCode;

    if (status == 401) {
      return const ApiException(
        ApiErrorType.sesionExpirada,
        mensajeSesionExpirada,
      );
    }
    if (status == 403) {
      return const ApiException(
        ApiErrorType.sinPermisos,
        'Tu usuario no tiene permisos para realizar esta acción.',
      );
    }
    if (status >= 500) {
      return const ApiException(
        ApiErrorType.servidorNoDisponible,
        mensajeServidor,
      );
    }
    return ApiException(
      ApiErrorType.solicitudInvalida,
      mensajeBackend ?? 'No se pudo $accion. Intenta nuevamente.',
    );
  }

  static Map<String, dynamic>? _leerJson(http.Response response) {
    try {
      final decoded = jsonDecode(utf8.decode(response.bodyBytes));
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  /// Usa el mensaje del backend solo si es texto para personas
  /// (descarta trazas, nombres de excepciones y textos muy largos).
  static String? _mensajeLegible(Map<String, dynamic>? body) {
    final raw = (body?['message'] ?? body?['mensaje'] ?? body?['error'])
        ?.toString()
        .trim();
    if (raw == null || raw.isEmpty || raw.length > 200) return null;
    final tecnico = RegExp(
      r'Exception|java\.|org\.|SQL|null|\bat\s+\w+\.',
      caseSensitive: false,
    );
    if (tecnico.hasMatch(raw)) return null;
    return raw;
  }

  static Map<String, dynamic>? jsonDe(http.Response response) =>
      _leerJson(response);

  @override
  String toString() => message;
}
