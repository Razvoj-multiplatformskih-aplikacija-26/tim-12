// Ekran glavnog toka: sva 4 stanja (ucitavanje / greska / prazno / podaci).
//
// Ekran dobija SVOJU implementaciju porta iz testa, a ne lazni repozitorijum
// aplikacije — to je proba odbrane "zamena porta bez izmene ekrana": isti
// ekran radi nad bilo kojom implementacijom `ProposalRepository`.
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_domain/radioroom_domain.dart';
import 'package:radioroom_mobile/data/demo_room.dart';
import 'package:radioroom_mobile/room/room_shell.dart';

const _delay = Duration(milliseconds: 100);
final _now = DateTime(2026, 10, 31, 20);

/// Port iz testa: vraca zadati snimak (ili prazan), sa kasnjenjem i
/// jednokratnom greskom.
final class _TestRepository implements ProposalRepository {
  _TestRepository({required this.snapshot});

  RoomSnapshot snapshot;
  bool failNext = false;

  @override
  Future<RoomSnapshot> loadRoom(RoomId roomId) async {
    await Future<void>.delayed(_delay);
    if (failNext) {
      failNext = false;
      throw Exception('test');
    }
    return snapshot;
  }

  @override
  Future<Proposal> propose({
    required RoomId roomId,
    required Song song,
    required UserId proposedBy,
    String? idempotencyKey,
  }) => throw UnimplementedError();

  @override
  Future<Vote> vote({
    required RoundId roundId,
    required ProposalId proposalId,
    required UserId voterId,
  }) => throw UnimplementedError();

  @override
  Future<List<Room>> loadRooms() => throw UnimplementedError();

  @override
  Future<Proposal> removeProposal({
    required RoomId roomId,
    required ProposalId proposalId,
    String? idempotencyKey,
  }) => throw UnimplementedError();

  @override
  Future<Proposal> withdrawProposal({
    required RoomId roomId,
    required ProposalId proposalId,
    String? idempotencyKey,
  }) => throw UnimplementedError();

  @override
  Future<Proposal> markPlayed({
    required RoomId roomId,
    required ProposalId proposalId,
    String? idempotencyKey,
  }) => throw UnimplementedError();

  @override
  Future<Room> closeRoom({required RoomId roomId}) =>
      throw UnimplementedError();

  @override
  Future<Room> createRoom({required String name, required UserId hostId}) =>
      throw UnimplementedError();
}

RoomSnapshot _empty() {
  final full = demoRoom(_now);
  return RoomSnapshot(
    room: full.room,
    round: full.round,
    proposals: const [],
    votes: const [],
  );
}

Future<void> _pumpScreen(WidgetTester tester, _TestRepository repo) =>
    tester.pumpWidget(
      MaterialApp(
        home: BlocProvider(
          create: (_) => ProposalListBloc(
            repository: repo,
            roomId: demoRoomId,
            currentUser: demoUser,
            clock: () => _now,
          )..add(const ProposalsRequested()),
          // Lista zivi u skoljkci sobe (Glasaj tab); FAB i bar stizu odatle.
          child: const RoomShell(
            roomId: demoRoomId,
            currentUser: demoUser,
          ),
        ),
      ),
    );

void main() {
  testWidgets('ucitavanje, pa podaci sa brojem glasova', (tester) async {
    await _pumpScreen(tester, _TestRepository(snapshot: demoRoom(_now)));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pump(_delay);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Petak u Studentskom'), findsOneWidget);
    expect(find.text('Fuego'), findsOneWidget);
    // Fuego (p1) ima 2 glasa u demo podacima.
    final fuego = find.ancestor(
      of: find.text('Fuego'),
      matching: find.byType(ListTile),
    );
    expect(
      find.descendant(of: fuego, matching: find.text('2')),
      findsOneWidget,
    );
  });

  testWidgets('prazna soba: prazan prikaz i dugme za predlog', (
    tester,
  ) async {
    await _pumpScreen(tester, _TestRepository(snapshot: _empty()));
    await tester.pump(_delay);
    expect(find.text('Još nema predloga — budi prvi!'), findsOneWidget);
    expect(find.text('Predloži pesmu'), findsOneWidget);
  });

  testWidgets('greska, pa "Pokušaj ponovo" oporavlja', (tester) async {
    final repo = _TestRepository(snapshot: demoRoom(_now))..failNext = true;
    await _pumpScreen(tester, repo);
    await tester.pump(_delay);
    expect(find.text('Pokušaj ponovo'), findsOneWidget);
    expect(find.text('Predloži pesmu'), findsNothing);

    await tester.tap(find.text('Pokušaj ponovo'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    await tester.pump(_delay);
    expect(find.text('Fuego'), findsOneWidget);
  });

  testWidgets('bez okidaca greske nema stavke menija', (tester) async {
    await _pumpScreen(tester, _TestRepository(snapshot: demoRoom(_now)));
    await tester.pump(_delay);
    expect(find.byType(PopupMenuButton<void>), findsNothing);
  });

  testWidgets('oznaka tekuceg korisnika: ikonica bez teksta, samo na svojim', (
    tester,
  ) async {
    await _pumpScreen(tester, _TestRepository(snapshot: demoRoom(_now)));
    await tester.pump(_delay);
    // p5 (predlozena) ceka u sklopljenoj sekciji na dnu — prvo skroluj,
    // dovedi u sredinu (tap na delimicno vidljiv red vara hit-test).
    final waitingHeader = find.textContaining('Na čekanju');
    await tester.scrollUntilVisible(
      waitingHeader,
      200,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.ensureVisible(waitingHeader);
    await tester.pumpAndSettle();
    await tester.tap(waitingHeader);
    await tester.pumpAndSettle();
    // u1 u demo podacima: p3 (u glasanju) i p5 (predlozena) nose ikonicu.
    for (final title in ['Đurđevdan', 'Mesečina']) {
      final tile = find.ancestor(
        of: find.text(title),
        matching: find.byType(ListTile),
      );
      expect(
        find.descendant(of: tile, matching: find.byIcon(Icons.person)),
        findsOneWidget,
      );
    }
    expect(find.byIcon(Icons.person), findsNWidgets(2));
  });

  testWidgets('redni broj po glasovima, crtica za cekanje', (tester) async {
    await _pumpScreen(tester, _TestRepository(snapshot: demoRoom(_now)));
    await tester.pump(_delay);
    // Fuego (2 glasa) prvi, Mr. Brightside (1 glas) drugi.
    for (final (title, ordinal) in [('Fuego', '1'), ('Mr. Brightside', '2')]) {
      final tile = find.ancestor(
        of: find.text(title),
        matching: find.byType(ListTile),
      );
      expect(
        find.descendant(of: tile, matching: find.text(ordinal)),
        findsOneWidget,
      );
    }
    // Mesečina ceka: skroluj do sekcije, dovedi u sredinu, rasklopi.
    final waitingHeader = find.textContaining('Na čekanju');
    await tester.scrollUntilVisible(
      waitingHeader,
      200,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.ensureVisible(waitingHeader);
    await tester.pumpAndSettle();
    await tester.tap(waitingHeader);
    await tester.pumpAndSettle();
    final waiting = find.ancestor(
      of: find.text('Mesečina'),
      matching: find.byType(ListTile),
    );
    expect(
      find.descendant(of: waiting, matching: find.text('–')),
      findsOneWidget,
    );
  });
}
