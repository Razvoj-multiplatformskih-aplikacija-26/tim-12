// Javni sadrzaj bez prijave (KT4): `GET /public/rooms`, `/public/rooms/:id`
// i `/public/rooms/:id/top-songs?period=day|week|all`.
//
// Odvojene rute, a ne `GET /rooms` bez prijave: odgovor ima svoj DTO bez
// ijednog podatka o korisnicima, a rute za prijavljene ostaju zasticene.
// Samo citanje; jedini upis je zatvaranje istekle runde, kao i na svakom
// drugom pristupu sobi (inace bi posetilac gledao glasanje koje je isteklo).
import 'package:postgres/postgres.dart' show SessionExecutor;
import 'package:radioroom_contract/radioroom_contract.dart';
import 'package:radioroom_domain/radioroom_domain.dart';
import 'package:radioroom_mapping/radioroom_mapping.dart';
import 'package:relic/relic.dart';

import '../http/json.dart';
import 'room_store.dart';
import 'round_closing.dart';

final class PublicRoutes {
  PublicRoutes({
    required this.db,
    required this.roundLength,
    required this.clock,
  });

  final SessionExecutor db;
  final Duration roundLength;
  final DateTime Function() clock;

  void mount(RelicApp app) {
    app
      ..get('/public/rooms', list)
      ..get('/public/rooms/:id', show)
      ..get('/public/rooms/:id/top-songs', top);
  }

  Future<Response> list(Request request) async {
    final rooms = await db.run(loadRooms);
    return jsonResponse(
      PublicRoomListResponse(
        rooms: [for (final room in rooms) room.toPublicDto()],
      ).toJson(),
    );
  }

  Future<Response> show(Request request) => db.runTx((tx) async {
    final opened = await openRoomView(
      tx,
      RoomId(request.rawPathParameters[#id]!),
      clock: clock,
      roundLength: roundLength,
    );
    if (opened == null) return errorResponse(ErrorCodes.roomNotFound);
    final view = opened.view;
    return jsonResponse(
      publicRoomDetailToDto(
        room: view.room,
        round: view.round,
        proposals: view.proposals,
        votes: view.votes,
      ).toJson(),
    );
  });

  /// `period` je obavezan; nepoznat je `400 bad_request`.
  Future<Response> top(Request request) async {
    final period = topSongsPeriodFromCode(
      request.url.queryParameters['period'],
    );
    if (period == null) return errorResponse(ErrorCodes.badRequest);

    final played = await db.run(
      (session) => loadPlayedProposals(
        session,
        RoomId(request.rawPathParameters[#id]!),
      ),
    );
    if (played == null) return errorResponse(ErrorCodes.roomNotFound);
    final songs = topSongs(proposals: played, period: period, now: clock());
    return jsonResponse(
      TopSongsResponse(songs: [for (final song in songs) song.toDto()])
          .toJson(),
    );
  }
}
