import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/data/repositories/api_reports_repository.dart';
import 'package:muevete_uio/data/repositories/transit_repository.dart';
import 'package:muevete_uio/data/repositories/updating_transit_repository.dart';
import 'package:muevete_uio/features/lines/presentation/lines_screen.dart';
import 'package:muevete_uio/features/live/application/live.dart';
import 'package:muevete_uio/features/live/domain/line_status.dart';
import 'package:muevete_uio/features/live/presentation/line_status_view.dart';
import 'package:muevete_uio/features/routing/domain/routing.dart';
import 'package:muevete_uio/features/routing/domain/service_times.dart';

import 'fixtures/fixtures.dart';

final base = Uri.parse('https://api.example.test');

MueveteApi apiThat(Future<http.Response> Function(http.Request) handler) =>
    MueveteApi(base, installId: 'phone', client: MockClient(handler));

http.Response ok(Object body) => http.Response.bytes(
  utf8.encode(jsonEncode(body)),
  200,
  headers: {'content-type': 'application/json'},
);

UserReport report(
  ReportType type, {
  String id = 'r',
  String? line = 'metro_l1',
  Duration ago = Duration.zero,
  int? waited,
  DateTime? now,
}) => UserReport(
  id: id,
  type: type,
  lineId: line,
  waitedMin: waited,
  position: ccElRecreo,
  createdAt: (now ?? DateTime.now()).subtract(ago),
);

void main() {
  final network = miniNetwork();
  final metro = network.lineById['metro_l1']!;
  // Tuesday morning: everything runs.
  final now = DateTime(2026, 12, 22, 10);

  group('client', () {
    test('asks for the status of several lines at once', () async {
      late Uri asked;
      final api = apiThat((r) async {
        asked = r.url;
        return ok([
          {
            'line_id': 'a',
            'status': 'posible_corte',
            'probability': 0.91,
            'last_seen': null,
            'witnesses': 3,
          },
          {
            'line_id': 'b',
            'status': 'algo_nuevo',
            'probability': null,
            'last_seen': '2026-12-22T14:55:00Z',
            'witnesses': 0,
          },
        ]);
      });
      final s = await api.lineStatus(['a', 'b']);
      expect(asked.queryParametersAll['id'], ['a', 'b']);
      expect(s.first.state, ServiceState.suspected);
      expect(s.first.witnesses, 3);
      // An app older than the server does not break: it does not know.
      expect(s.last.state, ServiceState.unknown);
      expect(s.last.lastSeen!.toUtc(), DateTime.utc(2026, 12, 22, 14, 55));
    });

    test('looking around does not send where the rider is', () async {
      late Uri asked;
      final api = apiThat((r) async {
        asked = r.url;
        return ok([]);
      });
      await api.reports(const LatLng(-0.212345, -78.491234), 2000);
      expect(asked.queryParameters['lat'], '-0.21');
      expect(asked.queryParameters['lng'], '-78.49');
    });

    test('a report of no bus carries the wait', () async {
      late http.Request sent;
      final api = apiThat((r) async {
        sent = r;
        return http.Response('{"id":"1"}', 201);
      });
      await api.submit(report(ReportType.noPasa, waited: 25));
      expect(jsonDecode(sent.body), containsPair('kind', 'no_pasa'));
      expect(jsonDecode(sent.body), containsPair('waited_min', 25));
      expect(sent.headers['X-Install-Id'], 'phone');
    });

    test('a ride carries neither place nor hour', () async {
      late http.Request sent;
      final api = apiThat((r) async {
        sent = r;
        return http.Response('', 204);
      });
      await api.ride(
        lineId: 'metro_l1',
        bucket: 'lab.pico-am',
        planned: const Duration(minutes: 10),
        observed: const Duration(minutes: 12),
      );
      expect((jsonDecode(sent.body) as Map).keys, {
        'line_id',
        'bucket',
        'planned_s',
        'observed_s',
      });
    });

    test('install ids are random UUIDs', () {
      final a = MueveteApi.newInstallId(), b = MueveteApi.newInstallId();
      expect(a, isNot(b));
      expect(
        a,
        matches(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab]')),
      );
    });
  });

  group('reports without signal', () {
    test('wait and go out when it comes back', () async {
      var online = false;
      final sent = <String>[];
      final repo = ApiReportsRepository(
        apiThat((r) async {
          if (!online) throw const SocketException('no signal');
          if (r.method == 'POST') {
            sent.add(r.body);
            return http.Response('{"id":"1"}', 201);
          }
          return ok([]);
        }),
      );
      await repo.submit(report(ReportType.lleno));
      expect(sent, isEmpty);
      // The rider still sees it.
      expect(await repo.watchNearby(ccElRecreo, 500).first, hasLength(1));
      online = true;
      expect(await repo.watchNearby(ccElRecreo, 500).first, isEmpty);
      expect(sent, hasLength(1));
      repo.dispose();
    });

    test('are not insisted on when the server says no', () async {
      var posts = 0;
      final repo = ApiReportsRepository(
        apiThat((r) async {
          if (r.method == 'POST') posts++;
          return r.method == 'POST'
              ? http.Response('{"detail":"Espera un poco."}', 429)
              : ok([]);
        }),
      );
      await repo.submit(report(ReportType.lleno));
      await repo.watchNearby(ccElRecreo, 500).first;
      expect(posts, 1);
      repo.dispose();
    });

    test('are dropped once they are old news', () async {
      var posts = 0;
      final repo = ApiReportsRepository(
        apiThat((r) async {
          if (r.method == 'POST') posts++;
          return ok([]);
        }),
      );
      await repo.submit(
        report(ReportType.lleno, ago: const Duration(minutes: 40)),
      );
      expect(posts, 0);
      repo.dispose();
    });
  });

  group('network updates', () {
    late Directory dir;
    String? etag;
    final fixture = jsonEncode({
      'stops': [for (final s in network.stops) s.toJson()],
      'lines': [for (final l in network.lines) l.toJson()],
    });
    String withVersion(String v) {
      final j = jsonDecode(fixture) as Map<String, Object?>;
      return jsonEncode({
        ...j,
        'meta': {'version': v},
      });
    }

    UpdatingTransitRepository repo(MueveteApi api) => UpdatingTransitRepository(
      bundled: StaticTransitRepository(
        TransitNetwork.parse(withVersion('2026.11.9')),
      ),
      api: api,
      folder: () async => dir,
      readEtag: () => etag,
      writeEtag: (v) async => etag = v,
    );

    setUp(() {
      dir = Directory.systemTemp.createTempSync('muevete');
      etag = null;
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('a newer one is used from the next start', () async {
      final api = apiThat(
        (r) async => r.headers['If-None-Match'] == 'W/"10"'
            ? http.Response('', 304)
            : http.Response.bytes(
                utf8.encode(withVersion('2026.11.10')),
                200,
                headers: {'etag': 'W/"10"'},
              ),
      );
      final first = repo(api);
      final shipped = await first.load();
      expect(shipped.meta.version, '2026.11.9');
      await first.update(shipped);
      expect(etag, 'W/"10"');
      expect((await repo(api).load()).meta.version, '2026.11.10');
      expect(await repo(api).update(shipped), isFalse);
    });

    test('a broken or empty answer changes nothing', () async {
      final empty = apiThat((r) async => ok({'lines': [], 'stops': []}));
      final r = repo(empty);
      expect(await r.update(network), isFalse);
      File('${dir.path}/network.json').writeAsStringSync('{"lines": [tru');
      expect((await repo(empty).load()).meta.version, '2026.11.9');
    });

    test('versions are numbers, not letters', () {
      int c(String a, String b) =>
          UpdatingTransitRepository.compareVersions(a, b);
      expect(c('2026.11.10', '2026.11.9'), 1);
      expect(c('2026.12.0', '2026.12'), 0);
      expect(c('2026.11.9', '2027.1.0'), -1);
    });
  });

  group('is it running?', () {
    test('a recent sighting says yes, an old one does not', () {
      LineStatus at(Duration ago) => statusFromReports(metro, [
        report(ReportType.pasoBus, ago: ago, now: now),
      ], now);
      expect(at(const Duration(minutes: 3)).state, ServiceState.running);
      expect(at(const Duration(hours: 2)).state, ServiceState.unknown);
      expect(at(const Duration(hours: 2)).lastSeen, isNotNull);
    });

    test('other lines do not count, and at night it is closed', () {
      expect(
        statusFromReports(metro, [
          report(ReportType.pasoBus, line: 'otra', now: now),
        ], now).lastSeen,
        isNull,
      );
      expect(
        statusFromReports(metro, const [], DateTime(2026, 12, 22, 3)).state,
        ServiceState.closed,
      );
    });

    test('it is said in plain words', () {
      String say(LineStatus s) {
        final t = lineStatusText(s, metro, now);
        return '${t.title}. ${t.detail}';
      }

      expect(
        say(
          LineStatus(
            'metro_l1',
            ServiceState.running,
            lastSeen: now.subtract(const Duration(minutes: 4)),
          ),
        ),
        'Está pasando. Visto hace 4 min',
      );
      expect(
        say(const LineStatus('x', ServiceState.suspected, witnesses: 3)),
        'Parece que no está pasando. 3 personas lo esperan y no llega',
      );
    });

    test('off hours it says when it runs again', () {
      const window = ServiceWindow(startMinute: 5 * 60, endMinute: 21 * 60);
      const line = TransitLine(
        id: 'x',
        code: 'x',
        name: 'x',
        mode: TransitMode.ecovia,
        stopIds: ['a', 'b'],
        shape: [LatLng(-0.2, -78.5), LatLng(-0.21, -78.5)],
        schedule: Schedule(weekday: window, saturday: window),
      );
      String say(DateTime at) {
        final t = offHoursText(line, at);
        return '${t.title}. ${t.detail}';
      }

      // Wednesday.
      expect(
        say(DateTime(2026, 12, 23, 4)),
        'Todavía no pasa. Empieza a las 05:00',
      );
      expect(
        say(DateTime(2026, 12, 23, 22)),
        'Ya no pasa a esta hora. Vuelve mañana a las 05:00',
      );
      expect(
        say(DateTime(2026, 12, 24, 22)),
        'Ya no pasa a esta hora. Vuelve el sábado a las 05:00',
      );
      expect(
        say(DateTime(2026, 12, 25, 11, 30)),
        'Hoy no pasa por el feriado. Vuelve mañana a las 05:00',
      );
      expect(
        say(DateTime(2026, 12, 27, 11, 30)),
        'Hoy no pasa. Vuelve mañana a las 05:00',
      );
    });

    test('the summary is the one of the day', () {
      const line = TransitLine(
        id: 'x',
        code: 'x',
        name: 'x',
        mode: TransitMode.ecovia,
        stopIds: ['a', 'b'],
        shape: [LatLng(-0.2, -78.5), LatLng(-0.21, -78.5)],
        verified: true,
        headway: Headway(peakMin: 3, offPeakMin: 5),
        schedule: Schedule(
          weekday: ServiceWindow(startMinute: 5 * 60, endMinute: 22 * 60),
          saturday: ServiceWindow(startMinute: 6 * 60, endMinute: 21 * 60),
        ),
      );
      expect(
        lineServiceSummary(line, DateTime(2026, 12, 23)),
        '05:00–22:00, cada 3–5 min',
      );
      expect(
        lineServiceSummary(line, DateTime(2026, 12, 26)),
        '06:00–21:00, cada 5 min',
      );
      expect(lineServiceSummary(line, DateTime(2026, 12, 25)), isNull);
    });

    test('the app asks only after an unusual wait', () {
      expect(suspiciousWait(const Duration(minutes: 2)), 8);
      expect(suspiciousWait(const Duration(minutes: 9)), 18);
    });
  });

  group('everybody\'s times', () {
    final slow = <String, LineTime>{
      'metro_l1/lab.manana': (
        lineId: 'metro_l1',
        bucket: 'lab.manana',
        rides: 40,
        rideFactor: 1.5,
        waitFactor: 2,
      ),
    };

    test('correct a line nobody here has ridden, at that time only', () {
      final t = LearnedTimes(community: slow);
      expect(t.rideFactor(metro, now), closeTo(1.45, 0.03));
      expect(
        t.waitSeconds(metro, now) / t.base.waitSeconds(metro, now),
        closeTo(1.91, 0.02),
      );
      expect(t.rideFactor(metro, DateTime(2026, 12, 22, 18)), 1);
    });

    test('give way to what this rider lives every day', () {
      final t = LearnedTimes(community: slow);
      for (var i = 0; i < 30; i++) {
        t.learnRide(
          metro,
          now,
          planned: const Duration(minutes: 10),
          observed: const Duration(minutes: 10),
        );
      }
      expect(t.rideFactor(metro, now), lessThan(1.06));
    });

    test('survive being saved', () {
      final json = CommunityTimesCache.write(slow.values);
      expect(CommunityTimesCache.read(json), slow);
      expect(CommunityTimesCache.read('{broken'), isEmpty);
      expect(CommunityTimesCache.read(null), isEmpty);
    });
  });

  test('a line known to be out is not proposed', () {
    final planner = RaptorRoutePlanner.fromNetwork(network);
    List<Itinerary> plan([Set<String> avoid = const {}]) => planner.planSync(
      origin: network.stopsOf(metro).first.position,
      destination: network.stopsOf(metro).last.position,
      departAt: now,
      avoid: avoid,
    );
    bool usesMetro(List<Itinerary> l) => l.any(
      (i) => i.legs.any(
        (g) =>
            g.line?.id == 'metro_l1' ||
            g.alternatives.any((a) => a.id == 'metro_l1'),
      ),
    );
    expect(usesMetro(plan()), isTrue);
    expect(usesMetro(plan({'metro_l1'})), isFalse);
  });
}
