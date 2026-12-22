import 'package:flutter/material.dart';
import 'package:studyking/core/utils/responsive.dart';

class EmptyStateWidget extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;
  final IconData? actionIcon;
  final Widget? footer;

  const EmptyStateWidget({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
    this.actionIcon,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: Icon(
                  icon,
                  size: ResponsiveUtils.emptyStateIconSize(context),
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              Semantics(
                headingLevel: 1,
                child: Text(
                  title,
                  style: theme.textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 8),
                Text(
                  subtitle!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
              if (actionLabel != null && onAction != null) ...[
                const SizedBox(height: 24),
                SizedBox(
                  width: 320,
                  child: FilledButton.icon(
                    onPressed: onAction,
                    icon: actionIcon == null
                        ? null
                        : Icon(actionIcon,
                            size: ResponsiveUtils.iconSize(context, 18)),
                    label: Text(actionLabel!, textAlign: TextAlign.center),
                  ),
                ),
              ],
              if (footer != null) ...[
                SizedBox(height: actionLabel == null ? 24 : 8),
                SizedBox(
                  width: actionLabel == null ? null : 320,
                  child: footer!,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
