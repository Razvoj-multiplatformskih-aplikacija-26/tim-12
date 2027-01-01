// Ulazna tacka servera: podesavanja, baza, migracije, pocetni podaci, HTTP.
//
// Sa argumentom `nalog-za-brisanje` ne pokrece server, vec u postojecoj bazi
// ponovo pravi demo nalog za proveru brisanja, pa se gasi.
//
// Slusa na svim adresama (0.0.0.0), jer u Docker kontejneru loopback nije
// dostupan spolja. Pri pokretanju van Docker-a cita i `.env` iz korena
// repozitorijuma; promenljive iz okruzenja imaju prednost nad fajlom.
import 'dart:async';
import 'dart:io';

import 'package:radioroom_server/radioroom_server.dart';
import 'package:relic/relic.dart';

/// Argument komande koja ponovo pravi demo nalog.
const _recreateDemo = 'nalog-za-brisanje';

Future<void> main(List<String> args) async {
  if (args.isNotEmpty && (args.length > 1 || args.single != _recreateDemo)) {
    stderr.writeln('Nepoznata komanda. Dozvoljeno: $_recreateDemo');
    exitCode = 64;
    return;
  }
  final Config config;
  try {
    config = Config.fromEnvironment({
      ...readDotEnv(File('../../.env')),
      ...readDotEnv(File('.env')),
      ...Platform.environment,
    });
  } on ConfigException catch (e) {
    stderr.writeln(e);
    exitCode = 64;
    return;
  }

  final db = await openDatabase(config);
  if (args.isNotEmpty) {
    final created = await recreateDeletionDemo(
      db,
      hasher: const PasswordHasher(),
    );
    stdout.writeln(
      created
          ? 'Napravljen nalog: $deletionDemoUsername / $demoPassword'
          : 'Nalog $deletionDemoUsername vec postoji',
    );
    await db.close();
    return;
  }
  final applied = await migrate(db, directory: Directory('migrations'));
  stdout.writeln(
    applied.isEmpty
        ? 'Sema je azurna'
        : 'Primenjene migracije: ${applied.join(', ')}',
  );
  if (await seedIfEmpty(
    db,
    hasher: const PasswordHasher(),
    now: DateTime.now(),
  )) {
    stdout.writeln(
      'Upisani pocetni podaci (demo nalozi: lozinka $demoPassword)',
    );
  }

  // Rokovi cuvanja (KT4): pri pokretanju i zatim na svaki sat. Neuspelo
  // ciscenje ne sme da obori server; ponovice se u sledecem krugu.
  Future<void> purge() async {
    try {
      await purgeExpired(db, now: DateTime.now());
    } on Exception catch (e) {
      stderr.writeln('Ciscenje isteklih podataka nije uspelo: $e');
    }
  }

  await purge();
  final purgeTimer = Timer.periodic(purgeInterval, (_) => purge());

  final app = buildApp(
    db: db,
    sessionTtl: config.sessionTtl,
    roundLength: config.roundLength,
    corsOrigins: config.corsOrigins,
    // KT2: lazni katalog; prava implementacija menja samo ovaj red.
    catalog: FakeSongCatalog(apiKey: config.songCatalogApiKey),
  );
  final server = await app.serve(
    address: InternetAddress.anyIPv4,
    port: config.port,
  );
  stdout.writeln('RadioRoom server slusa na portu ${server.port}');

  // U kontejneru je server proces broj 1, koji bez rukovaoca ignorise
  // SIGTERM — `docker compose down` bi ga posle 10 s ubio na silu.
  // Ctrl+C (SIGINT) i SIGTERM zatvaraju server i bazu uredno.
  late final List<StreamSubscription<ProcessSignal>> subscriptions;
  Future<void> shutdown(ProcessSignal signal) async {
    for (final s in subscriptions) {
      await s.cancel();
    }
    stdout.writeln('Gasenje servera ($signal)');
    purgeTimer.cancel();
    await app.close();
    await db.close();
  }

  subscriptions = [
    ProcessSignal.sigint.watch().listen(shutdown),
    ProcessSignal.sigterm.watch().listen(shutdown),
  ];
}
