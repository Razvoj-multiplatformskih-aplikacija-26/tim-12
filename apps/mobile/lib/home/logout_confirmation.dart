// Odjava (KT3, stavka 4): neposlate operacije se ne brisu tiho.
//
// Kad red nije prazan, korisnik pre odjave saznaje koliko izmena ceka i sta
// ce biti sa njima: ostaju na uredjaju i salju se kad se on ponovo prijavi.
// Odbaceno: slanje pre odjave (bez mreze nema kraja) i brisanje reda.
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';

Future<void> confirmLogout(BuildContext context, OfflineStore? store) async {
  final auth = context.read<AuthBloc>();
  final unsent = await unsentCount(auth.state, store);
  if (unsent > 0) {
    if (!context.mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Imaš neposlate izmene'),
        content: Text(
          'Broj izmena koje čekaju slanje: $unsent. Ostaju sačuvane na ovom '
          'uređaju i biće poslate kad se ponovo prijaviš. '
          'Drugi korisnik ih ne vidi.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Otkaži'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Odjavi se'),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false)) return;
  }
  auth.add(const LogoutRequested());
}

/// Koliko izmena prijavljenog korisnika jos ceka slanje.
Future<int> unsentCount(AuthState state, OfflineStore? store) async {
  if (store == null || state is! Authenticated) return 0;
  try {
    final outbox = await store.outboxForUser(state.user.id);
    return outbox.where((op) => op.status == OutboxStatus.pending).length;
  } on Exception {
    // Kvar baze ne sme da zakljuca korisnika u prijavi.
    return 0;
  }
}
