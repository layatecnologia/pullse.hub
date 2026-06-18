import 'dart:async';
import 'package:logger/logger.dart';
import 'package:unlimit_hub_flutter/data/remote/api_client.dart';
import 'package:unlimit_hub_flutter/domain/repository/reading_repository.dart';

/// Sincroniza leituras pendentes (synced=false) com a API.
///
/// - [syncPending] — disparo único (chamado após cada flush do ReadingBuffer)
/// - [startRetryLoop] — loop periódico de retry para leituras com falha
class ReadingSyncService {
  final ApiClient          _api;
  final ReadingRepository  _repo;
  final Logger             _log = Logger();

  Timer? _retryTimer;

  ReadingSyncService({required ApiClient api, required ReadingRepository repo})
      : _api  = api,
        _repo = repo;

  /// Envia todas as leituras pendentes — falha silenciosa.
  Future<void> syncPending() async {
    try {
      final pending = await _repo.getPending();
      if (pending.isEmpty) return;
      await _api.sendReadings(pending);
      final ids = pending.map((r) => r.id).whereType<int>().toList();
      if (ids.isNotEmpty) await _repo.markSynced(ids);
      _log.d('[Sync] ${pending.length} leituras sincronizadas');
    } catch (e) {
      _log.w('[Sync] Falha silenciosa: $e');
    }
  }

  /// Inicia loop de retry periódico (Fase 6D-A — offline queue).
  ///
  /// Chama [syncPending] a cada [interval]. Idempotente — cancela loop anterior.
  void startRetryLoop({Duration interval = const Duration(minutes: 5)}) {
    _retryTimer?.cancel();
    _retryTimer = Timer.periodic(interval, (_) => syncPending());
    _log.d('[Sync] retry loop iniciado (interval=${interval.inMinutes}min)');
  }

  void dispose() {
    _retryTimer?.cancel();
  }
}
