// JSON odgovori servera.
//
// Greska je uvek `ApiError` iz zajednickog ugovora (`{code, data}`, bez
// teksta), a HTTP status za kod daje `ErrorCodes.httpStatus` — server ga ne
// bira sam, pa isti kod uvek ima isti status.
import 'dart:convert';

import 'package:radioroom_contract/radioroom_contract.dart';
import 'package:relic/relic.dart';

/// Odgovor sa JSON telom.
Response jsonResponse(Object? body, {int status = 200}) => Response(
  status,
  body: Body.fromString(jsonEncode(body), mimeType: MimeType.json),
);

/// Odgovor sa vec serijalizovanim JSON tekstom (replay sacuvanog odgovora).
Response jsonTextResponse(String json, {int status = 200}) => Response(
  status,
  body: Body.fromString(json, mimeType: MimeType.json),
);

/// Greska iz ugovora. Poruku za korisnika pravi klijent iz koda, zato
/// server ne salje tekst.
Response apiErrorResponse(ApiError error) =>
    jsonResponse(error.toJson(), status: ErrorCodes.httpStatus(error.code));

/// Greska sa kodom iz [ErrorCodes] i opcionim podacima.
Response errorResponse(String code, [Map<String, Object?> data = const {}]) =>
    apiErrorResponse(ApiError(code: code, data: data));

/// Telo zahteva kao DTO iz ugovora: [parse] je `fromJson` tog DTO-a.
/// `null` kad telo nije JSON objekat ili ne odgovara ugovoru — ruta tada
/// vraca `bad_request`.
Future<T?> readRequest<T>(
  Request request,
  T Function(Map<String, Object?> json) parse,
) async => parseRequestText(await request.readAsString(), parse);

/// Kao [readRequest], ali nad vec procitanim tekstom tela. Rute koje
/// racunaju hash idempotencije moraju telo da procitaju jednom (Relic
/// dozvoljava samo jedno citanje), pa parsiraju iz istog teksta.
T? parseRequestText<T>(
  String text,
  T Function(Map<String, Object?> json) parse,
) {
  try {
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, Object?>) return null;
    return parse(decoded);
  } on FormatException {
    return null;
  }
}
