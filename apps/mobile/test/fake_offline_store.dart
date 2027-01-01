// Lazni `OfflineStore` u memoriji za widget testove (KT3 celina 2).
//
// Kopija iz `packages/blocs/test`: isti tok/ponasanje kao drift
// implementacija, ali bez SQLite-a — pravi drift pokriva
// `offline_store_test.dart`; ovde se proverava ožičenje ekrana.
// Red je ovde samo da interfejs bude potpun — slanje testira celina 3.
import 'dart:async';

import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_domain/radioroom_domain.dart';

final class FakeOfflineStore implements OfflineStore {
  FakeOfflineStore({
    List<Room> rooms = const [],
    Map<RoomId, CachedRoomSnapshot> snapshots = const {},
    List<PendingOperation> outbox = const [],
  })  : _rooms = rooms,
        _snapshots = Map.of(snapshots),
        _outbox = List.of(outbox);

  List<Room> _rooms;
  DateTime _roomsRefreshedAt = defaultRoomsRefreshedAt;

  /// Vreme liste soba zadate kroz konstruktor.
  static final defaultRoomsRefreshedAt = DateTime.utc(2026, 12, 12, 19);
  final Map<RoomId, CachedRoomSnapshot> _snapshots;
  List<PendingOperation> _outbox;

  final _roomsCtrl = StreamController<List<Room>>.broadcast();
  final _snapCtrl = StreamController<RoomSnapshot>.broadcast();
  final _outboxCtrl = StreamController<List<PendingOperation>>.broadcast();

  /// Za testove: trenutni sadrzaj reda (bez toka).
  List<PendingOperation> get outboxNow => List.unmodifiable(_outbox);

  /// Za testove: trenutni kes soba (bez toka).
  List<Room> get roomsNow => List.unmodifiable(_rooms);

  /// Za testove: trenutni snimak sobe iz kesa (bez toka).
  CachedRoomSnapshot? snapshotFor(RoomId roomId) => _snapshots[roomId];

  Stream<T> _withCurrent<T>(T current, Stream<T> updates) =>
      Stream.multi((controller) {
        controller.add(current);
        final sub = updates.listen(controller.add);
        // Bez vracanja Future-a: u laznom vremenu testa `stream.first` bi
        // zauvek cekao da se otkazivanje zavrsi.
        controller.onCancel = () {
          unawaited(sub.cancel());
        };
      });

  // --- kes lista soba -------------------------------------------------------

  @override
  Stream<List<Room>> watchRooms() => _withCurrent(_rooms, _roomsCtrl.stream);

  @override
  Future<void> saveRooms(List<Room> rooms, DateTime refreshedAt) async {
    _rooms = rooms;
    _roomsRefreshedAt = refreshedAt;
    _roomsCtrl.add(rooms);
  }

  @override
  Future<CachedRoomList?> readRooms() async => _rooms.isEmpty
      ? null
      : CachedRoomList(rooms: _rooms, refreshedAt: _roomsRefreshedAt);

  // --- kes snimka sobe ------------------------------------------------------

  @override
  Stream<RoomSnapshot?> watchRoom(RoomId roomId) => _withCurrent(
        _snapshots[roomId]?.snapshot,
        _snapCtrl.stream.where((s) => s.room.id == roomId),
      );

  @override
  Future<CachedRoomSnapshot?> readRoom(RoomId roomId) async =>
      _snapshots[roomId];

  @override
  Future<void> saveRoomSnapshot(
    RoomSnapshot snapshot,
    DateTime refreshedAt,
  ) async {
    _snapshots[snapshot.room.id] =
        CachedRoomSnapshot(snapshot: snapshot, refreshedAt: refreshedAt);
    _snapCtrl.add(snapshot);
  }

  // --- red operacija --------------------------------------------------------

  List<PendingOperation> _forUser(UserId user) =>
      [for (final op in _outbox) if (op.userId == user) op];

  void _emitOutbox(UserId user) => _outboxCtrl.add(_forUser(user));

  @override
  Stream<List<PendingOperation>> watchOutboxForUser(UserId userId) => _withCurrent(
        _forUser(userId),
        _outboxCtrl.stream.map((_) => _forUser(userId)),
      );

  @override
  Future<List<PendingOperation>> outboxForUser(UserId userId) async =>
      _forUser(userId);

  @override
  Future<void> enqueue(PendingOperation operation) async {
    if (_outbox.any((o) => o.idempotencyKey == operation.idempotencyKey)) {
      throw StateError('Dupli kljuc u redu: ${operation.idempotencyKey}');
    }
    _outbox.add(operation);
    _emitOutbox(operation.userId);
  }

  @override
  Future<void> recordAttempt(String idempotencyKey, DateTime at) async {
    _outbox = [
      for (final op in _outbox)
        op.idempotencyKey == idempotencyKey
            ? op.copyWith(attempts: op.attempts + 1, lastAttemptAt: at)
            : op,
    ];
    final changed = _outbox.where((o) => o.idempotencyKey == idempotencyKey);
    if (changed.isNotEmpty) _emitOutbox(changed.first.userId);
  }

  @override
  Future<void> markSent(String idempotencyKey) async {
    final removed = _outbox.where((o) => o.idempotencyKey == idempotencyKey);
    _outbox = [
      for (final op in _outbox)
        if (op.idempotencyKey != idempotencyKey) op,
    ];
    if (removed.isNotEmpty) _emitOutbox(removed.first.userId);
  }

  @override
  Future<void> markRejected({
    required String idempotencyKey,
    required String code,
    required String dataJson,
  }) async {
    _outbox = [
      for (final op in _outbox)
        op.idempotencyKey == idempotencyKey
            ? op.copyWith(
                status: OutboxStatus.rejected,
                rejectionCode: code,
                rejectionDataJson: dataJson,
              )
            : op,
    ];
    final changed = _outbox.where((o) => o.idempotencyKey == idempotencyKey);
    if (changed.isNotEmpty) _emitOutbox(changed.first.userId);
  }

  @override
  Future<void> acknowledgeRejected(String idempotencyKey) =>
      markSent(idempotencyKey);

  @override
  Future<void> clearSessionData() async {
    _rooms = const [];
    _snapshots.clear();
    _roomsCtrl.add(_rooms);
    // Red namerno netaknut (port, stavka 4).
  }

  @override
  Future<void> clearUserData(UserId userId) async {
    await clearSessionData();
    _outbox = [
      for (final op in _outbox)
        if (op.userId != userId) op,
    ];
    _emitOutbox(userId);
  }
}
