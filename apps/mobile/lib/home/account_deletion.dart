// Brisanje naloga (KT4): meni naloga, potvrda i ishod.
//
// Potvrda kaze sta nestaje, a sta ostaje, pre nego sto se ista posalje.
// Uspeh ekran ne crta: cuvar ruta vodi na prijavu, koja ga potvrdjuje. Kad
// brisanje ne uspe, korisnik ostaje prijavljen i vidi razlog.
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_domain/radioroom_domain.dart';
import 'package:radioroom_ui/radioroom_ui.dart';

import 'logout_confirmation.dart';

/// Meni naloga u vrhu pocetne. Bez prava na brisanje (moderator) ga nema;
/// pravo odlucuje domen, a server ga proverava ponovo.
class AccountMenu extends StatelessWidget {
  const AccountMenu({super.key, this.offlineStore});

  final OfflineStore? offlineStore;

  @override
  Widget build(BuildContext context) => BlocConsumer<AuthBloc, AuthState>(
    listenWhen: (_, state) =>
        state is Authenticated && state.deletion is AccountDeletionFailed,
    listener: (context, state) {
      if (state case Authenticated(
        deletion: AccountDeletionFailed(:final reason),
      )) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('Nalog nije obrisan. ${failureMessage(reason)}'),
            ),
          );
      }
    },
    builder: (context, state) {
      if (state is! Authenticated) return const SizedBox.shrink();
      final allowed = checkAllowed(
        user: state.user,
        action: UserAction.deleteAccount,
      );
      if (!allowed.isValid) return const SizedBox.shrink();
      if (state.deletion is AccountDeletionInProgress) {
        return const Padding(
          padding: EdgeInsets.all(Spacing.m),
          child: SizedBox.square(
            dimension: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              semanticsLabel: 'Brisanje naloga',
            ),
          ),
        );
      }
      return PopupMenuButton<void>(
        tooltip: 'Nalog',
        icon: const Icon(Icons.manage_accounts),
        itemBuilder: (_) => [
          PopupMenuItem(
            onTap: () => _confirmDeletion(context, state.user, offlineStore),
            child: const Text('Obriši nalog'),
          ),
        ],
      );
    },
  );
}

Future<void> _confirmDeletion(
  BuildContext context,
  User user,
  OfflineStore? store,
) async {
  final auth = context.read<AuthBloc>();
  final unsent = await unsentCount(auth.state, store);
  if (!context.mounted) return;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) {
      final scheme = Theme.of(context).colorScheme;
      return AlertDialog(
        scrollable: true,
        title: const Text('Obrisati nalog?'),
        content: Text(
          [
            'Nalog „${user.displayName}“ se briše zauvek, zajedno sa imenom, '
                'lozinkom i svim prijavama. Ovo ne može da se poništi.',
            'Pesme u glasanju, ranije pesme i glasovi ostaju bez tvog imena. '
                'Pesme koje čekaju rundu se uklanjaju.',
            if (user.role == Role.host) 'Sobe koje vodiš se zatvaraju.',
            if (unsent > 0)
              'Izmene koje čekaju slanje ($unsent) se brišu i neće biti '
                  'poslate.',
          ].join('\n\n'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Otkaži'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Obriši nalog'),
          ),
        ],
      );
    },
  );
  if (confirmed ?? false) auth.add(const AccountDeletionRequested());
}
