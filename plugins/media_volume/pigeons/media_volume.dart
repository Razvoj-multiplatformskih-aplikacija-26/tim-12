// Veza Darta i Kotlina: JEDINO mesto gde je definisana (KT3, stavka 5).
//
// Posle izmene, iz `plugins/media_volume`:
//   dart run pigeon --input pigeons/media_volume.dart
// Generisani fajlovi se komituju i ne menjaju rucno.
import 'package:pigeon/pigeon.dart';

@ConfigurePigeon(
  PigeonOptions(
    dartOut: 'lib/src/media_volume.g.dart',
    kotlinOut:
        'android/src/main/kotlin/rs/radioroom/media_volume/MediaVolume.g.kt',
    kotlinOptions: KotlinOptions(package: 'rs.radioroom.media_volume'),
    dartPackageName: 'media_volume',
  ),
)
class VolumeMessage {
  VolumeMessage({
    required this.level,
    required this.max,
    required this.isFixed,
  });

  int level;
  int max;

  /// Uredjaj ne dozvoljava promenu jacine (npr. neki televizori).
  bool isFixed;
}

@HostApi()
abstract class MediaVolumeHostApi {
  VolumeMessage getVolume();

  VolumeMessage setVolume(int level);
}
