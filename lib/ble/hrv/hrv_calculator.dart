import 'dart:math';

/// Calcula métricas de HRV a partir de intervalos RR.
///
/// Janela deslizante de [windowSize] amostras (~20s a 1 BPM/s).
class HrvCalculator {
  final int windowSize;
  final _buffer = <int>[];

  /// Limites fisiológicos de um intervalo RR humano (30–200 bpm).
  static const int _rrMinMs = 300;  // 200 bpm
  static const int _rrMaxMs = 2000; // 30 bpm

  HrvCalculator({this.windowSize = 20});

  /// Adiciona um ou mais intervalos RR (em ms), filtrando valores fora da faixa
  /// fisiológica (< 300ms ou > 2000ms), e retorna RMSSD se houver dados suficientes.
  int? addSamples(List<int> rriMs) {
    final valid = rriMs.where((r) => r >= _rrMinMs && r <= _rrMaxMs);
    _buffer.addAll(valid);
    // Mantém apenas os últimos [windowSize] intervalos
    if (_buffer.length > windowSize) {
      _buffer.removeRange(0, _buffer.length - windowSize);
    }
    return rmssd;
  }

  /// RMSSD em ms — null se menos de 2 amostras.
  int? get rmssd {
    if (_buffer.length < 2) return null;
    double sumSq = 0;
    for (var i = 1; i < _buffer.length; i++) {
      final diff = _buffer[i] - _buffer[i - 1];
      sumSq += diff * diff;
    }
    return sqrt(sumSq / (_buffer.length - 1)).round();
  }

  void reset() => _buffer.clear();
}
