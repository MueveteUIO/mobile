import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../../../data/models/models.dart';
import 'walk_steps.dart';
import 'walking.dart';

/// Criterion used to sort the itineraries returned by a `RoutePlanner`.
enum RouteCriterion {
  /// Fewest vehicles / transfers ("menos transbordos").
  fewestTransfers('Menos transbordos'),

  /// Lowest total fare ("más barato").
  cheapest('Más barato'),

  /// Shortest total travel time ("más rápido").
  fastest('Más rápido');

  const RouteCriterion(this.label);

  /// Spanish display label.
  final String label;
}

/// Kind of [Leg].
enum LegType {
  /// Walking (access, egress or transfer).
  walk,

  /// Riding a transit line.
  ride,
}

/// One segment of an [Itinerary].
class Leg {
  /// Creates a leg.
  const Leg({
    required this.type,
    required this.from,
    required this.to,
    required this.path,
    required this.duration,
    required this.startTime,
    this.line,
    this.intermediate = const [],
    this.wait = Duration.zero,
    this.distanceMeters = 0,
    this.cost = 0,
    this.alternatives = const [],
    this.towards,
    this.climbMeters = 0,
    this.steps = const [],
  });

  /// Walk or ride.
  final LegType type;

  /// Line ridden (only for [LegType.ride]).
  final TransitLine? line;

  /// Start point. For the first / last walk legs this is a synthetic stop
  /// with id `origin` / `destination`.
  final Stop from;

  /// End point.
  final Stop to;

  /// Stops passed without alighting (ride legs only), in travel order.
  final List<Stop> intermediate;

  /// Geometry to draw: the vehicle's path, or the streets walked.
  final List<LatLng> path;

  /// Total leg duration, **including** [wait] for ride legs.
  final Duration duration;

  /// Expected wait at the boarding stop (headway / 2); zero for walks.
  final Duration wait;

  /// When the leg starts (arrival at [from]).
  final DateTime startTime;

  /// Distance in meters, along the streets.
  final double distanceMeters;

  /// Fare paid when boarding this leg (after integration discounts).
  final double cost;

  /// Other lines of the same mode that also go from [from] to [to] (ride
  /// legs). In Quito several companies share a corridor (Alborada and
  /// Quiteño Libre both run Comité del Pueblo – La Marín), so riders take
  /// whichever comes first.
  final List<TransitLine> alternatives;

  /// Where the vehicle says it goes (ride legs): the direction to take.
  final String? towards;

  /// Metres climbed on foot (what goes down is not subtracted).
  final double climbMeters;

  /// Metres of flat street that tire as much as this walk.
  double get walkEffort => Walk.effortOf(distanceMeters, climbMeters);

  /// What to do on foot, corner by corner. Empty when the streets are not
  /// known, or there is nothing to tell.
  final List<WalkStep> steps;

  /// Whether the climb is worth a warning: a slope somebody notices, above
  /// what the terrain model gets wrong on flat ground.
  bool get isUphill => climbMeters >= 15 && climbMeters >= distanceMeters * .03;

  /// This leg with some of its details changed.
  Leg copyWith({
    Stop? from,
    List<LatLng>? path,
    Duration? duration,
    DateTime? startTime,
    double? distanceMeters,
    double? climbMeters,
    List<WalkStep>? steps,
  }) => Leg(
    type: type,
    line: line,
    from: from ?? this.from,
    to: to,
    intermediate: intermediate,
    path: path ?? this.path,
    duration: duration ?? this.duration,
    wait: wait,
    startTime: startTime ?? this.startTime,
    distanceMeters: distanceMeters ?? this.distanceMeters,
    cost: cost,
    alternatives: alternatives,
    towards: towards,
    climbMeters: climbMeters ?? this.climbMeters,
    steps: steps ?? this.steps,
  );

  /// Time spent moving (duration − wait).
  Duration get inMotion => duration - wait;

  /// When the leg ends.
  DateTime get endTime => startTime.add(duration);

  /// Number of stops travelled (ride legs).
  int get stopCount => type == LegType.ride ? intermediate.length + 1 : 0;

  /// Whether those stops are all there are, and the rider can count them. The
  /// stations of the Metro and the corridors are; of many other buses the map
  /// lacks half of them, and they stop where somebody asks.
  bool get countsStops =>
      type == LegType.ride &&
      ((line?.mode.isRapid ?? false) || distanceMeters < _usualGap * stopCount);

  /// Metres between stops above which some must be missing.
  static const _usualGap = 600.0;
}

/// A complete door-to-door trip option.
class Itinerary {
  /// Creates an itinerary.
  const Itinerary({
    required this.legs,
    required this.duration,
    required this.cost,
    required this.transfers,
    required this.walkMeters,
    required this.departAt,
  });

  /// Ordered legs.
  final List<Leg> legs;

  /// Door-to-door duration including walks and waits.
  final Duration duration;

  /// Total fare (USD).
  final double cost;

  /// Number of transfers between vehicles (rides − 1, min 0).
  final int transfers;

  /// Total walking distance in meters.
  final double walkMeters;

  /// Departure time from the origin.
  final DateTime departAt;

  /// Arrival time at the destination.
  DateTime get arriveAt => departAt.add(duration);

  /// Ride legs only.
  Iterable<Leg> get rides => legs.where((l) => l.type == LegType.ride);

  /// Number of vehicles boarded.
  int get rideCount => rides.length;

  /// True for a walking-only trip.
  bool get isWalkOnly => rideCount == 0;

  /// Whether it begins on a bus the rider is already on, and not at a stop.
  bool get startsAboard =>
      legs.firstOrNull?.type == LegType.ride && legs.first.from.id == 'origin';

  /// Lines used, in order.
  List<TransitLine> get lines => [for (final l in rides) l.line!];

  /// Modes used, in order.
  List<TransitMode> get modes => [for (final l in lines) l.mode];

  /// The first line it depends on that too few confirm; null when another bus
  /// that is surer does as well.
  TransitLine? get weakLine {
    for (final ride in rides) {
      if ([?ride.line, ...ride.alternatives].every((l) => l.isWeak)) {
        return ride.line;
      }
    }
    return null;
  }

  /// Whether it rides a line whose streets nobody has mapped. Few do, so it is
  /// worth saying.
  bool get guessesThePath => lines.any((l) => l.shapeInferred);

  /// This trip with the walk of leg [index] done another way. The rides keep
  /// their planned times: they say when the service begins.
  Itinerary withWalk(int index, Leg walk) => Itinerary(
    legs: [...legs]..[index] = walk,
    duration: duration + walk.duration - legs[index].duration,
    cost: cost,
    transfers: transfers,
    walkMeters: walkMeters + walk.distanceMeters - legs[index].distanceMeters,
    departAt: departAt,
  );

  /// The last moment to leave and still find every ride running; null when
  /// there is none to miss. On a corridor any of its lines will do.
  DateTime? get leaveBy {
    Duration? slack;
    for (final ride in rides) {
      Duration? longest;
      for (final line in [ride.line!, ...ride.alternatives]) {
        final left = line.schedule
            .closesAt(ride.startTime)
            ?.difference(ride.startTime);
        if (left != null && (longest == null || left > longest)) longest = left;
      }
      if (longest != null && (slack == null || longest < slack)) {
        slack = longest;
      }
    }
    return slack == null ? null : departAt.add(slack);
  }

  /// Total waiting time.
  Duration get totalWait => legs.fold(Duration.zero, (acc, l) => acc + l.wait);

  /// Concatenated geometry of all legs.
  List<LatLng> get fullPath => [for (final l in legs) ...l.path];

  /// At least as good as [o] in time, money and transfers, and better in one.
  bool dominates(Itinerary o) {
    final c = (cost * 100).round(), oc = (o.cost * 100).round();
    final d = duration.inSeconds, od = o.duration.inSeconds;
    return transfers <= o.transfers &&
        c <= oc &&
        d <= od &&
        (transfers < o.transfers || c < oc || d < od);
  }

  /// Whether nobody would trade this one for [o]: no dearer, no more buses, no
  /// real extra walk, and [o] arrives sooner by less than the estimates tell.
  bool outdoes(Itinerary o) {
    final c = (cost * 100).round(), oc = (o.cost * 100).round();
    final spare = math.max(180, duration.inSeconds * 0.03);
    return transfers <= o.transfers &&
        c <= oc &&
        (transfers < o.transfers || c < oc) &&
        walkMeters <= o.walkMeters + 300 &&
        duration.inSeconds <= o.duration.inSeconds + spare;
  }

  /// Metres up from which a walk is a hill.
  static const double hill = 30;

  /// Whether nobody would climb on foot as [o] asks: this one spares the hill
  /// for the same money, and takes longer by less than the hill is worth, a
  /// second for every metre of [walkEffort].
  bool sparesTheHill(Itinerary o) {
    final spared = o.walkEffort - walkEffort;
    return !o.isWalkOnly &&
        o.steepestWalk >= hill &&
        steepestWalk < o.steepestWalk &&
        spared >= 400 &&
        (cost * 100).round() <= (o.cost * 100).round() &&
        (duration - o.duration).inSeconds <= spared;
  }

  /// Whether some would rather take this one than walk as far as [o] asks: for
  /// the same money, each metre spared costs at most a second. Others like to
  /// walk, so it is shown beside [o] and not in its place.
  bool sparesTheWalk(Itinerary o) {
    final spared = o.walkEffort - walkEffort;
    return !o.isWalkOnly &&
        !isWalkOnly &&
        spared >= 500 &&
        (cost * 100).round() <= (o.cost * 100).round() &&
        (duration - o.duration).inSeconds <= spared;
  }

  Iterable<Leg> get _walks => legs.where((l) => l.type == LegType.walk);

  /// The longest one of its walks.
  Duration get longestWalk => _walks.fold(
    Duration.zero,
    (most, l) => l.duration > most ? l.duration : most,
  );

  /// The [Walk.effort] of all its walks.
  double get walkEffort => _walks.fold(0, (sum, l) => sum + l.walkEffort);

  /// Metres up in the walk that goes up the most.
  double get steepestWalk =>
      _walks.fold(0, (most, l) => math.max(most, l.climbMeters));

  /// Whether this walk makes the bus of [o] pointless: it takes no longer, and
  /// going to the stop and from it is most of the walk anyway.
  bool sparesTheBus(Itinerary o) =>
      isWalkOnly && duration <= o.duration && walkMeters - o.walkMeters < 500;

  /// Whether taking this one, with whichever bus of each corridor comes first,
  /// already includes [o]: ride by ride the same line or one that will do as
  /// well, and no slower nor dearer.
  bool covers(Itinerary o) {
    final mine = rides.toList(), other = o.rides.toList();
    if (mine.isEmpty || mine.length != other.length) return false;
    for (final (i, ride) in mine.indexed) {
      final line = other[i].line!.id;
      if (ride.line!.id != line &&
          !ride.alternatives.any((l) => l.id == line)) {
        return false;
      }
    }
    return duration <= o.duration &&
        (cost * 100).round() <= (o.cost * 100).round();
  }

  /// Whether both ride some line: if it is not running, both fail.
  bool sharesLineWith(Itinerary o) {
    final mine = {for (final l in lines) l.id};
    return o.lines.any((l) => mine.contains(l.id));
  }

  /// The line whose absence makes this option the good one: set when another
  /// of [options] beats it in everything, walking included, but rides something
  /// else.
  TransitLine? backupFor(List<Itinerary> options) {
    for (final o in options) {
      if (!identical(o, this) &&
          o.rides.isNotEmpty &&
          o.dominates(this) &&
          !sparesTheWalk(o)) {
        return o.lines.first;
      }
    }
    return null;
  }

  /// Key identifying the sequence of lines (used for deduplication).
  String get signature =>
      isWalkOnly ? 'walk' : [for (final l in lines) l.id].join('>');
}
