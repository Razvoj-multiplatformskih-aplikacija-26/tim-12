// Port repozitorijuma predloga — granica izmedju Bloc-a i izvora podataka.
//
// Jedini put podataka do Bloc-a. Implementacija zivi u aplikaciji (KT1:
// lazna, u memoriji); u KT2 je zamenjuje klijent servera, a Bloc i ekran
// se ne menjaju — to je dokaz razdvajanja na odbrani.
//
// Greske implementacija prijavljuje bacanjem: `ServerRejected` kad server
// odbije zahtev (razlog `{code, data}` iz ugovora, bez teksta poruke) ili
// genericki `Exception` za tehnicki kvar (mreza, kvar). Bloc na odbijanje
// nosi razlog u stanje i sam osvezava podatke; na tehnicki kvar nudi samo
// "Pokusaj ponovo".
//
// Pravila NISU posao implementacije: Bloc ih proverava domenom pre poziva.
import 'package:radioroom_domain/radioroom_domain.dart';

import 'room_snapshot.dart';

abstract interface class ProposalRepository {
  /// Ucitava sobu sa tekucom rundom, predlozima i glasovima.
  Future<RoomSnapshot> loadRoom(RoomId roomId);

  /// Pravi novi predlog i vraca ga. ID i vreme predlaganja dodeljuje
  /// implementacija (u KT2 server ubrizgava pravo vreme).
  ///
  /// [idempotencyKey] (KT3): kljuc dodeljen pri upisu operacije u red;
  /// implementacija ga salje serveru da ponovljeni pokusaj ne pravi dupli
  /// predlog. Bez kljuca (online akcija bez reda) ponasanje je staro.
  Future<Proposal> propose({
    required RoomId roomId,
    required Song song,
    required UserId proposedBy,
    String? idempotencyKey,
  });

  /// Belezi glas i vraca ga. ID i trenutak glasa dodeljuje implementacija.
  Future<Vote> vote({
    required RoundId roundId,
    required ProposalId proposalId,
    required UserId voterId,
  });

  /// Lista svih soba (moderatorski pregled).
  Future<List<Room>> loadRooms();

  /// Uklanja predlog (prelaz u `Removed`) i vraca ga. Pravilo uklanjanja
  /// proverava Bloc domenom pre poziva — port samo izvrsava.
  ///
  /// [idempotencyKey] (KT3) isto kao kod [propose].
  Future<Proposal> removeProposal({
    required RoomId roomId,
    required ProposalId proposalId,
    String? idempotencyKey,
  });

  /// Host oznacava pobednika kao pustenog (prelaz u `Played`) i vraca ga.
  /// Vreme pustanja dodeljuje implementacija (server, po svom satu).
  ///
  /// [idempotencyKey] (KT3) isto kao kod [propose].
  Future<Proposal> markPlayed({
    required RoomId roomId,
    required ProposalId proposalId,
    String? idempotencyKey,
  });

  /// Slusalac povlaci SVOJ predlog (prelaz u `Removed`) i vraca ga. Da je
  /// predlog njegov i da jos ceka ishod proverava Bloc domenom
  /// (`checkCanWithdraw`); server isto pravilo proverava ponovo.
  ///
  /// [idempotencyKey] (KT3) isto kao kod [propose].
  Future<Proposal> withdrawProposal({
    required RoomId roomId,
    required ProposalId proposalId,
    String? idempotencyKey,
  });

  /// Zatvara sobu (prelaz u `RoomClosed`) i vraca je. Prelaz proverava Bloc.
  Future<Room> closeRoom({required RoomId roomId});

  /// Pravi novu sobu (otvorenu) i vraca je. Naziv proverava Bloc domenom
  /// pre poziva — port samo upisuje. ID dodeljuje implementacija.
  Future<Room> createRoom({required String name, required UserId hostId});
}
