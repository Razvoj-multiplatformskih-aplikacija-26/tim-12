// Indikator stanja veze i osvezavanja (KT3, stavka 1).
//
// Ekran koji radi bez mreze stalno pokazuje da li su podaci svezi i kad su
// poslednji put osvezeni; kad osvezavanje padne, poslednji podaci ostaju
// uz razlog — razlog dolazi kao [failureText] (tekst pravi aplikacija iz
// tipa neuspeha: "nema veze" nije isto sto i "server je odbio").
// Vreme dolazi iz lokalne baze (UTC milisekunde), pa se prikazuje u
// lokalnoj zoni uredjaja.
import 'package:flutter/material.dart';
import 'package:radioroom_presentation/radioroom_presentation.dart';

/// Mali indikator: ikonica + tekst, za AppBar ili vrh liste.
class SyncIndicator extends StatelessWidget {
  const SyncIndicator({super.key, required this.refreshedAt, this.failureText});

  /// Vreme poslednjeg uspesnog osvezavanja; null kad ga nije bilo.
  final DateTime? refreshedAt;

  /// Razlog poslednjeg neuspesnog osvezavanja (na srpskom), ili null kad
  /// je osvezavanje uspelo.
  final String? failureText;

  String get _time => clockTime(refreshedAt!);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final stale = failureText != null;
    final text = stale
        ? (refreshedAt == null ? failureText! : '$failureText · od $_time')
        : (refreshedAt == null ? 'Povezano' : 'Osveženo u $_time');
    return Semantics(
      label: text,
      // Isti tekst je i na ekranu: bez ovoga bi ga citac procitao dva puta.
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            stale ? Icons.wifi_off : Icons.cloud_done_outlined,
            size: 16,
            color: stale ? scheme.error : scheme.onSurfaceVariant,
          ),
          const SizedBox(width: 4),
          // Skracuje se kad nema mesta; ceo tekst nosi `Semantics`.
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: stale ? scheme.error : scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
