// Lokalna baza mobilne aplikacije (KT3): drift nad SQLite-om.
//
// Dve vrste podataka:
// - kes: poslednji odgovori servera (lista soba i snimak sobe). Cuva se
//   JSON ogledalo ugovornog oblika (`RoomDto` / `RoomSnapshotDto`) —
//   prevod iz domena i nazad je vec testiran u `packages/mapping`, pa kes
//   ne moze da se razidje sa onim sto server salje. Snimak je jedna
//   atomska celina (soba + runda + predlozi + glasovi), kako ga server i
//   salje; zato jedna tabela, ne po entitetima.
// - red operacija (outbox): upisi napravljeni bez mreze, vezani za
//   korisnika i kljuc idempotencije.
//
// Otvaranje datoteke zivi u `database_connection.dart` (platforma);
// ovde je samo sema, da testovi mogu da otvore bazu u memoriji.
import 'package:drift/drift.dart';

part 'app_database.g.dart';

/// Kes liste soba: jedan red po sobi, JSON je `RoomDto.toJson()`.
class CachedRooms extends Table {
  TextColumn get id => text()();
  TextColumn get json => text()();

  /// Kad je lista stigla sa servera (isto u svim redovima; UTC ms).
  IntColumn get refreshedAtMs => integer()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Kes snimka sobe: jedan red po sobi, JSON je `RoomSnapshotDto.toJson()`.
/// Vreme se cuva kao milisekunde od epohe (UTC) — jedini izvor istine o
/// "poslednjem osvezavanju" za indikator na ekranu.
class CachedSnapshots extends Table {
  TextColumn get roomId => text()();
  TextColumn get json => text()();
  IntColumn get refreshedAtMs => integer()();

  @override
  Set<Column> get primaryKey => {roomId};
}

/// Trajni red operacija bez mreze. Kljuc idempotencije je primarni kljuc:
/// isti kljuc ne moze dvaput u red, a server po njemu pamti odgovor.
class Outbox extends Table {
  TextColumn get idempotencyKey => text()();
  TextColumn get userId => text()();
  TextColumn get roomId => text()();

  /// `OutboxKind.name`.
  TextColumn get kind => text()();

  /// Telo zahteva kako se salje — doslovno, da ponovno slanje bude isti
  /// zahtev (isti kljuc + isto telo = isti odgovor na serveru).
  TextColumn get payloadJson => text()();
  IntColumn get createdAtMs => integer()();

  /// `OutboxStatus.name` (`pending` / `rejected`).
  TextColumn get status =>
      text().withDefault(const Constant('pending'))();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  IntColumn get lastAttemptAtMs => integer().nullable()();

  /// Razlog odbijanja, kad server odbije (`{code, data}` iz ugovora).
  TextColumn get rejectionCode => text().nullable()();
  TextColumn get rejectionDataJson => text().nullable()();

  @override
  Set<Column> get primaryKey => {idempotencyKey};
}

@DriftDatabase(tables: [CachedRooms, CachedSnapshots, Outbox])
class AppDatabase extends _$AppDatabase {
  /// Executor se ubrizgava: produkcija daje datoteku
  /// (`database_connection.dart`), testovi memoriju.
  AppDatabase(super.executor);

  @override
  int get schemaVersion => 2;

  /// v2: lista soba pamti vreme osvezavanja. Kes se puni sa servera, pa se
  /// tabela pravi iznova; red operacija se ne dira.
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.deleteTable(cachedRooms.actualTableName);
        await m.createTable(cachedRooms);
      }
    },
  );
}
