// Kljuc idempotencije za operacije koje mogu da cekaju u redu (KT3).
//
// UUID v4 bez zavisnosti (cist Dart: `dart:math` sa kriptografski
// sigurnim izvorom slucajnosti). Kljuc se dodeljuje pri upisu operacije u
// red i salje uz svaki pokusaj; server po njemu pamti odgovor, pa ponovljen
// zahtev (posle greske u letu ili gasenja aplikacije) ne pravi drugi efekat.
import 'dart:math';

/// Kriptografski izvor za bajtove kljuca; `Random.secure` je na svim
/// platformama koje Dart podrzava (VM, AOT, veb).
final _random = Random.secure();

/// Novi kljuc idempotencije: UUID v4 (RFC 4122, mala slova, 36 znakova).
String newIdempotencyKey() {
  final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
  // Verzija 4 i RFC 4122 varijanta (10xx).
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  String hex(int from, int to) => [
    for (var i = from; i < to; i++) bytes[i].toRadixString(16).padLeft(2, '0'),
  ].join();
  return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
}
