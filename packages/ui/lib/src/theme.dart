// Tema aplikacija RadioRoom (odluka o UI stilu, 31. 10. 2026).
//
// Material 3, svetla i tamna varijanta (aplikacija bira `ThemeMode.system`),
// font Inter iz ovog paketa. Boje, velicine teksta, razmaci i radijusi NISU
// ovde: citaju se iz `radioroom_presentation`, istog izvora iz kog javni veb
// pravi CSS promenljive. Brojevi (glasovi, vreme) koriste [tabularFigures] da
// se kolone ne "pomeraju" pri promeni cifara.
import 'package:flutter/material.dart';
import 'package:radioroom_presentation/radioroom_presentation.dart';

/// Seed boja brenda.
const brandSeed = Color(brandColor);

/// Font iz ovog paketa — iz drugog paketa se adresira sa `packages/` prefiksom.
const _fontFamily = 'packages/radioroom_ui/$fontFamilyName';

/// Tema za datu svetlinu (svetla / tamna).
ThemeData radioRoomTheme(Brightness brightness) {
  return ThemeData(
    colorScheme: _colorScheme(brightness),
    fontFamily: _fontFamily,
    textTheme: _textTheme,
    cardTheme: const CardThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(Radii.card)),
      ),
    ),
    chipTheme: const ChipThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(Radii.chip)),
      ),
    ),
    dialogTheme: const DialogThemeData(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(Radii.dialog)),
      ),
    ),
    snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
  );
}

/// Zajednicke boje; uloge koje javni veb ne koristi Flutter i dalje racuna iz
/// boje brenda.
ColorScheme _colorScheme(Brightness brightness) {
  final tokens = brightness == Brightness.light ? lightColors : darkColors;
  return ColorScheme.fromSeed(
    seedColor: brandSeed,
    brightness: brightness,
    surface: Color(tokens.surface),
    onSurface: Color(tokens.onSurface),
    onSurfaceVariant: Color(tokens.onSurfaceVariant),
    surfaceContainerLow: Color(tokens.surfaceContainerLow),
    primary: Color(tokens.primary),
    onPrimary: Color(tokens.onPrimary),
    primaryContainer: Color(tokens.primaryContainer),
    onPrimaryContainer: Color(tokens.onPrimaryContainer),
    secondaryContainer: Color(tokens.secondaryContainer),
    onSecondaryContainer: Color(tokens.onSecondaryContainer),
    error: Color(tokens.error),
    onError: Color(tokens.onError),
    errorContainer: Color(tokens.errorContainer),
    onErrorContainer: Color(tokens.onErrorContainer),
    outline: Color(tokens.outline),
    outlineVariant: Color(tokens.outlineVariant),
  );
}

final _textTheme = TextTheme(
  headlineLarge: _textStyle(TextTokens.headlineLarge),
  headlineSmall: _textStyle(TextTokens.headlineSmall),
  titleMedium: _textStyle(TextTokens.titleMedium),
  bodyLarge: _textStyle(TextTokens.bodyLarge),
  bodyMedium: _textStyle(TextTokens.bodyMedium),
  labelMedium: _textStyle(TextTokens.labelMedium),
);

TextStyle _textStyle(TextToken token) => TextStyle(
  fontSize: token.size,
  fontWeight: FontWeight.values[token.weight ~/ 100 - 1],
  height: token.lineHeight,
);

/// Stil za brojeve: cifre iste sirine.
const tabularFigures = TextStyle(
  fontFeatures: [FontFeature.tabularFigures()],
);
