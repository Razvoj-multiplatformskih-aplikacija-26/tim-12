// Brisanje naloga: licni podaci nestaju, a istorija soba ostaje bez imena.
//
// Brise se red korisnika (korisnicko i prikazno ime, hes lozinke), sve
// njegove prijave i sacuvani odgovori idempotencije. Pesme, glasovi i sobe
// prelaze na nov bezimeni red, pa se ishodi rundi ne menjaju. Pesme koje jos
// cekaju rundu se uklanjaju, a sobe ciji je on host se zatvaraju.
//
// Token izdat pre brisanja prestaje da vazi sam: prijava se ionako trazi u
// bazi pri svakom pozivu, a njen red je obrisan sa korisnikom. Nema dodatne
// provere, pa ni dodatne cene po zahtevu.
//
// Odbaceno: brisanje pesama i glasova (menja pobednike vec zavrsenih rundi)
// i praznjenje kolona u istom redu (stari ID bi i dalje povezivao uredjaje
// sa istorijom).
import 'package:postgres/postgres.dart';
import 'package:radioroom_domain/radioroom_domain.dart';
import 'package:radioroom_mapping/radioroom_mapping.dart';

import '../rooms/round_closing.dart' show newId;

/// Prikazno ime bezimenog reda.
const deletedDisplayName = 'Obrisan korisnik';

/// Brise nalog [userId] u jednoj transakciji. Vraca `false` kad nalog vise
/// ne postoji (npr. dva istovremena brisanja).
Future<bool> deleteAccount(
  SessionExecutor db,
  UserId userId, {
  required DateTime now,
}) => db.runTx((tx) async {
  final anonymous = newId();
  Future<Result> run(String sql, Map<String, Object?> parameters) =>
      tx.execute(Sql.named(sql), parameters: parameters);
  final user = {'user': userId.value};
  final move = {'user': userId.value, 'anonymous': anonymous};

  // Redosled zakljucavanja je isti kao pri predlaganju i glasanju: prvo
  // sobe, pa korisnik. Obrnuto bi se brisanje i istovremeni predlog cekali
  // u krug (deadlock). Zakljucava se cela tabela, a ne red po red: sobu
  // otvorenu u istom trenutku zakljucavanje redova ne bi videlo. Izmene soba
  // zato kratko cekaju, sto je prihvatljivo jer je brisanje naloga retko.
  await tx.execute('LOCK TABLE rooms IN EXCLUSIVE MODE');
  final found = await run(
    'SELECT role FROM users WHERE id = @user FOR UPDATE',
    user,
  );
  if (found.isEmpty) return false;

  await run(
    'INSERT INTO users (id, display_name, role, created_at, deleted_at) '
    'VALUES (@anonymous, @name, @role, @now, @now)',
    {
      'anonymous': anonymous,
      'name': deletedDisplayName,
      'role': found.single[0],
      'now': now,
    },
  );

  await run(
    'UPDATE proposals SET status = @removed '
    'WHERE proposed_by = @user AND status = @proposed',
    {
      ...user,
      'removed': proposalStatusToCode(const Removed()),
      'proposed': proposalStatusToCode(const Proposed()),
    },
  );
  await run(
    'UPDATE rooms SET status = @closed WHERE host_id = @user',
    {...user, 'closed': roomStatusToCode(const RoomClosed())},
  );

  await run(
    'UPDATE proposals SET proposed_by = @anonymous WHERE proposed_by = @user',
    move,
  );
  await run(
    'UPDATE votes SET voter_id = @anonymous WHERE voter_id = @user',
    move,
  );
  await run(
    'UPDATE rooms SET host_id = @anonymous WHERE host_id = @user',
    move,
  );

  await run('DELETE FROM idempotency_keys WHERE user_id = @user', user);
  // Prijave brise `ON DELETE CASCADE`.
  await run('DELETE FROM users WHERE id = @user', user);
  return true;
});
