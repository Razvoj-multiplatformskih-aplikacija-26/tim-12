-- Idempotencija operacija upisa (KT3).
--
-- Kljuc salje klijent u zaglavlju `Idempotency-Key` pri svakom pokusaju
-- iste operacije (predlog pesme, povlacenje predloga). Server pod kljucem
-- pamti konacni odgovor: ponovljeni kljuc sa istim zahtevom (metoda +
-- putanja + telo, hash) dobija sacuvan odgovor bez novog efekta, a isti
-- kljuc sa drugim zahtevom je odbijen (`409 idempotency_key_conflict`).
-- Kljuc je vezan za korisnika iz prijave: isti string drugog korisnika je
-- druga operacija i ne moze da procita tudji odgovor.
CREATE TABLE idempotency_keys (
  user_id      text NOT NULL REFERENCES users (id),
  key          text NOT NULL CHECK (btrim(key) <> ''),
  request_hash text NOT NULL,
  status       integer NOT NULL,
  body         text NOT NULL,
  created_at   timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, key)
);
