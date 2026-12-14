// Dogadjaji home toka: ucitavanje soba i pravljenje nove sobe.
import 'package:equatable/equatable.dart';
import 'package:radioroom_domain/radioroom_domain.dart';

sealed class RoomsEvent extends Equatable {
  const RoomsEvent();

  @override
  List<Object?> get props => [];
}

/// Ucitaj sobe — i prvo ucitavanje i "Pokusaj ponovo".
final class RoomsRequested extends RoomsEvent {
  const RoomsRequested();
}

/// Napravi novu sobu sa zadatim nazivom.
final class RoomCreated extends RoomsEvent {
  const RoomCreated(this.name);

  final String name;

  @override
  List<Object?> get props => [name];
}

/// Interni dogadjaj (KT3): nova lista soba iz lokalne baze kroz tok.
/// Ekran ga nikad ne salje — pretplata u Bloc-u ga pretvara u stanje.
final class RoomsCacheArrived extends RoomsEvent {
  const RoomsCacheArrived(this.rooms);

  final List<Room> rooms;

  @override
  List<Object?> get props => [rooms];
}
