import '../../../data/api/muevete_api.dart';
import '../../../data/models/models.dart';

/// What the phone can say about a line from the reports it sees, without the
/// API: who saw it last. It never says that a line is stopped: without the
/// server two reports of the same person look like two witnesses.
LineStatus statusFromReports(
  TransitLine line,
  Iterable<UserReport> reports,
  DateTime at,
) {
  if (!line.isOperating(at)) return LineStatus(line.id, ServiceState.closed);
  DateTime? seen;
  for (final r in reports) {
    if (r.lineId == line.id &&
        (r.type == ReportType.pasoBus || r.type == ReportType.lleno) &&
        (seen == null || r.createdAt.isAfter(seen))) {
      seen = r.createdAt;
    }
  }
  final recent = Duration(seconds: (line.headway.minutesAt(at) * 120).round());
  return LineStatus(
    line.id,
    seen != null && at.difference(seen) < recent
        ? ServiceState.running
        : ServiceState.unknown,
    lastSeen: seen,
  );
}

/// Minutes a rider has to wait before the app asks whether the bus is coming:
/// twice the expected wait. With waits close to exponential, only one in seven
/// takes longer than that on a normal day.
int suspiciousWait(Duration expected) =>
    (expected.inSeconds / 30).ceil().clamp(8, 60);
