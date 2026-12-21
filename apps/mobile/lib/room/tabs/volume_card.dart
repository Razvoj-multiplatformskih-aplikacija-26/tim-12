// Jacina zvuka za hosta (KT3, stavka 5): pre pustanja pobednika proveri i
// podesi koliko ce se cuti. Na platformi bez plugina kaze da toga nema.
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:radioroom_blocs/radioroom_blocs.dart';

class VolumeCard extends StatelessWidget {
  const VolumeCard({super.key, required this.control});

  final MediaVolumeControl control;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create: (_) =>
        VolumeBloc(control: control)..add(const VolumeRequested()),
    child: const _VolumeView(),
  );
}

class _VolumeView extends StatefulWidget {
  const _VolumeView();

  @override
  State<_VolumeView> createState() => _VolumeViewState();
}

class _VolumeViewState extends State<_VolumeView> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Dok je aplikacija bila u pozadini, jacina je mogla da se promeni.
    _lifecycle = AppLifecycleListener(onResume: _read);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _read() => context.read<VolumeBloc>().add(const VolumeRequested());

  @override
  Widget build(BuildContext context) => Card(
    child: BlocBuilder<VolumeBloc, VolumeState>(
      builder: (context, state) => switch (state) {
        VolumeInitial() => const ListTile(
          leading: Icon(Icons.volume_up),
          title: Text('Jačina zvuka'),
        ),
        VolumeReady(:final volume) => ListTile(
          leading: Icon(
            volume.level == 0 ? Icons.volume_off : Icons.volume_up,
          ),
          title: Text('Jačina zvuka: ${volume.level} od ${volume.max}'),
          subtitle: Slider(
            value: volume.level.toDouble(),
            max: volume.max.toDouble(),
            divisions: volume.max,
            label: '${volume.level}',
            semanticFormatterCallback: (value) =>
                '${value.round()} od ${volume.max}',
            onChanged: (value) => context.read<VolumeBloc>().add(
              VolumeLevelChanged(value.round()),
            ),
          ),
        ),
        VolumeNotAvailable() => const ListTile(
          leading: Icon(Icons.volume_off_outlined),
          title: Text('Podešavanje jačine nije dostupno na ovom uređaju.'),
          subtitle: Text('Pojačaj zvuk tasterima uređaja ili na zvučniku.'),
        ),
        VolumeFailure() => ListTile(
          leading: const Icon(Icons.error_outline),
          title: const Text('Jačina zvuka nije mogla da se podesi.'),
          trailing: TextButton(
            onPressed: _read,
            child: const Text('Pokušaj ponovo'),
          ),
        ),
      },
    ),
  );
}
