import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/utils/speech_text.dart';

void main() {
  group('speechPlainText', () {
    test('keeps plain prose unchanged', () {
      expect(
        speechPlainText('The lesson starts at noon.'),
        'The lesson starts at noon.',
      );
    });

    test('turns inline LaTeX into spoken words', () {
      final spoken = speechPlainText(r'The answer is $x^2 + \frac{1}{2}$.');
      expect(spoken, contains('x squared'));
      expect(spoken, contains('1 over 2'));
      expect(spoken, isNot(contains(r'\')));
      expect(spoken, isNot(contains(r'$')));
    });

    test('turns display math into spoken words', () {
      final spoken = speechPlainText(r'$$\sqrt{9} = 3$$');
      expect(spoken, contains('square root of 9'));
      expect(spoken, contains('equals'));
      expect(spoken, isNot(contains(r'\sqrt')));
    });

    test('speaks greek letters, operators and fractions', () {
      final spoken = speechPlainText(r'$\pi \times r^{2} \leq \infty$');
      expect(spoken, contains('pi'));
      expect(spoken, contains('times'));
      expect(spoken, contains('r squared'));
      expect(spoken, contains('less than or equal to'));
      expect(spoken, contains('infinity'));
    });

    test('drops fenced code but keeps the prose around it', () {
      const markdown = 'Before\n```dart\nfinal x = 1;\n```\nAfter';
      final spoken = speechPlainText(markdown);
      expect(spoken, contains('Before'));
      expect(spoken, contains('After'));
      expect(spoken, isNot(contains('final x')));
      expect(spoken, isNot(contains('```')));
    });

    test('drops mermaid diagrams', () {
      const markdown = 'Flow:\n```mermaid\ngraph TD; A-->B;\n```\nDone.';
      final spoken = speechPlainText(markdown);
      expect(spoken, contains('Flow:'));
      expect(spoken, contains('Done.'));
      expect(spoken, isNot(contains('graph TD')));
    });

    test('drops an unclosed code fence to the end', () {
      const markdown = 'Intro\n```\ncode that never closes';
      expect(speechPlainText(markdown), 'Intro');
    });

    test('drops tables entirely', () {
      const markdown = 'Here:\n| a | b |\n|---|---|\n| 1 | 2 |\nDone';
      final spoken = speechPlainText(markdown);
      expect(spoken, contains('Here:'));
      expect(spoken, contains('Done'));
      expect(spoken, isNot(contains('|')));
      expect(spoken, isNot(contains('---')));
    });

    test('keeps link labels and never reads URLs', () {
      final spoken = speechPlainText(
        'See [the guide](https://example.com/secret).',
      );
      expect(spoken, 'See the guide.');
      expect(spoken, isNot(contains('example.com')));
    });

    test('drops images', () {
      expect(
        speechPlainText('Look ![a chart](https://example.com/a.png) here'),
        'Look here',
      );
    });

    test('strips inline code ticks but keeps the code text', () {
      expect(speechPlainText('Use `user_id` now'), 'Use user_id now');
    });

    test('strips emphasis markers but keeps words', () {
      expect(
        speechPlainText('**Bold** and *italic* and ~~gone~~'),
        'Bold and italic and gone',
      );
    });

    test('strips headings, blockquotes and bullets', () {
      expect(
        speechPlainText('## Title\n> quoted\n- first\n1. second'),
        'Title\nquoted\nfirst\n1. second',
      );
    });

    test('strips HTML tags and decodes common entities', () {
      expect(
        speechPlainText('<b>Hi</b> there &amp; <i>more</i>'),
        'Hi there & more',
      );
    });

    test('leaves currency untouched', () {
      expect(
        speechPlainText('It costs \$5 and \$10.'),
        'It costs \$5 and \$10.',
      );
    });

    test('returns empty when only code is present', () {
      expect(speechPlainText('```\nprint(1);\n```'), '');
    });

    test('returns empty when only unspeakable math is present', () {
      expect(speechPlainText(r'$++$'), '');
    });

    test('handles empty and whitespace input', () {
      expect(speechPlainText(''), '');
      expect(speechPlainText('   \n\t'), '');
    });

    test(r'does not read \left or \leftarrow as \le', () {
      final matrix = speechPlainText(r'$\left( \frac{a}{b} \right)$');
      expect(matrix, contains('a over b'));
      expect(matrix, isNot(contains('less than')));
      expect(speechPlainText(r'$\leftarrow$'), isNot(contains('less than')));
    });

    test('keeps generic types inside inline code', () {
      expect(speechPlainText('Use `List<int>` here'), 'Use List<int> here');
      expect(
        speechPlainText('A `Map<String, int>` works'),
        'A Map<String, int> works',
      );
    });

    test('keeps absolute-value math', () {
      expect(speechPlainText(r'$|x|$'), '|x|');
      expect(
        speechPlainText(r'The length $|x|$ is positive.'),
        'The length |x| is positive.',
      );
    });

    test('drops tables written without outer pipes', () {
      expect(speechPlainText('a | b\n--- | ---\n1 | 2\ndone'), 'done');
    });

    test('speaks multi-digit exponents', () {
      expect(speechPlainText(r'$x^10$'), contains('to the power of 10'));
    });

    test('keeps escaped currency literal', () {
      expect(speechPlainText(r'Price \$5, tax \$1.'), r'Price $5, tax $1.');
    });

    test('keeps reference link labels', () {
      expect(speechPlainText('See [guide][1] now'), 'See guide now');
    });

    test('drops blockquoted code fences', () {
      expect(
        speechPlainText('Before\n> ```dart\n> final x = 1;\n> ```\nAfter'),
        'Before\nAfter',
      );
    });

    test('speaks nested LaTeX arguments', () {
      expect(
        speechPlainText(r'$$\frac{\sqrt{2}}{2}$$'),
        contains('square root of 2 over 2'),
      );
    });
  });
}
