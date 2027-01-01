// Brisanje naloga iz aplikacije (KT4): potvrda, ishod na ekranu i podaci na
// uredjaju.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_domain/radioroom_domain.dart';
import 'package:radioroom_mobile/data/demo_room.dart';
import 'package:radioroom_mobile/data/fake_proposal_repository.dart';
import 'package:radioroom_mobile/main.dart';
import 'package:radioroom_mobile/router.dart';

import 'fake_auth_repository.dart';
import 'fake_offline_store.dart';

final _now = DateTime.utc(2027, 1, 2, 20);

PendingOperation _op(String user) => PendingOperation(
  idempotencyKey: 'k-$user',
  userId: UserId(user),
  roomId: demoRoomId,
  kind: OutboxKind.withdrawProposal,
  payloadJson: proposalChangePayload(const ProposalId('p5')),
  createdAt: _now,
);

typedef _App = ({
  AuthBloc auth,
  FakeAuthRepository repository,
  FakeTokenStore tokens,
});

Future<_App> _pump(
  WidgetTester tester, {
  required FakeOfflineStore store,
  String username = 'ana',
  bool offline = false,
}) async {
  final repository = FakeAuthRepository();
  final tokens = FakeTokenStore();
  final auth = await authenticatedBloc(
    repository: repository,
    store: tokens,
    username: username,
  );
  final rooms = FakeProposalRepository(
    clock: () => _now,
    delay: const Duration(milliseconds: 10),
  );
  if (offline) rooms.failNext = true;
  final router = createRouter(
    repository: rooms,
    authBloc: auth,
    offlineStore: store,
  )..go('/sobe');
  await tester.pumpWidget(
    RadioRoomApp(router: router, authBloc: auth, offlineStore: store),
  );
  await tester.pumpAndSettle();
  return (auth: auth, repository: repository, tokens: tokens);
}

Future<void> _openDialog(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Nalog'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Obriši nalog'));
  await tester.pumpAndSettle();
}

Future<void> _confirm(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(FilledButton, 'Obriši nalog'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Otkaži ne šalje ništa', (tester) async {
    final app = await _pump(tester, store: FakeOfflineStore());

    await _openDialog(tester);
    expect(find.textContaining('ne može da se poništi'), findsOneWidget);
    await tester.tap(find.text('Otkaži'));
    await tester.pumpAndSettle();

    expect(app.repository.deleteCalls, 0);
    expect(app.auth.state, isA<Authenticated>());
  });

  testWidgets('potvrda briše nalog i podatke sa uređaja, tuđ red ostaje', (
    tester,
  ) async {
    final store = FakeOfflineStore(outbox: [_op('u1'), _op('u2')]);
    final app = await _pump(tester, store: store);
    expect(store.roomsNow, isNotEmpty);

    await _openDialog(tester);
    expect(find.textContaining('čekaju slanje (1)'), findsOneWidget);
    await _confirm(tester);

    expect(app.repository.deleteCalls, 1);
    expect(find.text('Tvoj nalog je obrisan.'), findsOneWidget);
    expect(app.tokens.token, isNull);
    expect(store.roomsNow, isEmpty);
    expect(store.outboxNow.map((op) => op.userId.value), ['u2']);
  });

  testWidgets('bez mreže: nalog ostaje, korisnik je prijavljen i vidi razlog', (
    tester,
  ) async {
    final store = FakeOfflineStore(outbox: [_op('u1')]);
    final app = await _pump(tester, store: store);
    app.repository.deleteError = Exception('mreza');

    await _openDialog(tester);
    await _confirm(tester);

    expect(
      find.textContaining('Nalog nije obrisan. Nema veze sa serverom.'),
      findsOneWidget,
    );
    expect(app.auth.state, isA<Authenticated>());
    expect(app.tokens.token, isNotNull);
    expect(store.outboxNow, hasLength(1));

    // Ponovni pokusaj posle povratka mreze uspeva.
    app.repository.deleteError = null;
    await _openDialog(tester);
    await _confirm(tester);
    expect(find.text('Tvoj nalog je obrisan.'), findsOneWidget);
  });

  testWidgets('host vidi da se njegove sobe zatvaraju', (tester) async {
    await _pump(tester, store: FakeOfflineStore(), username: 'luka');

    await _openDialog(tester);

    expect(find.textContaining('Sobe koje vodiš se zatvaraju.'), findsOneWidget);
  });

  testWidgets('uzak telefon bez mreže: dugmad staju uz poruku o vezi', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await _pump(
      tester,
      store: FakeOfflineStore(
        rooms: const [
          Room(id: demoRoomId, name: 'Petak', hostId: UserId('h1')),
        ],
      ),
      offline: true,
    );

    expect(find.textContaining('Nema veze'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.byTooltip('Nalog')).right, lessThanOrEqualTo(360));
  });

  testWidgets('moderator nema brisanje naloga', (tester) async {
    await _pump(tester, store: FakeOfflineStore(), username: 'moderator');

    expect(find.byTooltip('Nalog'), findsNothing);
    expect(find.byTooltip('Odjavi se'), findsOneWidget);
  });
}
