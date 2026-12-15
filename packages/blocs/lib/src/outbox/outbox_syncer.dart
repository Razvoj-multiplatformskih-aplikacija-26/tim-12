// Slanje reda operacija ka serveru (KT3 celina 3) — cist Dart.
//
// `OutboxSyncer` je jedino mesto koje red prazni: salje `pending`
// operacije korisnika koje su po pravilu ponavljanja dospele
// (`outbox_retry.dart`), sa kljucem idempotencije koji je operacija dobila
// pri upisu, pa ponovljen pokusaj na serveru ne pravi drugi efekat.
//
// Ishod jednog pokusaja:
// * uspeh (ukljucujuci replay sacuvanog odgovora) -> `markSent` (izlazi iz reda);
// * `ServerRejected` (pravilo, konflikt) -> `markRejected` sa kodom i
//   podacima; ostaje u redu ali se vise ne salje (korisnik potvrdjuje);
// * mrtva prijava (401 `session_expired` / `unauthenticated`) -> ostaje
//   `pending` i prekida prolaz: server nije odlucivao o operaciji, pa ona
//   ceka da se isti korisnik ponovo prijavi;
// * tehnicki kvar (mreza, istek) -> ostaje `pending` sa zabelezenim
//   pokusajem (backoff); tehnicki kvar prekida prolaz — ako je mreza pala,
//   nema smisla cekati istek za svaku operaciju redom.
//
// Zahtev nosi token trenutne prijave, pa se pre svake operacije proverava
// da je vlasnik reda i dalje prijavljen: odjava ili prijava drugog usred
// prolaza zaustavlja slanje, a ostatak reda ceka svog vlasnika.
//
// Raspored poziva (pri pokretanju, na povratku veze, tajmer) nije ovde:
// syncer je cist Dart i testira se bez sata i bez mreze.
import 'dart:async';
import 'dart:convert';

import 'package:radioroom_contract/radioroom_contract.dart';
import 'package:radioroom_domain/radioroom_domain.dart';

import '../ports/offline_store.dart';
import '../ports/proposal_repository.dart';
import '../ports/server_rejected.dart';
import 'outbox_payload.dart';
import 'outbox_retry.dart';
import 'proposal_change.dart';

final class OutboxSyncer {
  OutboxSyncer({
    required ProposalRepository repository,
    required OfflineStore store,
    required UserId? Function() currentUser,
    DateTime Function()? clock,
  }) : _repository = repository,
       _store = store,
       _currentUser = currentUser,
       _clock = clock ?? DateTime.now;

  final ProposalRepository _repository;
  final OfflineStore _store;

  /// Ko je prijavljen u ovom trenutku, ili `null` kad nema prijave.
  final UserId? Function() _currentUser;
  final DateTime Function() _clock;

  bool _flushing = false;

  final _resolved = StreamController<int>.broadcast();

  /// Emituje broj resenih operacija (poslate ili odbijene) posle svakog
  /// prolaza koji je nesto resio: ekran sobe tada osvezi podatke, a red se
  /// promenio kroz `watchOutboxForUser`.
  Stream<int> get resolved => _resolved.stream;

  /// Salje sve `pending` operacije korisnika [userId] koje su dospele po
  /// pravilu ponavljanja, redom nastanka. Kad je [ignoreBackoff] true
  /// (npr. soba se upravo uspesno osvezila, pa znamo da se veza vratila),
  /// pokusava sve `pending` operacije odmah bez cekanja pauze. Vraca broj
  /// operacija koje su resene u ovom prolazu (poslate ili odbijene) — po
  /// njemu pozivalac zna da osvezi sobu. Vraca 0 kad nema sta da se posalje
  /// ili je drugi prolaz vec u toku; ne baca (tehnicki kvar ostavlja
  /// operaciju u redu).
  Future<int> flushFor(UserId userId, {bool ignoreBackoff = false}) async {
    if (_flushing) return 0;
    _flushing = true;
    try {
      final operations = await _store.outboxForUser(userId);
      var resolved = 0;
      for (final operation in operations) {
        final now = _clock();
        final due = ignoreBackoff
            ? operation.status == OutboxStatus.pending
            : isOutboxDue(operation, now);
        if (!due) continue;
        if (_currentUser() != userId) break;
        final outcome = await _attempt(operation, now);
        if (outcome == _AttemptOutcome.retryLater) break;
        resolved++;
      }
      if (resolved > 0) _resolved.add(resolved);
      return resolved;
    } on Exception {
      // Port nije dostupan (kvar baze): sledeci prolaz ce pokusati ponovo.
      return 0;
    } finally {
      _flushing = false;
    }
  }

  /// Zatvara tok rezolucija (kraj aplikacije u produkciji, teardown u testu).
  Future<void> dispose() => _resolved.close();

  Future<_AttemptOutcome> _attempt(
    PendingOperation operation,
    DateTime at,
  ) async {
    await _store.recordAttempt(operation.idempotencyKey, at);

    final Song? song;
    final ProposalId? proposalId;
    switch (operation.kind) {
      case OutboxKind.proposeSong:
        song = songFromProposePayload(operation.payloadJson);
        proposalId = null;
      case OutboxKind.withdrawProposal ||
          OutboxKind.removeProposal ||
          OutboxKind.markPlayed:
        song = null;
        proposalId = proposalIdFromPayload(operation.payloadJson);
    }
    if (song == null && proposalId == null) {
      // Ostecen payload se ne moze poslati: tretira se kao odbijena
      // operacija sa razlogom, da ne stoji zauvek u redu.
      await _store.markRejected(
        idempotencyKey: operation.idempotencyKey,
        code: ErrorCodes.badRequest,
        dataJson: '{}',
      );
      return _AttemptOutcome.rejected;
    }

    try {
      switch (operation.kind) {
        case OutboxKind.proposeSong:
          await _repository.propose(
            roomId: operation.roomId,
            song: song!,
            proposedBy: operation.userId,
            idempotencyKey: operation.idempotencyKey,
          );
        case OutboxKind.withdrawProposal ||
            OutboxKind.removeProposal ||
            OutboxKind.markPlayed:
          await _repository.changeProposal(
            operation.kind,
            roomId: operation.roomId,
            proposalId: proposalId!,
            idempotencyKey: operation.idempotencyKey,
          );
      }
      await _store.markSent(operation.idempotencyKey);
      return _AttemptOutcome.sent;
    } on ServerRejected catch (rejected) {
      if (isSessionRejection(rejected.error)) {
        return _AttemptOutcome.retryLater;
      }
      await _store.markRejected(
        idempotencyKey: operation.idempotencyKey,
        code: rejected.error.code,
        dataJson: jsonEncode(rejected.error.data),
      );
      return _AttemptOutcome.rejected;
    } on Exception {
      return _AttemptOutcome.retryLater;
    }
  }
}

enum _AttemptOutcome { sent, rejected, retryLater }
