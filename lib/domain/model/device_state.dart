/// Estado do ciclo de vida de um device BLE.
///
/// Transições válidas:
///   disconnected → connecting → streaming
///   streaming → disconnected (perda de sinal)
///   streaming → degraded (circuit breaker após 5 falhas)
///   degraded → connecting (reset manual ou backoff expirado)
enum DeviceState {
  /// Device não conectado, nenhuma tentativa em andamento.
  disconnected,

  /// Tentativa de conexão em progresso (scan + GATT connect + discover).
  connecting,

  /// Conectado e recebendo dados BLE.
  streaming,

  /// Circuit breaker aberto — 5+ falhas consecutivas.
  /// Reconexão automática suspensa até reset ou backoff 5min.
  degraded,
}
