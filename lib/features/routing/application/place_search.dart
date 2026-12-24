import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../core/clock.dart';
import '../../../core/widgets/formatters.dart';
import '../../map/traffic/road_network.dart';
import 'places.dart';

// ---------------------------------------------------------------------------
// Tokens
// ---------------------------------------------------------------------------

final _nonAlnum = RegExp('[^a-z0-9]+');

/// Words that carry no meaning in a Quito place name or address ("Avenida
/// 10 de Agosto" and "10 agosto" must meet).
const _stopwords = {
  'de', 'del', 'la', 'las', 'el', 'los', 'lo', 'y', 'e', 'en', 'a', 'al', //
  'avenida', 'av', 'avda', 'ave', 'calle', 'cll',
};

/// Abbreviations and spelled-out numbers riders type, folded to one form on
/// both sides of the index ("cc" = "centro comercial", "diez" = "10").
const _synonyms = <String, List<String>>{
  'cc': ['centro', 'comercial'],
  'ccomercial': ['centro', 'comercial'],
  'sto': ['santo'],
  'sta': ['santa'],
  'gral': ['general'],
  'dr': ['doctor'],
  'dra': ['doctora'],
  'univ': ['universidad'],
  'hosp': ['hospital'],
  'pque': ['parque'],
  'uno': ['1'],
  'primero': ['1'],
  'dos': ['2'],
  'tres': ['3'],
  'cuatro': ['4'],
  'cinco': ['5'],
  'seis': ['6'],
  'siete': ['7'],
  'ocho': ['8'],
  'nueve': ['9'],
  'diez': ['10'],
  'once': ['11'],
  'doce': ['12'],
  'veinticuatro': ['24'],
};

/// Index-side tokens: accent-free, lower case, stopwords dropped, synonyms
/// folded.
List<String> searchTokens(String s) {
  final out = <String>[];
  for (final w in normalizeForSearch(s).split(_nonAlnum)) {
    if (w.isEmpty || _stopwords.contains(w)) continue;
    out.addAll(_synonyms[w] ?? [w]);
  }
  return out;
}

/// Query-side tokens: as [searchTokens], deduplicated; a query made only of
/// stopwords ("la y") keeps them, to reach names made only of them.
List<String> queryTokens(String q) {
  final t = searchTokens(q).toSet().toList();
  return t.isNotEmpty ? t : _rawWords(q);
}

/// Every word, stopwords included: names like "La Y" are nothing else.
List<String> _rawWords(String s) =>
    normalizeForSearch(s).split(_nonAlnum)..removeWhere((w) => w.isEmpty);

/// Optimal-string-alignment distance from [q] to the closest *prefix* of
/// [v] (so a half-typed word still matches), or `k + 1` when above [k].
@visibleForTesting
int prefixDistance(String q, String v, int k) {
  final n = q.length;
  final m = math.min(v.length, n + k);
  var prev2 = Int32List(n + 1);
  var prev = Int32List(n + 1);
  var cur = Int32List(n + 1);
  for (var j = 0; j <= n; j++) {
    prev[j] = j;
  }
  var best = n;
  for (var i = 1; i <= m; i++) {
    cur[0] = i;
    var rowMin = i;
    final vc = v.codeUnitAt(i - 1);
    for (var j = 1; j <= n; j++) {
      final qc = q.codeUnitAt(j - 1);
      var d = math.min(prev[j] + 1, cur[j - 1] + 1);
      d = math.min(d, prev[j - 1] + (vc == qc ? 0 : 1));
      if (i > 1 &&
          j > 1 &&
          vc == q.codeUnitAt(j - 2) &&
          v.codeUnitAt(i - 2) == qc) {
        d = math.min(d, prev2[j - 2] + 1);
      }
      cur[j] = d;
      if (d < rowMin) rowMin = d;
    }
    if (cur[n] < best) best = cur[n];
    if (rowMin > k) break;
    final t = prev2;
    prev2 = prev;
    prev = cur;
    cur = t;
  }
  return best > k ? k + 1 : best;
}

/// Edits tolerated for a word of [len] letters (none under 4: too noisy).
int _maxEdits(int len) => len < 4 ? 0 : (len < 8 ? 1 : 2);

/// Fast metric distance for ranking (equirectangular, < 0.1 % error in
/// the city).
double _meters(double lat1, double lng1, double lat2, double lng2) {
  final x = (lng2 - lng1) * math.cos((lat1 + lat2) * math.pi / 360) * 111320;
  final y = (lat2 - lat1) * 110574;
  return math.sqrt(x * x + y * y);
}

// ---------------------------------------------------------------------------
// Index
// ---------------------------------------------------------------------------

/// A search result with its ranking score (higher is better).
class PlaceHit {
  const PlaceHit(this.place, this.score);
  final Place place;
  final double score;
}

/// How one query word matches the vocabulary: a sorted range of words it
/// is a prefix of, plus typo-tolerant neighbours when that range is thin.
class _Word {
  _Word(this.q, this.lo, this.hi, this.fuzzy);
  final String q;
  final int lo;
  final int hi;
  final Map<int, double> fuzzy;

  double weight(int tid, List<String> vocab) {
    if (tid >= lo && tid < hi) {
      final len = vocab[tid].length;
      return len == q.length ? 1.0 : 0.7 + 0.3 * q.length / len;
    }
    return fuzzy[tid] ?? 0;
  }
}

/// Inverted index over places: a sorted vocabulary (binary search gives the
/// range of words with a given prefix) with posting lists, plus each
/// place's own token ids to verify and score candidates.
///
/// Query = seed candidates from the most selective word, then check every
/// other word against the candidate's tokens. Name tokens count fully,
/// subtitle/address tokens at 0.6. Score adds the place's prior
/// (popularity/confidence) and a proximity decay exp(-d / 4 km).
class PlaceIndex {
  PlaceIndex._(
    this.places,
    this._prior,
    this._vocab,
    this._postOff,
    this._post,
    this._docOff,
    this._docTok,
    this._nameCount,
    this._otherNames,
  );

  /// Indexes [places]; [priors] (0-100) and [aliases] (extra names) are
  /// parallel to it when given.
  factory PlaceIndex.build(
    List<Place> places, {
    List<int>? priors,
    List<List<String>>? aliases,
  }) {
    final ids = <String, int>{};
    final perDoc = <List<int>>[];
    final others = <int, List<List<int>>>{};
    final nameCount = Uint8List(places.length);
    for (var d = 0; d < places.length; d++) {
      final p = places[d];
      final toks = <int>[];
      final seen = <int>{};
      void add(String t, int field) {
        final id = ids.putIfAbsent(t, () => ids.length);
        if (seen.add(id * 2 + field)) toks.add(id * 2 + field);
      }

      final nameTokens = searchTokens(p.name);
      for (final t in nameTokens.isEmpty ? _rawWords(p.name) : nameTokens) {
        add(t, 0);
      }
      nameCount[d] = math.min(toks.length, 255);
      for (final a in aliases?[d] ?? const <String>[]) {
        final t = searchTokens(a);
        if (t.isEmpty) continue;
        for (final x in t) {
          add(x, 0);
        }
        (others[d] ??= []).add([for (final x in t) ids[x]!]);
      }
      for (final t in searchTokens(p.subtitle ?? '')) {
        add(t, 1);
      }
      perDoc.add(toks);
    }
    final vocab = ids.keys.toList()..sort();
    final remap = Int32List(ids.length);
    for (var i = 0; i < vocab.length; i++) {
      remap[ids[vocab[i]]!] = i;
    }
    final docOff = Int32List(places.length + 1);
    for (var d = 0; d < places.length; d++) {
      docOff[d + 1] = docOff[d] + perDoc[d].length;
    }
    final docTok = Int32List(docOff.last);
    final counts = Int32List(vocab.length);
    final last = Int32List(vocab.length)..fillRange(0, vocab.length, -1);
    for (var d = 0; d < places.length; d++) {
      var k = docOff[d];
      for (final e in perDoc[d]) {
        final tid = remap[e >> 1];
        docTok[k++] = tid * 2 + (e & 1);
        if (last[tid] != d) {
          last[tid] = d;
          counts[tid]++;
        }
      }
    }
    final postOff = Int32List(vocab.length + 1);
    for (var i = 0; i < vocab.length; i++) {
      postOff[i + 1] = postOff[i] + counts[i];
    }
    final post = Int32List(postOff.last);
    final fill = Int32List.fromList(postOff.sublist(0, vocab.length));
    last.fillRange(0, vocab.length, -1);
    for (var d = 0; d < places.length; d++) {
      for (var k = docOff[d]; k < docOff[d + 1]; k++) {
        final tid = docTok[k] >> 1;
        if (last[tid] != d) {
          last[tid] = d;
          post[fill[tid]++] = d;
        }
      }
    }
    final prior = Uint8List(places.length);
    if (priors != null) {
      for (var d = 0; d < places.length; d++) {
        prior[d] = priors[d].clamp(0, 100);
      }
    }
    return PlaceIndex._(
      places,
      prior,
      vocab,
      postOff,
      post,
      docOff,
      docTok,
      nameCount,
      {
        for (final MapEntry(:key, :value) in others.entries)
          key: [
            for (final n in value) [for (final t in n) remap[t]],
          ],
      },
    );
  }

  static final empty = PlaceIndex.build(const []);

  final List<Place> places;
  final Uint8List _prior;
  final List<String> _vocab;
  final Int32List _postOff;
  final Int32List _post;
  final Int32List _docOff;
  final Int32List _docTok;
  final Uint8List _nameCount;

  /// Vocabulary ids of each other name of a place, by place.
  final Map<int, List<List<int>>> _otherNames;

  int get length => places.length;

  /// Whether the places everybody knows are here (see [buildPoiIndex]).
  late final bool hasKnown = places.any((p) => p.kind == PlaceKind.landmark);

  int _lowerBound(String s) {
    var lo = 0;
    var hi = _vocab.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_vocab[mid].compareTo(s) < 0) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    return lo;
  }

  _Word _word(String q) {
    final lo = _lowerBound(q);
    // Tokens are [a-z0-9]: '{' sorts right after 'z'.
    final hi = _lowerBound('$q{');
    final fuzzy = <int, double>{};
    final k = _maxEdits(q.length);
    if (k > 0 && _postOff[hi] - _postOff[lo] < 3) {
      for (var t = 0; t < _vocab.length; t++) {
        if (t >= lo && t < hi) continue;
        final v = _vocab[t];
        if (v.length < q.length - k) continue;
        final d = prefixDistance(q, v, k);
        if (d <= k) fuzzy[t] = d == 1 ? 0.55 : 0.4;
      }
    }
    return _Word(q, lo, hi, fuzzy);
  }

  /// Text match of [d] against every word (null if any word is missing).
  /// [addressOnly] matches subtitle/address tokens only.
  double? _text(int d, List<_Word> words, {bool addressOnly = false}) {
    final a = _docOff[d];
    final b = _docOff[d + 1];
    var sum = 0.0;
    for (final w in words) {
      var best = 0.0;
      for (var k = a; k < b; k++) {
        final e = _docTok[k];
        final field = e & 1;
        if (addressOnly && field == 0) continue;
        final x = w.weight(e >> 1, _vocab) * (field == 0 ? 1 : 0.6);
        if (x > best) best = x;
      }
      if (best == 0) return null;
      sum += best;
    }
    var score = sum / words.length;
    if (addressOnly) return score;
    var name = _nameFit([
      for (var k = a; k < a + _nameCount[d]; k++) _docTok[k] >> 1,
    ], words);
    for (final other in _otherNames[d] ?? const <List<int>>[]) {
      // The other names are what people call it ("ESPE"): that and nothing
      // else means this place, even with a longer name nearer. Half of one
      // says less than half of the name on the sign.
      final exact =
          other.every((t) => words.any((w) => w.weight(t, _vocab) > 0)) &&
          words.every((w) => other.any((t) => w.weight(t, _vocab) > 0));
      name = math.max(name, _nameFit(other, words) + (exact ? 0.1 : -0.05));
    }
    return score + name;
  }

  /// How well a whole name answers the query: it starts with the first word
  /// ("hor" -> "Hornero ...") and has little else, so short exact names come
  /// before long ones that merely contain the word.
  double _nameFit(List<int> name, List<_Word> words) {
    if (name.isEmpty) return 0;
    bool said(int t) => words.any((w) => w.weight(t, _vocab) > 0);
    final starts = words.first.weight(name.first, _vocab) > 0;
    return (starts ? 0.12 : 0) + 0.15 * name.where(said).length / name.length;
  }

  Iterable<int> _seeds(List<_Word> words) {
    var best = words.first;
    var bestCount = 1 << 30;
    for (final w in words) {
      var c = _postOff[w.hi] - _postOff[w.lo];
      for (final t in w.fuzzy.keys) {
        c += _postOff[t + 1] - _postOff[t];
      }
      if (c < bestCount) {
        bestCount = c;
        best = w;
      }
    }
    final out = <int>{};
    for (var i = _postOff[best.lo]; i < _postOff[best.hi]; i++) {
      out.add(_post[i]);
    }
    for (final t in best.fuzzy.keys) {
      for (var i = _postOff[t]; i < _postOff[t + 1]; i++) {
        out.add(_post[i]);
      }
    }
    return out;
  }

  /// Best [limit] places for [tokens] (see [queryTokens]). [near] biases
  /// towards the rider; [bias] is added to every hit (source priority), and
  /// a place everybody knows gets [knownBias] too.
  List<PlaceHit> search(
    List<String> tokens, {
    LatLng? near,
    double bias = 0,
    double knownBias = 0.25,
    int limit = 12,
  }) {
    if (tokens.isEmpty || places.isEmpty) return const [];
    final words = [for (final t in tokens) _word(t)];
    final hits = <PlaceHit>[];
    for (final d in _seeds(words)) {
      final text = _text(d, words);
      if (text == null) continue;
      var score = text + bias + _prior[d] / 100 * 0.35;
      if (places[d].kind == PlaceKind.landmark) score += knownBias;
      if (near != null) {
        final p = places[d].position;
        final m = _meters(
          near.latitude,
          near.longitude,
          p.latitude,
          p.longitude,
        );
        score += 0.4 * math.exp(-m / 4000);
      }
      hits.add(PlaceHit(places[d], score));
    }
    hits.sort((x, y) => y.score.compareTo(x.score));
    return hits.length > limit ? hits.sublist(0, limit) : hits;
  }

  /// Positions of places whose *address* holds every one of [tokens].
  List<LatLng> addressMatches(List<String> tokens) {
    if (tokens.isEmpty || places.isEmpty) return const [];
    final words = [for (final t in tokens) _word(t)];
    return [
      for (final d in _seeds(words))
        if (_text(d, words, addressOnly: true) != null) places[d].position,
    ];
  }
}

// ---------------------------------------------------------------------------
// Street corners ("10 de Agosto y Colón")
// ---------------------------------------------------------------------------

final _cornerRe = RegExp(r'^(.+?)\s+(?:y|e|con|esq|esquina|&)\s+(.+)$');

final _roadNames = Expando<Map<String, List<String>>>();

bool _covers(List<String> query, List<String> name) =>
    query.every((q) => name.any((n) => n.startsWith(q)));

String _pretty(String raw) {
  final words = raw.trim().split(RegExp(r'\s+'));
  return [
    for (var i = 0; i < words.length; i++)
      i > 0 && _stopwords.contains(words[i])
          ? words[i]
          : words[i].isEmpty
          ? ''
          : words[i][0].toUpperCase() + words[i].substring(1),
  ].join(' ');
}

/// How a rider names a corner: "Amazonas y Colón", not "Avenida Amazonas y
/// Avenida Colón".
String cornerName(String a, String b) => '${_street(a)} y ${_street(b)}';

String _street(String name) {
  final short = name.replaceFirst(RegExp('^(?:Avenida|Calle) '), '');
  return short[0].toUpperCase() + short.substring(1);
}

/// Closest approach between two polylines: (meters, point).
(double, LatLng)? closestApproach(List<LatLng> a, List<LatLng> b) {
  double? best;
  LatLng? at;
  final lat0 = a.first.latitude;
  final kx = math.cos(lat0 * math.pi / 180) * 111320;
  const ky = 110574.0;
  double px(LatLng p) => p.longitude * kx;
  double py(LatLng p) => p.latitude * ky;
  for (var i = 0; i + 1 < a.length; i++) {
    final ax = px(a[i]), ay = py(a[i]);
    final bx = px(a[i + 1]), by = py(a[i + 1]);
    for (var j = 0; j + 1 < b.length; j++) {
      final cx = px(b[j]), cy = py(b[j]);
      final dx = px(b[j + 1]), dy = py(b[j + 1]);
      // Proper crossing: solve the two parametric lines.
      final den = (bx - ax) * (dy - cy) - (by - ay) * (dx - cx);
      if (den.abs() > 1e-9) {
        final t = ((cx - ax) * (dy - cy) - (cy - ay) * (dx - cx)) / den;
        final u = ((cx - ax) * (by - ay) - (cy - ay) * (bx - ax)) / den;
        if (t >= 0 && t <= 1 && u >= 0 && u <= 1) {
          return (
            0,
            LatLng((ay + t * (by - ay)) / ky, (ax + t * (bx - ax)) / kx),
          );
        }
      }
      // Otherwise the nearest endpoint-to-segment gap (streets that meet
      // in a T or are split in the data).
      for (final (qx, qy, sx, sy, ex, ey) in [
        (ax, ay, cx, cy, dx, dy),
        (bx, by, cx, cy, dx, dy),
        (cx, cy, ax, ay, bx, by),
        (dx, dy, ax, ay, bx, by),
      ]) {
        final vx = ex - sx, vy = ey - sy;
        final len2 = vx * vx + vy * vy;
        final t = len2 == 0
            ? 0.0
            : (((qx - sx) * vx + (qy - sy) * vy) / len2).clamp(0.0, 1.0);
        final fx = sx + t * vx, fy = sy + t * vy;
        final d = math.sqrt((qx - fx) * (qx - fx) + (qy - fy) * (qy - fy));
        if (best == null || d < best) {
          best = d;
          at = LatLng((qy + fy) / 2 / ky, (qx + fx) / 2 / kx);
        }
      }
    }
  }
  return best == null ? null : (best, at!);
}

/// Parses "A y B" (also "A con B", "A esquina B") and places the corner:
/// first on the road network (exact crossing of the two streets), else as
/// the consensus of business addresses that name both streets.
Place? findIntersection(String query, {RoadNetwork? roads, PlaceIndex? pois}) {
  final m = _cornerRe.firstMatch(normalizeForSearch(query));
  if (m == null) return null;
  final a = searchTokens(m.group(1)!);
  final b = searchTokens(m.group(2)!);
  if (a.isEmpty || b.isEmpty) return null;

  if (roads != null) {
    final names = _roadNames[roads] ??= {
      for (final s in roads.segments)
        if (s.name != null) s.name!: searchTokens(s.name!),
    };
    final segA = <RoadSegment>[];
    final segB = <RoadSegment>[];
    for (final s in roads.segments) {
      final t = s.name == null ? null : names[s.name!];
      if (t == null) continue;
      final inA = _covers(a, t);
      final inB = _covers(b, t);
      if (inA && !inB) segA.add(s);
      if (inB && !inA) segB.add(s);
    }
    (double, LatLng, String, String)? best;
    for (final x in segA) {
      for (final y in segB) {
        // Cheap reject: midpoints more than ~3 km apart.
        if (_meters(
              x.mid.latitude,
              x.mid.longitude,
              y.mid.latitude,
              y.mid.longitude,
            ) >
            3000) {
          continue;
        }
        final c = closestApproach(x.points, y.points);
        if (c != null && (best == null || c.$1 < best.$1)) {
          best = (c.$1, c.$2, x.name!, y.name!);
          if (c.$1 == 0) break;
        }
      }
    }
    if (best != null && best.$1 < 60) {
      return Place(
        name: cornerName(best.$3, best.$4),
        subtitle: 'Intersección',
        position: best.$2,
        kind: PlaceKind.intersection,
      );
    }
  }

  if (pois != null) {
    final pts = pois.addressMatches([...a, ...b]);
    if (pts.length >= 2) {
      final lats = [for (final p in pts) p.latitude]..sort();
      final lngs = [for (final p in pts) p.longitude]..sort();
      final mLat = lats[lats.length ~/ 2];
      final mLng = lngs[lngs.length ~/ 2];
      final near = [
        for (final p in pts)
          if (_meters(mLat, mLng, p.latitude, p.longitude) < 350) p,
      ];
      if (near.length >= 2) {
        var lat = 0.0, lng = 0.0;
        for (final p in near) {
          lat += p.latitude;
          lng += p.longitude;
        }
        return Place(
          name: '${_pretty(m.group(1)!)} y ${_pretty(m.group(2)!)}',
          subtitle: 'Esquina aproximada, según ${near.length} direcciones',
          position: LatLng(lat / near.length, lng / near.length),
          kind: PlaceKind.intersection,
        );
      }
    }
  }
  return null;
}

// ---------------------------------------------------------------------------
// Points of interest asset
// ---------------------------------------------------------------------------

/// Input of [buildPoiIndex] (sent to a background isolate).
typedef PoiSources = ({
  String pois,
  String? curated,
  String? known,
  DateTime now,
});

/// Parses known_uio.json (what everybody knows by name, from OpenStreetMap),
/// places_uio.json (businesses, from Overture) and places_curated_uio.json
/// (2026 openings checked by hand) into one index. A business that is just a
/// known place again, under any of its names, is left out.
PlaceIndex buildPoiIndex(PoiSources src) {
  final places = <Place>[];
  final priors = <int>[];
  final aliases = <List<String>>[];
  final knownAt = <String, List<LatLng>>{};
  String key(String name) => searchTokens(name).join(' ');

  if (src.known != null) {
    final j = jsonDecode(src.known!) as Map<String, Object?>;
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
      aliases.add(also);
      for (final n in {name, ...also}.map(key)) {
        (knownAt[n] ??= []).add(at);
      }
    }
  }

  if (src.curated != null) {
    final j = jsonDecode(src.curated!) as Map<String, Object?>;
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
      aliases.add([
        if (raw['aliases'] case final List<Object?> l)
          for (final a in l)
            if (a is String) a,
      ]);
    }
  }

  final j = jsonDecode(src.pois) as Map<String, Object?>;
  final cats = (j['categories'] as List? ?? const []).cast<String>();
  final groups = (j['groups'] as List? ?? const []).cast<String>();
  for (final raw in (j['places'] as List? ?? const [])) {
    final r = raw as List;
    final ci = (r[1] as num).toInt();
    final cat = ci < cats.length ? cats[ci] : null;
    final addr = r[4] as String;
    final name = r[0] as String;
    final at = LatLng((r[2] as num) / 1e5, (r[3] as num) / 1e5);
    final again = knownAt[key(name)]?.any(
      (p) => _meters(p.latitude, p.longitude, at.latitude, at.longitude) < 600,
    );
    if (again ?? false) continue;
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
    aliases.add(const []);
  }
  return PlaceIndex.build(places, priors: priors, aliases: aliases);
}

/// Raw assets of the POI index: businesses, 2026 openings and known places
/// (override in tests).
final placesSourceProvider =
    Provider<Future<(String, String?, String?)> Function()>(
      (ref) =>
          () async => (
            await rootBundle.loadString('assets/data/places_uio.json'),
            await rootBundle.loadString('assets/data/places_curated_uio.json'),
            await rootBundle.loadString('assets/data/known_uio.json'),
          ),
    );

/// Points of interest of Quito, indexed off the UI thread on first use.
final placeIndexProvider = FutureProvider<PlaceIndex>((ref) async {
  final (pois, curated, known) = await ref.watch(placesSourceProvider)();
  return compute(buildPoiIndex, (
    pois: pois,
    curated: curated,
    known: known,
    now: ref.read(clockProvider)(),
  ));
});
