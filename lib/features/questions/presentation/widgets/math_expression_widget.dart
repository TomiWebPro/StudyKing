import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:studyking/core/constants/app_radius.dart';
import 'package:studyking/core/theme/app_typography.dart';
import 'package:studyking/l10n/generated/app_localizations.dart';

class MathExpressionWidget extends StatelessWidget {
  final String expression;
  final bool isSolution;
  final bool showPrefix;

  const MathExpressionWidget({
    super.key,
    required this.expression,
    this.isSolution = false,
    this.showPrefix = false,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final styledExpression =
        _parseExpression(expression, cs, MediaQuery.textScalerOf(context));

    if (isSolution) {
      return Container(
        margin: const EdgeInsets.all(8),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: cs.primaryContainer.withValues(alpha: 0.3),
          borderRadius: AppRadius.circularSm,
          border: Border.all(color: cs.primary.withValues(alpha: 0.3)),
        ),
        child: _buildStyledText(context, styledExpression),
      );
    }

    return _buildStyledText(context, styledExpression);
  }

  static const _greekLetters = <String, String>{
    'alpha': '\u03B1',
    'beta': '\u03B2',
    'gamma': '\u03B3',
    'delta': '\u03B4',
    'epsilon': '\u03B5',
    'zeta': '\u03B6',
    'eta': '\u03B7',
    'theta': '\u03B8',
    'iota': '\u03B9',
    'kappa': '\u03BA',
    'lambda': '\u03BB',
    'mu': '\u03BC',
    'nu': '\u03BD',
    'xi': '\u03BE',
    'omicron': '\u03BF',
    'pi': '\u03C0',
    'rho': '\u03C1',
    'sigma': '\u03C3',
    'tau': '\u03C4',
    'upsilon': '\u03C5',
    'phi': '\u03C6',
    'chi': '\u03C7',
    'psi': '\u03C8',
    'omega': '\u03C9',
    'Alpha': '\u0391',
    'Beta': '\u0392',
    'Gamma': '\u0393',
    'Delta': '\u0394',
    'Theta': '\u0398',
    'Lambda': '\u039B',
    'Pi': '\u03A0',
    'Sigma': '\u03A3',
    'Phi': '\u03A6',
    'Psi': '\u03A8',
    'Omega': '\u03A9',
  };

  List<InlineSpan> _parseExpression(
    String expr,
    ColorScheme cs,
    TextScaler textScaler,
  ) {
    final spans = <InlineSpan>[];
    int i = 0;

    // Superscript/subscript render at 75% of the base size but must follow
    // the user's text-size setting instead of pinning an absolute scale
    // (#2469): the scaler is derived from the user's scale at the 11pt
    // script size.
    final scriptScaler =
        TextScaler.linear(textScaler.scale(11) * 0.75 / 11);

    while (i < expr.length) {
      if (expr[i] == '\\') {
        final start = i;
        i++;
        final cmdStart = i;
        while (i < expr.length && RegExp(r'^[a-zA-Z]$').hasMatch(expr[i])) { i++; }
        final command = expr.substring(cmdStart, i);
        if (command.isEmpty) {
          if (i < expr.length) {
            final next = expr[i];
            if (next == '(') {
              spans.add(TextSpan(
                text: '(',
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 18,
                  fontWeight: AppWeight.medium,
                ),
              ));
              i++;
            } else if (next == ')') {
              spans.add(TextSpan(
                text: ')',
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 18,
                  fontWeight: AppWeight.medium,
                ),
              ));
              i++;
            } else if (next == '[') {
              spans.add(TextSpan(
                text: '[',
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 18,
                  fontWeight: AppWeight.medium,
                ),
              ));
              i++;
            } else if (next == ']') {
              spans.add(TextSpan(
                text: ']',
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 18,
                  fontWeight: AppWeight.medium,
                ),
              ));
              i++;
            } else if (next == '{' || next == '}') {
              i++;
            } else if (next == ' ') {
              spans.add(const TextSpan(text: ' '));
              i++;
            } else {
              spans.add(TextSpan(text: expr.substring(start, i)));
            }
          } else {
            spans.add(TextSpan(text: expr.substring(start, i)));
          }
        } else if (command == 'sqrt') {
          spans.add(TextSpan(
            text: '\u221A',
            style: const TextStyle(fontSize: 18, fontWeight: AppWeight.title),
          ));
        } else if (command == 'frac') {
          // Render \frac{num}{den} inline as num/den, parsing both parts so
          // nested commands (\pi, x^2, ...) still render. Compound parts are
          // parenthesised so \frac{x+1}{2} reads (x+1)/2, not x+1/2 (#641).
          final numerator = _readFracArgument(expr, i);
          final denominator = _readFracArgument(expr, numerator.end);
          i = denominator.end;
          _addFracPart(spans, numerator.content, cs, textScaler);
          spans.add(const TextSpan(
            text: '/',
            style: TextStyle(fontSize: 16, fontWeight: AppWeight.title),
          ));
          _addFracPart(spans, denominator.content, cs, textScaler);
        } else if (_greekLetters.containsKey(command)) {
          spans.add(TextSpan(text: _greekLetters[command]));
        } else if (command == 'times') {
          spans.add(const TextSpan(
            text: '\u00D7',
            style: TextStyle(fontSize: 16),
          ));
        } else if (command == 'cdot') {
          spans.add(const TextSpan(
            text: '\u00B7',
            style: TextStyle(fontSize: 16, fontWeight: AppWeight.emphasis),
          ));
        } else if (command == 'infty') {
          spans.add(const TextSpan(text: '\u221E'));
        } else if (command == 'sum') {
          spans.add(const TextSpan(
            text: '\u03A3',
            style: TextStyle(fontSize: 18, fontWeight: AppWeight.title),
          ));
        } else if (command == 'int') {
          spans.add(const TextSpan(
            text: '\u222B',
            style: TextStyle(fontSize: 18, fontWeight: AppWeight.title),
          ));
        } else if (command == 'rightarrow' || command == 'to') {
          spans.add(const TextSpan(text: '\u2192'));
        } else if (command == 'leftarrow') {
          spans.add(const TextSpan(text: '\u2190'));
        } else if (command == 'pm') {
          spans.add(const TextSpan(text: '\u00B1'));
        } else if (command == 'ge' || command == 'geq') {
          spans.add(TextSpan(
            text: '\u2265',
            style: TextStyle(color: cs.primary, fontWeight: AppWeight.emphasis),
          ));
        } else if (command == 'le' || command == 'leq') {
          spans.add(TextSpan(
            text: '\u2264',
            style: TextStyle(color: cs.primary, fontWeight: AppWeight.emphasis),
          ));
        } else if (command == 'neq') {
          spans.add(TextSpan(
            text: '\u2260',
            style: TextStyle(color: cs.primary, fontWeight: AppWeight.emphasis),
          ));
        } else {
          spans.add(TextSpan(text: expr.substring(start, i)));
        }
      } else if (expr[i] == '^' && i + 1 < expr.length) {
        i++;
        int superStart = i;
        if (expr[i] == '{') {
          i++;
          superStart = i;
          i = _findClosingBrace(expr, i);
        } else if (expr[i] == '(') {
          i++;
          superStart = i;
          i = _findClosingParen(expr, i);
        } else {
          while (i < expr.length && (RegExp(r'^[a-zA-Z0-9]$').hasMatch(expr[i]) || expr[i] == '-')) { i++; }
        }
        final superContent = expr.substring(superStart, i);
        if (superStart > 0 && expr[superStart - 1] == '(') i++;
        if (superStart > 0 && expr[superStart - 1] == '{') i++;
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Text(
            superContent,
            style: TextStyle(
              fontSize: 11,
              fontStyle: FontStyle.italic,
              color: cs.tertiary,
            ),
            textScaler: scriptScaler,
          ),
        ));
      } else if (expr[i] == '_' && i + 1 < expr.length) {
        i++;
        int subStart = i;
        if (expr[i] == '{') {
          i++;
          subStart = i;
          i = _findClosingBrace(expr, i);
        } else {
          while (i < expr.length && RegExp(r'^[a-zA-Z0-9]$').hasMatch(expr[i])) { i++; }
        }
        final subContent = expr.substring(subStart, i);
        if (subStart > 0 && expr[subStart - 1] == '{') i++;
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Text(
            subContent,
            style: TextStyle(
              fontSize: 11,
              color: cs.secondary,
            ),
            textScaler: scriptScaler,
          ),
        ));
      } else if (_isOperator(expr[i])) {
        spans.add(_buildOperatorSpan(expr[i], cs));
        i++;
      } else if (expr[i] == '{' || expr[i] == '}') {
        i++;
      } else if (expr[i] == '(' || expr[i] == '[') {
        spans.add(TextSpan(
          text: expr[i],
          style: TextStyle(
            color: cs.onSurfaceVariant,
            fontSize: 16,
            fontWeight: AppWeight.medium,
          ),
        ));
        i++;
      } else if (expr[i] == ')' || expr[i] == ']') {
        spans.add(TextSpan(
          text: expr[i],
          style: TextStyle(
            color: cs.onSurfaceVariant,
            fontSize: 16,
            fontWeight: AppWeight.medium,
          ),
        ));
        i++;
      } else if (expr[i] == ',' || expr[i] == ';') {
        spans.add(TextSpan(
          text: expr[i],
          style: const TextStyle(fontSize: 14),
        ));
        i++;
      } else if (expr[i] == '%') {
        spans.add(TextSpan(
          text: '%',
          style: TextStyle(color: cs.tertiary, fontWeight: AppWeight.title),
        ));
        i++;
      } else if (expr[i] == '=') {
        spans.add(TextSpan(
          text: '=',
          style: TextStyle(
            fontSize: 16,
            fontWeight: AppWeight.emphasis,
            color: cs.primary,
          ),
        ));
        i++;
      } else if (expr[i] == ' ') {
        spans.add(const TextSpan(text: ' '));
        i++;
      } else {
        final start = i;
        while (i < expr.length &&
            RegExp(r'^[a-zA-Z0-9]$').hasMatch(expr[i]) &&
            !_isOperator(expr[i])) {
          i++;
        }
        if (i == start) {
          spans.add(TextSpan(text: expr[i]));
          i++;
        } else {
          final word = expr.substring(start, i);
          if (RegExp(r'^\d+\.?\d*$').hasMatch(word)) {
            spans.add(TextSpan(
              text: word,
              style: TextStyle(color: cs.secondary),
            ));
          } else {
            spans.add(TextSpan(
              text: word,
              style: const TextStyle(fontStyle: FontStyle.italic),
            ));
          }
        }
      }
    }

    return spans;
  }

  int _skipWhitespace(String expr, int i) {
    while (i < expr.length && expr[i] == ' ') { i++; }
    return i;
  }

  /// Reads one `\frac` argument starting at [start]: a `{...}` group, a
  /// single `\command`, or a single character (LaTeX's `\frac12`).
  ({String content, int end}) _readFracArgument(String expr, int start) {
    var i = _skipWhitespace(expr, start);
    if (i >= expr.length) return (content: '', end: i);
    if (expr[i] == '{') {
      final contentStart = i + 1;
      final close = _findClosingBrace(expr, contentStart);
      final end = close < expr.length ? close + 1 : close;
      return (content: expr.substring(contentStart, close), end: end);
    }
    if (expr[i] == '\\') {
      final commandStart = i;
      i++;
      while (i < expr.length && RegExp(r'^[a-zA-Z]$').hasMatch(expr[i])) {
        i++;
      }
      return (content: expr.substring(commandStart, i), end: i);
    }
    return (content: expr[i], end: i + 1);
  }

  static final _atomicFracPart = RegExp(r'^(\d+(\.\d+)?|[a-zA-Z]|\\[a-zA-Z]+)$');

  void _addFracPart(
      List<InlineSpan> spans, String part, ColorScheme cs, TextScaler textScaler) {
    final trimmed = part.trim();
    if (trimmed.isEmpty) return;
    final wrap = !_atomicFracPart.hasMatch(trimmed);
    final parenStyle = TextStyle(
      color: cs.onSurfaceVariant,
      fontSize: 16,
      fontWeight: AppWeight.medium,
    );
    if (wrap) spans.add(TextSpan(text: '(', style: parenStyle));
    spans.addAll(_parseExpression(trimmed, cs, textScaler));
    if (wrap) spans.add(TextSpan(text: ')', style: parenStyle));
  }

  int _findClosingBrace(String expr, int start) {
    int depth = 1;
    int i = start;
    while (i < expr.length && depth > 0) {
      if (expr[i] == '{') depth++;
      if (expr[i] == '}') depth--;
      if (depth > 0) i++;
    }
    return i;
  }

  int _findClosingParen(String expr, int start) {
    int depth = 1;
    int i = start;
    while (i < expr.length && depth > 0) {
      if (expr[i] == '(') depth++;
      if (expr[i] == ')') depth--;
      if (depth > 0) i++;
    }
    return i;
  }

  bool _isOperator(String ch) {
    return ch == '+' || ch == '-' || ch == '*' || ch == '/' || ch == '>' || ch == '<';
  }

  TextSpan _buildOperatorSpan(String op, ColorScheme cs) {
    final color = op == '+' || op == '-'
        ? cs.tertiary
        : op == '*' || op == '/'
            ? cs.secondary
            : cs.primary;
    return TextSpan(
      text: op == '*' ? '\u00D7' : op,
      style: TextStyle(
        color: color,
        fontSize: 16,
        fontWeight: AppWeight.emphasis,
      ),
    );
  }

  Widget _buildStyledText(BuildContext context, List<InlineSpan> spans) {
    return RichText(
      // RichText does not inherit MediaQuery's text scaler like Text does,
      // so math would ignore the user's text-size setting without this
      // explicit pass-through (#2469).
      textScaler: MediaQuery.textScalerOf(context),
      text: TextSpan(
        style: DefaultTextStyle.of(context).style,
        children: [
          if (showPrefix)
            TextSpan(
              text: AppLocalizations.of(context)!.expressionLabel,
              style: TextStyle(fontStyle: FontStyle.italic),
            ),
          ...spans,
        ],
      ),
    );
  }
}
