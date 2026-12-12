// Drift skladiste (KT3 celina 1): kes i red na VM-u, baza u memoriji.
//
// Proverava ugovor porta `OfflineStore`: odgovor servera se upise i kroz
// tok vraca isti domenski snimak (ukljucujuci `playedAt`), red je vezan za
// korisnika, oznacava pokusaje/odbijanje, a brisanje na odjavi kes brise
// dok red ostavlja.
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_domain/radioroom_domain.dart';
import 'package:radioroom_mobile/data/local/app_database.dart';
import 'package:radioroom_mobile/data/local/drift_offline_store.dart';

final _now = DateTime.utc(2026, 12, 12, 20);

Room _room(String id, String name) =>
    Room(id: RoomId(id), name: name, hostId: const UserId('host1'));

Round _round() => Round(
  id: const RoundId('round1'),
  roomId: const RoomId('r1'),
  startsAt: _now,
  endsAt: _now.add(const Duration(minutes: 10)),
);

Proposal _proposal(String id, {ProposalStatus? status}) => Proposal(
  id: ProposalId(id),
  roomId: const RoomId('r1'),
  song: Song(title: 'Pesma $id', artist: 'Izvodjac', durationMs: 1234),
  proposedBy: const UserId('u1'),
  proposedAt: _now,
  status: status ?? const InVoting(),
);

RoomSnapshot _snapshot() => RoomSnapshot(
  room: _room('r1', 'Petak u Studentskom'),
  round: _round(),
  proposals: [
    _proposal('p1'),
    // `playedAt` je jedino stanje sa podatkom — mora da prezivi kes.
    _proposal(
      'p2',
      status: Played(_now.subtract(const Duration(minutes: 5))),
    ),
  ],
  votes: [
    Vote(
      id: const VoteId('v1'),
      roundId: const RoundId('round1'),
      proposalId: const ProposalId('p1'),
      voterId: const UserId('u2'),
      castAt: _now,
    ),
  ],
);

PendingOperation _op(
  String key,
  UserId user, {
  OutboxKind kind = OutboxKind.proposeSong,
  String payload = '{"song":{"title":"X","artist":"Y"}}',
}) => PendingOperation(
  idempotencyKey: key,
  userId: user,
  roomId: const RoomId('r1'),
  kind: kind,
  payloadJson: payload,
  createdAt: _now,
);

void main() {
  late AppDatabase db;
  late DriftOfflineStore store;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    store = DriftOfflineStore(db);
  });

  tearDown(() => db.close());

  group('kes soba', () {
    test('prazan kes: lista prazna, snimak null', () async {
      expect(await store.watchRooms().first, isEmpty);
      expect(await store.watchRoom(const RoomId('r1')).first, isNull);
      expect(await store.readRoom(const RoomId('r1')), isNull);
    });

    test('saveRooms upise listu, ponovni upis zamenjuje', () async {
      await store.saveRooms([_room('r1', 'A'), _room('r2', 'B')]);
      expect(await store.watchRooms().first, [
        _room('r1', 'A'),
        _room('r2', 'B'),
      ]);

      await store.saveRooms([_room('r2', 'B2')]);
      expect(await store.watchRooms().first, [_room('r2', 'B2')]);
    });

    test('saveRoomSnapshot -> readRoom daje isti snimak i vreme', () async {
      await store.saveRoomSnapshot(_snapshot(), _now);
      final cached = await store.readRoom(const RoomId('r1'));
      expect(cached, isNotNull);
      expect(cached!.snapshot, _snapshot());
      expect(cached.refreshedAt, _now);
    });

    test('watchRoom emituje snimak posle upisa', () async {
      final stream = store.watchRoom(const RoomId('r1'));
      expect(await stream.first, isNull);
      await store.saveRoomSnapshot(_snapshot(), _now);
      expect(await stream.firstWhere((s) => s != null), _snapshot());
    });

    test('ponovni upis snimka zamenjuje stari', () async {
      await store.saveRoomSnapshot(_snapshot(), _now);
      final newer = RoomSnapshot(
        room: _room('r1', 'Novo ime'),
        round: _round(),
        proposals: const [],
        votes: const [],
      );
      await store.saveRoomSnapshot(newer, _now);
      expect((await store.readRoom(const RoomId('r1')))?.snapshot, newer);
    });
  });

  group('red operacija', () {
    test('enqueue i citanje po korisniku, redosled po nastanku', () async {
      await store.enqueue(_op('k2', const UserId('u1')));
      await store.enqueue(_op('k1', const UserId('u2')));
      await store.enqueue(_op('k3', const UserId('u1')));

      final mine = await store.outboxForUser(const UserId('u1'));
      expect(mine.map((o) => o.idempotencyKey), ['k2', 'k3']);
      expect(mine.first, _op('k2', const UserId('u1')));
    });

    test('isti kljuc dvaput u red je greska', () async {
      await store.enqueue(_op('k1', const UserId('u1')));
      expect(
        () => store.enqueue(_op('k1', const UserId('u1'))),
        throwsA(anything),
      );
    });

    test('recordAttempt povecava broj pokusaja i vreme', () async {
      await store.enqueue(_op('k1', const UserId('u1')));
      await store.recordAttempt('k1', _now);
      await store.recordAttempt('k1', _now.add(const Duration(minutes: 1)));
      final op = (await store.outboxForUser(const UserId('u1'))).single;
      expect(op.attempts, 2);
      expect(op.lastAttemptAt, _now.add(const Duration(minutes: 1)));
    });

    test('markRejected cuva operaciju sa razlogom; potvrda je brise', () async {
      await store.enqueue(_op('k1', const UserId('u1')));
      await store.markRejected(
        idempotencyKey: 'k1',
        code: 'action_not_allowed',
        dataJson: '{"action":"withdrawProposal"}',
      );
      final op = (await store.outboxForUser(const UserId('u1'))).single;
      expect(op.status, OutboxStatus.rejected);
      expect(op.rejectionCode, 'action_not_allowed');
      expect(op.rejectionDataJson, '{"action":"withdrawProposal"}');

      await store.acknowledgeRejected('k1');
      expect(await store.outboxForUser(const UserId('u1')), isEmpty);
    });

    test('markSent uklanja samo tu operaciju', () async {
      await store.enqueue(_op('k1', const UserId('u1')));
      await store.enqueue(_op('k2', const UserId('u1')));
      await store.markSent('k1');
      final left = await store.outboxForUser(const UserId('u1'));
      expect(left.map((o) => o.idempotencyKey), ['k2']);
    });

    test('watchOutboxForUser emituje pri upisu', () async {
      final stream = store.watchOutboxForUser(const UserId('u1'));
      expect(await stream.first, isEmpty);
      await store.enqueue(_op('k1', const UserId('u1')));
      expect(
        await stream.firstWhere((ops) => ops.isNotEmpty),
        [_op('k1', const UserId('u1'))],
      );
    });
  });

  group('odjava', () {
    test('clearSessionData brise kes, red ostavlja netaknut', () async {
      await store.saveRooms([_room('r1', 'A')]);
      await store.saveRoomSnapshot(_snapshot(), _now);
      await store.enqueue(_op('k1', const UserId('u1')));
      await store.markRejected(
        idempotencyKey: 'k1',
        code: 'too_many_active_proposals',
        dataJson: '{}',
      );

      await store.clearSessionData();

      expect(await store.watchRooms().first, isEmpty);
      expect(await store.readRoom(const RoomId('r1')), isNull);
      // Neposlana (i odbijena, nepotvrdjena) operacija prezivljava odjavu.
      final ops = await store.outboxForUser(const UserId('u1'));
      expect(ops, hasLength(1));
      expect(ops.single.status, OutboxStatus.rejected);
      // Drugi korisnik svoj red ne vidi (tuđe se ne salje u njegovo ime).
      expect(await store.outboxForUser(const UserId('u2')), isEmpty);
    });
  });
}
