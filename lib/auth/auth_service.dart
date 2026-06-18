import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:logger/logger.dart';
import '../main.dart';

class AuthService {
  static const _keyToken  = 'auth_token';
  static const _keyLogin  = 'auth_login';
  static const _keySenha  = 'auth_senha';
  static const _keyApiKey = 'api_key';

  String? token;
  String? apiKey;

  final Dio _authDio;
  final String Function() _baseUrl;

  AuthService(this._authDio, this._baseUrl);

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    token  = prefs.getString(_keyToken);
    apiKey = prefs.getString(_keyApiKey);
    if (token == null) await tryRelogin();
  }

  Future<bool> login(String loginStr, String senha) async {
    try {
      final resp = await _authDio.post(
        '\${_baseUrl()}/api/Auth/Login',
        data: {'login': loginStr, 'senha': senha},
      );
      token = resp.data['token'] as String?;
      if (token == null) return false;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keyToken, token!);
      await prefs.setString(_keyLogin, loginStr);
      await prefs.setString(_keySenha, senha);
      log.i('[Auth] Login OK');
      return true;
    } catch (e) {
      log.w('[Auth] Login error: \$e');
      return false;
    }
  }

  Future<bool> tryRelogin() async {
    final prefs = await SharedPreferences.getInstance();
    final l = prefs.getString(_keyLogin);
    final s = prefs.getString(_keySenha);
    if (l == null || s == null) return false;
    return login(l, s);
  }

  Future<void> saveApiKey(String key) async {
    apiKey = key;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_keyApiKey, key);
  }
}
