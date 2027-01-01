// Prava: ko sme koju akciju — jedno mesto za klijente i server.
//
// Mobilna aplikacija i backoffice ga pitaju da sakriju ili onemoguce
// akciju, a server ga pita pre svakog upisa i odbija poziv mimo aplikacije
// istom greskom. Promena prava je izmena jednog reda u [allowedRoles].
//
// Greske su iste vrste kao kod ostalih pravila (`RuleOutcome`), pa ih
// klijent prikazuje istim putem (`ruleMessage`).
import '../models/proposal.dart';
import '../models/role.dart';
import '../models/room.dart';
import '../models/user.dart';
import '../states/proposal_status.dart';
import 'proposal_rules.dart';

/// Akcije koje menjaju podatke. Pregled (citanje) nije ovde: citanje je
/// dozvoljeno svakom prijavljenom korisniku.
enum UserAction {
  propose,
  vote,

  /// Slusalac povlaci SVOJ predlog (vidi [checkCanWithdraw]).
  withdrawProposal,
  createRoom,

  /// Host oznacava pobednika kao pustenog (vidi [checkCanMarkPlayed]).
  markPlayed,
  removeProposal,
  closeRoom,
  blockUser,

  /// Korisnik brise SVOJ nalog (KT4). Moderatorski nalog je sluzbeni: ne
  /// brise ga onaj ko ga koristi.
  deleteAccount,
}

/// Uloge koje smeju [action]. Moderatorske akcije su samo u backoffice-u;
/// odluka para: host u KT2 ne uklanja tudje predloge ni u svojoj sobi
/// (njegova prava u sobi stizu sa host funkcijama u KT3).
Set<Role> allowedRoles(UserAction action) => switch (action) {
      UserAction.propose ||
      UserAction.vote ||
      UserAction.withdrawProposal ||
      UserAction.deleteAccount =>
        const {Role.listener, Role.host},
      UserAction.createRoom || UserAction.markPlayed => const {Role.host},
      UserAction.removeProposal ||
      UserAction.closeRoom ||
      UserAction.blockUser =>
        const {Role.moderator},
    };

/// Sme li [user] akciju [action]: blokiran nalog ne sme nista, a ostali
/// samo ono sto njihova uloga sme.
RuleOutcome checkAllowed({required User user, required UserAction action}) {
  if (user.blocked) return const RuleInvalid(UserBlocked());
  if (!allowedRoles(action).contains(user.role)) {
    return RuleInvalid(ActionNotAllowed(action: action, role: user.role));
  }
  return const RuleValid();
}

/// Prijava u mobilnu aplikaciju: svaka uloga koja nije blokirana. Odluka
/// para: i moderator sme, da sobu vidi ocima slusaoca; sta sme da radi u
/// sobi i dalje odlucuje [checkAllowed] po akciji.
RuleOutcome checkCanUseMobile({required User user}) {
  if (user.blocked) return const RuleInvalid(UserBlocked());
  return const RuleValid();
}

/// Prijava u backoffice: samo moderator koji nije blokiran.
RuleOutcome checkCanUseBackoffice({required User user}) {
  if (user.role != Role.moderator) {
    return RuleInvalid(BackofficeNotAllowed(role: user.role));
  }
  if (user.blocked) return const RuleInvalid(UserBlocked());
  return const RuleValid();
}

/// Povlacenje predloga: uloga sme, predlog je njegov i jos ceka ishod.
/// Redosled provera je redosled razloga koje korisnik vidi.
RuleOutcome checkCanWithdraw({
  required User user,
  required Proposal proposal,
}) {
  final allowed = checkAllowed(user: user, action: UserAction.withdrawProposal);
  if (!allowed.isValid) return allowed;
  if (proposal.proposedBy != user.id) {
    return RuleInvalid(NotOwnProposal(proposalId: proposal.id));
  }
  if (!proposal.isActive) {
    return RuleInvalid(ProposalNotWithdrawable(proposalId: proposal.id));
  }
  return const RuleValid();
}

/// Oznacavanje pesme kao pustene: uloga sme, soba je njegova i predlog je
/// pobednik. Vec pustena pesma je ista namera, ne sukob (`isSameIntent`).
RuleOutcome checkCanMarkPlayed({
  required User user,
  required Room room,
  required Proposal proposal,
}) {
  final allowed = checkAllowed(user: user, action: UserAction.markPlayed);
  if (!allowed.isValid) return allowed;
  if (room.hostId != user.id) {
    return RuleInvalid(NotRoomHost(roomId: room.id));
  }
  if (proposal.status is! Winner) {
    return RuleInvalid(
      ProposalNotPlayable(proposalId: proposal.id, status: proposal.status),
    );
  }
  return const RuleValid();
}
