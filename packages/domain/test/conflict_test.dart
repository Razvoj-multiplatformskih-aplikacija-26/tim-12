// Pravilo sukoba (KT3): ko sme da oznaci pesmu kao pustenu i kada je
// odbijena izmena ista namera, a kada sukob.
import 'package:radioroom_domain/radioroom_domain.dart';
import 'package:test/test.dart';

const _room = Room(id: RoomId('r1'), name: 'Zurka', hostId: UserId('h1'));
const _id = ProposalId('p7');
final _playedAt = DateTime.utc(2026, 12, 15, 20);

User _user(String id, Role role) =>
    User(id: UserId(id), displayName: id, role: role);

Proposal _proposal(ProposalStatus status) => Proposal(
      id: _id,
      roomId: _room.id,
      song: const Song(title: 'Fuego', artist: 'Eleni Foureira'),
      proposedBy: const UserId('u2'),
      proposedAt: DateTime.utc(2026, 12, 15, 19),
      status: status,
    );

void main() {
  group('checkCanMarkPlayed', () {
    RuleOutcome check(User user, ProposalStatus status) => checkCanMarkPlayed(
          user: user,
          room: _room,
          proposal: _proposal(status),
        );

    test('host svoje sobe pusta pobednika', () {
      expect(check(_user('h1', Role.host), const Winner()), isA<RuleValid>());
    });

    test('host druge sobe i slusalac ne pustaju', () {
      expect(
        check(_user('h2', Role.host), const Winner()).error,
        isA<NotRoomHost>(),
      );
      expect(
        check(_user('u1', Role.listener), const Winner()).error,
        isA<ActionNotAllowed>(),
      );
    });

    test('samo pobednik; greska nosi zateceno stanje', () {
      for (final status in <ProposalStatus>[
        const Proposed(),
        const InVoting(),
        const Rejected(),
        const Removed(),
        Played(_playedAt),
      ]) {
        expect(
          check(_user('h1', Role.host), status).error,
          isA<ProposalNotPlayable>().having((e) => e.status, 'status', status),
        );
      }
    });
  });

  group('isSameIntent', () {
    const notPlayable = ProposalNotPlayable(proposalId: _id, status: Removed());

    test('isto zavrsno stanje je ista namera, i sa drugim vremenom', () {
      expect(
        isSameIntent(
          error: notPlayable,
          proposal: _proposal(Played(_playedAt)),
          target: Played(_playedAt.add(const Duration(minutes: 5))),
        ),
        isTrue,
      );
      expect(
        isSameIntent(
          error: const ProposalNotWithdrawable(proposalId: _id),
          proposal: _proposal(const Removed()),
          target: const Removed(),
        ),
        isTrue,
      );
    });

    test('razlicita zavrsna stanja su sukob', () {
      expect(
        isSameIntent(
          error: notPlayable,
          proposal: _proposal(const Removed()),
          target: Played(_playedAt),
        ),
        isFalse,
      );
      expect(
        isSameIntent(
          error: const ProposalNotRemovable(proposalId: _id),
          proposal: _proposal(Played(_playedAt)),
          target: const Removed(),
        ),
        isFalse,
      );
    });

    test('greska prava nikad nije ista namera', () {
      expect(
        isSameIntent(
          error: const NotOwnProposal(proposalId: _id),
          proposal: _proposal(const Removed()),
          target: const Removed(),
        ),
        isFalse,
      );
    });
  });
}
