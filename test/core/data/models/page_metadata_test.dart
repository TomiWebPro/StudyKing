import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/page_metadata.dart';

void main() {
  group('PageMetadata', () {
    test('fromMap trims values and ignores blank strings', () {
      final m = PageMetadata.fromMap({
        'title': '  T  ',
        'description': '   ',
        'author': 'A',
        'canonicalUrl': '',
      });
      expect(m.title, 'T');
      expect(m.description, isNull);
      expect(m.author, 'A');
      expect(m.canonicalUrl, isNull);
    });

    test('fromMap ignores non-string values', () {
      final m = PageMetadata.fromMap({
        'title': 42,
        'author': null,
      });
      expect(m.title, isNull);
      expect(m.author, isNull);
    });

    test('toMap round-trips populated values', () {
      final m = PageMetadata(
        title: 'T',
        description: 'D',
        author: 'A',
        publicationDate: '2026-01-02',
        siteName: 'S',
        canonicalUrl: 'https://x.com',
      );
      final map = m.toMap();
      expect(map['title'], 'T');
      expect(map['description'], 'D');
      expect(map['author'], 'A');
      expect(map['publicationDate'], '2026-01-02');
      expect(map['siteName'], 'S');
      expect(map['canonicalUrl'], 'https://x.com');
      expect(PageMetadata.fromMap(map).canonicalUrl, 'https://x.com');
    });

    test('isEmpty is true when nothing is set', () {
      expect(const PageMetadata().isEmpty, isTrue);
      expect(const PageMetadata(title: 'x').isEmpty, isFalse);
    });

    test('copyWith overrides only provided fields', () {
      final m = const PageMetadata(title: 'T').copyWith(description: 'D');
      expect(m.title, 'T');
      expect(m.description, 'D');
    });
  });
}
