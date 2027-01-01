// DTO javnih ruta (`/public/…`, KT4): sadrzaj koji se cita bez prijave.
//
// Posebni tipovi, a ne `RoomDto` i `ProposalDto` sa izostavljenim poljima:
// ovde nema polja za korisnika, pa ID domacina, predlagaca ili glasaca ne
// moze slucajno da procuri. Pesma je bez linkova (omot, spoljni link): njih
// unose korisnici, a javna stranica bi ih otvarala svakom posetiocu.
import 'wire_codes.dart';

/// Pesma na javnom vebu.
final class PublicSongDto {
  const PublicSongDto({required this.title, required this.artist, this.album});

  final String title;
  final String artist;
  final String? album;

  factory PublicSongDto.fromJson(Object? json) {
    final map = _map(json);
    return PublicSongDto(
      title: _field(map, 'title'),
      artist: _field(map, 'artist'),
      album: _field(map, 'album'),
    );
  }

  Map<String, Object?> toJson() => {
    'title': title,
    'artist': artist,
    if (album != null) 'album': album,
  };
}

/// Soba na javnom spisku; [status] je jedan od [RoomStatusCodes].
final class PublicRoomDto {
  const PublicRoomDto({
    required this.id,
    required this.name,
    required this.status,
  });

  final String id;
  final String name;
  final String status;

  factory PublicRoomDto.fromJson(Object? json) {
    final map = _map(json);
    final status = _field<String>(map, 'status');
    if (!RoomStatusCodes.all.contains(status)) {
      throw FormatException('PublicRoomDto.status nepoznat: $status');
    }
    return PublicRoomDto(
      id: _field(map, 'id'),
      name: _field(map, 'name'),
      status: status,
    );
  }

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'status': status};
}

/// `GET /public/rooms`: `{rooms: [...]}`.
final class PublicRoomListResponse {
  const PublicRoomListResponse({required this.rooms});

  final List<PublicRoomDto> rooms;

  factory PublicRoomListResponse.fromJson(Map<String, Object?> json) =>
      PublicRoomListResponse(
        rooms: _list(json, 'rooms', PublicRoomDto.fromJson),
      );

  Map<String, Object?> toJson() => {
    'rooms': [for (final room in rooms) room.toJson()],
  };
}

/// Pesma u glasanju sa brojem glasova (bez toga ko je glasao).
final class PublicVotingSongDto {
  const PublicVotingSongDto({required this.song, required this.votes});

  final PublicSongDto song;
  final int votes;

  factory PublicVotingSongDto.fromJson(Object? json) {
    final map = _map(json);
    return PublicVotingSongDto(
      song: PublicSongDto.fromJson(map['song']),
      votes: _field(map, 'votes'),
    );
  }

  Map<String, Object?> toJson() => {'song': song.toJson(), 'votes': votes};
}

/// Pustena pesma i trenutak pustanja.
final class PublicPlayedSongDto {
  const PublicPlayedSongDto({required this.song, required this.playedAt});

  final PublicSongDto song;
  final DateTime playedAt;

  factory PublicPlayedSongDto.fromJson(Object? json) {
    final map = _map(json);
    return PublicPlayedSongDto(
      song: PublicSongDto.fromJson(map['song']),
      playedAt: _time(map, 'playedAt'),
    );
  }

  Map<String, Object?> toJson() => {
    'song': song.toJson(),
    'playedAt': wireTime(playedAt),
  };
}

/// `GET /public/rooms/:id`: sadrzaj javne stranice sobe.
final class PublicRoomDetailDto {
  const PublicRoomDetailDto({
    required this.room,
    required this.voting,
    required this.upNext,
    required this.recentlyPlayed,
    this.votingEndsAt,
  });

  final PublicRoomDto room;

  /// Kraj tekuce runde; `null` kad soba nije otvorena (nema glasanja).
  final DateTime? votingEndsAt;

  /// Pesme u glasanju, vodeca prva.
  final List<PublicVotingSongDto> voting;

  /// Pobednici koji cekaju pustanje.
  final List<PublicSongDto> upNext;

  /// Poslednje pustene, najskorija prva.
  final List<PublicPlayedSongDto> recentlyPlayed;

  factory PublicRoomDetailDto.fromJson(Map<String, Object?> json) =>
      PublicRoomDetailDto(
        room: PublicRoomDto.fromJson(json['room']),
        votingEndsAt: json['votingEndsAt'] == null
            ? null
            : _time(json, 'votingEndsAt'),
        voting: _list(json, 'voting', PublicVotingSongDto.fromJson),
        upNext: _list(json, 'upNext', PublicSongDto.fromJson),
        recentlyPlayed: _list(
          json,
          'recentlyPlayed',
          PublicPlayedSongDto.fromJson,
        ),
      );

  Map<String, Object?> toJson() => {
    'room': room.toJson(),
    if (votingEndsAt case final at?) 'votingEndsAt': wireTime(at),
    'voting': [for (final item in voting) item.toJson()],
    'upNext': [for (final song in upNext) song.toJson()],
    'recentlyPlayed': [for (final item in recentlyPlayed) item.toJson()],
  };
}

/// Periodi top liste na mrezi (`?period=`).
abstract final class TopSongsPeriodCodes {
  static const day = 'day';
  static const week = 'week';
  static const all = 'all';
}

/// Pesma na top listi.
final class TopSongDto {
  const TopSongDto({
    required this.song,
    required this.plays,
    required this.lastPlayedAt,
  });

  final PublicSongDto song;
  final int plays;
  final DateTime lastPlayedAt;

  factory TopSongDto.fromJson(Object? json) {
    final map = _map(json);
    return TopSongDto(
      song: PublicSongDto.fromJson(map['song']),
      plays: _field(map, 'plays'),
      lastPlayedAt: _time(map, 'lastPlayedAt'),
    );
  }

  Map<String, Object?> toJson() => {
    'song': song.toJson(),
    'plays': plays,
    'lastPlayedAt': wireTime(lastPlayedAt),
  };
}

/// `GET /public/rooms/:id/top-songs?period=…`: `{songs: [...]}`, prva je
/// najvise pustana.
final class TopSongsResponse {
  const TopSongsResponse({required this.songs});

  final List<TopSongDto> songs;

  factory TopSongsResponse.fromJson(Map<String, Object?> json) =>
      TopSongsResponse(songs: _list(json, 'songs', TopSongDto.fromJson));

  Map<String, Object?> toJson() => {
    'songs': [for (final song in songs) song.toJson()],
  };
}

Map<Object?, Object?> _map(Object? json) =>
    json is Map ? json : throw const FormatException('Ocekivan JSON objekat');

T _field<T>(Map<Object?, Object?> json, String key) {
  final value = json[key];
  return value is T
      ? value
      : throw FormatException('Polje $key nije ispravno: $value');
}

DateTime _time(Map<Object?, Object?> json, String key) =>
    DateTime.tryParse('${json[key]}') ??
    (throw FormatException('Polje $key nije datum: ${json[key]}'));

List<T> _list<T>(
  Map<Object?, Object?> json,
  String key,
  T Function(Object? json) parse,
) => [for (final item in _field<List<Object?>>(json, key)) parse(item)];
