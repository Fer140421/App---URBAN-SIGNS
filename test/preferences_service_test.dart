import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:urban_signs_app/services/preferences_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    FlutterSecureStorage.setMockInitialValues({});
  });

  test('el token se guarda cifrado y no en SharedPreferences', () async {
    final prefs = PreferencesService();
    await prefs.setAuthToken('abc');

    expect(await prefs.getAuthToken(), 'abc');
    expect(await const FlutterSecureStorage().read(key: 'auth_token'), 'abc');
    expect(await SharedPreferencesAsync().getString('auth_token'), isNull);
  });

  test('un token guardado sin cifrar por una versión anterior se migra', () async {
    await SharedPreferencesAsync().setString('refresh_token', 'viejo');
    final prefs = PreferencesService();

    expect(await prefs.getRefreshToken(), 'viejo');
    expect(await const FlutterSecureStorage().read(key: 'refresh_token'), 'viejo');
    expect(await SharedPreferencesAsync().getString('refresh_token'), isNull);
  });

  test('cerrar sesión borra los tokens', () async {
    final prefs = PreferencesService();
    await prefs.setAuthToken('a');
    await prefs.setRefreshToken('r');
    await prefs.clearAuth();

    expect(await prefs.getAuthToken(), isNull);
    expect(await prefs.getRefreshToken(), isNull);
  });
}
