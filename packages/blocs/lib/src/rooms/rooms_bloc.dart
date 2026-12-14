// Bloc home toka: lista soba + pravljenje nove.
//
// Bloc NE sadrzi pravila: naziv proverava domenom pre poziva porta.
// Prekrsaj ostaje u podacima kao `ruleError`; tehnicki neuspeh porta
// (izuzetak) vodi u `RoomsError`.
//
// KT3 (rad bez mreze): kad je dat `offlineStore`, lista dolazi iz lokalne
// baze kroz tok (`watchRooms`), odgovori servera se u bazu upisuju, a bez
// mreze kes ostaje na ekranu uz razlog u `sync`. Bez store-a ponasanje je
// nepromenjeno.
import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:radioroom_domain/radioroom_domain.dart';

import '../ports/offline_store.dart';
import '../ports/proposal_repository.dart';
import '../ports/server_rejected.dart';
import '../ports/sync_status.dart';
import 'rooms_event.dart';
import 'rooms_state.dart';

final class RoomsBloc extends Bloc<RoomsEvent, RoomsState> {
  RoomsBloc({
    required ProposalRepository repository,
    required UserId hostId,
    OfflineStore? offlineStore,
    DateTime Function()? clock,
  })  : _repository = repository,
        _hostId = hostId,
        _offlineStore = offlineStore,
        _clock = clock ?? DateTime.now,
        super(const RoomsInitial()) {
    on<RoomsEvent>(
      (event, emit) => switch (event) {
        RoomsRequested() => _onRequested(emit),
        RoomCreated(:final name) => _onCreated(name, emit),
        RoomsCacheArrived(:final rooms) => _onCacheArrived(rooms, emit),
      },
      transformer: (events, mapper) => events.asyncExpand(mapper),
    );
    // Pocetna emisija se preskace: `RoomsRequested` kes cita sam, a
    // odlozeni pocetni dogadjaj bi inace pregazio sveze stanje.
    final store = _offlineStore;
    if (store != null) {
      var skipFirst = true;
      _cacheSub = store.watchRooms().listen((rooms) {
        if (skipFirst) {
          skipFirst = false;
          return;
        }
        if (!isClosed) add(RoomsCacheArrived(rooms));
      });
    }
  }

  final ProposalRepository _repository;
  final UserId _hostId;
  final OfflineStore? _offlineStore;
  final DateTime Function() _clock;

  StreamSubscription<List<Room>>? _cacheSub;

  SyncStatus _sync = const SyncStatus();

  @override
  Future<void> close() async {
    await _cacheSub?.cancel();
    return super.close();
  }

  Future<void> _onRequested(Emitter<RoomsState> emit) async {
    // Kes prvo kad ga ima (bez Loading-a), pa osvezi sa servera; bez
    // kesa/store-a staro ponasanje: Loading -> podaci/greska.
    var hasData = false;
    final store = _offlineStore;
    if (store != null) {
      final cached = await store.watchRooms().first;
      if (cached.isNotEmpty) {
        emit(RoomsLoaded(rooms: cached, sync: _sync));
        hasData = true;
      } else {
        emit(const RoomsLoading());
      }
    } else {
      emit(const RoomsLoading());
    }

    try {
      emit(RoomsLoaded(rooms: await _loadAndCache(), sync: _sync));
    } on ServerRejected catch (rejected) {
      // Odbijeno je samo ucitavanje: automatski reload bi isla u petlju
      // (npr. istekla sesija). Razlog ide u stanje, ekran nudi "Pokusaj
      // ponovo". Sa kesom: lista ostaje, razlog ide u `sync` (KT3).
      if (hasData && _currentRooms != null) {
        _sync = SyncStatus(
          refreshedAt: _sync.refreshedAt,
          failure: RefreshFailure.serverRejected,
          rejection: rejected.error,
        );
        emit(RoomsLoaded(rooms: _currentRooms!, sync: _sync));
      } else {
        emit(RoomsError(reason: rejected.error));
      }
    } on Exception {
      if (hasData && _currentRooms != null) {
        _sync = SyncStatus(
          refreshedAt: _sync.refreshedAt,
          failure: RefreshFailure.noConnection,
        );
        emit(RoomsLoaded(rooms: _currentRooms!, sync: _sync));
      } else {
        emit(const RoomsError());
      }
    }
  }

  /// Lista iz baze kroz tok; ista lista kao trenutna zadrzava `ruleError`.
  /// Prazna lista pre prvog ucitavanja je "nema kesa", ne podatak — da ne
  /// ugasi Loading/gresku hladnog starta bez mreze.
  void _onCacheArrived(List<Room> rooms, Emitter<RoomsState> emit) {
    final current = state;
    if (rooms.isEmpty && current is! RoomsLoaded) return;
    if (current is RoomsLoaded && current.rooms == rooms) {
      emit(
        RoomsLoaded(
          rooms: rooms,
          ruleError: current.ruleError,
          sync: _sync,
        ),
      );
      return;
    }
    emit(RoomsLoaded(rooms: rooms, sync: _sync));
  }

  /// Lista sa servera upisana u kes pre vracanja (ekran je posle dobija
  /// iz baze kroz tok); vreme upisa je po satu Bloc-a.
  Future<List<Room>> _loadAndCache() async {
    final rooms = await _repository.loadRooms();
    await _cacheRooms(rooms);
    return rooms;
  }

  /// Najbolji napor kao kod snimka: kes ne sme da gasi akciju.
  Future<void> _cacheRooms(List<Room> rooms) async {
    final store = _offlineStore;
    if (store == null) return;
    _sync = SyncStatus(refreshedAt: _clock());
    try {
      await store.saveRooms(rooms);
    } on Exception {
      // Namerno progutano.
    }
  }

  Future<void> _onCreated(String name, Emitter<RoomsState> emit) async {
    final rooms = _currentRooms;
    if (rooms == null) return;

    final outcome = checkRoomName(name: name);
    if (outcome case RuleInvalid(:final error)) {
      emit(RoomsLoaded(rooms: rooms, ruleError: error, sync: _sync));
      return;
    }

    try {
      final room = await _repository.createRoom(
        name: name.trim(),
        hostId: _hostId,
      );
      final all = [...rooms, room];
      await _cacheRooms(all);
      emit(RoomsLoaded(rooms: all, sync: _sync));
    } on ServerRejected catch (rejected) {
      // Server je odbio: razlog ide u stanje, a lista soba se SAM osvezava
      // (npr. je sobu medjuvremeno napravio drugi host). Bez Loading-a —
      // razlog ostaje na ekranu dok osvezavanje traje; kvar ga samo zadrzi.
      emit(RoomsError(reason: rejected.error));
      try {
        emit(RoomsLoaded(rooms: await _loadAndCache(), sync: _sync));
      } on Exception {
        // Razlog je vec na ekranu uz "Pokusaj ponovo".
      }
    } on Exception {
      if (_offlineStore != null) {
        _sync = SyncStatus(
          refreshedAt: _sync.refreshedAt,
          failure: RefreshFailure.noConnection,
        );
        emit(RoomsLoaded(rooms: rooms, sync: _sync));
      } else {
        emit(const RoomsError());
      }
    }
  }

  List<Room>? get _currentRooms => switch (state) {
        RoomsLoaded(:final rooms) => rooms,
        _ => null,
      };
}
