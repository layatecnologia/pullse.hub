/// Parser para a characteristic 0x2A37 (Heart Rate Measurement).
///
/// Spec Bluetooth SIG:
///   byte[0] = flags
///     bit 0: 0 = BPM uint8, 1 = BPM uint16
///     bit 1: Sensor Contact Status bit 0
///     bit 2: Sensor Contact Status bit 1
///     bit 3: Energy Expended present
///     bit 4: RR-Interval present
///   byte[1]    = BPM (uint8)  — se flags bit 0 = 0
///   bytes[1-2] = BPM (uint16, little-endian) — se flags bit 0 = 1
///
/// H1 e HW9 confirmados: enviam BPM uint8 (flags bit 0 = 0).
class StandardHrmParser {
  /// Extrai BPM do raw notify value de 0x2A37.
  ///
  /// Retorna null se o payload for inválido (len < 2).
  static int? parseBpm(List<int> bytes) {
    if (bytes.length < 2) return null;

    final flags = bytes[0];
    final isUint16 = (flags & 0x01) != 0;

    if (isUint16) {
      if (bytes.length < 3) return null;
      // little-endian uint16
      return bytes[1] | (bytes[2] << 8);
    } else {
      return bytes[1];
    }
  }

  /// Extrai RR intervals em ms (se presentes no payload).
  ///
  /// Retorna lista vazia se não houver RR data.
  /// Nota: H59 não envia RRI no modo realtime — confirmado na Fase 2.
  static List<int> parseRrIntervals(List<int> bytes) {
    if (bytes.length < 2) return [];

    final flags = bytes[0];
    final isUint16Bpm = (flags & 0x01) != 0;
    final hasEnergyExpended = (flags & 0x08) != 0;
    final hasRrInterval = (flags & 0x10) != 0;

    if (!hasRrInterval) return [];

    // Calcular offset onde começa RR data
    int offset = isUint16Bpm ? 3 : 2;
    if (hasEnergyExpended) offset += 2;

    final rr = <int>[];
    while (offset + 1 < bytes.length) {
      final rrRaw = bytes[offset] | (bytes[offset + 1] << 8);
      // RR resolution: 1/1024 segundo → converter para ms
      rr.add((rrRaw * 1000 / 1024).round());
      offset += 2;
    }
    return rr;
  }
}
