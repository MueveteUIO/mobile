import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../../core/widgets/formatters.dart';

final _nonAlnum = RegExp('[^a-z0-9]+');

/// Words that carry no meaning in a Quito place name or address ("Avenida
/// 10 de Agosto" and "10 agosto" must meet).
const stopwords = {
  'de', 'del', 'la', 'las', 'el', 'los', 'lo', 'y', 'e', 'en', 'a', 'al', //
  'avenida', 'av', 'avda', 'ave', 'calle', 'cll',
};

/// Abbreviations and spelled-out numbers riders type, folded to one form on
/// both sides of the index ("cc" = "centro comercial", "diez" = "10").
const _synonyms = <String, List<String>>{
  'cc': ['centro', 'comercial'],
  'edif': ['edificio'],
  'edf': ['edificio'],
  'urb': ['urbanizacion'],
  'conj': ['conjunto'],
  'cdla': ['ciudadela'],
  'esc': ['escuela'],
  'ccomercial': ['centro', 'comercial'],
  'sto': ['santo'],
  'sta': ['santa'],
  'gral': ['general'],
  'dr': ['doctor'],
  'dra': ['doctora'],
  'univ': ['universidad'],
  'hosp': ['hospital'],
  'pque': ['parque'],
  'bulevar': ['boulevard'],
  'blvd': ['boulevard'],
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

/// Words that say what a place is, not which one: "Edificio Citimed" and
/// "Citimed" are the same, and everything here is in Quito.
const typeWords = {
  'edificio', 'torre', 'torres', 'centro', 'comercial', 'conjunto', //
  'residencial', 'urbanizacion', 'barrio', 'sector', 'parroquia',
  'sucursal', 'sede', 'local', 'agencia', 'matriz', 'mall', 'shopping',
  'plaza', 'parque', 'quito', 'terminal', 'terrestre', 'estacion',
};

/// Everyday words for a kind of place, and the kinds that they mean.
const kindWords = <String, List<String>>{
  // Banks have one at the door.
  'cajero': ['banco'],
  'cajero automatico': ['cajero', 'banco'],
  'atm': ['cajero', 'banco'],
  'bano': ['bano publico'],
  'bomba': ['gasolinera'],
  'bomba gasolina': ['gasolinera'],
  'gasolina': ['gasolinera'],
  'estacion servicio': ['gasolinera'],
  'cafe': ['cafeteria'],
  'comida china': ['chifa'],
  'doctor': ['centro medico', 'clinica'],
  'medico': ['centro medico', 'clinica'],
  'odontologo': ['odontologia', 'dentista'],
  'dentista': ['odontologia'],
  'subcentro': ['centro salud'],
  'subcentro salud': ['centro salud'],
  'estacionamiento': ['parqueadero'],
  'garaje': ['parqueadero'],
  'gym': ['gimnasio'],
  'mecanico': ['taller automotriz'],
  'mecanica': ['taller automotriz'],
  'salon belleza': ['peluqueria'],
  'super': ['supermercado'],
  'trole': ['trolebus'],
  'upc': ['policia'],
  'veterinario': ['veterinaria'],
};

/// Index-side tokens: accent-free, lower case, stopwords dropped, synonyms
/// folded.
List<String> searchTokens(String s) {
  final out = <String>[];
  final plain = normalizeForSearch(s)
      // "McDonald's" and "mcdonalds"; "C.C." and "cc".
      .replaceAll(RegExp("['’`´]"), '')
      .replaceAll(RegExp(r'\bc\. ?c\b\.?'), 'cc');
  for (final w in plain.split(_nonAlnum)) {
    if (w.isEmpty || stopwords.contains(w)) continue;
    out.addAll(_synonyms[w] ?? [w]);
  }
  return out;
}

/// Query-side tokens: as [searchTokens], deduplicated; a query made only of
/// stopwords ("la y") keeps them, to reach names made only of them.
List<String> queryTokens(String q) {
  final t = searchTokens(q).toSet().toList();
  return t.isNotEmpty ? t : rawWords(q);
}

/// The ways to write [words] with each one in singular or plural: a kind of
/// place is "Banco" in one list, "Abarrotes" in another, and riders write
/// either. None for more than three words.
Iterable<String> oneAndMany(List<String> words) {
  if (words.isEmpty || words.length > 3) return const [];
  Iterable<String> forms(String w) => {
    w,
    '${w}s',
    '${w}es',
    if (w.length > 3 && w.endsWith('s')) w.substring(0, w.length - 1),
    if (w.length > 4 && w.endsWith('es')) w.substring(0, w.length - 2),
  };
  return words
      .skip(1)
      .fold(
        forms(words.first),
        (said, w) => [
          for (final s in said)
            for (final f in forms(w)) '$s $f',
        ],
      );
}

/// Every word, stopwords included: names like "La Y" are nothing else.
List<String> rawWords(String s) =>
    normalizeForSearch(s).split(_nonAlnum)..removeWhere((w) => w.isEmpty);

/// Optimal-string-alignment distance from [q] to the closest *prefix* of
/// [v] (so a half-typed word still matches), or `k + 1` when above [k].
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
int maxEdits(int len) => len < 4 ? 0 : (len < 8 ? 1 : 2);
