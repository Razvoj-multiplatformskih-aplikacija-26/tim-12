// topSongs: period, brojanje iste pesme i poredak.
import 'package:radioroom_domain/radioroom_domain.dart';
import 'package:test/test.dart';

final _now = DateTime.utc(2027, 1, 2, 20);

Proposal _proposal(String title, ProposalStatus status) => Proposal(
  id: const ProposalId('p'),
  roomId: const RoomId('r1'),
  song: Song(title: title, artist: 'X'),
  proposedBy: const UserId('u1'),
  proposedAt: DateTime.utc(2026),
  status: status,
);

Proposal _played(String title, Duration ago) =>
    _proposal(title, Played(_now.subtract(ago)));

List<(String, int)> _top(
  List<Proposal> proposals, [
  TopSongsPeriod period = TopSongsPeriod.all,
]) => [
  for (final t in topSongs(proposals: proposals, period: period, now: _now))
    (t.song.title, t.plays),
];

void main() {
  test('svaki period broji samo svoja pustanja', () {
    final proposals = [
      _played('Danas', const Duration(hours: 2)),
      _played('Nedelja', const Duration(days: 3)),
      _played('Nedelja', const Duration(days: 4)),
      for (final days in [10, 20, 30]) _played('Davno', Duration(days: days)),
    ];
    expect(_top(proposals, TopSongsPeriod.day), [('Danas', 1)]);
    expect(_top(proposals, TopSongsPeriod.week), [('Nedelja', 2), ('Danas', 1)]);
    expect(_top(proposals), [('Davno', 3), ('Nedelja', 2), ('Danas', 1)]);
  });

  test('granica perioda se broji, trenutak pre nje i buducnost ne', () {
    const day = Duration(hours: 24);
    const tick = Duration(microseconds: 1);
    expect(_top([_played('A', day)], TopSongsPeriod.day), [('A', 1)]);
    expect(_top([_played('A', day + tick)], TopSongsPeriod.day), isEmpty);
    expect(_top([_played('A', Duration.zero)]), [('A', 1)]);
    expect(_top([_played('A', -tick)]), isEmpty);
  });

  test('ista pesma drugacije otkucana je jedna, sa poslednjim zapisom', () {
    final top = topSongs(
      proposals: [
        _played('Fuego', const Duration(hours: 1)),
        _played(' fuego ', const Duration(hours: 5)),
      ],
      period: TopSongsPeriod.all,
      now: _now,
    ).single;
    expect(top.plays, 2);
    expect(top.song.title, 'Fuego');
    expect(top.lastPlayedAt, _now.subtract(const Duration(hours: 1)));
  });

  test('broje se samo pustene pesme', () {
    expect(
      _top([
        for (final status in const [
          Proposed(),
          InVoting(),
          Winner(),
          Rejected(),
          Removed(),
        ])
          _proposal('A', status),
      ]),
      isEmpty,
    );
  });

  test('isti broj: prvo skorije pustena, pa po naslovu', () {
    expect(
      _top([
        _played('Starija', const Duration(hours: 3)),
        _played('B', const Duration(hours: 1)),
        _played('A', const Duration(hours: 1)),
      ]),
      [('A', 1), ('B', 1), ('Starija', 1)],
    );
  });

  test('najvise limit pesama', () {
    final proposals = [
      for (var i = 0; i < 12; i++) _played('P$i', Duration(hours: i)),
    ];
    expect(_top(proposals), hasLength(10));
  });
}
