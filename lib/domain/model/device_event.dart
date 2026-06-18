import 'package:freezed_annotation/freezed_annotation.dart';
import 'device_state.dart';

part 'device_event.freezed.dart';

/// Eventos emitidos pelos adapters BLE.
///
/// Sealed class via freezed — exhaustive switch sem default.
/// [mac] identifica o device de origem em todos os eventos.
@freezed
sealed class DeviceEvent with _$DeviceEvent {
  /// Leitura de BPM em tempo real (~1/s).
  const factory DeviceEvent.bpm({
    required String mac,
    required String hubId,
    required int bpm,
    required DateTime timestamp,
  }) = BpmEvent;

  /// Leitura de oxigenação sanguínea (SpO2).
  /// H59 only — polling a cada 2 minutos.
  const factory DeviceEvent.spo2({
    required String mac,
    required String hubId,
    required int spo2Percent,
    required DateTime timestamp,
  }) = SpO2Event;

  /// Passos e calorias acumulados desde meia-noite.
  /// H59 only — notifyKey 72 (TodaySportDataRsp).
  const factory DeviceEvent.steps({
    required String mac,
    required String hubId,
    required int steps,
    required double calories,
    required DateTime timestamp,
  }) = StepsEvent;

  /// Nível de bateria (0–100).
  const factory DeviceEvent.battery({
    required String mac,
    required String hubId,
    required int percent,
    required DateTime timestamp,
  }) = BatteryEvent;

  /// Mudança de estado de conexão.
  const factory DeviceEvent.stateChanged({
    required String mac,
    required String hubId,
    required DeviceState state,
    required DateTime timestamp,
  }) = StateChangedEvent;

  /// Erro BLE (write timeout, discover failure, etc.).
  const factory DeviceEvent.error({
    required String mac,
    required String hubId,
    required String errorCode,
    required String message,
    required DateTime timestamp,
  }) = ErrorEvent;
}
