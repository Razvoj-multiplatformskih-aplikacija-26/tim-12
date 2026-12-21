// Dart strana plugina. Kotlin strana se proverava na uredjaju.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:media_volume/media_volume.dart';
import 'package:media_volume/src/media_volume.g.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';

class _FakeApi extends MediaVolumeHostApi {
  _FakeApi(this.answer);

  final VolumeMessage Function(int? level) answer;

  @override
  Future<VolumeMessage> getVolume() async => answer(null);

  @override
  Future<VolumeMessage> setVolume(int level) async => answer(level);
}

VolumeMessage _message(int? level, {bool isFixed = false}) =>
    VolumeMessage(level: level ?? 4, max: 15, isFixed: isFixed);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('poruka sa uredjaja postaje tip porta', () async {
    final volume = PlatformMediaVolume(api: _FakeApi(_message));
    expect(await volume.read(), const MediaVolume(level: 4, max: 15));
    expect(await volume.setLevel(9), const MediaVolume(level: 9, max: 15));
  });

  test('platforma bez nativnog koda: mogucnost nije dostupna', () {
    // Pravi Pigeon poziv, a na kanalu nema nikoga (kao iOS i pregledac).
    final volume = PlatformMediaVolume();
    expect(volume.read(), throwsA(isA<MediaVolumeUnavailable>()));
    expect(volume.setLevel(3), throwsA(isA<MediaVolumeUnavailable>()));
  });

  test('uredjaj sa nepromenljivom jacinom: nije dostupna', () {
    final volume = PlatformMediaVolume(
      api: _FakeApi((level) => _message(level, isFixed: true)),
    );
    expect(volume.read(), throwsA(isA<MediaVolumeUnavailable>()));
  });

  test('greska iz Kotlina nije isto sto i nedostupna mogucnost', () {
    final volume = PlatformMediaVolume(
      api: _FakeApi((_) => throw PlatformException(code: 'SecurityException')),
    );
    expect(volume.read(), throwsA(isA<PlatformException>()));
  });
}
