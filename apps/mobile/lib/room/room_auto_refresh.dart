// Tiho osvezavanje otvorene sobe (KT3, stavka 1 i 3).
//
// Dok je soba otvorena, na svakih [interval] trazi sveze podatke: indikator
// tako prati stvarno stanje veze i bez akcije korisnika, a izmene drugih
// uredjaja stizu na ekran. Tajmer zivi koliko i ruta sobe.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';

class RoomAutoRefresh extends StatefulWidget {
  const RoomAutoRefresh({
    super.key,
    required this.child,
    this.interval = const Duration(seconds: 30),
  });

  final Duration interval;
  final Widget child;

  @override
  State<RoomAutoRefresh> createState() => _RoomAutoRefreshState();
}

class _RoomAutoRefreshState extends State<RoomAutoRefresh> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    final bloc = context.read<ProposalListBloc>();
    _timer = Timer.periodic(widget.interval, (_) {
      if (!bloc.isClosed) bloc.add(const ProposalsRefreshRequested());
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
