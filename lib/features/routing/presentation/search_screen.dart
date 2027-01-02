import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo_utils.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/providers.dart';
import '../../lines/presentation/lines_screen.dart';
import '../../map/application/location_controller.dart';
import '../../map/presentation/widgets/location_prompt.dart';
import '../../map/traffic/road_network.dart';
import '../../planner/application/habits.dart';
import '../../planner/application/saved_places.dart';
import '../application/places.dart';
import '../application/point_names.dart';
import '../application/route_query.dart';
import '../domain/routing.dart' show streetsProvider;
import 'widgets/depart_time_button.dart';

enum _Field { origin, destination }

/// S2: Origin / destination search.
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
    // The draft outlives the screen, and the rider moves.
    if (loc.position case final p?
        when draft.origin == null ||
            draft.origin!.kind == PlaceKind.currentLocation) {
      // Defer the provider write until after the first frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final here = Place.current(p);
        ref.read(tripDraftProvider.notifier).setOrigin(here);
        _originCtrl.text = here.name;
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

  /// Typing over a place already chosen replaces it: nobody edits «Tu
  /// ubicación» letter by letter. A second tap leaves the cursor there.
  void _onTap(_Field f) {
    final origin = f == _Field.origin;
    final draft = ref.read(tripDraftProvider);
    final chosen = origin ? draft.origin : draft.destination;
    final ctrl = origin ? _originCtrl : _destCtrl;
    if ((origin ? _originFocus : _destFocus).hasFocus) return;
    if (chosen == null || chosen.name != ctrl.text) return;
    ctrl.selection = TextSelection(
      baseOffset: 0,
      extentOffset: ctrl.text.length,
    );
  }

  /// Chooses [p] for the active field. With both ends known there is nothing
  /// left to ask: the routes open at once.
  void _select(Place p) {
    final draft = ref.read(tripDraftProvider.notifier);
    final origin = _active == _Field.origin;
    origin ? draft.setOrigin(p) : draft.setDestination(p);
    (origin ? _originCtrl : _destCtrl).text = p.name;
    // From a place to itself is not a trip: the other end is asked again.
    final now = ref.read(tripDraftProvider);
    final other = origin ? now.destination : now.origin;
    if (other != null && GeoUtils.haversine(other.position, p.position) < 30) {
      origin ? draft.setDestination(null) : draft.setOrigin(null);
      (origin ? _destCtrl : _originCtrl).clear();
    }
    if (ref.read(tripDraftProvider).complete) {
      // On the nodes: unfocusing the route's scope would remember the field
      // and bring the keyboard back when the rider returns from the routes.
      _originFocus.unfocus();
      _destFocus.unfocus();
      _submit();
    } else {
      (origin ? _destFocus : _originFocus).requestFocus();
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
    _select(ref.read(pointNamesProvider)(p));
  }

  void _swap() {
    ref.read(tripDraftProvider.notifier).swap();
    final t = _originCtrl.text;
    _originCtrl.text = _destCtrl.text;
    _destCtrl.text = t;
    setState(() {});
  }

  void _submit() {
    final draft = ref.read(tripDraftProvider);
    if (!draft.complete) return;
    final recents = ref.read(recentPlacesProvider.notifier);
    recents.add(draft.origin!);
    recents.add(draft.destination!);
    // Looking tomorrow up says nothing of where one goes at this hour.
    if (draft.departAt == null) {
      ref.read(habitsProvider.notifier).goesTo(draft.destination!);
    }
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
    // Ready for a point picked on the map.
    ref.watch(pointNamesProvider);
    final noGps = !ref.watch(
      locationControllerProvider.select((s) => s.granted),
    );
    final typing = _typing;
    return Scaffold(
      appBar: AppBar(
        actions: [
          // Same ceiling as AppBar titles: the bar does not grow.
          MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.34,
            child: DepartTimeButton(
              at: draft.departAt,
              onChanged: ref.read(tripDraftProvider.notifier).setDepartAt,
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
        ],
      ),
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
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.gutter,
                        AppSpacing.sm,
                        AppSpacing.xs,
                        AppSpacing.sm,
                      ),
                      child: _RouteFields(
                        originCtrl: _originCtrl,
                        destCtrl: _destCtrl,
                        originFocus: _originFocus,
                        destFocus: _destFocus,
                        originHelp: noGps && draft.origin == null
                            ? 'Escribe desde dónde sales'
                            : null,
                        onTap: _onTap,
                        onChanged: _onChanged,
                        onSwap: _swap,
                      ),
                    ),
                    if (!typing) ...[
                      if (_active == _Field.origin || draft.origin == null)
                        ListTile(
                          leading: const Icon(Icons.my_location),
                          title: const Text('Usar mi ubicación'),
                          onTap: _useMyLocation,
                        ),
                      _PickOnMapTile(onTap: _pickOnMap),
                    ],
                    _Suggestions(
                      query: _ctrl.text,
                      field: _active,
                      onSelect: _select,
                      onPickOnMap: _pickOnMap,
                    ),
                  ],
                ),
              ),
              // Only after coming back with both ends chosen.
              if (!typing && draft.complete)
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
                      onPressed: _submit,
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

class _RouteFields extends StatelessWidget {
  const _RouteFields({
    required this.originCtrl,
    required this.destCtrl,
    required this.originFocus,
    required this.destFocus,
    required this.onTap,
    required this.onChanged,
    required this.onSwap,
    this.originHelp,
  });

  final TextEditingController originCtrl;
  final TextEditingController destCtrl;
  final FocusNode originFocus;
  final FocusNode destFocus;
  final void Function(_Field) onTap;
  final void Function(_Field, String) onChanged;
  final VoidCallback onSwap;
  final String? originHelp;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: Column(
            children: [
              TextField(
                controller: originCtrl,
                focusNode: originFocus,
                textInputAction: TextInputAction.next,
                onTap: () => onTap(_Field.origin),
                onChanged: (t) => onChanged(_Field.origin, t),
                decoration: InputDecoration(
                  labelText: 'Desde',
                  helperText: originHelp,
                  helperMaxLines: 2,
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
                onTap: () => onTap(_Field.destination),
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
    required this.onPickOnMap,
  });

  final String query;
  final _Field field;
  final ValueChanged<Place> onSelect;
  final VoidCallback onPickOnMap;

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
                onLongPress: () => confirmDelete(
                  context,
                  title: '¿Quitar «${p.name}»?',
                  message: 'Ya no saldrá entre tus búsquedas recientes.',
                  toast: 'Búsqueda eliminada',
                  onDelete: () =>
                      ref.read(recentPlacesProvider.notifier).remove(p),
                ),
              ),
          ],
          // Ideas for the first search only.
          if (recents.isEmpty)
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
      streets: ref.watch(streetsProvider),
      near: near,
    );
    final network = net.value;
    // Typing the name painted on the bus asks for the bus, not for a place.
    final lines = network == null
        ? const <TransitLine>[]
        : searchLines(q, network);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (net.isLoading) const LinearProgressIndicator(),
        for (final l in lines) _LineTile(line: l, network: network!),
        if (net.hasError)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: AppSpacing.gutter),
            child: Text(
              'Sin datos de paradas: buscamos sólo en lugares conocidos y guardados.',
            ),
          ),
        if (results.isEmpty && lines.isEmpty)
          Padding(
            padding: const EdgeInsets.all(AppSpacing.gutter),
            child: NumText(
              'No encontramos «$q». Prueba con una esquina, como «Amazonas y '
              'Colón».',
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          )
        else
          for (final p in results)
            _PlaceTile(place: p, from: near, onTap: () => onSelect(p)),
        // A place we do not have is still somewhere on the map.
        _PickOnMapTile(onTap: onPickOnMap),
      ],
    );
  }
}

class _PickOnMapTile extends StatelessWidget {
  const _PickOnMapTile({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: const Icon(Icons.map_outlined),
    title: const Text('Elegir en el mapa'),
    onTap: onTap,
  );
}

/// A bus among the places: same shape as [_PlaceTile], so the names line up.
class _LineTile extends StatelessWidget {
  const _LineTile({required this.line, required this.network});

  final TransitLine line;
  final TransitNetwork network;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: ModeIconCircle(style: line.mode.style(context), size: 24),
    title: Text(line.shortName),
    subtitle: Text(line.sign ?? lineEnds(line, network)),
    onTap: () => context.go('/lines/${Uri.encodeComponent(line.id)}'),
  );
}

class _PlaceTile extends StatelessWidget {
  const _PlaceTile({
    required this.place,
    required this.onTap,
    this.onLongPress,
    this.icon,
    this.from,
  });

  final Place place;
  final IconData? icon;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  /// Rider position: shows how far each result is.
  final LatLng? from;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: place.kind == PlaceKind.stop && place.modes.isNotEmpty
          ? ModeIconCircle(style: place.modes.first.style(context), size: 24)
          : Icon(icon ?? place.icon),
      title: NumText(place.name),
      subtitle: (place.subtitle == null || place.subtitle!.isEmpty)
          ? null
          : NumText(
              place.subtitle!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
      trailing: from == null
          ? null
          : NumText(
              Fmt.distance(
                const Distance().as(LengthUnit.Meter, from!, place.position),
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}
