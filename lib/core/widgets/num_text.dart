import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

/// Numerals for times, prices and minutes (DESIGN.md › The Numerals Rule).
///
/// Atkinson Hyperlegible draws a slashed zero that reads as "Ø" in
/// "05:30" or "$0.45", so digit runs are set in Barlow Condensed with
/// tabular figures, scaled up a step because the condensed face is narrow.
abstract final class Numerals {
  /// A number with what is read as part of it: "$0.35", "~6", "E1", "044A",
  /// or a street of Quito, "Oe13g".
  static final RegExp _run = RegExp(
    r'[~$]*(?:\b[A-Z][A-Za-z]?)?\d+(?:[:.,]\d+)*(?:[A-Za-z]\b)?',
  );

  /// [base] restyled for a run of digits.
  static TextStyle style(TextStyle base) {
    if (base.fontFamily == AppTypography.displayFamily) {
      return base.copyWith(fontFeatures: AppTypography.tabular);
    }
    final size = base.fontSize ?? 14;
    final bigger = size * 1.14;
    return base.copyWith(
      fontFamily: AppTypography.displayFamily,
      fontFeatures: AppTypography.tabular,
      fontSize: bigger,
      // Keep the line box of the surrounding text.
      height: base.height == null ? null : base.height! * size / bigger,
      fontWeight: (base.fontWeight?.value ?? 400) < 600
          ? FontWeight.w600
          : base.fontWeight,
    );
  }

  /// Splits [text] into spans, digit runs restyled with [style].
  static TextSpan span(String text, TextStyle? base) {
    final b = base ?? const TextStyle();
    final num = style(b);
    final children = <TextSpan>[];
    var i = 0;
    for (final m in _run.allMatches(text)) {
      if (m.start > i) children.add(TextSpan(text: text.substring(i, m.start)));
      children.add(TextSpan(text: m.group(0), style: num));
      i = m.end;
    }
    if (i < text.length) children.add(TextSpan(text: text.substring(i)));
    return TextSpan(style: b, children: children);
  }
}

/// [Text] whose digits use [Numerals] (unslashed zero, tabular figures).
class NumText extends StatelessWidget {
  const NumText(
    this.data, {
    super.key,
    this.style,
    this.maxLines,
    this.overflow,
    this.textAlign,
    this.semanticsLabel,
  });

  final String data;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextAlign? textAlign;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final base = DefaultTextStyle.of(context).style.merge(style);
    return Text.rich(
      Numerals.span(data, base),
      maxLines: maxLines,
      overflow: overflow,
      textAlign: textAlign,
      semanticsLabel: semanticsLabel ?? data,
    );
  }
}
