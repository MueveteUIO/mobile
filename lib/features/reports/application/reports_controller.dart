import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/geo/geo.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../data/providers.dart';
import '../../planner/application/recurring_trips.dart';

/// Window during which the same report type on the same line is disabled
/// (DESIGN.md › S6 · Hoja Reportar, antispam).
const Duration kReportCooldown = Duration(minutes: 2);

/// Local, anonymous UI state for reports (nothing identifies the user).
@immutable
class ReportsUiState {
  const ReportsUiState({
    this.myVotes = const {},
    this.lastReported = const {},
    this.pending = const {},
  });

  /// Vote I cast per report id (+1 / −1).
  final Map<String, int> myVotes;

  /// When I last reported a "type|line" key.
  final Map<String, DateTime> lastReported;

  /// Reports waiting for the undo window to elapse.
  final Map<String, UserReport> pending;

  ReportsUiState copyWith({
    Map<String, int>? myVotes,
    Map<String, DateTime>? lastReported,
    Map<String, UserReport>? pending,
  }) => ReportsUiState(
    myVotes: myVotes ?? this.myVotes,
    lastReported: lastReported ?? this.lastReported,
    pending: pending ?? this.pending,
  );
}

String _key(ReportType t, String? lineId) => '${t.key}|${lineId ?? '-'}';

/// Submits reports with a 5 s undo window, votes, and rate-limits locally.
class ReportsController extends Notifier<ReportsUiState> {
  final Map<String, Timer> _timers = {};

  /// One timer per "type|line" key: when the cooldown ends the key is
  /// dropped from [ReportsUiState.lastReported], so watching widgets rebuild
  /// and re-enable the option (no per-frame polling).
  final Map<String, Timer> _cooldowns = {};
  int _counter = 0;

  @override
  ReportsUiState build() {
    ref.onDispose(() {
      for (final t in _timers.values) {
        t.cancel();
      }
      _timers.clear();
      for (final t in _cooldowns.values) {
        t.cancel();
      }
      _cooldowns.clear();
    });
    return const ReportsUiState();
  }

  DateTime _now() => ref.read(clockProvider)();

  /// Whether I reported [type] on [lineId] less than 2 min ago.
  bool recentlyReported(ReportType type, String? lineId) {
    final t = state.lastReported[_key(type, lineId)];
    return t != null && _now().difference(t) < kReportCooldown;
  }

  /// Queues an anonymous report; it is published after the undo window.
  /// Returns its id (for [undo]).
  String submit({
    required ReportType type,
    required LatLng position,
    String? lineId,
    String? stopId,
    int? waitedMin,
  }) {
    final now = _now();
    final id = 'u${now.microsecondsSinceEpoch}_${_counter++}';
    final report = UserReport(
      id: id,
      type: type,
      position: position,
      createdAt: now,
      lineId: lineId,
      stopId: stopId,
      waitedMin: waitedMin,
    );
    state = state.copyWith(
      pending: {...state.pending, id: report},
      lastReported: {...state.lastReported, _key(type, lineId): now},
    );
    _timers[id] = Timer(AppDurations.undoWindow, () => _commit(id));
    final key = _key(type, lineId);
    _cooldowns.remove(key)?.cancel();
    _cooldowns[key] = Timer(kReportCooldown, () => _endCooldown(key));
    return id;
  }

  void _endCooldown(String key) {
    _cooldowns.remove(key);
    if (!ref.mounted || !state.lastReported.containsKey(key)) return;
    state = state.copyWith(lastReported: {...state.lastReported}..remove(key));
  }

  Future<void> _commit(String id) async {
    _timers.remove(id);
    final report = state.pending[id];
    if (report == null) return;
    state = state.copyWith(pending: {...state.pending}..remove(id));
    await ref.read(reportsRepositoryProvider).submit(report);
  }

  /// Publishes a pending report right away (e.g. when leaving the screen).
  Future<void> flush() async {
    for (final id in [..._timers.keys]) {
      _timers.remove(id)?.cancel();
      await _commit(id);
    }
  }

  /// Cancels a pending report.
  void undo(String id) {
    _timers.remove(id)?.cancel();
    final r = state.pending[id];
    if (r == null) return;
    _cooldowns.remove(_key(r.type, r.lineId))?.cancel();
    state = state.copyWith(
      pending: {...state.pending}..remove(id),
      lastReported: {...state.lastReported}..remove(_key(r.type, r.lineId)),
    );
  }

  /// Votes +1 (still happening) or −1 (no longer applies). Tapping the same
  /// vote again retracts it.
  Future<void> vote(String reportId, int delta) async {
    final current = state.myVotes[reportId] ?? 0;
    final next = current == delta ? 0 : delta;
    final send = next - current;
    state = state.copyWith(myVotes: {...state.myVotes, reportId: next});
    if (send != 0) {
      await ref.read(reportsRepositoryProvider).vote(reportId, send);
    }
  }
}

final reportsControllerProvider =
    NotifierProvider<ReportsController, ReportsUiState>(ReportsController.new);

/// Where a report is being made: nearest stop and candidate lines.
@immutable
class ReportContext {
  const ReportContext({
    required this.position,
    this.stop,
    this.lines = const [],
  });

  final LatLng position;
  final Stop? stop;
  final List<TransitLine> lines;
}

/// Nearest stop within 500 m of [position] and the lines that serve it (or
/// lines of other stops within 500 m when the nearest one has none).
ReportContext resolveReportContext(
  TransitNetwork? network,
  SpatialIndex<Stop>? index,
  LatLng position,
) {
  if (network == null || index == null) {
    return ReportContext(position: position);
  }
  final hits = index.within(position, 500);
  if (hits.isEmpty) return ReportContext(position: position);
  final stop = hits.first.item;
  final lines = <TransitLine>[...network.linesAt(stop.id)];
  if (lines.isEmpty) {
    for (final h in hits.skip(1)) {
      for (final l in network.linesAt(h.item.id)) {
        if (!lines.contains(l)) lines.add(l);
      }
    }
  }
  return ReportContext(position: position, stop: stop, lines: lines);
}
