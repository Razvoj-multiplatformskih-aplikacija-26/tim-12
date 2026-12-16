// Bloc jacine zvuka: host je proverava pre pustanja pobednika (KT3, stavka 5).
//
// Izvor podataka je uredjaj: prikazuje se jacina koju je on vratio, ne ona
// koju je korisnik trazio.
import 'package:bloc/bloc.dart';

import '../ports/media_volume_control.dart';
import 'volume_event.dart';
import 'volume_state.dart';

final class VolumeBloc extends Bloc<VolumeEvent, VolumeState> {
  VolumeBloc({required MediaVolumeControl control})
      : _control = control,
        super(const VolumeInitial()) {
    on<VolumeEvent>(
      (event, emit) => switch (event) {
        VolumeRequested() => _show(_control.read, emit),
        VolumeLevelChanged(:final level) =>
          _show(() => _control.setLevel(level), emit),
      },
      transformer: (events, mapper) => events.asyncExpand(mapper),
    );
  }

  final MediaVolumeControl _control;

  Future<void> _show(
    Future<MediaVolume> Function() call,
    Emitter<VolumeState> emit,
  ) async {
    try {
      emit(VolumeReady(await call()));
    } on MediaVolumeUnavailable {
      emit(const VolumeNotAvailable());
    } on Exception {
      emit(const VolumeFailure());
    }
  }
}
