import 'dart:convert';

import 'package:latlong2/latlong.dart';

import '../../../data/models/models.dart';
import '../../routing/domain/itinerary.dart';

/// What the rider says really happened, to compare with what the app saw.
enum QaMark {
  boarded('Me subí'),
  alighted('Me bajé'),
  note('Nota');

  const QaMark(this.label);
  final String label;
}

/// Who moved the trip to the next step.
enum StepBy { gps, rider, clock, demo }

/// One line of a recording.
sealed class QaEvent {
  const QaEvent(this.at);

  /// When the app got it, on the phone's clock.
  final DateTime at;

  Map<String, Object?> toJson();

  static QaEvent? tryParse(String line) {
    try {
      final j = jsonDecode(line) as Map<String, Object?>;
      final at = DateTime.fromMillisecondsSinceEpoch((j['at']! as num).toInt());
      double? n(String k) => (j[k] as num?)?.toDouble();
      return switch (j['e']) {
        'start' => QaStart(
          at,
          title: j['title']! as String,
          build: j['build'] as String? ?? '',
          trip: switch (j['trip']) {
            final Map<String, Object?> t => itineraryFromJson(t),
            _ => null,
          },
        ),
        'route' => QaRoute(
          at,
          itineraryFromJson(j['trip']! as Map<String, Object?>),
        ),
        'fix' => QaFix(
          at,
          position: LatLng(n('lat')!, n('lng')!),
          accuracy: n('acc'),
          speed: n('spd'),
          heading: n('hdg'),
          time: switch (j['t']) {
            final num t => DateTime.fromMillisecondsSinceEpoch(t.toInt()),
            _ => null,
          },
        ),
        'step' => QaStep(
          at,
          to: (j['to']! as num).toInt(),
          by: StepBy.values.byName(j['by']! as String),
        ),
        'mark' => QaMarked(
          at,
          mark: QaMark.values.byName(j['mark']! as String),
          text: j['text'] as String? ?? '',
        ),
        'screen' => QaScreen(at, on: j['on'] == true),
        _ => null,
      };
    } catch (_) {
      return null; // the line being written when the phone died
    }
  }
}

class QaStart extends QaEvent {
  const QaStart(super.at, {required this.title, this.build = '', this.trip});

  final String title;

  /// Version and commit, to know which code made this recording.
  final String build;

  /// Null when recording without a planned trip.
  final Itinerary? trip;

  @override
  Map<String, Object?> toJson() => {
    'e': 'start',
    'at': at.millisecondsSinceEpoch,
    'title': title,
    'build': build,
    if (trip case final t?) 'trip': itineraryToJson(t),
  };
}

/// The app planned the trip again from where the rider was.
class QaRoute extends QaEvent {
  const QaRoute(super.at, this.trip);

  final Itinerary trip;

  @override
  Map<String, Object?> toJson() => {
    'e': 'route',
    'at': at.millisecondsSinceEpoch,
    'trip': itineraryToJson(trip),
  };
}

/// A raw reading, before any filter.
class QaFix extends QaEvent {
  const QaFix(
    super.at, {
    required this.position,
    this.accuracy,
    this.speed,
    this.heading,
    this.time,
  });

  final LatLng position;
  final double? accuracy;
  final double? speed;
  final double? heading;

  /// When the receiver took it.
  final DateTime? time;

  @override
  Map<String, Object?> toJson() => {
    'e': 'fix',
    'at': at.millisecondsSinceEpoch,
    'lat': position.latitude,
    'lng': position.longitude,
    'acc': ?accuracy,
    'spd': ?speed,
    'hdg': ?heading,
    't': ?time?.millisecondsSinceEpoch,
  };
}

class QaStep extends QaEvent {
  const QaStep(super.at, {required this.to, required this.by});

  final int to;
  final StepBy by;

  @override
  Map<String, Object?> toJson() => {
    'e': 'step',
    'at': at.millisecondsSinceEpoch,
    'to': to,
    'by': by.name,
  };
}

class QaMarked extends QaEvent {
  const QaMarked(super.at, {required this.mark, this.text = ''});

  final QaMark mark;
  final String text;

  @override
  Map<String, Object?> toJson() => {
    'e': 'mark',
    'at': at.millisecondsSinceEpoch,
    'mark': mark.name,
    if (text.isNotEmpty) 'text': text,
  };
}

/// The app went to the background, or came back.
class QaScreen extends QaEvent {
  const QaScreen(super.at, {required this.on});

  final bool on;

  @override
  Map<String, Object?> toJson() => {
    'e': 'screen',
    'at': at.millisecondsSinceEpoch,
    'on': on,
  };
}

/// A trip as it happened: one JSON object per line, so what was written
/// before the battery died still counts.
class TripRecording {
  TripRecording(this.events);

  factory TripRecording.parse(String jsonl) => TripRecording([
    for (final line in const LineSplitter().convert(jsonl))
      ?QaEvent.tryParse(line),
  ]);

  final List<QaEvent> events;

  QaStart? get start => events.whereType<QaStart>().firstOrNull;
}

Map<String, Object?> _stop(Stop s) => {
  'id': s.id,
  'name': s.name,
  'lat': s.position.latitude,
  'lng': s.position.longitude,
};

// Not Stop.fromJson: it rewrites names for display, and these already are.
Stop _stopFrom(Object? j) {
  final m = j! as Map<String, Object?>;
  return Stop(
    id: m['id']! as String,
    name: m['name']! as String,
    position: LatLng(
      (m['lat']! as num).toDouble(),
      (m['lng']! as num).toDouble(),
    ),
  );
}

/// The whole plan travels in the recording: the network changes, and a
/// replay must compare against what the rider was told that day.
Map<String, Object?> itineraryToJson(Itinerary it) => {
  'departAt': it.departAt.millisecondsSinceEpoch,
  'duration': it.duration.inSeconds,
  'cost': it.cost,
  'transfers': it.transfers,
  'walk': it.walkMeters,
  'legs': [
    for (final l in it.legs)
      {
        'type': l.type.name,
        'line': ?l.line?.toJson(),
        'from': _stop(l.from),
        'to': _stop(l.to),
        'via': [for (final s in l.intermediate) _stop(s)],
        'path': [
          for (final p in l.path) [p.latitude, p.longitude],
        ],
        'duration': l.duration.inSeconds,
        'wait': l.wait.inSeconds,
        'startAt': l.startTime.millisecondsSinceEpoch,
        'meters': l.distanceMeters,
        'cost': l.cost,
      },
  ],
};

Itinerary itineraryFromJson(Map<String, Object?> j) {
  double d(Map<String, Object?> m, String k) => (m[k]! as num).toDouble();
  Duration s(Map<String, Object?> m, String k) =>
      Duration(seconds: (m[k]! as num).toInt());
  DateTime t(Map<String, Object?> m, String k) =>
      DateTime.fromMillisecondsSinceEpoch((m[k]! as num).toInt());
  return Itinerary(
    departAt: t(j, 'departAt'),
    duration: s(j, 'duration'),
    cost: d(j, 'cost'),
    transfers: (j['transfers']! as num).toInt(),
    walkMeters: d(j, 'walk'),
    legs: [
      for (final l in (j['legs']! as List).cast<Map<String, Object?>>())
        Leg(
          type: LegType.values.byName(l['type']! as String),
          line: switch (l['line']) {
            final Map<String, Object?> line => TransitLine.tryFromJson(line),
            _ => null,
          },
          from: _stopFrom(l['from']),
          to: _stopFrom(l['to']),
          intermediate: [for (final v in l['via']! as List) _stopFrom(v)],
          path: [
            for (final p in (l['path']! as List).cast<List<Object?>>())
              LatLng((p[0]! as num).toDouble(), (p[1]! as num).toDouble()),
          ],
          duration: s(l, 'duration'),
          wait: s(l, 'wait'),
          startTime: t(l, 'startAt'),
          distanceMeters: d(l, 'meters'),
          cost: d(l, 'cost'),
        ),
    ],
  );
}
