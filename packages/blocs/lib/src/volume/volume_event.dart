// Dogadjaji jacine zvuka (KT3, stavka 5).
import 'package:equatable/equatable.dart';

sealed class VolumeEvent extends Equatable {
  const VolumeEvent();

  @override
  List<Object?> get props => [];
}

/// Procitaj jacinu sa uredjaja: otvaranje ekrana, povratak u aplikaciju (host
/// je mogao da je promeni tasterima) i "Pokusaj ponovo".
final class VolumeRequested extends VolumeEvent {
  const VolumeRequested();
}

/// Host je pomerio klizac.
final class VolumeLevelChanged extends VolumeEvent {
  const VolumeLevelChanged(this.level);

  final int level;

  @override
  List<Object?> get props => [level];
}
