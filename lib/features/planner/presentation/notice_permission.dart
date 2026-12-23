import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../map/application/location_controller.dart';
import '../application/departure_notices.dart';
import '../application/recurring_trips.dart';

/// Asks for the permission when a notice is turned on. False: it has to stay
/// off, and the rider already knows why.
Future<bool> allowNotices(BuildContext context, WidgetRef ref) async {
  final messenger = ScaffoldMessenger.of(context);
  final settings = ref.read(locationServiceProvider);
  final allowed = await ref.read(departureNoticesProvider).ask();
  if (context.mounted) ref.invalidate(noticeAccessProvider);
  if (allowed) return true;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: const Text('Las notificaciones están apagadas.'),
        action: SnackBarAction(
          label: 'Ajustes',
          onPressed: settings.openAppSettings,
        ),
      ),
    );
  return false;
}

/// One line when the notices that are on will not arrive, or not on time.
class NoticeProblem extends ConsumerWidget {
  const NoticeProblem({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(recurringTripsProvider).any((t) => t.notify);
    if (!on || !ref.watch(departureNoticesProvider).supported) {
      return const SizedBox.shrink();
    }
    final access = ref.watch(noticeAccessProvider).value;
    if (access == null || (access.allowed && access.exact)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        0,
        AppSpacing.gutter,
        AppSpacing.sm,
      ),
      child: access.allowed
          ? InfoBanner(
              icon: Icons.alarm,
              message: 'Los avisos pueden llegar hasta una hora tarde.',
              actionLabel: 'Corregir',
              onAction: () async {
                await ref.read(departureNoticesProvider).askExact();
                if (context.mounted) ref.invalidate(noticeAccessProvider);
              },
            )
          : InfoBanner(
              icon: Icons.notifications_off_outlined,
              message: 'No te llegarán los avisos.',
              actionLabel: 'Activar',
              onAction: () => allowNotices(context, ref),
            ),
    );
  }
}
