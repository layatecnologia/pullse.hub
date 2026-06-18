import 'package:unlimit_hub_flutter/domain/model/device_event.dart';
import 'package:unlimit_hub_flutter/domain/model/device_state.dart';

/// Contrato abstrato para adapters BLE.
///
/// [StandardHrmAdapter] implementa para H1/HW9 (GATT padrão).
/// [NusDeviceAdapter] implementa para H59 (Nordic UART Service em Dart puro).
///
/// [HubManager] trabalha exclusivamente com [DeviceProtocol] —
/// agnóstico ao tipo de device.
abstract class DeviceProtocol {
  /// MAC address do device.
  String get mac;

  /// ID do hub ao qual este adapter está vinculado.
  String get hubId;

  /// Stream do estado atual do device.
  /// Replay do último estado para novos subscribers.
  Stream<DeviceState> get stateStream;

  /// Stream de eventos BLE (BPM, bateria, erros, etc.).
  Stream<DeviceEvent> get events;

  /// Estado atual snapshot (sem await).
  DeviceState get currentState;

  /// Inicia conexão BLE.
  /// Scan por MAC → GATT connect → discover services → subscribe characteristics.
  Future<void> connect();

  /// Desconecta e cancela reconexão automática.
  Future<void> disconnect();

  /// Reseta circuit breaker — permite novas tentativas de reconexão.
  void resetCircuit();

  /// Libera todos os recursos (streams, subscriptions, timers).
  /// Deve ser chamado antes de descartar o adapter.
  void release();
}
