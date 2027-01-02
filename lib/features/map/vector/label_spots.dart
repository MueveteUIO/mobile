import 'dart:math' as math;
import 'dart:ui';

import 'package:latlong2/latlong.dart';

/// Where the words of a route go when it is seen whole.
///
/// The map engine drops the names that fall on each other, but it knows
/// neither the route under them nor where the screen ends: it wrote "Sube en"
/// over the line to take, or half of it out of sight. Here each one tries the
/// sides of its point and keeps the one that covers the least.

/// The side of its point where a label goes, with the anchor the style of the
/// map has for it.
enum LabelSide {
  over('center', Offset.zero),
  right('left', Offset(1, 0)),
  left('right', Offset(-1, 0)),
  below('top', Offset(0, 1)),
  above('bottom', Offset(0, -1)),
  belowRight('top-left', Offset(0.7, 0.7)),
  aboveRight('bottom-left', Offset(0.7, -0.7)),
  belowLeft('top-right', Offset(-0.7, 0.7)),
  aboveLeft('bottom-right', Offset(-0.7, -0.7));

  const LabelSide(this.anchor, this.way);

  final String anchor;

  /// Which way it leaves its point; as long as the gap between both.
  final Offset way;

  Rect box(Offset at, Size size, double gap) => Rect.fromCenter(
    center:
        at +
        way * gap +
        Offset(way.dx.sign * size.width / 2, way.dy.sign * size.height / 2),
    width: size.width,
    height: size.height,
  );
}

/// Something to write on the map.
class MapLabel {
  const MapLabel(
    this.spots,
    this.size, {
    this.short,
    this.gap = 0,
    this.farther,
    this.own,
    this.most = 130,
    this.worth = 1000,
  });

  /// The points it may be about, the best one first.
  final List<Offset> spots;
  final Size size;

  /// What it takes said in short, for when it does not fit whole.
  final Size? short;

  /// How far from its point it goes, and how far it may go if there is
  /// something else that near.
  final double gap;
  final double? farther;

  /// The stroke it belongs to, on which it may lie. Without one, it goes next
  /// to its point.
  final int? own;

  /// How much it may cover before it is better left out.
  final double most;

  /// What is lost without it: of two that want the same place, the one worth
  /// more stays.
  final double worth;
}

typedef LabelSpot = ({int spot, LabelSide side, bool short, bool far});

/// What the route draws under the words, and how bad it is to cover it.
typedef LabelStroke = ({List<Offset> path, double weight});

/// One of the places where a label could go.
class _Place {
  const _Place(this.at, this.box, this.cost);

  final LabelSpot at;

  /// With the air it needs: the engine hides one of two that touch.
  final Rect box;
  final double cost;
}

/// The place of each of the [labels] inside [view]; null for those with no
/// good one. Nothing goes over what is [taken], nor over another label, and
/// over the [marks] only if there is no better place.
List<LabelSpot?> placeLabels(
  List<MapLabel> labels, {
  required Rect view,
  List<LabelStroke> strokes = const [],
  List<Rect> marks = const [],
  List<Rect> taken = const [],
}) {
  const step = 4.0, air = 2.0, choices = 48;
  const cutShort = 40.0, setFar = 8.0, asOther = 25.0;
  final dots = [for (final s in strokes) sampled(s.path, step)];

  double cost(MapLabel l, int spot, LabelSide side, Rect box) {
    var c = spot * 2.0 + side.index * 1.5;
    // What is out of sight waits there for whoever moves the map.
    c += view.contains(l.spots[spot]) ? 600 * (1 - _shared(box, view)) : 40;
    for (final m in marks) {
      if (_shared(box, m) case final s when s > 0) c += 60 + 300 * s;
      // Nearer to another point, it reads as the name of that one.
      if (l.own == null &&
          m.center != l.spots[spot] &&
          _apart(m.center, box) < _apart(l.spots[spot], box) + air) {
        c += asOther;
      }
    }
    for (final (s, stroke) in strokes.indexed) {
      final under = dots[s].where(box.contains).length;
      if (under == 0) continue;
      if (s == l.own && side == LabelSide.over) {
        // On its own line, as long as the line still shows on both sides.
        final part = under / dots[s].length;
        if (part > 0.45) c += 120 * part;
      } else {
        c += under * step * stroke.weight;
      }
    }
    return c;
  }

  List<_Place> placesOf(MapLabel l) {
    final out = <_Place>[];
    for (final (spot, at) in l.spots.indexed) {
      for (final side in LabelSide.values) {
        if (side == LabelSide.over && l.own == null) continue;
        for (final (size, short) in [
          (l.size, false),
          if (l.short case final size?) (size, true),
        ]) {
          for (final (gap, far) in [
            (l.gap, false),
            if (l.farther case final gap?) (gap, true),
          ]) {
            final box = side.box(at, size, gap).inflate(air);
            if (taken.any((t) => t.inflate(air).overlaps(box))) continue;
            final c =
                cost(l, spot, side, box) +
                (short ? cutShort : 0) +
                (far ? setFar : 0);
            if (c > l.most) continue;
            out.add(
              _Place((spot: spot, side: side, short: short, far: far), box, c),
            );
          }
        }
      }
    }
    out.sort((a, b) => a.cost.compareTo(b.cost));
    return out.take(choices).toList();
  }

  return _fit([for (final l in labels) (places: placesOf(l), worth: l.worth)]);
}

typedef _Open = ({List<_Place> places, double worth});

/// A place for each one, none over another, that together cost the least; one
/// left out costs its worth. It goes first with whoever loses the most by
/// not getting its best place, and drops what can no longer beat the best
/// found. Past [most] tries, that one is good enough.
List<LabelSpot?> _fit(List<_Open> labels, {int most = 3000}) {
  final now = List<_Place?>.filled(labels.length, null);
  var best = List<_Place?>.of(now);
  var least = double.infinity;
  var tries = 0;

  void seek(Map<int, List<_Place>> open, double spent) {
    if (tries++ > most) return;
    int? next;
    var regret = -1.0, sum = spent;
    for (final MapEntry(key: i, value: places) in open.entries) {
      final worth = labels[i].worth;
      final first = places.firstOrNull?.cost ?? worth;
      final second = places.length > 1 ? places[1].cost : worth;
      sum += first;
      if (second - first > regret) {
        regret = second - first;
        next = i;
      }
    }
    if (sum > least - 0.01) return;
    if (next == null) {
      least = sum;
      best = List.of(now);
      return;
    }
    final rest = {...open}..remove(next);
    for (final p in open[next]!) {
      now[next] = p;
      seek({
        for (final MapEntry(key: i, value: places) in rest.entries)
          i: [
            for (final o in places)
              if (!o.box.overlaps(p.box)) o,
          ],
      }, spent + p.cost);
    }
    now[next] = null;
    seek(rest, spent + labels[next].worth);
  }

  seek({for (final (i, l) in labels.indexed) i: l.places}, 0);
  return [for (final p in best) p?.at];
}

/// How much of the smaller of both the other covers, from 0 to 1.
double _shared(Rect a, Rect b) {
  final both = a.intersect(b);
  if (both.width <= 0 || both.height <= 0) return 0;
  return _area(both) / math.min(_area(a), _area(b));
}

double _area(Rect r) => r.width * r.height;

/// How far [p] is from [r]; zero inside it.
double _apart(Offset p, Rect r) => Offset(
  math.max(0, math.max(r.left - p.dx, p.dx - r.right)),
  math.max(0, math.max(r.top - p.dy, p.dy - r.bottom)),
).distance;

/// Points of [path] every [step], its start among them.
List<Offset> sampled(List<Offset> path, double step) {
  if (path.isEmpty) return const [];
  final out = [path.first];
  var left = step;
  for (var i = 0; i + 1 < path.length; i++) {
    final way = path[i + 1] - path[i];
    final length = way.distance;
    while (left <= length) {
      out.add(path[i] + way * (left / length));
      left += step;
    }
    left -= length;
  }
  return out;
}

/// The camera once it has framed [points] in [room], as the map does it.
class MapFrame {
  factory MapFrame(Rect room, List<LatLng> points) {
    final all = [for (final p in points) _world(p)];
    final from = all.reduce(
      (a, b) => Offset(math.min(a.dx, b.dx), math.min(a.dy, b.dy)),
    );
    final to = all.reduce(
      (a, b) => Offset(math.max(a.dx, b.dx), math.max(a.dy, b.dy)),
    );
    double fit(double have, double need) =>
        need > 0 ? have / need : double.infinity;
    double at(int zoom) => _tile * (1 << zoom);
    final scale = math
        .min(
          fit(room.width, to.dx - from.dx),
          fit(room.height, to.dy - from.dy),
        )
        .clamp(at(9), at(18));
    return MapFrame._(room.center, Offset.lerp(from, to, 0.5)!, scale);
  }

  const MapFrame._(this._middle, this._center, this._scale);

  final Offset _middle;
  final Offset _center;
  final double _scale;

  /// The width of the world at zoom 0.
  static const _tile = 512.0;

  double get zoom => math.log(_scale / _tile) / math.ln2;

  /// Where [p] falls on the screen.
  Offset call(LatLng p) => _middle + (_world(p) - _center) * _scale;

  static Offset _world(LatLng p) {
    final lat = p.latitudeInRad;
    return Offset(
      (p.longitude + 180) / 360,
      (1 - math.log(math.tan(lat) + 1 / math.cos(lat)) / math.pi) / 2,
    );
  }
}
