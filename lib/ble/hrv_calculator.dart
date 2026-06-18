import 'dart:math';

/// Calcula RMSSD em janela deslizante de N amostras RRI (ms).
/// Filtro fisiológico: descarta RRI fora de 300–2000ms.
class HrvCalculator {
  final int windowSize;
  final _rri = <int>[];

  HrvCalculator({this.windowSize = 20});

  /// Adiciona RRI (ms). Retorna RMSSD calculado, ou null se janela insuficiente.
  int? addRri(int rriMs) {
    if (rriMs < 300 || rriMs > 2000) return null; // filtro fisiológico
    _rri.add(rriMs);
    if (_rri.length > windowSize) _rri.removeAt(0);
    if (_rri.length < 2) return null;
    return _calcRmssd();
  }

  int _calcRmssd() {
    double sumSq = 0;
    for (int i = 1; i < _rri.length; i++) {
      final diff = _rri[i] - _rri[i - 1];
      sumSq += diff * diff;
    }
    return sqrt(sumSq / (_rri.length - 1)).round();
  }

  void reset() => _rri.clear();
}
