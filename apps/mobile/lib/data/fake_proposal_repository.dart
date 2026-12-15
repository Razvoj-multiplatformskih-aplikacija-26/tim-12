// Lazna implementacija porta: podaci u memoriji, sa kasnjenjem i okidacima
// greske sledeceg zahteva (tehnicke i serverskog odbijanja).
//
// Zivi u aplikaciji, a ne u `blocs`: drugi klijent (backoffice) daje svoju
// implementaciju bez dodira zajednickog paketa, a u KT2 je zamenjuje klijent
// servera — Bloc i ekran se ne menjaju. Pravila NISU ovde (ugovor porta):
// sta stigne, to se upise; Bloc ih proverava domenom pre poziva.
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_contract/radioroom_contract.dart';
import 'package:radioroom_domain/radioroom_domain.dart';

import 'demo_room.dart';

final class FakeProposalRepository implements ProposalRepository {
  FakeProposalRepository({
    DateTime Function()? clock,
    this.delay = const Duration(milliseconds: 800),
  }) : _clock = clock ?? DateTime.now {
    for (final seed in [demoRoom(_clock()), emptyRoom(_clock())]) {
      _rooms[seed.room.id] = _RoomData(seed);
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
    code: ErrorCodes.tooManyActiveProposals,
    data: {'activeCount': 3, 'limit': 3},
  );

  /// Sobe po ID-ju; svaka sa svojim predlozima i glasovima.
  final Map<RoomId, _RoomData> _rooms = {};
  var _nextProposal = 13;
  var _nextVote = 4;

  @override
  Future<RoomSnapshot> loadRoom(RoomId roomId) async {
    await _request();
    final data = _room(roomId);
    // Kopije, ne unutrasnje liste: kasniji upis ne sme da promeni snimak
    // koji vec drzi stanje Bloc-a.
    return RoomSnapshot(
      room: data.room,
      round: data.round,
      proposals: List.unmodifiable(data.proposals),
      votes: List.unmodifiable(data.votes),
    );
  }

  @override
  Future<Proposal> propose({
    required RoomId roomId,
    required Song song,
    required UserId proposedBy,
    String? idempotencyKey,
  }) async {
    await _request();
    final proposal = Proposal(
      id: ProposalId('p${_nextProposal++}'),
      roomId: roomId,
      song: song,
      proposedBy: proposedBy,
      proposedAt: _clock(),
      status: const Proposed(),
    );
    _room(roomId).proposals.add(proposal);
    return proposal;
  }

  @override
  Future<Vote> vote({
    required RoundId roundId,
    required ProposalId proposalId,
    required UserId voterId,
  }) async {
    await _request();
    final data = _rooms.values.where((r) => r.round.id == roundId).firstOrNull;
    if (data == null) throw Exception('Nepoznata runda: $roundId');
    final vote = Vote(
      id: VoteId('v${_nextVote++}'),
      roundId: roundId,
      proposalId: proposalId,
      voterId: voterId,
      castAt: _clock(),
    );
    data.votes.add(vote);
    return vote;
  }

  _RoomData _room(RoomId roomId) =>
      _rooms[roomId] ?? (throw Exception('Nepoznata soba: $roomId'));

  @override
  Future<List<Room>> loadRooms() async {
    await _request();
    return List.unmodifiable(_rooms.values.map((d) => d.room));
  }

  @override
  Future<Proposal> removeProposal({
    required RoomId roomId,
    required ProposalId proposalId,
    String? idempotencyKey,
  }) async {
    await _request();
    return _setStatus(roomId, proposalId, const Removed());
  }

  @override
  Future<Proposal> markPlayed({
    required RoomId roomId,
    required ProposalId proposalId,
    String? idempotencyKey,
  }) async {
    await _request();
    return _setStatus(roomId, proposalId, Played(_clock()));
  }

  Proposal _setStatus(
    RoomId roomId,
    ProposalId proposalId,
    ProposalStatus status,
  ) {
    final data = _room(roomId);
    final index = data.proposals.indexWhere((p) => p.id == proposalId);
    if (index < 0) throw Exception('Nepoznat predlog: $proposalId');
    return data.proposals[index] = data.proposals[index].withStatus(status);
  }

  /// Kao uklanjanje: povucen predlog prelazi u `Removed`. Pravilo (svoj
  /// predlog, ceka ishod) je vec proverio Bloc.
  @override
  Future<Proposal> withdrawProposal({
    required RoomId roomId,
    required ProposalId proposalId,
    String? idempotencyKey,
  }) => removeProposal(roomId: roomId, proposalId: proposalId);

  @override
  Future<Room> closeRoom({required RoomId roomId}) async {
    await _request();
    final data = _room(roomId);
    data.room = data.room.withStatus(const RoomClosed());
    return data.room;
  }

  @override
  Future<Room> createRoom({
    required String name,
    required UserId hostId,
  }) async {
    await _request();
    final id = RoomId('r${_rooms.length + 1}');
    final now = _clock();
    final room = Room(id: id, name: name, hostId: hostId);
    _rooms[id] = _RoomData(
      RoomSnapshot(
        room: room,
        round: Round(
          id: RoundId('rd-${id.value}'),
          roomId: id,
          startsAt: now.subtract(const Duration(minutes: 1)),
          endsAt: now.add(const Duration(minutes: 9)),
        ),
        proposals: const [],
        votes: const [],
      ),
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

/// Promenljivi podaci jedne sobe (samo unutar laznog repozitorijuma).
final class _RoomData {
  _RoomData(RoomSnapshot seed)
    : room = seed.room,
      round = seed.round,
      proposals = [...seed.proposals],
      votes = [...seed.votes];

  Room room;
  final Round round;
  final List<Proposal> proposals;
  final List<Vote> votes;
}
