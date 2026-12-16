// Tiho osvezavanje otvorenog ekrana (KT3, stavka 1 i 3): soba i lista soba.
//
// Na svakih [interval] ekran trazi sveze podatke: indikator tako prati
// stvarno stanje veze i bez akcije korisnika, a izmene drugih uredjaja stizu
// same. Tajmer zivi koliko i ruta.
import 'dart:async';

import 'package:flutter/widgets.dart';

class AutoRefresh extends StatefulWidget {
  const AutoRefresh({
    super.key,
    required this.onTick,
    required this.child,
    this.interval = const Duration(seconds: 30),
  });

  /// Salje dogadjaj osvezavanja Bloc-u iznad ovog widgeta.
  final void Function(BuildContext context) onTick;
  final Duration interval;
  final Widget child;

  @override
  State<AutoRefresh> createState() => _AutoRefreshState();
}

class _AutoRefreshState extends State<AutoRefresh> {
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(widget.interval, (_) => widget.onTick(context));
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
