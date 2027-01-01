// Bloc prijave: prijava, obnova sacuvane sesije, odjava, istek sesije i
// brisanje naloga.
//
// Klijent nikad ne salje `userId` kao identitet: token putuje u
// `Authorization` zaglavlju (cita ga server iz svoje prijave), a Bloc pamti
// samo korisnika iz odgovora za prikaz. Token se cuva u portu [TokenStore],
// ciju implementaciju daje aplikacija (bezbedno skladiste platforme).
//
// Cuvanje i brisanje tokena su best-effort: bez skladista (npr. Linux bez
// Secret Service) prijava vazi do gasenja aplikacije, a odjava se ne
// zaustavlja kad server odbije poziv (sesija je vec mrtva).
import 'package:bloc/bloc.dart';
import 'package:radioroom_contract/radioroom_contract.dart';

import '../ports/server_rejected.dart';
import 'auth_event.dart';
import 'auth_repository.dart';
import 'auth_state.dart';
import 'token_store.dart';

final class AuthBloc extends Bloc<AuthEvent, AuthState> {
  AuthBloc({
    required AuthRepository repository,
    required TokenStore tokenStore,
    SessionUserStore? userStore,
  }) : _repository = repository,
       _tokenStore = tokenStore,
       _userStore = userStore,
       super(const AuthInitial()) {
    // Jedan handler za sve dogadjaje, redom (ne paralelno): kasni odgovor
    // obnove sesije ne moze da pregazi svezu prijavu ili odjavu.
    on<AuthEvent>(
      (event, emit) => switch (event) {
        LoginRequested(:final username, :final password, :final app) => _onLogin(
          username: username,
          password: password,
          app: app,
          emit: emit,
        ),
        LogoutRequested() => _onLogout(emit),
        AccountDeletionRequested() => _onAccountDeletion(emit),
        SessionRestored() => _onRestored(emit),
        SessionExpired() => _onExpired(emit),
      },
      transformer: (events, mapper) => events.asyncExpand(mapper),
    );
  }

  final AuthRepository _repository;
  final TokenStore _tokenStore;
  final SessionUserStore? _userStore;

  Future<void> _onLogin({
    required String username,
    required String password,
    required AppTarget app,
    required Emitter<AuthState> emit,
  }) async {
    emit(const AuthLoading());
    try {
      final session = await _repository.login(
        username: username,
        password: password,
        app: app,
      );
      await _tokenStore.writeToken(session.token).catchError((Object _) {});
      await _userStore?.writeUser(session.user).catchError((Object _) {});
      emit(Authenticated(session.user));
    } on ServerRejected catch (rejected) {
      // Pogresna lozinka ili zabranjena aplikacija: razlog nosi stanje,
      // bez odjave — ovo nije istek sesije.
      emit(AuthFailure(rejected.error));
    } on Exception {
      emit(const AuthFailure());
    }
  }

  Future<void> _onRestored(Emitter<AuthState> emit) async {
    emit(const AuthLoading());
    final token = await _tokenStore.readToken().catchError((Object _) => null);
    if (token == null || token.isEmpty) {
      emit(const Unauthenticated());
      return;
    }
    try {
      final user = await _repository.me(token);
      await _userStore?.writeUser(user).catchError((Object _) {});
      emit(Authenticated(user));
    } on ServerRejected catch (rejected) {
      // Mrtva prijava (istekla, povucena odjavom) vodi na prijavu bez
      // poruke o gresci; ostala odbijanja (npr. blokiran nalog) nose razlog.
      if (rejected.error.code == ErrorCodes.sessionExpired ||
          rejected.error.code == ErrorCodes.unauthenticated) {
        await _tokenStore.deleteToken().catchError((Object _) {});
        await _userStore?.deleteUser().catchError((Object _) {});
        // Istekla prijava se kaze korisniku; povucena (odjava na drugom
        // mestu, nepoznat token) samo vodi na prijavu.
        emit(
          Unauthenticated(
            expired: rejected.error.code == ErrorCodes.sessionExpired,
          ),
        );
      } else {
        emit(AuthFailure(rejected.error));
      }
    } on Exception {
      // KT3 hladan start bez mreze: token postoji, a server nije dostupan.
      // Ako imamo sacuvanog korisnika poslednje prijave, ulazimo sa njim i
      // lokalnim kesom; ako je token u medjuvremenu istekao, prvi zahtev po
      // povratku veze vraca 401 i odjavljuje sesiju.
      final cachedUser = await _userStore
          ?.readUser()
          .catchError((Object _) => null);
      if (cachedUser != null) {
        emit(Authenticated(cachedUser));
      } else {
        emit(const AuthFailure());
      }
    }
  }

  Future<void> _onLogout(Emitter<AuthState> emit) async {
    // Best-effort: odjava uspeva i kad server odbije poziv (npr. istekla
    // sesija) — sacuvana prijava se svakako brise. try/catch umesto
    // catchError: hvata i sinhrono bacanje mock-ovanog porta u testovima.
    try {
      // Kratak rok: bez mreze korisnik ne ceka da istekne ceo zahtev.
      await _repository.logout().timeout(const Duration(seconds: 3));
    } on Exception {
      // Namerno se guta: lokalna odjava ne zavisi od servera.
    }
    await _tokenStore.deleteToken().catchError((Object _) {});
    await _userStore?.deleteUser().catchError((Object _) {});
    emit(const Unauthenticated());
  }

  Future<void> _onAccountDeletion(Emitter<AuthState> emit) async {
    final current = state;
    if (current is! Authenticated) return;
    final user = current.user;
    emit(Authenticated(user, deletion: const AccountDeletionInProgress()));
    try {
      await _repository.deleteAccount();
    } on ServerRejected catch (rejected) {
      emit(Authenticated(user, deletion: AccountDeletionFailed(rejected.error)));
      return;
    } on Exception {
      emit(Authenticated(user, deletion: const AccountDeletionFailed()));
      return;
    }
    await _tokenStore.deleteToken().catchError((Object _) {});
    await _userStore?.deleteUser().catchError((Object _) {});
    emit(Unauthenticated(deletedUser: user.id));
  }

  Future<void> _onExpired(Emitter<AuthState> emit) async {
    // Zahtev koji je bio u toku dok se nalog brisao dobija 401: to nije
    // istek, pa ne sme da zameni potvrdu brisanja.
    if (state case Unauthenticated(deletedUser: _?)) return;
    // Server je odbacio token usred rada (401 sa data rute): sacuvana
    // prijava se brise, cuvar ruta vraca ekran na prijavu, a ekran prijave
    // kaze da je istekla.
    await _tokenStore.deleteToken().catchError((Object _) {});
    await _userStore?.deleteUser().catchError((Object _) {});
    emit(const Unauthenticated(expired: true));
  }
}
