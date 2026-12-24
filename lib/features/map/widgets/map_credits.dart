import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/open_link.dart';
import '../vector/map_files.dart';

/// Someone whose data is on the map.
@immutable
class MapCredit {
  /// Creates the credit.
  const MapCredit(this.label, this.url, {this.onMap});

  /// How the list of credits names them.
  final String label;

  /// Their page or terms.
  final String url;

  /// Their name on the map itself, if they ask for more than the list.
  final String? onMap;
}

/// Who is behind each piece of the maps.
abstract final class MapSource {
  static const osm = MapCredit(
    '© OpenStreetMap, licencia ODbL',
    'https://www.openstreetmap.org/copyright',
    onMap: 'OpenStreetMap',
  );
  static const openMapTiles = MapCredit(
    '© OpenMapTiles',
    'https://www.openmaptiles.org/',
  );
  static const openFreeMap = MapCredit(
    'OpenFreeMap',
    'https://openfreemap.org',
  );
  static const relief = MapCredit(
    'Relieve: Mapzen, SRTM',
    'https://registry.opendata.aws/terrain-tiles/',
  );

  /// The names the photo server gives in its `copyrightText`.
  static const esri = MapCredit(
    '© Esri, Vantor, Earthstar Geographics y la comunidad de usuarios de SIG',
    'https://www.esri.com/en-us/legal/terms/full-master-agreement',
    onMap: 'Esri, Vantor, Earthstar Geographics',
  );

  /// Asked for in these words, apart from the owners of the photo.
  static const poweredByEsri = MapCredit(
    'Powered by Esri',
    'https://www.esri.com',
  );
  static const tomTom = MapCredit(
    'Tráfico: © TomTom',
    'https://www.tomtom.com/legal/en_gb/product-attributions/',
    onMap: 'TomTom',
  );

  /// The names of the app's own map. OpenFreeMap serves it only to a phone
  /// that could not unpack the one that travels with the app.
  static List<MapCredit> get names => [
    osm,
    openMapTiles,
    if (MapFiles.folder == null) openFreeMap,
  ];

  /// The app's own map, whole.
  static List<MapCredit> get streets => [...names, relief];
}

/// A map with the credits its data asks for in a corner.
///
/// They are in sight when it opens, without touching anything, and fold into
/// an "i" after five seconds or at the first touch of the map: what the
/// guidelines of OpenStreetMap ask for and allow. The "i" opens the whole
/// list. The one MapLibre brings starts folded, leaves credits out and takes
/// the theme and the language of the phone, not the app's.
class CreditedMap extends StatefulWidget {
  /// Lays the credits over [map].
  const CreditedMap({
    required this.map,
    required this.credits,
    this.corner = Alignment.topRight,
    this.margin = const EdgeInsets.all(AppSpacing.sm),
    super.key,
  });

  final Widget map;

  /// Who to credit, in order.
  final List<MapCredit> credits;

  final Alignment corner;

  /// From the edges of the map to what is seen of the credits.
  final EdgeInsets margin;

  @override
  State<CreditedMap> createState() => _CreditedMapState();
}

class _CreditedMapState extends State<CreditedMap> {
  /// What the finger can touch around what is seen, up to 48 dp.
  static const _around = 8.0;

  /// How much the names over the map can grow, so as not to cover it. The list
  /// they open grows as much as the person wants.
  static const _maxGrowth = 1.5;

  Timer? _folding;
  bool _named = true;

  String _names(CreditedMap map) =>
      '© ${[for (final c in map.credits) ?c.onMap].join(', ')}';

  @override
  void initState() {
    super.initState();
    _folding = Timer(const Duration(seconds: 5), _fold);
  }

  @override
  void didUpdateWidget(covariant CreditedMap old) {
    super.didUpdateWidget(old);
    // Another map, with other owners.
    if (_names(old) == _names(widget)) return;
    _folding?.cancel();
    _folding = Timer(const Duration(seconds: 5), _fold);
    _named = true;
  }

  @override
  void dispose() {
    _folding?.cancel();
    super.dispose();
  }

  void _fold() {
    _folding?.cancel();
    if (_named) setState(() => _named = false);
  }

  void _list() {
    _fold();
    unawaited(
      showDialog<void>(
        context: context,
        builder: (context) {
          final theme = Theme.of(context);
          return SimpleDialog(
            title: const Text('Datos del mapa'),
            children: [
              for (final c in widget.credits)
                Semantics(
                  link: true,
                  child: SimpleDialogOption(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xl,
                      vertical: AppSpacing.md,
                    ),
                    onPressed: () => openLink(context, c.url),
                    child: Text(
                      c.label,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Listener(onPointerDown: (_) => _fold(), child: widget.map),
        Align(
          alignment: widget.corner,
          child: Padding(
            padding: (widget.margin - const EdgeInsets.all(_around)).clamp(
              EdgeInsets.zero,
              EdgeInsetsGeometry.infinity,
            ),
            child: _credits(context),
          ),
        ),
      ],
    );
  }

  Widget _credits(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final right = widget.corner.x > 0;
    final names = _names(widget);
    final motion = AppMotion.of(context, AppDurations.medium);
    final text = AnimatedSwitcher(
      duration: motion,
      switchInCurve: AppCurves.standard,
      switchOutCurve: AppCurves.standard.flipped,
      // The names leave with the space they took: never an empty box.
      transitionBuilder: (child, open) => SizeTransition(
        axis: Axis.horizontal,
        sizeFactor: open,
        fixedCrossAxisSizeFactor: 1,
        alignment: right ? Alignment.centerRight : Alignment.centerLeft,
        child: SizeTransition(
          sizeFactor: open,
          fixedCrossAxisSizeFactor: 1,
          child: child,
        ),
      ),
      child: !_named
          ? const SizedBox.shrink()
          : Padding(
              padding: EdgeInsets.fromLTRB(
                right ? 12 : 0,
                4,
                right ? 0 : 12,
                4,
              ),
              child: Text(
                names,
                textScaler: MediaQuery.textScalerOf(context)
                    .clamp(maxScaleFactor: _maxGrowth),
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
    );
    return Semantics(
      container: true,
      button: true,
      label: 'Datos del mapa',
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: _list,
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.all(_around),
            // With a colour of its own: below there may be a photo.
            child: Ink(
              decoration: BoxDecoration(
                color: cs.surfaceContainerLowest,
                borderRadius: BorderRadius.circular(16),
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 280),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (right) Flexible(child: text),
                    Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(
                        Icons.info_outline,
                        size: 20,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    if (!right) Flexible(child: text),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
