// Bloc glavnog toka slusaoca: ucitavanje sobe, predlog pesme, glas i
// povlacenje svog predloga.
//
// Bloc NE sadrzi pravila: pre svake akcije zove pravila iz domena i tek ako
// sva vaze zove port. Prekrsaj pravila (`RuleInvalid`) nije greska ekrana —
// ostaje u podacima kao `ruleError`; tehnicki neuspeh porta (izuzetak) vodi
// u `ProposalsError` sa "Pokusaj ponovo", a serversko odbijanje
// (`ServerRejected`) nosi razlog u stanju i sam osvezava sobu.
//
// "Sad" stize kroz [clock] (ista konvencija kao domen), a korisnik kroz
// konstruktor — u KT1 nema prijave, u KT2 ga daje auth bez izmene ekrana.
// Uloga je potrebna samo pravilu povlacenja (moderator u mobilnoj sme da
// gleda, ali ne povlaci); podrazumevano slusalac, kao u KT1.
//
// KT3 (rad bez mreze): kad je dat `offlineStore`, podaci za ekran dolaze
// iz lokalne baze kroz tok — odgovor servera se upisuje u bazu
// (`_loadAndCache`), a pretplata `watchRoom` stanje ponovo emituje; bez
// mreze poslednji snimak ostaje na ekranu, samo se `sync` u stanju menja
// u razlog neuspeha. Bez store-a (backoffice, postojeci testovi) tok je
// nepromenjen: port -> stanje direktno, `sync` prazan.
import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:radioroom_domain/radioroom_domain.dart';

import '../ports/offline_store.dart';
import '../ports/proposal_repository.dart';
import '../ports/room_snapshot.dart';
import '../ports/server_rejected.dart';
import '../ports/sync_status.dart';
import 'proposal_list_event.dart';
import 'proposal_list_state.dart';

final class ProposalListBloc
    extends Bloc<ProposalListEvent, ProposalListState> {
  ProposalListBloc({
    required ProposalRepository repository,
    required RoomId roomId,
    required UserId currentUser,
    Role currentRole = Role.listener,
    DateTime Function()? clock,
    OfflineStore? offlineStore,
  })  : _repository = repository,
        _roomId = roomId,
        _currentUser = currentUser,
        _currentRole = currentRole,
        _clock = clock ?? DateTime.now,
        _offlineStore = offlineStore,
        super(const ProposalsInitial()) {
    // Jedan handler za sve dogadjaje, redom (ne paralelno): drugi brzi tap
    // na "glasaj" vidi vec upisan prvi glas i pravilo ga odbija.
    on<ProposalListEvent>(
      (event, emit) => switch (event) {
        ProposalsRequested() => _onRequested(emit),
        ProposalAdded(:final song) => _onAdded(song, emit),
        VoteCast(:final proposalId) => _onVoteCast(proposalId, emit),
        ProposalWithdrawn(:final proposalId) =>
          _onWithdrawn(proposalId, emit),
        CacheSnapshotArrived(:final cached) =>
          _onCacheArrived(cached, emit),
      },
      transformer: (events, mapper) => events.asyncExpand(mapper),
    );
    // Tok iz lokalne baze: svaki upis (naseg osvezavanja ili hladnog
    // starta) postaje dogadjaj, pa redosled sa ostalim dogadjajima ostaje
    // isti kao i inace. Vreme osvezavanja se cita iz baze uz snimak.
    // Pocetna emisija se preskace: `ProposalsRequested` keš cita sam, a
    // odlozeni pocetni dogadjaj bi inace pregazio sveze stanje.
    final store = _offlineStore;
    if (store != null) {
      var skipFirst = true;
      _cacheSub = store.watchRoom(_roomId).listen((snapshot) async {
        if (skipFirst) {
          skipFirst = false;
          return;
        }
        if (snapshot == null || isClosed) return;
        final cached = await store.readRoom(_roomId);
        if (cached != null && !isClosed) {
          add(CacheSnapshotArrived(cached));
        }
      });
    }
  }

  final ProposalRepository _repository;
  final RoomId _roomId;
  final UserId _currentUser;
  final Role _currentRole;
  final DateTime Function() _clock;
  final OfflineStore? _offlineStore;

  StreamSubscription<RoomSnapshot?>? _cacheSub;

  /// Ishod poslednjeg osvezavanja; bez store-a zauvek prazan.
  SyncStatus _sync = const SyncStatus();

  @override
  Future<void> close() async {
    await _cacheSub?.cancel();
    return super.close();
  }

  /// Korisnik za pravila prava; pravila citaju samo ID i ulogu.
  User get _user =>
      User(id: _currentUser, displayName: '', role: _currentRole);

  /// Da li tekuci korisnik sme da povuce [proposal] — isto pravilo koje
  /// Bloc proverava pre poziva porta, pa ekran dugme prikazuje tacno kad
  /// akcija ima smisla.
  bool canWithdraw(Proposal proposal) =>
      checkCanWithdraw(user: _user, proposal: proposal).isValid;

  Future<void> _onRequested(Emitter<ProposalListState> emit) async {
    // Sa lokalnom bazom: kes prvo (bez Loading-a kad ima podataka —
    // ekran bez mreze odmah crta poslednje poznato stanje), pa tek onda
    // osvezi sa servera. Bez kesa (ili bez store-a) ponasanje je staro:
    // Loading -> podaci/greska.
    var hasData = false;
    final store = _offlineStore;
    if (store != null) {
      final cached = await store.readRoom(_roomId);
      if (cached != null) {
        _sync = SyncStatus(refreshedAt: cached.refreshedAt);
        emit(_stateFor(cached.snapshot));
        hasData = true;
      } else {
        emit(const ProposalsLoading());
      }
    } else {
      emit(const ProposalsLoading());
    }

    try {
      emit(_stateFor(await _loadAndCache(), sync: _sync));
    } on ServerRejected catch (rejected) {
      // Odbijeno je samo ucitavanje: automatski reload bi ponovnim
      // zahtevom isla u petlju (npr. istekla sesija odbija svaki put).
      // Razlikuje se od odbijanja akcije — ekran nudi "Pokusaj ponovo".
      // Sa kesom: podaci ostaju, razlog ide u `sync` (KT3, stavka 4).
      if (hasData && _currentSnapshot != null) {
        _sync = SyncStatus(
          refreshedAt: _sync.refreshedAt,
          failure: RefreshFailure.serverRejected,
          rejection: rejected.error,
        );
        emit(_stateFor(_currentSnapshot!, sync: _sync));
      } else {
        emit(ProposalsError(reason: rejected.error));
      }
    } on Exception {
      if (hasData && _currentSnapshot != null) {
        _sync = SyncStatus(
          refreshedAt: _sync.refreshedAt,
          failure: RefreshFailure.noConnection,
        );
        emit(_stateFor(_currentSnapshot!, sync: _sync));
      } else {
        emit(const ProposalsError());
      }
    }
  }

  /// Snimak iz baze je nov (nase osvezavanje ili upis drugog izvora):
  /// stanje se ponovo emituje iz njega. Isti snimak kao trenutni zadrzava
  /// kontekst poslednje akcije (`ruleError`/`lastAdded`), da reakcija
  /// ekrana na akciju ne zavisi od brzine toka.
  void _onCacheArrived(
    CachedRoomSnapshot cached,
    Emitter<ProposalListState> emit,
  ) {
    // Zastareo u odnosu na vec prikazano: tok moze da kasni (upis pa
    // citanje), a novije stanje sa servera vec je na ekranu — ne vraca ga.
    final shownAt = _sync.refreshedAt;
    if (shownAt != null && cached.refreshedAt.isBefore(shownAt)) return;
    final snapshot = cached.snapshot;
    _sync = SyncStatus(refreshedAt: cached.refreshedAt);
    final current = state;
    if (current is ProposalsLoaded && current.snapshot == snapshot) {
      emit(
        ProposalsLoaded(
          snapshot: snapshot,
          tally: current.tally,
          ruleError: current.ruleError,
          lastAdded: current.lastAdded,
          sync: _sync,
        ),
      );
      return;
    }
    if (current is ProposalsEmpty && current.snapshot == snapshot) {
      emit(ProposalsEmpty(snapshot, sync: _sync));
      return;
    }
    emit(_stateFor(snapshot));
  }

  /// Ucitava sobu sa servera i, kad ima baza, upisuje je u kes pre
  /// vracanja — ekran promenu posle dobija iz baze kroz tok. Uspeh menja
  /// `sync` u sveze stanje sa vremenom upisa.
  Future<RoomSnapshot> _loadAndCache() async {
    final fresh = await _repository.loadRoom(_roomId);
    await _cacheSnapshot(fresh, _clock());
    return fresh;
  }

  /// Upisuje snimak u lokalnu bazu i oznacava ga kao sveze osvezeno.
  /// Najbolji napor: kes je ogledalo, ne izvor istine — kvar upisa ne sme
  /// da gasi akciju koja je na serveru vec uspela. Bez store-a no-op
  /// (i `sync` ostaje prazan, kao pre KT3).
  Future<void> _cacheSnapshot(RoomSnapshot snapshot, DateTime at) async {
    final store = _offlineStore;
    if (store == null) return;
    _sync = SyncStatus(refreshedAt: at);
    try {
      await store.saveRoomSnapshot(snapshot, at);
    } on Exception {
      // Namerno progutano (vidi gore).
    }
  }

  Future<void> _onAdded(Song song, Emitter<ProposalListState> emit) async {
    final snapshot = _currentSnapshot;
    if (snapshot == null) return;

    final violation = _firstViolation([
      checkRoomOpen(room: snapshot.room),
      checkMaxActiveProposals(
        proposals: snapshot.proposals,
        userId: _currentUser,
      ),
      checkNotRecentlyPlayed(
        song: song,
        played: snapshot.proposals,
        now: _clock(),
      ),
    ]);
    if (violation != null) {
      emit(_stateFor(snapshot, ruleError: violation));
      return;
    }

    try {
      final proposal = await _repository.propose(
        roomId: _roomId,
        song: song,
        proposedBy: _currentUser,
      );
      final added = RoomSnapshot(
        room: snapshot.room,
        round: snapshot.round,
        proposals: [...snapshot.proposals, proposal],
        votes: snapshot.votes,
      );
      await _cacheSnapshot(added, _clock());
      emit(
        _stateFor(
          added,
          // Eksplicitan znak uspeha: tab Pretraga prepoznaje bas ovaj
          // predlog po pesmi, umesto da broji predloge pre i posle.
          lastAdded: proposal,
        ),
      );
    } on ServerRejected catch (rejected) {
      await _onRejected(rejected, emit);
    } on Exception {
      emit(const ProposalsError());
    }
  }

  Future<void> _onVoteCast(
    ProposalId proposalId,
    Emitter<ProposalListState> emit,
  ) async {
    final snapshot = _currentSnapshot;
    if (snapshot == null) return;
    // Glas za predlog van snimka moze doci samo iz baga u UI-ju.
    final proposal =
        snapshot.proposals.where((p) => p.id == proposalId).firstOrNull;
    if (proposal == null) return;

    final violation = _firstViolation([
      checkRoomOpen(room: snapshot.room),
      checkVoteTarget(proposal: proposal),
      checkSingleVotePerRound(
        votes: snapshot.votes,
        voterId: _currentUser,
        roundId: snapshot.round.id,
      ),
    ]);
    if (violation != null) {
      emit(_stateFor(snapshot, ruleError: violation));
      return;
    }

    try {
      final vote = await _repository.vote(
        roundId: snapshot.round.id,
        proposalId: proposalId,
        voterId: _currentUser,
      );
      final voted = RoomSnapshot(
        room: snapshot.room,
        round: snapshot.round,
        proposals: snapshot.proposals,
        votes: [...snapshot.votes, vote],
      );
      await _cacheSnapshot(voted, _clock());
      emit(_stateFor(voted));
    } on ServerRejected catch (rejected) {
      await _onRejected(rejected, emit);
    } on Exception {
      emit(const ProposalsError());
    }
  }

  Future<void> _onWithdrawn(
    ProposalId proposalId,
    Emitter<ProposalListState> emit,
  ) async {
    final snapshot = _currentSnapshot;
    if (snapshot == null) return;
    final proposal =
        snapshot.proposals.where((p) => p.id == proposalId).firstOrNull;
    if (proposal == null) return;

    final outcome = checkCanWithdraw(user: _user, proposal: proposal);
    if (outcome case RuleInvalid(:final error)) {
      emit(_stateFor(snapshot, ruleError: error));
      return;
    }

    try {
      final withdrawn = await _repository.withdrawProposal(
        roomId: _roomId,
        proposalId: proposalId,
      );
      final after = RoomSnapshot(
        room: snapshot.room,
        round: snapshot.round,
        proposals: [
          for (final p in snapshot.proposals)
            p.id == withdrawn.id ? withdrawn : p,
        ],
        votes: snapshot.votes,
      );
      await _cacheSnapshot(after, _clock());
      emit(_stateFor(after));
    } on ServerRejected catch (rejected) {
      await _onRejected(rejected, emit);
    } on Exception {
      emit(const ProposalsError());
    }
  }

  /// Server je odbio akciju: razlog ide u stanje, pa Bloc SAM osvezava
  /// sobu. Bez Loading-a — razlog odbijanja ostaje na ekranu dok reload
  /// traje, a sveze stanje stize bez ijednog pritiska korisnika. Lokalni
  /// snimak moze da bude zastareo (npr. neko je izmedju glasao), zato se
  /// poverenje vraca portu.
  Future<void> _onRejected(
    ServerRejected rejected,
    Emitter<ProposalListState> emit,
  ) async {
    emit(ProposalsError(reason: rejected.error));
    try {
      emit(_stateFor(await _loadAndCache()));
    } on Exception {
      // Razlog je vec na ekranu uz "Pokusaj ponovo"; kvar osvezavanja
      // ga samo zadrzava (nema Loading flash-a ni gubitka razloga).
    }
  }

  /// Snimak nad kojim se proveravaju pravila; van podataka akcija nema smisla.
  RoomSnapshot? get _currentSnapshot => switch (state) {
        ProposalsLoaded(:final snapshot) ||
        ProposalsEmpty(:final snapshot) =>
          snapshot,
        _ => null,
      };

  /// Jedino mesto gde snimak postaje stanje ekrana; broj glasova racuna domen.
  /// [sync] je po pravilu tekuci `_sync`; eksplicitno se daje kad je upravo
  /// promenjen (neuspeh osvezavanja nad kesom).
  ProposalListState _stateFor(
    RoomSnapshot snapshot, {
    ProposalRuleError? ruleError,
    Proposal? lastAdded,
    SyncStatus? sync,
  }) {
    final effectiveSync = sync ?? _sync;
    if (snapshot.proposals.isEmpty) {
      return ProposalsEmpty(snapshot, sync: effectiveSync);
    }
    return ProposalsLoaded(
      snapshot: snapshot,
      tally: voteTally(
        round: snapshot.round,
        proposals: snapshot.proposals,
        votes: snapshot.votes,
      ),
      ruleError: ruleError,
      lastAdded: lastAdded,
      sync: effectiveSync,
    );
  }

  /// Prvi prekrsaj iz liste ishoda pravila, ili null kad sva vaze.
  ProposalRuleError? _firstViolation(List<RuleOutcome> outcomes) {
    for (final outcome in outcomes) {
      if (outcome case RuleInvalid(:final error)) return error;
    }
    return null;
  }
}
