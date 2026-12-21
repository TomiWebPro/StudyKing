import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/utils/responsive.dart';

class DashboardNavCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  const DashboardNavCard({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final enabled = onTap != null;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      heightFactor: 1,
      child: SizedBox(
        width: double.infinity,
        child: Card(
          child: Semantics(
            button: enabled,
            label: '$title, $subtitle',
            excludeSemantics: true,
            onTap: onTap,
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(AppRadius.md),
              child: Padding(
                padding: ResponsiveUtils.cardPadding(context),
                child: MergeSemantics(
                  child: Row(
                    children: [
                      Icon(
                        icon,
                        color: iconColor,
                        size: ResponsiveUtils.iconSize(
                          context,
                          AppIconSize.large,
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: theme.textTheme.titleMedium),
                            const SizedBox(height: 4),
                            Text(subtitle, style: theme.textTheme.bodySmall),
                          ],
                        ),
                      ),
                      RowLeading.navChevron(
                        enabled: enabled,
                        size: ResponsiveUtils.iconSize(
                          context,
                          AppIconSize.action,
                        ),
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
