import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Preferencias de la app. Los tokens de sesión se guardan cifrados con
/// flutter_secure_storage (Android Keystore); el resto, que no es sensible,
/// en SharedPreferences.

class PreferencesService {
  PreferencesService({FlutterSecureStorage? secureStorage})
      : _secure = secureStorage ?? const FlutterSecureStorage();

  final SharedPreferencesAsync _prefs = SharedPreferencesAsync();
  final FlutterSecureStorage _secure;

  static const _darkModeKey = 'dark_mode';
  static const _apiBaseUrlKey = 'api_base_url';
  static const _authTokenKey = 'auth_token';
  static const _refreshTokenKey = 'refresh_token';
  static const _userEmailKey = 'user_email';
  static const _userRolesKey = 'user_roles';

  Future<bool> getDarkMode() async => await _prefs.getBool(_darkModeKey) ?? true;
  Future<void> setDarkMode(bool value) => _prefs.setBool(_darkModeKey, value);

  Future<String?> getApiBaseUrl() => _prefs.getString(_apiBaseUrlKey);
  Future<void> setApiBaseUrl(String url) => _prefs.setString(_apiBaseUrlKey, url);

  Future<String?> getAuthToken() => _leerSeguro(_authTokenKey);
  Future<void> setAuthToken(String token) => _secure.write(key: _authTokenKey, value: token);

  Future<String?> getRefreshToken() => _leerSeguro(_refreshTokenKey);
  Future<void> setRefreshToken(String token) => _secure.write(key: _refreshTokenKey, value: token);

  /// Lee un token cifrado. Si la app se actualizó desde una versión que lo
  /// guardaba sin cifrar, lo mueve al almacenamiento seguro y borra la copia.
  Future<String?> _leerSeguro(String key) async {
    final cifrado = await _secure.read(key: key);
    if (cifrado != null) return cifrado;
    final antiguo = await _prefs.getString(key);
    if (antiguo == null) return null;
    await _secure.write(key: key, value: antiguo);
    await _prefs.remove(key);
    return antiguo;
  }

  Future<String?> getUserEmail() => _prefs.getString(_userEmailKey);
  Future<void> setUserEmail(String email) => _prefs.setString(_userEmailKey, email);

  Future<List<String>?> getUserRoles() => _prefs.getStringList(_userRolesKey);
  Future<void> setUserRoles(List<String> roles) => _prefs.setStringList(_userRolesKey, roles);

  Future<void> clearAuth() async {
    await _secure.delete(key: _authTokenKey);
    await _secure.delete(key: _refreshTokenKey);
    await _prefs.remove(_authTokenKey);
    await _prefs.remove(_refreshTokenKey);
    await _prefs.remove(_userEmailKey);
    await _prefs.remove(_userRolesKey);
  }
}
