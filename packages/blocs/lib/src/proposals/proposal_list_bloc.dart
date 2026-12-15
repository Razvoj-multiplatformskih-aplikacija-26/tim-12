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
//
// KT3 (celina 3, red operacija): kad je poslednje osvezavanje palo zbog
// mreze (`RefreshFailure.noConnection`), predlog i povlacenje ne idu na
// server nego u trajni red sa kljucem idempotencije (stanje nosi `outbox`
// za prikaz „Ceka slanje"). Isto vazi i kad online poziv padne tehnicki u
// letu: ista operacija sa ISTIM kljucem i ISTIM payload-om ide u red, pa
// je ponovni pokusaj na serveru idempotentan. Glas ostaje samo uz mrezu —
// rok runde odlucuje server i zakasneo glas se odbacuje.
import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:radioroom_domain/radioroom_domain.dart';

import '../outbox/idempotency_key.dart';
import '../outbox/outbox_payload.dart';
import '../outbox/proposal_change.dart';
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
        ProposalsRefreshRequested() => _onRefreshRequested(),
        RefreshCompleted() => _onRefreshCompleted(event, emit),
        ProposalAdded(:final song) => _onAdded(song, emit),
        VoteCast(:final proposalId) => _onVoteCast(proposalId, emit),
        ProposalWithdrawn(:final proposalId) =>
          _onChanged(OutboxKind.withdrawProposal, proposalId, emit),
        ProposalRemoved(:final proposalId) =>
          _onChanged(OutboxKind.removeProposal, proposalId, emit),
        ProposalMarkedPlayed(:final proposalId) =>
          _onChanged(OutboxKind.markPlayed, proposalId, emit),
        CacheSnapshotArrived(:final cached) =>
          _onCacheArrived(cached, emit),
        OutboxArrived(:final outbox) => _onOutboxArrived(outbox, emit),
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
        if (snapshot == null || _closing) return;
        final cached = await store.readRoom(_roomId);
        if (cached != null && !_closing) {
          add(CacheSnapshotArrived(cached));
        }
      });
      // Tok reda operacija: upis bez mreze, slanje i odbijanje menjaju
      // `outbox` u stanju bez posezne akcije ekrana. Pocetna emisija se
      // preskace (kao kod kesa): `ProposalsRequested` red cita sam, a
      // odlozena pocetna prazna lista bi pregazila upravo upisanu
      // operaciju.
      var skipFirstOutbox = true;
      _outboxSub = store.watchOutboxForUser(_currentUser).listen((outbox) {
        if (skipFirstOutbox) {
          skipFirstOutbox = false;
          return;
        }
        if (!_closing) add(OutboxArrived(outbox));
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
  StreamSubscription<List<PendingOperation>>? _outboxSub;

  /// Ishod poslednjeg osvezavanja; bez store-a zauvek prazan.
  SyncStatus _sync = const SyncStatus();

  /// Broj upisa snimka u ovom Bloc-u: po njemu se prepoznaje odgovor tihog
  /// osvezavanja koji je krenuo pre neke korisnikove akcije.
  int _snapshotWrites = 0;

  /// Soba je napustena (npr. odjava): zakasneo odgovor se ne upisuje u bazu
  /// koja je mozda vec obrisana.
  bool _closing = false;

  /// Tiho osvezavanje je u toku; sledeci otkucaj tajmera se preskace.
  bool _refreshing = false;

  /// Red operacija korisnika za ovu sobu (sve vrste i svi statusi): cita se
  /// na ucitavanju i prati kroz `watchOutboxForUser`.
  List<PendingOperation> _outbox = const [];

  @override
  Future<void> close() async {
    _closing = true;
    await _cacheSub?.cancel();
    await _outboxSub?.cancel();
    return super.close();
  }

  /// Korisnik za pravila prava; pravila citaju samo ID i ulogu.
  User get _user =>
      User(id: _currentUser, displayName: '', role: _currentRole);

  /// Da li tekuci korisnik sme izmenu [kind] nad [proposal] — isto pravilo
  /// koje Bloc proverava pre poziva porta, pa ekran dugme prikazuje tacno
  /// kad akcija ima smisla.
  bool canChange(OutboxKind kind, Room room, Proposal proposal) =>
      _changeError(kind, room, proposal) == null;

  Future<void> _onRequested(Emitter<ProposalListState> emit) async {
    // Sa lokalnom bazom: kes prvo (bez Loading-a kad ima podataka —
    // ekran bez mreze odmah crta poslednje poznato stanje), pa tek onda
    // osvezi sa servera. Bez kesa (ili bez store-a) ponasanje je staro:
    // Loading -> podaci/greska.
    var hasData = false;
    final store = _offlineStore;
    if (store != null) {
      _outbox = await store.outboxForUser(_currentUser);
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

  /// Zahtev tece VAN reda dogadjaja: obrada je redna, pa bi cekanje odgovora
  /// ovde (do isteka od 10 s) zadrzalo glas ili predlog korisnika. Ishod se
  /// vraca kao [RefreshCompleted].
  void _onRefreshRequested() {
    if (_offlineStore == null || _refreshing) return;
    if (state is ProposalsInitial || state is ProposalsLoading) return;
    _refreshing = true;
    unawaited(_refresh(_snapshotWrites));
  }

  Future<void> _refresh(int startedAtWrite) async {
    RefreshCompleted result;
    try {
      result = RefreshCompleted(
        startedAtWrite: startedAtWrite,
        snapshot: await _repository.loadRoom(_roomId),
      );
    } on ServerRejected catch (rejected) {
      result = RefreshCompleted(
        startedAtWrite: startedAtWrite,
        failure: RefreshFailure.serverRejected,
        rejection: rejected.error,
      );
    } on Exception {
      result = RefreshCompleted(
        startedAtWrite: startedAtWrite,
        failure: RefreshFailure.noConnection,
      );
    } finally {
      _refreshing = false;
    }
    if (!_closing) add(result);
  }

  Future<void> _onRefreshCompleted(
    RefreshCompleted result,
    Emitter<ProposalListState> emit,
  ) async {
    // Korisnik je u medjuvremenu nesto promenio: njegovo stanje je novije,
    // a sledeci otkucaj donosi sveze.
    if (result.startedAtWrite != _snapshotWrites) return;
    final fresh = result.snapshot;
    if (fresh != null) {
      await _cacheSnapshot(fresh, _clock());
      // Bez `ruleError`: poruka je vec prikazana i ne sme da se ponovi.
      emit(_stateFor(fresh));
      return;
    }
    final shown = _currentSnapshot;
    if (shown == null) return;
    _sync = SyncStatus(
      refreshedAt: _sync.refreshedAt,
      failure: result.failure,
      rejection: result.rejection,
    );
    emit(_stateFor(shown));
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
    // Isto vreme znaci da je to nas sopstveni upis koji je vec emitovan
    // direktno iz akcije, pa ni on ne treba ponovo preko toka.
    final shownAt = _sync.refreshedAt;
    if (shownAt != null && !cached.refreshedAt.isAfter(shownAt)) return;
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
          outbox: _outbox,
        ),
      );
      return;
    }
    if (current is ProposalsEmpty && current.snapshot == snapshot) {
      emit(ProposalsEmpty(snapshot, sync: _sync, outbox: _outbox));
      return;
    }
    emit(_stateFor(snapshot));
  }

  /// Red operacija se promenio (upis bez mreze, slanje, odbijanje): stanje
  /// sa podacima se ponovo emituje sa novim redom, a kontekst poslednje
  /// akcije (`ruleError`/`lastAdded`) ostaje kao pri dolasku iz kesa.
  void _onOutboxArrived(
    List<PendingOperation> outbox,
    Emitter<ProposalListState> emit,
  ) {
    _outbox = outbox;
    final current = state;
    switch (current) {
      case ProposalsLoaded(:final snapshot, :final ruleError, :final lastAdded):
        emit(_stateFor(snapshot, ruleError: ruleError, lastAdded: lastAdded));
      case ProposalsEmpty(:final snapshot):
        emit(_stateFor(snapshot));
      case ProposalsInitial() ||
          ProposalsLoading() ||
          ProposalsError():
        // Nema podataka za prikaz: red ce uci u prvo stanje sa podacima
        // (`_stateFor` cita `_outbox`).
        break;
    }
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
    if (store == null || _closing) return;
    _sync = SyncStatus(refreshedAt: at);
    _snapshotWrites++;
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

    final store = _offlineStore;
    final payload = proposeSongPayload(song);
    if (store != null && _sync.failure == RefreshFailure.noConnection) {
      // Nema veze (poslednje osvezavanje je palo zbog mreze): predlog ide
      // pravo u red, ekran ga odmah vidi kao "Ceka slanje".
      await _enqueue(
        store,
        emit,
        snapshot,
        kind: OutboxKind.proposeSong,
        payloadJson: payload,
      );
      return;
    }

    // Online poziv nosi kljuc idempotencije kad ima baze: ako mreza padne
    // u letu, ista operacija (isti kljuc, isti payload) ide u red i
    // ponovni pokusaj na serveru ne pravi drugi predlog. Bez baze
    // (backoffice, testovi) ponasanje je staro — bez kljuca.
    final key = store == null ? null : newIdempotencyKey();
    try {
      final proposal = await _repository.propose(
        roomId: _roomId,
        song: song,
        proposedBy: _currentUser,
        idempotencyKey: key,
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
      if (store != null && key != null) {
        // Mreza je pala u letu: stanje veze je sada "nema veze", pa
        // sledece akcije idu pravo u red dok se veza ne vrati.
        _sync = SyncStatus(
          refreshedAt: _sync.refreshedAt,
          failure: RefreshFailure.noConnection,
        );
        await _enqueue(
          store,
          emit,
          snapshot,
          kind: OutboxKind.proposeSong,
          payloadJson: payload,
          idempotencyKey: key,
        );
      } else {
        emit(const ProposalsError());
      }
    }
  }

  /// Upisuje operaciju u trajni red bez mreze i odmah osvezava stanje
  /// (red kroz tok stize kao `OutboxArrived`, a citamo ga i ovde da
  /// stanje bude tacno i bez cekanja toka). Tehnicki kvar upisa u bazu
  /// je greska ekrana — operacija tada nije sacuvana.
  Future<void> _enqueue(
    OfflineStore store,
    Emitter<ProposalListState> emit,
    RoomSnapshot snapshot, {
    required OutboxKind kind,
    required String payloadJson,
    String? idempotencyKey,
  }) async {
    try {
      await store.enqueue(
        PendingOperation(
          idempotencyKey: idempotencyKey ?? newIdempotencyKey(),
          userId: _currentUser,
          roomId: _roomId,
          kind: kind,
          payloadJson: payloadJson,
          createdAt: _clock(),
        ),
      );
      _outbox = await store.outboxForUser(_currentUser);
      emit(_stateFor(snapshot));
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

    // Nov pokusaj brise staru poruku, da se i ponovljen neuspeh prikaze.
    if (state case ProposalsLoaded(voteUnsent: true)) emit(_stateFor(snapshot));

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
      // Glasanje je namerno samo uz mrezu (KT3): ne ulazi u red, ali sa
      // kesom ne brise ekran sobe — poslednji snimak ostaje, a korisnik
      // saznaje da glas nije poslat (`voteUnsent`).
      if (_offlineStore != null) {
        _sync = SyncStatus(
          refreshedAt: _sync.refreshedAt,
          failure: RefreshFailure.noConnection,
        );
        emit(_stateFor(snapshot, voteUnsent: true));
      } else {
        emit(const ProposalsError());
      }
    }
  }

  /// Izmena stanja predloga (povlacenje, uklanjanje, pustena): pravilo iz
  /// domena, pa server ili red. Dok ceka u redu, predlog na ekranu ostaje
  /// kakav je na serveru, pa posle odbijanja nema sta da se vraca.
  Future<void> _onChanged(
    OutboxKind kind,
    ProposalId proposalId,
    Emitter<ProposalListState> emit,
  ) async {
    final snapshot = _currentSnapshot;
    if (snapshot == null) return;
    final proposal =
        snapshot.proposals.where((p) => p.id == proposalId).firstOrNull;
    if (proposal == null) return;

    final violation = _changeError(kind, snapshot.room, proposal);
    if (violation != null) {
      emit(_stateFor(snapshot, ruleError: violation));
      return;
    }

    final store = _offlineStore;
    final payload = proposalChangePayload(proposalId);
    if (store != null && _sync.failure == RefreshFailure.noConnection) {
      await _enqueue(store, emit, snapshot, kind: kind, payloadJson: payload);
      return;
    }

    final key = store == null ? null : newIdempotencyKey();
    try {
      final changed = await _repository.changeProposal(
        kind,
        roomId: _roomId,
        proposalId: proposalId,
        idempotencyKey: key,
      );
      final after = RoomSnapshot(
        room: snapshot.room,
        round: snapshot.round,
        proposals: [
          for (final p in snapshot.proposals) p.id == changed.id ? changed : p,
        ],
        votes: snapshot.votes,
      );
      await _cacheSnapshot(after, _clock());
      emit(_stateFor(after));
    } on ServerRejected catch (rejected) {
      await _onRejected(rejected, emit);
    } on Exception {
      if (store != null && key != null) {
        _sync = SyncStatus(
          refreshedAt: _sync.refreshedAt,
          failure: RefreshFailure.noConnection,
        );
        await _enqueue(
          store,
          emit,
          snapshot,
          kind: kind,
          payloadJson: payload,
          idempotencyKey: key,
        );
      } else {
        emit(const ProposalsError());
      }
    }
  }

  /// Pravilo iz domena za izmenu [kind], ili `null` kad je dozvoljena.
  ProposalRuleError? _changeError(
    OutboxKind kind,
    Room room,
    Proposal proposal,
  ) =>
      switch (kind) {
        OutboxKind.withdrawProposal =>
          checkCanWithdraw(user: _user, proposal: proposal).error,
        OutboxKind.removeProposal => _firstViolation([
            checkAllowed(user: _user, action: UserAction.removeProposal),
            checkRemovable(proposal: proposal),
          ]),
        OutboxKind.markPlayed => checkCanMarkPlayed(
            user: _user,
            room: room,
            proposal: proposal,
          ).error,
        OutboxKind.proposeSong => null,
      };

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
    bool voteUnsent = false,
  }) {
    final effectiveSync = sync ?? _sync;
    if (snapshot.proposals.isEmpty) {
      return ProposalsEmpty(snapshot, sync: effectiveSync, outbox: _outbox);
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
      voteUnsent: voteUnsent,
      sync: effectiveSync,
      outbox: _outbox,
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
