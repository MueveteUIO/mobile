import 'dart:io';

import 'package:latlong2/latlong.dart';
import 'package:movilidad_uio/data/models/models.dart';

/// CC El Recreo (reference test case origin).
const LatLng ccElRecreo = LatLng(-0.2526, -78.5222);

/// Escuela Politécnica Nacional (reference test case destination).
const LatLng epn = LatLng(-0.2105, -78.4891);

/// Raw JSON of the mini fixture network.
String miniNetworkJson() =>
    File('test/fixtures/mini_network.json').readAsStringSync();

/// Parsed mini fixture network.
TransitNetwork miniNetwork() => TransitNetwork.parse(miniNetworkJson());

/// Monday 2026-11-16 at [hour]:[minute] (local time).
DateTime monday(int hour, [int minute = 0]) =>
    DateTime(2026, 11, 16, hour, minute);

/// Sunday 2026-11-15 at [hour]:[minute].
DateTime sunday(int hour, [int minute = 0]) =>
    DateTime(2026, 11, 15, hour, minute);
