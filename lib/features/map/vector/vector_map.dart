import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' show Point;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';
import 'package:maplibre_gl/maplibre_gl.dart' as ml;

import '../../../core/geo/geo.dart';
import '../../../core/widgets/adaptive.dart';
import '../../../core/widgets/num_text.dart';
import '../../profile/application/settings_controller.dart';
import '../../routing/domain/contours.dart';
import '../widgets/map_credits.dart';
import 'map_files.dart';
import 'map_style.dart';

/// Shared pieces of the GPU vector map (MapLibre Native).
///
/// The map engine itself is a platform view, so it only exists on Android
/// and iOS; everything that decides *what* to draw lives here as plain
/// functions over the app's own types, so it is unit-tested on the host.

/// Whether screens use the vector map. Off on the web/desktop and under
/// `flutter test` (no platform views there), and when map tiles are off
/// (offline builds keep the raster map with its offline handling).
final vectorMapsProvider = Provider<bool>((ref) {
  if (!ref.watch(mapTilesEnabledProvider)) return false;
  if (kIsWeb) return false;
  if (Platform.environment.containsKey('FLUTTER_TEST')) return false;
  return Platform.isAndroid || Platform.isIOS;
});

/// The app's own basemap (see [mapStyle]), quiet so the transit layers lead.
abstract final class VectorStyle {
  static final _made = <(bool, String?, double, bool), String>{};

  /// The style for the theme and the text size of [context]. [streetsFirst]
  /// is for the maps of a route (see [mapStyle]).
  static String of(BuildContext context, {bool streetsFirst = false}) => make(
    dark: Theme.of(context).brightness == Brightness.dark,
    letters: lettersOf(context),
    streetsFirst: streetsFirst,
  );

  /// The same text for the same map: the engine loads it again if it changes.
  static String make({
    required bool dark,
    double letters = 1,
    bool streetsFirst = false,
  }) {
    final files = MapFiles.folder;
    return _made[(dark, files, letters, streetsFirst)] ??= mapStyle(
      dark: dark,
      files: files,
      letters: letters,
      streetsFirst: streetsFirst,
    );
  }

  /// How much to enlarge the names on the map for this person. Up to half as
  /// much again: past that, a few names would push all the others out.
  static double lettersOf(BuildContext context) =>
      textGrowth(context, 14).clamp(1.0, 1.5);

  /// Brand blue of the rider dot (matches the raster map's).
  static const rider = '#1A3E96';
}

/// How Android draws every map. The other surface is quicker by itself, but
/// Flutter can only show it through a second, virtual screen: on a Snapdragon
/// 778G (Android 14) moving the map took a third more processor.
const androidMapView = ml.AndroidMapView(
  surface: ml.AndroidMapSurface.textureView,
);

/// The app draws on layers of its own. The plugin adds four for annotations to
/// every map unless told not to, which on Android costs opening time and frames.
const noAnnotations = <ml.AnnotationType>[];

/// Moves the engine's own credits button off the map. It cannot be turned off,
/// and [CreditedMap] has the credits.
const noCreditsButton = Point<num>(-100, -100);

/// The middle of the map stays over the city: past it there are no streets,
/// lines or places to show, and no way back in sight.
final cityBounds = ml.CameraTargetBounds(
  ml.LatLngBounds(
    southwest: toMl(QuitoGeo.southWest),
    northeast: toMl(QuitoGeo.northEast),
  ),
);

/// Rests the map of a widget while another screen covers it: its last frame
/// stays, and the phone does no work for a map nobody sees.
mixin RestingMap<T extends StatefulWidget> on State<T> {
  ml.MapLibreMapController? _resting;
  bool _seen = true;

  /// Call it from `onMapCreated`.
  void restWhenCovered(ml.MapLibreMapController map) {
    _resting = map;
    // A 120 Hz screen would draw the city twice as often to look the same.
    _try(map.setMaximumFps(60));
    if (!_seen) _try(map.pauseMap());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Flutter stops the tickers of a covered route and of a hidden tab.
    final seen = TickerMode.valuesOf(context).enabled;
    if (seen == _seen) return;
    _seen = seen;
    final map = _resting;
    if (map != null) _try(seen ? map.resumeMap() : map.pauseMap());
  }

  void _try(Future<void> call) =>
      unawaited(call.catchError((Object e) => debugPrint('RestingMap: $e')));
}

/// `#RRGGBB` for an ARGB int (MapLibre ignores alpha in colors here).
String cssHex(int argb) =>
    '#${(argb & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

/// GeoJSON helpers. Coordinates are `[lng, lat]`.
abstract final class Geo {
  static List<double> coord(LatLng p) => [p.longitude, p.latitude];

  static Map<String, Object> collection(List<Map<String, Object>> f) => {
    'type': 'FeatureCollection',
    'features': f,
  };

  /// A point; [id] (when given) comes back in feature taps.
  static Map<String, Object> point(
    LatLng p, [
    Map<String, Object> props = const {},
    String? id,
  ]) => {
    'type': 'Feature',
    'id': ?id,
    'properties': props,
    'geometry': {'type': 'Point', 'coordinates': coord(p)},
  };

  static Map<String, Object>? line(
    List<LatLng> path, [
    Map<String, Object> props = const {},
    String? id,
  ]) => path.length < 2
      ? null
      : {
          'type': 'Feature',
          'id': ?id,
          'properties': props,
          'geometry': {
            'type': 'LineString',
            'coordinates': [for (final p in path) coord(p)],
          },
        };

  /// Areas as one feature, holes and all.
  static Map<String, Object> areas(
    List<Area> areas, [
    Map<String, Object> props = const {},
  ]) => {
    'type': 'Feature',
    'properties': props,
    'geometry': {
      'type': 'MultiPolygon',
      'coordinates': [
        for (final a in areas)
          [
            for (final ring in [a.edge, ...a.holes])
              [for (final p in ring) coord(p)],
          ],
      ],
    },
  };
}

/// [path] cut at [along] metres: what is behind the rider and what is
/// ahead. Both halves share the cut point, so the line has no gap.
({List<LatLng> done, List<LatLng> ahead}) splitAlong(
  List<LatLng> path,
  double along,
) {
  if (path.length < 2) return (done: const [], ahead: List.of(path));
  final cum = GeoUtils.cumulativeDistances(path);
  if (along <= 0) return (done: const [], ahead: List.of(path));
  if (along >= cum.last) return (done: List.of(path), ahead: const []);
  var i = 1;
  while (cum[i] < along) {
    i++;
  }
  final seg = cum[i] - cum[i - 1];
  final cut = GeoUtils.lerp(
    path[i - 1],
    path[i],
    seg <= 0 ? 1 : (along - cum[i - 1]) / seg,
  );
  return (done: [...path.sublist(0, i), cut], ahead: [cut, ...path.sublist(i)]);
}

/// Direction of travel (degrees from north) of [path] around [along]:
/// the bearing to a point [lookAhead] metres further on, so the camera
/// turns before the bus does and does not twitch on short segments.
double? bearingAlong(List<LatLng> path, double along, {double lookAhead = 60}) {
  if (path.length < 2) return null;
  final cum = GeoUtils.cumulativeDistances(path);
  if (cum.last <= 0) return null;
  LatLng at(double d) {
    final f = (d / cum.last).clamp(0.0, 1.0);
    return GeoUtils.polylinePrefix(path, f, cumulative: cum).last;
  }

  var from = along.clamp(0.0, cum.last);
  var to = from + lookAhead;
  if (to > cum.last) {
    to = cum.last;
    from = (to - lookAhead).clamp(0.0, cum.last);
  }
  final a = at(from), b = at(to);
  if (GeoUtils.haversine(a, b) < 1) return null;
  return GeoUtils.bearing(a, b);
}

/// Extruded OpenMapTiles buildings that rise as the map tilts, fading in
/// from zoom 15 so the whole-city view stays calm.
Future<void> addBuildings(
  ml.MapLibreMapController map, {
  required bool dark,
  String? belowLayerId,
}) => map.addFillExtrusionLayer(
  citySource,
  'buildings-3d',
  ml.FillExtrusionLayerProperties(
    fillExtrusionColor: cssHex(
      (dark ? MapPalette.night : MapPalette.day).building.toARGB32(),
    ),
    fillExtrusionHeight: [
      'coalesce',
      ['get', 'render_height'],
      6,
    ],
    fillExtrusionBase: [
      'coalesce',
      ['get', 'render_min_height'],
      0,
    ],
    fillExtrusionOpacity: [
      'interpolate',
      ['linear'],
      ['zoom'],
      15,
      0,
      16,
      0.85,
    ],
  ),
  sourceLayer: 'building',
  minzoom: 15,
  belowLayerId: belowLayerId,
);

/// The rider: a soft halo and a white-ringed dot over everything.
Future<void> addRider(ml.MapLibreMapController map, {LatLng? at}) async {
  await map.addGeoJsonSource(
    'me',
    Geo.collection([if (at != null) Geo.point(at)]),
  );
  await map.addCircleLayer(
    'me',
    'me-halo',
    const ml.CircleLayerProperties(
      circleRadius: 16,
      circleColor: VectorStyle.rider,
      circleOpacity: 0.18,
      circlePitchAlignment: 'map',
    ),
  );
  await map.addCircleLayer(
    'me',
    'me-dot',
    const ml.CircleLayerProperties(
      circleRadius: 8,
      circleColor: VectorStyle.rider,
      circleStrokeColor: '#FFFFFF',
      circleStrokeWidth: 3,
      circlePitchAlignment: 'map',
    ),
  );
}

Future<void> moveRider(ml.MapLibreMapController map, LatLng? at) =>
    map.setGeoJsonSource('me', Geo.collection([if (at != null) Geo.point(at)]));

/// Pixels per logical pixel of the images handed to MapLibre (passed as
/// `addImage(pixelRatio:)`), so markers stay sharp on any screen.
const imageScale = 3.0;

/// A map marker as PNG: [icon] in [color], optionally on a round [fill]
/// with a [ring], [size] logical pixels wide (times [imageScale]).
Future<Uint8List> markerPng({
  required IconData icon,
  required Color color,
  Color? fill,
  Color? ring,
  double size = 32,
  double iconSize = 18,
  bool shadow = false,
}) async {
  final px = size * imageScale;
  final rec = ui.PictureRecorder();
  final c = Canvas(rec)..scale(imageScale);
  final r = size / 2;
  if (fill != null) {
    if (shadow) {
      c.drawCircle(
        Offset(r, r + 1),
        r - 2,
        Paint()
          ..color = const Color(0x40000000)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
      );
    }
    c.drawCircle(Offset(r, r), r - 2, Paint()..color = fill);
    if (ring != null) {
      c.drawCircle(
        Offset(r, r),
        r - 3,
        Paint()
          ..color = ring
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
  }
  final tp = TextPainter(
    textDirection: TextDirection.ltr,
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        fontSize: iconSize,
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        color: color,
      ),
    ),
  )..layout();
  tp.paint(c, Offset(r - tp.width / 2, r - tp.height / 2));
  final img = await rec.endRecording().toImage(px.ceil(), px.ceil());
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  return bytes!.buffer.asUint8List();
}

/// The pin of a place: as big as it looks, so that no name around it yields to
/// air, and with its tip on the very edge, which is what it points with.
Future<Uint8List> pinPng(Color color) async {
  const icon = Icons.location_on;
  // Of the 24 parts of the icon, the pin fills from 2 to 22.
  const letter = 44.0, tip = letter * 22 / 24;
  final rec = ui.PictureRecorder();
  final c = Canvas(rec)..scale(imageScale);
  final tp = TextPainter(
    textDirection: TextDirection.ltr,
    text: TextSpan(
      text: String.fromCharCode(icon.codePoint),
      style: TextStyle(
        fontSize: letter,
        height: 1,
        fontFamily: icon.fontFamily,
        package: icon.fontPackage,
        color: color,
        shadows: const [Shadow(color: Color(0x66000000), blurRadius: 3)],
      ),
    ),
  )..layout();
  tp.paint(c, Offset((pinSize.width - tp.width) / 2, pinSize.height - tip));
  final img = await rec.endRecording().toImage(
    (pinSize.width * imageScale).ceil(),
    (pinSize.height * imageScale).ceil(),
  );
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  tp.dispose();
  return bytes!.buffer.asUint8List();
}

/// What [pinPng] takes on the map, all of it above its point.
const pinSize = Size(32, 40);

/// Draws the walks of [source] (its features with `walk`) as a trail of round
/// dots in [color], cased so that they read over any street. Dots and not a
/// `line-dasharray`, which MapLibre stretches into ovals between zoom levels.
Future<void> addWalkDots(
  ml.MapLibreMapController map,
  String source,
  String layerId, {
  required Color color,
  required Color casing,
  Object opacity = 1.0,
  String? belowLayerId,
}) async {
  const size = 9.0;
  final rec = ui.PictureRecorder();
  const center = Offset(size / 2, size / 2);
  Canvas(rec)
    ..scale(imageScale)
    ..drawCircle(center, size / 2, Paint()..color = casing)
    ..drawCircle(center, size / 2 - 1.5, Paint()..color = color);
  final px = (size * imageScale).ceil();
  final img = await rec.endRecording().toImage(px, px);
  final png = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  await map.addImage(layerId, png!.buffer.asUint8List(), false, imageScale);
  await map.addSymbolLayer(
    source,
    layerId,
    ml.SymbolLayerProperties(
      symbolPlacement: 'line',
      symbolSpacing: size + 3,
      iconImage: layerId,
      iconOpacity: opacity,
      iconPitchAlignment: 'map',
      iconRotationAlignment: 'map',
      iconAllowOverlap: true,
      iconIgnorePlacement: true,
    ),
    filter: const ['get', 'walk'],
    belowLayerId: belowLayerId,
  );
}

/// Puts the images of the marks in the style, by name. All at once: drawn one
/// by one they hold back everything that comes after.
Future<void> addImages(
  ml.MapLibreMapController map,
  Map<String, Future<Uint8List>> images,
) => Future.wait([
  for (final MapEntry(:key, :value) in images.entries)
    value.then((png) => map.addImage(key, png, false, imageScale)),
]);

/// A clear image, [size] logical pixels wide: a mark that only takes its place.
Future<Uint8List> clearPng(double size) async {
  final rec = ui.PictureRecorder();
  Canvas(rec);
  final px = (size * imageScale).ceil();
  final img = await rec.endRecording().toImage(px, px);
  final png = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  return png!.buffer.asUint8List();
}

ml.LatLng toMl(LatLng p) => ml.LatLng(p.latitude, p.longitude);

/// Bounds of [pts] for `CameraUpdate.newLatLngBounds`.
ml.LatLngBounds? boundsOf(List<LatLng> pts) {
  if (pts.isEmpty) return null;
  var s = pts.first.latitude, n = s;
  var w = pts.first.longitude, e = w;
  for (final p in pts) {
    if (p.latitude < s) s = p.latitude;
    if (p.latitude > n) n = p.latitude;
    if (p.longitude < w) w = p.longitude;
    if (p.longitude > e) e = p.longitude;
  }
  return ml.LatLngBounds(
    southwest: ml.LatLng(s, w),
    northeast: ml.LatLng(n, e),
  );
}

TextPainter _tag(String text, TextStyle style) => TextPainter(
  textDirection: TextDirection.ltr,
  text: Numerals.span(text, style),
)..layout();

Size _around(TextPainter tag) => Size(tag.width + 12, tag.height + 4);

/// How much room the [tagPng] of [text] takes.
Size tagSize(String text, TextStyle style) {
  final tp = _tag(text, style);
  final size = _around(tp);
  tp.dispose();
  return size;
}

/// A few words on a small tag, as the image of a symbol.
Future<Uint8List> tagPng(
  String text, {
  required TextStyle style,
  required Color fill,
  Color? border,
}) async {
  final tp = _tag(text, style);
  final size = _around(tp);
  final rec = ui.PictureRecorder();
  final c = Canvas(rec)..scale(imageScale);
  final edge = RRect.fromRectAndRadius(
    Offset.zero & size,
    const Radius.circular(6),
  );
  c.drawRRect(edge, Paint()..color = fill);
  if (border != null) {
    c.drawRRect(
      edge.deflate(0.75),
      Paint()
        ..color = border
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }
  tp.paint(c, const Offset(6, 2));
  tp.dispose();
  final image = await rec.endRecording().toImage(
    (size.width * imageScale).ceil(),
    (size.height * imageScale).ceil(),
  );
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}
