// Ekran tehnicke greske sobe — zajednicki za listu i detalj predloga.
//
// Greska nosi samo razlog (standard: poruku bira aplikacija); "Pokusaj ponovo"
// salje `ProposalsRequested`.
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_contract/radioroom_contract.dart';
import 'package:radioroom_ui/radioroom_ui.dart';

class RoomErrorView extends StatelessWidget {
  const RoomErrorView({super.key, this.reason});

  /// Razlog odbijanja sa servera, ili `null` kad veze nema.
  final ApiError? reason;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            reason == null ? Icons.cloud_off : Icons.error_outline,
            size: 48,
            color: Theme.of(context).colorScheme.error,
          ),
          const SizedBox(height: 16),
          Text(failureMessage(reason), textAlign: TextAlign.center),
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () => context.read<ProposalListBloc>().add(
              const ProposalsRequested(),
            ),
            icon: const Icon(Icons.refresh),
            label: const Text('Pokušaj ponovo'),
          ),
        ],
      ),
    ),
  );
}
