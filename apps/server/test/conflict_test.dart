// Sukob i ista namera (KT3, stavka 3) nad pravim serverom i bazom.
//
// Pravilo: prva izmena koja stigne na server vazi. Iskljucive izmene istog
// predloga: host ga oznaci kao pustenog, moderator ga ukloni.
//
// Pocetni podaci: p7 je pobednik u r1, host sobe je luka (h1), mila (h2) je
// host druge sobe; p5 je anin predlog koji ceka ishod.
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:test/test.dart';

import 'support/test_server.dart';

Map<String, Object?> _json(http.Response response) =>
    jsonDecode(response.body) as Map<String, Object?>;

Future<Map<String, Object?>> _proposal(
  TestServer server,
  String token,
  String id,
) async {
  final room = _json(await server.get('/rooms/r1', token: token));
  return (room['proposals']! as List).cast<Map<String, Object?>>().firstWhere(
    (p) => p['id'] == id,
  );
}

/// Izmena kao iz reda: telo i kljuc idempotencije kao sto ih klijent salje.
Future<http.Response> _change(
  TestServer server,
  String token,
  String action, {
  required String key,
  String id = 'p7',
}) => server.post(
  '/rooms/r1/proposals/$id/$action',
  token: token,
  body: {'proposalId': id},
  headers: {'Idempotency-Key': key},
);

void main() {
  group('sukob: pustena ili uklonjena', () {
    test('moderator stigne prvi: host je odbijen, uz razlog', () async {
      final server = await startTestServer();
      if (server == null) return;
      final host = await server.login('luka');
      final moderator = await server.login('moderator');

      final first = await _change(server, moderator, 'remove', key: 'm');
      final second = await _change(server, host, 'played', key: 'h');

      expect(first.statusCode, 200, reason: first.body);
      expect(second.statusCode, 422);
      expect(_json(second), {
        'code': 'proposal_not_playable',
        'data': {'proposalId': 'p7', 'status': 'removed'},
      });
      // Oba uredjaja posle toga vide isto.
      final seenByHost = await _proposal(server, host, 'p7');
      expect(seenByHost['status'], 'removed');
      expect(seenByHost, await _proposal(server, moderator, 'p7'));

      // Ponovljen pokusaj iz reda dobija isti odgovor.
      final retry = await _change(server, host, 'played', key: 'h');
      expect(retry.statusCode, 422);
      expect(retry.body, second.body);
    });

    test('host stigne prvi: moderator je odbijen', () async {
      final server = await startTestServer();
      if (server == null) return;
      final host = await server.login('luka');
      final moderator = await server.login('moderator');

      final first = await _change(server, host, 'played', key: 'h');
      final second = await _change(server, moderator, 'remove', key: 'm');

      expect(first.statusCode, 200, reason: first.body);
      expect(_json(first)['status'], 'played');
      expect(_json(first)['playedAt'], isA<String>());
      expect(second.statusCode, 422);
      expect(_json(second)['code'], 'proposal_not_removable');
      expect((await _proposal(server, moderator, 'p7'))['status'], 'played');
    });

    test('istovremeno: tacno jedna izmena vazi', () async {
      final server = await startTestServer();
      if (server == null) return;
      final host = await server.login('luka');
      final moderator = await server.login('moderator');

      final responses = await Future.wait([
        for (var i = 0; i < 5; i++) ...[
          _change(server, host, 'played', key: 'h$i'),
          _change(server, moderator, 'remove', key: 'm$i'),
        ],
      ]);

      final winners = {
        for (final r in responses)
          if (r.statusCode == 200) _json(r)['status'],
      };
      expect(winners, hasLength(1));
      // Gubitnicka strana je odbijena svih pet puta.
      expect(responses.where((r) => r.statusCode == 422), hasLength(5));
      expect((await _proposal(server, host, 'p7'))['status'], winners.single);
    });
  });

  group('ista namera', () {
    test('dva uredjaja hosta: oba uspeh, vazi prvo vreme pustanja', () async {
      var now = DateTime.now().toUtc();
      final server = await startTestServer(clock: () => now);
      if (server == null) return;
      final phone = await server.login('luka');
      final tablet = await server.login('luka');

      final first = await _change(server, phone, 'played', key: 'telefon');
      now = now.add(const Duration(minutes: 3));
      final second = await _change(server, tablet, 'played', key: 'tablet');

      expect(first.statusCode, 200, reason: first.body);
      expect(second.statusCode, 200, reason: second.body);
      expect(_json(second)['playedAt'], _json(first)['playedAt']);
    });

    test('slusalac povlaci ono sto je moderator vec uklonio: uspeh', () async {
      final server = await startTestServer();
      if (server == null) return;
      final ana = await server.login('ana');
      final marko = await server.login('marko');
      final moderator = await server.login('moderator');

      await _change(server, moderator, 'remove', key: 'm', id: 'p5');
      final own = await _change(server, ana, 'withdraw', key: 'a', id: 'p5');
      final other = await _change(server, marko, 'withdraw', key: 'b', id: 'p5');

      expect(own.statusCode, 200, reason: own.body);
      expect(_json(own)['status'], 'removed');
      // Bez prava nema uspeha ni kad izmena nista ne bi promenila.
      expect(other.statusCode, 403);
      expect(_json(other)['code'], 'not_own_proposal');
    });
  });

  group('POST /rooms/:id/proposals/:pid/played (host sobe)', () {
    test('pusten pobednik ulazi u pravilo poslednjih sat vremena', () async {
      final server = await startTestServer();
      if (server == null) return;
      final host = await server.login('luka');
      await _change(server, host, 'played', key: 'h');

      final again = await server.post(
        '/rooms/r1/proposals',
        token: await server.login('ana'),
        body: {
          'song': {'title': 'Seven Nation Army', 'artist': 'The White Stripes'},
        },
      );
      expect(again.statusCode, 422);
      expect(_json(again)['code'], 'recently_played_song');
    });

    test('slusalac, host druge sobe i predlog koji nije pobednik', () async {
      final server = await startTestServer();
      if (server == null) return;
      final luka = await server.login('luka');

      final listener = await _change(
        server,
        await server.login('ana'),
        'played',
        key: '1',
      );
      expect(listener.statusCode, 403);
      expect(_json(listener)['code'], 'action_not_allowed');

      final otherHost = await _change(
        server,
        await server.login('mila'),
        'played',
        key: '2',
      );
      expect(otherHost.statusCode, 403);
      expect(_json(otherHost), {
        'code': 'not_room_host',
        'data': {'roomId': 'r1'},
      });

      final voting = await _change(server, luka, 'played', key: '3', id: 'p1');
      expect(voting.statusCode, 422);
      expect(_json(voting)['data'], {
        'proposalId': 'p1',
        'status': 'in_voting',
      });
      expect((await _proposal(server, luka, 'p7'))['status'], 'winner');
    });
  });
}
