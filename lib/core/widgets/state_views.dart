import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';
import 'num_text.dart';

/// Decorative "azulejo" 4-petal tile pattern (DESIGN.md › Shapes), drawn with a
/// [CustomPainter] at 8 % of `primary`. Never carries information.
class AzulejoPainter extends CustomPainter {
  AzulejoPainter({required this.color, this.cell = 24});

  final Color color;
  final double cell;

  @override
  void paint(Canvas canvas, Size size) {
    // The grid loops one cell past the box; never let it spill onto text.
    canvas.clipRect(Offset.zero & size);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final r = cell * 0.22;
    for (double y = 0; y < size.height + cell; y += cell) {
      for (double x = 0; x < size.width + cell; x += cell) {
        final c = Offset(x + cell / 2, y + cell / 2);
        for (var i = 0; i < 4; i++) {
          final a = i * math.pi / 2;
          canvas.drawCircle(
            c + Offset(math.cos(a) * r, math.sin(a) * r),
            r,
            paint,
          );
        }
        canvas.drawRect(Rect.fromLTWH(x, y, cell, cell), paint);
      }
    }
  }

  @override
  bool shouldRepaint(AzulejoPainter old) =>
      old.color != color || old.cell != cell;
}

/// How the azulejo pattern dissolves so it never sits at full strength
/// under text.
enum AzulejoFade {
  /// Uniform (only for boxes without text, like icon tiles).
  none,

  /// Strongest in the middle, gone at the edges (illustrations).
  radial,

  /// Gone at the start edge, where text begins (headers).
  towardsEnd,
}

/// Box filled with the azulejo pattern (DESIGN.md › Shapes: a whisper, never above 0.10).
class AzulejoBackground extends StatelessWidget {
  const AzulejoBackground({
    super.key,
    this.child,
    this.opacity = 0.08,
    this.fade = AzulejoFade.none,
  });

  final Widget? child;
  final double opacity;
  final AzulejoFade fade;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget pattern = CustomPaint(
      painter: AzulejoPainter(color: cs.primary.withValues(alpha: opacity)),
      size: Size.infinite,
    );
    final Gradient? mask = switch (fade) {
      AzulejoFade.none => null,
      AzulejoFade.radial => const RadialGradient(
        radius: 0.75,
        colors: [Colors.white, Colors.white, Colors.transparent],
        stops: [0, 0.45, 1],
      ),
      AzulejoFade.towardsEnd => LinearGradient(
        begin: AlignmentDirectional.centerStart.resolve(
          Directionality.of(context),
        ),
        end: AlignmentDirectional.centerEnd.resolve(Directionality.of(context)),
        colors: const [Colors.transparent, Colors.transparent, Colors.white],
        stops: const [0, 0.45, 1],
      ),
    };
    if (mask != null) {
      pattern = ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: mask.createShader,
        child: pattern,
      );
    }
    return RepaintBoundary(
      child: Stack(
        children: [
          Positioned.fill(child: pattern),
          ?child,
        ],
      ),
    );
  }
}

/// Empty state: azulejo motif + message + optional action.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.message,
    this.icon = Icons.travel_explore,
    this.actionLabel,
    this.onAction,
    this.title,
  });

  final String? title;
  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: AppRadii.card,
            child: SizedBox(
              width: 96,
              height: 96,
              child: AzulejoBackground(
                opacity: 0.10,
                child: Center(child: Icon(icon, size: 40, color: cs.primary)),
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          if (title != null) ...[
            Text(title!, style: tt.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: AppSpacing.sm),
          ],
          NumText(
            message,
            style: tt.bodyLarge!.copyWith(color: cs.onSurfaceVariant),
            textAlign: TextAlign.center,
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: AppSpacing.lg),
            OutlinedButton(
              onPressed: onAction,
              child: NumText(actionLabel!, textAlign: TextAlign.center),
            ),
          ],
        ],
      ),
    );
  }
}

/// Error state with "Reintentar".
class ErrorState extends StatelessWidget {
  const ErrorState({
    super.key,
    this.message =
        'Algo falló de nuestro lado. Intenta de nuevo en un momento.',
    this.onRetry,
    this.retryLabel = 'Reintentar',
  });

  final String message;
  final VoidCallback? onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline, size: 40, color: cs.error),
          const SizedBox(height: AppSpacing.md),
          NumText(
            message,
            style: Theme.of(context).textTheme.bodyLarge,
            textAlign: TextAlign.center,
          ),
          if (onRetry != null) ...[
            const SizedBox(height: AppSpacing.lg),
            FilledButton.tonal(onPressed: onRetry, child: Text(retryLabel)),
          ],
        ],
      ),
    );
  }
}

/// Inline 48 dp banner (offline, dataset problems).
class InfoBanner extends StatelessWidget {
  const InfoBanner({
    super.key,
    required this.message,
    this.icon = Icons.cloud_off,
    this.actionLabel,
    this.onAction,
  });

  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest,
          borderRadius: AppRadii.field,
        ),
        child: Row(
          children: [
            Icon(icon, size: 20, color: cs.onSurfaceVariant),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: NumText(
                  message,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            ),
            if (actionLabel != null && onAction != null)
              TextButton(onPressed: onAction, child: NumText(actionLabel!)),
          ],
        ),
      ),
    );
  }
}

/// Skeleton placeholder rows (no shimmer when motion is reduced).
class SkeletonList extends StatelessWidget {
  const SkeletonList({
    super.key,
    this.count = 3,
    this.height = 56,
    this.label = 'Cargando…',
  });

  final int count;
  final double height;
  final String label;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < count; i++)
            Container(
              height: height,
              margin: const EdgeInsets.symmetric(
                horizontal: AppSpacing.gutter,
                vertical: AppSpacing.xs,
              ),
              decoration: BoxDecoration(
                color: cs.surfaceContainerHigh,
                borderRadius: AppRadii.chip,
              ),
            ),
        ],
      ),
    );
  }
}

/// Section header ("── Guardados ──").
class SectionHeader extends StatelessWidget {
  const SectionHeader(
    this.text, {
    super.key,
    this.trailing,
    this.inset = true,
    this.first = false,
  });

  /// First header right under a sheet handle: no extra space above.
  final bool first;

  final String text;
  final Widget? trailing;

  /// Adds the screen gutter; `false` inside already padded sheets.
  final bool inset;

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Semantics(
      header: true,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          inset ? AppSpacing.gutter : 0,
          inset && !first ? AppSpacing.lg : 0,
          inset ? AppSpacing.gutter : 0,
          inset ? AppSpacing.xs : AppSpacing.sm,
        ),
        child: Row(
          children: [
            Expanded(
              child: NumText(
                text,
                style: tt.titleSmall!.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                ),
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}
