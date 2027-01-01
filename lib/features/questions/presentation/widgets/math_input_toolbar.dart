import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/utils/responsive.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

typedef _MathSymbol = (String, String, String Function(AppLocalizations));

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

  // Insert the backslash-prefixed forms understood by MathExpressionWidget so
  // the live preview renders the symbol shown on the button. The third field
  // resolves the human-readable name announced by screen readers.
  static final List<_MathSymbol> _symbols = [
    ('^', 'xⁿ', (l10n) => l10n.mathSymbolPower),
    ('_', 'xₙ', (l10n) => l10n.mathSymbolSubscript),
    (r'\sqrt{', '√', (l10n) => l10n.mathSymbolSquareRoot),
    (r'\pi', 'π', (l10n) => l10n.mathSymbolPi),
    (r'\theta', 'θ', (l10n) => l10n.mathSymbolTheta),
    (r'\alpha', 'α', (l10n) => l10n.mathSymbolAlpha),
    (r'\beta', 'β', (l10n) => l10n.mathSymbolBeta),
    (r'\infty', '∞', (l10n) => l10n.mathSymbolInfinity),
    (r'\sum', 'Σ', (l10n) => l10n.mathSymbolSum),
    (r'\int', '∫', (l10n) => l10n.mathSymbolIntegral),
    (r'\frac{}{}', 'a/b', (l10n) => l10n.mathSymbolFraction),
    (r'\pm', '±', (l10n) => l10n.mathSymbolPlusMinus),
    (r'\times', '×', (l10n) => l10n.mathSymbolTimes),
    (r'\rightarrow', '→', (l10n) => l10n.mathSymbolRightArrow),
    (r'\ge', '≥', (l10n) => l10n.mathSymbolGreaterOrEqual),
    (r'\le', '≤', (l10n) => l10n.mathSymbolLessOrEqual),
    (r'\neq', '≠', (l10n) => l10n.mathSymbolNotEqual),
  ];

  void _insert(String insertion) {
    final text = controller.text;
    final selection = controller.selection;
    // Replace the selected range when there is one; a collapsed cursor
    // (start == end) still inserts.
    final start = selection.isValid ? selection.start : text.length;
    final end = selection.isValid ? selection.end : text.length;
    final newText = text.replaceRange(start, end, insertion);
    controller.text = newText;
    controller.selection = TextSelection.collapsed(
      offset: start + insertion.length,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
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
              final label = l10n.insertMathSymbol(entry.$3(l10n));
              void onTap() => _insert(entry.$1);
              return Padding(
                padding: const EdgeInsets.all(2),
                child: Semantics(
                  button: true,
                  enabled: enabled,
                  label: label,
                  onTap: enabled ? onTap : null,
                  excludeSemantics: true,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: ResponsiveUtils.minTouchTarget,
                      minHeight: ResponsiveUtils.minTouchTarget,
                    ),
                    child: Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(AppRadius.resolve(6)),
                      child: InkWell(
                        onTap: enabled ? onTap : null,
                        borderRadius: BorderRadius.circular(AppRadius.resolve(6)),
                        child: Center(
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: background,
                              borderRadius: BorderRadius.circular(AppRadius.resolve(6)),
                            ),
                            child: Text(
                              entry.$2,
                              style: TextStyle(fontSize: 14, fontFamily: 'monospace', color: foreground),
                            ),
                          ),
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
