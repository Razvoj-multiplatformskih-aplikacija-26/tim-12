// Lazna implementacija porta za backoffice: podaci u memoriji, sa
// kasnjenjem i okidacima greske sledeceg zahteva (tehnicke i serverskog
// odbijanja).
//
// Po istom ugovoru kao mobilni fake repo: pravila NISU ovde (sta stigne,
// to se upise); ModerationBloc ih proverava domenom pre poziva. Tri sobe
// iz demoa, svaka sa svojim predlozima i glasovima.
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_contract/radioroom_contract.dart';
import 'package:radioroom_domain/radioroom_domain.dart';

import 'demo.dart';

final class FakeModerationRepository implements ProposalRepository {
  FakeModerationRepository({
    DateTime Function()? clock,
    this.delay = const Duration(milliseconds: 500),
  }) : _clock = clock ?? DateTime.now {
    final now = _clock();
    for (final room in demoRooms) {
      final seed = demoRoomSnapshot(room, now);
      _rooms.add(seed.room);
      _snapshots[room.id] = seed;
    }
  }

  final DateTime Function() _clock;

  /// Vestacko kasnjenje svakog zahteva, da se stanje ucitavanja vidi.
  final Duration delay;

  /// Okidac: sledeci zahtev (bilo koji) baca izuzetak, pa se resetuje.
  /// Ekran ga pali stavkom menija "Simuliraj gresku".
  bool failNext = false;

  /// Okidac odbijanja: sledeci zahtev (bilo koji) baca [ServerRejected] sa
  /// [rejectionReason], pa se resetuje. Razlog odbijanja Bloc nosi u stanju
  /// i sam osvezava prikaz — demonstracija tipizovane greske bez servera.
  bool failNextRejected = false;

  /// Demo razlog odbijanja za [failNextRejected] (menja se po zelji).
  ApiError rejectionReason = const ApiError(
    code: ErrorCodes.sessionExpired,
  );

  final List<Room> _rooms = [];
  final Map<RoomId, RoomSnapshot> _snapshots = {};

  @override
  Future<List<Room>> loadRooms() async {
    await _request();
    return List.unmodifiable(_rooms);
  }

  @override
  Future<RoomSnapshot> loadRoom(RoomId roomId) async {
    await _request();
    final snapshot = _snapshots[roomId];
    if (snapshot == null) throw Exception('Nepoznata soba: $roomId');
    return RoomSnapshot(
      room: snapshot.room,
      round: snapshot.round,
      proposals: List.unmodifiable(snapshot.proposals),
      votes: List.unmodifiable(snapshot.votes),
    );
  }

  @override
  Future<Proposal> removeProposal({
    required RoomId roomId,
    required ProposalId proposalId,
    String? idempotencyKey,
  }) async {
    await _request();
    final snapshot = _snapshots[roomId];
    if (snapshot == null) throw Exception('Nepoznata soba: $roomId');
    final index = snapshot.proposals.indexWhere((p) => p.id == proposalId);
    if (index < 0) throw Exception('Nepoznat predlog: $proposalId');
    final removed =
        snapshot.proposals[index].withStatus(const Removed());
    _snapshots[roomId] = RoomSnapshot(
      room: snapshot.room,
      round: snapshot.round,
      proposals: [
        for (var i = 0; i < snapshot.proposals.length; i++)
          if (i == index) removed else snapshot.proposals[i],
      ],
      votes: snapshot.votes,
    );
    return removed;
  }

  /// Backoffice ne povlaci predloge (to je akcija slusaoca u mobilnoj);
  /// lazni izvor ipak ispunjava port istim prelazom kao uklanjanje.
  @override
  Future<Proposal> withdrawProposal({
    required RoomId roomId,
    required ProposalId proposalId,
    String? idempotencyKey,
  }) => removeProposal(roomId: roomId, proposalId: proposalId);

  @override
  Future<Proposal> markPlayed({
    required RoomId roomId,
    required ProposalId proposalId,
    String? idempotencyKey,
  }) =>
      throw UnimplementedError('Pesme pusta host u mobilnoj.');

  @override
  Future<Room> closeRoom({required RoomId roomId}) async {
    await _request();
    final index = _rooms.indexWhere((r) => r.id == roomId);
    if (index < 0) throw Exception('Nepoznata soba: $roomId');
    final closed = _rooms[index].withStatus(const RoomClosed());
    _rooms[index] = closed;
    final snapshot = _snapshots[roomId];
    if (snapshot != null) {
      _snapshots[roomId] = RoomSnapshot(
        room: closed,
        round: snapshot.round,
        proposals: snapshot.proposals,
        votes: snapshot.votes,
      );
    }
    return closed;
  }

  @override
  Future<Proposal> propose({
    required RoomId roomId,
    required Song song,
    required UserId proposedBy,
    String? idempotencyKey,
  }) =>
      throw UnimplementedError('Backoffice ne predlaze pesme.');

  @override
  Future<Vote> vote({
    required RoundId roundId,
    required ProposalId proposalId,
    required UserId voterId,
  }) =>
      throw UnimplementedError('Backoffice ne glasa.');

  @override
  Future<Room> createRoom({
    required String name,
    required UserId hostId,
  }) async {
    await _request();
    final id = RoomId('r${_rooms.length + 1}');
    final now = _clock();
    final room = Room(id: id, name: name, hostId: hostId);
    _rooms.add(room);
    _snapshots[id] = RoomSnapshot(
      room: room,
      round: Round(
        id: RoundId('rd-${id.value}'),
        roomId: id,
        startsAt: now.subtract(const Duration(minutes: 1)),
        endsAt: now.add(const Duration(minutes: 9)),
      ),
      proposals: const [],
      votes: const [],
    );
    return room;
  }

  /// Zajednicki pocetak svakog zahteva: kasnjenje, pa jednokratna greska
  /// (prvo odbijanje, pa tehnicka — obe se resetuju posle prvog hica).
  Future<void> _request() async {
    await Future<void>.delayed(delay);
    if (failNextRejected) {
      failNextRejected = false;
      throw ServerRejected(rejectionReason);
    }
    if (failNext) {
      failNext = false;
      throw Exception('Simulirana greska');
    }
  }
}
