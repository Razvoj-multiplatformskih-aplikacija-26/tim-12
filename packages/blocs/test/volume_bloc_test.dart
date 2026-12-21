import 'package:bloc_test/bloc_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';
import 'package:test/test.dart';

class _MockControl extends Mock implements MediaVolumeControl {}

void main() {
  late _MockControl control;

  setUp(() => control = _MockControl());

  VolumeBloc build() => VolumeBloc(control: control);

  blocTest<VolumeBloc, VolumeState>(
    'prikazuje jacinu koju je uredjaj prihvatio, ne trazenu',
    setUp: () {
      when(control.read).thenAnswer(
        (_) async => const MediaVolume(level: 3, max: 15),
      );
      when(() => control.setLevel(15)).thenAnswer(
        (_) async => const MediaVolume(level: 10, max: 15),
      );
    },
    build: build,
    act: (bloc) => bloc
      ..add(const VolumeRequested())
      ..add(const VolumeLevelChanged(15)),
    expect: () => const [
      VolumeReady(MediaVolume(level: 3, max: 15)),
      VolumeReady(MediaVolume(level: 10, max: 15)),
    ],
  );

  blocTest<VolumeBloc, VolumeState>(
    'mogucnost ne postoji na uredjaju',
    setUp: () =>
        when(control.read).thenThrow(const MediaVolumeUnavailable()),
    build: build,
    act: (bloc) => bloc.add(const VolumeRequested()),
    expect: () => const [VolumeNotAvailable()],
  );

  blocTest<VolumeBloc, VolumeState>(
    'poziv je pao, ponovni pokusaj uspeva',
    setUp: () {
      var calls = 0;
      when(control.read).thenAnswer((_) async {
        if (calls++ == 0) throw Exception('kvar');
        return const MediaVolume(level: 3, max: 15);
      });
    },
    build: build,
    act: (bloc) => bloc
      ..add(const VolumeRequested())
      ..add(const VolumeRequested()),
    expect: () => const [
      VolumeFailure(),
      VolumeReady(MediaVolume(level: 3, max: 15)),
    ],
  );
}
