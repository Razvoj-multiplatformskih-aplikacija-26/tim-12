// Oznake stanja predloga na srpskom. Exhaustive switch nad sealed tipom iz
// domena: novo stanje je greska kompajliranja ovde dok se ne doda oznaka.
import 'package:radioroom_domain/radioroom_domain.dart';

/// Oznaka stanja na srpskom.
String statusLabel(ProposalStatus status) => switch (status) {
  Proposed() => 'Predložena',
  InVoting() => 'U glasanju',
  Winner() => 'Pobednik',
  Played() => 'Puštena',
  Rejected() => 'Odbijena',
  Removed() => 'Uklonjena',
};
