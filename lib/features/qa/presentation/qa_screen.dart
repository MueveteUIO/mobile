import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../map/application/location_controller.dart';
import '../../profile/application/settings_controller.dart';
import '../../routing/domain/routing_providers.dart';
import '../application/qa_recorder.dart';
import '../application/qa_report.dart';
import '../domain/trip_recording.dart';
import 'qa_marks.dart';

typedef _Entry = ({File file, TripRecording recording});

final _recordingsProvider = FutureProvider.autoDispose<List<_Entry>>((
  ref,
) async {
  // Read again when a recording starts or ends.
  ref.watch(qaRecorderProvider);
  final folder = await ref.read(qaFolderProvider)();
  final files = [
    for (final f in folder.listSync())
      if (f is File && f.path.endsWith('.jsonl')) f,
  ]..sort((a, b) => b.path.compareTo(a.path));
  return [
    for (final f in files)
      (file: f, recording: TripRecording.parse(f.readAsStringSync())),
  ];
});

/// Recorded trips and how the app did on each. QA builds only.
class QaScreen extends ConsumerWidget {
  const QaScreen({super.key});

  /// Holds a recording made without a planned trip; it outlives the screen.
  static final Object _free = Object();

  void _toggle(WidgetRef ref, bool recording) {
    final location = ref.read(locationControllerProvider.notifier);
    final recorder = ref.read(qaRecorderProvider.notifier);
    if (recording) {
      recorder.stop(_free);
      location.stopTracking(holder: _free);
    } else {
      location.startTracking(
        holder: _free,
        keepAlive: true,
        userInitiated: true,
      );
      recorder.start(_free, title: 'Sin ruta');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recording = ref.watch(qaRecorderProvider) != null;
    final located = ref.watch(
      locationControllerProvider.select((s) => s.granted),
    );
    final entries = ref.watch(_recordingsProvider).value ?? const [];
    return Scaffold(
      appBar: AppBar(title: const Text('Viajes grabados')),
      floatingActionButton: !located
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _toggle(ref, recording),
              icon: Icon(recording ? Icons.stop : Icons.fiber_manual_record),
              label: Text(recording ? 'Terminar' : 'Grabar sin ruta'),
            ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: AppSpacing.xxl * 3),
        children: [
          const QaMarks(),
          for (final e in entries)
            if (e.recording.start case final start?)
              ListTile(
                title: Text(start.title),
                subtitle: NumText(
                  '${Fmt.dayMonth(start.at)}, ${Fmt.time(start.at)}, '
                  '${Fmt.duration(e.recording.events.last.at.difference(start.at))}',
                ),
                onTap: () => showModalBottomSheet<void>(
                  context: context,
                  showDragHandle: true,
                  isScrollControlled: true,
                  builder: (_) => _Report(entry: e),
                ),
              ),
          if (entries.isEmpty)
            const Padding(
              padding: EdgeInsets.all(AppSpacing.gutter),
              child: Text('Inicia un viaje y se graba solo.'),
            ),
        ],
      ),
    );
  }
}

class _Report extends ConsumerWidget {
  const _Report({required this.entry});

  final _Entry entry;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final report = QaReport(
      entry.recording,
      walks: ref.watch(networkGraphProvider).value?.walks,
    );
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.only(bottom: AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (label, value) in report.rows)
              ListTile(title: Text(label), subtitle: NumText(value)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
              child: Wrap(
                spacing: AppSpacing.sm,
                children: [
                  FilledButton.tonalIcon(
                    onPressed: () {
                      Clipboard.setData(ClipboardData(text: report.text));
                      ref.read(hapticsProvider).selection();
                      // The sheet would cover the message.
                      Navigator.of(context).pop();
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Informe copiado')),
                      );
                    },
                    icon: const Icon(Icons.copy),
                    label: const Text('Copiar informe'),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      entry.file.deleteSync();
                      ref.invalidate(_recordingsProvider);
                      Navigator.of(context).pop();
                    },
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Borrar esta grabación'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
