// Tab Pretraga: nadji pesmu pa je predlozi — bez kucanja naslova rucno.
//
// Dva izvora rezultata: (a) postojeci predlozi sobe koji matchuju upit
// ("da li je neko vec predlozio"), sa stanjem i glasanjem; (b) stub
// katalog pesama kojih nema u sobi, sa dugmetom "Predlozi" (prava pretraga
// kataloga stize u KT2). Pravila proverava Bloc domenom: prolaz vodi
// nazad na Glasaj (`onAccepted`), prekrsaj ostaje ovde uz postojeci
// SnackBar sa srpskom porukom. Forma za rucni unos ostaje (link na dnu).
//
// KT3: kad nema mreze, predlog ne pada u gresku nego ulazi u red
// operacija — ekran dobija stanje sa istom pesmom u `outbox` (pending),
// pokazuje poruku da ceka slanje i vraca na Glasaj gde je kartica
// "Ceka slanje".
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_domain/radioroom_domain.dart';

import '../../paths.dart';
import '../shared/proposal_labels.dart';
import '../shared/vote_confirmation.dart';

/// Stub katalog za KT1 (bez servera i Spotify API-ja): par pesama kojih
/// nema u demou. Pravila se iz pretrage pokazuju kvotom aktivnih predloga.
const _catalog = [
  Song(title: 'Under Pressure', artist: 'Queen'),
  Song(title: 'Take On Me', artist: 'a-ha'),
  Song(title: 'Superstition', artist: 'Stevie Wonder'),
  Song(title: 'Wonderwall', artist: 'Oasis'),
  Song(title: 'Hips Don\'t Lie', artist: 'Shakira'),
];

class SearchTab extends StatefulWidget {
  const SearchTab({
    super.key,
    required this.focusNode,
    required this.onAccepted,
    required this.currentUser,
  });

  /// Fokus polja: skoljkа ga trazi kad FAB prebaci na ovaj tab.
  final FocusNode focusNode;

  /// Poziva se kad predlog prodje pravila — skoljkа vraca na Glasaj.
  final VoidCallback onAccepted;
  final UserId currentUser;

  @override
  State<SearchTab> createState() => _SearchTabState();
}

class _SearchTabState extends State<SearchTab> {
  final _controller = TextEditingController();
  String _query = '';
  Song? _pending;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<ProposalListBloc, ProposalListState>(
      listenWhen: (_, state) =>
          _pending != null &&
          (state is ProposalsLoaded ||
              state is ProposalsEmpty ||
              state is ProposalsError),
      listener: _onOutcome,
      child: BlocBuilder<ProposalListBloc, ProposalListState>(
        builder: (context, state) => switch (state) {
          ProposalsInitial() || ProposalsLoading() => const Center(
              child: CircularProgressIndicator(),
            ),
          ProposalsError() => const Center(
              child: Text('Pretraga trenutno nije dostupna.'),
            ),
          ProposalsEmpty(:final snapshot) => _Results(
            snapshot: snapshot,
            tally: const {},
            query: _query,
            controller: _controller,
            focusNode: widget.focusNode,
            currentUser: widget.currentUser,
            onQuery: (q) => setState(() => _query = q),
            onPropose: (song) => _propose(context, song),
          ),
          ProposalsLoaded(:final snapshot, :final tally) => _Results(
            snapshot: snapshot,
            tally: tally,
            query: _query,
            controller: _controller,
            focusNode: widget.focusNode,
            currentUser: widget.currentUser,
            onQuery: (q) => setState(() => _query = q),
            onPropose: (song) => _propose(context, song),
          ),
        },
      ),
    );
  }

  void _propose(BuildContext context, Song song) {
    _pending = song;
    context.read<ProposalListBloc>().add(ProposalAdded(song));
  }

  /// Ishod predloga koji je korisnik upravo poslao. Nepovezana stanja
  /// (npr. osvezenje iz kesa) ne diraju `_pending` — ceka se ishod bas
  /// ove akcije: pravilo, uspeh, red bez mreze ili tehnicka greska.
  void _onOutcome(BuildContext context, ProposalListState state) {
    final pending = _pending;
    if (pending == null) return;
    if (state is ProposalsError) {
      _pending = null;
      return;
    }
    final RoomSnapshot snapshot;
    final ProposalRuleError? ruleError;
    final Proposal? lastAdded;
    final List<PendingOperation> outbox;
    if (state is ProposalsLoaded) {
      snapshot = state.snapshot;
      ruleError = state.ruleError;
      lastAdded = state.lastAdded;
      outbox = state.outbox;
    } else if (state is ProposalsEmpty) {
      snapshot = state.snapshot;
      ruleError = null;
      lastAdded = null;
      outbox = state.outbox;
    } else {
      return;
    }
    // Prekrsaj pravila: SnackBar je vec prikazan globalno, ostajemo.
    if (ruleError != null) {
      _pending = null;
      return;
    }
    // Uspeh: dodat je bas predlog sa nasom pesmom → nazad na glasanje.
    // Poredjenje je `Song.==` (normalizovano: velika/mala slova i
    // razmaci ne smetaju), pa radi i kad server vrati drugaciji ID.
    if (lastAdded?.song == pending) {
      _pending = null;
      widget.onAccepted();
      return;
    }
    // Bez mreze: predlog je sacuvan u redu operacija — ista pesma ceka
    // kao `pending` operacija ove sobe.
    final queued = outbox.any(
      (op) =>
          op.roomId == snapshot.room.id &&
          op.status == OutboxStatus.pending &&
          op.kind == OutboxKind.proposeSong &&
          (songFromProposePayload(op.payloadJson)?.isSameSong(pending) ?? false),
    );
    if (!queued) return;
    _pending = null;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            'Nema veze — predlog je sačuvan i biće poslat kad se veza vrati.',
          ),
        ),
      );
    widget.onAccepted();
  }
}

class _Results extends StatelessWidget {
  const _Results({
    required this.snapshot,
    required this.tally,
    required this.query,
    required this.controller,
    required this.focusNode,
    required this.currentUser,
    required this.onQuery,
    required this.onPropose,
  });

  final RoomSnapshot snapshot;
  final Map<ProposalId, int> tally;
  final String query;
  final TextEditingController controller;
  final FocusNode focusNode;
  final UserId currentUser;
  final ValueChanged<String> onQuery;
  final ValueChanged<Song> onPropose;

  @override
  Widget build(BuildContext context) {
    final q = query.trim().toLowerCase();
    final existing = q.isEmpty
        ? const <Proposal>[]
        : snapshot.proposals
            .where(
              (p) =>
                  p.song.title.toLowerCase().contains(q) ||
                  p.song.artist.toLowerCase().contains(q),
            )
            .toList();
    // Katalog bez pesama koje su vec u sobi (njih pokriva postojeci deo).
    final catalog = q.isEmpty
        ? const <Song>[]
        : _catalog
            .where(
              (s) =>
                  (s.title.toLowerCase().contains(q) ||
                      s.artist.toLowerCase().contains(q)) &&
                  !snapshot.proposals.any((p) => p.song.isSameSong(s)),
            )
            .toList();
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 88),
      children: [
        TextField(
          controller: controller,
          focusNode: focusNode,
          decoration: const InputDecoration(
            labelText: 'Pretraži pesme',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: onQuery,
        ),
        if (q.isNotEmpty && existing.isEmpty && catalog.isEmpty)
          const ListTile(
            title: Text('Nema pogodaka — predloži ručno ispod.'),
          ),
        if (existing.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.only(top: 16),
            child: Text('Već u sobi'),
          ),
          for (final p in existing)
            _ExistingTile(
              proposal: p,
              votes: tally[p.id] ?? 0,
              isOwn: p.proposedBy == currentUser,
            ),
        ],
        if (catalog.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.only(top: 16),
            child: Text('Predloži novo'),
          ),
          for (final s in catalog)
            ListTile(
              title: Text(s.title),
              subtitle: Text(s.artist),
              trailing: FilledButton.tonal(
                onPressed: () => onPropose(s),
                child: const Text('Predloži'),
              ),
            ),
        ],
        const SizedBox(height: 16),
        TextButton(
          onPressed: () => context.go(
            newProposalPath(snapshot.room.id),
          ),
          child: const Text('ili unesi pesmu ručno'),
        ),
      ],
    );
  }
}

/// Postojeci predlog u rezultatima: stanje + glas kad ima smisla.
class _ExistingTile extends StatelessWidget {
  const _ExistingTile({
    required this.proposal,
    required this.votes,
    required this.isOwn,
  });

  final Proposal proposal;
  final int votes;
  final bool isOwn;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: () => context.go(proposalPath(proposal.roomId, proposal.id)),
      // Oznake pored naziva kao ikonice (status + tvoj predlog), bez teksta.
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              proposal.song.title,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          ProposalStatusIcon(proposal.status),
          if (isOwn) ...[
            const SizedBox(width: 4),
            const OwnProposalIcon(),
          ],
        ],
      ),
      subtitle: Text(proposal.song.artist),
      trailing: proposal.status is InVoting
          ? FilledButton.tonal(
              onPressed: () => confirmVote(context, proposal),
              child: Text('Glasaj · $votes'),
            )
          : Text('$votes'),
    );
  }
}
