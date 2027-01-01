// Ciscenje podataka kojima je prosao rok cuvanja.
//
// Prijava se inace brise samo kad istekli token ponovo stigne, a kljuc
// idempotencije samo kad se ponovo upotrebi: nalog koji se vise ne javlja
// ostavio bi ih zauvek. Rokovi odavde su rokovi sa stranice privatnosti.
import 'package:postgres/postgres.dart';

import '../rooms/room_routes.dart' show idempotencyKeyTtl;

/// Koliko se istekla prijava jos cuva: dok je tu, korisnik koji se vrati
/// dobija `session_expired` („sesija je istekla"), a ne opste „nisi
/// prijavljen".
const expiredSessionRetention = Duration(days: 7);

/// Koliko cesto server cisti (i jednom pri pokretanju).
const purgeInterval = Duration(hours: 1);

/// Brise prijave istekle pre vise od [expiredSessionRetention] i kljuceve
/// starije od [idempotencyKeyTtl].
Future<void> purgeExpired(SessionExecutor db, {required DateTime now}) =>
    db.runTx((tx) async {
      await tx.execute(
        Sql.named('DELETE FROM sessions WHERE expires_at <= @cutoff'),
        parameters: {'cutoff': now.subtract(expiredSessionRetention)},
      );
      await tx.execute(
        Sql.named('DELETE FROM idempotency_keys WHERE created_at <= @cutoff'),
        parameters: {'cutoff': now.subtract(idempotencyKeyTtl)},
      );
    });
