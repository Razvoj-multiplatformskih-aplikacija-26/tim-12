# Tim 12

# Opis sistema
**RadioRoom** je sistem za zajedničko biranje muzike u realnom vremenu. Slušaoci se pridružuju sobi, predlažu pesme i glasaju koja će biti sledeća. Kada runda glasanja istekne, server proglašava pobednika. Host (DJ) pušta pobednika na svom uređaju preko spoljne aplikacije (npr. YouTube) putem deep linka, a pritom ne izlazi iz glasanja: sledeća runda počinje odmah. Backoffice služi moderatorima za upravljanje sobama, pesmama i korisnicima.

## Tim
 Ime i prezime | Broj indeksa | GitHub |
| --- | --- | --- |
| Pavle Pantić | _SI 94/24_ | [@pantic236](https://github.com/pantic236) |
| Đorđe Filipović | _SI 73/24_ | [@DjordjeFilipovic21](https://github.com/DjordjeFilipovic21) |

## Delovi sistema

Svi delovi su napisani u Dartu i koriste isti domenski paket sa modelima, stanjima i pravilima.

| Deo | Tehnologija | Namena |
| --- | --- | --- |
| Mobilna aplikacija | Flutter (Android, iOS) | Slušaoci i host: pridruživanje sobi, predlozi, glasanje, puštanje pesme |
| Backoffice | Flutter (veb, desktop) | Moderatori: sobe, pesme, prijave, korisnici |
| Server | Dart | Čuva podatke, sprovodi pravila, zatvara runde i bira pobednika |
| Javni veb | Jaspr | Javne sobe, trenutno puštena pesma, istorija i top liste |
| TV | TBA | TBA |
| Car app | TBA | TBA |

## Ispunjenost zahteva

### 1. Uloge
Postoje tri uloge: **slušalac** predlaže pesme i glasa, **host/DJ** otvara sobu, podešava trajanje runde i pušta pobedničku pesmu, a **moderator** u backoffice-u uklanja neprimerene predloge, zatvara sobe i blokira korisnike.

### 2. Stanja
Glavni pojam je **predlog pesme**. On prolazi kroz stanja *predložena → u glasanju → pobednik → puštena*, a može završiti i kao *odbijena* (izgubila rundu) ili *uklonjena* (uklonio ju je moderator ili host). Soba ima sopstvena stanja: *otvorena*, *pauzirana* i *zatvorena*.

Domenska šema (paket `packages/domain`, zajednički za sve klijente):

```text
POJMOVI I VEZE

User (prikazno ime) ── predlaže ──────► Proposal ── nosi ──► Song (naslov, izvođač, spoljni link*)
                          ▲   │
                     za   │   │ takmiči se u
                          │   ▼
Vote (ko, kad) ───────────┘  Round (početak, kraj) ── u ──► Room (naziv, host)

* opciono — priprema KT3 deep-link puštanja
```

```text
STANJA PREDLOGA (canTransition)

 predložena ──► u glasanju ──► pobednik ──► puštena
                  │              │
                  │              └────────────► uklonjena ◄─── (i iz "predložena")
                  └─► odbijena
                         │
                         └─ carryOver: sa bar 1 glasom vraća se u sledeću rundu
                            kao NOVA "predložena" (nov ID, novo vreme; kap 5 po rangu;
                            bez glasova ispada)
```

### 3. Pravila
Svaki slušalac ima jedan glas po rundi, najviše 3 aktivna predloga i ne može predložiti pesmu koja je puštena u poslednjih sat vremena. Pobednika određuju glasovi svih slušalaca u sobi, pa ga konačno bira server kada runda istekne. Ako je rezultat nerešen, pobeđuje ranije predložena pesma. Glas koji stigne posle zatvaranja runde se odbacuje. Predlozi koji su izgubili rundu, a imali su bar jedan glas, vraćaju se u sledeću rundu kao novi predlozi (najviše 5, po rangu iz izgubljene runde).

### 4. Rad bez mreže
Slušalac može predložiti pesmu i povući svoj predlog i bez mreže. Isto važi za hosta, koji pobedničku pesmu označava kao puštenu, i za moderatora, koji u mobilnoj aplikaciji uklanja predlog. Operacija se čuva lokalno u trajnom redu i šalje serveru kad se veza vrati: predlog ulazi u tekuću rundu ako je još otvorena, a ako nije, u sledeću. Glasanje namerno radi samo uz mrežu jer rok runde određuje server.

### 5. Posao za osoblje
Moderator u backoffice-u radi sa tabelama svih soba, predloga i korisnika istovremeno: filtrira i sortira prijave, pregleda istoriju glasanja po sobi i masovno uklanja predloge ili blokira naloge. Za takav posao potreban je veći ekran.

### 6. Javni sadržaj
Javne sobe, pesma koja se trenutno pušta, istorija puštenih pesama i nedeljne top liste po sobi dostupni su bez prijave. Taj sadržaj ima smisla za pretraživače, na primer kada neko traži „najpuštenije pesme na žurkama".

## Pokretanje

Uslov: Flutter SDK (Dart ≥ 3.10, provereno sa Flutter 3.47.8) i Docker (za bazu i server).

### Ceo sistem (KT2): baza + server + aplikacije

```sh
cp .env.example .env
docker compose up --build   # baza (PostgreSQL) + server; migracije i demo podaci sami
curl localhost:8080/health  # -> {"status":"ok"}
```

- Gašenje: `Ctrl+C` ili `docker compose down`; brisanje baze (ponovo prazna, pa ponovo demo podaci): `docker compose down -v`.
- Baza je na računaru izložena na portu **5433** (ne 5432), da ne smeta lokalnom Postgres-u; server sluša na **8080**.
- Razvojna varijanta (bez Docker build-a servera): `docker compose up -d db` (samo baza), pa `cd apps/server && dart run bin/server.dart` — server sam čita `../../.env`.

### Aplikacije nad serverom

```sh
flutter pub get          # iz korena: resava sve pakete odjednom (jedan pubspec.lock)
cd apps/mobile
flutter run              # mobilna aplikacija (Android/iOS)
flutter run -d chrome    # mobilna u pregledacu (bez emulatora; samo uz mrezu, bez lokalne baze)
cd ../backoffice
flutter run              # backoffice (Linux/macOS desktop; za veb: flutter run -d chrome)
```

Podrazumevano aplikacije gađaju `http://localhost:8080`. Za drugu adresu (telefon na istoj mreži, udaljeni server) bez editovanja koda:

```sh
flutter run --dart-define=API_BASE_URL=http://192.168.1.5:8080
```

#### Android uređaj i server na računaru

Na Android uređaju je `localhost` sam uređaj, a ne računar. Dva načina:

- **USB ili emulator**: `adb reverse tcp:8080 tcp:8080`, pa običan `flutter run`. Ovako veza ide kroz kabl, pa je avionski režim **ne prekida**.
- **Wi-Fi**: `flutter run --dart-define=API_BASE_URL=http://<adresa računara>:8080`, sa telefonom i računarom na istoj mreži. Avionski režim tada stvarno prekida vezu, pa je ovo način za proveru sukoba. Za emulator je adresa računara `10.0.2.2`.

Za veb pokretanje potreban je Chrome/Chromium (`CHROME_EXECUTABLE` pokazuje na njega ako nije na podrazumevanoj putanji). Android emulator zahteva Android SDK (uputstvo: `flutter doctor`). macOS desktop i iOS simulator zahtevaju Xcode 15 ili noviji.

Bez servera aplikacije rade protiv ugrađenih lažnih podataka samo u testovima; na pokretanju uvek zovu server i bez njega pokazuju poruku o nedostupnosti umesto večnog učitavanja.

## Demo nalozi (KT2)

Lozinka za sve naloge: `demo1234` (u bazi su samo bcrypt heševi). Prijava preživljava restart (token u bezbednom skladištu), ističe posle 60 minuta, briše se odjavom.

| Korisničko ime | Uloga | Aplikacija |
| --- | --- | --- |
| ana, marko, jelena, nikola, sara | slušalac | mobilna |
| spamer | slušalac, blokiran (odbija ga i prijava) | — |
| brisanje | slušalac, za proveru brisanja naloga | mobilna |
| luka, mila | host | mobilna |
| moderator | moderator | backoffice (slušaoca odbija rečima) i mobilna (uklanjanje predloga) |

Sobe iz demo podataka: `r1` „Petak u Studentskom" (puna, sva stanja predloga), `r2` „Prazna soba" (prazan prikaz), plus pauzirana i zatvorena soba za backoffice tok.

## Brisanje naloga (KT4)

Slušalac i host brišu svoj nalog u mobilnoj aplikaciji: početna → ikonica naloga → „Obriši nalog“ → potvrda. Šta se briše, a šta ostaje bez ličnih podataka, piše u [README-u servera](apps/server/README.md#brisanje-naloga). Moderatorski nalog je službeni i ne briše se iz aplikacije.

Redosled provere (server je podignut sa `docker compose up --build`):

```sh
API=localhost:8080; J='content-type: application/json'
LOGIN='{"username":"brisanje","password":"demo1234"}'
# 1. token izdat pre brisanja; GET /auth/me vraća 200
TOKEN=$(curl -s -X POST $API/auth/login -H "$J" -d "$LOGIN" | sed 's/.*"token":"\([^"]*\)".*/\1/')
curl -s -w ' %{http_code}\n' $API/auth/me -H "authorization: Bearer $TOKEN"
```

2. U aplikaciji se prijavi kao `brisanje` / `demo1234` i obriši nalog. Ekran prijave kaže „Tvoj nalog je obrisan.“

```sh
# 3. stari token: 401 unauthenticated; nova prijava: 401 invalid_credentials
curl -s -w ' %{http_code}\n' $API/auth/me -H "authorization: Bearer $TOKEN"
curl -s -w ' %{http_code}\n' -X POST $API/auth/login -H "$J" -d "$LOGIN"
# 4. nalog se ponovo pravi, pa provera može ispočetka
docker compose exec server /app/server nalog-za-brisanje
```

## Pravila i ko ih čuva (KT2)

Pravila žive samo u `packages/domain` — klijent i server ih pozivaju, niko ih ne ponavlja. Klijent proverava formu pre poziva (brza povratna poruka), server proverava isto pravilo pre upisa (konačna odluka, radi i pri istovremenim pozivima), baza čuva ono što se ne da trkom (UNIQUE glas po rundi).

| Pravilo | Forma (klijent) | Upis (server) | Baza |
| --- | --- | --- | --- |
| 1 glas po rundi | `checkSingleVotePerRound` | isto + 409 na trku | UNIQUE `(round_id, voter_id)` |
| max 3 aktivna predloga | `checkMaxActiveProposals` | isto | — |
| nije puštena u poslednji sat | `checkNotRecentlyPlayed` | isto (server ubrizgava pravo vreme) | — |
| glas samo za predlog u glasanju | `checkVoteTarget` | isto + provera da predlog pripada sobi | statusi kao CHECK |
| glas samo za tekuću rundu | — (nema šta da proveri unapred) | `checkCurrentRound` → `round_closed` | — |
| samo otvorena soba prima novo | prikaz stanja | `checkRoomOpen` → `room_not_open` | status CHECK |
| svoj predlog se povlači sam | — | `checkCanWithdraw` (+ `not_own_proposal`) | — |
| moderator uklanja/zatvara | — | `checkAllowed` + `checkRemovable` | — |
| uloga → aplikacija | poruka iz koda | `checkCanUseMobile` / `checkCanUseBackoffice` | role CHECK |

Odbijen poziv nosi kod i podatke pravila (`{code, data}`, bez teksta); poruku na srpskom pravi klijent iz koda (`packages/presentation`), nepoznat kod pada na opštu poruku umesto da sruši staru verziju. Klijent posle odbijanja automatski ponovo učitava sobu, pa zakasneli klijent odmah vidi sveže stanje (pobednika i novu rundu).

## Ugovor klijent–server (KT2)

Ugovor je u `packages/contract` (čist Dart, bez zavisnosti — ne uvozi domen, Flutter ni `dart:io`, što proverava `purity_test.dart`; radi na VM-u i u pregledaču): `ApiError{code, data}`, `ErrorCodes` sa HTTP statusom za svaki kôd, DTO zahteva i odgovora sa običnim poljima (ID-jevi i stanja kao stringovi, vremena ISO 8601 u UTC). Prevod domen↔ugovor, u oba smera i za greške, je na jednom mestu u `packages/mapping` (`proposal.toDto()`, `dto.toDomain()`, `apiErrorFromRule`, `ruleErrorFromApi`); koriste ga i klijenti (`api_client`, `ui`) i server. Zavisnosti: `mapping` → `domain` + `contract`; `contract` ni od čega.

Server rute (`apps/server`, Relic 1.2.0): `GET /health`, `POST /auth/login|logout`, `GET /auth/me`, `GET /rooms`, `GET /rooms/:id`, `POST /rooms`, `POST /rooms/:id/proposals|votes|close`, `POST /rooms/:id/proposals/:pid/remove|withdraw`. Prijava ide u `Authorization: Bearer` headeru — server identitet čita samo iz prijave, nikad iz tela zahteva.

## Odluke para (KT2)

- Sesije su neprozirni tokeni (32 slučajna bajta, u bazi samo SHA-256 heš) sa TTL-om — odbačen JWT jer se ne može opozvati pre isteka; istekle sesije se brišu lenjo pri lookup-u.
- Akcije su posebne rute (`…/remove`, `…/close`), a ne `PATCH {status}`: pravilo je prelaz stanja, klijent ne bira ciljno stanje.
- Prevod ugovor↔domen je u posebnom paketu `packages/mapping`, a ne u ugovoru: ugovor tako ne zna za domen (zahtev KT2), a i server i klijenti prevode istim kodom. Odbačeno: prevod u samom `contract`-u (ugovor bi morao da uvozi domen) i ručni JSON na serveru (dva mesta koja moraju da se slažu — razlika se vidi tek u radu).
- Posle odbijanja klijent radi automatski reload (bez pritiska "Pokušaj ponovo"): odbrana pokazuje razlog + sveže stanje u jednom koraku.
- Token stoji u bezbednom skladištu platforme (`flutter_secure_storage`), lozinka se nigde ne čuva; lažni repozitorijumi ostaju u repu za demo bez servera.
- Odbačeno: zbir glasova umesto pojedinačnih u snimku sobe — menjao bi port Bloc-a, pa Bloc više ne bi bio isti nad lažnim podacima i nad serverom.

## KT3: rad bez mreže

### Izbor klijenta: mobilna aplikacija

| | Mobilna (izabrana) | Backoffice |
| --- | --- | --- |
| Ko i gde radi | slušalac i host na žurci, u prostoru sa lošim signalom | moderator na radnom mestu, uz stalnu mrežu |
| Koliko je bez mreže (procena) | od nekoliko minuta do nekoliko sati, više puta u toku večeri | retko i kratko |
| Na koliko uređaja su isti podaci | svaki slušalac i host u sobi, desetine telefona | jedan do dva računara |
| Da li posao može da čeka | predlog i povlačenje mogu, važe i kad stignu kasnije | ne, odluka traži sveže stanje |

Otuda i rok od 24 sata za ključeve ponovljenih operacija: duži je od najdužeg očekivanog prekida.

Bez mreže najduže stoji posao **slušaoca u mobilnoj aplikaciji**: telefon nosi na žurku, u prostor gde signal puca, i tamo predlaže pesme dok sluša. Taj posao bez veze mora da može: da vidi sobu i predloge (poslednje stanje), da napiše predlog pesme i da povuče svoj predlog — sve to će mreža proslediti serveru kad se vrati, bez gubitka. Isti podaci postoje na više uređaja (slušaoci u sobi, moderator u backoffice-u), a šta ko sme na njima odlučuje i dalje server po istim pravilima iz domena.

Otuda **backoffice nije izabran**: moderator radi na radnom mestu uz stalnu mrežu i njegov posao (uklanjanje, zatvaranje, blokiranje) ne staje kad veza pukne — a i da stane, brza intervencija bez servera je opasna (ne vidiš ko je već obrisao). Backoffice u pregledaču kada veze nema kaže „Nema veze sa serverom" i nudi ponovni pokušaj; ništa ne glumi.

Iz istog razloga **glasanje namerno radi samo uz mrežu**: rok runde određuje server, a glas posle isteka runde se odbacuje — glasanje bez mreže "za svaki slučaj" bilo bi tiho izgubljeno ili, gore, važilo po satu telefona. Predlog i povlačenje smeju da kasne (ulaze u sledeću otvorenu rundu; povlačenje proverava server), glasanje ne sme.

### Šta se čuva, gde i koliko unapred

Lokalna baza je drift/SQLite u mobilnoj aplikaciji, iza porta `OfflineStore` u `packages/blocs` (drift implementacija `DriftOfflineStore`; zajednički paketi ostaju čisti Dart). Čuvaju se **poslednji odgovori servera** — lista soba i snimak sobe (`RoomSnapshotDto` kao JSON, atomski: soba + tekuća runda + predlozi + glasovi tekuće runde) — i **trajni red operacija** bez mreže. Oblik keša je ogledalo ugovora, pa ga prevodi isti `packages/mapping` koji koriste i klijent i server; normalizacija u relacione tabele je odbačena jer bi isti prevod postojao na dva mesta. Unapred se čuva tačno jedan snimak po sobi: onaj koji ekran ionako crta — bez mreže se vidi poslednje poznato stanje, uz vreme osvežavanja i razlog kad osvežavanje padne.

### Odjava, hladan start i isticanje prijave

Pri pokretanju aplikacije bez mreže (`SessionRestored`) token i profil poslednjeg prijavljenog korisnika ostaju u bezbednom skladištu, pa se aplikacija otvara odmah kao prijavljen korisnik sa poslednjim keširanim podacima; ako je sesija u međuvremenu istekla na serveru, prvi poziv po povratku veze vraća 401 i odjavljuje sesiju uz poruku da je prijava istekla.

Podaci prijave (keš soba, snimaka i profil korisnika) se na odjavi i pri isteku prijave brišu sa uređaja — **i kad odjava ide bez mreže** (lokalno se odjavljuje odmah, token se briše, server sesiju ionako isteče sama). Red neposlatih operacija odjava namerno **ne briše**: operacija ostaje vezana za `userId` koji ju je napravio, ne šalje se u ime sledećeg korisnika na uređaju i čeka svog vlasnika (stavka 4). Ako ima neposlatih izmena, aplikacija pre odjave kaže koliko ih je i da će biti poslate kad se isti korisnik ponovo prijavi, a korisnik može da odustane. Ko se zatim prijavi, vidi samo svoj red i keš koji se tek puni njegovim odgovorima.

### Red operacija i tačno-jednom (idempotencija)

Predlog bez mreže (i povlačenje svog predloga bez mreže) ne pada u grešku: ako je poslednje osvežavanje palo zbog mreže, operacija ide u **trajni red** u drift bazi (`outbox`) i ekran je odmah vidi kao „Čeka slanje" (predlog još nije u snimku sobe — prikazuje se iz reda). Isto važi i kad online poziv padne tehnički u letu: ista operacija (isti ključ i isti payload) prelazi u red, pa ponovni pokušaj ne pravi duplikat. Red je vezan za `userId` i ne šalje se u ime drugog korisnika; preživljava gašenje aplikacije.

- **Ključ idempotencije**: svaka operacija dobija UUID v4 **pri upisu u red** (`newIdempotencyKey`) i nosi ga uz svaki pokušaj u zaglavlju `Idempotency-Key` (`POST /rooms/:id/proposals`, `POST /rooms/:id/proposals/:pid/withdraw|remove|played`). Online poziv nosi isti ključ; payload se pravi jednom i čuva doslovno (`CreateProposalRequest` JSON, odnosno `{"proposalId": ...}` za izmene predloga) — ponovljeni zahtev je isti zahtev.
- **Server** (`apps/server`, migracija `002_idempotency.sql`, tabela `idempotency_keys`) pamti konačan odgovor (status + JSON telo) pod ključem vezanim za korisnika iz prijave, u **istoj transakciji** kao efekat operacije, u trajanju od **24 sata** (`idempotencyKeyTtl` — pokriva celu žurku i sutrašnji povratak mreže; istekao ključ se zamenjuje pri novom upisu). Za pravila važi isključivo **vreme servera** kada je zahtev stigao (vreme nastanka na uređaju `createdAt` služi samo za redosled u lokalnom redu). Hash zahteva je `sha256(metoda + putanja + sirovo telo)`: isti ključ + isti hash = sačuvan odgovor bez novog efekta (replay); isti ključ + drugi hash = `409 idempotency_key_conflict`. Bez zaglavlja ponašanje je staro. 401/5xx se ne pamte (nisu odluka o operaciji).
- **Kada se šalje** (bez akcije korisnika): pri prijavi/pokretanju aplikacije (uključujući obnovljenu sesiju), na tajmeru svakih 30 s dok je korisnik prijavljen i odmah (bez čekanja pauze) kad se soba uspešno osveži sa servera. Kad slanje nešto reši, soba se osveži.
- **Pravilo ponavljanja** (`packages/blocs/lib/src/outbox/outbox_retry.dart`, zapisano i u kodu):
  - ponavlja se samo `pending` operacija koja je tehnički pala (mreža, server nedostupan, istek vremena) — posle **5 s → 15 s → 1 min → 5 min** (kap; posle toga svakih 5 minuta);
  - istekla ili povučena prijava (401 `session_expired` / `unauthenticated`) nije odluka o operaciji: ostaje `pending` i šalje se kad se **isti korisnik** ponovo prijavi;
  - ostalo serversko odbijanje (`ServerRejected`: pravilo ili konflikt) se **ne ponavlja** — operacija prelazi u `rejected` sa kodom i podacima razloga i čeka potvrdu korisnika;
  - staje kad je red prazan, kad su preostale samo odbijene operacije ili kad vlasnik reda više nije prijavljen — to se proverava pre svake operacije, pa odjava ili prijava drugog korisnika zaustavlja slanje i usred prolaza; nema maksimalnog broja pokušaja (mreža na žurci ume da nestane na duže, a upis je sačuvan u bazi);
  - tehnički kvar prekida jedan prolaz (ne čeka se istek za svaku operaciju redom).

**Stanje veze**: otvorena soba i lista soba se tiho osvežavaju na svakih 30 s, pa indikator prati vezu i bez akcije korisnika, a izmene sa drugih uređaja stižu same. Odgovor koji je krenuo pre korisnikove akcije se odbacuje, da ne pregazi njen rezultat.

### Sukob i ista namera

Pravilo je u `packages/domain/lib/src/rules/conflict.dart`, a sprovodi ga server: **prva izmena koja stigne na server važi**. Vreme na uređaju se ne gleda, jer sat telefona nije pouzdan.

| Prvo stigne | Zatim stigne | Ishod druge |
| --- | --- | --- |
| moderator ukloni pobednika | host ga označi kao puštenog | sukob: odbijena, `proposal_not_playable` |
| host ga označi kao puštenog | moderator ga ukloni | sukob: odbijena, `proposal_not_removable` |
| host ga označi kao puštenog | isti host sa drugog uređaja isto to | ista namera: uspeh, važi prvo vreme puštanja |
| moderator ukloni predlog | slušalac povuče taj svoj predlog | ista namera: uspeh, ostaje uklonjen |

Odbačeno: *poslednja izmena važi* (puštena pesma bi naknadno postala uklonjena, iako su je svi čuli) i *korisnik bira* (host usred puštanja ne treba da rešava sukobe).

**Na uređaju**: izmena koja čeka slanje ima oznaku „Čeka slanje", a predlog na ekranu ostaje kakav je na serveru. Kad server odbije izmenu, ona se više ne šalje, soba se osvežava, a iznad svih ekrana stoji poruka sa razlogom i dugmetom „U redu" (`apps/mobile/lib/rejected_notices.dart`). Poruka se čita iz trajnog reda, pa je korisnik vidi i na drugom ekranu i posle ponovnog pokretanja; iz reda izlazi tek kad je potvrdi.

### Plugin: jačina zvuka medija

Host pre puštanja pobednika na tabu „Trenutno" vidi i podešava jačinu zvuka svog telefona, da publika čuje pesmu. Slušaoci tu karticu nemaju.

| Deo | Gde |
| --- | --- |
| port `MediaVolumeControl` (čist Dart) | `packages/blocs/lib/src/ports/media_volume_control.dart` |
| definicija veze Dart–Kotlin (Pigeon), jedino mesto | `plugins/media_volume/pigeons/media_volume.dart` |
| adapter porta | `plugins/media_volume/lib/src/platform_media_volume.dart` |
| nativni kôd (`AudioManager`, `STREAM_MUSIC`) | `plugins/media_volume/android/src/main/kotlin/…/MediaVolumePlugin.kt` |
| ekran | `apps/mobile/lib/room/tabs/volume_card.dart` |

- **Samo Android.** Na iOS-u i u pregledaču na Pigeon poziv nema ko da odgovori; adapter to prevodi u `MediaVolumeUnavailable`, a kartica kaže da podešavanje nije dostupno. Isto važi za uređaj sa nepromenljivom jačinom. Ostatak aplikacije radi normalno. Provera: `flutter run -d chrome`, prijava kao `luka`, soba „Petak u Studentskom", tab „Trenutno".
- **Dozvola nije potrebna**: Android jačinu medija daje svakoj aplikaciji.
- **Prikazuje se ono što uređaj vrati**, ne ono što je traženo. Jačina se ponovo čita pri otvaranju taba i povratku u aplikaciju.
- Odbačeno: ručni `MethodChannel` (imena metoda i tipovi bi se pisali dva puta, u Dartu i Kotlinu, a greška se vidi tek u radu).

Generisani fajlovi (`*.g.dart`, `*.g.kt`) su komitovani; prave se sa `dart run pigeon --input pigeons/media_volume.dart` iz `plugins/media_volume`.

### Provera rada bez mreže

Priprema: ceo sistem je podignut (`docker compose up --build`), a mobilna aplikacija radi na Android telefonu ili emulatoru (vidi „Android uređaj i server na računaru"). Prijavi se i uđi u sobu „Petak u Studentskom" dok mreže ima, da se podaci sačuvaju. Veza se prekida sa `docker compose stop server` (svima), a vraća sa `docker compose start server`. Za sukob je potreban prekid po uređaju: avionski režim, uz telefon povezan preko Wi-Fi-ja.

| # | Šta se proverava | Koraci | Očekivano |
| --- | --- | --- | --- |
| 1 | čitanje bez mreže | zaustavi server, sačekaj do 30 s, izađi iz sobe i uđi ponovo | lista i soba su tu, indikator kaže „Nema veze sa serverom" i od kada su podaci |
| 2 | hladan start | zaustavi server, ugasi aplikaciju i pokreni je ponovo | korisnik je i dalje prijavljen i vidi poslednje podatke |
| 3 | red operacija | kao `ana` bez mreže predloži pesmu u Pretrazi, pa pokreni server | kartica „Čeka slanje"; posle povratka veze nestaje sama, a predlog je u sobi tačno jednom |
| 4 | red preživljava gašenje | kao 3, ali pre pokretanja servera ugasi i ponovo otvori aplikaciju | operacija i dalje čeka i šalje se sama |
| 5 | glasanje | bez mreže glasaj za pesmu | poruka da glas nije poslat; u redu nema ničega |
| 6 | sukob | vidi ispod | važi prva izmena, druga se odbija uz razlog |
| 7 | odjava | bez mreže predloži pesmu, pa se odjavi | upozorenje koliko izmena čeka; drugi korisnik ih ne vidi, a šalju se kad se isti korisnik ponovo prijavi |
| 8 | backoffice | zaustavi server i osveži listu | „Nema veze sa serverom" i „Pokušaj ponovo", bez beskonačnog učitavanja |

**Sukob, sa dva uređaja** (telefon i emulator, ili dva telefona): na prvom je prijavljen `luka` (host), na drugom `moderator`, oba u sobi „Petak u Studentskom" na detalju pobednika „Seven Nation Army".

1. Na oba uređaja uključi avionski režim.
2. Host: „Označi kao puštenu". Moderator: „Ukloni predlog". Na oba piše „Čeka slanje".
3. Moderatoru vrati mrežu i sačekaj da oznaka nestane, pa vrati mrežu hostu.
4. Kod hosta se pojavljuje poruka da pesma nije označena kao puštena, sa razlogom da je u međuvremenu uklonjena. Ostaje i posle ponovnog pokretanja, dok je korisnik ne potvrdi sa „U redu".

Obrnutim redosledom u koraku 3 odbija se moderator. **Ista namera**: prijavi `luka` na oba uređaja i na oba označi pesmu kao puštenu; oba uspevaju, bez poruke o grešci. Demo podaci imaju jednog pobednika, pa se pre ponavljanja baza vraća na početak sa `docker compose down -v` (briše sve podatke) i `docker compose up`.

Ponovljen zahtev sa istim ključem, kad server izvrši operaciju a odgovor se izgubi, i istovremeni zahtevi provereni su testovima servera nad pravom bazom: `cd apps/server && REQUIRE_DB=1 dart test` (baza mora da radi).
