// Izmena stanja predloga kroz port: jedno mesto gde vrsta operacije postaje
// poziv, pa online put (Bloc) i red (`OutboxSyncer`) zovu isto.
import 'package:radioroom_domain/radioroom_domain.dart';

import '../ports/offline_store.dart';
import '../ports/proposal_repository.dart';

extension ProposalChange on ProposalRepository {
  Future<Proposal> changeProposal(
    OutboxKind kind, {
    required RoomId roomId,
    required ProposalId proposalId,
    String? idempotencyKey,
  }) => switch (kind) {
    OutboxKind.withdrawProposal => withdrawProposal(
      roomId: roomId,
      proposalId: proposalId,
      idempotencyKey: idempotencyKey,
    ),
    OutboxKind.removeProposal => removeProposal(
      roomId: roomId,
      proposalId: proposalId,
      idempotencyKey: idempotencyKey,
    ),
    OutboxKind.markPlayed => markPlayed(
      roomId: roomId,
      proposalId: proposalId,
      idempotencyKey: idempotencyKey,
    ),
    OutboxKind.proposeSong => throw ArgumentError.value(
      kind,
      'kind',
      'nov predlog nije izmena postojeceg',
    ),
  };
}
