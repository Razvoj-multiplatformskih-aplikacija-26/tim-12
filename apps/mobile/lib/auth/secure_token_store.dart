// Bezbedno skladiste tokena i poslednjeg prijavljenog korisnika
// (implementacija portova `TokenStore` i `SessionUserStore`).
//
// Cuva se samo token (`radioroom_token`) i osnovni profil korisnika za
// hladan start bez mreze (`radioroom_user`) — lozinka se nikad ne cuva.
// Na Linux desktopu upis ide preko Secret Service (libsecret) sistemskog
// korisnika; na sistemu bez njega upis ne uspeva, pa prijava tada vazi
// samo do gasenja aplikacije (AuthBloc cuvanje tretira kao best-effort).
// Nista se ne instalira iz koda.
import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_contract/radioroom_contract.dart';
import 'package:radioroom_domain/radioroom_domain.dart';
import 'package:radioroom_mapping/radioroom_mapping.dart';

/// Kljuc pod kojim token zivi u skladistu platforme.
const secureTokenKey = 'radioroom_token';

/// Kljuc pod kojim zivi JSON profil poslednjeg prijavljenog korisnika (KT3).
const secureUserKey = 'radioroom_user';

final class SecureTokenStore implements TokenStore, SessionUserStore {
  SecureTokenStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  @override
  Future<String?> readToken() => _storage.read(key: secureTokenKey);

  @override
  Future<void> writeToken(String token) =>
      _storage.write(key: secureTokenKey, value: token);

  @override
  Future<void> deleteToken() => _storage.delete(key: secureTokenKey);

  @override
  Future<User?> readUser() async {
    final raw = await _storage.read(key: secureUserKey);
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, Object?>) return null;
      return UserDto.fromJson(decoded).toDomain();
    } on Object {
      return null;
    }
  }

  @override
  Future<void> writeUser(User user) => _storage.write(
    key: secureUserKey,
    value: jsonEncode(user.toDto().toJson()),
  );

  @override
  Future<void> deleteUser() => _storage.delete(key: secureUserKey);
}
