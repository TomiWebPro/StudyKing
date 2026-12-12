import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/constants/app_radius.dart';

class StatusBadge extends StatelessWidget {
  const StatusBadge({
    super.key,
    required this.label,
    this.icon,
    this.foreground,
    this.background,
    this.outlined = false,
    this.emphasis = false,
  });

  final String label;
  final IconData? icon;
  final Color? foreground;
  final Color? background;
  final bool emphasis;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = foreground ?? theme.colorScheme.onSurfaceVariant;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background ?? theme.colorScheme.surfaceContainerHighest,
        borderRadius: AppRadius.circularSm,
        border: outlined ? Border.all(color: color) : null,
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            if (icon != null) Icon(icon, size: AppIconSize.badge, color: color),
            Flexible(
              child: Text(
                label,
                style:
                    (emphasis
                            ? theme.textTheme.labelMedium
                            : theme.textTheme.labelSmall)
                        ?.copyWith(
                          color: color,
                          fontWeight: emphasis ? FontWeight.w700 : null,
                        ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
