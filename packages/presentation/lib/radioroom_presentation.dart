// Zajednicki prikaz sistema RadioRoom bez Flutter-a: tekstovi na srpskom i
// format vremena.
//
// Koriste ga Flutter aplikacije (kroz `radioroom_ui`) i javni veb (Jaspr),
// koji Flutter paket ne moze da uveze. Pravila NISU ovde — samo njihov
// prikaz; pravila zive u `radioroom_domain`.
library;

export 'src/rule_messages.dart';
export 'src/status_labels.dart';
export 'src/time_format.dart';
