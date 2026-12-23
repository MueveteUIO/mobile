import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/routing/domain/fare_policy.dart';

import 'fixtures/fixtures.dart';

void main() {
  group('TransitNetwork.fromJson', () {
    final net = miniNetwork();

    test('parses meta, fares, stops and lines; skips invalid rows', () {
      expect(net.meta.version, 'test.1');
      expect(net.meta.sources.single.name, 'Fixture manual');
      expect(net.fares, hasLength(4)); // invalid fare skipped
      expect(net.stops, hasLength(23)); // 2 broken stops skipped
      expect(net.lines.map((l) => l.id), [
        'metro_l1',
        'trole_c1',
        'ecovia_e1',
        'bus_recreo_floresta',
      ]);
    });

    test('stop fields', () {
      final s = net.stopById['metro_el_recreo']!;
      expect(s.name, 'El Recreo');
      expect(s.position, const LatLng(-0.2522, -78.5225));
      expect(s.modes, [TransitMode.metro]);
      expect(s.parish, 'La Magdalena');
    });

    test('line fields, color and explicit shape', () {
      final l = net.lineById['metro_l1']!;
      expect(l.mode, TransitMode.metro);
      expect(l.colorValue, 0xFFE30613);
      expect(l.hasExplicitShape, isTrue);
      expect(l.shape, hasLength(11));
      expect(l.headway.peakMin, 4);
      expect(l.headway.offPeakMin, 8);
      expect(l.avgSpeedKmh, 35);
      expect(l.verified, isTrue);
      expect(net.lineById['bus_recreo_floresta']!.colorValue, 0xFFF9A825);
    });

    test('shape falls back to stop coordinates; unknown stop ids dropped', () {
      final trole = net.lineById['trole_c1']!;
      expect(trole.hasExplicitShape, isFalse);
      expect(trole.shape, [for (final s in net.stopsOf(trole)) s.position]);
      final eco = net.lineById['ecovia_e1']!;
      expect(eco.stopIds, isNot(contains('stop_que_no_existe')));
      expect(eco.stopIds, hasLength(4));
    });

    test('fareFor and linesAt', () {
      final at = monday(10);
      expect(net.fareFor(TransitMode.metro, at: at)!.full, 0.45);
      expect(net.fareFor(TransitMode.metro, at: at)!.reduced, 0.22);
      // Missing mode falls back to the bus fare.
      expect(
        net.fareFor(TransitMode.alimentador, at: at)!.mode,
        TransitMode.busUrbano,
      );
      expect(net.linesAt('trole_el_ejido').single.id, 'trole_c1');
    });

    test('at a stop, what runs now and passes most often goes first', () {
      Map<String, Object?> line(String id, num every, String end) => {
        'id': id,
        'name': id,
        'mode': 'bus_urbano',
        'stops': ['a', 'b'],
        'headwayMin': {'peak': every, 'offPeak': every},
        'schedule': {
          for (final d in ['weekday', 'saturday', 'sunday'])
            d: {'start': '05:00', 'end': end},
        },
      };
      final net = TransitNetwork.fromJson({
        'stops': [
          {'id': 'a', 'name': 'A', 'lat': -0.20, 'lng': -78.50},
          {'id': 'b', 'name': 'B', 'lat': -0.21, 'lng': -78.50},
        ],
        'lines': [
          line('early', 3, '19:00'),
          line('rare', 20, '22:00'),
          line('often', 6, '22:00'),
        ],
      });
      List<String> at(int hour) => [
        for (final l in net.linesToCatchAt('a', DateTime(2026, 12, 22, hour)))
          l.id,
      ];
      expect(at(12), ['early', 'often', 'rare']);
      expect(at(21), ['often', 'rare', 'early']);
      expect(net.linesAt('a').first.id, 'early'); // its own list is untouched
      expect(net.linesToCatchAt('nowhere', DateTime(2026)), isEmpty);
    });

    test('tolerates an almost empty document', () {
      final empty = TransitNetwork.fromJson(const {});
      expect(empty.stops, isEmpty);
      expect(empty.lines, isEmpty);
      expect(empty.meta.currency, 'USD');
      expect(() => TransitNetwork.parse('[]'), throwsFormatException);
    });

    test('line defaults when optional fields are missing', () {
      final l = TransitLine.fromJson(const {'id': 'x', 'mode': 'raro'});
      expect(l.mode, TransitMode.other);
      expect(l.code, 'x');
      expect(l.avgSpeedKmh, 18);
      expect(l.schedule.isOperating(monday(3)), isTrue);
      expect(l.oneWay, isFalse);
    });
  });

  group('Schedule & Headway', () {
    final net = miniNetwork();

    test('weekday window', () {
      final metro = net.lineById['metro_l1']!;
      expect(metro.isOperating(monday(5, 0)), isFalse);
      expect(metro.isOperating(monday(5, 30)), isTrue);
      expect(metro.isOperating(monday(23, 30)), isFalse);
    });

    test('explicit null day = no service; missing day = weekday', () {
      final bus = net.lineById['bus_recreo_floresta']!;
      expect(bus.isOperating(sunday(10)), isFalse);
      expect(bus.isOperating(monday(10)), isTrue);
      expect(bus.isOperating(monday(21)), isFalse);
      final eco = net.lineById['ecovia_e1']!;
      expect(eco.isOperating(sunday(10)), isTrue); // falls back to weekday
    });

    test('service crossing midnight', () {
      const s = Schedule(
        weekday: ServiceWindow(
          startMinute: 300,
          endMinute: 1470,
        ), // 05:00–00:30
      );
      expect(s.isOperating(DateTime(2026, 11, 17, 0, 15)), isTrue); // Tue 00:15
      expect(s.isOperating(DateTime(2026, 11, 17, 0, 45)), isFalse);
      expect(
        ServiceWindow.tryFromJson({'start': '05:00', 'end': '00:30'})!
            .endMinute,
        1470,
      );
    });

    test('peak detection', () {
      const h = Headway(peakMin: 4, offPeakMin: 8);
      expect(h.minutesAt(monday(7, 30)), 4);
      expect(h.minutesAt(monday(12)), 8);
      expect(h.minutesAt(monday(18)), 4);
      expect(h.minutesAt(sunday(7, 30)), 8);
      expect(Headway.fromJson(6).peakMin, 6);
      expect(Headway.fromJson(null).offPeakMin, 15);
    });
  });

  group('UserReport', () {
    test('json round trip and tolerant parsing', () {
      final r = UserReport(
        id: 'r1',
        type: ReportType.pasoBus,
        lineId: 'trole_c1',
        position: const LatLng(-0.22, -78.51),
        createdAt: DateTime.utc(2026, 11, 16, 12),
      );
      final back = UserReport.fromJson(r.toJson());
      expect(back.id, 'r1');
      expect(back.type, ReportType.pasoBus);
      expect(back.toJson()['type'], 'paso_bus');
      expect(back.lineId, 'trole_c1');
      expect(back.stopId, isNull);
      expect(back.position, r.position);
      expect(back.createdAt, r.createdAt);
      expect(ReportType.fromJson('desconocido'), ReportType.otro);
      expect(UserReport.tryFromJson(const {'id': 'x'}), isNull);
    });
  });

  group('FarePolicy.fromFares', () {
    final policy = FarePolicy.fromFares(miniNetwork().fares);

    test('groups trole/ecovía/alimentador; metro stays alone', () {
      final g = policy.groupOf(TransitMode.trolebus);
      expect(g, greaterThanOrEqualTo(0));
      expect(policy.groupOf(TransitMode.ecovia), g);
      expect(policy.groupOf(TransitMode.alimentador), g);
      expect(policy.groupOf(TransitMode.metro), -1);
    });

    test('integrated transfer pays only the difference', () {
      const fare = Fare(mode: TransitMode.ecovia, full: 0.35, reduced: 0.17);
      final first = policy.board(
        mode: TransitMode.trolebus,
        fare: fare,
        reducedFare: false,
      );
      expect(first.cost, 0.35);
      final second = policy.board(
        mode: TransitMode.ecovia,
        fare: fare,
        reducedFare: false,
        currentGroup: first.group,
        paidInGroup: first.paidInGroup,
      );
      expect(second.cost, 0);
    });

    test('negated notes do not create integration', () {
      const f = Fare(
        mode: TransitMode.metro,
        full: 0.45,
        notes: 'No existe integración con el Trolebús',
      );
      expect(FarePolicy.modesIntegratedByNotes(f), isEmpty);
    });
  });
}
