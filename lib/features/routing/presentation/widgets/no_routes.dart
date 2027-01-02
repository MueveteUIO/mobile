import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/clock.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../reports/presentation/correction_widgets.dart';
import '../../application/places.dart';
import '../../application/route_query.dart';
import '../../application/way_back.dart';
import '../../domain/routing.dart';

/// No way to go: why, and the nearest one there is, in time or in place.
class NoRoutes extends ConsumerWidget {
  const NoRoutes({super.key, required this.query});

  final RouteQuery query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final gap = ref.watch(serviceGapProvider(query.base));
    // It takes no longer than a blink: a wheel would only flash.
    if (gap.isLoading) return const SizedBox(height: 240);
    final now = ref.watch(clockProvider)();
    void open(RouteQuery q) => context.pushReplacement(q.location());
    // Nobody is sent on a long walk, but who is stranded may want one.
    final walk = ref.watch(longerWalkProvider(query.base)).value;
    final other = walk == null
        ? null
        : 'Caminar ${walk.inMinutes} min a un bus';
    void walkMore() => open(query.walkingMore());

    switch (gap.value) {
      case ServiceGap(far: FarEnd(stop: null, :final arriving)):
        return EmptyState(
          icon: Icons.directions_bus_outlined,
          title: arriving
              ? 'Ese lugar queda lejos de Quito'
              : 'El punto de partida queda lejos de Quito',
          message: 'MuéveteUIO conoce los buses de Quito y sus valles.',
          actionLabel: 'Cambiar la búsqueda',
          onAction: () => context.pop(),
        );
      case ServiceGap(far: final far?):
        final stop = Place.stop(far.stop!);
        return EmptyState(
          icon: Icons.directions_bus_outlined,
          title: far.arriving
              ? 'No conocemos buses hasta allá'
              : 'No conocemos buses desde ahí',
          message:
              'La parada más cercana es ${stop.name} y queda a '
              '${Fmt.distance(far.meters)} en línea recta.',
          actionLabel: far.arriving
              ? 'Ver rutas hasta esa parada'
              : 'Ver rutas desde esa parada',
          onAction: () => open(
            RouteQuery(
              origin: far.arriving ? query.origin : stop,
              destination: far.arriving ? stop : query.destination,
              departAt: query.departAt,
              sort: query.sort,
              avoid: query.avoid,
            ),
          ),
        );
      case ServiceGap(:final last, next: final next?):
        final from = query.departAt ?? now;
        final sameDay = serviceDay(next) == serviceDay(from);
        final then = query.departAt == null ? 'A esta hora' : 'A esa hora';
        final day = query.departAt == null ? 'Hoy' : 'Ese día';
        final back = 'buses ${Fmt.when(next, now)}, más o menos.';
        // While the last one is still to come, it is what they are after.
        final catchable = last != null && last.isAfter(now);
        final offer = catchable ? last : next;
        final hour = 'las ${Fmt.time(offer)}';
        return EmptyState(
          icon: Icons.bedtime_outlined,
          title: switch (last) {
            _? => '$then ya no hay buses hasta allá',
            _ when sameDay => '$then todavía no hay buses hasta allá',
            _ => '$day no hay buses hasta allá',
          },
          message: switch (last) {
            final last? =>
              '${catchable ? 'Hay' : 'Había'} que salir antes de las '
                  '${Fmt.time(last)}. Vuelve a haber $back',
            _ when sameDay => 'Empieza a haber $back',
            _ => 'Vuelve a haber $back',
          },
          actionLabel: DateUtils.isSameDay(offer, now)
              ? 'Salir a $hour'
              : 'Salir ${Fmt.when(offer, now)}',
          onAction: () => open(query.leavingAt(offer)),
          otherLabel: other,
          onOther: walkMore,
        );
      case _ when other != null:
        return EmptyState(
          title: 'Ningún bus te deja cerca',
          message:
              'El más conveniente pide una caminata de ${walk!.inMinutes} '
              'minutos.',
          actionLabel: 'Ver esa ruta',
          onAction: walkMore,
        );
      case _:
        return EmptyState(
          title: 'No encontramos cómo llegar en bus',
          message: query.avoid.isEmpty
              ? 'Ningún recorrido de los que conocemos une estos dos lugares.'
              : 'Sin esa línea no conocemos otra forma de ir.',
          actionLabel: 'Cambiar la búsqueda',
          onAction: () => context.pop(),
          otherLabel: 'Avisar que falta una ruta',
          onOther: () => showMissingRouteSheet(context),
        );
    }
  }
}
