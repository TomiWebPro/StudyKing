import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_theme.dart';

void main() {
  test('dark semantic fills retain icon contrast even on tinted cards', () {
    for (final theme in [AppTheme.lightTheme(), AppTheme.darkTheme()]) {
      final colors = theme.colorScheme;
      for (final icon in [colors.primary, colors.secondary, colors.tertiary]) {
        final tint = AppTheme.surfaceTint(colors, icon);
        expect(tint.a, colors.brightness == Brightness.dark ? .15 : .10);
        final tile = Color.alphaBlend(
          tint,
          Color.alphaBlend(tint, theme.cardTheme.color!),
        );
        final ratio =
            (icon.computeLuminance() + .05) / (tile.computeLuminance() + .05);
        expect(ratio > 1 ? ratio : 1 / ratio, greaterThanOrEqualTo(4.5));
      }
    }
  });

  test('selected tabs and segments stand out against the surface', () {
    for (final theme in [AppTheme.lightTheme(), AppTheme.darkTheme()]) {
      final tabs = theme.tabBarTheme;
      final fill = (tabs.indicator as BoxDecoration).color!;
      final segments = theme.segmentedButtonTheme.style!;
      expect(segments.backgroundColor!.resolve({WidgetState.selected}), fill);
      expect(
        segments.foregroundColor!.resolve({WidgetState.selected}),
        tabs.labelColor,
      );
      final ratio =
          (fill.computeLuminance() + .05) /
          (theme.colorScheme.surface.computeLuminance() + .05);
      expect(ratio > 1 ? ratio : 1 / ratio, greaterThanOrEqualTo(3));
    }
  });

  test('disabled segments never keep the selected fill', () {
    for (final theme in [AppTheme.lightTheme(), AppTheme.darkTheme()]) {
      final segments = theme.segmentedButtonTheme.style!;
      expect(
        segments.backgroundColor!
            .resolve({WidgetState.selected, WidgetState.disabled}),
        isNull,
        reason: 'a disabled selected segment must not keep the primary fill',
      );
      expect(
        segments.backgroundColor!.resolve({WidgetState.selected}),
        theme.colorScheme.primary,
      );
    }
  });

  test('text buttons match the other action targets', () {
    for (final large in [false, true]) {
      final theme = AppTheme.lightTheme(largeTouchTargets: large);
      final style = theme.textButtonTheme.style!;
      final filled = theme.filledButtonTheme.style!;
      expect(style.minimumSize!.resolve({})!.height, large ? 56 : 48);
      expect(style.padding!.resolve({}), filled.padding!.resolve({}));
      expect(style.shape!.resolve({}), filled.shape!.resolve({}));
    }
  });

  test('navigation indicators and elevated actions contrast with their surfaces', () {
    for (final (theme, minimum) in [
      (AppTheme.lightTheme(), 3),
      (AppTheme.darkTheme(), 3),
      (AppTheme.highContrastLightTheme(), 6),
      (AppTheme.highContrastDarkTheme(), 6),
    ]) {
      final button = theme.elevatedButtonTheme.style!.backgroundColor!.resolve({})!;
      final sheet = theme.bottomSheetTheme.backgroundColor!;
      final foreground = button.computeLuminance() + 0.05;
      final background = sheet.computeLuminance() + 0.05;
      expect(foreground > background ? foreground / background : background / foreground,
          greaterThanOrEqualTo(3));
      final colors = theme.colorScheme;
      final errorInk = colors.onErrorContainer.computeLuminance() + 0.05;
      final errorFill = colors.errorContainer.computeLuminance() + 0.05;
      expect(
        errorInk > errorFill ? errorInk / errorFill : errorFill / errorInk,
        greaterThanOrEqualTo(minimum < 4.5 ? 4.5 : minimum),
      );
      final bar = theme.navigationBarTheme;
      final rail = theme.navigationRailTheme;
      for (final (pill, surface) in [
        (bar.indicatorColor!, bar.backgroundColor!),
        (rail.indicatorColor!, rail.backgroundColor!),
      ]) {
        final a = pill.computeLuminance() + 0.05;
        final b = surface.computeLuminance() + 0.05;
        expect(a > b ? a / b : b / a, greaterThanOrEqualTo(minimum));
      }
      final label = bar.labelTextStyle!;
      for (final states in [<WidgetState>{}, {WidgetState.selected}]) {
        final ink = label.resolve(states)!.color!;
        final a = ink.computeLuminance() + 0.05;
        final b = bar.backgroundColor!.computeLuminance() + 0.05;
        expect(
          a > b ? a / b : b / a,
          greaterThanOrEqualTo(minimum < 4.5 ? 4.5 : minimum),
          reason: 'navigation label $states must stay readable',
        );
      }
    }
  });

  group('AppTheme.createTextTheme', () {
    test('returns TextTheme with correct default font sizes', () {
      const fontSize = 16.0;
      final textTheme = AppTheme.createTextTheme(fontSize);

      final sizes = [
        textTheme.displayLarge!.fontSize!,
        textTheme.displayMedium!.fontSize!,
        textTheme.displaySmall!.fontSize!,
        textTheme.headlineLarge!.fontSize!,
        textTheme.headlineMedium!.fontSize!,
        textTheme.headlineSmall!.fontSize!,
        textTheme.titleLarge!.fontSize!,
        textTheme.titleMedium!.fontSize!,
        textTheme.titleSmall!.fontSize!,
        textTheme.bodyLarge!.fontSize!,
        textTheme.bodyMedium!.fontSize!,
        textTheme.bodySmall!.fontSize!,
        textTheme.labelLarge!.fontSize!,
        textTheme.labelMedium!.fontSize!,
        textTheme.labelSmall!.fontSize!,
      ];
      expect(sizes.toSet(), hasLength(15));
      expect(textTheme.headlineMedium!.fontSize, greaterThan(textTheme.titleLarge!.fontSize!));
      expect(textTheme.titleLarge!.fontSize, greaterThan(textTheme.titleMedium!.fontSize!));
      expect(textTheme.bodyLarge!.fontSize, greaterThan(textTheme.bodyMedium!.fontSize!));
    });

    test('all text styles have non-null height', () {
      final textTheme = AppTheme.createTextTheme(16);
      expect(textTheme.displayLarge?.height, 1.2);
      expect(textTheme.displayMedium?.height, 1.25);
      expect(textTheme.displaySmall?.height, 1.3);
      expect(textTheme.headlineLarge?.height, 1.3);
      expect(textTheme.headlineMedium?.height, 1.35);
      expect(textTheme.headlineSmall?.height, 1.4);
      expect(textTheme.titleLarge?.height, 1.3);
      expect(textTheme.titleMedium?.height, 1.35);
      expect(textTheme.titleSmall?.height, 1.35);
      expect(textTheme.bodyLarge?.height, 1.5);
      expect(textTheme.bodyMedium?.height, 1.4);
      expect(textTheme.bodySmall?.height, 1.3);
      expect(textTheme.labelLarge?.height, 1.4);
      expect(textTheme.labelMedium?.height, 1.35);
      expect(textTheme.labelSmall?.height, 1.3);
    });

    test('scales font sizes with custom fontSize parameter', () {
      const baseFontSize = 14.0;
      final textTheme = AppTheme.createTextTheme(baseFontSize);

      expect(textTheme.displayLarge?.fontSize, 38.5);
      expect(textTheme.bodyLarge?.fontSize, 14.0);
      expect(textTheme.labelSmall?.fontSize, 9.625);
    });

    test('all text styles have null color (inherits from theme)', () {
      final textTheme = AppTheme.createTextTheme(16);
      expect(textTheme.displayLarge?.color, isNull);
      expect(textTheme.bodyLarge?.color, isNull);
    });
  });

  group('AppTheme.bottomSheetShape', () {
    test('has correct border radius', () {
      final shape = AppTheme.bottomSheetShape;
      expect(shape.borderRadius, const BorderRadius.vertical(top: Radius.circular(AppRadius.xl)));
    });

    test('is a RoundedRectangleBorder', () {
      expect(AppTheme.bottomSheetShape, isA<RoundedRectangleBorder>());
    });
  });

  group('AppTheme lightTheme', () {
    test('builds expected ThemeData values', () {
      final theme = AppTheme.lightTheme();

      expect(theme.useMaterial3, isTrue);
      expect(theme.colorScheme.brightness, Brightness.light);
      expect(theme.appBarTheme.backgroundColor, theme.colorScheme.surface);
      expect(theme.appBarTheme.centerTitle, isFalse);
      expect(theme.appBarTheme.elevation, 0);
      expect(theme.appBarTheme.surfaceTintColor, Colors.transparent);
      expect(theme.appBarTheme.scrolledUnderElevation, 0);
      expect(theme.cardTheme.elevation, 1);
      expect(theme.cardTheme.margin, EdgeInsets.zero);
      final cardShape = theme.cardTheme.shape as RoundedRectangleBorder;
      expect(cardShape.borderRadius, BorderRadius.circular(AppRadius.md));
      expect(theme.cardTheme.color, theme.colorScheme.surfaceContainerLowest);
      expect(theme.floatingActionButtonTheme.elevation, 4);
      expect(theme.floatingActionButtonTheme.backgroundColor, theme.colorScheme.primary);
      expect(theme.floatingActionButtonTheme.foregroundColor, theme.colorScheme.onPrimary);
      final fabShape = theme.floatingActionButtonTheme.shape as RoundedRectangleBorder;
      expect(fabShape.borderRadius, BorderRadius.circular(AppRadius.lg));

      expect(theme.scaffoldBackgroundColor, theme.colorScheme.surface);
    });

    test('has correct disabled, focus, and hover colors', () {
      final theme = AppTheme.lightTheme();
      expect(theme.disabledColor, theme.colorScheme.onSurface.withValues(alpha: 0.38));
      expect(theme.focusColor, theme.colorScheme.primary.withValues(alpha: 0.12));
      expect(theme.hoverColor, theme.colorScheme.primary.withValues(alpha: 0.06));
    });

    test('splashFactory is InkSparkle', () {
      expect(AppTheme.lightTheme().splashFactory, InkSparkle.splashFactory);
    });

    test('elevated button style contains configured values', () {
      final style = AppTheme.lightTheme().elevatedButtonTheme.style!;

      expect(style.elevation?.resolve({}), 0);
      expect(
        style.padding?.resolve({}),
        const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      );

      final shape = style.shape?.resolve({}) as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(AppRadius.sm));
    });

    test('filled button style contains configured values', () {
      final style = AppTheme.lightTheme().filledButtonTheme.style!;
      expect(style.elevation?.resolve({}), 0);
      expect(
        style.padding?.resolve({}),
        const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      );
      final shape = style.shape?.resolve({}) as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(AppRadius.sm));
    });

    test('outlined button style contains configured values', () {
      final style = AppTheme.lightTheme().outlinedButtonTheme.style!;
      expect(style.elevation?.resolve({}), 0);
      expect(
        style.padding?.resolve({}),
        const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      );
      final shape = style.shape?.resolve({}) as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(AppRadius.sm));
    });

    test('navigationBar theme contains configured values', () {
      final theme = AppTheme.lightTheme();

      expect(theme.navigationBarTheme.elevation, 0);
      expect(
        theme.navigationBarTheme.labelBehavior,
        NavigationDestinationLabelBehavior.alwaysShow,
      );
      expect(
        theme.navigationBarTheme.backgroundColor,
        theme.cardTheme.color,
      );
      expect(
        theme.navigationBarTheme.indicatorColor,
        theme.colorScheme.primary,
      );
      final label = theme.navigationBarTheme.labelTextStyle!;
      expect(label.resolve({})!.color, theme.colorScheme.onSurfaceVariant);
      expect(
        label.resolve({WidgetState.selected})!.color,
        theme.colorScheme.onSurface,
      );
      expect(
        label.resolve({WidgetState.disabled})!.color,
        theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.38),
      );
      expect(label.resolve({})!.fontSize, theme.textTheme.labelSmall!.fontSize);
    });

    test('navigationRail theme contains configured values', () {
      final theme = AppTheme.lightTheme();
      expect(theme.navigationRailTheme.backgroundColor, theme.cardTheme.color);
      expect(theme.navigationRailTheme.indicatorColor, theme.colorScheme.primary);
      expect(theme.navigationRailTheme.labelType, NavigationRailLabelType.all);
      expect(theme.navigationRailTheme.groupAlignment, -0.8);
      expect(theme.navigationRailTheme.minWidth, 80);
    });

    test('largeTouchTargets leaves navigation destinations alone', () {
      for (final large in [false, true]) {
        final theme = AppTheme.lightTheme(largeTouchTargets: large);
        // Navigation destinations are already >= 64dp tall in Material 3,
        // so the 48->56dp control bump must not resize the bar or the rail.
        expect(theme.navigationBarTheme.height, isNull);
        expect(theme.navigationRailTheme.minWidth, 80);
        expect(
          theme.iconButtonTheme.style!.minimumSize!.resolve({})!.height,
          large ? 56 : 48,
        );
      }
    });

    test('bottomSheet theme uses the static shape', () {
      final theme = AppTheme.lightTheme();
      expect(theme.bottomSheetTheme.shape, AppTheme.bottomSheetShape);
    });

    test('snackBar theme is floating with rounded corners', () {
      final theme = AppTheme.lightTheme();
      expect(theme.snackBarTheme.behavior, SnackBarBehavior.floating);
      final shape = theme.snackBarTheme.shape as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(AppRadius.sm));
    });

    test('dialog theme has rounded corners', () {
      final theme = AppTheme.lightTheme();
      final shape = theme.dialogTheme.shape as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(AppRadius.xl));
    });

    test('textSelection theme uses primary color', () {
      final theme = AppTheme.lightTheme();
      expect(theme.textSelectionTheme.cursorColor, theme.colorScheme.primary);
      expect(theme.textSelectionTheme.selectionColor, theme.colorScheme.primary.withValues(alpha: 0.3));
      expect(theme.textSelectionTheme.selectionHandleColor, theme.colorScheme.primary);
    });

    test('divider theme uses outlineVariant color', () {
      final theme = AppTheme.lightTheme();
      expect(theme.dividerTheme.color, theme.colorScheme.outlineVariant);
      expect(theme.dividerTheme.thickness, 1);
    });

    test('inputDecoration theme has configured values', () {
      final theme = AppTheme.lightTheme();
      final inputTheme = theme.inputDecorationTheme;

      expect(inputTheme.border, isA<OutlineInputBorder>());
      expect(inputTheme.enabledBorder, isA<OutlineInputBorder>());
      expect(inputTheme.focusedBorder, isA<OutlineInputBorder>());
      expect(inputTheme.errorBorder, isA<OutlineInputBorder>());
      expect(inputTheme.focusedErrorBorder, isA<OutlineInputBorder>());
      expect(inputTheme.disabledBorder, isA<OutlineInputBorder>());

      expect(inputTheme.filled, isTrue);
      expect(inputTheme.fillColor, AppTheme.fieldFill(theme.colorScheme));
      // White like a card in the light, so the outline has to hold it.
      final edge = (inputTheme.enabledBorder! as OutlineInputBorder).borderSide.color;
      expect(
        (inputTheme.fillColor!.computeLuminance() + .05) / (edge.computeLuminance() + .05),
        greaterThanOrEqualTo(3),
      );
      expect(inputTheme.labelStyle?.color, theme.colorScheme.onSurface);
      expect(inputTheme.hintStyle?.color, theme.colorScheme.onSurfaceVariant);
      expect(inputTheme.errorStyle?.color, theme.colorScheme.error);

      final focusedBorder = inputTheme.focusedBorder as OutlineInputBorder;
      expect(focusedBorder.borderSide.color, theme.colorScheme.primary);
      expect(focusedBorder.borderSide.width, 2);
    });

    test('applies default fontSize when not specified', () {
      final theme = AppTheme.lightTheme();
      expect(theme.textTheme.bodyLarge?.fontSize, 16.0);
    });

    test('applies custom fontSize', () {
      final theme = AppTheme.lightTheme(fontSize: 18);
      expect(theme.textTheme.bodyLarge?.fontSize, 18.0);
      expect(theme.textTheme.displayLarge?.fontSize, 49.5);
    });

    test('uses correct seed color', () {
      final theme = AppTheme.lightTheme();
      expect(theme.colorScheme.primary, isNotNull);
    });

    test('largeTouchTargets affects minimum size', () {
      final normalStyle = AppTheme.lightTheme(largeTouchTargets: false).elevatedButtonTheme.style!;
      final largeStyle = AppTheme.lightTheme(largeTouchTargets: true).elevatedButtonTheme.style!;

      expect(normalStyle.minimumSize?.resolve({}), const Size(48, 48));
      expect(largeStyle.minimumSize?.resolve({}), const Size(56, 56));
    });

    test('largeTouchTargets affects filled button', () {
      final largeStyle = AppTheme.lightTheme(largeTouchTargets: true).filledButtonTheme.style!;
      expect(largeStyle.minimumSize?.resolve({}), const Size(56, 56));
    });

    test('largeTouchTargets affects outlined button', () {
      final largeStyle = AppTheme.lightTheme(largeTouchTargets: true).outlinedButtonTheme.style!;
      expect(largeStyle.minimumSize?.resolve({}), const Size(56, 56));
    });
  });

  group('AppTheme darkTheme', () {
    test('builds expected ThemeData values', () {
      final theme = AppTheme.darkTheme();

      expect(theme.useMaterial3, isTrue);
      expect(theme.colorScheme.brightness, Brightness.dark);
      expect(theme.appBarTheme.backgroundColor, theme.colorScheme.surface);
      expect(theme.appBarTheme.centerTitle, isFalse);
      expect(theme.appBarTheme.elevation, 0);
      expect(theme.appBarTheme.surfaceTintColor, Colors.transparent);
      expect(theme.appBarTheme.scrolledUnderElevation, 0);
      expect(theme.cardTheme.elevation, 1);
      expect(theme.cardTheme.margin, EdgeInsets.zero);
      final cardShape = theme.cardTheme.shape as RoundedRectangleBorder;
      expect(cardShape.borderRadius, BorderRadius.circular(AppRadius.md));
      expect(theme.cardTheme.color, theme.colorScheme.surfaceContainerLow);
      expect(theme.floatingActionButtonTheme.elevation, 4);
      expect(theme.floatingActionButtonTheme.backgroundColor, theme.colorScheme.primary);
      expect(theme.floatingActionButtonTheme.foregroundColor, theme.colorScheme.onPrimary);
      final fabShape = theme.floatingActionButtonTheme.shape as RoundedRectangleBorder;
      expect(fabShape.borderRadius, BorderRadius.circular(AppRadius.lg));

      expect(theme.scaffoldBackgroundColor, theme.colorScheme.surface);
    });

    test('has correct disabled, focus, and hover colors', () {
      final theme = AppTheme.darkTheme();
      expect(theme.disabledColor, theme.colorScheme.onSurface.withValues(alpha: 0.38));
      expect(theme.focusColor, theme.colorScheme.primary.withValues(alpha: 0.12));
      expect(theme.hoverColor, theme.colorScheme.primary.withValues(alpha: 0.06));
    });

    test('elevated button style contains configured values', () {
      final style = AppTheme.darkTheme().elevatedButtonTheme.style!;
      expect(style.elevation?.resolve({}), 0);
      expect(
        style.padding?.resolve({}),
        const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      );
      final shape = style.shape?.resolve({}) as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(AppRadius.sm));
    });

    test('filled button style contains configured values', () {
      final style = AppTheme.darkTheme().filledButtonTheme.style!;
      expect(style.elevation?.resolve({}), 0);
      final shape = style.shape?.resolve({}) as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(AppRadius.sm));
    });

    test('outlined button style contains configured values', () {
      final style = AppTheme.darkTheme().outlinedButtonTheme.style!;
      expect(style.elevation?.resolve({}), 0);
      final shape = style.shape?.resolve({}) as RoundedRectangleBorder;
      expect(shape.borderRadius, BorderRadius.circular(AppRadius.sm));
    });

    test('navigationBar theme contains configured values', () {
      final theme = AppTheme.darkTheme();
      expect(theme.navigationBarTheme.elevation, 0);
      expect(
        theme.navigationBarTheme.labelBehavior,
        NavigationDestinationLabelBehavior.alwaysShow,
      );
      expect(
        theme.navigationBarTheme.backgroundColor,
        theme.cardTheme.color,
      );
      expect(
        theme.navigationBarTheme.indicatorColor,
        theme.colorScheme.primary,
      );
      final label = theme.navigationBarTheme.labelTextStyle!;
      expect(label.resolve({})!.color, theme.colorScheme.onSurfaceVariant);
      expect(
        label.resolve({WidgetState.selected})!.color,
        theme.colorScheme.onSurface,
      );
      expect(
        label.resolve({WidgetState.disabled})!.color,
        theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.38),
      );
      expect(label.resolve({})!.fontSize, theme.textTheme.labelSmall!.fontSize);
    });

    test('navigationRail theme contains configured values', () {
      final theme = AppTheme.darkTheme();
      expect(theme.navigationRailTheme.backgroundColor, theme.cardTheme.color);
      expect(theme.navigationRailTheme.indicatorColor, theme.colorScheme.primary);
      expect(theme.navigationRailTheme.labelType, NavigationRailLabelType.all);
      expect(theme.navigationRailTheme.groupAlignment, -0.8);
      expect(theme.navigationRailTheme.minWidth, 80);
    });

    test('inputDecoration theme has configured values', () {
      final theme = AppTheme.darkTheme();
      final inputTheme = theme.inputDecorationTheme;

      expect(inputTheme.filled, isTrue);
      expect(inputTheme.fillColor, AppTheme.fieldFill(theme.colorScheme));
      expect(inputTheme.fillColor, theme.bottomSheetTheme.backgroundColor);
      expect(inputTheme.fillColor, isNot(theme.cardTheme.color));
      expect(inputTheme.labelStyle?.color, theme.colorScheme.onSurface);
      expect(inputTheme.hintStyle?.color, theme.colorScheme.onSurfaceVariant);
      expect(inputTheme.errorStyle?.color, theme.colorScheme.error);

      final focusedBorder = inputTheme.focusedBorder as OutlineInputBorder;
      expect(focusedBorder.borderSide.color, theme.colorScheme.primary);
      expect(focusedBorder.borderSide.width, 2);
    });

    test('uses correct seed color', () {
      final theme = AppTheme.darkTheme();
      expect(theme.colorScheme.primary, isNotNull);
    });

    test('largeTouchTargets affects minimum size', () {
      final largeStyle = AppTheme.darkTheme(largeTouchTargets: true).elevatedButtonTheme.style!;
      expect(largeStyle.minimumSize?.resolve({}), const Size(56, 56));
    });
  });

  group('AppTheme highContrastLightTheme', () {
    test('builds expected ThemeData values', () {
      final theme = AppTheme.highContrastLightTheme();

      expect(theme.useMaterial3, isTrue);
      expect(theme.colorScheme.brightness, Brightness.light);
      expect(theme.appBarTheme.backgroundColor, theme.colorScheme.surface);
      expect(theme.appBarTheme.centerTitle, isFalse);
      expect(theme.appBarTheme.elevation, 0);
      expect(theme.cardTheme.elevation, 2);
      expect(theme.cardTheme.margin, EdgeInsets.zero);
      expect(theme.cardTheme.surfaceTintColor, Colors.transparent);
      expect(theme.cardTheme.color, theme.colorScheme.surfaceContainerHighest);
      final cardShape = theme.cardTheme.shape as RoundedRectangleBorder;
      expect(cardShape.borderRadius, BorderRadius.circular(AppRadius.md));
      expect(cardShape.side.color, theme.colorScheme.outline);
      expect(cardShape.side.width, 1);
      expect(theme.dividerTheme.color, theme.colorScheme.outlineVariant);
      expect(theme.dividerTheme.thickness, 2);
    });

    test('inputDecoration theme has configured borders with width 2', () {
      final theme = AppTheme.highContrastLightTheme();
      final inputTheme = theme.inputDecorationTheme;

      expect(inputTheme.border, isA<OutlineInputBorder>());
      expect(inputTheme.enabledBorder, isA<OutlineInputBorder>());
      expect(inputTheme.focusedBorder, isA<OutlineInputBorder>());
      expect(inputTheme.errorBorder, isA<OutlineInputBorder>());
      expect(inputTheme.focusedErrorBorder, isA<OutlineInputBorder>());
      expect(inputTheme.disabledBorder, isA<OutlineInputBorder>());

      for (final border in [
        inputTheme.border,
        inputTheme.enabledBorder,
        inputTheme.disabledBorder,
      ]) {
        final b = border as OutlineInputBorder;
        expect(b.borderSide.width, 2);
      }

      final border = inputTheme.border as OutlineInputBorder;
      expect(border.borderSide.color, theme.colorScheme.outline);
      expect(border.borderSide.width, 2);

      final enabledBorder = inputTheme.enabledBorder as OutlineInputBorder;
      expect(enabledBorder.borderSide.color, theme.colorScheme.outline);
      expect(enabledBorder.borderSide.width, 2);

      final focusedBorder = inputTheme.focusedBorder as OutlineInputBorder;
      expect(focusedBorder.borderSide.color, theme.colorScheme.primary);
      expect(focusedBorder.borderSide.width, 2);

      final errorBorder = inputTheme.errorBorder as OutlineInputBorder;
      expect(errorBorder.borderSide.color, theme.colorScheme.error);
      expect(errorBorder.borderSide.width, 2);

      final focusedErrorBorder = inputTheme.focusedErrorBorder as OutlineInputBorder;
      expect(focusedErrorBorder.borderSide.color, theme.colorScheme.error);
      expect(focusedErrorBorder.borderSide.width, 2);
    });

    test('applies custom fontSize', () {
      final theme = AppTheme.highContrastLightTheme(fontSize: 20);
      expect(theme.textTheme.bodyLarge?.fontSize, 20.0);
    });

    test('largeTouchTargets affects minimum size', () {
      final largeStyle = AppTheme.highContrastLightTheme(largeTouchTargets: true).elevatedButtonTheme.style!;
      expect(largeStyle.minimumSize?.resolve({}), const Size(56, 56));
    });
  });

  group('AppTheme highContrastDarkTheme', () {
    test('builds expected ThemeData values', () {
      final theme = AppTheme.highContrastDarkTheme();

      expect(theme.useMaterial3, isTrue);
      expect(theme.colorScheme.brightness, Brightness.dark);
      expect(theme.appBarTheme.backgroundColor, theme.colorScheme.surface);
      expect(theme.appBarTheme.centerTitle, isFalse);
      expect(theme.appBarTheme.elevation, 0);
      expect(theme.cardTheme.elevation, 2);
      expect(theme.cardTheme.margin, EdgeInsets.zero);
      expect(theme.cardTheme.surfaceTintColor, Colors.transparent);
      expect(theme.cardTheme.color, theme.colorScheme.surfaceContainerHighest);
      final cardShape = theme.cardTheme.shape as RoundedRectangleBorder;
      expect(cardShape.borderRadius, BorderRadius.circular(AppRadius.md));
      expect(cardShape.side.color, theme.colorScheme.outline);
      expect(cardShape.side.width, 1);
      expect(theme.dividerTheme.color, theme.colorScheme.outlineVariant);
      expect(theme.dividerTheme.thickness, 2);
    });

    test('inputDecoration theme has configured borders with width 2', () {
      final theme = AppTheme.highContrastDarkTheme();
      final inputTheme = theme.inputDecorationTheme;

      expect(inputTheme.border, isA<OutlineInputBorder>());
      expect(inputTheme.enabledBorder, isA<OutlineInputBorder>());
      expect(inputTheme.focusedBorder, isA<OutlineInputBorder>());
      expect(inputTheme.errorBorder, isA<OutlineInputBorder>());
      expect(inputTheme.focusedErrorBorder, isA<OutlineInputBorder>());
      expect(inputTheme.disabledBorder, isA<OutlineInputBorder>());

      final border = inputTheme.border as OutlineInputBorder;
      expect(border.borderSide.color, theme.colorScheme.outline);
      expect(border.borderSide.width, 2);

      final enabledBorder = inputTheme.enabledBorder as OutlineInputBorder;
      expect(enabledBorder.borderSide.color, theme.colorScheme.outline);
      expect(enabledBorder.borderSide.width, 2);

      final focusedBorder = inputTheme.focusedBorder as OutlineInputBorder;
      expect(focusedBorder.borderSide.color, theme.colorScheme.primary);
      expect(focusedBorder.borderSide.width, 2);

      final errorBorder = inputTheme.errorBorder as OutlineInputBorder;
      expect(errorBorder.borderSide.color, theme.colorScheme.error);
      expect(errorBorder.borderSide.width, 2);

      final focusedErrorBorder = inputTheme.focusedErrorBorder as OutlineInputBorder;
      expect(focusedErrorBorder.borderSide.color, theme.colorScheme.error);
      expect(focusedErrorBorder.borderSide.width, 2);
    });

    test('applies custom fontSize', () {
      final theme = AppTheme.highContrastDarkTheme(fontSize: 14);
      expect(theme.textTheme.bodyLarge?.fontSize, 14.0);
    });

    test('largeTouchTargets affects minimum size', () {
      final largeStyle = AppTheme.highContrastDarkTheme(largeTouchTargets: true).elevatedButtonTheme.style!;
      expect(largeStyle.minimumSize?.resolve({}), const Size(56, 56));
    });
  });

  group('AppTheme theme consistency', () {
    test('light and dark themes have same useMaterial3 setting', () {
      expect(
        AppTheme.lightTheme().useMaterial3,
        AppTheme.darkTheme().useMaterial3,
      );
    });

    test('light and dark themes have same card elevation', () {
      expect(
        AppTheme.lightTheme().cardTheme.elevation,
        AppTheme.darkTheme().cardTheme.elevation,
      );
    });

    test('light and dark themes have same card border radius', () {
      final lightShape =
          AppTheme.lightTheme().cardTheme.shape as RoundedRectangleBorder;
      final darkShape =
          AppTheme.darkTheme().cardTheme.shape as RoundedRectangleBorder;
      expect(lightShape.borderRadius, darkShape.borderRadius);
    });

    test('all four themes have same appBar elevation', () {
      expect(AppTheme.lightTheme().appBarTheme.elevation, 0);
      expect(AppTheme.darkTheme().appBarTheme.elevation, 0);
      expect(AppTheme.highContrastLightTheme().appBarTheme.elevation, 0);
      expect(AppTheme.highContrastDarkTheme().appBarTheme.elevation, 0);
    });

    test('both high contrast themes have card border side', () {
      final lightShape =
          AppTheme.highContrastLightTheme().cardTheme.shape
              as RoundedRectangleBorder;
      final darkShape =
          AppTheme.highContrastDarkTheme().cardTheme.shape
              as RoundedRectangleBorder;
      expect(lightShape.side, isNotNull);
      expect(darkShape.side, isNotNull);
    });

    test('high contrast themes have divider themes while normal themes do not', () {
      expect(AppTheme.highContrastLightTheme().dividerTheme.thickness, 2);
      expect(AppTheme.highContrastDarkTheme().dividerTheme.thickness, 2);
    });

    test('all cards have a visible edge', () {
      final hcLightShape =
          AppTheme.highContrastLightTheme().cardTheme.shape
              as RoundedRectangleBorder;
      final hcDarkShape =
          AppTheme.highContrastDarkTheme().cardTheme.shape
              as RoundedRectangleBorder;
      final lightShape =
          AppTheme.lightTheme().cardTheme.shape as RoundedRectangleBorder;
      final darkShape =
          AppTheme.darkTheme().cardTheme.shape as RoundedRectangleBorder;
      expect(hcLightShape.side.width, 1);
      expect(hcDarkShape.side.width, 1);
      expect(lightShape.side.width, 1);
      expect(darkShape.side.width, 1);
    });

    test('all themes use same bottomSheet shape', () {
      expect(AppTheme.lightTheme().bottomSheetTheme.shape, AppTheme.bottomSheetShape);
      expect(AppTheme.darkTheme().bottomSheetTheme.shape, AppTheme.bottomSheetShape);
      expect(AppTheme.highContrastLightTheme().bottomSheetTheme.shape, AppTheme.bottomSheetShape);
      expect(AppTheme.highContrastDarkTheme().bottomSheetTheme.shape, AppTheme.bottomSheetShape);
    });

    test('high contrast themes have card elevation 2 while normal themes have 1', () {
      expect(AppTheme.lightTheme().cardTheme.elevation, 1);
      expect(AppTheme.darkTheme().cardTheme.elevation, 1);
      expect(AppTheme.highContrastLightTheme().cardTheme.elevation, 2);
      expect(AppTheme.highContrastDarkTheme().cardTheme.elevation, 2);
    });

    test('light theme has different seed color from dark theme', () {
      final light = AppTheme.lightTheme();
      final dark = AppTheme.darkTheme();
      expect(light.colorScheme.primary, isNot(dark.colorScheme.primary));
    });
  });

  group('AppTheme high contrast accessibility', () {
    test('high contrast never lowers text contrast and keeps AAA (#258)', () {
      for (final (highContrast, normal) in [
        (AppTheme.highContrastLightTheme(), AppTheme.lightTheme()),
        (AppTheme.highContrastDarkTheme(), AppTheme.darkTheme()),
      ]) {
        expect(
          textOnSurfacePairs(normal),
          isNotEmpty,
          reason: 'an empty pair list would make the regression check '
              'below assert nothing',
        );
        expectNoContrastRegression(
          highContrast: highContrast,
          normal: normal,
          pairs: textOnSurfacePairs,
        );
      }
    });
  });

  test('off switch thumb has at least 3:1 contrast against its track (#852)', () {
    for (final theme in [
      AppTheme.lightTheme(),
      AppTheme.darkTheme(),
      AppTheme.highContrastLightTheme(),
      AppTheme.highContrastDarkTheme(),
    ]) {
      final switchTheme = theme.switchTheme;
      final track = switchTheme.trackColor!.resolve({})!;
      final thumb = switchTheme.thumbColor!.resolve({})!;
      final levels = [track.computeLuminance(), thumb.computeLuminance()]
        ..sort();
      expect(
        (levels.last + .05) / (levels.first + .05),
        greaterThanOrEqualTo(3),
        reason: '${theme.brightness} off-state thumb vs track',
      );

      // Selected state unchanged: onPrimary thumb on the primary track.
      expect(
        switchTheme.thumbColor!.resolve({WidgetState.selected}),
        theme.colorScheme.onPrimary,
      );
      expect(
        switchTheme.trackColor!.resolve({WidgetState.selected}),
        theme.colorScheme.primary,
      );
    }
  });

  test('off switch tracks have at least 3:1 contrast against the surface', () {
    for (final theme in [AppTheme.lightTheme(), AppTheme.darkTheme()]) {
      final track = theme.switchTheme.trackColor!.resolve({})!;
      final surface = theme.scaffoldBackgroundColor;
      final levels = [track.computeLuminance(), surface.computeLuminance()]
        ..sort();

      expect(
        (levels.last + .05) / (levels.first + .05),
        greaterThanOrEqualTo(3),
        reason: '${theme.brightness}',
      );
    }
  });

  test('slider inactive tracks have at least 3:1 contrast against the surface in all four theme variants', () {
    for (final (name, theme) in [
      ('light', AppTheme.lightTheme()),
      ('dark', AppTheme.darkTheme()),
      ('high-contrast light', AppTheme.highContrastLightTheme()),
      ('high-contrast dark', AppTheme.highContrastDarkTheme()),
    ]) {
      final track = theme.sliderTheme.inactiveTrackColor!;
      final surface = theme.colorScheme.surface;
      final levels = [track.computeLuminance(), surface.computeLuminance()]
        ..sort();

      expect(
        (levels.last + .05) / (levels.first + .05),
        greaterThanOrEqualTo(3),
        reason: '$name: inactiveTrackColor $track vs surface $surface',
      );
    }
  });

  group('AppTheme edge cases', () {
    test('calling lightTheme multiple times returns consistent result', () {
      final theme1 = AppTheme.lightTheme();
      final theme2 = AppTheme.lightTheme();
      expect(theme1.scaffoldBackgroundColor, theme2.scaffoldBackgroundColor);
      expect(theme1.appBarTheme.elevation, theme2.appBarTheme.elevation);
    });

    test('calling darkTheme multiple times returns consistent result', () {
      final theme1 = AppTheme.darkTheme();
      final theme2 = AppTheme.darkTheme();
      expect(theme1.scaffoldBackgroundColor, theme2.scaffoldBackgroundColor);
      expect(theme1.appBarTheme.elevation, theme2.appBarTheme.elevation);
    });

    test('calling highContrastLightTheme multiple times returns consistent result', () {
      final theme1 = AppTheme.highContrastLightTheme();
      final theme2 = AppTheme.highContrastLightTheme();
      expect(theme1.cardTheme.elevation, theme2.cardTheme.elevation);
      expect(theme1.dividerTheme.thickness, theme2.dividerTheme.thickness);
    });

    test('calling highContrastDarkTheme multiple times returns consistent result', () {
      final theme1 = AppTheme.highContrastDarkTheme();
      final theme2 = AppTheme.highContrastDarkTheme();
      expect(theme1.cardTheme.elevation, theme2.cardTheme.elevation);
      expect(theme1.dividerTheme.thickness, theme2.dividerTheme.thickness);
    });

    test('themes are different instances', () {
      final light = AppTheme.lightTheme();
      final dark = AppTheme.darkTheme();
      final hcLight = AppTheme.highContrastLightTheme();
      final hcDark = AppTheme.highContrastDarkTheme();
      expect(identical(light, dark), isFalse);
      expect(identical(light, hcLight), isFalse);
      expect(identical(dark, hcDark), isFalse);
    });

    test('all themes return non-null ThemeData', () {
      expect(AppTheme.lightTheme(), isA<ThemeData>());
      expect(AppTheme.darkTheme(), isA<ThemeData>());
      expect(AppTheme.highContrastLightTheme(), isA<ThemeData>());
      expect(AppTheme.highContrastDarkTheme(), isA<ThemeData>());
    });

    test('createTextTheme with zero fontSize', () {
      final textTheme = AppTheme.createTextTheme(0);
      expect(textTheme.displayLarge?.fontSize, 0);
      expect(textTheme.bodyLarge?.fontSize, 0);
    });

    test('createTextTheme with negative fontSize', () {
      final textTheme = AppTheme.createTextTheme(-10);
      expect(textTheme.displayLarge?.fontSize, -27.5);
      expect(textTheme.bodyLarge?.fontSize, -10.0);
    });

    test('createTextTheme with large fontSize', () {
      final textTheme = AppTheme.createTextTheme(100);
      expect(textTheme.displayLarge?.fontSize, 275.0);
      expect(textTheme.bodyLarge?.fontSize, 100.0);
    });
  });

  group('AppTouchTargetsExtension value equality', () {
    test('identically configured extensions are equal', () {
      const a = AppTouchTargetsExtension(largeTouchTargets: true);
      const b = AppTouchTargetsExtension(largeTouchTargets: true);
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });

    test('differently configured extensions are not equal', () {
      const a = AppTouchTargetsExtension(largeTouchTargets: true);
      const b = AppTouchTargetsExtension(largeTouchTargets: false);
      expect(a, isNot(b));
    });

    test('identically configured themes compare equal', () {
      // ThemeData compares its extensions by value; without ==/hashCode on
      // the extension this is always false and theme dependents rebuild
      // (#2527).
      expect(
        AppTheme.lightTheme(fontSize: 16, largeTouchTargets: false),
        AppTheme.lightTheme(fontSize: 16, largeTouchTargets: false),
      );
      expect(
        AppTheme.darkTheme(fontSize: 16, largeTouchTargets: true),
        AppTheme.darkTheme(fontSize: 16, largeTouchTargets: true),
      );
    });

    test('different largeTouchTargets settings produce unequal themes', () {
      expect(
        AppTheme.lightTheme(largeTouchTargets: false),
        isNot(AppTheme.lightTheme(largeTouchTargets: true)),
      );
    });
  });

  group('chipTheme label colors', () {
    test('resolves state-aware foreground colors in every theme', () {
      for (final theme in [
        AppTheme.lightTheme(),
        AppTheme.darkTheme(),
        AppTheme.highContrastLightTheme(),
        AppTheme.highContrastDarkTheme(),
      ]) {
        final labelColor = theme.chipTheme.labelStyle?.color;
        expect(labelColor, isNotNull);
        expect(labelColor, isA<WidgetStateColor>());

        expect(
          WidgetStateProperty.resolveAs<Color?>(labelColor, {}),
          theme.colorScheme.onSurfaceVariant,
        );
        expect(
          WidgetStateProperty.resolveAs<Color?>(
            labelColor,
            {WidgetState.selected},
          ),
          theme.colorScheme.onSecondaryContainer,
        );
        expect(
          WidgetStateProperty.resolveAs<Color?>(
            labelColor,
            {WidgetState.disabled},
          ),
          theme.colorScheme.onSurface,
        );
      }
    });
  });

  group('keyboard focus ring (#3948)', () {
    final Map<String, ThemeData Function()> themes = {
      'light': AppTheme.lightTheme,
      'dark': AppTheme.darkTheme,
      'high-contrast light': AppTheme.highContrastLightTheme,
      'high-contrast dark': AppTheme.highContrastDarkTheme,
    };

    BorderSide focusedSide(WidgetStateProperty<BorderSide?>? property) {
      final BorderSide? side = property?.resolve({WidgetState.focused});
      expect(side, isNotNull, reason: 'focused side must resolve');
      return side!;
    }

    test('icon buttons resolve a 2px primary ring when focused', () {
      for (final entry in themes.entries) {
        final theme = entry.value();
        final side = focusedSide(theme.iconButtonTheme.style!.side);
        expect(side.width, 2, reason: entry.key);
        expect(side.color, theme.colorScheme.primary, reason: entry.key);
      }
    });

    test('focus rings clear 3:1 against every surface they sit on', () {
      for (final entry in themes.entries) {
        final theme = entry.value();
        // Transparent-background controls: the ring sits on the surface or a
        // card/container tone, so it must clear 3:1 on each.
        final iconRing = focusedSide(theme.iconButtonTheme.style!.side);
        final textRing = focusedSide(theme.textButtonTheme.style!.side);
        final outlinedRing = focusedSide(
          theme.outlinedButtonTheme.style!.side,
        );
        for (final surface in textSurfaces(theme).entries) {
          for (final ring in {
            'iconButton': iconRing,
            'textButton': textRing,
            'outlinedButton': outlinedRing,
          }.entries) {
            final ratio = contrastRatio(ring.value.color, surface.value);
            expect(
              ratio,
              greaterThanOrEqualTo(3),
              reason: '${entry.key}: ${ring.key} focus ring on '
                  '${surface.key} is ${ratio.toStringAsFixed(2)}:1',
            );
          }
        }
      }
    });

    test('primary-filled buttons ring in onPrimary against their fill', () {
      for (final entry in themes.entries) {
        final theme = entry.value();
        for (final button in {
          'filled': theme.filledButtonTheme.style!,
          'elevated': theme.elevatedButtonTheme.style!,
        }.entries) {
          final ring = focusedSide(button.value.side);
          final fill =
              button.value.backgroundColor?.resolve({}) ??
              theme.colorScheme.primary;
          expect(ring.color, theme.colorScheme.onPrimary, reason: entry.key);
          expect(ring.width, 2, reason: entry.key);
          final ratio = contrastRatio(ring.color, fill);
          expect(
            ratio,
            greaterThanOrEqualTo(3),
            reason: '${entry.key}: ${button.key} focus ring on its fill is '
                '${ratio.toStringAsFixed(2)}:1',
          );
        }
      }
    });

    test('outlined buttons keep their resting outline and swap to the ring', () {
      for (final entry in themes.entries) {
        final theme = entry.value();
        final style = theme.outlinedButtonTheme.style!;
        expect(
          style.side!.resolve({}),
          BorderSide(color: theme.colorScheme.outline),
          reason: entry.key,
        );
        expect(
          style.side!.resolve({WidgetState.focused})!.color,
          theme.colorScheme.primary,
          reason: entry.key,
        );
      }
    });

    test('the 12% tint is kept for controls without an explicit ring', () {
      for (final entry in themes.entries) {
        final theme = entry.value();
        expect(
          theme.focusColor,
          theme.colorScheme.primary.withValues(alpha: 0.12),
          reason: entry.key,
        );
      }
    });
  });
}

/// A named ink/surface pair whose contrast is asserted.
typedef ContrastPair = ({String name, Color ink, Color surface});

/// WCAG 2.x contrast ratio between [a] and [b] (1..21).
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final lighter = la >= lb ? la : lb;
  final darker = la >= lb ? lb : la;
  return (lighter + 0.05) / (darker + 0.05);
}

/// Surfaces text can land on: the plain surface, the card and the three
/// container tones nested content uses.
Map<String, Color> textSurfaces(ThemeData theme) => {
  'surface': theme.colorScheme.surface,
  'card': theme.cardTheme.color!,
  'surfaceContainerLow': theme.colorScheme.surfaceContainerLow,
  'surfaceContainerHigh': theme.colorScheme.surfaceContainerHigh,
  'surfaceContainerHighest': theme.colorScheme.surfaceContainerHighest,
};

/// Every text-on-surface pair for both body ink roles.
List<ContrastPair> textOnSurfacePairs(ThemeData theme) {
  final inks = {
    'onSurface': theme.colorScheme.onSurface,
    'onSurfaceVariant': theme.colorScheme.onSurfaceVariant,
  };
  return [
    for (final ink in inks.entries)
      for (final surface in textSurfaces(theme).entries)
        (
          name: '${ink.key} on ${surface.key}',
          ink: ink.value,
          surface: surface.value,
        ),
  ];
}

/// Asserts an accessibility mode never lowers contrast versus its default
/// counterpart and keeps at least [minimum] (AAA by default) for every pair.
///
/// [pairs] is a per-theme pair list, so other contrast issues can pass their
/// own set (e.g. #251 for error/errorContainer) and still get the same
/// never-regress plus floor guarantees.
void expectNoContrastRegression({
  required ThemeData highContrast,
  required ThemeData normal,
  required List<ContrastPair> Function(ThemeData theme) pairs,
  double minimum = 7,
}) {
  final baseline = {for (final pair in pairs(normal)) pair.name: pair};
  for (final pair in pairs(highContrast)) {
    final reference = baseline[pair.name];
    expect(reference, isNotNull, reason: 'no default counterpart for ${pair.name}');
    final ratio = contrastRatio(pair.ink, pair.surface);
    final referenceRatio = contrastRatio(reference!.ink, reference.surface);
    expect(
      ratio,
      greaterThanOrEqualTo(minimum),
      reason: '${pair.name} is ${ratio.toStringAsFixed(2)}:1 in high contrast,'
          ' below the $minimum:1 floor',
    );
    expect(
      ratio,
      greaterThanOrEqualTo(referenceRatio),
      reason: '${pair.name} is ${ratio.toStringAsFixed(2)}:1 in high contrast'
          ' but ${referenceRatio.toStringAsFixed(2)}:1 in the default theme',
    );
  }
}
