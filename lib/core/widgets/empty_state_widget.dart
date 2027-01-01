import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';
import 'package:studyking/core/widgets/r99/r99_print.dart';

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
    final archive = R99Style.maybeOf(context);
    final city = N77Style.maybeOf(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: archive != null
                    ? R99StarMark(color: archive.star, size: 44)
                    : city != null
                    ? N77Tile(style: city, icon: icon, size: 72)
                    : Icon(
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
                  style: archive != null || city != null
                      ? theme.textTheme.headlineMedium
                      : theme.textTheme.titleMedium,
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
