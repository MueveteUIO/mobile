import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../application/qa_recorder.dart';
import '../domain/trip_recording.dart';

/// The rider's version of the trip, one tap each.
class QaMarks extends ConsumerWidget {
  const QaMarks({super.key});

  Future<void> _mark(BuildContext context, WidgetRef ref, QaMark mark) async {
    var text = '';
    if (mark == QaMark.note) {
      final written = await showDialog<String>(
        context: context,
        builder: (_) => const _NoteDialog(),
      );
      if (written == null || !context.mounted) return;
      text = written;
    }
    ref.read(qaRecorderProvider.notifier).mark(mark, text);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('${mark.label}: anotado')));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(qaRecorderProvider) == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionHeader('Grabando para QA'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
          child: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final m in QaMark.values)
                ActionChip(
                  label: Text(m.label),
                  onPressed: () => _mark(context, ref, m),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _NoteDialog extends StatefulWidget {
  const _NoteDialog();

  @override
  State<_NoteDialog> createState() => _NoteDialogState();
}

class _NoteDialogState extends State<_NoteDialog> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('¿Qué pasó?'),
    content: TextField(
      controller: _text,
      autofocus: true,
      minLines: 1,
      maxLines: 4,
      textCapitalization: TextCapitalization.sentences,
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_text.text.trim()),
        child: const Text('Guardar'),
      ),
    ],
  );
}
