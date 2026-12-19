import 'package:flutter/material.dart';

class MathInputToolbar extends StatelessWidget {
  final TextEditingController controller;
  final bool showPreview;
  final String? previewExpression;

  const MathInputToolbar({
    super.key,
    required this.controller,
    this.showPreview = true,
    this.previewExpression,
  });

  // Insert the backslash-prefixed forms understood by MathExpressionWidget so
  // the live preview renders the symbol shown on the button.
  static const _symbols = [
    ('^', 'xⁿ'),
    ('_', 'xₙ'),
    (r'\sqrt{', '√'),
    (r'\pi', 'π'),
    (r'\theta', 'θ'),
    (r'\alpha', 'α'),
    (r'\beta', 'β'),
    (r'\infty', '∞'),
    (r'\sum', 'Σ'),
    (r'\int', '∫'),
    (r'\frac{}{}', 'a/b'),
    (r'\pm', '±'),
    (r'\times', '×'),
    (r'\rightarrow', '→'),
    (r'\ge', '≥'),
    (r'\le', '≤'),
    (r'\neq', '≠'),
  ];

  @override
  Widget build(BuildContext context) {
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
                  label: entry.$1,
                  child: Material(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(6),
                    child: InkWell(
                      onTap: () {
                        final text = controller.text;
                        final selection = controller.selection;
                        // Replace the selected range when there is one; a
                        // collapsed cursor (start == end) still inserts.
                        final start = selection.isValid ? selection.start : text.length;
                        final end = selection.isValid ? selection.end : text.length;
                        final newText = text.replaceRange(start, end, entry.$1);
                        controller.text = newText;
                        controller.selection = TextSelection.collapsed(
                          offset: start + entry.$1.length,
                        );
                      },
                      borderRadius: BorderRadius.circular(6),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        child: Text(
                          entry.$2,
                          style: const TextStyle(fontSize: 14, fontFamily: 'monospace'),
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