// Payload operacija u redu (KT3): isti DTO JSON koji se salje i online.
//
// Payload se pravi jednom — pri upisu u red ili pri online pozivu koji je
// pao u letu — i cuva doslovno, da ponovni pokusaj bude isti zahtev (isti
// hash na serveru za idempotenciju). Zato i online put i red koriste iste
// funkcije iz ovog fajla.
import 'dart:convert';

import 'package:radioroom_contract/radioroom_contract.dart';
import 'package:radioroom_domain/radioroom_domain.dart';
import 'package:radioroom_mapping/radioroom_mapping.dart';

/// Telo `POST /rooms/:id/proposals` za [song] (`CreateProposalRequest`).
String proposeSongPayload(Song song) =>
    jsonEncode(CreateProposalRequest(song: song.toDto()).toJson());

/// Telo izmene predloga (`…/withdraw`, `…/remove`, `…/played`) — uvek
/// `{proposalId}`, da telo bude isto bez obzira kako je poziv stigao (online ili iz reda).
String proposalChangePayload(ProposalId proposalId) =>
    jsonEncode({'proposalId': proposalId.value});

/// Pesma iz sacuvanog payload-a predloga, ili `null` kad je payload
/// ostecen (rucno dirana baza) — tada operacija ne moze da se posalje.
Song? songFromProposePayload(String payloadJson) {
  try {
    return CreateProposalRequest.fromJson(_map(payloadJson)).song.toDomain();
  } on FormatException {
    return null;
  }
}

/// ID predloga iz sacuvanog payload-a izmene predloga, ili `null` kad je
/// payload ostecen.
ProposalId? proposalIdFromPayload(String payloadJson) {
  try {
    final value = _map(payloadJson)['proposalId'];
    return value is String && value.isNotEmpty ? ProposalId(value) : null;
  } on FormatException {
    return null;
  }
}

Map<String, Object?> _map(String json) {
  final decoded = jsonDecode(json);
  if (decoded is! Map) {
    throw const FormatException('Payload operacije nije JSON objekat');
  }
  return {for (final entry in decoded.entries) '${entry.key}': entry.value};
}
