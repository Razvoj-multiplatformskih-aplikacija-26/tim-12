// Kes kroz Bloc (KT3 celina 2): ekran dobija podatke iz lokalne baze,
// server ih upisuje u bazu, a bez mreze poslednji snimak ostaje uz razlog.
//
// Lazni store je u memoriji; sat je fiksiran da vremena osvezavanja budu
// predvidiva. Bez store-a ponasanje je staro (pokriveno ostalim testovima).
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

    void stubRoomsOk() =>
        when(() => repository.loadRooms()).thenAnswer((_) async => freshRooms);

    blocTest<RoomsBloc, RoomsState>(
      'kes postoji, mreza pada: lista ostaje, razlog je noConnection',
      build: () => buildRooms(FakeOfflineStore(rooms: cachedRooms)),
      act: (bloc) => bloc..add(const RoomsRequested()),
      setUp: () =>
          when(() => repository.loadRooms()).thenThrow(Exception('mreza')),
      expect: () => [
        RoomsLoaded(rooms: cachedRooms),
        RoomsLoaded(
          rooms: cachedRooms,
          sync: const SyncStatus(failure: RefreshFailure.noConnection),
        ),
      ],
    );

    blocTest<RoomsBloc, RoomsState>(
      'kes postoji: prvo kes, pa sveze sa servera',
      build: () => buildRooms(FakeOfflineStore(rooms: cachedRooms)),
      act: (bloc) => bloc..add(const RoomsRequested()),
      setUp: stubRoomsOk,
      expect: () => [
        RoomsLoaded(rooms: cachedRooms),
        RoomsLoaded(
          rooms: freshRooms,
          sync: SyncStatus(refreshedAt: _now),
        ),
      ],
    );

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
