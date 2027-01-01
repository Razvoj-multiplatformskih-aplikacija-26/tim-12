// Boje, tipografija, razmaci i radijusi — jedini izvor za sve klijente.
//
// Flutter tema (`radioroom_ui`) i CSS promenljive javnog veba (`cssVariables`)
// citaju odavde. Boje su obicni ARGB brojevi (0xAARRGGBB), jer tip `Color`
// postoji samo u Flutter-u. Vrednosti sema su one koje Material 3 racuna iz
// [brandColor]; zapisane su, jer javni veb taj racun nema.
import 'package:radioroom_domain/radioroom_domain.dart';

/// Boja brenda (seed Flutter teme).
const brandColor = 0xFF5B3FD9;

/// Boje jedne seme (svetle ili tamne). Imena uloga su iz Material 3:
/// `onX` je boja teksta na podlozi `X`.
final class ColorTokens {
  const ColorTokens({
    required this.surface,
    required this.onSurface,
    required this.onSurfaceVariant,
    required this.surfaceContainerLow,
    required this.primary,
    required this.onPrimary,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.secondaryContainer,
    required this.onSecondaryContainer,
    required this.error,
    required this.onError,
    required this.errorContainer,
    required this.onErrorContainer,
    required this.outline,
    required this.outlineVariant,
  });

  final int surface;
  final int onSurface;
  final int onSurfaceVariant;

  /// Podloga kartice.
  final int surfaceContainerLow;
  final int primary;
  final int onPrimary;
  final int primaryContainer;
  final int onPrimaryContainer;
  final int secondaryContainer;
  final int onSecondaryContainer;
  final int error;
  final int onError;
  final int errorContainer;
  final int onErrorContainer;
  final int outline;
  final int outlineVariant;

  /// Sve boje po imenu, za CSS promenljive.
  Map<String, int> get byName => {
        'surface': surface,
        'on-surface': onSurface,
        'on-surface-variant': onSurfaceVariant,
        'surface-container-low': surfaceContainerLow,
        'primary': primary,
        'on-primary': onPrimary,
        'primary-container': primaryContainer,
        'on-primary-container': onPrimaryContainer,
        'secondary-container': secondaryContainer,
        'on-secondary-container': onSecondaryContainer,
        'error': error,
        'on-error': onError,
        'error-container': errorContainer,
        'on-error-container': onErrorContainer,
        'outline': outline,
        'outline-variant': outlineVariant,
      };
}

const lightColors = ColorTokens(
  surface: 0xFFFDF8FF,
  onSurface: 0xFF1C1B20,
  onSurfaceVariant: 0xFF48454E,
  surfaceContainerLow: 0xFFF7F2FA,
  primary: 0xFF5F5791,
  onPrimary: 0xFFFFFFFF,
  primaryContainer: 0xFFE5DEFF,
  onPrimaryContainer: 0xFF473F77,
  secondaryContainer: 0xFFE5DFF9,
  onSecondaryContainer: 0xFF484459,
  error: 0xFFBA1A1A,
  onError: 0xFFFFFFFF,
  errorContainer: 0xFFFFDAD6,
  onErrorContainer: 0xFF93000A,
  outline: 0xFF79767F,
  outlineVariant: 0xFFC9C5D0,
);

const darkColors = ColorTokens(
  surface: 0xFF141318,
  onSurface: 0xFFE5E1E9,
  onSurfaceVariant: 0xFFC9C5D0,
  surfaceContainerLow: 0xFF1C1B20,
  primary: 0xFFC8BFFF,
  onPrimary: 0xFF30285F,
  primaryContainer: 0xFF473F77,
  onPrimaryContainer: 0xFFE5DEFF,
  secondaryContainer: 0xFF484459,
  onSecondaryContainer: 0xFFE5DFF9,
  error: 0xFFFFB4AB,
  onError: 0xFF690005,
  errorContainer: 0xFF93000A,
  onErrorContainer: 0xFFFFDAD6,
  outline: 0xFF938F99,
  outlineVariant: 0xFF48454E,
);

/// Fiksna boja stanja predloga (ista u obe seme). Stanje se nikad ne
/// prikazuje samo bojom, vec uvek i oznakom ili ikonicom.
int statusColorValue(ProposalStatus status) => switch (status) {
      Proposed() => 0xFF0E7490, // tirkizna — ceka
      InVoting() => 0xFF5B3FD9, // boja brenda — aktivno
      Winner() => 0xFFD97706, // ćilibar — pobednik
      Played() => 0xFF16A34A, // zelena — zavrseno uspesno
      Rejected() => 0xFFDC2626, // crvena — izgubila
      Removed() => 0xFF6B7280, // siva — uklonjena
    };

/// Porodica fonta; same fajlove prilaze svaki klijent.
const fontFamilyName = 'Inter';

/// Stil teksta: velicina i visina reda u logickim pikselima, debljina 100–900.
final class TextToken {
  const TextToken(this.size, this.weight, this.lineHeight);

  final double size;
  final int weight;

  /// Visina reda kao umnozak velicine.
  final double lineHeight;
}

/// Stilovi teksta koje dele aplikacije i javni veb (imena iz Material 3).
abstract final class TextTokens {
  static const headlineLarge = TextToken(32, 400, 1.25);
  static const headlineSmall = TextToken(24, 400, 1.33);
  static const titleMedium = TextToken(16, 500, 1.5);
  static const bodyLarge = TextToken(16, 400, 1.5);
  static const bodyMedium = TextToken(14, 400, 1.43);
  static const labelMedium = TextToken(12, 500, 1.33);

  /// Svi stilovi po imenu, za CSS promenljive.
  static const byName = {
    'headline-large': headlineLarge,
    'headline-small': headlineSmall,
    'title-medium': titleMedium,
    'body-large': bodyLarge,
    'body-medium': bodyMedium,
    'label-medium': labelMedium,
  };
}

/// Razmaci (4/8/12/16/24/32) — jedini dozvoljeni razmaci u rasporedu.
abstract final class Spacing {
  static const xs = 4.0;
  static const s = 8.0;
  static const m = 12.0;
  static const l = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;

  static const byName = {
    'xs': xs,
    's': s,
    'm': m,
    'l': l,
    'xl': xl,
    'xxl': xxl,
  };
}

/// Radijusi uglova: cip, kartica, dijalog.
abstract final class Radii {
  static const chip = 8.0;
  static const card = 12.0;
  static const dialog = 16.0;

  static const byName = {'chip': chip, 'card': card, 'dialog': dialog};
}
