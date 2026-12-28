import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/clock.dart';
import 'place_index.dart';
import 'place_words.dart';
import 'places.dart';

/// The lists the finder reads, as they are in the app.
typedef PlaceLists = ({
  String pois,
  String? curated,
  String? known,
  String? sites,
});

/// Input of [buildPoiIndex] (sent to a background isolate).
typedef PoiSources = ({PlaceLists lists, DateTime now});

/// Parses into one index known_uio.json (what everybody knows by name) and
/// sites_uio.json (buildings, offices, schools), both from OpenStreetMap,
/// places_curated_uio.json (checked by hand) and places_uio.json (businesses,
/// from Overture). A place that is just another one again, under any of its
/// names, is left out.
PlaceIndex buildPoiIndex(PoiSources src) {
  final places = <Place>[];
  final priors = <int>[];
  final aliases = <List<String>>[];
  final whats = <String>[];
  final takenAt = <String, List<LatLng>>{};
  // "Edificio Citimed" and "Citimed" are one.
  String key(String name) {
    final words = searchTokens(name);
    final own = words.where((w) => w != 'edificio');
    return (own.isEmpty ? words : own).join(' ');
  }

  void take(Iterable<String> names, LatLng at) {
    for (final n in names.map(key).toSet()) {
      (takenAt[n] ??= []).add(at);
    }
  }

  bool taken(String name, LatLng at) =>
      takenAt[key(name)]?.any(
        (p) =>
            quickMeters(p.latitude, p.longitude, at.latitude, at.longitude) <
            600,
      ) ??
      false;

  final lists = src.lists;
  if (lists.known case final known?) {
    final j = jsonDecode(known) as Map<String, Object?>;
    final kinds = (j['kinds'] as List).cast<List<Object?>>();
    for (final raw in (j['places'] as List? ?? const [])) {
      final r = raw as List;
      final [what as String, group as String] = kinds[r[1] as int];
      final name = r[0] as String;
      final also = r.sublist(6).cast<String>();
      final at = LatLng((r[2] as num) / 1e5, (r[3] as num) / 1e5);
      places.add(
        Place(
          name: name,
          // A parish says where it is on its own.
          subtitle: what == 'Parroquia' ? what : '$what, ${r[5]}',
          position: at,
          kind: PlaceKind.landmark,
          group: group,
        ),
      );
      priors.add((r[4] as num).toInt());
      whats.add(_whatItIs(what, name));
      aliases.add([...also, ?_initials(name, group)]);
      take([name, ...also], at);
    }
  }

  if (lists.curated case final curated?) {
    final j = jsonDecode(curated) as Map<String, Object?>;
    for (final raw in (j['places'] as List? ?? const [])) {
      if (raw is! Map) continue;
      final lat = raw['lat'], lng = raw['lng'], name = raw['name'];
      if (lat is! num || lng is! num || name is! String) continue;
      final o = '${raw['opened'] ?? ''}';
      // "2026-04": month only.
      final opened = DateTime.tryParse(o.length == 7 ? '$o-01' : o);
      final tag = opened == null
          ? null
          : opened.isAfter(src.now)
          ? 'Abre el ${opened.day}/${opened.month}/${opened.year}'
          : 'Nuevo ${opened.year}';
      places.add(
        Place(
          name: name,
          subtitle: [
            ?tag,
            if (raw['category'] case final String c) c,
            if (raw['address'] case final String a) a,
            if (raw['approx'] == true) 'ubicación aproximada',
          ].join(', '),
          position: LatLng(lat.toDouble(), lng.toDouble()),
          kind: PlaceKind.poi,
          refId: raw['id'] as String?,
          group: raw['group'] as String?,
        ),
      );
      priors.add(95);
      whats.add(_whatItIs('${raw['category'] ?? ''}', name));
      final also = [
        if (raw['aliases'] case final List<Object?> l)
          for (final a in l)
            if (a is String) a,
      ];
      aliases.add(also);
      take([name, ...also], LatLng(lat.toDouble(), lng.toDouble()));
    }
  }

  if (lists.sites case final sites?) {
    final j = jsonDecode(sites) as Map<String, Object?>;
    final kinds = (j['kinds'] as List).cast<List<Object?>>();
    for (final raw in (j['places'] as List? ?? const [])) {
      final r = raw as List;
      final [what as String, group as String] = kinds[r[1] as int];
      final name = r[0] as String;
      final street = r[5] as String;
      final also = r.sublist(6).cast<String>();
      final at = LatLng((r[2] as num) / 1e5, (r[3] as num) / 1e5);
      if (taken(name, at)) continue;
      places.add(
        Place(
          name: name,
          subtitle: [what, if (street.isNotEmpty) street].join(', '),
          position: at,
          kind: PlaceKind.poi,
          group: group,
        ),
      );
      priors.add((r[4] as num).toInt());
      whats.add(_whatItIs(what, name));
      aliases.add([...also, ?_initials(name, group)]);
      take([name, ...also], at);
    }
  }

  final j = jsonDecode(lists.pois) as Map<String, Object?>;
  final cats = (j['categories'] as List? ?? const []).cast<String>();
  final groups = (j['groups'] as List? ?? const []).cast<String>();
  for (final raw in (j['places'] as List? ?? const [])) {
    final r = raw as List;
    final ci = (r[1] as num).toInt();
    final cat = ci < cats.length ? cats[ci] : null;
    final addr = r[4] as String;
    final name = r[0] as String;
    final at = LatLng((r[2] as num) / 1e5, (r[3] as num) / 1e5);
    if (taken(name, at)) continue;
    places.add(
      Place(
        name: name,
        subtitle: [?cat, if (addr.isNotEmpty) addr].join(', '),
        position: at,
        kind: PlaceKind.poi,
        group: ci < groups.length ? groups[ci] : null,
      ),
    );
    priors.add((r[5] as num).toInt());
    whats.add(_whatItIs(cat ?? '', name));
    aliases.add([?_split(name)]);
  }
  return PlaceIndex.build(
    places,
    priors: priors,
    aliases: aliases,
    kinds: whats,
  );
}

/// The words for what a place is. Nobody asks for a "Unidad Educativa": it is
/// a school. And one list says "Odontología", the other "Dentista".
String _whatItIs(String kind, String name) => switch (kind) {
  _ when name.startsWith('Unidad Educativa') => '$kind / colegio / escuela',
  'Odontología' || 'Dentista' => 'Odontología / Dentista',
  'Taller' || 'Taller automotriz' => 'Taller / Mecánica / Taller automotriz',
  _ => kind,
};

/// "MegaKywi" also as two words, which is how people write it.
String? _split(String name) {
  final split = name.replaceAllMapped(
    RegExp('([a-záéíóúñ]{2})([A-Z][a-záéíóúñ]{2})'),
    (m) => '${m[1]} ${m[2]}',
  );
  return split == name ? null : split;
}

/// What people call an office or a university with a long name: "Universidad
/// Técnica Particular de Loja" is the UTPL. Schools go by their name. Null
/// when it has no such initials.
String? _initials(String name, String group) {
  if (group != 'gobierno' && group != 'educacion' && group != 'servicios') {
    return null;
  }
  final words = searchTokens(name);
  if (words.length < 3 || words.length > 6) return null;
  if (words.any((w) => w.contains(RegExp('[0-9]')))) return null;
  if (words.first == 'colegio' || words.first == 'unidad') return null;
  return words.map((w) => w[0]).join();
}

/// The lists as the app carries them (override in tests).
final placesSourceProvider = Provider<Future<PlaceLists> Function()>((ref) {
  Future<String> read(String name) =>
      rootBundle.loadString('assets/data/$name.json');
  return () async => (
    pois: await read('places_uio'),
    curated: await read('places_curated_uio'),
    known: await read('known_uio'),
    sites: await read('sites_uio'),
  );
});

/// Points of interest of Quito, indexed off the UI thread on first use.
final placeIndexProvider = FutureProvider<PlaceIndex>((ref) async {
  final lists = await ref.watch(placesSourceProvider)();
  return compute(buildPoiIndex, (lists: lists, now: ref.read(clockProvider)()));
});
