// Brisanje naloga (KT4): licni podaci nestaju, prijave prestaju da vaze, a
// ishodi rundi ostaju.
//
// Pocetni podaci: ana (u1) ima p3 u glasanju i p5 koji ceka rundu; marko
// (u2) je glasao za p1; luka (h1) je host soba r1 (otvorena) i r3
// (pauzirana).
import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:radioroom_server/radioroom_server.dart';
import 'package:test/test.dart';

import 'support/test_db.dart';
import 'support/test_server.dart';

Map<String, Object?> _json(String body) =>
    jsonDecode(body) as Map<String, Object?>;

/// Koliko redova u bazi i dalje pokazuje na korisnika.
Future<int> _traces(TestServer server, String userId) async {
  final rows = await server.db.execute(
    Sql.named(
      'SELECT (SELECT count(*) FROM users WHERE id = @id) '
      '+ (SELECT count(*) FROM sessions WHERE user_id = @id) '
      '+ (SELECT count(*) FROM idempotency_keys WHERE user_id = @id) '
      '+ (SELECT count(*) FROM proposals WHERE proposed_by = @id) '
      '+ (SELECT count(*) FROM votes WHERE voter_id = @id) '
      '+ (SELECT count(*) FROM rooms WHERE host_id = @id)',
    ),
    parameters: {'id': userId},
  );
  return rows.single[0]! as int;
}

Future<Map<String, Object?>> _room(TestServer server, String id) async {
  final token = await server.login('moderator');
  return _json((await server.get('/rooms/$id', token: token)).body);
}

Map<String, Object?> _proposal(Map<String, Object?> room, String id) =>
    (room['proposals']! as List)
        .cast<Map<String, Object?>>()
        .singleWhere((p) => p['id'] == id);

void main() {
  group('DELETE /auth/me', () {
    test('stari tokeni i nova prijava ne prolaze', () async {
      final server = await startTestServer();
      if (server == null) return;
      final phone = await server.login('ana');
      final tablet = await server.login('ana');

      final response = await server.delete('/auth/me', token: phone);

      expect(response.statusCode, 204, reason: response.body);
      for (final token in [phone, tablet]) {
        final me = await server.get('/auth/me', token: token);
        expect(me.statusCode, 401);
        expect(_json(me.body)['code'], 'unauthenticated');
      }
      final login = await server.post(
        '/auth/login',
        body: {'username': 'ana', 'password': demoPassword},
      );
      expect(login.statusCode, 401);
      expect(_json(login.body)['code'], 'invalid_credentials');
    });

    test('u bazi ne ostaje nijedan licni podatak', () async {
      final server = await startTestServer();
      if (server == null) return;
      final token = await server.login('ana');
      // Predlog sa kljucem: sacuvan odgovor je takodje trag korisnika.
      final proposed = await server.post(
        '/rooms/r2/proposals',
        token: token,
        headers: {'idempotency-key': 'k1'},
        body: {
          'song': {'title': 'Take On Me', 'artist': 'a-ha'},
        },
      );
      expect(proposed.statusCode, 201, reason: proposed.body);

      await server.delete('/auth/me', token: token);

      expect(await _traces(server, 'u1'), 0);
      final anonymous = await server.db.execute(
        'SELECT username, password_hash, display_name FROM users '
        'WHERE deleted_at IS NOT NULL',
      );
      expect(anonymous.single, [null, null, deletedDisplayName]);
    });

    test('pesma u glasanju ostaje, a ona koja ceka se uklanja', () async {
      final server = await startTestServer();
      if (server == null) return;

      await server.delete('/auth/me', token: await server.login('ana'));

      final room = await _room(server, 'r1');
      final inVoting = _proposal(room, 'p3');
      expect(inVoting['status'], 'in_voting');
      expect(inVoting['proposedBy'], isNot('u1'));
      expect(_proposal(room, 'p5')['status'], 'removed');
    });

    test('glasovi ostaju u zbiru, bez veze sa korisnikom', () async {
      final server = await startTestServer();
      if (server == null) return;

      await server.delete('/auth/me', token: await server.login('marko'));
      await server.delete('/auth/me', token: await server.login('jelena'));

      final votes = ((await _room(server, 'r1'))['votes']! as List)
          .cast<Map<String, Object?>>()
          .where((v) => v['proposalId'] == 'p1');
      expect(votes, hasLength(2));
      final voters = votes.map((v) => v['voterId']).toSet();
      expect(voters, hasLength(2));
      expect(voters.intersection({'u2', 'u3'}), isEmpty);
    });

    test('sobe obrisanog hosta su zatvorene, tudje ostaju', () async {
      final server = await startTestServer();
      if (server == null) return;

      await server.delete('/auth/me', token: await server.login('luka'));

      final response = await server.get(
        '/rooms',
        token: await server.login('ana'),
      );
      final rooms = {
        for (final room
            in (_json(response.body)['rooms']! as List)
                .cast<Map<String, Object?>>())
          room['id']: room['status'],
      };
      expect(rooms, {
        'r1': 'closed',
        'r2': 'open',
        'r3': 'closed',
        'r4': 'closed',
      });
    });

    test('moderator ne brise svoj nalog', () async {
      final server = await startTestServer();
      if (server == null) return;
      final token = await server.login('moderator');

      final response = await server.delete('/auth/me', token: token);

      expect(response.statusCode, 403);
      expect(_json(response.body), {
        'code': 'action_not_allowed',
        'data': {'action': 'deleteAccount', 'role': 'moderator'},
      });
      expect((await server.get('/auth/me', token: token)).statusCode, 200);
    });

    test('bez prijave 401, i nista se ne brise', () async {
      final server = await startTestServer();
      if (server == null) return;

      expect((await server.delete('/auth/me')).statusCode, 401);
      await server.login('ana');
    });

    test('demo nalog: obrisan, pa jednom komandom ponovo napravljen', () async {
      final server = await startTestServer();
      if (server == null) return;
      const hasher = PasswordHasher(cost: 4);
      final old = await server.login(deletionDemoUsername);
      expect(await recreateDeletionDemo(server.db, hasher: hasher), isFalse);

      await server.delete('/auth/me', token: old);
      expect(await recreateDeletionDemo(server.db, hasher: hasher), isTrue);

      final token = await server.login(deletionDemoUsername);
      expect((await server.get('/auth/me', token: token)).statusCode, 200);
      // Nov nalog ne ozivljava prijavu obrisanog.
      expect((await server.get('/auth/me', token: old)).statusCode, 401);
    });

    test('istovremeni predlozi, sobe, prijave i dva naloga: bez greske '
        'servera i bez tragova', () async {
      final server = await startTestServer();
      if (server == null) return;
      final token = await server.login('luka');
      final otherToken = await server.login('ana');

      final responses = await Future.wait([
        for (var i = 0; i < 12; i++) ...[
          server.post(
            '/rooms/r${1 + i % 2}/proposals',
            token: token,
            headers: {'idempotency-key': 'k$i'},
            body: {
              'song': {'title': 'Pesma $i', 'artist': 'Test'},
            },
          ),
          server.post('/rooms', token: token, body: {'name': 'Soba $i'}),
          if (i % 4 == 0)
            server.post(
              '/auth/login',
              body: {'username': 'luka', 'password': demoPassword},
            ),
          if (i == 3 || i == 4) server.delete('/auth/me', token: token),
          if (i == 4) server.delete('/auth/me', token: otherToken),
        ],
      ]);

      expect(
        responses.map((r) => r.statusCode),
        everyElement(isIn([200, 201, 204, 401, 422])),
      );
      // Lukin nalog je obrisan jednom (drugi poziv je 401), anin jednom.
      expect(responses.where((r) => r.statusCode == 204), hasLength(2));
      expect(await _traces(server, 'h1'), 0);
      expect(await _traces(server, 'u1'), 0);
    });
  });

  test('ciscenje brise samo ono cemu je rok prosao', () async {
    final db = await openTestSchema();
    if (db == null) return;
    await migrate(db, directory: Directory('migrations'));
    final now = DateTime.utc(2027, 1, 10, 12);
    await seedIfEmpty(db, hasher: const PasswordHasher(cost: 4), now: now);
    await db.execute(
      Sql.named(
        'INSERT INTO sessions (token_hash, user_id, expires_at) VALUES '
        "('vazi', 'u1', @valid), ('skoro', 'u1', @recent), "
        "('davno', 'u1', @old)",
      ),
      parameters: {
        'valid': now.add(const Duration(minutes: 5)),
        'recent': now.subtract(const Duration(days: 6)),
        'old': now.subtract(const Duration(days: 8)),
      },
    );
    await db.execute(
      Sql.named(
        'INSERT INTO idempotency_keys '
        '(user_id, key, request_hash, status, body, created_at) VALUES '
        "('u1', 'nov', 'h', 200, '{}', @recent), "
        "('u1', 'star', 'h', 200, '{}', @old)",
      ),
      parameters: {
        'recent': now.subtract(const Duration(hours: 23)),
        'old': now.subtract(const Duration(hours: 25)),
      },
    );

    await purgeExpired(db, now: now);

    final sessions = await db.execute(
      'SELECT token_hash FROM sessions ORDER BY token_hash',
    );
    expect(sessions.map((r) => r[0]), ['skoro', 'vazi']);
    final keys = await db.execute('SELECT key FROM idempotency_keys');
    expect(keys.map((r) => r[0]), ['nov']);
  });
}
