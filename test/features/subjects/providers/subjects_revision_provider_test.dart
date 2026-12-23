import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/errors/result.dart';
import 'package:studyking/features/subjects/data/repositories/subject_repository.dart';
import 'package:studyking/features/subjects/providers/subjects_list_provider.dart';
import 'package:studyking/features/subjects/providers/subjects_repository_provider.dart';
import 'package:studyking/features/subjects/providers/subjects_revision_provider.dart';

class _FakeSubjectRepository extends SubjectRepository {
  final List<Subject> subjects = [Subject(id: '1', name: 'Math')];

  @override
  Future<Result<void>> init() async => Result.success(null);

  @override
  Future<Result<List<Subject>>> getAll() async =>
      Result.success([...subjects]);
}

class _FixedRepository extends SubjectsRepositoryNotifier {
  _FixedRepository(this._repository);

  final SubjectRepository _repository;

  @override
  Future<SubjectRepository> build() async => _repository;
}

void main() {
  late _FakeSubjectRepository repository;
  late ProviderContainer container;

  setUp(() {
    repository = _FakeSubjectRepository();
    container = ProviderContainer(
      overrides: [
        subjectsRepositoryProvider.overrideWith(
          () => _FixedRepository(repository),
        ),
      ],
    );
    addTearDown(container.dispose);
  });

  Future<List<String>> names() async => [
    for (final subject in await container.read(subjectListProvider.future))
      subject.name,
  ];

  test('starts with no change', () {
    expect(container.read(subjectsRevisionProvider), 0);
  });

  test('a change makes the subjects be read again', () async {
    container.listen(subjectListProvider, (_, _) {});
    expect(await names(), ['Math']);

    repository.subjects.add(Subject(id: '2', name: 'History'));
    expect(await names(), ['Math']);

    container.read(subjectsRevisionProvider.notifier).state++;
    expect(await names(), ['Math', 'History']);
  });
}