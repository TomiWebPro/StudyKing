import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/core/widgets/r99/r99_marks.dart';

class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.icon,
    required this.title,
    this.trailing,
    this.spacing = 8,
    this.headingLevel = 2,
  });

  final IconData icon;
  final String title;
  final Widget? trailing;

  /// The gap below the header row, in logical pixels.
  final double spacing;

  /// The semantics heading level exposed for [title].
  ///
  /// Document outline rule: page titles and full-screen empty/error states
  /// are level 1, a section is level 2, and a section nested inside a
  /// level-2 section is level 3. Never skip a level.
  final int headingLevel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final archive = R99Style.maybeOf(context);
    if (archive != null) {
      return Padding(
        padding: EdgeInsets.only(bottom: spacing + 4),
        child: R99Heading(
          style: archive,
          title: title,
          headingLevel: headingLevel,
          leading: Icon(
            icon,
            size: ResponsiveUtils.iconSize(context, AppIconSize.inline),
            color: archive.textMuted,
          ),
          trailing: trailing,
        ),
      );
    }
    if (N77Style.maybeOf(context) case final city?) {
      return Padding(
        padding: EdgeInsets.only(bottom: spacing + 4),
        child: N77Heading(
          style: city,
          icon: icon,
          title: title,
          headingLevel: headingLevel,
          trailing: trailing,
        ),
      );
    }
    final style = theme.textTheme.titleMedium!;
    final painter = TextPainter(
      text: TextSpan(style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    );
    final lineHeight = painter.preferredLineHeight;
    painter.dispose();

    // A Material tap target is at least 48dp on each side. Hit testing is
    // clipped by every ancestor box, so a 48dp action inside a one-line row
    // would keep only the part that fits inside the row tappable. The row is
    // therefore as tall as the action's target and the first line is centred
    // against it; the bottom gap is reduced by the part the target already
    // occupies so the visible spacing stays as close to [spacing] as possible.
    final actionHeight = trailing == null
        ? lineHeight
        : math.max(lineHeight, kMinInteractiveDimension);
    final firstLineInset = (actionHeight - lineHeight) / 2;

    Widget firstLine(Widget child) => Padding(
      padding: EdgeInsets.only(top: firstLineInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: lineHeight),
        child: Center(widthFactor: 1, heightFactor: 1, child: child),
      ),
    );

    return Padding(
      padding: EdgeInsets.only(bottom: math.max(0, spacing - firstLineInset)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          firstLine(
            Icon(
              icon,
              size: ResponsiveUtils.iconSize(context, AppIconSize.inline),
              color: theme.colorScheme.primary,
            ),
          ),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: firstLineInset),
              child: Semantics(
                headingLevel: headingLevel,
                child: Text(title, style: style),
              ),
            ),
          ),
          if (trailing != null)
            ConstrainedBox(
              constraints: BoxConstraints(minHeight: actionHeight),
              child: Center(widthFactor: 1, heightFactor: 1, child: trailing),
            ),
        ],
      ),
    );
  }
}
