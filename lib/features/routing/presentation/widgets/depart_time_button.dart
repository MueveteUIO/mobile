import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/clock.dart';
import '../../../../core/widgets/widgets.dart';

/// "Salir ahora" / "Salir a las 14:30": when the trip starts.
class DepartTimeButton extends ConsumerWidget {
  const DepartTimeButton({
    super.key,
    required this.at,
    required this.onChanged,
  });

  /// Null: now.
  final DateTime? at;
  final ValueChanged<DateTime?> onChanged;

  Future<void> _pick(BuildContext context, DateTime now) async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(at ?? now),
      helpText: 'Salir a las…',
      confirmText: 'Aceptar',
    );
    if (t == null || !context.mounted) return;
    var chosen = DateTime(now.year, now.month, now.day, t.hour, t.minute);
    if (chosen.isBefore(now.subtract(const Duration(minutes: 5)))) {
      chosen = chosen.add(const Duration(days: 1));
    }
    onChanged(chosen);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MenuAnchor(
      builder: (context, menu, _) => TextButton.icon(
        onPressed: () => menu.isOpen ? menu.close() : menu.open(),
        icon: const Icon(Icons.schedule),
        label: NumText(
          at == null ? 'Salir ahora' : 'Salir a las ${Fmt.time(at!)}',
        ),
      ),
      menuChildren: [
        MenuItemButton(
          onPressed: () => onChanged(null),
          child: const Text('Ahora'),
        ),
        MenuItemButton(
          onPressed: () => _pick(context, ref.read(clockProvider)()),
          child: const Text('Elegir hora'),
        ),
      ],
    );
  }
}
