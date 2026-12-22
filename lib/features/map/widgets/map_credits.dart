import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/theme/app_tokens.dart';

/// Someone whose data is on the map, with a link to their terms if any.
typedef MapCredit = ({String label, Uri? url});

/// The credits the map data asks for, behind an "i" in the bottom left
/// corner. They close as soon as the map moves.
///
/// flutter_map has its own, with a 28 dp button and texts in English.
class MapCredits extends StatefulWidget {
  /// Shows [credits], in order.
  const MapCredits({required this.credits, this.background, super.key});

  /// Who to credit.
  final List<MapCredit> credits;

  /// Colour of the open panel.
  final Color? background;

  @override
  State<MapCredits> createState() => _MapCreditsState();
}

class _MapCreditsState extends State<MapCredits> {
  StreamSubscription<MapEvent>? _moves;
  bool _open = false;

  void _toggle() {
    unawaited(_moves?.cancel());
    _moves = _open
        ? null
        : MapController.of(context).mapEventStream.listen((_) => _toggle());
    setState(() => _open = !_open);
  }

  @override
  void dispose() {
    unawaited(_moves?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final background = widget.background ?? cs.surfaceContainerLowest;
    return SafeArea(
      minimum: const EdgeInsets.all(AppSpacing.xs),
      child: Align(
        alignment: Alignment.bottomLeft,
        child: Material(
          color: _open ? background : Colors.transparent,
          borderRadius: AppRadii.field,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                onPressed: _toggle,
                tooltip: _open ? 'Ocultar créditos' : 'Créditos del mapa',
                // Small to the eye, 48 dp to the finger, and with a colour
                // of its own: in dark mode the map below may be a light one.
                style: IconButton.styleFrom(
                  backgroundColor: background,
                  foregroundColor: cs.onSurfaceVariant,
                  fixedSize: const Size.square(32),
                  minimumSize: Size.zero,
                  padding: EdgeInsets.zero,
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                icon: Icon(_open ? Icons.close : Icons.info_outline, size: 20),
              ),
              if (_open)
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      0,
                      AppSpacing.sm,
                      AppSpacing.md,
                      AppSpacing.sm,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [for (final c in widget.credits) _credit(c)],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _credit(MapCredit credit) {
    final url = credit.url;
    final text = Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      child: Text(
        '© ${credit.label}',
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
          decoration: url == null ? null : TextDecoration.underline,
        ),
      ),
    );
    if (url == null) return text;
    return Semantics(
      link: true,
      child: InkWell(
        onTap: () => launchUrl(url, mode: LaunchMode.externalApplication),
        child: text,
      ),
    );
  }
}
