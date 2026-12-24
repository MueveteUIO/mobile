import 'package:flutter/material.dart';

import '../../../../core/brand/brand_mark.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/app_tokens.dart';
import '../../../../core/widgets/widgets.dart';

/// The trip is over. The mark is this very journey, so here it draws itself:
/// it is what the app is for.
class ArrivalCard extends StatelessWidget {
  const ArrivalCard({super.key, required this.title, required this.spoken});

  final String title;

  /// For TalkBack and VoiceOver.
  final String spoken;

  @override
  Widget build(BuildContext context) {
    final style = AppTheme.brand().textTheme.headlineSmall!;
    final words = NumText(title, style: style);
    const mark = BrandMark.drawn(height: 56);
    return Semantics(
      liveRegion: true,
      container: true,
      label: spoken,
      excludeSemantics: true,
      child: Material(
        color: AppBrandColors.blue,
        borderRadius: AppRadii.card,
        elevation: AppElevation.level2,
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          // Large letters need the whole width.
          child: textGrowth(context, style.fontSize!) > 1.3
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: mark,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    words,
                  ],
                )
              : Row(
                  children: [
                    mark,
                    const SizedBox(width: AppSpacing.lg),
                    Expanded(child: words),
                  ],
                ),
        ),
      ),
    );
  }
}
