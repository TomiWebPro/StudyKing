import 'package:studyking/core/constants/app_radius.dart';
import 'package:flutter/material.dart';

class GradientContainer extends StatelessWidget {
  final Color accent;
  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;

  const GradientContainer({
    super.key,
    required this.accent,
    required this.child,
    this.borderRadius = AppRadius.md,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [
            accent.withValues(alpha: isDark ? 0.12 : 0.16),
            accent.withValues(alpha: isDark ? 0.06 : 0.08),
          ],
        ),
        borderRadius: BorderRadius.circular(AppRadius.resolve(borderRadius)),
        border: Border.all(color: accent.withValues(alpha: 0.3)),
      ),
      child: child,
    );
  }
}
