import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/mode_ui.dart';
import '../../../core/widgets/num_text.dart';
import '../../../data/models/models.dart';
import 'vector_map.dart';

/// The signs a line carries along its trace: the same badge that names it in
/// the lists, so that a stroke on the map is never just a colour.

/// Where a sign goes along [path], and from which zoom each one shows.
///
/// They sit every [every] metres, but only some of them show from afar: each
/// step back hides every other one. So on the screen they are always about as
/// far apart, and none of them moves while zooming. The one at [anchor] (0 the
/// start, 1 the end) always shows.
///
/// From afar the marks of the [stops] are close together and would push the
/// sign out, so there it goes halfway between two of them.
List<(LatLng at, int from)> signSpots(
  List<LatLng> path, {
  double anchor = 0.5,
  double every = 150,
  int base = 17,
  List<LatLng> stops = const [],
}) {
  if (path.length < 2) return const [];
  final along = GeoUtils.cumulativeDistances(path);
  final total = along.last;
  if (total <= 0) return const [];
  final home = total * anchor.clamp(0.0, 1.0);

  var i = 1;
  LatLng at(double d) {
    while (i > 1 && along[i - 1] > d) {
      i--;
    }
    while (i < path.length - 1 && along[i] < d) {
      i++;
    }
    final step = along[i] - along[i - 1];
    return GeoUtils.lerp(
      path[i - 1],
      path[i],
      step == 0 ? 0 : ((d - along[i - 1]) / step).clamp(0.0, 1.0),
    );
  }

  final marks = [
    for (final s in stops) ?GeoUtils.snapToPolyline(s, path)?.along,
  ]..sort();
  double between(double d) {
    final after = marks.indexWhere((m) => m > d);
    return after <= 0 ? d : (marks[after - 1] + marks[after]) / 2;
  }

  return [
    for (var k = -(home ~/ every); k <= (total - home) ~/ every; k++)
      // How many times [k] halves evenly: how far back it still shows. In a map
      // of the whole city twice as many try: most of them find no room there.
      if (k == 0 ? 0 : base - ((k & -k).bitLength - 1) case final from)
        (
          at(from < 14 ? between(home + k * every) : home + k * every),
          from > 0 && from < 13 ? from - 1 : from,
        ),
  ];
}

/// Name of the sign's image in the style. Two lines with the same sign share
/// it, and all of a mode the [short] one, which is only its pictogram.
String signImage(TransitLine line, {bool short = false}) => short
    ? 'sign-${line.mode.styleKey}'
    : '${signImage(line, short: true)}'
          '-${line.signLabel}';

/// Lines that share a sign, once each.
Map<String, TransitLine> signsOf(
  Iterable<TransitLine> lines, {
  bool short = false,
}) => {for (final l in lines) signImage(l, short: short): l};

final _drawn = <(String, Brightness), Uint8List>{};

/// The sign of [line] as a style image. Drawn once per theme; one that was cut
/// short is drawn again.
Future<Uint8List> signPng(
  TransitLine line,
  Brightness brightness, {
  bool short = false,
}) async {
  final key = (signImage(line, short: short), brightness);
  return _drawn[key] ??= await _draw(
    TransitModeStyle.of(line.mode.styleKey, brightness: brightness),
    short ? '' : line.signLabel,
    brightness == Brightness.dark
        ? AppColorsDark.mapCasing
        : AppColorsLight.mapCasing,
  );
}

/// How much room the sign of [line] takes.
Size signSize(TransitLine line, {bool short = false}) {
  final s = _Sign(
    TransitModeStyle.of(line.mode.styleKey),
    short ? '' : line.signLabel,
  );
  final size = s.size;
  s.dispose();
  return size;
}

/// A [ModeBadge] for the map: a little smaller, with an edge in the colour
/// of the map so that it stands apart from its own line. Without a label, only
/// the pictogram.
class _Sign {
  _Sign(this.style, String label)
    : icon = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: String.fromCharCode(style.icon.codePoint),
          style: TextStyle(
            fontSize: 13,
            fontFamily: style.icon.fontFamily,
            package: style.icon.fontPackage,
            color: style.onColor,
          ),
        ),
      )..layout(),
      text = TextPainter(
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
        text: Numerals.span(
          label,
          TextStyle(
            fontFamily: AppTypography.displayFamily,
            fontFamilyFallback: AppTypography.fallback,
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            letterSpacing: 0.2,
            height: 1.1,
            color: style.onColor,
          ),
        ),
      )..layout(maxWidth: 136);

  final TransitModeStyle style;
  final TextPainter icon, text;

  static const border = 1.5, _left = 4.0, _gap = 3.0, _right = 6.0;

  late final size = Size(
    text.width == 0
        ? border * 2 + _left * 2 + icon.width
        : border * 2 + _left + icon.width + _gap + text.width + _right,
    border * 2 + 20,
  );

  void paint(Canvas c, Color edge) {
    final plate = Offset.zero & size;
    c
      ..drawRRect(
        RRect.fromRectAndRadius(plate, const Radius.circular(7)),
        Paint()..color = edge,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(
          plate.deflate(border),
          const Radius.circular(5.5),
        ),
        Paint()..color = style.color,
      );
    icon.paint(c, Offset(border + _left, (size.height - icon.height) / 2));
    text.paint(
      c,
      Offset(
        border + _left + icon.width + _gap,
        (size.height - text.height) / 2,
      ),
    );
  }

  void dispose() {
    icon.dispose();
    text.dispose();
  }
}

Future<Uint8List> _draw(TransitModeStyle s, String label, Color edge) async {
  final sign = _Sign(s, label);
  final size = sign.size;
  final rec = ui.PictureRecorder();
  sign.paint(Canvas(rec)..scale(imageScale), edge);
  sign.dispose();
  final image = await rec.endRecording().toImage(
    (size.width * imageScale).ceil(),
    (size.height * imageScale).ceil(),
  );
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}
