import 'dart:async';
import 'dart:collection';

import 'package:unlimit_hub_flutter/domain/model/device_event.dart';
import 'package:unlimit_hub_flutter/domain/model/reading.dart';

/// Janela deslizante de 15s por device — port do ReadingBuffer.kt.
///
/// Acumula [DeviceEvent]s em uma janela temporal e emite um [Reading]
/// consolidado a cada [flushInterval] (padrão: 15s).
///
/// Lógica de consolidação:
/// - BPM: média dos valores recebidos na janela (ignora 0)
/// - SpO2: último valor válido
/// - Calories: último valor
/// - Battery: último valor
/// - RMSSD: último valor calculado pelo HrvCalculator (via [updateHrv])
///
/// Nota: steps é mantido em DeviceMetrics para exibição na UI, mas
/// não é persistido na tabela leitura (não há valor analítico por janela).
///
/// Uso:
/// ```dart
/// final buffer = ReadingBuffer(mac: mac, hubId: hubId);
/// adapter.events.listen(buffer.push);
/// hub.hrvStream.listen((h) { if (h.mac == mac) buffer.updateHrv(h.rmssd); });
/// buffer.readings.listen((r) => repository.save(r));
/// buffer.start();
/// ```
class ReadingBuffer {
  final String mac;
  final String hubId;

  /// Não é `final`: um device pode ser auto-conectado sem sessão (ver
  /// HubViewModel._autoConnectDispositivos) e só ganhar uma de fato depois,
  /// ao ser vinculado a um aluno pela tela Conectar — [updateIdSessao]
  /// atualiza esse valor sem precisar recriar o buffer (perderia a janela
  /// de leituras já acumulada).
  int?   idSessao;
  final Duration flushInterval;

  ReadingBuffer({
    required this.mac,
    required this.hubId,
    this.idSessao,
    this.flushInterval = const Duration(seconds: 15),
  });

  // ── Acumuladores ──────────────────────────────────────────────────────────

  final _bpmWindow    = Queue<int>();
  int?    _lastSpo2;
  double? _lastCalories;
  int?    _lastBattery;

  /// Último RMSSD (ms) recebido do HrvCalculator. Atualizado via [updateHrv].
  int?    _lastHrv;

  // ── Taxa de leitura ────────────────────────────────────────────────────────

  /// Contagem de BPMs recebidos na janela atual.
  int _bpmCountCurrentWindow = 0;

  /// Taxa de leitura da última janela concluída (0.0–1.0).
  /// Começa em 1.0 para não disparar alerta falso no boot.
  double _lastReadingRate = 1.0;

  /// Taxa de leitura da última janela concluída (0.0–1.0).
  /// Abaixo de 0.8 indica perda de pacotes (< 80% de 1 BPM/s esperado).
  double get readingRate => _lastReadingRate;

  // ── Streams ───────────────────────────────────────────────────────────────

  final _readingCtrl = StreamController<Reading>.broadcast();
  Stream<Reading> get readings => _readingCtrl.stream;

  Timer? _flushTimer;
  bool _started = false;

  // ── Public API ─────────────────────────────────────────────────────────────

  /// Inicia o flush periódico.
  void start() {
    if (_started) return;
    _started = true;
    _flushTimer = Timer.periodic(flushInterval, (_) => _flush());
  }

  /// Para o flush periódico e fecha o stream.
  void dispose() {
    _flushTimer?.cancel();
    _readingCtrl.close();
    _started = false;
  }

  /// Processa um [DeviceEvent] — alimenta os acumuladores.
  void push(DeviceEvent event) {
    switch (event) {
      case BpmEvent(:final bpm):
        if (bpm > 0) {
          _bpmWindow.addLast(bpm);
          _bpmCountCurrentWindow++;
        }

      case SpO2Event(:final spo2Percent):
        if (spo2Percent > 0) _lastSpo2 = spo2Percent; // campo local, mapeado para spo2Percentual no flush

      case StepsEvent(:final calories):
        _lastCalories = calories;

      case BatteryEvent(:final percent):
        _lastBattery = percent;

      default:
        break;
    }
  }

  /// Alimenta o último RMSSD calculado pelo HrvCalculator.
  ///
  /// Chamado pelo HubViewModel ao receber um [HrvReading] deste device.
  void updateHrv(int rmssd) {
    _lastHrv = rmssd;
  }

  /// Atualiza a sessão associada a este buffer — ver o comentário no campo
  /// [idSessao]. Some com o próximo flush usar o novo valor.
  void updateIdSessao(int idSessao) {
    this.idSessao = idSessao;
  }

  // ── Private ────────────────────────────────────────────────────────────────

  void _flush() {
    // Calcular taxa ANTES de verificar vazio — janela sem BPM = taxa 0
    final expectedPerWindow = flushInterval.inSeconds; // 15 BPMs esperados em 15s
    _lastReadingRate = (_bpmCountCurrentWindow / expectedPerWindow).clamp(0.0, 1.0);
    _bpmCountCurrentWindow = 0;

    // Não emitir Reading se não há BPM — device offline ou sem dados
    if (_bpmWindow.isEmpty) return;

    final avgBpm = (_bpmWindow.fold(0, (a, b) => a + b) / _bpmWindow.length)
        .round();
    _bpmWindow.clear();

    final timestamp = DateTime.now().toUtc();
    final chaveSync = '${mac}_${timestamp.millisecondsSinceEpoch}';

    final reading = Reading(
      chaveSync:         chaveSync,
      deviceMac:         mac,
      hubId:             hubId,
      idSessao:          idSessao,
      bpm:               avgBpm,
      spo2Percentual:    _lastSpo2,
      calorias:          _lastCalories,
      bateriaPercentual: _lastBattery,
      rmssdMs:           _lastHrv,
      timestamp:         timestamp,
      synced:            false,
    );

    if (!_readingCtrl.isClosed) _readingCtrl.add(reading);
  }
}
