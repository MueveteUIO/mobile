import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Window size classes (Material 3): compact < 600 dp ≤ medium < 840 dp.
abstract final class AppBreakpoints {
  /// From here the bottom navigation bar becomes a navigation rail.
  static const double medium = 600;

  /// Widest a column of list content gets; past this lines get too long
  /// to scan and cards stretch into banners.
  static const double readable = 720;

  static bool isWide(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= medium;
}

/// How many times larger than drawn text of [fontSize] is shown to this person.
///
/// To make room for text, multiply by this instead of scaling the room itself:
/// Android 14 enlarges small text more than large, so `scale(180)` hardly
/// grows while the words that must fit in those 180 do.
double textGrowth(BuildContext context, double fontSize) =>
    MediaQuery.textScalerOf(context).scale(fontSize) / fontSize;

/// Centers [child] in a column no wider than [AppBreakpoints.readable].
/// A no-op on phones; on tablets and in landscape it keeps lists and forms
/// from stretching edge to edge.
class ReadableWidth extends StatelessWidget {
  const ReadableWidth({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: AppBreakpoints.readable),
      child: child,
    ),
  );
}

/// The clock and battery of the phone, [light] over a dark [child].
class StatusBarIcons extends StatelessWidget {
  const StatusBarIcons({super.key, required this.light, required this.child});

  final bool light;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: light ? Brightness.light : Brightness.dark,
      // iOS names the bar, not its icons.
      statusBarBrightness: light ? Brightness.dark : Brightness.light,
    ),
    child: child,
  );
}

/// Role of a button in an [AlertDialog.adaptive].
enum DialogActionKind { cancel, primary, destructive }

/// Dialog button in the platform's own vocabulary: a Material text or
/// filled button on Android, a [CupertinoDialogAction] on iOS (bold for the
/// default action, red for a destructive one).
class AdaptiveDialogAction extends StatelessWidget {
  const AdaptiveDialogAction({
    super.key,
    required this.label,
    required this.onPressed,
    this.kind = DialogActionKind.cancel,
  });

  final String label;
  final VoidCallback onPressed;
  final DialogActionKind kind;

  @override
  Widget build(BuildContext context) {
    final platform = Theme.of(context).platform;
    if (platform == TargetPlatform.iOS || platform == TargetPlatform.macOS) {
      return CupertinoDialogAction(
        onPressed: onPressed,
        isDefaultAction: kind == DialogActionKind.primary,
        isDestructiveAction: kind == DialogActionKind.destructive,
        child: Text(label),
      );
    }
    final cs = Theme.of(context).colorScheme;
    return switch (kind) {
      DialogActionKind.cancel => TextButton(
        onPressed: onPressed,
        child: Text(label),
      ),
      DialogActionKind.primary => FilledButton(
        onPressed: onPressed,
        child: Text(label),
      ),
      DialogActionKind.destructive => FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: cs.error,
          foregroundColor: cs.onError,
        ),
        onPressed: onPressed,
        child: Text(label),
      ),
    };
  }
}
