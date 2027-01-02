import 'json_utils.dart';

/// How sure it is that a line runs (docs/FUENTES.md in the database).
enum TrustLevel {
  /// The city or its operator says so.
  confirmed,

  /// Several that do not copy each other say so.
  backed,

  /// Too few say so, or somebody says otherwise.
  weak;

  static TrustLevel? _fromJson(String? key) => switch (key) {
    'confirmada' => confirmed,
    'respaldada' => backed,
    'debil' => weak,
    _ => null,
  };
}

/// Who publishes the hours of a line.
enum HoursSource {
  city,
  company,

  /// Nobody: they are a guess.
  estimated;

  static HoursSource _fromJson(String? key) => switch (key) {
    'municipio' => city,
    'operadora' => company,
    _ => estimated,
  };
}

/// Somebody who says a line runs, and when they said it.
typedef Witness = ({String kind, DateTime? month});

/// Who backs a line.
class LineTrust {
  const LineTrust({
    this.level = TrustLevel.backed,
    this.hours = HoursSource.estimated,
    this.by = const [],
    this.doubt,
  });

  /// Null on the files that do not tell it.
  static LineTrust? tryFromJson(Map<String, Object?>? json) {
    final level = TrustLevel._fromJson(jsonString(json?['level']));
    if (json == null || level == null) return null;
    return LineTrust(
      level: level,
      hours: HoursSource._fromJson(jsonString(json['hours'])),
      by: [
        for (final w in jsonList(json['by']))
          if (jsonMap(w) case final w?)
            if (jsonString(w['kind']) case final kind?)
              (kind: kind, month: _month(jsonString(w['date']))),
      ],
      doubt: jsonString(json['doubt']),
    );
  }

  static DateTime? _month(String? text) => text == null
      ? null
      : DateTime.tryParse(text.length == 7 ? '$text-01' : text);

  final TrustLevel level;
  final HoursSource hours;
  final List<Witness> by;

  /// What the rider should know before counting on it.
  final String? doubt;

  Map<String, Object?> toJson() => {
    'level': switch (level) {
      TrustLevel.confirmed => 'confirmada',
      TrustLevel.backed => 'respaldada',
      TrustLevel.weak => 'debil',
    },
    'hours': switch (hours) {
      HoursSource.city => 'municipio',
      HoursSource.company => 'operadora',
      HoursSource.estimated => 'estimado',
    },
    'by': [
      for (final w in by)
        {
          'kind': w.kind,
          if (w.month case final m?)
            'date': m.toIso8601String().substring(0, 7),
        },
    ],
    'doubt': ?doubt,
  };
}
