import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/geo/geo.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../../data/providers.dart';
import '../../../profile/application/settings_controller.dart';
import '../../../routing/application/places.dart';
import '../../../routing/application/point_names.dart';
import '../../../routing/application/route_query.dart';
import '../../application/location_controller.dart';
import '../../application/map_state.dart';
import 'home_sheet.dart';
import 'stop_sheet.dart';

/// Long-press point actions (Google Maps "dropped pin"): distance from
/// you, nearest stop, and the two trip actions; coordinates can be copied.
class PointSheet extends ConsumerWidget {
  const PointSheet({super.key, required this.point, this.place});

  final LatLng point;

  /// The place there, when it already has a name for this person.
  final Place? place;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final place = this.place ?? ref.watch(pointNamesProvider)(point);
    final inside = QuitoGeo.contains(point);
    final me = ref.watch(locationControllerProvider.select((s) => s.position));
    final nearest = ref.watch(stopsOnFootProvider(point))?.firstOrNull;
    final coords =
        '${point.latitude.toStringAsFixed(5)}, ${point.longitude.toStringAsFixed(5)}';
    final facts = <(IconData, String, Stop?)>[
      // From another city it says nothing.
      if (me != null && QuitoGeo.contains(me))
        (
          Icons.near_me_outlined,
          'A ${Fmt.distance(GeoUtils.haversine(me, point))} de ti',
          null,
        ),
      if (nearest != null)
        (
          Icons.signpost_outlined,
          'Parada más cercana: ${nearest.stop.name} '
              '(${Fmt.minutes(nearest.walk.duration)} min a pie)',
          nearest.stop,
        ),
    ];
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.gutter,
          0,
          AppSpacing.gutter,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NumText(place.name, style: tt.headlineSmall),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () {
                Clipboard.setData(ClipboardData(text: coords));
                ref.read(hapticsProvider).selection();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Coordenadas copiadas')),
                );
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    NumText(
                      coords,
                      style: tt.bodyMedium!.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Icon(
                      Icons.copy,
                      size: 16,
                      color: cs.onSurfaceVariant,
                      semanticLabel: 'Copiar coordenadas',
                    ),
                  ],
                ),
              ),
            ),
            for (final (icon, text, stop) in facts)
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: stop == null
                    ? null
                    : () {
                        ref.read(hapticsProvider).tap();
                        Navigator.of(context).pop();
                        showStopSheet(context, stop);
                      },
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: stop == null ? 0 : kMinInteractiveDimension,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Icon(icon, size: 20, color: cs.primary),
                        const SizedBox(width: 8),
                        Expanded(child: NumText(text, style: tt.bodyMedium)),
                        if (stop != null)
                          Icon(
                            Icons.chevron_right,
                            size: 20,
                            color: cs.onSurfaceVariant,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            if (!inside)
              Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Text(
                  'Este punto está fuera del área que cubre MuéveteUIO.',
                  style: tt.bodyMedium,
                ),
              ),
            const SizedBox(height: AppSpacing.lg),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                FilledButton.icon(
                  icon: const Icon(Icons.directions),
                  label: const Text('Ir aquí'),
                  onPressed: () {
                    ref.read(hapticsProvider).tap();
                    final router = GoRouter.of(context);
                    final target = prepareGoToPlace(ref, place);
                    Navigator.of(context).pop();
                    router.push(target);
                  },
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.trip_origin),
                  label: const Text('Salir desde aquí'),
                  onPressed: () {
                    ref.read(hapticsProvider).tap();
                    final router = GoRouter.of(context);
                    final draft = ref.read(tripDraftProvider.notifier);
                    draft.reset(origin: place);
                    Navigator.of(context).pop();
                    router.push('/search');
                  },
                ),
                if (inside)
                  TextButton.icon(
                    icon: const Icon(Icons.travel_explore),
                    label: const Text('Hasta dónde llego'),
                    onPressed: () {
                      ref.read(hapticsProvider).tap();
                      final router = GoRouter.of(context);
                      Navigator.of(context).pop();
                      router.push(RouteQuery.reach(place));
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
