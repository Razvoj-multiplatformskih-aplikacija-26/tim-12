// Status osvezavanja za ekrane koji rade bez mreze (KT3, stavka 1 i 4).
//
// Bloc ga nosi u stanju sa podacima: kada je prijava bez mreze, ekran
// pokazuje poslednje podatke iz lokalne baze i vreme kad su osvezeni —
// i razlog kad je poslednje osvezavanje palo. Razlozi su razliciti po
// tipu, kako specifikacija trazi: "nema veze" (tehnicki kvar porta) nije
// isto sto i "server je odbio" (razlog iz ugovora).
import 'package:equatable/equatable.dart';
import 'package:radioroom_contract/radioroom_contract.dart';

/// Kako je propalo poslednje osvezavanje sa servera.
enum RefreshFailure {
  /// Tehnicki kvar (mreza, server nedostupan): podaci mogu biti stari,
  /// ali je veza ta koja fali — poruka je genericka, bez detalja.
  noConnection,

  /// Server je odbio zahtev; razlog je u [SyncStatus.rejection].
  serverRejected,
}

/// Ishod poslednjeg osvezavanja i vreme poslednjeg uspesnog.
/// [refreshedAt] je trenutak kad je odgovor servera upisan u lokalnu bazu
/// (iz kesa na hladnom startu: kad je tada upisan). Bez lokalne baze
/// (backoffice, testovi bez store-a) status je prazan — ekrani ga tada
/// ni ne prikazuju.
final class SyncStatus extends Equatable {
  const SyncStatus({this.refreshedAt, this.failure, this.rejection});

  /// Vreme poslednjeg uspesnog osvezavanja; null kad nijedno nije uspelo
  /// (niti je kes imao podataka).
  final DateTime? refreshedAt;

  /// null kad je poslednje osvezavanje uspelo (ili ga nije bilo).
  final RefreshFailure? failure;

  /// Razlog odbijanja kad je [failure] `serverRejected`.
  final ApiError? rejection;

  /// Da li je prikazano stanje zastarelo (osvezavanje je palo).
  bool get isStale => failure != null;

  @override
  List<Object?> get props => [refreshedAt, failure, rejection];
}
