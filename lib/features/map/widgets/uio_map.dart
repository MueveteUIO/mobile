import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/geo/quito_bounds.dart';
import '../../../core/theme/app_tokens.dart';
import 'map_credits.dart';

/// Strava-style quiet basemap: OSM tiles desaturated to 30 % and lifted
/// slightly, so the colored transit lines are the only saturated thing on
/// screen (streets, parks and labels stay readable but recede).
Widget mutedTileBuilder(
  BuildContext context,
  Widget tileWidget,
  TileImage tile,
) {
  return ColorFiltered(colorFilter: _muted, child: tileWidget);
}

const double _s = 0.30; // saturation kept
const double _lift = 14; // brighten (0-255)
const ColorFilter _muted = ColorFilter.matrix(<double>[
  0.2126 * (1 - _s) + _s,
  0.7152 * (1 - _s),
  0.0722 * (1 - _s),
  0,
  _lift,
  0.2126 * (1 - _s),
  0.7152 * (1 - _s) + _s,
  0.0722 * (1 - _s),
  0,
  _lift,
  0.2126 * (1 - _s),
  0.7152 * (1 - _s),
  0.0722 * (1 - _s) + _s,
  0,
  _lift,
  0,
  0,
  0,
  1,
  0,
]);

/// Raster basemap styles. None needs an API key.
///
/// * [osm] / [osmDark]: OpenStreetMap standard tiles (live OSM data,
///   re-rendered within days of an edit), muted in light mode and
///   color-inverted in dark mode.
/// * [satellite]: Esri World Imagery plus Esri reference overlays for street
///   and place names (hybrid view). Free for non-revenue apps with Esri
///   attribution; production needs an ArcGIS Location Platform key.
/// * [terrain]: OpenTopoMap (relief shading + contours; shows Quito's
///   ravines and the Pichincha slopes). Max native zoom 17.
/// * [transport]: ÖPNVKarte (memomaps.de), an OSM render that highlights
///   public-transport lines and stops.
///
/// The normal map is ours (see `map_style.dart`); these are the alternatives
/// and what runs where the vector engine does not. The OSM tile policy allows
/// moderate app use only.
enum UioTileStyle {
  /// Standard OpenStreetMap tiles.
  osm,

  /// OpenStreetMap tiles with a dark color filter.
  osmDark,

  /// Esri World Imagery with labels (hybrid).
  satellite,

  /// OpenTopoMap relief.
  terrain,

  /// ÖPNVKarte public-transport map.
  transport;

  /// Tile URL template.
  String get urlTemplate => switch (this) {
    osm || osmDark => 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
    satellite =>
      'https://server.arcgisonline.com/ArcGIS/rest/services/'
          'World_Imagery/MapServer/tile/{z}/{y}/{x}',
    terrain => 'https://tile.opentopomap.org/{z}/{x}/{y}.png',
    transport => 'https://tileserver.memomaps.de/tilegen/{z}/{x}/{y}.png',
  };

  /// Label overlays drawn above the base tiles (satellite hybrid).
  List<String> get overlayTemplates => this == satellite
      ? const [
          'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/'
              'World_Transportation/MapServer/tile/{z}/{y}/{x}',
          'https://server.arcgisonline.com/ArcGIS/rest/services/Reference/'
              'World_Boundaries_and_Places/MapServer/tile/{z}/{y}/{x}',
        ]
      : const [];

  /// Highest zoom the server renders; flutter_map upscales beyond it.
  int get maxNativeZoom => switch (this) {
    terrain => 17,
    transport => 18,
    _ => 19,
  };

  /// Per-tile builder: muted in light mode, dark filter for [osmDark].
  TileBuilder? get tileBuilder => switch (this) {
    osm => mutedTileBuilder,
    osmDark => darkModeTileBuilder,
    _ => null,
  };

  /// Who to credit. The lines drawn over any of them are OpenStreetMap's.
  List<MapCredit> get credits => switch (this) {
    osm || osmDark => const [MapSource.osm],
    satellite => const [MapSource.esri, MapSource.poweredByEsri, MapSource.osm],
    terrain => const [MapSource.openTopoMap, MapSource.osm],
    transport => const [MapSource.memomaps, MapSource.osm],
  };
}

/// Base map of Quito built on `flutter_map`, with OSM tiles, a proper
/// user-agent and its [credits][CreditedMap].
///
/// Put overlay layers (e.g. [PolylineLayer], `TransitLineLayer`,
/// `StopMarkersLayer`, `AnimatedRoutePolyline`) in [children]; they are drawn
/// above the tiles and below the credits.
class UioMap extends StatelessWidget {
  /// Creates the map.
  const UioMap({
    super.key,
    this.mapController,
    this.initialCenter = QuitoGeo.center,
    this.initialZoom = 13,
    this.minZoom = 10,
    this.maxZoom = 19,
    this.tileStyle = UioTileStyle.osm,
    this.children = const [],
    this.onTap,
    this.onLongPress,
    this.onPositionChanged,
    this.onMapReady,
    this.constrainToQuito = true,
    this.interactive = true,
    this.showTiles = true,
    this.allowRotation = false,
    this.overlayLayers = const [],
    this.extraCredits = const [],
    this.creditsCorner = Alignment.topRight,
    this.creditsMargin = const EdgeInsets.all(AppSpacing.md),
  });

  /// Package name sent in the tile request User-Agent (OSM tile policy).
  static const String userAgentPackageName = 'ec.mueveteuio.app';

  /// Optional controller to move the camera.
  final MapController? mapController;

  /// Initial center (default: Quito centro).
  final LatLng initialCenter;

  /// Initial zoom.
  final double initialZoom;

  /// Minimum zoom.
  final double minZoom;

  /// Maximum zoom.
  final double maxZoom;

  /// Basemap style; use [UioTileStyle.osmDark] in dark mode.
  final UioTileStyle tileStyle;

  /// Overlay layers.
  final List<Widget> children;

  /// Tap callback.
  final void Function(TapPosition, LatLng)? onTap;

  /// Long-press callback (e.g. "set destination here").
  final void Function(TapPosition, LatLng)? onLongPress;

  /// Camera change callback.
  final void Function(MapCamera camera, bool hasGesture)? onPositionChanged;

  /// The map is laid out and its controller can move the camera. Camera
  /// moves requested before this are lost, so screens wait for it.
  final VoidCallback? onMapReady;

  /// Keep the camera inside the Quito metropolitan area.
  final bool constrainToQuito;

  /// Allow gestures.
  final bool interactive;

  /// Draw the tile layer (disable in widget tests to avoid network).
  final bool showTiles;

  /// Two-finger rotation (home map; a compass button resets north).
  final bool allowRotation;

  /// Layers drawn right above the basemap, below [children] (e.g. live
  /// traffic tiles).
  final List<Widget> overlayLayers;

  /// Who else to credit (e.g. the traffic provider).
  final List<MapCredit> extraCredits;

  /// Where the credits go.
  final Alignment creditsCorner;

  /// How far they stay from the edges.
  final EdgeInsets creditsMargin;

  @override
  Widget build(BuildContext context) {
    return CreditedMap(
      corner: creditsCorner,
      margin: creditsMargin,
      credits: [...tileStyle.credits, ...extraCredits],
      map: FlutterMap(
        mapController: mapController,
        options: MapOptions(
          initialCenter: initialCenter,
          initialZoom: initialZoom,
          minZoom: minZoom,
          maxZoom: maxZoom,
          onTap: onTap,
          onLongPress: onLongPress,
          onPositionChanged: onPositionChanged,
          onMapReady: onMapReady,
          cameraConstraint: constrainToQuito
              ? CameraConstraint.containCenter(
                  bounds: LatLngBounds(QuitoGeo.southWest, QuitoGeo.northEast),
                )
              : const CameraConstraint.unconstrained(),
          interactionOptions: InteractionOptions(
            flags: interactive
                ? (allowRotation
                      ? InteractiveFlag.all
                      : InteractiveFlag.all & ~InteractiveFlag.rotate)
                : InteractiveFlag.none,
          ),
        ),
        children: [
          if (showTiles) ...[
            TileLayer(
              urlTemplate: tileStyle.urlTemplate,
              userAgentPackageName: userAgentPackageName,
              maxNativeZoom: tileStyle.maxNativeZoom,
              tileBuilder: tileStyle.tileBuilder,
            ),
            for (final o in tileStyle.overlayTemplates)
              TileLayer(
                urlTemplate: o,
                userAgentPackageName: userAgentPackageName,
                maxNativeZoom: 19,
              ),
          ],
          ...overlayLayers,
          ...children,
        ],
      ),
    );
  }
}
