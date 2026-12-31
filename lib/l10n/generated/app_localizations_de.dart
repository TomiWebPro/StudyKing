// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for German (`de`).
class AppLocalizationsDe extends AppLocalizations {
  AppLocalizationsDe([String locale = 'de']) : super(locale);

  @override
  String get lessonByCall => 'Lektion per Anruf';

  @override
  String get callConsent =>
      'Einen kostenpflichtigen Internetanruf starten? Der Anbieter erhält Audio, Lernziele, Thema und bis zu sechs der letzten Textnachrichten. Ein Transkript kommt in deinen Lektionsverlauf. Lass StudyKing geöffnet. Wenn du die App verlässt, endet der Anruf.';

  @override
  String get liveMute => 'Stummschalten';

  @override
  String get liveUnmute => 'Ton einschalten';

  @override
  String get liveMuted =>
      'Stummgeschaltet · Die Gesprächszeit wird weiter berechnet.';

  @override
  String get liveVoice => 'Live-Sprache';

  @override
  String get liveUnavailable =>
      'Verwende die native App und richte in den Einstellungen einen direkten OpenAI-API-Schlüssel mit GPT-Live-Zugang ein. Du kannst im Chat weitermachen.';

  @override
  String get liveConsent =>
      'Einen kostenpflichtigen Anruf starten? Der Anbieter erhält Mikrofonton, Thema und bis zu sechs der letzten Textnachrichten. Du kannst jederzeit unterbrechen. Dieser Anruf ändert weder deinen Chat noch Noten oder Plan.';

  @override
  String get liveConnecting => 'Mikrofon wird verbunden …';

  @override
  String get liveActive => 'Mikrofon an · Sprich, wann immer du bereit bist.';

  @override
  String get liveFailed =>
      'Live-Sprache wurde beendet. Prüfe Mikrofonberechtigung, Verbindung und API-Limits.';

  @override
  String get liveDenied => 'Prüfe deinen API-Schlüssel und den Modellzugang.';

  @override
  String get liveEnd => 'Anruf beenden';

  @override
  String get liveEnded => 'Anruf beendet';

  @override
  String get liveBusy => 'Beende die Aufnahme, bevor du Live-Sprache startest.';

  @override
  String get lessonsLoadFailed => 'Lektionen konnten nicht geladen werden.';

  @override
  String get topicsLoadFailed => 'Themen konnten nicht geladen werden.';

  @override
  String get lessonStatusesLoadFailed =>
      'Lektionsfortschritt konnte nicht geladen werden.';

  @override
  String get roadmapsEmptyHelp =>
      'Erstelle eine Roadmap, um deine Ziele zu ordnen und Meilensteine zu verfolgen.';

  @override
  String get mentorShortHint => 'Frag mich';

  @override
  String get severalSubjectsPlan => 'Mehrere Fächer';

  @override
  String get oneSubjectPlan => 'Ein Fach';

  @override
  String get roadmapsTab => 'Roadmaps';

  @override
  String get focusTab => 'Fokus';

  @override
  String get subjectsTab => 'Fächer';

  @override
  String get homeTab => 'Start';

  @override
  String topicMasteryCount(int count, String level) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Themen',
      one: '1 Thema',
    );
    return '$_temp0 · $level';
  }

  @override
  String get validHours => 'Gib 1 bis 24 Stunden ein';

  @override
  String get positiveDays => 'Gib mindestens einen Tag ein';

  @override
  String maxDays(int max) {
    return 'Gib höchstens $max Tage ein';
  }

  @override
  String get hoursHelper => 'Stunden pro Tag (1‑24)';

  @override
  String get daysHelper => 'Anzahl der Lerntage';

  @override
  String feedbackStars(int count) {
    return '$count von 5 Sternen';
  }

  @override
  String get speakerDisable => 'Sprachausgabe ausschalten';

  @override
  String get speakerEnable => 'Sprachausgabe einschalten';

  @override
  String get lessonUnavailable => 'Noch kein Inhalt';

  @override
  String get planTab => 'Plan';

  @override
  String get additionalModes => 'Weitere Übungsarten';

  @override
  String heatmapDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Tagen',
      one: '1 Tag',
    );
    return 'Aktivität an $_temp0. Zum Erkunden tageweise verschieben.';
  }

  @override
  String get heatMore => 'Mehr';

  @override
  String get heatLess => 'Weniger';

  @override
  String get senderMentor => 'Mentor';

  @override
  String get tutorComposerHintShort => 'Nachricht';

  @override
  String get mentorCapabilityScheduleShort => 'Termin';

  @override
  String get mentorCapabilityTopicsShort => 'Lernthemen';

  @override
  String get appTitle => 'StudyKing';

  @override
  String get subjects => 'Fächer';

  @override
  String get practice => 'Üben';

  @override
  String get settings => 'Einstellungen';

  @override
  String get settingsLoadFailedUsingDefaults =>
      'Ihre Einstellungen konnten nicht geladen werden. Die Standardwerte werden verwendet.';

  @override
  String get studyPlannerShort => 'Lernplaner';

  @override
  String get studyPlanner => 'Lernplaner';

  @override
  String get createStudyPlan => 'Lernplan erstellen';

  @override
  String get courseSubject => 'Kurs/Fach';

  @override
  String get courseHint => 'z. B. Organische Chemie';

  @override
  String get days => 'Tage';

  @override
  String daysAndTopics(int days, int topics) {
    final intl.NumberFormat daysNumberFormat = intl.NumberFormat.decimalPattern(
      localeName,
    );
    final String daysString = daysNumberFormat.format(days);
    final intl.NumberFormat topicsNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String topicsString = topicsNumberFormat.format(topics);

    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$daysString Tage',
      one: '1 Tag',
    );
    String _temp1 = intl.Intl.pluralLogic(
      topics,
      locale: localeName,
      other: '$topicsString Themen',
      one: '1 Thema',
    );
    return '$_temp0, $_temp1';
  }

  @override
  String get dailyPace => 'Tagespensum';

  @override
  String get hoursPerDay => 'Stunden/Tag';

  @override
  String get generatePlan => 'Plan erstellen';

  @override
  String get generating => 'Wird erstellt …';

  @override
  String get generatingReport => 'Bericht wird erstellt …';

  @override
  String get yourStudySchedule => 'Dein Lernkalender';

  @override
  String topicLabel(int number) {
    return 'Thema $number';
  }

  @override
  String sessionDurationMinutes(int minutes) {
    return '$minutes Min. lernen';
  }

  @override
  String get fillAllFieldsCorrectly => 'Bitte fülle alle Felder richtig aus';

  @override
  String generatedPlanOverDays(String course, int days, int totalHours) {
    return 'Plan für $course über $days Tage erstellt (insgesamt $totalHours Stunden)';
  }

  @override
  String planHoursExceedsDailyCap(int totalHours, int cap) {
    return 'Die Stunden pro Tag ($totalHours) liegen über der Empfehlung von $cap Stunden. Vielleicht nimmst du dir weniger vor; der Plan wird trotzdem vollständig erstellt.';
  }

  @override
  String get planFeasibilityTitle => 'Prüfe deinen Plan';

  @override
  String planFeasibilityTooAmbitious(int percent, int days, int hours) {
    return 'Dieses Ziel wirkt zu ehrgeizig: Dein Plan deckt etwa $percent% des geschätzten Aufwands ab. Erwäge etwa $days Tage mit $hours Std./Tag.';
  }

  @override
  String planFeasibilityTooLight(int percent, int days, int hours) {
    return 'Dieses Ziel lässt viel Zeit übrig: Dein Plan deckt etwa $percent% des geschätzten Aufwands ab. Erwäge etwa $days Tage mit $hours Std./Tag.';
  }

  @override
  String get letMeAdjust => 'Ich passe es an';

  @override
  String get generateAnyway => 'Trotzdem erstellen';

  @override
  String get advisorWorkloadEstimate => 'Geschätzter Aufwand';

  @override
  String get advisorPathwaySuggestion => 'Vorgeschlagener Lernweg';

  @override
  String get studentAvailabilityTitle => 'Deine Verfügbarkeit';

  @override
  String get availabilityStudyDays => 'Lerntage';

  @override
  String get availabilityPreferredHours => 'Bevorzugte Zeiten';

  @override
  String get availabilityStartHour => 'Beginn';

  @override
  String get availabilityEndHour => 'Ende';

  @override
  String get decreaseDailySessionLimit => 'Tageslimit für Einheiten senken';

  @override
  String get increaseDailySessionLimit => 'Tageslimit für Einheiten erhöhen';

  @override
  String get availabilityMaxSessionsPerDay => 'Max. Einheiten pro Tag';

  @override
  String get availabilitySessionDuration => 'Standarddauer (Min.)';

  @override
  String get availabilityBlackoutDates => 'Gesperrte Tage';

  @override
  String get availabilityAddBlackoutDate => 'Datum hinzufügen';

  @override
  String get availabilitySave => 'Verfügbarkeit speichern';

  @override
  String get availabilitySaved => 'Verfügbarkeit gespeichert';

  @override
  String get availabilitySaveFailed =>
      'Verfügbarkeit konnte nicht gespeichert werden';

  @override
  String get availabilityLoadFailed =>
      'Verfügbarkeit konnte nicht geladen werden';

  @override
  String get availabilityEdit => 'Bearbeiten';

  @override
  String get availabilityNone => 'Keine';

  @override
  String get availabilityInvalidHours =>
      'Die Endzeit muss nach der Startzeit liegen';

  @override
  String availabilitySummary(String days, int start, int end, int max) {
    return '$days · $start:00–$end:00 · max. $max/Tag';
  }

  @override
  String availabilityOutsideHours(int start, int end) {
    return 'Außerhalb deiner Verfügbarkeit ($start:00–$end:00)';
  }

  @override
  String get availabilityUnavailableDay =>
      'Dieser Tag gehört nicht zu deinen Lerntagen';

  @override
  String availabilityMaxSessionsReached(int max) {
    return 'Du hast an diesem Tag schon $max Einheit(en)';
  }

  @override
  String mentorScheduleOutsideAvailability(String next) {
    return 'Diese Zeit liegt außerhalb deiner Verfügbarkeit. Nächster freier Termin: $next.';
  }

  @override
  String overDaysPlural(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Tage',
      one: '1 Tag',
      zero: '0 Tage',
    );
    return 'über $_temp0';
  }

  @override
  String totalHoursPlural(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Stunden insgesamt',
      one: '1 Stunde insgesamt',
    );
    return '$_temp0';
  }

  @override
  String get today => 'Heute';

  @override
  String get yesterday => 'Gestern';

  @override
  String get unknown => 'Unbekannt';

  @override
  String durationDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count T.',
      one: '1 T.',
    );
    return '$_temp0';
  }

  @override
  String durationHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Std.',
      one: '1 Std.',
    );
    return '$_temp0';
  }

  @override
  String durationMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Min.',
      one: '1 Min.',
    );
    return '$_temp0';
  }

  @override
  String durationSeconds(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Sek.',
      one: '1 Sek.',
    );
    return '$_temp0';
  }

  @override
  String get practiceMode => 'Übungsmodus';

  @override
  String get practiceOptions => 'Übungsoptionen';

  @override
  String get noSubjects => 'Keine Fächer';

  @override
  String get noPracticeSessionsYet => 'Noch keine Übungen';

  @override
  String get addSubjectsAndQuestionsToStartPracticing =>
      'Füge Fächer und Fragen hinzu, um zu üben';

  @override
  String get addSubjectsFromSubjectsTab => 'Füge Fächer im Tab „Fächer“ hinzu';

  @override
  String get addSubject => 'Fach hinzufügen';

  @override
  String get practiceModes => 'Übungsmodi';

  @override
  String get quickPractice => 'Schnellübung';

  @override
  String randomQuestions(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count zufällige Fragen',
      one: '1 zufällige Frage',
    );
    return '$_temp0';
  }

  @override
  String quickPracticeUpToQuestions(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Bis zu $count Fragen, für dich geordnet',
      one: 'Bis zu 1 Frage, für dich ausgewählt',
    );
    return '$_temp0';
  }

  @override
  String get spacedRepetition => 'Verteiltes Lernen';

  @override
  String get topicFocus => 'Themenfokus';

  @override
  String get practiceSpecificTopics => 'Bestimmte Themen üben';

  @override
  String get dashboardLoadFailed => 'Übersicht konnte nicht geladen werden.';

  @override
  String get planSwitchFailed => 'Der Lernplan konnte nicht gewechselt werden.';

  @override
  String get plannerLoadFailed => 'Planer konnte nicht geladen werden.';

  @override
  String get practiceLoadFailed => 'Übungen konnten nicht geladen werden.';

  @override
  String get tutorLoadFailed => 'Tutor konnte nicht gestartet werden.';

  @override
  String get mentorLoadFailed => 'Mentor konnte nicht gestartet werden.';

  @override
  String get checkApiSettingsHint =>
      'Prüfe die API-Konfiguration in den Einstellungen und versuche es erneut.';

  @override
  String get weakAreasLoadFailed => 'Schwächen konnten nicht geladen werden.';

  @override
  String get chartData => 'Daten ansehen';

  @override
  String get weakAreas => 'Schwächen';

  @override
  String get focusOnMistakes => 'Fehler gezielt üben';

  @override
  String get yourSubjects => 'Deine Fächer';

  @override
  String get readyForPractice => 'Bereit zum Üben';

  @override
  String get practiceAvailable => 'Übung verfügbar';

  @override
  String get selectSubject => 'Fach wählen';

  @override
  String get practiceModeTitle => 'Übungsmodus';

  @override
  String get autoSelect => 'Automatisch';

  @override
  String get aiPicksOptimalQuestions => 'KI wählt passende Fragen';

  @override
  String get chooseSubject => 'Fach auswählen';

  @override
  String get noCode => 'Kein Kürzel';

  @override
  String get topicSelectionComingSoon => 'Themenauswahl kommt bald!';

  @override
  String get createQuestionsFirst =>
      'Noch keine Fragen. Erstelle zuerst welche.';

  @override
  String get topicsStudied => 'Gelernte Themen';

  @override
  String get noAnswersForWeakAreas =>
      'Beantworte zuerst einige Fragen, dann lassen sich deine Schwächen finden.';

  @override
  String get noWeakAreasFound => 'Keine Schwächen gefunden. Weiter so!';

  @override
  String get noMasteryDataForSyllabus =>
      'Noch keine Daten zum Können in diesem Lehrplan.';

  @override
  String get atRiskQuestions => 'Gefährdete Fragen';

  @override
  String get atRiskQuestionsDescription =>
      'Fragen üben, die du am wenigsten sicher kannst';

  @override
  String get noWeakAreasQuestions =>
      'Keine Fragen zu deinen Schwächen verfügbar.';

  @override
  String get selectSyllabusToPracticeWeakAreas =>
      'Wähle einen Lehrplan, um alle Schwächen zusammen zu üben.';

  @override
  String get noQuestionsAvailable => 'Keine Fragen verfügbar';

  @override
  String get noQuestionsForSelectedSubject =>
      'Für das gewählte Fach oder Thema gibt es keine Fragen. Erstelle welche!';

  @override
  String get time => 'Zeit';

  @override
  String get score => 'Ergebnis';

  @override
  String get correct => 'Richtig';

  @override
  String get yourAnswer => 'Deine Antwort';

  @override
  String get binaryAnswerPlaceholder => 'Antwort als Zeichnung oder Bild';

  @override
  String yourAnswerCharacters(int count) {
    return 'Deine Antwort ($count Zeichen)';
  }

  @override
  String get submitAnswer => 'Abgeben';

  @override
  String get gradingAnswer => 'Deine Antwort wird bewertet …';

  @override
  String get correctFeedback => 'Richtig!';

  @override
  String get incorrectFeedback => 'Falsch';

  @override
  String get previous => 'Zurück';

  @override
  String get next => 'Weiter';

  @override
  String get sessionResults => 'Ergebnis der Übung';

  @override
  String get practiceComplete => 'Übung geschafft!';

  @override
  String get totalQuestions => 'Fragen insgesamt';

  @override
  String get correctAnswers => 'Richtige Antworten';

  @override
  String questionNumber(int number) {
    return 'Frage $number';
  }

  @override
  String get accuracy => 'Genauigkeit';

  @override
  String topicAccuracySemantics(String percent) {
    return '$percent Genauigkeit';
  }

  @override
  String get examConfiguration => 'Prüfung einrichten';

  @override
  String get startExam => 'Prüfung starten';

  @override
  String get examDuration => 'Prüfungsdauer';

  @override
  String get numberOfQuestions => 'Anzahl der Fragen';

  @override
  String get incorrectLabel => 'Falsch';

  @override
  String get skippedLabel => 'Übersprungen';

  @override
  String get examAutoSubmitted =>
      'Die Prüfung wurde nach Ablauf der Zeit automatisch abgegeben.';

  @override
  String get examTimeFiveMinutesRemaining => 'Noch 5 Minuten';

  @override
  String get examTimeOneMinuteRemaining => 'Noch 1 Minute';

  @override
  String get examTimeUpSubmitting =>
      'Die Zeit ist abgelaufen. Die Prüfung wird abgegeben.';

  @override
  String get examTimeCritical => 'Zeit wird knapp';

  @override
  String get topicBreakdown => 'Nach Themen';

  @override
  String get answerSourceBreakdown => 'Quelle der Antwort';

  @override
  String get masteryDelta => 'Änderung des Könnens';

  @override
  String startingPractice(String mode) {
    return '$mode wird gestartet …';
  }

  @override
  String get backToPractice => 'Zurück zum Üben';

  @override
  String get swipeToDelete => 'Zum Löschen wischen';

  @override
  String get valueMustBePositive => 'Der Wert muss größer als null sein';

  @override
  String get correctExceedsQuestions =>
      'Es kann nicht mehr richtige Antworten als Fragen geben';

  @override
  String get practiceAgain => 'Noch einmal üben';

  @override
  String get nextUpLessonsUnavailable =>
      'Deine anstehenden Lektionen konnten nicht geladen werden.';

  @override
  String get nextUpWeakTopicsUnavailable =>
      'Deine schwachen Themen konnten nicht geladen werden.';

  @override
  String get allCaughtUp => 'Alles erledigt!';

  @override
  String get noReviewsScheduled => 'Keine Wiederholungen geplant.';

  @override
  String noDueQuestionsForTopic(String topic) {
    return 'Keine fälligen Fragen zu $topic.';
  }

  @override
  String get practiceWholeSubject => 'Ganzes Fach üben';

  @override
  String dueQuestionsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count fällig',
      one: '1 fällig',
    );
    return '$_temp0';
  }

  @override
  String get reviewDueQuestions => 'Fällige Fragen wiederholen';

  @override
  String get selectTopic => 'Thema wählen';

  @override
  String get noTopicsAvailable => 'Keine Themen verfügbar';

  @override
  String get questionsDueForReview => 'Fragen zu wiederholen';

  @override
  String get spacedRepetitionMode => 'Verteiltes Lernen';

  @override
  String get colorBlue => 'Blau';

  @override
  String get colorGreen => 'Grün';

  @override
  String get colorOrange => 'Orange';

  @override
  String get colorPurple => 'Violett';

  @override
  String get colorPink => 'Rosa';

  @override
  String get colorCyan => 'Cyan';

  @override
  String get colorAmber => 'Bernstein';

  @override
  String get colorDeepOrange => 'Dunkelorange';

  @override
  String get colorBlueGrey => 'Blaugrau';

  @override
  String get colorBlack => 'Schwarz';

  @override
  String get colorRed => 'Rot';

  @override
  String get colorBrown => 'Braun';

  @override
  String get colorGrey => 'Grau';

  @override
  String get colorDefaultInk => 'Standardtinte';

  @override
  String get strokeWidthThin => 'Dünne Strichstärke';

  @override
  String get strokeWidthMedium => 'Mittlere Strichstärke';

  @override
  String get strokeWidthThick => 'Dicke Strichstärke';

  @override
  String get profile => 'Profil';

  @override
  String get nameIsRequired => 'Bitte gib einen Namen ein';

  @override
  String get profileSavedSuccessfully => 'Profil gespeichert';

  @override
  String errorSavingProfile(String error) {
    return 'Fehler beim Speichern des Profils: $error';
  }

  @override
  String get chooseAvatar => 'Avatar wählen';

  @override
  String get confirm => 'Bestätigen';

  @override
  String get cancel => 'Abbrechen';

  @override
  String selectAvatar(String avatarName) {
    return 'Avatar $avatarName wählen';
  }

  @override
  String get fullName => 'Vollständiger Name';

  @override
  String get enterYourName => 'Gib deinen Namen ein';

  @override
  String get learningGoal => 'Lernziel';

  @override
  String get learningGoalHint => 'z. B. Abschlussprüfung, Zertifikat';

  @override
  String get accountInformation => 'Kontodaten';

  @override
  String get language => 'Sprache';

  @override
  String get english => 'Englisch';

  @override
  String get spanish => 'Spanisch';

  @override
  String get notifications => 'Benachrichtigungen';

  @override
  String get deleteAccountWarning =>
      'Beim Löschen deines Kontos werden alle Lerndaten endgültig entfernt';

  @override
  String get delete => 'Löschen';

  @override
  String get deleteAccount => 'Konto löschen';

  @override
  String get deleteAccountConfirmation =>
      'Möchtest du dein Konto wirklich löschen? Das lässt sich nicht rückgängig machen, und alle deine Lerndaten werden endgültig gelöscht.';

  @override
  String deleteAccountPurgeIncomplete(String deleted, String remaining) {
    return 'Nur teilweise gelöscht. Bereits gelöscht: $deleted. Noch vorhanden: $remaining. Versuche es erneut, um den Rest zu löschen.';
  }

  @override
  String deleteAccountPurgeFailed(String remaining) {
    return 'Es wurde nichts gelöscht. Noch vorhanden: $remaining.';
  }

  @override
  String get purgeStepNotifications => 'Benachrichtigungen';

  @override
  String get purgeStepStudyData => 'Lerndaten';

  @override
  String get purgeStepApiKeys => 'API-Schlüssel';

  @override
  String get purgeStepSettings => 'Einstellungen';

  @override
  String get purgeStepProfile => 'Profil';

  @override
  String get purgeStepBackupFiles => 'Sicherungsdateien';

  @override
  String get purgeStepStudentIdentity => 'Schülerkennung';

  @override
  String get purgeStepStorageKey => 'Speicherschlüssel';

  @override
  String get save => 'Speichern';

  @override
  String get userManagement => 'Benutzerverwaltung';

  @override
  String get currentUser => 'Aktueller Benutzer';

  @override
  String get manageYourProfile => 'Dein Profil verwalten';

  @override
  String get quickAccess => 'Schnellzugriff';

  @override
  String get quickGuide => 'Kurzhilfe';

  @override
  String get aiPoweredStudyAssistant => 'Lernassistent mit KI';

  @override
  String get appearance => 'Aussehen';

  @override
  String get theme => 'Design';

  @override
  String get light => 'Hell';

  @override
  String get dark => 'Dunkel';

  @override
  String get system => 'System';

  @override
  String get fontSize => 'Schriftgröße';

  @override
  String get small => 'Klein';

  @override
  String get fontSizeMedium => 'Mittel';

  @override
  String get large => 'Groß';

  @override
  String get leaveAnyway => 'Trotzdem verlassen';

  @override
  String get extraLarge => 'Sehr groß';

  @override
  String get aiConfiguration => 'KI-Konfiguration';

  @override
  String get apiKeys => 'API-Schlüssel';

  @override
  String get configured => 'Eingerichtet';

  @override
  String get notConfigured => 'Nicht eingerichtet';

  @override
  String get aiModel => 'KI-Modell';

  @override
  String get selectModelFromApi => 'Modell aus der API wählen';

  @override
  String get requestTimeout => 'Zeitlimit für Anfragen';

  @override
  String requestTimeoutOutOfRange(int min, int max) {
    return 'Das gespeicherte Zeitlimit liegt außerhalb des unterstützten Bereichs von $min-$max Sekunden. Wähle mit dem Regler einen neuen Wert.';
  }

  @override
  String secondsValue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Sekunden',
      one: '1 Sekunde',
    );
    return '$_temp0';
  }

  @override
  String get studyPreferences => 'Lerneinstellungen';

  @override
  String get studyReminders => 'Lernerinnerungen';

  @override
  String get enableNotificationAlerts => 'Benachrichtigungen einschalten';

  @override
  String get sessionDuration => 'Dauer einer Sitzung';

  @override
  String minutesValue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Minuten',
      one: '1 Minute',
    );
    return '$_temp0';
  }

  @override
  String get studyAnalytics => 'Lernanalyse';

  @override
  String get totalStudySessions => 'Sitzungen insgesamt';

  @override
  String sessionsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Sitzungen',
      one: '1 Sitzung',
    );
    return '$_temp0';
  }

  @override
  String get totalStudyTime => 'Lernzeit insgesamt';

  @override
  String get aboutSection => 'Info';

  @override
  String get aboutStudyKing => 'Über StudyKing';

  @override
  String get versionInfo => 'Version 0.1.0';

  @override
  String get signOut => 'Abmelden';

  @override
  String get apiKeyRequired => 'API-Schlüssel nötig';

  @override
  String get pleaseConfigureApiKey =>
      'Bitte richte zuerst deinen API-Schlüssel ein.';

  @override
  String get llmSetupMissingApiKey =>
      'Kein API-Schlüssel eingerichtet. Hinterlege in den Einstellungen einen API-Schlüssel, um die KI-Funktionen zu nutzen.';

  @override
  String get llmSetupMissingCustomBaseUrl =>
      'Keine Basis-URL eingerichtet. Richte in den Einstellungen deinen KI-Anbieter ein, um die KI-Funktionen zu nutzen.';

  @override
  String get ok => 'OK';

  @override
  String get unableToLoadModels =>
      'Modelle können gerade nicht geladen werden.';

  @override
  String get searchModels => 'Modelle suchen';

  @override
  String get noModelsMatch => 'Kein Modell passt zu deiner Suche';

  @override
  String get modelRequestTimedOut =>
      'Zeitüberschreitung bei der Modellabfrage. Bitte versuche es erneut.';

  @override
  String get unableToLoadModelsTryAgain =>
      'Modelle konnten nicht geladen werden. Bitte versuche es erneut.';

  @override
  String modelPricePerMillion(String price) {
    return '$price pro 1 Mio. Token';
  }

  @override
  String mentorInitFailed(String error) {
    return 'Mentor konnte nicht gestartet werden: $error. Richte in den Einstellungen deinen KI-Anbieter ein oder versuche es erneut.';
  }

  @override
  String get contentPipelineNotAvailable =>
      'Inhaltsverarbeitung nicht verfügbar';

  @override
  String get mentorInitFailedHint =>
      'Verbindungsproblem – richte in den Einstellungen einen KI-Anbieter ein';

  @override
  String get mentorNudgesUnavailable => 'Hinweise nicht verfügbar';

  @override
  String tutorInitFailed(String error) {
    return 'Tutor konnte nicht gestartet werden: $error. Richte in den Einstellungen deinen KI-Anbieter ein oder versuche es erneut.';
  }

  @override
  String get goBack => 'Zurück';

  @override
  String get tapToRefreshSection =>
      'Tippen, um diesen Bereich zu aktualisieren';

  @override
  String get retry => 'Erneut versuchen';

  @override
  String get retryNotAllowed =>
      'Diese Aufgabe kann nicht wiederholt werden – nur fehlgeschlagene Aufgaben können wiederholt werden';

  @override
  String get signOutConfirmation => 'Möchtest du dich wirklich abmelden?';

  @override
  String get sessionsLabel => 'Sitzungen';

  @override
  String get noActivity => 'Keine Aktivität – du warst diese Woche nicht da.';

  @override
  String get questionsLabel => 'Fragen';

  @override
  String get mySubjects => 'Meine Fächer';

  @override
  String get addNewSubject => 'Neues Fach hinzufügen';

  @override
  String get subjectName => 'Name des Fachs';

  @override
  String get subjectNameHint => 'z. B. Physik';

  @override
  String get subjectCodeOptional => 'Kürzel (optional)';

  @override
  String get subjectCodeHint => 'z. B. BIO-101';

  @override
  String get themeColor => 'Designfarbe';

  @override
  String get subjectColor => 'Farbe des Fachs';

  @override
  String get examDateOptional => 'Prüfungstermin (optional)';

  @override
  String get backupAndRestore => 'Sichern & Wiederherstellen';

  @override
  String get storageRecoveryNeeded =>
      'Einige Lerndatensätze konnten während des Speicher-Upgrades nicht gelesen werden';

  @override
  String storageRecoveryDescription(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count Datensätze wurden sicher in der verschlüsselten Quarantäne aufbewahrt.',
      one:
          '1 Datensatz wurde sicher in der verschlüsselten Quarantäne aufbewahrt.',
    );
    return '$_temp0';
  }

  @override
  String get storageRecoveryComplete =>
      'Alle erhaltenen Datensätze wurden wiederhergestellt.';

  @override
  String storageRecoveryPartial(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count Datensätze wurden wiederhergestellt; der Rest bleibt in Quarantäne.',
      one:
          '1 Datensatz wurde wiederhergestellt; der Rest bleibt in Quarantäne.',
      zero:
          'Die Datensätze konnten noch nicht wiederhergestellt werden und bleiben in Quarantäne.',
    );
    return '$_temp0';
  }

  @override
  String get backupAndRestoreTooltip => 'Sichern & Wiederherstellen';

  @override
  String get exportBackup => 'Sicherung exportieren';

  @override
  String get exportAllDataDescription => 'Alle deine Lerndaten exportieren';

  @override
  String get importBackup => 'Sicherung importieren';

  @override
  String get importFromFileDescription =>
      'Aus einer Sicherungsdatei wiederherstellen';

  @override
  String get backupExported => 'Sicherung exportiert';

  @override
  String get backupExportFailed => 'Sicherung konnte nicht exportiert werden';

  @override
  String get importConfirmTitle => 'Sicherung importieren';

  @override
  String importPreview(int boxes, int records) {
    String _temp0 = intl.Intl.pluralLogic(
      boxes,
      locale: localeName,
      other: '$boxes Bereiche',
      one: '1 Bereich',
    );
    String _temp1 = intl.Intl.pluralLogic(
      records,
      locale: localeName,
      other: '$records Einträgen',
      one: '1 Eintrag',
    );
    return 'Diese Sicherung enthält $_temp0 mit $_temp1. Vorhandene Daten können überschrieben werden. Fortfahren?';
  }

  @override
  String get importSuccess => 'Daten wiederhergestellt';

  @override
  String importRestoredRecords(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Einträge wiederhergestellt',
      one: '1 Eintrag wiederhergestellt',
    );
    return '$_temp0';
  }

  @override
  String importSkippedRecords(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Einträge übersprungen',
      one: '1 Eintrag übersprungen',
    );
    return '$_temp0';
  }

  @override
  String get importNothingRestored =>
      'Nichts wiederhergestellt: Alle gewählten Einträge wurden übersprungen.';

  @override
  String importSkippedBoxes(String boxes) {
    return 'Unverändert, weil Datensätze übersprungen wurden: $boxes';
  }

  @override
  String importRestoredWithMigrationError(String error) {
    return 'Daten wiederhergestellt, aber ältere Sitzungen konnten nicht übernommen werden: $error. Eventuell ist ein Neustart nötig.';
  }

  @override
  String get importSectionUnavailable =>
      'Auf diesem Gerät nicht unterstützt oder nicht verfügbar';

  @override
  String importNoSupportedBoxes(String boxes) {
    return 'Aus dieser Sicherung kann nichts wiederhergestellt werden: Diese Bereiche werden auf diesem Gerät nicht unterstützt oder sind nicht verfügbar: $boxes';
  }

  @override
  String clearStudyDataFailed(String error) {
    return 'Lerndaten konnten nicht gelöscht werden: $error';
  }

  @override
  String get importFailed => 'Daten konnten nicht wiederhergestellt werden';

  @override
  String get invalidBackupFile => 'Ungültige Sicherungsdatei';

  @override
  String get selectBackupFile => 'Sicherungsdatei wählen';

  @override
  String get selectDate => 'Datum wählen';

  @override
  String get createSubject => 'Fach erstellen';

  @override
  String get subjectCreatedSuccessfully => 'Fach erstellt';

  @override
  String get subjectCreatedApiKeyUnreadable =>
      'Fach erstellt, aber dein gespeicherter API-Schlüssel ließ sich nicht lesen. Prüfe ihn in den Einstellungen. Material kannst du trotzdem hochladen.';

  @override
  String uploadPrompt(String subject) {
    return 'Möchtest du Lernmaterial für $subject hochladen?';
  }

  @override
  String get noThanks => 'Nein danke';

  @override
  String errorCreatingSubject(String error) {
    return 'Fehler beim Erstellen des Fachs: $error';
  }

  @override
  String get pleaseEnterSubjectName => 'Bitte gib einen Namen für das Fach ein';

  @override
  String get descriptionOptional => 'Beschreibung (optional)';

  @override
  String get descriptionHint => 'Kurze Beschreibung des Fachs';

  @override
  String get teacherOptional => 'Lehrkraft (optional)';

  @override
  String get teacherHint => 'z. B. Dr. Anna Schmidt';

  @override
  String get syllabusScopeOptional => 'Lehrplan/Umfang (optional)';

  @override
  String get syllabusHint => 'Kurzer Überblick über den Lehrplan';

  @override
  String get teacherNameHint => 'Name der Lehrkraft eingeben';

  @override
  String get syllabusDescriptionHint => 'Beschreibung des Lehrplans eingeben';

  @override
  String get noSubjectsYet => 'Noch keine Fächer';

  @override
  String get addFirstSubject => 'Füge dein erstes Fach hinzu und lerne los';

  @override
  String get practiceSessions => 'Übungen';

  @override
  String get startPractice => 'Übung starten';

  @override
  String get noPracticeHistory => 'Kein Übungsverlauf';

  @override
  String get viewAllSessions => 'Alle Sitzungen ansehen';

  @override
  String get editSubject => 'Fach bearbeiten';

  @override
  String get deleteSubject => 'Fach löschen';

  @override
  String get deleteSubjectConfirmation =>
      'Möchtest du dieses Fach wirklich löschen? Damit werden auch alle zugehörigen Lektionen und Fragen gelöscht.';

  @override
  String deleteSubjectDependents(
    int topics,
    int lessons,
    int questions,
    int sources,
    int masteryStates,
    int sessions,
    int attempts,
  ) {
    return 'Dieses Fach löschen?\n\nWird gelöscht – Themen: $topics, Lektionen: $lessons, Fragen: $questions, Quellen: $sources, Einträge zum Können: $masteryStates\n\nBleibt ohne Bezug zum Fach erhalten – Sitzungen: $sessions, Versuche: $attempts';
  }

  @override
  String get sessionDetails => 'Details der Sitzung';

  @override
  String get close => 'Schließen';

  @override
  String get date => 'Datum';

  @override
  String get duration => 'Dauer';

  @override
  String get questions => 'Fragen';

  @override
  String get lessonsTab => 'Lektionen';

  @override
  String get practiceTab => 'Üben';

  @override
  String get historyTab => 'Verlauf';

  @override
  String get statsTab => 'Statistik';

  @override
  String get noLessonsYet => 'Noch keine Lektionen';

  @override
  String get startLearningByCreatingTopics =>
      'Erstelle Themen und Fragen, um loszulegen';

  @override
  String get addTopic => 'Thema hinzufügen';

  @override
  String get lesson => 'Lektion';

  @override
  String questionsCount(int count) {
    return 'Fragen: $count';
  }

  @override
  String variantCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Varianten',
      one: '1 Variante',
      zero: 'Keine Varianten',
    );
    return '$_temp0';
  }

  @override
  String get generateVariants => 'Varianten erstellen';

  @override
  String get tryVariant => 'Variante versuchen';

  @override
  String variantsGenerated(int count) {
    return '$count Varianten erstellt';
  }

  @override
  String practiceQuestionsFrom(String subjectName) {
    return 'Fragen aus $subjectName üben';
  }

  @override
  String get practiceProgress => 'Übungsfortschritt';

  @override
  String get overallScore => 'Gesamtergebnis';

  @override
  String get keepPracticing => 'Übe weiter, um dich zu verbessern!';

  @override
  String sessionNumber(int number) {
    return 'Sitzung $number';
  }

  @override
  String get selectFormat => 'Frageformat wählen:';

  @override
  String get studySessionTracker => 'Lernzeit erfassen';

  @override
  String get start => 'Start';

  @override
  String get end => 'Ende';

  @override
  String get sessionComplete => 'Sitzung beendet';

  @override
  String get howManyQuestions => 'Wie viele Fragen hast du beantwortet?';

  @override
  String get questionsAnswered => 'Beantwortete Fragen';

  @override
  String get skip => 'Überspringen';

  @override
  String get askTutorHelp => 'Tutor um Hilfe bitten';

  @override
  String get graphRenderer => 'Diagramm zeichnen';

  @override
  String get refreshGraph => 'Diagramm aktualisieren';

  @override
  String get validateGraphType => 'Diagrammtyp prüfen';

  @override
  String get uploadData => 'Daten hochladen';

  @override
  String get uploadDataFile => 'Datei hochladen';

  @override
  String get orPasteDataDirectly => 'Oder Daten direkt einfügen:';

  @override
  String get pasteDataHint => 'Durch Kommas getrennte Daten einfügen …';

  @override
  String get graphTypeDetection => 'Diagrammtyp erkennen';

  @override
  String get autoDetectFromData => 'Aus den Daten erkennen:';

  @override
  String get lineGraph => 'Liniendiagramm';

  @override
  String get barChart => 'Balkendiagramm';

  @override
  String get scatterPlot => 'Streudiagramm';

  @override
  String get pieChart => 'Kreisdiagramm';

  @override
  String get tableChart => 'Tabelle';

  @override
  String get flowchart => 'Flussdiagramm';

  @override
  String get noData => 'Keine Daten';

  @override
  String get llmValidation => 'LLM-Prüfung';

  @override
  String get useLlmToValidateGraph => 'Diagramm per LLM prüfen:';

  @override
  String get describeWhatYouSee => 'Beschreibe, was du im Diagramm siehst …';

  @override
  String get validateWithLlm => 'Per LLM prüfen';

  @override
  String get validating => 'Wird geprüft …';

  @override
  String get renderedGraph => 'Gezeichnetes Diagramm';

  @override
  String get noDataUploaded => 'Keine Daten hochgeladen';

  @override
  String get uploadOrPasteData =>
      'Lade Daten hoch oder füge sie ein, um sie darzustellen';

  @override
  String get selectGraphType => 'Wähle einen Diagrammtyp';

  @override
  String graphVisualization(String graphType) {
    return 'Darstellung als $graphType';
  }

  @override
  String dataPointsCount(int count) {
    return 'Datenpunkte: $count';
  }

  @override
  String graphTypeSetTo(String graphType) {
    return 'Diagrammtyp: $graphType';
  }

  @override
  String get uploadDataFileDialog => 'Datei hochladen';

  @override
  String get fileUploadImplemented => 'Hier käme das Hochladen von Dateien.';

  @override
  String get graphValidation => 'Diagrammprüfung';

  @override
  String typeLabel(String graphType) {
    return 'Typ: $graphType';
  }

  @override
  String get considerUsingPieChart =>
      'Bei wenigen Daten eignet sich ein Kreisdiagramm';

  @override
  String get considerUsingBarChart =>
      'Bei vielen Daten eignet sich ein Balkendiagramm';

  @override
  String get graphTypeMatchesData => 'Diagrammtyp passt zu den Daten';

  @override
  String get graphRefreshed => 'Diagramm aktualisiert';

  @override
  String get pleaseSelectGraphType => 'Bitte wähle zuerst einen Diagrammtyp';

  @override
  String get validationComplete => 'Prüfung abgeschlossen';

  @override
  String validationFailed(String error) {
    return 'Prüfung fehlgeschlagen: $error';
  }

  @override
  String get graphTypeDetectionError =>
      'Diagrammtyp konnte nicht erkannt werden';

  @override
  String get imageCaptured =>
      'Bild aufgenommen. Oben im Inhaltsfeld kannst du Notizen ergänzen.';

  @override
  String cameraError(String error) {
    return 'Kamerafehler: $error';
  }

  @override
  String get lessonScheduler => 'Lektionen planen';

  @override
  String get upcomingLessons => 'Nächste Lektionen';

  @override
  String get selectSubjectLabel => 'Fach wählen';

  @override
  String get generateQuestionTypes => 'Fragetypen erstellen';

  @override
  String get lessonProgress => 'Lektionsfortschritt';

  @override
  String percentComplete(int percent, int completed, int total) {
    return '$percent % fertig: $completed/$total Fragen erstellt';
  }

  @override
  String get scheduleLesson => 'Lektion planen';

  @override
  String get selectCalendarDate => 'Datum für die Lektion wählen';

  @override
  String get done => 'Fertig';

  @override
  String get createNewLesson => 'Neue Lektion erstellen';

  @override
  String get editExistingLesson => 'Lektion bearbeiten';

  @override
  String get mcq => 'Auswahl';

  @override
  String get inputLabel => 'Eingabe';

  @override
  String get graphLabel => 'Diagramm';

  @override
  String get quickGuideHelp => 'Hilfe zur Kurzhilfe';

  @override
  String get help => 'Hilfe';

  @override
  String get quickGuideIsThinking => 'Kurzhilfe denkt nach …';

  @override
  String get assistantResponding => 'Assistent antwortet';

  @override
  String get assistantResponseComplete => 'Antwort abgeschlossen';

  @override
  String get suggestedPrompts => 'Vorschläge';

  @override
  String get askAnything => 'Frag irgendetwas …';

  @override
  String get sendMessage => 'Nachricht senden';

  @override
  String get messageInputHint => 'Gib hier deine Frage ein';

  @override
  String get quickGuideHelpTitle => 'Hilfe zur Kurzhilfe';

  @override
  String get gotIt => 'Verstanden';

  @override
  String get addAnswerBeforeSubmitting =>
      'Füge vor dem Absenden eine Antwort hinzu.';

  @override
  String get type => 'Typ';

  @override
  String get pdfLabel => 'PDF';

  @override
  String get syllabusLabel => 'Lehrplan';

  @override
  String subjectSyllabus(String subject) {
    return '$subject-Lehrplan';
  }

  @override
  String get textbookLabel => 'Lehrbuch';

  @override
  String get videoLabel => 'Video';

  @override
  String get lectureNotesLabel => 'Vorlesungsnotizen';

  @override
  String get externalResourceLabel => 'Externe Quelle';

  @override
  String get imageLabel => 'Bild';

  @override
  String get webPageLabel => 'Webseite';

  @override
  String get audioLabel => 'Audio';

  @override
  String get documentLabel => 'Dokument';

  @override
  String get typeYourAnswerHere => 'Gib hier deine Antwort ein …';

  @override
  String get questionTypeNotSupported =>
      'Dieser Fragetyp wird in dieser Ansicht noch nicht unterstützt.';

  @override
  String get multipleChoice => 'Einfachauswahl';

  @override
  String get multipleSelect => 'Mehrfachauswahl';

  @override
  String get textAnswer => 'Textantwort';

  @override
  String get math => 'Mathe';

  @override
  String get essay => 'Aufsatz';

  @override
  String get diagram => 'Schaubild';

  @override
  String get stepByStep => 'Schritt für Schritt';

  @override
  String get audioRecording => 'Audioaufnahme';

  @override
  String get canvas => 'Zeichenfläche';

  @override
  String get fileUpload => 'Datei-Upload';

  @override
  String get graphDrawing => 'Graph zeichnen';

  @override
  String difficultyLabel(String level) {
    return 'Schwierigkeit: $level';
  }

  @override
  String get easy => 'Leicht';

  @override
  String get difficultyMedium => 'Mittel';

  @override
  String get hard => 'Schwer';

  @override
  String get selectAsAnswer => 'Als Antwort wählen';

  @override
  String get selectedRightOption => 'Richtige Option gewählt';

  @override
  String get tryAgain => 'Noch einmal';

  @override
  String get drawHere => 'Hier zeichnen …';

  @override
  String get writeHere => 'Hier schreiben';

  @override
  String get undoLastStroke => 'Letzten Strich zurücknehmen';

  @override
  String get redoLastStroke => 'Letzten Strich wiederholen';

  @override
  String get openDrawingCanvas => 'Zeichenfläche öffnen';

  @override
  String get clearAllDrawings => 'Alles löschen';

  @override
  String get canvasIsEmpty => 'Zeichenfläche ist leer';

  @override
  String drawingWithStrokes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Zeichnung mit $count Strichen',
      one: 'Zeichnung mit 1 Strich',
    );
    return '$_temp0';
  }

  @override
  String get saveDrawing => 'Zeichnung speichern';

  @override
  String get submitText => 'Text abgeben';

  @override
  String get drawingSaved => 'Zeichnung gespeichert.';

  @override
  String get failedToSaveDrawing =>
      'Zeichnung konnte nicht gespeichert werden. Versuche es erneut.';

  @override
  String get drawingCanvas => 'Zeichenfläche';

  @override
  String get drawYourAnswer => 'Zeichne deine Antwort mit Finger oder Stift';

  @override
  String get apiConfiguration => 'API-Konfiguration';

  @override
  String get configureApiKeys => 'API-Schlüssel einrichten';

  @override
  String get configureApiKeysDescription =>
      'Gib unten deine OpenRouter-Zugangsdaten ein. Damit laufen die KI-Funktionen.';

  @override
  String get openRouterApiKey => 'OpenRouter-API-Schlüssel';

  @override
  String get apiBaseUrl => 'API-Basis-URL';

  @override
  String get apiKeyHint => 'sk-or-v1-...';

  @override
  String get openAiApiKeyHint => 'sk-...';

  @override
  String get openCodeGoApiKeyHint => 'oc_sk_...';

  @override
  String get apiBaseUrlHint => 'https://openrouter.ai/api/v1';

  @override
  String get apiKeyDescription =>
      'Nötig, um Inhalte per LLM zu erstellen. Deinen Schlüssel bekommst du unter https://openrouter.ai/keys';

  @override
  String get apiBaseUrlDescription => 'Die Adresse des KI-Dienstes';

  @override
  String get saveApiKeys => 'API-Schlüssel speichern';

  @override
  String get apiKeyCannotBeEmpty => 'Der API-Schlüssel darf nicht leer sein';

  @override
  String get customProviderBaseUrlRequired =>
      'Für einen eigenen Anbieter ist eine Basis-URL nötig.';

  @override
  String get customBackupProviderBaseUrlRequired =>
      'Für einen eigenen Ersatzanbieter ist eine Basis-URL nötig.';

  @override
  String get apiKeysSavedSuccessfully => 'API-Schlüssel gespeichert';

  @override
  String get modelsBaseUrlRequired =>
      'Gib vor dem Laden der Modelle die API-Basis-URL für den eigenen Anbieter ein.';

  @override
  String get modelsInsecureEndpoint =>
      'Der Endpunkt des Anbieters ist ungültig oder unsicher. Verwende eine https://-URL oder für Ollama eine localhost-Adresse.';

  @override
  String get unableToSaveApiConfig =>
      'API-Konfiguration konnte nicht gespeichert werden. Bitte versuche es erneut.';

  @override
  String get currentSession => 'Aktuelle Sitzung';

  @override
  String get noActiveSession => 'Keine aktive Sitzung';

  @override
  String get tapStartToBegin => 'Tippe auf „Start“, um die Zeit zu erfassen';

  @override
  String get recentSessions => 'Letzte Sitzungen';

  @override
  String ofLabel(int count1, int count2) {
    return '$count1 von $count2';
  }

  @override
  String get viewAll => 'Alle ansehen';

  @override
  String get noSessionsYet => 'Noch keine Sitzungen';

  @override
  String get startYourFirstSession => 'Starte deine erste Sitzung!';

  @override
  String get filterByDate => 'Nach Datum filtern';

  @override
  String get filterBySubject => 'Nach Fach filtern';

  @override
  String get clearFilters => 'Filter löschen';

  @override
  String get clearFilterLabel => 'Löschen';

  @override
  String get totalTime => 'Gesamtzeit';

  @override
  String get average => 'Durchschnitt';

  @override
  String get noSessionsFoundForFilters => 'Keine Sitzungen für diese Filter';

  @override
  String get tryAdjustingFilters => 'Passe die Filter an';

  @override
  String get startStudyingToTrack =>
      'Lerne los, um deinen Fortschritt zu sehen';

  @override
  String get sessionDeleted => 'Sitzung gelöscht';

  @override
  String get sessionRunningCannotDelete =>
      'Diese Sitzung läuft noch. Halte den Timer an, bevor du sie löschst.';

  @override
  String get undo => 'Rückgängig';

  @override
  String failedToDeleteSession(String error) {
    return 'Sitzung konnte nicht gelöscht werden: $error';
  }

  @override
  String get deleteSession => 'Sitzung löschen';

  @override
  String get deleteSessionConfirmation =>
      'Möchtest du diese Sitzung wirklich löschen?';

  @override
  String get noQuestions => 'Keine Fragen';

  @override
  String questionsCountLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Fragen',
      one: '1 Frage',
    );
    return '$_temp0';
  }

  @override
  String correctOf(int correct, int total) {
    return 'Richtig: $correct/$total';
  }

  @override
  String get selectDateToFilter => 'Datum zum Filtern der Sitzungen wählen';

  @override
  String get filterBySubjectTitle => 'Nach Fach filtern';

  @override
  String get sessionHistory => 'Sitzungsverlauf';

  @override
  String get dashboard => 'Übersicht';

  @override
  String get studyDashboard => 'Lernübersicht';

  @override
  String get studyTime => 'Lernzeit';

  @override
  String get planAdherence => 'Plantreue';

  @override
  String get masteryOverview => 'Können im Überblick';

  @override
  String get topicPerformance => 'Leistung nach Themen';

  @override
  String get achievements => 'Erfolge';

  @override
  String get exportCsv => 'CSV exportieren';

  @override
  String get instrumentation => 'Fortschrittsanalyse';

  @override
  String get overall => 'Gesamt';

  @override
  String get thisWeek => 'Diese Woche';

  @override
  String get lowAdherenceDays => 'Schwache Tage';

  @override
  String get adherenceWeeklyTrend => '7-Tage-Trend';

  @override
  String get totalTopics => 'Themen insgesamt';

  @override
  String get mastered => 'Gemeistert';

  @override
  String masteredOfTotal(String mastered, String total) {
    return 'Gemeistert $mastered / $total';
  }

  @override
  String get topics => 'Themen';

  @override
  String get practiceAllWeakAreas => 'Alle Schwächen üben';

  @override
  String get practiceThisTopic => 'Dieses Thema üben';

  @override
  String get noTopicDataYet =>
      'Noch keine Themendaten. Lerne los, um deinen Fortschritt zu sehen!';

  @override
  String get masteryLevelNovice => 'Neuling';

  @override
  String get masteryLevelBrowsing => 'Einsteiger';

  @override
  String get masteryLevelDeveloping => 'Im Aufbau';

  @override
  String get masteryLevelProficient => 'Sicher';

  @override
  String get masteryLevelExpert => 'Profi';

  @override
  String get masteryLevel => 'Könnensstufe';

  @override
  String get bestStreak => 'Beste Serie';

  @override
  String progressCsvGenerated(int length) {
    return 'Fortschritt als CSV erstellt ($length Zeichen)';
  }

  @override
  String exportFailed(String error) {
    return 'Export fehlgeschlagen: $error';
  }

  @override
  String get instrumentationDataExported => 'Analysedaten exportiert';

  @override
  String attemptsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Versuche',
      one: '1 Versuch',
    );
    return '$_temp0';
  }

  @override
  String get weakAreasAccuracy => 'Schwächen (Genauigkeit < 70 %)';

  @override
  String get uploadContent => 'Inhalte hochladen';

  @override
  String get addStudyMaterials => 'Füge deiner Bibliothek Lernmaterial hinzu';

  @override
  String get titleRequired => 'Titel *';

  @override
  String get titleHint => 'z. B. Notizen zu Kapitel 5';

  @override
  String get subjectOptional => 'Fach (optional)';

  @override
  String get subjectAutoDetectHint => 'Ohne Fach sucht die KI das passende.';

  @override
  String get none => 'Keine Angabe';

  @override
  String get pasteText => 'Text einfügen';

  @override
  String get urlLink => 'URL / Link';

  @override
  String get urlRequired => 'URL *';

  @override
  String get urlHint => 'https://example.com/notes';

  @override
  String get contentRequired => 'Inhalt *';

  @override
  String get contentHint => 'Füge hier dein Lernmaterial ein …';

  @override
  String get uploading => 'Wird hochgeladen …';

  @override
  String get fillRequiredFields => 'Bitte fülle alle Pflichtfelder aus.';

  @override
  String get contentUploadedSuccessfully => 'Inhalt hochgeladen!';

  @override
  String uploadFailed(String error) {
    return 'Hochladen fehlgeschlagen: $error';
  }

  @override
  String get studentIdUnavailable =>
      'Dein Profil konnte nicht geladen werden. Bitte versuche es erneut.';

  @override
  String selectedFilesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Dateien gewählt',
      one: '1 Datei gewählt',
    );
    return '$_temp0';
  }

  @override
  String get planSummary => 'Plan im Überblick';

  @override
  String get total => 'Gesamt';

  @override
  String get newTopics => 'neu';

  @override
  String get reviewTopics => 'Wiederholung';

  @override
  String get coverage => 'Abdeckung';

  @override
  String get summaryReviewTopics => 'Wiederholungsthemen';

  @override
  String get summaryNewTopics => 'Neue Themen';

  @override
  String focusLabel(String areas) {
    return 'Schwerpunkt: $areas';
  }

  @override
  String get studyDay => 'Lerntag';

  @override
  String get rest => 'Pause';

  @override
  String get startTutoring => 'Unterricht starten';

  @override
  String questionsAndMinutes(int questions, int minutes) {
    return '$questions Fr. · $minutes Min.';
  }

  @override
  String topicQuestionsAndMinutes(int questions, int minutes) {
    return '$questions Fr. · $minutes Min.';
  }

  @override
  String get failedToGeneratePlan => 'Plan konnte nicht erstellt werden';

  @override
  String get llmTaskManager => 'LLM-Aufgaben';

  @override
  String activeCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count aktiv',
      one: '1 aktiv',
    );
    return '$_temp0';
  }

  @override
  String get noLlmTasksYet => 'Noch keine LLM-Aufgaben';

  @override
  String modelLabel(String modelId) {
    return 'Modell: $modelId';
  }

  @override
  String startedLabel(String time) {
    return 'Beginn: $time';
  }

  @override
  String queuedAtLabel(String time) {
    return 'Eingereiht um $time';
  }

  @override
  String endedLabel(String time) {
    return 'Ende: $time';
  }

  @override
  String tokensAndCost(int count, String cost) {
    return 'Tokens: $count ($cost)';
  }

  @override
  String get cancelTask => 'Abbrechen';

  @override
  String get testConnection => 'Verbindung testen';

  @override
  String get testing => 'Wird getestet …';

  @override
  String connectionSuccessful(int latency) {
    return 'Verbindung steht! Latenz: $latency ms';
  }

  @override
  String connectionFailed(String error) {
    return 'Verbindung fehlgeschlagen: $error';
  }

  @override
  String sessionHistoryCsvGenerated(int length) {
    return 'Sitzungsverlauf als CSV erstellt ($length Zeichen)';
  }

  @override
  String dailyPlanTarget(int questions, int minutes) {
    return 'Heute: $questions Fr., $minutes Min.';
  }

  @override
  String get noPlanForToday => 'Heute kein Plan';

  @override
  String planAdjustmentSuggested(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Tagen',
      one: '1 Tag',
    );
    return 'Seit $_temp0 hältst du dich wenig an den Plan. Möchtest du deinen Lernplan anpassen?';
  }

  @override
  String get adjustPlan => 'Plan anpassen';

  @override
  String get dismiss => 'Schließen';

  @override
  String get voiceInput => 'Spracheingabe';

  @override
  String get captureImage => 'Bild aufnehmen';

  @override
  String get camera => 'Kamera';

  @override
  String errorSavingSubject(String error) {
    return 'Fehler beim Speichern des Fachs: $error';
  }

  @override
  String failedToSaveSession(String error) {
    return 'Sitzung konnte nicht gespeichert werden: $error';
  }

  @override
  String get masteryChangesUnavailable =>
      'Für diese Einheit sind keine Beherrschungsänderungen verfügbar';

  @override
  String get avgSession => 'Ø Sitzung';

  @override
  String get totalSessionsLabel => 'Sitzungen insgesamt';

  @override
  String get currentStreakLabel => 'Aktuelle Serie';

  @override
  String get sessionsByDayOfWeek => 'Sitzungen nach Wochentag';

  @override
  String get performanceMetrics => 'Leistungswerte';

  @override
  String get studyTimeBySubject => 'Lernzeit nach Fach';

  @override
  String get noStudyTimeRecorded => 'Noch keine Lernzeit erfasst';

  @override
  String daysCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Tage',
      one: '1 Tag',
    );
    return '$_temp0';
  }

  @override
  String get noTopicsYetAddSome => 'Noch keine Themen – füge welche hinzu!';

  @override
  String get noLessonsUsePlanner =>
      'Keine Lektionen – erstelle sie mit dem Planer!';

  @override
  String get mentor => 'Mentor';

  @override
  String get startAiTutoring => 'KI-Tutor starten';

  @override
  String get endLesson => 'Lektion beenden';

  @override
  String get typeYourMessage => 'Nachricht eingeben …';

  @override
  String get send => 'Senden';

  @override
  String get progressReport => 'Fortschrittsbericht';

  @override
  String get askMentorAnything => 'Frag deinen Mentor …';

  @override
  String get mentorGreeting => 'KI-Mentor';

  @override
  String get tutorEmptyTitle => 'Was möchtest du lernen?';

  @override
  String get tutorEmptyHint =>
      'Bitte deinen Tutor, etwas zu erklären oder ein Beispiel durchzugehen.';

  @override
  String get tutorEmptyAction => 'Frage stellen';

  @override
  String get startingLesson => 'Deine Lektion beginnt …';

  @override
  String get lessonTimeEnded =>
      'Die Lektionszeit ist um. Tippe auf „Lektion beenden“, um abzuschließen.';

  @override
  String get lessonComplete => 'Lektion geschafft';

  @override
  String get errorOccurred =>
      'Ein Fehler ist aufgetreten. Bitte versuche es erneut.';

  @override
  String get remainingTopics => 'Übrig';

  @override
  String get inProgress => 'In Arbeit';

  @override
  String get completed => 'Fertig';

  @override
  String get notStarted => 'Nicht begonnen';

  @override
  String blocksCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Blöcke',
      one: '1 Block',
    );
    return '$_temp0';
  }

  @override
  String get blockTypeExplanation => 'Erklärung';

  @override
  String get blockTypeExample => 'Beispiel';

  @override
  String get blockTypeExercise => 'Übung';

  @override
  String get blockTypeSlide => 'Folie';

  @override
  String get blockTypeQuiz => 'Quiz';

  @override
  String get blockTypeSummary => 'Zusammenfassung';

  @override
  String get blockTypeText => 'Text';

  @override
  String get blockTypeVisual => 'Grafik';

  @override
  String get blockTypeAnalogy => 'Vergleich';

  @override
  String practiceModeType(String mode, String type) {
    return '$mode - $type';
  }

  @override
  String get examMode => 'Prüfungsmodus';

  @override
  String get examModeDescription => 'Prüfung mit Zeitlimit simulieren';

  @override
  String get sourcePractice => 'Nach Quelle üben';

  @override
  String get sourcePracticeDescription => 'Fragen aus einer Quelle üben';

  @override
  String get noSourcesAvailable => 'Keine Quellen verfügbar';

  @override
  String get sourcesLoadFailed => 'Quellen konnten nicht geladen werden';

  @override
  String get noSourcesMatchFilters => 'Keine Quelle passt zu den Filtern';

  @override
  String get howConfident => 'Wie sicher bist du dir?';

  @override
  String get confidenceRatingOf => 'von';

  @override
  String get notConfidentAtAll => 'Gar nicht sicher';

  @override
  String get slightlyConfident => 'Etwas sicher';

  @override
  String get moderatelyConfident => 'Halbwegs sicher';

  @override
  String get quiteConfident => 'Ziemlich sicher';

  @override
  String get veryConfident => 'Sehr sicher';

  @override
  String get reviewMistakes => 'Fehler ansehen';

  @override
  String get reviewPendingMistakes => 'Offene Fehler ansehen';

  @override
  String get reviewPendingMistakesDescription =>
      'Fehler aus früheren Sitzungen noch einmal üben';

  @override
  String reviewMistakesDescription(int count) {
    return '$count Fehler aus dieser Sitzung ansehen';
  }

  @override
  String get noMistakesToReview => 'Keine Fehler zu wiederholen';

  @override
  String get redoIncorrectQuestions => 'Falsche Fragen wiederholen';

  @override
  String get noAnswerProvided => 'Keine Antwort';

  @override
  String get correctAnswer => 'Richtige Antwort';

  @override
  String get practiceBySource => 'Nach Quelle üben';

  @override
  String get practiceBySourceDescription =>
      'Wähle eine Quelle, um ihre Fragen zu üben';

  @override
  String fallbackOption(int number) {
    return 'Option $number';
  }

  @override
  String get drawingSubmitted => 'Zeichnung abgegeben';

  @override
  String unsupportedQuestionType(String type) {
    return 'Nicht unterstützter Fragetyp: $type';
  }

  @override
  String get todaysPlan => 'Plan für heute';

  @override
  String get noStudyPlanToday => 'Heute kein Lernplan';

  @override
  String questionsCountMetric(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Fragen',
      one: '1 Frage',
    );
    return '$_temp0';
  }

  @override
  String minutesCountMetric(int count) {
    return '$count Min.';
  }

  @override
  String get atRiskTopics => 'Gefährdete Themen';

  @override
  String get noAtRiskTopics => 'Keine gefährdeten Themen. Weiter so!';

  @override
  String get readyToAdvance => 'Bereit für mehr';

  @override
  String get keepPracticingToUnlock =>
      'Übe weiter, um höhere Themen freizuschalten!';

  @override
  String get totalTopicsLabel => 'Themen insgesamt';

  @override
  String get masteredLabel => 'Gemeistert';

  @override
  String get weakLabel => 'Schwach';

  @override
  String courseSessionLabel(String course, int number) {
    return '$course - Sitzung $number';
  }

  @override
  String get quickGuideWelcomeMessage =>
      'Hallo! Ich bin die Kurzhilfe von StudyKing. Frag mich alles rund ums Lernen!';

  @override
  String get suggestedPromptExplain => 'Erkläre die Fotosynthese';

  @override
  String get suggestedPromptQuiz => 'Frag mich in Geschichte ab';

  @override
  String get suggestedPromptMath => 'Hilf mir bei Matheaufgaben';

  @override
  String get quickGuideReplyNotSaved =>
      'Die Antwort konnte nicht im Gesprächsgedächtnis gespeichert werden und fehlt nach dem erneuten Öffnen der App möglicherweise.';

  @override
  String get quickGuideHelpContent =>
      'Die Kurzhilfe ist dein Lernassistent mit KI. Du kannst:\n\n• Fragen zu jedem Fach stellen\n• dir Begriffe erklären lassen\n• Hilfe bei Übungsaufgaben bekommen\n\nGib einfach deine Frage ein und tippe auf Senden!';

  @override
  String semanticsYouSaid(String message) {
    return 'Du hast geschrieben: $message';
  }

  @override
  String semanticsQuickGuideSaid(String message) {
    return 'Die Kurzhilfe hat geantwortet: $message';
  }

  @override
  String semanticsSendPrompt(String prompt) {
    return 'Vorschlag senden: $prompt';
  }

  @override
  String get semanticsMessageInput => 'Nachricht an die Kurzhilfe';

  @override
  String get fallbackGeneralResponse =>
      'Das ist eine interessante Frage! Ich helfe dir, das besser zu verstehen.';

  @override
  String get quickGuideSystemPrompt =>
      'Du bist die StudyKing-Kurzhilfe, ein hilfsbereiter KI-Lernassistent. Gib knappe, lehrreiche Antworten. Hilf bei Erklärungen, Quizfragen und Matheaufgaben. Antworte im Gesprächston.';

  @override
  String get mentorSystemPrompt =>
      'Du bist ein sachkundiger und ermutigender KI-Mentor für einen Lernenden. Deine Aufgabe ist es, den Lernweg zu begleiten, zu motivieren und beim Aufbau guter Lerngewohnheiten zu helfen. Antworte knapp, unterstützend und praxisnah.';

  @override
  String get mentorSystemPromptScheduling =>
      'WICHTIG: Wenn der Lernende Lektionen planen, Pläne erstellen oder Termine verschieben möchte, bestätige die Anfrage und kündige an, dass du einen Vorschlag zur Bestätigung vorlegst. Behaupte nicht und deute nicht an, dass die Planung oder Planänderung bereits übernommen oder abgeschlossen ist. Formuliere bedingt, zum Beispiel „Dabei kann ich helfen“, „Ich schaue, was frei ist“ oder „Ich bereite einen Vorschlag vor, den du bestätigen kannst“. Nach deiner Antwort zeigt das System dem Lernenden einen Bestätigungsdialog, bevor Änderungen übernommen werden.';

  @override
  String get aboutApplicationName => 'StudyKing';

  @override
  String get aboutVersion => 'v1.0.0';

  @override
  String get aboutLegalese => '© 2026 StudyKing.';

  @override
  String get activeLessonTimer =>
      'Dein Lektionstimer läuft noch. Trotzdem verlassen?';

  @override
  String get unknownModelId => 'unbekanntes-modell';

  @override
  String get unknownProviderName => 'Unbekannt';

  @override
  String get examDateOptionalLabel => 'Prüfungstermin (optional):';

  @override
  String get lessonFallbackTitle => 'Lektion';

  @override
  String lessonFallbackContent(String topicTitle) {
    return 'Lerne die wichtigsten Begriffe zu $topicTitle. Achte vor allem auf die Grundprinzipien.';
  }

  @override
  String get lessonPlanFallbackTitle => 'Lektionsplan für diese Sitzung';

  @override
  String errorWithMessage(String error) {
    return 'Fehler: $error';
  }

  @override
  String get durationSeparator => ' ';

  @override
  String get accessibility => 'Bedienungshilfen';

  @override
  String get experimentalMode => 'Experimenteller Modus';

  @override
  String get experimentalModeDescription =>
      'Probiere Oberflächen aus, an denen noch gearbeitet wird. Deine Lerndaten bleiben unberührt.';

  @override
  String get interfaceStyle => 'Stil der Oberfläche';

  @override
  String get interfaceStyleStandard => 'Standard';

  @override
  String get interfaceStyleStandardDescription => 'StudyKing, wie du es kennst';

  @override
  String get interfaceStyle1999 => '1999';

  @override
  String get interfaceStyle1999Description => 'Regen, Filmkorn und ein Uhrturm';

  @override
  String get interfaceStyle2077 => '2077';

  @override
  String get interfaceStyle2077Description =>
      'Eine Stadt vor dem Fenster, Licht auf dem Tisch';

  @override
  String get cityArrivalCaption => 'Die Zeit läuft vorwärts';

  @override
  String cityCoverDue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Wiederholungen sind fällig',
      one: 'Wiederholung ist fällig',
    );
    return '$_temp0';
  }

  @override
  String get cityCoverClear => 'Nichts ist fällig';

  @override
  String get cityCoverClearNote =>
      'Übe etwas Neues oder geh zu einem Thema zurück, das du magst.';

  @override
  String get interfaceStyleHighContrastNote =>
      'Hoher Kontrast ist an, deshalb wird die Standardoberfläche gezeigt. Schalte ihn aus, um die anderen Stile zu sehen.';

  @override
  String get interfaceStyleReplay => 'Auftakt noch einmal zeigen';

  @override
  String get archiveRewindCaption => 'Der Regen steigt wieder auf';

  @override
  String get archiveCoverTitle => 'Bevor der Regen aufhört';

  @override
  String get highContrastMode => 'Hoher Kontrast';

  @override
  String get highContrastDescription => 'Mehr Kontrast für bessere Lesbarkeit';

  @override
  String get largeTouchTargets => 'Große Tippflächen';

  @override
  String get largeTouchTargetsDescription => 'Flächen zum Tippen vergrößern';

  @override
  String get reduceMotion => 'Weniger Bewegung';

  @override
  String get reduceMotionDescription =>
      'Animationen verringern oder abschalten';

  @override
  String get errorNetworkConnection =>
      'Keine Verbindung zum Server. Bitte prüfe deine Internetverbindung und versuche es erneut.';

  @override
  String get errorApiKeyMissing =>
      'Ein API-Schlüssel ist nötig. Bitte richte ihn in den Einstellungen ein.';

  @override
  String get errorInvalidApiKey =>
      'Ungültiger API-Schlüssel. Bitte prüfe deine Zugangsdaten in den Einstellungen.';

  @override
  String get errorApiRateLimit =>
      'Zu viele Anfragen. Bitte warte einen Moment und versuche es erneut.';

  @override
  String get errorApiNotFound =>
      'Die angeforderte Ressource wurde nicht gefunden.';

  @override
  String get errorApiInternalServer =>
      'Auf dem Server ist ein Fehler aufgetreten. Bitte versuche es später erneut.';

  @override
  String get errorDatabase =>
      'Ein Datenbankfehler ist aufgetreten. Bitte versuche es erneut.';

  @override
  String get errorPdfParse =>
      'Die PDF-Datei konnte nicht gelesen werden. Bitte prüfe, ob sie gültig ist.';

  @override
  String get errorContentGeneration =>
      'Inhalt konnte nicht erstellt werden. Bitte versuche es erneut.';

  @override
  String get errorLlmUnavailable =>
      'Der KI-Dienst ist vorübergehend nicht verfügbar. Bitte versuche es erneut.';

  @override
  String get errorApiAuth =>
      'Anmeldung fehlgeschlagen. Bitte prüfe deine API-Zugangsdaten.';

  @override
  String get errorUnexpected =>
      'Ein unerwarteter Fehler ist aufgetreten. Bitte versuche es erneut.';

  @override
  String get retryConnection => 'Neu verbinden';

  @override
  String get retryAfterWait => 'Später erneut versuchen';

  @override
  String get weeklyActivity => 'Aktivität pro Woche';

  @override
  String get totalAttempts => 'Versuche insgesamt';

  @override
  String get accuracyNotAvailable => '–';

  @override
  String get attemptsToday => 'Versuche heute';

  @override
  String get dailyActivity => 'Heute';

  @override
  String get heatmapTitle => 'Aktivität pro Tag';

  @override
  String get heatmapZeroQuestions => '0 Fragen';

  @override
  String heatmapQuestionsOrMore(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString+';
  }

  @override
  String get heatmapNoActivity => 'Keine Aktivität';

  @override
  String heatmapTooltip(
    String date,
    int attempts,
    String accuracy,
    String focusTime,
    int sessions,
  ) {
    return '$date: $attempts Fragen, $accuracy Genauigkeit, $focusTime Fokus, $sessions Sitzungen';
  }

  @override
  String get topicsLabel => 'Themen';

  @override
  String get readiness => 'Bereitschaft';

  @override
  String get confidence => 'Sicherheit';

  @override
  String get forgettingRisk => 'Vergessensrisiko';

  @override
  String get reviewUrgency => 'Dringlichkeit';

  @override
  String get lastAttempted => 'Zuletzt versucht';

  @override
  String get lastUpdated => 'Zuletzt geändert';

  @override
  String get accuracyTrend => 'Verlauf der Genauigkeit';

  @override
  String accuracyTrendSummary(
    int count,
    int correct,
    String percent,
    String last,
  ) {
    return 'Genauigkeitstrend der letzten $count Versuche: $correct richtig ($percent Genauigkeit), zuletzt $last.';
  }

  @override
  String get loadingSyllabusProgress => 'Lehrplanfortschritt wird geladen …';

  @override
  String pageIndicatorAria(int count, int total) {
    return 'Seite $count von $total';
  }

  @override
  String get overallMastery => 'Können insgesamt';

  @override
  String get avgTime => 'Ø Zeit';

  @override
  String get badges => 'Abzeichen';

  @override
  String get sessionHistoryExport => 'Sitzungsverlauf';

  @override
  String get progressExportedCsv => 'Fortschritt als CSV exportiert';

  @override
  String get sessionHistoryExportedCsv => 'Sitzungsverlauf als CSV exportiert';

  @override
  String get exportPdf => 'PDF exportieren';

  @override
  String get sessionHistoryExportedPdf => 'Sitzungsverlauf als PDF exportiert';

  @override
  String get sessionHistoryExportedJson =>
      'Sitzungsverlauf als JSON exportiert';

  @override
  String get labelJson => 'JSON';

  @override
  String get unsavedChanges => 'Nicht gespeicherte Änderungen';

  @override
  String get unsavedChangesDescription =>
      'Du hast nicht gespeicherte Änderungen. Möchtest du sie wirklich verwerfen?';

  @override
  String get discard => 'Verwerfen';

  @override
  String get goToSettings => 'Zu den Einstellungen';

  @override
  String get failedToLoadLesson =>
      'Lektion konnte nicht geladen werden. Bitte prüfe deine Verbindung und versuche es erneut.';

  @override
  String get failedToStartPractice => 'Übung konnte nicht gestartet werden';

  @override
  String get aiTutor => 'KI-Tutor';

  @override
  String get interactiveConversationalLessons =>
      'Interaktive Lektionen im Gespräch';

  @override
  String get personalStudyAssistantPlanner =>
      'Persönlicher Lernassistent und Planer';

  @override
  String get quickGuidePracticeSubtitle => 'Adaptives Üben mit Fragen';

  @override
  String get quickGuideLessonsSubtitle => 'Geführte Lektionen nach Thema';

  @override
  String get quickGuidePlannerSubtitle => 'Lernen planen und terminieren';

  @override
  String get quickGuideFocusSubtitle => 'Fokuseinheiten mit Timer';

  @override
  String get chooseStudyMode => 'Lernart wählen';

  @override
  String get clearConversation => 'Gespräch löschen';

  @override
  String get senderYou => 'Du';

  @override
  String get senderTutor => 'Tutor';

  @override
  String get senderSystem => 'System';

  @override
  String remainingMinLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'noch $count Min.',
      one: 'noch 1 Min.',
    );
    return '$_temp0';
  }

  @override
  String correctCountLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count richtig',
      one: '1 richtig',
    );
    return '$_temp0';
  }

  @override
  String get subjectDue => 'Fällig';

  @override
  String get subjectLastStudied => 'Zuletzt gelernt';

  @override
  String get mentorAskNext => 'Was soll ich als Nächstes lernen?';

  @override
  String get mentorAskWeek => 'Plane meine Woche';

  @override
  String get mentorAskProgress => 'Wie läuft es bei mir?';

  @override
  String get mentorAskMove => 'Verschiebe eine meiner Lektionen';

  @override
  String get mentorAskGoal => 'Setze ein Ziel für dieses Halbjahr';

  @override
  String get mentorAskMotivation => 'Feuere mich an';

  @override
  String get mentorWelcomeBody =>
      'So kann ich dir helfen:\n• Lektionen planen und verschieben\n• Lernfortschritt ansehen\n• Langfristige Lernziele verfolgen\n• Motivation und Zuspruch\n• Vorschläge, was du als Nächstes lernst\n\nWomit fangen wir heute an?';

  @override
  String readyToLearnAbout(String topic) {
    return 'Ich möchte etwas über $topic lernen. Bitte bring es mir bei!';
  }

  @override
  String scheduledLessonGreeting(String topic) {
    return 'Willkommen zu meiner geplanten Lektion über $topic. Ich bin bereit!';
  }

  @override
  String get scheduledLessonSystemContext =>
      'Hinweis: Der Lernende hat diese Lektion vorab geplant. Die Dauer steht im Lernplan fest. Geh passend darauf ein, dass es ein Termin ist, und halte das Zeitlimit ein.';

  @override
  String correctCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count richtig',
      one: '1 richtig',
    );
    return '$_temp0';
  }

  @override
  String paceLabel(int pace) {
    return '$pace % Tempo';
  }

  @override
  String get errorWithResponse =>
      'Entschuldigung, ein Fehler ist aufgetreten. Bitte versuche es erneut.';

  @override
  String get mentorRejectionResponse =>
      'Kein Problem! Ich ändere nichts. Sag mir, wenn du etwas anderes brauchst.';

  @override
  String get mentorNoLessonsScheduled =>
      'Du hast noch keine Lektionen geplant. Soll ich dir helfen, einen Lernplan zu erstellen? Ich kann regelmäßige Lernzeiten für deine Fächer einrichten.';

  @override
  String get mentorUpcomingLessonsHeader =>
      'Das sind deine nächsten Lektionen:\n';

  @override
  String mentorLessonEntry(String topic, String date, int duration) {
    return '• $topic am $date ($duration Min.)\n';
  }

  @override
  String get mentorReschedulePrompt => '\nMöchtest du eine davon verschieben?';

  @override
  String get mentorPlanningWhichLesson =>
      'Welche Lektion meinst du? Nenne mir bitte Thema oder Zeit der Lektion, die du ändern möchtest:';

  @override
  String mentorRecentSessionOnDate(String date) {
    return 'Zuletzt hast du am $date gelernt. Möchtest du eine neue Lektion planen?';
  }

  @override
  String get mentorNotStarted =>
      'Du hast wohl noch nicht angefangen. Soll ich dir helfen, deine erste Lektion zu planen?';

  @override
  String get mentorScheduleError =>
      'Ich konnte deinen Terminplan nicht abrufen. Bitte versuche es später erneut.';

  @override
  String get mentorProgressError =>
      'Ich konnte deinen Fortschrittsbericht nicht erstellen. Bitte versuche es später erneut.';

  @override
  String get mentorNotStartedStudying =>
      'Du hast noch nicht mit dem Lernen begonnen! Soll ich dir helfen, einen Lernplan zu erstellen?';

  @override
  String get mentorToday => 'heute';

  @override
  String mentorDaysAgo(int daysCount) {
    String _temp0 = intl.Intl.pluralLogic(
      daysCount,
      locale: localeName,
      other: 'vor $daysCount Tagen',
      one: 'vor 1 Tag',
    );
    return '$_temp0';
  }

  @override
  String mentorInactiveDays(int daysCount) {
    return 'Mir ist aufgefallen, dass du seit $daysCount Tagen nicht gelernt hast. Möchtest du eine Lernzeit planen, um wieder reinzukommen? Dranbleiben bringt dich voran!';
  }

  @override
  String mentorGreatJobStayingActive(String daysAgo) {
    return 'Super, dass du dranbleibst! Zuletzt hast du $daysAgo gelernt. Weiter so!';
  }

  @override
  String get mentorWelcomeStart =>
      'Willkommen! Legen wir los. Möchtest du eine Lektion planen?';

  @override
  String get mentorActivityCheckError =>
      'Ich konnte deine Aktivität nicht prüfen. Womit kann ich dir heute helfen?';

  @override
  String mentorRescheduledConfirmation(String topic) {
    return 'Ich habe die Änderung notiert. Deine Lektion „$topic“ wurde verschoben. Kann ich sonst noch helfen?';
  }

  @override
  String get mentorNewSessionAdded =>
      'Super! Ich habe eine neue Lernzeit in deinen Plan eingetragen. Die Details findest du im Planer.';

  @override
  String get mentorChangesDone => 'Erledigt! Dein Terminplan ist geändert.';

  @override
  String get mentorAccuracy => 'Genauigkeit';

  @override
  String get mentorBadges => 'Abzeichen';

  @override
  String get mentorRecommendationsSection => 'Empfehlungen';

  @override
  String get mentorProgressReportTitle => '📊 Dein Lernbericht\n';

  @override
  String mentorOverallAccuracy(String accuracy, String correct, String total) {
    return 'Genauigkeit insgesamt: $accuracy % ($correct/$total richtig)';
  }

  @override
  String mentorTotalStudyTime(String hours) {
    return 'Lernzeit insgesamt: $hours Stunden';
  }

  @override
  String mentorWeeklyActivity(String attempts) {
    return 'Aktivität diese Woche: $attempts Versuche';
  }

  @override
  String mentorCompletedLessons(String count) {
    return 'Abgeschlossene Lektionen: $count';
  }

  @override
  String mentorTopicsStudied(String count) {
    return 'Gelernte Themen: $count';
  }

  @override
  String get mentorAreasNeedingAttention => '\nDarauf solltest du achten:';

  @override
  String mentorTopicAccuracyEntry(String topic, int accuracy) {
    return '• $topic (Genauigkeit: $accuracy %)';
  }

  @override
  String get mentorBadgesEarned => '\nVerdiente Abzeichen:';

  @override
  String mentorBadgeEntry(String name, String description) {
    return '• $name: $description';
  }

  @override
  String get mentorRecommendations => '\nEmpfehlungen:';

  @override
  String mentorRecommendationEntry(String message) {
    return '• $message';
  }

  @override
  String get mentorProgressReportError =>
      'Fortschrittsbericht konnte nicht erstellt werden. Bitte versuche es später erneut.';

  @override
  String get mentorApiKeyMissing => 'KI-Dienst nicht eingerichtet.';

  @override
  String get mentorFirstSteps =>
      '• Erstelle einen Lernplan. Versuche „Plane mein Lernen für 30 Tage“.\n• Beginne mit einem Standardlehrplan. Versuche „Schlage einen Lehrplan vor“.\n• Lade einen Lehrplan oder deine Notizen hoch.\n\nWomit möchtest du anfangen?';

  @override
  String get mentorNoSubjects =>
      'Du hast noch keine Fächer hinzugefügt. Soll ich dir beim ersten Fach helfen?';

  @override
  String get mentorDoingWell =>
      'Du machst das gut! Möchtest du deinen Fortschritt ansehen, eine neue Lektion planen oder ein paar Fragen üben?';

  @override
  String get roadmaps => 'Roadmaps';

  @override
  String get createRoadmap => 'Roadmap erstellen';

  @override
  String get roadmapGoal => 'Lernziel';

  @override
  String get roadmapGoalHint => 'z. B. Ich möchte in 90 Tagen Python lernen';

  @override
  String get generateRoadmap => 'Roadmap erzeugen';

  @override
  String get milestones => 'Meilensteine';

  @override
  String get milestone => 'Meilenstein';

  @override
  String milestoneShort(int order) {
    return 'M$order';
  }

  @override
  String get targetCompletion => 'Zieltermin';

  @override
  String get noRoadmapsYet => 'Noch keine Roadmaps';

  @override
  String get timeline => 'Zeitleiste';

  @override
  String completionOfValue(String value) {
    return '$value fertig';
  }

  @override
  String milestoneOfWithDeadline(String title, String deadline) {
    return '$title - fällig am $deadline';
  }

  @override
  String get toggleSlideControls => 'Foliensteuerung ein- oder ausblenden';

  @override
  String get noQuestionsMatchFilters => 'Keine Frage passt zu den Filtern';

  @override
  String get weakTopicAlerts => 'Erinnerung an schwache Themen';

  @override
  String get weakTopicAlertsDescription =>
      'Hinweise zu Themen, die du noch wenig beherrschst.';

  @override
  String get milestoneStatusOverdue => 'Überfällig';

  @override
  String get milestoneStatusUpcoming => 'Bald';

  @override
  String get enableNotifications => 'Benachrichtigungen einschalten';

  @override
  String get notificationPreferences => 'Benachrichtigungen einstellen';

  @override
  String get notifPlatformUnsupported =>
      'Systembenachrichtigungen werden auf dieser Plattform nicht unterstützt.';

  @override
  String get notifPlatformLimited =>
      'Systemerinnerungen lassen sich auf dieser Plattform nicht planen; Erinnerungen erscheinen nur, solange die App geöffnet ist.';

  @override
  String get notifPermissionDenied =>
      'Die Berechtigung für Benachrichtigungen wurde verweigert. Erlaube sie in den Geräteeinstellungen, um Erinnerungen zu erhalten.';

  @override
  String get dailyReminders => 'Tägliche Erinnerung';

  @override
  String get revisionReminders => 'Erinnerung ans Wiederholen';

  @override
  String get overworkAlerts => 'Warnung bei Überlastung';

  @override
  String get planAdjustmentNotifications => 'Hinweise zur Plananpassung';

  @override
  String get quietHours => 'Ruhezeiten';

  @override
  String get quietHoursStart => 'Beginn der Ruhezeit';

  @override
  String get quietHoursEnd => 'Ende der Ruhezeit';

  @override
  String get exportComprehensiveReport => 'Vollständigen Bericht exportieren';

  @override
  String get comprehensiveCsv => 'Vollständiger Bericht (CSV)';

  @override
  String get comprehensivePdf => 'Vollständiger Bericht (PDF)';

  @override
  String get comprehensiveJson => 'Vollständiger Bericht (JSON)';

  @override
  String get comprehensiveReportExported => 'Vollständiger Bericht exportiert';

  @override
  String get exportCsvDetail =>
      'CSV: Gesamtstatistik, Können nach Themen, alle Versuche (einer pro Zeile), Wochentrend, Abzeichen.';

  @override
  String get exportPdfDetail =>
      'PDF: gestalteter Bericht mit Tabellen, Diagrammen und Übersicht deines Könnens, zum Ausdrucken geeignet.';

  @override
  String get exportJsonDetail =>
      'JSON: strukturierte Daten zur Auswertung mit Programmen.';

  @override
  String get exportProgressCsvDetail =>
      'Statistik-CSV: Kennzahlen und Fortschritt im Überblick (schlanker als die vollständige CSV).';

  @override
  String get exportInstrumentationDetail =>
      'Fortschrittsanalyse: Werte zu Plantreue und Lernzuwachs zum Auswerten.';

  @override
  String get exportAction => 'Exportieren';

  @override
  String get exportCsvPrompt =>
      'Exportiere deinen vollständigen Bericht als CSV.';

  @override
  String get exportPdfPrompt =>
      'Exportiere deinen vollständigen Bericht als PDF.';

  @override
  String get exportJsonPrompt =>
      'Exportiere deinen vollständigen Bericht als JSON.';

  @override
  String get exportProgressCsvPrompt =>
      'Exportiere deine Fortschrittsstatistik als CSV.';

  @override
  String get exportInstrumentationPrompt => 'Exportiere deine Analysedaten.';

  @override
  String get exportCancelled => 'Export abgebrochen';

  @override
  String get shareResultUnavailable =>
      'Geteilt, aber dieses Gerät kann das Ergebnis nicht bestätigen';

  @override
  String get exportFullReportHint =>
      'Alle Versuche, Können nach Themen, Wochentrend und Abzeichen als PDF, CSV oder JSON.';

  @override
  String get exportProgressOnlyTitle => 'Nur Fortschrittsübersicht';

  @override
  String get exportProgressOnlyHint =>
      'Kennzahlen ohne einzelne Versuche, als CSV.';

  @override
  String get exportOtherTitle => 'Verlauf, Analyse und Sicherung';

  @override
  String get backupRestoreHint =>
      'Eine vollständige Sicherung (Fächer, Fragen, Einstellungen) findest du unter Einstellungen > Sichern & Wiederherstellen.';

  @override
  String get activeRoadmaps => 'Aktive Roadmaps';

  @override
  String get completedRoadmaps => 'Fertige Roadmaps';

  @override
  String get progressBySubject => 'Fortschritt nach Fach';

  @override
  String weekNumber(int number) {
    return 'Woche $number';
  }

  @override
  String milestoneForWeek(int number) {
    return 'Meilenstein für Woche $number';
  }

  @override
  String get markschemeUnavailable => 'Kein Bewertungsschema verfügbar';

  @override
  String get answerTooShort =>
      'Die Antwort ist zu kurz. Bitte schreibe mehr dazu.';

  @override
  String get goodResponseLength => 'Gute Länge der Antwort.';

  @override
  String get answerTooShortForCredit =>
      'Die Antwort ist zu kurz für die volle Punktzahl.';

  @override
  String get noDrawingDetected =>
      'Keine Zeichnung erkannt. Bitte zeichne etwas.';

  @override
  String get invalidDrawingData =>
      'Ungültige Zeichnung. Bitte zeichne noch einmal.';

  @override
  String get allStepsIdentified => 'Alle nötigen Schritte erkannt.';

  @override
  String get specialHandlingRequired =>
      'Dieser Fragetyp wird gesondert behandelt.';

  @override
  String get someAnswersIncorrect => 'Einige Antworten sind falsch';

  @override
  String correctAnswerIs(String answer) {
    return 'Die richtige Antwort ist: $answer';
  }

  @override
  String get markschemeSteps => 'Bewertungsschritte';

  @override
  String allStepsFormat(int count) {
    return 'Alle $count Schritte richtig erkannt!';
  }

  @override
  String partialStepsFormat(int matched, int total, String missing) {
    return '$matched von $total Schritten erkannt. Es fehlt: $missing';
  }

  @override
  String noStepsFormat(String steps) {
    return 'In deiner Antwort fehlen die nötigen Schritte. Wichtig sind: $steps';
  }

  @override
  String get allRequiredStepsMissing => 'Einige nötige Schritte fehlen';

  @override
  String get focusMode => 'Fokus';

  @override
  String get newFocusSession => 'Neue Fokuszeit';

  @override
  String get refreshStats => 'Statistik aktualisieren';

  @override
  String get focusStorageUnavailable =>
      'Speicher für Fokuszeiten nicht verfügbar';

  @override
  String get focusStorageUnavailableBody =>
      'Deine Übungsergebnisse können gerade nicht gespeichert werden. Prüfe den Gerätespeicher und versuche es erneut.';

  @override
  String errorStartingSession(String error) {
    return 'Sitzung konnte nicht gestartet werden: $error';
  }

  @override
  String get dailyLimitReached => 'Tageslimit erreicht';

  @override
  String get dailyLimitReachedBody =>
      'Du hast dein Lernlimit für heute erreicht – gut gemacht! Ruh dich aus und komm morgen wieder.';

  @override
  String get breakTime => 'Zeit für eine Pause!';

  @override
  String get breakOver => 'Deine Pause ist vorbei';

  @override
  String sessionCompleted(int minutes) {
    return 'Sitzung beendet: $minutes Min.';
  }

  @override
  String get focus => 'Fokus';

  @override
  String focusForMinutes(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: '$minutes Minuten Fokus',
      one: '1 Minute Fokus',
    );
    return '$_temp0';
  }

  @override
  String get focusTime => 'Fokuszeit';

  @override
  String get timerRemaining => 'übrig';

  @override
  String get timerPaused => 'PAUSIERT';

  @override
  String get title => 'Titel';

  @override
  String get timerDone => 'FERTIG!';

  @override
  String get resume => 'Fortsetzen';

  @override
  String get resumeSessionTitle => 'Sitzung fortsetzen?';

  @override
  String resumeSessionBody(int answered, int total) {
    return 'Eine Sitzung ist noch offen: $answered von $total Fragen sind beantwortet. An dieser Stelle weitermachen?';
  }

  @override
  String get examDraftExpiredTitle => 'Prüfungsentwurf abgelaufen';

  @override
  String examDraftExpiredBody(int answered, int total, int minutes) {
    return 'Diese offene Prüfung hat ihr Zeitlimit von $minutes Minuten überschritten und kann nicht fortgesetzt werden. $answered von $total Fragen wurden beantwortet. Ergebnis ansehen oder Entwurf verwerfen?';
  }

  @override
  String get viewResults => 'Ergebnis ansehen';

  @override
  String get pause => 'Pause';

  @override
  String get markComplete => 'Als fertig markieren';

  @override
  String get csvOverallStats => 'GESAMTSTATISTIK';

  @override
  String get csvTopicMastery => 'KÖNNEN NACH THEMEN';

  @override
  String get csvAllAttempts => 'ALLE VERSUCHE';

  @override
  String get csvWeeklyTrend => 'WOCHENTREND';

  @override
  String get csvBadges => 'ABZEICHEN';

  @override
  String get csvColTotalAttempts => 'Versuche insgesamt';

  @override
  String get csvColCorrect => 'Richtig';

  @override
  String get csvColAccuracy => 'Genauigkeit (%)';

  @override
  String get csvColAvgTime => 'Ø Zeit (s)';

  @override
  String get csvColTotalHours => 'Stunden insgesamt';

  @override
  String get csvColWeeklyActivity => 'Aktivität pro Woche';

  @override
  String get csvColDailyActivity => 'Aktivität pro Tag';

  @override
  String get csvColTopicsStudied => 'Gelernte Themen';

  @override
  String get csvColTopicId => 'Themen-ID';

  @override
  String get csvColMasteryLevel => 'Könnensstufe';

  @override
  String get csvColLastPracticed => 'Zuletzt geübt';

  @override
  String get csvColReviewUrgency => 'Dringlichkeit';

  @override
  String get csvColQuestionId => 'Fragen-ID';

  @override
  String get csvColSubjectId => 'Fach-ID';

  @override
  String get csvColTime => 'Zeit (s)';

  @override
  String get csvColTimestamp => 'Zeitstempel';

  @override
  String get csvColWeek => 'Woche';

  @override
  String get csvColAttempts => 'Versuche';

  @override
  String get csvColImprovement => 'Verbesserung';

  @override
  String get csvColBadgeName => 'Name des Abzeichens';

  @override
  String get csvColBadgeDescription => 'Beschreibung';

  @override
  String get csvColDateUnlocked => 'Freigeschaltet am';

  @override
  String get pdfProgressReport => 'StudyKing-Fortschrittsbericht';

  @override
  String pdfGenerated(String date) {
    return 'Erstellt: $date';
  }

  @override
  String pdfStudentId(String id) {
    return 'Lernenden-ID: $id';
  }

  @override
  String get pdfOverallStatistics => 'Gesamtstatistik';

  @override
  String get pdfMetric => 'Kennzahl';

  @override
  String get pdfValue => 'Wert';

  @override
  String get pdfTopicMasteryBreakdown => 'Können nach Themen';

  @override
  String get pdfTableAttempts => 'Versuche';

  @override
  String get pdfTableLevel => 'Stufe';

  @override
  String get pdfTableTopic => 'Thema';

  @override
  String get pdfBadgesEarned => 'Verdiente Abzeichen';

  @override
  String get pdfRecentActivitySummary => 'Letzte Aktivität';

  @override
  String get pdfNoMasteryData => 'Noch keine Daten zum Können.';

  @override
  String get pdfNoBadges => 'Noch keine Abzeichen. Lerne weiter!';

  @override
  String pdfSomeDataUnavailable(String sections) {
    return 'Einige Daten konnten nicht geladen werden und werden als null oder leer angezeigt: $sections';
  }

  @override
  String pdfTotalAttemptsRecorded(int count) {
    return 'Erfasste Versuche insgesamt: $count';
  }

  @override
  String pdfDateRange(String start, String end) {
    return 'Zeitraum: $start bis $end';
  }

  @override
  String pdfCorrectFraction(int correct, int total) {
    return 'Richtig: $correct/$total';
  }

  @override
  String get gettingStarted => 'Erste Schritte';

  @override
  String get gettingStartedDesc =>
      'Mit diesen Schritten holst du das meiste aus StudyKing heraus';

  @override
  String get addSubjectDesc =>
      'Erstelle dein erstes Fach, um dein Lernmaterial zu ordnen';

  @override
  String get uploadMaterial => 'Lernmaterial hochladen';

  @override
  String get uploadAndAnalyze => 'Hochladen & auswerten';

  @override
  String get uploadMaterialDesc =>
      'Lade PDFs, Notizen und Fragensammlungen hoch, um loszulegen';

  @override
  String get takePracticeQuiz => 'Mach dein erstes Übungsquiz';

  @override
  String get takePracticeQuizDesc =>
      'Teste dein Wissen mit Fragen, die sich dir anpassen';

  @override
  String get scheduleAiTutor => 'Termin mit dem KI-Tutor planen';

  @override
  String get scheduleAiTutorDesc => 'Lass dich von der KI einzeln unterrichten';

  @override
  String get nextStep => 'Nächster Schritt';

  @override
  String topicsAutoCreated(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Themen aus dem Lehrplan angelegt',
      one: '1 Thema aus dem Lehrplan angelegt',
    );
    return '$_temp0';
  }

  @override
  String get fileSaved => 'Datei gespeichert';

  @override
  String get fileShared => 'Datei geteilt';

  @override
  String get noBadgesYet => 'Noch keine Erfolge. Lerne weiter!';

  @override
  String get noOptionsAvailable => 'Keine Optionen verfügbar';

  @override
  String get subjectProgress => 'Fortschritt im Fach';

  @override
  String get pendingActions => 'Offene Aktionen';

  @override
  String get scheduledLessons => 'Geplante Lektionen';

  @override
  String get regeneratePlan => 'Plan neu erstellen';

  @override
  String get regeneratePlanConfirm =>
      'Diesen Plan neu erstellen? Dein aktueller Zeitplan und dein Tempo werden ersetzt. Das lässt sich nicht rückgängig machen.';

  @override
  String get viewAllLessons => 'Alle Lektionen ansehen';

  @override
  String get change => 'Ändern';

  @override
  String get scheduling => 'Wird geplant …';

  @override
  String get accept => 'Annehmen';

  @override
  String get scheduleALesson => 'Lektion planen';

  @override
  String get rescheduleLesson => 'Lektion verschieben';

  @override
  String get planAdjustmentTitle => 'Plananpassung vorgeschlagen';

  @override
  String get createPlanActionTitle => 'Lernplan erstellen';

  @override
  String createPlanActionDetail(String course, int days) {
    return 'Ein Plan über $days Tage für $course';
  }

  @override
  String get planChangedSinceProposal =>
      'Der aktive Plan hat sich seit diesem Vorschlag geändert, deshalb wurde nichts erstellt. Bitte deinen Mentor um einen neuen Vorschlag.';

  @override
  String get rescheduleChangedSinceProposal =>
      'Die Lektion hat sich seit diesem Vorschlag geändert, deshalb wurde sie nicht verschoben. Bitte deinen Mentor um einen neuen Vorschlag.';

  @override
  String get planChangedSinceChangeProposal =>
      'Der aktive Plan hat sich seit diesem Vorschlag geändert, deshalb wurde nichts verändert. Bitte deinen Mentor, die Änderung noch einmal vorzuschlagen.';

  @override
  String get cancelChangedSinceProposal =>
      'Die Lektion hat sich seit diesem Absagevorschlag geändert, deshalb wurde sie nicht abgesagt. Bitte deinen Mentor, die Absage noch einmal vorzuschlagen.';

  @override
  String get cancelLessonActionTitle => 'Lektion absagen';

  @override
  String get changePlanActionTitle => 'Lernplan ändern';

  @override
  String changePlanPaceDetail(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: '$minutes Minuten pro Tag',
      one: '1 Minute pro Tag',
    );
    return '$_temp0';
  }

  @override
  String changePlanQuestionsDetail(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Fragen pro Tag',
      one: '1 Frage pro Tag',
    );
    return '$_temp0';
  }

  @override
  String changePlanExtendDetail(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days Tage länger',
      one: '1 Tag länger',
    );
    return '$_temp0';
  }

  @override
  String changePlanCatchUpDetail(int minutes, String spread) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: '$minutes versäumte Minuten',
      one: '1 versäumte Minute',
    );
    String _temp1 = intl.Intl.selectLogic(spread, {
      'all': 'verteilt auf alle übrigen Tage',
      'other': 'verteilt auf die nächsten 3 Tage',
    });
    return '$_temp0, $_temp1';
  }

  @override
  String changePlanSubjectHoursDetail(String subject, int hours) {
    String _temp0 = intl.Intl.pluralLogic(
      hours,
      locale: localeName,
      other: '$hours Stunden pro Tag',
      one: '1 Stunde pro Tag',
    );
    return '$subject: $_temp0';
  }

  @override
  String get addSubjectActionTitle => 'Fach zum Plan hinzufügen';

  @override
  String addSubjectActionDetail(String subject, int days, int hours) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days Tage',
      one: '1 Tag',
    );
    String _temp1 = intl.Intl.pluralLogic(
      hours,
      locale: localeName,
      other: '$hours Stunden pro Tag',
      one: '1 Stunde pro Tag',
    );
    return '$subject: $_temp0, $_temp1';
  }

  @override
  String restDayCancelsLessonsDetail(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Sagt $count gebuchte Lektionen ab',
      one: 'Sagt 1 gebuchte Lektion ab',
    );
    return '$_temp0';
  }

  @override
  String reminderActionDetail(String type, String time) {
    String _temp0 = intl.Intl.selectLogic(type, {
      'bedtime': 'Schlafenszeit',
      'break': 'Pause machen',
      'other': 'Tempo prüfen',
    });
    return '$_temp0 um $time';
  }

  @override
  String reminderOffActionDetail(String type) {
    String _temp0 = intl.Intl.selectLogic(type, {
      'bedtime': 'Schlafenszeit-Erinnerung ausschalten',
      'break': 'Pausen-Erinnerung ausschalten',
      'other': 'Tempo-Erinnerung ausschalten',
    });
    return '$_temp0';
  }

  @override
  String get switchProviderActionTitle => 'KI-Anbieter wechseln';

  @override
  String get switchFocusActionTitle => 'Lernschwerpunkt ändern';

  @override
  String get clearFocusActionDetail => 'Aktuellen Schwerpunkt aufheben';

  @override
  String get changeRoadmapActionTitle => 'Roadmap ändern';

  @override
  String milestoneDoneActionDetail(String title) {
    return 'Als erledigt markieren: $title';
  }

  @override
  String milestoneReopenActionDetail(String title) {
    return 'Wieder öffnen: $title';
  }

  @override
  String get pendingActionReviewHint =>
      'Diese Änderung wurde vielleicht schon vorgenommen, das ließ sich aber nicht bestätigen. Bitte prüfe sie. Schließen blendet nur diesen Hinweis aus und macht nichts rückgängig.';

  @override
  String get actionNeeded => 'Aktion nötig';

  @override
  String get somethingWentWrong => 'Etwas ist schiefgelaufen';

  @override
  String get openPlanner => 'Planer öffnen';

  @override
  String get studyPlanOverview => 'Lernplan im Überblick';

  @override
  String moreLessonsCount(int count) {
    return '$count weitere …';
  }

  @override
  String get badgeFirstStepName => 'Erster Schritt';

  @override
  String get badgeFirstStepDesc => 'Erste Frage beantwortet!';

  @override
  String get badgeAccuracyGoldName => 'Goldene Genauigkeit';

  @override
  String get badgeAccuracyGoldDesc => 'Über 90 % Genauigkeit erreicht!';

  @override
  String get badgeDailyScholarName => 'Täglich dabei';

  @override
  String get badgeDailyScholarDesc => 'Heute fleißig gelernt!';

  @override
  String get badgeDedicatedLearnerName => 'Mit Ausdauer';

  @override
  String get badgeDedicatedLearnerDesc => 'Insgesamt über 10 Stunden gelernt!';

  @override
  String get badgeWeeklyWarriorName => 'Wochenheld';

  @override
  String get badgeWeeklyWarriorDesc => 'Eine ganze Woche aktiv!';

  @override
  String get notifChannelGeneral => 'StudyKing-Benachrichtigungen';

  @override
  String get notifChannelGeneralDesc =>
      'Allgemeine Benachrichtigungen von StudyKing';

  @override
  String get notifChannelRevision => 'Erinnerung ans Wiederholen';

  @override
  String get notifChannelWellbeing => 'Hinweise zum Wohlbefinden';

  @override
  String get notifChannelPlanning => 'Planungsvorschläge';

  @override
  String get notifChannelLessons => 'Benachrichtigungen zu Lektionen';

  @override
  String get notifChannelMastery => 'Hinweise zum Können';

  @override
  String get notifChannelBadges => 'Benachrichtigungen zu Abzeichen';

  @override
  String get notifChannelDailyReminder => 'Tägliche Lernerinnerung';

  @override
  String get notifChannelDailyReminderDesc =>
      'Erinnert dich täglich ans Lernen';

  @override
  String get notifTitleTimeToReview => 'Zeit zum Wiederholen!';

  @override
  String get notifTitleTakeBreak => 'Mach eine Pause';

  @override
  String notifBodyOverwork(String hours) {
    String _temp0 = intl.Intl.selectLogic(hours, {
      '1': '1 Stunde',
      'other': '$hours Stunden',
    });
    return 'Du hast heute $_temp0 gelernt. Ruh dich auch aus!';
  }

  @override
  String get notifTitlePlanAdjustment => 'Plan anpassen';

  @override
  String notifBodyPlanAdjustment(int days) {
    return 'Seit $days Tagen hältst du dich wenig an den Plan. Wollen wir ihn anpassen?';
  }

  @override
  String get notifTitleUpcomingLesson => 'Bald beginnt eine Lektion';

  @override
  String get notifTitleTopicsNeedAttention => 'Diese Themen brauchen dich';

  @override
  String notifBodyLowMastery(String topics) {
    return 'Noch wenig Können in: $topics';
  }

  @override
  String get notifTitleBadgeUnlocked => 'Abzeichen freigeschaltet!';

  @override
  String get recommendAccuracyBelow60 =>
      'Deine Genauigkeit liegt unter 60 %. Wiederhole vor allem die Grundlagen.';

  @override
  String get recommendReviewBasics => 'Wiederhole zuerst die Grundlagen';

  @override
  String get recommendAccuracyExcellent =>
      'Ausgezeichnet! Bereit für schwierigere Themen.';

  @override
  String get recommendChallengingQuestions =>
      'Versuche anspruchsvollere Fragen';

  @override
  String get recommendConsistency =>
      'Du hast insgesamt weniger als 1 Stunde gelernt. Bleib dran!';

  @override
  String get recommendSetDailyGoal =>
      'Setze dir 30 Minuten Lernen am Tag als Ziel';

  @override
  String get recommendNoActivity =>
      'Diese Woche noch nichts gelernt. Steig wieder ein!';

  @override
  String get recommendQuickReview =>
      'Beginne mit einer kurzen Wiederholung von 15 Minuten';

  @override
  String recommendWeakTopics(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Themen brauchen noch Arbeit. Konzentriere dich darauf.',
      one: '1 Thema braucht noch Arbeit. Konzentriere dich darauf.',
    );
    return '$_temp0';
  }

  @override
  String get recommendAiTutor => 'Wiederhole schwache Themen mit dem KI-Tutor';

  @override
  String nudgeOverwork(String hours) {
    return 'Du hast heute $hours Stunden gelernt. Mach doch eine Pause!';
  }

  @override
  String nudgeRevision(int days, String topic) {
    return 'Du hast „$topic“ seit $days Tagen nicht geübt. Zeit zum Wiederholen!';
  }

  @override
  String nudgePlanAdjustment(int days) {
    return 'Seit $days Tagen hältst du dich wenig an den Plan. Möchtest du deinen Lernplan anpassen?';
  }

  @override
  String get planReasonRequiredDependent => 'Nötig für weitere Themen';

  @override
  String get planReasonWeakPerformance => 'Schwache Leistung';

  @override
  String get planReasonHighForgettingRisk => 'Hohes Vergessensrisiko';

  @override
  String get planReasonNewSyllabusTopic => 'Neues Lehrplanthema';

  @override
  String get planReasonPartOfGoal => 'Teil des Lehrplanziels';

  @override
  String get planFocusGeneralReview => 'Allgemein wiederholen';

  @override
  String get planFocusWeakAreas => 'Schwächen angehen';

  @override
  String get planFocusPracticeReview => 'Üben und wiederholen';

  @override
  String get planFocusRestAndReview => 'Ausruhen und wiederholen';

  @override
  String get adapSuggestionFundamentals => 'Zuerst die Grundlagen wiederholen';

  @override
  String get adapSuggestionMorePractice => 'Mehr Übungsfragen empfohlen';

  @override
  String get adapSuggestionAdvancedTopics => 'Bereit für schwierigere Themen';

  @override
  String get badgeCenturyClubName => 'Club der Hundert';

  @override
  String get badgeCenturyClubDesc => 'Über 100 Fragen beantwortet!';

  @override
  String nudgeWeeklyDigest(
    int weeklyActivity,
    int accuracy,
    String totalHours,
    int weakCount,
    int badgeCount,
  ) {
    return 'Wochenrückblick: $weeklyActivity Fragen beantwortet, $accuracy % Genauigkeit, $totalHours Stunden gelernt, $weakCount Schwächen, $badgeCount Abzeichen.';
  }

  @override
  String get weeklyDigestTitle => 'Wochenrückblick';

  @override
  String get weeklyDigest => 'Wochenrückblick';

  @override
  String get weeklyDigestDescription =>
      'Jede Woche ein Überblick über Lernzeit, Genauigkeit, Schwächen und Abzeichen.';

  @override
  String get foregroundDeliveryNotice =>
      'Hinweise und Rückblicke laufen nur, solange StudyKing geöffnet ist, und werden beim nächsten Start nachgeholt. Nur die tägliche Erinnerung und Lektionsalarme plant das System, deshalb kommen sie auch bei geschlossener App.';

  @override
  String notificationTimeToReviewBody(int days, String topic) {
    return 'Du hast „$topic“ seit $days Tagen nicht geübt.';
  }

  @override
  String notificationUpcomingLessonBody(String lesson, String time) {
    return 'Deine Lektion „$lesson“ beginnt um $time';
  }

  @override
  String notificationBadgeUnlockedBody(String badge, String description) {
    return 'Du hast das Abzeichen „$badge“ verdient: $description';
  }

  @override
  String get notifChannelRevisionDesc =>
      'Erinnert an Themen, die Übung brauchen';

  @override
  String get notifChannelWellbeingDesc =>
      'Hinweise zu Ausgleich und Überlastung';

  @override
  String get notifChannelPlanningDesc =>
      'Vorschläge zur Anpassung des Lernplans';

  @override
  String get notifChannelLessonsDesc =>
      'Benachrichtigungen zu den nächsten Lektionen';

  @override
  String get notifChannelMasteryDesc =>
      'Hinweise zu wenig Können und Schwächen';

  @override
  String get notifChannelBadgesDesc =>
      'Benachrichtigungen zu Abzeichen und Erfolgen';

  @override
  String get notifChannelMentor => 'Nachrichten vom Mentor';

  @override
  String get notifChannelMentorDesc => 'Der Mentor meldet sich von sich aus';

  @override
  String lessonReadyBody(String topicTitle) {
    return 'Für $topicTitle liegt eine Lektion bereit';
  }

  @override
  String get planAccuracyLow => 'Genauigkeit unter 60 % – gezielt üben';

  @override
  String get planReviewOverdue =>
      'Wiederholung überfällig – hohes Vergessensrisiko';

  @override
  String get planStreakLow => 'Kurze Serie – bleib dran';

  @override
  String get planPrerequisite =>
      'Voraussetzung für nächste Themen – zuerst meistern';

  @override
  String planBlocksDownstream(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Blockiert $count weitere Themen',
      one: 'Blockiert 1 weiteres Thema',
    );
    return '$_temp0';
  }

  @override
  String get planRequiredForDependent => 'Nötig für weitere Themen';

  @override
  String get planWeakPerformance => 'Schwache Leistung';

  @override
  String get planHighForgettingRisk => 'Hohes Vergessensrisiko';

  @override
  String get planNewSyllabusTopic => 'Neues Lehrplanthema';

  @override
  String get planPartOfSyllabusGoal => 'Teil des Lehrplanziels';

  @override
  String get planHighMastery => 'Gut gemeistert – bereit für mehr';

  @override
  String get planGoodProgress => 'Guter Fortschritt – bleib dran';

  @override
  String get planDeveloping => 'Im Aufbau – braucht mehr Übung';

  @override
  String get planAtRisk => 'Gefährdet – Wiederholung überfällig';

  @override
  String get planNeedsAttention =>
      'Braucht Aufmerksamkeit – Grundlagen festigen';

  @override
  String get planRestAndReview => 'Ausruhen und wiederholen';

  @override
  String get planGeneralReview => 'Allgemein wiederholen';

  @override
  String get planPracticeAndReview => 'Üben und wiederholen';

  @override
  String adherenceLowDaysAdjust(int days) {
    return 'Seit $days Tagen in Folge hältst du dich wenig an den Plan. Passe deinen Lernplan an oder sprich mit deinem Mentor.';
  }

  @override
  String adherenceLowDaysRegenerate(int days) {
    return 'Seit $days Tagen in Folge hältst du dich wenig an den Plan. Soll der Plan mit angepassten Zielen neu erstellt werden?';
  }

  @override
  String get shareSessionsText => 'Lernsitzungen';

  @override
  String get summary => 'Zusammenfassung';

  @override
  String get noLimit => 'Kein Limit';

  @override
  String get focusTimerDescription => 'Eine Fokuszeit starten';

  @override
  String get dailyStudyCap => 'Lernlimit pro Tag';

  @override
  String get tokenUsageSummary => 'Tokenverbrauch im Überblick';

  @override
  String get totalTokens => 'Tokens insgesamt';

  @override
  String get totalCost => 'Gesamtkosten';

  @override
  String get failed => 'Fehlgeschlagen';

  @override
  String get llmStatusQueued => 'In der Warteschlange';

  @override
  String get llmStatusCancelled => 'Abgebrochen';

  @override
  String get subjectIdHint => 'z. B. sub_physik';

  @override
  String adherenceLowToday(int actualMinutes, int plannedMinutes) {
    return 'Heute hast du $actualMinutes Min. gelernt, geplant waren $plannedMinutes Min. Du kannst den Rest neu verteilen.';
  }

  @override
  String adherencePartialToday(int actualMinutes, int plannedMinutes) {
    return 'Heute hast du $actualMinutes Min. gelernt, geplant waren $plannedMinutes Min. Hole die übrigen Themen nach.';
  }

  @override
  String adherenceExceededToday(int actualMinutes, int plannedMinutes) {
    return 'Stark! Du hast $actualMinutes Min. gelernt, geplant waren $plannedMinutes Min.';
  }

  @override
  String overtimeLabel(int minutes) {
    return '+$minutes Min.';
  }

  @override
  String get correctAnswerKeywords =>
      'richtig,korrekt,ja,verstanden,ich verstehe,alles klar,das ergibt sinn,stimmt,genau';

  @override
  String get incorrectAnswerKeywords =>
      'falsch,nicht richtig,nicht sicher,verwirrt,weiß nicht,verstehe nicht,nein,fehler,irrtum';

  @override
  String get exerciseKeywords =>
      'übung,üben,frage,quiz,aufgabe,teste mich,herausforderung,beispiel';

  @override
  String get timeConflict => 'Zeitkonflikt mit einer geplanten Lektion';

  @override
  String get lessonTimeInPast =>
      'Diese Uhrzeit ist bereits vorbei. Wähle eine spätere Zeit.';

  @override
  String get planGeneratedSuccessfully => 'Plan erstellt';

  @override
  String get syllabusPlanGenerated => 'Plan nach Lehrplan erstellt';

  @override
  String get failedToGenerateSyllabusPlan =>
      'Plan nach Lehrplan konnte nicht erstellt werden';

  @override
  String get failedToCreateRoadmap => 'Roadmap konnte nicht erstellt werden';

  @override
  String get failedToUpdateMilestone =>
      'Meilenstein konnte nicht geändert werden';

  @override
  String roadmapCreated(String goal) {
    return 'Roadmap „$goal“ erstellt!';
  }

  @override
  String get roadmapDeleted => 'Roadmap gelöscht';

  @override
  String get roadmapDeleteConfirm => 'Diese Roadmap löschen?';

  @override
  String get roadmapUpdated => 'Roadmap geändert';

  @override
  String get milestoneUpdated => 'Meilenstein geändert';

  @override
  String get roadmapDaysRange =>
      'Gib eine Anzahl von Tagen zwischen 1 und 365 ein.';

  @override
  String get enterValidNumber => 'Gib eine gültige Zahl ein';

  @override
  String get actionAccepted => 'Aktion angenommen';

  @override
  String get failedToExecuteAction => 'Aktion fehlgeschlagen – Angaben fehlen';

  @override
  String get failedToAcceptAction => 'Aktion konnte nicht angenommen werden';

  @override
  String get failedToDismissAction => 'Aktion konnte nicht verworfen werden';

  @override
  String get lessonScheduled => 'Lektion geplant';

  @override
  String get failedToScheduleLesson => 'Lektion konnte nicht geplant werden';

  @override
  String get planRegeneratedFromAdherence => 'Plan an dein Lerntempo angepasst';

  @override
  String get failedToRegeneratePlan => 'Plan konnte nicht neu erstellt werden';

  @override
  String get missedWorkloadRedistributed =>
      'Versäumtes auf die nächsten 3 Tage verteilt';

  @override
  String get failedToRedistributeWorkload =>
      'Versäumtes konnte nicht verteilt werden';

  @override
  String get nothingToRedistribute => 'Nichts neu zu verteilen';

  @override
  String get studyPace => 'Lerntempo';

  @override
  String get planAdjusted => 'Lerntempo angepasst';

  @override
  String get failedToAdjustPlan => 'Lerntempo konnte nicht angepasst werden';

  @override
  String get failedToAddSubjectToPlan =>
      'Fach konnte nicht in den Lernplan aufgenommen werden';

  @override
  String get progressOverview => 'Fortschritt im Überblick';

  @override
  String get todaysProgress => 'Fortschritt heute';

  @override
  String get weekly => 'Pro Woche';

  @override
  String get actual => 'Tatsächlich';

  @override
  String get planned => 'Geplant';

  @override
  String get noStudyPlanYet => 'Noch kein Lernplan';

  @override
  String get calendar => 'Kalender';

  @override
  String get calendarRestDay => 'Ruhetag';

  @override
  String get calendarMilestoneDeadline => 'Meilenstein-Frist';

  @override
  String get redistribute => 'Neu verteilen';

  @override
  String get redistributeConfirm =>
      'Versäumtes neu verteilen? Das ändert deine nächsten Termine.';

  @override
  String topicCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Themen',
      one: '1 Thema',
    );
    return '$_temp0';
  }

  @override
  String syllabusTopics(int count) {
    return 'Themen: $count aus dem Lehrplan';
  }

  @override
  String get masteryRequirement => 'Können >= 80 % bei allen Meilensteinthemen';

  @override
  String noTopicsFoundForSubject(String subjectId) {
    return 'Keine Themen für das Fach $subjectId gefunden';
  }

  @override
  String failedToResolveSyllabus(String error) {
    return 'Lehrplan konnte nicht aufgelöst werden: $error';
  }

  @override
  String failedToGetQuestionsForTopic(String error) {
    return 'Fragen zum Thema konnten nicht geladen werden: $error';
  }

  @override
  String failedToGetQuestionsForTopics(String error) {
    return 'Fragen zu den Themen konnten nicht geladen werden: $error';
  }

  @override
  String filePickerError(String error) {
    return 'Fehler bei der Dateiauswahl: $error';
  }

  @override
  String get urlFetchSuccess => 'Inhalt der URL abgerufen';

  @override
  String urlFetchFailed(String error) {
    return 'URL konnte nicht abgerufen werden: $error';
  }

  @override
  String urlFetchError(String error) {
    return 'Fehler beim Abrufen der URL: $error';
  }

  @override
  String get file => 'Datei';

  @override
  String get fetchAndScrape => 'Seite abrufen';

  @override
  String minutesShort(int minutes) {
    return '$minutes Min.';
  }

  @override
  String hoursAbbreviation(String hours) {
    return '$hours Std.';
  }

  @override
  String get hoursUnit => ' h';

  @override
  String tokensLabel(String count) {
    return '$count Tokens';
  }

  @override
  String usageRecordFormat(String date, String cost, String costPerToken) {
    return '$date: $cost, Kosten/Token: $costPerToken';
  }

  @override
  String usageSummary(String totalCost, String totalTokens, String avgCost) {
    return 'Verbrauch: $totalCost für $totalTokens Tokens, Ø $avgCost pro 1k Tokens';
  }

  @override
  String get tapToExpand => 'Zum Aufklappen tippen';

  @override
  String get tapToCollapse => 'Zum Zuklappen tippen';

  @override
  String get sendHint => 'Enter sendet, Strg+Enter fügt eine Zeile ein';

  @override
  String get shareProgressReport => 'StudyKing-Fortschrittsbericht';

  @override
  String get shareSessionHistory => 'StudyKing-Sitzungsverlauf';

  @override
  String get shareInstrumentationData => 'StudyKing-Analysedaten';

  @override
  String get instrumentationDashboard => '=== Analyse ===';

  @override
  String instrumentationGenerated(String date) {
    return 'Erstellt: $date';
  }

  @override
  String get instrumentationPlanAdherence => '--- Plantreue ---';

  @override
  String get instrumentationMasteryImprovement => '--- Lernzuwachs ---';

  @override
  String get partialLabel => 'Teilweise';

  @override
  String get localeEn => 'English';

  @override
  String get localeEs => 'Español';

  @override
  String get localeZh => '简体中文';

  @override
  String get localeDe => 'Deutsch';

  @override
  String get welcomeToStudyKing => 'Willkommen bei StudyKing';

  @override
  String get onboardingDescription =>
      'Dein Lernbegleiter mit KI. StudyKing hilft dir mit kluger Planung, angepassten Übungen und KI-Unterricht durch jedes Fach.';

  @override
  String get onboardingSubjectsDesc => 'Fächer und Themen anlegen und ordnen';

  @override
  String get onboardingPracticeDesc =>
      'Mit angepassten Fragen und verteiltem Lernen üben';

  @override
  String get onboardingMentorDesc =>
      'Persönliche Lernempfehlungen und Hinweise bekommen';

  @override
  String get onboardingFocusDesc =>
      'Schnell üben mit Timer – Fragen beantworten und Fokuszeit erfassen';

  @override
  String get onboardingSettingsDesc =>
      'API-Schlüssel, Aussehen und Vorlieben einstellen';

  @override
  String get dontShowAgain => 'Nicht mehr anzeigen';

  @override
  String get needApiKeyNotice =>
      'Hinweis: KI-Funktionen brauchen einen API-Schlüssel. Richte ihn in den Einstellungen ein.';

  @override
  String get getStarted => 'Los geht’s';

  @override
  String get apiKeyNeeded =>
      'StudyKing braucht für KI-Funktionen einen API-Schlüssel. Richte ihn jetzt ein.';

  @override
  String get configureNow => 'Jetzt einrichten';

  @override
  String get dataStorageNotice => 'Daten auf diesem Gerät';

  @override
  String get dataStorageDescription =>
      'StudyKing speichert alle Daten auf diesem Gerät. Damit nichts verloren geht, nutze „Sichern & Wiederherstellen“ in den Einstellungen (Einstellungen > Sichern & Wiederherstellen).';

  @override
  String get toggleVisibility => 'Sichtbarkeit umschalten';

  @override
  String get moreOptions => 'Weitere Optionen';

  @override
  String get iUnderstand => 'Ich habe verstanden';

  @override
  String get tutorNeedsSubject =>
      'Lege zuerst ein Fach und einen Lernplan an, bevor du den KI-Tutor nutzt. Der Tutor braucht ein Thema, um gut zu unterrichten.';

  @override
  String get aiTaskMonitor => 'KI-Aufgaben';

  @override
  String get viewActiveAiTasks =>
      'Laufende KI-Aufgaben und Tokenverbrauch ansehen';

  @override
  String get noActiveAiTasks => 'Keine laufenden KI-Aufgaben';

  @override
  String get addSubjectFirst => 'Füge zuerst ein Fach hinzu, um zu üben';

  @override
  String get failedToLoadSubjects => 'Fächer konnten nicht geladen werden';

  @override
  String get loadingSubjects => 'Fächer werden geladen …';

  @override
  String insufficientAttemptsForWeakAreas(String subjectName, int minAttempts) {
    return 'Für $subjectName sind mindestens $minAttempts beantwortete Fragen nötig, um Schwächen zu finden';
  }

  @override
  String get endLessonConfirmation =>
      'Lektion beenden? Dein Fortschritt wird gespeichert.';

  @override
  String get continueLesson => 'Lektion fortsetzen';

  @override
  String get backNavigationConfirm =>
      'Lektion beenden und Fortschritt speichern?';

  @override
  String get discardAndExit => 'Verwerfen und verlassen';

  @override
  String get saveAndExit => 'Speichern und verlassen';

  @override
  String get lessonSavedMessage => 'Deine Lektion ist gespeichert.';

  @override
  String get cancelLessonConfirmation =>
      'Möchtest du diese Lektion wirklich abbrechen?';

  @override
  String get orphanedSessionFound => 'Offene Lektion gefunden';

  @override
  String orphanedSessionMessage(String topicTitle, String time) {
    return 'Eine offene Lektion zu „$topicTitle“ von $time wurde gefunden. Was möchtest du tun?';
  }

  @override
  String sessionProgressLabel(int current, int total) {
    return 'Fortschritt der Sitzung: $current von $total';
  }

  @override
  String examProgressLabel(int current, int total) {
    return 'Fortschritt der Prüfung: $current von $total';
  }

  @override
  String get decreaseDuration => 'Dauer verkürzen';

  @override
  String get increaseDuration => 'Dauer verlängern';

  @override
  String nudgeOverworkMinutes(int minutes, int cap) {
    return 'Du hast heute $minutes Minuten gelernt, mehr als dein Tageslimit von $cap Minuten. Mach doch eine Pause!';
  }

  @override
  String nudgeLateNight(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Du hast $count-mal spät in der Nacht gelernt. Ausruhen gehört zum Lernen dazu!',
      one:
          'Du hast einmal spät in der Nacht gelernt. Ausruhen gehört zum Lernen dazu!',
    );
    return '$_temp0';
  }

  @override
  String nudgeRevisionNeeded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count Fragen sind bald zur Wiederholung fällig. Zeit zum Wiederholen!',
      one: '1 Frage ist bald zur Wiederholung fällig. Zeit zum Wiederholen!',
    );
    return '$_temp0';
  }

  @override
  String nudgeStreakDays(int count) {
    return 'Glückwunsch zu $count Lerntagen in Folge! Bleib so dran!';
  }

  @override
  String get nudgeInactive48h =>
      'Deine letzte Lernzeit ist über 48 Stunden her. Ist alles in Ordnung? Möchtest du eine kurze Wiederholung planen?';

  @override
  String nudgeInactive7d(int days) {
    return '$days Tage sind vergangen. Steigen wir mit einer kurzen Wiederholung wieder ein!';
  }

  @override
  String nudgeInactive14d(int days) {
    return 'Willkommen zurück! $days Tage sind vergangen. Planen wir deinen Wiedereinstieg.';
  }

  @override
  String nudgeInactive30d(int days) {
    return 'Seit deiner letzten Sitzung sind $days Tage vergangen. Soll ich dir helfen, einen Plan für den Wiedereinstieg zu erstellen?';
  }

  @override
  String welcomeBackDays(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days Tage',
      one: '1 Tag',
    );
    return 'Willkommen zurück! Du warst $_temp0 weg.';
  }

  @override
  String welcomeBackExtendedDays(int days) {
    return 'Willkommen zurück! Es sind $days Tage vergangen – lass uns mit einer kurzen, fokussierten Einheit beginnen.';
  }

  @override
  String get absenceDetectedTitle => 'Lernpause bemerkt';

  @override
  String absenceDetectedBody(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days Tage',
      one: '1 Tag',
    );
    return 'Du hast StudyKing $_temp0 nicht benutzt. Wie möchtest du weitermachen?';
  }

  @override
  String extendPlan(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days Tage',
      one: '1 Tag',
    );
    return 'Lernplan um $_temp0 verlängern';
  }

  @override
  String get missedLessonLabel => 'Verpasst';

  @override
  String get staleSessionLabel => 'Nicht beendet';

  @override
  String get catchUp => 'Aufholen';

  @override
  String get catchUpTitle => 'Wie möchtest du aufholen?';

  @override
  String get catchUpApply => 'Anwenden';

  @override
  String catchUpDescription(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days Tage',
      one: '1 Tag',
    );
    return 'Du warst $_temp0 weg. Wähle, wie du aufholst:';
  }

  @override
  String get catchUpRedistribute => 'Auf die übrigen Tage verteilen';

  @override
  String get catchUpRedistributeHint =>
      'Verteilt das Versäumte auf die verbleibenden Tage. Das Enddatum bleibt gleich.';

  @override
  String catchUpExtend(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days Tage',
      one: '1 Tag',
    );
    return 'Plan um $_temp0 verlängern';
  }

  @override
  String get catchUpRegenerateHint =>
      'Erstellt ab heute einen neuen Plan und ersetzt den bisherigen Zeitplan.';

  @override
  String catchUpExtendHint(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'Hängt $days Tage',
      one: 'Hängt 1 Tag',
    );
    return '$_temp0 für das Versäumte an das Ende des Plans an.';
  }

  @override
  String planExtended(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days Tage',
      one: '1 Tag',
    );
    return 'Lernplan um $_temp0 verlängert';
  }

  @override
  String get failedToExtendPlan => 'Lernplan konnte nicht verlängert werden';

  @override
  String get failedToCatchUp => 'Aufholen hat nicht geklappt';

  @override
  String get missedDismissed => 'Verpasste Lektionen verworfen';

  @override
  String get failedToDismissMissed =>
      'Verpasste Lektionen konnten nicht verworfen werden';

  @override
  String get dismissAllMissed => 'Alle verpassten verwerfen';

  @override
  String get dismissAllMissedConfirm =>
      'Alle verpassten Lektionen verwerfen? Sie werden als abgesagt markiert und das lässt sich nicht rückgängig machen.';

  @override
  String get dismissSession => 'Sitzung verwerfen';

  @override
  String get dismissStaleSessionConfirmation =>
      'Möchtest du diese Sitzung wirklich verwerfen? Sie wird mit der bisherigen Lernzeit als beendet markiert.';

  @override
  String get keepSession => 'Sitzung behalten';

  @override
  String missedLessonsCount(int count) {
    return 'Verpasste Lektionen ($count)';
  }

  @override
  String mentorScheduleConflict(String time, String freeSlot) {
    return 'Der Vorschlag ($time) überschneidet sich mit einer Lektion. Frei wäre: $freeSlot. Soll ich sie dort eintragen?';
  }

  @override
  String mentorScheduleSuccess(String topic, String time, int duration) {
    return 'Lektion zu „$topic“ für $time geplant ($duration Min.). Du kannst sie jederzeit ansehen oder verschieben.';
  }

  @override
  String get mentorScheduleFail =>
      'Ich konnte die Lektion nicht planen. Versuche es erneut oder schau in deinen Planer.';

  @override
  String mentorScheduleFailWithReason(String reason) {
    return 'Ich konnte die Lektion nicht planen: $reason';
  }

  @override
  String mentorScheduleCapExceeded(int cap, int planned) {
    return 'Ich konnte die Lektion nicht eintragen: Sie würde dein Tageslimit von $cap Minuten überschreiten ($planned Minuten sind an dem Tag schon geplant). Versuche eine kürzere Lektion oder einen anderen Tag.';
  }

  @override
  String get mentorSchedulePickTopic => 'Thema dieser Lektion';

  @override
  String mentorScheduleTopicNotFound(String topic) {
    return 'Ich habe kein Thema namens „$topic“ gefunden und deshalb nichts eingetragen. Wähle eines deiner Themen und versuche es erneut.';
  }

  @override
  String toolScheduleLessonResult(String topicTitle) {
    return 'Lektion geplant: $topicTitle';
  }

  @override
  String get toolScheduleLessonFail => 'Lektion konnte nicht geplant werden';

  @override
  String get toolScheduleLessonInvalidTime =>
      'Ungültige scheduledTime. Gib Datum und Uhrzeit nach ISO 8601 an (z. B. 2025-01-31T14:00:00Z).';

  @override
  String get toolScheduleLessonPastTime =>
      'scheduledTime muss in der Zukunft liegen und eine Uhrzeit enthalten. Gib ein künftiges Datum mit Uhrzeit nach ISO 8601 an (z. B. 2025-01-31T14:00:00Z).';

  @override
  String toolScheduleRestDayResult(String date) {
    return 'Ruhetag für $date eingeplant';
  }

  @override
  String get toolScheduleRestDayFail =>
      'Ruhetag konnte nicht eingeplant werden';

  @override
  String get toolScheduleRestDayInvalidDate =>
      'Ungültiges Datum. Gib ein Datum nach ISO 8601 an (z. B. 2025-01-31).';

  @override
  String toolScheduleRestDayResultWithLessons(String date, int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString Unterrichtseinheiten abgesagt',
      one: '1 Unterrichtseinheit abgesagt',
    );
    return 'Ruhetag für $date geplant; $_temp0.';
  }

  @override
  String get toolScheduleRestDayLessonsUnreadable =>
      'Die gebuchten Unterrichtseinheiten konnten nicht geprüft werden. Es wurde nichts geändert.';

  @override
  String get toolWellbeingReminderInvalidType =>
      'Ungültige Art der Erinnerung. Möglich sind: bedtime, break, pacing.';

  @override
  String get toolWellbeingReminderInvalidTime =>
      'Ungültige Uhrzeit. Gib sie als HH:MM an (z. B. 22:00).';

  @override
  String toolWellbeingReminderResult(String reminderType, String time) {
    return 'Ich erinnere dich um $time ($reminderType). Du bekommst dann einen kleinen Hinweis.';
  }

  @override
  String toolWellbeingReminderDisabled(String reminderType) {
    return 'Ich habe die Erinnerung ($reminderType) ausgeschaltet.';
  }

  @override
  String get toolWellbeingReminderFail =>
      'Erinnerung konnte nicht gesetzt werden. Bitte versuche es erneut.';

  @override
  String toolCreatePlanResult(String course, int days) {
    return 'Plan für $course über $days Tage erstellt';
  }

  @override
  String get toolCreatePlanFail => 'Plan konnte nicht erstellt werden';

  @override
  String get toolModifyPlanInvalidAction =>
      'Ungültige Änderung. Möglich sind: adjust_pace, extend, redistribute, change_targets.';

  @override
  String get toolModifyPlanError =>
      'Plan konnte nicht geändert werden. Bitte versuche es erneut.';

  @override
  String get toolModifyPlanNoPlan =>
      'Kein aktiver Plan gefunden. Bitte erstelle zuerst einen.';

  @override
  String toolModifyPlanMissingParam(String param) {
    return 'Nötige Angabe fehlt: $param.';
  }

  @override
  String toolModifyPlanPaceAdjusted(int minutes) {
    return 'Tempo auf $minutes Minuten pro Tag angepasst.';
  }

  @override
  String toolModifyPlanExtended(int added, int total) {
    return 'Plan um $added Tage verlängert. Neue Gesamtdauer: $total Tage.';
  }

  @override
  String toolModifyPlanRedistributed(int minutes, String strategy) {
    return '$minutes versäumte Minuten nach der Methode $strategy neu verteilt.';
  }

  @override
  String get toolModifyPlanTargetsChanged => 'Tagesziele geändert.';

  @override
  String toolModifyPlanSyllabusTargetChanged(String subject, int hours) {
    return 'Tägliche Stunden für $subject auf $hours geändert.';
  }

  @override
  String toolModifyPlanNoSyllabusGoal(String subjectId) {
    return 'Im aktiven Plan gibt es kein Lehrplanziel für das Fach „$subjectId“.';
  }

  @override
  String toolUpdateRoadmapMissingParam(String param) {
    return 'Erforderlicher Parameter fehlt: $param.';
  }

  @override
  String get toolUpdateRoadmapNothingToChange =>
      'Nichts zu ändern: Gib Ziel und Tage an oder milestoneId und milestoneCompleted.';

  @override
  String get toolUpdateRoadmapError =>
      'Die Roadmap konnte nicht aktualisiert werden. Bitte versuche es erneut.';

  @override
  String get toolUpdateRoadmapNoRoadmap => 'Roadmap nicht gefunden.';

  @override
  String get toolUpdateRoadmapNoMilestone =>
      'Roadmap oder Meilenstein nicht gefunden.';

  @override
  String toolUpdateRoadmapUpdated(String goal) {
    return 'Roadmap „$goal“ aktualisiert.';
  }

  @override
  String get mentorRescheduleNotFound =>
      'Die Lektion zum Verschieben wurde nicht gefunden. Vielleicht wurde sie schon entfernt oder beendet.';

  @override
  String mentorRescheduleNoFreeSlot(String topic) {
    return 'Kein freier Termin, um „$topic“ zu verschieben. Schau im Planer nach, wann du Zeit hast.';
  }

  @override
  String get mentorRescheduleFail =>
      'Ich konnte die Lektion nicht verschieben. Bitte versuche es erneut oder schau in deinen Planer.';

  @override
  String mentorReschedulePending(String topic, String time) {
    return 'Vorschlag: „$topic“ auf $time verschieben – wartet auf deine Bestätigung.';
  }

  @override
  String mentorPlanDaysPrompt(int days) {
    return 'Ich kann dir helfen, einen Lernplan zu erstellen. Soll ich eine Roadmap über $days Tage anlegen? Bestätige das bitte und nenne das Fach oder Ziel, um das es gehen soll.';
  }

  @override
  String get lessonPlanSystemPrompt =>
      'Du entwirfst Lehrpläne und erstellst Lektionspläne. Antworte nur mit gültigem JSON.';

  @override
  String lessonPlanUserPrompt(
    String subjectId,
    String topicTitle,
    int durationMinutes,
  ) {
    return 'Du bist ein sachkundiger KI-Tutor für $subjectId. Erstelle einen strukturierten Lektionsplan für das Thema „$topicTitle“.\n\nDie Lektion soll $durationMinutes Minuten dauern.\n\nGib ein JSON-Objekt mit den Schlüsseln \"goals\", \"sections\", \"checkpoints\" und \"estimatedDifficulty\" zurück.';
  }

  @override
  String tutorSystemPrompt(String subjectId, String topicTitle) {
    return 'Du bist KI-Tutor für $subjectId und unterrichtest „$topicTitle“. Sei gesprächig, herzlich und lehrreich.';
  }

  @override
  String tutorInstructionPrompt(String timeContext, String paceContext) {
    return 'Leitlinien:\n- $timeContext\n- $paceContext\n- Erkläre Begriffe Schritt für Schritt\n- Passe dich dem Niveau des Lernenden an\n- Ermutige den Lernenden immer\n- Bei richtigen Antworten schneller vorgehen; bei Schwierigkeiten vereinfachen\n- Behalte die Lektionszeit im Blick\n- Stelle Fragen, um das Verständnis zu prüfen\n- Verrate nie direkt die Antwort – führe den Lernenden hin\n- Baue Übungen natürlich ins Gespräch ein\n- Lobe richtige Antworten konkret\n- Erkläre bei falschen Antworten den Grund und führe zum richtigen Gedankengang\n- Schreibe mathematische Ausdrücke in LaTeX: \$...\$ für Formeln im Text und \$\$...\$\$ für abgesetzte Formeln';
  }

  @override
  String get summarySystemPrompt =>
      'Du bist ein Tutor und schreibst Notizen zur Lektion.';

  @override
  String summaryUserPrompt(
    String topicTitle,
    int exerciseCount,
    int correctCount,
    int confidencePercent,
    String adaptivePace,
  ) {
    return 'Fasse zusammen, was in dieser Lektion über „$topicTitle“ behandelt wurde.\nEnthalten sein sollen:\n1. Erklärte Kernbegriffe\n2. Beantwortete Fragen ($exerciseCount Übungen, $correctCount richtig)\n3. Erkennbares Verständnis des Lernenden (Sicherheit: $confidencePercent %)\n4. Verwendetes Tempo (${adaptivePace}x)\n5. Empfehlungen für die nächste Lektion\n\nBleib knapp und konstruktiv.';
  }

  @override
  String get recapSystemPrompt =>
      'Du bist ein Tutor und schreibst am Ende der Lektion einen strukturierten Rückblick darauf, wie sie gelaufen ist.';

  @override
  String recapUserPrompt(
    String topicTitle,
    int exerciseCount,
    int correctCount,
    int confidencePercent,
    String conversation,
  ) {
    return 'Schreibe einen strukturierten Rückblick auf diese Unterrichtslektion über „$topicTitle“.\nDer Lernende hat $exerciseCount Übungen bearbeitet, davon $correctCount richtig (Sicherheit $confidencePercent %).\n\nGesprächsprotokoll:\n$conversation\n\nAntworte NUR mit einem JSON-Objekt (ohne Markdown-Codeblock) mit genau diesen Schlüsseln:\n- \"topicsCovered\": Array kurzer Texte (behandelte Begriffe)\n- \"struggles\": Array kurzer Texte (beobachtete Missverständnisse oder Schwierigkeiten)\n- \"homework\": Array kurzer Texte (aufgegebene Übungen)\n- \"summary\": Bericht in 2-4 Sätzen, wie die Lektion gelaufen ist';
  }

  @override
  String get lessonRecapTitle => 'So lief die Lektion';

  @override
  String get recapTopicsCovered => 'Behandelte Themen';

  @override
  String get recapStruggles => 'Schwierigkeiten & Missverständnisse';

  @override
  String get recapHomework => 'Hausaufgaben & Übungen';

  @override
  String get recapPracticeCta => 'Dieses Thema üben';

  @override
  String get recapSummary => 'Zusammenfassung';

  @override
  String get recapAccuracy => 'Genauigkeit';

  @override
  String get recapParticipation => 'Mitarbeit';

  @override
  String get recapConfidence => 'Sicherheit';

  @override
  String get recapNotAvailable =>
      'Für diese Lektion gibt es noch keinen Rückblick.';

  @override
  String get recapUnavailable =>
      'Die Lektionszusammenfassung konnte nicht geladen werden.';

  @override
  String languageInstruction(String localeName) {
    return 'WICHTIG: Antworte in derselben Sprache wie der Lernende (Locale: $localeName). Verwende kein Englisch, außer der Lernende tut es.';
  }

  @override
  String get evaluationSystemPrompt =>
      'Du bist ein erfahrener Prüfer. Gib nur gültiges JSON zurück.';

  @override
  String get evaluatorSystemPrompt =>
      'Du bist ein erfahrener Prüfer. Bewerte die Antwort des Lernenden und gib ein JSON-Objekt zurück mit: score (0.0-1.0), explanation, partialCredit (optional), conceptBreakdown (optionale Zuordnung concept->score). Sei fair und ermutigend. Berücksichtige Teilpunkte für teilweise richtige Antworten.';

  @override
  String get classifySystemPrompt =>
      'Du ordnest Inhalte ein. Antworte nur mit dem JSON-Auswahlobjekt, das der Benutzer verlangt.';

  @override
  String classifyUserPrompt(String topics, String content) {
    return 'Ordne den folgenden Inhalt einem dieser Themen zu:\n$topics\n\nInhalt:\n$content\n\nAntworte mit einem JSON-Objekt: type muss \"choice\" sein, choice muss einer der Schlüssel oben oder \"unsure\" sein, confidence eine Zahl von 0 bis 1, probabilities ein Objekt, das jeden Schlüssel einer Zahl von 0 bis 1 zuordnet, mit der Summe 1. Verwende die Schlüssel, nie die Thementitel. Wähle \"unsure\", wenn kein Thema klar passt. Gib keine Erklärung.';
  }

  @override
  String get summarizeSystemPrompt =>
      'Du fasst Texte zusammen. Schreibe knappe Zusammenfassungen.';

  @override
  String summarizeUserPrompt(String content) {
    return 'Fasse den folgenden Inhalt in 3-5 knappen Sätzen zusammen.\n\nInhalt:\n$content\n\nGib nur den Text der Zusammenfassung zurück.';
  }

  @override
  String get generateQuestionSystemPrompt =>
      'Du erstellst Fragen. Gib nur ein gültiges JSON-Array zurück.';

  @override
  String generateQuestionUserPrompt(String content) {
    return 'Analysiere den folgenden Inhalt und übernimm alle Fragen, die er schon enthält.\nErstelle außerdem 3-5 neue Übungsfragen zum Inhalt.\nGib NUR ein JSON-Array mit Frageobjekten zurück.\nJedes Objekt muss enthalten: \"text\" (die Frage), \"type\" (eines von: \"singleChoice\", \"multiChoice\", \"typedAnswer\", \"mathExpression\", \"essay\"), \"options\" (Liste der Antworttexte, nötig bei singleChoice und multiChoice), \"correctAnswer\" (Text der richtigen Option), \"explanation\" (kurze Erklärung).\nBei multiChoice-Fragen soll correctAnswer die erste richtige Option sein, dazu ein Array \"acceptableAnswers\" mit allen richtigen Optionen.\nBei typedAnswer und mathExpression ist options eine leere Liste und correctAnswer die erwartete Antwort.\n\nInhalt:\n$content';
  }

  @override
  String get aiDefaultSystemPrompt =>
      'Du bist ein hilfsbereiter KI-Lernassistent namens StudyKing. Antworte knapp und lehrreich.';

  @override
  String get transcribeSystemPrompt =>
      'Du transkribierst. Schreibe Audio- und Videoinhalte genau ab.';

  @override
  String transcribeUserPrompt(String content) {
    return 'Transkribiere den folgenden Audio-/Videoinhalt.\nGib nur den transkribierten Text zurück. Behalte Sprache und Gliederung bei.\n\nInhalt: $content';
  }

  @override
  String get ocrSystemPrompt =>
      'Du bist ein OCR-Assistent. Lies Text genau aus Bildern aus.';

  @override
  String ocrUserPrompt(String content) {
    return 'Lies den gesamten sichtbaren Text in diesem Bild aus.\nGib nur den ausgelesenen Text zurück und behalte die ursprüngliche Gliederung so weit wie möglich bei.\nWenn kein Text sichtbar ist, gib eine leere Zeichenkette zurück.\n\nBildinhalt (base64 oder Verweis): $content';
  }

  @override
  String get modelNotConfigured =>
      'Kein KI-Modell eingerichtet. Wähle in den Einstellungen einen Modellanbieter, bevor du Fragen erstellst.';

  @override
  String get uploadTopicsUnavailable =>
      'Die Themen dieses Fachs ließen sich nicht lesen, deshalb wurde nichts hochgeladen. Versuche es noch einmal oder speichere das Material ohne Analyse.';

  @override
  String get generateQuestionsFromContent =>
      'Fragen aus diesem Inhalt erstellen';

  @override
  String get generateQuestionsFromContentHint =>
      'Die KI erstellt Übungsfragen aus dem hochgeladenen Material';

  @override
  String get uploadMaterialsToCreateQuestions =>
      'Lade Material hoch, um Fragen zu erstellen';

  @override
  String get noQuestionsPracticeHint =>
      'Du hast noch keine Übungsfragen. Lade Lernmaterial hoch, um Fragen zu erstellen.';

  @override
  String get uploadMaterials => 'Material hochladen';

  @override
  String get questionsToday => 'Fragen heute';

  @override
  String get currentStreak => 'Aktuelle Serie';

  @override
  String get dueForReview => 'Zu wiederholen';

  @override
  String get practiceAtLeastTen =>
      'Übe mindestens 10 Fragen, um Schwächen zu finden';

  @override
  String get uploadMaterialsToGenerateTopics =>
      'Lade Material hoch, um Themen zu erstellen';

  @override
  String get confirmExitPractice => 'Übung verlassen?';

  @override
  String get confirmExitPracticeBody =>
      'Dein Fortschritt wird gespeichert, aber du gehst, bevor alle Fragen beantwortet sind.';

  @override
  String get stay => 'Bleiben';

  @override
  String get exit => 'Verlassen';

  @override
  String get noQuestionsForSubject =>
      'Keine Übungsfragen für dieses Fach gefunden. Lade zuerst Lernmaterial hoch.';

  @override
  String get confirmExitFocus => 'Fokuszeit beenden?';

  @override
  String get confirmExitFocusBody =>
      'Deine Fokuszeit läuft noch. Beendest du sie jetzt, wird dein bisheriger Fortschritt gespeichert.';

  @override
  String get endSession => 'Sitzung beenden';

  @override
  String get sourceWithNoQuestions =>
      '0 Fragen – erstelle Fragen aus dieser Quelle';

  @override
  String get requiredField => 'Pflichtfeld';

  @override
  String get gallery => 'Galerie';

  @override
  String get requiredFieldIndicator => '*';

  @override
  String get expressionLabel => 'Ausdruck: ';

  @override
  String get defaultLessonGoal => 'Das Thema verstehen';

  @override
  String get lessonPlanDefaultNotice =>
      'Wir konnten diesen Lernplan nicht anpassen, daher wird ein Standardplan für das Thema verwendet.';

  @override
  String get sectionIntroduction => 'Einleitung';

  @override
  String get sectionMainContent => 'Hauptteil';

  @override
  String get sectionPractice => 'Übung';

  @override
  String get checkpointStarted => 'Lektion begonnen';

  @override
  String get checkpointTopicCovered => 'Thema behandelt';

  @override
  String get checkpointPracticeCompleted => 'Übung abgeschlossen';

  @override
  String get sessionType => 'Art';

  @override
  String get sessionTypePractice => 'Übung';

  @override
  String get sessionTypeFocus => 'Fokus';

  @override
  String get sessionTypeTutoring => 'Unterricht';

  @override
  String get sessionTypeManual => 'Manuell';

  @override
  String get addCourseSubject => 'Kurs/Fach hinzufügen';

  @override
  String hoursPerDayAbbrev(String hours) {
    return '$hours Std./Tag';
  }

  @override
  String lessonTimeStatus(String topicId, String time, String completedSuffix) {
    return '$topicId, $time$completedSuffix';
  }

  @override
  String lessonDateTime(String date, String time) {
    return '$date, $time';
  }

  @override
  String practiceModeWithSubject(String mode, String subject) {
    return '$mode - $subject';
  }

  @override
  String mentorWelcomeFull(String greeting, String body) {
    return '$greeting\n\n$body';
  }

  @override
  String get unknownError => 'Unbekannter Fehler';

  @override
  String failedToLoadPlan(String error) {
    return 'Plan konnte nicht geladen werden: $error';
  }

  @override
  String backupExportFailedWithError(String error) {
    return 'Sicherung konnte nicht exportiert werden: $error';
  }

  @override
  String get backupExportTooLarge =>
      'Keine Sicherung erstellt: Deine Daten sind größer, als die App wiederherstellen kann. Die vorherige Sicherung wurde behalten.';

  @override
  String backupPartialWarning(String boxes) {
    return 'Diese Datenbereiche ließen sich nicht öffnen und fehlen in der Sicherung: $boxes. Trotzdem exportieren?';
  }

  @override
  String backupUnreadableRecordsWarning(String records) {
    return 'Diese Einträge ließen sich nicht lesen und fehlen in der Sicherung: $records. Trotzdem exportieren?';
  }

  @override
  String backupCreatedShareFailed(String path) {
    return 'Sicherung gespeichert, konnte aber nicht geteilt werden. Datei: $path';
  }

  @override
  String invalidBackupFileWithError(String error) {
    return 'Ungültige Sicherungsdatei: $error';
  }

  @override
  String get backupBoxSubjects => 'Fächer';

  @override
  String get backupBoxTopics => 'Themen';

  @override
  String get backupBoxQuestions => 'Fragen';

  @override
  String get backupBoxSources => 'Quellen';

  @override
  String get backupBoxLessons => 'Lektionen';

  @override
  String get backupBoxLessonBlocks => 'Lektionsblöcke';

  @override
  String get backupBoxSessionsTyped => 'Sitzungen';

  @override
  String get backupBoxSessions => 'Sitzungen (alt)';

  @override
  String get backupBoxMasteryStates => 'Könnensstände';

  @override
  String get backupBoxQuestionMasteryStates => 'Können nach Fragen';

  @override
  String get backupBoxQuestionEvaluations => 'Bewertungen von Fragen';

  @override
  String get backupBoxLearningPlans => 'Lernpläne';

  @override
  String get backupBoxPlanAdherence => 'Plantreue';

  @override
  String get backupBoxPlanAdherenceMetrics => 'Planwerte';

  @override
  String get backupBoxMasteryImprovementMetrics => 'Werte zum Können';

  @override
  String get backupBoxConversations => 'Gespräche';

  @override
  String get backupBoxTutorSessions => 'Tutorsitzungen';

  @override
  String get backupBoxTopicDependencies => 'Abhängigkeiten von Themen';

  @override
  String get backupBoxSettings => 'Einstellungen';

  @override
  String get backupBoxProfile => 'Profil';

  @override
  String get backupBoxAnswers => 'Antworten';

  @override
  String get backupBoxAttempts => 'Versuche';

  @override
  String get backupBoxBadges => 'Abzeichen';

  @override
  String get backupBoxEngagementNudges => 'Lernhinweise';

  @override
  String get backupBoxFocusSessions => 'Fokuszeiten';

  @override
  String get backupBoxPendingActions => 'Offene Aktionen';

  @override
  String get backupBoxProgress => 'Fortschritt';

  @override
  String get backupBoxTasks => 'Aufgaben';

  @override
  String get backupBoxStudentAvailability => 'Verfügbare Zeiten';

  @override
  String get backupBoxRoadmaps => 'Roadmaps';

  @override
  String get backupBoxLlmTasks => 'LLM-Aufgaben';

  @override
  String get backupBoxLlmUsageRecords => 'LLM-Verbrauch';

  @override
  String get backupBoxAgentMemory => 'Agentengedächtnis';

  @override
  String get backupBoxExamResults => 'Prüfungsergebnisse';

  @override
  String get backupBoxStudentId => 'Lernenden-ID';

  @override
  String get backupBoxDashboardLayout => 'Aufbau der Übersicht';

  @override
  String get backupBoxDbVersion => 'DB-Version';

  @override
  String get backupBoxBulkIngestionJobs => 'Massenimport';

  @override
  String get backupBoxConceptMaps => 'Konzeptkarten';

  @override
  String get backupBoxFlashcards => 'Lernkarten';

  @override
  String get backupBoxFlashcardReviewStates => 'Lernfortschritt der Karten';

  @override
  String get backupBoxIdleTasks => 'Leerlaufaufgaben';

  @override
  String get backupBoxLearningPreferences => 'Lernpräferenzen';

  @override
  String get backupBoxLessonFeedback => 'Lektionsfeedback';

  @override
  String get backupBoxLessonRecaps => 'Lektionszusammenfassungen';

  @override
  String get backupBoxPlanAdvisorSuggestions => 'Planberater-Vorschläge';

  @override
  String get backupBoxPlanContext => 'Plankontext';

  @override
  String get backupBoxChunkEmbeddings => 'Chunk-Einbettungen';

  @override
  String get backupBoxStudyGuides => 'Lernleitfäden';

  @override
  String get apiKeyPlaintextWarning =>
      'Deine API-Schlüssel stehen lesbar in der Sicherungsdatei. Wer auf die Datei zugreifen kann, kann deine API-Schlüssel benutzen.';

  @override
  String boxCountLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Bereiche',
      one: '1 Bereich',
    );
    return '$_temp0';
  }

  @override
  String andMoreCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count weitere',
      one: '1 weiterer',
    );
    return '… und $_temp0';
  }

  @override
  String get signOutClearList => 'Das wird gelöscht:';

  @override
  String get signOutClearsApiKey => 'API-Schlüssel';

  @override
  String get signOutClearsAiModel => 'Gewähltes KI-Modell';

  @override
  String get signOutPreservesStudyData => 'Deine Lerndaten bleiben erhalten.';

  @override
  String get signOutClearAllData => 'Alle Lerndaten löschen';

  @override
  String get signOutRemovesAllData =>
      'Entfernt alle Fächer, Fragen, Versuche und Fortschritte';

  @override
  String get signOutBackupBeforeSignOut => 'Vor dem Abmelden sichern';

  @override
  String get signOutCreatesBackupFile =>
      'Erstellt eine Sicherungsdatei, bevor Daten gelöscht werden';

  @override
  String get importRestartHint =>
      'Eventuell ist ein Neustart nötig, damit alles angezeigt wird.';

  @override
  String get studentIdMismatchTitle => 'Abweichende Lernenden-ID';

  @override
  String studentIdMismatchBody(String currentId, String backupId) {
    return 'Aktuell: $currentId\nSicherung: $backupId';
  }

  @override
  String get studentIdMismatchAction =>
      'Einträge auf die aktuelle ID umstellen?';

  @override
  String questionsCountPlural(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Fragen verfügbar',
      one: '1 Frage verfügbar',
      zero: 'Keine Fragen verfügbar',
    );
    return '$_temp0';
  }

  @override
  String get mentorBulletPoint => '• ';

  @override
  String get pageNotFound => 'Seite nicht gefunden';

  @override
  String get pageNotFoundDescription =>
      'Diese Seite gibt es nicht, oder der Link ist ungültig.';

  @override
  String get goToDashboard => 'Zur Übersicht';

  @override
  String get sending => 'Wird gesendet';

  @override
  String get stopResponse => 'Antwort anhalten';

  @override
  String get dailyReminderDescription =>
      'Täglich zur gewünschten Zeit ans Lernen erinnern';

  @override
  String get notificationsBlockedBySystem =>
      'Benachrichtigungen werden vom System blockiert';

  @override
  String get notificationsBlockedBySystemHint =>
      'Erlaube StudyKing in den Geräteeinstellungen Benachrichtigungen, um Erinnerungen zu erhalten';

  @override
  String get reminderTime => 'Erinnerungszeit';

  @override
  String get dailyReminderTimeHelp => 'Zeit der täglichen Erinnerung';

  @override
  String get checkNudgesNow => 'Hinweise jetzt prüfen';

  @override
  String get runNudgeChecks => 'Prüfung der Hinweise sofort starten';

  @override
  String get nudgeCheckComplete => 'Hinweise geprüft';

  @override
  String get nudgeCheckFailed => 'Hinweise konnten nicht geprüft werden';

  @override
  String get dailyCapWarningTitle => 'Tageslimit';

  @override
  String dailyCapWarningBody(int selectedMinutes, int remaining) {
    return 'Mit dieser Sitzung überschreitest du dein Tageslimit. $selectedMinutes Min. gewählt, $remaining Min. übrig. Fortfahren?';
  }

  @override
  String get continueAnyway => 'Trotzdem weiter';

  @override
  String get focusFirstVisitHelp =>
      'Der Fokusmodus hat zwei Arten: Üben (mit Übungen direkt hier oder auf eigener Seite) und Timer (stille Fokuszeit). Die Art der Sitzung (Schnellübung, Verteiltes Lernen, Schwächen, Freier Fokus) bestimmt, welche Fragen hier erscheinen. Der Timer ist für ungestörtes Lernen ohne Fragen. Unten stehen die Werte der Sitzung.';

  @override
  String get focusFirstVisitShort => 'Fokus: Zeit. Üben: Fragen.';

  @override
  String get contentManagement => 'Inhalte verwalten';

  @override
  String get myUploads => 'Meine Uploads';

  @override
  String get viewMyUploads => 'Dein hochgeladenes Material ansehen';

  @override
  String get questionBank => 'Fragensammlung';

  @override
  String get browseAndManageQuestions => 'Fragen ansehen und verwalten';

  @override
  String get failedUploads => 'Fehlgeschlagene Uploads';

  @override
  String sourceCountFailed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Quellen konnten nicht verarbeitet werden',
      one: '1 Quelle konnte nicht verarbeitet werden',
    );
    return '$_temp0';
  }

  @override
  String get noFailedUploads => 'Keine fehlgeschlagenen Uploads';

  @override
  String get failedUploadsCheckError =>
      'Fehlgeschlagene Uploads konnten nicht geprüft werden';

  @override
  String get breakDuration => 'Dauer der Pause';

  @override
  String get sessionTracking => 'Sitzungen erfassen';

  @override
  String get manualSessionTracker => 'Sitzungen selbst erfassen';

  @override
  String get manualSessionTrackerDescription =>
      'Lernzeiten von Hand festhalten';

  @override
  String get sessionHistoryDescription => 'Deinen Sitzungsverlauf ansehen';

  @override
  String get exportProgressCsv => 'Fortschritt als CSV exportieren';

  @override
  String get featureLabelIngestion => 'Aufnahme';

  @override
  String get featureLabelGeneral => 'Allgemein';

  @override
  String get deleteSourceTitle => 'Quelle löschen';

  @override
  String get deleteSourceLessonsNotice =>
      'Dabei werden auch die aus dieser Quelle erstellten Lektionen entfernt.';

  @override
  String get deleteSourceBody => 'Möchtest du diese Quelle wirklich löschen?';

  @override
  String get dailyReminderNotificationTitle => 'Tägliche Lernerinnerung';

  @override
  String get dailyReminderNotificationBody =>
      'Zeit zum Lernen! Für heute sind Aufgaben geplant.';

  @override
  String get wellbeingReminderNotificationTitle =>
      'Erinnerung für dein Wohlbefinden';

  @override
  String get wellbeingReminderBedtimeBody =>
      'Zeit, zur Ruhe zu kommen. Dann fällt das Lernen morgen leichter.';

  @override
  String get wellbeingReminderBreakBody =>
      'Mach eine kurze Pause: strecken, trinken, durchatmen.';

  @override
  String get wellbeingReminderPacingBody =>
      'Achte auf dein Tempo. Stetiger Fortschritt ist besser als Überlastung.';

  @override
  String get addSubjectsForFocusHint =>
      'Füge ein Fach hinzu, um Fokuszeiten nach Fach zu erfassen.';

  @override
  String get retrying => 'Neuer Versuch …';

  @override
  String get unableToResolveSubject =>
      'Zu diesem Thema wurde kein Fach gefunden.';

  @override
  String get questionDeleted => 'Frage gelöscht';

  @override
  String get deleteQuestion => 'Frage löschen';

  @override
  String get deleteQuestionConfirm =>
      'Möchtest du diese Frage wirklich löschen?';

  @override
  String get deleteQuestions => 'Fragen löschen';

  @override
  String deleteQuestionsConfirm(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Fragen',
      one: 'Frage',
    );
    return 'Möchtest du $count $_temp0 wirklich löschen?';
  }

  @override
  String questionsDeleted(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Fragen',
      one: 'Frage',
    );
    return '$count $_temp0 gelöscht';
  }

  @override
  String get editQuestion => 'Frage bearbeiten';

  @override
  String get questionText => 'Fragetext';

  @override
  String get questionBankScreen => 'Fragensammlung';

  @override
  String questionSubtitle(String questionType, String difficulty) {
    return '$questionType • $difficulty';
  }

  @override
  String get cancelSelection => 'Auswahl aufheben';

  @override
  String get deleteSelected => 'Auswahl löschen';

  @override
  String get selectMultiple => 'Mehrere wählen';

  @override
  String get searchQuestions => 'Fragen suchen';

  @override
  String get allSubjects => 'Alle Fächer';

  @override
  String unassignedQuestionsFilter(int count) {
    return 'Ohne Fach ($count)';
  }

  @override
  String get allTypes => 'Alle Typen';

  @override
  String get allModels => 'Alle Modelle';

  @override
  String get taskTypeFilterLabel => 'Filter';

  @override
  String get sessionFilterLabel => 'Sitzung';

  @override
  String get allSessions => 'Jede Sitzung';

  @override
  String get sessionUsageTitle => 'Verbrauch der Sitzung';

  @override
  String get sessionUsageEmpty =>
      'Für diese Sitzung wurde noch kein Verbrauch erfasst.';

  @override
  String get allSources => 'Alle Quellen';

  @override
  String get acceleratePace =>
      'Der Lernende kommt gut voran. Geh schneller vor.';

  @override
  String get slowDownPace =>
      'Der Lernende hat offenbar Schwierigkeiten. Geh langsamer vor, erkläre einfacher und gib mehr Beispiele.';

  @override
  String get maintainPace => 'Halte ein gleichmäßiges Unterrichtstempo.';

  @override
  String get greetingContext => 'Beginne die Lektion herzlich.';

  @override
  String get teachingContext =>
      'Erkläre den Stoff Schritt für Schritt. Beziehe den Lernenden mit Fragen ein.';

  @override
  String get exerciseContext =>
      'Gib dem Lernenden eine Übungsfrage, um das Verständnis zu prüfen.';

  @override
  String get feedbackContext => 'Gib konstruktives Feedback zur Antwort.';

  @override
  String get adaptiveReviewContext =>
      'Der Lernende braucht mehr Hilfe. Erkläre den Stoff noch einmal einfacher. Verwende andere Beispiele.';

  @override
  String get closingContext =>
      'Schließe die Lektion ab. Fasse die wichtigsten Punkte zusammen.';

  @override
  String evaluateStudentAnswerIntro(
    String subjectId,
    String topicTitle,
    String question,
    String studentAnswer,
  ) {
    return 'Bewerte diese Antwort des Lernenden im Fach „$subjectId“ zum Thema „$topicTitle“.\n\nFrage: $question\n\nAntwort des Lernenden: $studentAnswer\n\nGib ein JSON-Objekt zurück mit:';
  }

  @override
  String get evalScoreDesc => '<0.0 bis 1.0>';

  @override
  String get evalExplanationDesc =>
      '<ausführliches Feedback, was richtig oder falsch war>';

  @override
  String get evalPartialCreditDesc =>
      '<optional 0.0-1.0 für teilweise richtige Teile>';

  @override
  String get evalConceptBreakdownDesc =>
      '<optionale Zuordnung von Begriff zu Können 0.0-1.0>';

  @override
  String get evalCorrectAnswerDesc =>
      '<die richtige Antwort auf die Übungsfrage>';

  @override
  String get evalTypeDesc =>
      '<Fragetyp: typedAnswer|singleChoice|multiChoice|essay|mathExpression>';

  @override
  String get evalOptionsDesc =>
      '<bei singleChoice/multiChoice Liste der Antwortoptionen, sonst leer>';

  @override
  String minutesSemantics(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Minuten',
      one: 'Minute',
    );
    return '$count $_temp0';
  }

  @override
  String breakRemainingLabel(String formattedTime) {
    return 'Pause noch $formattedTime';
  }

  @override
  String get loading => 'Wird geladen …';

  @override
  String get pending => 'Ausstehend';

  @override
  String get extracting => 'Wird ausgelesen';

  @override
  String get processing => 'Wird verarbeitet';

  @override
  String get summarizing => 'Wird zusammengefasst';

  @override
  String get generatingQuestions => 'Fragen werden erstellt';

  @override
  String get generatingFlashcards => 'Karteikarten werden erstellt';

  @override
  String get contentLibrary => 'Bibliothek';

  @override
  String get sortOrder => 'Sortierung';

  @override
  String get sortBy => 'Sortieren nach';

  @override
  String get allStatuses => 'Jeder Status';

  @override
  String get sourceDeleted => 'Quelle gelöscht';

  @override
  String get alsoDeleteQuestions => 'Auch Fragen aus dieser Quelle löschen';

  @override
  String get reprocess => 'Neu verarbeiten';

  @override
  String get sourceProcessingInterrupted =>
      'Die Verarbeitung wurde durch einen App-Neustart unterbrochen. Verarbeite diese Quelle erneut, um fortzufahren.';

  @override
  String sourcesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Quellen',
      one: '1 Quelle',
    );
    return '$_temp0';
  }

  @override
  String get sourceNotFound => 'Quelle nicht gefunden';

  @override
  String get errorLoadingSource =>
      'Beim Laden der Quelle ist ein Fehler aufgetreten. Bitte versuche es erneut.';

  @override
  String errorLoadingSourceWithDetail(String error) {
    return 'Beim Laden der Quelle ist ein Fehler aufgetreten: $error';
  }

  @override
  String get reprocessSource => 'Quelle neu verarbeiten';

  @override
  String get reprocessingWarning =>
      'Beim neuen Verarbeiten werden die erstellten Fragen ersetzt. Fortfahren?';

  @override
  String get reprocessing => 'Wird neu verarbeitet …';

  @override
  String get sourceDetail => 'Details der Quelle';

  @override
  String get status => 'Status';

  @override
  String get subject => 'Fach';

  @override
  String get id => 'ID';

  @override
  String get uploaded => 'Hochgeladen';

  @override
  String get processingFailed => 'Verarbeitung fehlgeschlagen';

  @override
  String get topicClassification => 'Thema zuordnen';

  @override
  String get notYetClassified => 'Noch nicht zugeordnet';

  @override
  String get classifyNow => 'Jetzt zuordnen';

  @override
  String get summarySection => 'Zusammenfassung';

  @override
  String get noSummaryAvailable => 'Keine Zusammenfassung vorhanden';

  @override
  String get studyGuideSection => 'Lernhilfe';

  @override
  String get noStudyGuideYet => 'Noch keine Lernhilfe.';

  @override
  String get generateStudyGuide => 'Lernhilfe erstellen';

  @override
  String get regenerateStudyGuide => 'Lernhilfe neu erstellen';

  @override
  String get studyGuideGenerating => 'Lernhilfe wird erstellt …';

  @override
  String get studyGuideReady => 'Lernhilfe fertig';

  @override
  String get studyGuideGenerationFailed =>
      'Lernhilfe konnte nicht erstellt werden. Bitte versuche es erneut.';

  @override
  String get studyGuideNoContent =>
      'Aus dieser Quelle wurde noch kein Text ausgelesen, deshalb ist keine Lernhilfe möglich.';

  @override
  String get conceptMapSection => 'Begriffskarte';

  @override
  String get noConceptMapYet => 'Noch keine Begriffskarte.';

  @override
  String get generateConceptMap => 'Begriffskarte erstellen';

  @override
  String get regenerateConceptMap => 'Begriffskarte neu erstellen';

  @override
  String get conceptMapGenerating => 'Begriffskarte wird erstellt…';

  @override
  String get conceptMapReady => 'Begriffskarte fertig';

  @override
  String get conceptMapGenerationFailed =>
      'Die Begriffskarte konnte nicht erstellt werden. Bitte versuche es erneut.';

  @override
  String get conceptMapNoContent =>
      'Diese Quelle hat noch keinen extrahierten Text, daher kann keine Begriffskarte erstellt werden.';

  @override
  String get extractedText => 'Ausgelesener Text';

  @override
  String extractedTextCount(int count) {
    return 'Ausgelesener Text ($count)';
  }

  @override
  String get searchInText => 'Im Text suchen';

  @override
  String get noSearchMatches => 'Keine Treffer in dieser Quelle';

  @override
  String get noExtractedText => 'Kein ausgelesener Text vorhanden';

  @override
  String sourceContentCount(int count) {
    return 'Inhalt der Quelle ($count)';
  }

  @override
  String get noChunksAvailable => 'Kein gegliederter Inhalt für diese Quelle';

  @override
  String unreadableChunks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count gespeicherte Abschnitte waren nicht lesbar',
      one: '1 gespeicherter Abschnitt war nicht lesbar',
    );
    return '$_temp0';
  }

  @override
  String chunkLabel(int number) {
    return 'Abschnitt $number';
  }

  @override
  String sourcePage(int page) {
    return 'S. $page';
  }

  @override
  String sourcePageRange(int start, int end) {
    return 'S. $start-$end';
  }

  @override
  String figuresCount(int count) {
    return 'Abbildungen ($count)';
  }

  @override
  String figureLabel(int number) {
    return 'Abbildung $number';
  }

  @override
  String figurePageReference(int page) {
    return 'S. $page';
  }

  @override
  String get figureImageUnavailable => 'Bild nicht verfügbar';

  @override
  String get generatedQuestions => 'Erstellte Fragen';

  @override
  String generatedQuestionsCount(int count) {
    return 'Erstellte Fragen ($count)';
  }

  @override
  String get noQuestionsFromSource => 'Keine Fragen aus dieser Quelle';

  @override
  String get difficulty => 'Schwierigkeit';

  @override
  String get edit => 'Bearbeiten';

  @override
  String get aiGenerated => 'Von KI erstellt';

  @override
  String get needsReview => 'Zu prüfen';

  @override
  String get approve => 'Freigeben';

  @override
  String get questionApproved => 'Frage freigegeben';

  @override
  String get lessonApproved => 'Lektion freigegeben';

  @override
  String get aiGeneratedUnverified => 'Von KI erstellt · noch nicht geprüft';

  @override
  String get manual => 'Manuell';

  @override
  String get sources => 'Quellen';

  @override
  String get viewSources => 'Quellen ansehen';

  @override
  String get noSourcesForSubject => 'Keine Quellen für dieses Fach';

  @override
  String get remainingWorkload => 'Noch zu lernen';

  @override
  String get explanation => 'Erklärung';

  @override
  String sourcesCountLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Quellen',
      one: '1 Quelle',
    );
    return '$_temp0';
  }

  @override
  String get difficultyDistribution => 'Verteilung der Schwierigkeit';

  @override
  String get difficultyDistributionHint =>
      'Lege fest, wie viele leichte, mittlere und schwere Fragen du möchtest. Bei 0 überall wird ausgewogen zufällig gewählt.';

  @override
  String get easyQuestions => 'Leicht';

  @override
  String get mediumQuestions => 'Mittel';

  @override
  String get hardQuestions => 'Schwer';

  @override
  String get totalSelected => 'Gewählt insgesamt';

  @override
  String get practiceAction => 'Üben';

  @override
  String get viewDetailsAction => 'Details ansehen';

  @override
  String mentorScheduleTopic(String topicTitle) {
    return 'Thema: $topicTitle';
  }

  @override
  String mentorContextLateNightWarning(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Sitzungen nach 22 Uhr begonnen',
      one: '1 Sitzung nach 22 Uhr begonnen',
    );
    return 'WARNUNG: $_temp0 (Lernen spät in der Nacht)';
  }

  @override
  String get avgTimePerQuestion => 'Ø Zeit pro Frage';

  @override
  String examResultsSrsImpact(int count) {
    return 'Das Ergebnis beeinflusst die Wiederholungen von $count Fragen.';
  }

  @override
  String get questionsAtAGlance => 'Fragen auf einen Blick';

  @override
  String get noExamHistory => 'Noch keine früheren Prüfungen';

  @override
  String get examHistory => 'Frühere Prüfungen';

  @override
  String durationMinutesSeconds(int minutes, int seconds) {
    return '$minutes Min. $seconds Sek.';
  }

  @override
  String get viewPastExamResults => 'Frühere Prüfungsergebnisse ansehen';

  @override
  String get mentorContextHeader => 'Aktueller Stand des Lernenden:';

  @override
  String mentorContextTotalAttempts(int count) {
    return 'Versuche insgesamt: $count';
  }

  @override
  String mentorContextCorrectAttempts(int count) {
    return 'Richtige Versuche: $count';
  }

  @override
  String mentorContextAccuracy(String percent) {
    return 'Genauigkeit: $percent %';
  }

  @override
  String mentorContextTopicsStudied(int count) {
    return 'Gelernte Themen: $count';
  }

  @override
  String mentorContextWeeklyActivity(int count) {
    return 'Aktivität diese Woche: $count Versuche';
  }

  @override
  String mentorContextTotalStudyTime(String hours) {
    return 'Lernzeit insgesamt: $hours Stunden';
  }

  @override
  String mentorContextPlanPhase(int currentDay, int totalDays) {
    return 'Plan vorhanden: aktuelle Phase (Tag $currentDay von $totalDays)';
  }

  @override
  String mentorContextPlanAdherence(String percent) {
    return 'Plantreue: $percent';
  }

  @override
  String mentorContextLowAdherence(int count) {
    return 'Seit $count Tagen in Folge geringe Plantreue';
  }

  @override
  String mentorContextDaysSinceActivity(int count) {
    return 'Tage seit der letzten Aktivität: $count';
  }

  @override
  String mentorContextWelcomeBack(int count) {
    return 'WICHTIG: Der Lernende kommt nach $count Tagen Pause zurück. Begrüße ihn herzlich und schlage konkrete Schritte zum Aufholen vor.';
  }

  @override
  String mentorContextActiveRoadmaps(int count) {
    return 'Aktive Roadmaps: $count';
  }

  @override
  String mentorContextRoadmapProgress(String goal, int completed, int total) {
    return '$goal: $completed/$total Meilensteine erreicht';
  }

  @override
  String mentorContextNextMilestone(String title, String dueDate) {
    return 'Nächster Meilenstein: „$title“ fällig am $dueDate';
  }

  @override
  String mentorContextPendingActions(int count) {
    return 'Offene Aktionen, die auf eine Entscheidung warten: $count';
  }

  @override
  String mentorContextPendingActionItem(String type, String topic) {
    return '$type: $topic';
  }

  @override
  String mentorContextUpcomingLessons(int count) {
    return 'Nächste Lektionen (die nächsten $count):';
  }

  @override
  String mentorContextLessonItem(String title, String time, int duration) {
    return '„$title“ um $time ($duration Min.)';
  }

  @override
  String get mentorContextWeakTopics =>
      'Schwache Themen, die Aufmerksamkeit brauchen:';

  @override
  String mentorContextWeakTopicItem(String topic, String accuracy) {
    return '$topic (Genauigkeit: $accuracy %)';
  }

  @override
  String mentorContextStudyTimeToday(int minutes) {
    return 'Lernzeit heute: $minutes Minuten';
  }

  @override
  String mentorContextCapExceeded(int cap, int today) {
    return 'WARNUNG: Tageslimit ($cap Min.) um $today Minuten überschritten';
  }

  @override
  String mentorContextCapRemaining(int cap, int remaining) {
    return 'Tageslimit: $cap Minuten ($remaining Min. übrig)';
  }

  @override
  String mentorContextStreak(int count) {
    return 'Glückwunsch! $count Lerntage in Folge!';
  }

  @override
  String mentorContextStreakGood(int count) {
    return '$count Lerntage in Folge – gut drangeblieben!';
  }

  @override
  String mentorContextStreakAtRisk(int count) {
    return 'Deine Serie von $count Tagen ist in Gefahr – du hast heute noch nicht gelernt. Eine kurze Wiederholung rettet sie.';
  }

  @override
  String mentorContextWellbeing(String fatigueLevel) {
    return 'Eigene Angabe des Lernenden zum Befinden: Müdigkeit $fatigueLevel. Empfiehl eventuell Erholung und ein kleineres Pensum.';
  }

  @override
  String mentorContextSessionsToday(int count) {
    return 'Sitzungen heute: $count';
  }

  @override
  String get createQuestion => 'Frage erstellen';

  @override
  String get questionTextHint => 'Gib den Fragetext ein';

  @override
  String get answerOptions => 'Antwortoptionen';

  @override
  String markOptionCorrect(int number) {
    return 'Option $number als richtig markieren';
  }

  @override
  String get addOption => 'Option hinzufügen';

  @override
  String get correctAnswerLabel => 'Richtige Antwort';

  @override
  String get selectCorrectAnswer => 'Richtige Antwort wählen';

  @override
  String get questionCreated => 'Frage erstellt';

  @override
  String get manageQuestions => 'Fragen verwalten';

  @override
  String get backupContainsSensitiveData =>
      'Diese Sicherung enthält sensible Daten (API-Schlüssel, Modellkonfiguration). Sei vorsichtig, wenn du sie weitergibst.';

  @override
  String get excludeSensitiveData => 'Sensible Daten weglassen';

  @override
  String get includeSensitiveData => 'Sensible Daten einschließen';

  @override
  String get sensitiveDataWillBeExcluded =>
      'Sensible Daten werden weggelassen: API-Schlüssel, Profil, Mentor-Gedächtnis und Chatverlauf fehlen in der Sicherung und werden beim Wiederherstellen nicht zurückgebracht.';

  @override
  String get selectBoxesToRestore => 'Bereiche zum Wiederherstellen wählen';

  @override
  String get selectAll => 'Alle wählen';

  @override
  String get deselectAll => 'Auswahl aufheben';

  @override
  String get selectedBoxesWillBeOverwritten =>
      'Gewählte Bereiche werden vollständig überschrieben.';

  @override
  String get restoreKeepsLocalApiEndpoint =>
      'Dein aktueller KI-Anbieter und die Endpunkte bleiben erhalten: Eine Sicherung kann den zu deinem gespeicherten API-Schlüssel gehörenden Anbieter nicht ersetzen.';

  @override
  String get autoBackup => 'Automatische Sicherung';

  @override
  String get autoBackupDescription => 'Automatische Sicherungen planen';

  @override
  String get backupIntervalDaily => 'Täglich';

  @override
  String get backupIntervalWeekly => 'Wöchentlich';

  @override
  String get backupIntervalNever => 'Nie';

  @override
  String get lastBackup => 'Letzte Sicherung';

  @override
  String aiTaskFailedNotification(String feature) {
    return 'KI-Aufgabe fehlgeschlagen: $feature';
  }

  @override
  String aiTaskFailedBody(String feature, String error) {
    return 'Aufgabe „$feature“ fehlgeschlagen. $error';
  }

  @override
  String get questionBankLink => 'Fragensammlung';

  @override
  String get overwriteRestore => 'Alles überschreiben';

  @override
  String get mergeRestore => 'Zusammenführen (Vorhandenes überspringen)';

  @override
  String get backupCompleted => 'Sicherung automatisch erstellt';

  @override
  String get viewInSettings => 'Einstellungen öffnen';

  @override
  String get phaseGreeting => 'Begrüßung';

  @override
  String get phaseTeaching => 'Unterricht';

  @override
  String get phaseExercise => 'Übung';

  @override
  String get phaseFeedback => 'Feedback';

  @override
  String get phaseAdaptiveReview => 'Angepasste Wiederholung';

  @override
  String get phaseClosing => 'Abschluss';

  @override
  String examSessionTitle(String mode, String subject) {
    return '$mode – $subject';
  }

  @override
  String get signOutComplete => 'Abmelden – Fertig';

  @override
  String importFailedWithError(String error) {
    return 'Import fehlgeschlagen: $error';
  }

  @override
  String legacyApiKeysNotPreserved(String error) {
    return 'Die Sicherung wurde wiederhergestellt, aber ihre alten API-Schlüssel konnten nicht gespeichert werden: $error';
  }

  @override
  String get scheduleTimeInPast => 'Wähle eine Uhrzeit in der Zukunft.';

  @override
  String scheduleTimeLabel(String time) {
    return 'Zeit: $time';
  }

  @override
  String scheduleDurationLabel(String duration) {
    return 'Dauer: $duration';
  }

  @override
  String recordCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Einträge',
      one: '1 Eintrag',
    );
    return '$_temp0';
  }

  @override
  String get couldNotEvaluateAnswer => 'Antwort konnte nicht bewertet werden.';

  @override
  String couldNotEvaluateAnswerWithError(String error) {
    return 'Antwort konnte nicht bewertet werden: $error';
  }

  @override
  String tutorImageAnalysisUserPrompt(String imageData) {
    return 'Der Lernende hat eine handschriftliche Arbeit oder ein Bild abgegeben. Analysiere es und gib Feedback: Benenne Fehler und schlage Verbesserungen vor.\n\n$imageData';
  }

  @override
  String get tutorImageAnalysisSystemPrompt =>
      'Der Lernende hat diese Arbeit abgegeben. Analysiere sie und gib Feedback.';

  @override
  String dependenciesTitle(String topic) {
    return '$topic — Abhängigkeiten';
  }

  @override
  String get prerequisites => 'Voraussetzungen';

  @override
  String get noTopicsForPrerequisites =>
      'Keine anderen Themen als Voraussetzung verfügbar.';

  @override
  String get noDescription => 'Keine Beschreibung';

  @override
  String masteryThreshold(String percent) {
    return 'Nötiges Können: $percent %';
  }

  @override
  String get requiredTopic => 'Pflichtthema';

  @override
  String get requiredTopicOn => 'Dieses Thema muss gemeistert werden';

  @override
  String get requiredTopicOff => 'Wahlthema – kann übersprungen werden';

  @override
  String syllabusWeight(String weight) {
    return 'Gewicht im Lehrplan: $weight';
  }

  @override
  String get parentTopic => 'Übergeordnetes Thema';

  @override
  String get rootTopic => 'Keines (oberste Ebene)';

  @override
  String sortOrderValue(int order) {
    return 'Reihenfolge: $order';
  }

  @override
  String topicCreated(String title) {
    return 'Thema „$title“ erstellt';
  }

  @override
  String topicCreateFailed(String error) {
    return 'Thema konnte nicht erstellt werden: $error';
  }

  @override
  String get editTopicTitle => 'Thema bearbeiten';

  @override
  String topicUpdated(String title) {
    return 'Thema „$title“ geändert';
  }

  @override
  String topicUpdateFailed(String error) {
    return 'Thema konnte nicht geändert werden: $error';
  }

  @override
  String get dependenciesUpdated => 'Abhängigkeiten geändert';

  @override
  String dependenciesUpdateFailed(String error) {
    return 'Abhängigkeiten konnten nicht geändert werden: $error';
  }

  @override
  String get dependencyCycleBlocked =>
      'Speichern nicht möglich: Die Themen würden im Kreis voneinander abhängen.';

  @override
  String prerequisiteCycleHidden(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count Themen sind ausgeblendet, weil sie schon von diesem Thema abhängen.',
      one: '1 Thema ist ausgeblendet, weil es schon von diesem Thema abhängt.',
    );
    return '$_temp0';
  }

  @override
  String get deleteTopicTitle => 'Thema löschen';

  @override
  String deleteTopicConfirm(String topic) {
    return '„$topic“ löschen? Es wird aus allen Listen mit Abhängigkeiten entfernt.';
  }

  @override
  String get topicDeleted => 'Thema gelöscht';

  @override
  String topicDeleteFailed(String error) {
    return 'Thema konnte nicht gelöscht werden: $error';
  }

  @override
  String get topicTitleLabel => 'Titel des Themas';

  @override
  String get topicTitleHint => 'z. B. Atombau';

  @override
  String get topicDescriptionLabel => 'Beschreibung des Themas';

  @override
  String get topicDescriptionHint => 'Beschreibe, was zum Thema gehört';

  @override
  String get syllabusTextLabel => 'Lehrplantext';

  @override
  String get syllabusTextHint => 'Behandelte Punkte des Lehrplans';

  @override
  String get addTopicTitle => 'Thema hinzufügen';

  @override
  String topicCountTemplate(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Themen',
      one: '1 Thema',
    );
    return '$_temp0';
  }

  @override
  String get dependenciesNav => 'Abhängigkeiten';

  @override
  String prerequisitesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Voraussetzungen',
      one: '1 Voraussetzung',
    );
    return '$_temp0';
  }

  @override
  String downstreamCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Folgethemen',
      one: '1 Folgethema',
    );
    return '$_temp0';
  }

  @override
  String get hasParent => 'Hat ein übergeordnetes Thema';

  @override
  String get addTopicTooltip => 'Thema hinzufügen';

  @override
  String downstreamTopicWarning(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Folgethemen hängen',
      one: '1 Folgethema hängt',
    );
    return '⚠ $_temp0 von diesem Thema ab. Eventuell sind dort Änderungen nötig.';
  }

  @override
  String get prerequisitesNotMet => 'Voraussetzungen nicht erfüllt';

  @override
  String get practicePrerequisites => 'Voraussetzungen üben';

  @override
  String prerequisiteMasteryRequired(String topicNames) {
    return 'Für dieses Thema musst du zuerst können: $topicNames. Möchtest du das zuerst üben?';
  }

  @override
  String get inlinePracticeSubtitle =>
      'Direkt im Fokusmodus üben – beim Üben läuft kein Timer';

  @override
  String get timerOnlyDescription =>
      'Der Timer misst still deine Fokuszeit. Fragen und Übungen findest du im Tab „Üben“.';

  @override
  String get resumeFocusSessionTitle => 'Fokuseinheit fortsetzen?';

  @override
  String get resumeFocusSessionBody =>
      'Eine frühere Fokuseinheit läuft noch. Setze sie fort oder beende sie und behalte die bereits gelernte Zeit.';

  @override
  String get dismissSessionKeepTime => 'Beenden und Zeit behalten';

  @override
  String get generateLessonFromContent =>
      'Lektion aus diesem Material erstellen';

  @override
  String get generateLessonFromContentHint =>
      'Die KI erstellt eine Lektion mit Folien, Übungen und Zusammenfassung';

  @override
  String subjectNoTopics(String subjectName) {
    return '$subjectName hat keine Themen. Füge zuerst Themen hinzu oder lade einen Lehrplan hoch.';
  }

  @override
  String get noActivityShort => '—';

  @override
  String courseNotFound(String courseName) {
    return 'Kurs „$courseName“ nicht gefunden. Lege ihn zuerst im Tab „Fächer“ an oder wähle vorhandene Fächer über mehrere Lehrpläne.';
  }

  @override
  String get planSubjectHint =>
      'Gib den Namen eines vorhandenen Fachs ein, damit der Plan auf dessen Lehrplan beruht';

  @override
  String get chat => 'Chat';

  @override
  String get slides => 'Folien';

  @override
  String get connectionHealth => 'Verbindungsstatus';

  @override
  String get notTested => 'Nicht getestet';

  @override
  String get mentorMessageFailed =>
      'Deine Nachricht konnte nicht gesendet werden.';

  @override
  String get messageFailedRetry =>
      'Nachricht nicht gesendet. Tippe, um es erneut zu versuchen.';

  @override
  String get share => 'Teilen';

  @override
  String get shareFailed => 'Ergebnis konnte nicht geteilt werden.';

  @override
  String backupShareText(String date) {
    return 'StudyKing-Sicherung — $date';
  }

  @override
  String get backupNow => 'Jetzt sichern';

  @override
  String get shareLastBackup => 'Letzte Sicherung teilen';

  @override
  String get exportReports => 'Berichte exportieren';

  @override
  String get readAloud => 'Vorlesen';

  @override
  String get uploadFile => 'Datei hochladen';

  @override
  String get fileAttached => 'Datei angehängt';

  @override
  String get recordingComplete => 'Aufnahme fertig';

  @override
  String get recordingInProgress => 'Aufnahme läuft';

  @override
  String get startRecording => 'Aufnahme starten';

  @override
  String lessonSystemPrompt(String localeName) {
    return 'Du bist eine KI für Lektionspläne. Erstelle Lerninhalte auf Deutsch ($localeName). Deine Antwort muss gültiges JSON sein.';
  }

  @override
  String lessonBuildPrompt(String topicTitle, String localeName) {
    return 'Erstelle einen strukturierten Lektionsplan für das Thema „$topicTitle“. Er soll Folien (Kernbegriffe), Beispiele, Übungen und eine Zusammenfassung enthalten. Antworte auf Deutsch ($localeName). Formatiere die Antwort als JSON-Array aus Blöcken mit den Feldern \"type\" (slide, text, example, exercise, quiz, summary) und \"content\". Quizblöcke enthalten außerdem \"answerKey\" (die richtige Antwort, \"||\" zwischen Alternativen) und \"options\" (ein JSON-Array der Auswahltexte; bei offenen Fragen weglassen oder leer lassen).';
  }

  @override
  String lessonBuildPromptFromSource(
    String sourceContent,
    String topicTitle,
    String localeName,
  ) {
    return 'Erstelle aus dem folgenden Quellmaterial eine strukturierte Lektion:\n\n$sourceContent\n\nThema: $topicTitle\nErstelle Folien, Beispiele, Übungen und eine Zusammenfassung. Antworte auf Deutsch ($localeName) als JSON-Array aus Blöcken.';
  }

  @override
  String get mentorCheckIn => 'Nachfrage vom Mentor';

  @override
  String get nextUp => 'Als Nächstes';

  @override
  String get scheduledLesson => 'Geplante Lektion';

  @override
  String upcomingLessonsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count geplante Lektionen',
      one: '1 geplante Lektion',
    );
    return '$_temp0';
  }

  @override
  String reviewsDueCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Wiederholungen fällig',
      one: '1 Wiederholung fällig',
    );
    return '$_temp0';
  }

  @override
  String get dueForReviewSubtitle => 'Zum verteilten Wiederholen fällig';

  @override
  String weakTopicsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count schwache Themen',
      one: '1 schwaches Thema',
    );
    return '$_temp0';
  }

  @override
  String get practiceWeakAreas => 'Schwächen üben';

  @override
  String lessonsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '~$count Lektionen',
      one: '~$count Lektion',
    );
    return '$_temp0';
  }

  @override
  String topicsNeedAttention(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Themen brauchen Aufmerksamkeit',
      one: '1 Thema braucht Aufmerksamkeit',
    );
    return '$_temp0';
  }

  @override
  String get stopRecording => 'Aufnahme beenden';

  @override
  String get incorrectAnswer => 'Falsche Antwort';

  @override
  String get answerSubmittedForReview => 'Antwort zur Prüfung abgegeben';

  @override
  String get loadingWithEllipsis => 'Wird geladen …';

  @override
  String get whileYouWereAway => '--- Während du weg warst ---';

  @override
  String get endOfPendingMessages => '--- Ende der wartenden Nachrichten ---';

  @override
  String get lessonPractice => 'Übung zur Lektion';

  @override
  String lessonPracticeWithTopic(String topic) {
    return 'Übung zur Lektion: $topic';
  }

  @override
  String pageIndicator(int current, int total) {
    return '$current / $total';
  }

  @override
  String get mentorMessages => 'Nachrichten vom Mentor';

  @override
  String get readyToContinueLearning => 'Bereit weiterzulernen?';

  @override
  String get graphCanvas => 'Zeichenfläche für Graphen';

  @override
  String get drawYourGraphHere => 'Zeichne hier deinen Graphen';

  @override
  String strokesCountPoints(int strokes, int points) {
    return '$strokes Striche, $points Punkte';
  }

  @override
  String get toolFreehand => 'Freihand';

  @override
  String get toolLine => 'Linie';

  @override
  String get toolRectangle => 'Rechteck';

  @override
  String get toolCircle => 'Kreis';

  @override
  String get toolText => 'Text';

  @override
  String get toolPlotPoint => 'Punkt setzen';

  @override
  String get toolEraser => 'Radierer';

  @override
  String get unableToDisplayEvaluation =>
      'Bewertung kann nicht angezeigt werden';

  @override
  String get micPermissionDenied =>
      'Zugriff aufs Mikrofon verweigert. Erlaube ihn in den Einstellungen, um die Spracheingabe zu nutzen.';

  @override
  String get focusTimerLabel => '(Fokus)';

  @override
  String get voiceListeningHint => 'Ich höre zu. Sprich jetzt.';

  @override
  String get boldText => 'Fetter Text';

  @override
  String get boldTextDescription =>
      'Überall in der App fette Schrift verwenden';

  @override
  String get voiceInputNotAvailable => 'Spracheingabe nicht verfügbar';

  @override
  String get microphonePermissionRequired => 'Mikrofonberechtigung nötig';

  @override
  String get showOnboardingTour => 'Einführung zeigen';

  @override
  String get saveOnly => 'Nur speichern';

  @override
  String get saveAndAddAnother => 'Speichern und weitere hinzufügen';

  @override
  String get proceedAnyway => 'Trotzdem weiter';

  @override
  String get modelCapabilityWarningTitle => 'Hinweis zum Modell';

  @override
  String get modelCapabilityWarningBody =>
      'Dein Modell kann Bilder oder Audio vielleicht nicht auswerten. Trotzdem weiter?';

  @override
  String get ocrEngineMode => 'Texterkennung (OCR)';

  @override
  String get ocrEngineModeDescription =>
      'So werden gescannte Bilder und PDFs verarbeitet. „Schnell“ liest auf dem Gerät (offline, sofort). „Genau“ verwendet das KI-Modell. „Gemischt“ liest zuerst auf dem Gerät und nimmt die KI nur, wenn das Ergebnis unsicher ist.';

  @override
  String get ocrModeFast => 'Schnell (auf dem Gerät)';

  @override
  String get ocrModeAccurate => 'Genau (KI)';

  @override
  String get ocrModeHybrid => 'Gemischt (empfohlen)';

  @override
  String processingElapsed(int seconds) {
    return 'Wird verarbeitet … seit $seconds Sek.';
  }

  @override
  String progressStageLabel(int current, int total) {
    return 'Schritt $current von $total';
  }

  @override
  String get practiceAllQuestions => 'Alle Fragen üben';

  @override
  String get noQuestionsToPractice => 'Keine Fragen zum Üben';

  @override
  String get questionsWithoutTopicWarning =>
      'Diese Fragen gehören zu keinem Thema. Ordne ein Thema zu oder ändere das Thema der Quelle, um gezielt danach zu üben.';

  @override
  String get keepOldQuestionsLabel => 'Alte Fragen behalten';

  @override
  String get keepOldQuestionsHint =>
      'Alte Fragen bleiben neben den neuen erhalten';

  @override
  String get postUploadGuidance =>
      'Die erstellten Fragen kannst du jetzt im Tab „Üben“ üben!';

  @override
  String get uploadInProgressTitle => 'Upload läuft';

  @override
  String get uploadInProgressBody =>
      'Ein Upload läuft noch. Abbrechen und zurückgehen?';

  @override
  String get selected => 'gewählt';

  @override
  String get syllabusUploadToggle => 'Als Lehrplan hochladen';

  @override
  String get syllabusUploadToggleHint =>
      'Kennzeichnet den Upload als Lehrplan, um daraus gegliederte Themen zu erstellen';

  @override
  String get curriculumTopicsAvailable => 'Lehrplanthemen verfügbar';

  @override
  String noCurriculumTopicsFor(String name) {
    return 'Keine Lehrplanthemen für „$name“ gefunden. Du kannst Themen selbst hinzufügen.';
  }

  @override
  String get failedToLoadTopics => 'Themen konnten nicht geladen werden';

  @override
  String get undoSkippedSourceExists =>
      'Nicht rückgängig gemacht: Diese Quelle gibt es schon wieder.';

  @override
  String get backupProvider => 'Ersatzanbieter';

  @override
  String get backupProviderDescription =>
      'Zweiter KI-Anbieter für Ausfälle (optional)';

  @override
  String get backupApiKey => 'API-Schlüssel des Ersatzanbieters';

  @override
  String get jevTopicClassification => 'Dokumente mit Jev vorbereiten';

  @override
  String get jevApiKey => 'TypeSafe-API-Schlüssel (optional)';

  @override
  String get jevApiKeyDescription =>
      'Mit einem Schlüssel werden ausgelesener Text und Themennamen an TypeSafe gesendet, um Themen zuzuordnen, Standardtext zu erkennen und Abschnittsgrenzen beim Import über den Mentor zu prüfen. Unsichere Fälle und Fehler übernimmt dein LLM. Lösche den Schlüssel, um Jev abzuschalten.';

  @override
  String get backupApiKeyDescription => 'API-Schlüssel für den Ersatzanbieter';

  @override
  String get backupBaseUrl => 'Basis-URL des Ersatzanbieters';

  @override
  String get backupModel => 'Ersatzmodell';

  @override
  String get backupModelHint => 'z. B. gpt-4o-mini';

  @override
  String get backupModelDescription => 'Modell-ID beim Ersatzanbieter';

  @override
  String providerTimedOut(String providerName) {
    return 'Zeitüberschreitung bei $providerName. Bitte versuche es erneut.';
  }

  @override
  String providerConnectionFailed(String providerName) {
    return 'Verbindung zu $providerName fehlgeschlagen. Bitte prüfe dein Netzwerk und den API-Schlüssel.';
  }

  @override
  String get responseInterrupted =>
      'Antwort unterbrochen. Bitte versuche es erneut.';

  @override
  String get providerFailoverNotice =>
      'Der erste KI-Anbieter ist ausgefallen, diese Antwort kam vom Ersatzanbieter.';

  @override
  String get whatIsApiKey => 'Was ist ein API-Schlüssel?';

  @override
  String get whatIsApiKeyDescription =>
      'Mit einem API-Schlüssel kann StudyKing KI-Dienste nutzen, etwa um Fragen zu erstellen oder zu unterrichten. Anbieter wie OpenRouter oder OpenAI geben ihn kostenlos aus, oder du verwendest mit Ollama ein lokales Modell.';

  @override
  String get statsAppearAfterLearning =>
      'Hier siehst du deine Werte, sobald du lernst!';

  @override
  String get topicsCreatedTitle => 'Themen erstellt';

  @override
  String get topicsCreatedDescription =>
      'Die Themen wurden automatisch aus unserem Standardlehrplan erstellt. Du kannst sie jederzeit ansehen und bearbeiten.';

  @override
  String get reviewAndEdit => 'Ansehen & bearbeiten';

  @override
  String topicSubtopicsCount(int count) {
    return '$count Unterthemen';
  }

  @override
  String get configureApiKey => 'API-Schlüssel einrichten';

  @override
  String get recommended => 'Empfohlen';

  @override
  String get openRouterSetupGuide =>
      'openrouter.ai/keys öffnen → Konto erstellen → API-Schlüssel kopieren → hier einfügen';

  @override
  String get ollamaSetupGuide =>
      'Ollama von ollama.ai laden → lokal starten → Standard-URL verwenden';

  @override
  String get openAiSetupGuide =>
      'platform.openai.com/api-keys öffnen → neuen Schlüssel erstellen → hierher kopieren';

  @override
  String get openCodeGoSetupGuide =>
      'Öffne opencode.ai/console → Go abonnieren → API-Schlüssel kopieren → hier einfügen';

  @override
  String get openCodeGoApiKeyDescription =>
      'Wird an OpenCode Go gesendet. Deinen Schlüssel erhältst du unter https://opencode.ai/console';

  @override
  String get firstPracticeBanner =>
      'Zum ersten Mal beim Üben? Die Schnellübung ist ein guter Anfang!';

  @override
  String get recommendedForBeginners => 'Für den Anfang empfohlen';

  @override
  String get letsCreatePlanTitle => 'Erstellen wir deinen Lernplan!';

  @override
  String get letsCreatePlanDesc =>
      'Sag mir, was du lernen möchtest und wie lange. Ich erstelle einen Plan für dich.';

  @override
  String get quickPlan => 'Schneller Plan';

  @override
  String get startPracticing => 'Jetzt üben';

  @override
  String get setupCompleteTitle => 'Alles eingerichtet!';

  @override
  String get setupCompleteDesc =>
      'Du kannst loslegen. Das kannst du als Nächstes tun:';

  @override
  String get suggestedNextActions => 'Vorschläge für den nächsten Schritt';

  @override
  String providerSetupGuide(String providerName) {
    return 'So startest du mit $providerName:';
  }

  @override
  String get curriculumBasedTopics =>
      'Diese Themen beruhen auf unserem Standardlehrplan. Du kannst sie jederzeit bearbeiten.';

  @override
  String get pleaseWait => 'Bitte warten …';

  @override
  String get difficultyRandomDistribution =>
      'Die Schwierigkeit der Fragen wird zufällig gemischt';

  @override
  String questionsRemainingCount(String count) {
    return 'Übrig: $count';
  }

  @override
  String get profileDeleted => 'Profil gelöscht';

  @override
  String get restartRequiredTitle => 'Neustart erforderlich';

  @override
  String get restartRequiredBody =>
      'Ihre Kontodaten wurden gelöscht. Schließen und öffnen Sie StudyKing erneut, um fortzufahren.';

  @override
  String get closeApp => 'App schließen';

  @override
  String get restoreBackupPassword => 'Passwort der Sicherung';

  @override
  String get backupEncryptionPassword =>
      'Passwort zum Verschlüsseln (optional)';

  @override
  String get backupEncryptionPasswordHint =>
      'Leer lassen für keine Verschlüsselung';

  @override
  String get backupPasswordConfirm => 'Passwort bestätigen';

  @override
  String get backupPasswordMismatch => 'Die Passwörter stimmen nicht überein';

  @override
  String backupPasswordTooShort(int minLength) {
    return 'Verwende mindestens $minLength Zeichen';
  }

  @override
  String get showPassword => 'Passwort zeigen';

  @override
  String get hidePassword => 'Passwort verbergen';

  @override
  String get backupUnavailableOnWeb =>
      'Sichern und Wiederherstellen geht nicht in der Web-App. Nutze die App für Handy oder Computer.';

  @override
  String get practiceTheseTopics => 'Diese Themen üben';

  @override
  String get practiceLessonBlocks => 'Lektionsblöcke üben';

  @override
  String get tutorInitFailedGeneric =>
      'Tutor konnte nicht gestartet werden. Prüfe deine API-Konfiguration in den Einstellungen und versuche es erneut.';

  @override
  String get mentorInitFailedGeneric =>
      'Mentor konnte nicht gestartet werden. Prüfe deine API-Konfiguration in den Einstellungen und versuche es erneut.';

  @override
  String get tagline => 'Lernbegleiter mit KI';

  @override
  String get preparingTutorLesson => 'Deine Lektion wird vorbereitet …';

  @override
  String get mentorStartPracticing =>
      'Starte eine Übung, um deine Werte zu sehen!';

  @override
  String get mentorNoPracticeData =>
      'Noch keine Übungsdaten – übe los, um persönliche Auswertungen freizuschalten!';

  @override
  String get mentorNoPracticeDataShort => 'Noch keine Übungsdaten.';

  @override
  String get mentorHelpTitle => 'Was ich kann';

  @override
  String get mentorCapabilitiesIntro =>
      'Ich bin dein Lernassistent mit KI. Dabei kann ich dir helfen:';

  @override
  String get mentorCapabilityProgress =>
      'Lernfortschritt und Genauigkeit ansehen';

  @override
  String get mentorCapabilitySchedule => 'Lektionen planen und verschieben';

  @override
  String get mentorCapabilityPlan =>
      'Langfristige Lernpläne und Roadmaps erstellen';

  @override
  String get mentorCapabilityMotivate => 'Dich motivieren und auf Kurs halten';

  @override
  String get mentorCapabilityTopics => 'Dir helfen, das Nächste auszuwählen';

  @override
  String get mentorCapabilityNudge => 'An Lernen und Pausen erinnern';

  @override
  String get mentorCapabilityProgressShort => 'Fortschritt';

  @override
  String get mentorHelpScheduleHint => 'Hilf mir, eine Lernzeit zu planen';

  @override
  String get mentorHelpTopicsHint => 'Was soll ich als Nächstes lernen?';

  @override
  String get srSectionTitle => 'Verteiltes Lernen';

  @override
  String get srMinInterval => 'Kürzester Abstand';

  @override
  String get srMaxInterval => 'Längster Abstand';

  @override
  String get srDailyReviewLimit => 'Wiederholungen pro Tag';

  @override
  String get selectModelWarning => 'Bitte wähle vor dem Speichern ein Modell.';

  @override
  String get providerChangedTitle => 'Anbieter gewechselt';

  @override
  String get providerChangedBody =>
      'Beim Wechsel des Anbieters wird das gewählte Modell zurückgesetzt und der für den neuen Anbieter gespeicherte API-Schlüssel verwendet.';

  @override
  String get practiceQuestions => 'Fragen üben';

  @override
  String get startLesson => 'Lektion starten';

  @override
  String get feedbackSectionTitle => 'War das hilfreich?';

  @override
  String get feedbackThumbsUp => 'Ja, hilfreich';

  @override
  String get feedbackThumbsDown => 'Nein, nicht hilfreich';

  @override
  String get feedbackStarRatingLabel => 'Qualität bewerten';

  @override
  String get feedbackCommentHint => 'Kommentar hinzufügen (optional)';

  @override
  String get feedbackReportIncorrect => 'Falschen Inhalt melden';

  @override
  String get feedbackReportIncorrectHint =>
      'Markiere diese Erklärung oder diesen Inhalt als falsch, damit wir ihn prüfen können.';

  @override
  String get feedbackSubmit => 'Feedback senden';

  @override
  String get feedbackThanks => 'Danke für dein Feedback!';

  @override
  String get feedbackReportedBadge => 'Gemeldet';

  @override
  String get feedbackTargetExplanation => 'Erklärung';

  @override
  String get feedbackTargetLesson => 'Lektion';

  @override
  String get feedbackTargetContent => 'Inhalt';

  @override
  String get lessonsNeedingReviewTitle => 'Lektionen zur Prüfung';

  @override
  String get lessonsNeedingReviewEmpty =>
      'Keine Lektionen zur Prüfung markiert';

  @override
  String get mentorReportedFeedbackHeading => 'Gemeldete KI-Inhalte';

  @override
  String get mentorReportedFeedbackSubtitle =>
      'Lernende haben diese Erklärungen oder Lektionen als falsch markiert. Bitte prüfen und nachgehen.';

  @override
  String get mentorReportedFeedbackNone => 'Noch keine gemeldeten Inhalte.';

  @override
  String get lessonsToMasteryTitle => 'Lektionen bis zum Können';

  @override
  String remainingLessonsToMastery(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Noch $count Lektionen bis zum Ziel',
      one: 'Noch 1 Lektion bis zum Ziel',
      zero: 'Keine Lektion mehr bis zum Ziel',
    );
    return '$_temp0';
  }

  @override
  String get masteryProgress => 'Fortschritt beim Können';

  @override
  String lessonsRange(int min, int max) {
    return '~$min-$max Lektionen';
  }

  @override
  String get lessonPaceAssumed =>
      'Mit üblichem Tempo gerechnet – übe mehr für eine persönliche Schätzung';

  @override
  String get activeStudyPlan => 'Aktiver Lernplan';

  @override
  String get switchStudyPlan => 'Lernplan wechseln';

  @override
  String get planName => 'Name des Plans';

  @override
  String get newStudyPlan => 'Neuer Lernplan';

  @override
  String get deleteStudyPlan => 'Lernplan löschen';

  @override
  String get confirmDeleteStudyPlan =>
      'Diesen Lernplan löschen? Das lässt sich nicht rückgängig machen.';

  @override
  String get noStudyPlanSelected => 'Kein Lernplan gewählt';

  @override
  String get uploadPhotoOfWork => 'Foto deiner Arbeit hochladen';

  @override
  String get describeYourGraphAnswer => 'Beschreibe deine Diagrammantwort …';

  @override
  String get interpretingImage => 'Bild wird gelesen …';

  @override
  String get visionInterpretationFailed =>
      'Bild konnte nicht gelesen werden. Versuche es erneut oder gib deine Antwort ein.';

  @override
  String get visionUnavailable =>
      'Bilderkennung nicht verfügbar. Richte ein KI-Modell ein, um sie zu nutzen.';

  @override
  String recognizedFromImage(String text) {
    return 'Aus dem Bild erkannt: $text';
  }

  @override
  String get syllabusAll => 'Alle Lehrpläne';

  @override
  String get syllabusBreakdownTitle => 'Fortschritt nach Lehrplan';

  @override
  String get syllabusCompletion => 'Abschluss';

  @override
  String get syllabusWeakCount => 'Schwache Themen';

  @override
  String syllabusStudyTimeHours(String hours) {
    return 'Lernzeit: $hours h';
  }

  @override
  String get mentorContextSyllabusGoals => 'Ziele des Lehrplans';

  @override
  String get mentorContextActiveSyllabus => 'Aktiver Lehrplan';

  @override
  String get mentorContextNoMaterials =>
      'Es wurde noch kein Lernmaterial hochgeladen. Wenn der Lernende nach einem Kurs fragt, schlage vor, einen Lehrplan hochzuladen oder einen Standardlehrplan zu verwenden.';

  @override
  String tutorSyllabusSwitched(String title) {
    return 'Aktiver Lehrplan: jetzt $title.';
  }

  @override
  String get tutorSyllabusSwitchedAll => 'Alle Lehrpläne werden angezeigt.';

  @override
  String get learningStyleInsightsTitle => 'So lernst du am besten';

  @override
  String get preferredContentLabel => 'Bevorzugte Inhalte';

  @override
  String get optimalSessionLabel => 'Beste Sitzungslänge';

  @override
  String get visualLearnerLabel => 'Lernt visuell';

  @override
  String get yesLabel => 'Ja';

  @override
  String get noLabel => 'Nein';

  @override
  String get highlyEffectiveLabel => 'Sehr wirksam';

  @override
  String malformedRowsSkipped(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count fehlerhafte Zeilen übersprungen',
      one: '1 fehlerhafte Zeile übersprungen',
    );
    return '$_temp0';
  }

  @override
  String duplicateRowsSkipped(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Duplikate übersprungen',
      one: '1 Duplikat übersprungen',
    );
    return '$_temp0';
  }

  @override
  String get detailsLabel => 'Details';

  @override
  String get drawModeLabel => 'Zeichnen';

  @override
  String get textModeLabel => 'Text';

  @override
  String get exitFullScreenTooltip => 'Vollbild verlassen';

  @override
  String get fullScreenTooltip => 'Vollbild';

  @override
  String get slideAnswerCorrect => 'Richtige Antwort in den Folien';

  @override
  String get slideAnswerIncorrect => 'Falsche Antwort in den Folien';

  @override
  String get slideAnswerUngraded =>
      'Die Antwort in den Folien konnte nicht bewertet werden';

  @override
  String get slideGridTooltip => 'Folienübersicht';

  @override
  String slideThumbnailLabel(int number) {
    return 'Folie $number';
  }

  @override
  String get subjectAlreadyInPlan => 'Fach ist schon im Plan';

  @override
  String get subjectAddedToPlan => 'Fach in den Plan aufgenommen';

  @override
  String get noProgressYet => 'Noch kein Fortschritt';

  @override
  String subjectNotPracticedYet(String subjectTitle) {
    return 'Du hast $subjectTitle noch nicht geübt. Lade zuerst Material hoch oder plane eine Lektion.';
  }

  @override
  String moveLessonConfirm(String topicTitle, String oldTime, String newTime) {
    return 'Lektion zu $topicTitle von $oldTime auf $newTime verschieben?\n\nDein Terminplan wird geändert.';
  }

  @override
  String estimatedFinish(String date) {
    return 'Voraussichtlich fertig: $date';
  }

  @override
  String subjectsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Fächer',
      one: '1 Fach',
    );
    return '$_temp0';
  }

  @override
  String get pipelineErrorTimeout =>
      'Zeitüberschreitung beim KI-Dienst. Prüfe deine Internetverbindung oder nimm ein anderes Modell.';

  @override
  String get pipelineErrorRateLimited =>
      'Zu viele Anfragen. Bitte warte einen Moment und versuche es erneut.';

  @override
  String get pipelineErrorInvalidApiKey =>
      'Dein API-Schlüssel ist ungültig oder abgelaufen. Ändere ihn in den Einstellungen.';

  @override
  String get pipelineErrorModelNotFound =>
      'Das gewählte Modell wurde nicht gefunden. Versuche ein anderes.';

  @override
  String get pipelineErrorMalformedResponse =>
      'Die Antwort der KI war fehlerhaft. Verarbeite die Quelle noch einmal.';

  @override
  String get pipelineErrorUnreadableFile =>
      'Diese Datei konnte nicht gelesen werden. Prüfe, ob es ein gültiges PDF oder Dokument ist.';

  @override
  String get pipelineErrorEncryptedFile =>
      'Dieses Dokument ist passwortgeschützt oder verschlüsselt und kann nicht gelesen werden. Entferne das Passwort oder lade eine ungeschützte Kopie hoch.';

  @override
  String get pipelineErrorNoTextFound =>
      'In dieser Datei wurde kein lesbarer Text gefunden. Vielleicht ist sie eingescannt oder enthält nur Bilder.';

  @override
  String get pipelineErrorDuplicate =>
      'Dieser Inhalt wurde schon hochgeladen und nicht noch einmal übernommen.';

  @override
  String pipelineErrorDuplicateTitle(String title) {
    return 'Dieser Inhalt wurde schon als „$title“ hochgeladen und nicht noch einmal übernommen.';
  }

  @override
  String get pipelineErrorUnexpected =>
      'Beim Verarbeiten des Uploads ist etwas schiefgelaufen. Bitte versuche es erneut.';

  @override
  String get pipelineErrorCancelled => 'Verarbeitung abgebrochen.';

  @override
  String get pipelineErrorSyllabusTopicExtractionFailed =>
      'Aus dem Lehrplan konnten keine Themen gelesen werden; es wurden keine erstellt.';

  @override
  String get pipelineErrorSyllabusTopicExtractionSkipped =>
      'Ohne gewähltes Fach wurden keine Lehrplanthemen gelesen; Fragen haben vielleicht kein Thema.';

  @override
  String get pipelineErrorTopicSuggestionFailed =>
      'Für dieses Fach gibt es keine Themen, und aus dem Inhalt ließen sich keine vorschlagen; Fragen haben vielleicht kein Thema.';

  @override
  String get pipelineErrorNoQuestionsGenerated =>
      'Aus diesem Material wurden keine brauchbaren Fragen erzeugt. Bitte versuche es erneut oder wähle ein anderes Generierungsmodell.';

  @override
  String pipelineErrorQuestionGenerationWithoutTopic(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count generierte Fragen wurden ohne Thema gespeichert',
      one: '1 generierte Frage wurde ohne Thema gespeichert',
    );
    return '$_temp0; sie aktualisieren den Themenfortschritt nicht.';
  }

  @override
  String get cancelling => 'Wird abgebrochen …';

  @override
  String get pipelineStageExtracting => 'Text wird ausgelesen …';

  @override
  String get pipelineStageClassifyingTopic => 'Thema wird bestimmt …';

  @override
  String get pipelineStageExtractingSyllabusTopics =>
      'Themen werden aus dem Lehrplan gelesen …';

  @override
  String get pipelineStageSummarizing => 'Zusammenfassung wird erstellt …';

  @override
  String get pipelineStageGeneratingQuestions =>
      'Fragen werden aus dem Inhalt erstellt …';

  @override
  String get pipelineStageValidatingQuestions =>
      'Erstellte Fragen werden geprüft …';

  @override
  String get pipelineStageGeneratingLesson =>
      'Lektion wird aus dem Inhalt erstellt …';

  @override
  String get pipelineStageGeneratingSlideDeck =>
      'Folien werden aus dem Inhalt erstellt …';

  @override
  String get pipelineStageGeneratingFlashcards =>
      'Karteikarten werden aus dem Inhalt erstellt …';

  @override
  String get pipelineStageComplete => 'Verarbeitung abgeschlossen';

  @override
  String get preparationBudget => 'Budget für Vorbereitung';

  @override
  String get preparationBudgetDesc =>
      'Lege fest, wofür in ruhigen Zeiten Tokens ausgegeben werden';

  @override
  String get prepareWhileAway => 'Vorbereiten, während ich weg bin';

  @override
  String get prepareWhileAwayDesc =>
      'Erstellt Lektionen, Fragevarianten und eine Wissensbasis, während du weg bist';

  @override
  String get prepCategoryPdfIngestion => 'PDF → Wissensbasis';

  @override
  String get prepCategoryQuestionVariants => 'Fragensammlung erweitern';

  @override
  String get prepCategoryLessonPrep => 'Lektionen vorbereiten';

  @override
  String get prepCategoryEmbeddings => 'Embeddings';

  @override
  String get prepCategoryBackground => 'Hintergrundaufgaben';

  @override
  String prepCapPercent(int percent) {
    return '$percent %';
  }

  @override
  String prepRemainingTokens(String tokens) {
    return '$tokens übrig';
  }

  @override
  String get prepCategoryCost => 'Kosten der Kategorie';

  @override
  String get prepBudgetDisabled => 'Budget ist aus – Vorbereitungen pausieren';

  @override
  String prepBudgetBarDetail(String cost, String remaining) {
    return '$cost · $remaining Tokens übrig';
  }

  @override
  String prepBudgetLoadError(String error) {
    return 'Dein Vorbereitungsbudget konnte nicht geladen werden: $error';
  }

  @override
  String get prepBudgetOverBudget => 'Über dem Budget';

  @override
  String prepBudgetTotalShare(int percent) {
    return 'Verteilt insgesamt: $percent % des Budgets für Vorbereitung';
  }

  @override
  String get prepQueuedSectionTitle => 'Wartende Vorbereitungen';

  @override
  String get prepDeferredQuietHours => 'Wartet auf das Ende der Ruhezeit';

  @override
  String get prepDeferredSystemLoad => 'Wartet, bis das Gerät abgekühlt ist';

  @override
  String get prepDeferredSubjectDisabled =>
      'Pausiert – Vorbereitung ist für dieses Fach aus';

  @override
  String get prepDeferredBudget =>
      'Pausiert – das Budget dieser Kategorie ist aufgebraucht';

  @override
  String get prepDeferredToolRequested =>
      'Pausiert – das Vorbereitungswerkzeug hat um Aufschub gebeten';

  @override
  String get prepTryNow => 'Jetzt versuchen';

  @override
  String get prepTryNowFailed =>
      'Aufgabe konnte nicht gestartet werden – neuer Versuch folgt automatisch';

  @override
  String get tokenAllocation => 'Verteilung der Tokens';

  @override
  String prepTokensAlloc(String tokens, int percent) {
    return 'Vorbereitung $tokens ($percent %)';
  }

  @override
  String liveTokensAlloc(String tokens, int percent) {
    return 'Live $tokens ($percent %)';
  }

  @override
  String get prepDominant => 'Vorbereitung überwiegt';

  @override
  String get liveDominant => 'Live überwiegt';

  @override
  String get quietHoursDesc =>
      'In dieser Zeit pausieren Vorbereitungen, um das Gerät zu schonen';

  @override
  String get perSubjectPrep => 'Vorbereitung nach Fach';

  @override
  String get perSubjectPrepDesc =>
      'Wähle, welche Fächer in ruhigen Zeiten vorbereitet werden';

  @override
  String get noSubjectsAdded => 'Noch keine Fächer hinzugefügt';

  @override
  String get clearQuietHours => 'Ruhezeit löschen';

  @override
  String get setQuietHours => 'Ruhezeit festlegen';

  @override
  String bulkUploadEnqueued(int count, int total) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Dateien',
      one: '1 Datei',
    );
    return '$_temp0 zur Verarbeitung eingereiht. Insgesamt $total in der Warteschlange.';
  }

  @override
  String get viewQueue => 'Warteschlange ansehen';

  @override
  String get backgroundQueue => 'Warteschlange';

  @override
  String get bulkQueuePersistenceWarning =>
      'Hintergrundaufgaben können gerade nicht gespeichert werden. Wartende Aufgaben gehen bei einem Neustart verloren.';

  @override
  String get clearFinishedJobs => 'Erledigte entfernen';

  @override
  String get removeFile => 'Entfernen';

  @override
  String get flashcards => 'Karteikarten';

  @override
  String get flashcardsDescription => 'Karten aus deinem Material wiederholen';

  @override
  String flashcardDueCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Karten fällig',
      one: '1 Karte fällig',
    );
    return '$_temp0';
  }

  @override
  String get flashcardShowAnswer => 'Antwort zeigen';

  @override
  String get flashcardAgain => 'Noch mal';

  @override
  String get flashcardHard => 'Schwer';

  @override
  String get flashcardGood => 'Gut';

  @override
  String get flashcardEasy => 'Leicht';

  @override
  String studyTimeSaved(String time) {
    return '$time gespeichert';
  }

  @override
  String get checkAgain => 'Erneut prüfen';

  @override
  String get flashcardNoDue =>
      'Gerade sind keine Karteikarten fällig. Lade Material hoch und lass Karteikarten daraus erstellen.';

  @override
  String flashcardReviewComplete(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Alles erledigt – du hast $count Karten wiederholt.',
      one: 'Alles erledigt – du hast 1 Karte wiederholt.',
    );
    return '$_temp0';
  }

  @override
  String flashcardProgress(int current, int total) {
    return '$current von $total';
  }

  @override
  String get flashcardSaveFailed =>
      'Wiederholung konnte nicht gespeichert werden. Bitte versuche es erneut.';

  @override
  String get flashcardLoadFailed =>
      'Karteikarten konnten nicht geladen werden.';

  @override
  String get generateFlashcardsFromContent =>
      'Karteikarten aus dem Inhalt erstellen';

  @override
  String get generateFlashcardsFromContentHint =>
      'Erstellt Karten zum verteilten Wiederholen';

  @override
  String get generateSlideDecksFromContent =>
      'Folien aus diesem Inhalt erstellen';

  @override
  String get generateSlideDecksFromContentHint =>
      'Erstellt aus diesem Material Folien, Kapitel für Kapitel';

  @override
  String get aiProvider => 'KI-Anbieter';

  @override
  String get apiConfigDescription =>
      'Wähle den Dienst für deine KI-Funktionen und gib dann die Zugangsdaten ein. Im Zweifel empfehlen wir OpenRouter.';

  @override
  String apiKeyForProvider(String provider) {
    return 'API-Schlüssel für $provider';
  }

  @override
  String localProviderNoKeyNeeded(String provider) {
    return '$provider läuft lokal – kein API-Schlüssel nötig.';
  }

  @override
  String get providerLabelCustom => 'Eigener';

  @override
  String get localProviderNoKeyHint => 'Für lokales Ollama nicht nötig';

  @override
  String get apiKeyHintCustom => 'dein-api-schlüssel';

  @override
  String get openAiKeyDescription =>
      'Wird an OpenAI gesendet. Deinen Schlüssel bekommst du unter https://platform.openai.com/api-keys';

  @override
  String get customEndpointKeyDescription =>
      'Wird als Bearer-Token an deine eigene Adresse gesendet.';

  @override
  String get refreshModels => 'Modelle neu laden';

  @override
  String get customModelEllipsis => 'Eigenes Modell …';

  @override
  String get enterModelId => 'Modell-ID eingeben';

  @override
  String get secureEndpointRequired =>
      'Gib eine HTTPS-Adresse ein. HTTP ist nur für Ollama auf localhost oder einer privaten IP-Adresse erlaubt.';

  @override
  String get acceptableAnswersLabel =>
      'Zulässige Antworten (durch Kommas getrennt, optional)';

  @override
  String get correctAnswerRequired => 'Gib die richtige Antwort ein';

  @override
  String questionsSavedFailedCount(int saved, int failed) {
    String _temp0 = intl.Intl.pluralLogic(
      saved,
      locale: localeName,
      other: '$saved Fragen gespeichert',
      one: '1 Frage gespeichert',
    );
    String _temp1 = intl.Intl.pluralLogic(
      failed,
      locale: localeName,
      other: '$failed nicht gespeichert',
      one: '1 nicht gespeichert',
    );
    return '$_temp0 — $_temp1';
  }

  @override
  String get dataFailureStorage =>
      'Der lokale Speicher ist nicht verfügbar. Bitte starte die App neu.';

  @override
  String get dataFailureInvalidData =>
      'Die gespeicherten Daten sind ungültig oder konnten nicht gelesen werden.';

  @override
  String get dataFailureFileUnreadable =>
      'Die Datei konnte nicht gelesen werden.';

  @override
  String get dataFailureInvalidFile =>
      'Das Dateiformat wird nicht unterstützt.';

  @override
  String get dataFailureNoText => 'Es konnte kein Text extrahiert werden.';

  @override
  String get dataFailureServiceUnavailable =>
      'Ein benötigter Dienst ist nicht verfügbar. Versuche es erneut.';

  @override
  String get dataFailureServiceFailed =>
      'Der Vorgang ist fehlgeschlagen. Versuche es erneut.';

  @override
  String dataFailureNudgeCap(int cap) {
    return 'Tageslimit von $cap Anstößen erreicht.';
  }

  @override
  String get dataFailureBackupInvalid => 'Die Sicherungsdatei ist ungültig.';

  @override
  String get dataFailureBackupFailed =>
      'Die Sicherung konnte nicht wiederhergestellt werden.';

  @override
  String get dataFailureUnknown => 'Etwas ist schiefgelaufen.';

  @override
  String get questionTextRequired => 'Ein Fragetext ist nötig';

  @override
  String get optionCannotBeEmpty => 'Die Option darf nicht leer sein';

  @override
  String get transcriptionUnavailable =>
      'Transkription nicht verfügbar. Richte in den Einstellungen eine Spracherkennung oder ein KI-Modell ein.';

  @override
  String get transcriptionFileUnreadable =>
      'Die Audiodatei konnte nicht gelesen werden.';

  @override
  String get transcriptionServiceFailed =>
      'Der Transkriptionsdienst hat versagt. Versuche es später erneut.';

  @override
  String get transcriptionVideoUnavailable =>
      'Für dieses Video gibt es kein Transkript.';

  @override
  String get transcriptionNoSpeech =>
      'In der Aufnahme wurde keine Sprache erkannt.';

  @override
  String get transcriptionUnsupportedFormat =>
      'Nicht unterstütztes Audioformat. Wandle die Aufnahme in MP3 oder WAV um oder teile sie in kürzere Stücke.';

  @override
  String transcriptionFileTooLarge(String limit) {
    return 'Die Audiodatei ist zu groß für eine sichere Transkription (höchstens $limit MB). Teile die Aufnahme in kürzere Stücke oder richte in den Einstellungen einen ASR-Schlüssel ein.';
  }

  @override
  String transcriptionDownloadTooLarge(String limit) {
    return 'Die Audio-URL überschreitet das Limit von $limit MB. Lade ein kürzeres Stück herunter oder importiere die Datei vom Gerät.';
  }

  @override
  String get transcriptionDownloadTimeout =>
      'Zeitüberschreitung beim Laden der Audiodatei. Versuche es erneut oder lade sie zuerst herunter und importiere sie dann.';

  @override
  String get mentorCheckinFrequency => 'Wie oft der Mentor sich meldet';

  @override
  String mentorCheckinFrequencyDaysValue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Alle $count Tage',
      one: 'Jeden Tag',
      zero: 'Aus',
    );
    return '$_temp0';
  }

  @override
  String get resetLocalData => 'Lokale Daten zurücksetzen';

  @override
  String get resetLocalDataTitle => 'Lokale Daten zurücksetzen?';

  @override
  String get resetLocalDataBody =>
      'Damit werden der Schlüssel des lokalen Speichers und alle Lerndaten auf diesem Gerät endgültig gelöscht. Das lässt sich nicht rückgängig machen. Wenn du eine Sicherung hast, halte sie zum Wiederherstellen bereit.';

  @override
  String resetLocalDataTypeToConfirm(String word) {
    return 'Gib zum Bestätigen $word ein.';
  }

  @override
  String get resetLocalDataConfirmWord => 'LÖSCHEN';

  @override
  String get resetLocalDataFailed =>
      'Lokale Daten konnten nicht zurückgesetzt werden. Versuche es erneut oder starte die App neu.';

  @override
  String get localDataResetRestoreHint =>
      'Lokale Daten wurden zurückgesetzt. Wenn du eine Sicherung hast, kannst du sie wiederherstellen.';

  @override
  String get restoreBackup => 'Sicherung wiederherstellen';

  @override
  String get noLocalBackupsFound =>
      'Auf diesem Gerät wurden keine automatischen Sicherungen gefunden.';

  @override
  String get latestBackupLabel => 'Neueste';

  @override
  String get browseFiles => 'Dateien durchsuchen';

  @override
  String get reorderTopic => 'Thema verschieben';

  @override
  String get moveTopicUp => 'Nach oben';

  @override
  String get moveTopicDown => 'Nach unten';

  @override
  String get restoreRecoveryIncomplete =>
      'Eine unterbrochene Wiederherstellung konnte nicht abgeschlossen werden. Einige Daten fehlen möglicherweise – stelle bei Bedarf in den Einstellungen deine neueste Sicherung wieder her.';

  @override
  String insertMathSymbol(String name) {
    return '$name einfügen';
  }

  @override
  String get mathSymbolPower => 'Potenz';

  @override
  String get mathSymbolSubscript => 'Index';

  @override
  String get mathSymbolSquareRoot => 'Quadratwurzel';

  @override
  String get mathSymbolPi => 'Pi';

  @override
  String get mathSymbolTheta => 'Theta';

  @override
  String get mathSymbolAlpha => 'Alpha';

  @override
  String get mathSymbolBeta => 'Beta';

  @override
  String get mathSymbolInfinity => 'Unendlich';

  @override
  String get mathSymbolSum => 'Summe';

  @override
  String get mathSymbolIntegral => 'Integral';

  @override
  String get mathSymbolFraction => 'Bruch';

  @override
  String get mathSymbolPlusMinus => 'Plusminus';

  @override
  String get mathSymbolTimes => 'Malzeichen';

  @override
  String get mathSymbolRightArrow => 'Pfeil nach rechts';

  @override
  String get mathSymbolGreaterOrEqual => 'größer oder gleich';

  @override
  String get mathSymbolLessOrEqual => 'kleiner oder gleich';

  @override
  String get mathSymbolNotEqual => 'ungleich';

  @override
  String get notificationActionOpen => 'Öffnen';

  @override
  String get failedToLoadQuestions => 'Fragen konnten nicht geladen werden.';

  @override
  String get unknownLlmProvider =>
      'Der gespeicherte KI-Anbieter wird nicht erkannt';

  @override
  String get agentErrorProcessingRequest =>
      'Beim Verarbeiten Ihrer Anfrage ist ein Fehler aufgetreten.';

  @override
  String agentToolNotAvailable(String toolName) {
    return 'Ich habe versucht, das Tool \"$toolName\" zu verwenden, aber es ist nicht verfügbar.';
  }

  @override
  String agentIterationLimit(int maxIterations, int toolCallCount) {
    String _temp0 = intl.Intl.pluralLogic(
      toolCallCount,
      locale: localeName,
      other: '$toolCallCount Tool-Aufrufe',
      one: '1 Tool-Aufruf',
    );
    return 'Ich habe nach $maxIterations Tool-Schritten aufgehört, ohne fertig zu werden ($_temp0 gemacht). Bitte versuchen Sie es mit einer einfacheren Anfrage.';
  }

  @override
  String get agentErrorDuringProcessing =>
      'Bei der Verarbeitung ist ein Fehler aufgetreten.';

  @override
  String get agentEmptyReply =>
      'Ich habe keine Antwort erhalten. Bitte versuchen Sie es erneut.';

  @override
  String get agentPrepDeferred =>
      'Ich bereite dies vor, während Sie weg sind, und habe es vor Ihrer nächsten Stunde bereit.';

  @override
  String get agentMalformedReply =>
      'Ich konnte Ihre Anfrage nicht abschließen, weil meine Antwort fehlerhaft war. Bitte versuchen Sie es erneut.';

  @override
  String get conversationHistoryTrimmed =>
      'Gesprächsverlauf gekürzt. Ältere Nachrichten sind für die KI nicht mehr sichtbar.';

  @override
  String get voiceStartFailed =>
      'Zuhören konnte nicht gestartet werden. Bitte versuche es erneut.';

  @override
  String get llmApiKeyEmpty => 'API-Schlüssel ist leer';

  @override
  String get llmNoModelSelected =>
      'Kein Modell ausgewählt. Bitte gehe zu den Einstellungen und wähle ein KI-Modell.';

  @override
  String get llmApiKeyInvalid =>
      'API-Schlüssel ungültig oder abgelaufen. Aktualisiere ihn in den Einstellungen.';

  @override
  String get llmAccessForbidden =>
      'Zugriff verweigert. Prüfe die Berechtigungen deines API-Schlüssels.';

  @override
  String get llmModelNotFound =>
      'Modell nicht gefunden. Prüfe den Modellnamen in den Einstellungen.';

  @override
  String get llmTooManyRequests =>
      'Zu viele Anfragen. Warte und versuche es erneut.';

  @override
  String llmServerError(String provider, String code) {
    return '$provider-Serverfehler (HTTP $code). Versuche es später erneut oder wechsle den Anbieter.';
  }

  @override
  String llmApiError(String provider, String code) {
    return '$provider-API-Fehler (HTTP $code)';
  }

  @override
  String get llmRateLimitExceeded =>
      'Zu viele Anfragen. Das benutzerbezogene Limit wurde überschritten – bitte warte einen Moment und versuche es erneut.';

  @override
  String get llmBaseUrlRequired =>
      'Basis-URL für benutzerdefinierten Anbieter erforderlich';

  @override
  String fileSizeBytes(String value) {
    return '$value B';
  }

  @override
  String fileSizeKilobytes(String value) {
    return '$value KB';
  }

  @override
  String fileSizeMegabytes(String value) {
    return '$value MB';
  }

  @override
  String practiceScoreSummary(String correct, String total) {
    return '$correct / $total richtig';
  }

  @override
  String practiceTopicAccuracy(String correct, String total, String percent) {
    return '$correct/$total ($percent)';
  }

  @override
  String inlinePracticeProgress(String current, String total) {
    return '$current / $total';
  }

  @override
  String practiceCorrectCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Richtig',
      one: '1 Richtig',
    );
    return '$_temp0';
  }

  @override
  String get backupNotFound => 'Sicherungsdatei nicht gefunden';

  @override
  String get invalidBackupFormat =>
      'Die Sicherungsdatei hat ein ungültiges Format';

  @override
  String get backupPasswordRequired =>
      'Diese Sicherung ist geschützt. Gib ihr Passwort ein.';

  @override
  String get backupDecryptionFailed =>
      'Entschlüsselung der Sicherung nicht möglich. Prüfe das Passwort.';

  @override
  String get backupFromNewerSchema =>
      'Diese Sicherung wurde mit einer neueren App-Version erstellt. Aktualisiere StudyKing und versuche es erneut.';

  @override
  String get taskModels => 'Modelle je Aufgabe';

  @override
  String get taskModelsHint =>
      'Jede Aufgabe nutzt eine sinnvolle Vorgabe. Wähle hier nur dann ein Modell, wenn du für diese Arbeit ein günstigeres oder stärkeres willst.';

  @override
  String get taskModelsDefault => 'Alle auf Vorgabe';

  @override
  String taskModelsChanged(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Aufgaben mit eigenem Modell',
      one: '1 Aufgabe mit eigenem Modell',
    );
    return '$_temp0';
  }

  @override
  String taskModelDefault(String model) {
    return 'Vorgabe: $model';
  }

  @override
  String taskModelReplaced(String chosen, String used) {
    return '$chosen kann das nicht. Stattdessen läuft $used.';
  }

  @override
  String taskModelReset(String task) {
    return 'Vorgabe nutzen für: $task';
  }

  @override
  String get taskModelTutor => 'Lektionen mit dem Tutor';

  @override
  String get taskModelMentor => 'Mentor und Lernplan';

  @override
  String get taskModelClassification => 'Anfragen verstehen';

  @override
  String get taskModelGeneration => 'Fragen und Lektionen erstellen';

  @override
  String get taskModelSummarization => 'Zusammenfassungen';

  @override
  String get taskModelEvaluation => 'Antworten bewerten';

  @override
  String get taskModelTranscription => 'Bilder und Scans lesen';

  @override
  String get taskModelBackground => 'Vorbereiten im Hintergrund';

  @override
  String studyWeekDays(String days) {
    return 'Lerntage in dieser Woche: $days';
  }

  @override
  String get studyWeekEmpty => 'In dieser Woche noch keine Lerntage';
}
