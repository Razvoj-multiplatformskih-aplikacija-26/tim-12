// Kes u mobilnoj (KT3 celina 2): hladan start bez mreze crta iz lokalne
// baze uz indikator, svezi odgovor se upisuje u kes, a odjava kes brise —
// red operacija ostaje.
//
// Store je lažni u memoriji (`fake_offline_store.dart`); pravu drift bazu
// pokriva `offline_store_test.dart` — ovde se proverava ožičenje ekrana
// i Bloc-ova kroz ruter.
import 'package:flutter_test/flutter_test.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_domain/radioroom_domain.dart';
import 'package:radioroom_mobile/data/demo_room.dart';
import 'package:radioroom_mobile/data/fake_proposal_repository.dart';
import 'package:radioroom_mobile/main.dart';
import 'package:radioroom_mobile/router.dart';

import 'fake_auth_repository.dart';
import 'fake_offline_store.dart';

const _delay = Duration(milliseconds: 10);
final _now = DateTime.utc(2026, 12, 12, 20);

Future<void> _pumpApp(
  WidgetTester tester, {
  required FakeProposalRepository repository,
  required FakeOfflineStore store,
  required String location,
}) async {
  final auth = await authenticatedBloc();
  final router = createRouter(
    repository: repository,
    authBloc: auth,
    offlineStore: store,
  )..go(location);
  await tester.pumpWidget(
    RadioRoomApp(router: router, authBloc: auth, offlineStore: store),
  );
  await tester.pump();
  await tester.pump(_delay);
}

void main() {
  testWidgets('bez mreze: soba crta iz kesa uz indikator razloga', (tester) async {
    final snapshot = demoRoom(_now);
    final store = FakeOfflineStore(
      rooms: [snapshot.room],
      snapshots: {
        demoRoomId: CachedRoomSnapshot(snapshot: snapshot, refreshedAt: _now),
      },
    );
    final repository = FakeProposalRepository(clock: () => _now, delay: _delay)
      ..failNext = true;

    await _pumpApp(tester, repository: repository, store: store, location: '/soba/r1');
    await tester.pump(_delay);
    await tester.pump();

    // Kes je tu: predlozi se vide iako je prvi zahtev pao, uz razlog.
    expect(find.text('Fuego'), findsWidgets);
    expect(find.textContaining('Nema veze sa serverom'), findsOneWidget);
  });

  testWidgets('otvorena soba sama primeti prekid i povratak veze', (tester) async {
    final repository = FakeProposalRepository(clock: () => _now, delay: _delay);
    await _pumpApp(
      tester,
      repository: repository,
      store: FakeOfflineStore(),
      location: '/soba/r1',
    );
    await tester.pump(_delay);
    await tester.pump();
    expect(find.textContaining('Osveženo u'), findsOneWidget);

    repository.failNext = true;
    await tester.pump(const Duration(seconds: 30));
    await tester.pump(_delay);
    await tester.pump();
    expect(find.textContaining('Nema veze sa serverom'), findsOneWidget);
    expect(find.text('Fuego'), findsWidgets);

    await tester.pump(const Duration(seconds: 30));
    await tester.pump(_delay);
    await tester.pump();
    expect(find.textContaining('Nema veze sa serverom'), findsNothing);
    expect(find.textContaining('Osveženo u'), findsOneWidget);
  });

  testWidgets('svez odgovor sa servera se upise u kes', (tester) async {
    final store = FakeOfflineStore();
    final repository = FakeProposalRepository(clock: () => _now, delay: _delay);

    await _pumpApp(tester, repository: repository, store: store, location: '/soba/r1');
    await tester.pump(_delay);
    await tester.pump();

    final cached = await store.readRoom(demoRoomId);
    expect(cached, isNotNull);
    expect(cached!.snapshot.room.id, demoRoomId);
    expect(cached.snapshot.proposals, isNotEmpty);
  });

  testWidgets('odjava brise kes, red operacija ostaje', (tester) async {
    final snapshot = demoRoom(_now);
    final store = FakeOfflineStore(
      rooms: [snapshot.room],
      snapshots: {
        demoRoomId: CachedRoomSnapshot(snapshot: snapshot, refreshedAt: _now),
      },
      outbox: [
        PendingOperation(
          idempotencyKey: 'poruka-1',
          userId: const UserId('u1'),
          roomId: demoRoomId,
          kind: OutboxKind.proposeSong,
          payloadJson: '{"song":{"title":"X","artist":"Y"}}',
          createdAt: _now,
        ),
      ],
    );
    final repository = FakeProposalRepository(clock: () => _now, delay: _delay);

    await _pumpApp(tester, repository: repository, store: store, location: '/sobe');
    // Doslovna odjava iz UI toka.
    final auth = tester.widget<RadioRoomApp>(find.byType(RadioRoomApp)).authBloc;
    auth.add(const LogoutRequested());
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 20));
    }

    // Sinhroni pristup laznom store-u: `await stream.first` unutar
    // FakeAsync zone posle odjave ume da visi na otkazivanju pretplate.
    expect(store.snapshotFor(demoRoomId), isNull);
    expect(store.roomsNow, isEmpty);
    expect(store.outboxNow, hasLength(1));
  });
}
