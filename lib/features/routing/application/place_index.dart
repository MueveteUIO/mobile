import 'dart:math' as math;
import 'dart:typed_data';

import 'package:latlong2/latlong.dart';

import 'place_words.dart';
import 'places.dart';

/// Fast metric distance for ranking (equirectangular, < 0.1 % error in
/// the city).
double quickMeters(double lat1, double lng1, double lat2, double lng2) {
  final x = (lng2 - lng1) * math.cos((lat1 + lat2) * math.pi / 360) * 111320;
  final y = (lat2 - lat1) * 110574;
  return math.sqrt(x * x + y * y);
}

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
/// other word against the candidate's tokens. Name tokens count fully, what
/// it is ("Colegio") almost, subtitle/address tokens at 0.6. Score adds the
/// place's prior
/// (popularity/confidence) and a proximity decay exp(-d / 4 km). Whoever
/// writes just "farmacia" wants the one next door: see [_nearestOfKind].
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
    this._ofKind,
  );

  /// Indexes [places]; [priors] (0-100), [aliases] (extra names) and [kinds]
  /// (what each one is, "Panadería / Cafetería" when it is two things) are
  /// parallel to it when given.
  factory PlaceIndex.build(
    List<Place> places, {
    List<int>? priors,
    List<List<String>>? aliases,
    List<String>? kinds,
  }) {
    final ids = <String, int>{};
    final perDoc = <List<int>>[];
    final others = <int, List<List<int>>>{};
    final nameCount = Uint8List(places.length);
    final ofKind = <String, List<int>>{};
    for (var d = 0; d < places.length; d++) {
      final p = places[d];
      final toks = <int>[];
      final seen = <int>{};
      void add(String t, int field) {
        final id = ids.putIfAbsent(t, () => ids.length);
        if (seen.add(id * 4 + field)) toks.add(id * 4 + field);
      }

      final nameTokens = searchTokens(p.name);
      for (final t in nameTokens.isEmpty ? rawWords(p.name) : nameTokens) {
        add(t, _inName);
      }
      nameCount[d] = math.min(toks.length, 255);
      for (final a in aliases?[d] ?? const <String>[]) {
        final t = searchTokens(a);
        if (t.isEmpty) continue;
        for (final x in t) {
          add(x, _inName);
        }
        (others[d] ??= []).add([for (final x in t) ids[x]!]);
      }
      for (final kind in (kinds?[d] ?? '').split('/')) {
        final said = searchTokens(kind);
        if (said.isEmpty) continue;
        (ofKind[said.join(' ')] ??= []).add(d);
        for (final t in said) {
          add(t, _inKind);
        }
      }
      for (final t in searchTokens(p.subtitle ?? '')) {
        add(t, _inAddress);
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
        final tid = remap[e >> 2];
        docTok[k++] = tid * 4 + (e & 3);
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
        final tid = docTok[k] >> 2;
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
      ofKind,
    );
  }

  static final empty = PlaceIndex.build(const []);

  /// Where a place says a word, kept with it in [_docTok], and what each is
  /// worth.
  static const _inName = 0;
  static const _inAddress = 1;
  static const _inKind = 2;
  static const _worth = [1.0, 0.6, 0.95];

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

  /// The places of each kind, by the words for it.
  final Map<String, List<int>> _ofKind;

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
    final k = maxEdits(q.length);
    if (k > 0 && _postOff[hi] - _postOff[lo] < 3) {
      for (var t = 0; t < _vocab.length; t++) {
        if (t >= lo && t < hi) continue;
        final v = _vocab[t];
        if (v.length < q.length - k) continue;
        final d = prefixDistance(q, v, k);
        if (d <= k) fuzzy[t] = d == 1 ? 0.55 : 0.35;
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
        final field = e & 3;
        if (addressOnly && field != _inAddress) continue;
        var x = w.weight(e >> 2, _vocab) * _worth[field];
        // "Urban" is a name before it is the start of "Urbanización".
        if (field == _inKind && w.q.length != _vocab[e >> 2].length) x *= 0.85;
        if (x > best) best = x;
      }
      if (best == 0) return null;
      sum += best;
    }
    var score = sum / words.length;
    if (addressOnly) return score;
    var name = _nameFit([
      for (var k = a; k < a + _nameCount[d]; k++) _docTok[k] >> 2,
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
    // A word guessed from a typo says less than one written so.
    double said(Iterable<_Word> by, int t) => by.fold(0, (best, w) {
      final x = w.weight(t, _vocab);
      return math.max(best, x == 0 || x >= 0.7 ? x.ceilToDouble() : x);
    });
    // "Edificio Urban Plaza" is "Urban Plaza" to whoever looks for it.
    final kind =
        name.length > 1 &&
        typeWords.contains(_vocab[name.first]) &&
        said(words, name.first) == 0;
    final own = kind ? name.sublist(1) : name;
    return 0.12 * said(words.take(1), own.first) +
        0.15 * own.fold(0.0, (s, t) => s + said(words, t)) / own.length;
  }

  /// How many places have a word of [w].
  int _count(_Word w) {
    var c = _postOff[w.hi] - _postOff[w.lo];
    for (final t in w.fuzzy.keys) {
      c += _postOff[t + 1] - _postOff[t];
    }
    return c;
  }

  void _addPlaces(_Word w, Set<int> out) {
    for (var i = _postOff[w.lo]; i < _postOff[w.hi]; i++) {
      out.add(_post[i]);
    }
    for (final t in w.fuzzy.keys) {
      for (var i = _postOff[t]; i < _postOff[t + 1]; i++) {
        out.add(_post[i]);
      }
    }
  }

  /// The places to check: those of the rarest word, as they need them all.
  Iterable<int> _seeds(List<_Word> words) {
    final out = <int>{};
    _addPlaces(words.reduce((a, b) => _count(b) < _count(a) ? b : a), out);
    return out;
  }

  /// Best [limit] places for [tokens] (see [queryTokens]). [near] biases
  /// towards the rider; [bias] is added to every hit (source priority), and
  /// a place everybody knows gets [knownBias] too.
  ///
  /// Three readings compete: a place that has every word; one near a place
  /// that the last words name ("kywi condado"); and, when those give little,
  /// one that has all the words that matter but not every word.
  List<PlaceHit> search(
    List<String> tokens, {
    LatLng? near,
    double bias = 0,
    double knownBias = 0.25,
    int limit = 12,
  }) {
    if (tokens.isEmpty || places.isEmpty) return const [];
    final words = [for (final t in tokens) _word(t)];
    final scores = <int, double>{};
    // Whoever says every word in its name goes before what is near a name.
    var last = double.infinity;
    void offer(int d, double text, {bool beside = false}) {
      var score = text + bias + _prior[d] / 100 * 0.35;
      if (places[d].kind == PlaceKind.landmark) score += knownBias;
      if (near != null) {
        score += 0.4 * math.exp(-_far(d, near) / 4000);
      }
      if (beside && score >= last) score = last - 0.1 / (1 + score);
      if (score > (scores[d] ?? double.negativeInfinity)) scores[d] = score;
      if (!beside && text >= 1) last = math.min(last, score);
    }

    final nearest = near == null
        ? const <int, double>{}
        : _nearestOfKind(tokens, words, near, knownBias);
    for (final d in _seeds(words)) {
      if (nearest.containsKey(d)) continue;
      if (_text(d, words) case final text?) offer(d, text);
    }
    for (final MapEntry(key: d, value: score) in nearest.entries) {
      scores[d] = score + bias;
    }
    if (words.length > 1) {
      _nearNamed(words, (d, text) => offer(d, text, beside: true));
      if (last.isInfinite) _mostWords(words, offer, scores.isEmpty ? 0.5 : 0.6);
    }
    final hits = [
      for (final MapEntry(key: d, value: score) in scores.entries)
        PlaceHit(places[d], score),
    ]..sort((x, y) => y.score.compareTo(x.score));
    return hits.length > limit ? hits.sublist(0, limit) : hits;
  }

  /// "Farmacia", "bancos", "centro comercial": what is asked for is any of
  /// them, so how near it is counts for more than its name. What everybody
  /// knows still goes before what nobody does. Empty when [tokens] are not
  /// the words for a kind of place.
  Map<int, double> _nearestOfKind(
    List<String> tokens,
    List<_Word> words,
    LatLng near,
    double knownBias,
  ) {
    final ofKind = _kindOf(tokens);
    if (ofKind.isEmpty) return const {};
    bool named(int d) => words.every((w) {
      for (var k = _docOff[d]; k < _docOff[d] + _nameCount[d]; k++) {
        if (w.weight(_docTok[k] >> 2, _vocab) == 1) return true;
      }
      return false;
    });
    return {
      for (final d in {...ofKind, ..._seeds(words).where(named)})
        d: () {
          final far = _far(d, near);
          final known = places[d].kind == PlaceKind.landmark;
          // Far away, only how far tells them apart.
          final close = math.exp(-far / 4000);
          return 1.2 +
              (named(d) ? 0.1 * close : 0) +
              (known ? knownBias : 0) +
              // "Junto al hospital" is not a hospital.
              (ofKind.contains(d) ? 0 : -0.6) +
              _prior[d] / 100 * (known ? 0.35 : 0.1 * close) +
              0.4 * close +
              0.5 * math.exp(-far / 800);
        }(),
    };
  }

  /// The places of the kind that [tokens] say, if they say one.
  Set<int> _kindOf(List<String> tokens) {
    final all = {
      for (final said in oneAndMany(tokens))
        for (final kind in [said, ...?kindWords[said]]) ...?_ofKind[kind],
    };
    // A kind of three places is more of a name ("Golf").
    return all.length < 5 ? const {} : all;
  }

  /// Whether [tokens] are the words for a kind of place that is here.
  bool isKind(List<String> tokens) => _kindOf(tokens).isNotEmpty;

  double _far(int d, LatLng from) {
    final p = places[d].position;
    return quickMeters(from.latitude, from.longitude, p.latitude, p.longitude);
  }

  /// "Kywi Condado", "farmacia la floresta": what is wanted, then a known
  /// place it is near. Offers what is within [_around] of it or, when there
  /// is none, the closest three of the area.
  void _nearNamed(List<_Word> words, void Function(int d, double text) offer) {
    for (var k = 1; k < words.length; k++) {
      final where = _named(words.sublist(k));
      if (where.isEmpty) continue;
      final what = words.sublist(0, k);
      if (what.every((w) => typeWords.contains(w.q) || w.q.length < 3)) {
        continue; // "Plaza Foch" is not a square near Foch
      }
      final found = [
        for (final d in _seeds(what))
          if (!where.contains(d))
            if (_text(d, what) case final text? when text >= 1)
              if (where.map((a) => _far(d, places[a].position)).reduce(math.min)
                  case final m when m < 4 * _around)
                (d, m, text),
      ]..sort((x, y) => x.$2.compareTo(y.$2));
      if (found.isEmpty) continue;
      final close = found.first.$2 <= _around;
      for (final (d, m, text) in close ? found : found.take(3)) {
        if (close && m > _around) break;
        offer(d, text - 0.25 + 0.2 * math.exp(-m / 500));
      }
    }
  }

  static const _around = 1500.0;

  /// The best known places that [words] name in full, at most three.
  List<int> _named(List<_Word> words) {
    bool whole(List<int> name) {
      bool said(int t) => words.any((w) => w.weight(t, _vocab) > 0.8);
      return name.isNotEmpty &&
          name.every((t) => said(t) || typeWords.contains(_vocab[t])) &&
          words.every((w) => name.any((t) => w.weight(t, _vocab) > 0.8));
    }

    final out = [
      for (final d in _seeds(words))
        if (places[d].kind == PlaceKind.landmark)
          if (whole([
                for (var k = _docOff[d]; k < _docOff[d] + _nameCount[d]; k++)
                  _docTok[k] >> 2,
              ]) ||
              (_otherNames[d]?.any(whole) ?? false))
            d,
    ]..sort((a, b) => _prior[b].compareTo(_prior[a]));
    return out.length > 3 ? out.sublist(0, 3) : out;
  }

  /// Places that miss a word or two but have those that tell it apart:
  /// "Ecuavisa Quito" is Ecuavisa, and "Museo Interactivo de Ciencia MIC"
  /// needs no "MIC".
  /// [enough] is how much of what the words say it must have.
  void _mostWords(
    List<_Word> words,
    void Function(int d, double text) offer,
    double enough,
  ) {
    final missable = words.length > 3 ? 2 : 1;
    // A word says more the fewer places have it; what kind of place, little.
    final worth = [
      for (final w in words)
        math.log(places.length / (1 + _count(w))).clamp(0.5, 8.0) *
            (typeWords.contains(w.q) ? 0.2 : 1),
    ];
    final all = worth.reduce((a, b) => a + b);
    // Whoever misses so few has one of the rarest.
    final rarest = [...words]..sort((a, b) => _count(a).compareTo(_count(b)));
    final seeds = <int>{};
    for (final w in rarest.where((w) => _count(w) > 0).take(missable + 1)) {
      _addPlaces(w, seeds);
    }
    for (final d in seeds) {
      final has = [
        for (final (i, w) in words.indexed)
          if (_text(d, [w]) != null) i,
      ];
      if (has.isEmpty || has.length < words.length - missable) continue;
      final share = has.fold(0.0, (s, i) => s + worth[i]) / all;
      if (share < enough) continue;
      offer(d, _text(d, [for (final i in has) words[i]])! * share - 0.35);
    }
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
