// Port bezbednog skladista tokena — granica izmedju AuthBloc-a i platforme.
//
// Implementacija zivi u aplikaciji (bezbedno skladiste platforme), pa ovaj
// cist Dart paket nikad ne vidi `flutter_secure_storage`. Cuva se samo
// token — lozinka se ne cuva nigde na klijentu.
import 'package:radioroom_domain/radioroom_domain.dart';

abstract interface class TokenStore {
  /// Sacuvani token ili null kad sacuvane prijave nema.
  Future<String?> readToken();

  /// Cuva samo token; poziva se posle svake uspesne prijave.
  Future<void> writeToken(String token);

  /// Brise sacuvanu prijavu (odjava, istek sesije).
  Future<void> deleteToken();
}

/// Port kesa poslednjeg prijavljenog korisnika (KT3, hladan start bez mreze).
///
/// Kad aplikacija ima sacuvan token a pokrene se bez mreze (`GET /auth/me`
/// padne tehnicki), AuthBloc vraca prijavljenog korisnika iz ovog porta da
/// bi se ekrani otvorili sa poslednjim podacima iz lokalne baze. Brise se
/// pri odjavi i pri isteku prijave (401).
abstract interface class SessionUserStore {
  /// Sacuvani korisnik poslednje prijave, ili `null` kad ga nema.
  Future<User?> readUser();

  /// Cuva korisnika posle uspesne prijave ili obnove sesije.
  Future<void> writeUser(User user);

  /// Brise sacuvanog korisnika (odjava, istek sesije).
  Future<void> deleteUser();
}
