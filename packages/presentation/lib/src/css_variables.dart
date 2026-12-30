// CSS promenljive javnog veba, napravljene iz istih vrednosti kao Flutter
// tema (`design_tokens.dart`): veb nema svoju kopiju boja.
//
// Semu bira podesavanje sistema (`prefers-color-scheme`), kao i
// `ThemeMode.system` u aplikacijama.
import 'package:radioroom_domain/radioroom_domain.dart';

import 'design_tokens.dart';

/// Ceo `:root` blok, sa tamnom semom u `@media` upitu.
String cssVariables() {
  final statuses = <String, ProposalStatus>{
    'proposed': const Proposed(),
    'in-voting': const InVoting(),
    'winner': const Winner(),
    'played': Played(DateTime.utc(2000)),
    'rejected': const Rejected(),
    'removed': const Removed(),
  };
  final shared = {
    'color-scheme': 'light dark',
    '--font-family': "'$fontFamilyName', system-ui, sans-serif",
    for (final MapEntry(:key, :value) in statuses.entries)
      '--color-status-$key': cssColor(statusColorValue(value)),
    for (final MapEntry(:key, :value) in TextTokens.byName.entries) ...{
      '--text-$key-size': '${_number(value.size / 16)}rem',
      '--text-$key-weight': '${value.weight}',
      '--text-$key-line': _number(value.lineHeight),
    },
    for (final MapEntry(:key, :value) in Spacing.byName.entries)
      '--space-$key': '${_number(value)}px',
    for (final MapEntry(:key, :value) in Radii.byName.entries)
      '--radius-$key': '${_number(value)}px',
  };
  return ':root {\n'
      '${_lines(shared)}${_lines(_colors(lightColors))}'
      '}\n'
      '@media (prefers-color-scheme: dark) {\n'
      ':root {\n${_lines(_colors(darkColors))}}\n'
      '}\n';
}

/// `#rrggbb` iz ARGB broja (sve nase boje su neprovidne).
String cssColor(int argb) =>
    '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

Map<String, String> _colors(ColorTokens colors) => {
      for (final MapEntry(:key, :value) in colors.byName.entries)
        '--color-$key': cssColor(value),
    };

String _lines(Map<String, String> values) => [
      for (final MapEntry(:key, :value) in values.entries) '  $key: $value;\n',
    ].join();

/// Bez `.0` na celim brojevima: VM pise `16.0`, a JavaScript `16`.
String _number(double value) =>
    value == value.roundToDouble() ? '${value.round()}' : '$value';
