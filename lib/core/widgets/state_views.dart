import 'package:flutter/material.dart';

import '../brand/brand_mark.dart';
import '../theme/app_tokens.dart';
import 'num_text.dart';

/// Nothing to show yet: the route of the mark, a message and a way on.
class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.message,
    this.icon = Icons.travel_explore,
    this.actionLabel,
    this.onAction,
    this.title,
    this.otherLabel,
    this.onOther,
  });

  final String? title;
  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// A second way on, for the few who want it.
  final String? otherLabel;
  final VoidCallback? onOther;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          RouteToStop(icon: icon),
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
          if (otherLabel != null && onOther != null) ...[
            const SizedBox(height: AppSpacing.sm),
            TextButton(
              onPressed: onOther,
              child: NumText(otherLabel!, textAlign: TextAlign.center),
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
