// Format datuma i vremena — jedino mesto, za sve klijente.
//
// Server salje vremena u UTC, a korisnik cita vreme svoje zone: zato se
// ovde uvek prevodi u lokalno (vec lokalno vreme ostaje isto).

/// Vreme u obliku HH:mm.
String clockTime(DateTime at) {
  final local = at.toLocal();
  return '${_two(local.hour)}:${_two(local.minute)}';
}

/// Datum i vreme bez `intl` zavisnosti: 31.10.2026 20:05.
String dateTimeText(DateTime at) {
  final local = at.toLocal();
  return '${_two(local.day)}.${_two(local.month)}.${local.year} '
      '${clockTime(local)}';
}

String _two(int n) => n.toString().padLeft(2, '0');
