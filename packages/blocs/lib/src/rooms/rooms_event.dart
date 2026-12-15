// Dogadjaji home toka: ucitavanje soba i pravljenje nove sobe.
import 'package:equatable/equatable.dart';
import 'package:radioroom_contract/radioroom_contract.dart';
import 'package:radioroom_domain/radioroom_domain.dart';

import '../ports/sync_status.dart';

sealed class RoomsEvent extends Equatable {
  const RoomsEvent();

  @override
  List<Object?> get props => [];
}

/// Ucitaj sobe — i prvo ucitavanje i "Pokusaj ponovo".
final class RoomsRequested extends RoomsEvent {
  const RoomsRequested();
}

/// Tiho osvezi listu (KT3, tajmer), kao `ProposalsRefreshRequested` u sobi.
final class RoomsRefreshRequested extends RoomsEvent {
  const RoomsRefreshRequested();
}

/// Interni dogadjaj (KT3): ishod tihog osvezavanja, vidi `RefreshCompleted`.
final class RoomsRefreshCompleted extends RoomsEvent {
  const RoomsRefreshCompleted({
    required this.startedAtWrite,
    this.rooms,
    this.failure,
    this.rejection,
  });

  final int startedAtWrite;
  final List<Room>? rooms;
  final RefreshFailure? failure;
  final ApiError? rejection;

  @override
  List<Object?> get props => [startedAtWrite, rooms, failure, rejection];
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
