import 'package:dio/dio.dart';
import 'package:logger/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _kTokenKey        = 'jwt_token';
const _kLoginKey        = 'jwt_login';
const _kSenhaKey        = 'jwt_senha';
const _kNomeUnidadeKey  = 'jwt_nome_unidade';
const _kNomeMarcaKey    = 'jwt_nome_marca';

/// Gerencia autenticacao JWT:
/// - Login na API e armazenamento do token em SharedPreferences
/// - Recuperacao do token atual
/// - Re-login automatico quando token expirado (chamado pelo interceptor do ApiClient)
class AuthService {
  final Dio    _dio;
  final Logger _log = Logger();

  AuthService(this._dio);

  // ── Credenciais persistidas ────────────────────────────────────────────────

  Future<void> saveCredentials(String login, String senha) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kLoginKey, login);
    await prefs.setString(_kSenhaKey, senha);
  }

  Future<({String login, String senha})?> _loadCredentials() async {
    final prefs = await SharedPreferences.getInstance();
    final login = prefs.getString(_kLoginKey);
    final senha = prefs.getString(_kSenhaKey);
    if (login == null || senha == null) return null;
    return (login: login, senha: senha);
  }

  // ── Token ──────────────────────────────────────────────────────────────────

  Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kTokenKey);
  }

  Future<void> _saveToken(String token) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kTokenKey, token);
  }

  Future<void> clearToken() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kTokenKey);
  }

  /// Retorna o login salvo (usuário autenticado) ou null se não logado.
  Future<String?> getLogin() async {
    final prefs = await SharedPreferences.getInstance();
    final token = prefs.getString(_kTokenKey);
    if (token == null || token.isEmpty) return null;
    return prefs.getString(_kLoginKey);
  }

  /// Retorna o nome da unidade associada ao usuário, ou null.
  Future<String?> getNomeUnidade() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kNomeUnidadeKey);
  }

  /// Retorna o nome da marca (empresa) associada à unidade, ou null.
  Future<String?> getNomeMarca() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_kNomeMarcaKey);
  }

  /// Limpa token + credenciais + dados de unidade/marca (logout completo).
  Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kTokenKey);
    await prefs.remove(_kLoginKey);
    await prefs.remove(_kSenhaKey);
    await prefs.remove(_kNomeUnidadeKey);
    await prefs.remove(_kNomeMarcaKey);
  }

  // ── Login ──────────────────────────────────────────────────────────────────

  /// Faz login na API e armazena o token + dados da unidade/marca.
  /// Lanca [Exception] se as credenciais forem invalidas ou a API estiver fora do ar.
  Future<String> login(String login, String senha) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/Auth/Login',
      data: {'login': login, 'senha': senha},
    );
    final data = response.data;
    if (data == null || data['success'] != true) {
      throw Exception(data?['message'] ?? 'Falha no login.');
    }
    final token = data['token'] as String;
    await _saveToken(token);
    await saveCredentials(login, senha);

    // Salvar unidade/marca retornados pela API (podem ser null)
    final prefs = await SharedPreferences.getInstance();
    final nomeUnidade = data['nomeUnidade'] as String?;
    final nomeMarca   = data['nomeMarca']   as String?;
    if (nomeUnidade != null) {
      await prefs.setString(_kNomeUnidadeKey, nomeUnidade);
    } else {
      await prefs.remove(_kNomeUnidadeKey);
    }
    if (nomeMarca != null) {
      await prefs.setString(_kNomeMarcaKey, nomeMarca);
    } else {
      await prefs.remove(_kNomeMarcaKey);
    }

    return token;
  }

  /// Tenta re-login com as credenciais salvas. Retorna o novo token ou null.
  Future<String?> tryRelogin() async {
    final creds = await _loadCredentials();
    if (creds == null) {
      _log.w('[AuthService] Re-login falhou: credenciais nao configuradas.');
      return null;
    }
    try {
      final token = await login(creds.login, creds.senha);
      _log.i('[AuthService] Re-login automatico concluido.');
      return token;
    } catch (e) {
      _log.w('[AuthService] Re-login falhou: $e');
      return null;
    }
  }
}
