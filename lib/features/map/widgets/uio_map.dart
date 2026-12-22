import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/geo/quito_bounds.dart';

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
/// CARTO basemaps now require a key, and the OSM tile policy allows
/// moderate app use only; docs/RESEARCH.md lists production options
/// (self-hosted Protomaps/OpenFreeMap vector tiles).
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

  /// Attribution label required by the provider.
  String get attribution => switch (this) {
    osm || osmDark => 'OpenStreetMap contributors',
    satellite => 'Esri, Maxar, Earthstar Geographics',
    terrain => 'OpenTopoMap (CC-BY-SA), OpenStreetMap',
    transport => 'ÖPNVKarte (memomaps.de), OpenStreetMap',
  };

  /// Attribution link.
  Uri get attributionUrl => switch (this) {
    satellite => Uri.parse(
      'https://www.esri.com/en-us/legal/terms/full-master-agreement',
    ),
    terrain => Uri.parse('https://opentopomap.org/about'),
    transport => Uri.parse('https://memomaps.de/en/'),
    _ => UioMap.osmCopyright,
  };
}

/// Base map of Quito built on `flutter_map`, with OSM tiles, a proper
/// user-agent and a visible "© OpenStreetMap contributors" attribution.
///
/// Put overlay layers (e.g. [PolylineLayer], `TransitLineLayer`,
/// `StopMarkersLayer`, `AnimatedRoutePolyline`) in [children]; they are drawn
/// above the tiles and below the attribution.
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
    this.attributionBackground,
    this.showTiles = true,
    this.allowRotation = false,
    this.overlayLayers = const [],
    this.extraAttributions = const [],
  });

  /// Package name sent in the tile request User-Agent (OSM tile policy).
  static const String userAgentPackageName = 'ec.edu.epn.movilidad_uio';

  /// OSM copyright page.
  static final Uri osmCopyright = Uri.parse(
    'https://www.openstreetmap.org/copyright',
  );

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

  /// Background of the attribution popup.
  final Color? attributionBackground;

  /// Draw the tile layer (disable in widget tests to avoid network).
  final bool showTiles;

  /// Two-finger rotation (home map; a compass button resets north).
  final bool allowRotation;

  /// Layers drawn right above the basemap, below [children] (e.g. live
  /// traffic tiles).
  final List<Widget> overlayLayers;

  /// Extra attribution labels (e.g. the traffic provider).
  final List<String> extraAttributions;

  @override
  Widget build(BuildContext context) {
    return FlutterMap(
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
        RichAttributionWidget(
          popupBackgroundColor: attributionBackground,
          showFlutterMapAttribution: false,
          alignment: AttributionAlignment.bottomLeft,
          attributions: [
            TextSourceAttribution(
              tileStyle.attribution,
              onTap: () => launchUrl(
                tileStyle.attributionUrl,
                mode: LaunchMode.externalApplication,
              ),
            ),
            if (tileStyle != UioTileStyle.osm &&
                tileStyle != UioTileStyle.osmDark)
              TextSourceAttribution(
                'Datos de vías y líneas: OpenStreetMap',
                onTap: () => launchUrl(
                  osmCopyright,
                  mode: LaunchMode.externalApplication,
                ),
              ),
            for (final a in extraAttributions) TextSourceAttribution(a),
          ],
        ),
      ],
    );
  }
}
