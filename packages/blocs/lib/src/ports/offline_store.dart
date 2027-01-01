// Port lokalnog skladista za rad bez mreze (KT3, stavka 1 i 2).
//
// Izvor podataka za ekrane koji rade bez mreze je lokalna baza, a ne HTTP
// odgovor: ekran sobe i detalj predloga crta iz ovog porta kroz tok
// (`watch...`), baza se puni odgovorima servera. Implementacija (drift /
// SQLite) zivi u aplikaciji — zajednicki paketi ostaju cisti Dart.
//
// Sadrzi i trajni red (outbox) operacija upisa napravljenih bez mreze:
// operacija se upisuje u red pre slanja, svaka dobija kljuc idempotencije
// pri upisu, a red je ponovo salje dok ne uspe (pravilo ponavljanja zivi
// uz sloj slanja, KT3 celina 3). Red je vezan za korisnika koji je
// operaciju napravio (`userId`) i nikad se ne salje u ime drugog korisnika;
// `clearSessionData` zato red namerno ne dira — neposlane operacije se ne
// brisu tiho ni odjavom ni istekom prijave (stavka 4).
import 'package:equatable/equatable.dart';
import 'package:radioroom_domain/radioroom_domain.dart';

import 'room_snapshot.dart';

/// Vrsta operacije upisa koja moze da ceka u redu bez mreze.
///
/// U KT3 su to predlaganje pesme i izmene stanja predloga (povlacenje
/// svog, uklanjanje, oznacavanje kao pustene) — operacije koje smeju da
/// kasne. Izmene mogu da se sukobe sa tudjim; pravilo je u domenu
/// (`conflict.dart`). Glasanje namerno nije u redu: rok runde
/// odredjuje server i kasni glas se odbacuje, pa glasanje bez mreze nema
/// smisla nuditi.
enum OutboxKind {
  /// `POST /rooms/:id/proposals` — telo je `CreateProposalRequest`.
  proposeSong,

  /// `POST /rooms/:id/proposals/:pid/withdraw` — telo je `{"proposalId": ...}`.
  withdrawProposal,

  /// `POST /rooms/:id/proposals/:pid/remove` (moderator) — isto telo.
  removeProposal,

  /// `POST /rooms/:id/proposals/:pid/played` (host sobe) — isto telo.
  markPlayed,
}

/// Da li operaciju red jos salje ili ju je server odbio.
///
/// Odbijena operacija ostaje u redu sa razlogom (`rejectionCode`) dok je
/// korisnik ne potvrdi (`acknowledgeRejected`) — saznaje za odbijanje i
/// kad nije na ekranu te operacije ili je aplikacija bila ugasena
/// (stavka 3). Posle potvrde red je brise i ne salje ponovo.
enum OutboxStatus {
  /// Ceka slanje (ili ponovno slanje posle neuspeha).
  pending,

  /// Server je odbio; razlog je zapisan na operaciji.
  rejected,
}

/// Jedna operacija upisa u redu — sve sto je potrebno da se posalje tacno
/// jednom, i posle gasenja aplikacije.
final class PendingOperation extends Equatable {
  const PendingOperation({
    required this.idempotencyKey,
    required this.userId,
    required this.roomId,
    required this.kind,
    required this.payloadJson,
    required this.createdAt,
    this.status = OutboxStatus.pending,
    this.attempts = 0,
    this.lastAttemptAt,
    this.rejectionCode,
    this.rejectionDataJson,
  });

  /// Kljuc idempotencije (UUID), dodeljen pri upisu u red pre prvog
  /// pokusaja; svaki pokusaj slanja ga nosi (zaglavlje `Idempotency-Key`).
  final String idempotencyKey;

  /// Ko je operaciju napravio — red se nikad ne salje u ime drugog.
  final UserId userId;
  final RoomId roomId;
  final OutboxKind kind;

  /// Serijalizovano telo zahteva (JSON), tacno kako se salje serveru.
  /// Cuva se doslovno da ponovno slanje bude isti zahtev, ne regradjeni.
  final String payloadJson;

  /// Kada je operacija napravljena na uredjaju. Vreme slanja (dolaska na
  /// server) odredjuje server po svom satu — vidi KT3 README.
  final DateTime createdAt;

  final OutboxStatus status;

  /// Koliko puta je red pokusao slanje; broji pravilo ponavljanja.
  final int attempts;
  final DateTime? lastAttemptAt;

  /// Kod i podaci odbijanja od servera (`{code, data}` iz ugovora), kad je
  /// [status] `rejected`. Tekst poruke pravi aplikacija iz koda.
  final String? rejectionCode;
  final String? rejectionDataJson;

  /// Nova verzija sa izmenama (red je uvek menja kroz kopije, kao modeli).
  PendingOperation copyWith({
    OutboxStatus? status,
    int? attempts,
    DateTime? lastAttemptAt,
    String? rejectionCode,
    String? rejectionDataJson,
  }) => PendingOperation(
    idempotencyKey: idempotencyKey,
    userId: userId,
    roomId: roomId,
    kind: kind,
    payloadJson: payloadJson,
    createdAt: createdAt,
    status: status ?? this.status,
    attempts: attempts ?? this.attempts,
    lastAttemptAt: lastAttemptAt ?? this.lastAttemptAt,
    rejectionCode: rejectionCode ?? this.rejectionCode,
    rejectionDataJson: rejectionDataJson ?? this.rejectionDataJson,
  );

  @override
  List<Object?> get props => [
    idempotencyKey,
    userId,
    roomId,
    kind,
    payloadJson,
    createdAt,
    status,
    attempts,
    lastAttemptAt,
    rejectionCode,
    rejectionDataJson,
  ];
}

/// Snimak sobe procitan iz lokalne baze, sa vremenom kad je serverov
/// odgovor stigao — ekran njega pokazuje kao "poslednje osvezavanje".
final class CachedRoomSnapshot extends Equatable {
  const CachedRoomSnapshot({required this.snapshot, required this.refreshedAt});

  final RoomSnapshot snapshot;
  final DateTime refreshedAt;

  @override
  List<Object?> get props => [snapshot, refreshedAt];
}

/// Lista soba iz lokalne baze, sa vremenom kad je stigla sa servera.
final class CachedRoomList extends Equatable {
  const CachedRoomList({required this.rooms, required this.refreshedAt});

  final List<Room> rooms;
  final DateTime refreshedAt;

  @override
  List<Object?> get props => [rooms, refreshedAt];
}

/// Lokalno skladiste izabranog klijenta: kes poslednjih odgovora servera
/// i trajni red operacija bez mreze. Jedine metode su upis/citanje —
/// pravila (koja operacija sme u red, kada se ponavlja) zive u blocs
/// sloju koji red salje i u domenu, ne u skladistu.
abstract interface class OfflineStore {
  /// Lista soba iz kesa; emituje novu listu pri svakom upisu.
  Stream<List<Room>> watchRooms();

  /// Zamenjuje kes liste jednom listom sa servera (server je izvor
  /// istine — soba koje vise nema na serveru nestaje i odavde).
  /// Pamti i trenutak osvezavanja.
  Future<void> saveRooms(List<Room> rooms, DateTime refreshedAt);

  /// Jednokratno citanje liste sa vremenom osvezavanja, ili `null` kad
  /// lista nije u kesu.
  Future<CachedRoomList?> readRooms();

  /// Snimak jedne sobe iz kesa ili `null` kad nije sveza; tok za ekran.
  Stream<RoomSnapshot?> watchRoom(RoomId roomId);

  /// Jednokratno citanje snimka sa vremenom osvezavanja (poredbeno sa
  /// `watchRoom`, koji nosi samo snimak).
  Future<CachedRoomSnapshot?> readRoom(RoomId roomId);

  /// Upisuje snimak sobe kao atomsku celinu (soba + runda + predlozi +
  /// glasovi) i pamti trenutak osvezavanja.
  Future<void> saveRoomSnapshot(RoomSnapshot snapshot, DateTime refreshedAt);

  /// Red korisnika kroz tok: ekran odmah vidi i pending i rejected.
  Stream<List<PendingOperation>> watchOutboxForUser(UserId userId);

  /// Jednokratno citanje reda korisnika, po vremenu nastanka.
  Future<List<PendingOperation>> outboxForUser(UserId userId);

  /// Upisuje operaciju u red pre prvog pokusaja slanja. Kljuc mora biti
  /// jedinstven — ponovni upis istog kljuca je greska pozivaoca.
  Future<void> enqueue(PendingOperation operation);

  /// Belezi pokusaj slanja: broj pokusaja +1 i vreme pokusaja.
  Future<void> recordAttempt(String idempotencyKey, DateTime at);

  /// Operacija je primljena na serveru — izlazi iz reda zauvek.
  Future<void> markSent(String idempotencyKey);

  /// Server je odbio operaciju: ostaje u redu sa razlogom, red je vise
  /// ne salje, a korisnik je potvrduje (`acknowledgeRejected`).
  Future<void> markRejected({
    required String idempotencyKey,
    required String code,
    required String dataJson,
  });

  /// Korisnik je video odbijanje — tek tada operacija izlazi iz reda.
  Future<void> acknowledgeRejected(String idempotencyKey);

  /// Odjava (i bez mreze): brise kesove podatke prijave sa uredjaja, ali
  /// red operacija NE dira — neposlane operacije ostaju za svog korisnika
  /// i ne salju se u ime onog ko se sledeci put prijavi.
  Future<void> clearSessionData();

  /// Brisanje naloga (KT4): kes kao na odjavi, ali i ceo red korisnika
  /// [userId], i odbijene operacije — vlasnika vise nema, pa nema ko da ih
  /// posalje. Tudji redovi na istom uredjaju ostaju.
  Future<void> clearUserData(UserId userId);
}
