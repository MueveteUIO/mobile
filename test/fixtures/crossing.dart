import 'package:latlong2/latlong.dart';
import 'package:muevete_uio/data/models/models.dart';

import 'straight_trip.dart';

/// A 6 km avenue north with a stop every 500 m, `n0` to `n12`. The blue line
/// goes all along it. The green one leaves it at `n4`, east by another street
/// (`e1` to `e6`).
TransitNetwork crossingNetwork() {
  Map<String, Object> stop(String id, LatLng p) => {
    'id': id,
    'name': id,
    'lat': p.latitude,
    'lng': p.longitude,
    'modes': ['bus_urbano'],
  };
  Map<String, Object> line(String id, List<String> stopIds) => {
    'id': id,
    'code': id,
    'name': id,
    'mode': 'bus_urbano',
    'operator': id,
    'color': '#1F5AA6',
    'stopIds': stopIds,
    'oneWay': false,
    'avgSpeedKmh': 18,
    'headwayMin': {'peak': 6, 'offPeak': 6},
    'schedule': {
      for (final day in ['weekday', 'saturday', 'sunday'])
        day: {'start': '05:30', 'end': '22:00'},
    },
    'verified': true,
    'source': 'https://example.org',
    'lastVerified': '2026-11-16',
  };
  return TransitNetwork.fromJson({
    'meta': {
      'version': 'crossing',
      'generatedAt': '2026-11-16',
      'coverage': 'Dos calles',
      'currency': 'USD',
      'sources': <Object>[],
      'disclaimer': '',
    },
    'fares': [
      {'mode': 'bus_urbano', 'full': 0.35, 'reduced': 0.17},
    ],
    'stops': [
      for (var i = 0; i <= 12; i++) stop('n$i', metres(0, i * 500.0)),
      for (var i = 1; i <= 6; i++) stop('e$i', metres(i * 500.0, 2000)),
    ],
    'lines': [
      line('azul', [for (var i = 0; i <= 12; i++) 'n$i']),
      line('verde', [
        for (var i = 0; i <= 4; i++) 'n$i',
        for (var i = 1; i <= 6; i++) 'e$i',
      ]),
    ],
  });
}
