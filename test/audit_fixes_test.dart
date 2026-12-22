import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:movilidad_uio/data/providers.dart';
import 'package:movilidad_uio/features/planner/application/recurring_trips.dart';
import 'package:movilidad_uio/features/reports/application/reports_controller.dart';
import 'package:movilidad_uio/features/reports/presentation/report_widgets.dart';
import 'package:movilidad_uio/features/routing/domain/routing.dart';
import 'package:movilidad_uio/features/routing/presentation/itinerary_detail_screen.dart';
import 'package:movilidad_uio/features/routing/presentation/trip_mode_screen.dart';

import 'fixtures/fixtures.dart';

/// Regressions for the second QA pass.
void main() {
  group('dashSegments', () {
    test('zero / negative / empty patterns do not loop and draw solid', () {
      expect(dashSegments(const [0, 0], 100), [(0.0, 100.0)]);
      expect(dashSegments(const [8, -1], 100), [(0.0, 100.0)]);
      expect(dashSegments(const [], 100), [(0.0, 100.0)]);
      expect(dashSegments(null, 100), [(0.0, 100.0)]);
    });

    test('degenerate widths draw nothing', () {
      expect(dashSegments(const [8, 6], 0), isEmpty);
      expect(dashSegments(const [8, 6], double.infinity), isEmpty);
    });

    test('normal pattern alternates and is clipped to width', () {
      expect(dashSegments(const [8, 6], 20), [(0.0, 8.0), (14.0, 20.0)]);
    });
  });

  group('departureLabel', () {
    final now = DateTime(2026, 11, 17, 20); // Tuesday 20:00
    test('today / tomorrow / later weekday / past', () {
      expect(
        departureLabel(DateTime(2026, 11, 17, 21, 5), now),
        'Sal a las 21:05',
      );
      expect(
        departureLabel(DateTime(2026, 11, 18, 7, 10), now),
        'Sal mañana a las 07:10',
      );
      expect(
        departureLabel(DateTime(2026, 11, 20, 7, 10), now),
        'Sal el viernes a las 07:10',
      );
      expect(departureLabel(DateTime(2026, 11, 17, 19), now), 'Sal ya');
    });
  });

  group('reportVotesLabel', () {
    test('no negative "confirmaciones"', () {
      expect(reportVotesLabel(1), '1 confirmación');
      expect(reportVotesLabel(3), '3 confirmaciones');
      expect(reportVotesLabel(0), 'Sin votos');
      expect(reportVotesLabel(-1), 'Puntaje −1');
      expect(reportVotesLabel(-2), 'Puntaje −2 · quizá ya no aplica');
    });
  });

  test('tripRouteKey ignores times but not the route', () {
    final planner = RaptorRoutePlanner(NetworkGraph.build(miniNetwork()));
    List<Itinerary> plan(DateTime at) => planner.planSync(
      origin: ccElRecreo,
      destination: epn,
      departAt: at,
      criterion: RouteCriterion.fastest,
    );
    final a = plan(monday(10)).first;
    final b = plan(monday(10, 20))
        .firstWhere((i) => i.signature == a.signature);
    expect(tripRouteKey(a), tripRouteKey(b));
    final walk = plan(monday(10)).where((i) => i.signature != a.signature);
    if (walk.isNotEmpty) {
      expect(tripRouteKey(walk.first), isNot(tripRouteKey(a)));
    }
  });

  testWidgets('report cooldown re-enables itself after kReportCooldown', (
    tester,
  ) async {
    var now = DateTime(2026, 11, 16, 10);
    final c = ProviderContainer(
      overrides: [
        simulateReportsProvider.overrideWithValue(false),
        clockProvider.overrideWithValue(() => now),
      ],
    );
    var notified = 0;
    c.listen(
      reportsControllerProvider.select((s) => s.lastReported),
      (_, _) => notified++,
    );
    final ctrl = c.read(reportsControllerProvider.notifier);
    ctrl.submit(
      type: ReportType.lleno,
      position: const LatLng(-0.25, -78.52),
      lineId: 'metro_l1',
    );
    expect(ctrl.recentlyReported(ReportType.lleno, 'metro_l1'), isTrue);
    notified = 0;
    now = now.add(kReportCooldown + const Duration(seconds: 1));
    await tester.pump(kReportCooldown + const Duration(seconds: 1));
    expect(notified, 1, reason: 'watchers rebuild when the cooldown ends');
    expect(c.read(reportsControllerProvider).lastReported, isEmpty);
    expect(ctrl.recentlyReported(ReportType.lleno, 'metro_l1'), isFalse);
    c.dispose();
  });
}
