// Poruke pravila: svaki tip greske daje srpski tekst sa podacima iz greske.
// Serverska odbijanja: kod iz ugovora ({code, data}) bira poruku, sa
// fallback-om za nepoznat kod — stara verzija ne pada na novi kod.
import 'package:radioroom_contract/radioroom_contract.dart';
import 'package:radioroom_domain/radioroom_domain.dart';
import 'package:radioroom_presentation/radioroom_presentation.dart';
import 'package:test/test.dart';

void main() {
  test('max aktivnih predloga: broj i limit iz greske', () {
    expect(
      ruleMessage(const TooManyActiveProposals(activeCount: 3, limit: 3)),
      'Dostignut je limit aktivnih predloga (3/3). Sačekaj ishod runde.',
    );
  });

  test('nedavno pustena: naslov i vreme pustanja', () {
    expect(
      ruleMessage(
        RecentlyPlayedSong(
          song: const Song(title: 'Bohemian Rhapsody', artist: 'Queen'),
          playedAt: DateTime(2026, 10, 31, 19, 5),
        ),
      ),
      '„Bohemian Rhapsody“ je puštena u 19:05. '
      'Ista pesma ne može ponovo u roku od sat vremena.',
    );
  });

  test('glas za predlog van glasanja', () {
    expect(
      ruleMessage(const InvalidVoteTarget(proposalId: ProposalId('p6'))),
      'Za ovaj predlog se trenutno ne glasa.',
    );
  });

  test('drugi glas u rundi', () {
    expect(
      ruleMessage(
        const AlreadyVotedInRound(
          voterId: UserId('u1'),
          roundId: RoundId('rd2'),
        ),
      ),
      'Tvoj glas u ovoj rundi je već zabeležen.',
    );
  });

  test('uklanjanje zavrsenog predloga', () {
    expect(
      ruleMessage(const ProposalNotRemovable(proposalId: ProposalId('p10'))),
      'Ovaj predlog je već završen i ne može da se ukloni.',
    );
  });

  test('zatvaranje zatvorene sobe', () {
    expect(
      ruleMessage(const RoomNotClosable()),
      'Ova soba je već zatvorena.',
    );
  });

  test('prazan naziv sobe', () {
    expect(
      ruleMessage(const RoomNameEmpty()),
      'Naziv sobe ne sme biti prazan.',
    );
  });

  test('akcija van uloge: uloga i akcija iz greske', () {
    expect(
      ruleMessage(
        const ActionNotAllowed(
          action: UserAction.removeProposal,
          role: Role.listener,
        ),
      ),
      'Uloga „slušalac“ ne može da uklanja predloge.',
    );
  });

  test('backoffice odbija slusaoca i kaze zasto', () {
    expect(
      ruleMessage(const BackofficeNotAllowed(role: Role.listener)),
      'Backoffice je za moderatore. Ovo je nalog slušaoca — '
      'prijavi se u mobilnoj aplikaciji.',
    );
  });

  test('blokiran nalog, tudj i zavrsen predlog', () {
    expect(ruleMessage(const UserBlocked()), 'Tvoj nalog je blokiran.');
    expect(
      ruleMessage(const NotOwnProposal(proposalId: ProposalId('p1'))),
      'Možeš da povučeš samo svoj predlog.',
    );
    expect(
      ruleMessage(const ProposalNotWithdrawable(proposalId: ProposalId('p7'))),
      'Predlog može da se povuče samo dok čeka ishod runde.',
    );
  });

  test('pustanje: uklonjena pesma ima svoj razlog', () {
    const id = ProposalId('p7');
    expect(
      ruleMessage(
        const ProposalNotPlayable(proposalId: id, status: Removed()),
      ),
      'Pesma je u međuvremenu uklonjena, pa ne može da se označi kao puštena.',
    );
    expect(
      ruleMessage(
        const ProposalNotPlayable(proposalId: id, status: InVoting()),
      ),
      'Kao puštena može da se označi samo pobednička pesma.',
    );
  });

  test('nema veze i odbijanje servera imaju razlicitu poruku', () {
    expect(failureMessage(null), startsWith('Nema veze sa serverom.'));
    expect(
      failureMessage(const ApiError(code: ErrorCodes.invalidCredentials)),
      'Neispravno korisničko ime ili lozinka. Probaj ponovo.',
    );
  });

  test('soba koja nije otvorena: poruka po stanju', () {
    expect(
      ruleMessage(const RoomNotOpen(status: RoomClosed())),
      'Soba je zatvorena — u njoj se više ne predlaže i ne glasa.',
    );
    expect(
      ruleMessage(const RoomNotOpen(status: RoomPaused())),
      'Soba je pauzirana — predlozi i glasovi čekaju da se ponovo otvori.',
    );
  });

  test('zakasneli glas: runda je vec zatvorena', () {
    expect(
      ruleMessage(const RoundClosed(roundId: RoundId('rd1'))),
      'Runda je završena pre nego što je glas stigao — glas nije ubrojan. '
      'Pogledaj pobednika i glasaj u novoj rundi.',
    );
  });

  group('serverska odbijanja (serverMessage)', () {
    test('mrezni kodovi: prijava i sesija', () {
      expect(
        serverMessage(const ApiError(code: ErrorCodes.invalidCredentials)),
        'Neispravno korisničko ime ili lozinka. Probaj ponovo.',
      );
      expect(
        serverMessage(const ApiError(code: ErrorCodes.unauthenticated)),
        'Nisi prijavljen. Prijavi se pa nastavi.',
      );
      expect(
        serverMessage(const ApiError(code: ErrorCodes.sessionExpired)),
        'Sesija je istekla. Prijavi se ponovo.',
      );
      expect(
        serverMessage(const ApiError(code: ErrorCodes.badRequest)),
        'Zahtev nije ispravan. Proveri unos i probaj ponovo.',
      );
    });

    test('kodovi pravila: poruka sa podacima iz samih podataka', () {
      expect(
        serverMessage(
          const ApiError(
            code: ErrorCodes.tooManyActiveProposals,
            data: {'activeCount': 3, 'limit': 3},
          ),
        ),
        'Dostignut je limit aktivnih predloga (3/3). Sačekaj ishod runde.',
      );
      expect(
        serverMessage(const ApiError(code: ErrorCodes.userBlocked)),
        'Tvoj nalog je blokiran.',
      );
      expect(
        serverMessage(
          const ApiError(
            code: ErrorCodes.backofficeNotAllowed,
            data: {'role': 'listener'},
          ),
        ),
        'Backoffice je za moderatore. Ovo je nalog slušaoca — '
            'prijavi se u mobilnoj aplikaciji.',
      );
    });

    test('nepoznat kod i osteceni podaci: opsta poruka, ne pad', () {
      expect(
        serverMessage(const ApiError(code: 'buduci_kod_iz_kt4')),
        'Server nije prihvatio zahtev. Probaj ponovo.',
      );
      // Kod pravila bez potrebnih podataka takodje pada na opstu poruku.
      expect(
        serverMessage(const ApiError(code: ErrorCodes.backofficeNotAllowed)),
        'Server nije prihvatio zahtev. Probaj ponovo.',
      );
    });

    test('svaki dogovoreni kod ima nepraznu poruku', () {
      for (final code in ErrorCodes.all) {
        expect(
          serverMessage(ApiError(code: code)).isNotEmpty,
          isTrue,
          reason: 'Nema poruke za kod "$code".',
        );
      }
    });
  });
}
