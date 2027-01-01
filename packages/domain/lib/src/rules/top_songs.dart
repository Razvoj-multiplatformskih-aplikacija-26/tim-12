// Top lista sobe (KT4): koje su pesme najvise pustane u izabranom periodu.
//
// Cista projekcija nad predlozima, kao `currentPlaying`: server je racuna za
// javni veb i mobilnu, a pravilo poretka je samo ovde.
import '../models/proposal.dart';
import '../models/song.dart';
import '../states/proposal_status.dart';

/// Period top liste, unazad od sadasnjeg trenutka.
enum TopSongsPeriod {
  day(Duration(hours: 24)),
  week(Duration(days: 7)),
  all(null);

  const TopSongsPeriod(this.length);

  /// Duzina perioda; `null` znaci bez ogranicenja.
  final Duration? length;
}

/// Pesma na top listi: koliko puta i kad je poslednji put pustena.
final class TopSong {
  const TopSong({
    required this.song,
    required this.plays,
    required this.lastPlayedAt,
  });

  final Song song;
  final int plays;
  final DateTime lastPlayedAt;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TopSong &&
          other.song == song &&
          other.plays == plays &&
          other.lastPlayedAt == lastPlayedAt;

  @override
  int get hashCode => Object.hash(song, plays, lastPlayedAt);

  @override
  String toString() => 'TopSong($song, $plays)';
}

/// Najvise [limit] pesama pustenih u periodu [period] do trenutka [now].
///
/// Ista pesma se broji zajedno i kad je drugacije otkucana (`Song` poredi
/// bez velikih slova i razmaka); prikazuje se onako kako je poslednji put
/// pustena. Poredak: broj pustanja opadajuce, pa skorije pustena, pa naslov
/// i izvodjac za potpuni determinizam. Pustanje tacno na granici perioda se
/// broji, a ono u buducnosti ne (granica se ne veruje).
List<TopSong> topSongs({
  required Iterable<Proposal> proposals,
  required TopSongsPeriod period,
  required DateTime now,
  int limit = 10,
}) {
  final length = period.length;
  final from = length == null ? null : now.subtract(length);
  final bySong = <Song, TopSong>{};
  for (final p in proposals) {
    final status = p.status;
    if (status is! Played) continue;
    final at = status.playedAt;
    if (at.isAfter(now) || (from != null && at.isBefore(from))) continue;
    final known = bySong[p.song];
    final isLatest = known == null || at.isAfter(known.lastPlayedAt);
    bySong[p.song] = TopSong(
      song: isLatest ? p.song : known.song,
      plays: (known?.plays ?? 0) + 1,
      lastPlayedAt: isLatest ? at : known.lastPlayedAt,
    );
  }
  return (bySong.values.toList()..sort(_compareTopSongs)).take(limit).toList();
}

int _compareTopSongs(TopSong a, TopSong b) {
  final byPlays = b.plays.compareTo(a.plays);
  if (byPlays != 0) return byPlays;
  final byTime = b.lastPlayedAt.compareTo(a.lastPlayedAt);
  if (byTime != 0) return byTime;
  final byTitle = a.song.title.compareTo(b.song.title);
  if (byTitle != 0) return byTitle;
  return a.song.artist.compareTo(b.song.artist);
}
