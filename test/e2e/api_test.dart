// The app's client against a running API, to catch what mocks cannot:
//
//   flutter test test/e2e --dart-define=MUEVETE_API_URL=http://127.0.0.1:8000
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:movilidad_uio/data/api/muevete_api.dart';
import 'package:movilidad_uio/data/models/models.dart';
import 'package:movilidad_uio/features/routing/domain/service_times.dart';

void main() {
  const url = MueveteApi.configuredUrl;
  final skip = url.isEmpty ? 'needs MUEVETE_API_URL' : false;
  final now = DateTime.now();

  MueveteApi phone() =>
      MueveteApi(Uri.parse(url), installId: MueveteApi.newInstallId());

  test('the network is the one the app understands, and only once', () async {
    final api = phone();
    final first = await api.network(null);
    final net = TransitNetwork.parse(first!.json);
    expect(net.lines.length, greaterThan(80));
    expect(net.lineById['metro_l1']!.shape, isNotEmpty);
    expect(net.lines.where((l) => l.shapeInferred), isNotEmpty);
    expect(await api.network(first.etag), isNull);
  }, skip: skip);

  test(
    'two riders waiting in vain raise the doubt; a sighting ends it',
    () async {
      final net = TransitNetwork.parse((await phone().network(null))!.json);
      // Any line in service, so the test does not depend on the hour.
      final line = net.lines.where((l) => l.isOperating(now)).firstOrNull;
      if (line == null) return markTestSkipped('nothing runs at this hour');
      final stop = net.stopsOf(line).first;
      UserReport say(ReportType type, {int? waited}) => UserReport(
        id: 'x',
        type: type,
        lineId: line.id,
        stopId: stop.id,
        position: stop.position,
        createdAt: now,
        waitedMin: waited,
      );
      Future<ServiceState> state() async =>
          (await phone().lineStatus([line.id])).single.state;

      await phone().submit(say(ReportType.noPasa, waited: 180));
      expect(await state(), isNot(ServiceState.suspected));
      await phone().submit(say(ReportType.noPasa, waited: 180));
      expect(await state(), ServiceState.suspected);
      final near = await phone().reports(stop.position, 1000);
      expect(near.where((r) => r.lineId == line.id), hasLength(2));
      await phone().submit(say(ReportType.pasoBus));
      expect(await state(), ServiceState.running);
    },
    skip: skip,
  );

  test('rides, times and notices are accepted and served', () async {
    final api = phone();
    await api.ride(
      lineId: 'metro_l1',
      bucket: timeBucket(now),
      planned: const Duration(minutes: 20),
      observed: const Duration(minutes: 24),
      plannedWait: const Duration(minutes: 3),
      waited: const Duration(minutes: 5),
    );
    // One ride is one person: it is not published yet.
    expect(
      (await api.times()).where((t) => t.lineId == 'metro_l1' && t.rides < 5),
      isEmpty,
    );
    for (final a in await api.alerts()) {
      expect(a.source!.scheme, 'https');
    }
    await expectLater(
      api.submit(
        UserReport(
          id: 'x',
          type: ReportType.lleno,
          position: const LatLng(-2.17, -79.92), // Guayaquil
          createdAt: now,
        ),
      ),
      throwsA(isA<ApiException>().having((e) => e.status, 'status', 422)),
    );
  }, skip: skip);
}
