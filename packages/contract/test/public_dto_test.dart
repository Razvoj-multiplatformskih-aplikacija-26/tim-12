// DTO javnih ruta: krug kroz JSON i odbijanje neispravnog odgovora.
import 'dart:convert';

import 'package:radioroom_contract/radioroom_contract.dart';
import 'package:test/test.dart';

Map<String, Object?> _wire(Map<String, Object?> json) =>
    jsonDecode(jsonEncode(json)) as Map<String, Object?>;

void main() {
  final at = DateTime.utc(2027, 1, 2, 20);
  const song = PublicSongDto(title: 'Fuego', artist: 'Eleni', album: 'Album');
  const room = PublicRoomDto(id: 'r1', name: 'Petak', status: 'open');

  test('soba: krug kroz JSON cuva sve', () {
    final json = PublicRoomDetailDto(
      room: room,
      votingEndsAt: at,
      voting: const [PublicVotingSongDto(song: song, votes: 2)],
      upNext: const [PublicSongDto(title: 'A', artist: 'B')],
      recentlyPlayed: [PublicPlayedSongDto(song: song, playedAt: at)],
    ).toJson();

    expect(PublicRoomDetailDto.fromJson(_wire(json)).toJson(), json);
    expect(json['votingEndsAt'], '2027-01-02T20:00:00.000Z');
  });

  test('soba bez glasanja nema votingEndsAt', () {
    final json = const PublicRoomDetailDto(
      room: room,
      voting: [],
      upNext: [],
      recentlyPlayed: [],
    ).toJson();

    expect(json.containsKey('votingEndsAt'), isFalse);
    expect(PublicRoomDetailDto.fromJson(_wire(json)).votingEndsAt, isNull);
  });

  test('spisak soba i top lista: krug kroz JSON', () {
    final rooms = const PublicRoomListResponse(rooms: [room]).toJson();
    expect(PublicRoomListResponse.fromJson(_wire(rooms)).toJson(), rooms);

    final top = TopSongsResponse(
      songs: [TopSongDto(song: song, plays: 3, lastPlayedAt: at)],
    ).toJson();
    expect(TopSongsResponse.fromJson(_wire(top)).toJson(), top);
  });

  test('neispravan odgovor je FormatException', () {
    for (final parse in <void Function()>[
      () => PublicRoomListResponse.fromJson(const {}),
      () => PublicRoomDto.fromJson(const {'id': 'r', 'name': 'n', 'status': 'x'}),
      () => PublicSongDto.fromJson(const {'title': 'A'}),
      () => PublicRoomDetailDto.fromJson(
        const PublicRoomDetailDto(
          room: room,
          voting: [],
          upNext: [],
          recentlyPlayed: [],
        ).toJson()
          ..['votingEndsAt'] = 'sutra',
      ),
      () => TopSongsResponse.fromJson(const {
        'songs': [
          {'song': null, 'plays': 1},
        ],
      }),
    ]) {
      expect(parse, throwsFormatException);
    }
  });
}
