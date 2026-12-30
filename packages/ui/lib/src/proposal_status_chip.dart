// Prikaz stanja predloga: oznaka na srpskom + ikonica + fiksna boja.
//
// Stanje se nikad ne prikazuje samo bojom (odluka o UI stilu): cip uvek
// nosi i ikonicu i tekst, a boja je dodatni znak. Boje su fiksne (iste u
// svetloj i tamnoj temi i u obe aplikacije). Exhaustive switch nad sealed
// tipom iz domena — novo stanje u domenu je greska kompajliranja ovde dok
// se ne doda prikaz.
import 'package:flutter/material.dart';
import 'package:radioroom_domain/radioroom_domain.dart';
import 'package:radioroom_presentation/radioroom_presentation.dart';

/// Ikonica stanja.
IconData statusIcon(ProposalStatus status) => switch (status) {
  Proposed() => Icons.schedule,
  InVoting() => Icons.how_to_vote,
  Winner() => Icons.emoji_events,
  Played() => Icons.play_circle,
  Rejected() => Icons.cancel,
  Removed() => Icons.block,
};

/// Fiksna boja stanja, iz zajednickog izvora boja.
Color statusColor(ProposalStatus status) => Color(statusColorValue(status));

/// Cip stanja: obojena ikonica i ivica + oznaka.
class ProposalStatusChip extends StatelessWidget {
  const ProposalStatusChip(this.status, {super.key});

  final ProposalStatus status;

  @override
  Widget build(BuildContext context) {
    final color = statusColor(status);
    return Chip(
      avatar: Icon(statusIcon(status), size: 16, color: color),
      label: Text(statusLabel(status)),
      side: BorderSide(color: color),
      visualDensity: VisualDensity.compact,
    );
  }
}
