# RadioRoom — mobilna aplikacija

Aplikacija za **slušaoca** (predlaže, povlači i glasa), **hosta** (otvara sobu, označava pobednika kao puštenog) i **moderatora** (uklanja predlog). Podaci stižu sa servera, a na Androidu i iOS-u aplikacija radi i bez mreže: čita iz lokalne baze i čuva izmene u redu. Pokretanje servera, demo nalozi i provera rada bez mreže su u README-u u korenu.

## Pokretanje

Iz korena repozitorijuma:

```sh
flutter pub get
cd apps/mobile
flutter run              # iOS simulator ili Android emulator
flutter run -d chrome    # u pregledaču, bez emulatora; samo uz mrežu
```

Platforme (Android, iOS, veb) već postoje — `flutter create` nije potreban i ne treba ga pokretati (prepisuje `.metadata` i dodaje šablonski test).

## Ekrani i adrese

| Adresa | Ekran |
| --- | --- |
| `/login` | prijava (neprijavljen je uvek ovde) |
| `/` | preusmerava na `/sobe` |
| `/sobe` | početna: **Napravi sobu** \| **Pridruži se** (lista soba + QR stub) |
| `/soba/:roomId` | soba — tabovi **Pretraga** \| **Glasaj** \| **Trenutno** (swipe + donji bar) |
| `/soba/:roomId/predlog/:id` | detalj predloga: glasanje, povlačenje, puštanje (host), uklanjanje (moderator) |
| `/soba/:roomId/novi` | forma novog predloga — ručni unos (sa dna Pretrage) |

Nepoznata adresa prikazuje „Ova stranica ne postoji.“ sa povratkom na sobe.

Tabovi sobe su stanje ekrana (jedna adresa); Glasaj je podrazumevani (sredina).
Strelica nazad u vrhu sobe (i sistemski back) vode na `/sobe`.

## Gde šta živi

- `lib/main.dart` — mesto sastavljanja: **jedino** mesto koje bira implementacije portova (HTTP klijent servera, lokalna baza, skladište tokena).
- `lib/router.dart` — rute; `ShellRoute` pravi jedan `ProposalListBloc` po sobi, pa tabovi, detalj i forma dele iste podatke. Tu je i prikaz prekršaja pravila (SnackBar) za sve ekrane sobe. Home (`/sobe`) ima svoj `RoomsBloc`.
- `lib/auth/`, `lib/home/`, `lib/room/` — ekrani: samo šalju događaje Bloc-u i crtaju njegovo stanje.
- `lib/data/local/` — lokalna baza (drift/SQLite): keš i red operacija, iza porta `OfflineStore`. U pregledaču je nema.
- `lib/outbox_auto_sync.dart`, `lib/rejected_notices.dart` — slanje reda i poruka o odbijenoj izmeni, iznad svih ekrana.
- `lib/data/` — lažni repozitorijum (kašnjenje 800 ms, okidač greške, dve sobe) i demo podaci, samo za testove.
- Pravila su u `packages/domain`, poruke na srpskom u `packages/ui` (`ruleMessage`), tema i čip stanja takođe u `packages/ui`.

Pravilo se proverava na dva mesta, ali se piše na jednom: forma zove pravilo iz domena dok korisnik kuca (poruka odmah), a Bloc ga zove ponovo pre poziva porta (čuvar). Tehnička greška je ekran greške sa „Pokušaj ponovo“; prekršaj pravila je poruka, nikad ekran greške.

## Demo podaci

Isti sadržaj imaju server (`apps/server/lib/src/db/seed.dart`) i testovi (`lib/data/demo_room.dart`). `u1` je nalog `ana`.

Dve demo sobe + lokalno napravljene; prelaz između njih je tab „Pridruži se“ na početnoj (`/sobe`). QR skeniranje stiže u KT4 (dugme pokazuje stub dijalog).

**„Prazna soba“** (`/soba/r2`) — otvorena runda bez ijednog predloga, za prazan prikaz.

**„Petak u Studentskom“** (`/soba/r1`) — 12 predloga u svih 6 stanja. Vremena su relativna u odnosu na pokretanje, pa demo uvek radi isto:

- tekući korisnik `u1` ima 2 aktivna predloga (Đurđevdan, Mesečina) — treći prolazi, četvrti ne;
- „Bohemian Rhapsody“ (Queen) puštena je pre 20 min — ne može ponovo;
- „Kiša pada“ (Partibrejkers) puštena je pre 2 h — može ponovo;
- `u1` u ovoj rundi još nije glasao.

## Demo tok za odbranu

Ekran glavnog toka (Glasaj tab) pokazuje sva 4 stanja: učitavanje (korak 1), podaci (1), prazan prikaz (6) i grešku (7).

1. **Učitavanje → podaci:** `/sobe` → „Pridruži se“ → „Petak u Studentskom“ → kratko učitavanje, pa Glasaj tab: skroz gore kartica sledeće pesme (ikonica pobednika), ispod lista glasanja sa rednim brojevima i brojem glasova; oznaka „Tvoj predlog“ pored naziva, crtica za „Na čekanju“. Swipe na Trenutno: veliki cover, izvođač + album, traka runde i dugmad ka platformama (KT1: samo „Bohemian Rhapsody“ ima cover i prave linkove — Spotify, YouTube Music, YouTube, Deezer).
2. **Detalj:** dodir na red otvara `/soba/r1/predlog/<id>` (ko predlaže, vreme, glasovi; link ako ga pesma ima); strelica nazad vraća listu.
3. **Akcija sa potvrdom:** „Glasaj“ na predlogu u glasanju → dijalog → broj glasova raste. Drugi glas → SnackBar „Tvoj glas u ovoj rundi je već zabeležen.“ (pravilo iz domena).
4. **Pretraga:** FAB „Predloži pesmu“ → Pretraga tab sa otvorenom tastaturom. Kucanje „queen“ pokazuje postojeće (Bohemian) i katalog bez duplikata (Under Pressure). „Predloži“ → povratak na Glasaj. Katalog pesma + pravilo: dva predloga prolaze, treći daje SnackBar limita (pravilo iz domena).
5. **Forma, pravilo pri unosu:** dno Pretrage → „ili unesi pesmu ručno“ → `/novi`. „Bohemian Rhapsody“ / „Queen“ → poruka ispod polja, dugme ugašeno. Isto i za „ bohemian rhapsody “ / „QUEEN“ (domen poredi normalizovano). „Kiša pada“ / „Partibrejkers“ prolazi.
6. **Prazan prikaz:** početna → „Pridruži se“ → „Prazna soba“ → „Još nema predloga — budi prvi!“. Predlog iz Pretrage prebacuje ekran iz praznog prikaza u podatke.
7. **Greška i oporavak:** zaustavi server, pa uđi u sobu koja na tom uređaju još nije otvarana → ekran greške; pokreni server → „Pokušaj ponovo“ učitava podatke. Soba koja je već otvarana umesto toga prikazuje poslednje podatke i „Nema veze sa serverom“.
8. **Napravi sobu:** početna → naziv → ulaz u novu praznu sobu. Prazan naziv → SnackBar „Naziv sobe ne sme biti prazan.“. QR dugme → stub dijalog („stiže u KT4“).

## Ikonica

Ikonica je kod: crta je `tool/render_icon_test.dart` (motiv, boja brenda `#5B3FD9`), a `flutter_launcher_icons` pravi sve veličine za platforme (podešavanje u `pubspec.yaml`). Posle izmene, iz `apps/mobile`:

```sh
flutter test tool/render_icon_test.dart   # assets/icon/*.png
dart run flutter_launcher_icons           # Android, iOS, veb
```

Posle drugog koraka vratiti `ios/Runner.xcodeproj/project.pbxproj` (`git checkout`) — alat u verziji 0.14 tamo pogrešno menja jedno podešavanje.

## Testovi

```sh
flutter test    # iz apps/mobile
```

Pokrivaju sva 4 stanja ekrana (sa sopstvenom implementacijom porta u testu — dokaz zamene porta), navigaciju i adrese, detalj, glas sa potvrdom, formu sa pravilima i slanje.
