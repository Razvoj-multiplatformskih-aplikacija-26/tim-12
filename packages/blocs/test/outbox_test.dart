// Outbox (KT3 celina 3): kljuc idempotencije, pravilo ponavljanja, payload
// i slanje reda (`OutboxSyncer`).
//
// Pravila su ciste funkcije pa se testiraju bez sata i mreze: sat je
// fiksiran/zumiran, repozitorijum je mock (dokazuje i da se poziv NE
// desi kad operacija nije dospela ili je odbijena).
import 'dart:convert';

import 'package:mocktail/mocktail.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_contract/radioroom_contract.dart';
import 'package:radioroom_domain/radioroom_domain.dart';
import 'package:radioroom_mapping/radioroom_mapping.dart';
import 'package:test/test.dart';

import 'fake_offline_store.dart';

class _MockRepository extends Mock implements ProposalRepository {}

const _roomId = RoomId('r1');
const _user = UserId('u1');
const _song = Song(title: 'Fuego', artist: 'Elena');
final _now = DateTime.utc(2026, 12, 12, 20);

Proposal _proposal() => Proposal(
  id: const ProposalId('p1'),
  roomId: _roomId,
  song: _song,
  proposedBy: _user,
  proposedAt: _now,
  status: const Proposed(),
);

PendingOperation _op({
  String key = 'kljuc-1',
  OutboxKind kind = OutboxKind.proposeSong,
  String? payloadJson,
  DateTime? createdAt,
  DateTime? lastAttemptAt,
  int attempts = 0,
  OutboxStatus status = OutboxStatus.pending,
  String? rejectionCode,
}) => PendingOperation(
  idempotencyKey: key,
  userId: _user,
  roomId: _roomId,
  kind: kind,
  payloadJson:
      payloadJson ??
      (kind == OutboxKind.proposeSong
          ? proposeSongPayload(_song)
          : proposalChangePayload(const ProposalId('p5'))),
  createdAt: createdAt ?? _now,
  status: status,
  attempts: attempts,
  lastAttemptAt: lastAttemptAt,
  rejectionCode: rejectionCode,
);

void main() {
  setUpAll(() {
    registerFallbackValue(_roomId);
    registerFallbackValue(_song);
    registerFallbackValue(_user);
    registerFallbackValue(const ProposalId('p5'));
  });

  group('kljuc idempotencije', () {
    final uuidV4 = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    );

    test('novi kljuc je UUID v4 i svaki je drugaciji', () {
      final a = newIdempotencyKey();
      final b = newIdempotencyKey();
      expect(a, matches(uuidV4));
      expect(b, matches(uuidV4));
      expect(a, isNot(b));
    });
  });

  group('pravilo ponavljanja', () {
    test('pauze: 5s, 15s, 1min pa kap 5min', () {
      expect(outboxBackoffFor(0), Duration.zero);
      expect(outboxBackoffFor(1), const Duration(seconds: 5));
      expect(outboxBackoffFor(2), const Duration(seconds: 15));
      expect(outboxBackoffFor(3), const Duration(minutes: 1));
      expect(outboxBackoffFor(4), const Duration(minutes: 5));
      expect(outboxBackoffFor(10), const Duration(minutes: 5));
    });

    test('operacija bez pokusaja je odmah dospela', () {
      expect(isOutboxDue(_op(), _now), isTrue);
    });

    test('posle pokusaja ceka se pauza pa je ponovo dospela', () {
      final justTried = _op(attempts: 1, lastAttemptAt: _now);
      expect(
        isOutboxDue(justTried, _now.add(const Duration(seconds: 4))),
        isFalse,
      );
      expect(
        isOutboxDue(justTried, _now.add(const Duration(seconds: 5))),
        isTrue,
      );

      final second = _op(attempts: 2, lastAttemptAt: _now);
      expect(
        isOutboxDue(second, _now.add(const Duration(seconds: 14))),
        isFalse,
      );
      expect(
        isOutboxDue(second, _now.add(const Duration(seconds: 15))),
        isTrue,
      );

      final capped = _op(attempts: 7, lastAttemptAt: _now);
      expect(
        isOutboxDue(capped, _now.add(const Duration(minutes: 4))),
        isFalse,
      );
      expect(
        isOutboxDue(capped, _now.add(const Duration(minutes: 5))),
        isTrue,
      );
    });

    test('odbijena operacija se vise ne salje', () {
      final rejected = _op(status: OutboxStatus.rejected);
      expect(isOutboxDue(rejected, _now.add(const Duration(days: 1))), isFalse);
    });
  });

  group('payload operacije', () {
    test('propose: isti JSON kao CreateProposalRequest iz domena', () {
      const song = Song(
        title: 'Fuego',
        artist: 'Elena',
        album: 'Album',
        durationMs: 180000,
        externalLink: 'https://example.com/1',
      );
      final payload = proposeSongPayload(song);
      expect(
        payload,
        jsonEncode(CreateProposalRequest(song: song.toDto()).toJson()),
      );
      expect(songFromProposePayload(payload), song);
    });

    test('withdraw: telo je {proposalId} i vraca ID', () {
      final payload = proposalChangePayload(const ProposalId('p5'));
      expect(jsonDecode(payload), {'proposalId': 'p5'});
      expect(proposalIdFromPayload(payload), const ProposalId('p5'));
      expect(proposalIdFromPayload('nije json'), isNull);
    });

    test('ostecen payload vraca null', () {
      expect(songFromProposePayload('{}'), isNull);
      expect(songFromProposePayload('nije json'), isNull);
      expect(proposalIdFromPayload('{}'), isNull);
    });
  });

  group('OutboxSyncer', () {
    late _MockRepository repository;

    setUp(() => repository = _MockRepository());

    OutboxSyncer syncerWith(
      FakeOfflineStore store, {
      DateTime? at,
      UserId? Function()? currentUser,
    }) =>
        OutboxSyncer(
          repository: repository,
          store: store,
          currentUser: currentUser ?? () => _user,
          clock: () => at ?? _now,
        );

    test('posalje pending predlog sa svojim kljucem i brise ga iz reda', () async {
      final store = FakeOfflineStore(outbox: [_op()]);
      when(
        () => repository.propose(
          roomId: any(named: 'roomId'),
          song: any(named: 'song'),
          proposedBy: any(named: 'proposedBy'),
          idempotencyKey: any(named: 'idempotencyKey'),
        ),
      ).thenAnswer((_) async => _proposal());

      final resolved = await syncerWith(store).flushFor(_user);

      expect(resolved, 1);
      expect(store.outboxNow, isEmpty);
      verify(
        () => repository.propose(
          roomId: _roomId,
          song: _song,
          proposedBy: _user,
          idempotencyKey: 'kljuc-1',
        ),
      ).called(1);
    });

    test('posalje povlacenje sa proposalId iz payload-a', () async {
      final store = FakeOfflineStore(
        outbox: [_op(key: 'kljuc-2', kind: OutboxKind.withdrawProposal)],
      );
      when(
        () => repository.withdrawProposal(
          roomId: any(named: 'roomId'),
          proposalId: any(named: 'proposalId'),
          idempotencyKey: any(named: 'idempotencyKey'),
        ),
      ).thenAnswer((_) async => _proposal().withStatus(const Removed()));

      final resolved = await syncerWith(store).flushFor(_user);

      expect(resolved, 1);
      expect(store.outboxNow, isEmpty);
      verify(
        () => repository.withdrawProposal(
          roomId: _roomId,
          proposalId: const ProposalId('p5'),
          idempotencyKey: 'kljuc-2',
        ),
      ).called(1);
    });

    test('uklanjanje i pustena idu na svoj poziv, sa svojim kljucem', () async {
      const id = ProposalId('p5');
      final store = FakeOfflineStore(
        outbox: [
          _op(key: 'ukloni', kind: OutboxKind.removeProposal),
          _op(key: 'pustena', kind: OutboxKind.markPlayed),
        ],
      );
      when(
        () => repository.removeProposal(
          roomId: _roomId,
          proposalId: id,
          idempotencyKey: 'ukloni',
        ),
      ).thenAnswer((_) async => _proposal().withStatus(const Removed()));
      when(
        () => repository.markPlayed(
          roomId: _roomId,
          proposalId: id,
          idempotencyKey: 'pustena',
        ),
      ).thenAnswer((_) async => _proposal().withStatus(Played(_now)));

      expect(await syncerWith(store).flushFor(_user), 2);
      expect(store.outboxNow, isEmpty);
    });

    test('server odbije: operacija ostaje u redu kao odbijena i ne salje se vise', () async {
      final store = FakeOfflineStore(outbox: [_op()]);
      when(
        () => repository.propose(
          roomId: any(named: 'roomId'),
          song: any(named: 'song'),
          proposedBy: any(named: 'proposedBy'),
          idempotencyKey: any(named: 'idempotencyKey'),
        ),
      ).thenThrow(
        const ServerRejected(
          ApiError(
            code: ErrorCodes.tooManyActiveProposals,
            data: {'limit': 3},
          ),
        ),
      );

      final resolved = await syncerWith(store).flushFor(_user);

      expect(resolved, 1);
      final remaining = store.outboxNow;
      expect(remaining, hasLength(1));
      expect(remaining.single.status, OutboxStatus.rejected);
      expect(remaining.single.rejectionCode, ErrorCodes.tooManyActiveProposals);
      expect(
        jsonDecode(remaining.single.rejectionDataJson!),
        {'limit': 3},
      );

      // Sledeci prolaz ne salje odbijenu operaciju ponovo.
      final again = await syncerWith(store).flushFor(_user);
      expect(again, 0);
      verify(
        () => repository.propose(
          roomId: any(named: 'roomId'),
          song: any(named: 'song'),
          proposedBy: any(named: 'proposedBy'),
          idempotencyKey: any(named: 'idempotencyKey'),
        ),
      ).called(1);
    });

    for (final code in [ErrorCodes.sessionExpired, ErrorCodes.unauthenticated]) {
      test('mrtva prijava ($code): red ostaje pending, salje se posle nove prijave', () async {
        final store = FakeOfflineStore(
          outbox: [_op(key: 'kljuc-1'), _op(key: 'kljuc-2')],
        );
        var sessionValid = false;
        final sentKeys = <String?>[];
        when(
          () => repository.propose(
            roomId: any(named: 'roomId'),
            song: any(named: 'song'),
            proposedBy: any(named: 'proposedBy'),
            idempotencyKey: any(named: 'idempotencyKey'),
          ),
        ).thenAnswer((call) async {
          sentKeys.add(call.namedArguments[#idempotencyKey] as String?);
          if (!sessionValid) throw ServerRejected(ApiError(code: code));
          return _proposal();
        });

        expect(await syncerWith(store).flushFor(_user), 0);
        expect(
          store.outboxNow.map((op) => op.status),
          everyElement(OutboxStatus.pending),
        );
        // Prolaz je prekinut: druga operacija nije ni pokusana.
        expect(sentKeys, ['kljuc-1']);

        sessionValid = true;
        final later = _now.add(const Duration(minutes: 10));
        expect(await syncerWith(store, at: later).flushFor(_user), 2);
        expect(store.outboxNow, isEmpty);
        expect(sentKeys, ['kljuc-1', 'kljuc-1', 'kljuc-2']);
      });
    }

    test('tehnicki kvar: ostaje pending, backoff vazi, sledeci pokusaj uspeva', () async {
      final store = FakeOfflineStore(outbox: [_op()]);
      var calls = 0;
      when(
        () => repository.propose(
          roomId: any(named: 'roomId'),
          song: any(named: 'song'),
          proposedBy: any(named: 'proposedBy'),
          idempotencyKey: any(named: 'idempotencyKey'),
        ),
      ).thenAnswer((_) async {
        calls++;
        if (calls == 1) throw Exception('mreza');
        return _proposal();
      });

      expect(await syncerWith(store, at: _now).flushFor(_user), 0);
      expect(store.outboxNow, hasLength(1));
      expect(store.outboxNow.single.status, OutboxStatus.pending);
      expect(store.outboxNow.single.attempts, 1);
      expect(store.outboxNow.single.lastAttemptAt, _now);

      // Odmah posle pokusaja pauza jos traje: nema ni poziva portu.
      expect(
        await syncerWith(
          store,
          at: _now.add(const Duration(seconds: 4)),
        ).flushFor(_user),
        0,
      );
      expect(calls, 1);

      // Posle 5s je dospelo: ponovni pokusaj sa ISTIM kljucem.
      expect(
        await syncerWith(
          store,
          at: _now.add(const Duration(seconds: 5)),
        ).flushFor(_user),
        1,
      );
      expect(store.outboxNow, isEmpty);
      verify(
        () => repository.propose(
          roomId: _roomId,
          song: _song,
          proposedBy: _user,
          idempotencyKey: 'kljuc-1',
        ),
      ).called(2);
    });

    test('tehnicki kvar prekida prolaz: sledeca operacija se ne salje u istom krugu', () async {
      final store = FakeOfflineStore(
        outbox: [
          _op(key: 'kljuc-1'),
          _op(key: 'kljuc-2', payloadJson: proposeSongPayload(const Song(title: 'Druga', artist: 'X'))),
        ],
      );
      when(
        () => repository.propose(
          roomId: any(named: 'roomId'),
          song: any(named: 'song'),
          proposedBy: any(named: 'proposedBy'),
          idempotencyKey: any(named: 'idempotencyKey'),
        ),
      ).thenThrow(Exception('mreza'));

      final resolved = await syncerWith(store).flushFor(_user);

      expect(resolved, 0);
      expect(store.outboxNow, hasLength(2));
      expect(store.outboxNow[0].attempts, 1);
      expect(store.outboxNow[1].attempts, 0);
    });

    test('ostecen payload: operacija se markira kao odbijena, ne salje se', () async {
      final store = FakeOfflineStore(
        outbox: [_op(payloadJson: 'nije json')],
      );

      final resolved = await syncerWith(store).flushFor(_user);

      expect(resolved, 1);
      expect(store.outboxNow.single.status, OutboxStatus.rejected);
      expect(store.outboxNow.single.rejectionCode, ErrorCodes.badRequest);
      verifyNever(
        () => repository.propose(
          roomId: any(named: 'roomId'),
          song: any(named: 'song'),
          proposedBy: any(named: 'proposedBy'),
          idempotencyKey: any(named: 'idempotencyKey'),
        ),
      );
    });

    test('tudji red se ne dira: salje se samo za zadatog korisnika', () async {
      final store = FakeOfflineStore(
        outbox: [
          _op(key: 'tudj'),
          PendingOperation(
            idempotencyKey: 'drugi-korisnik',
            userId: const UserId('u2'),
            roomId: _roomId,
            kind: OutboxKind.proposeSong,
            payloadJson: proposeSongPayload(_song),
            createdAt: _now,
          ),
        ],
      );
      when(
        () => repository.propose(
          roomId: any(named: 'roomId'),
          song: any(named: 'song'),
          proposedBy: any(named: 'proposedBy'),
          idempotencyKey: any(named: 'idempotencyKey'),
        ),
      ).thenAnswer((_) async => _proposal());

      expect(await syncerWith(
          store,
          currentUser: () => const UserId('u2'),
        ).flushFor(const UserId('u2')),
        1,
      );
      expect(store.outboxNow, hasLength(1));
      expect(store.outboxNow.single.idempotencyKey, 'tudj');
    });

    for (final (opis, next) in [
      ('odjava', null),
      ('prijava drugog korisnika', const UserId('u2')),
    ]) {
      test('$opis usred prolaza: ostatak reda ceka svog vlasnika', () async {
        final store = FakeOfflineStore(
          outbox: [_op(key: 'kljuc-1'), _op(key: 'kljuc-2')],
        );
        UserId? loggedIn = _user;
        final sentKeys = <String?>[];
        when(
          () => repository.propose(
            roomId: any(named: 'roomId'),
            song: any(named: 'song'),
            proposedBy: any(named: 'proposedBy'),
            idempotencyKey: any(named: 'idempotencyKey'),
          ),
        ).thenAnswer((call) async {
          sentKeys.add(call.namedArguments[#idempotencyKey] as String?);
          // Prijava se menja dok je prva operacija u letu.
          if (sentKeys.length == 1) loggedIn = next;
          return _proposal();
        });
        final syncer = syncerWith(store, currentUser: () => loggedIn);

        expect(await syncer.flushFor(_user), 1);
        expect(sentKeys, ['kljuc-1']);
        expect(store.outboxNow.single.idempotencyKey, 'kljuc-2');
        expect(store.outboxNow.single.status, OutboxStatus.pending);
        // Nije ni pokusana, pa pauza ponavljanja nije potrosena.
        expect(store.outboxNow.single.attempts, 0);

        // Vlasnik se ponovo prijavi: ostatak krece.
        loggedIn = _user;
        expect(await syncer.flushFor(_user), 1);
        expect(sentKeys, ['kljuc-1', 'kljuc-2']);
        expect(store.outboxNow, isEmpty);
      });
    }

    test('ignoreBackoff salje odmah iako pauza ponavljanja jos traje', () async {
      final store = FakeOfflineStore(
        outbox: [
          _op(
            key: 'kljuc-brzo',
            attempts: 4,
            lastAttemptAt: _now,
          ),
        ],
      );
      when(
        () => repository.propose(
          roomId: any(named: 'roomId'),
          song: any(named: 'song'),
          proposedBy: any(named: 'proposedBy'),
          idempotencyKey: any(named: 'idempotencyKey'),
        ),
      ).thenAnswer((_) async => _proposal());

      // 2 sekunde kasnije (pauza je 5 min): obican prolaz preskace,
      // ignoreBackoff (povratak veze) salje odmah.
      final soon = _now.add(const Duration(seconds: 2));
      expect(await syncerWith(store, at: soon).flushFor(_user), 0);
      expect(
        await syncerWith(store, at: soon).flushFor(_user, ignoreBackoff: true),
        1,
      );
      expect(store.outboxNow, isEmpty);
    });
  });
}
