import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

/// Map + draggable bottom sheet (DESIGN.md › Components › Bottom sheet) with snaps 22 / 50 / 92 %
/// and a handle that is also a button (WCAG 2.5.7 alternative to dragging).
class MapSheetLayout extends StatefulWidget {
  const MapSheetLayout({
    super.key,
    required this.map,
    required this.sheetChildren,
    this.overlays = const [],
    this.darkMap,
    this.initialSize = AppSizes.sheetPeek,
    this.minSize = AppSizes.sheetPeek,
    this.maxSize = AppSizes.sheetFull,
    this.controller,
    this.onSizeChanged,
    this.bottomBar,
  });

  /// The map (drawn full-bleed behind the sheet).
  final Widget map;

  /// Sliver-free children placed in the sheet's scrollable list.
  final List<Widget> sheetChildren;

  /// Widgets positioned above the map (search pill, FABs). They receive the
  /// current sheet height through [MapSheetOverlay].
  final List<Widget> overlays;

  /// Whether the map is dark under the phone's clock and battery, as aerial
  /// photos are in either theme. The theme's own brightness if left out.
  final bool? darkMap;

  final double initialSize;
  final double minSize;

  /// Never under [AppSizes.sheetHalf]. Less than the default keeps what floats
  /// at the top in sight.
  final double maxSize;
  final DraggableScrollableController? controller;
  final ValueChanged<double>? onSizeChanged;

  /// Fixed widget pinned under the sheet content (e.g. "Iniciar viaje").
  final Widget? bottomBar;

  @override
  State<MapSheetLayout> createState() => _MapSheetLayoutState();
}

class _MapSheetLayoutState extends State<MapSheetLayout> {
  late final DraggableScrollableController _controller =
      widget.controller ?? DraggableScrollableController();
  late final ValueNotifier<double> _size = ValueNotifier(widget.initialSize);
  ScrollController? _list;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_onChanged);
  }

  void _onChanged() {
    if (!_controller.isAttached) return;
    _size.value = _controller.size;
    widget.onSizeChanged?.call(_controller.size);
  }

  @override
  void dispose() {
    _controller.removeListener(_onChanged);
    if (widget.controller == null) _controller.dispose();
    _size.dispose();
    super.dispose();
  }

  bool _expanded(double size) => size > (widget.minSize + widget.maxSize) / 2;

  void _toggle() {
    if (!_controller.isAttached) return;
    final target = _expanded(_controller.size)
        ? widget.minSize
        : widget.maxSize;
    // A list read halfway would fold without its handle.
    if (target == widget.minSize) _list?.jumpTo(0);
    final d = AppMotion.of(context, AppDurations.sheet);
    if (d == Duration.zero) {
      _controller.jumpTo(target);
    } else {
      _controller.animateTo(target, duration: d, curve: AppCurves.standard);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) {
        return Stack(
          children: [
            Positioned.fill(child: RepaintBoundary(child: widget.map)),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: _StatusBarVeil(
                dark: widget.darkMap ?? cs.brightness == Brightness.dark,
              ),
            ),
            Positioned.fill(
              child: ValueListenableBuilder<double>(
                valueListenable: _size,
                builder: (context, size, child) => MapSheetOverlay(
                  sheetHeight: size * constraints.maxHeight,
                  child: child!,
                ),
                child: Stack(children: widget.overlays),
              ),
            ),
            DraggableScrollableSheet(
              controller: _controller,
              initialChildSize: widget.initialSize,
              minChildSize: widget.minSize,
              maxChildSize: widget.maxSize,
              snap: true,
              snapSizes: [
                if (widget.minSize < AppSizes.sheetHalf) AppSizes.sheetHalf,
              ],
              builder: (context, scroll) {
                _list = scroll;
                return Material(
                  color: cs.surfaceContainerLow,
                  elevation: AppElevation.level1,
                  shape: const RoundedRectangleBorder(
                    borderRadius: AppRadii.sheet,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      Expanded(
                        child: ListView(
                          controller: scroll,
                          padding: EdgeInsets.zero,
                          children: [
                            ValueListenableBuilder<double>(
                              valueListenable: _size,
                              builder: (context, size, _) => _SheetHandle(
                                expanded: _expanded(size),
                                onTap: _toggle,
                              ),
                            ),
                            ...widget.sheetChildren,
                            SizedBox(
                              height:
                                  MediaQuery.paddingOf(context).bottom +
                                  AppSpacing.lg,
                            ),
                          ],
                        ),
                      ),
                      if (widget.bottomBar != null)
                        SafeArea(
                          top: false,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(
                              AppSpacing.gutter,
                              AppSpacing.sm,
                              AppSpacing.gutter,
                              AppSpacing.sm,
                            ),
                            child: widget.bottomBar,
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }
}

/// Fades the map out behind the phone's clock and battery: street names ran
/// through them.
class _StatusBarVeil extends StatelessWidget {
  const _StatusBarVeil({required this.dark});

  final bool dark;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    if (top == 0) return const SizedBox.shrink();
    final color = dark ? AppColorsDark.surface : AppColorsLight.surface;
    return IgnorePointer(
      child: SizedBox(
        height: top + AppSpacing.lg,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                color.withValues(alpha: .88),
                color.withValues(alpha: .8),
                color.withValues(alpha: 0),
              ],
              stops: [0, top / (top + AppSpacing.lg), 1],
            ),
          ),
        ),
      ),
    );
  }
}

/// Provides the current sheet height to overlays (to float FABs above it).
class MapSheetOverlay extends InheritedWidget {
  const MapSheetOverlay({
    super.key,
    required this.sheetHeight,
    required super.child,
  });

  final double sheetHeight;

  static double heightOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<MapSheetOverlay>()
          ?.sheetHeight ??
      0;

  @override
  bool updateShouldNotify(MapSheetOverlay old) =>
      old.sheetHeight != sheetHeight;
}

class _SheetHandle extends StatelessWidget {
  const _SheetHandle({required this.expanded, required this.onTap});

  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: expanded ? 'Contraer detalles' : 'Expandir detalles',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 32,
          child: Center(
            child: Container(
              width: 32,
              height: 4,
              decoration: BoxDecoration(
                color: cs.onSurfaceVariant,
                borderRadius: AppRadii.pill,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Look of a round button that floats over a map.
ButtonStyle overMapButton(BuildContext context) {
  final cs = Theme.of(context).colorScheme;
  return IconButton.styleFrom(
    backgroundColor: cs.brightness == Brightness.dark
        ? cs.surfaceContainerHigh
        : cs.surfaceContainerLowest,
    foregroundColor: cs.onSurface,
    elevation: AppElevation.level2,
  );
}
