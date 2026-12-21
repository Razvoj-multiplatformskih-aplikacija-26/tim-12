// Port za jacinu zvuka medija na uredjaju (KT3, stavka 5).
//
// Cist Dart: Bloc i ekran ne znaju za Kotlin ni za Pigeon. Adapter je plugin
// `plugins/media_volume`.
import 'package:equatable/equatable.dart';

/// Jacina u koracima uredjaja: od 0 (utisano) do [max].
final class MediaVolume extends Equatable {
  const MediaVolume({required this.level, required this.max});

  final int level;

  /// Broj koraka zavisi od uredjaja, zato stize od njega.
  final int max;

  @override
  List<Object?> get props => [level, max];
}

/// Uredjaj nema ovu mogucnost: platforma bez nativnog koda (iOS, pregledac)
/// ili uredjaj sa nepromenljivom jacinom.
final class MediaVolumeUnavailable implements Exception {
  const MediaVolumeUnavailable();
}

/// Obe metode bacaju [MediaVolumeUnavailable] kad mogucnosti nema.
abstract interface class MediaVolumeControl {
  Future<MediaVolume> read();

  /// Postavlja jacinu i vraca onu koju je uredjaj stvarno prihvatio.
  Future<MediaVolume> setLevel(int level);
}
