import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/utils/responsive.dart';

class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.icon,
    required this.title,
    this.trailing,
    this.spacing = 8,
  });

  final IconData icon;
  final String title;
  final Widget? trailing;

  /// The gap below the header row, in logical pixels.
  final double spacing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.titleMedium!;
    final painter = TextPainter(
      text: TextSpan(style: style),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    );
    final lineHeight = painter.preferredLineHeight;
    painter.dispose();

    Widget firstLine(Widget child) => ConstrainedBox(
      constraints: BoxConstraints(minHeight: lineHeight),
      child: Center(widthFactor: 1, heightFactor: 1, child: child),
    );

    return Padding(
      padding: EdgeInsets.only(bottom: spacing),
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
            child: Semantics(headingLevel: 3, child: Text(title, style: style)),
          ),
          if (trailing != null) firstLine(trailing!),
        ],
      ),
    );
  }
}
