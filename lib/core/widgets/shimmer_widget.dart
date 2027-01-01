import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/constants/timeouts.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class ShimmerWidget extends StatefulWidget {
  final double width;
  final double height;

  /// Whether this block announces itself as a live-region "Loading" node.
  ///
  /// Off by default: a loading state is announced once by the container that
  /// owns it (e.g. [CardListSkeleton], `SummaryRow.loading`), never by every
  /// shimmer block - a screen with a dozen skeletons would otherwise queue a
  /// dozen "Loading" announcements.
  final bool announceLoading;

  const ShimmerWidget({
    super.key,
    required this.width,
    required this.height,
    this.announceLoading = false,
  });

  @override
  State<ShimmerWidget> createState() => _ShimmerWidgetState();
}

class _ShimmerWidgetState extends State<ShimmerWidget>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: Timeouts.dashboardAnimation,
    );
    // Keep the fill near the outline role so it stays visible at both ends.
    _animation = Tween<double>(
      begin: 0.85,
      end: 0.95,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeInOut));
    _controller.repeat(reverse: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled =
        TickerMode.valuesOf(context).enabled &&
        !MediaQuery.disableAnimationsOf(context);
    if (enabled) {
      if (!_controller.isAnimating) {
        _controller.repeat(reverse: true);
      }
    } else {
      if (_controller.isAnimating) {
        _controller.stop();
      }
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final block = AnimatedBuilder(
      animation: _animation,
      builder: (context, child) {
        return Container(
          width: widget.width,
          height: widget.height,
          decoration: BoxDecoration(
            color: Color.lerp(colors.surface, colors.outline, _animation.value),
            borderRadius: AppRadius.circularMd,
          ),
        );
      },
    );
    if (!widget.announceLoading) {
      return ExcludeSemantics(child: block);
    }
    final l10n = AppLocalizations.of(context);
    return Semantics(
      liveRegion: true,
      label: l10n?.loading ?? '',
      child: ExcludeSemantics(child: block),
    );
  }
}
