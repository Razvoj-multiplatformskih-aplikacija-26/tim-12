// Citanje soba iz baze, kao domenskih objekata.
//
// Redovi baze se ovde prevode u domen (`Room`, `Round`, `Proposal`, `Vote`),
// pa pravila iz domenskog paketa rade nad istim tipovima kao na klijentu.
// Stanja su u bazi tekstualni kodovi (CHECK dozvoljava samo poznate); ovde
// postaju sealed stanja domena.
import 'package:postgres/postgres.dart';
import 'package:radioroom_domain/radioroom_domain.dart';
import 'package:radioroom_mapping/radioroom_mapping.dart';

/// Sve sto klijent treba o jednoj sobi: soba, tekuca runda, svi predlozi
/// (i pusteni — istorija za pravilo „nije pustena u poslednjih sat“) i
/// glasovi tekuce runde. Serverski zapis, ne `RoomSnapshot` iz `blocs`:
/// server ne zavisi od paketa klijenata.
typedef RoomView = ({
  Room room,
  Round round,
  List<Proposal> proposals,
  List<Vote> votes,
});

const _roomColumns = 'id, name, host_id, status';
const _roundColumns = 'id, room_id, starts_at, ends_at';
const _proposalColumns =
    'id, room_id, title, artist, external_link, duration_ms, cover_url, '
    'album, proposed_by, proposed_at, status, played_at';
const _voteColumns = 'id, round_id, proposal_id, voter_id, cast_at';

/// Sve sobe, po nazivu.
Future<List<Room>> loadRooms(Session db) async {
  final rows = await db.execute(
    'SELECT $_roomColumns FROM rooms ORDER BY name, id',
  );
  return rows.map(roomFromRow).toList();
}

/// Soba sa tekucom rundom, predlozima i glasovima, ili `null` kad soba ne
/// postoji. Tekuca runda je poslednja po pocetku.
Future<RoomView?> loadRoomView(Session db, RoomId roomId) async {
  final id = {'id': roomId.value};
  final rooms = await db.execute(
    Sql.named('SELECT $_roomColumns FROM rooms WHERE id = @id'),
    parameters: id,
  );
  if (rooms.isEmpty) return null;

  final rounds = await db.execute(
    Sql.named(
      'SELECT $_roundColumns FROM rounds WHERE room_id = @id '
      'ORDER BY starts_at DESC, id DESC LIMIT 1',
    ),
    parameters: id,
  );
  // Invarijanta: soba uvek ima rundu (pocetni podaci je prave, a nova soba
  // i zatvaranje runde prave sledecu).
  if (rounds.isEmpty) throw StateError('Soba ${roomId.value} nema rundu');
  final round = roundFromRow(rounds.single);

  final proposals = await db.execute(
    Sql.named(
      'SELECT $_proposalColumns FROM proposals WHERE room_id = @id '
      'ORDER BY proposed_at, id',
    ),
    parameters: id,
  );
  final votes = await db.execute(
    Sql.named(
      'SELECT $_voteColumns FROM votes WHERE round_id = @round '
      'ORDER BY cast_at, id',
    ),
    parameters: {'round': round.id.value},
  );

  return (
    room: roomFromRow(rooms.single),
    round: round,
    proposals: proposals.map(proposalFromRow).toList(),
    votes: votes.map(voteFromRow).toList(),
  );
}

/// Pustene pesme sobe (za top listu), ili `null` kad soba ne postoji.
Future<List<Proposal>?> loadPlayedProposals(Session db, RoomId roomId) async {
  final id = {'id': roomId.value};
  final rooms = await db.execute(
    Sql.named('SELECT 1 FROM rooms WHERE id = @id'),
    parameters: id,
  );
  if (rooms.isEmpty) return null;
  final rows = await db.execute(
    Sql.named(
      'SELECT $_proposalColumns FROM proposals '
      "WHERE room_id = @id AND status = 'played'",
    ),
    parameters: id,
  );
  return rows.map(proposalFromRow).toList();
}

/// Red sa kolonama sobe u domenski `Room`.
Room roomFromRow(List<Object?> row) => Room(
  id: RoomId(row[0]! as String),
  name: row[1]! as String,
  hostId: UserId(row[2]! as String),
  status: _roomStatusFromRow(row[3]),
);

/// Red sa kolonama runde u domenski `Round`.
Round roundFromRow(List<Object?> row) => Round(
  id: RoundId(row[0]! as String),
  roomId: RoomId(row[1]! as String),
  startsAt: row[2]! as DateTime,
  endsAt: row[3]! as DateTime,
);

/// Red sa kolonama predloga u domenski `Proposal`; pesma se sklapa iz
/// kolona pesme, a `played_at` postaje podatak stanja `Played`.
Proposal proposalFromRow(List<Object?> row) => Proposal(
  id: ProposalId(row[0]! as String),
  roomId: RoomId(row[1]! as String),
  song: Song(
    title: row[2]! as String,
    artist: row[3]! as String,
    externalLink: row[4] as String?,
    durationMs: row[5] as int?,
    coverUrl: row[6] as String?,
    album: row[7] as String?,
  ),
  proposedBy: UserId(row[8]! as String),
  proposedAt: row[9]! as DateTime,
  status: _proposalStatusFromRow(row[10], row[11]),
);

/// Red sa kolonama glasa u domenski `Vote`.
Vote voteFromRow(List<Object?> row) => Vote(
  id: VoteId(row[0]! as String),
  roundId: RoundId(row[1]! as String),
  proposalId: ProposalId(row[2]! as String),
  voterId: UserId(row[3]! as String),
  castAt: row[4]! as DateTime,
);

// Stanja u bazi su isti tekstualni kodovi kao na mrezi; prevod tip <-> kod
// je u `packages/mapping` (`proposalStatusToCode`, `roomStatusFromCode`…).
// Nepoznat kod u redu je kvar baze, ne tiho podrazumevano stanje.

ProposalStatus _proposalStatusFromRow(Object? code, Object? playedAt) =>
    proposalStatusFromCode(code! as String, playedAt: playedAt as DateTime?) ??
    (throw FormatException('Nepoznato stanje predloga: $code'));

RoomStatus _roomStatusFromRow(Object? code) =>
    roomStatusFromCode(code) ??
    (throw FormatException('Nepoznato stanje sobe: $code'));

/// Zakljucava red sobe do kraja transakcije i vraca sobu, ili `null` kad ne
/// postoji. Svi upisi u jednu sobu (i zatvaranje runde) idu jedan za drugim,
/// pa izmedju provere pravila i upisa niko ne moze da se provuce. Zakljucava
/// se jedna soba — ostale sobe rade nesmetano.
Future<Room?> lockRoom(Session tx, RoomId roomId) async {
  final rows = await tx.execute(
    Sql.named('SELECT $_roomColumns FROM rooms WHERE id = @id FOR UPDATE'),
    parameters: {'id': roomId.value},
  );
  return rows.isEmpty ? null : roomFromRow(rows.single);
}

/// Upisuje predlog (sa ID-jem, vremenom i stanjem iz [proposal]).
Future<void> insertProposal(Session tx, Proposal proposal) async {
  final song = proposal.song;
  await tx.execute(
    Sql.named(
      'INSERT INTO proposals (id, room_id, title, artist, external_link, '
      'duration_ms, cover_url, album, proposed_by, proposed_at, status, '
      'played_at) VALUES (@id, @room, @title, @artist, @link, @duration, '
      '@cover, @album, @by, @at, @status, @played)',
    ),
    parameters: {
      'id': proposal.id.value,
      'room': proposal.roomId.value,
      'title': song.title,
      'artist': song.artist,
      'link': song.externalLink,
      'duration': song.durationMs,
      'cover': song.coverUrl,
      'album': song.album,
      'by': proposal.proposedBy.value,
      'at': proposal.proposedAt,
      'status': proposalStatusToCode(proposal.status),
      'played': switch (proposal.status) {
        Played(:final playedAt) => playedAt,
        _ => null,
      },
    },
  );
}

/// Menja stanje predloga; `Played` nosi i vreme pustanja (`played_at`).
Future<void> setProposalStatus(
  Session tx,
  ProposalId id,
  ProposalStatus status,
) async {
  await tx.execute(
    Sql.named(
      'UPDATE proposals SET status = @status, played_at = @played '
      'WHERE id = @id',
    ),
    parameters: {
      'id': id.value,
      'status': proposalStatusToCode(status),
      'played': switch (status) {
        Played(:final playedAt) => playedAt,
        _ => null,
      },
    },
  );
}

/// Upisuje rundu.
Future<void> insertRound(Session tx, Round round) async {
  await tx.execute(
    Sql.named(
      'INSERT INTO rounds (id, room_id, starts_at, ends_at) '
      'VALUES (@id, @room, @starts, @ends)',
    ),
    parameters: {
      'id': round.id.value,
      'room': round.roomId.value,
      'starts': round.startsAt,
      'ends': round.endsAt,
    },
  );
}

/// Upisuje glas. Baza je poslednja brana pravila „jedan glas po rundi“
/// (`votes_one_per_round`): kada je prekrseno, vraca `false` umesto da baci.
Future<bool> insertVote(Session tx, Vote vote) async {
  try {
    await tx.execute(
      Sql.named(
        'INSERT INTO votes (id, round_id, proposal_id, voter_id, cast_at) '
        'VALUES (@id, @round, @proposal, @voter, @at)',
      ),
      parameters: {
        'id': vote.id.value,
        'round': vote.roundId.value,
        'proposal': vote.proposalId.value,
        'voter': vote.voterId.value,
        'at': vote.castAt,
      },
    );
    return true;
  } on ServerException catch (e) {
    if (e.constraintName == 'votes_one_per_round') return false;
    rethrow;
  }
}

/// Upisuje sobu.
Future<void> insertRoom(Session tx, Room room) async {
  await tx.execute(
    Sql.named(
      'INSERT INTO rooms (id, name, host_id, status) '
      'VALUES (@id, @name, @host, @status)',
    ),
    parameters: {
      'id': room.id.value,
      'name': room.name,
      'host': room.hostId.value,
      'status': roomStatusToCode(room.status),
    },
  );
}

/// Menja stanje sobe.
Future<void> setRoomStatus(Session tx, RoomId id, RoomStatus status) async {
  await tx.execute(
    Sql.named('UPDATE rooms SET status = @status WHERE id = @id'),
    parameters: {'id': id.value, 'status': roomStatusToCode(status)},
  );
}

// --- idempotencija operacija upisa (KT3) ------------------------------------
//
// Kljuc dolazi iz zaglavlja `Idempotency-Key` i vezan je za korisnika iz
// prijave. Odgovor se cuva pod kljucem u ISTOJ transakciji kao efekat
// operacije: nema sacuvanog odgovora bez izvrsene operacije, a ponovljeni
// zahtev sa istim kljucem i istim hash-om samo vraca sacuvani odgovor.

/// Sacuvan odgovor idempotentne operacije: hash zahteva, HTTP status i JSON
/// telo doslovno kako je poslato.
typedef IdempotencyRecord = ({String requestHash, int status, String body});

/// Trazi sacuvan odgovor za kljuc korisnika koji nije stariji od [cutoff];
/// `null` kad kljuc jos nije iskoriscen ili je istekao. Kljuc je vezan za
/// korisnika: isti string drugog korisnika je druga operacija i ne vidi
/// tudji odgovor.
Future<IdempotencyRecord?> findIdempotency(
  Session db, {
  required UserId userId,
  required String key,
  required DateTime cutoff,
}) async {
  final rows = await db.execute(
    Sql.named(
      'SELECT request_hash, status, body FROM idempotency_keys '
      'WHERE user_id = @user AND key = @key AND created_at > @cutoff',
    ),
    parameters: {'user': userId.value, 'key': key, 'cutoff': cutoff},
  );
  if (rows.isEmpty) return null;
  final row = rows.single;
  return (
    requestHash: row[0]! as String,
    status: row[1]! as int,
    body: row[2]! as String,
  );
}

/// Upisuje odgovor pod kljucem korisnika (u transakciji operacije). Ako je
/// stari zapis pod istim kljucem istekao, zamenjuje ga novim.
Future<void> saveIdempotency(
  Session tx, {
  required UserId userId,
  required String key,
  required String requestHash,
  required int status,
  required String body,
  required DateTime at,
}) async {
  await tx.execute(
    Sql.named(
      'INSERT INTO idempotency_keys '
      '(user_id, key, request_hash, status, body, created_at) '
      'VALUES (@user, @key, @hash, @status, @body, @at) '
      'ON CONFLICT (user_id, key) DO UPDATE SET '
      'request_hash = EXCLUDED.request_hash, '
      'status = EXCLUDED.status, '
      'body = EXCLUDED.body, '
      'created_at = EXCLUDED.created_at',
    ),
    parameters: {
      'user': userId.value,
      'key': key,
      'hash': requestHash,
      'status': status,
      'body': body,
      'at': at,
    },
  );
}

/// Zakljucava kljuc do kraja transakcije (advisory lock): isti kljuc
/// istog korisnika izvrsava se jedan za drugim, cak i kad zahtevi gadjaju
/// razlicite sobe (soba se zakljucava tek posle ovoga, pa redosled
/// zakljucavanja ne pravi ciklus). Oslobadja se commit-om ili rollback-om.
Future<void> lockIdempotencyKey(
  Session tx, {
  required UserId userId,
  required String key,
}) async {
  await tx.execute(
    Sql.named('SELECT pg_advisory_xact_lock(hashtext(@lock)::bigint)'),
    parameters: {'lock': 'idem:${userId.value}:$key'},
  );
}
