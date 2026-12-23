import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/routing/domain/service_hours.dart';

TransitLine _line(String id, String start, String end) => TransitLine(
  id: id,
  code: id,
  name: id,
  mode: TransitMode.busUrbano,
  stopIds: const ['a', 'b'],
  shape: const [LatLng(-0.2, -78.5), LatLng(-0.21, -78.5)],
  schedule: Schedule(
    weekday: ServiceWindow(
      startMinute: ServiceWindow.parseClock(start)!,
      endMinute: ServiceWindow.parseClock(end)!,
    ),
  ),
);

void main() {
  final lines = [
    _line('a', '05:30', '22:00'),
    _line('b', '05:30', '21:30'),
    _line('c', '06:00', '22:30'),
    _line('d', '05:00', '23:00'),
  ];
  // Wednesday.
  DateTime at(int h, int m) => DateTime(2026, 11, 18, h, m);

  test('daytime: network open, nothing to explain', () {
    final s = ServiceStatus.at(lines, at(9, 0));
    expect(s.isClosed, isFalse);
    expect(s.operatingShare, 1);
  });

  test('23:08: closed, resumes when most lines start (05:30)', () {
    final s = ServiceStatus.at(lines, at(23, 8));
    expect(s.isClosed, isTrue);
    expect(s.resumesAt, DateTime(2026, 11, 19, 5, 30));
  });

  test('no lines at all: never claims closed', () {
    expect(ServiceStatus.at(const [], at(3, 0)).isClosed, isFalse);
  });

  test('OSM "s/n" stop names read as plain Spanish', () {
    expect(Stop.readableName('Parada s/n – Iñaquito'), 'Parada en Iñaquito');
    expect(Stop.readableName('Parada S/N'), 'Parada sin nombre');
    expect(Stop.readableName('El Ejido'), 'El Ejido');
    expect(Stop.readableName('De Las Universidades'), 'Las Universidades');
    expect(Stop.readableName('NA', 'Pifo'), 'Parada en Pifo');
    expect(Stop.readableName('Unknown', 'Jipijapa'), 'Parada en Jipijapa');
    expect(Stop.readableName('Parada de Bus', 'Pifo'), 'Parada en Pifo');
    expect(Stop.readableName('Sin Nombre', 'Pifo'), 'Parada en Pifo');
    expect(Stop.readableName('Amazonas Y Curaray'), 'Amazonas y Curaray');
    expect(Stop.readableName('Parada La Y 2'), 'Parada La Y 2');
    expect(Stop.readableName('Veintimilla N-S'), 'Veintimilla hacia el sur');
  });

  group('closesAt', () {
    Schedule from(String start, String end) => _line('x', start, end).schedule;

    test('is the end of the service under way', () {
      final s = from('05:30', '22:00');
      expect(s.closesAt(at(9, 0)), at(22, 0));
      expect(s.closesAt(at(22, 0)), at(22, 0));
      expect(s.closesAt(at(22, 1)), isNull);
      expect(s.closesAt(at(5, 0)), isNull);
    });

    test('past midnight it is still the night before', () {
      const s = Schedule(
        weekday: ServiceWindow(startMinute: 18 * 60, endMinute: 26 * 60),
      );
      expect(s.closesAt(at(23, 0)), DateTime(2026, 11, 19, 2));
      expect(s.closesAt(at(1, 0)), at(2, 0));
      expect(s.closesAt(at(3, 0)), isNull);
    });

    test('day and night never closes', () {
      expect(Schedule.always.closesAt(at(23, 0)), isNull);
    });
  });
}
