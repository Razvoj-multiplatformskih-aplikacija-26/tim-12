// Javni sadrzaj (KT4): domen -> DTO bez podataka o korisnicima, i top lista
// u oba smera (klijenti je citaju kao domenski `TopSong`).
import 'package:radioroom_contract/radioroom_contract.dart';
import 'package:radioroom_domain/radioroom_domain.dart';

import 'codes.dart';

/// Koliko poslednjih pustenih pesama nosi javna stranica sobe.
const maxRecentlyPlayed = 10;

String topSongsPeriodToCode(TopSongsPeriod period) => switch (period) {
  TopSongsPeriod.day => TopSongsPeriodCodes.day,
  TopSongsPeriod.week => TopSongsPeriodCodes.week,
  TopSongsPeriod.all => TopSongsPeriodCodes.all,
};

/// Kod perioda u tip; `null` za nepoznat kod.
TopSongsPeriod? topSongsPeriodFromCode(Object? code) => switch (code) {
  TopSongsPeriodCodes.day => TopSongsPeriod.day,
  TopSongsPeriodCodes.week => TopSongsPeriod.week,
  TopSongsPeriodCodes.all => TopSongsPeriod.all,
  _ => null,
};

extension SongToPublicDto on Song {
  PublicSongDto toPublicDto() =>
      PublicSongDto(title: title, artist: artist, album: album);
}

extension RoomToPublicDto on Room {
  PublicRoomDto toPublicDto() => PublicRoomDto(
    id: id.value,
    name: name,
    status: roomStatusToCode(status),
  );
}

extension TopSongToDto on TopSong {
  TopSongDto toDto() => TopSongDto(
    song: song.toPublicDto(),
    plays: plays,
    lastPlayedAt: lastPlayedAt,
  );
}

extension TopSongDtoToDomain on TopSongDto {
  TopSong toDomain() => TopSong(
    song: Song(title: song.title, artist: song.artist, album: song.album),
    plays: plays,
    lastPlayedAt: lastPlayedAt,
  );
}

/// Javna stranica sobe iz istog snimka koji dobijaju prijavljeni.
///
/// Uklonjeni, odbijeni i predlozi koji cekaju rundu se ne objavljuju; glasovi
/// su samo zbir. Glasanje postoji samo u otvorenoj sobi.
PublicRoomDetailDto publicRoomDetailToDto({
  required Room room,
  required Round round,
  required List<Proposal> proposals,
  required List<Vote> votes,
}) {
  final isOpen = room.status is RoomOpen;
  final counts = voteTally(round: round, proposals: proposals, votes: votes);
  final voting = [
    if (isOpen)
      for (final p in proposals)
        if (p.status is InVoting) p,
  ]..sort((a, b) => compareVotingOrder(a, b, counts));
  final played = [
    for (final p in proposals)
      if (p.status case Played(:final playedAt))
        PublicPlayedSongDto(song: p.song.toPublicDto(), playedAt: playedAt),
  ]..sort((a, b) => b.playedAt.compareTo(a.playedAt));

  return PublicRoomDetailDto(
    room: room.toPublicDto(),
    votingEndsAt: isOpen ? round.endsAt : null,
    voting: [
      for (final p in voting)
        PublicVotingSongDto(song: p.song.toPublicDto(), votes: counts[p.id] ?? 0),
    ],
    upNext: [
      for (final p in proposals)
        if (p.status is Winner) p.song.toPublicDto(),
    ],
    recentlyPlayed: played.take(maxRecentlyPlayed).toList(),
  );
}
