// Drift implementacija porta `OfflineStore` (KT3) — kes i red mobilne.
//
// Kes se puni iskljucivo odgovorima servera i citaju ga ekrani kroz tok;
// red (outbox) je trajan i vezan za korisnika. Brisanje na odjavi
// (`clearSessionData`) kes briše, red ostavlja — po specifikaciji
// neposlane operacije ne nestaju tiho i ne prelaze drugom korisniku.
import 'dart:convert';

import 'package:drift/drift.dart' hide Column;
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_contract/radioroom_contract.dart';
import 'package:radioroom_domain/radioroom_domain.dart';
import 'package:radioroom_mapping/radioroom_mapping.dart';

import 'app_database.dart';
import 'database_connection.dart';

final class DriftOfflineStore implements OfflineStore {
  DriftOfflineStore(this._db);

  /// Produkcijska baza: datoteka u dokumentima aplikacije.
  factory DriftOfflineStore.production() =>
      DriftOfflineStore(AppDatabase(openAppDatabase()));

  final AppDatabase _db;

  // --- kes liste soba -------------------------------------------------------

  @override
  Stream<List<Room>> watchRooms() => _db
      .select(_db.cachedRooms)
      .watch()
      .map((rows) => [for (final row in rows) _roomFromJson(row.json)]);

  @override
  Future<CachedRoomList?> readRooms() async {
    final rows = await _db.select(_db.cachedRooms).get();
    if (rows.isEmpty) return null;
    return CachedRoomList(
      rooms: [for (final row in rows) _roomFromJson(row.json)],
      refreshedAt: DateTime.fromMillisecondsSinceEpoch(
        rows.first.refreshedAtMs,
        isUtc: true,
      ),
    );
  }

  @override
  Future<void> saveRooms(List<Room> rooms, DateTime refreshedAt) async {
    await _db.transaction(() async {
      await _db.delete(_db.cachedRooms).go();
      await _db.batch((batch) {
        batch.insertAll(_db.cachedRooms, [
          for (final room in rooms)
            CachedRoomsCompanion.insert(
              id: room.id.value,
              json: jsonEncode(room.toDto().toJson()),
              refreshedAtMs: refreshedAt.millisecondsSinceEpoch,
            ),
        ]);
      });
    });
  }

  // --- kes snimka sobe ------------------------------------------------------

  @override
  Stream<RoomSnapshot?> watchRoom(RoomId roomId) => (_db.select(
    _db.cachedSnapshots,
  )..where((t) => t.roomId.equals(roomId.value))).watchSingleOrNull().map(
    (row) => row == null ? null : _snapshotFromJson(row.json),
  );

  @override
  Future<CachedRoomSnapshot?> readRoom(RoomId roomId) async {
    final row = await (_db.select(
      _db.cachedSnapshots,
    )..where((t) => t.roomId.equals(roomId.value))).getSingleOrNull();
    if (row == null) return null;
    return CachedRoomSnapshot(
      snapshot: _snapshotFromJson(row.json),
      refreshedAt: DateTime.fromMillisecondsSinceEpoch(
        row.refreshedAtMs,
        isUtc: true,
      ),
    );
  }

  @override
  Future<void> saveRoomSnapshot(
    RoomSnapshot snapshot,
    DateTime refreshedAt,
  ) async {
    final dto = roomSnapshotToDto(
      room: snapshot.room,
      round: snapshot.round,
      proposals: snapshot.proposals,
      votes: snapshot.votes,
    );
    await _db
        .into(_db.cachedSnapshots)
        .insertOnConflictUpdate(
          CachedSnapshotsCompanion.insert(
            roomId: snapshot.room.id.value,
            json: jsonEncode(dto.toJson()),
            refreshedAtMs: refreshedAt.millisecondsSinceEpoch,
          ),
        );
  }

  // --- red operacija (outbox) ----------------------------------------------

  @override
  Stream<List<PendingOperation>> watchOutboxForUser(UserId userId) => _outboxQuery(
    userId,
  ).watch().map((rows) => [for (final row in rows) _operationFromRow(row)]);

  @override
  Future<List<PendingOperation>> outboxForUser(UserId userId) async {
    final rows = await _outboxQuery(userId).get();
    return [for (final row in rows) _operationFromRow(row)];
  }

  Selectable<OutboxData> _outboxQuery(UserId userId) => _db.select(_db.outbox)
    ..where((t) => t.userId.equals(userId.value))
    ..orderBy([(t) => OrderingTerm.asc(t.createdAtMs)]);

  @override
  Future<void> enqueue(PendingOperation operation) =>
      _db.into(_db.outbox).insert(_companionFromOperation(operation));

  @override
  Future<void> recordAttempt(String idempotencyKey, DateTime at) =>
      _db.customUpdate(
        'UPDATE outbox SET attempts = attempts + 1, '
        'last_attempt_at_ms = ? WHERE idempotency_key = ?',
        variables: [
          Variable<int>(at.millisecondsSinceEpoch),
          Variable<String>(idempotencyKey),
        ],
      );

  @override
  Future<void> markSent(String idempotencyKey) =>
      _deleteOperation(idempotencyKey);

  @override
  Future<void> markRejected({
    required String idempotencyKey,
    required String code,
    required String dataJson,
  }) => (_db.update(_db.outbox)
        ..where((t) => t.idempotencyKey.equals(idempotencyKey)))
      .write(
        OutboxCompanion(
          status: const Value('rejected'),
          rejectionCode: Value(code),
          rejectionDataJson: Value(dataJson),
        ),
      );

  @override
  Future<void> acknowledgeRejected(String idempotencyKey) =>
      _deleteOperation(idempotencyKey);

  Future<void> _deleteOperation(String idempotencyKey) => (_db.delete(
    _db.outbox,
  )..where((t) => t.idempotencyKey.equals(idempotencyKey))).go();

  // --- brisanje na odjavi ----------------------------------------------------

  @override
  Future<void> clearSessionData() => _db.transaction(() async {
    // Samo kes: podaci prijave nestaju sa uredjaja, red operacija ostaje
    // za svog korisnika (vidi port). Ko se sledeci prijavi vidi samo kes
    // koji se tek napuni njegovim odgovorima i sopstveni red.
    await _db.delete(_db.cachedRooms).go();
    await _db.delete(_db.cachedSnapshots).go();
  });

  @override
  Future<void> clearUserData(UserId userId) => _db.transaction(() async {
    await clearSessionData();
    await (_db.delete(
      _db.outbox,
    )..where((t) => t.userId.equals(userId.value))).go();
  });

  // --- prevod red <-> port ---------------------------------------------------

  Room _roomFromJson(String json) =>
      RoomDto.fromJson(_jsonMap(json)).toDomain();

  RoomSnapshot _snapshotFromJson(String json) {
    final record = RoomSnapshotDto.fromJson(_jsonMap(json)).toDomain();
    return RoomSnapshot(
      room: record.room,
      round: record.round,
      proposals: record.proposals,
      votes: record.votes,
    );
  }

  /// JSON tekst u mapu ugovora; baca isti `FormatException` kao DTO kad je
  /// kes ostecen (npr. rucno dirana baza) — pozivalac to u KT3 celini 2
  /// pretvara u "nema svezih podataka", ne u prazan ekran.
  Map<String, Object?> _jsonMap(String json) {
    final decoded = jsonDecode(json);
    if (decoded is! Map) {
      throw const FormatException('Kes: ocekivan JSON objekat');
    }
    return {for (final e in decoded.entries) '${e.key}': e.value};
  }

  PendingOperation _operationFromRow(OutboxData row) => PendingOperation(
    idempotencyKey: row.idempotencyKey,
    userId: UserId(row.userId),
    roomId: RoomId(row.roomId),
    kind: OutboxKind.values.byName(row.kind),
    payloadJson: row.payloadJson,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row.createdAtMs, isUtc: true),
    status: OutboxStatus.values.byName(row.status),
    attempts: row.attempts,
    lastAttemptAt: row.lastAttemptAtMs == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(row.lastAttemptAtMs!, isUtc: true),
    rejectionCode: row.rejectionCode,
    rejectionDataJson: row.rejectionDataJson,
  );

  OutboxCompanion _companionFromOperation(PendingOperation op) =>
      OutboxCompanion.insert(
        idempotencyKey: op.idempotencyKey,
        userId: op.userId.value,
        roomId: op.roomId.value,
        kind: op.kind.name,
        payloadJson: op.payloadJson,
        createdAtMs: op.createdAt.millisecondsSinceEpoch,
        status: Value(op.status.name),
        attempts: Value(op.attempts),
        lastAttemptAtMs: Value(op.lastAttemptAt?.millisecondsSinceEpoch),
        rejectionCode: Value(op.rejectionCode),
        rejectionDataJson: Value(op.rejectionDataJson),
      );
}
