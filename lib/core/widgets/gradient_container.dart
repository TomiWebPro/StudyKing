import 'package:studyking/core/constants/app_radius.dart';
import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/r99_shapes.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/n77/n77_parts.dart';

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
    final archive = R99Style.maybeOf(context);
    if (archive != null) {
      return Container(
        padding: padding,
        decoration: ShapeDecoration(
          shape: R99RuleBorder(color: archive.lineStrong),
        ),
        child: child,
      );
    }
    if (N77Style.maybeOf(context) case final city?) {
      return N77Panel(style: city, padding: padding, child: child);
    }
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
