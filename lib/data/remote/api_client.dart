import 'package:dio/dio.dart';
import 'package:logger/logger.dart';
import 'package:unlimit_hub_flutter/data/remote/auth_service.dart';
import 'package:unlimit_hub_flutter/domain/model/aluno.dart';
import 'package:unlimit_hub_flutter/domain/model/dispositivo.dart';
import 'package:unlimit_hub_flutter/domain/model/leitura_item.dart';
import 'package:unlimit_hub_flutter/domain/model/reading.dart';
import 'package:unlimit_hub_flutter/domain/model/sessao_resumo.dart';

/// Cliente HTTP principal da API Pullse.
///
/// Responsabilidades:
/// - Injetar Bearer token em todas as requisições
/// - Re-login automático ao receber 401
/// - [login] — autentica o usuário
/// - [sendReadings] — envia leituras pendentes
/// - [encerrarSessao] — encerra sessão BLE ao desconectar
class ApiClient {
  final Dio        _dio;
  final AuthService _auth;
  final Logger      _log = Logger();

  ApiClient({required String baseUrl, required AuthService auth})
      : _auth = auth,
        _dio  = Dio(BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
          headers: {'Content-Type': 'application/json'},
        )) {
    _dio.interceptors.add(LogInterceptor(
      requestBody:  true,
      responseBody: true,
      logPrint: (o) => print('[HTTP] $o'),
    ));
    _dio.interceptors.add(InterceptorsWrapper(
      onRequest: (opts, handler) async {
        final token = await _auth.getToken();
        if (token != null && token.isNotEmpty) {
          opts.headers['Authorization'] = 'Bearer $token';
        }
        handler.next(opts);
      },
      onError: (err, handler) async {
        if (err.response?.statusCode == 401) {
          final newToken = await _auth.tryRelogin();
          if (newToken != null) {
            final opts = err.requestOptions;
            opts.headers['Authorization'] = 'Bearer $newToken';
            try {
              final resp = await _dio.fetch(opts);
              return handler.resolve(resp);
            } catch (_) {}
          }
        }
        handler.next(err);
      },
    ));
  }

  // ── Auth ──────────────────────────────────────────────────────────────────

  /// Faz login e armazena o token. Lança Exception em caso de falha.
  Future<void> login(String login, String senha) =>
      _auth.login(login, senha);

  // ── Leituras ──────────────────────────────────────────────────────────────

  /// Envia um batch de leituras para a API, agrupadas por sessão.
  ///
  /// Leituras sem idSessao são ignoradas.
  Future<void> sendReadings(List<Reading> readings) async {
    final bySession = <int, List<Reading>>{};
    for (final r in readings) {
      if (r.idSessao != null) {
        bySession.putIfAbsent(r.idSessao!, () => []).add(r);
      }
    }

    for (final entry in bySession.entries) {
      final payload = {
        'idSessao': entry.key,
        'leituras': entry.value.map((r) => {
          'chaveSync':          r.chaveSync,
          'deviceMac':          r.deviceMac,
          'hubId':              r.hubId,
          'bpm':                r.bpm,
          'spo2Percentual':     r.spo2Percentual,
          'calorias':           r.calorias,
          'bateriaPercentual':  r.bateriaPercentual,
          'rmssdMs':            r.rmssdMs,
          'timestamp':          r.timestamp.toUtc().toIso8601String(),
        }).toList(),
      };
      try {
        await _dio.post('/api/Leitura/SalvarLeituras', data: payload);
        _log.d('[ApiClient] ${entry.value.length} leituras enviadas (sessao=${entry.key})');
      } catch (e) {
        _log.w('[ApiClient] sendReadings sessao=${entry.key}: $e');
        rethrow;
      }
    }
  }

  // ── Sessão ────────────────────────────────────────────────────────────────

  /// Encerra a sessão BLE na API (chamado ao desconectar o device).
  Future<void> encerrarSessao(int idSessao) async {
    try {
      await _dio.post('/api/Sessao/Encerrar', data: {'idSessao': idSessao});
      _log.i('[ApiClient] sessão $idSessao encerrada');
    } catch (e) {
      _log.w('[ApiClient] encerrarSessao $idSessao: $e');
    }
  }

  /// Cria uma nova sessão BLE e retorna o idSessao gerado.
  Future<int> criarSessao({
    required int idDispositivo,
    required int idAluno,
    required int idHub,
  }) async {
    final resp = await _dio.post<Map<String, dynamic>>(
      '/api/Sessao/Criar',
      data: {
        'idDispositivo': idDispositivo,
        'idAluno':       idAluno,
        'idHub':         idHub,
      },
    );
    return (resp.data!['idSessao'] as num).toInt();
  }

  // ── Dispositivos ──────────────────────────────────────────────────────────

  /// Retorna todos os dispositivos BLE cadastrados.
  Future<List<Dispositivo>> getDispositivos() async {
    final resp = await _dio.get<List<dynamic>>('/api/Dispositivo/Listar');
    return (resp.data ?? [])
        .cast<Map<String, dynamic>>()
        .map(Dispositivo.fromJson)
        .toList();
  }

  // ── Alunos ────────────────────────────────────────────────────────────────

  /// Retorna todos os alunos cadastrados.
  Future<List<Aluno>> getAlunos() async {
    final resp = await _dio.get<List<dynamic>>('/api/Aluno/Listar');
    return (resp.data ?? [])
        .cast<Map<String, dynamic>>()
        .map(Aluno.fromJson)
        .toList();
  }

  // ── Histórico ─────────────────────────────────────────────────────────────

  /// Lista sessões com dados agregados para a tela de histórico.
  Future<List<SessaoResumo>> getSessoes({int idHub = 1, int limit = 100}) async {
    final resp = await _dio.get<List<dynamic>>(
      '/api/Sessao/Listar',
      queryParameters: {'idHub': idHub, 'limit': limit},
    );
    return (resp.data ?? [])
        .cast<Map<String, dynamic>>()
        .map(SessaoResumo.fromJson)
        .toList();
  }

  /// Lista leituras de uma sessão para o gráfico de detalhe.
  Future<List<LeituraItem>> getLeiturasPorSessao(
      int idSessao, {int limit = 200}) async {
    final resp = await _dio.get<List<dynamic>>(
      '/api/Leitura/ListarPorSessao',
      queryParameters: {'idSessao': idSessao, 'limit': limit},
    );
    return (resp.data ?? [])
        .cast<Map<String, dynamic>>()
        .map(LeituraItem.fromJson)
        .toList();
  }
}
