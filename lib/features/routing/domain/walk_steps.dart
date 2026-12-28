import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import 'street_graph.dart';

/// A stretch of a walk along one piece of street.
class WalkPiece {
  /// Creates a stretch.
  const WalkPiece(
    this.path, {
    this.street,
    this.kind = StreetKind.street,
    this.rise = 0,
    this.footbridge = false,
    this.crossing = false,
    this.choice = false,
    this.landmark,
  });

  /// Its line, in the order it is walked.
  final List<LatLng> path;

  /// How the street is called; null when nobody wrote it down.
  final String? street;

  /// What it is.
  final StreetKind kind;

  /// Metres it goes up, or down when negative.
  final double rise;

  /// Whether it goes over an avenue, for people on foot.
  final bool footbridge;

  /// Whether it goes straight to the other side of an avenue.
  final bool crossing;

  /// Whether more than one street leaves the corner where it starts.
  final bool choice;

  /// What there is to go by at that corner: "la iglesia San Blas".
  final String? landmark;
}

/// The line of [pieces], one after the other.
List<LatLng> lineOf(Iterable<WalkPiece> pieces) {
  final out = <LatLng>[];
  for (final piece in pieces) {
    for (final p in piece.path) {
      if (out.isEmpty || out.last != p) out.add(p);
    }
  }
  // Somebody already there: still a line.
  if (out.length == 1) out.add(out.first);
  return out;
}

/// Up to here a bump is an error of the terrain model, not a climb. The same
/// ten metres Strava asks for where there is no barometer.
const double _bump = 10;

/// Metres climbed along [pieces], what goes down not subtracted. Going up
/// counts from [_bump] on, and so does going down in between: added up one by
/// one, the errors of every corner turn a flat walk into a hill.
double climbOf(Iterable<WalkPiece> pieces) {
  var climb = 0.0, at = 0.0;
  var low = 0.0, top = 0.0;
  var climbing = false;
  for (final piece in pieces) {
    at += piece.rise;
    if (climbing) {
      if (at > top) {
        climb += at - top;
        top = at;
      } else if (at < top - _bump) {
        climbing = false;
        low = at;
      }
    } else if (at < low) {
      low = at;
    } else if (at >= low + _bump) {
      climb += at - low;
      climbing = true;
      top = at;
    }
  }
  return climb;
}

/// Which way to go at the start of a [WalkStep].
enum WalkTurn {
  /// Nowhere yet: the walk starts here.
  start,

  /// On ahead.
  straight,

  /// To the left.
  left,

  /// To the right.
  right,
}

/// What a [WalkStep] goes along.
enum WalkWay {
  /// A street or a path.
  street,

  /// Steps.
  steps,

  /// A bridge for people on foot.
  footbridge,

  /// Straight to the other side of the street.
  crossing,
}

/// One thing to do on foot: turn, and go on for [meters].
class WalkStep {
  /// Creates a step.
  const WalkStep({
    required this.turn,
    required this.way,
    required this.along,
    required this.meters,
    required this.heading,
    this.street,
    this.goesOn = false,
    this.rise = 0,
    this.landmark,
  });

  /// Which way to go.
  final WalkTurn turn;

  /// Along what.
  final WalkWay way;

  /// The street, when it has a name.
  final String? street;

  /// Whether [street] is the one the rider was on: it bends here.
  final bool goesOn;

  /// Metres from the start of the walk to here, along its line.
  final double along;

  /// Metres until the next step.
  final double meters;

  /// Metres it goes up, or down when negative.
  final double rise;

  /// Where it goes, in degrees from the north.
  final double heading;

  /// What there is at the corner of a turn to know it by: "la iglesia San
  /// Blas".
  final String? landmark;
}

/// Less than this without a name joins two streets, it is not one of them.
const double _link = 40;

/// Less than this on a street is crossing it: an avenue has two sides.
const double _across = 20;

/// Steps are worth a word from here on, by length or by height.
const double _flight = 15, _flightRise = 2;

/// How far before and after a corner to look to tell which way it turns.
/// Closer, it is the curb; farther, the next corner.
const double _sight = 25;

/// Degrees off the way ahead that somebody calls turning.
const double _turning = 35;

/// Degrees that a street has to bend at a corner to say it.
const double _bending = 55;

/// A street that goes on under another name is news when it does for long.
const double _renamed = 150;

/// How far from the turn its landmark can be: the two sides of the street.
const double _beside = 15;

/// Something seen this long before the turn would make the rider turn there.
const double _tooSoon = 40;

/// What to do, corner by corner, to walk [pieces]. Empty when there is nothing
/// to tell: a straight line, or a walk along something without a name.
///
/// See `docs/CALCULO.md`.
List<WalkStep> walkSteps(List<WalkPiece> pieces) {
  final line = lineOf(pieces);
  if (pieces.isEmpty) return const [];
  final way = _Line(line);
  final out = _join(_bends(_absorb(_runs(pieces)), way), way, _marks(pieces));
  final only = out.length == 1 ? out.single : null;
  if (only != null && only.way == WalkWay.street && only.street == null) {
    return const [];
  }
  return out;
}

/// A stretch along the same thing.
class _Run {
  _Run(this.way, this.street, this.from, this.to, this.rise, this.corners)
    : own = from;

  final WalkWay way;
  final String? street;
  double from, to, rise;

  /// Where it begins on what it is called after: from here back it is a link
  /// to it.
  double own;

  /// Metres along the walk of the corners where another street leaves.
  final List<double> corners;

  double get meters => to - from;

  bool sameAs(_Run o) => way == o.way && _bare(street) == _bare(o.street);

  /// The map writes some streets in two ways: "Ladrón de Guevara" is also
  /// "Av. Ladrón de Guevara", and "Calle E15b", "Calle E15B".
  static String? _bare(String? street) =>
      street?.toLowerCase().replaceFirst(RegExp(r'^av\. '), '');

  /// Whether it is too little to say.
  bool get isLink => switch (way) {
    WalkWay.street => meters < (street == null ? _link : _across),
    WalkWay.steps => meters < _flight && rise.abs() < _flightRise,
    WalkWay.footbridge || WalkWay.crossing => false,
  };
}

List<_Run> _runs(List<WalkPiece> pieces) {
  final out = <_Run>[];
  var along = 0.0;
  for (final p in pieces) {
    final from = along;
    along += GeoUtils.polylineLength(p.path);
    final way = p.crossing
        ? WalkWay.crossing
        : p.footbridge
        ? WalkWay.footbridge
        : p.kind == StreetKind.steps
        ? WalkWay.steps
        : WalkWay.street;
    final run = _Run(
      way,
      way == WalkWay.street ? p.street : null,
      from,
      along,
      p.rise,
      [if (p.choice) from],
    );
    _add(out, run);
  }
  return out;
}

/// Adds [run], or makes the last one longer when it goes on.
void _add(List<_Run> out, _Run run) {
  final last = out.lastOrNull;
  if (last == null || !last.sameAs(run)) {
    out.add(run);
    return;
  }
  last
    ..to = run.to
    ..rise += run.rise
    ..corners.addAll(run.corners);
}

/// Leaves out what is too short to say, the shortest first: it belongs to what
/// comes next, or to what it ends.
List<_Run> _absorb(List<_Run> runs) {
  var out = runs;
  while (out.length > 1) {
    var i = -1;
    for (var k = 0; k < out.length; k++) {
      if (out[k].isLink && (i < 0 || out[k].meters < out[i].meters)) i = k;
    }
    if (i < 0) break;
    final link = out.removeAt(i);
    if (i < out.length) {
      out[i]
        ..from = link.from
        ..rise += link.rise
        ..corners.insertAll(0, link.corners);
    } else {
      out[i - 1]
        ..to = link.to
        ..rise += link.rise
        ..corners.addAll(link.corners);
    }
    final joined = <_Run>[];
    for (final run in out) {
      _add(joined, run);
    }
    out = joined;
  }
  return out;
}

/// A run, and whether it is the one before going round a corner.
typedef _Part = ({_Run run, bool goesOn});

/// Metres along the walk where the street of [run] turns. One turn undone by
/// the next, a few metres on, is only going to its other sidewalk.
List<double> _corners(_Run run, _Line way) {
  final out = <double>[];
  double? before;
  for (final corner in run.corners) {
    final turn = way.turn(corner, corner);
    if (turn.abs() < _bending) continue;
    if (before != null && before * turn < 0 && corner - out.last < _link) {
      out.removeLast();
      before = null;
      continue;
    }
    out.add(corner);
    before = turn;
  }
  return out;
}

/// Splits the streets where they turn at a corner with somewhere else to go.
List<_Part> _bends(List<_Run> runs, _Line way) {
  final out = <_Part>[];
  for (final run in runs) {
    var rest = run;
    var goesOn = false;
    if (run.way == WalkWay.street) {
      for (final corner in _corners(run, way)) {
        if (corner - rest.own < _sight || run.to - corner < _sight) continue;
        final share = (corner - rest.from) / rest.meters;
        final before = _Run(
          run.way,
          run.street,
          rest.from,
          corner,
          rest.rise * share,
          const [],
        )..own = rest.own;
        out.add((run: before, goesOn: goesOn));
        rest = _Run(
          run.way,
          run.street,
          corner,
          run.to,
          rest.rise * (1 - share),
          const [],
        );
        goesOn = true;
      }
    }
    out.add((run: rest, goesOn: goesOn));
  }
  return out;
}

/// A landmark, metres along the walk.
typedef _Mark = ({double along, String words});

List<_Mark> _marks(List<WalkPiece> pieces) {
  final out = <_Mark>[];
  var along = 0.0;
  for (final p in pieces) {
    if (p.landmark case final words?) out.add((along: along, words: words));
    along += GeoUtils.polylineLength(p.path);
  }
  return out;
}

/// What to know the corner at [along] by. Nothing that is also passed on the
/// way there from [since], the turn before: a long park, or a second church.
String? _landmark(List<_Mark> marks, double along, {required double since}) {
  _Mark? best;
  for (final m in marks) {
    final off = (m.along - along).abs();
    if (off <= _beside && (best == null || off < (best.along - along).abs())) {
      best = m;
    }
  }
  final words = best?.words;
  final soon = marks.any(
    (m) =>
        m.words == words &&
        m.along > since - _beside &&
        m.along < along - _tooSoon,
  );
  return soon ? null : words;
}

/// Tells which way each part goes, and joins those that go on ahead.
List<WalkStep> _join(List<_Part> parts, _Line way, List<_Mark> marks) {
  final out = <WalkStep>[];
  for (final (:run, :goesOn) in parts) {
    final last = out.lastOrNull;
    final off = last == null ? 0.0 : way.turn(run.from, run.own);
    final turn = last == null
        ? WalkTurn.start
        : off.abs() < _turning
        ? WalkTurn.straight
        : off < 0
        ? WalkTurn.left
        : WalkTurn.right;
    final on =
        turn == WalkTurn.straight &&
        run.way == WalkWay.street &&
        last!.way == WalkWay.street;
    final named = run.street != null;
    // The same street ahead under another name, or under none.
    if (on && (!named || run.meters < _renamed)) {
      out.last = WalkStep(
        turn: last.turn,
        way: last.way,
        street: last.street ?? run.street,
        goesOn: last.goesOn,
        along: last.along,
        meters: last.meters + run.meters,
        heading: last.heading,
        rise: last.rise + run.rise,
        landmark: last.landmark,
      );
      continue;
    }
    out.add(
      WalkStep(
        turn: turn,
        way: run.way,
        street: run.street,
        goesOn: goesOn && named,
        along: run.from,
        meters: run.meters,
        heading: way.ahead(run.own),
        rise: run.rise,
        landmark: turn == WalkTurn.left || turn == WalkTurn.right
            ? _landmark(marks, run.from, since: last!.along)
            : null,
      ),
    );
  }
  return out;
}

/// The line of a walk, to look along it.
class _Line {
  _Line(this.points) : _at = GeoUtils.cumulativeDistances(points);

  final List<LatLng> points;
  final List<double> _at;

  LatLng _spot(double along) {
    if (along <= 0) return points.first;
    for (var i = 1; i < points.length; i++) {
      if (_at[i] < along) continue;
      final step = _at[i] - _at[i - 1];
      return GeoUtils.lerp(
        points[i - 1],
        points[i],
        step <= 0 ? 0 : (along - _at[i - 1]) / step,
      );
    }
    return points.last;
  }

  /// Where the line goes from [along] on, in degrees from the north.
  double ahead(double along) =>
      GeoUtils.bearing(_spot(along), _spot(math.min(along + _sight, _at.last)));

  /// Degrees to the right, or to the left when negative, between the way into
  /// [from] and the way out of [to].
  double turn(double from, double to) {
    final before = GeoUtils.bearing(_spot(from - _sight), _spot(from));
    return (ahead(to) - before + 540) % 360 - 180;
  }
}
