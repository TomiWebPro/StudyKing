import 'dart:async';

import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/core/services/reader_place_service.dart';
import 'package:studyking/core/theme/app_ui_style.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/utils/logger.dart';
import 'package:studyking/core/utils/sun.dart';
import 'package:studyking/core/widgets/n77/n77_arrival.dart';
import 'package:studyking/core/widgets/n77/n77_room.dart';
import 'package:studyking/core/widgets/r99/r99_backdrop.dart';
import 'package:studyking/core/widgets/r99/r99_depth.dart';
import 'package:studyking/core/widgets/r99/r99_cloth.dart';
import 'package:studyking/core/widgets/r99/r99_rewind.dart';
import 'package:studyking/core/widgets/r99/r99_room.dart';
import 'package:studyking/core/widgets/r99/r99_surroundings.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

/// Holds the whole app and puts the 1999 ground behind it when the active
/// theme carries [R99Style].
///
/// The app keeps its place in the tree either way, so changing the interface
/// style never loses the open page or its state.
class R99Stage extends StatefulWidget {
  const R99Stage({
    super.key,
    required this.child,
    this.clock = DateTime.now,
    this.findPlace,
  });

  final Widget child;
  final DateTime Function() clock;

  /// Tells roughly where the reader is, for the sun outside of the window. By
  /// default the time zone of the device does.
  final Future<Result<GeoPlace?>> Function()? findPlace;

  static R99StageState? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<R99StageState>();

  @override
  State<R99Stage> createState() => R99StageState();
}

class R99StageState extends State<R99Stage> with WidgetsBindingObserver {
  static const _appKey = ValueKey('r99-stage-app');
  static final Logger _logger = const Logger('R99Stage');

  VoidCallback? _onCovered;

  /// The interface that is on its way in, since when, and the year of the one
  /// it takes the place of.
  AppUiStyle? _entering;
  DateTime? _since;
  int? _year;
  String? _firstPlate;

  /// True while the way into the interface lies over it.
  final ValueNotifier<bool> _hidden = ValueNotifier(false);
  GeoPlace? _place;
  bool _sought = false;

  bool get isEntering => _entering != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  /// The cloth of the buttons is ready before the first of them is seen.
  void _weave() =>
      unawaited(R99Weave.load(MediaQuery.devicePixelRatioOf(context)));

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The reader may have travelled.
    if (state == AppLifecycleState.resumed && _sought) unawaited(_seek());
  }

  Future<void> _seek() async {
    _sought = true;
    final found = await (widget.findPlace ?? ReaderPlaceService().find)();
    if (!mounted || found.isFailure || found.data == _place) return;
    setState(() => _place = found.data);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _hidden.dispose();
    super.dispose();
  }

  /// Plays the way into [style] and calls [onCovered] while the screen is
  /// hidden, so the interface can change unseen. The standard interface has no
  /// way in: there the change just happens, as it does without animations and
  /// while another way in is running.
  void enter(AppUiStyle style, {VoidCallback? onCovered}) {
    if (style == AppUiStyle.standard ||
        isEntering ||
        MediaQuery.disableAnimationsOf(context)) {
      onCovered?.call();
      return;
    }
    if (!_sought) unawaited(_seek());
    if (style == AppUiStyle.archive1999) _weave();
    _hidden.value = true;
    setState(() {
      _onCovered = onCovered;
      _entering = style;
      _since = widget.clock();
      _year = switch (style) {
        AppUiStyle.archive1999 when N77Style.maybeOf(context) != null =>
          N77Arrival.targetYear,
        AppUiStyle.city2077 when R99Style.maybeOf(context) != null =>
          R99Rewind.targetYear,
        _ => null,
      };
    });
  }

  void _entered() {
    _hidden.value = false;
    setState(() {
      _entering = null;
      _onCovered = null;
    });
  }

  /// Sends for the first picture while the app is still starting, so that
  /// the room is there when the words are.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final style = R99Style.maybeOf(context);
    if (style == null && N77Style.maybeOf(context) == null) return;
    if (!_sought) unawaited(_seek());
    if (style == null) return;
    _weave();
    final plate = R99Plate.home.asset(style.brightness);
    if (plate == _firstPlate) return;
    _firstPlate = plate;
    unawaited(
      precacheImage(
        AssetImage(plate),
        context,
        onError: (error, stack) =>
            _logger.w('Could not load $plate', error, stack),
      ),
    );
  }

  /// Finds the room of the interface that is there now, and where it stands on
  /// the screen. Null if there is none, or if a page lies over the whole of it.
  ({Widget room, Size size, Offset place})? _room() {
    Element? found;
    void look(Element element) {
      if (found != null) return;
      if (element.widget is R99Room || element.widget is N77Room) {
        found = element;
      } else {
        element.visitChildElements(look);
      }
    }

    context.visitChildElements(look);
    final room = found;
    final stage = context.findRenderObject(), box = room?.renderObject;
    if (room == null ||
        stage is! RenderBox ||
        box is! RenderBox ||
        !box.hasSize ||
        (room.findAncestorStateOfType<NavigatorState>()?.canPop() ?? false)) {
      return null;
    }
    return (
      room: room.widget,
      size: box.size,
      place: box.localToGlobal(Offset.zero, ancestor: stage),
    );
  }

  bool get _typing => MediaQuery.viewInsetsOf(context).bottom > 0;

  /// The picture of a room, for an eye in the middle.
  Rect _frame(Size size, Offset place, R99Page page, double railWidth) =>
      R99Room.frameIn(
        size,
        page: page,
        railWidth: railWidth,
        inset: MediaQuery.paddingOf(context).top,
        typing: _typing,
      ).shift(place);

  /// Where the rewind can end.
  R99Landing? _landing() {
    if (_room() case (
      room: R99Room(:final page, :final railWidth),
      :final size,
      :final place,
    )) {
      final sheet = page == R99Page.sheet;
      final aside = R99Room.asideIn(size, railWidth);
      final band = R99Room.bandIn(size, railWidth, typing: _typing);
      final inset = MediaQuery.paddingOf(context).top;
      return (
        frame: R99Depth.held(_frame(size, place, page, railWidth)),
        beside: sheet && aside > 0 ? place.dx + railWidth + aside : null,
        below: sheet && band > 0 ? place.dy + inset + band : null,
      );
    }
    return null;
  }

  /// Where the way to 2077 can begin, in the room of 1999, and end.
  N77Landing? _arrival() => switch (_room()) {
    (
      room: N77Room(:final page, :final railWidth, :final thing),
      :final size,
      :final place,
    ) =>
      (
        frame: _frame(size, place, page, railWidth),
        thing: thing,
        aside: N77Room.aside(size, page: page, railWidth: railWidth),
      ),
    (room: R99Room(:final page, :final railWidth), :final size, :final place) =>
      (
        frame: _frame(size, place, page, railWidth),
        thing: 0,
        aside: N77Room.aside(size, page: page, railWidth: railWidth),
      ),
    _ => null,
  };

  @override
  Widget build(BuildContext context) {
    final style = R99Style.maybeOf(context);
    final city = N77Style.maybeOf(context);
    final l10n = AppLocalizations.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        if (style != null) R99Ground(style: style),
        if (city != null) N77Ground(style: city),
        R99Surroundings(
          key: _appKey,
          place: _place,
          hidden: _hidden,
          child: widget.child,
        ),
        if (_entering == AppUiStyle.city2077)
          N77Arrival(
            now: _since!,
            year: _year,
            caption: l10n?.cityArrivalCaption ?? 'Time is running forward',
            skipLabel: l10n?.skip ?? 'Skip',
            onCovered: () => _onCovered?.call(),
            landing: _arrival,
            place: _place,
            // The room goes on where the picture of it leaves off.
            onLeaving: () => _hidden.value = false,
            onDone: _entered,
          )
        else if (_entering != null)
          R99Rewind(
            now: _since!,
            year: _year,
            caption: l10n?.archiveRewindCaption ?? 'The rain is going back up',
            skipLabel: l10n?.skip ?? 'Skip',
            onCovered: () => _onCovered?.call(),
            landing: _landing,
            place: _place,
            onDone: _entered,
          ),
      ],
    );
  }
}
