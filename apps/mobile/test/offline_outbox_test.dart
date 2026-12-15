// Red operacija u mobilnoj (KT3 celina 3): predlog bez mreze odmah je
// vidljiv kao „Ceka slanje" i preživljava gasenje aplikacije; kad se veza
// vrati, red se sam posalje, kartica nestaje a soba se osvezi sa servera;
// povlacenje bez mreze ceka u redu i detalj to pokazuje.
//
// Store je lažni u memoriji (`fake_offline_store.dart`); pravu drift bazu
// pokriva `offline_store_test.dart` — ovde se proverava ožičenje ekrana,
// routera i syncera.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_domain/radioroom_domain.dart';
import 'package:radioroom_mobile/data/demo_room.dart';
import 'package:radioroom_mobile/data/fake_proposal_repository.dart';
import 'package:radioroom_mobile/main.dart';
import 'package:radioroom_mobile/outbox_auto_sync.dart';
import 'package:radioroom_mobile/router.dart';

import 'fake_auth_repository.dart';
import 'fake_offline_store.dart';

const _delay = Duration(milliseconds: 10);
final _now = DateTime.utc(2026, 12, 12, 20);
const _user = UserId('u1');

Future<void> _pumpApp(
  WidgetTester tester, {
  required FakeProposalRepository repository,
  required FakeOfflineStore store,
  required String location,
  OutboxSyncer? syncer,
}) async {
  final auth = await authenticatedBloc();
  final router = createRouter(
    repository: repository,
    authBloc: auth,
    offlineStore: store,
    outboxSyncer: syncer,
  )..go(location);
  await tester.pumpWidget(
    RadioRoomApp(router: router, authBloc: auth, offlineStore: store),
  );
  await tester.pump();
  await tester.pump(_delay);
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() condition, {
  int maxTries = 40,
}) async {
  for (var i = 0; i < maxTries && !condition(); i++) {
    await tester.pump(_delay);
    await tester.pump();
  }
  expect(condition(), isTrue, reason: 'uslov nije ispunjen posle pumpova');
}

FakeOfflineStore _cachedStore(DateTime now) {
  final snapshot = demoRoom(now);
  return FakeOfflineStore(
    rooms: [snapshot.room],
    snapshots: {
      demoRoomId: CachedRoomSnapshot(snapshot: snapshot, refreshedAt: now),
    },
  );
}

void main() {
  testWidgets('bez mreze: predlog iz pretrage ide u red i prikazuje se kao Čeka slanje', (
    tester,
  ) async {
    final store = _cachedStore(_now);
    final repository = FakeProposalRepository(clock: () => _now, delay: _delay)
      ..failNext = true;
    final syncer = OutboxSyncer(
      repository: repository,
      store: store,
      currentUser: () => _user,
      clock: () => _now,
    );
    addTearDown(syncer.dispose);

    await _pumpApp(
      tester,
      repository: repository,
      store: store,
      syncer: syncer,
      location: '/soba/r1',
    );
    await tester.pump(_delay);
    await tester.pump();
    expect(find.textContaining('Nema veze sa serverom'), findsOneWidget);

    await tester.tap(find.text('Pretraga'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Pretraži pesme'),
      'pressure',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Predloži').first);
    await tester.pump();
    await tester.pump();

    // Poruka da je predlog sacuvan i vraca se na Glasaj.
    expect(find.textContaining('predlog je sačuvan'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Pretraži pesme'), findsNothing);

    // Kartica u redu je odmah vidljiva; snimak sobe je nepromenjen.
    expect(find.textContaining('Čeka slanje'), findsWidgets);
    expect(find.text('Under Pressure'), findsWidgets);
    final outbox = store.outboxNow;
    expect(outbox, hasLength(1));
    expect(outbox.single.kind, OutboxKind.proposeSong);
    expect(outbox.single.status, OutboxStatus.pending);
    expect(outbox.single.userId, _user);
    expect(outbox.single.roomId, demoRoomId);
    expect(outbox.single.idempotencyKey, isNotEmpty);
    expect(
      songFromProposePayload(outbox.single.payloadJson)?.title,
      'Under Pressure',
    );
    // Predlog jos nije na serveru (nije dodat u snimak iz baze).
    expect(
      store
          .snapshotFor(demoRoomId)!
          .snapshot
          .proposals
          .any((p) => p.song.title == 'Under Pressure'),
      isFalse,
    );
  });

  testWidgets('posle gasenja: red sacuvan u bazi se sam posalje kad server radi', (
    tester,
  ) async {
    final store = _cachedStore(_now);
    await store.enqueue(
      PendingOperation(
        idempotencyKey: 'kljuc-1',
        userId: _user,
        roomId: demoRoomId,
        kind: OutboxKind.proposeSong,
        payloadJson: proposeSongPayload(
          const Song(title: 'Under Pressure', artist: 'Queen'),
        ),
        createdAt: _now,
      ),
    );
    final repository = FakeProposalRepository(clock: () => _now, delay: _delay);
    final syncer = OutboxSyncer(
      repository: repository,
      store: store,
      currentUser: () => _user,
      clock: () => _now,
    );
    addTearDown(syncer.dispose);

    await _pumpApp(
      tester,
      repository: repository,
      store: store,
      syncer: syncer,
      location: '/soba/r1',
    );

    // Slanje krece bez akcije korisnika (uspesno osvezavanje sobe -> flush).
    await _pumpUntil(
      tester,
      () =>
          store.outboxNow.isEmpty &&
          store
              .snapshotFor(demoRoomId)!
              .snapshot
              .proposals
              .any((p) => p.song.title == 'Under Pressure'),
    );

    // Kartica „Ceka slanje" je nestala, indikator je svez, predlog je u snimku.
    expect(find.textContaining('Čeka slanje'), findsNothing);
    expect(find.textContaining('Osveženo'), findsOneWidget);
    expect(find.textContaining('Nema veze'), findsNothing);
  });

  testWidgets('bez mreze: povlacenje iz detalja ceka u redu, detalj pokazuje Čeka slanje', (
    tester,
  ) async {
    final store = _cachedStore(_now);
    final repository = FakeProposalRepository(clock: () => _now, delay: _delay)
      ..failNext = true;
    final syncer = OutboxSyncer(
      repository: repository,
      store: store,
      currentUser: () => _user,
      clock: () => _now,
    );
    addTearDown(syncer.dispose);

    // p5 (Mesečina) je anin predlog u stanju `proposed` — moze da se povuce.
    await _pumpApp(
      tester,
      repository: repository,
      store: store,
      syncer: syncer,
      location: '/soba/r1/predlog/p5',
    );
    await tester.pump(_delay);
    await tester.pump();
    expect(find.text('Povuci predlog'), findsOneWidget);

    await tester.tap(find.text('Povuci predlog'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Povući „Mesečina“?'), findsOneWidget);
    await tester.tap(find.text('Povuci'));
    await tester.pump();
    await tester.pump();
    await tester.pumpAndSettle();

    final outbox = store.outboxNow;
    expect(outbox, hasLength(1));
    expect(outbox.single.kind, OutboxKind.withdrawProposal);
    expect(outbox.single.status, OutboxStatus.pending);
    expect(
      proposalIdFromWithdrawPayload(outbox.single.payloadJson),
      const ProposalId('p5'),
    );
    // Dugme je sklonjeno (ista operacija se ne salje dvaput), a red pise.
    expect(find.text('Povuci predlog'), findsNothing);
    expect(find.text('Čeka slanje'), findsOneWidget);
    expect(find.text('Mesečina'), findsOneWidget);
  });

  testWidgets('prijava/pokretanje: OutboxAutoSync odmah pokrene slanje reda', (
    tester,
  ) async {
    final store = _cachedStore(_now);
    await store.enqueue(
      PendingOperation(
        idempotencyKey: 'kljuc-1',
        userId: _user,
        roomId: demoRoomId,
        kind: OutboxKind.proposeSong,
        payloadJson: proposeSongPayload(
          const Song(title: 'Under Pressure', artist: 'Queen'),
        ),
        createdAt: _now,
      ),
    );
    final repository = FakeProposalRepository(clock: () => _now, delay: _delay);
    final syncer = OutboxSyncer(
      repository: repository,
      store: store,
      currentUser: () => _user,
      clock: () => _now,
    );
    addTearDown(syncer.dispose);
    final auth = await authenticatedBloc();

    await tester.pumpWidget(
      OutboxAutoSync(
        authBloc: auth,
        syncer: syncer,
        child: const SizedBox.shrink(),
      ),
    );
    await _pumpUntil(tester, () => store.outboxNow.isEmpty);
    // Skini stablo da se tajmer ugasi pre kraja testa.
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
