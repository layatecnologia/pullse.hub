import 'package:unlimit_hub_flutter/domain/model/atleta_perfil.dart';

/// Calcula o gasto calórico por frequência cardíaca usando a fórmula de Keytel (2005).
///
/// Referência: Keytel LR et al., "Prediction of energy expenditure from heart
/// rate monitoring during submaximal exercise", J Sports Sci, 2005.
///
/// Fórmulas:
///   Homem: Cal/min = (−55.09 + 0.6309×FC + 0.1988×peso + 0.2017×idade) / 4.184
///   Mulher: Cal/min = (−20.40 + 0.4472×FC − 0.1263×peso + 0.074×idade)  / 4.184
///
/// Válida para FC entre ~90–200 bpm e exercício submáximo contínuo.
class CalorieCalculator {
  CalorieCalculator._();

  /// Retorna kcal acumuladas em [elapsedSeconds] com [bpm] constante,
  /// dado o perfil do atleta. Retorna null se o perfil for inválido.
  static double? kcal({
    required int    bpm,
    required AtletaPerfil perfil,
    required double elapsedSeconds,
  }) {
    if (elapsedSeconds <= 0) return null;

    final w = perfil.pesoKg;
    final a = perfil.idade.toDouble();
    final hr = bpm.toDouble();

    double calPerMin;
    if (perfil.sexo == 'M') {
      calPerMin = (-55.0969 + (0.6309 * hr) + (0.1988 * w) + (0.2017 * a)) / 4.184;
    } else {
      calPerMin = (-20.4022 + (0.4472 * hr) - (0.1263 * w) + (0.074  * a)) / 4.184;
    }

    // Abaixo do basal (repouso total) o resultado é negativo — clamp a 0
    if (calPerMin < 0) calPerMin = 0;

    return calPerMin * (elapsedSeconds / 60.0);
  }

  /// Retorna kcal por segundo — conveniente para acumular 1 bpm/s.
  static double? kcalPerSecond({
    required int    bpm,
    required AtletaPerfil perfil,
  }) =>
      kcal(bpm: bpm, perfil: perfil, elapsedSeconds: 1.0);
}
