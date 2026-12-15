import 'package:radioroom_blocs/radioroom_blocs.dart';

import 'drift_offline_store.dart';

/// Android i iOS: kes i red operacija u SQLite datoteci.
OfflineStore? openOfflineStore() => DriftOfflineStore.production();
