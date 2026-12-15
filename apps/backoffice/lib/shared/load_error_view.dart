// Neuspelo ucitavanje u backoffice-u (KT3): radi samo uz mrezu, pa kad veze
// nema to i kaze; odbijanje servera ima svoj razlog.
import 'package:flutter/material.dart';
import 'package:radioroom_contract/radioroom_contract.dart';
import 'package:radioroom_ui/radioroom_ui.dart';

class LoadErrorView extends StatelessWidget {
  const LoadErrorView({super.key, required this.reason, required this.onRetry});

  /// Razlog odbijanja sa servera, ili `null` kad veze nema.
  final ApiError? reason;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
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
        FilledButton(
          onPressed: onRetry,
          child: const Text('Pokušaj ponovo'),
        ),
      ],
    ),
  );
}
