/// Parser NUS proprietário H59 — port fiel do DeviceParser.kt + Rsp classes.
///
/// Estrutura do frame NUS (confirmada Fase 2):
///   byte[0]    = notifyKey (bits 0-6) | isError (bit 7)
///   byte[1..N-2] = payload (passado para o handler)
///   byte[N-1]  = CRC (não validado em runtime — device envia correto)
///
/// Estrutura do payload (=data passado a acceptData nas Rsp classes):
///   payload[0] = type (sub-tipo do comando)
///   payload[1] = errCode
///   payload[2..] = dados específicos por type

// ── notifyKeys ───────────────────────────────────────────────────────────────

const kNusKeyBattery   = 3;
const kNusKeyStress    = 55;
const kNusKeyHrv       = 57;
const kNusKeySleep     = 68;
const kNusKeySport     = 72;
const kNusKeyHeartRate = 105;
const kNusKeyStopHr    = 106; // ACK de stop

// ── Types (sub-tipo dentro do payload) ───────────────────────────────────────

const kHrTypeRealtime       = 6;   // TYPE_REALTIMEHEARTRATE
const kHrTypeBloodOxygen    = 3;   // TYPE_BLOODOXYGEN
const kHrTypeBoRawData      = 14;  // TYPE_BO_Raw_Data_Measurement — SpO2
const kHrTypeOneClick       = 12;  // TYPE_One_lick_Measurement (typo no SDK)

// ── Resultados ───────────────────────────────────────────────────────────────

class NusBpmResult {
  final int bpm;
  const NusBpmResult(this.bpm);
}

class NusSpO2Result {
  final int spo2Percent;
  const NusSpO2Result(this.spo2Percent);
}

class NusBatteryResult {
  final int percent;
  final bool charging;
  const NusBatteryResult(this.percent, this.charging);
}

class NusSportResult {
  final int totalSteps;
  final int calories; // kcal acumulado desde meia-noite
  const NusSportResult(this.totalSteps, this.calories);
}

// ── NusParser ─────────────────────────────────────────────────────────────────

class NusParser {
  /// Extrai notifyKey e isError do primeiro byte.
  static ({int notifyKey, bool isError}) parseHeader(List<int> bytes) {
    if (bytes.isEmpty) return (notifyKey: 0, isError: false);
    final first = bytes[0] & 0xFF;
    return (
      notifyKey: first & 0x7F,
      isError:   (first & 0x80) != 0,
    );
  }

  /// Extrai payload (bytes[1..N-2]) de um frame NUS.
  static List<int> extractPayload(List<int> bytes) {
    if (bytes.length <= 2) return const [];
    return bytes.sublist(1, bytes.length - 1);
  }

  // ── Parsers por notifyKey ──────────────────────────────────────────────────

  /// notifyKey=105 → BPM (type=6, else branch).
  ///
  /// payload[0] = type, payload[1] = errCode, payload[2] = BPM
  static NusBpmResult? parseBpm(List<int> payload) {
    if (payload.length < 3) return null;
    final type = payload[0] & 0xFF;
    if (type != kHrTypeRealtime) return null;
    final bpm = payload[2] & 0xFF;
    if (bpm == 0) return null;
    return NusBpmResult(bpm);
  }

  /// notifyKey=105, type=14 → SpO2 (BO Raw Data).
  ///
  /// payload[12] = bloodOxygen percent
  static NusSpO2Result? parseSpo2(List<int> payload) {
    if (payload.length < 13) return null;
    final type = payload[0] & 0xFF;
    if (type != kHrTypeBoRawData) return null;
    final spo2 = payload[12] & 0xFF;
    if (spo2 == 0) return null;
    return NusSpO2Result(spo2);
  }

  /// notifyKey=3 → Bateria.
  ///
  /// payload[0] = percent (0–100), payload[1] = 1 se carregando
  static NusBatteryResult? parseBattery(List<int> payload) {
    if (payload.isEmpty) return null;
    final percent  = payload[0] & 0xFF;
    final charging = payload.length > 1 && payload[1] == 1;
    return NusBatteryResult(percent.clamp(0, 100), charging);
  }

  /// notifyKey=72 → Passos e Calorias (TodaySportDataRsp).
  ///
  /// payload[0..2] = totalSteps (big-endian 3 bytes)
  /// payload[6..8] = calories   (big-endian 3 bytes, valor em kcal)
  static NusSportResult? parseSport(List<int> payload) {
    if (payload.length < 9) return null;
    final steps    = _bytes3ToInt(payload, 0);
    final calories = _bytes3ToInt(payload, 6);
    return NusSportResult(steps, calories);
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  /// Big-endian 3 bytes → int (port de BLEDataFormatUtils.bytes2Int).
  static int _bytes3ToInt(List<int> data, int offset) {
    return ((data[offset]     & 0xFF) << 16) |
           ((data[offset + 1] & 0xFF) << 8)  |
            (data[offset + 2] & 0xFF);
  }
}
