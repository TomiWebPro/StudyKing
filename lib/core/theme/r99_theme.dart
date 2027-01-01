import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter/services.dart';
import 'package:studyking/core/theme/r99_shapes.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_cloth.dart';
import 'package:studyking/core/widgets/r99/r99_page_transitions.dart';
import 'package:studyking/core/widgets/r99/r99_press.dart';

/// Ink of a chip label. Changing the theme blends it like any other colour,
/// which `WidgetStateColor.fromMap` does not survive.
class _ChipInk extends WidgetStateColor {
  _ChipInk(this.style) : super(style.text.toARGB32());

  final R99Style style;

  @override
  Color resolve(Set<WidgetState> states) {
    if (states.contains(WidgetState.disabled)) return style.textFaint;
    if (states.contains(WidgetState.selected)) return style.accentText;
    return style.text;
  }

  @override
  bool operator ==(Object other) => other is _ChipInk && other.style == style;

  @override
  int get hashCode => style.hashCode;
}

/// Turns the regular component theme into the 1999 one.
///
/// [apply] starts from the theme every other style uses, so touch targets,
/// font scaling and any component not named here keep behaving the same.
abstract final class R99Theme {
  static ColorScheme scheme(Brightness brightness) =>
      brightness == Brightness.dark ? _nightScheme : _paperScheme;

  // Material code reaches for `primary` to tint icons and small marks. With
  // rust there, every card would shout; camel leaves rust to the one button
  // and the current item, which the component themes below set by hand.
  static const ColorScheme _nightScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFFC9A07B),
    onPrimary: Color(0xFF1E150C),
    primaryContainer: Color(0xFF3B2D22),
    onPrimaryContainer: Color(0xFFF0DCC4),
    secondary: Color(0xFF9DB4BF),
    onSecondary: Color(0xFF14201F),
    secondaryContainer: Color(0xFF332E28),
    onSecondaryContainer: Color(0xFFE9E1D2),
    tertiary: Color(0xFFD9BB7A),
    onTertiary: Color(0xFF241A06),
    tertiaryContainer: Color(0xFF42351A),
    onTertiaryContainer: Color(0xFFF7E6C2),
    error: Color(0xFFF08A80),
    onError: Color(0xFF2B0705),
    errorContainer: Color(0xFF3F1F1A),
    onErrorContainer: Color(0xFFFFDDD8),
    surface: Color(0xFF1A1815),
    onSurface: Color(0xFFE6E2DD),
    onSurfaceVariant: Color(0xFFBDB3AA),
    surfaceContainerLowest: Color(0xFF12110F),
    surfaceContainerLow: Color(0xFF1E1B18),
    surfaceContainer: Color(0xFF242120),
    surfaceContainerHigh: Color(0xFF2B2724),
    surfaceContainerHighest: Color(0xFF36312C),
    outline: Color(0xFF8F857A),
    outlineVariant: Color(0xFF3F3932),
    inverseSurface: Color(0xFFE8E2D8),
    onInverseSurface: Color(0xFF2B2723),
    inversePrimary: Color(0xFF7A4B25),
    surfaceTint: Colors.transparent,
  );

  static const ColorScheme _paperScheme = ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF7A4B25),
    onPrimary: Color(0xFFFFFBF4),
    primaryContainer: Color(0xFFE3CDB2),
    onPrimaryContainer: Color(0xFF3E2410),
    secondary: Color(0xFF2F4552),
    onSecondary: Color(0xFFFFFBF4),
    secondaryContainer: Color(0xFFDCD3C1),
    onSecondaryContainer: Color(0xFF332C22),
    tertiary: Color(0xFF65490F),
    onTertiary: Color(0xFFFFFBF4),
    tertiaryContainer: Color(0xFFEADAB2),
    onTertiaryContainer: Color(0xFF3A2904),
    error: Color(0xFF98252A),
    onError: Color(0xFFFFFBF4),
    errorContainer: Color(0xFFEFD8CB),
    onErrorContainer: Color(0xFF5E1714),
    surface: Color(0xFFE8E2D8),
    onSurface: Color(0xFF2B2723),
    onSurfaceVariant: Color(0xFF514A43),
    surfaceContainerLowest: Color(0xFFFBF8F2),
    surfaceContainerLow: Color(0xFFF2EDE3),
    surfaceContainer: Color(0xFFEDE7DC),
    surfaceContainerHigh: Color(0xFFE3DBCD),
    surfaceContainerHighest: Color(0xFFD7CDB9),
    outline: Color(0xFF756B5F),
    outlineVariant: Color(0xFFBDB19E),
    inverseSurface: Color(0xFF2B2723),
    onInverseSurface: Color(0xFFE6E2DD),
    inversePrimary: Color(0xFFC9A07B),
    surfaceTint: Colors.transparent,
  );

  // UnderlineTabIndicator has no ==, so a new one per build would make equal
  // themes differ and restart the theme animation on every app rebuild.
  static final Decoration _nightTab = _tabLine(R99Style.night);
  static final Decoration _paperTab = _tabLine(R99Style.paperDay);

  static Decoration _tabLine(R99Style style) => UnderlineTabIndicator(
    borderRadius: BorderRadius.zero,
    borderSide: BorderSide(color: style.accentText, width: 2),
  );

  /// Didone only from headline size up: its hairlines vanish in small type,
  /// so titles, labels and running text are set in the book serif.
  static TextTheme _textTheme(TextTheme base) {
    TextStyle? set(
      TextStyle? style, {
      String family = R99Type.text,
      FontWeight? weight,
      double spacing = 0,
      double? height,
    }) => style?.copyWith(
      fontFamily: family,
      fontFamilyFallback: R99Type.fallback,
      fontWeight: weight,
      letterSpacing: spacing,
      height: height,
    );

    // The bundled Didone has two weights; asking for 700 would smear a
    // synthetic bold over its hairlines.
    TextStyle? poster(TextStyle? style, double height) => set(
      style,
      family: R99Type.family,
      weight: FontWeight.w600,
      spacing: 0.2,
      height: height,
    );
    TextStyle? title(TextStyle? style) =>
        set(style, weight: FontWeight.w600, spacing: 0.2, height: 1.35);
    TextStyle? label(TextStyle? style) =>
        set(style, weight: FontWeight.w600, spacing: 0.5);
    return TextTheme(
      displayLarge: poster(base.displayLarge, 1.0),
      displayMedium: poster(base.displayMedium, 1.02),
      displaySmall: poster(base.displaySmall, 1.08),
      headlineLarge: poster(base.headlineLarge, 1.12),
      headlineMedium: poster(base.headlineMedium, 1.15),
      headlineSmall: poster(base.headlineSmall, 1.2),
      titleLarge: title(base.titleLarge),
      titleMedium: title(base.titleMedium),
      titleSmall: title(base.titleSmall),
      bodyLarge: set(base.bodyLarge, height: 1.7),
      bodyMedium: set(base.bodyMedium, height: 1.6),
      bodySmall: set(base.bodySmall, spacing: 0.1, height: 1.5),
      labelLarge: label(base.labelLarge),
      labelMedium: label(base.labelMedium),
      labelSmall: label(base.labelSmall),
    );
  }

  static ThemeData apply(ThemeData base, R99Style style) {
    final colors = base.colorScheme;
    final text = _textTheme(base.textTheme);
    final strong = BorderSide(color: style.lineStrong);

    final lamp = R99Lamp.of(style);

    final wash = WidgetStateProperty<Color?>.fromMap({
      WidgetState.pressed: style.text.withValues(alpha: 0.1),
      WidgetState.focused: style.text.withValues(alpha: 0.1),
      WidgetState.hovered: style.text.withValues(alpha: 0.045),
    });
    // What has a body of its own answers with that, and shows a ring when it
    // has the focus. See [R99Press].
    const none = WidgetStatePropertyAll(Colors.transparent);
    const reach = WidgetStatePropertyAll<OutlinedBorder>(R99ReachBorder());
    final ink = WidgetStateProperty<Color?>.fromMap({
      WidgetState.pressed: style.text.withValues(alpha: 0.1),
      WidgetState.hovered: style.text.withValues(alpha: 0.045),
      WidgetState.any: Colors.transparent,
    });
    final disabledText = style.text.withValues(alpha: 0.4);

    ButtonStyle filled(ButtonStyle? from) =>
        (from ?? const ButtonStyle()).copyWith(
          shape: reach,
          side: const WidgetStatePropertyAll(BorderSide.none),
          elevation: const WidgetStatePropertyAll(0),
          overlayColor: none,
          backgroundColor: none,
          backgroundBuilder: R99Press.board,
          foregroundColor: WidgetStateProperty<Color?>.fromMap({
            WidgetState.disabled: disabledText,
            WidgetState.any: style.onAccent,
          }),
        );

    InputBorder underline(Color color, [double width = 1]) =>
        UnderlineInputBorder(
          borderRadius: BorderRadius.zero,
          borderSide: BorderSide(color: color, width: width),
        );

    return base.copyWith(
      extensions: [...base.extensions.values, style],
      primaryColor: colors.primary,
      scaffoldBackgroundColor: Colors.transparent,
      canvasColor: style.panelSolid,
      splashFactory: NoSplash.splashFactory,
      hoverColor: style.text.withValues(alpha: 0.045),
      focusColor: style.text.withValues(alpha: 0.1),
      highlightColor: style.text.withValues(alpha: 0.06),
      textTheme: text,
      primaryTextTheme: _textTheme(base.primaryTextTheme),
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: R99PageTransitionsBuilder(),
          TargetPlatform.fuchsia: R99PageTransitionsBuilder(),
          TargetPlatform.iOS: R99CupertinoPageTransitionsBuilder(),
          TargetPlatform.linux: R99PageTransitionsBuilder(),
          TargetPlatform.macOS: R99PageTransitionsBuilder(),
          TargetPlatform.windows: R99PageTransitionsBuilder(),
        },
      ),
      appBarTheme: base.appBarTheme.copyWith(
        // Text sliding under the bar needs something to slide under.
        backgroundColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.scrolledUnder)
              ? style.background.withValues(alpha: 0.94)
              : style.background.withValues(alpha: 0),
        ),
        foregroundColor: style.text,
        titleTextStyle: text.titleLarge?.copyWith(color: style.text),
        // A transparent bar would be read as black, whatever is behind it.
        systemOverlayStyle: style.isDark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
      ),
      cardTheme: base.cardTheme.copyWith(
        color: Colors.transparent,
        margin: EdgeInsets.zero,
        shape: R99RuleBorder(color: style.lineStrong),
        clipBehavior: Clip.hardEdge,
      ),
      dividerTheme: DividerThemeData(color: style.line, thickness: 1),
      listTileTheme: base.listTileTheme.copyWith(
        iconColor: style.textMuted,
        titleTextStyle: text.bodyLarge?.copyWith(color: style.text),
        subtitleTextStyle: text.bodySmall?.copyWith(color: style.textMuted),
        selectedColor: style.accentText,
        shape: const RoundedRectangleBorder(),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: base.iconButtonTheme.style?.copyWith(
          shape: reach,
          overlayColor: ink,
          backgroundBuilder: R99Press.ink,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: filled(base.filledButtonTheme.style),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: filled(base.elevatedButtonTheme.style),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: base.outlinedButtonTheme.style?.copyWith(
          shape: reach,
          side: const WidgetStatePropertyAll(BorderSide.none),
          overlayColor: none,
          backgroundBuilder: R99Press.plate,
          foregroundColor: WidgetStateProperty<Color?>.fromMap({
            WidgetState.disabled: disabledText,
            WidgetState.any: style.text,
          }),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: base.textButtonTheme.style?.copyWith(
          shape: reach,
          overlayColor: ink,
          backgroundBuilder: R99Press.ink,
          foregroundColor: WidgetStateProperty<Color?>.fromMap({
            WidgetState.disabled: disabledText,
            WidgetState.any: style.accentText,
          }),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: base.segmentedButtonTheme.style?.copyWith(
          shape: WidgetStatePropertyAll(
            R99TrayBorder(
              shade: lamp.hollow.withValues(alpha: lamp.hollow.a / 2),
            ),
          ),
          side: WidgetStatePropertyAll(strong),
          textStyle: WidgetStatePropertyAll(text.labelLarge),
          overlayColor: wash,
          backgroundColor: WidgetStateProperty<Color?>.fromMap({
            WidgetState.disabled: null,
            // Not grey: that is what is out of use.
            WidgetState.selected: style.accent.withValues(alpha: 0.14),
          }),
          foregroundColor: WidgetStateProperty<Color?>.fromMap({
            WidgetState.disabled: null,
            WidgetState.selected: style.accentText,
            WidgetState.any: style.textMuted,
          }),
        ),
      ),
      tabBarTheme: base.tabBarTheme.copyWith(
        indicator: style.isDark ? _nightTab : _paperTab,
        dividerColor: style.line,
        labelColor: style.accentText,
        unselectedLabelColor: style.textMuted,
        labelStyle: text.labelLarge,
        unselectedLabelStyle: text.labelLarge,
        overlayColor: wash,
      ),
      chipTheme: base.chipTheme.copyWith(
        // A choice is underlined, not boxed.
        shape: R99TabBorder(
          light: style.isDark
              ? const Color(0x1AFFD9B0)
              : const Color(0x8CFFFFFF),
        ),
        side: WidgetStateBorderSide.fromMap({
          WidgetState.selected: BorderSide(color: style.accentText, width: 2),
          WidgetState.any: BorderSide(color: style.lineStrong),
        }),
        color: const WidgetStatePropertyAll(Colors.transparent),
        showCheckmark: false,
        labelStyle: base.chipTheme.labelStyle?.copyWith(
          fontFamily: R99Type.text,
          fontFamilyFallback: R99Type.fallback,
          letterSpacing: 0.3,
          color: _ChipInk(style),
        ),
      ),
      checkboxTheme: base.checkboxTheme.copyWith(
        shape: const RoundedRectangleBorder(),
        fillColor: WidgetStateProperty<Color?>.fromMap({
          WidgetState.disabled: null,
          WidgetState.selected: style.accent,
        }),
        checkColor: WidgetStatePropertyAll(style.onAccent),
      ),
      sliderTheme: base.sliderTheme.copyWith(
        trackHeight: 2,
        trackShape: const RectangularSliderTrackShape(),
        thumbShape: const R99DiamondThumb(),
        thumbColor: style.accentText,
      ),
      switchTheme: base.switchTheme.copyWith(
        trackColor: WidgetStateProperty<Color?>.fromMap({
          WidgetState.disabled: null,
          WidgetState.selected: style.accent,
          WidgetState.any: Colors.transparent,
        }),
        thumbColor: WidgetStateProperty<Color?>.fromMap({
          WidgetState.disabled: null,
          WidgetState.selected: R99Style.night.paper,
          WidgetState.any: style.textMuted,
        }),
        trackOutlineWidth: const WidgetStatePropertyAll(1.25),
        trackOutlineColor: WidgetStateProperty<Color?>.fromMap({
          WidgetState.selected: style.accent,
          WidgetState.any: colors.outline,
        }),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: style.accentText,
        linearTrackColor: style.line,
        circularTrackColor: Colors.transparent,
        linearMinHeight: 3,
        borderRadius: BorderRadius.zero,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: style.panelSolid,
        shape: Border(top: strong),
        dragHandleColor: style.lineStrong,
        dragHandleSize: const Size(40, 2),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: style.panelSolid,
        barrierColor: const Color(0xFF0C0D0C).withValues(alpha: 0.7),
        shape: R99FrameBorder(side: strong),
        titleTextStyle: text.headlineSmall?.copyWith(color: style.text),
        contentTextStyle: text.bodyMedium?.copyWith(color: style.text),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: style.panelSolid,
        shape: R99FrameBorder(side: strong, gap: 6),
        textStyle: text.bodyMedium?.copyWith(color: style.text),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(style.panelSolid),
          shape: WidgetStatePropertyAll(R99FrameBorder(side: strong, gap: 6)),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: style.paper),
        textStyle: text.bodySmall?.copyWith(color: style.ink),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        // A slip of paper in the light of the room it lies in.
        backgroundColor: style.isDark
            ? const Color(0xFFDCCFB6)
            : const Color(0xFFF2E9E4),
        shape: const RoundedRectangleBorder(),
        contentTextStyle: text.bodyMedium?.copyWith(color: style.ink),
        actionTextColor: R99Style.paperDay.accentText,
        closeIconColor: style.ink,
      ),
      navigationBarTheme: base.navigationBarTheme.copyWith(
        elevation: 0,
        backgroundColor: style.isDark
            ? const Color(0xF012110F)
            : const Color(0xF0E3DBCD),
        indicatorColor: Colors.transparent,
        indicatorShape: R99NavMark(color: style.accentText),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        labelTextStyle: WidgetStateProperty<TextStyle?>.fromMap({
          WidgetState.selected: text.labelSmall?.copyWith(
            color: style.accentText,
          ),
          WidgetState.any: text.labelSmall?.copyWith(color: style.textMuted),
        }),
        iconTheme: WidgetStateProperty<IconThemeData?>.fromMap({
          WidgetState.selected: IconThemeData(color: style.text),
          WidgetState.any: IconThemeData(color: style.textMuted),
        }),
      ),
      floatingActionButtonTheme: base.floatingActionButtonTheme.copyWith(
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(Radius.circular(2)),
        ),
        backgroundColor: style.accent,
        foregroundColor: style.onAccent,
        extendedTextStyle: text.labelLarge,
      ),
      scrollbarTheme: ScrollbarThemeData(
        radius: Radius.zero,
        thickness: const WidgetStatePropertyAll(4),
        thumbColor: WidgetStatePropertyAll(style.lineStrong),
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: style.accentText,
        selectionColor: style.accent.withValues(alpha: 0.4),
        selectionHandleColor: style.accentText,
      ),
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: style.text.withValues(alpha: 0.05),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 14,
          vertical: 12,
        ),
        border: underline(colors.outline),
        enabledBorder: underline(colors.outline),
        focusedBorder: underline(style.accentText, 2),
        errorBorder: underline(colors.error),
        focusedErrorBorder: underline(colors.error, 2),
        disabledBorder: underline(style.line),
        labelStyle: text.bodyMedium?.copyWith(color: style.textMuted),
        hintStyle: text.bodyMedium?.copyWith(color: style.textMuted),
        errorStyle: text.bodySmall?.copyWith(color: colors.error),
      ),
    );
  }
}
