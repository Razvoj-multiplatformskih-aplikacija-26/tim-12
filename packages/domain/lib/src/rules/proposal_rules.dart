// Form-pravila: provere pri unosu (odluke O5, O6).
//
// Svako pravilo je jedna imenovana funkcija koja vraca [RuleOutcome]:
// uspeh ili gresku kao TIP (sealed hijerarhija), nikad `String` poruku.
// Tekst poruke na srpskom bira aplikacija (mobilna/backoffice) na osnovu
// tipa greske — zato greska nosi podatke (koliko, kada, ko), a ne recenicu.
//
// Sva vremena stizu kao parametri ("sad" se prosledjuje): pravila ne citaju
// sistemski sat pa su deterministicki testabilna.
import '../models/ids.dart';
import '../models/proposal.dart';
import '../models/role.dart';
import '../models/room.dart';
import '../models/round.dart';
import '../states/room_status.dart';
import 'permissions.dart' show UserAction;
import '../states/proposal_status.dart';
import '../models/song.dart';
import '../models/vote.dart';

/// Ishod provere pravila: ili vazi, ili nosi tacan razlog.
sealed class RuleOutcome {
  const RuleOutcome();

  bool get isValid;
  ProposalRuleError? get error;
}

/// Pravilo zadovoljeno.
final class RuleValid extends RuleOutcome {
  const RuleValid();

  @override
  bool get isValid => true;

  @override
  ProposalRuleError? get error => null;
}

/// Pravilo prekrseno — razlog je u [error].
final class RuleInvalid extends RuleOutcome {
  const RuleInvalid(this.error);

  @override
  final ProposalRuleError error;

  @override
  bool get isValid => false;
}

/// Razlozi prekrsaja, kao tipovi (svaki nosi podatke za test i za poruku).
sealed class ProposalRuleError {
  const ProposalRuleError();
}

/// Slusalac vec ima previse aktivnih predloga.
final class TooManyActiveProposals extends ProposalRuleError {
  const TooManyActiveProposals({required this.activeCount, required this.limit});

  final int activeCount;
  final int limit;
}

/// Pesma je pustena nedavno — re-predlog je zabranjen dok ne istekne rok.
final class RecentlyPlayedSong extends ProposalRuleError {
  RecentlyPlayedSong({required this.song, required this.playedAt});

  final Song song;
  final DateTime playedAt;
}

/// Glas za predlog koji nije u glasanju (npr. tek predlozen, vec odbjen
/// ili vec pusten). Pronadjeno poredjenjem sa Festify: oni to imaju
/// strukturno (glasuje se samo za numere u redu); mi pravilom nad statusom.
final class InvalidVoteTarget extends ProposalRuleError {
  const InvalidVoteTarget({required this.proposalId});

  final ProposalId proposalId;
}

/// Slusalac je u ovoj rundi vec glasao.
final class AlreadyVotedInRound extends ProposalRuleError {
  const AlreadyVotedInRound({required this.voterId, required this.roundId});

  final UserId voterId;
  final RoundId roundId;
}

/// Predlog je u terminalnom stanju — nema sta da se uklanja.
/// Moderatorsko uklanjanje vazi samo za nezavrsene predloge.
final class ProposalNotRemovable extends ProposalRuleError {
  const ProposalNotRemovable({required this.proposalId});

  final ProposalId proposalId;
}

/// Soba je vec zatvorena — zatvaranje vazi samo za otvorenu ili pauziranu.
final class RoomNotClosable extends ProposalRuleError {
  const RoomNotClosable();
}

/// Naziv sobe ne sme biti prazan (samo razmaci se racunaju kao prazno).
final class RoomNameEmpty extends ProposalRuleError {
  const RoomNameEmpty();
}

/// Prava (vidi `permissions.dart`): uloga ne sme ovu akciju.
final class ActionNotAllowed extends ProposalRuleError {
  const ActionNotAllowed({required this.action, required this.role});

  final UserAction action;
  final Role role;
}

/// Prava: blokiran nalog ne sme nista sto menja podatke.
final class UserBlocked extends ProposalRuleError {
  const UserBlocked();
}

/// Prava: backoffice je samo za moderatore; nosi ulogu onoga ko je
/// pokusao prijavu (npr. slusalac u pogresnoj aplikaciji).
final class BackofficeNotAllowed extends ProposalRuleError {
  const BackofficeNotAllowed({required this.role});

  final Role role;
}

/// Prava: korisnik mobilne aplikacije menja samo svoj predlog.
final class NotOwnProposal extends ProposalRuleError {
  const NotOwnProposal({required this.proposalId});

  final ProposalId proposalId;
}

/// Povlacenje vazi samo dok predlog ceka ishod (predlozena ili u
/// glasanju) — pobednik se vise ne povlaci, terminalna stanja tek ne.
final class ProposalNotWithdrawable extends ProposalRuleError {
  const ProposalNotWithdrawable({required this.proposalId});

  final ProposalId proposalId;
}

/// Pesmu pusta samo host te sobe, ne bilo koji host.
final class NotRoomHost extends ProposalRuleError {
  const NotRoomHost({required this.roomId});

  final RoomId roomId;
}

/// Kao pustena se oznacava samo pobednik. Nosi stanje predloga, da host
/// sazna zasto (npr. moderator je pesmu u medjuvremenu uklonio).
final class ProposalNotPlayable extends ProposalRuleError {
  const ProposalNotPlayable({required this.proposalId, required this.status});

  final ProposalId proposalId;
  final ProposalStatus status;
}

/// Soba nije otvorena (pauzirana ili zatvorena): u njoj se ne predlaze i
/// ne glasa. Nosi stanje sobe, da poruka kaze zasto.
final class RoomNotOpen extends ProposalRuleError {
  const RoomNotOpen({required this.status});

  final RoomStatus status;
}

/// Glas za rundu koja vise nije tekuca: klijent je zakasnio, runda je
/// zatvorena i pobednik izabran. O tome konacno odlucuje server.
final class RoundClosed extends ProposalRuleError {
  const RoundClosed({required this.roundId});

  final RoundId roundId;
}

/// Najvise [limit] aktivnih predloga po slusaocu (odluka O6: aktivan =
/// predlozena ili u glasanju). Proverava se PRE pravljenja novog predloga,
/// zato prekrsaj nastaje vec kad broj dostigne limit.
RuleOutcome checkMaxActiveProposals({
  required List<Proposal> proposals,
  required UserId userId,
  int limit = 3,
}) {
  final activeCount = proposals
      .where((p) => p.proposedBy == userId && p.isActive)
      .length;
  if (activeCount >= limit) {
    return RuleInvalid(
      TooManyActiveProposals(activeCount: activeCount, limit: limit),
    );
  }
  return const RuleValid();
}

/// Zabranjuje re-predlog pesme pustene u poslednjih [cooldown] (odluka O5:
/// 1 sat, kao u README). "Ista pesma" je `Song.==` (normalizovano);
/// trenutak pustanja cita se iz statusa `Played`.
RuleOutcome checkNotRecentlyPlayed({
  required Song song,
  required List<Proposal> played,
  required DateTime now,
  Duration cooldown = const Duration(hours: 1),
}) {
  for (final p in played) {
    final status = p.status;
    if (status is! Played) continue;
    if (!p.song.isSameSong(song)) continue;
    if (status.playedAt.isAfter(now)) continue;
    if (now.difference(status.playedAt) < cooldown) {
      return RuleInvalid(
        RecentlyPlayedSong(song: p.song, playedAt: status.playedAt),
      );
    }
  }
  return const RuleValid();
}

/// Glas vazi samo za predlog koji je u glasanju. Glas za tek predlozenu,
/// pobednicku (van runde), pustenu, odbijenu ili uklonjenu pesmu odbija se —
/// pre brojanjem u `resolveRound`, da nevazeci glas nikad ne udje u zbir.
RuleOutcome checkVoteTarget({required Proposal proposal}) {
  if (proposal.status is! InVoting) {
    return RuleInvalid(InvalidVoteTarget(proposalId: proposal.id));
  }
  return const RuleValid();
}

/// Naziv sobe vazi samo kad nije prazan. Proverava se PRE pravljenja sobe,
/// zato prekrsaj nastaje vec kad je unet samo razmak.
RuleOutcome checkRoomName({required String name}) {
  if (name.trim().isEmpty) {
    return const RuleInvalid(RoomNameEmpty());
  }
  return const RuleValid();
}

/// Uklanjanje vazi samo za nezavrsen predlog: iz terminalnog stanja
/// (pustena, odbijena, vec uklonjena) nema prelaza u `Removed`.
RuleOutcome checkRemovable({required Proposal proposal}) {
  if (!canTransition(proposal.status, const Removed())) {
    return RuleInvalid(ProposalNotRemovable(proposalId: proposal.id));
  }
  return const RuleValid();
}

/// Jedan glas po rundi po slusaocu: u listi glasova ne sme postojati glas
/// istog slusaoca u istoj rundi. Zakasnelost glasa ne proverava se ovde —
/// to radi izracunavanje runde u `round_resolution.dart` (D5).
RuleOutcome checkSingleVotePerRound({
  required List<Vote> votes,
  required UserId voterId,
  required RoundId roundId,
}) {
  final already = votes.any(
    (v) => v.voterId == voterId && v.roundId == roundId,
  );
  if (already) {
    return RuleInvalid(AlreadyVotedInRound(voterId: voterId, roundId: roundId));
  }
  return const RuleValid();
}

/// Predlaze se i glasa samo u otvorenoj sobi; pauzirana i zatvorena ne
/// primaju nista novo.
RuleOutcome checkRoomOpen({required Room room}) {
  if (room.status is! RoomOpen) {
    return RuleInvalid(RoomNotOpen(status: room.status));
  }
  return const RuleValid();
}

/// Glas vazi samo za tekucu rundu [current]. Glas za raniju rundu
/// ([roundId]) stigao je posle njenog zatvaranja — zakasneli klijent dobija
/// ovaj razlog, ponovo ucitava sobu i vidi pobednika i novu rundu.
RuleOutcome checkCurrentRound({
  required Round current,
  required RoundId roundId,
}) {
  if (current.id != roundId) {
    return RuleInvalid(RoundClosed(roundId: roundId));
  }
  return const RuleValid();
}
