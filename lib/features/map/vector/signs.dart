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
      // How many times [k] halves evenly: how far back it still shows.
      if (k == 0 ? 0 : base - ((k & -k).bitLength - 1) case final from)
        (at(from < 14 ? between(home + k * every) : home + k * every), from),
  ];
}

/// Where along its trace each line has the sign that always shows, spread
/// out among those of its mode: the four trolebus lines share an avenue, and
/// their signs would fall on each other.
Map<String, double> signAnchors(Iterable<TransitLine> lines) {
  final byMode = <TransitMode, List<TransitLine>>{};
  for (final l in lines) {
    byMode.putIfAbsent(l.mode, () => []).add(l);
  }
  return {
    for (final group in byMode.values)
      for (final (i, l) in group.indexed) l.id: (i + 1) / (group.length + 1),
  };
}

/// What the sign says. The colour and the pictogram already tell it is a
/// feeder, so only where it goes: "Calderón".
String signLabel(TransitLine line) =>
    line.badgeLabel.replaceFirst(RegExp('^Alimentador '), '');

/// Name of the sign's image in the style. Two lines with the same sign share it.
String signImage(TransitLine line) =>
    'sign-${line.mode.styleKey}-${signLabel(line)}';

/// Lines that share a sign, once each.
Map<String, TransitLine> signsOf(Iterable<TransitLine> lines) => {
  for (final l in lines) signImage(l): l,
};

final _drawn = <(String, Brightness), Uint8List>{};

/// The sign of [line] as a style image. Drawn once per theme; one that was cut
/// short is drawn again.
Future<Uint8List> signPng(TransitLine line, Brightness brightness) async {
  final key = (signImage(line), brightness);
  return _drawn[key] ??= await _draw(
    TransitModeStyle.of(line.mode.styleKey, brightness: brightness),
    signLabel(line),
    brightness == Brightness.dark
        ? AppColorsDark.mapCasing
        : AppColorsLight.mapCasing,
  );
}

/// A [ModeBadge] for the map: a little smaller, with an edge in the colour
/// of the map so that it stands apart from its own line.
Future<Uint8List> _draw(TransitModeStyle s, String label, Color edge) async {
  const height = 20.0, border = 1.5, iconSize = 13.0, maxText = 136.0;
  final icon = TextPainter(
    textDirection: TextDirection.ltr,
    text: TextSpan(
      text: String.fromCharCode(s.icon.codePoint),
      style: TextStyle(
        fontSize: iconSize,
        fontFamily: s.icon.fontFamily,
        package: s.icon.fontPackage,
        color: s.onColor,
      ),
    ),
  )..layout();
  final text = TextPainter(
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
        color: s.onColor,
      ),
    ),
  )..layout(maxWidth: maxText);
  const left = 4.0, gap = 3.0, right = 6.0;
  final size = Size(
    border * 2 + left + icon.width + gap + text.width + right,
    border * 2 + height,
  );
  final rec = ui.PictureRecorder();
  final c = Canvas(rec)..scale(imageScale);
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
      Paint()..color = s.color,
    );
  icon.paint(c, Offset(border + left, (size.height - icon.height) / 2));
  text.paint(
    c,
    Offset(border + left + icon.width + gap, (size.height - text.height) / 2),
  );
  icon.dispose();
  text.dispose();
  final image = await rec.endRecording().toImage(
    (size.width * imageScale).ceil(),
    (size.height * imageScale).ceil(),
  );
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}
