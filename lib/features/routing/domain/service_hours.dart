import '../../../data/models/transit_line.dart';

/// Network-wide service status at a given moment, used to explain an empty
/// route search honestly ("ya no hay buses") instead of blaming the places.
class ServiceStatus {
  const ServiceStatus({required this.operatingShare, this.resumesAt});

  /// Share of lines (0..1) running at the requested time.
  final double operatingShare;

  /// When most of the network runs again; `null` if it is running now.
  final DateTime? resumesAt;

  /// Whether the network is essentially closed (night).
  bool get isClosed => resumesAt != null;

  static double _share(List<TransitLine> lines, DateTime at) {
    if (lines.isEmpty) return 1;
    var n = 0;
    for (final l in lines) {
      if (l.isOperating(at)) n++;
    }
    return n / lines.length;
  }

  /// Computes the status at [at]. The network counts as closed when fewer
  /// than [closedBelow] of the lines operate; it resumes at the first
  /// 5-minute slot (within 24 h) where at least [openFrom] operate.
  static ServiceStatus at(
    List<TransitLine> lines,
    DateTime at, {
    double closedBelow = 0.25,
    double openFrom = 0.5,
  }) {
    final share = _share(lines, at);
    if (share >= closedBelow) return ServiceStatus(operatingShare: share);
    var t = DateTime(
      at.year,
      at.month,
      at.day,
      at.hour,
      at.minute - at.minute % 5,
    ).add(const Duration(minutes: 5));
    final limit = at.add(const Duration(hours: 24));
    while (t.isBefore(limit)) {
      if (_share(lines, t) >= openFrom) {
        return ServiceStatus(operatingShare: share, resumesAt: t);
      }
      t = t.add(const Duration(minutes: 5));
    }
    return ServiceStatus(operatingShare: share);
  }
}
