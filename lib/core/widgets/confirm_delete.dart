import 'package:flutter/material.dart';

import '../platform/native_toast.dart';
import 'num_text.dart';

/// Asks before deleting; on yes runs [onDelete] and confirms with a system
/// Toast. Returns whether it was deleted.
Future<bool> confirmDelete(
  BuildContext context, {
  required String title,
  required String message,
  required VoidCallback onDelete,
  required String toast,
}) async {
  final cs = Theme.of(context).colorScheme;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      icon: Icon(Icons.delete_outline, color: cs.error),
      title: NumText(title),
      content: NumText(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: cs.error,
            foregroundColor: cs.onError,
          ),
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Eliminar'),
        ),
      ],
    ),
  );
  if (ok != true) return false;
  onDelete();
  await showNativeToast(toast);
  return true;
}
