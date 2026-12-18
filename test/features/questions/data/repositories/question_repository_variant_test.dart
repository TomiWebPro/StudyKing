import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:studyking/core/data/enums.dart';
import 'package:studyking/core/data/models/question_model.dart';
import 'package:studyking/features/questions/data/repositories/question_repository.dart';

/// In-memory fake `Box<Question>` supporting the operations the variant family
/// repository methods rely on: [values], [get], and [put].
class _FakeQuestionBox implements Box<Question> {
  final Map<dynamic, Question> _storage = {};

  @override
  Iterable<Question> get values => _storage.values;

  @override
  Question? get(dynamic key, {Question? defaultValue}) =>
      _storage[key.toString()] ?? defaultValue;

  @override
  Future<void> put(dynamic key, Question value) async {
    _storage[key.toString()] = value;
  }

  @override
  Future<void> delete(dynamic key) async => _storage.remove(key.toString());

  @override
  Future<int> clear() async {
    final count = _storage.length;
    _storage.clear();
    return count;
  }

  @override
  bool get isOpen => true;

  @override
  String get name => 'questions';

  @override
  int get length => _storage.length;

  @override
  bool get isNotEmpty => _storage.isNotEmpty;

  @override
  bool get isEmpty => _storage.isEmpty;

  @override
  bool containsKey(dynamic key) => _storage.containsKey(key.toString());

  @override
  Stream<BoxEvent> watch({dynamic key}) => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Question _q(
  String id, {
  String variantGroupId = '',
  List<String> variantIds = const [],
}) {
  return Question(
    id: id,
    text: 'Q $id',
    type: QuestionType.singleChoice,
    subjectId: 's',
    topicId: 't',
    variantGroupId: variantGroupId,
    variantIds: variantIds,
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );
}

void main() {
  group('QuestionRepository variant family methods', () {
    late QuestionRepository repository;
    late _FakeQuestionBox fakeBox;

    setUp(() {
      repository = QuestionRepository();
      fakeBox = _FakeQuestionBox();
      repository.attachBox(fakeBox);
    });

    test('getByVariantGroupId returns only members of the group', () async {
      await repository.create(_q('base', variantGroupId: 'g1'));
      await repository.create(_q('v1', variantGroupId: 'g1'));
      await repository.create(_q('v2', variantGroupId: 'g1'));
      await repository.create(_q('other', variantGroupId: 'g2'));

      final result = await repository.getByVariantGroupId('g1');

      expect(result.isSuccess, isTrue);
      expect(result.data!.map((q) => q.id).toList()..sort(),
          ['base', 'v1', 'v2']);
    });

    test('getByVariantGroupId returns empty for unknown/empty group', () async {
      expect((await repository.getByVariantGroupId('')).data, isEmpty);
      expect((await repository.getByVariantGroupId('nope')).data, isEmpty);
    });

    test('getVariantFamily returns base plus linked variants', () async {
      await repository.create(
        _q('base', variantGroupId: 'g1', variantIds: ['v1']),
      );
      await repository.create(_q('v1', variantGroupId: 'g1'));

      final result = await repository.getVariantFamily('base');

      expect(result.isSuccess, isTrue);
      expect(result.data!.length, 2);
      expect(result.data!.map((q) => q.id), contains('base'));
      expect(result.data!.map((q) => q.id), contains('v1'));
    });

    test('getVariantFamily fails when base is missing', () async {
      final result = await repository.getVariantFamily('ghost');
      expect(result.isFailure, isTrue);
      expect(result.error, contains('Question_not_found: ghost'));
    });

    test(
        'getVariantFamily propagates a read failure instead of reporting '
        'not found', () async {
      final throwing = QuestionRepository()..attachBox(_ThrowingGetBox());

      final result = await throwing.getVariantFamily('q1');

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Box get error'),
          reason: 'the original read error must reach the caller');
      expect(result.error, isNot(contains('Question_not_found')),
          reason: 'a storage failure is not a missing question');
    });

    test('linkVariant cross-links base and variant', () async {
      await repository.create(_q('base'));
      await repository.create(_q('v1'));

      final linkResult = await repository.linkVariant(
        baseId: 'base',
        variantId: 'v1',
        groupId: 'g-new',
      );
      expect(linkResult.isSuccess, isTrue);

      final base = (await repository.get('base')).data!;
      final variant = (await repository.get('v1')).data!;

      expect(base.variantIds, contains('v1'));
      expect(base.variantGroupId, 'g-new');
      expect(variant.variantGroupId, 'g-new');
      expect(variant.variantIds, contains('base'));
    });

    test('linkVariant bumps updatedAt on both linked questions', () async {
      await repository.create(_q('base'));
      await repository.create(_q('v1'));

      final linkResult = await repository.linkVariant(
        baseId: 'base',
        variantId: 'v1',
        groupId: 'g-new',
      );

      expect(linkResult.isSuccess, isTrue);
      final base = (await repository.get('base')).data!;
      final variant = (await repository.get('v1')).data!;
      expect(
        base.updatedAt.isAfter(DateTime(2026, 1, 1)),
        isTrue,
        reason: 'a new variant link must look modified to sync/export',
      );
      expect(
        variant.updatedAt.isAfter(DateTime(2026, 1, 1)),
        isTrue,
        reason: 'a new variant link must look modified to sync/export',
      );
    });

    test('linkVariant rejects linking a question to itself', () async {
      await repository.create(_q('base'));
      final result = await repository.linkVariant(
        baseId: 'base',
        variantId: 'base',
        groupId: 'g',
      );
      expect(result.isFailure, isTrue);
    });

    test('linkVariant fails when a participant is missing', () async {
      await repository.create(_q('base'));
      final result = await repository.linkVariant(
        baseId: 'base',
        variantId: 'missing',
        groupId: 'g',
      );
      expect(result.isFailure, isTrue);
    });

    // #1230: linkVariant must be idempotent and must not leave stale family
    // links behind when a variant is re-linked to a different base.
    test('linkVariant is idempotent for the same pair', () async {
      await repository.create(_q('base'));
      await repository.create(_q('v1'));

      for (var i = 0; i < 3; i++) {
        final result = await repository.linkVariant(
          baseId: 'base',
          variantId: 'v1',
          groupId: 'g1',
        );
        expect(result.isSuccess, isTrue);
      }

      final base = (await repository.get('base')).data!;
      final variant = (await repository.get('v1')).data!;
      expect(base.variantIds.where((id) => id == 'v1').length, 1);
      expect(variant.variantIds.where((id) => id == 'base').length, 1);
    });

    test('re-linking a variant to a new base detaches it from the old base',
        () async {
      await repository.create(_q('baseA'));
      await repository.create(_q('baseB'));
      await repository.create(_q('v1'));

      expect(
        (await repository.linkVariant(
                baseId: 'baseA', variantId: 'v1', groupId: 'gA'))
            .isSuccess,
        isTrue,
      );
      expect(
        (await repository.linkVariant(
                baseId: 'baseB', variantId: 'v1', groupId: 'gB'))
            .isSuccess,
        isTrue,
      );

      final oldBase = (await repository.get('baseA')).data!;
      final newBase = (await repository.get('baseB')).data!;
      final variant = (await repository.get('v1')).data!;
      expect(oldBase.variantIds, isNot(contains('v1')),
          reason: 'the old base must not keep a stale link');
      expect(newBase.variantIds, contains('v1'));
      expect(variant.variantIds, contains('baseB'));
      expect(variant.variantIds, isNot(contains('baseA')));
      expect(variant.variantGroupId, 'gB');
    });

    test('getVariantFamily never mixes members of two groups', () async {
      // Legacy inconsistent state: the base still links a question that was
      // moved to a different group.
      await repository.create(_q('base', variantGroupId: 'g1', variantIds: ['v1']));
      await repository.create(_q('v1', variantGroupId: 'g2'));
      await repository.create(_q('v2', variantGroupId: 'g1'));

      final result = await repository.getVariantFamily('base');

      expect(result.isSuccess, isTrue);
      final ids = result.data!.map((q) => q.id).toList();
      expect(ids, containsAll(['base', 'v2']));
      expect(ids, isNot(contains('v1')),
          reason: 'a member of another group must not leak into this family');
    });

    test('linkVariant rejects a base that already heads another group',
        () async {
      await repository.create(_q('base', variantGroupId: 'g-old'));
      await repository.create(_q('v1'));

      final result = await repository.linkVariant(
        baseId: 'base',
        variantId: 'v1',
        groupId: 'g-new',
      );

      expect(result.isFailure, isTrue);
      expect(result.error, contains('Question_already_in_group'));
      final base = (await repository.get('base')).data!;
      expect(base.variantGroupId, 'g-old');
      expect(base.variantIds, isEmpty);
    });

    test('getByVariantGroupId fails when box is closed', () async {
      final closed = QuestionRepository()
        ..attachBox(_ClosedBox());
      final result = await closed.getByVariantGroupId('g1');
      expect(result.isFailure, isTrue);
    });
  });
}

class _ClosedBox implements Box<Question> {
  @override
  bool get isOpen => false;

  @override
  String get name => 'questions';

  @override
  int get length => 0;

  @override
  bool get isNotEmpty => false;

  @override
  bool get isEmpty => true;

  @override
  Iterable<Question> get values => const [];

  @override
  Question? get(dynamic key, {Question? defaultValue}) => defaultValue;

  @override
  Future<void> put(dynamic key, Question value) async {}

  @override
  Future<void> delete(dynamic key) async {}

  @override
  Future<int> clear() async => 0;

  @override
  bool containsKey(dynamic key) => false;

  @override
  Stream<BoxEvent> watch({dynamic key}) => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Box whose reads throw, like a corrupted Hive box.
class _ThrowingGetBox implements Box<Question> {
  @override
  bool get isOpen => true;

  @override
  String get name => 'questions';

  @override
  int get length => 0;

  @override
  bool get isNotEmpty => false;

  @override
  bool get isEmpty => true;

  @override
  Iterable<Question> get values => throw Exception('Box values error');

  @override
  Question? get(dynamic key, {Question? defaultValue}) =>
      throw Exception('Box get error');

  @override
  Future<void> put(dynamic key, Question value) async =>
      throw Exception('Box put error');

  @override
  Future<void> delete(dynamic key) async =>
      throw Exception('Box delete error');

  @override
  Future<int> clear() async => throw Exception('Box clear error');

  @override
  bool containsKey(dynamic key) => false;

  @override
  Stream<BoxEvent> watch({dynamic key}) => const Stream.empty();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
