import 'dart:io';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

part 'app_database.g.dart';

/// Tabela de leituras biométricas — schema alinhado ao app_database.g.dart existente.
class ReadingsTable extends Table {
  /// ID local — AUTO_INCREMENT gerado pelo Drift.
  IntColumn   get id                => integer().autoIncrement()();

  /// Chave de dedup: {mac}_{timestampMs} — UNIQUE para UPSERT na API.
  TextColumn  get chaveSync         => text().unique()();

  /// MAC address do device de origem.
  TextColumn  get deviceMac         => text()();

  /// ID do hub que coletou a leitura.
  TextColumn  get hubId             => text()();

  /// FK para sessao. Null até a sessão ser criada na API.
  IntColumn   get idSessao          => integer().nullable()();

  /// BPM — média da janela 15s (obrigatório).
  IntColumn   get bpm               => integer()();

  /// SpO2 (0–100). Null para H1/HW9.
  IntColumn   get spo2Percentual    => integer().nullable()();

  /// Calorias acumuladas. Null para H1/HW9.
  RealColumn  get calorias          => real().nullable()();

  /// Bateria (0–100). Null se não disponível no flush.
  IntColumn   get bateriaPercentual => integer().nullable()();

  /// HRV — RMSSD em ms. Null para H59.
  IntColumn   get rmssdMs           => integer().nullable()();

  /// Timestamp da coleta (UTC).
  DateTimeColumn get timestamp      => dateTime()();

  /// true = já sincronizado com a API.
  BoolColumn  get synced            => boolean().withDefault(const Constant(false))();
}

@DriftDatabase(tables: [ReadingsTable])
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  @override int get schemaVersion => 1;

  // ── DAO ───────────────────────────────────────────────────────────────────

  /// UPSERT por chaveSync (UNIQUE) — idempotente.
  Future<void> upsertReading(ReadingsTableCompanion r) =>
      into(readingsTable).insertOnConflictUpdate(r);

  /// Retorna todas as leituras ainda não sincronizadas.
  Future<List<ReadingsTableData>> getPending() =>
      (select(readingsTable)..where((t) => t.synced.equals(false))).get();

  /// Marca leituras como sincronizadas pelo id local (AUTO_INCREMENT).
  Future<void> markSynced(List<int> ids) =>
      (update(readingsTable)..where((t) => t.id.isIn(ids)))
          .write(const ReadingsTableCompanion(synced: Value(true)));

  /// Stream das últimas [limit] leituras de um device, ordenadas por timestamp desc.
  Stream<List<ReadingsTableData>> watchByDevice(String mac, {int limit = 60}) =>
      (select(readingsTable)
        ..where((t) => t.deviceMac.equals(mac))
        ..orderBy([(t) => OrderingTerm.desc(t.timestamp)])
        ..limit(limit))
          .watch();
}

LazyDatabase _openConnection() => LazyDatabase(() async {
  final dir  = await getApplicationDocumentsDirectory();
  final file = File(p.join(dir.path, 'pullse_hub.db'));
  return NativeDatabase(file);
});
