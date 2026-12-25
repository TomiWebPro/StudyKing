import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/theme/app_icon_size.dart';
import 'package:flutter/services.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/features/lessons/data/models/lesson_block_model.dart';
import 'package:studyking/features/lessons/presentation/widgets/lesson_block_card.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class SlidesPresentationWidget extends StatefulWidget {
  final List<LessonBlock> blocks;
  final int initialIndex;
  final VoidCallback? onClose;

  /// Reports a quiz/exercise answer submitted from a slide, so the lesson can
  /// record it instead of discarding it (#3775). Same contract as
  /// [LessonBlockCard.onAnswered].
  final LessonAnswerCallback? onAnswered;

  const SlidesPresentationWidget({
    super.key,
    required this.blocks,
    this.initialIndex = 0,
    this.onClose,
    this.onAnswered,
  });

  @override
  State<SlidesPresentationWidget> createState() =>
      _SlidesPresentationWidgetState();
}

class _SlidesPresentationWidgetState extends State<SlidesPresentationWidget> {
  static final Logger _logger = const Logger('SlidesPresentationWidget');

  late final PageController _pageController;
  int _currentIndex = 0;
  int? _focusedThumbnailIndex;
  bool _isFullScreen = false;
  bool _showThumbnailGrid = false;
  bool _showControls = true;

  /// Answer state per block id, owned here so submitted answers survive
  /// leaving and returning to a slide in the PageView (#951).
  final Map<String, LessonBlockAnswerState> _answerStates = {};

  /// Serializes system UI/orientation updates: each platform-channel call is
  /// awaited in order, and a dispose-time restore always runs after any
  /// in-flight full-screen toggle instead of racing it.
  Future<void> _systemUiUpdates = Future<void>.value();

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.blocks.isEmpty
        ? 0
        : widget.initialIndex.clamp(0, widget.blocks.length - 1);
    _pageController = PageController(initialPage: _currentIndex);
  }

  @override
  void dispose() {
    _pageController.dispose();
    if (_isFullScreen) {
      // dispose() cannot await; queue the restore behind any pending update
      // and let the chain log failures instead of leaving them unhandled.
      _queueSystemUiUpdate(enabled: false);
    }
    super.dispose();
  }

  void _queueSystemUiUpdate({required bool enabled}) {
    _systemUiUpdates = _systemUiUpdates
        .then((_) => _applySystemUi(enabled: enabled))
        .catchError((Object error, StackTrace stack) {
      _logger.w(
        'Failed to ${enabled ? 'enter' : 'exit'} full-screen system UI',
        error,
        stack,
      );
    });
  }

  Future<void> _applySystemUi({required bool enabled}) async {
    if (enabled) {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
    } else {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      await SystemChrome.setPreferredOrientations([]);
    }
  }

  void _toggleFullScreen() {
    setState(() => _isFullScreen = !_isFullScreen);
    _queueSystemUiUpdate(enabled: _isFullScreen);
  }

  void _toggleThumbnailGrid() {
    setState(() => _showThumbnailGrid = !_showThumbnailGrid);
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
  }

  void _navigateToSlide(int index) {
    setState(() {
      _showThumbnailGrid = false;
      _currentIndex = index;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_pageController.hasClients) {
        _pageController.animateToPage(
          index,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
        );
      }
    });
  }

  void _goToNextSlide() {
    if (_currentIndex < widget.blocks.length - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  void _goToPreviousSlide() {
    if (_currentIndex > 0) {
      _pageController.previousPage(
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    if (widget.blocks.isEmpty) return Center(child: Text(l10n.noLessonsYet));
    if (_showThumbnailGrid) {
      return _buildThumbnailGrid(l10n);
    }

    return _buildPresentationView(l10n);
  }

  Widget _buildPresentationView(AppLocalizations l10n) {
    // Hiding the bars removes every button, so keyboard and screen reader
    // users need their own way back (#3862).
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f10): _toggleControls,
      },
      child: FocusScope(
        autofocus: true,
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          customSemanticsActions: {
            CustomSemanticsAction(label: l10n.toggleSlideControls):
                _toggleControls,
          },
          child: _buildSlides(l10n),
        ),
      ),
    );
  }

  Widget _buildSlides(AppLocalizations l10n) {
    return GestureDetector(
      onTap: _toggleControls,
      child: SafeArea(
        child: Column(
          children: [
            if (_showControls) _buildTopBar(l10n),
            Expanded(
              child: PageView.builder(
                controller: _pageController,
                onPageChanged: (index) {
                  setState(() => _currentIndex = index);
                  // Nothing else tells a screen reader it changed (#3677).
                  unawaited(SemanticsService.sendAnnouncement(
                    View.of(context),
                    l10n.pageIndicator(index + 1, widget.blocks.length),
                    Directionality.of(context),
                  ));
                },
                itemCount: widget.blocks.length,
                itemBuilder: (context, index) => InteractiveViewer(
                  minScale: 1,
                  maxScale: 4,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(12),
                    child: LessonBlockCard(
                      key: ValueKey(widget.blocks[index].id),
                      block: widget.blocks[index],
                      allBlocks: widget.blocks,
                      blockIndex: index,
                      answerState: _answerStates.putIfAbsent(
                        widget.blocks[index].id,
                        LessonBlockAnswerState.new,
                      ),
                      onAnswered: widget.onAnswered,
                    ),
                  ),
                ),
              ),
            ),
            if (_showControls) _buildBottomBar(l10n),
          ],
        ),
      ),
    );
  }

  Widget _buildTopBar(AppLocalizations l10n) {
    return Row(
      children: [
        IconButton(
          icon: const Icon(Icons.close),
          tooltip: l10n.close,
          onPressed: widget.onClose ?? () => Navigator.of(context).maybePop(),
        ),
        Expanded(
          child: Text(
            l10n.pageIndicator(_currentIndex + 1, widget.blocks.length),
            style: Theme.of(context).textTheme.labelLarge,
            textAlign: TextAlign.center,
          ),
        ),
        IconButton(
          icon: Icon(_isFullScreen ? Icons.fullscreen_exit : Icons.fullscreen),
          tooltip: _isFullScreen
              ? l10n.exitFullScreenTooltip
              : l10n.fullScreenTooltip,
          onPressed: _toggleFullScreen,
        ),
        IconButton(
          icon: const Icon(Icons.grid_view),
          tooltip: l10n.slideGridTooltip,
          onPressed: _toggleThumbnailGrid,
        ),
      ],
    );
  }

  Widget _buildBottomBar(AppLocalizations l10n) {
    final cs = Theme.of(context).colorScheme;
    return Row(
      children: [
        IconButton(
          icon: const Icon(Icons.chevron_left),
          tooltip: l10n.previous,
          onPressed: _currentIndex > 0 ? _goToPreviousSlide : null,
        ),
        Expanded(
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: LinearProgressIndicator(
              value: (_currentIndex + 1) / widget.blocks.length,
              color: cs.primary,
              backgroundColor: cs.outlineVariant,
            ),
          ),
        ),
        IconButton(
          icon: const Icon(Icons.chevron_right),
          tooltip: l10n.next,
          onPressed: _currentIndex < widget.blocks.length - 1
              ? _goToNextSlide
              : null,
        ),
      ],
    );
  }

  Widget _buildThumbnailGrid(AppLocalizations l10n) {
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.slides),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: l10n.close,
          onPressed: () => setState(() => _showThumbnailGrid = false),
        ),
      ),
      body: GridView.builder(
        padding: const EdgeInsets.all(16),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: _getCrossAxisCount(context),
          childAspectRatio: 3 / 4,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
        ),
        itemCount: widget.blocks.length,
        itemBuilder: (context, index) {
          final block = widget.blocks[index];
          final isSelected = index == _currentIndex;
          return _buildFocusableThumbnail(block, index, isSelected, l10n);
        },
      ),
    );
  }

  int _getCrossAxisCount(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width > 1200) return 6;
    if (width > 800) return 4;
    if (width > 500) return 3;
    return 2;
  }

  /// Wraps a thumbnail in button semantics and keyboard activation so the
  /// slide grid is usable without a pointer: Tab reaches each thumbnail,
  /// Enter/Space activates it, and assistive tech announces it as a button.
  Widget _buildFocusableThumbnail(
    LessonBlock block,
    int index,
    bool isSelected,
    AppLocalizations l10n,
  ) {
    return Semantics(
      button: true,
      selected: isSelected,
      label: l10n.slideThumbnailLabel(index + 1),
      onTap: () => _navigateToSlide(index),
      excludeSemantics: true,
      child: FocusableActionDetector(
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              _navigateToSlide(index);
              return null;
            },
          ),
        },
        onShowFocusHighlight: (hasFocus) {
          if (!mounted) return;
          setState(() => _focusedThumbnailIndex = hasFocus ? index : null);
        },
        child: _buildThumbnailItem(block, index, isSelected),
      ),
    );
  }

  Widget _buildThumbnailItem(LessonBlock block, int index, bool isSelected) {
    final isFocused = index == _focusedThumbnailIndex;
    return GestureDetector(
      onTap: () => _navigateToSlide(index),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          border: Border.all(
            color: isSelected || isFocused
                ? Theme.of(context).colorScheme.primary
                : Theme.of(context).dividerColor,
            width: isSelected ? 3 : (isFocused ? 2 : 1),
          ),
          borderRadius: AppRadius.circularSm,
          color: Theme.of(context).colorScheme.surfaceContainerLow,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Theme.of(context).colorScheme.primaryContainer,
                      Theme.of(context).colorScheme.secondaryContainer,
                    ],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(AppRadius.resolve(AppRadius.sm)),
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      _slideTypeIcon(block.slideType),
                      size: AppIconSize.action,
                      color: Theme.of(context).colorScheme.onPrimaryContainer,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      block.content,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: Theme.of(context).colorScheme.onPrimaryContainer,
                      ),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(vertical: 6),
              decoration: BoxDecoration(
                color: isSelected
                    ? Theme.of(context).colorScheme.primaryContainer
                    : null,
                borderRadius: BorderRadius.vertical(
                  bottom: Radius.circular(AppRadius.resolve(AppRadius.sm)),
                ),
              ),
              child: Text(
                '${index + 1}',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: isSelected
                      ? Theme.of(context).colorScheme.onPrimaryContainer
                      : Theme.of(context).colorScheme.onSurfaceVariant,
                  fontWeight: isSelected
                      ? AppWeight.emphasis
                      : AppWeight.regular,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _slideTypeIcon(SlideType? slideType) {
    return switch (slideType) {
      SlideType.title => Icons.title,
      SlideType.concept => Icons.lightbulb_outline,
      SlideType.definition => Icons.menu_book,
      SlideType.formula => Icons.functions,
      SlideType.example => Icons.calculate,
      SlideType.summary => Icons.checklist,
      SlideType.quiz => Icons.quiz_outlined,
      SlideType.reference => Icons.library_books,
      SlideType.tableOfContents => Icons.list,
      null => Icons.slideshow,
    };
  }
}
