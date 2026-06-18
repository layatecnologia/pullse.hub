import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'local/app_database.dart';
import 'remote/api_client.dart';
import 'remote/auth_service.dart';
import 'remote/reading_sync_service.dart';
import 'repository/drift_reading_repository.dart';
import '../domain/repository/reading_repository.dart';

final sharedPrefsProvider = FutureProvider<SharedPreferences>(
    (_) => SharedPreferences.getInstance());

/// URL base da API compilada no app (read-only; configurável em build env).
const kApiBaseUrl = 'http://localhost:5296';

/// Base URL da API — padrão Android emulador; atualizado pelo SettingsScreen.
final apiBaseUrlProvider = Provider<String>((_) => kApiBaseUrl);

/// API Key para o header X-Api-Key — lida do SharedPreferences.
final apiKeyProvider = FutureProvider<String>((ref) async {
  final prefs = await ref.watch(sharedPrefsProvider.future);
  return prefs.getString('api_key') ?? '';
});

/// Persiste a API Key no SharedPreferences.
Future<void> saveApiKey(String key) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString('api_key', key);
}

/// ID da sessão BLE ativa no hub (null = sem sessão).
final currentSessionIdProvider = StateProvider<int?>((ref) => null);

final _authDioProvider = Provider<Dio>((ref) {
  final baseUrl = ref.read(apiBaseUrlProvider);
  final dio = Dio(BaseOptions(
    baseUrl: baseUrl,
    connectTimeout: const Duration(seconds: 10),
    receiveTimeout: const Duration(seconds: 10),
  ));
  dio.interceptors.add(LogInterceptor(
    requestBody:  true,
    responseBody: true,
    logPrint: (o) => print('[AUTH-HTTP] $o'),
  ));
  return dio;
});

final authServiceProvider = Provider<AuthService>((ref) {
  final dio = ref.read(_authDioProvider);
  return AuthService(dio);
});

final appDatabaseProvider = Provider<AppDatabase>((_) => AppDatabase());

final readingRepositoryProvider = Provider<ReadingRepository>((ref) =>
    DriftReadingRepository(ref.read(appDatabaseProvider)));

final apiClientProvider = Provider<ApiClient>((ref) {
  final baseUrl = ref.read(apiBaseUrlProvider);
  final auth    = ref.read(authServiceProvider);
  return ApiClient(baseUrl: baseUrl, auth: auth);
});

final readingSyncServiceProvider = Provider<ReadingSyncService>((ref) {
  final api  = ref.read(apiClientProvider);
  final repo = ref.read(readingRepositoryProvider);
  return ReadingSyncService(api: api, repo: repo);
});
