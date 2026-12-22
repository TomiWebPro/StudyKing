import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:studyking/core/theme/r99_shapes.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_page_transitions.dart';

/// Turns the regular component theme into the 1999 one.
///
/// [apply] starts from the theme every other style uses, so touch targets,
/// font scaling and any component not named here keep behaving the same.
abstract final class R99Theme {
  static ColorScheme scheme(Brightness brightness) =>
      brightness == Brightness.dark ? _nightScheme : _paperScheme;

  static const ColorScheme _nightScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFFE07B45),
    onPrimary: Color(0xFF1A0E07),
    primaryContainer: Color(0xFF45220F),
    onPrimaryContainer: Color(0xFFFFE3D0),
    secondary: Color(0xFFA9BCC4),
    onSecondary: Color(0xFF14201F),
    secondaryContainer: Color(0xFF26343B),
    onSecondaryContainer: Color(0xFFE3ECEF),
    tertiary: Color(0xFFD5B475),
    onTertiary: Color(0xFF241A06),
    tertiaryContainer: Color(0xFF463616),
    onTertiaryContainer: Color(0xFFFBE9C6),
    error: Color(0xFFF7797C),
    onError: Color(0xFF2B0507),
    errorContainer: Color(0xFF4A1518),
    onErrorContainer: Color(0xFFFFDEDE),
    surface: Color(0xFF0B0A09),
    onSurface: Color(0xFFFFFDE9),
    onSurfaceVariant: Color(0xFFC9C2B4),
    surfaceContainerLowest: Color(0xFF070606),
    surfaceContainerLow: Color(0xFF12100E),
    surfaceContainer: Color(0xFF171412),
    surfaceContainerHigh: Color(0xFF1D1916),
    surfaceContainerHighest: Color(0xFF2A241F),
    outline: Color(0xFF8F8676),
    outlineVariant: Color(0xFF3B352D),
    inverseSurface: Color(0xFFE9DCCD),
    onInverseSurface: Color(0xFF171310),
    inversePrimary: Color(0xFF86390F),
    surfaceTint: Colors.transparent,
  );

  static const ColorScheme _paperScheme = ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF86390F),
    onPrimary: Color(0xFFFFFDF0),
    primaryContainer: Color(0xFFF3D3BE),
    onPrimaryContainer: Color(0xFF4A1D05),
    secondary: Color(0xFF3D525A),
    onSecondary: Color(0xFFFFFDF0),
    secondaryContainer: Color(0xFFD3DCDC),
    onSecondaryContainer: Color(0xFF1E2F35),
    tertiary: Color(0xFF6B4E12),
    onTertiary: Color(0xFFFFFDF0),
    tertiaryContainer: Color(0xFFEEDDB4),
    onTertiaryContainer: Color(0xFF3A2904),
    error: Color(0xFF98252A),
    onError: Color(0xFFFFFDF0),
    errorContainer: Color(0xFFF4CFCB),
    onErrorContainer: Color(0xFF520E12),
    surface: Color(0xFFE4D6C3),
    onSurface: Color(0xFF171310),
    onSurfaceVariant: Color(0xFF514A41),
    surfaceContainerLowest: Color(0xFFFBF6EC),
    surfaceContainerLow: Color(0xFFF4ECDF),
    surfaceContainer: Color(0xFFEFE4D4),
    surfaceContainerHigh: Color(0xFFEBDFCD),
    surfaceContainerHighest: Color(0xFFDDCDB7),
    outline: Color(0xFF746A5D),
    outlineVariant: Color(0xFFBFAE97),
    inverseSurface: Color(0xFF171310),
    onInverseSurface: Color(0xFFFFFDE9),
    inversePrimary: Color(0xFFE07B45),
    surfaceTint: Colors.transparent,
  );

  // UnderlineTabIndicator has no ==, so a new one per build would make equal
  // themes differ and restart the theme animation on every app rebuild.
  static final Decoration _nightTab = _tabLine(R99Style.night);
  static final Decoration _paperTab = _tabLine(R99Style.paperDay);

  static Decoration _tabLine(R99Style style) => UnderlineTabIndicator(
    borderRadius: BorderRadius.zero,
    borderSide: BorderSide(color: style.accent, width: 2),
  );

  /// Bodoni has a small x-height and hairline joins, so running text is set
  /// larger than the same role in Roboto to stay as readable.
  static const double _reading = 1.08;
  static const double _label = 1.05;

  static TextTheme _textTheme(TextTheme base) {
    TextStyle? set(
      TextStyle? style, {
      FontWeight? weight,
      double spacing = 0,
      double? height,
      double grow = 1,
    }) => style?.copyWith(
      fontSize: (style.fontSize ?? 16) * grow,
      fontFamily: R99Type.family,
      fontFamilyFallback: R99Type.fallback,
      fontWeight: weight,
      letterSpacing: spacing,
      height: height,
    );

    // The bundled cut has two weights; asking for 700 would smear a
    // synthetic bold over the hairlines.
    const heading = FontWeight.w600;
    return TextTheme(
      displayLarge: set(
        base.displayLarge,
        weight: heading,
        spacing: 0.4,
        height: 1.08,
      ),
      displayMedium: set(
        base.displayMedium,
        weight: heading,
        spacing: 0.4,
        height: 1.1,
      ),
      displaySmall: set(
        base.displaySmall,
        weight: heading,
        spacing: 0.3,
        height: 1.15,
      ),
      headlineLarge: set(base.headlineLarge, weight: heading, spacing: 0.3),
      headlineMedium: set(base.headlineMedium, weight: heading, spacing: 0.3),
      headlineSmall: set(base.headlineSmall, weight: heading, spacing: 0.3),
      titleLarge: set(base.titleLarge, weight: heading, spacing: 0.5),
      titleMedium: set(base.titleMedium, weight: heading, spacing: 0.3),
      titleSmall: set(base.titleSmall, weight: heading, spacing: 0.3),
      bodyLarge: set(
        base.bodyLarge,
        grow: _reading,
        spacing: 0.15,
        height: 1.6,
      ),
      bodyMedium: set(
        base.bodyMedium,
        grow: _reading,
        spacing: 0.15,
        height: 1.5,
      ),
      bodySmall: set(base.bodySmall, grow: _reading, spacing: 0.2, height: 1.4),
      labelLarge: set(
        base.labelLarge,
        grow: _label,
        weight: heading,
        spacing: 0.7,
      ),
      labelMedium: set(
        base.labelMedium,
        grow: _label,
        weight: heading,
        spacing: 0.7,
      ),
      labelSmall: set(
        base.labelSmall,
        grow: _label,
        weight: heading,
        spacing: 0.7,
      ),
    );
  }

  static ThemeData apply(ThemeData base, R99Style style) {
    final colors = base.colorScheme;
    final text = _textTheme(base.textTheme);
    final hairline = BorderSide(color: style.line);
    final strong = BorderSide(color: style.lineStrong);
    final accent = BorderSide(color: style.accent);

    // Pressing pushes a control into the page: states darken, never glow.
    final sink = WidgetStateProperty<Color?>.fromMap({
      WidgetState.pressed: Colors.black.withValues(alpha: 0.22),
      WidgetState.focused: style.text.withValues(alpha: 0.1),
      WidgetState.hovered: Colors.black.withValues(alpha: 0.08),
    });
    final wash = WidgetStateProperty<Color?>.fromMap({
      WidgetState.pressed: style.text.withValues(alpha: 0.1),
      WidgetState.focused: style.text.withValues(alpha: 0.1),
      WidgetState.hovered: style.text.withValues(alpha: 0.045),
    });
    final disabledFill = style.text.withValues(alpha: 0.1);
    final disabledText = style.text.withValues(alpha: 0.4);

    ButtonStyle filled(ButtonStyle? from) =>
        (from ?? const ButtonStyle()).copyWith(
          shape: const WidgetStatePropertyAll(R99CutBorder(cut: 10)),
          textStyle: WidgetStatePropertyAll(text.labelLarge),
          overlayColor: sink,
          backgroundColor: WidgetStateProperty<Color?>.fromMap({
            WidgetState.disabled: disabledFill,
            WidgetState.any: style.accent,
          }),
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
        backgroundColor: Colors.transparent,
        foregroundColor: style.text,
        titleTextStyle: text.titleLarge?.copyWith(color: style.text),
        shape: Border(bottom: hairline),
        // A transparent bar would be read as black, whatever is behind it.
        systemOverlayStyle: style.isDark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
      ),
      cardTheme: base.cardTheme.copyWith(
        color: style.panel,
        shape: R99CutBorder(side: hairline, cut: 14, ticks: true),
        clipBehavior: Clip.antiAlias,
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
          shape: const WidgetStatePropertyAll(RoundedRectangleBorder()),
          overlayColor: wash,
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
          shape: const WidgetStatePropertyAll(R99CutBorder(cut: 10)),
          side: WidgetStateProperty<BorderSide?>.fromMap({
            WidgetState.disabled: hairline,
            WidgetState.any: strong,
          }),
          textStyle: WidgetStatePropertyAll(text.labelLarge),
          overlayColor: wash,
          foregroundColor: WidgetStateProperty<Color?>.fromMap({
            WidgetState.disabled: disabledText,
            WidgetState.any: style.text,
          }),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: base.textButtonTheme.style?.copyWith(
          shape: const WidgetStatePropertyAll(RoundedRectangleBorder()),
          textStyle: WidgetStatePropertyAll(text.labelLarge),
          overlayColor: wash,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: base.segmentedButtonTheme.style?.copyWith(
          shape: const WidgetStatePropertyAll(RoundedRectangleBorder()),
          side: WidgetStatePropertyAll(strong),
          textStyle: WidgetStatePropertyAll(text.labelLarge),
          overlayColor: wash,
          backgroundColor: WidgetStateProperty<Color?>.fromMap({
            WidgetState.disabled: null,
            WidgetState.selected: style.accent,
          }),
          foregroundColor: WidgetStateProperty<Color?>.fromMap({
            WidgetState.disabled: null,
            WidgetState.selected: style.onAccent,
            WidgetState.any: style.textMuted,
          }),
        ),
      ),
      tabBarTheme: base.tabBarTheme.copyWith(
        indicator: style.isDark ? _nightTab : _paperTab,
        dividerColor: style.line,
        labelColor: style.text,
        unselectedLabelColor: style.textMuted,
        labelStyle: text.labelLarge,
        unselectedLabelStyle: text.labelLarge,
        overlayColor: wash,
      ),
      chipTheme: base.chipTheme.copyWith(
        shape: R99CutBorder(side: hairline, cut: 6),
        side: strong,
        backgroundColor: Colors.transparent,
        selectedColor: colors.primaryContainer,
        labelStyle: base.chipTheme.labelStyle?.copyWith(
          fontFamily: R99Type.family,
          fontFamilyFallback: R99Type.fallback,
          letterSpacing: 0.6,
        ),
      ),
      checkboxTheme: base.checkboxTheme.copyWith(
        shape: const RoundedRectangleBorder(),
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
          WidgetState.selected: style.onAccent,
          WidgetState.any: style.textMuted,
        }),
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
        shape: Border(top: accent),
        dragHandleColor: style.lineStrong,
        dragHandleSize: const Size(40, 2),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: style.panelSolid,
        barrierColor: Colors.black.withValues(alpha: 0.72),
        shape: R99CutBorder(side: accent, cut: 18, ticks: true),
        titleTextStyle: text.headlineSmall?.copyWith(color: style.text),
        contentTextStyle: text.bodyMedium?.copyWith(color: style.text),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: style.panelSolid,
        shape: Border.fromBorderSide(strong),
        textStyle: text.bodyMedium?.copyWith(color: style.text),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(style.panelSolid),
          shape: const WidgetStatePropertyAll(RoundedRectangleBorder()),
          side: WidgetStatePropertyAll(strong),
        ),
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(color: style.paper),
        textStyle: text.bodySmall?.copyWith(color: const Color(0xFF171310)),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: const Color(0xFFEFE4D8),
        shape: const Border(
          left: BorderSide(color: Color(0xFF9A4620), width: 4),
        ),
        contentTextStyle: text.bodyMedium?.copyWith(
          color: const Color(0xFF2A2320),
        ),
        actionTextColor: const Color(0xFF86390F),
        closeIconColor: const Color(0xFF2A2320),
      ),
      navigationBarTheme: base.navigationBarTheme.copyWith(
        elevation: 0,
        backgroundColor: style.isDark
            ? const Color(0xE6070606)
            : const Color(0xE6EBDFCD),
        indicatorColor: Colors.transparent,
        indicatorShape: R99NavMark(color: style.accentText),
        overlayColor: const WidgetStatePropertyAll(Colors.transparent),
        labelTextStyle: WidgetStateProperty<TextStyle?>.fromMap({
          WidgetState.selected: text.labelSmall?.copyWith(color: style.text),
          WidgetState.any: text.labelSmall?.copyWith(color: style.textMuted),
        }),
        iconTheme: WidgetStateProperty<IconThemeData?>.fromMap({
          WidgetState.selected: IconThemeData(color: style.text),
          WidgetState.any: IconThemeData(color: style.textMuted),
        }),
      ),
      navigationRailTheme: base.navigationRailTheme.copyWith(
        backgroundColor: style.isDark
            ? const Color(0x99070606)
            : const Color(0x80EBDFCD),
        indicatorColor: Colors.transparent,
        indicatorShape: R99NavMark(color: style.accentText, above: false),
        selectedIconTheme: IconThemeData(color: style.text),
        unselectedIconTheme: IconThemeData(color: style.textMuted),
        selectedLabelTextStyle: text.labelMedium?.copyWith(color: style.text),
        unselectedLabelTextStyle: text.labelMedium?.copyWith(
          color: style.textMuted,
        ),
      ),
      floatingActionButtonTheme: base.floatingActionButtonTheme.copyWith(
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: const R99CutBorder(cut: 12),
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
