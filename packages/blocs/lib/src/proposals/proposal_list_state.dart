// Stanja ekrana glavnog toka: ucitavanje / greska / prazno / podaci.
//
// Sealed da `switch` na ekranu mora obraditi svako stanje — zaboravljeno
// stanje je greska kompajliranja, ne bag na odbrani. Equatable: dva stanja
// sa istim podacima su jednaka, pa Bloc ne emituje duplikate.
import 'package:equatable/equatable.dart';
import 'package:radioroom_contract/radioroom_contract.dart';
import 'package:radioroom_domain/radioroom_domain.dart';

import '../ports/offline_store.dart';
import '../ports/room_snapshot.dart';
import '../ports/sync_status.dart';

sealed class ProposalListState extends Equatable {
  const ProposalListState();

  @override
  List<Object?> get props => [];
}

/// Pre prvog dogadjaja. Ekran ga crta isto kao ucitavanje.
final class ProposalsInitial extends ProposalListState {
  const ProposalsInitial();
}

/// Port radi (ucitavanje sobe).
final class ProposalsLoading extends ProposalListState {
  const ProposalsLoading();
}

/// Soba bez ijednog predloga — nosi snimak da bi prvi predlog mogao da se doda.
///
/// [sync] je ishod osvezavanja (KT3); bez lokalne baze je prazan.
/// [outbox] su operacije korisnika u redu (predlozi i povlacenja koji
/// cekaju slanje ili su odbijeni) — bez lokalne baze je prazan.
final class ProposalsEmpty extends ProposalListState {
  const ProposalsEmpty(
    this.snapshot, {
    this.sync = const SyncStatus(),
    this.outbox = const [],
  });

  final RoomSnapshot snapshot;
  final SyncStatus sync;
  final List<PendingOperation> outbox;

  @override
  List<Object?> get props => [snapshot, sync, outbox];
}

/// Podaci sobe.
///
/// [tally] racuna domen (`voteTally`), Bloc ga samo cuva. [ruleError] je
/// razlog zbog kog je poslednja akcija odbijena pravilom (port nije pozvan);
/// tekst poruke bira aplikacija po tipu greske. `ProposalRuleError` nema
/// `==`, pa se poredi po identitetu: isti prekrsaj dva puta zaredom daje
/// novo stanje i ekran ponovo prikazuje poruku.
///
/// [lastAdded] je predlog dodat poslednjom uspesnom akcijom (inace null):
/// po njemu tab Pretraga zna da je bas njegov predlog prosao, bez brojanja
/// predloga pre i posle. Svaka sledeca akcija ga vraca na null.
///
/// [sync] je ishod osvezavanja (KT3 rad bez mreze): vreme poslednjeg
/// uspesnog upisa u lokalnu bazu i razlog kad poslednje osvezavanje padne.
/// Podaci u tom stanju zato mogu biti iz kesa, ne sa sveze mreze.
///
/// [outbox] su operacije korisnika u redu (KT3): `pending` ceka slanje
/// (ekran ih prikazuje kao „Ceka slanje"), `rejected` je server odbio i
/// ceka potvrdu korisnika. Snimak ih ne sadrzi — predlog iz reda jos nije
/// na serveru, pa se prikazuje iz reda. Bez lokalne baze je prazan.
final class ProposalsLoaded extends ProposalListState {
  const ProposalsLoaded({
    required this.snapshot,
    required this.tally,
    this.ruleError,
    this.lastAdded,
    this.voteUnsent = false,
    this.sync = const SyncStatus(),
    this.outbox = const [],
  });

  final RoomSnapshot snapshot;
  final Map<ProposalId, int> tally;
  final ProposalRuleError? ruleError;
  final Proposal? lastAdded;

  /// Poslednji glas nije stigao do servera. Glas ne ide u red (rok runde
  /// odredjuje server), pa korisnik mora da sazna da nije zabelezen.
  final bool voteUnsent;
  final SyncStatus sync;
  final List<PendingOperation> outbox;

  @override
  List<Object?> get props => [
        snapshot,
        tally,
        ruleError,
        lastAdded,
        voteUnsent,
        sync,
        outbox,
      ];
}

/// Greska porta. Bez teksta (standard: poruku bira aplikacija) — ekran
/// nudi "Pokusaj ponovo", koji salje `ProposalsRequested`.
///
/// [reason] je serverski razlog odbijanja (`{code, data}` iz ugovora),
/// ili null kad je greska tehnicka (mreza, kvar). Posle odbijanja Bloc
/// sam osvezava podatke, pa korisnik vidi razlog i sveze stanje bez
/// pritiska; poruku bira aplikacija (`serverMessage`).
final class ProposalsError extends ProposalListState {
  const ProposalsError({this.reason});

  final ApiError? reason;

  @override
  List<Object?> get props => [reason];
}
