// Obavestenje o odbijenoj operaciji iz reda (KT3, stavka 3).
//
// Stoji iznad svih ekrana (`MaterialApp.builder`), a cita trajni red: zato
// korisnik saznaje za odbijanje i kad nije na ekranu te operacije ili je
// aplikacija u medjuvremenu bila ugasena. Operacija izlazi iz reda tek na
// "U redu". Prikazuje se samo red prijavljenog korisnika.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_domain/radioroom_domain.dart';

import 'room/shared/operation_labels.dart';

class RejectedNotices extends StatefulWidget {
  const RejectedNotices({
    super.key,
    required this.authBloc,
    required this.store,
    required this.child,
  });

  final AuthBloc authBloc;
  final OfflineStore store;
  final Widget child;

  @override
  State<RejectedNotices> createState() => _RejectedNoticesState();
}

class _RejectedNoticesState extends State<RejectedNotices> {
  late final StreamSubscription<AuthState> _authSub;
  StreamSubscription<List<PendingOperation>>? _outboxSub;
  UserId? _user;

  List<PendingOperation> _rejected = const [];

  /// Naslovi pesama po kljucu operacije; citaju se iz kesa sobe.
  final _titles = <String, String?>{};

  @override
  void initState() {
    super.initState();
    _onAuth(widget.authBloc.state);
    _authSub = widget.authBloc.stream.listen(_onAuth);
  }

  @override
  void dispose() {
    unawaited(_authSub.cancel());
    unawaited(_outboxSub?.cancel());
    super.dispose();
  }

  void _onAuth(AuthState state) {
    final user = state is Authenticated ? state.user.id : null;
    if (user == _user) return;
    _user = user;
    unawaited(_outboxSub?.cancel());
    _outboxSub = null;
    _titles.clear();
    if (_rejected.isNotEmpty) setState(() => _rejected = const []);
    if (user != null) {
      _outboxSub = widget.store
          .watchOutboxForUser(user)
          .listen((outbox) => _onOutbox(user, outbox));
    }
  }

  Future<void> _onOutbox(UserId user, List<PendingOperation> outbox) async {
    final rejected = [
      for (final op in outbox)
        if (op.status == OutboxStatus.rejected) op,
    ];
    for (final op in rejected) {
      if (_titles.containsKey(op.idempotencyKey)) continue;
      RoomSnapshot? room;
      try {
        room = (await widget.store.readRoom(op.roomId))?.snapshot;
      } on Exception {
        // Bez naslova pesme obavestenje i dalje ima razlog.
      }
      // Dok se kes citao, stigao je drugi korisnik ili kraj aplikacije.
      if (!mounted || _user != user) return;
      _titles[op.idempotencyKey] = operationSongTitle(op, room);
    }
    if (rejected.isEmpty && _rejected.isEmpty) return;
    setState(() => _rejected = rejected);
  }

  Future<void> _acknowledge(PendingOperation operation) =>
      widget.store.acknowledgeRejected(operation.idempotencyKey);

  @override
  Widget build(BuildContext context) {
    final operation = _rejected.firstOrNull;
    // Isto stablo sa obavestenjem i bez njega: navigacija ispod se ne gubi.
    return Column(
      children: [
        if (operation != null)
          _Notice(
            title: rejectionTitle(
              operation.kind,
              _titles[operation.idempotencyKey],
            ),
            reason: rejectionReason(operation),
            more: _rejected.length - 1,
            onAcknowledge: () => _acknowledge(operation),
          ),
        Expanded(
          key: const ValueKey('app'),
          child: MediaQuery.removePadding(
            context: context,
            removeTop: operation != null,
            child: widget.child,
          ),
        ),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.title,
    required this.reason,
    required this.more,
    required this.onAcknowledge,
  });

  final String title;
  final String reason;

  /// Koliko jos odbijenih ceka iza ove.
  final int more;
  final VoidCallback onAcknowledge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onErrorContainer;
    return Material(
      color: theme.colorScheme.errorContainer,
      child: SafeArea(
        bottom: false,
        child: Semantics(
          liveRegion: true,
          child: ListTile(
            iconColor: color,
            textColor: color,
            leading: const Icon(Icons.error_outline),
            title: Text(title),
            subtitle: Text(more == 0 ? reason : '$reason (još $more)'),
            trailing: TextButton(
              onPressed: onAcknowledge,
              child: const Text('U redu'),
            ),
          ),
        ),
      ),
    );
  }
}
