import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/platform/home_widget.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../map/presentation/widgets/home_sheet.dart';
import '../../routing/application/route_query.dart';
import '../../routing/presentation/widgets/route_card.dart';
import '../application/departure_notices.dart';
import '../application/habits.dart';
import '../application/monthly_spend.dart';
import '../application/recurring_trips.dart';
import '../application/saved_places.dart';
import 'notice_permission.dart';

/// S9: Planner: saved places + recurring trips with suggested departure.
class PlannerScreen extends ConsumerWidget {
  const PlannerScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final places = ref.watch(savedPlacesProvider);
    final trips = ref.watch(recurringTripsProvider);
    final again = ref.watch(repeatedTripProvider);
    final missing = [
      for (final k in const [
        SavedPlaceKind.home,
        SavedPlaceKind.uni,
        SavedPlaceKind.work,
      ])
        if (!places.any((p) => p.kind == k)) k,
    ];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Mis viajes'),
        actions: [
          IconButton(
            tooltip: 'Ajustes',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/profile'),
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.go('/planner/trip/new'),
        icon: const Icon(Icons.add),
        label: const Text('Nuevo viaje'),
      ),
      body: ReadableWidth(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 96),
          children: [
            const SectionHeader('Lugares', first: true),
            for (final p in places)
              ListTile(
                leading: CircleAvatar(child: Icon(p.kind.icon)),
                title: NumText(p.label),
                subtitle: NumText(
                  p.place.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                onTap: () => context.push(prepareGoToPlace(ref, p.asPlace)),
                onLongPress: () => confirmDelete(
                  context,
                  title: '¿Eliminar «${p.label}»?',
                  message: 'Se quitará de tus lugares guardados.',
                  toast: 'Lugar eliminado',
                  onDelete: () =>
                      ref.read(savedPlacesProvider.notifier).remove(p.id),
                ),
                trailing: IconButton(
                  tooltip: 'Editar ${p.label}',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => context.go('/planner/place/${p.id}'),
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.gutter,
              ),
              child: Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final k in missing)
                    ActionChip(
                      avatar: Icon(k.icon),
                      label: Text(k.addLabel),
                      onPressed: () =>
                          context.go('/planner/place/new?kind=${k.name}'),
                    ),
                  ActionChip(
                    avatar: const Icon(Icons.add),
                    label: const Text('Otro lugar'),
                    onPressed: () =>
                        context.go('/planner/place/new?kind=other'),
                  ),
                ],
              ),
            ),
            const SectionHeader('Viajes de cada semana'),
            const NoticeProblem(),
            if (again != null) _RepeatedTrip(again.trip, again.times),
            if (trips.isEmpty && again == null)
              const EmptyState(
                icon: Icons.event_repeat,
                message: 'Guarda un viaje y te decimos a qué hora salir.',
              )
            else if (trips.isNotEmpty) ...[
              for (final t in trips) _TripCard(trip: t),
              const _MonthlySpend(),
              const _OnHomeScreen(),
            ],
          ],
        ),
      ),
    );
  }
}

/// A trip made again and again: saving it takes one tap and a look.
class _RepeatedTrip extends ConsumerWidget {
  const _RepeatedTrip(this.trip, this.times);

  final RecurringTrip trip;
  final int times;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tt = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.symmetric(
        horizontal: AppSpacing.gutter,
        vertical: AppSpacing.xs,
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NumText(
              '${trip.from.name} → ${trip.to.name}',
              style: tt.titleMedium,
            ),
            const SizedBox(height: 4),
            NumText(
              'Lo hiciste $times días en las últimas 4 semanas. Guárdalo y te '
              'decimos a qué hora salir.',
              style: tt.bodyMedium,
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.xs,
              children: [
                OutlinedButton(
                  onPressed: () => context.go('/planner/trip/suggested'),
                  child: const Text('Guardar viaje'),
                ),
                TextButton(
                  onPressed: () =>
                      ref.read(refusedTripsProvider.notifier).refuse(trip),
                  child: const Text('No, gracias'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _TripCard extends ConsumerWidget {
  const _TripCard({required this.trip});

  final RecurringTrip trip;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final suggestion = ref.watch(departureSuggestionProvider(trip));
    // Says it again as time goes by.
    ref.watch(screenTimeProvider);
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final s = suggestion.value;
    return Card(
      margin: const EdgeInsets.symmetric(
        horizontal: AppSpacing.gutter,
        vertical: AppSpacing.xs,
      ),
      child: InkWell(
        borderRadius: AppRadii.card,
        onTap: () => context.go('/planner/trip/${trip.id}'),
        onLongPress: () => confirmDelete(
          context,
          title: '¿Eliminar este viaje?',
          message:
              '${trip.from.name} → ${trip.to.name} dejará de aparecer en tus '
              'viajes frecuentes.',
          toast: 'Viaje eliminado',
          onDelete: () =>
              ref.read(recurringTripsProvider.notifier).remove(trip.id),
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NumText(
                '${trip.from.name} → ${trip.to.name}',
                style: tt.titleMedium,
              ),
              const SizedBox(height: 4),
              NumText(
                '${trip.daysLabel}, llegar a las ${Fmt.timeOfDay(trip.arriveBy)}',
                style: tt.bodyMedium!.copyWith(
                  fontFeatures: AppTypography.tabular,
                ),
              ),
              const SizedBox(height: AppSpacing.sm),
              suggestion.when(
                loading: () =>
                    Text('Calculando a qué hora salir…', style: tt.bodyMedium),
                error: (_, _) => Text(
                  'No pudimos calcular la ruta de este viaje.',
                  style: tt.bodyMedium!.copyWith(color: cs.error),
                ),
                data: (s) => s == null
                    ? Text(
                        'Sin ruta disponible para este viaje.',
                        style: tt.bodyMedium,
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          NumText(
                            departureLabel(
                              s.leaveAt,
                              ref.watch(clockProvider)(),
                            ),
                            style: tt.titleLarge!.copyWith(
                              color: cs.primary,
                              fontFeatures: AppTypography.tabular,
                            ),
                          ),
                          const SizedBox(height: 4),
                          ItineraryBadges(itinerary: s.itinerary),
                        ],
                      ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Wrap(
                spacing: AppSpacing.sm,
                runSpacing: AppSpacing.xs,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton(
                    onPressed: s == null
                        ? null
                        : () => context.push(
                            RouteQuery(
                              origin: trip.from,
                              destination: trip.to,
                              departAt:
                                  s.leaveAt.isAfter(ref.read(clockProvider)())
                                  ? s.leaveAt
                                  : null,
                              sort: trip.criterion,
                            ).location(),
                          ),
                    child: const Text('Ver ruta'),
                  ),
                  if (ref.watch(departureNoticesProvider).supported)
                    MergeSemantics(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('Aviso', style: tt.bodyLarge),
                          Switch.adaptive(
                            value: trip.notify,
                            onChanged: (v) async {
                              if (v && !await allowNotices(context, ref)) {
                                return;
                              }
                              if (!context.mounted) return;
                              ref
                                  .read(recurringTripsProvider.notifier)
                                  .upsert(trip.copyWith(notify: v));
                            },
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Offers the widget with the next departure until it is on the home screen.
class _OnHomeScreen extends ConsumerWidget {
  const _OnHomeScreen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!(ref.watch(canPinWidgetProvider).value ?? false)) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter + AppSpacing.xs,
        AppSpacing.sm,
        AppSpacing.gutter,
        0,
      ),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: TextButton.icon(
          icon: const Icon(Icons.add_to_home_screen),
          label: const Text('Ver la próxima salida en el inicio'),
          onPressed: () async {
            final messenger = ScaffoldMessenger.of(context);
            await pinWidget();
            // Some phones forbid it without a word. When it goes well, the
            // question of the system is already on top.
            await Future<void>.delayed(const Duration(milliseconds: 1500));
            if (WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed) {
              return;
            }
            messenger
              ..hideCurrentSnackBar()
              ..showSnackBar(
                const SnackBar(
                  content: Text(
                    'Mantén pulsada la pantalla de inicio y busca MuéveteUIO '
                    'en Widgets.',
                  ),
                ),
              );
          },
        ),
      ),
    );
  }
}

/// The bill under the trips: what they add up to in a month, and what they
/// will once the published fares start.
class _MonthlySpend extends ConsumerWidget {
  const _MonthlySpend();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final spend = ref.watch(monthlySpendProvider).value;
    // Walking everywhere costs nothing: no bill.
    if (spend == null || (spend.now == 0 && spend.next == null)) {
      return const SizedBox.shrink();
    }
    final tt = Theme.of(context).textTheme;
    Widget row(String label, double amount, TextStyle style) {
      // To the nearest ten cents: it is an average month.
      final value = (amount * 10).round() / 10;
      return Semantics(
        container: true,
        label: '$label, unos ${Fmt.moneySpoken(value)}',
        excludeSemantics: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          child: Row(
            children: [
              Expanded(child: NumText(label, style: tt.bodyLarge)),
              const SizedBox(width: AppSpacing.md),
              NumText('~${Fmt.money(value)}', style: style),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.gutter + AppSpacing.lg,
        AppSpacing.md,
        AppSpacing.gutter + AppSpacing.lg,
        0,
      ),
      child: Column(
        children: [
          row('Pasajes al mes', spend.now, tt.titleLarge!),
          if (spend.next case final next?)
            row(
              'Desde el ${Fmt.dayMonth(next.from)}',
              next.amount,
              tt.titleLarge!,
            ),
        ],
      ),
    );
  }
}
