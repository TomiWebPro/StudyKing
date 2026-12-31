import 'package:flutter/material.dart';
import 'package:studyking/core/widgets/r99/r99_press.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/n77_shapes.dart';
import 'package:studyking/core/theme/n77_style.dart';
import 'package:studyking/core/theme/n77_theme.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/theme/r99_theme.dart';
import 'llm_task_status.dart';

/// Carries the user's "large touch targets" accessibility preference on
/// the [ThemeData] so helpers such as [AppTheme.destructiveButtonStyle]
/// can size themselves from the theme instead of relying on every caller
/// remembering to pass the flag (#771).
class AppTouchTargetsExtension extends ThemeExtension<AppTouchTargetsExtension> {
  final bool largeTouchTargets;

  const AppTouchTargetsExtension({this.largeTouchTargets = false});

  @override
  AppTouchTargetsExtension copyWith({bool? largeTouchTargets}) {
    return AppTouchTargetsExtension(
      largeTouchTargets: largeTouchTargets ?? this.largeTouchTargets,
    );
  }

  @override
  AppTouchTargetsExtension lerp(ThemeExtension<AppTouchTargetsExtension>? other, double t) {
    if (other is! AppTouchTargetsExtension) return this;
    return AppTouchTargetsExtension(
      largeTouchTargets: t < 0.5 ? largeTouchTargets : other.largeTouchTargets,
    );
  }

  // Value equality keeps ThemeData comparable: without it every rebuilt theme
  // is unequal, so theme dependents rebuild and the theme animation restarts
  // even when no setting changed (#2527).
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppTouchTargetsExtension &&
          other.largeTouchTargets == largeTouchTargets;

  @override
  int get hashCode => largeTouchTargets.hashCode;
}

/// Resolves chip label colors across widget states so setting a custom
/// [ChipThemeData.labelStyle] in [AppTheme] does not drop Material 3's
/// foreground colors and fall back to white text.
class _ChipLabelColor extends WidgetStateColor {
  _ChipLabelColor({
    required this.defaultColor,
    required this.selectedColor,
    required this.disabledColor,
  }) : super(defaultColor.toARGB32());

  final Color defaultColor;
  final Color selectedColor;
  final Color disabledColor;

  @override
  Color resolve(Set<WidgetState> states) {
    if (states.contains(WidgetState.disabled)) {
      return disabledColor;
    }
    if (states.contains(WidgetState.selected)) {
      return selectedColor;
    }
    return defaultColor;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _ChipLabelColor &&
          defaultColor == other.defaultColor &&
          selectedColor == other.selectedColor &&
          disabledColor == other.disabledColor;

  @override
  int get hashCode => Object.hash(defaultColor, selectedColor, disabledColor);
}

/// Value-equal focused-state ring, so identically configured [ThemeData]
/// instances stay equal (#2527, #3948).
class _FocusRingSide extends WidgetStateProperty<BorderSide?> {
  _FocusRingSide(this.ringColor, {this.idle});

  final Color ringColor;
  final BorderSide? idle;

  @override
  BorderSide? resolve(Set<WidgetState> states) =>
      states.contains(WidgetState.focused)
      ? BorderSide(color: ringColor, width: 2)
      : idle;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _FocusRingSide &&
          other.ringColor == ringColor &&
          other.idle == idle;

  @override
  int get hashCode => Object.hash(ringColor, idle);
}

/// Resolves navigation destination label colors across widget states so the
/// user-scaled [TextTheme.labelSmall] keeps Material 3's foreground colors
/// instead of falling back to the inherited [ColorScheme.onSurface].
class _NavigationLabelTextStyle extends WidgetStateProperty<TextStyle?> {
  _NavigationLabelTextStyle({
    required this.base,
    required this.colorScheme,
    this.strongSelection = false,
  });

  final TextStyle? base;
  final ColorScheme colorScheme;

  /// Sets the label of the open tab in a heavier weight.
  final bool strongSelection;

  @override
  TextStyle? resolve(Set<WidgetState> states) {
    if (states.contains(WidgetState.disabled)) {
      return base?.copyWith(
        color: colorScheme.onSurfaceVariant.withValues(alpha: 0.38),
      );
    }
    if (states.contains(WidgetState.selected)) {
      return base?.copyWith(
        color: colorScheme.onSurface,
        fontWeight: strongSelection ? AppWeight.emphasis : null,
      );
    }
    return base?.copyWith(color: colorScheme.onSurfaceVariant);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is _NavigationLabelTextStyle &&
          base == other.base &&
          strongSelection == other.strongSelection &&
          colorScheme == other.colorScheme;

  @override
  int get hashCode => Object.hash(base, colorScheme, strongSelection);
}

class AppTheme {
  /// [tracked] sets the letter spacing of the standard interface: headings
  /// close up as they grow, running text keeps Material's own. The experimental
  /// styles bring their own.
  static TextTheme createTextTheme(double fontSize, {bool tracked = true}) {
    double? tracking(double size, double em) =>
        tracked ? fontSize * size / 16 * em : null;
    return TextTheme(
      displayLarge: TextStyle(
        fontSize: fontSize * 44 / 16,
        letterSpacing: tracking(44, -0.022),
        height: 1.2,
        fontWeight: AppWeight.emphasis,
      ),
      displayMedium: TextStyle(
        fontSize: fontSize * 36 / 16,
        letterSpacing: tracking(36, -0.02),
        height: 1.25,
        fontWeight: AppWeight.emphasis,
      ),
      displaySmall: TextStyle(
        fontSize: fontSize * 32 / 16,
        letterSpacing: tracking(32, -0.018),
        height: 1.3,
        fontWeight: AppWeight.emphasis,
      ),
      headlineLarge: TextStyle(
        fontSize: fontSize * 28 / 16,
        letterSpacing: tracking(28, -0.016),
        height: 1.3,
        fontWeight: AppWeight.title,
      ),
      headlineMedium: TextStyle(
        fontSize: fontSize * 26 / 16,
        letterSpacing: tracking(26, -0.015),
        height: 1.35,
        fontWeight: AppWeight.title,
      ),
      headlineSmall: TextStyle(
        fontSize: fontSize * 24 / 16,
        letterSpacing: tracking(24, -0.014),
        height: 1.4,
        fontWeight: AppWeight.title,
      ),
      titleLarge: TextStyle(
        fontSize: fontSize * 22 / 16,
        letterSpacing: tracking(22, -0.012),
        height: 1.3,
        fontWeight: AppWeight.title,
      ),
      titleMedium: TextStyle(
        fontSize: fontSize * 18 / 16,
        letterSpacing: tracking(18, -0.006),
        height: 1.35,
        fontWeight: AppWeight.title,
      ),
      titleSmall: TextStyle(
        fontSize: fontSize * 17 / 16,
        letterSpacing: tracking(17, -0.004),
        height: 1.35,
        fontWeight: AppWeight.title,
      ),
      bodyLarge: TextStyle(
        fontSize: fontSize * 16 / 16,
        height: 1.5,
        fontWeight: AppWeight.regular,
      ),
      bodyMedium: TextStyle(
        fontSize: fontSize * 15 / 16,
        height: 1.4,
        fontWeight: AppWeight.regular,
      ),
      bodySmall: TextStyle(
        fontSize: fontSize * 13 / 16,
        height: 1.3,
        fontWeight: AppWeight.regular,
      ),
      labelLarge: TextStyle(
        fontSize: fontSize * 14 / 16,
        height: 1.4,
        fontWeight: AppWeight.medium,
      ),
      labelMedium: TextStyle(
        fontSize: fontSize * 12 / 16,
        height: 1.35,
        fontWeight: AppWeight.medium,
      ),
      labelSmall: TextStyle(
        fontSize: fontSize * 11 / 16,
        height: 1.3,
        fontWeight: AppWeight.medium,
      ),
    ).apply(fontFamily: 'Roboto');
  }

  static const double _largeTargetMin = 56;
  static const double _defaultTargetMin = 48;

  /// A 2px keyboard-focus ring for themed buttons (#3948).
  ///
  /// Material's default focus indication is a ~12% tint (~1.2:1 between the
  /// focused and unfocused control); the ring is the explicit indicator that
  /// clears the 3:1 WCAG 2.4.11 focus-appearance guidance. [ringColor] must
  /// contrast with whatever the ring sits on: [ColorScheme.primary] for
  /// transparent controls, [ColorScheme.onPrimary] for primary-filled ones.
  /// [idle] keeps a resting border (e.g. the outlined button's outline).
  static WidgetStateProperty<BorderSide?> _focusRingSide(
    Color ringColor, {
    BorderSide? idle,
  }) => _FocusRingSide(ringColor, idle: idle);

  // RoundSliderOverlayShape has no ==/hashCode, so a fresh instance per
  // _baseTheme call makes otherwise identical ThemeData unequal. Shared
  // const instances keep SliderThemeData value-equal (#2527).
  static const RoundSliderOverlayShape _defaultSliderOverlayShape =
      RoundSliderOverlayShape(overlayRadius: 24);
  static const RoundSliderOverlayShape _largeSliderOverlayShape =
      RoundSliderOverlayShape(overlayRadius: 28);

  static TextStyle? kpiStyle(BuildContext context, {Color? color}) {
    final theme = Theme.of(context);
    return theme.textTheme.titleLarge?.copyWith(
      color:
          color ??
          R99Style.maybeOf(context)?.text ??
          theme.colorScheme.primary,
      fontWeight: AppWeight.emphasis,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  static const double thinProgressHeight = 4;
  static const double regularProgressHeight = 8;
  static BorderRadius get progressRadius => AppRadius.circularXs;

  /// Sheets, form fields and progress bands sit one tone above cards.
  static Color nestedSurface(ColorScheme colors) =>
      colors.brightness == Brightness.dark
      ? colors.surfaceContainerHigh
      : colors.surfaceContainerLow;

  /// Form fields read as paper in the light: white, held by their outline.
  static Color fieldFill(ColorScheme colors) =>
      colors.brightness == Brightness.dark
      ? colors.surfaceContainerHigh
      : colors.surfaceContainerLowest;

  /// The soft shade a raised card casts in the standard interface.
  static Color cardShadow(ColorScheme colors) =>
      colors.brightness == Brightness.dark
      ? const Color(0x66000000)
      : const Color(0x2E12403A);

  /// The decoration of a [Card] in the current theme, for a card that has to
  /// paint its own box.
  static BoxDecoration cardDecoration(
    BuildContext context, {
    double radius = AppRadius.md,
  }) {
    final theme = Theme.of(context);
    final shape = theme.cardTheme.shape;
    return BoxDecoration(
      color:
          theme.cardTheme.color ?? theme.colorScheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(AppRadius.resolve(radius)),
      border: shape is OutlinedBorder && shape.side != BorderSide.none
          ? Border.fromBorderSide(shape.side)
          : null,
      boxShadow: [
        BoxShadow(
          color: cardShadow(theme.colorScheme).withValues(
            alpha: theme.brightness == Brightness.dark ? .2 : .06,
          ),
          blurRadius: 8,
          offset: const Offset(0, 2),
        ),
      ],
    );
  }

  /// Semantic fills need more pigment against dark cards.
  static Color surfaceTint(ColorScheme colors, Color accent) => accent
      .withValues(alpha: colors.brightness == Brightness.dark ? .15 : .10);

  /// Categorical chart accents. Error colors are reserved for failures.
  static List<Color> chartSeriesColors(ColorScheme colors) {
    final dark = colors.brightness == Brightness.dark;
    return [
      colors.primary,
      colors.tertiary,
      colors.secondary,
      dark ? const Color(0xFFD4B4FF) : const Color(0xFF7146A5),
      dark ? const Color(0xFFF0D366) : const Color(0xFF826200),
      dark ? const Color(0xFFACD98A) : const Color(0xFF436D27),
    ];
  }

  static ThemeData _baseTheme({
    required ColorScheme colorScheme,
    bool highContrast = false,
    required double fontSize,
    bool largeTouchTargets = false,
    bool standard = true,
  }) {
    // The experimental styles are built on this theme and paint over most of
    // it, so what is new in the standard interface must not reach them.
    final text = createTextTheme(fontSize, tracked: standard);
    // Complete in itself, like the style Material gives a button: the two are
    // animated into each other when the interface style changes, which needs
    // the same `inherit` on both sides.
    final action = standard
        ? WidgetStatePropertyAll<TextStyle?>(
            text.labelLarge?.copyWith(
              inherit: false,
              fontWeight: AppWeight.title,
              textBaseline: TextBaseline.alphabetic,
              leadingDistribution: TextLeadingDistribution.even,
            ),
          )
        : null;
    final light = colorScheme.brightness == Brightness.light;
    final barColor = !standard || highContrast
        ? colorScheme.surfaceContainerHigh
        : light
        ? colorScheme.surfaceContainerLowest
        : colorScheme.surfaceContainerLow;
    return ThemeData(
      useMaterial3: true,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      extensions: [
        AppTouchTargetsExtension(largeTouchTargets: largeTouchTargets),
      ],
      colorScheme: colorScheme,
      scaffoldBackgroundColor: colorScheme.surface,
      disabledColor: colorScheme.onSurface.withValues(alpha: 0.38),
      // Kept as the soft tint for controls without an explicit ring; the
      // >=3:1 keyboard indicator is the focused-state ring below (#3948).
      focusColor: colorScheme.primary.withValues(alpha: 0.12),
      hoverColor: colorScheme.primary.withValues(alpha: 0.06),
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: colorScheme.surface,
        centerTitle: false,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
      ),
      textTheme: text.copyWith(
        bodySmall: text.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
      ),
      listTileTheme: ListTileThemeData(
        subtitleTextStyle: text.bodySmall?.copyWith(color: colorScheme.onSurfaceVariant),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          minimumSize: WidgetStatePropertyAll(
            Size.square(largeTouchTargets ? 56 : 48),
          ),
          visualDensity: VisualDensity.standard,
          side: _focusRingSide(colorScheme.primary),
        ),
      ),
      tabBarTheme: TabBarThemeData(
        indicator: BoxDecoration(
          color: colorScheme.primary,
          borderRadius: AppRadius.circularSm,
        ),
        indicatorSize: TabBarIndicatorSize.tab,
        dividerColor: Colors.transparent,
        labelColor: colorScheme.onPrimary,
        unselectedLabelColor: colorScheme.onSurfaceVariant,
        labelStyle: standard
            ? text.labelLarge?.copyWith(fontWeight: AppWeight.title)
            : text.labelLarge,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(AppRadius.roundedSm),
          textStyle: WidgetStatePropertyAll(text.labelLarge),
          side: WidgetStatePropertyAll(
            BorderSide(color: colorScheme.outlineVariant),
          ),
          foregroundColor: WidgetStateProperty<Color?>.fromMap(
            <WidgetStatesConstraint, Color?>{
              WidgetState.disabled: null,
              WidgetState.selected: colorScheme.onPrimary,
              WidgetState.any: colorScheme.onSurfaceVariant,
            },
          ),
          backgroundColor: WidgetStateProperty<Color?>.fromMap(
            <WidgetStatesConstraint, Color?>{
              // Disabled overrides the selected fill: a disabled selected
              // segment must not keep primary behind a dimmed label.
              WidgetState.disabled: null,
              WidgetState.selected: colorScheme.primary,
            },
          ),
        ),
      ),
      switchTheme: SwitchThemeData(
        materialTapTargetSize: MaterialTapTargetSize.padded,
        trackColor: WidgetStateProperty<Color?>.fromMap(
          <WidgetStatesConstraint, Color?>{
            WidgetState.disabled: null,
            WidgetState.selected: colorScheme.primary,
            WidgetState.any: colorScheme.outline,
          },
        ),
        thumbColor: WidgetStateProperty<Color?>.fromMap(
          <WidgetStatesConstraint, Color?>{
            WidgetState.disabled: null,
            WidgetState.selected: colorScheme.onPrimary,
            // Off-state thumb must stay >=3:1 against the outline track
            // (#852); onSurfaceVariant was only ~1.7:1 (light) / ~1.5:1
            // (dark). The surface color clears 4:1 in both themes.
            WidgetState.any: colorScheme.surface,
          },
        ),
      ),
      checkboxTheme: CheckboxThemeData(
        materialTapTargetSize: MaterialTapTargetSize.padded,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.circularXs,
        ),
        fillColor: WidgetStateProperty<Color?>.fromMap(
          <WidgetStatesConstraint, Color?>{
            WidgetState.selected & ~WidgetState.disabled:
                colorScheme.primary,
          },
        ),
        checkColor: WidgetStatePropertyAll(colorScheme.onPrimary),
        side: BorderSide(color: colorScheme.outline, width: 2),
      ),
      sliderTheme: SliderThemeData(
        trackHeight: 4,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
        // The slider sizes itself to the overlay's preferred height
        // (2 * overlayRadius), so the radius must stay at the 48dp
        // Material touch target (56dp with large touch targets) even
        // though the visual thumb remains 8dp (#995).
        overlayShape: largeTouchTargets
            ? _largeSliderOverlayShape
            : _defaultSliderOverlayShape,
        activeTrackColor: colorScheme.primary,
        // outlineVariant is ~1.4:1 (light) / ~2.3:1 (dark) against the
        // surface; outline reaches >= 3:1 in every theme variant (#1073).
        inactiveTrackColor: colorScheme.outline,
      ),
      chipTheme: ChipThemeData(
        shape: AppRadius.roundedSm,
        // Setting labelStyle overrides Material 3 chip defaults, so include
        // a state-aware color rather than leaving color null (which causes
        // Flutter's DefaultTextStyle inside RawChip to paint white text).
        backgroundColor: standard && !highContrast ? barColor : null,
        side: standard && !highContrast
            ? BorderSide(color: colorScheme.outlineVariant)
            : null,
        labelStyle: (standard ? text.labelMedium : text.labelSmall)?.copyWith(
          color: _ChipLabelColor(
            defaultColor: colorScheme.onSurfaceVariant,
            selectedColor: colorScheme.onSecondaryContainer,
            disabledColor: colorScheme.onSurface,
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        labelPadding: EdgeInsets.symmetric(
          horizontal: 8,
          vertical: largeTouchTargets ? 18 : 4,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        linearMinHeight: standard ? regularProgressHeight : 6,
        borderRadius: progressRadius,
      ),
      cardTheme: CardThemeData(
        elevation: standard ? 1 : 0,
        shadowColor: standard ? cardShadow(colorScheme) : null,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.circularMd,
          side: BorderSide(color: colorScheme.outlineVariant),
        ),
        color: colorScheme.brightness == Brightness.light
            ? colorScheme.surfaceContainerLowest
            : colorScheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colorScheme.primary,
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          minimumSize: Size.square(
            largeTouchTargets ? _largeTargetMin : _defaultTargetMin,
          ),
          shape: AppRadius.roundedSm,
        ).copyWith(
          side: _focusRingSide(colorScheme.primary),
          textStyle: action,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: colorScheme.primary,
          foregroundColor: colorScheme.onPrimary,
          disabledBackgroundColor: colorScheme.onSurface.withValues(
            alpha: 0.12,
          ),
          disabledForegroundColor: colorScheme.onSurface.withValues(
            alpha: 0.38,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          minimumSize: largeTouchTargets
              ? const Size(_largeTargetMin, _largeTargetMin)
              : const Size(_defaultTargetMin, _defaultTargetMin),
          shape: RoundedRectangleBorder(
            borderRadius: AppRadius.circularSm,
          ),
        ).copyWith(
          side: _focusRingSide(colorScheme.onPrimary),
          textStyle: action,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          elevation: 0,
          disabledBackgroundColor: colorScheme.onSurface.withValues(
            alpha: 0.12,
          ),
          disabledForegroundColor: colorScheme.onSurface.withValues(
            alpha: 0.38,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          minimumSize: largeTouchTargets
              ? const Size(_largeTargetMin, _largeTargetMin)
              : const Size(_defaultTargetMin, _defaultTargetMin),
          shape: RoundedRectangleBorder(
            borderRadius: AppRadius.circularSm,
          ),
        ).copyWith(
          side: _focusRingSide(colorScheme.onPrimary),
          textStyle: action,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          elevation: 0,
          disabledForegroundColor: colorScheme.onSurface.withValues(
            alpha: 0.38,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          minimumSize: largeTouchTargets
              ? const Size(_largeTargetMin, _largeTargetMin)
              : const Size(_defaultTargetMin, _defaultTargetMin),
          shape: RoundedRectangleBorder(
            borderRadius: AppRadius.circularSm,
          ),
        ).copyWith(
          textStyle: action,
          side: _focusRingSide(
            colorScheme.primary,
            idle: BorderSide(color: colorScheme.outline),
          ),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        shape: bottomSheetShape,
        backgroundColor: nestedSurface(colorScheme),
      ),
      popupMenuTheme: standard
          ? PopupMenuThemeData(
              shape: RoundedRectangleBorder(
                borderRadius: AppRadius.circularMd,
                side: BorderSide(color: colorScheme.outlineVariant),
              ),
              color: barColor,
              elevation: 4,
              shadowColor: cardShadow(colorScheme),
              surfaceTintColor: Colors.transparent,
            )
          : null,
      navigationBarTheme: NavigationBarThemeData(
        indicatorShape: standard ? const StadiumBorder() : AppRadius.roundedSm,
        // Navigation destinations are already >= 64dp tall in Material 3
        // (the bar is 80dp), so `largeTouchTargets` - which raises 48dp-default
        // controls to 56dp - deliberately does not grow the bar (#292).
        // The bar has a hairline on its edge instead of a shade.
        elevation: standard ? 0 : 2,
        surfaceTintColor: Colors.transparent,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        labelTextStyle: _NavigationLabelTextStyle(
          base: text.labelSmall,
          colorScheme: colorScheme,
          strongSelection: standard,
        ),
        backgroundColor: barColor,
        indicatorColor: highContrast
            ? colorScheme.secondaryContainer
            : colorScheme.primary,
        iconTheme: highContrast
            ? null
            : WidgetStateProperty<IconThemeData?>.fromMap(
                <WidgetStatesConstraint, IconThemeData?>{
                  WidgetState.selected: IconThemeData(
                    color: colorScheme.onPrimary,
                  ),
                  WidgetState.any: IconThemeData(
                    color: colorScheme.onSurfaceVariant,
                  ),
                },
              ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        indicatorShape: standard ? const StadiumBorder() : AppRadius.roundedSm,
        backgroundColor: barColor,
        indicatorColor: highContrast
            ? colorScheme.secondaryContainer
            : colorScheme.primary,
        selectedIconTheme: highContrast
            ? null
            : IconThemeData(color: colorScheme.onPrimary),
        labelType: NavigationRailLabelType.all,
        groupAlignment: -0.8,
        // Same contract as the bar: rail destinations are already >= 64dp
        // tall, so `largeTouchTargets` does not resize the rail (#292).
        minWidth: 80,
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        elevation: 4,
        shape: AppRadius.roundedLg,
        backgroundColor: standard
            ? colorScheme.primary
            : colorScheme.primaryContainer,
        foregroundColor: standard
            ? colorScheme.onPrimary
            : colorScheme.onPrimaryContainer,
        extendedTextStyle: standard
            ? text.labelLarge?.copyWith(fontWeight: AppWeight.title)
            : null,
      ),
      dividerTheme: DividerThemeData(
        color: colorScheme.outlineVariant,
        thickness: 1,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.circularSm,
        ),
      ),
      dialogTheme: DialogThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.circularXl,
        ),
        backgroundColor: standard && !highContrast ? barColor : null,
      ),
      textSelectionTheme: TextSelectionThemeData(
        cursorColor: colorScheme.primary,
        selectionColor: colorScheme.primary.withValues(alpha: 0.3),
        selectionHandleColor: colorScheme.primary,
      ),
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(
          borderRadius: AppRadius.circularSm,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadius.circularSm,
          borderSide: BorderSide(color: colorScheme.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadius.circularSm,
          borderSide: BorderSide(color: colorScheme.primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: AppRadius.circularSm,
          borderSide: BorderSide(color: colorScheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: AppRadius.circularSm,
          borderSide: BorderSide(color: colorScheme.error, width: 2),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: AppRadius.circularSm,
          borderSide: BorderSide(
            color: colorScheme.onSurface.withValues(alpha: 0.12),
          ),
        ),
        labelStyle: TextStyle(color: colorScheme.onSurface),
        hintStyle: TextStyle(color: colorScheme.onSurfaceVariant),
        errorStyle: TextStyle(color: colorScheme.error),
        filled: true,
        fillColor: standard && !highContrast
            ? fieldFill(colorScheme)
            : nestedSurface(colorScheme),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 12,
        ),
      ),
    );
  }

  static ThemeData lightTheme({
    double fontSize = 16,
    bool largeTouchTargets = false,
  }) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF00665D),
      brightness: Brightness.light,
      primary: const Color(0xFF00665D),
      onPrimary: const Color(0xFFFFFFFF),
      primaryContainer: const Color(0xFFC2F2E6),
      onPrimaryContainer: const Color(0xFF003D37),
      secondary: const Color(0xFF28567F),
      onSecondary: const Color(0xFFFFFFFF),
      secondaryContainer: const Color(0xFFD6EAFB),
      onSecondaryContainer: const Color(0xFF133F62),
      tertiary: const Color(0xFF89412C),
      onTertiary: const Color(0xFFFFFFFF),
      tertiaryContainer: const Color(0xFFFFE2D5),
      onTertiaryContainer: const Color(0xFF5D2818),
      surface: const Color(0xFFF2F6F5),
      onSurface: const Color(0xFF192D2C),
      onSurfaceVariant: const Color(0xFF425654),
      surfaceContainerLowest: const Color(0xFFFFFFFF),
      surfaceContainerLow: const Color(0xFFF8FAF9),
      surfaceContainer: const Color(0xFFE9F0EE),
      surfaceContainerHigh: const Color(0xFFE2EBE8),
      surfaceContainerHighest: const Color(0xFFD9E5E1),
      outline: const Color(0xFF647B76),
      outlineVariant: const Color(0xFFD5E0DD),
      error: const Color(0xFFB02337),
      onError: const Color(0xFFFFFFFF),
    );
    return _baseTheme(
      colorScheme: colorScheme,
      fontSize: fontSize,
      largeTouchTargets: largeTouchTargets,
    );
  }

  static ThemeData darkTheme({
    double fontSize = 16,
    bool largeTouchTargets = false,
  }) {
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF70DACA),
      brightness: Brightness.dark,
      primary: const Color(0xFF79DFCB),
      onPrimary: const Color(0xFF003A34),
      primaryContainer: const Color(0xFF0F5049),
      onPrimaryContainer: const Color(0xFFB6F9EA),
      secondary: const Color(0xFF9DCCF3),
      onSecondary: const Color(0xFF07334D),
      secondaryContainer: const Color(0xFF214762),
      onSecondaryContainer: const Color(0xFFD2EAFF),
      tertiary: const Color(0xFFFBB597),
      onTertiary: const Color(0xFF552613),
      tertiaryContainer: const Color(0xFF723920),
      onTertiaryContainer: const Color(0xFFFFDFD1),
      surface: const Color(0xFF0E181A),
      onSurface: const Color(0xFFEDF6F2),
      onSurfaceVariant: const Color(0xFFB7CAC5),
      surfaceContainerLowest: const Color(0xFF0B1618),
      surfaceContainerLow: const Color(0xFF172628),
      surfaceContainer: const Color(0xFF1C2D30),
      surfaceContainerHigh: const Color(0xFF213336),
      surfaceContainerHighest: const Color(0xFF2B4041),
      outline: const Color(0xFF8BA59F),
      outlineVariant: const Color(0xFF33484A),
      error: const Color(0xFFFFABB4),
      onError: const Color(0xFF62001F),
    );
    return _baseTheme(
      colorScheme: colorScheme,
      fontSize: fontSize,
      largeTouchTargets: largeTouchTargets,
    );
  }

  /// The experimental 1999 interface: night in dark mode, printed paper in
  /// light mode.
  static ThemeData archive1999Theme({
    required Brightness brightness,
    double fontSize = 16,
    bool largeTouchTargets = false,
  }) => R99Theme.apply(
    _baseTheme(
      standard: false,
      colorScheme: R99Theme.scheme(brightness),
      fontSize: fontSize,
      largeTouchTargets: largeTouchTargets,
    ),
    R99Style.forBrightness(brightness),
  );

  /// The experimental 2077 interface: the same room above a city.
  static ThemeData city2077Theme({
    required Brightness brightness,
    double fontSize = 16,
    bool largeTouchTargets = false,
  }) => N77Theme.apply(
    _baseTheme(
      standard: false,
      colorScheme: N77Theme.scheme(brightness),
      fontSize: fontSize,
      largeTouchTargets: largeTouchTargets,
    ),
    N77Style.forBrightness(brightness),
  );

  static ThemeData highContrastLightTheme({
    double fontSize = 16,
    bool largeTouchTargets = false,
  }) {
    // High contrast pins the surface family instead of trusting the
    // fromSeed(contrastLevel: 1.0) harmonics: the seeded containers regressed
    // text contrast below the default themes (dark onSurface on the card was
    // 9.37:1 vs 15.80:1 default), and an accessibility mode must never lower
    // contrast (#258). The rest of the scheme still comes from the seed;
    // non-text separation keeps the 1px card border and 2px dividers.
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF00665D),
      brightness: Brightness.light,
      contrastLevel: 1.0,
    ).copyWith(
      surface: const Color(0xFFFFFFFF),
      onSurface: const Color(0xFF000000),
      onSurfaceVariant: const Color(0xFF1A1A1A),
      surfaceContainerLowest: const Color(0xFFFFFFFF),
      surfaceContainerLow: const Color(0xFFFCFDFD),
      surfaceContainer: const Color(0xFFF9FBFB),
      surfaceContainerHigh: const Color(0xFFF6F9F8),
      surfaceContainerHighest: const Color(0xFFF3F7F6),
    );
    final base = _baseTheme(
      highContrast: true,
      colorScheme: colorScheme,
      fontSize: fontSize,
      largeTouchTargets: largeTouchTargets,
    );
    final baseInputTheme = base.inputDecorationTheme;
    return base.copyWith(
      dividerTheme: DividerThemeData(
        color: colorScheme.outlineVariant,
        thickness: 2,
      ),
      cardTheme: CardThemeData(
        elevation: 2,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.circularMd,
          side: BorderSide(color: colorScheme.outline, width: 1),
        ),
        color: colorScheme.surfaceContainerHighest,
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: baseInputTheme.copyWith(
        filled: true,
        fillColor: baseInputTheme.fillColor,
        labelStyle: baseInputTheme.labelStyle,
        hintStyle: baseInputTheme.hintStyle,
        errorStyle: baseInputTheme.errorStyle,
        border: OutlineInputBorder(
          borderRadius: AppRadius.circularSm,
          borderSide: BorderSide(color: colorScheme.outline, width: 2),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadius.circularSm,
          borderSide: BorderSide(color: colorScheme.outline, width: 2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadius.circularSm,
          borderSide: BorderSide(color: colorScheme.primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: AppRadius.circularSm,
          borderSide: BorderSide(color: colorScheme.error, width: 2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: AppRadius.circularSm,
          borderSide: BorderSide(color: colorScheme.error, width: 2),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: AppRadius.circularSm,
          borderSide: BorderSide(
            color: colorScheme.onSurface.withValues(alpha: 0.12),
            width: 2,
          ),
        ),
      ),
    );
  }

  static RoundedRectangleBorder get bottomSheetShape => RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(
      top: Radius.circular(AppRadius.resolve(AppRadius.xl)),
    ),
  );

  /// Low (<60%), developing (60–79%) and strong (80%+) attainment.
  /// Urgency and priority run in the opposite direction to attainment.
  static Color progressColor(double value, BuildContext context) {
    final archive = R99Style.maybeOf(context);
    if (archive != null) {
      // Rust marks places and actions there, so attainment has its own ramp.
      if (value >= 0.8) return archive.positive;
      return value >= 0.6 ? archive.middling : archive.pending;
    }
    if (N77Style.maybeOf(context) case final city?) {
      if (value >= 0.8) return city.good;
      return value >= 0.6 ? city.fair : city.low;
    }
    final cs = Theme.of(context).colorScheme;
    if (value >= 0.8) return cs.primary;
    if (value >= 0.6) return cs.tertiary;
    return cs.brightness == Brightness.dark
        ? const Color(0xFFFFC46B)
        : const Color(0xFF834600);
  }

  static Color urgencyColor(double value, BuildContext context) =>
      progressColor(1 - value, context);

  static Color masteryColor(double value, BuildContext context) =>
      progressColor(value, context);

  /// Maps a plan-priority value to a color on the urgency ramp.
  ///
  /// Priorities are on a 0–10 scale where higher means more important
  /// (see `TopicDependencyModel.calculatePriority` and
  /// `PlannedTopic.priority`); values outside that range are clamped.
  /// 0 is the calmest tone, 10 the most urgent.
  static Color priorityColor(double priority, BuildContext context) =>
      urgencyColor((priority / 10).clamp(0.0, 1.0), context);

  static Color badgeColor(BuildContext context) {
    return Theme.of(context).colorScheme.primary;
  }

  static ButtonStyle destructiveButtonStyle(
    BuildContext context, {
    bool? largeTouchTargets,
  }) {
    final cs = Theme.of(context).colorScheme;
    // Explicit argument wins; otherwise fall back to the theme extension
    // populated from the user's setting, so no caller can forget it (#771).
    final effectiveLargeTouchTargets = largeTouchTargets ??
        Theme.of(context).extension<AppTouchTargetsExtension>()?.largeTouchTargets ??
        false;
    final city = N77Style.maybeOf(context) != null;
    return R99Press.on(context, FilledButton.styleFrom(
      backgroundColor: cs.error,
      foregroundColor: cs.onError,
      disabledBackgroundColor: cs.onSurface.withValues(alpha: 0.12),
      disabledForegroundColor: cs.onSurface.withValues(alpha: 0.38),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      minimumSize: effectiveLargeTouchTargets
          ? const Size(_largeTargetMin, _largeTargetMin)
          : const Size(_defaultTargetMin, _defaultTargetMin),
      side: city ? BorderSide.none : null,
      shape: city
          ? const N77CutBorder()
          : RoundedRectangleBorder(borderRadius: AppRadius.circularSm),
    ));
  }

  /// For a tonal button. In the 2077 interface the theme paints every filled
  /// button as the one thing to do next, and these are not that.
  static ButtonStyle? tonalButtonStyle(BuildContext context) {
    final city = N77Style.maybeOf(context);
    if (city == null) return null;
    final off = city.text.withValues(alpha: 0.42);
    return ButtonStyle(
      backgroundColor: WidgetStatePropertyAll(
        city.signal.withValues(alpha: 0.12),
      ),
      foregroundColor: WidgetStateProperty<Color?>.fromMap({
        WidgetState.disabled: off,
        WidgetState.any: city.signalText,
      }),
      iconColor: WidgetStateProperty<Color?>.fromMap({
        WidgetState.disabled: off,
        WidgetState.any: city.signalText,
      }),
      overlayColor: WidgetStatePropertyAll(city.signal.withValues(alpha: 0.1)),
      side: WidgetStateProperty<BorderSide?>.fromMap({
        WidgetState.disabled: BorderSide(color: city.line),
        WidgetState.focused: BorderSide(color: city.focus, width: 2),
        WidgetState.any: BorderSide(color: city.signal.withValues(alpha: 0.5)),
      }),
    );
  }

  static Color statusColor(LlmTaskStatus status, BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return switch (status) {
      LlmTaskStatus.running => cs.secondary,
      LlmTaskStatus.done => R99Style.maybeOf(context)?.positive ??
          N77Style.maybeOf(context)?.good ??
          cs.primary,
      LlmTaskStatus.failed => cs.error,
      LlmTaskStatus.cancelled => cs.tertiary,
      LlmTaskStatus.queued => cs.onSurfaceVariant,
    };
  }

  static ThemeData highContrastDarkTheme({
    double fontSize = 16,
    bool largeTouchTargets = false,
  }) {
    // Mirror of the light pin (#258): near-black surfaces, near-white text.
    final colorScheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF70DACA),
      brightness: Brightness.dark,
      contrastLevel: 1.0,
    ).copyWith(
      surface: const Color(0xFF000000),
      onSurface: const Color(0xFFFFFFFF),
      onSurfaceVariant: const Color(0xFFF2F2F2),
      surfaceContainerLowest: const Color(0xFF000000),
      surfaceContainerLow: const Color(0xFF030505),
      surfaceContainer: const Color(0xFF060909),
      surfaceContainerHigh: const Color(0xFF090D0D),
      surfaceContainerHighest: const Color(0xFF0C1111),
    );
    final base = _baseTheme(
      highContrast: true,
      colorScheme: colorScheme,
      fontSize: fontSize,
      largeTouchTargets: largeTouchTargets,
    );
    final baseInputTheme = base.inputDecorationTheme;
    return base.copyWith(
      dividerTheme: DividerThemeData(
        color: colorScheme.outlineVariant,
        thickness: 2,
      ),
      cardTheme: CardThemeData(
        elevation: 2,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.circularMd,
          side: BorderSide(color: colorScheme.outline, width: 1),
        ),
        color: colorScheme.surfaceContainerHighest,
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: baseInputTheme.copyWith(
        filled: true,
        fillColor: baseInputTheme.fillColor,
        labelStyle: baseInputTheme.labelStyle,
        hintStyle: baseInputTheme.hintStyle,
        errorStyle: baseInputTheme.errorStyle,
        border: OutlineInputBorder(
          borderRadius: AppRadius.circularSm,
          borderSide: BorderSide(color: colorScheme.outline, width: 2),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadius.circularSm,
          borderSide: BorderSide(color: colorScheme.outline, width: 2),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadius.circularSm,
          borderSide: BorderSide(color: colorScheme.primary, width: 2),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: AppRadius.circularSm,
          borderSide: BorderSide(color: colorScheme.error, width: 2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: AppRadius.circularSm,
          borderSide: BorderSide(color: colorScheme.error, width: 2),
        ),
        disabledBorder: OutlineInputBorder(
          borderRadius: AppRadius.circularSm,
          borderSide: BorderSide(
            color: colorScheme.onSurface.withValues(alpha: 0.12),
            width: 2,
          ),
        ),
      ),
    );
  }
}
