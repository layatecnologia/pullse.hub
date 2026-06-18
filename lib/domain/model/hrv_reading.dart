/// Leitura de HRV calculada a partir de intervalos RR (GATT 0x2A37).
class HrvReading {
  final String mac;
  final String hubId;

  /// RMSSD em milissegundos.
  final int rmssd;

  /// Intervalos RR brutos usados no cálculo (ms).
  final List<int> rriMs;

  final DateTime timestamp;

  const HrvReading({
    required this.mac,
    required this.hubId,
    required this.rmssd,
    required this.rriMs,
    required this.timestamp,
  });

  @override
  String toString() =>
      'HrvReading(mac: $mac, rmssd: ${rmssd}ms, samples: ${rriMs.length})';
}
