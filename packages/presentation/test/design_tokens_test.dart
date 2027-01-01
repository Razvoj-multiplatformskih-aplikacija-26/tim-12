// Boje i tipografija: citljivost u obe seme i CSS iz istih vrednosti.
import 'dart:math';

import 'package:radioroom_presentation/radioroom_presentation.dart';
import 'package:test/test.dart';

/// Odnos kontrasta po WCAG 2 (1–21).
double _contrast(int a, int b) {
  double channel(int value) {
    final c = value / 255;
    return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4).toDouble();
  }

  double luminance(int argb) =>
      0.2126 * channel((argb >> 16) & 0xFF) +
      0.7152 * channel((argb >> 8) & 0xFF) +
      0.0722 * channel(argb & 0xFF);

  final (la, lb) = (luminance(a), luminance(b));
  return (max(la, lb) + 0.05) / (min(la, lb) + 0.05);
}

void main() {
  for (final (scheme, c) in [('svetla', lightColors), ('tamna', darkColors)]) {
    test('$scheme sema: tekst na podlozi ima kontrast bar 4.5', () {
      final pairs = {
        'onSurface': (c.onSurface, c.surface),
        'onSurface na kartici': (c.onSurface, c.surfaceContainerLow),
        'onSurfaceVariant': (c.onSurfaceVariant, c.surface),
        'onSurfaceVariant na kartici': (
          c.onSurfaceVariant,
          c.surfaceContainerLow,
        ),
        'primary (link)': (c.primary, c.surface),
        'primary (link) na kartici': (c.primary, c.surfaceContainerLow),
        'onPrimary': (c.onPrimary, c.primary),
        'onPrimaryContainer': (c.onPrimaryContainer, c.primaryContainer),
        'onSecondaryContainer': (c.onSecondaryContainer, c.secondaryContainer),
        'error': (c.error, c.surface),
        'onError': (c.onError, c.error),
        'onErrorContainer': (c.onErrorContainer, c.errorContainer),
      };
      for (final MapEntry(:key, value: (text, background)) in pairs.entries) {
        expect(
          _contrast(text, background),
          greaterThanOrEqualTo(4.5),
          reason: key,
        );
      }
    });
  }

  test('CSS nosi svaku boju svetle i tamne seme', () {
    final parts = cssVariables().split('@media (prefers-color-scheme: dark)');
    expect(parts, hasLength(2));
    for (final (css, colors) in [
      (parts[0], lightColors),
      (parts[1], darkColors),
    ]) {
      for (final MapEntry(:key, :value) in colors.byName.entries) {
        expect(css, contains('--color-$key: ${cssColor(value)};'));
      }
    }
  });

  test('CSS nosi boje stanja, tipografiju, razmake i radijuse', () {
    final css = cssVariables();
    expect(css, contains('--color-status-winner: #d97706;'));
    expect(css, contains("--font-family: 'Inter', system-ui, sans-serif;"));
    expect(css, contains('--text-headline-large-size: 2rem;'));
    expect(css, contains('--text-body-medium-size: 0.875rem;'));
    expect(css, contains('--text-title-medium-weight: 500;'));
    expect(css, contains('--space-l: 16px;'));
    expect(css, contains('--radius-card: 12px;'));
  });
}
