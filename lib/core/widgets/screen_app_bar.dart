import 'package:flutter/material.dart';
import 'package:studyking/core/utils/responsive.dart';

class ScreenAppBar extends StatelessWidget implements PreferredSizeWidget {
  const ScreenAppBar({
    super.key,
    required this.title,
    this.actions,
    this.bottom,
    this.maxWidth = ResponsiveUtils.flowMaxWidth,
  });

  final Widget title;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;
  final double maxWidth;

  @override
  Size get preferredSize =>
      Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final inset = ((constraints.maxWidth - maxWidth) / 2).clamp(
          0.0,
          double.infinity,
        );
        return AppBar(
          titleSpacing: inset > 0
              ? inset
              : ResponsiveUtils.screenPadding(context).left,
          title: title,
          titleTextStyle: Theme.of(context).textTheme.titleLarge,
          actionsPadding: EdgeInsetsDirectional.only(end: inset),
          actions: actions,
          bottom: bottom,
        );
      },
    );
  }
}
