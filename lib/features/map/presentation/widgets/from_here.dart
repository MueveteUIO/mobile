import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/widgets.dart';
import '../../application/location_controller.dart';

/// A screen about where the rider is: first finds out where that is, now.
/// Nothing is worked out from an old position.
class FromHere extends ConsumerStatefulWidget {
  const FromHere({
    super.key,
    required this.title,
    required this.builder,
    required this.writeLabel,
    required this.onWrite,
  });

  /// Shown while looking.
  final String title;

  /// The screen, once the place is known.
  final Widget Function(LatLng here) builder;

  /// What to do when there is no position: the rider says where.
  final String writeLabel;
  final VoidCallback onWrite;

  @override
  ConsumerState<FromHere> createState() => _FromHereState();
}

class _FromHereState extends ConsumerState<FromHere> {
  late LatLng? _here;
  late bool _asking;

  @override
  void initState() {
    super.initState();
    final location = ref.read(locationControllerProvider.notifier);
    _here = location.now;
    _asking = _here == null;
    if (!_asking) return;
    location.fresh().then((p) {
      if (!mounted) return;
      setState(() {
        _here = p;
        _asking = false;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_here case final p?) return widget.builder(p);
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Center(
        child: _asking
            ? Semantics(
                liveRegion: true,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: AppSpacing.lg),
                    Text(
                      'Buscando tu ubicación',
                      style: Theme.of(context).textTheme.bodyLarge,
                    ),
                  ],
                ),
              )
            : EmptyState(
                icon: Icons.location_off_outlined,
                message: 'No encontramos tu ubicación.',
                actionLabel: widget.writeLabel,
                onAction: widget.onWrite,
              ),
      ),
    );
  }
}
