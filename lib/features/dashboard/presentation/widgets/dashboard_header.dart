import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/room_behind.dart';
import 'package:studyking/core/widgets/screen_app_bar.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/routes/app_router.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class DashboardHeader extends StatelessWidget implements PreferredSizeWidget {
  @override
  Size get preferredSize => Size.fromHeight(toolbarHeight);
  final VoidCallback onExportTap;
  final double toolbarHeight;

  /// Width of the page below, whose edges the bar lines up with.
  final double maxWidth;

  const DashboardHeader({
    super.key,
    this.toolbarHeight = kToolbarHeight,
    this.maxWidth = ResponsiveUtils.dashboardMaxWidth,
    required this.onExportTap,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return ScreenAppBar(
      toolbarHeight: toolbarHeight,
      maxWidth: maxWidth,
      title: Semantics(headingLevel: 1, child: Text(l10n.studyDashboard)),
      commands: [
        AppBarAction(
          Icons.file_download_outlined,
          l10n.exportReports,
          onExportTap,
          primary: true,
        ),
        AppBarAction(
          Icons.settings_outlined,
          l10n.settings,
          // Where there is a room no page leaves it.
          () => Navigator.of(
            context,
            rootNavigator: !hasRoomBehind(context),
          ).pushNamed(AppRoutes.settings),
          primary: true,
        ),
        AppBarAction(
          Icons.help_outline,
          l10n.quickGuide,
          () => Navigator.pushNamed(context, AppRoutes.quickGuide),
        ),
      ],
    );
  }
}
