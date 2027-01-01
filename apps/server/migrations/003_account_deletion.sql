-- Brisanje naloga (KT4).
--
-- Pesme i glasovi ostaju zbog ishoda rundi, ali bez licnih podataka: server
-- ih prevezuje na nov bezimeni red u `users`, a red korisnika brise. Bezimeni
-- red (`deleted_at` je popunjeno) nema korisnicko ime ni lozinku, pa se na
-- njega niko ne moze prijaviti. Svako brisanje pravi svoj bezimeni red:
-- zajednicki bi prekrsio `votes_one_per_round`.
ALTER TABLE users
  ALTER COLUMN username DROP NOT NULL,
  ALTER COLUMN password_hash DROP NOT NULL,
  ADD COLUMN deleted_at timestamptz,
  ADD CONSTRAINT users_deleted_has_no_credentials CHECK (
    (deleted_at IS NULL AND username IS NOT NULL AND password_hash IS NOT NULL)
    OR
    (deleted_at IS NOT NULL AND username IS NULL AND password_hash IS NULL)
  );
