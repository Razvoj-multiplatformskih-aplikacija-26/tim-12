// Kes kroz Bloc (KT3 celina 2): ekran dobija podatke iz lokalne baze,
// server ih upisuje u bazu, a bez mreze poslednji snimak ostaje uz razlog.
//
// Lazni store je u memoriji; sat je fiksiran da vremena osvezavanja budu
// predvidiva. Bez store-a ponasanje je staro (pokriveno ostalim testovima).
import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_contract/radioroom_contract.dart';
import 'package:radioroom_domain/radioroom_domain.dart';
import 'package:test/test.dart';

import 'fake_offline_store.dart';

class _MockRepository extends Mock implements ProposalRepository {}

const _roomId = RoomId('r1');
const _user = UserId('u1');
const _room = Room(id: _roomId, name: 'Zurka', hostId: UserId('h1'));
const _song = Song(title: 'Fuego', artist: 'Elena');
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
      song: _song,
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

ProposalsLoaded _loaded(RoomSnapshot s, SyncStatus sync) => ProposalsLoaded(
      snapshot: s,
      tally: voteTally(
        round: s.round,
        proposals: s.proposals,
        votes: s.votes,
      ),
      sync: sync,
    );

void main() {
  late _MockRepository repository;

  setUpAll(() => registerFallbackValue(_roomId));

  setUp(() => repository = _MockRepository());

  final cachedSnap = _snapshot([_proposal('p-old')]);
  final freshSnap = _snapshot([_proposal('p-old'), _proposal('p-new')]);

  ProposalListBloc build(FakeOfflineStore store) => ProposalListBloc(
        repository: repository,
        roomId: _roomId,
        currentUser: _user,
        clock: () => _now,
        offlineStore: store,
      );

  FakeOfflineStore storeWithCache() => FakeOfflineStore(
        snapshots: {
          _roomId: CachedRoomSnapshot(snapshot: cachedSnap, refreshedAt: _cachedAt),
        },
      );

  void stubLoadOk() => when(() => repository.loadRoom(any()))
      .thenAnswer((_) async => freshSnap);
  void stubLoadThrows(Object e) =>
      when(() => repository.loadRoom(any())).thenThrow(e);

  group('ProposalListBloc + kes', () {
    blocTest<ProposalListBloc, ProposalListState>(
      'kes postoji: prvo kes bez Loading-a, pa sveze sa servera',
      build: () => build(storeWithCache()),
      act: (bloc) => bloc..add(const ProposalsRequested()),
      setUp: stubLoadOk,
      expect: () => [
        _loaded(cachedSnap, SyncStatus(refreshedAt: _cachedAt)),
        _loaded(freshSnap, SyncStatus(refreshedAt: _now)),
      ],
    );

    blocTest<ProposalListBloc, ProposalListState>(
      'kes postoji, mreza pada: podaci ostaju, razlog je noConnection',
      build: () => build(storeWithCache()),
      act: (bloc) => bloc..add(const ProposalsRequested()),
      setUp: () => stubLoadThrows(Exception('mreza')),
      expect: () => [
        _loaded(cachedSnap, SyncStatus(refreshedAt: _cachedAt)),
        _loaded(
          cachedSnap,
          SyncStatus(
            refreshedAt: _cachedAt,
            failure: RefreshFailure.noConnection,
          ),
        ),
      ],
    );

    blocTest<ProposalListBloc, ProposalListState>(
      'kes postoji, server odbija: podaci ostaju, razlog nosi odbijanje',
      build: () => build(storeWithCache()),
      act: (bloc) => bloc..add(const ProposalsRequested()),
      setUp: () => stubLoadThrows(
        const ServerRejected(ApiError(code: 'session_expired')),
      ),
      expect: () => [
        _loaded(cachedSnap, SyncStatus(refreshedAt: _cachedAt)),
        _loaded(
          cachedSnap,
          SyncStatus(
            refreshedAt: _cachedAt,
            failure: RefreshFailure.serverRejected,
            rejection: const ApiError(code: 'session_expired'),
          ),
        ),
      ],
    );

    blocTest<ProposalListBloc, ProposalListState>(
      'bez kesa i bez mreze: staro ponasanje Loading -> greska',
      build: () => build(FakeOfflineStore()),
      act: (bloc) => bloc..add(const ProposalsRequested()),
      setUp: () => stubLoadThrows(Exception('mreza')),
      expect: () => [const ProposalsLoading(), const ProposalsError()],
    );

    blocTest<ProposalListBloc, ProposalListState>(
      'bez kesa i server odbija: Loading -> greska sa razlogom',
      build: () => build(FakeOfflineStore()),
      act: (bloc) => bloc..add(const ProposalsRequested()),
      setUp: () => stubLoadThrows(
        const ServerRejected(ApiError(code: 'session_expired')),
      ),
      expect: () => [
        const ProposalsLoading(),
        const ProposalsError(
          reason: ApiError(code: 'session_expired'),
        ),
      ],
    );

    test('odgovor servera je upisan u kes preko store-a', () async {
      final store = storeWithCache();
      stubLoadOk();
      final bloc = build(store);
      addTearDown(bloc.close);
      bloc.add(const ProposalsRequested());
      await bloc.stream.firstWhere(
        (s) => s is ProposalsLoaded && s.snapshot == freshSnap,
      );
      final cached = await store.readRoom(_roomId);
      expect(cached?.snapshot, freshSnap);
      expect(cached?.refreshedAt, _now);
    });
  });

  group('tiho osvezavanje otvorene sobe', () {
    final live = SyncStatus(refreshedAt: _now);
    final offline = SyncStatus(
      refreshedAt: _now,
      failure: RefreshFailure.noConnection,
    );

    /// Soba ucitana sa servera; vraca stanja koja stignu posle toga.
    Future<(ProposalListBloc, List<ProposalListState>)> opened() async {
      stubLoadOk();
      final bloc = build(storeWithCache());
      addTearDown(bloc.close);
      bloc.add(const ProposalsRequested());
      await bloc.stream.firstWhere((s) => s == _loaded(freshSnap, live));
      await pumpEventQueue();
      final states = <ProposalListState>[];
      bloc.stream.listen(states.add);
      return (bloc, states);
    }

    test('veza padne pa se vrati: menja se samo indikator, bez Loading-a', () async {
      final (bloc, states) = await opened();

      stubLoadThrows(Exception('mreza'));
      bloc.add(const ProposalsRefreshRequested());
      await pumpEventQueue();
      // Drugi neuspeh zaredom ne sme da zatreperi kroz "povezano".
      bloc.add(const ProposalsRefreshRequested());
      await pumpEventQueue();
      expect(states, [_loaded(freshSnap, offline)]);

      stubLoadOk();
      bloc.add(const ProposalsRefreshRequested());
      await pumpEventQueue();
      expect(states.last, _loaded(freshSnap, live));
      expect(states, hasLength(2));
    });

    test('izmena sa drugog uredjaja stize na ekran i u kes', () async {
      final store = storeWithCache();
      stubLoadOk();
      final bloc = build(store);
      addTearDown(bloc.close);
      bloc.add(const ProposalsRequested());
      await bloc.stream.firstWhere((s) => s == _loaded(freshSnap, live));

      final changed = _snapshot([_proposal('p-drugi')]);
      when(() => repository.loadRoom(any())).thenAnswer((_) async => changed);
      bloc.add(const ProposalsRefreshRequested());
      await pumpEventQueue();

      expect(bloc.state, _loaded(changed, live));
      expect((await store.readRoom(_roomId))?.snapshot, changed);
    });

    test('spor odgovor ne zadrzava glas i ne gazi ga', () async {
      final (bloc, _) = await opened();
      final slow = Completer<RoomSnapshot>();
      when(() => repository.loadRoom(any())).thenAnswer((_) => slow.future);
      final vote = Vote(
        id: const VoteId('v1'),
        roundId: _round.id,
        proposalId: const ProposalId('p-new'),
        voterId: _user,
        castAt: _now,
      );
      when(
        () => repository.vote(
          roundId: _round.id,
          proposalId: const ProposalId('p-new'),
          voterId: _user,
        ),
      ).thenAnswer((_) async => vote);

      bloc
        ..add(const ProposalsRefreshRequested())
        ..add(const VoteCast(ProposalId('p-new')));
      await pumpEventQueue();
      // Glas je prosao iako osvezavanje jos ceka odgovor.
      expect((bloc.state as ProposalsLoaded).snapshot.votes, [vote]);

      // Odgovor je krenuo pre glasa, pa ga ne sme obrisati.
      slow.complete(freshSnap);
      await pumpEventQueue();
      expect((bloc.state as ProposalsLoaded).snapshot.votes, [vote]);
    });

    test('soba napustena pre odgovora: nista se ne upisuje u kes', () async {
      final store = storeWithCache();
      stubLoadOk();
      final bloc = build(store);
      bloc.add(const ProposalsRequested());
      await bloc.stream.firstWhere((s) => s == _loaded(freshSnap, live));
      final slow = Completer<RoomSnapshot>();
      when(() => repository.loadRoom(any())).thenAnswer((_) => slow.future);
      bloc.add(const ProposalsRefreshRequested());
      await pumpEventQueue();

      await bloc.close();
      await store.clearSessionData();
      slow.complete(freshSnap);
      await pumpEventQueue();

      expect(await store.readRoom(_roomId), isNull);
    });
  });

  group('RoomsBloc + kes', () {
    final cachedRooms = [_room];
    final freshRooms = [
      _room,
      const Room(id: RoomId('r2'), name: 'Nova', hostId: UserId('h1')),
    ];

    RoomsBloc buildRooms(FakeOfflineStore store) => RoomsBloc(
          repository: repository,
          hostId: const UserId('h1'),
          clock: () => _now,
          offlineStore: store,
        );

    final cachedSync = SyncStatus(
      refreshedAt: FakeOfflineStore.defaultRoomsRefreshedAt,
    );
    final offlineRooms = SyncStatus(
      refreshedAt: FakeOfflineStore.defaultRoomsRefreshedAt,
      failure: RefreshFailure.noConnection,
    );

    void stubRoomsOk() =>
        when(() => repository.loadRooms()).thenAnswer((_) async => freshRooms);

    blocTest<RoomsBloc, RoomsState>(
      'kes postoji, mreza pada: lista ostaje, razlog je noConnection',
      build: () => buildRooms(FakeOfflineStore(rooms: cachedRooms)),
      act: (bloc) => bloc..add(const RoomsRequested()),
      setUp: () =>
          when(() => repository.loadRooms()).thenThrow(Exception('mreza')),
      expect: () => [
        RoomsLoaded(rooms: cachedRooms, sync: cachedSync),
        RoomsLoaded(
          rooms: cachedRooms,
          sync: offlineRooms,
        ),
      ],
    );

    blocTest<RoomsBloc, RoomsState>(
      'kes postoji: prvo kes, pa sveze sa servera',
      build: () => buildRooms(FakeOfflineStore(rooms: cachedRooms)),
      act: (bloc) => bloc..add(const RoomsRequested()),
      setUp: stubRoomsOk,
      expect: () => [
        RoomsLoaded(rooms: cachedRooms, sync: cachedSync),
        RoomsLoaded(
          rooms: freshRooms,
          sync: SyncStatus(refreshedAt: _now),
        ),
      ],
    );

    test('tiho osvezavanje: prekid i nova soba drugog hosta', () async {
      final bloc = buildRooms(FakeOfflineStore(rooms: cachedRooms));
      addTearDown(bloc.close);
      when(() => repository.loadRooms()).thenAnswer((_) async => cachedRooms);
      bloc.add(const RoomsRequested());
      await pumpEventQueue();
      final states = <RoomsState>[];
      bloc.stream.listen(states.add);

      when(() => repository.loadRooms()).thenThrow(Exception('mreza'));
      bloc.add(const RoomsRefreshRequested());
      await pumpEventQueue();
      stubRoomsOk();
      bloc.add(const RoomsRefreshRequested());
      await pumpEventQueue();

      expect(states, [
        RoomsLoaded(
          rooms: cachedRooms,
          sync: SyncStatus(
            refreshedAt: _now,
            failure: RefreshFailure.noConnection,
          ),
        ),
        // Bez `lastCreated`: sobu nije napravio ovaj korisnik.
        RoomsLoaded(rooms: freshRooms, sync: SyncStatus(refreshedAt: _now)),
      ]);
    });

    test('odjava dok zahtev traje: odgovor se ne upisuje u kes', () async {
      final store = FakeOfflineStore(rooms: cachedRooms);
      final slow = Completer<List<Room>>();
      when(() => repository.loadRooms()).thenAnswer((_) => slow.future);
      final bloc = buildRooms(store)..add(const RoomsRequested());
      await pumpEventQueue();

      final closed = bloc.close();
      await store.clearSessionData();
      slow.complete(freshRooms);
      await closed;
      await pumpEventQueue();

      expect(await store.readRooms(), isNull);
    });

    blocTest<RoomsBloc, RoomsState>(
      'bez kesa i bez mreze: staro ponasanje Loading -> greska',
      build: () => buildRooms(FakeOfflineStore()),
      act: (bloc) => bloc..add(const RoomsRequested()),
      setUp: () =>
          when(() => repository.loadRooms()).thenThrow(Exception('mreza')),
      expect: () => [const RoomsLoading(), const RoomsError()],
    );
  });
}
