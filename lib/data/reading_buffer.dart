import 'dart:async';
import '../main.dart';
import 'model/reading.dart';
import 'repository/reading_repository.dart';

/// Acumula leituras por 15s e persiste um snapshot médio/último valor.
/// LEGADO — buffer de produção em lib/ble/buffer/reading_buffer.dart.
class ReadingBuffer {
  final String mac;
  final int?   idSessao;
  final ReadingRepository repo;
  final String hubId;
  final Duration interval;

  int?    _lastBpm;
  int?    _lastSpo2;
  int?    _lastBattery;
  int?    _lastSteps;
  double? _lastCalories;
  int?    _lastHrv;

  Timer? _timer;

  ReadingBuffer(this.mac, this.idSessao, this.repo,
      {this.hubId = 'hub-01', this.interval = const Duration(seconds: 15)});

  void updateBpm(int bpm)                        => _lastBpm = bpm;
  void updateSpo2(int spo2)                      => _lastSpo2 = spo2;
  void updateBattery(int b)                      => _lastBattery = b;
  void updateSteps(int s, double? cal)           { _lastSteps = s; _lastCalories = cal; }
  void updateHrv(int rmssd)                      => _lastHrv = rmssd;

  void start() => _timer = Timer.periodic(interval, (_) => _flush());

  void stop() {
    _timer?.cancel();
    _flush();
  }

  void _flush() async {
    if (_lastBpm == null && _lastSpo2 == null) return;
    final now = DateTime.now();
    final key = '${mac}_${now.millisecondsSinceEpoch}';
    final r = Reading(
      chaveSync:         key,
      deviceMac:         mac,
      hubId:             hubId,
      idSessao:          idSessao,
      bpm:               _lastBpm ?? 0,
      spo2Percentual:    _lastSpo2,
      bateriaPercentual: _lastBattery,
      calorias:          _lastCalories,
      rmssdMs:           _lastHrv,
      timestamp:         now,
    );
    try {
      await repo.save(r);
      log.d('[$mac] flush: bpm=$_lastBpm spo2=$_lastSpo2 hrv=$_lastHrv');
    } catch (e) {
      log.e('[$mac] flush error: $e');
    }
  }
}
