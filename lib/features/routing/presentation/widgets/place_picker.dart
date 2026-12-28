import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/num_text.dart';
import '../../../../data/providers.dart';
import '../../../map/presentation/widgets/location_prompt.dart';
import '../../../map/traffic/road_network.dart' show roadNetworkProvider;
import '../../application/places.dart';
import '../../application/point_names.dart';
import '../../domain/routing.dart' show streetsProvider;

/// Full-screen dialog to choose a place (search, GPS, or pick on map).
Future<Place?> showPlacePicker(
  BuildContext context, {
  String title = 'Elegir lugar',
  bool allowCurrentLocation = true,
}) {
  return Navigator.of(context, rootNavigator: true).push<Place>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) =>
          _PlacePicker(title: title, allowCurrent: allowCurrentLocation),
    ),
  );
}

class _PlacePicker extends ConsumerStatefulWidget {
  const _PlacePicker({required this.title, required this.allowCurrent});

  final String title;
  final bool allowCurrent;

  @override
  ConsumerState<_PlacePicker> createState() => _PlacePickerState();
}

class _PlacePickerState extends ConsumerState<_PlacePicker> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _useLocation() async {
    final nav = Navigator.of(context);
    final p = await ensureLocation(context, ref);
    if (p != null && mounted) nav.pop(Place.current(p));
  }

  Future<void> _pickOnMap() async {
    final nav = Navigator.of(context);
    final p = await context.push<LatLng>('/pick');
    if (p != null && mounted) nav.pop(ref.read(pointNamesProvider)(p));
  }

  @override
  Widget build(BuildContext context) {
    final network = ref.watch(transitNetworkProvider).value;
    // Ready for a point picked on the map.
    ref.watch(pointNamesProvider);
    final q = _controller.text;
    final results = searchPlaces(
      q,
      network: network,
      pois: ref.watch(placeIndexProvider).value,
      roads: ref.watch(roadNetworkProvider).value,
      streets: ref.watch(streetsProvider),
      limit: 20,
    );
    final shown = q.trim().isEmpty ? [for (final l in kLandmarks) l] : results;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(
        children: [
          Padding(
            padding: const EdgeInsets.all(AppSpacing.gutter),
            child: TextField(
              controller: _controller,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: 'Busca un lugar o parada',
                prefixIcon: Icon(Icons.search),
              ),
            ),
          ),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              const SizedBox(width: AppSpacing.sm),
              if (widget.allowCurrent)
                ActionChip(
                  avatar: const Icon(Icons.my_location),
                  label: const Text('Usar mi ubicación'),
                  onPressed: _useLocation,
                ),
              ActionChip(
                avatar: const Icon(Icons.map_outlined),
                label: const Text('Elegir en mapa'),
                onPressed: _pickOnMap,
              ),
            ],
          ),
          if (q.trim().isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.gutter,
                AppSpacing.md,
                AppSpacing.gutter,
                0,
              ),
              child: Text(
                'Lugares conocidos',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.all(AppSpacing.gutter),
              child: NumText(
                'No encontramos «$q». Prueba con otra palabra o elige en el mapa.',
              ),
            ),
          for (final p in shown)
            ListTile(
              leading: Icon(p.icon),
              title: NumText(p.name),
              subtitle: p.subtitle == null || p.subtitle!.isEmpty
                  ? null
                  : NumText(p.subtitle!),
              onTap: () => Navigator.of(context).pop(p),
            ),
        ],
      ),
    );
  }
}
