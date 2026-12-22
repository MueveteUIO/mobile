import 'package:flutter/material.dart';

import '../../../core/geo/geo_utils.dart';
import '../../../core/widgets/formatters.dart';
import '../../routing/application/places.dart';
import 'recurring_trips.dart';
import 'saved_places.dart';

/// Business rules of the planner CRUD (saved places and recurring trips).
///
/// Each check returns the message to show under the field, or `null` when
/// the value is valid. Kept free of widgets so tests can cover every rule.
abstract final class PlannerRules {
  static const maxLabelLength = 30;

  /// Two points closer than this count as the same place.
  static const samePlaceMeters = 150.0;

  /// Arrivals must fall inside the hours the network runs at full service.
  static const earliestArrival = TimeOfDay(hour: 6, minute: 0);
  static const latestArrival = TimeOfDay(hour: 22, minute: 0);

  static String _norm(String s) => s.trim().toLowerCase();

  static bool _near(Place a, Place b) =>
      GeoUtils.haversine(a.position, b.position) < samePlaceMeters;

  /// [others] are the saved places except the one being edited.
  static String? placeLabel(String raw, List<SavedPlace> others) {
    final label = raw.trim();
    if (label.isEmpty) return 'Escribe un nombre para el lugar.';
    if (label.length > maxLabelLength) {
      return 'Máximo $maxLabelLength caracteres.';
    }
    for (final p in others) {
      if (_norm(p.label) == _norm(label)) {
        return 'Ya tienes un lugar llamado «${p.label}».';
      }
    }
    return null;
  }

  /// Casa, U and Trabajo are unique; "Lugar" can repeat.
  static String? placeKind(SavedPlaceKind kind, List<SavedPlace> others) {
    if (kind == SavedPlaceKind.other) return null;
    for (final p in others) {
      if (p.kind == kind) {
        return 'Ya guardaste tu ${kind.defaultLabel} («${p.label}»). '
            'Edítala o elige otro tipo.';
      }
    }
    return null;
  }

  static String? placeLocation(Place? place, List<SavedPlace> others) {
    if (place == null) return 'Elige la ubicación del lugar.';
    for (final p in others) {
      if (_near(p.place, place)) {
        return 'Esta ubicación ya está guardada como «${p.label}».';
      }
    }
    return null;
  }

  static String? tripPlaces(Place? from, Place? to) {
    if (from == null || to == null) return 'Elige el origen y el destino.';
    if (_near(from, to)) {
      return 'El origen y el destino no pueden ser el mismo lugar.';
    }
    return null;
  }

  static String? tripDays(Set<int> days) =>
      days.isEmpty ? 'Elige al menos un día.' : null;

  static int _min(TimeOfDay t) => t.hour * 60 + t.minute;

  static String? tripArrival(TimeOfDay t) {
    if (_min(t) < _min(earliestArrival) || _min(t) > _min(latestArrival)) {
      return 'Elige una hora entre ${Fmt.timeOfDay(earliestArrival)} y '
          '${Fmt.timeOfDay(latestArrival)}, cuando hay servicio completo.';
    }
    return null;
  }

  /// Same origin, destination and time on at least one shared day.
  /// [others] are the trips except the one being edited.
  static String? tripDuplicate({
    required Place? from,
    required Place? to,
    required Set<int> days,
    required TimeOfDay arriveBy,
    required List<RecurringTrip> others,
  }) {
    if (from == null || to == null) return null;
    for (final t in others) {
      if (_near(t.from, from) &&
          _near(t.to, to) &&
          _min(t.arriveBy) == _min(arriveBy) &&
          t.days.any(days.contains)) {
        return 'Ya tienes este viaje a las ${Fmt.timeOfDay(arriveBy)} '
            '(${t.daysLabel}).';
      }
    }
    return null;
  }
}

/// Asks whether to leave a form with unsaved changes. Returns true to leave.
Future<bool> confirmDiscard(BuildContext context) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('¿Descartar los cambios?'),
      content: const Text(
        'Lo que cambiaste en este formulario no se guardará.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Seguir editando'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Descartar'),
        ),
      ],
    ),
  );
  return ok == true;
}
