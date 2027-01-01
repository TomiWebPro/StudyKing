import 'package:material_ui/material_ui.dart' hide LoadingIndicator;
import 'package:flutter_test/flutter_test.dart';
import 'package:studyking/core/data/models/subject_model.dart';
import 'package:studyking/core/routes/app_router.dart';

void main() {
  group('AppRoutes', () {
    test('settings', () => expect(AppRoutes.settings, '/settings'));
    test('profile', () => expect(AppRoutes.profile, '/profile'));
    test('apiConfig', () => expect(AppRoutes.apiConfig, '/api-config'));
    test('quickGuide', () => expect(AppRoutes.quickGuide, '/quick-guide'));
    test('mentor', () => expect(AppRoutes.mentor, '/mentor'));
    test('dashboard', () => expect(AppRoutes.dashboard, '/dashboard'));
    test('upload', () => expect(AppRoutes.upload, '/upload'));
    test('subjectSelection', () => expect(AppRoutes.subjectSelection, '/subject-selection'));
    test('subjectDetail', () => expect(AppRoutes.subjectDetail, '/subject-detail'));
    test('practiceSession', () => expect(AppRoutes.practiceSession, '/practice-session'));
    test('sessionTracker', () => expect(AppRoutes.sessionTracker, '/session-tracker'));
    test('sessionHistory', () => expect(AppRoutes.sessionHistory, '/session-history'));
    test('tutor', () => expect(AppRoutes.tutor, '/tutor'));
    test('planner', () => expect(AppRoutes.planner, '/planner'));
    test('lessonDetail', () => expect(AppRoutes.lessonDetail, '/lesson-detail'));
    test('lessonList', () => expect(AppRoutes.lessonList, '/lesson-list'));
    test('llmTasks', () => expect(AppRoutes.llmTasks, '/llm-tasks'));
    test('focusMode', () => expect(AppRoutes.focusMode, '/focus-mode'));
    test('examSession', () => expect(AppRoutes.examSession, '/exam-session'));
    test('contentLibrary', () => expect(AppRoutes.contentLibrary, '/content-library'));
    test('sourceDetail', () => expect(AppRoutes.sourceDetail, '/source-detail'));
    test('questionBank', () => expect(AppRoutes.questionBank, '/question-bank'));
    test('topicList', () => expect(AppRoutes.topicList, '/topic-list'));
  });

  group('Subject', () {
    test('Subject can be passed directly as route argument', () {
      final subject = Subject(id: 's1', name: 'Math', color: '0xFF0000');
      expect(subject.id, 's1');
      expect(subject.name, 'Math');
      expect(subject.color, '0xFF0000');
      expect(subject.description, isNull);
      expect(subject.syllabus, isNull);
      expect(subject.code, isNull);
      expect(subject.teacher, isNull);
      expect(subject.examDate, isNull);
      expect(subject.topicIds, isEmpty);
    });

    test('Subject with all fields', () {
      final subject = Subject(
        id: 's1',
        name: 'Math',
        description: 'Algebra course',
        syllabus: 'Syllabus content',
        code: 'MATH101',
        teacher: 'Dr. Smith',
        color: '0xFF0000',
        examDate: DateTime(2025, 6, 1),
        topicIds: ['t1', 't2'],
      );
      expect(subject.id, 's1');
      expect(subject.name, 'Math');
      expect(subject.description, 'Algebra course');
      expect(subject.syllabus, 'Syllabus content');
      expect(subject.code, 'MATH101');
      expect(subject.teacher, 'Dr. Smith');
      expect(subject.color, '0xFF0000');
      expect(subject.examDate, DateTime(2025, 6, 1));
      expect(subject.topicIds, ['t1', 't2']);
    });

    test('topicIds defaults to empty list', () {
      final subject = Subject(id: 's1', name: 'Math', color: '0xFF0000');
      expect(subject.topicIds, isA<List<String>>());
      expect(subject.topicIds, isEmpty);
    });
  });

  group('PracticeSessionArgs', () {
    test('creates with required fields only', () {
      final args = const PracticeSessionArgs(subjectId: 's1');
      expect(args.subjectId, 's1');
      expect(args.topicId, isNull);
      expect(args.questionCount, 10);
      expect(args.isSpacedRepetition, false);
    });

    test('creates with all fields', () {
      final args = const PracticeSessionArgs(
        subjectId: 's1',
        topicId: 't1',
        questionCount: 20,
        isSpacedRepetition: true,
        orderedQuestionIds: ['q1', 'q2'],
      );
      expect(args.subjectId, 's1');
      expect(args.topicId, 't1');
      expect(args.questionCount, 20);
      expect(args.isSpacedRepetition, true);
      expect(args.orderedQuestionIds, ['q1', 'q2']);
    });

    test('orderedQuestionIds defaults to null', () {
      final args = const PracticeSessionArgs(subjectId: 's1');
      expect(args.orderedQuestionIds, isNull);
    });

    test('questionCount defaults to 10', () {
      final args = const PracticeSessionArgs(subjectId: 's1');
      expect(args.questionCount, 10);
    });

    test('isSpacedRepetition defaults to false', () {
      final args = const PracticeSessionArgs(subjectId: 's1');
      expect(args.isSpacedRepetition, false);
    });

    test('topicId can be null', () {
      final args = const PracticeSessionArgs(subjectId: 's1');
      expect(args.topicId, isNull);
    });
  });

  group('ExamSessionArgs', () {
    test('creates with required fields only', () {
      final args = const ExamSessionArgs(
        subjectId: 's1',
        subjectName: 'Math',
      );
      expect(args.subjectId, 's1');
      expect(args.subjectName, 'Math');
    });

    test('creates with all fields', () {
      final args = const ExamSessionArgs(
        subjectId: 's1',
        subjectName: 'Physics',
      );
      expect(args.subjectId, 's1');
      expect(args.subjectName, 'Physics');
    });

    test('subjectId is preserved', () {
      final args = const ExamSessionArgs(
        subjectId: 'subject-42',
        subjectName: 'Chemistry',
      );
      expect(args.subjectId, 'subject-42');
    });

    test('subjectName is preserved', () {
      final args = const ExamSessionArgs(
        subjectId: 's1',
        subjectName: 'Biology',
      );
      expect(args.subjectName, 'Biology');
    });
  });

  group('DashboardArgs', () {
    test('creates with studentId', () {
      final args = const DashboardArgs(studentId: 'student-123');
      expect(args.studentId, 'student-123');
    });

    test('preserves studentId value', () {
      final args = const DashboardArgs(studentId: 'custom-id');
      expect(args.studentId, 'custom-id');
    });
  });

  group('TutorArgs', () {
    test('creates with required fields only', () {
      final args = const TutorArgs(
        topicId: 't1',
        topicTitle: 'Algebra',
        subjectId: 's1',
      );
      expect(args.topicId, 't1');
      expect(args.topicTitle, 'Algebra');
      expect(args.subjectId, 's1');
      expect(args.durationMinutes, 45);
    });

    test('creates with all fields', () {
      final args = const TutorArgs(
        topicId: 't1',
        topicTitle: 'Algebra',
        subjectId: 's1',
        durationMinutes: 60,
      );
      expect(args.topicId, 't1');
      expect(args.topicTitle, 'Algebra');
      expect(args.subjectId, 's1');
      expect(args.durationMinutes, 60);
    });

    test('durationMinutes defaults to 45', () {
      final args = const TutorArgs(
        topicId: 't1',
        topicTitle: 'Algebra',
        subjectId: 's1',
      );
      expect(args.durationMinutes, 45);
    });

    test('scheduledSessionId defaults to null', () {
      final args = const TutorArgs(
        topicId: 't1',
        topicTitle: 'Algebra',
        subjectId: 's1',
      );
      expect(args.scheduledSessionId, isNull);
    });

    test('scheduledSessionId can be set', () {
      final args = const TutorArgs(
        topicId: 't1',
        topicTitle: 'Algebra',
        subjectId: 's1',
        durationMinutes: 60,
        scheduledSessionId: 'session-123',
      );
      expect(args.scheduledSessionId, 'session-123');
    });

    test('lessonId defaults to null and can be set', () {
      final defaults = const TutorArgs(
        topicId: 't1',
        topicTitle: 'Algebra',
        subjectId: 's1',
      );
      expect(defaults.lessonId, isNull);

      final withLesson = const TutorArgs(
        topicId: 't1',
        topicTitle: 'Algebra',
        subjectId: 's1',
        lessonId: 'l9',
      );
      expect(withLesson.lessonId, 'l9');
    });
  });

  group('LessonDetailArgs', () {
    test('creates with required fields only', () {
      final args = const LessonDetailArgs(
        lessonId: 'l1',
        topicId: 't1',
        topicTitle: 'Algebra',
      );
      expect(args.lessonId, 'l1');
      expect(args.topicId, 't1');
      expect(args.topicTitle, 'Algebra');
      expect(args.subjectId, isNull);
    });

    test('creates with all fields', () {
      final args = const LessonDetailArgs(
        lessonId: 'l1',
        topicId: 't1',
        topicTitle: 'Algebra',
        subjectId: 's1',
      );
      expect(args.lessonId, 'l1');
      expect(args.topicId, 't1');
      expect(args.topicTitle, 'Algebra');
      expect(args.subjectId, 's1');
    });

    test('subjectId defaults to null', () {
      final args = const LessonDetailArgs(
        lessonId: 'l1',
        topicId: 't1',
        topicTitle: 'Algebra',
      );
      expect(args.subjectId, isNull);
    });
  });

  group('LessonListArgs', () {
    test('creates with required fields only', () {
      final args = const LessonListArgs(
        topicId: 't1',
        topicTitle: 'Algebra',
      );
      expect(args.topicId, 't1');
      expect(args.topicTitle, 'Algebra');
      expect(args.subjectId, isNull);
    });

    test('creates with all fields', () {
      final args = const LessonListArgs(
        topicId: 't1',
        topicTitle: 'Algebra',
        subjectId: 's1',
      );
      expect(args.topicId, 't1');
      expect(args.topicTitle, 'Algebra');
      expect(args.subjectId, 's1');
    });

    test('subjectId defaults to null', () {
      final args = const LessonListArgs(
        topicId: 't1',
        topicTitle: 'Algebra',
      );
      expect(args.subjectId, isNull);
    });
  });

  group('onGenerateRoute', () {
    group('simple routes (no args required)', () {
      final simpleRoutes = <String>[
        AppRoutes.settings,
        AppRoutes.profile,
        AppRoutes.apiConfig,
        AppRoutes.quickGuide,
        AppRoutes.mentor,
        AppRoutes.upload,
        AppRoutes.subjectSelection,
        AppRoutes.sessionTracker,
        AppRoutes.sessionHistory,
        AppRoutes.planner,
        AppRoutes.contentLibrary,
        AppRoutes.questionBank,
      ];

      for (final routeName in simpleRoutes) {
        test('returns PageRouteBuilder for $routeName', () {
          final route = onGenerateRoute(RouteSettings(name: routeName));
          expect(route, isNotNull);
          expect(route!.settings.name, routeName);
          expect(route, isA<PageRouteBuilder>());
        });
      }
    });

    group('upload', () {
      test('ignores malformed preselection', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.upload,
          arguments: 42,
        ));
        expect(route?.settings.name, AppRoutes.upload);
      });

      test('returns route with string arg', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.upload,
          arguments: 'subject-1',
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.upload);
        expect(route, isA<PageRouteBuilder>());
      });

      test('returns route with null arg', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.upload,
          arguments: null,
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.upload);
        expect(route, isA<PageRouteBuilder>());
      });

      test('returns route with no arg', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.upload,
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.upload);
        expect(route, isA<PageRouteBuilder>());
      });
    });

    group('subjectSelection', () {
      test('returns route with Subject arg', () {
        final subject = Subject(
          id: 's1',
          name: 'Math',
        );
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.subjectSelection,
          arguments: subject,
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.subjectSelection);
        expect(route, isA<PageRouteBuilder>());
      });

      test('returns route with null arg', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.subjectSelection,
          arguments: null,
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.subjectSelection);
        expect(route, isA<PageRouteBuilder>());
      });

      test('returns route with string arg (not Subject)', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.subjectSelection,
          arguments: 'not-a-subject',
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.subjectSelection);
        expect(route, isA<PageRouteBuilder>());
      });

      test('returns route with int arg (not Subject)', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.subjectSelection,
          arguments: 42,
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.subjectSelection);
        expect(route, isA<PageRouteBuilder>());
      });
    });

    group('malformed string arguments (#1552)', () {
      final routes = <String>[
        AppRoutes.contentLibrary,
        AppRoutes.sourceDetail,
        AppRoutes.questionBank,
        AppRoutes.flashcards,
      ];
      final malformed = <Object>[
        42,
        <String, dynamic>{'id': 'x'},
      ];

      for (final routeName in routes) {
        for (final argument in malformed) {
          test("$routeName with ${argument.runtimeType} does not throw", () {
            expect(
              () => onGenerateRoute(RouteSettings(
                name: routeName,
                arguments: argument,
              )),
              returnsNormally,
            );
          });
        }
      }
    });

    group('unknown route (default case)', () {
      test('returns error route for unknown route name', () {
        final route = onGenerateRoute(const RouteSettings(name: '/unknown'));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, '/unknown');
      });

      test('returns error route for empty route name', () {
        final route = onGenerateRoute(const RouteSettings(name: ''));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, '');
      });

      test('returns error route for null route name', () {
        final route = onGenerateRoute(const RouteSettings(name: null));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, null);
      });
    });

    group('dashboard', () {
      test('returns route with DashboardArgs', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.dashboard,
          arguments: const DashboardArgs(studentId: 'student-123'),
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.dashboard);
      });

      test('returns route without args using default services', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.dashboard,
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.dashboard);
      });

      test('returns route with null args using defaults', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.dashboard,
          arguments: null,
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.dashboard);
      });

      test('returns route with non-DashboardArgs using defaults', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.dashboard,
          arguments: 'invalid',
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.dashboard);
      });
    });

    group('subjectDetail', () {
      test('returns route with Subject (required only)', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.subjectDetail,
          arguments: Subject(id: 's1', name: 'Math', color: '0xFF0000'),
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.subjectDetail);
      });

      test('returns route with Subject (all fields)', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.subjectDetail,
          arguments: Subject(
            id: 's1',
            name: 'Math',
            description: 'Algebra',
            syllabus: 'Syllabus',
            code: 'MATH101',
            teacher: 'Dr. Smith',
            color: '0xFF0000',
            examDate: DateTime(2025, 6, 1),
            topicIds: ['t1', 't2'],
          ),
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.subjectDetail);
      });

      test('returns error route without args', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.subjectDetail,
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.subjectDetail);
      });

      test('returns error route with null args', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.subjectDetail,
          arguments: null,
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.subjectDetail);
      });

      test('returns error route with string args', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.subjectDetail,
          arguments: 'wrong type',
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.subjectDetail);
      });

      test('returns error route with Map args instead of Subject', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.subjectDetail,
          arguments: <String, dynamic>{'id': 's1'},
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.subjectDetail);
      });

      test('returns error route with int args', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.subjectDetail,
          arguments: 123,
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.subjectDetail);
      });
    });

    group('practiceSession', () {
      test('returns route with PracticeSessionArgs (required only)', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.practiceSession,
          arguments: const PracticeSessionArgs(subjectId: 's1'),
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.practiceSession);
      });

      test('returns route with PracticeSessionArgs (all fields)', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.practiceSession,
          arguments: const PracticeSessionArgs(
            subjectId: 's1',
            topicId: 't1',
            questionCount: 20,
            isSpacedRepetition: true,
          ),
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.practiceSession);
      });

      test('returns error route without args', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.practiceSession,
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.practiceSession);
      });

      test('returns error route with null args', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.practiceSession,
          arguments: null,
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.practiceSession);
      });

      test('returns error route with string args', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.practiceSession,
          arguments: 'wrong type',
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.practiceSession);
      });

      test('returns error route with Map args instead of PracticeSessionArgs', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.practiceSession,
          arguments: <String, dynamic>{'subjectId': 's1'},
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.practiceSession);
      });
    });

    group('tutor', () {
      test('returns route with TutorArgs (required only)', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.tutor,
          arguments: const TutorArgs(
            topicId: 't1',
            topicTitle: 'Algebra',
            subjectId: 's1',
          ),
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.tutor);
      });

      test('returns route with TutorArgs (custom duration)', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.tutor,
          arguments: const TutorArgs(
            topicId: 't1',
            topicTitle: 'Algebra',
            subjectId: 's1',
            durationMinutes: 90,
          ),
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.tutor);
      });

      test('returns error route without args', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.tutor,
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.tutor);
      });

      test('returns error route with null args', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.tutor,
          arguments: null,
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.tutor);
      });

      test('returns error route with string args', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.tutor,
          arguments: 'wrong type',
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.tutor);
      });

      test('returns error route with Map args instead of TutorArgs', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.tutor,
          arguments: <String, dynamic>{'topicId': 't1'},
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.tutor);
      });
    });

    group('llmTasks', () {
      test('returns route without args', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.llmTasks,
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.llmTasks);
      });

      test('returns route with args (ignored)', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.llmTasks,
          arguments: 'anything',
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.llmTasks);
      });

      test('returns route with null args', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.llmTasks,
          arguments: null,
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.llmTasks);
      });
    });

    group('lessonList', () {
      test('returns route with LessonListArgs (required only)', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.lessonList,
          arguments: const LessonListArgs(topicId: 't1', topicTitle: 'Algebra'),
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.lessonList);
      });

      test('returns route with LessonListArgs (all fields)', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.lessonList,
          arguments: const LessonListArgs(
            topicId: 't1',
            topicTitle: 'Algebra',
            subjectId: 's1',
          ),
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.lessonList);
      });

      test('returns error route without args', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.lessonList,
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.lessonList);
      });

      test('returns error route with null args', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.lessonList,
          arguments: null,
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.lessonList);
      });

      test('returns error route with string args', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.lessonList,
          arguments: 'wrong type',
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.lessonList);
      });

      test('returns error route with Map args instead of LessonListArgs', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.lessonList,
          arguments: <String, dynamic>{'topicId': 't1'},
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.lessonList);
      });
    });

    group('lessonDetail', () {
      test('returns route with LessonDetailArgs (required only)', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.lessonDetail,
          arguments: const LessonDetailArgs(
            lessonId: 'l1',
            topicId: 't1',
            topicTitle: 'Algebra',
          ),
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.lessonDetail);
      });

      test('returns route with LessonDetailArgs (all fields)', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.lessonDetail,
          arguments: const LessonDetailArgs(
            lessonId: 'l1',
            topicId: 't1',
            topicTitle: 'Algebra',
            subjectId: 's1',
          ),
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.lessonDetail);
      });

      test('returns error route without args', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.lessonDetail,
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.lessonDetail);
      });

      test('returns error route with null args', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.lessonDetail,
          arguments: null,
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.lessonDetail);
      });

      test('returns error route with string args', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.lessonDetail,
          arguments: 'wrong type',
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.lessonDetail);
      });

      test('returns error route with Map args instead of LessonDetailArgs', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.lessonDetail,
          arguments: <String, dynamic>{'lessonId': 'l1'},
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.lessonDetail);
      });
    });

    group('focusMode', () {
      test('returns route without args', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.focusMode,
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.focusMode);
      });

      test('returns route with args (ignored)', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.focusMode,
          arguments: 'anything',
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.focusMode);
      });

      test('returns route with null args', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.focusMode,
          arguments: null,
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.focusMode);
      });
    });

    group('examSession', () {
      test('returns route with ExamSessionArgs', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.examSession,
          arguments: const ExamSessionArgs(
            subjectId: 's1',
            subjectName: 'Math',
          ),
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.examSession);
      });

      test('returns error route without args', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.examSession,
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.examSession);
      });

      test('returns error route with null args', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.examSession,
          arguments: null,
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.examSession);
      });

      test('returns error route with string args', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.examSession,
          arguments: 'wrong type',
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.examSession);
      });

      test('returns error route with Map args', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.examSession,
          arguments: <String, dynamic>{'subjectId': 's1'},
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.examSession);
      });
    });

    group('contentLibrary', () {
      test('returns route without args', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.contentLibrary,
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.contentLibrary);
      });

      test('returns route with string arg', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.contentLibrary,
          arguments: 'subject-1',
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.contentLibrary);
      });

      test('returns route with null arg', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.contentLibrary,
          arguments: null,
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.contentLibrary);
      });
    });

    group('sourceDetail', () {
      test('returns route with sourceId arg', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.sourceDetail,
          arguments: 'source-1',
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.sourceDetail);
      });

      test('returns error route without args', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.sourceDetail,
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.sourceDetail);
      });

      test('returns error route with null arg', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.sourceDetail,
          arguments: null,
        ));
        expect(route, isNotNull);
        expect(route, isA<PageRouteBuilder>());
        expect(route!.settings.name, AppRoutes.sourceDetail);
      });
    });

    group('questionBank', () {
      test('returns route without args', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.questionBank,
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.questionBank);
      });

      test('returns route with string arg', () {
        final route = onGenerateRoute(RouteSettings(
          name: AppRoutes.questionBank,
          arguments: 'question-1',
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.questionBank);
      });

      test('returns route with null arg', () {
        final route = onGenerateRoute(const RouteSettings(
          name: AppRoutes.questionBank,
          arguments: null,
        ));
        expect(route, isNotNull);
        expect(route!.settings.name, AppRoutes.questionBank);
      });
    });

    group('wrong-typed string arguments (#2281)', () {
      final wrongTypedArguments = <Object?>[
        42,
        true,
        <String, dynamic>{'id': 'x'},
        Object(),
      ];
      final stringRoutes = <String>[
        AppRoutes.contentLibrary,
        AppRoutes.sourceDetail,
        AppRoutes.questionBank,
        AppRoutes.flashcards,
      ];

      for (final routeName in stringRoutes) {
        for (final argument in wrongTypedArguments) {
          test(
              '$routeName returns a route instead of throwing for '
              '${argument.runtimeType}', () {
            expect(
              () => onGenerateRoute(
                RouteSettings(name: routeName, arguments: argument),
              ),
              returnsNormally,
            );
          });
        }
      }
    });
  });

  group('_materialPageRoute (tested indirectly via onGenerateRoute)', () {
    test('creates route with 200ms transition duration', () {
      final route = onGenerateRoute(const RouteSettings(
        name: AppRoutes.settings,
      ));
      final builder = route as PageRouteBuilder;
      expect(builder.transitionDuration, const Duration(milliseconds: 200));
    });

    test('uses the same duration for push and pop (#1629)', () {
      final route = onGenerateRoute(const RouteSettings(
        name: AppRoutes.settings,
      ));
      final builder = route as PageRouteBuilder;
      expect(builder.transitionDuration, const Duration(milliseconds: 200));
      expect(builder.reverseTransitionDuration, builder.transitionDuration);
    });

    test('preserves route settings name', () {
      const settings = RouteSettings(name: AppRoutes.profile);
      final route = onGenerateRoute(settings);
      expect(route?.settings.name, AppRoutes.profile);
    });

    test('preserves route settings arguments', () {
      final args = const DashboardArgs(studentId: 'test-student');
      final route = onGenerateRoute(RouteSettings(
        name: AppRoutes.dashboard,
        arguments: args,
      ));
      expect(route?.settings.arguments, same(args));
    });

    test('has a valid pageBuilder', () {
      final route = onGenerateRoute(const RouteSettings(
        name: AppRoutes.settings,
      ));
      final builder = route as PageRouteBuilder;
      expect(builder.pageBuilder, isA<RoutePageBuilder>());
    });

    test('has a valid transitionsBuilder', () {
      final route = onGenerateRoute(const RouteSettings(
        name: AppRoutes.settings,
      ));
      final builder = route as PageRouteBuilder;
      expect(builder.transitionsBuilder, isNotNull);
    });
  });

  group('_errorRoute (tested indirectly via onGenerateRoute)', () {
    test('error route has 200ms transition duration', () {
      final route = onGenerateRoute(const RouteSettings(
        name: AppRoutes.subjectDetail,
      ));
      final builder = route as PageRouteBuilder;
      expect(builder.transitionDuration, const Duration(milliseconds: 200));
    });

    test('error route uses the same duration for push and pop (#1629)', () {
      final route = onGenerateRoute(const RouteSettings(
        name: AppRoutes.subjectDetail,
      ));
      final builder = route as PageRouteBuilder;
      expect(builder.reverseTransitionDuration, builder.transitionDuration);
    });

    test('error route preserves settings name', () {
      final route = onGenerateRoute(const RouteSettings(
        name: AppRoutes.subjectDetail,
      ));
      expect(route?.settings.name, AppRoutes.subjectDetail);
    });
  });

  group('route settings consistency', () {
    test('all generated routes have matching settings name', () {
      for (final routeName in appRoutesAll) {
        final route = onGenerateRoute(RouteSettings(name: routeName));
        expect(route, isNotNull);
        expect(route!.settings.name, routeName);
      }
    });
  });
}

final List<String> appRoutesAll = [
  AppRoutes.settings,
  AppRoutes.profile,
  AppRoutes.apiConfig,
  AppRoutes.quickGuide,
  AppRoutes.mentor,
  AppRoutes.dashboard,
  AppRoutes.upload,
  AppRoutes.subjectSelection,
  AppRoutes.subjectDetail,
  AppRoutes.practiceSession,
  AppRoutes.sessionTracker,
  AppRoutes.sessionHistory,
  AppRoutes.tutor,
  AppRoutes.planner,
  AppRoutes.lessonDetail,
  AppRoutes.lessonList,
  AppRoutes.llmTasks,
  AppRoutes.focusMode,
  AppRoutes.examSession,
  AppRoutes.contentLibrary,
  AppRoutes.sourceDetail,
  AppRoutes.questionBank,
];
