// Sukob na ekranu (KT3, stavka 3): host bez mreze oznaci pesmu kao
// pustenu, moderator je u medjuvremenu ukloni, server odbije hosta — on
// saznaje razlog na bilo kom ekranu i posle ponovnog pokretanja.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_contract/radioroom_contract.dart';
import 'package:radioroom_domain/radioroom_domain.dart';
import 'package:radioroom_mobile/data/demo_room.dart';
import 'package:radioroom_mobile/data/fake_proposal_repository.dart';
import 'package:radioroom_mobile/main.dart';
import 'package:radioroom_mobile/router.dart';

import 'fake_auth_repository.dart';
import 'fake_offline_store.dart';

const _delay = Duration(milliseconds: 10);
final _now = DateTime.utc(2026, 12, 12, 20);
const _title = '„Seven Nation Army“ nije označena kao puštena.';

FakeOfflineStore _store({List<PendingOperation> outbox = const []}) {
  final snapshot = demoRoom(_now);
  return FakeOfflineStore(
    rooms: [snapshot.room],
    snapshots: {
      demoRoomId: CachedRoomSnapshot(snapshot: snapshot, refreshedAt: _now),
    },
    outbox: outbox,
  );
}

PendingOperation _rejectedPlayed(String key) => PendingOperation(
  idempotencyKey: key,
  userId: const UserId('h1'),
  roomId: demoRoomId,
  kind: OutboxKind.markPlayed,
  payloadJson: proposalChangePayload(const ProposalId('p7')),
  createdAt: _now,
  status: OutboxStatus.rejected,
  rejectionCode: ErrorCodes.proposalNotPlayable,
  rejectionDataJson: '{"proposalId":"p7","status":"removed"}',
);

Future<void> _pumpApp(
  WidgetTester tester, {
  required FakeProposalRepository repository,
  required FakeOfflineStore store,
  required String location,
  String username = 'luka',
  OutboxSyncer? syncer,
}) async {
  final auth = await authenticatedBloc(username: username);
  final router = createRouter(
    repository: repository,
    authBloc: auth,
    offlineStore: store,
    outboxSyncer: syncer,
  )..go(location);
  await tester.pumpWidget(
    RadioRoomApp(router: router, authBloc: auth, offlineStore: store),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('host bez mreze oznaci pustenu, server odbije: poruka i U redu', (
    tester,
  ) async {
    final store = _store();
    final repository = FakeProposalRepository(clock: () => _now, delay: _delay)
      ..failNext = true;
    final syncer = OutboxSyncer(
      repository: repository,
      store: store,
      currentUser: () => const UserId('h1'),
      clock: () => _now,
    );
    addTearDown(syncer.dispose);
    await _pumpApp(
      tester,
      repository: repository,
      store: store,
      syncer: syncer,
      location: '/soba/r1/predlog/p7',
    );

    await tester.tap(find.text('Označi kao puštenu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Puštena je'));
    await tester.pumpAndSettle();
    expect(store.outboxNow.single.kind, OutboxKind.markPlayed);
    expect(find.text('Čeka slanje'), findsOneWidget);
    expect(find.text('Označi kao puštenu'), findsNothing);

    // Moderator je pesmu uklonio pre nego sto se veza vratila.
    await tester.runAsync(
      () => repository.removeProposal(
        roomId: demoRoomId,
        proposalId: const ProposalId('p7'),
      ),
    );
    repository
      ..failNextRejected = true
      ..rejectionReason = const ApiError(
        code: ErrorCodes.proposalNotPlayable,
        data: {'proposalId': 'p7', 'status': 'removed'},
      );
    final flush = syncer.flushFor(const UserId('h1'));
    await tester.pumpAndSettle(_delay);
    await flush;
    await tester.pumpAndSettle();

    expect(find.text(_title), findsOneWidget);
    expect(find.textContaining('u međuvremenu uklonjena'), findsOneWidget);
    expect(find.text('Čeka slanje'), findsNothing);
    // Ekran je na stanju servera: nema vise sta da se pusti.
    expect(find.text('Označi kao puštenu'), findsNothing);

    await tester.tap(find.text('U redu'));
    await tester.pumpAndSettle();
    expect(find.text(_title), findsNothing);
    expect(store.outboxNow, isEmpty);
  });

  testWidgets('posle ponovnog pokretanja, na drugom ekranu, jedna po jedna', (
    tester,
  ) async {
    final store = _store(
      outbox: [_rejectedPlayed('k1'), _rejectedPlayed('k2')],
    );
    await _pumpApp(
      tester,
      repository: FakeProposalRepository(clock: () => _now, delay: _delay),
      store: store,
      location: '/sobe',
    );

    expect(find.text(_title), findsOneWidget);
    expect(find.textContaining('(još 1)'), findsOneWidget);

    await tester.tap(find.text('U redu'));
    await tester.pumpAndSettle();
    expect(store.outboxNow.single.idempotencyKey, 'k2');
    expect(find.text(_title), findsOneWidget);
    expect(find.textContaining('(još'), findsNothing);
  });

  testWidgets('drugi korisnik na istom uredjaju ne vidi tudje odbijanje', (
    tester,
  ) async {
    final store = _store(outbox: [_rejectedPlayed('k1')]);
    await _pumpApp(
      tester,
      username: 'ana',
      repository: FakeProposalRepository(clock: () => _now, delay: _delay),
      store: store,
      location: '/sobe',
    );

    expect(find.text('U redu'), findsNothing);
    expect(store.outboxNow, hasLength(1));
  });

  testWidgets('dugmad po ulozi: pusta host sobe, uklanja moderator', (
    tester,
  ) async {
    for (final (user, played, remove) in [
      ('luka', findsOneWidget, findsNothing),
      ('moderator', findsNothing, findsOneWidget),
      ('ana', findsNothing, findsNothing),
    ]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await _pumpApp(
        tester,
        username: user,
        repository: FakeProposalRepository(clock: () => _now, delay: _delay),
        store: _store(),
        location: '/soba/r1/predlog/p7',
      );
      expect(find.text('Označi kao puštenu'), played, reason: user);
      expect(find.text('Ukloni predlog'), remove, reason: user);
    }
  });
}
