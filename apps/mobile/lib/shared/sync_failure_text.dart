// Tekst razloga neuspesnog osvezavanja za indikator (KT3, stavka 4).
//
// Poruka razlikuje "nema veze" od "server je odbio" i navodi razlog bez
// tehnickog teksta: odbijanje se prevodi istim `serverMessage` iz `ui`
// koji koriste i SnackBar-ovi za odbijene akcije.
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_ui/radioroom_ui.dart';

/// Razlog iz [SyncStatus], ili null kad je osvezavanje uspelo.
String? syncFailureText(SyncStatus sync) => switch (sync.failure) {
      null => null,
      RefreshFailure.noConnection => 'Nema veze sa serverom',
      RefreshFailure.serverRejected =>
        sync.rejection == null
            ? 'Server je odbio zahtev'
            : serverMessage(sync.rejection!),
    };
