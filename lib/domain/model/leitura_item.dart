/// Leitura individual retornada por GET /api/Leitura/ListarPorSessao.
class LeituraItem {
  final int      id;
  final int      bpm;
  final int?     spo2Percentual;
  final double?  calorias;
  final int?     bateriaPercentual;
  final int?     rmssdMs;
  final DateTime timestamp;

  const LeituraItem({
    required this.id,
    required this.bpm,
    this.spo2Percentual,
    this.calorias,
    this.bateriaPercentual,
    this.rmssdMs,
    required this.timestamp,
  });

  factory LeituraItem.fromJson(Map<String, dynamic> j) => LeituraItem(
        id:                j['id']                 as int,
        bpm:               j['bpm']                as int,
        spo2Percentual:    j['spo2_percentual']     as int?,
        calorias:          (j['calorias'] as num?)?.toDouble(),
        bateriaPercentual: j['bateria_percentual']  as int?,
        rmssdMs:           j['rmssd_ms']            as int?,
        timestamp:         DateTime.parse(j['timestamp'] as String),
      );
}
