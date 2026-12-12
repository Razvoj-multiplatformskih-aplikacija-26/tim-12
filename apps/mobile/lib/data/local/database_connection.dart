// Otvaranje SQLite datoteke lokalne baze (platforma; KT3).
//
// Datoteka zivi u dokumentima aplikacije i traje dok se aplikacija ne
// deinstalira — zato red operacija prezivljava gasenje i ponovno
// pokretanje. Testovi bazu otvaraju u memoriji i ovaj fajl ne koriste.
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Veza na datoteku `radioroom.sqlite` u dokumentima aplikacije.
LazyDatabase openAppDatabase() => LazyDatabase(() async {
  final dir = await getApplicationDocumentsDirectory();
  final file = File(p.join(dir.path, 'radioroom.sqlite'));
  // Pozadinski izolovat: upisi u bazu ne blokiraju UI nit.
  return NativeDatabase.createInBackground(file);
});
