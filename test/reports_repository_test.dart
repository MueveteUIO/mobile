import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/data/repositories/reports_repository.dart';

import 'fixtures/fixtures.dart';

void main() {
  late DateTime now;
  late LocalReportsRepository repo;

  setUp(() {
    now = DateTime(2026, 11, 16, 12);
    repo = LocalReportsRepository(clock: () => now);
  });
  tearDown(() => repo.dispose());

  UserReport report(String id, LatLng p, {Duration age = Duration.zero}) =>
      UserReport(
        id: id,
        type: ReportType.lleno,
        position: p,
        createdAt: now.subtract(age),
      );

  test('watchNearby filters by radius and emits on submit', () async {
    final emissions = <List<UserReport>>[];
    final sub = repo.watchNearby(epn, 1000).listen(emissions.add);
    await pumpEventQueue();
    expect(emissions.single, isEmpty);

    await repo.submit(report('near', epn));
    await repo.submit(report('far', ccElRecreo));
    await pumpEventQueue();
    expect(emissions.last.map((r) => r.id), ['near']);
    await sub.cancel();
  });

  test('reports expire after 30 minutes', () async {
    await repo.submit(report('old', epn, age: const Duration(minutes: 29)));
    expect(repo.all, hasLength(1));
    now = now.add(const Duration(minutes: 2));
    expect(repo.all, isEmpty);
    final first = await repo.watchNearby(epn, 500).first;
    expect(first, isEmpty);
  });

  test('without the API nobody else is invented', () async {
    expect(await repo.watchNearby(epn, 50000).first, isEmpty);
  });
}
