import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/theme/app_theme.dart';
import 'package:studyking/core/theme/r99_style.dart';
import 'package:studyking/core/widgets/r99/r99_paper.dart';
import 'package:studyking/core/widgets/r99/r99_press.dart';
import 'package:studyking/core/widgets/r99/r99_print.dart';

/// Every kind of button in the 1999 interface, at rest and in each state, on
/// the ground of a page. For looking at closely.
Widget r99Controls(Brightness brightness) {
  final style = brightness == Brightness.dark
      ? R99Style.night
      : R99Style.paperDay;
  WidgetStatesController held(Set<WidgetState> states) =>
      WidgetStatesController(states);
  Widget row(
    String name,
    Widget Function(WidgetStatesController states, bool enabled) build,
  ) => Row(
    spacing: 14,
    children: [
      SizedBox(
        width: 58,
        child: Text(name, style: TextStyle(fontSize: 10, color: style.textMuted)),
      ),
      for (final states in [
        <WidgetState>{},
        {WidgetState.hovered},
        {WidgetState.pressed},
        {WidgetState.focused},
        {WidgetState.disabled},
      ])
        SizedBox(
          width: 148,
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: build(
              held(states.difference({WidgetState.disabled})),
              !states.contains(WidgetState.disabled),
            ),
          ),
        ),
    ],
  );
  void tap() {}
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.archive1999Theme(brightness: brightness),
    home: Scaffold(
      backgroundColor: style.background,
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            Row(
              spacing: 14,
              children: [
                const SizedBox(width: 58),
                for (final name in ['rest', 'hover', 'pressed', 'focus', 'off'])
                  SizedBox(
                    width: 148,
                    child: Text(
                      name,
                      style: TextStyle(fontSize: 10, color: style.textMuted),
                    ),
                  ),
              ],
            ),
            row(
              'filled',
              (states, on) => FilledButton.icon(
                statesController: states,
                onPressed: on ? tap : null,
                icon: const Icon(Icons.play_arrow),
                label: const Text('开始练习'),
              ),
            ),
            row(
              'elevated',
              (states, on) => ElevatedButton(
                statesController: states,
                onPressed: on ? tap : null,
                child: const Text('Save'),
              ),
            ),
            row(
              'tonal',
              (states, on) => FilledButton.tonal(
                statesController: states,
                onPressed: on ? tap : null,
                child: const Text('Try again'),
              ),
            ),
            row(
              'outlined',
              (states, on) => OutlinedButton(
                statesController: states,
                onPressed: on ? tap : null,
                child: const Text('Study plan'),
              ),
            ),
            row(
              'text',
              (states, on) => TextButton(
                statesController: states,
                onPressed: on ? tap : null,
                child: const Text('取消'),
              ),
            ),
            row(
              'icon',
              (states, on) => IconButton(
                statesController: states,
                onPressed: on ? tap : null,
                icon: const Icon(Icons.settings_outlined),
              ),
            ),
            Row(
              spacing: 18,
              children: [
                R99Floating(
                  onPressed: tap,
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('练习'),
                ),
                R99Floating(onPressed: tap, icon: const Icon(Icons.add)),
                SegmentedButton<int>(
                  segments: const [
                    ButtonSegment(value: 0, label: Text('专注')),
                    ButtonSegment(value: 1, label: Text('练习')),
                  ],
                  selected: const {0},
                  onSelectionChanged: (_) {},
                ),
                ChoiceChip(
                  label: const Text('Easy'),
                  selected: true,
                  onSelected: (_) {},
                ),
                ChoiceChip(
                  label: const Text('Hard'),
                  selected: false,
                  onSelected: (_) {},
                ),
                ActionChip(label: const Text('More'), onPressed: tap),
                Switch(value: true, onChanged: (_) {}),
                Switch(value: false, onChanged: (_) {}),
                Checkbox(value: true, onChanged: (_) {}),
                Checkbox(value: false, onChanged: (_) {}),
              ],
            ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 40,
              children: [
                SizedBox(
                  width: 343,
                  child: R99Ticket(
                    style: style,
                    label: '开始练习',
                    onTap: tap,
                    number: '0358',
                    stamp: '24 . 12 . 26',
                  ),
                ),
                R99StarLink(style: style, label: '学习计划', onTap: tap),
                Builder(
                  builder: (context) => FilledButton(
                    onPressed: tap,
                    style: AppTheme.destructiveButtonStyle(context),
                    child: const Text('Delete'),
                  ),
                ),
                SizedBox(
                  width: 120,
                  height: 90,
                  child: R99Paper(
                    child: Center(
                      child: R99Floating(
                        onPressed: tap,
                        small: true,
                        icon: const Icon(Icons.add),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

/// The three that give way under a finger, on a page that scrolls.
Widget r99Trio(Brightness brightness) {
  void tap() {}
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.archive1999Theme(brightness: brightness),
    home: Scaffold(
      backgroundColor: brightness == Brightness.dark
          ? R99Style.night.background
          : R99Style.paperDay.background,
      body: SingleChildScrollView(
        // Longer than the window, so that a finger could be about to scroll.
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 400),
        child: Row(
          spacing: 24,
          children: [
            FilledButton.icon(
              onPressed: tap,
              icon: const Icon(Icons.play_arrow),
              label: const Text('开始练习'),
            ),
            OutlinedButton(onPressed: tap, child: const Text('学习计划')),
            R99Floating(onPressed: tap, icon: const Icon(Icons.add)),
          ],
        ),
      ),
    ),
  );
}
