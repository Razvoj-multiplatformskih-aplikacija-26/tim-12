// Testovi tankog HTTP klijenta: zaglavlja, `{code, data}` greske i prijava.
//
// Bez zivog servera: `MockClient` iz `package:http/testing` vraca unapred
// spremljene odgovore. Integraciona provera protiv servera je rucna
// (curl komande u terminal manifestu celine).
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:radioroom_api_client/radioroom_api_client.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:radioroom_contract/radioroom_contract.dart';
import 'package:radioroom_domain/radioroom_domain.dart';
import 'package:test/test.dart';

void main() {
  group('ApiClient zaglavlja', () {
    test('salje Bearer token kad ga provider vrati', () async {
      String? seen;
      final api = ApiClient(
        baseUrl: 'http://test',
        tokenProvider: () async => 'tok123',
        client: MockClient((request) async {
          seen = request.headers['Authorization'];
          return http.Response('{}', 200);
        }),
      );
      await api.getJson('/rooms');
      expect(seen, 'Bearer tok123');
    });

    test('bez tokena nema Authorization zaglavlja', () async {
      String? seen = 'prisutno';
      final api = ApiClient(
        baseUrl: 'http://test',
        tokenProvider: () async => null,
        client: MockClient((request) async {
          seen = request.headers['Authorization'];
          return http.Response('{}', 200);
        }),
      );
      await api.getJson('/rooms');
      expect(seen, isNull);
    });
  });

  group('ApiClient greske', () {
    test('{code, data} sa kodom pravila postaje ServerRejected', () async {
      final api = _api(
        http.Response(
          jsonEncode({
            'code': 'already_voted_in_round',
            'data': {'voterId': 'u1', 'roundId': 'rd-r1'},
          }),
          422,
        ),
      );
      final error = await _rejection(() => api.getJson('/rooms/r1'));
      expect(error.code, ErrorCodes.alreadyVotedInRound);
      expect(error.data['voterId'], 'u1');
    });

    test('404 room_not_found prolazi kao ServerRejected', () async {
      final api = _api(http.Response(jsonEncode({'code': 'room_not_found'}), 404));
      final error = await _rejection(() => api.getJson('/rooms/r9'));
      expect(error.code, ErrorCodes.roomNotFound);
      expect(error.isKnown, isTrue);
    });

    test('nepoznat kod prolazi kao ServerRejected (stara verzija)', () async {
      final api = _api(http.Response(jsonEncode({'code': 'buduce_pravilo'}), 422));
      final error = await _rejection(() => api.getJson('/rooms/r1'));
      expect(error.code, 'buduce_pravilo');
      expect(error.isKnown, isFalse);
    });

    test('ne-JSON telo je genericki Exception, ne ServerRejected', () async {
      final api = _api(http.Response('<html>pad</html>', 500));
      await expectLater(
        api.getJson('/rooms'),
        throwsA(isA<Exception>().having((e) => e, 'tip', isNot(isA<ServerRejected>()))),
      );
    });

    test('istek cekanja je genericki Exception, ne ServerRejected', () async {
      final api = ApiClient(
        baseUrl: 'http://test',
        timeout: const Duration(milliseconds: 20),
        client: MockClient((_) async {
          await Future<void>.delayed(const Duration(seconds: 5));
          return http.Response('{}', 200);
        }),
      );
      await expectLater(
        api.getJson('/rooms'),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('mrezni kvar propagira kao genericki Exception', () async {
      final api = ApiClient(
        baseUrl: 'http://test',
        client: MockClient((_) async => throw http.ClientException('nema mreze')),
      );
      await expectLater(
        api.getJson('/rooms'),
        throwsA(isA<Exception>().having((e) => e, 'tip', isNot(isA<ServerRejected>()))),
      );
    });
  });

  group('ApiClient prijava', () {
    test('login salje kredencijale i vraca token, rok i korisnika', () async {
      Map<String, Object?>? seen;
      final api = ApiClient(
        baseUrl: 'http://test',
        client: MockClient((request) async {
          seen = jsonDecode(request.body) as Map<String, Object?>;
          return http.Response(
            jsonEncode({
              'token': 'tok123',
              'expiresAt': '2026-11-22T00:00:00.000Z',
              'user': {'id': 'u1', 'displayName': 'Pera', 'role': 'listener'},
            }),
            200,
          );
        }),
      );
      final response = await api.login(
        username: 'pera',
        password: 'tajna',
        app: AppTarget.mobile,
      );
      expect(seen, {'username': 'pera', 'password': 'tajna', 'app': 'mobile'});
      expect(response.token, 'tok123');
      expect(response.user.displayName, 'Pera');
    });

    test('pogresni kredencijali postaju ServerRejected', () async {
      final api = _api(
        http.Response(jsonEncode({'code': 'invalid_credentials'}), 401),
      );
      final error = await _rejection(
        () => api.login(username: 'pera', password: 'lose'),
      );
      expect(error.code, ErrorCodes.invalidCredentials);
    });

    test('me vraca korisnika iz vazece prijave', () async {
      final api = ApiClient(
        baseUrl: 'http://test',
        tokenProvider: () async => 'tok123',
        client: MockClient((request) async {
          expect(request.headers['Authorization'], 'Bearer tok123');
          return http.Response(
            jsonEncode({'id': 'u1', 'displayName': 'Pera', 'role': 'host'}),
            200,
          );
        }),
      );
      final user = await api.me();
      expect(user.id.value, 'u1');
    });

    test('istekla prijava postaje ServerRejected sa session_expired', () async {
      final api = _api(
        http.Response(jsonEncode({'code': 'session_expired'}), 401),
      );
      final error = await _rejection(api.me);
      expect(error.code, ErrorCodes.sessionExpired);
    });
  });

  group('javni sadrzaj', () {
    test('spisak soba ide bez prijave', () async {
      final (api, seen) = _publicApi({
        'rooms': [
          {'id': 'r1', 'name': 'Petak', 'status': 'open'},
        ],
      });
      expect((await api.publicRooms()).single.name, 'Petak');
      expect(seen.single.url.path, '/public/rooms');
      expect(seen.single.headers.containsKey('Authorization'), isFalse);
    });

    test('ID sobe iz adrese stranice ne moze da promeni putanju', () async {
      final (api, seen) = _publicApi({
        'room': {'id': 'r1', 'name': 'Petak', 'status': 'closed'},
        'voting': <Object?>[],
        'upNext': <Object?>[],
        'recentlyPlayed': <Object?>[],
      });
      await api.publicRoom('a/b?c');
      expect(seen.single.url.toString(), 'http://test/public/rooms/a%2Fb%3Fc');
    });

    test('top lista salje period i vraca domenske pesme', () async {
      final (api, seen) = _publicApi({
        'songs': [
          {
            'song': {'title': 'Fuego', 'artist': 'Eleni'},
            'plays': 3,
            'lastPlayedAt': '2027-01-02T20:00:00.000Z',
          },
        ],
      });
      final songs = await api.topSongs(const RoomId('r1'), TopSongsPeriod.week);
      expect(seen.single.url.path, '/public/rooms/r1/top-songs');
      expect(seen.single.url.queryParameters, {'period': 'week'});
      expect(songs.single.plays, 3);
    });
  });
}

/// Javni klijent (bez prijave) koji pamti trazenu adresu.
(ApiClient, List<http.Request>) _publicApi(Map<String, Object?> json) {
  final seen = <http.Request>[];
  return (
    ApiClient(
      baseUrl: 'http://test',
      client: MockClient((request) async {
        seen.add(request);
        return http.Response(jsonEncode(json), 200);
      }),
    ),
    seen,
  );
}

/// Klijent sa jednim spremljenim odgovorom za svaki poziv.
ApiClient _api(http.Response response) => ApiClient(
  baseUrl: 'http://test',
  client: MockClient((_) async => response),
);

/// Izvadi `ApiError` iz bacenog `ServerRejected`.
Future<ApiError> _rejection(Future<void> Function() call) async {
  try {
    await call();
  } on ServerRejected catch (rejected) {
    return rejected.error;
  }
  return fail('ocekivano ServerRejected, proslo bez greske');
}
