// Automatsko slanje reda operacija bez akcije korisnika (KT3, stavka 2).
//
// Red se salje:
// * pri prijavi — ukljucujuci pokretanje aplikacije sa sacuvanom sesijom
//   (`SessionRestored` -> `Authenticated`), pa operacija sacuvana pre
//   gasenja aplikacije krece odmah;
// * na tajmeru dok je korisnik prijavljen — povratak veze dok korisnik
//   stoji na ekranu (pravilo ponavljanja odlucuje kad je operacija
//   dospela; `OutboxSyncer` sam preskace pauzu i kap od 5 min);
// * na uspesno osvezavanje sobe (`_OutboxBridge` u ruteru) — brza
//   reakcija kad se veza vratila.
//
// Odjava tajmer gasi; red ostaje netaknut za svog korisnika i ne salje se
// u ime drugog.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_domain/radioroom_domain.dart';

class OutboxAutoSync extends StatefulWidget {
  const OutboxAutoSync({
    super.key,
    required this.authBloc,
    required this.syncer,
    required this.child,
    this.interval = const Duration(seconds: 30),
  });

  final AuthBloc authBloc;
  final OutboxSyncer syncer;
  final Duration interval;
  final Widget child;

  @override
  State<OutboxAutoSync> createState() => _OutboxAutoSyncState();
}

class _OutboxAutoSyncState extends State<OutboxAutoSync> {
  StreamSubscription<AuthState>? _authSub;
  Timer? _timer;
  UserId? _user;
  bool _flushing = false;

  @override
  void initState() {
    super.initState();
    _onAuth(widget.authBloc.state);
    _authSub = widget.authBloc.stream.listen(_onAuth);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _authSub?.cancel();
    super.dispose();
  }

  void _onAuth(AuthState state) {
    final user = state is Authenticated ? state.user.id : null;
    if (user == _user) return;
    _user = user;
    _timer?.cancel();
    _timer = null;
    if (user != null) {
      unawaited(_flush());
      _timer = Timer.periodic(widget.interval, (_) => unawaited(_flush()));
    }
  }

  Future<void> _flush() async {
    final user = _user;
    if (user == null || _flushing) return;
    _flushing = true;
    try {
      await widget.syncer.flushFor(user);
    } finally {
      _flushing = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
