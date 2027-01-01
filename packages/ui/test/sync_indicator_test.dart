// SyncIndicator (KT3): sveze stanje sa vremenom, zastarelo sa razlogom
// i vremenom poslednjih podataka, i pocetno povezano stanje.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:radioroom_ui/radioroom_ui.dart';

Widget _host(Widget child) => MaterialApp(home: Scaffold(body: child));

void main() {
  testWidgets('sveze: pokazuje vreme osvezavanja', (tester) async {
    await tester.pumpWidget(
      _host(SyncIndicator(refreshedAt: DateTime.utc(2026, 12, 12, 21, 5))),
    );
    final local = DateTime.utc(2026, 12, 12, 21, 5).toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    expect(find.text('Osveženo u $hh:$mm'), findsOneWidget);
    expect(find.byIcon(Icons.cloud_done_outlined), findsOneWidget);
  });

  testWidgets('citac ekrana cuje tekst jednom', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_host(const SyncIndicator(refreshedAt: null)));
    expect(find.bySemanticsLabel('Povezano'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('zastarelo: razlog i vreme poslednjih podataka', (tester) async {
    await tester.pumpWidget(
      _host(
        SyncIndicator(
          refreshedAt: DateTime.utc(2026, 12, 12, 21, 5),
          failureText: 'Nema veze sa serverom',
        ),
      ),
    );
    final local = DateTime.utc(2026, 12, 12, 21, 5).toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    expect(find.textContaining('Nema veze sa serverom'), findsOneWidget);
    expect(find.textContaining('od $hh:$mm'), findsOneWidget);
    expect(find.byIcon(Icons.wifi_off), findsOneWidget);
  });

  testWidgets('zastarelo bez vremena: samo razlog', (tester) async {
    await tester.pumpWidget(
      _host(const SyncIndicator(refreshedAt: null, failureText: 'Server odbio')),
    );
    expect(find.text('Server odbio'), findsOneWidget);
  });

  testWidgets('bez vremena i bez greske: povezano', (tester) async {
    await tester.pumpWidget(_host(const SyncIndicator(refreshedAt: null)));
    expect(find.text('Povezano'), findsOneWidget);
  });
}
