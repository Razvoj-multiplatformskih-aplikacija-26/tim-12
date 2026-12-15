// Sekcija "Ceka slanje" (KT3 celina 3): operacije iz reda za ovu sobu.
//
// Predlog upisan bez mreze jos nije na serveru (nema ga u snimku), pa se
// prikazuje iz reda — ekran odmah vidi sta je korisnik uradio. Kartica
// nestaje kada slanje uspe (red se promeni kroz tok) ili operacija predje
// u odbijeno (razlog prikazuje `RejectedNotices`, iznad svih ekrana).
import 'package:flutter/material.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_domain/radioroom_domain.dart';

import 'operation_labels.dart';

class PendingOutboxSection extends StatelessWidget {
  const PendingOutboxSection({
    super.key,
    required this.outbox,
    required this.roomId,
    required this.snapshot,
  });

  /// Red korisnika iz stanja Bloc-a (sve sobe i svi statusi).
  final List<PendingOperation> outbox;

  /// Soba ciji se predlozi prikazuju.
  final RoomId roomId;

  /// Snimak sobe: za naziv pesme uz izmenu koja ceka slanje.
  final RoomSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final pending = [
      for (final op in outbox)
        if (op.roomId == roomId && op.status == OutboxStatus.pending) op,
    ];
    if (pending.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(
            'Čeka slanje (${pending.length})',
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
        for (final op in pending)
          _PendingTile(operation: op, snapshot: snapshot),
      ],
    );
  }
}

class _PendingTile extends StatelessWidget {
  const _PendingTile({required this.operation, required this.snapshot});

  final PendingOperation operation;
  final RoomSnapshot snapshot;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final (title, subtitle) = _describe();
    return ListTile(
      leading: Icon(
        switch (operation.kind) {
          OutboxKind.proposeSong => Icons.cloud_upload_outlined,
          OutboxKind.withdrawProposal => Icons.undo,
          OutboxKind.removeProposal => Icons.delete_outline,
          OutboxKind.markPlayed => Icons.play_circle_outline,
        },
        color: scheme.primary,
      ),
      title: Text(title, overflow: TextOverflow.ellipsis),
      subtitle: Text(subtitle),
      trailing: Text(
        'Čeka slanje',
        style: theme.textTheme.labelMedium?.copyWith(color: scheme.primary),
      ),
    );
  }

  (String, String) _describe() {
    final label = operationLabel(operation.kind);
    final waiting = '${label.toLowerCase()} čeka slanje';
    if (operation.kind == OutboxKind.proposeSong) {
      final song = songFromProposePayload(operation.payloadJson);
      return (
        song?.title ?? 'Predlog pesme',
        song == null ? '$label čeka slanje' : '${song.artist} · $waiting',
      );
    }
    final id = proposalIdFromPayload(operation.payloadJson);
    final song = snapshot.proposals
        .where((p) => p.id == id)
        .firstOrNull
        ?.song;
    return (
      song?.title ?? '$label predloga',
      song == null ? '$label čeka slanje' : '${song.artist} · $waiting',
    );
  }
}
