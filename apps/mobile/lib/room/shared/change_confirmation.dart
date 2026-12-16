// Potvrda izmene predloga (povlacenje, uklanjanje, pustena) — nijedna se
// ne vraca.
//
// Posle potvrde ekran samo salje dogadjaj; da li je izmena dozvoljena
// proverava domen u Bloc-u, a zatim i server.
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_domain/radioroom_domain.dart';

Future<void> confirmWithdraw(BuildContext context, Proposal proposal) =>
    _confirm(
      context,
      title: 'Povući „${proposal.song.title}“?',
      text: 'Predlog izlazi iz sobe i ne broji se u tvoja 3 aktivna predloga.',
      action: 'Povuci',
      event: ProposalWithdrawn(proposal.id),
    );

Future<void> confirmRemove(BuildContext context, Proposal proposal) => _confirm(
  context,
  title: 'Ukloniti „${proposal.song.title}“?',
  text: 'Predlog izlazi iz sobe za sve i ne može da se vrati.',
  action: 'Ukloni',
  event: ProposalRemoved(proposal.id),
);

Future<void> confirmMarkPlayed(BuildContext context, Proposal proposal) =>
    _confirm(
      context,
      title: '„${proposal.song.title}“ je puštena?',
      text: 'Ista pesma ne može ponovo da se predloži u roku od sat vremena.',
      action: 'Puštena je',
      event: ProposalMarkedPlayed(proposal.id),
    );

Future<void> _confirm(
  BuildContext context, {
  required String title,
  required String text,
  required String action,
  required ProposalListEvent event,
}) async {
  final bloc = context.read<ProposalListBloc>();
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(text),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Otkaži'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(action),
        ),
      ],
    ),
  );
  if (confirmed ?? false) bloc.add(event);
}
