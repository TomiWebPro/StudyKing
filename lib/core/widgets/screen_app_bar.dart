import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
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

  /// Width reserved by one app-bar action target (IconButton or overflow).
  static const double _actionExtent = 48;

  /// Extra room kept between the measured title and the actions so a few
  /// dp of TextPainter/layout disagreement cannot produce an ellipsis.
  static const double _titleSafety = 8;

  /// The first [Text] inside [title], used for width measurement.
  /// Production titles are [Text] or [N77Head], which shows one (DashboardHeader
  /// wraps it in [Semantics]).
  static Text? _titleText(Widget title) {
    if (title is Text) return title;
    if (title is N77Head) return Text(title.title);
    if (title is Semantics) {
      final child = title.child;
      return child == null ? null : _titleText(child);
    }
    return null;
  }

  /// The style of the title: 2077 sets it as a headline.
  static TextStyle? _titleStyle(BuildContext context) =>
      N77Head.of(context) == null
      ? Theme.of(context).textTheme.titleLarge
      : AppBarTheme.of(context).titleTextStyle;

  /// Whether the title renders without exceeding [maxLines] at [available]
  /// width, using the same style, scaler clamp and text direction as build.
  bool _titleFits(BuildContext context, double available, int maxLines) {
    final text = _titleText(title);
    if (text == null || available <= 0) return false;
    final style = (_titleStyle(context) ?? const TextStyle()).merge(text.style);
    // Text has exactly one of data/textSpan set, so this order is
    // equivalent to reading data first.
    final plainTitle = text.textSpan?.toPlainText() ?? text.data;
    final painter = TextPainter(
      text: TextSpan(
        text: plainTitle,
        style: style,
      ),
      maxLines: maxLines,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 2),
      locale: Localizations.maybeLocaleOf(context),
    )..layout(maxWidth: available);
    final fits = !painter.didExceedMaxLines;
    painter.dispose();
    return fits;
  }

  /// Degrades primary actions one at a time (2 -> 1 -> 0) while at least one
  /// still fits beside the measured title. Falls back to the overflow-only
  /// header when the title cannot be measured.
  List<AppBarAction> _fitActions(
    BuildContext context,
    double maxWidth,
    double inset,
    bool canPop,
  ) {
    final primaries = commands
        .where((action) => action.primary)
        .take(2)
        .toList();
    final maxLines = toolbarHeight > kToolbarHeight
        ? titleLines.clamp(1, 2)
        : 1;
    final leading = canPop ? inset + _actionExtent : inset;
    for (var count = primaries.length; count >= 0; count--) {
      final shown = primaries.take(count).toList();
      final hasMenu = commands.length > shown.length;
      final trailing = _actionExtent * (count + (hasMenu ? 1 : 0)) + inset;
      final available = maxWidth - leading - trailing - _titleSafety;
      if (_titleFits(context, available, maxLines)) return shown;
    }
    return const [];
  }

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

  List<Widget>? _actions(
    BuildContext context, {
    required BoxConstraints constraints,
    required double inset,
    required bool canPop,
  }) {
    if (commands.isEmpty) return actions;
    final compact = ResponsiveUtils.breakpointOf(context).isMobile;
    final List<AppBarAction> visible;
    if (!compact) {
      visible = commands;
    } else if (!_largeMobile(context)) {
      visible = commands.where((action) => action.primary).take(2).toList();
    } else if (actions == null || actions!.isEmpty) {
      visible = _fitActions(context, constraints.maxWidth, inset, canPop);
    } else {
      // Custom actions have unknown width; keep the conservative collapse.
      visible = const [];
    }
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
          titleTextStyle: _titleStyle(context),
          actionsPadding: EdgeInsetsDirectional.only(
            end: city ? inset - 12 : inset,
            bottom: 2 * (N77Head.of(context)?.up ?? 0),
          ),
          actions: _actions(
            context,
            constraints: constraints,
            inset: inset,
            canPop: canPop,
          ),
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
