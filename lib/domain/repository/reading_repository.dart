import 'package:unlimit_hub_flutter/domain/model/reading.dart';

abstract class ReadingRepository {
  Future<void> save(Reading reading);
  Future<List<Reading>> getPending();

  /// Marca leituras como sincronizadas pelo id local (Drift AUTO_INCREMENT).
  Future<void> markSynced(List<int> ids);

  Stream<List<Reading>> watchByDevice(String mac, {int limit = 60});
}
