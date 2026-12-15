// Odjava (KT3, stavka 4): neposlate izmene se ne brisu tiho, a lista soba
// ne uvodi korisnika u sobu koju je otvorio drugi host.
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

PendingOperation _op(String user) => PendingOperation(
  idempotencyKey: 'k-$user',
  userId: UserId(user),
  roomId: demoRoomId,
  kind: OutboxKind.withdrawProposal,
  payloadJson: proposalChangePayload(const ProposalId('p5')),
  createdAt: _now,
);

Future<AuthBloc> _pumpRooms(
  WidgetTester tester, {
  required FakeOfflineStore store,
  FakeProposalRepository? repository,
}) async {
  final auth = await authenticatedBloc();
  final router = createRouter(
    repository:
        repository ?? FakeProposalRepository(clock: () => _now, delay: _delay),
    authBloc: auth,
    offlineStore: store,
  )..go('/sobe');
  await tester.pumpWidget(
    RadioRoomApp(router: router, authBloc: auth, offlineStore: store),
  );
  await tester.pumpAndSettle();
  return auth;
}

void main() {
  testWidgets('neposlate izmene: odjava pita, Otkaži ostavlja prijavu', (
    tester,
  ) async {
    final store = FakeOfflineStore(outbox: [_op('u1')]);
    final auth = await _pumpRooms(tester, store: store);

    await tester.tap(find.byTooltip('Odjavi se'));
    await tester.pumpAndSettle();
    expect(find.textContaining('čekaju slanje: 1.'), findsOneWidget);
    await tester.tap(find.text('Otkaži'));
    await tester.pumpAndSettle();
    expect(auth.state, isA<Authenticated>());

    await tester.tap(find.byTooltip('Odjavi se'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Odjavi se'));
    await tester.pumpAndSettle();
    expect(auth.state, isA<Unauthenticated>());
    expect(store.outboxNow, hasLength(1));
    expect(store.roomsNow, isEmpty);
  });

  testWidgets('tudje neposlate izmene ne traze potvrdu', (tester) async {
    final store = FakeOfflineStore(outbox: [_op('u2')]);
    final auth = await _pumpRooms(tester, store: store);

    await tester.tap(find.byTooltip('Odjavi se'));
    await tester.pumpAndSettle();
    expect(auth.state, isA<Unauthenticated>());
  });

  testWidgets('drugi host otvori sobu: korisnik ostaje na listi', (
    tester,
  ) async {
    final repository = FakeProposalRepository(clock: () => _now, delay: _delay);
    await _pumpRooms(
      tester,
      store: FakeOfflineStore(),
      repository: repository,
    );
    await tester.runAsync(
      () => repository.createRoom(name: 'Tudja', hostId: const UserId('h2')),
    );

    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Odjavi se'), findsOneWidget);
    await tester.tap(find.text('Pridruži se'));
    await tester.pumpAndSettle();
    expect(find.text('Tudja'), findsOneWidget);
  });
}
