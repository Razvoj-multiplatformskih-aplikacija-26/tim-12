// Mesto sastavljanja aplikacije: jedino mesto koje zna koja implementacija
// porta se koristi.
//
// HTTP port: isti Bloc i ekrani, podaci stizu sa servera. Lazni
// repozitorijum ostaje u `data/` za demo bez servera (njegov `failNext`
// i dalje radi kao okidac greske sledeceg zahteva). Token prijave zivi u
// bezbednom skladistu platforme (`SecureTokenStore`); mrtvu prijavu usred
// rada (`onAuthFailure`) mesto sastavljanja ubacuje u AuthBloc kao
// `SessionExpired`, pa cuvar ruta vraca korisnika na prijavu.
//
// KT3: lokalna baza (`openOfflineStore`) se daje Bloc-ovima kroz ruter —
// ekrani podatke dobijaju iz baze kroz tok, a bez mreze vide poslednji
// kes. Odjava/istek prijave kes brise sa uredjaja (red operacija ostaje
// za svog korisnika, vidi `clearSessionData`). Red operacija salje
// `OutboxSyncer` kroz isti HTTP repozitorijum: pri prijavi/pokretanju i na
// tajmeru (`OutboxAutoSync`), i pri uspesnom osvezavanju sobe (ruter).
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:media_volume/media_volume.dart';
import 'package:radioroom_api_client/radioroom_api_client.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_domain/radioroom_domain.dart';
import 'package:radioroom_ui/radioroom_ui.dart';

import 'auth/secure_token_store.dart';
import 'data/local/open_offline_store.dart';
import 'outbox_auto_sync.dart';
import 'rejected_notices.dart';
import 'router.dart';

void main() {
  final tokenStore = SecureTokenStore();
  late final AuthBloc authBloc;
  final api = ApiClient(
    baseUrl: apiBaseUrl,
    tokenProvider: tokenStore.readToken,
    onAuthFailure: (_) => authBloc.add(const SessionExpired()),
  );
  final repository = HttpProposalRepository(api);
  // Lokalna baza za rad bez mreze (KT3): kes + red, iza porta u blocs. U
  // pregledacu je nema (`null`), pa nema ni reda ni njegovog slanja.
  final offlineStore = openOfflineStore();
  // Red operacija salje se istim repozitorijumom (isti port kao online).
  final outboxSyncer = offlineStore == null
      ? null
      : OutboxSyncer(
          repository: repository,
          store: offlineStore,
          // Vlasnik reda mora i dalje biti prijavljen dok se red salje.
          currentUser: () => switch (authBloc.state) {
            Authenticated(:final user) => user.id,
            _ => null,
          },
        );
  authBloc = AuthBloc(
    repository: HttpAuthRepository(api),
    tokenStore: tokenStore,
    userStore: tokenStore,
    // Obnova sacuvane sesije (`GET /auth/me`); bez mreze sa sacuvanim
    // korisnikom ulazi sa kesom (KT3), bez tokena ili sa mrtvim tokenom
    // cuvar ruta vodi na prijavu.
  )..add(const SessionRestored());
  // Rezim teme zivi ovde (sistemska/svetla/tamna); meni u vrhu sobe ga
  // menja kroz povratni poziv — ekrani i Bloc ga ne znaju.
  final themeMode = ValueNotifier(ThemeMode.system);
  runApp(
    RadioRoomApp(
      router: createRouter(
        repository: repository,
        authBloc: authBloc,
        offlineStore: offlineStore,
        outboxSyncer: outboxSyncer,
        // Plugin je adapter porta; ostatak aplikacije zna samo za port.
        mediaVolume: PlatformMediaVolume(),
        // Bez laznog repozitorijuma nema okidaca greske: stavka menija se
        // tada ne prikazuje (`onSimulateError` je nullable u ruteru).
        themeMode: themeMode,
        onToggleTheme: () => themeMode.value = _next(themeMode.value),
      ),
      authBloc: authBloc,
      themeMode: themeMode,
      offlineStore: offlineStore,
      outboxSyncer: outboxSyncer,
    ),
  );
}

/// Prekidac: uvek u suprotnu (svetla <-> tamna). Sistemska se tretira
/// kao svetla, pa prvi klik sa sistemske vodi u tamnu.
ThemeMode _next(ThemeMode mode) =>
    mode == ThemeMode.dark ? ThemeMode.light : ThemeMode.dark;

/// Rezervni rezim za testove i preglede bez `main`-a (sistemska tema).
final _fallbackThemeMode = ValueNotifier(ThemeMode.system);

class RadioRoomApp extends StatelessWidget {
  const RadioRoomApp({
    super.key,
    required this.router,
    required this.authBloc,
    this.themeMode,
    this.offlineStore,
    this.outboxSyncer,
  });

  final GoRouter router;
  final AuthBloc authBloc;
  final ValueListenable<ThemeMode>? themeMode;

  /// Lokalna baza (KT3): kad prijava prestane da vazi (odjava ili
  /// istek), kes se brise sa uredjaja; red operacija ostaje netaknut.
  /// Bez baze (testovi) listenera nema — ponasanje je staro.
  final OfflineStore? offlineStore;

  /// Salje red operacija pri prijavi/pokretanju i na tajmeru (KT3). Bez
  /// syncera (testovi bez reda) automatskog slanja nema.
  final OutboxSyncer? outboxSyncer;

  @override
  Widget build(BuildContext context) {
    final store = offlineStore;
    Widget child = ValueListenableBuilder(
      valueListenable: themeMode ?? _fallbackThemeMode,
      builder: (_, mode, _) => MaterialApp.router(
        title: 'RadioRoom',
        theme: radioRoomTheme(Brightness.light),
        darkTheme: radioRoomTheme(Brightness.dark),
        themeMode: mode,
        routerConfig: router,
        builder: store == null
            ? null
            : (_, screen) => RejectedNotices(
                authBloc: authBloc,
                store: store,
                child: screen!,
              ),
      ),
    );
    final syncer = outboxSyncer;
    if (syncer != null) {
      child = OutboxAutoSync(
        authBloc: authBloc,
        syncer: syncer,
        child: child,
      );
    }
    if (store != null) {
      child = BlocListener<AuthBloc, AuthState>(
        // Samo prelaz iz prijavljene u odjavljenu: hladan start bez
        // tokena (Initial -> Unauthenticated) kes ne dira.
        listenWhen: (prev, curr) =>
            prev is Authenticated && curr is! Authenticated,
        listener: (_, state) => unawaited(
          _clearLocalData(store, switch (state) {
            Unauthenticated(:final deletedUser) => deletedUser,
            _ => null,
          }),
        ),
        child: child,
      );
    }
    return BlocProvider.value(value: authBloc, child: child);
  }
}

/// Brisanje kesa na odjavi, a posle brisanja naloga ([deletedUser]) i reda
/// operacija: najbolji napor (greska upisa ne sme da ostavi korisnika na
/// ekranu prijave).
Future<void> _clearLocalData(OfflineStore store, UserId? deletedUser) async {
  try {
    if (deletedUser == null) {
      await store.clearSessionData();
    } else {
      await store.clearUserData(deletedUser);
    }
  } on Exception {
    // Namerno progutano.
  }
}
