// Red operacija kroz Bloc (KT3 celina 3): offline predlog i povlacenje
// zavrsavaju u trajnom redu sa kljucem i payload-om, online poziv nosi
// kljuc, a tehnicki kvar u letu prebacuje istu operaciju (isti kljuc i
// payload) u red umesto u gresku ekrana.
//
// Pravila iz domena vaze i offline (proveravaju se nad kesom pre upisa u
// red), a server je i dalje poslednja rec (odbijanje resava celina 4).
import 'package:bloc_test/bloc_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_domain/radioroom_domain.dart';
import 'package:test/test.dart';

import 'fake_offline_store.dart';

class _MockRepository extends Mock implements ProposalRepository {}

const _roomId = RoomId('r1');
const _user = UserId('u1');
const _room = Room(id: _roomId, name: 'Zurka', hostId: UserId('h1'));
const _newSong = Song(title: 'Nova', artist: 'Bend');
final _now = DateTime.utc(2026, 12, 12, 20);
final _cachedAt = _now.subtract(const Duration(hours: 1));
final _round = Round(
  id: const RoundId('rd1'),
  roomId: _roomId,
  startsAt: _now.subtract(const Duration(minutes: 5)),
  endsAt: _now.add(const Duration(minutes: 5)),
);

Proposal _proposal(String id) => Proposal(
  id: ProposalId(id),
  roomId: _roomId,
  song: const Song(title: 'Stara', artist: 'Bend'),
  proposedBy: _user,
  proposedAt: _now.subtract(const Duration(minutes: 10)),
  status: const InVoting(),
);

RoomSnapshot _snapshot(List<Proposal> proposals) => RoomSnapshot(
  room: _room,
  round: _round,
  proposals: proposals,
  votes: const [],
);

ProposalListState _loaded(
  RoomSnapshot s, {
  required SyncStatus sync,
  List<PendingOperation> outbox = const [],
}) => ProposalsLoaded(
  snapshot: s,
  tally: voteTally(
    round: s.round,
    proposals: s.proposals,
    votes: s.votes,
  ),
  sync: sync,
  outbox: outbox,
);

void main() {
  late _MockRepository repository;

  setUpAll(() {
    registerFallbackValue(_roomId);
    registerFallbackValue(_newSong);
    registerFallbackValue(_user);
  });

  setUp(() => repository = _MockRepository());

  final cachedSnap = _snapshot([_proposal('p-old')]);
  final offlineSync = SyncStatus(
    refreshedAt: _cachedAt,
    failure: RefreshFailure.noConnection,
  );

  FakeOfflineStore storeWithCache() => FakeOfflineStore(
    snapshots: {
      _roomId: CachedRoomSnapshot(snapshot: cachedSnap, refreshedAt: _cachedAt),
    },
  );

  ProposalListBloc build(FakeOfflineStore store) => ProposalListBloc(
    repository: repository,
    roomId: _roomId,
    currentUser: _user,
    clock: () => _now,
    offlineStore: store,
  );

  void stubLoadThrows() =>
      when(() => repository.loadRoom(any())).thenThrow(Exception('mreza'));

  test('glas bez mreze: svaki neuspeh se kaze korisniku, nista u red', () async {
    final store = storeWithCache();
    stubLoadThrows();
    when(
      () => repository.vote(
        roundId: _round.id,
        proposalId: const ProposalId('p-old'),
        voterId: _user,
      ),
    ).thenThrow(Exception('mreza'));
    final bloc = build(store)..add(const ProposalsRequested());
    addTearDown(bloc.close);
    await pumpEventQueue();
    var messages = 0;
    bloc.stream.listen((s) {
      if (s is ProposalsLoaded && s.voteUnsent) messages++;
    });

    bloc.add(const VoteCast(ProposalId('p-old')));
    await pumpEventQueue();
    bloc.add(const VoteCast(ProposalId('p-old')));
    await pumpEventQueue();

    expect(messages, 2);
    expect(store.outboxNow, isEmpty);
  });

  group('izmene koje mogu da se sukobe', () {
    final winner = _proposal('p7').withStatus(const Winner());
    final snapshot = _snapshot([winner]);

    ProposalListBloc opened(FakeOfflineStore store, String user, Role role) {
      stubLoadThrows();
      final bloc = ProposalListBloc(
        repository: repository,
        roomId: _roomId,
        currentUser: UserId(user),
        currentRole: role,
        clock: () => _now,
        offlineStore: store,
      );
      addTearDown(bloc.close);
      return bloc..add(const ProposalsRequested());
    }

    FakeOfflineStore store() => FakeOfflineStore(
      snapshots: {
        _roomId: CachedRoomSnapshot(snapshot: snapshot, refreshedAt: _cachedAt),
      },
    );

    for (final (user, role, event, kind) in [
      (
        'h1',
        Role.host,
        ProposalMarkedPlayed(winner.id),
        OutboxKind.markPlayed,
      ),
      (
        'm1',
        Role.moderator,
        ProposalRemoved(winner.id),
        OutboxKind.removeProposal,
      ),
    ]) {
      test('${kind.name} bez mreze ceka u redu, predlog se ne menja', () async {
        final local = store();
        final bloc = opened(local, user, role)..add(event);
        await pumpEventQueue();

        final operation = local.outboxNow.single;
        expect(operation.kind, kind);
        expect(proposalIdFromPayload(operation.payloadJson), winner.id);
        expect((bloc.state as ProposalsLoaded).snapshot, snapshot);
      });
    }

    test('bez prava nema upisa u red', () async {
      final local = store();
      final bloc = opened(local, 'h2', Role.host)
        ..add(ProposalMarkedPlayed(winner.id));
      await pumpEventQueue();

      expect(local.outboxNow, isEmpty);
      expect((bloc.state as ProposalsLoaded).ruleError, isA<NotRoomHost>());
    });
  });

  group('ProposalListBloc + red operacija', () {
    blocTest<ProposalListBloc, ProposalListState>(
      'bez mreze: predlog ide u red sa kljucem i payload-om, port se ne zove',
      build: () => build(storeWithCache()),
      act: (bloc) => bloc
        ..add(const ProposalsRequested())
        ..add(const ProposalAdded(_newSong)),
      setUp: stubLoadThrows,
      expect: () => [
        _loaded(
          cachedSnap,
          sync: SyncStatus(refreshedAt: _cachedAt),
        ),
        _loaded(cachedSnap, sync: offlineSync),
        isA<ProposalsLoaded>()
            .having((s) => s.snapshot, 'snapshot', cachedSnap)
            .having((s) => s.sync, 'sync', offlineSync)
            .having((s) => s.lastAdded, 'lastAdded', isNull)
            .having(
              (s) => s.outbox,
              'outbox',
              [
                isA<PendingOperation>()
                    .having((o) => o.kind, 'kind', OutboxKind.proposeSong)
                    .having((o) => o.userId, 'userId', _user)
                    .having((o) => o.roomId, 'roomId', _roomId)
                    .having(
                      (o) => o.payloadJson,
                      'payloadJson',
                      proposeSongPayload(_newSong),
                    )
                    .having((o) => o.status, 'status', OutboxStatus.pending)
                    .having(
                      (o) => o.idempotencyKey,
                      'key',
                      matches(RegExp(r'^[0-9a-f-]{36}$')),
                    ),
              ],
            ),
      ],
      verify: (_) {
        verifyNever(
          () => repository.propose(
            roomId: any(named: 'roomId'),
            song: any(named: 'song'),
            proposedBy: any(named: 'proposedBy'),
            idempotencyKey: any(named: 'idempotencyKey'),
          ),
        );
      },
    );

    blocTest<ProposalListBloc, ProposalListState>(
      'bez mreze: povlacenje ide u red, predlog ostaje u snimku do slanja',
      build: () => build(storeWithCache()),
      act: (bloc) => bloc
        ..add(const ProposalsRequested())
        ..add(const ProposalWithdrawn(ProposalId('p-old'))),
      setUp: stubLoadThrows,
      expect: () => [
        _loaded(
          cachedSnap,
          sync: SyncStatus(refreshedAt: _cachedAt),
        ),
        _loaded(cachedSnap, sync: offlineSync),
        isA<ProposalsLoaded>()
            .having((s) => s.snapshot, 'snapshot', cachedSnap)
            .having(
              (s) => s.outbox,
              'outbox',
              [
                isA<PendingOperation>()
                    .having(
                      (o) => o.kind,
                      'kind',
                      OutboxKind.withdrawProposal,
                    )
                    .having(
                      (o) => o.payloadJson,
                      'payloadJson',
                      proposalChangePayload(const ProposalId('p-old')),
                    ),
              ],
            ),
      ],
      verify: (_) {
        verifyNever(
          () => repository.withdrawProposal(
            roomId: any(named: 'roomId'),
            proposalId: any(named: 'proposalId'),
            idempotencyKey: any(named: 'idempotencyKey'),
          ),
        );
      },
    );

    blocTest<ProposalListBloc, ProposalListState>(
      'bez mreze: pravilo max 3 aktivna vazi i pre upisa u red',
      build: () => build(
        FakeOfflineStore(
          snapshots: {
            _roomId: CachedRoomSnapshot(
              snapshot: _snapshot([
                _proposal('p1'),
                _proposal('p2'),
                _proposal('p3'),
              ]),
              refreshedAt: _cachedAt,
            ),
          },
        ),
      ),
      act: (bloc) => bloc
        ..add(const ProposalsRequested())
        ..add(const ProposalAdded(_newSong)),
      setUp: stubLoadThrows,
      expect: () => [
        isA<ProposalsLoaded>(),
        isA<ProposalsLoaded>(),
        isA<ProposalsLoaded>()
            .having(
              (s) => s.ruleError,
              'ruleError',
              isA<TooManyActiveProposals>(),
            )
            .having((s) => s.outbox, 'outbox', isEmpty),
      ],
      verify: (bloc) {
        expect(
          bloc.state is ProposalsLoaded &&
              (bloc.state as ProposalsLoaded).outbox.isEmpty,
          isTrue,
        );
        verifyNever(
          () => repository.propose(
            roomId: any(named: 'roomId'),
            song: any(named: 'song'),
            proposedBy: any(named: 'proposedBy'),
            idempotencyKey: any(named: 'idempotencyKey'),
          ),
        );
      },
    );

    blocTest<ProposalListBloc, ProposalListState>(
      'online: predlog nosi kljuc idempotencije',
      build: () => build(FakeOfflineStore()),
      act: (bloc) async {
        bloc.add(const ProposalsRequested());
        await bloc.stream.firstWhere((s) => s is ProposalsLoaded);
        bloc.add(const ProposalAdded(_newSong));
      },
      setUp: () {
        final fresh = _snapshot([_proposal('p-old')]);
        when(
          () => repository.loadRoom(any()),
        ).thenAnswer((_) async => fresh);
        when(
          () => repository.propose(
            roomId: any(named: 'roomId'),
            song: any(named: 'song'),
            proposedBy: any(named: 'proposedBy'),
            idempotencyKey: any(named: 'idempotencyKey'),
          ),
        ).thenAnswer(
          (_) async => Proposal(
            id: const ProposalId('p-new'),
            roomId: _roomId,
            song: _newSong,
            proposedBy: _user,
            proposedAt: _now,
            status: const Proposed(),
          ),
        );
      },
      skip: 2,
      expect: () => [
        isA<ProposalsLoaded>()
            .having((s) => s.lastAdded?.song, 'lastAdded', _newSong)
            .having((s) => s.outbox, 'outbox', isEmpty),
      ],
      verify: (_) {
        final key =
            verify(
                  () => repository.propose(
                    roomId: any(named: 'roomId'),
                    song: any(named: 'song'),
                    proposedBy: any(named: 'proposedBy'),
                    idempotencyKey: captureAny(named: 'idempotencyKey'),
                  ),
                ).captured.single
                as String;
        expect(key, isNotEmpty);
      },
    );

    blocTest<ProposalListBloc, ProposalListState>(
      'online poziv padne u letu: ista operacija (isti kljuc, isti payload) u redu',
      build: () => build(FakeOfflineStore()),
      act: (bloc) async {
        bloc.add(const ProposalsRequested());
        await bloc.stream.firstWhere((s) => s is ProposalsLoaded);
        bloc.add(const ProposalAdded(_newSong));
      },
      setUp: () {
        final fresh = _snapshot([_proposal('p-old')]);
        when(
          () => repository.loadRoom(any()),
        ).thenAnswer((_) async => fresh);
        when(
          () => repository.propose(
            roomId: any(named: 'roomId'),
            song: any(named: 'song'),
            proposedBy: any(named: 'proposedBy'),
            idempotencyKey: any(named: 'idempotencyKey'),
          ),
        ).thenThrow(Exception('mreza pala u letu'));
      },
      skip: 2,
      expect: () => [
        isA<ProposalsLoaded>()
            .having((s) => s.lastAdded, 'lastAdded', isNull)
            .having(
              (s) => s.sync.failure,
              'sync.failure',
              RefreshFailure.noConnection,
            )
            .having(
              (s) => s.outbox,
              'outbox',
              [
                isA<PendingOperation>()
                    .having((o) => o.kind, 'kind', OutboxKind.proposeSong)
                    .having(
                      (o) => o.payloadJson,
                      'payloadJson',
                      proposeSongPayload(_newSong),
                    ),
              ],
            ),
      ],
      verify: (bloc) {
        final key =
            verify(
                  () => repository.propose(
                    roomId: any(named: 'roomId'),
                    song: any(named: 'song'),
                    proposedBy: any(named: 'proposedBy'),
                    idempotencyKey: captureAny(named: 'idempotencyKey'),
                  ),
                ).captured.single
                as String;
        final state = bloc.state as ProposalsLoaded;
        expect(state.outbox.single.idempotencyKey, key);
      },
    );

    test('bez baze (stari nacin): tehnicki kvar ostaje greska ekrana', () async {
      final bloc = ProposalListBloc(
        repository: repository,
        roomId: _roomId,
        currentUser: _user,
        clock: () => _now,
      );
      addTearDown(bloc.close);
      final fresh = _snapshot([_proposal('p-old')]);
      when(() => repository.loadRoom(any())).thenAnswer((_) async => fresh);
      when(
        () => repository.propose(
          roomId: any(named: 'roomId'),
          song: any(named: 'song'),
          proposedBy: any(named: 'proposedBy'),
          idempotencyKey: any(named: 'idempotencyKey'),
        ),
      ).thenThrow(Exception('mreza'));

      bloc.add(const ProposalsRequested());
      await bloc.stream.firstWhere((s) => s is ProposalsLoaded);
      bloc.add(const ProposalAdded(_newSong));
      final error = await bloc.stream.firstWhere((s) => s is ProposalsError);
      expect(error, isA<ProposalsError>());
    });

    blocTest<ProposalListBloc, ProposalListState>(
      'glasanje bez mreze zadrzava kesirani snimak uz noConnection umesto ProposalsError',
      build: () => build(
        FakeOfflineStore(
          snapshots: {
            _roomId: CachedRoomSnapshot(
              snapshot: _snapshot([
                _proposal('p-vote').withStatus(const InVoting()),
              ]),
              refreshedAt: _cachedAt,
            ),
          },
        ),
      ),
      setUp: () {
        stubLoadThrows();
        when(
          () => repository.vote(
            roundId: any(named: 'roundId'),
            proposalId: any(named: 'proposalId'),
            voterId: any(named: 'voterId'),
          ),
        ).thenThrow(Exception('mreza'));
      },
      act: (bloc) => bloc
        ..add(const ProposalsRequested())
        ..add(const VoteCast(ProposalId('p-vote'))),
      expect: () => [
        isA<ProposalsLoaded>(),
        isA<ProposalsLoaded>().having(
          (s) => s.sync.failure,
          'sync.failure',
          RefreshFailure.noConnection,
        ),
        isA<ProposalsLoaded>().having((s) => s.voteUnsent, 'voteUnsent', true),
      ],
      verify: (bloc) {
        expect(bloc.state, isA<ProposalsLoaded>());
        expect((bloc.state as ProposalsLoaded).outbox, isEmpty);
      },
    );
  });
}
