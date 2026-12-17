import 'package:flutter/material.dart';

class MathInputToolbar extends StatelessWidget {
  final TextEditingController controller;
  final bool showPreview;
  final String? previewExpression;

  /// When false every symbol button is inert, so a graded answer cannot be
  /// edited through the toolbar (#2454).
  final bool enabled;

  const MathInputToolbar({
    super.key,
    required this.controller,
    this.showPreview = true,
    this.previewExpression,
    this.enabled = true,
  });

  static const _symbols = [
    ('^', 'xⁿ'),
    ('_', 'xₙ'),
    ('sqrt(', '√'),
    ('pi', 'π'),
    ('theta', 'θ'),
    ('alpha', 'α'),
    ('beta', 'β'),
    ('infty', '∞'),
    ('sum', 'Σ'),
    ('int', '∫'),
    ('frac{}{}', 'a/b'),
    ('pm', '±'),
    ('times', '×'),
    ('rightarrow', '→'),
    ('geq', '≥'),
    ('leq', '≤'),
    ('neq', '≠'),
  ];

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final background = enabled
        ? colorScheme.surfaceContainerHighest
        : colorScheme.surfaceContainerHighest.withValues(alpha: 0.4);
    final foreground = enabled
        ? colorScheme.onSurface
        : colorScheme.onSurface.withValues(alpha: 0.38);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          physics: const AlwaysScrollableScrollPhysics(),
          child: Row(
            children: _symbols.map((entry) {
              return Padding(
                padding: const EdgeInsets.all(2),
                child: Semantics(
                  button: true,
                  enabled: enabled,
                  label: entry.$1,
                  child: Material(
                    color: background,
                    borderRadius: BorderRadius.circular(6),
                    child: InkWell(
                      onTap: enabled
                          ? () {
                              final text = controller.text;
                              final selection = controller.selection;
                              final cursorPos = selection.isValid ? selection.start : text.length;
                              final newText = text.substring(0, cursorPos) +
                                  entry.$1 +
                                  text.substring(cursorPos);
                              controller.text = newText;
                              controller.selection = TextSelection.collapsed(
                                offset: cursorPos + entry.$1.length,
                              );
                            }
                          : null,
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        child: Text(
                          entry.$2,
                          style: TextStyle(fontSize: 14, fontFamily: 'monospace', color: foreground),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }
}