import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/data/models/models.dart';
import 'package:muevete_uio/features/map/vector/sign_homes.dart';
import 'package:muevete_uio/features/map/vector/signs.dart';

/// The names of the lines seen from afar, with the real network.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final net = TransitNetwork.parse(
    File('assets/data/transit_uio.json').readAsStringSync(),
  );
  final homes = signHomesOf(net);
  final great = [
    for (final l in net.lines)
      if (l.mode.isRapid) l,
  ];

  /// The great lines whose name finds room at [zoom], giving way in order.
  Set<TransitLine> named(int zoom) {
    final scale = 512 * math.pow(2, zoom) / 40075017;
    final taken = <Rect>[];
    return {
      for (final id in homes.keys)
        for (final l in great)
          if (l.id == id)
            if (Rect.fromCenter(
                  center: _flat(_first(l, homes[id]!, net)) * scale,
                  width: signSize(l).width * 1.25 + 4,
                  height: signSize(l).height * 1.25 + 4,
                )
                case final box when !taken.any(box.overlaps))
              () {
                taken.add(box);
                return l;
              }(),
    };
  }

  test('with the whole city in view, each kind of line says its name', () {
    final all = named(10);
    expect({for (final l in all) l.mode}, {for (final l in great) l.mode});
    expect(all.length, greaterThanOrEqualTo(great.length / 2));
  });

  test('a little closer, all of the great lines do', () {
    expect(named(12), great.toSet());
  });

  test('every line has its place, and it is always the same one', () {
    expect(homes.keys.toSet(), {for (final l in net.lines) l.id});
    for (final at in homes.values) {
      expect(at, inInclusiveRange(0, 1));
    }
    expect(signHomes(net.lines, stops: net.stopById), homes);
  });

  test('nothing to place on a network with no lines drawn', () {
    expect(signHomes(const []), isEmpty);
  });
}

/// Where the sign of [line] that shows from any distance is.
LatLng _first(TransitLine line, double home, TransitNetwork net) => signSpots(
  line.shape,
  anchor: home,
  stops: [for (final id in line.stopIds) ?net.stopById[id]?.position],
).firstWhere((s) => s.$2 == 0).$1;

Offset _flat(LatLng p) => Offset(p.longitude * 111320, -p.latitude * 110574);
