// Format vremena: UTC sa servera se prikazuje u lokalnoj zoni.
import 'package:radioroom_domain/radioroom_domain.dart';
import 'package:radioroom_presentation/radioroom_presentation.dart';
import 'package:test/test.dart';

void main() {
  final local = DateTime(2026, 3, 7, 9, 5);

  test('vreme i datum imaju vodece nule', () {
    expect(clockTime(local), '09:05');
    expect(dateTimeText(local), '07.03.2026 09:05');
  });

  // U zoni UTC ovaj test ne razlikuje ispravan i pogresan kod; zato CI
  // postavlja `TZ: Europe/Belgrade`.
  test('UTC vreme sa servera daje isti tekst kao lokalno', () {
    expect(clockTime(local.toUtc()), '09:05');
    expect(dateTimeText(local.toUtc()), '07.03.2026 09:05');
    expect(
      ruleMessage(
        RecentlyPlayedSong(
          song: const Song(title: 'Fuego', artist: 'Eleni Foureira'),
          playedAt: local.toUtc(),
        ),
      ),
      contains('puštena u 09:05'),
    );
  });
}
