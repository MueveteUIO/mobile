import 'dart:math' as math;

import '../../../data/models/models.dart';

/// Result of [FarePolicy.board].
typedef BoardingFare = ({double cost, int group, double paidInGroup});

/// Fare rules used by the planner, including fare integration.
///
/// Integration is **pairwise** (as declared by `integratesWith` in the
/// dataset) and *not* transitive: Trolebús ↔ Ecovía ↔ alimentador are
/// integrated, and corredor ↔ alimentador are integrated, but that does not
/// make Trolebús ↔ corredor free. The rider state ([BoardingFare.group]) is a
/// bitmask of the modes that can still be boarded with a differential
/// transfer (−1 = none). Integrated transfers pay only the difference with
/// what was already paid (free when fares are equal). Integration is lost
/// after walking more than [maxIntegrationWalkMeters] between vehicles.
class FarePolicy {
  /// Creates a policy. [integrationGroups] declares sets of modes that are
  /// all pairwise integrated; [links] declares individual (symmetric) pairs.
  const FarePolicy({
    this.integrationGroups = const [],
    this.links = const {},
    this.maxIntegrationWalkMeters = 300,
    this.payDifference = true,
    this.defaultFare = const Fare(
      mode: TransitMode.busUrbano,
      full: 0.35,
      reduced: 0.17,
    ),
  });

  /// No integration at all: every boarding pays the full mode fare.
  static const FarePolicy none = FarePolicy();

  /// Builds the integration pairs from the dataset fares.
  ///
  /// Uses `integratesWith` when it is non-empty; otherwise a heuristic over
  /// `notes` ([modesIntegratedByNotes]). [integrationGroups] holds the
  /// connected components (informative, see [groupOf]).
  factory FarePolicy.fromFares(
    List<Fare> fares, {
    double maxIntegrationWalkMeters = 300,
  }) {
    final links = <TransitMode, Set<TransitMode>>{};
    for (final fare in fares) {
      final declared = fare.integratesWith.isNotEmpty
          ? fare.integratesWith.toSet()
          : modesIntegratedByNotes(fare);
      for (final m in declared) {
        if (m == fare.mode || m == TransitMode.other) continue;
        (links[fare.mode] ??= {}).add(m);
        (links[m] ??= {}).add(fare.mode);
      }
    }

    // Connected components (only used by [groupOf]).
    final seen = <TransitMode>{};
    final groups = <Set<TransitMode>>[];
    for (final start in links.keys) {
      if (seen.contains(start)) continue;
      final comp = <TransitMode>{};
      final stack = [start];
      while (stack.isNotEmpty) {
        final m = stack.removeLast();
        if (!comp.add(m)) continue;
        stack.addAll(links[m] ?? const {});
      }
      seen.addAll(comp);
      if (comp.length > 1) groups.add(comp);
    }
    return FarePolicy(
      links: links,
      integrationGroups: groups,
      maxIntegrationWalkMeters: maxIntegrationWalkMeters,
    );
  }

  /// Modes that [fare]'s notes declare as integrated with its mode.
  ///
  /// The notes are split into clauses (`.` `;` line breaks); a clause
  /// counts only if it mentions integration / a free transfer and is not
  /// negated (*sin/no integración*, *se paga aparte*, *no incluida*…), so
  /// "Transbordo gratis con Ecovía; el Metro se paga aparte" links only the
  /// Ecovía.
  static Set<TransitMode> modesIntegratedByNotes(Fare fare) {
    final notes = _normalize(fare.notes ?? '');
    if (notes.isEmpty) return const {};
    final positive = RegExp(
      r'integra|transbordo (gratuito|gratis|sin costo)|sin costo adicional|'
      r'gratis|gratuit|incluid',
    );
    final negative = RegExp(
      r'(sin|no hay|no existe|no tiene|no)\s+(\w+\s+)?integra|aparte|'
      r'no (esta |estan )?incluid|integration: none',
    );
    const aliases = {
      TransitMode.metro: ['metro'],
      TransitMode.trolebus: ['trole'],
      TransitMode.ecovia: ['ecovia'],
      TransitMode.corredor: ['corredor', 'sur oriental', 'sur occidental'],
      TransitMode.alimentador: ['alimentador'],
      TransitMode.busUrbano: ['bus urbano', 'buses urbanos'],
      TransitMode.interparroquial: ['interparroquial'],
    };
    final out = <TransitMode>{};
    for (final clause in notes.split(RegExp(r'[.;\n]'))) {
      if (!positive.hasMatch(clause) || negative.hasMatch(clause)) continue;
      for (final e in aliases.entries) {
        if (e.value.any(clause.contains)) out.add(e.key);
      }
    }
    out.remove(fare.mode);
    return out;
  }

  static String _normalize(String s) {
    const from = 'áéíóúüñ';
    const to = 'aeiouun';
    final lower = s.toLowerCase();
    final b = StringBuffer();
    for (final ch in lower.split('')) {
      final i = from.indexOf(ch);
      b.write(i >= 0 ? to[i] : ch);
    }
    return b.toString();
  }

  /// Sets of modes that are all pairwise integrated (manual configuration),
  /// or — when built with [FarePolicy.fromFares] — the connected components
  /// of [links].
  final List<Set<TransitMode>> integrationGroups;

  /// Symmetric integration pairs: mode → modes reachable with a
  /// differential transfer.
  final Map<TransitMode, Set<TransitMode>> links;

  /// Maximum walk between vehicles keeping integration (meters).
  final double maxIntegrationWalkMeters;

  /// If true integrated transfers pay the fare difference; if false, free.
  final bool payDifference;

  /// Fare used when the dataset has none for a mode.
  final Fare defaultFare;

  /// Index of the integration component of [mode] in [integrationGroups],
  /// or −1 when the mode has no integration at all.
  int groupOf(TransitMode mode) {
    for (var i = 0; i < integrationGroups.length; i++) {
      if (integrationGroups[i].contains(mode)) return i;
    }
    return -1;
  }

  /// Modes integrated with [mode], including itself (empty if none).
  Set<TransitMode> partnersOf(TransitMode mode) {
    final out = <TransitMode>{...?links[mode]};
    if (links.isEmpty) {
      for (final g in integrationGroups) {
        if (g.contains(mode)) out.addAll(g);
      }
    }
    if (out.isEmpty) return const {};
    return out..add(mode);
  }

  static int _bit(TransitMode m) => 1 << m.index;

  /// Fare to pay when boarding [mode] given the rider's current integration
  /// state ([currentGroup] bitmask, [paidInGroup]); returns the new state.
  BoardingFare board({
    required TransitMode mode,
    required Fare? fare,
    required bool reducedFare,
    int currentGroup = -1,
    double paidInGroup = 0,
  }) {
    final price = (fare ?? defaultFare).price(reducedFare: reducedFare);
    final partners = partnersOf(mode);
    if (partners.isEmpty) return (cost: price, group: -1, paidInGroup: price);
    final mask = partners.fold(0, (a, m) => a | _bit(m));
    if (currentGroup > 0 && currentGroup & _bit(mode) != 0) {
      final cost = payDifference ? math.max(0.0, price - paidInGroup) : 0.0;
      return (
        cost: cost,
        group: currentGroup & mask,
        paidInGroup: math.max(paidInGroup, price),
      );
    }
    return (cost: price, group: mask, paidInGroup: price);
  }
}
