import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class DashboardHeader extends StatelessWidget implements PreferredSizeWidget {
  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);
  final VoidCallback onExportTap;

  const DashboardHeader({super.key, required this.onExportTap});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final actions = <(IconData, String, VoidCallback)>[
      (Icons.file_download_outlined, l10n.exportReports, onExportTap),
      (
        Icons.settings_outlined,
        l10n.settings,
        () => Navigator.of(
          context,
          rootNavigator: true,
        ).pushNamed(AppRoutes.settings),
      ),
      (
        Icons.help_outline,
        l10n.quickGuide,
        () => Navigator.pushNamed(context, AppRoutes.quickGuide),
      ),
    ];
    return ScreenAppBar(
      maxWidth: ResponsiveUtils.dashboardMaxWidth,
      title: Semantics(headingLevel: 1, child: Text(l10n.studyDashboard)),
      actions: [
        if (ResponsiveUtils.breakpointOf(context).isXs)
          PopupMenuButton<int>(
            tooltip: l10n.moreOptions,
            onSelected: (index) => actions[index].$3(),
            itemBuilder: (context) => [
              for (final (index, action) in actions.indexed)
                PopupMenuItem(value: index, child: Text(action.$2)),
            ],
          )
        else
          for (final (icon, label, callback) in actions)
            IconButton(icon: Icon(icon), tooltip: label, onPressed: callback),
      ],
    );
  }
}
