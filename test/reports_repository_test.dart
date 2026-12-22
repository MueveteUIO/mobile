import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:movilidad_uio/data/models/models.dart';
import 'package:movilidad_uio/data/repositories/reports_repository.dart';

import 'fixtures/fixtures.dart';

void main() {
  late DateTime now;
  late InMemoryReportsRepository repo;

  setUp(() {
    now = DateTime(2026, 11, 16, 12);
    repo = InMemoryReportsRepository(clock: () => now, seed: 1);
  });
  tearDown(() => repo.dispose());

  UserReport report(String id, LatLng p, {Duration age = Duration.zero}) =>
      UserReport(
        id: id,
        type: ReportType.lleno,
        position: p,
        createdAt: now.subtract(age),
      );

  test('watchNearby filters by radius and emits on submit / vote', () async {
    final emissions = <List<UserReport>>[];
    final sub = repo.watchNearby(epn, 1000).listen(emissions.add);
    await pumpEventQueue();
    expect(emissions.single, isEmpty);

    await repo.submit(report('near', epn));
    await repo.submit(report('far', ccElRecreo));
    await pumpEventQueue();
    expect(emissions.last.map((r) => r.id), ['near']);

    await repo.vote('near', 1);
    await pumpEventQueue();
    expect(emissions.last.single.votes, 1);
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

  test('seedDemo produces plausible reports near the center', () {
    repo.network = miniNetwork();
    repo.seedDemo(center: epn, count: 5);
    final all = repo.all;
    expect(all, hasLength(5));
    for (final r in all) {
      expect(r.ageAt(now), lessThan(const Duration(minutes: 30)));
      expect(r.stopId, isNotNull);
    }
  });
}
