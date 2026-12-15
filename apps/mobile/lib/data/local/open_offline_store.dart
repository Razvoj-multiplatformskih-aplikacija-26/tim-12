// Lokalna baza po platformi: SQLite (drift) gde postoji `dart:ffi`, a u
// pregledacu je nema — mobilna tamo radi samo uz mrezu.
export 'open_offline_store_web.dart'
    if (dart.library.ffi) 'open_offline_store_native.dart';
