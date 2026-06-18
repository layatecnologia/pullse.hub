enum DeviceState { disconnected, connecting, connected, streaming }

class DeviceEvent {
  final String mac;
  final DeviceState state;
  final int? bpm;
  final int? rriMs;
  final int? spo2;
  final int? battery;
  final int? steps;
  final int? calories;
  final int? rmssdMs;
  final DateTime timestamp;

  const DeviceEvent({
    required this.mac,
    required this.state,
    this.bpm,
    this.rriMs,
    this.spo2,
    this.battery,
    this.steps,
    this.calories,
    this.rmssdMs,
    required this.timestamp,
  });

  DeviceEvent copyWith({
    DeviceState? state,
    int? bpm,
    int? rriMs,
    int? spo2,
    int? battery,
    int? steps,
    int? calories,
    int? rmssdMs,
  }) => DeviceEvent(
    mac: mac,
    state: state ?? this.state,
    bpm: bpm ?? this.bpm,
    rriMs: rriMs ?? this.rriMs,
    spo2: spo2 ?? this.spo2,
    battery: battery ?? this.battery,
    steps: steps ?? this.steps,
    calories: calories ?? this.calories,
    rmssdMs: rmssdMs ?? this.rmssdMs,
    timestamp: DateTime.now(),
  );
}
