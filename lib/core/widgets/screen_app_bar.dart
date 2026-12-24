import 'package:flutter/material.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/room_behind.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/core/widgets/n77/n77_sheet.dart';

/// An action can move into the overflow menu without losing its label,
/// disabled state, or callback.
class AppBarAction {
  const AppBarAction(
    this.icon,
    this.label,
    this.onSelected, {
    this.primary = false,
    this.destructive = false,
    this.selected,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onSelected;
  final bool primary;
  final bool destructive;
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
    this.titleLines = 2,
  });

  static bool _largeMobile(BuildContext context) =>
      ResponsiveUtils.breakpointOf(context).isMobile &&
      MediaQuery.textScalerOf(context).scale(16) > 20;

  /// Height for a [ScreenAppBar] whose title needs at most [titleLines]
  /// lines at large text scales. Callers with a known one-line title pass 1
  /// (and the same value to [ScreenAppBar.titleLines]) so the toolbar does
  /// not reserve a second line it never uses.
  static double heightFor(BuildContext context, {int titleLines = 2}) {
    if (N77Head.of(context)?.height case final height?) return height;
    final scaler = MediaQuery.textScalerOf(context);
    if (_largeMobile(context)) {
      final title = Theme.of(context).textTheme.titleLarge!;
      final lines = titleLines.clamp(1, 2);
      return (scaler.scale(title.fontSize!) * (title.height ?? 1.4) * lines)
          .ceilToDouble()
          .clamp(kToolbarHeight, 120);
    }
    return scaler.scale(36).clamp(kToolbarHeight, 96);
  }

  final double toolbarHeight;
  final Widget title;

  /// Maximum title lines reserved at large text scales. Keep in sync with
  /// the [heightFor] call that produced [toolbarHeight].
  final int titleLines;

  /// Custom controls such as the active plan selector.
  final List<Widget>? actions;
  final List<AppBarAction> commands;

  List<Widget>? _actions(BuildContext context) {
    if (commands.isEmpty) return actions;
    final compact = ResponsiveUtils.breakpointOf(context).isMobile;
    // Keep a single overflow target when the enlarged title needs the row.
    final visible = _largeMobile(context) && commands.length > 1
        ? <AppBarAction>[]
        : compact
        ? commands.where((action) => action.primary).take(2).toList()
        : commands;
    final menu = commands.where((action) => !visible.contains(action)).toList();
    // A menu with one entry only hides it.
    if (visible.isNotEmpty &&
        menu.length == 1 &&
        !menu.single.destructive &&
        hasRoomBehind(context)) {
      visible.add(menu.removeLast());
    }
    return [
      ...?actions,
      for (final action in visible)
        IconButton(
          icon: Icon(action.icon),
          color: action.destructive
              ? Theme.of(context).colorScheme.error
              : null,
          tooltip: action.label,
          onPressed: action.onSelected,
          isSelected: action.selected,
        ),
      if (menu.isNotEmpty)
        PopupMenuButton<AppBarAction>(
          icon: const Icon(Icons.more_vert),
          tooltip: AppLocalizations.of(context)?.moreOptions ?? 'More options',
          onSelected: (action) => action.onSelected?.call(),
          itemBuilder: (_) => [
            for (final action in menu)
              PopupMenuItem(
                value: action,
                enabled: action.onSelected != null,
                child: MenuActionLabel(
                  action.icon,
                  action.label,
                  destructive: action.destructive,
                ),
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
        final route = ModalRoute.of(context);
        final canPop = route?.impliesAppBarDismissal ?? false;
        // The icon has air around it. On a sheet in the room that air is in
        // the margin, so that the arrow stands above the text.
        final city = N77Style.maybeOf(context) != null;
        final start = hasRoomBehind(context) ? inset - 12 : inset;
        return AppBar(
          leadingWidth: canPop ? start + 48 : null,
          leading: canPop
              ? Padding(
                  padding: EdgeInsetsDirectional.only(
                    // There the icon has been moved already.
                    start: city
                        ? start -
                              ResponsiveUtils.screenPadding(context).left +
                              N77Margin.bar
                        : start,
                  ),
                  child: route is PageRoute && route.fullscreenDialog
                      ? const CloseButton()
                      : const BackButton(),
                )
              : null,
          titleSpacing: canPop ? 0 : inset,
          toolbarHeight: toolbarHeight,
          title: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: MediaQuery.textScalerOf(
                context,
              ).clamp(maxScaleFactor: 2),
            ),
            child: DefaultTextStyle.merge(
              maxLines: _largeMobile(context) && toolbarHeight > kToolbarHeight
                  ? titleLines.clamp(1, 2)
                  : 1,
              overflow: TextOverflow.ellipsis,
              child: title,
            ),
          ),
          titleTextStyle: N77Head.of(context) == null
              ? Theme.of(context).textTheme.titleLarge
              : AppBarTheme.of(context).titleTextStyle,
          actionsPadding: EdgeInsetsDirectional.only(
            end: city ? inset - 12 : inset,
            bottom: 2 * (N77Head.of(context)?.up ?? 0),
          ),
          actions: _actions(context),
          bottom: bottom,
        );
      },
    );
  }
}

/// Common content for overflow actions. PopupMenuItem provides the tap target.
class MenuActionLabel extends StatelessWidget {
  const MenuActionLabel(
    this.icon,
    this.label, {
    super.key,
    this.destructive = false,
  });
  final bool destructive;
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) {
    final color = destructive ? Theme.of(context).colorScheme.error : null;
    return Row(
      children: [
        Icon(icon, size: AppIconSize.inline, color: color),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}
