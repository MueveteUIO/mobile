import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo_utils.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/providers.dart';
import '../../map/application/location_controller.dart';
import '../../map/presentation/widgets/location_prompt.dart';
import '../../map/traffic/road_network.dart';
import '../../planner/application/saved_places.dart';
import '../../profile/application/settings_controller.dart';
import '../application/places.dart';
import '../application/route_query.dart';

enum _Field { origin, destination }

/// S2 · Origin / destination search.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _originCtrl = TextEditingController();
  final _destCtrl = TextEditingController();
  final _originFocus = FocusNode();
  final _destFocus = FocusNode();
  _Field _active = _Field.destination;

  @override
  void initState() {
    super.initState();
    final draft = ref.read(tripDraftProvider);
    final loc = ref.read(locationControllerProvider);
    if (draft.origin == null && loc.position != null) {
      // Defer the provider write until after the first frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ref.read(tripDraftProvider).origin == null) {
          ref
              .read(tripDraftProvider.notifier)
              .setOrigin(Place.current(loc.position!));
          _originCtrl.text = 'Tu ubicación';
        }
      });
    }
    _originCtrl.text = draft.origin?.name ?? '';
    _destCtrl.text = draft.destination?.name ?? '';
    _originFocus.addListener(() {
      setState(() {
        if (_originFocus.hasFocus) _active = _Field.origin;
      });
    });
    _destFocus.addListener(() {
      setState(() {
        if (_destFocus.hasFocus) _active = _Field.destination;
      });
    });
    if (draft.destination == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _destFocus.requestFocus();
      });
    } else if (draft.origin == null && loc.position == null) {
      _active = _Field.origin;
    }
  }

  @override
  void dispose() {
    _originCtrl.dispose();
    _destCtrl.dispose();
    _originFocus.dispose();
    _destFocus.dispose();
    super.dispose();
  }

  TextEditingController get _ctrl =>
      _active == _Field.origin ? _originCtrl : _destCtrl;

  /// The rider is typing a place that is not chosen yet: suggestions are
  /// the only thing that matters, so they sit right under the fields and
  /// the trip options step aside until a place is picked.
  bool get _typing {
    if (!_originFocus.hasFocus && !_destFocus.hasFocus) return false;
    if (_ctrl.text.trim().isEmpty) return false;
    final draft = ref.read(tripDraftProvider);
    final chosen = _active == _Field.origin ? draft.origin : draft.destination;
    return chosen == null || chosen.name != _ctrl.text;
  }

  void _select(Place p) {
    final draft = ref.read(tripDraftProvider.notifier);
    if (_active == _Field.origin) {
      draft.setOrigin(p);
      _originCtrl.text = p.name;
      if (ref.read(tripDraftProvider).destination == null) {
        _destFocus.requestFocus();
      } else {
        FocusScope.of(context).unfocus();
      }
    } else {
      draft.setDestination(p);
      _destCtrl.text = p.name;
      if (ref.read(tripDraftProvider).origin == null) {
        _originFocus.requestFocus();
      } else {
        FocusScope.of(context).unfocus();
      }
    }
    setState(() {});
  }

  void _onChanged(_Field f, String text) {
    final draft = ref.read(tripDraftProvider);
    final current = f == _Field.origin ? draft.origin : draft.destination;
    if (current != null && current.name != text) {
      final n = ref.read(tripDraftProvider.notifier);
      f == _Field.origin ? n.setOrigin(null) : n.setDestination(null);
    }
    setState(() {});
  }

  Future<void> _useMyLocation() async {
    final field = _active;
    final p = await ensureLocation(context, ref);
    if (p == null || !mounted) return;
    _active = field;
    _select(Place.current(p));
  }

  Future<void> _pickOnMap() async {
    final field = _active;
    final p = await context.push<LatLng>('/pick');
    if (p == null || !mounted) return;
    _active = field;
    _select(Place.point(p));
  }

  void _swap() {
    ref.read(tripDraftProvider.notifier).swap();
    final t = _originCtrl.text;
    _originCtrl.text = _destCtrl.text;
    _destCtrl.text = t;
    setState(() {});
  }

  Future<void> _pickTime() async {
    final draft = ref.read(tripDraftProvider);
    final now = DateTime.now();
    final initial = draft.departAt ?? now;
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
      helpText: 'Salir a las…',
    );
    if (t == null || !mounted) return;
    var at = DateTime(now.year, now.month, now.day, t.hour, t.minute);
    if (at.isBefore(now.subtract(const Duration(minutes: 5)))) {
      at = at.add(const Duration(days: 1));
    }
    ref.read(tripDraftProvider.notifier).setDepartAt(at);
  }

  void _submit() {
    final draft = ref.read(tripDraftProvider);
    if (!draft.complete) return;
    final recents = ref.read(recentPlacesProvider.notifier);
    recents.add(draft.origin!);
    recents.add(draft.destination!);
    context.push(
      RouteQuery(
        origin: draft.origin!,
        destination: draft.destination!,
        departAt: draft.departAt,
      ).location(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final draft = ref.watch(tripDraftProvider);
    final noGps = !ref.watch(
      locationControllerProvider.select((s) => s.granted),
    );
    final tt = Theme.of(context).textTheme;
    final typing = _typing;
    return Scaffold(
      appBar: AppBar(title: const Text('Planear viaje')),
      body: ReadableWidth(
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(AppSpacing.gutter),
                      child: _RouteFields(
                        originCtrl: _originCtrl,
                        destCtrl: _destCtrl,
                        originFocus: _originFocus,
                        destFocus: _destFocus,
                        originHelp: noGps && draft.origin == null
                            ? 'Escribe desde dónde sales'
                            : null,
                        onChanged: _onChanged,
                        onSwap: _swap,
                      ),
                    ),
                    if (!typing) ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.gutter,
                        ),
                        child: Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.sm,
                          children: [
                            ActionChip(
                              avatar: const Icon(Icons.my_location),
                              label: const Text('Usar mi ubicación'),
                              onPressed: _useMyLocation,
                            ),
                            ActionChip(
                              avatar: const Icon(Icons.map_outlined),
                              label: const Text('Elegir en mapa'),
                              onPressed: _pickOnMap,
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppSpacing.gutter,
                          AppSpacing.sm,
                          AppSpacing.sm,
                          0,
                        ),
                        child: Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: AppSpacing.sm,
                          children: [
                            Text('Salir:', style: tt.bodyLarge),
                            MenuAnchor(
                              builder: (context, menu, _) => TextButton.icon(
                                onPressed: () =>
                                    menu.isOpen ? menu.close() : menu.open(),
                                icon: const Icon(Icons.schedule),
                                label: Text(
                                  draft.departAt == null
                                      ? 'Ahora'
                                      : 'A las ${Fmt.time(draft.departAt!)}',
                                ),
                              ),
                              menuChildren: [
                                MenuItemButton(
                                  onPressed: () => ref
                                      .read(tripDraftProvider.notifier)
                                      .setDepartAt(null),
                                  child: const Text('Ahora'),
                                ),
                                MenuItemButton(
                                  onPressed: _pickTime,
                                  child: const Text('Salir a las…'),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const ReducedFareTile(dense: true),
                    ],
                    _Suggestions(
                      query: _ctrl.text,
                      field: _active,
                      onSelect: _select,
                    ),
                  ],
                ),
              ),
              if (!typing)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.gutter,
                    AppSpacing.sm,
                    AppSpacing.gutter,
                    AppSpacing.md,
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: draft.complete ? _submit : null,
                      child: const Text('Ver rutas'),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Tarifa reducida" switch bound to the profile setting (DESIGN.md › S11 · Perfil y ajustes).
class ReducedFareTile extends ConsumerWidget {
  const ReducedFareTile({super.key, this.dense = false});

  final bool dense;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final on = ref.watch(settingsProvider.select((s) => s.reducedFare));
    final cs = Theme.of(context).colorScheme;
    return SwitchListTile.adaptive(
      value: on,
      onChanged: ref.read(settingsProvider.notifier).setReducedFare,
      secondary: Icon(Icons.school, color: cs.tertiary),
      title: const Text('Tarifa reducida'),
      subtitle: dense
          ? null
          : const Text('Estudiantes, tercera edad y personas con discapacidad'),
    );
  }
}

class _RouteFields extends StatelessWidget {
  const _RouteFields({
    required this.originCtrl,
    required this.destCtrl,
    required this.originFocus,
    required this.destFocus,
    required this.onChanged,
    required this.onSwap,
    this.originHelp,
  });

  final TextEditingController originCtrl;
  final TextEditingController destCtrl;
  final FocusNode originFocus;
  final FocusNode destFocus;
  final void Function(_Field, String) onChanged;
  final VoidCallback onSwap;
  final String? originHelp;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLowest,
        borderRadius: AppRadii.card,
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              children: [
                TextField(
                  controller: originCtrl,
                  focusNode: originFocus,
                  textInputAction: TextInputAction.next,
                  onChanged: (t) => onChanged(_Field.origin, t),
                  decoration: InputDecoration(
                    labelText: 'Desde',
                    helperText: originHelp,
                    prefixIcon: ExcludeSemantics(
                      child: Icon(
                        Icons.radio_button_unchecked,
                        size: 16,
                        color: cs.primary,
                      ),
                    ),
                    suffixIcon: _clear(originCtrl, _Field.origin),
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                TextField(
                  controller: destCtrl,
                  focusNode: destFocus,
                  textInputAction: TextInputAction.search,
                  onChanged: (t) => onChanged(_Field.destination, t),
                  decoration: InputDecoration(
                    labelText: 'Hasta',
                    prefixIcon: ExcludeSemantics(
                      child: Icon(Icons.location_on, color: cs.secondary),
                    ),
                    suffixIcon: _clear(destCtrl, _Field.destination),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Intercambiar origen y destino',
            onPressed: onSwap,
            icon: const Icon(Icons.swap_vert),
          ),
        ],
      ),
    );
  }

  Widget _clear(TextEditingController c, _Field f) {
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) => c.text.isEmpty
          ? const SizedBox.shrink()
          : IconButton(
              tooltip: 'Borrar',
              icon: const Icon(Icons.close),
              onPressed: () {
                c.clear();
                onChanged(f, '');
              },
            ),
    );
  }
}

class _Suggestions extends ConsumerWidget {
  const _Suggestions({
    required this.query,
    required this.field,
    required this.onSelect,
  });

  final String query;
  final _Field field;
  final ValueChanged<Place> onSelect;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saved = ref.watch(savedPlacesProvider);
    final net = ref.watch(transitNetworkProvider);
    final q = query.trim();
    final draft = ref.watch(tripDraftProvider);
    final selected = field == _Field.origin ? draft.origin : draft.destination;
    final typing = q.isNotEmpty && selected?.name != q;
    if (!typing) {
      final recents = ref.watch(recentPlacesProvider);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (saved.isNotEmpty) ...[
            const SectionHeader('Guardados'),
            for (final p in saved)
              _PlaceTile(
                place: p.asPlace,
                icon: p.kind.icon,
                onTap: () => onSelect(p.asPlace),
              ),
          ],
          if (recents.isNotEmpty) ...[
            const SectionHeader('Recientes'),
            for (final p in recents)
              _PlaceTile(
                place: p,
                icon: Icons.history,
                onTap: () => onSelect(p),
              ),
          ],
          const SectionHeader('Lugares conocidos'),
          for (final p in kLandmarks.take(6))
            _PlaceTile(place: p, onTap: () => onSelect(p)),
        ],
      );
    }
    // Rounded to ~500 m so GPS jitter does not reshuffle the list.
    final near = ref.watch(
      locationControllerProvider.select(
        (s) => s.position == null
            ? null
            : LatLng(
                (s.position!.latitude * 200).round() / 200,
                (s.position!.longitude * 200).round() / 200,
              ),
      ),
    );
    final results = searchPlaces(
      q,
      network: net.value,
      saved: [for (final s in saved) s.asPlace],
      pois: ref.watch(placeIndexProvider).value,
      roads: ref.watch(roadNetworkProvider).value,
      near: near,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (net.isLoading) const LinearProgressIndicator(),
        if (net.hasError)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
            child: Text(
              'Sin datos de paradas: buscamos sólo en lugares conocidos y guardados.',
            ),
          ),
        if (results.isEmpty)
          Padding(
            padding: const EdgeInsets.all(AppSpacing.gutter),
            child: Text(
              'No encontramos «$q». Prueba con otro nombre, una parada o una '
              'esquina, por ejemplo «Amazonas y Colón».',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          )
        else ...[
          const SectionHeader('Lugares, paradas y esquinas'),
          for (final p in results)
            _PlaceTile(place: p, from: near, onTap: () => onSelect(p)),
        ],
      ],
    );
  }
}

class _PlaceTile extends StatelessWidget {
  const _PlaceTile({
    required this.place,
    required this.onTap,
    this.icon,
    this.from,
  });

  final Place place;
  final IconData? icon;
  final VoidCallback onTap;

  /// Rider position: shows how far each result is.
  final LatLng? from;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: place.kind == PlaceKind.stop && place.modes.isNotEmpty
          ? ModeBadge(mode: place.modes.first)
          : Icon(icon ?? place.icon),
      title: Text(place.name),
      subtitle: (place.subtitle == null || place.subtitle!.isEmpty)
          ? null
          : Text(place.subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis),
      trailing: from == null
          ? null
          : NumText(
              GeoUtils.formatDistance(
                const Distance().as(LengthUnit.Meter, from!, place.position),
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
      onTap: onTap,
    );
  }
}
