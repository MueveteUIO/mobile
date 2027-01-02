import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/providers.dart';
import '../../map/application/location_controller.dart';
import '../../map/presentation/widgets/stop_sheet.dart';
import 'widgets/line_shape_map.dart';

/// The way of a line on the whole screen: to follow it street by street and
/// touch its stops.
class LineMapScreen extends ConsumerStatefulWidget {
  const LineMapScreen({super.key, required this.lineId, this.back = false});

  /// Address of the map of [line], on its way out or [back].
  static String location(TransitLine line, bool back) =>
      '/lines/${Uri.encodeComponent(line.id)}/map${back ? '?back=1' : ''}';

  final String lineId;
  final bool back;

  @override
  ConsumerState<LineMapScreen> createState() => _LineMapScreenState();
}

class _LineMapScreenState extends ConsumerState<LineMapScreen> {
  late bool _back = widget.back;

  @override
  Widget build(BuildContext context) {
    final network = ref.watch(transitNetworkProvider).value;
    final line = network?.lineById[widget.lineId];
    if (network == null || line == null) return Scaffold(appBar: AppBar());
    final cs = Theme.of(context).colorScheme;
    final turns = !line.oneWay && network.stopsOf(line).length > 1;
    final guessed = _back && guessedReturn(line);
    return Scaffold(
      appBar: AppBar(titleSpacing: 0, title: LineTitle(line)),
      body: Stack(
        children: [
          Positioned.fill(
            child: LineShapeMap(
              line: line,
              network: network,
              back: _back,
              interactive: true,
              padding: EdgeInsets.fromLTRB(40, 40, 40, turns ? 128 : 48),
              covered: EdgeInsets.only(bottom: turns ? 96 : 0),
              rider: ref.watch(
                locationControllerProvider.select((s) => s.position),
              ),
              onStopTap: (stop) => showStopSheet(context, stop),
            ),
          ),
          if (turns)
            Positioned(
              left: AppSpacing.gutter,
              right: AppSpacing.gutter,
              bottom: AppSpacing.lg,
              child: SafeArea(
                top: false,
                child: Material(
                  color: cs.surfaceContainerLowest,
                  elevation: AppElevation.level2,
                  borderRadius: AppRadii.card,
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        LineWaySwitch(
                          line: line,
                          network: network,
                          back: _back,
                          onTurn: (back) => setState(() => _back = back),
                        ),
                        if (guessed) ...[
                          const SizedBox(height: AppSpacing.sm),
                          const Align(
                            alignment: Alignment.centerLeft,
                            child: ApproxDataChip(text: 'Vuelta estimada'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
