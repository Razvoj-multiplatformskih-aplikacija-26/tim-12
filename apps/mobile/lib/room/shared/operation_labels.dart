// Tekstovi operacija iz reda (KT3): dok cekaju slanje i kad ih server odbije.
import 'dart:convert';

import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_contract/radioroom_contract.dart';
import 'package:radioroom_ui/radioroom_ui.dart';

/// Naziv operacije, npr. uz „čeka slanje“.
String operationLabel(OutboxKind kind) => switch (kind) {
  OutboxKind.proposeSong => 'Predlog',
  OutboxKind.withdrawProposal => 'Povlačenje',
  OutboxKind.removeProposal => 'Uklanjanje',
  OutboxKind.markPlayed => 'Puštanje',
};

/// Naslov pesme na koju se operacija odnosi, ili `null` kad vise nije poznat
/// (predlog je samo ID, a kes sobe je u medjuvremenu obrisan).
String? operationSongTitle(PendingOperation operation, RoomSnapshot? room) {
  if (operation.kind == OutboxKind.proposeSong) {
    return songFromProposePayload(operation.payloadJson)?.title;
  }
  final id = proposalIdFromPayload(operation.payloadJson);
  return room?.proposals.where((p) => p.id == id).firstOrNull?.song.title;
}

/// Sta nije uspelo, npr. „Fuego“ nije označena kao puštena.
String rejectionTitle(OutboxKind kind, String? songTitle) {
  final song = songTitle == null ? 'Pesma' : '„$songTitle“';
  return switch (kind) {
    OutboxKind.proposeSong => '$song nije predložena.',
    OutboxKind.withdrawProposal => '$song nije povučena.',
    OutboxKind.removeProposal => '$song nije uklonjena.',
    OutboxKind.markPlayed => '$song nije označena kao puštena.',
  };
}

/// Razlog odbijanja, istim tekstom kao kad server odbije odmah.
String rejectionReason(PendingOperation operation) {
  Object? data;
  try {
    data = jsonDecode(operation.rejectionDataJson ?? '{}');
  } on FormatException {
    data = null;
  }
  return serverMessage(
    ApiError.fromJson({'code': operation.rejectionCode, 'data': data}),
  );
}
