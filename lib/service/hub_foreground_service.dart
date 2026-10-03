import 'dart:async';

import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:logger/logger.dart';

// ── Top-level callback exigido pelo flutter_foreground_task ──────────────────

@pragma('vm:entry-point')
void _startCallback() {
  FlutterForegroundTask.setTaskHandler(_HubTaskHandler());
}

/// Handler mínimo: mantém o processo vivo e aceita updates do isolate principal.
class _HubTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {}

  @override
  void onRepeatEvent(DateTime timestamp) {
    // No-op: updates vêm do isolate principal via updateService()
  }

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {}
}

// ── HubForegroundService ──────────────────────────────────────────────────────

/// Gerencia o Foreground Service Android para manter o BLE ativo em background.
///
/// - [init]: chamar uma vez em main()
/// - [start]: ao iniciar o HubManager
/// - [update]: ao receber novo HubState (streaming count, alert count, último BPM)
/// - [stop]: ao encerrar o app ou liberar todos os devices
class HubForegroundService {
  static final _log = Logger();
  static bool _running = false;

  // ── Init ───────────────────────────────────────────────────────────────────

  static void init() {
    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'unlimit_hub_ble',
        channelName: 'Unlimit Hub BLE',
        channelDescription: 'Monitoramento BLE em background',
        channelImportance: NotificationChannelImportance.LOW,
        priority: NotificationPriority.LOW,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        autoRunOnBoot: false,
        allowWakeLock: true,
        allowWifiLock: false,
      ),
    );
  }

  // ── Start ──────────────────────────────────────────────────────────────────

  static Future<void> start({
    int deviceCount = 0,
    int? lastBpm,
    int alertCount = 0,
  }) async {
    if (_running) {
      await update(
        deviceCount: deviceCount,
        lastBpm: lastBpm,
        alertCount: alertCount,
      );
      return;
    }

    final result = await FlutterForegroundTask.startService(
      serviceId: 2701,
      notificationTitle: _title(deviceCount, alertCount),
      notificationText:  _body(lastBpm),
      callback: _startCallback,
    );

    if (result is ServiceRequestSuccess) {
      _running = true;
      _log.i('[ForegroundService] started');
    } else {
      _log.w('[ForegroundService] start failed: $result');
    }
  }

  // ── Update ─────────────────────────────────────────────────────────────────

  static Future<void> update({
    required int deviceCount,
    int? lastBpm,
    int alertCount = 0,
  }) async {
    if (!_running) return;
    await FlutterForegroundTask.updateService(
      notificationTitle: _title(deviceCount, alertCount),
      notificationText:  _body(lastBpm),
    );
  }

  // ── Stop ───────────────────────────────────────────────────────────────────

  static Future<void> stop() async {
    if (!_running) return;
    await FlutterForegroundTask.stopService();
    _running = false;
    _log.i('[ForegroundService] stopped');
  }

  // ── Helpers ────────────────────────────────────────────────────────────────

  static String _title(int count, int alerts) {
    final base = '$count device${count == 1 ? '' : 's'} ativo${count == 1 ? '' : 's'}';
    if (alerts > 0) return '$base · ⚠ $alerts alerta${alerts == 1 ? '' : 's'}';
    return base;
  }

  static String _body(int? bpm) {
    if (bpm == null) return 'Aguardando leitura...';
    return 'BPM: $bpm';
  }
}
