import 'package:drift/drift.dart';
import 'package:unlimit_hub_flutter/data/local/app_database.dart';
import 'package:unlimit_hub_flutter/domain/model/reading.dart';
import 'package:unlimit_hub_flutter/domain/repository/reading_repository.dart';

class DriftReadingRepository implements ReadingRepository {
  final AppDatabase _db;
  DriftReadingRepository(this._db);

  @override
  Future<void> save(Reading r) => _db.upsertReading(ReadingsTableCompanion.insert(
    chaveSync:         r.chaveSync,
    deviceMac:         r.deviceMac,
    hubId:             r.hubId,
    idSessao:          Value(r.idSessao),
    bpm:               r.bpm,
    spo2Percentual:    Value(r.spo2Percentual),
    calorias:          Value(r.calorias),
    bateriaPercentual: Value(r.bateriaPercentual),
    rmssdMs:           Value(r.rmssdMs),
    timestamp:         r.timestamp,
    synced:            const Value(false),
  ));

  @override
  Future<List<Reading>> getPending() async {
    final rows = await _db.getPending();
    return rows.map(_fromRow).toList();
  }

  @override
  Future<void> markSynced(List<int> ids) => _db.markSynced(ids);

  @override
  Stream<List<Reading>> watchByDevice(String mac, {int limit = 60}) =>
      _db.watchByDevice(mac, limit: limit)
          .map((rows) => rows.map(_fromRow).toList());

  Reading _fromRow(ReadingsTableData r) => Reading(
    id:                r.id,
    chaveSync:         r.chaveSync,
    deviceMac:         r.deviceMac,
    hubId:             r.hubId,
    idSessao:          r.idSessao,
    bpm:               r.bpm,
    spo2Percentual:    r.spo2Percentual,
    calorias:          r.calorias,
    bateriaPercentual: r.bateriaPercentual,
    rmssdMs:           r.rmssdMs,
    timestamp:         r.timestamp,
    synced:            r.synced,
  );
}
