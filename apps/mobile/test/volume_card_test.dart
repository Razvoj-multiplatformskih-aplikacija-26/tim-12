// Jacina zvuka na tabu Trenutno (KT3, stavka 5): od porta do ekrana.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_volume/media_volume.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_mobile/data/fake_proposal_repository.dart';
import 'package:radioroom_mobile/main.dart';
import 'package:radioroom_mobile/router.dart';

import 'fake_auth_repository.dart';

const _delay = Duration(milliseconds: 10);

final class _FakeVolume implements MediaVolumeControl {
  int level = 3;
  bool failNext = false;

  @override
  Future<MediaVolume> read() async {
    if (failNext) {
      failNext = false;
      throw Exception('kvar');
    }
    return MediaVolume(level: level, max: 15);
  }

  @override
  Future<MediaVolume> setLevel(int level) {
    this.level = level;
    return read();
  }
}

Future<void> _openNowTab(
  WidgetTester tester,
  MediaVolumeControl control, {
  String username = 'luka',
}) async {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final auth = await authenticatedBloc(username: username);
  final router = createRouter(
    repository: FakeProposalRepository(delay: _delay),
    authBloc: auth,
    mediaVolume: control,
  )..go('/soba/r1');
  await tester.pumpWidget(RadioRoomApp(router: router, authBloc: auth));
  await tester.pump();
  await tester.pump(_delay);
  await tester.tap(find.text('Trenutno'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('host vidi jacinu i menja je klizacem', (tester) async {
    final volume = _FakeVolume();
    await _openNowTab(tester, volume);
    expect(find.text('Jačina zvuka: 3 od 15'), findsOneWidget);

    await tester.drag(find.byType(Slider), const Offset(700, 0));
    await tester.pumpAndSettle();
    expect(volume.level, 15);
    expect(find.text('Jačina zvuka: 15 od 15'), findsOneWidget);
  });

  testWidgets('povratak u aplikaciju ponovo cita jacinu', (tester) async {
    final volume = _FakeVolume();
    await _openNowTab(tester, volume);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    volume.level = 7;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Jačina zvuka: 7 od 15'), findsOneWidget);
  });

  testWidgets('kvar: poruka i "Pokušaj ponovo"', (tester) async {
    await _openNowTab(tester, _FakeVolume()..failNext = true);
    expect(find.textContaining('nije mogla da se podesi'), findsOneWidget);

    await tester.tap(find.text('Pokušaj ponovo'));
    await tester.pumpAndSettle();
    expect(find.text('Jačina zvuka: 3 od 15'), findsOneWidget);
  });

  testWidgets('platforma bez plugina: aplikacija radi i to kaze', (
    tester,
  ) async {
    // Pravi adapter. Prazan odgovor je ono sto engine vrati kad na kanalu
    // nema nikoga (u widget testu taj odgovor inace ne stize).
    const channel =
        'dev.flutter.pigeon.media_volume.MediaVolumeHostApi.getVolume';
    final messenger = tester.binding.defaultBinaryMessenger
      ..setMockMessageHandler(channel, (_) async => null);
    addTearDown(() => messenger.setMockMessageHandler(channel, null));
    await _openNowTab(tester, PlatformMediaVolume());
    expect(
      find.textContaining('nije dostupno na ovom uređaju'),
      findsOneWidget,
    );
    expect(find.byType(Slider), findsNothing);
    expect(find.textContaining('Glasanje ·'), findsOneWidget);
  });

  testWidgets('slusalac ne vidi jacinu', (tester) async {
    await _openNowTab(tester, _FakeVolume(), username: 'ana');
    expect(find.textContaining('Jačina zvuka'), findsNothing);
  });
}
