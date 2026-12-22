import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:movilidad_uio/data/providers.dart';
import 'package:movilidad_uio/features/profile/application/settings_controller.dart';
import 'package:movilidad_uio/features/routing/domain/routing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/fixtures.dart';

void main() {
  test('providers wire repository → graph → planner → itineraries', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        transitRepositoryProvider.overrideWithValue(
          StaticTransitRepository(miniNetwork()),
        ),
        simulateReportsProvider.overrideWithValue(false),
      ],
    );
    addTearDown(container.dispose);

    final network = await container.read(transitNetworkProvider.future);
    expect(network.lines, hasLength(4));

    final request = PlanRequest(
      origin: ccElRecreo,
      destination: epn,
      departAt: monday(10),
      criterion: RouteCriterion.cheapest,
    );
    final sub = container.listen(itinerariesProvider(request), (_, _) {});
    addTearDown(sub.close);
    final itineraries = await container.read(
      itinerariesProvider(request).future,
    );
    expect(itineraries, isNotEmpty);
    expect(itineraries.first.cost, lessThanOrEqualTo(itineraries.last.cost));

    final reports = container.read(reportsRepositoryProvider);
    expect(reports, isA<InMemoryReportsRepository>());
  });
}
