import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:studyking/core/theme/n77_shapes.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/widgets/r99/r99_page_transitions.dart';

/// Ink of a chip label, see the one in `r99_theme.dart`.
class _ChipInk extends WidgetStateColor {
  _ChipInk(this.style) : super(style.text.toARGB32());

  final N77Style style;

  @override
  Color resolve(Set<WidgetState> states) {
    if (states.contains(WidgetState.disabled)) return style.textFaint;
    if (states.contains(WidgetState.selected)) return style.signalText;
    return style.text;
  }

  @override
  bool operator ==(Object other) => other is _ChipInk && other.style == style;

  @override
  int get hashCode => style.hashCode;
}

/// Turns the regular component theme into the one of 2077.
///
/// [apply] starts from the theme every other style uses, so touch targets,
/// font scaling and any component not named here keep behaving the same.
abstract final class N77Theme {
  static ColorScheme scheme(Brightness brightness) =>
      brightness == Brightness.dark ? _night : _day;

  static const ColorScheme _night = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFF2FE6F5),
    onPrimary: Color(0xFF07090E),
    primaryContainer: Color(0xFF0B3A44),
    onPrimaryContainer: Color(0xFFA5F6FC),
    secondary: Color(0xFF9DB6E8),
    onSecondary: Color(0xFF0B1220),
    secondaryContainer: Color(0xFF1C2A44),
    onSecondaryContainer: Color(0xFFD3E0FA),
    tertiary: Color(0xFFF5B82E),
    onTertiary: Color(0xFF1A1204),
    tertiaryContainer: Color(0xFF3A2C0C),
    onTertiaryContainer: Color(0xFFFFE3A6),
    error: Color(0xFFFF7068),
    onError: Color(0xFF16080A),
    errorContainer: Color(0xFF431519),
    onErrorContainer: Color(0xFFFFD0CC),
    surface: Color(0xFF090B10),
    onSurface: Color(0xFFDDE3EE),
    onSurfaceVariant: Color(0xFF9BA7BD),
    surfaceContainerLowest: Color(0xFF07090D),
    surfaceContainerLow: Color(0xFF0E1219),
    surfaceContainer: Color(0xFF11151E),
    surfaceContainerHigh: Color(0xFF181E2B),
    surfaceContainerHighest: Color(0xFF202839),
    outline: Color(0xFF5D759E),
    outlineVariant: Color(0xFF263044),
    inverseSurface: Color(0xFFDDE3EE),
    onInverseSurface: Color(0xFF11151E),
    inversePrimary: Color(0xFF005E6A),
    surfaceTint: Colors.transparent,
  );

  static const ColorScheme _day = ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF005E6A),
    onPrimary: Color(0xFFF4FBFB),
    primaryContainer: Color(0xFFBFE3E7),
    onPrimaryContainer: Color(0xFF00343B),
    secondary: Color(0xFF2C4A80),
    onSecondary: Color(0xFFF6F8FC),
    secondaryContainer: Color(0xFFD0DAEB),
    onSecondaryContainer: Color(0xFF172947),
    tertiary: Color(0xFF7A5000),
    onTertiary: Color(0xFFFFFAF0),
    tertiaryContainer: Color(0xFFF0DDB0),
    onTertiaryContainer: Color(0xFF3B2700),
    error: Color(0xFFB3231C),
    onError: Color(0xFFFFF7F6),
    errorContainer: Color(0xFFF4D3CF),
    onErrorContainer: Color(0xFF5B100C),
    surface: Color(0xFFE4E7E5),
    onSurface: Color(0xFF12161C),
    onSurfaceVariant: Color(0xFF3F4954),
    surfaceContainerLowest: Color(0xFFFAFBF9),
    surfaceContainerLow: Color(0xFFF5F7F5),
    surfaceContainer: Color(0xFFF1F3F1),
    surfaceContainerHigh: Color(0xFFDDE1E0),
    surfaceContainerHighest: Color(0xFFD1D7D7),
    outline: Color(0xFF65727E),
    outlineVariant: Color(0xFFBCC5C7),
    inverseSurface: Color(0xFF1B222C),
    onInverseSurface: Color(0xFFE9EDF3),
    inversePrimary: Color(0xFF2FE6F5),
    surfaceTint: Colors.transparent,
  );

  /// The cut face says what a thing is; what is read stays in the face of the
  /// device, with some more air between the lines.
  static TextTheme _textTheme(TextTheme base) {
    TextStyle? cut(
      TextStyle? style, {
      FontWeight weight = FontWeight.w700,
      double? height,
      double spacing = 0,
    }) => style?.copyWith(
      fontFamily: N77Type.family,
      fontFamilyFallback: N77Type.fallback,
      fontWeight: weight,
      letterSpacing: spacing,
      height: height,
    );
    return base.copyWith(
      displayLarge: cut(base.displayLarge, height: 1.05),
      displayMedium: cut(base.displayMedium, height: 1.08),
      displaySmall: cut(base.displaySmall, height: 1.1),
      headlineLarge: cut(base.headlineLarge, height: 1.15),
      headlineMedium: cut(base.headlineMedium, height: 1.2),
      headlineSmall: cut(base.headlineSmall, height: 1.22),
      titleLarge: cut(base.titleLarge, height: 1.3),
      titleMedium: cut(base.titleMedium, height: 1.35),
      titleSmall: cut(base.titleSmall, height: 1.35, spacing: 0.1),
      bodyLarge: base.bodyLarge?.copyWith(height: 1.6),
      bodyMedium: base.bodyMedium?.copyWith(height: 1.55),
      labelLarge: cut(base.labelLarge, spacing: 0.25),
      // Below this size the cuts of the letters close up.
      labelMedium: base.labelMedium?.copyWith(fontWeight: FontWeight.w500),
      labelSmall: base.labelSmall?.copyWith(fontWeight: FontWeight.w500),
    );
  }

  static ThemeData apply(ThemeData base, N77Style style) {
    final colors = base.colorScheme;
    final text = _textTheme(base.textTheme);
    final edge = BorderSide(color: style.line);
    final usable = BorderSide(color: style.lineStrong);
    final focused = BorderSide(color: style.focus, width: 2);
    // Not to be used now, and still to be read.
    final disabledText = style.text.withValues(alpha: 0.62);

    // A state is a step in the light, not a ripple.
    WidgetStateProperty<Color?> steps(Color color) =>
        WidgetStateProperty<Color?>.fromMap({
          WidgetState.pressed: color.withValues(alpha: 0.2),
          WidgetState.focused: color.withValues(alpha: 0.12),
          WidgetState.hovered: color.withValues(alpha: 0.09),
        });
    final lit = steps(style.signal);

    InputBorder field(Color color, [double width = 1]) => N77InputBorder(
      borderSide: BorderSide(color: color, width: width),
    );

    /// The one thing to do next. The keyboard is shown by a second line inside
    /// the bright block, where nothing can cut it off.
    ButtonStyle act(ButtonStyle? from) =>
        (from ?? const ButtonStyle()).copyWith(
          shape: const WidgetStatePropertyAll(N77CutBorder()),
          side: WidgetStateProperty<BorderSide?>.fromMap({
            WidgetState.disabled: edge,
            WidgetState.focused: BorderSide(color: style.focus, width: 3),
            WidgetState.any: BorderSide(color: style.actEdge, width: 1.5),
          }),
          overlayColor: steps(style.onAct),
          backgroundColor: WidgetStateProperty<Color?>.fromMap({
            WidgetState.disabled: style.text.withValues(alpha: 0.08),
            WidgetState.any: style.act,
          }),
          foregroundColor: WidgetStateProperty<Color?>.fromMap({
            WidgetState.disabled: disabledText,
            WidgetState.any: style.onAct,
          }),
          iconColor: WidgetStateProperty<Color?>.fromMap({
            WidgetState.disabled: disabledText,
            WidgetState.any: style.onAct,
          }),
          elevation: const WidgetStatePropertyAll(0),
          animationDuration: N77Motion.fast,
        );

    final pressedSide = WidgetStateProperty<BorderSide?>.fromMap({
      WidgetState.disabled: edge,
      WidgetState.focused: focused,
      WidgetState.pressed: BorderSide(color: style.signal, width: 1.5),
      WidgetState.hovered: BorderSide(color: style.signal),
      WidgetState.any: usable,
    });

    return base.copyWith(
      extensions: [...base.extensions.values, style],
      primaryColor: colors.primary,
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: style.raised,
      splashFactory: NoSplash.splashFactory,
      hoverColor: style.signal.withValues(alpha: 0.07),
      focusColor: style.signal.withValues(alpha: 0.14),
      highlightColor: style.signal.withValues(alpha: 0.12),
      textTheme: text,
      primaryTextTheme: _textTheme(base.primaryTextTheme),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: R99PageTransitionsBuilder(wipes: true),
          TargetPlatform.fuchsia: R99PageTransitionsBuilder(wipes: true),
          TargetPlatform.iOS: R99CupertinoPageTransitionsBuilder(),
          TargetPlatform.linux: R99PageTransitionsBuilder(wipes: true),
          TargetPlatform.macOS: R99PageTransitionsBuilder(wipes: true),
          TargetPlatform.windows: R99PageTransitionsBuilder(wipes: true),
        },
      ),
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.scrolledUnder)
              ? style.ground.withValues(alpha: 0.96)
              : style.ground.withValues(alpha: 0),
        ),
        foregroundColor: style.text,
        titleTextStyle: text.titleLarge?.copyWith(color: style.text),
        systemOverlayStyle: style.isDark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
      ),
      cardTheme: base.cardTheme.copyWith(
        elevation: 0,
        color: style.panel,
        margin: EdgeInsets.zero,
        shape: N77CutBorder(side: edge, cuts: const N77Cuts.end(14)),
        clipBehavior: Clip.antiAlias,
      ),
      dividerTheme: DividerThemeData(color: style.line, thickness: 1),
      listTileTheme: base.listTileTheme.copyWith(
        iconColor: style.textSoft,
        titleTextStyle: text.bodyLarge?.copyWith(
          color: style.text,
          height: 1.4,
        ),
        subtitleTextStyle: text.bodySmall?.copyWith(color: style.textSoft),
        selectedColor: style.signalText,
        shape: const RoundedRectangleBorder(),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: base.iconButtonTheme.style?.copyWith(
          shape: const WidgetStatePropertyAll(
            N77CutBorder(cuts: N77Cuts.across(8)),
          ),
          side: WidgetStateProperty<BorderSide?>.fromMap({
            WidgetState.focused: focused,
          }),
          overlayColor: lit,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: act(base.filledButtonTheme.style),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: act(base.elevatedButtonTheme.style),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: base.outlinedButtonTheme.style?.copyWith(
          shape: const WidgetStatePropertyAll(N77CutBorder()),
          side: pressedSide,
          overlayColor: lit,
          foregroundColor: WidgetStateProperty<Color?>.fromMap({
            WidgetState.disabled: disabledText,
            WidgetState.any: style.text,
          }),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: base.textButtonTheme.style?.copyWith(
          shape: const WidgetStatePropertyAll(
            N77CutBorder(cuts: N77Cuts.across(8)),
          ),
          side: WidgetStateProperty<BorderSide?>.fromMap({
            WidgetState.focused: focused,
          }),
          overlayColor: lit,
          foregroundColor: WidgetStateProperty<Color?>.fromMap({
            WidgetState.disabled: disabledText,
            WidgetState.any: style.signalText,
          }),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: base.segmentedButtonTheme.style?.copyWith(
          shape: const WidgetStatePropertyAll(N77CutBorder()),
          side: WidgetStatePropertyAll(usable),
          textStyle: WidgetStatePropertyAll(text.labelLarge),
          overlayColor: lit,
          backgroundColor: WidgetStateProperty<Color?>.fromMap({
            WidgetState.disabled: null,
            WidgetState.selected: style.signal,
          }),
          foregroundColor: WidgetStateProperty<Color?>.fromMap({
            WidgetState.disabled: null,
            WidgetState.selected: style.onSignal,
            WidgetState.any: style.textSoft,
          }),
        ),
      ),
      tabBarTheme: base.tabBarTheme.copyWith(
        indicator: N77TabLight(
          color: style.signal,
          fill: style.signal.withValues(alpha: 0.12),
        ),
        dividerColor: style.line,
        labelColor: style.signalText,
        unselectedLabelColor: style.textSoft,
        labelStyle: text.labelLarge,
        unselectedLabelStyle: text.labelLarge,
        overlayColor: lit,
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: const N77CutBorder(cuts: N77Cuts.across(7)),
        side: WidgetStateBorderSide.fromMap({
          WidgetState.selected: BorderSide(color: style.signal, width: 1.5),
          WidgetState.any: usable,
        }),
        color: WidgetStateProperty<Color?>.fromMap({
          WidgetState.selected: style.signal.withValues(alpha: 0.14),
          WidgetState.any: Colors.transparent,
        }),
        showCheckmark: false,
        labelStyle: base.chipTheme.labelStyle?.copyWith(
          fontSize: (text.labelMedium?.fontSize ?? 12) + 1,
          fontWeight: FontWeight.w500,
          color: _ChipInk(style),
        ),
      ),
      checkboxTheme: base.checkboxTheme.copyWith(
        shape: const N77CutBorder(cuts: N77Cuts.across(4)),
        fillColor: WidgetStateProperty<Color?>.fromMap({
          WidgetState.disabled: null,
          WidgetState.selected: style.signal,
        }),
        checkColor: WidgetStatePropertyAll(style.onSignal),
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: style.well,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 13,
        ),
        border: field(colors.outline),
        enabledBorder: field(colors.outline),
        focusedBorder: field(style.focus, 2),
        errorBorder: field(colors.error),
        focusedErrorBorder: field(colors.error, 2),
        disabledBorder: field(style.line),
        labelStyle: text.bodyMedium?.copyWith(color: style.textSoft),
        hintStyle: text.bodyMedium?.copyWith(color: style.textFaint),
        errorStyle: text.bodySmall?.copyWith(color: colors.error),
      ),
      radioTheme: base.radioTheme.copyWith(
        fillColor: WidgetStateProperty<Color?>.fromMap({
          WidgetState.disabled: disabledText,
          WidgetState.selected: style.signalText,
          WidgetState.any: style.lineStrong,
        }),
      ),
      sliderTheme: base.sliderTheme.copyWith(
        trackHeight: 3,
        trackShape: const RectangularSliderTrackShape(),
        thumbShape: const N77KeyThumb(),
        thumbColor: style.signal,
        activeTrackColor: style.signal,
        // Where it ends can be seen: it is there to be moved.
        inactiveTrackColor: style.lineStrong,
        valueIndicatorColor: style.raised,
        valueIndicatorTextStyle: text.labelLarge?.copyWith(color: style.text),
      ),
      switchTheme: base.switchTheme.copyWith(
        trackColor: WidgetStateProperty<Color?>.fromMap({
          WidgetState.disabled: null,
          WidgetState.selected: style.signal,
          WidgetState.any: Colors.transparent,
        }),
        thumbColor: WidgetStateProperty<Color?>.fromMap({
          WidgetState.disabled: null,
          WidgetState.selected: style.onSignal,
          WidgetState.any: style.textSoft,
        }),
        trackOutlineColor: WidgetStateProperty<Color?>.fromMap({
          WidgetState.selected: style.signal,
          WidgetState.any: colors.outline,
        }),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: style.signal,
        // What stands out would look as full as what is done.
        linearTrackColor: style.line,
        circularTrackColor: Colors.transparent,
        linearMinHeight: 4,
        borderRadius: BorderRadius.zero,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: style.raised,
        shape: N77CutBorder(side: usable, cuts: const N77Cuts(topLeft: 20)),
        dragHandleColor: style.lineStrong,
        dragHandleSize: const Size(48, 3),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: style.raised,
        barrierColor: const Color(0xFF05070B).withValues(alpha: 0.72),
        shape: N77FrameBorder(
          side: usable,
          cuts: const N77Cuts.across(18),
          light: style.signal,
        ),
        titleTextStyle: text.headlineSmall?.copyWith(color: style.text),
        contentTextStyle: text.bodyMedium?.copyWith(color: style.text),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: style.raised,
        elevation: 0,
        shape: N77CutBorder(side: usable, cuts: const N77Cuts.across(12)),
        textStyle: text.bodyMedium?.copyWith(color: style.text),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          elevation: const WidgetStatePropertyAll(0),
          backgroundColor: WidgetStatePropertyAll(style.raised),
          shape: WidgetStatePropertyAll(
            N77CutBorder(side: usable, cuts: const N77Cuts.across(12)),
          ),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: ShapeDecoration(
          color: style.raised,
          shape: N77CutBorder(side: usable, cuts: const N77Cuts.across(6)),
        ),
        textStyle: text.bodySmall?.copyWith(color: style.text),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        backgroundColor: style.raised,
        shape: N77FrameBorder(
          side: usable,
          cuts: const N77Cuts.across(12),
          light: style.signal,
        ),
        contentTextStyle: text.bodyMedium?.copyWith(color: style.text),
        actionTextColor: style.signalText,
        closeIconColor: style.text,
      ),
      navigationBarTheme: base.navigationBarTheme.copyWith(
        elevation: 0,
        backgroundColor: style.ground.withValues(alpha: 0.96),
        indicatorColor: Colors.transparent,
        indicatorShape: const RoundedRectangleBorder(),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        labelTextStyle: WidgetStateProperty<TextStyle?>.fromMap({
          WidgetState.selected: text.labelSmall?.copyWith(
            color: style.signalText,
            fontWeight: FontWeight.w700,
          ),
          WidgetState.any: text.labelSmall?.copyWith(color: style.textSoft),
        }),
        iconTheme: WidgetStateProperty<IconThemeData?>.fromMap({
          WidgetState.selected: IconThemeData(color: style.signalText),
          WidgetState.any: IconThemeData(color: style.textSoft),
        }),
      ),
      floatingActionButtonTheme: base.floatingActionButtonTheme.copyWith(
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: N77CutBorder(
          side: BorderSide(color: style.actEdge, width: 1.5),
          cuts: const N77Cuts.across(14),
        ),
        backgroundColor: style.act,
        foregroundColor: style.onAct,
        extendedTextStyle: text.labelLarge,
      ),
      scrollbarTheme: ScrollbarThemeData(
        radius: Radius.zero,
        thickness: const WidgetStatePropertyAll(4),
        thumbColor: WidgetStatePropertyAll(style.lineStrong),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: style.signalText,
        selectionColor: style.signal.withValues(alpha: 0.3),
        selectionHandleColor: style.signalText,
      ),
    );
  }
}
