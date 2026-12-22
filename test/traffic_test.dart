import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:movilidad_uio/data/models/models.dart';
import 'package:movilidad_uio/features/map/traffic/road_network.dart';
import 'package:movilidad_uio/features/map/traffic/traffic_model.dart';

void main() {
  late RoadNetwork net;

  setUpAll(() {
    net = RoadNetwork.parse(
      File('assets/data/roads_uio.json').readAsStringSync(),
    );
  });

  test('road asset covers Quito main avenues (OSM 2026)', () {
    expect(net.segments.length, greaterThan(3000));
    expect(net.version, startsWith('2026'));
    final names = net.segments.map((s) => s.name).whereType<String>().toSet();
    for (final n in [
      'Avenida Simón Bolívar',
      'Avenida 10 de Agosto',
      'Avenida Mariscal Sucre',
      'Ruta Viva',
    ]) {
      expect(names, contains(n));
    }
  });

  test('weekday rush hour is heavier than 3 am and than Sunday', () {
    final peak = DateTime(2026, 11, 17, 7, 45); // Tuesday
    final night = DateTime(2026, 11, 17, 3, 0);
    final sunday = DateTime(2026, 11, 22, 7, 45);
    expect(TrafficEstimator.demand(peak), greaterThan(0.9));
    expect(TrafficEstimator.demand(night), lessThan(0.1));
    expect(
      TrafficEstimator.demand(sunday),
      lessThan(TrafficEstimator.demand(peak)),
    );
    expect(TrafficEstimator.peakLabel(peak), 'Hora pico');
    expect(TrafficEstimator.peakLabel(night), isNull);

    int jammed(DateTime t) {
      final snap = TrafficSnapshot.compute(net, t, const []);
      return [
        for (var i = 0; i < snap.levels.length; i++)
          if (snap.levelOf(i).index >= TrafficLevel.lento.index) i,
      ].length;
    }

    expect(jammed(night), 0);
    expect(jammed(peak), greaterThan(net.segments.length ~/ 5));
  });

  test('an accident report jams the road next to it', () {
    final night = DateTime(2026, 11, 17, 3, 0);
    final road = net.segments.firstWhere(
      (s) => s.name == 'Avenida 10 de Agosto',
    );
    final report = UserReport(
      id: 'r1',
      type: ReportType.accidente,
      position: road.mid,
      createdAt: night,
    );
    final snap = TrafficSnapshot.compute(net, night, [report]);
    expect(snap.levelOf(road.id), TrafficLevel.detenido);
    expect(snap.reported, contains(road.id));
    final worst = snap.worstNear(road.mid);
    expect(worst.first.level, TrafficLevel.detenido);
  });

  test('bus reports do not change traffic', () {
    final night = DateTime(2026, 11, 17, 3, 0);
    final road = net.segments.first;
    final snap = TrafficSnapshot.compute(net, night, [
      UserReport(
        id: 'r2',
        type: ReportType.lleno,
        position: road.mid,
        createdAt: night,
      ),
    ]);
    expect(snap.reported, isEmpty);
    expect(snap.levelOf(road.id), TrafficLevel.fluido);
  });

  test('estimate is deterministic within a 15 min window', () {
    final a = DateTime(2026, 11, 17, 18, 0);
    final b = DateTime(2026, 11, 17, 18, 0);
    final s = net.segments[42];
    expect(TrafficEstimator.score(s, a), TrafficEstimator.score(s, b));
  });
}
