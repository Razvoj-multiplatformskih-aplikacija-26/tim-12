// Pravilo ponavljanja operacija iz reda (KT3 celina 3).
//
// Zapisano ovde u kodu i u README-u (stavka specifikacije „pravilo
// ponavljanja zapisano u repu"):
//
// * Sta se ponavlja: samo operacije sa statusom `pending` koje su tehnički
//   pale (mreža, server nedostupan, istek vremena) — bilo da su pale online
//   pa otišle u red, bilo pri slanju iz reda.
// * Istekla ili povucena prijava (401 `session_expired`/`unauthenticated`)
//   nije odluka o operaciji: ostaje `pending` i šalje se kad se isti
//   korisnik ponovo prijavi.
// * Sta se NE ponavlja: ostalo serversko odbijanje (`ServerRejected`: pravilo ili
//   konflikt) — operacija prelazi u `rejected`, čeka da je korisnik
//   potvrdi i više se ne šalje.
// * Posle koliko vremena: eksponencijalno sa kapom —
//   `5s → 15s → 1min → 5min`, posle toga svakih 5 minuta dok ne prođe.
// * Kada staje: kad je red prazan; kad su preostale operacije `rejected`
//   (čekaju korisnika); kad nema prijavljenog korisnika (red je vezan za
//   `userId` i ne šalje se u ime drugog) — i usred prolaza, jer se vlasnik
//   proverava pre svake operacije. Nema maksimalnog broja pokušaja —
//   mreža na žurci zna da nestane na duže, a upis sacuvan u bazi čeka.
//
// Samo vreme slanja racuna server po svom satu (createdAt je vreme na
// uredjaju i ne utice na pravila).
import 'package:radioroom_contract/radioroom_contract.dart';

import '../ports/offline_store.dart';

/// Pauze pre sledeceg pokusaja, po broju vec napravljenih pokusaja:
/// posle 1. pokusaja 5s, posle 2. 15s, posle 3. 1min, posle 4+ 5min.
const outboxBackoff = <Duration>[
  Duration(seconds: 5),
  Duration(seconds: 15),
  Duration(minutes: 1),
  Duration(minutes: 5),
];

/// Koliko se ceka pre sledeceg pokusaja kad je operacija vec [attempts]
/// puta slana. Pre prvog pokusaja (`attempts == 0`) ceka se 0 (salje se
/// odmah); posle poslednje pauze ostaje kap od 5 minuta.
Duration outboxBackoffFor(int attempts) {
  if (attempts <= 0) return Duration.zero;
  final index = attempts - 1;
  return index >= outboxBackoff.length
      ? outboxBackoff.last
      : outboxBackoff[index];
}

/// Da li je server odbio prijavu, a ne samu operaciju: takva operacija
/// ostaje u redu i ceka da se njen korisnik ponovo prijavi.
bool isSessionRejection(ApiError error) =>
    error.code == ErrorCodes.sessionExpired ||
    error.code == ErrorCodes.unauthenticated;

/// Da li je operacija [operation] dospela za slanje u trenutku [now]:
/// salje se samo `pending` i samo kad je od poslednjeg pokusaja prosla
/// pauza iz [outboxBackoffFor].
bool isOutboxDue(PendingOperation operation, DateTime now) {
  if (operation.status != OutboxStatus.pending) return false;
  final last = operation.lastAttemptAt;
  if (last == null) return true;
  return !now.isBefore(last.add(outboxBackoffFor(operation.attempts)));
}
