import 'package:flutter/material.dart';
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/focus_ring.dart';
import 'package:studyking/core/widgets/r99/r99_ledger.dart';
import 'package:studyking/core/widgets/status_badge.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/widgets/row_leading.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/utils/number_format_utils.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class PracticeModeCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final double minTitleHeight;
  final Color color;
  final VoidCallback? onTap;
  final VoidCallback? onTapDisabled;
  final int? badge;

  /// Place in the list of modes, where the interface numbers them.
  final int? order;

  const PracticeModeCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    this.minTitleHeight = 0,
    required this.color,
    this.onTap,
    this.onTapDisabled,
    this.badge,
    this.order,
  });

  static TextStyle titleStyle(BuildContext context) =>
      Theme.of(context).textTheme.bodyMedium!.copyWith(
        fontWeight: AppWeight.title,
        color: Theme.of(context).colorScheme.onSurface,
      );

  @override
  Widget build(BuildContext context) {
    final isAvailable = onTap != null;
    final count = badge;
    final badgeLabel = count != null && count > 0
        ? formatCompactNumber(count, AppLocalizations.of(context)!.localeName)
        : null;
    final semanticLabel = badgeLabel != null
        ? '$title, $subtitle, $badgeLabel'
        : '$title, $subtitle';
    if (R99Style.maybeOf(context) case final archive?) {
      final activate = isAvailable ? onTap : onTapDisabled;
      return Semantics(
        excludeSemantics: true,
        button: true,
        label: semanticLabel,
        enabled: isAvailable,
        onTap: activate,
        child: R99LedgerRow(
          style: archive,
          order: order,
          icon: icon,
          title: title,
          subtitle: Text(subtitle),
          enabled: isAvailable,
          onTap: activate,
          trailing: badgeLabel == null
              ? null
              : Text(
                  badgeLabel,
                  style: R99Figure.valueStyle(
                    context,
                    archive,
                  ).apply(color: archive.accentText, fontSizeFactor: 0.76),
                ),
        ),
      );
    }
    final statusBadge = badgeLabel == null
        ? null
        : StatusBadge(
            label: badgeLabel,
            emphasis: true,
            background: Theme.of(context).colorScheme.error,
            foreground: Theme.of(context).colorScheme.onError,
          );
    // Longer compact forms (e.g. Spanish thousands) can cover the icon.
    final inlineBadge = (badgeLabel?.length ?? 0) > 3;
    final leading = RowLeading.tile(
      context,
      icon,
      isAvailable ? color : Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return Card(
      child: FocusRing(
        borderRadius: AppRadius.circularMd,
        child: InkWell(
          focusColor: Colors.transparent,
          onTap: isAvailable ? onTap : onTapDisabled,
          borderRadius: AppRadius.circularMd,
        child: Semantics(
          excludeSemantics: true,
          button: true,
          label: semanticLabel,
          enabled: isAvailable,
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              Container(
                width: double.infinity,
                padding: ResponsiveUtils.cardPadding(context),
                decoration: BoxDecoration(
                  borderRadius: AppRadius.circularMd,
                  color: isAvailable
                      ? AppTheme.surfaceTint(
                          Theme.of(context).colorScheme,
                          color,
                        )
                      : Theme.of(context).colorScheme.surfaceContainerHighest,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.start,
                  children: [
                    if (statusBadge != null && inlineBadge)
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        alignment: WrapAlignment.center,
                        children: [leading, statusBadge],
                      )
                    else
                      leading,
                    const SizedBox(height: 8),
                    ConstrainedBox(
                      constraints: BoxConstraints(minHeight: minTitleHeight),
                      child: Text(
                        title,
                        style: titleStyle(context),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
              if (statusBadge != null && !inlineBadge)
                Positioned.directional(
                  textDirection: Directionality.of(context),
                  top: 8,
                  end: 8,
                  child: statusBadge,
                ),
            ],
          ),
        ),
        ),
      ),
    );
  }
}
