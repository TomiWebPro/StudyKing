import 'package:flutter/material.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/utils/responsive.dart';

/// An action can move into the overflow menu without losing its label,
/// disabled state, or callback.
class AppBarAction {
  const AppBarAction(
    this.icon,
    this.label,
    this.onSelected, {
    this.primary = false,
    this.selected,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onSelected;
  final bool primary;
  final bool? selected;
}

class ScreenAppBar extends StatelessWidget implements PreferredSizeWidget {
  const ScreenAppBar({
    super.key,
    required this.title,
    this.toolbarHeight = kToolbarHeight,
    this.actions,
    this.commands = const [],
    this.bottom,
    this.maxWidth = ResponsiveUtils.flowMaxWidth,
  });

  static double heightFor(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(36).clamp(kToolbarHeight, 96);

  final double toolbarHeight;
  final Widget title;

  /// Custom controls such as the active plan selector.
  final List<Widget>? actions;
  final List<AppBarAction> commands;

  List<Widget>? _actions(BuildContext context) {
    if (commands.isEmpty) return actions;
    final compact = ResponsiveUtils.breakpointOf(context).isMobile;
    final visible = compact
        ? commands.where((action) => action.primary).take(2).toList()
        : commands;
    final menu = commands.where((action) => !visible.contains(action)).toList();
    return [
      ...?actions,
      for (final action in visible)
        IconButton(
          icon: Icon(action.icon),
          tooltip: action.label,
          onPressed: action.onSelected,
          isSelected: action.selected,
        ),
      if (menu.isNotEmpty)
        PopupMenuButton<AppBarAction>(
          icon: const Icon(Icons.more_vert),
          tooltip: AppLocalizations.of(context)!.moreOptions,
          onSelected: (action) => action.onSelected?.call(),
          itemBuilder: (_) => [
            for (final action in menu)
              PopupMenuItem(
                value: action,
                enabled: action.onSelected != null,
                child: MenuActionLabel(action.icon, action.label),
              ),
          ],
        ),
    ];
  }

  final PreferredSizeWidget? bottom;
  final double maxWidth;

  @override
  Size get preferredSize =>
      Size.fromHeight(toolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final inset = ((constraints.maxWidth - maxWidth) / 2).clamp(
          ResponsiveUtils.screenPadding(context).left,
          double.infinity,
        );
        return AppBar(
          titleSpacing: inset,
          toolbarHeight: toolbarHeight,
          title: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: MediaQuery.textScalerOf(
                context,
              ).clamp(maxScaleFactor: 2),
            ),
            child: DefaultTextStyle.merge(
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              child: title,
            ),
          ),
          titleTextStyle: Theme.of(context).textTheme.titleLarge,
          actionsPadding: EdgeInsetsDirectional.only(end: inset),
          actions: _actions(context),
          bottom: bottom,
        );
      },
    );
  }
}

/// Common content for overflow actions. PopupMenuItem provides the tap target.
class MenuActionLabel extends StatelessWidget {
  const MenuActionLabel(this.icon, this.label, {super.key});
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: AppIconSize.inline),
      const SizedBox(width: 12),
      Expanded(
        child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
      ),
    ],
  );
}
