// Javni sadrzaj: sta stranica sobe pokazuje, a sta nikad ne izlazi.
import 'dart:convert';

import 'package:radioroom_contract/radioroom_contract.dart';
import 'package:radioroom_domain/radioroom_domain.dart';
import 'package:radioroom_mapping/radioroom_mapping.dart';
import 'package:test/test.dart';

final _now = DateTime.utc(2027, 1, 2, 20);
final _round = Round(
  id: const RoundId('tajna-runda'),
  roomId: const RoomId('r1'),
  startsAt: _now,
  endsAt: _now.add(const Duration(minutes: 10)),
);

Proposal _proposal(String title, ProposalStatus status) => Proposal(
  id: ProposalId('tajna-$title'),
  roomId: const RoomId('r1'),
  song: Song(
    title: title,
    artist: 'X',
    externalLink: 'javascript:tajna',
    coverUrl: 'https://tajna.example/a.jpg',
  ),
  proposedBy: const UserId('tajna-korisnik'),
  proposedAt: _now,
  status: status,
);

Vote _vote(String id, String title) => Vote(
  id: VoteId('tajna-$id'),
  roundId: _round.id,
  proposalId: ProposalId('tajna-$title'),
  voterId: UserId('tajna-$id'),
  castAt: _now,
);

PublicRoomDetailDto _detail({RoomStatus status = const RoomOpen()}) =>
    publicRoomDetailToDto(
      room: Room(
        id: const RoomId('r1'),
        name: 'Petak',
        hostId: const UserId('tajna-domacin'),
        status: status,
      ),
      round: _round,
      proposals: [
        _proposal('Bez glasa', const InVoting()),
        _proposal('Vodeca', const InVoting()),
        _proposal('Pobednik', const Winner()),
        _proposal('Ceka', const Proposed()),
        _proposal('Odbijena', const Rejected()),
        _proposal('Uklonjena', const Removed()),
        for (var i = 11; i >= 0; i--)
          _proposal('Pustena $i', Played(_now.subtract(Duration(hours: i)))),
      ],
      votes: [_vote('v1', 'Vodeca'), _vote('v2', 'Vodeca')],
    );

void main() {
  test('glasanje je poredjano, pustene su najskorije prve i ogranicene', () {
    final detail = _detail();
    expect(
      [for (final v in detail.voting) (v.song.title, v.votes)],
      [('Vodeca', 2), ('Bez glasa', 0)],
    );
    expect(detail.votingEndsAt, _round.endsAt);
    expect(detail.upNext.map((s) => s.title), ['Pobednik']);
    expect(detail.recentlyPlayed, hasLength(maxRecentlyPlayed));
    expect(detail.recentlyPlayed.first.song.title, 'Pustena 0');
  });

  test('korisnici, ID-jevi, linkovi i uklonjene pesme ne izlaze', () {
    final json = jsonEncode(_detail().toJson());
    for (final hidden in ['tajna', 'Ceka', 'Odbijena', 'Uklonjena']) {
      expect(json, isNot(contains(hidden)));
    }
  });

  test('pauzirana i zatvorena soba nemaju glasanje, istorija ostaje', () {
    for (final status in const [RoomPaused(), RoomClosed()]) {
      final detail = _detail(status: status);
      expect(detail.voting, isEmpty);
      expect(detail.votingEndsAt, isNull);
      expect(detail.recentlyPlayed, isNotEmpty);
    }
  });

  test('period i TopSong: krug domen <-> ugovor', () {
    for (final period in TopSongsPeriod.values) {
      expect(topSongsPeriodFromCode(topSongsPeriodToCode(period)), period);
    }
    expect(topSongsPeriodFromCode('mesec'), isNull);
    expect(topSongsPeriodFromCode(null), isNull);

    final top = TopSong(
      song: const Song(title: 'A', artist: 'B', album: 'C'),
      plays: 3,
      lastPlayedAt: _now,
    );
    expect(top.toDto().toDomain(), top);
    expect(top.toDto().toDomain().song.album, 'C');
  });
}
