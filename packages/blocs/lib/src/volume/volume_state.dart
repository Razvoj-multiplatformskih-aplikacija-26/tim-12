// Stanja jacine zvuka (KT3, stavka 5).
import 'package:equatable/equatable.dart';

import '../ports/media_volume_control.dart';

sealed class VolumeState extends Equatable {
  const VolumeState();

  @override
  List<Object?> get props => [];
}

/// Pre prvog odgovora uredjaja.
final class VolumeInitial extends VolumeState {
  const VolumeInitial();
}

final class VolumeReady extends VolumeState {
  const VolumeReady(this.volume);

  final MediaVolume volume;

  @override
  List<Object?> get props => [volume];
}

/// Uredjaj nema ovu mogucnost; ponovni pokusaj ne bi pomogao.
final class VolumeNotAvailable extends VolumeState {
  const VolumeNotAvailable();
}

/// Uredjaj ima mogucnost, ali je poziv pao; ekran nudi "Pokusaj ponovo".
final class VolumeFailure extends VolumeState {
  const VolumeFailure();
}
