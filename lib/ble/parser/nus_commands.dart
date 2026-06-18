/// Comandos TX para o H59 via NUS (port das Req classes do SDK Oudmon).
///
/// Estrutura TX (BaseReqCmd.getData()):
///   CMD_DATA_LENGTH = 16 bytes
///   bytes[0]    = key (notifyKey do comando)
///   bytes[1..12] = subData (preenchido com zeros onde não usado)
///   bytes[15]   = CRC = sum(bytes[0..14]) & 0xFF
///
/// WRITE_TYPE_NO_RESPONSE para 6e400002 (confirmado Fase 2).

const _cmdLen = 16;

// ── Helpers ───────────────────────────────────────────────────────────────────

List<int> _buildCmd(int key, List<int> subData) {
  final bytes = List<int>.filled(_cmdLen, 0);
  bytes[0] = key & 0xFF;
  for (var i = 0; i < subData.length && i + 1 < _cmdLen - 1; i++) {
    bytes[i + 1] = subData[i] & 0xFF;
  }
  // CRC = soma dos 15 primeiros bytes, truncado para 8 bits
  int crc = 0;
  for (var i = 0; i < _cmdLen - 1; i++) {
    crc += bytes[i];
  }
  bytes[_cmdLen - 1] = crc & 0xFF;
  return bytes;
}

/// BCD de um número decimal de 2 dígitos.
/// Ex: 25 → 0x25
int _decimalToBcd(int value) {
  final unit   = value % 10;
  final decade = value ~/ 10;
  return (decade << 4) | unit;
}

// ── Comandos ─────────────────────────────────────────────────────────────────

class NusCommands {
  NusCommands._();

  // Chaves (keys)
  static const _keyStartHr = 105; // 0x69
  static const _keyStopHr  = 106; // 0x6A

  // Action sub-types (StartHeartRateReq)
  static const _actionStart = 1;

  // Measurement types (StartHeartRateReq)
  static const _typeRealtime   = 6;  // TYPE_REALTIMEHEARTRATE
  static const _typeBloodOxy   = 3;  // TYPE_BLOODOXYGEN (SpO2)

  // Stop sub-types (StopHeartRateReq)
  static const _stopTypeHr  = 1;
  static const _stopTypeSpo2 = 3;

  /// Inicia HR realtime (~1 BPM/s).
  ///
  /// Port de: StartHeartRateReq.getRealtimeHeartRate(ACTION_START)
  /// → key=105, subData=[6, 1, 0]
  static List<int> startRealtimeHr() {
    return _buildCmd(_keyStartHr, [_typeRealtime, _actionStart, 0]);
  }

  /// Para HR streaming.
  ///
  /// Port de: StopHeartRateReq.stopHeartRate(0)
  /// → key=106, subData=[1, 0, 0]
  static List<int> stopRealtimeHr() {
    return _buildCmd(_keyStopHr, [_stopTypeHr, 0, 0]);
  }

  /// Inicia leitura de SpO2 (interrompe HR streaming).
  ///
  /// Port de: StartHeartRateReq.getSimpleReq(TYPE_BLOODOXYGEN)
  /// sub = BCD(25) para type >= 3
  /// → key=105, subData=[3, 0x25, 0]
  static List<int> startSpo2() {
    return _buildCmd(_keyStartHr, [_typeBloodOxy, _decimalToBcd(25), 0]);
  }

  /// Para leitura de SpO2.
  ///
  /// Port de: StopHeartRateReq.stopBloodOxygen(oxyValue)
  /// → key=106, subData=[3, 0, 0]
  static List<int> stopSpo2() {
    return _buildCmd(_keyStopHr, [_stopTypeSpo2, 0, 0]);
  }

  /// Solicita nível de bateria.
  ///
  /// Port de: SimpleKeyReq(CMD_GET_DEVICE_ELECTRICITY_VALUE = 3)
  /// Device responde com notifyKey=3 (BatteryRsp).
  static List<int> requestBattery() {
    return _buildCmd(3, []);
  }

  /// Solicita passos + calorias do dia (TodaySportDataRsp).
  ///
  /// Port de: SimpleKeyReq(CMD_GET_STEP_TODAY = 72)
  /// Device responde com notifyKey=72.
  static List<int> requestStepsToday() {
    return _buildCmd(72, []);
  }
}
