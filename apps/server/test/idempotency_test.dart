// Idempotencija operacija upisa (KT3): `Idempotency-Key` na predlogu i
// povlacenju predloga nad pravim serverom i pocetnim podacima.
//
// Pravilo: kljuc (vezan za korisnika iz prijave) pamti konacni odgovor u
// istoj transakciji kao efekat. Isti kljuc + isti zahtev = sacuvan odgovor
// bez novog efekta; isti kljuc + drugi zahtev = 409
// `idempotency_key_conflict`. Bez kljuca ponasanje je staro.
//
// Pocetni podaci: ana (u1) ima 2 aktivna predloga u r1 (p3, p5) i treci
// prolazi a cetvrti ne; r2 je otvorena prazna soba; p5 je anin `proposed`.
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:test/test.dart';

import 'support/test_server.dart';

Map<String, Object?> _json(http.Response response) =>
    jsonDecode(response.body) as Map<String, Object?>;

Map<String, Object?> _song(String title) => {'title': title, 'artist': 'Test'};

const _key = {'Idempotency-Key': 'kljuc-1'};

Future<int> _proposalCount(TestServer server, String token) async {
  final room = _json(await server.get('/rooms/r1', token: token));
  return (room['proposals']! as List).length;
}

void main() {
  group('POST /rooms/:id/proposals sa Idempotency-Key', () {
    test('isti kljuc i isto telo: sacuvan odgovor, samo jedan predlog', () async {
      final server = await startTestServer();
      if (server == null) return;
      final token = await server.login('ana');
      final before = await _proposalCount(server, token);
      final body = {
        'song': _song('Take On Me'),
      };

      final first = await server.post(
        '/rooms/r1/proposals',
        token: token,
        body: body,
        headers: _key,
      );
      final second = await server.post(
        '/rooms/r1/proposals',
        token: token,
        body: body,
        headers: _key,
      );

      expect(first.statusCode, 201, reason: first.body);
      expect(second.statusCode, 201, reason: second.body);
      expect(second.body, first.body);
      expect(_json(second)['id'], _json(first)['id']);
      expect(await _proposalCount(server, token), before + 1);
    });

    test('isti kljuc i drugo telo: 409 idempotency_key_conflict', () async {
      final server = await startTestServer();
      if (server == null) return;
      final token = await server.login('ana');
      final before = await _proposalCount(server, token);

      final first = await server.post(
        '/rooms/r1/proposals',
        token: token,
        body: {
          'song': _song('Take On Me'),
        },
        headers: _key,
      );
      final second = await server.post(
        '/rooms/r1/proposals',
        token: token,
        body: {
          'song': _song('Druga pesma'),
        },
        headers: _key,
      );

      expect(first.statusCode, 201);
      expect(second.statusCode, 409);
      expect(_json(second), {'code': 'idempotency_key_conflict', 'data': {}});
      expect(await _proposalCount(server, token), before + 1);
    });

    test('isti kljuc nad drugom sobom je drugi zahtev: 409', () async {
      final server = await startTestServer();
      if (server == null) return;
      final token = await server.login('ana');

      final inR1 = await server.post(
        '/rooms/r1/proposals',
        token: token,
        body: {
          'song': _song('Take On Me'),
        },
        headers: _key,
      );
      final inR2 = await server.post(
        '/rooms/r2/proposals',
        token: token,
        body: {
          'song': _song('Take On Me'),
        },
        headers: _key,
      );

      expect(inR1.statusCode, 201);
      expect(inR2.statusCode, 409);
      expect(_json(inR2)['code'], 'idempotency_key_conflict');
      final r2 = _json(await server.get('/rooms/r2', token: token));
      expect(r2['proposals'], isEmpty);
    });

    test('isti kljuc drugog korisnika je druga operacija', () async {
      final server = await startTestServer();
      if (server == null) return;
      final ana = await server.login('ana');
      final marko = await server.login('marko');

      final a = await server.post(
        '/rooms/r2/proposals',
        token: ana,
        body: {
          'song': _song('Anina'),
        },
        headers: _key,
      );
      final m = await server.post(
        '/rooms/r2/proposals',
        token: marko,
        body: {
          'song': _song('Markova'),
        },
        headers: _key,
      );

      expect(a.statusCode, 201);
      expect(m.statusCode, 201);
      expect(_json(m)['id'], isNot(_json(a)['id']));
      expect(_json(m)['proposedBy'], 'u2');
      final r2 = _json(await server.get('/rooms/r2', token: ana));
      expect(r2['proposals'], hasLength(2));
    });

    test('bez kljuca ponasanje je staro: dva zahteva, dva predloga', () async {
      final server = await startTestServer();
      if (server == null) return;
      final token = await server.login('ana');

      final body = {
        'song': _song('Take On Me'),
      };
      final first = await server.post(
        '/rooms/r2/proposals',
        token: token,
        body: body,
      );
      final second = await server.post(
        '/rooms/r2/proposals',
        token: token,
        body: body,
      );

      expect(first.statusCode, 201);
      expect(second.statusCode, 201);
      expect(_json(second)['id'], isNot(_json(first)['id']));
      final r2 = _json(await server.get('/rooms/r2', token: token));
      expect(r2['proposals'], hasLength(2));
    });

    test('odbijanje pravila se pamti i ponovo vraca (isti kod, bez efekta)', () async {
      final server = await startTestServer();
      if (server == null) return;
      final token = await server.login('ana');
      final third = await server.post(
        '/rooms/r1/proposals',
        token: token,
        body: {
          'song': _song('Treca'),
        },
      );
      expect(third.statusCode, 201);
      final before = await _proposalCount(server, token);
      final body = {
        'song': _song('Cetvrta'),
      };

      final first = await server.post(
        '/rooms/r1/proposals',
        token: token,
        body: body,
        headers: _key,
      );
      final second = await server.post(
        '/rooms/r1/proposals',
        token: token,
        body: body,
        headers: _key,
      );

      expect(first.statusCode, 422);
      expect(_json(first)['code'], 'too_many_active_proposals');
      expect(second.statusCode, 422);
      expect(second.body, first.body);
      expect(await _proposalCount(server, token), before);
    });

    test('istovremeni isti kljuc: svi 201 sa istim predlogom, jedan efekat', () async {
      final server = await startTestServer();
      if (server == null) return;
      final token = await server.login('ana');
      final before = await _proposalCount(server, token);

      final responses = await Future.wait([
        for (var i = 0; i < 10; i++)
          server.post(
            '/rooms/r1/proposals',
            token: token,
            body: {
              'song': _song('Take On Me'),
            },
            headers: _key,
          ),
      ]);

      expect(responses.map((r) => r.statusCode).toSet(), {201});
      expect(responses.map((r) => r.body).toSet(), hasLength(1));
      expect(await _proposalCount(server, token), before + 1);
    });
  });

  group('POST /rooms/:id/proposals/:pid/withdraw sa Idempotency-Key', () {
    test('isti kljuc i isto telo: sacuvan odgovor, predlog uklonjen jednom', () async {
      final server = await startTestServer();
      if (server == null) return;
      final token = await server.login('ana');
      const body = {'proposalId': 'p5'};

      final first = await server.post(
        '/rooms/r1/proposals/p5/withdraw',
        token: token,
        body: body,
        headers: _key,
      );
      final second = await server.post(
        '/rooms/r1/proposals/p5/withdraw',
        token: token,
        body: body,
        headers: _key,
      );

      expect(first.statusCode, 200, reason: first.body);
      expect(_json(first)['status'], 'removed');
      expect(second.statusCode, 200, reason: second.body);
      expect(second.body, first.body);
    });

    test('isti kljuc i drugo telo: 409', () async {
      final server = await startTestServer();
      if (server == null) return;
      final token = await server.login('ana');

      final first = await server.post(
        '/rooms/r1/proposals/p5/withdraw',
        token: token,
        body: const {'proposalId': 'p5'},
        headers: _key,
      );
      final second = await server.post(
        '/rooms/r1/proposals/p5/withdraw',
        token: token,
        body: const {'proposalId': 'p9'},
        headers: _key,
      );

      expect(first.statusCode, 200);
      expect(second.statusCode, 409);
      expect(_json(second)['code'], 'idempotency_key_conflict');
    });

    test('odbijanje (tudj predlog) se pamti pod kljucem korisnika', () async {
      final server = await startTestServer();
      if (server == null) return;
      final ana = await server.login('ana');
      final marko = await server.login('marko');
      const body = {'proposalId': 'p5'};

      // Marko istim kljucem pokusava da povuce anin predlog: njegov kljuc
      // je njegova operacija — odbijanje se pamti za njega, ne za anu.
      final markoFirst = await server.post(
        '/rooms/r1/proposals/p5/withdraw',
        token: marko,
        body: body,
        headers: _key,
      );
      final markoSecond = await server.post(
        '/rooms/r1/proposals/p5/withdraw',
        token: marko,
        body: body,
        headers: _key,
      );
      expect(markoFirst.statusCode, 403);
      expect(_json(markoFirst)['code'], 'not_own_proposal');
      expect(markoSecond.statusCode, 403);
      expect(markoSecond.body, markoFirst.body);

      // Ana istim stringom kljuca normalno povlaci svoj predlog.
      final anaWithdraw = await server.post(
        '/rooms/r1/proposals/p5/withdraw',
        token: ana,
        body: body,
        headers: _key,
      );
      expect(anaWithdraw.statusCode, 200);
      expect(_json(anaWithdraw)['status'], 'removed');
    });
  });
}
