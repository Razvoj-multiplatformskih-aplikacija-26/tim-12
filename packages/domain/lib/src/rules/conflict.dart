// Pravilo sukoba (KT3, stavka 3): dva korisnika menjaju isti predlog dok bar
// jedan nema mrezu.
//
// * O ishodu odlucuje server, redom kojim izmene STIGNU: prva vazi. Vreme
//   na uredjaju se ne gleda, jer sat telefona nije pouzdan.
// * Sukob: izmene vode u razlicita zavrsna stanja (host: pustena,
//   moderator: uklonjena). Kasnija nema dozvoljen prelaz (`canTransition`),
//   pa je server odbija uz razlog.
// * Ista namera: izmena vodi u stanje u kome predlog vec jeste (dva uredjaja
//   hosta oznace istu pesmu, ili slusalac povuce ono sto je moderator
//   uklonio). Nema sta da se odbije: odgovor je uspeh sa zatecenim zapisom,
//   bez novog upisa, pa ostaje vreme pustanja iz prve izmene.
import '../models/proposal.dart';
import '../states/proposal_status.dart';
import 'proposal_rules.dart';

/// Da li je odbijena izmena predloga zapravo ista namera: smetalo je samo
/// stanje predloga ([error]), a on je vec tamo gde izmena vodi ([target]).
/// Poredi se vrsta stanja, ne i podatak: drugo vreme pustanja je i dalje
/// ista namera.
///
/// Greska prava (uloga, tudj predlog, tudja soba) nikad nije ista namera:
/// ko ne sme akciju, ne sme je ni kad ona nista ne bi promenila.
bool isSameIntent({
  required ProposalRuleError error,
  required Proposal proposal,
  required ProposalStatus target,
}) =>
    switch (error) {
      ProposalNotRemovable() ||
      ProposalNotWithdrawable() ||
      ProposalNotPlayable() =>
        proposal.status.runtimeType == target.runtimeType,
      _ => false,
    };
