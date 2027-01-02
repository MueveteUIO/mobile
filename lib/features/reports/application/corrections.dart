import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../data/api/muevete_api.dart';
import '../../../data/providers.dart';

/// What the rider knows better than the map: whether a bus stops at a place, or
/// a route that is missing.
@immutable
class Correction {
  /// The bus of [lineId] stops at [stopId], or it does not ([stops] false).
  /// Without a line, no bus stops there.
  const Correction.stop(
    String this.stopId, {
    required this.stops,
    this.lineId,
    this.sent = false,
  }) : sign = null;

  /// The route whose sign reads [sign] is missing.
  const Correction.missing(String this.sign, {this.sent = false})
    : stopId = null,
      lineId = null,
      stops = false;

  static Correction? fromJson(Object? json) => switch (json) {
    {'sign': final String sign, 'sent': final bool sent} => Correction.missing(
      sign,
      sent: sent,
    ),
    {'stop': final String stop, 'stops': final bool stops} => Correction.stop(
      stop,
      stops: stops,
      lineId: json['line'] as String?,
      sent: json['sent'] == true,
    ),
    _ => null,
  };

  final String? stopId;
  final String? lineId;
  final bool stops;
  final String? sign;

  /// Whether the server has it.
  final bool sent;

  /// As the API calls it.
  String get kind => sign != null
      ? 'falta_ruta'
      : stops
      ? 'para'
      : 'no_para';

  bool isAbout(Correction o) =>
      stopId == o.stopId && lineId == o.lineId && sign == o.sign;

  Correction get asSent => sign != null
      ? Correction.missing(sign!, sent: true)
      : Correction.stop(stopId!, stops: stops, lineId: lineId, sent: true);

  Map<String, Object?> toJson() => {
    if (sign != null) 'sign': sign,
    if (stopId != null) ...{'stop': stopId, 'line': lineId, 'stops': stops},
    'sent': sent,
  };
}

/// The corrections made on this phone. They count here at once, and go to the
/// server when there is one and there is signal.
class Corrections extends Notifier<List<Correction>> {
  static const _key = 'corrections';

  @override
  List<Correction> build() {
    final text = ref.watch(sharedPreferencesProvider).getString(_key);
    List<Correction> saved;
    try {
      saved = [
        for (final j in jsonDecode(text ?? '[]') as List)
          ?Correction.fromJson(j),
      ];
    } on Object {
      saved = const [];
    }
    if (saved.any((c) => !c.sent)) Future(_send);
    return saved;
  }

  /// Whether the rider said that the bus of [lineId] stops at [stopId]; null
  /// when they have not.
  bool? stopsAt(String stopId, String? lineId) => state
      .where(
        (c) => c.stopId == stopId && (c.lineId == lineId || c.lineId == null),
      )
      .lastOrNull
      ?.stops;

  /// Keeps [c] instead of what was said before about the same.
  Future<void> add(Correction c) async {
    if (state.any((o) => o.isAbout(c) && o.stops == c.stops)) return;
    _keep([...state.where((o) => !o.isAbout(c)), c]);
    await _send();
  }

  /// Takes back what was said of [stopId]. A vote that the server already has
  /// stays there until the rider answers again: one alone decides nothing.
  void forget(String stopId, String? lineId) => _keep([
    for (final c in state)
      if (c.stopId != stopId || (c.lineId != lineId && c.lineId != null)) c,
  ]);

  void _keep(List<Correction> all) {
    state = all;
    ref
        .read(sharedPreferencesProvider)
        .setString(_key, jsonEncode([for (final c in all) c.toJson()]));
  }

  Future<void> _send() async {
    final api = ref.read(mueveteApiProvider);
    if (api == null) return;
    for (final c in [...state.where((c) => !c.sent)]) {
      try {
        await api.correct(
          kind: c.kind,
          stopId: c.stopId,
          lineId: c.lineId,
          sign: c.sign,
        );
      } on ApiException catch (e) {
        // A stop that is no longer in the network: asking again will not help.
        if (e.status != 404 && e.status != 422) return;
      } on Object catch (e) {
        debugPrint('Correction kept for later: $e');
        return;
      }
      if (!ref.mounted) return;
      _keep([for (final o in state) identical(o, c) ? c.asSent : o]);
    }
  }
}

final correctionsProvider = NotifierProvider<Corrections, List<Correction>>(
  Corrections.new,
);

/// The (line, stop) pairs where the rider said that the bus does not stop; the
/// line is null when none does.
Set<(String?, String)> refusedStops(List<Correction> all) => {
  for (final c in all)
    if (c.stopId case final stop? when !c.stops) (c.lineId, stop),
};
