import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../application/location_controller.dart';

const String kLocationRationale =
    'Usamos tu ubicación sólo para encontrar paradas cercanas y avisarte '
    'dónde bajarte. No la guardamos ni la compartimos.';

const String kNoGpsHelp =
    'Activa tu ubicación para salir desde donde estás, o escribe tu punto '
    'de partida.';

const _noFix = SnackBar(
  content: Text('No pudimos obtener tu ubicación. Intenta de nuevo.'),
);

/// Gets the user position, asking permission **in context** with a
/// rationale sheet first. Handles denied, denied-forever and GPS off.
/// Returns null when unavailable (callers fall back to manual origin).
Future<LatLng?> ensureLocation(BuildContext context, WidgetRef ref) async {
  final controller = ref.read(locationControllerProvider.notifier);
  final messenger = ScaffoldMessenger.of(context);
  final status = await controller.refreshStatus();
  if (status == LocationStatus.granted) {
    final p = await controller.fresh();
    if (p == null) {
      messenger.showSnackBar(_noFix);
    }
    return p;
  }
  if (!context.mounted) return null;
  final accepted = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => LocationRationaleSheet(status: status),
  );
  if (accepted != true) {
    messenger.showSnackBar(const SnackBar(content: Text(kNoGpsHelp)));
    return null;
  }
  if (status == LocationStatus.deniedForever ||
      status == LocationStatus.serviceDisabled) {
    await controller.openSettings();
    return null;
  }
  final result = await controller.requestAndLocate();
  if (result != LocationStatus.granted) {
    messenger.showSnackBar(const SnackBar(content: Text(kNoGpsHelp)));
    return null;
  }
  // `ref` must not be used once the calling widget is gone (the OS dialog
  // may outlive the screen).
  if (!context.mounted) return null;
  final p = controller.now;
  if (p == null) messenger.showSnackBar(_noFix);
  return p;
}

/// Explains why we need location before the OS dialog (S1 "Sin permiso").
class LocationRationaleSheet extends StatelessWidget {
  const LocationRationaleSheet({super.key, required this.status});

  final LocationStatus status;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final (title, primary) = switch (status) {
      LocationStatus.serviceDisabled => (
        'Tu ubicación está apagada',
        'Activar ubicación',
      ),
      LocationStatus.deniedForever => (
        'Permiso de ubicación bloqueado',
        'Abrir ajustes',
      ),
      _ => ('¿Usamos tu ubicación?', 'Permitir'),
    };
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter,
        0,
        AppSpacing.gutter,
        AppSpacing.xl,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.location_on_outlined,
            size: 32,
            color: Theme.of(context).colorScheme.primary,
          ),
          const SizedBox(height: AppSpacing.sm),
          Semantics(header: true, child: Text(title, style: tt.headlineSmall)),
          const SizedBox(height: AppSpacing.sm),
          Text(kLocationRationale, style: tt.bodyLarge),
          if (status == LocationStatus.deniedForever) ...[
            const SizedBox(height: AppSpacing.sm),
            Text(
              'Lo negaste antes. Puedes activarlo en Ajustes > Aplicaciones > '
              'MuéveteUIO > Permisos.',
              style: tt.bodyMedium,
            ),
          ],
          const SizedBox(height: AppSpacing.xl),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Ahora no'),
              ),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: Text(primary),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
