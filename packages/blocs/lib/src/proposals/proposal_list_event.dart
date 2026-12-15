// Dogadjaji glavnog toka slusaoca (odluka O3: ucitavanje, predlog, glas;
// KT2: povlacenje svog predloga).
//
// Ekran samo salje ove dogadjaje; sta oni znace (pravila, port) odlucuje
// Bloc pozivom domena. Sealed da Bloc mora obraditi svaki dogadjaj.
import 'package:equatable/equatable.dart';
import 'package:radioroom_contract/radioroom_contract.dart';
import 'package:radioroom_domain/radioroom_domain.dart';

import '../ports/offline_store.dart';
import '../ports/room_snapshot.dart';
import '../ports/sync_status.dart';

sealed class ProposalListEvent extends Equatable {
  const ProposalListEvent();

  @override
  List<Object?> get props => [];
}

/// Ucitaj sobu — i prvo ucitavanje i "Pokusaj ponovo".
final class ProposalsRequested extends ProposalListEvent {
  const ProposalsRequested();
}

/// Tiho osvezi otvorenu sobu (KT3, tajmer): ekran se menja tek kad stigne
/// ishod, bez Loading-a i bez vracanja na kes kao kod [ProposalsRequested].
final class ProposalsRefreshRequested extends ProposalListEvent {
  const ProposalsRefreshRequested();
}

/// Slusalac predlaze pesmu.
final class ProposalAdded extends ProposalListEvent {
  const ProposalAdded(this.song);

  final Song song;

  @override
  List<Object?> get props => [song];
}

/// Slusalac glasa za predlog.
final class VoteCast extends ProposalListEvent {
  const VoteCast(this.proposalId);

  final ProposalId proposalId;

  @override
  List<Object?> get props => [proposalId];
}

/// Slusalac povlaci svoj predlog dok ceka ishod.
final class ProposalWithdrawn extends ProposalListEvent {
  const ProposalWithdrawn(this.proposalId);

  final ProposalId proposalId;

  @override
  List<Object?> get props => [proposalId];
}

/// Moderator uklanja predlog koji nije zavrsen.
final class ProposalRemoved extends ProposalListEvent {
  const ProposalRemoved(this.proposalId);

  final ProposalId proposalId;

  @override
  List<Object?> get props => [proposalId];
}

/// Host sobe oznacava pobednika kao pustenog.
final class ProposalMarkedPlayed extends ProposalListEvent {
  const ProposalMarkedPlayed(this.proposalId);

  final ProposalId proposalId;

  @override
  List<Object?> get props => [proposalId];
}

/// Interni dogadjaj (KT3): novi snimak je stigao iz lokalne baze kroz tok
/// `OfflineStore.watchRoom`. Ekran ga nikad ne salje — pretplata u Bloc-u
/// ga pretvara u stanje, da tok podataka i dalje ide kroz dogadjaje.
/// Nosi i vreme osvezavanja iz baze, da prvi prikaz iz kesa odmah zna
/// koliko su podaci stari.
final class CacheSnapshotArrived extends ProposalListEvent {
  const CacheSnapshotArrived(this.cached);

  final CachedRoomSnapshot cached;

  @override
  List<Object?> get props => [cached];
}

/// Interni dogadjaj (KT3): ishod tihog osvezavanja. Nosi ili [snapshot] ili
/// [failure]; [startedAtWrite] kaze nad kojim upisom je zahtev krenuo, da
/// odgovor stariji od korisnikove akcije ne pregazi njen rezultat.
final class RefreshCompleted extends ProposalListEvent {
  const RefreshCompleted({
    required this.startedAtWrite,
    this.snapshot,
    this.failure,
    this.rejection,
  });

  final int startedAtWrite;
  final RoomSnapshot? snapshot;
  final RefreshFailure? failure;
  final ApiError? rejection;

  @override
  List<Object?> get props => [startedAtWrite, snapshot, failure, rejection];
}

/// Interni dogadjaj (KT3): red operacija korisnika se promenio (upis bez
/// mreze, slanje, odbijanje) — pretplata na `watchOutboxForUser` ga salje.
/// Ekran ga nikad ne salje.
final class OutboxArrived extends ProposalListEvent {
  const OutboxArrived(this.outbox);

  final List<PendingOperation> outbox;

  @override
  List<Object?> get props => [outbox];
}
