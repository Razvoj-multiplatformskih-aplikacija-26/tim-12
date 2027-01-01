// Javni sadrzaj bez prijave (KT4): sta se vidi, sta ne izlazi i da ostale
// rute i dalje traze prijavu.
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'support/test_server.dart';

Map<String, Object?> _json(String body) =>
    jsonDecode(body) as Map<String, Object?>;

/// Odgovor na sirov zahtev: `package:http` bi putanju sredio pre slanja.
Future<String> _raw(Uri base, String path) async {
  final socket = await Socket.connect('localhost', base.port);
  socket.write(
    'GET $path HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n',
  );
  return utf8.decoder.bind(socket).join();
}

void main() {
  test('spisak soba: samo id, naziv i stanje', () async {
    final server = await startTestServer();
    if (server == null) return;

    final response = await server.get('/public/rooms');

    expect(response.statusCode, 200);
    final rooms = _json(response.body)['rooms']! as List;
    expect(rooms, hasLength(4));
    expect(
      rooms,
      contains(
        equals({
          'id': 'r1',
          'name': 'Petak u Studentskom',
          'status': 'open',
        }),
      ),
    );
  });

  test('soba: glasanje sa zbirom glasova, pobednik i pustene', () async {
    final server = await startTestServer();
    if (server == null) return;

    final response = await server.get('/public/rooms/r1');

    expect(response.statusCode, 200);
    final body = _json(response.body);
    final voting = (body['voting']! as List).cast<Map<String, Object?>>();
    expect(
      [for (final v in voting) ((v['song']! as Map)['title'], v['votes'])],
      [('Fuego', 2), ('Mr. Brightside', 1), ('Đurđevdan', 0), ('Levitating', 0)],
    );
    expect(body['votingEndsAt'], isNotNull);
    expect((body['upNext']! as List).single, {
      'title': 'Seven Nation Army',
      'artist': 'The White Stripes',
    });
    final played = (body['recentlyPlayed']! as List)
        .cast<Map<String, Object?>>();
    expect((played.first['song']! as Map)['title'], 'Bohemian Rhapsody');
  });

  test('odgovori ne sadrze korisnike, linkove ni uklonjenu pesmu', () async {
    final server = await startTestServer();
    if (server == null) return;
    final users = [
      for (final row in await server.db.execute('SELECT id FROM users'))
        row.single! as String,
    ];

    for (final path in [
      '/public/rooms',
      for (final room in ['r1', 'r2', 'r3', 'r4']) ...[
        '/public/rooms/$room',
        '/public/rooms/$room/top-songs?period=all',
      ],
    ]) {
      final response = await server.get(path);
      expect(response.statusCode, 200, reason: path);
      for (final hidden in [
        for (final id in users) '"$id"',
        'hostId',
        'proposedBy',
        'voterId',
        'http',
        'Spam Song',
      ]) {
        expect(response.body, isNot(contains(hidden)), reason: path);
      }
    }
  });

  test('istekla runda se zatvara i kad je prvi dosao posetilac', () async {
    var now = DateTime.now();
    final server = await startTestServer(clock: () => now);
    if (server == null) return;

    now = now.add(const Duration(minutes: 9));
    final body = _json((await server.get('/public/rooms/r1')).body);

    expect(
      [for (final s in body['upNext']! as List) (s as Map)['title']],
      contains('Fuego'),
    );
    expect(
      DateTime.parse(body['votingEndsAt']! as String).isAfter(now),
      isTrue,
    );
  });

  test('top lista: svaki period ima drugu vodecu pesmu', () async {
    final server = await startTestServer();
    if (server == null) return;

    for (final (period, title, plays) in [
      ('day', 'Blinding Lights', 2),
      ('week', 'Fuego', 3),
      ('all', 'Seven Nation Army', 4),
    ]) {
      final response = await server.get(
        '/public/rooms/r1/top-songs?period=$period',
      );
      expect(response.statusCode, 200);
      final first = (_json(response.body)['songs']! as List).first as Map;
      expect((first['song'] as Map)['title'], title, reason: period);
      expect(first['plays'], plays, reason: period);
    }
  });

  test('prazna soba: 200 sa praznim listama', () async {
    final server = await startTestServer();
    if (server == null) return;

    final top = await server.get('/public/rooms/r2/top-songs?period=all');
    expect(_json(top.body), {'songs': <Object?>[]});
    final room = _json((await server.get('/public/rooms/r2')).body);
    expect(room['voting'], isEmpty);
    expect(room['recentlyPlayed'], isEmpty);
  });

  test('nepostojeca soba 404, nepoznat ili izostavljen period 400', () async {
    final server = await startTestServer();
    if (server == null) return;

    for (final path in ['nema', 'nema/top-songs?period=all']) {
      final response = await server.get('/public/rooms/$path');
      expect(response.statusCode, 404);
      expect(_json(response.body)['code'], 'room_not_found');
    }
    for (final query in ['', '?period=mesec']) {
      final response = await server.get('/public/rooms/r1/top-songs$query');
      expect(response.statusCode, 400);
      expect(_json(response.body)['code'], 'bad_request');
    }
  });

  test('ostale rute i dalje traze prijavu, i kroz zaobilaznu putanju',
      () async {
    final server = await startTestServer();
    if (server == null) return;

    for (final path in ['/rooms', '/rooms/r1', '/auth/me']) {
      expect((await server.get(path)).statusCode, 401, reason: path);
    }
    for (final path in [
      '/public/../rooms',
      '/public/%2e%2e/rooms',
      '/public/..%2frooms',
      '/public/%2e%2e/rooms/r1',
      '/public/rooms/../../rooms',
      '/public/rooms/../../rooms/r1',
      '/public/rooms/..%2f..%2frooms%2fr1',
      '//rooms',
      '/./rooms/r1',
    ]) {
      final response = await _raw(server.base, path);
      expect(response, startsWith('HTTP/1.1 401'), reason: path);
    }
  });
}
