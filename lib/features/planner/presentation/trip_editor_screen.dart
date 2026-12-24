import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/platform/native_toast.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../routing/application/places.dart';
import '../../routing/application/route_query.dart';
import '../../routing/domain/routing.dart';
import '../application/departure_notices.dart';
import '../application/habits.dart';
import '../application/planner_rules.dart';
import '../application/recurring_trips.dart';
import '../application/saved_places.dart';
import 'notice_permission.dart';
import 'place_editor_screen.dart';

/// `/planner/trip/:id`: create or edit a recurring trip.
class TripEditorScreen extends ConsumerStatefulWidget {
  const TripEditorScreen({super.key, required this.tripId});

  /// `new` to create, `suggested` to start from the trip the app has seen
  /// again and again.
  final String tripId;

  @override
  ConsumerState<TripEditorScreen> createState() => _TripEditorScreenState();
}

class _TripEditorScreenState extends ConsumerState<TripEditorScreen> {
  late final RecurringTrip? _existing = ref
      .read(recurringTripsProvider.notifier)
      .byId(widget.tripId);
  late final RecurringTrip? _start = widget.tripId == 'suggested'
      ? ref.read(repeatedTripProvider)?.trip
      : _existing;
  late Place? _from = _start?.from ?? _savedOf(SavedPlaceKind.home);
  late Place? _to = _start?.to ?? _savedOf(SavedPlaceKind.uni);
  late Set<int> _days = {
    ...(_start?.days ?? const {1, 2, 3, 4, 5}),
  };
  late TimeOfDay _arrive =
      _start?.arriveBy ?? const TimeOfDay(hour: 8, minute: 0);
  late RouteCriterion? _criterion = _existing?.criterion;
  late bool _notify = _existing?.notify ?? false;

  Place? _savedOf(SavedPlaceKind k) {
    for (final p in ref.read(savedPlacesProvider)) {
      if (p.kind == k) return p.asPlace;
    }
    return null;
  }

  /// Errors show only after the first save attempt.
  bool _submitted = false;
  bool _dirty = false;

  /// Applies a form change and marks the form as edited.
  void _edit(VoidCallback change) => setState(() {
    change();
    _dirty = true;
  });

  ({String? places, String? days, String? time, String? duplicate}) _errors() =>
      (
        places: PlannerRules.tripPlaces(_from, _to),
        days: PlannerRules.tripDays(_days),
        time: PlannerRules.tripArrival(_arrive),
        duplicate: PlannerRules.tripDuplicate(
          from: _from,
          to: _to,
          days: _days,
          arriveBy: _arrive,
          others: [
            for (final t in ref.read(recurringTripsProvider))
              if (t.id != _existing?.id) t,
          ],
        ),
      );

  void _save() {
    final e = _errors();
    if (e.places != null ||
        e.days != null ||
        e.time != null ||
        e.duplicate != null) {
      setState(() => _submitted = true);
      return;
    }
    ref
        .read(recurringTripsProvider.notifier)
        .upsert(
          RecurringTrip(
            id: _existing?.id ?? 't${DateTime.now().microsecondsSinceEpoch}',
            from: _from!.kind == PlaceKind.currentLocation
                ? Place.point(_from!.position, name: 'Punto de salida')
                : _from!,
            to: _to!,
            days: _days,
            arriveBy: _arrive,
            criterion: _criterion,
            notify: _notify,
          ),
        );
    showNativeToast(
      _existing == null ? 'Viaje frecuente creado' : 'Viaje actualizado',
    );
    _close();
  }

  void _close() => context.canPop() ? context.pop() : context.go('/planner');

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final e = _submitted ? _errors() : null;
    Widget error(String? msg) => msg == null
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: AppSpacing.xs),
            child: NumText(msg, style: tt.bodySmall!.copyWith(color: cs.error)),
          );
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await confirmDiscard(context) && mounted) _close();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _existing == null ? 'Nuevo viaje frecuente' : 'Editar viaje',
          ),
          actions: [
            if (_existing != null)
              IconButton(
                tooltip: 'Eliminar viaje',
                icon: const Icon(Icons.delete_outline),
                onPressed: () async {
                  final deleted = await confirmDelete(
                    context,
                    title: '¿Eliminar este viaje?',
                    message:
                        '${_existing.from.name} → ${_existing.to.name} dejará de '
                        'aparecer en tus viajes frecuentes.',
                    toast: 'Viaje eliminado',
                    onDelete: () => ref
                        .read(recurringTripsProvider.notifier)
                        .remove(_existing.id),
                  );
                  if (deleted && mounted) _close();
                },
              ),
          ],
        ),
        body: ReadableWidth(
          child: ListView(
            padding: const EdgeInsets.all(AppSpacing.gutter),
            children: [
              PlaceField(
                label: 'Desde',
                value: _from,
                onChanged: (p) => _edit(() => _from = p),
              ),
              const SizedBox(height: AppSpacing.md),
              PlaceField(
                label: 'Hasta',
                value: _to,
                allowCurrentLocation: false,
                onChanged: (p) => _edit(() => _to = p),
              ),
              error(e?.places),
              const SizedBox(height: AppSpacing.lg),
              Text('Días', style: tt.titleSmall),
              const SizedBox(height: AppSpacing.xs),
              _DayRow(
                days: _days,
                onToggled: (d, on) => _edit(() {
                  _days = {..._days};
                  on ? _days.add(d) : _days.remove(d);
                }),
              ),
              error(e?.days),
              const SizedBox(height: AppSpacing.lg),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.schedule),
                title: const Text('Llegar a las'),
                trailing: NumText(
                  Fmt.timeOfDay(_arrive),
                  style: tt.titleLarge!.copyWith(
                    fontFeatures: AppTypography.tabular,
                  ),
                ),
                onTap: () async {
                  final t = await showTimePicker(
                    context: context,
                    initialTime: _arrive,
                    confirmText: 'Aceptar',
                  );
                  if (t != null && mounted) _edit(() => _arrive = t);
                },
              ),
              error(e?.time),
              const SizedBox(height: AppSpacing.sm),
              Text('Preferir', style: tt.titleSmall),
              const SizedBox(height: AppSpacing.xs),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final c in RouteCriterion.values)
                    ChoiceChip(
                      label: Text(c.uiLabel),
                      selected: _criterion == c,
                      onSelected: (on) =>
                          _edit(() => _criterion = on ? c : null),
                    ),
                ],
              ),
              if (ref.watch(departureNoticesProvider).supported)
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: _notify,
                  onChanged: (v) async {
                    if (v && !await allowNotices(context, ref)) return;
                    if (mounted) _edit(() => _notify = v);
                  },
                  title: const Text('Aviso antes de salir'),
                  subtitle: NumText(
                    '${kNoticeLead.inMinutes} min antes de la hora de salir.',
                  ),
                ),
              error(e?.duplicate),
              const SizedBox(height: AppSpacing.lg),
              FilledButton(
                onPressed: _save,
                child: Text(
                  _existing == null ? 'Guardar viaje' : 'Guardar cambios',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The week in one row, whatever the text size: seven equal keys, as on a
/// calendar. A day alone on a second line reads as something else.
class _DayRow extends StatelessWidget {
  const _DayRow({required this.days, required this.onToggled});

  final Set<int> days;
  final void Function(int day, bool on) onToggled;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 420),
      child: Row(
        spacing: AppSpacing.xs,
        children: [
          for (var d = 1; d <= 7; d++)
            Expanded(
              child: Semantics(
                label: kDayNames[d - 1],
                excludeSemantics: true,
                selected: days.contains(d),
                button: true,
                onTap: () => onToggled(d, !days.contains(d)),
                child: FilterChip(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                  labelPadding: EdgeInsets.zero,
                  label: SizedBox(
                    width: double.infinity,
                    child: Text(
                      kDayLetters[d - 1],
                      textAlign: TextAlign.center,
                      softWrap: false,
                    ),
                  ),
                  showCheckmark: false,
                  selected: days.contains(d),
                  onSelected: (on) => onToggled(d, on),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}
