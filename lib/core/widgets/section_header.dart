import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/utils/responsive.dart';

class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    required this.icon,
    required this.title,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      spacing: 8,
      children: [
        Icon(
          icon,
          size: ResponsiveUtils.iconSize(context, AppIconSize.inline),
          color: theme.colorScheme.primary,
        ),
        Expanded(
          child: Semantics(
            headingLevel: 3,
            child: Text(title, style: theme.textTheme.titleMedium),
          ),
        ),
        if (trailing != null) trailing!,
      ],
    );
  }
}
