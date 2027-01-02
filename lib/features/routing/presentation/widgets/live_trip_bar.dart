import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../tracking/application/live_trip.dart';
import '../../application/walk_words.dart';
import 'itinerary_map.dart';

/// The trip going on, under every tab: what to do now, and the way back to it.
/// Takes no room without one.
class LiveTripBar extends ConsumerWidget {
  const LiveTripBar({super.key, this.lowest = false});

  /// Nothing below it: it keeps clear of the system's gestures.
  final bool lowest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trip = ref.watch(liveTripProvider);
    if (trip == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return ListenableBuilder(
      listenable: trip,
      builder: (context, _) {
        final now = trip.instruction;
        final getOff = now.alightNext;
        final fg = getOff ? cs.onSecondaryContainer : cs.onPrimaryContainer;
        final turn = now.turn;
        // A corner without how far it is would be turned at too soon.
        final detail = getOff || turn != null || trip.early
            ? now.subtitle
            : trip.arrivalText;
        final step = trip.follower.current;
        return Semantics(
          button: true,
          liveRegion: getOff,
          label: 'Viaje en curso. ${now.title}. $detail',
          excludeSemantics: true,
          onTap: () => context.push('/trip'),
          child: Material(
            color: getOff ? cs.secondaryContainer : cs.primaryContainer,
            child: InkWell(
              onTap: () => context.push('/trip'),
              child: SafeArea(
                top: false,
                left: false,
                right: lowest,
                bottom: lowest,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.gutter,
                    vertical: AppSpacing.sm,
                  ),
                  child: Row(
                    children: [
                      if (getOff)
                        Icon(
                          Icons.notifications_active,
                          color: fg,
                          size: AppSizes.iconLg,
                        )
                      else if (trip.early)
                        Icon(Icons.schedule, color: fg, size: AppSizes.iconLg)
                      else if (turn != null)
                        Icon(walkIcon(turn), color: fg, size: AppSizes.iconLg)
                      else if (step != null)
                        ModeIconCircle(
                          style: legStyle(
                            context,
                            trip.itinerary.legs[step.legIndex],
                          ),
                        )
                      else
                        Icon(Icons.flag, color: fg, size: AppSizes.iconLg),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            NumText(
                              now.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tt.titleMedium!.copyWith(color: fg),
                            ),
                            NumText(
                              detail,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tt.bodyMedium!.copyWith(color: fg),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      Icon(Icons.keyboard_arrow_up, color: fg),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
