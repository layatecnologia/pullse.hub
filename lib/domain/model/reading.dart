import 'package:freezed_annotation/freezed_annotation.dart';

part 'reading.freezed.dart';
part 'reading.g.dart';

/// Snapshot de leitura biométrica de um device.
///
/// [id]        — identity local (Drift AUTO_INCREMENT, null antes do primeiro save)
/// [chaveSync] — chave de dedup: {mac}_{timestampMs}, usada para UPSERT na API
@freezed
abstract class Reading with _$Reading {
  const factory Reading({
    /// ID local gerado pelo Drift (AUTO_INCREMENT). Null antes de persistir.
    int? id,

    /// Chave de deduplicação: {mac}_{timestampMs}.
    required String chaveSync,

    /// MAC address do device de origem.
    required String deviceMac,

    /// ID do hub que coletou a leitura.
    required String hubId,

    /// FK para sessao.
    int? idSessao,

    /// BPM — frequência cardíaca instantânea.
    required int bpm,

    /// Oxigenação sanguínea (0–100). Null se não disponível.
    int? spo2Percentual,

    /// Calorias acumuladas. Null se não disponível.
    double? calorias,

    /// Nível de bateria (0–100). Null se não disponível.
    int? bateriaPercentual,

    /// HRV — RMSSD em ms. Null se device não envia RRI.
    int? rmssdMs,

    /// Timestamp da coleta (UTC).
    required DateTime timestamp,

    /// true = já sincronizado com a API.
    @Default(false) bool synced,
  }) = _Reading;

  factory Reading.fromJson(Map<String, dynamic> json) =>
      _$ReadingFromJson(json);
}
