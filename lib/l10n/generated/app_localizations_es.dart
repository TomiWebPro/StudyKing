// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Spanish Castilian (`es`).
class AppLocalizationsEs extends AppLocalizations {
  AppLocalizationsEs([String locale = 'es']) : super(locale);

  @override
  String get lessonByCall => 'Clase por llamada';

  @override
  String get callConsent =>
      '¿Iniciar una llamada de pago por internet? El proveedor recibirá el audio, los objetivos, el tema y hasta seis mensajes de texto recientes. La transcripción se añadirá al historial de la clase. Si sale de StudyKing, la llamada finalizará.';

  @override
  String get liveMute => 'Silenciar';

  @override
  String get liveUnmute => 'Activar micrófono';

  @override
  String get liveMuted =>
      'Micrófono silenciado · La llamada sigue generando cargos.';

  @override
  String get liveVoice => 'Voz en directo';

  @override
  String get liveUnavailable =>
      'Use la aplicación nativa y configure en Ajustes una clave de API directa de OpenAI con acceso a GPT-Live. Puede continuar en el chat.';

  @override
  String get liveConsent =>
      '¿Iniciar una llamada de pago? El proveedor recibirá el audio del micrófono, el tema y hasta seis mensajes de texto recientes. Puede interrumpir en cualquier momento. La llamada no modificará el chat, las calificaciones ni el plan.';

  @override
  String get liveConnecting => 'Conectando el micrófono…';

  @override
  String get liveActive => 'Micrófono activo · Hable cuando esté listo.';

  @override
  String get liveFailed =>
      'La voz en directo se detuvo. Revise los permisos del micrófono, la conexión y los límites de la API.';

  @override
  String get liveDenied => 'Revise su clave de API y el acceso al modelo.';

  @override
  String get liveEnd => 'Finalizar llamada';

  @override
  String get liveEnded => 'Llamada finalizada';

  @override
  String get liveBusy =>
      'Detenga la grabación antes de iniciar la voz en directo.';

  @override
  String get lessonsLoadFailed => 'No se pudieron cargar las lecciones.';

  @override
  String get topicsLoadFailed => 'No se pudieron cargar los temas.';

  @override
  String get lessonStatusesLoadFailed =>
      'No se pudo cargar el progreso de las lecciones.';

  @override
  String get roadmapsEmptyHelp =>
      'Cree una ruta de aprendizaje para organizar sus metas y seguir sus avances.';

  @override
  String get mentorShortHint => 'Pregúnteme';

  @override
  String get severalSubjectsPlan => 'Varias materias';

  @override
  String get oneSubjectPlan => 'Una materia';

  @override
  String get roadmapsTab => 'Rutas';

  @override
  String get focusTab => 'Estudio';

  @override
  String get subjectsTab => 'Materias';

  @override
  String get homeTab => 'Inicio';

  @override
  String topicMasteryCount(int count, String level) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString temas',
      one: '1 tema',
    );
    return '$_temp0 · $level';
  }

  @override
  String get validHours => 'Ingrese de 1 a 24 horas';

  @override
  String get positiveDays => 'Ingrese al menos un día';

  @override
  String maxDays(int max) {
    return 'Ingrese como máximo $max días';
  }

  @override
  String get hoursHelper => 'Horas por día (1‑24)';

  @override
  String get daysHelper => 'Número de días de estudio';

  @override
  String feedbackStars(int count) {
    return '$count de 5 estrellas';
  }

  @override
  String get speakerDisable => 'Desactivar lectura en voz alta';

  @override
  String get speakerEnable => 'Activar lectura en voz alta';

  @override
  String get lessonUnavailable => 'Sin contenido aún';

  @override
  String get planTab => 'Plan';

  @override
  String get additionalModes => 'Más formas de practicar';

  @override
  String heatmapDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count días',
      one: '1 día',
    );
    return 'Actividad en $_temp0. Ajuste para explorar por día.';
  }

  @override
  String get heatMore => 'Más';

  @override
  String get heatLess => 'Menos';

  @override
  String get senderMentor => 'Mentor IA';

  @override
  String get tutorComposerHintShort => 'Mensaje';

  @override
  String get mentorCapabilityScheduleShort => 'Agendar';

  @override
  String get mentorCapabilityTopicsShort => 'Elegir tema';

  @override
  String get appTitle => 'StudyKing';

  @override
  String get subjects => 'Materias';

  @override
  String get practice => 'Práctica';

  @override
  String get settings => 'Ajustes';

  @override
  String get settingsLoadFailedUsingDefaults =>
      'No se pudieron cargar sus ajustes. Se usarán los valores predeterminados.';

  @override
  String get studyPlannerShort => 'Planificador';

  @override
  String get studyPlanner => 'Planificador de estudio';

  @override
  String get createStudyPlan => 'Crear plan de estudio';

  @override
  String get courseSubject => 'Curso/materia';

  @override
  String get courseHint => 'p. ej., Química Orgánica';

  @override
  String get days => 'Días';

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
      other: '$daysString días',
      one: '1 día',
    );
    String _temp1 = intl.Intl.pluralLogic(
      topics,
      locale: localeName,
      other: '$topicsString temas',
      one: '1 tema',
    );
    return '$_temp0, $_temp1';
  }

  @override
  String get dailyPace => 'Ritmo diario';

  @override
  String get hoursPerDay => 'Horas/día';

  @override
  String get generatePlan => 'Generar plan';

  @override
  String get generating => 'Generando...';

  @override
  String get generatingReport => 'Generando informe...';

  @override
  String get yourStudySchedule => 'Su horario de estudio';

  @override
  String topicLabel(int number) {
    return 'Tema $number';
  }

  @override
  String sessionDurationMinutes(int minutes) {
    return '$minutes min de sesión';
  }

  @override
  String get fillAllFieldsCorrectly =>
      'Por favor, complete todos los campos correctamente';

  @override
  String generatedPlanOverDays(String course, int days, int totalHours) {
    return 'Plan generado para $course en $days días ($totalHours horas totales)';
  }

  @override
  String planHoursExceedsDailyCap(int totalHours, int cap) {
    return 'Las horas diarias totales ($totalHours) exceden el límite de $cap horas. Reduzca las horas por día para generar un plan.';
  }

  @override
  String get planFeasibilityTitle => 'Revise su plan';

  @override
  String planFeasibilityTooAmbitious(int percent, int days, int hours) {
    return 'Este objetivo parece demasiado ambicioso: su plan cubre aproximadamente el $percent% de la carga de trabajo estimada. Considere unos $days días a $hours h/día.';
  }

  @override
  String planFeasibilityTooLight(int percent, int days, int hours) {
    return 'Este objetivo deja mucho tiempo libre: su plan cubre aproximadamente el $percent% de la carga de trabajo estimada. Considere unos $days días a $hours h/día.';
  }

  @override
  String get letMeAdjust => 'Déjeme ajustar';

  @override
  String get generateAnyway => 'Generar de todas formas';

  @override
  String get advisorWorkloadEstimate => 'Estimación de carga de trabajo';

  @override
  String get advisorPathwaySuggestion => 'Ruta sugerida';

  @override
  String get studentAvailabilityTitle => 'Disponibilidad del estudiante';

  @override
  String get availabilityStudyDays => 'Días de estudio';

  @override
  String get availabilityPreferredHours => 'Horario preferido';

  @override
  String get availabilityStartHour => 'Inicio';

  @override
  String get availabilityEndHour => 'Fin';

  @override
  String get decreaseDailySessionLimit =>
      'Reducir el límite diario de sesiones';

  @override
  String get increaseDailySessionLimit =>
      'Aumentar el límite diario de sesiones';

  @override
  String get availabilityMaxSessionsPerDay => 'Máx. sesiones por día';

  @override
  String get availabilitySessionDuration => 'Sesión predeterminada (min)';

  @override
  String get availabilityBlackoutDates => 'Fechas no disponibles';

  @override
  String get availabilityAddBlackoutDate => 'Agregar fecha';

  @override
  String get availabilitySave => 'Guardar disponibilidad';

  @override
  String get availabilitySaved => 'Disponibilidad guardada';

  @override
  String get availabilitySaveFailed => 'Error al guardar la disponibilidad';

  @override
  String get availabilityLoadFailed => 'Error al cargar la disponibilidad';

  @override
  String get availabilityEdit => 'Editar';

  @override
  String get availabilityNone => 'Ninguno';

  @override
  String get availabilityInvalidHours =>
      'La hora de fin debe ser posterior a la de inicio';

  @override
  String availabilitySummary(String days, int start, int end, int max) {
    return '$days · $start:00–$end:00 · máx. $max/día';
  }

  @override
  String availabilityOutsideHours(int start, int end) {
    return 'Fuera de su disponibilidad ($start:00–$end:00)';
  }

  @override
  String get availabilityUnavailableDay =>
      'Este día no está en sus días de estudio';

  @override
  String availabilityMaxSessionsReached(int max) {
    return 'Ya tiene $max sesión(es) ese día';
  }

  @override
  String mentorScheduleOutsideAvailability(String next) {
    return 'Ese horario está fuera de su disponibilidad. Próximo espacio disponible: $next.';
  }

  @override
  String overDaysPlural(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count días',
      one: '1 día',
      zero: '0 días',
    );
    return 'en $_temp0';
  }

  @override
  String totalHoursPlural(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count horas totales',
      one: '1 hora total',
    );
    return '$_temp0';
  }

  @override
  String get today => 'Hoy';

  @override
  String get yesterday => 'Ayer';

  @override
  String get unknown => 'Desconocido';

  @override
  String durationDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '${count}d',
      one: '1d',
    );
    return '$_temp0';
  }

  @override
  String durationHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '${count}h',
      one: '1h',
    );
    return '$_temp0';
  }

  @override
  String durationMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '${count}m',
      one: '1m',
    );
    return '$_temp0';
  }

  @override
  String durationSeconds(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '${count}s',
      one: '1s',
    );
    return '$_temp0';
  }

  @override
  String get practiceMode => 'Modo de práctica';

  @override
  String get practiceOptions => 'Opciones de práctica';

  @override
  String get noSubjects => 'Sin materias';

  @override
  String get noPracticeSessionsYet => 'Sin sesiones de práctica';

  @override
  String get addSubjectsAndQuestionsToStartPracticing =>
      'Agregue materias y preguntas para comenzar a practicar';

  @override
  String get addSubjectsFromSubjectsTab =>
      'Agregue materias desde la pestaña Materias';

  @override
  String get addSubject => 'Agregar materia';

  @override
  String get practiceModes => 'Modos de práctica';

  @override
  String get quickPractice => 'Práctica rápida';

  @override
  String randomQuestions(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count preguntas aleatorias',
      one: '1 pregunta aleatoria',
    );
    return '$_temp0';
  }

  @override
  String quickPracticeUpToQuestions(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Hasta $count preguntas, priorizadas para usted',
      one: 'Hasta 1 pregunta, priorizada para usted',
    );
    return '$_temp0';
  }

  @override
  String get spacedRepetition => 'Repetición espaciada';

  @override
  String get topicFocus => 'Enfoque por tema';

  @override
  String get practiceSpecificTopics => 'Practique temas específicos';

  @override
  String get dashboardLoadFailed => 'No se pudo cargar el panel.';

  @override
  String get planSwitchFailed => 'No se pudo cambiar de plan de estudio.';

  @override
  String get plannerLoadFailed => 'No se pudo cargar el planificador.';

  @override
  String get practiceLoadFailed => 'No se pudo cargar la práctica.';

  @override
  String get tutorLoadFailed => 'No se pudo iniciar el tutor.';

  @override
  String get mentorLoadFailed => 'No se pudo iniciar el mentor.';

  @override
  String get checkApiSettingsHint =>
      'Revise la configuración de la API en Ajustes e inténtelo de nuevo.';

  @override
  String get weakAreasLoadFailed => 'No se pudieron cargar las áreas débiles.';

  @override
  String get chartData => 'Ver datos';

  @override
  String get weakAreas => 'Áreas por mejorar';

  @override
  String get focusOnMistakes => 'Concéntrese en sus errores';

  @override
  String get yourSubjects => 'Sus materias';

  @override
  String get readyForPractice => 'Listo para practicar';

  @override
  String get practiceAvailable => 'Práctica disponible';

  @override
  String get selectSubject => 'Seleccionar materia';

  @override
  String get practiceModeTitle => 'Modo de práctica';

  @override
  String get autoSelect => 'Selección automática';

  @override
  String get aiPicksOptimalQuestions => 'La IA selecciona preguntas óptimas';

  @override
  String get chooseSubject => 'Elegir materia';

  @override
  String get noCode => 'Sin código';

  @override
  String get topicSelectionComingSoon => '¡Selección de temas próximamente!';

  @override
  String get createQuestionsFirst =>
      'Aún no hay preguntas. Cree algunas primero.';

  @override
  String get topicsStudied => 'Temas estudiados';

  @override
  String get noAnswersForWeakAreas =>
      'Responda primero algunas preguntas para poder encontrar sus puntos débiles.';

  @override
  String get noWeakAreasFound =>
      'No se encontraron áreas por mejorar. ¡Siga así!';

  @override
  String get noMasteryDataForSyllabus =>
      'Aún no hay datos de dominio para este sílabo.';

  @override
  String get atRiskQuestions => 'Preguntas en riesgo';

  @override
  String get atRiskQuestionsDescription =>
      'Practique preguntas con puntuaciones de dominio más bajas';

  @override
  String get noWeakAreasQuestions =>
      'No hay preguntas disponibles para sus áreas por mejorar.';

  @override
  String get selectSyllabusToPracticeWeakAreas =>
      'Seleccione un plan de estudios para practicar todas sus áreas por mejorar.';

  @override
  String get noQuestionsAvailable => 'No hay preguntas disponibles';

  @override
  String get noQuestionsForSelectedSubject =>
      'No hay preguntas para la materia/tema seleccionado. ¡Comience a crear preguntas!';

  @override
  String get time => 'Tiempo';

  @override
  String get score => 'Puntuación';

  @override
  String get correct => 'Correctas';

  @override
  String get yourAnswer => 'Su respuesta';

  @override
  String get binaryAnswerPlaceholder => 'Respuesta de dibujo o imagen';

  @override
  String yourAnswerCharacters(int count) {
    return 'Su Respuesta ($count caracteres)';
  }

  @override
  String get submitAnswer => 'Enviar respuesta';

  @override
  String get gradingAnswer => 'Calificando su respuesta…';

  @override
  String get correctFeedback => '¡Correcto!';

  @override
  String get incorrectFeedback => 'Incorrecto';

  @override
  String get previous => 'Anterior';

  @override
  String get next => 'Siguiente';

  @override
  String get sessionResults => 'Resultados de la sesión';

  @override
  String get practiceComplete => '¡Práctica Completada!';

  @override
  String get totalQuestions => 'Total de preguntas';

  @override
  String get correctAnswers => 'Respuestas correctas';

  @override
  String questionNumber(int number) {
    return 'Pregunta $number';
  }

  @override
  String get accuracy => 'Precisión';

  @override
  String topicAccuracySemantics(String percent) {
    return '$percent de precisión';
  }

  @override
  String get examConfiguration => 'Configuración del examen';

  @override
  String get startExam => 'Comenzar examen';

  @override
  String get examDuration => 'Duración del examen';

  @override
  String get numberOfQuestions => 'Número de preguntas';

  @override
  String get incorrectLabel => 'Incorrectas';

  @override
  String get skippedLabel => 'Omitidas';

  @override
  String get examAutoSubmitted =>
      'El examen se envió automáticamente cuando se agotó el tiempo.';

  @override
  String get examTimeFiveMinutesRemaining => 'Quedan 5 minutos';

  @override
  String get examTimeOneMinuteRemaining => 'Queda 1 minuto';

  @override
  String get examTimeUpSubmitting => 'Se agotó el tiempo. Enviando su examen.';

  @override
  String get examTimeCritical => 'Tiempo crítico';

  @override
  String get topicBreakdown => 'Desglose por tema';

  @override
  String get answerSourceBreakdown => 'Origen de las respuestas';

  @override
  String get masteryDelta => 'Cambio de dominio';

  @override
  String startingPractice(String mode) {
    return 'Comenzando $mode...';
  }

  @override
  String get backToPractice => 'Volver a la práctica';

  @override
  String get swipeToDelete => 'Deslizar para eliminar';

  @override
  String get valueMustBePositive => 'El valor debe ser positivo';

  @override
  String get correctExceedsQuestions =>
      'Las respuestas correctas no pueden exceder el total de preguntas';

  @override
  String get practiceAgain => 'Practicar de nuevo';

  @override
  String get nextUpLessonsUnavailable =>
      'No se pudieron cargar sus próximas lecciones.';

  @override
  String get nextUpWeakTopicsUnavailable =>
      'No se pudieron cargar sus temas débiles.';

  @override
  String get allCaughtUp => '¡Todo al día!';

  @override
  String get noReviewsScheduled => 'No hay repasos programados.';

  @override
  String noDueQuestionsForTopic(String topic) {
    return 'No hay preguntas pendientes para $topic.';
  }

  @override
  String get practiceWholeSubject => 'Practicar toda la asignatura';

  @override
  String dueQuestionsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count pendientes',
      one: '1 pendiente',
    );
    return '$_temp0';
  }

  @override
  String get reviewDueQuestions => 'Repasar preguntas pendientes';

  @override
  String get selectTopic => 'Seleccionar tema';

  @override
  String get noTopicsAvailable => 'No hay temas disponibles';

  @override
  String get questionsDueForReview => 'preguntas pendientes de repaso';

  @override
  String get spacedRepetitionMode => 'Repetición espaciada';

  @override
  String get colorBlue => 'Azul';

  @override
  String get colorGreen => 'Verde';

  @override
  String get colorOrange => 'Naranja';

  @override
  String get colorPurple => 'Morado';

  @override
  String get colorPink => 'Rosa';

  @override
  String get colorCyan => 'Cian';

  @override
  String get colorAmber => 'Ámbar';

  @override
  String get colorDeepOrange => 'Naranja oscuro';

  @override
  String get colorBlueGrey => 'Gris azulado';

  @override
  String get colorBlack => 'Negro';

  @override
  String get colorRed => 'Rojo';

  @override
  String get colorBrown => 'Marrón';

  @override
  String get colorGrey => 'Gris';

  @override
  String get colorDefaultInk => 'Tinta predeterminada';

  @override
  String get strokeWidthThin => 'Trazo fino';

  @override
  String get strokeWidthMedium => 'Trazo medio';

  @override
  String get strokeWidthThick => 'Trazo grueso';

  @override
  String get profile => 'Perfil';

  @override
  String get nameIsRequired => 'El nombre es obligatorio';

  @override
  String get profileSavedSuccessfully => 'Perfil guardado exitosamente';

  @override
  String errorSavingProfile(String error) {
    return 'Error al guardar el perfil: $error';
  }

  @override
  String get chooseAvatar => 'Elegir avatar';

  @override
  String get confirm => 'Confirmar';

  @override
  String get cancel => 'Cancelar';

  @override
  String selectAvatar(String avatarName) {
    return 'Seleccionar avatar $avatarName';
  }

  @override
  String get fullName => 'Nombre completo';

  @override
  String get enterYourName => 'Ingrese su nombre';

  @override
  String get learningGoal => 'Objetivo de aprendizaje';

  @override
  String get learningGoalHint => 'p. ej., Exámenes Finales, Certificaciones';

  @override
  String get accountInformation => 'Información de la cuenta';

  @override
  String get language => 'Idioma';

  @override
  String get english => 'Inglés';

  @override
  String get spanish => 'Español';

  @override
  String get notifications => 'Notificaciones';

  @override
  String get deleteAccountWarning =>
      'Eliminar su cuenta eliminará permanentemente todos los datos de estudio';

  @override
  String get delete => 'Eliminar';

  @override
  String get deleteAccount => 'Eliminar cuenta';

  @override
  String get deleteAccountConfirmation =>
      '¿Está seguro de que desea eliminar su cuenta? Esta acción no se puede deshacer y eliminará permanentemente todos sus datos de estudio.';

  @override
  String deleteAccountPurgeIncomplete(String deleted, String remaining) {
    return 'Eliminación parcial. Ya se eliminó: $deleted. Aún queda: $remaining. Reintente para eliminar el resto.';
  }

  @override
  String deleteAccountPurgeFailed(String remaining) {
    return 'No se eliminó nada. Aún queda: $remaining.';
  }

  @override
  String get purgeStepNotifications => 'notificaciones';

  @override
  String get purgeStepStudyData => 'datos de estudio';

  @override
  String get purgeStepApiKeys => 'claves de API';

  @override
  String get purgeStepSettings => 'configuración';

  @override
  String get purgeStepProfile => 'perfil';

  @override
  String get purgeStepBackupFiles => 'archivos de respaldo';

  @override
  String get purgeStepStudentIdentity => 'identidad del estudiante';

  @override
  String get purgeStepStorageKey => 'clave de almacenamiento';

  @override
  String get save => 'Guardar';

  @override
  String get userManagement => 'Gestión de usuarios';

  @override
  String get currentUser => 'Usuario actual';

  @override
  String get manageYourProfile => 'Administre su perfil';

  @override
  String get quickAccess => 'Acceso rápido';

  @override
  String get quickGuide => 'Guía rápida';

  @override
  String get aiPoweredStudyAssistant => 'Asistente de estudio impulsado por IA';

  @override
  String get appearance => 'Apariencia';

  @override
  String get theme => 'Tema';

  @override
  String get light => 'Claro';

  @override
  String get dark => 'Oscuro';

  @override
  String get system => 'Sistema';

  @override
  String get fontSize => 'Tamaño de fuente';

  @override
  String get small => 'Pequeño';

  @override
  String get fontSizeMedium => 'Mediano';

  @override
  String get large => 'Grande';

  @override
  String get leaveAnyway => 'Salir de todas formas';

  @override
  String get extraLarge => 'Extra grande';

  @override
  String get aiConfiguration => 'Configuración de IA';

  @override
  String get apiKeys => 'Claves API';

  @override
  String get configured => 'Configurado';

  @override
  String get notConfigured => 'No configurado';

  @override
  String get aiModel => 'Modelo de IA';

  @override
  String get selectModelFromApi => 'Seleccione un modelo desde la API';

  @override
  String get requestTimeout => 'Tiempo de espera';

  @override
  String requestTimeoutOutOfRange(int min, int max) {
    return 'El tiempo de espera guardado está fuera del rango admitido de $min a $max segundos. Mueva el control deslizante para elegir otro valor.';
  }

  @override
  String secondsValue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count segundos',
      one: '1 segundo',
    );
    return '$_temp0';
  }

  @override
  String get studyPreferences => 'Preferencias de estudio';

  @override
  String get studyReminders => 'Recordatorios de estudio';

  @override
  String get enableNotificationAlerts => 'Activar alertas de notificación';

  @override
  String get sessionDuration => 'Duración de la sesión';

  @override
  String minutesValue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count minutos',
      one: '1 minuto',
    );
    return '$_temp0';
  }

  @override
  String get studyAnalytics => 'Analítica de estudio';

  @override
  String get totalStudySessions => 'Sesiones de estudio totales';

  @override
  String sessionsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sesiones',
      one: '1 sesión',
    );
    return '$_temp0';
  }

  @override
  String get totalStudyTime => 'Tiempo total de estudio';

  @override
  String get aboutSection => 'Acerca de';

  @override
  String get aboutStudyKing => 'Acerca de StudyKing';

  @override
  String get versionInfo => 'Versión 0.1.0';

  @override
  String get signOut => 'Cerrar sesión';

  @override
  String get apiKeyRequired => 'Clave API requerida';

  @override
  String get pleaseConfigureApiKey =>
      'Por favor configure su clave API primero.';

  @override
  String get llmSetupMissingApiKey =>
      'Clave API no configurada. Configure una clave API en Ajustes para usar las funciones de IA.';

  @override
  String get llmSetupMissingCustomBaseUrl =>
      'URL base no configurada. Configure su proveedor de IA en Ajustes para usar las funciones de IA.';

  @override
  String get ok => 'Aceptar';

  @override
  String get unableToLoadModels =>
      'No se pueden cargar los modelos en este momento.';

  @override
  String get searchModels => 'Buscar modelos';

  @override
  String get noModelsMatch => 'Ningún modelo coincide con su búsqueda';

  @override
  String get modelRequestTimedOut =>
      'La solicitud del modelo superó el tiempo de espera. Intente de nuevo.';

  @override
  String get unableToLoadModelsTryAgain =>
      'No se pueden cargar los modelos. Intente de nuevo.';

  @override
  String modelPricePerMillion(String price) {
    return '$price por 1M de tokens';
  }

  @override
  String mentorInitFailed(String error) {
    return 'Inicialización del mentor falló: $error. Vaya a Ajustes para configurar su proveedor de IA, o reintente.';
  }

  @override
  String get contentPipelineNotAvailable =>
      'Pipeline de contenido no disponible';

  @override
  String get mentorInitFailedHint =>
      'Problema de conexión — configure el proveedor de IA en Ajustes';

  @override
  String get mentorNudgesUnavailable => 'Avisos no disponibles';

  @override
  String tutorInitFailed(String error) {
    return 'Inicialización del tutor falló: $error. Vaya a Ajustes para configurar su proveedor de IA, o reintente.';
  }

  @override
  String get goBack => 'Volver';

  @override
  String get tapToRefreshSection => 'Toque para actualizar esta sección';

  @override
  String get retry => 'Reintentar';

  @override
  String get retryNotAllowed =>
      'No se puede reintentar esta tarea: solo se pueden reintentar las tareas fallidas';

  @override
  String get signOutConfirmation => '¿Está seguro de que desea cerrar sesión?';

  @override
  String get sessionsLabel => 'Sesiones';

  @override
  String get noActivity => 'Sin actividad — estuvo ausente esta semana.';

  @override
  String get questionsLabel => 'Preguntas';

  @override
  String get mySubjects => 'Mis materias';

  @override
  String get addNewSubject => 'Agregar nueva materia';

  @override
  String get subjectName => 'Nombre de la materia';

  @override
  String get subjectNameHint => 'p. ej., Física';

  @override
  String get subjectCodeOptional => 'Código de materia (opcional)';

  @override
  String get subjectCodeHint => 'p. ej., BIO-101';

  @override
  String get themeColor => 'Color del tema';

  @override
  String get subjectColor => 'Color de la materia';

  @override
  String get examDateOptional => 'Fecha de examen (opcional)';

  @override
  String get backupAndRestore => 'Copia de seguridad';

  @override
  String get storageRecoveryNeeded =>
      'Algunos registros de estudio no se pudieron leer durante la actualización del almacenamiento';

  @override
  String storageRecoveryDescription(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count registros se conservaron de forma segura en cuarentena cifrada.',
      one: '1 registro se conservó de forma segura en cuarentena cifrada.',
    );
    return '$_temp0';
  }

  @override
  String get storageRecoveryComplete =>
      'Se recuperaron todos los registros conservados.';

  @override
  String storageRecoveryPartial(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Se recuperaron $count registros; el resto permanece en cuarentena.',
      one: 'Se recuperó 1 registro; el resto permanece en cuarentena.',
      zero:
          'Los registros aún no se pudieron recuperar y permanecen en cuarentena.',
    );
    return '$_temp0';
  }

  @override
  String get backupAndRestoreTooltip => 'Copia de seguridad y restaurar';

  @override
  String get exportBackup => 'Exportar copia';

  @override
  String get exportAllDataDescription => 'Exportar todos sus datos de estudio';

  @override
  String get importBackup => 'Importar copia';

  @override
  String get importFromFileDescription => 'Restaurar desde un archivo de copia';

  @override
  String get backupExported => 'Copia exportada exitosamente';

  @override
  String get backupExportFailed => 'Error al exportar la copia';

  @override
  String get importConfirmTitle => 'Importar copia de seguridad';

  @override
  String importPreview(int boxes, int records) {
    String _temp0 = intl.Intl.pluralLogic(
      boxes,
      locale: localeName,
      other: '$boxes secciones',
      one: '1 sección',
    );
    String _temp1 = intl.Intl.pluralLogic(
      records,
      locale: localeName,
      other: '$records registros',
      one: '1 registro',
    );
    return 'Esta copia contiene $_temp0 con $_temp1. Los datos actuales pueden sobrescribirse. ¿Continuar?';
  }

  @override
  String get importSuccess => 'Datos restaurados exitosamente';

  @override
  String importRestoredRecords(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count registros restaurados',
      one: '1 registro restaurado',
    );
    return '$_temp0';
  }

  @override
  String importSkippedRecords(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count registros omitidos',
      one: '1 registro omitido',
    );
    return '$_temp0';
  }

  @override
  String get importNothingRestored =>
      'No se restauró nada: todos los registros seleccionados se omitieron.';

  @override
  String importSkippedBoxes(String boxes) {
    return 'Sin tocar porque se omitieron registros: $boxes';
  }

  @override
  String importRestoredWithMigrationError(String error) {
    return 'Datos restaurados, pero no se pudieron migrar las sesiones anteriores: $error. Puede que necesite reiniciar.';
  }

  @override
  String get importSectionUnavailable =>
      'No compatible o no disponible en este dispositivo';

  @override
  String importNoSupportedBoxes(String boxes) {
    return 'No se puede restaurar nada de esta copia: estas secciones no son compatibles o no están disponibles en este dispositivo: $boxes';
  }

  @override
  String clearStudyDataFailed(String error) {
    return 'No se pudieron borrar los datos de estudio: $error';
  }

  @override
  String get importFailed => 'Error al restaurar los datos';

  @override
  String get invalidBackupFile => 'Archivo de copia no válido';

  @override
  String get selectBackupFile => 'Seleccionar archivo de copia';

  @override
  String get selectDate => 'Seleccionar fecha';

  @override
  String get createSubject => 'Crear materia';

  @override
  String get subjectCreatedSuccessfully => 'Materia creada exitosamente';

  @override
  String get subjectCreatedApiKeyUnreadable =>
      'La materia se creó, pero no se pudo leer su clave de API guardada. Revísela en Configuración. Aún puede subir material.';

  @override
  String uploadPrompt(String subject) {
    return '¿Desea subir material de estudio para $subject?';
  }

  @override
  String get noThanks => 'No, gracias';

  @override
  String errorCreatingSubject(String error) {
    return 'Error al crear la materia: $error';
  }

  @override
  String get pleaseEnterSubjectName =>
      'Por favor ingrese un nombre para la materia';

  @override
  String get descriptionOptional => 'Descripción (opcional)';

  @override
  String get descriptionHint => 'Breve descripción de la materia';

  @override
  String get teacherOptional => 'Profesor (opcional)';

  @override
  String get teacherHint => 'p. ej., Dr. Juan García';

  @override
  String get syllabusScopeOptional => 'Plan de estudios/alcance (opcional)';

  @override
  String get syllabusHint => 'Breve resumen del plan de estudios';

  @override
  String get teacherNameHint => 'Ingrese el nombre del profesor';

  @override
  String get syllabusDescriptionHint =>
      'Ingrese la descripción del plan de estudios';

  @override
  String get noSubjectsYet => 'Sin materias todavía';

  @override
  String get addFirstSubject =>
      'Agregue su primera materia para comenzar a estudiar';

  @override
  String get practiceSessions => 'Sesiones de práctica';

  @override
  String get startPractice => 'Comenzar práctica';

  @override
  String get noPracticeHistory => 'Sin historial de práctica';

  @override
  String get viewAllSessions => 'Ver todas las sesiones';

  @override
  String get editSubject => 'Editar materia';

  @override
  String get deleteSubject => 'Eliminar materia';

  @override
  String get deleteSubjectConfirmation =>
      '¿Está seguro de que desea eliminar esta materia? Esto también eliminará todas las lecciones y preguntas asociadas.';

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
    return '¿Eliminar esta materia?\n\nContenido que se eliminará: temas: $topics, lecciones: $lessons, preguntas: $questions, fuentes: $sources, registros de dominio: $masteryStates\n\nHistorial que se conservará sin el vínculo a la materia: sesiones: $sessions, intentos: $attempts';
  }

  @override
  String get sessionDetails => 'Detalles de la sesión';

  @override
  String get close => 'Cerrar';

  @override
  String get date => 'Fecha';

  @override
  String get duration => 'Duración';

  @override
  String get questions => 'Preguntas';

  @override
  String get lessonsTab => 'Lecciones';

  @override
  String get practiceTab => 'Práctica';

  @override
  String get historyTab => 'Historial';

  @override
  String get statsTab => 'Estadísticas';

  @override
  String get noLessonsYet => 'Sin lecciones todavía';

  @override
  String get startLearningByCreatingTopics =>
      'Comience a aprender creando temas y preguntas';

  @override
  String get addTopic => 'Agregar tema';

  @override
  String get lesson => 'Lección';

  @override
  String questionsCount(int count) {
    return 'Preguntas: $count';
  }

  @override
  String variantCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count variantes',
      one: '1 variante',
      zero: 'Sin variantes',
    );
    return '$_temp0';
  }

  @override
  String get generateVariants => 'Generar variantes';

  @override
  String get tryVariant => 'Probar variante';

  @override
  String variantsGenerated(int count) {
    return 'Generadas $count variantes';
  }

  @override
  String practiceQuestionsFrom(String subjectName) {
    return 'Practique preguntas de $subjectName';
  }

  @override
  String get practiceProgress => 'Progreso de la práctica';

  @override
  String get overallScore => 'Puntuación general';

  @override
  String get keepPracticing => '¡Siga practicando para mejorar su puntuación!';

  @override
  String sessionNumber(int number) {
    return 'Sesión $number';
  }

  @override
  String get selectFormat => 'Seleccione el formato de pregunta:';

  @override
  String get studySessionTracker => 'Seguimiento de sesiones de estudio';

  @override
  String get start => 'Iniciar';

  @override
  String get end => 'Finalizar';

  @override
  String get sessionComplete => 'Sesión completada';

  @override
  String get howManyQuestions => '¿Cuántas preguntas respondió?';

  @override
  String get questionsAnswered => 'Preguntas respondidas';

  @override
  String get skip => 'Omitir';

  @override
  String get askTutorHelp => 'Pedir ayuda al tutor';

  @override
  String get graphRenderer => 'Renderizador de gráficos';

  @override
  String get refreshGraph => 'Actualizar gráfico';

  @override
  String get validateGraphType => 'Validar tipo de gráfico';

  @override
  String get uploadData => 'Subir datos';

  @override
  String get uploadDataFile => 'Subir archivo de datos';

  @override
  String get orPasteDataDirectly => 'O pegue los datos directamente:';

  @override
  String get pasteDataHint => 'Pegue datos separados por comas...';

  @override
  String get graphTypeDetection => 'Detección de tipo de gráfico';

  @override
  String get autoDetectFromData => 'Detección automática desde datos:';

  @override
  String get lineGraph => 'Gráfico de líneas';

  @override
  String get barChart => 'Gráfico de barras';

  @override
  String get scatterPlot => 'Diagrama de dispersión';

  @override
  String get pieChart => 'Gráfico circular';

  @override
  String get tableChart => 'Tabla';

  @override
  String get flowchart => 'Diagrama de flujo';

  @override
  String get noData => 'Sin datos';

  @override
  String get llmValidation => 'Validación con LLM';

  @override
  String get useLlmToValidateGraph => 'Usar LLM para validar el gráfico:';

  @override
  String get describeWhatYouSee => 'Describa lo que ve en el gráfico...';

  @override
  String get validateWithLlm => 'Validar con LLM';

  @override
  String get validating => 'Validando...';

  @override
  String get renderedGraph => 'Gráfico generado';

  @override
  String get noDataUploaded => 'No hay datos subidos';

  @override
  String get uploadOrPasteData => 'Suba o pegue datos para visualizar';

  @override
  String get selectGraphType => 'Seleccione un tipo de gráfico para visualizar';

  @override
  String graphVisualization(String graphType) {
    return 'Visualización de $graphType';
  }

  @override
  String dataPointsCount(int count) {
    return 'Puntos de datos: $count';
  }

  @override
  String graphTypeSetTo(String graphType) {
    return 'Gráfico cambiado a $graphType';
  }

  @override
  String get uploadDataFileDialog => 'Subir archivo de datos';

  @override
  String get fileUploadImplemented =>
      'La funcionalidad de carga de archivos se implementaría aquí.';

  @override
  String get graphValidation => 'Validación de gráfico';

  @override
  String typeLabel(String graphType) {
    return 'Tipo: $graphType';
  }

  @override
  String get considerUsingPieChart =>
      'Considere usar un gráfico circular para conjuntos pequeños de datos';

  @override
  String get considerUsingBarChart =>
      'Considere usar un gráfico de barras para conjuntos grandes de datos';

  @override
  String get graphTypeMatchesData =>
      'El tipo de gráfico coincide con la estructura de datos';

  @override
  String get graphRefreshed => 'Gráfico actualizado';

  @override
  String get pleaseSelectGraphType =>
      'Por favor seleccione un tipo de gráfico primero';

  @override
  String get validationComplete => 'Validación completada';

  @override
  String validationFailed(String error) {
    return 'Validación fallida: $error';
  }

  @override
  String get graphTypeDetectionError => 'Error al detectar el tipo de gráfico';

  @override
  String get imageCaptured =>
      'Imagen capturada. Puede agregar notas en el campo de contenido arriba.';

  @override
  String cameraError(String error) {
    return 'Error de cámara: $error';
  }

  @override
  String get lessonScheduler => 'Planificador de lecciones';

  @override
  String get upcomingLessons => 'Próximas lecciones';

  @override
  String get selectSubjectLabel => 'Seleccionar materia';

  @override
  String get generateQuestionTypes => 'Generar tipos de preguntas';

  @override
  String get lessonProgress => 'Progreso de la lección';

  @override
  String percentComplete(int percent, int completed, int total) {
    return '$percent % Completado: $completed/$total preguntas generadas';
  }

  @override
  String get scheduleLesson => 'Programar lección';

  @override
  String get selectCalendarDate =>
      'Seleccione una fecha de calendario para la lección';

  @override
  String get done => 'Hecho';

  @override
  String get createNewLesson => 'Crear nueva lección';

  @override
  String get editExistingLesson => 'Editar lección existente';

  @override
  String get mcq => 'Opción múltiple';

  @override
  String get inputLabel => 'Entrada';

  @override
  String get graphLabel => 'Gráfico';

  @override
  String get quickGuideHelp => 'Ayuda de guía rápida';

  @override
  String get help => 'Ayuda';

  @override
  String get quickGuideIsThinking => 'Guía Rápida está pensando...';

  @override
  String get assistantResponding => 'El asistente está respondiendo';

  @override
  String get assistantResponseComplete => 'Respuesta completa';

  @override
  String get suggestedPrompts => 'Sugerencias';

  @override
  String get askAnything => 'Pregunte lo que sea...';

  @override
  String get sendMessage => 'Enviar mensaje';

  @override
  String get messageInputHint => 'Escriba su pregunta aquí';

  @override
  String get quickGuideHelpTitle => 'Ayuda de guía rápida';

  @override
  String get gotIt => 'Entendido';

  @override
  String get addAnswerBeforeSubmitting =>
      'Agregue una respuesta antes de enviar.';

  @override
  String get type => 'Tipo';

  @override
  String get pdfLabel => 'PDF';

  @override
  String get syllabusLabel => 'Plan de estudios';

  @override
  String subjectSyllabus(String subject) {
    return 'Plan de estudios de $subject';
  }

  @override
  String get textbookLabel => 'Libro de texto';

  @override
  String get videoLabel => 'Video';

  @override
  String get lectureNotesLabel => 'Apuntes de clase';

  @override
  String get externalResourceLabel => 'Recurso externo';

  @override
  String get imageLabel => 'Imagen';

  @override
  String get webPageLabel => 'Página web';

  @override
  String get audioLabel => 'Audio';

  @override
  String get documentLabel => 'Documento';

  @override
  String get typeYourAnswerHere => 'Escriba su respuesta aquí...';

  @override
  String get questionTypeNotSupported =>
      'Este tipo de pregunta aún no es compatible en esta vista.';

  @override
  String get multipleChoice => 'Opción múltiple';

  @override
  String get multipleSelect => 'Selección múltiple';

  @override
  String get textAnswer => 'Respuesta de texto';

  @override
  String get math => 'Matemáticas';

  @override
  String get essay => 'Ensayo';

  @override
  String get diagram => 'Diagrama';

  @override
  String get stepByStep => 'Paso a paso';

  @override
  String get audioRecording => 'Grabación de audio';

  @override
  String get canvas => 'Lienzo';

  @override
  String get fileUpload => 'Subir archivo';

  @override
  String get graphDrawing => 'Dibujo de gráfico';

  @override
  String difficultyLabel(String level) {
    return 'Dificultad: $level';
  }

  @override
  String get easy => 'Fácil';

  @override
  String get difficultyMedium => 'Mediano';

  @override
  String get hard => 'Difícil';

  @override
  String get selectAsAnswer => 'Seleccionar como respuesta';

  @override
  String get selectedRightOption => 'Opción correcta seleccionada';

  @override
  String get tryAgain => 'Intente de nuevo';

  @override
  String get drawHere => 'Dibuje aquí...';

  @override
  String get writeHere => 'Escriba aquí';

  @override
  String get undoLastStroke => 'Deshacer último trazo';

  @override
  String get redoLastStroke => 'Rehacer último trazo';

  @override
  String get openDrawingCanvas => 'Abrir lienzo de dibujo';

  @override
  String get clearAllDrawings => 'Borrar todos los dibujos';

  @override
  String get canvasIsEmpty => 'El lienzo está vacío';

  @override
  String drawingWithStrokes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Dibujo con $count trazos',
      one: 'Dibujo con 1 trazo',
    );
    return '$_temp0';
  }

  @override
  String get saveDrawing => 'Guardar dibujo';

  @override
  String get submitText => 'Enviar texto';

  @override
  String get drawingSaved => 'Dibujo guardado.';

  @override
  String get failedToSaveDrawing => 'Error al guardar el dibujo. Reintente.';

  @override
  String get drawingCanvas => 'Lienzo de dibujo';

  @override
  String get drawYourAnswer =>
      'Dibuje su respuesta en el lienzo usando su dedo o lápiz óptico';

  @override
  String get apiConfiguration => 'Configuración de API';

  @override
  String get configureApiKeys => 'Configurar claves API';

  @override
  String get configureApiKeysDescription =>
      'Ingrese sus credenciales de OpenRouter a continuación. Se utilizan para impulsar las funciones de IA.';

  @override
  String get openRouterApiKey => 'Clave API de OpenRouter';

  @override
  String get apiBaseUrl => 'URL base de la API';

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
      'Requerido para la generación de contenido con LLM. Obtenga su clave en https://openrouter.ai/keys';

  @override
  String get apiBaseUrlDescription =>
      'La URL del endpoint para el servicio de IA';

  @override
  String get saveApiKeys => 'Guardar claves API';

  @override
  String get apiKeyCannotBeEmpty => 'La clave API no puede estar vacía';

  @override
  String get customProviderBaseUrlRequired =>
      'Se requiere una URL base para un proveedor personalizado.';

  @override
  String get customBackupProviderBaseUrlRequired =>
      'Se requiere una URL base para un proveedor de respaldo personalizado.';

  @override
  String get apiKeysSavedSuccessfully => 'Claves API guardadas exitosamente';

  @override
  String get modelsBaseUrlRequired =>
      'Ingrese la URL base de la API para el proveedor Personalizado antes de cargar los modelos.';

  @override
  String get modelsInsecureEndpoint =>
      'El endpoint del proveedor no es válido o no es seguro. Use una URL https://, o una dirección localhost para Ollama.';

  @override
  String get unableToSaveApiConfig =>
      'No se puede guardar la configuración de API. Intente de nuevo.';

  @override
  String get currentSession => 'Sesión actual';

  @override
  String get noActiveSession => 'Sin sesión activa';

  @override
  String get tapStartToBegin => 'Toque iniciar para comenzar a rastrear';

  @override
  String get recentSessions => 'Sesiones recientes';

  @override
  String ofLabel(int count1, int count2) {
    return '$count1 de $count2';
  }

  @override
  String get viewAll => 'Ver todo';

  @override
  String get noSessionsYet => 'Sin sesiones todavía';

  @override
  String get startYourFirstSession => '¡Comience su primera sesión!';

  @override
  String get filterByDate => 'Filtrar por fecha';

  @override
  String get filterBySubject => 'Filtrar por materia';

  @override
  String get clearFilters => 'Limpiar filtros';

  @override
  String get clearFilterLabel => 'Limpiar';

  @override
  String get totalTime => 'Tiempo total';

  @override
  String get average => 'Promedio';

  @override
  String get noSessionsFoundForFilters =>
      'No se encontraron sesiones para los filtros seleccionados';

  @override
  String get tryAdjustingFilters => 'Intente ajustar sus filtros';

  @override
  String get startStudyingToTrack =>
      'Comience a estudiar para rastrear su progreso';

  @override
  String get sessionDeleted => 'Sesión eliminada';

  @override
  String get sessionRunningCannotDelete =>
      'Esta sesión aún está en curso. Detén el temporizador antes de eliminarla.';

  @override
  String get undo => 'Deshacer';

  @override
  String failedToDeleteSession(String error) {
    return 'Error al eliminar la sesión: $error';
  }

  @override
  String get deleteSession => 'Eliminar sesión';

  @override
  String get deleteSessionConfirmation =>
      '¿Está seguro de que desea eliminar esta sesión?';

  @override
  String get noQuestions => 'Sin preguntas';

  @override
  String questionsCountLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count preguntas',
      one: '1 pregunta',
    );
    return '$_temp0';
  }

  @override
  String correctOf(int correct, int total) {
    return 'Correctas: $correct/$total';
  }

  @override
  String get selectDateToFilter => 'Seleccione una fecha para filtrar sesiones';

  @override
  String get filterBySubjectTitle => 'Filtrar por materia';

  @override
  String get sessionHistory => 'Historial de sesiones';

  @override
  String get dashboard => 'Panel';

  @override
  String get studyDashboard => 'Panel de estudio';

  @override
  String get studyTime => 'Tiempo de estudio';

  @override
  String get planAdherence => 'Cumplimiento del plan';

  @override
  String get masteryOverview => 'Resumen de dominio';

  @override
  String get topicPerformance => 'Rendimiento por tema';

  @override
  String get achievements => 'Logros';

  @override
  String get exportCsv => 'Exportar CSV';

  @override
  String get instrumentation => 'Estadísticas de progreso';

  @override
  String get overall => 'General';

  @override
  String get thisWeek => 'Esta semana';

  @override
  String get lowAdherenceDays => 'Días bajos';

  @override
  String get adherenceWeeklyTrend => 'Tendencia de 7 días';

  @override
  String get totalTopics => 'Temas totales';

  @override
  String get mastered => 'Dominados';

  @override
  String masteredOfTotal(String mastered, String total) {
    return 'Dominados $mastered / $total';
  }

  @override
  String get topics => 'Temas';

  @override
  String get practiceAllWeakAreas => 'Practicar todas las áreas por mejorar';

  @override
  String get practiceThisTopic => 'Practicar este tema';

  @override
  String get noTopicDataYet =>
      'Aún no hay datos de temas. ¡Empiece a estudiar para ver su progreso!';

  @override
  String get masteryLevelNovice => 'Novato';

  @override
  String get masteryLevelBrowsing => 'Explorando';

  @override
  String get masteryLevelDeveloping => 'En desarrollo';

  @override
  String get masteryLevelProficient => 'Competente';

  @override
  String get masteryLevelExpert => 'Experto';

  @override
  String get masteryLevel => 'Nivel de dominio';

  @override
  String get bestStreak => 'Mejor racha';

  @override
  String progressCsvGenerated(int length) {
    return 'CSV de progreso generado ($length caracteres)';
  }

  @override
  String exportFailed(String error) {
    return 'Error al exportar: $error';
  }

  @override
  String get instrumentationDataExported =>
      'Datos de instrumentación exportados';

  @override
  String attemptsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count intentos',
      one: '1 intento',
    );
    return '$_temp0';
  }

  @override
  String get weakAreasAccuracy => 'Áreas por mejorar (precisión < 70 %)';

  @override
  String get uploadContent => 'Subir contenido';

  @override
  String get addStudyMaterials =>
      'Agregue materiales de estudio a su biblioteca';

  @override
  String get titleRequired => 'Título *';

  @override
  String get titleHint => 'p. ej. Notas del Capítulo 5';

  @override
  String get subjectOptional => 'Materia (opcional)';

  @override
  String get subjectAutoDetectHint =>
      'Si no elige una materia, la IA busca la que corresponde.';

  @override
  String get none => 'Ninguno';

  @override
  String get pasteText => 'Pegar texto';

  @override
  String get urlLink => 'URL / enlace';

  @override
  String get urlRequired => 'URL *';

  @override
  String get urlHint => 'https://example.com/notas';

  @override
  String get contentRequired => 'Contenido *';

  @override
  String get contentHint => 'Pegue su material de estudio aquí...';

  @override
  String get uploading => 'Subiendo...';

  @override
  String get fillRequiredFields =>
      'Por favor complete todos los campos requeridos.';

  @override
  String get contentUploadedSuccessfully => '¡Contenido subido exitosamente!';

  @override
  String uploadFailed(String error) {
    return 'Error al cargar: $error';
  }

  @override
  String get studentIdUnavailable =>
      'No se pudo cargar su perfil de estudiante. Intente de nuevo.';

  @override
  String selectedFilesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count archivos seleccionados',
      one: '1 archivo seleccionado',
    );
    return '$_temp0';
  }

  @override
  String get planSummary => 'Resumen del plan';

  @override
  String get total => 'Total';

  @override
  String get newTopics => 'nuevos';

  @override
  String get reviewTopics => 'revisión';

  @override
  String get coverage => 'Cobertura';

  @override
  String get summaryReviewTopics => 'Temas de repaso';

  @override
  String get summaryNewTopics => 'Temas nuevos';

  @override
  String focusLabel(String areas) {
    return 'Enfoque: $areas';
  }

  @override
  String get studyDay => 'Día de estudio';

  @override
  String get rest => 'Descanso';

  @override
  String get startTutoring => 'Iniciar tutoría';

  @override
  String questionsAndMinutes(int questions, int minutes) {
    return '${questions}P · ${minutes}min';
  }

  @override
  String topicQuestionsAndMinutes(int questions, int minutes) {
    return '${questions}P · ${minutes}min';
  }

  @override
  String get failedToGeneratePlan => 'Error al generar el plan';

  @override
  String get llmTaskManager => 'Administrador de tareas LLM';

  @override
  String activeCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count activas',
      one: '1 activa',
    );
    return '$_temp0';
  }

  @override
  String get noLlmTasksYet => 'Aún no hay tareas LLM';

  @override
  String modelLabel(String modelId) {
    return 'Modelo: $modelId';
  }

  @override
  String startedLabel(String time) {
    return 'Iniciado: $time';
  }

  @override
  String queuedAtLabel(String time) {
    return 'En cola desde $time';
  }

  @override
  String endedLabel(String time) {
    return 'Finalizado: $time';
  }

  @override
  String tokensAndCost(int count, String cost) {
    return 'Fichas: $count ($cost)';
  }

  @override
  String get cancelTask => 'Cancelar';

  @override
  String get testConnection => 'Probar conexión';

  @override
  String get testing => 'Probando...';

  @override
  String connectionSuccessful(int latency) {
    return '¡Conexión exitosa! Latencia: ${latency}ms';
  }

  @override
  String connectionFailed(String error) {
    return 'Conexión fallida: $error';
  }

  @override
  String sessionHistoryCsvGenerated(int length) {
    return 'CSV de historial de sesiones generado ($length caracteres)';
  }

  @override
  String dailyPlanTarget(int questions, int minutes) {
    return 'Hoy: ${questions}P, ${minutes}min';
  }

  @override
  String get noPlanForToday => 'Sin plan para hoy';

  @override
  String planAdjustmentSuggested(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count días',
      one: '1 día',
    );
    return 'Ha tenido $_temp0 de bajo cumplimiento del plan. ¿Desea ajustar su plan de estudio?';
  }

  @override
  String get adjustPlan => 'Ajustar plan';

  @override
  String get dismiss => 'Descartar';

  @override
  String get voiceInput => 'Entrada de voz';

  @override
  String get captureImage => 'Capturar imagen';

  @override
  String get camera => 'Cámara';

  @override
  String errorSavingSubject(String error) {
    return 'Error al guardar la materia: $error';
  }

  @override
  String failedToSaveSession(String error) {
    return 'Error al guardar la sesión: $error';
  }

  @override
  String get masteryChangesUnavailable =>
      'Cambios de dominio no disponibles para esta sesión';

  @override
  String get avgSession => 'Sesión Prom.';

  @override
  String get totalSessionsLabel => 'Sesiones totales';

  @override
  String get currentStreakLabel => 'Racha actual';

  @override
  String get sessionsByDayOfWeek => 'Sesiones por día de la semana';

  @override
  String get performanceMetrics => 'Métricas de rendimiento';

  @override
  String get studyTimeBySubject => 'Tiempo de estudio por materia';

  @override
  String get noStudyTimeRecorded => 'Aún no hay tiempo de estudio registrado';

  @override
  String daysCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count días',
      one: '1 día',
    );
    return '$_temp0';
  }

  @override
  String get noTopicsYetAddSome => '¿No hay temas? ¡Agregue algunos!';

  @override
  String get noLessonsUsePlanner =>
      '¿No hay lecciones? ¡Use el Planificador para generar!';

  @override
  String get mentor => 'Mentor';

  @override
  String get startAiTutoring => 'Iniciar tutoría IA';

  @override
  String get endLesson => 'Finalizar lección';

  @override
  String get typeYourMessage => 'Escriba su mensaje...';

  @override
  String get send => 'Enviar';

  @override
  String get progressReport => 'Informe de progreso';

  @override
  String get askMentorAnything => 'Pregúntele a su mentor...';

  @override
  String get mentorGreeting => 'Mentor IA';

  @override
  String get tutorEmptyTitle => '¿Qué le gustaría aprender?';

  @override
  String get tutorEmptyHint =>
      'Pida a su tutor que le explique un concepto o le muestre un ejemplo paso a paso.';

  @override
  String get tutorEmptyAction => 'Hacer una pregunta';

  @override
  String get startingLesson => 'Iniciando su lección...';

  @override
  String get lessonTimeEnded =>
      'El tiempo de lección terminó. Toque \'Finalizar Lección\' para terminar.';

  @override
  String get lessonComplete => 'Lección completada';

  @override
  String get errorOccurred => 'Ocurrió un error. Intente de nuevo.';

  @override
  String get remainingTopics => 'Pendientes';

  @override
  String get inProgress => 'En progreso';

  @override
  String get completed => 'Completado';

  @override
  String get notStarted => 'No iniciado';

  @override
  String blocksCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count bloques',
      one: '1 bloque',
    );
    return '$_temp0';
  }

  @override
  String get blockTypeExplanation => 'Explicación';

  @override
  String get blockTypeExample => 'Ejemplo';

  @override
  String get blockTypeExercise => 'Ejercicio';

  @override
  String get blockTypeSlide => 'Diapositiva';

  @override
  String get blockTypeQuiz => 'Cuestionario';

  @override
  String get blockTypeSummary => 'Resumen';

  @override
  String get blockTypeText => 'Texto';

  @override
  String get blockTypeVisual => 'Visual';

  @override
  String get blockTypeAnalogy => 'Analogía';

  @override
  String practiceModeType(String mode, String type) {
    return '$mode - $type';
  }

  @override
  String get examMode => 'Modo de examen';

  @override
  String get examModeDescription => 'Simulación de examen cronometrado';

  @override
  String get sourcePractice => 'Práctica por fuente';

  @override
  String get sourcePracticeDescription => 'Practique por fuente';

  @override
  String get noSourcesAvailable => 'No hay fuentes disponibles';

  @override
  String get sourcesLoadFailed => 'No se pudieron cargar las fuentes';

  @override
  String get noSourcesMatchFilters =>
      'Ninguna fuente coincide con los filtros actuales';

  @override
  String get howConfident => '¿Qué tan seguro está?';

  @override
  String get confidenceRatingOf => 'de';

  @override
  String get notConfidentAtAll => 'Nada seguro';

  @override
  String get slightlyConfident => 'Ligeramente seguro';

  @override
  String get moderatelyConfident => 'Moderadamente seguro';

  @override
  String get quiteConfident => 'Bastante seguro';

  @override
  String get veryConfident => 'Muy seguro';

  @override
  String get reviewMistakes => 'Revisar errores';

  @override
  String get reviewPendingMistakes => 'Revisar errores pendientes';

  @override
  String get reviewPendingMistakesDescription =>
      'Repractica errores de sesiones anteriores';

  @override
  String reviewMistakesDescription(int count) {
    return 'Revisar $count errores de esta sesión';
  }

  @override
  String get noMistakesToReview => 'No hay errores que revisar';

  @override
  String get redoIncorrectQuestions => 'Rehacer preguntas incorrectas';

  @override
  String get noAnswerProvided => 'No se proporcionó respuesta';

  @override
  String get correctAnswer => 'Respuesta correcta';

  @override
  String get practiceBySource => 'Practicar por fuente';

  @override
  String get practiceBySourceDescription =>
      'Seleccione una fuente para practicar preguntas';

  @override
  String fallbackOption(int number) {
    return 'Opción $number';
  }

  @override
  String get drawingSubmitted => 'Dibujo enviado';

  @override
  String unsupportedQuestionType(String type) {
    return 'Tipo de pregunta no compatible: $type';
  }

  @override
  String get todaysPlan => 'Plan de hoy';

  @override
  String get noStudyPlanToday => 'No hay plan de estudio para hoy';

  @override
  String questionsCountMetric(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count preguntas',
      one: '1 pregunta',
    );
    return '$_temp0';
  }

  @override
  String minutesCountMetric(int count) {
    return '$count min';
  }

  @override
  String get atRiskTopics => 'Temas en riesgo';

  @override
  String get noAtRiskTopics => 'No hay temas en riesgo. ¡Siga así!';

  @override
  String get readyToAdvance => 'Listo para avanzar';

  @override
  String get keepPracticingToUnlock =>
      '¡Siga practicando para desbloquear temas avanzados!';

  @override
  String get totalTopicsLabel => 'Total de temas';

  @override
  String get masteredLabel => 'Dominados';

  @override
  String get weakLabel => 'Por mejorar';

  @override
  String courseSessionLabel(String course, int number) {
    return '$course - Sesión $number';
  }

  @override
  String get quickGuideWelcomeMessage =>
      '¡Hola! Soy la Guía Rápida de StudyKing. ¡Pregúnteme lo que sea sobre sus estudios!';

  @override
  String get suggestedPromptExplain => 'Explica la fotosíntesis';

  @override
  String get suggestedPromptQuiz => 'Examíname de historia';

  @override
  String get suggestedPromptMath => 'Ayuda con problemas de matemáticas';

  @override
  String get quickGuideReplyNotSaved =>
      'La respuesta no se pudo guardar en la memoria de la conversación, por lo que podría faltar cuando vuelva a abrir la aplicación.';

  @override
  String get quickGuideHelpContent =>
      'Guía Rápida es su asistente de estudio con IA. Puede:\n\n• Hacer preguntas sobre cualquier materia\n• Solicitar explicaciones de conceptos\n• Obtener ayuda con problemas de práctica\n\n¡Solo escriba su pregunta y presione enviar!';

  @override
  String semanticsYouSaid(String message) {
    return 'Usted dijo: $message';
  }

  @override
  String semanticsQuickGuideSaid(String message) {
    return 'Guía Rápida dijo: $message';
  }

  @override
  String semanticsSendPrompt(String prompt) {
    return 'Enviar sugerencia: $prompt';
  }

  @override
  String get semanticsMessageInput => 'Campo de mensaje para guía rápida';

  @override
  String get fallbackGeneralResponse =>
      '¡Esa es una pregunta interesante! Déjeme ayudarle a entenderla mejor.';

  @override
  String get quickGuideSystemPrompt =>
      'Es la Guía Rápida de StudyKing, un asistente de estudio de IA útil. Proporciona respuestas concisas y educativas. Ayuda con explicaciones, preguntas de examen y problemas matemáticos. Responde en español de manera conversacional.';

  @override
  String get mentorSystemPrompt =>
      'Eres un mentor de IA conocedor y alentador para un estudiante. Tu función es guiar su viaje de aprendizaje, proporcionar motivación y ayudarlos a desarrollar hábitos de estudio efectivos. Mantén las respuestas concisas, solidarias y procesables.';

  @override
  String get mentorSystemPromptScheduling =>
      'IMPORTANTE: Cuando el estudiante pregunte sobre programar lecciones, crear planes o reprogramar, tu respuesta debe reconocer la solicitud e indicar que presentarás una propuesta de confirmación. No digas ni impliques que la programación o el cambio de plan se ha comprometido o completado. Usa lenguaje condicional como \"Puedo ayudarte con eso\", \"Déjame verificar la disponibilidad\" o \"Prepararé una propuesta para que la confirmes\". Después de tu respuesta, el sistema presentará un diálogo de confirmación al estudiante antes de aplicar cualquier cambio.';

  @override
  String get aboutApplicationName => 'StudyKing';

  @override
  String get aboutVersion => 'Versión no disponible';

  @override
  String get aboutLegalese => '© 2026 StudyKing.';

  @override
  String get activeLessonTimer =>
      'Tiene un temporizador de lección activo. ¿Salir de todas formas?';

  @override
  String get unknownModelId => 'unknown-model';

  @override
  String get unknownProviderName => 'Desconocido';

  @override
  String get examDateOptionalLabel => 'Fecha de examen (opcional):';

  @override
  String get lessonFallbackTitle => 'Lección';

  @override
  String lessonFallbackContent(String topicTitle) {
    return 'Estudie los conceptos clave de $topicTitle. Concéntrese en entender los principios fundamentales.';
  }

  @override
  String get lessonPlanFallbackTitle => 'Plan de lección para esta sesión';

  @override
  String errorWithMessage(String error) {
    return 'Error: $error';
  }

  @override
  String get durationSeparator => ' ';

  @override
  String get accessibility => 'Accesibilidad';

  @override
  String get experimentalMode => 'Modo experimental';

  @override
  String get experimentalModeDescription =>
      'Pruebe ideas de interfaz que aún están en desarrollo. Sus datos de estudio no se ven afectados.';

  @override
  String get interfaceStyle => 'Estilo de interfaz';

  @override
  String get interfaceStyleStandard => 'Estándar';

  @override
  String get interfaceStyleStandardDescription =>
      'El aspecto habitual de StudyKing';

  @override
  String get interfaceStyle1999 => '1999';

  @override
  String get interfaceStyle1999Description =>
      'Lluvia, grano de película y una torre del reloj';

  @override
  String get interfaceStyle2077 => '2077';

  @override
  String get interfaceStyle2077Description =>
      'Una ciudad en la ventana, luz sobre la mesa';

  @override
  String get cityArrivalCaption => 'El tiempo corre hacia adelante';

  @override
  String cityCoverDue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'repasos pendientes',
      one: 'repaso pendiente',
    );
    return '$_temp0';
  }

  @override
  String get cityCoverClear => 'Nada pendiente';

  @override
  String get cityCoverClearNote =>
      'Practique algo nuevo o vuelva a un tema que le guste.';

  @override
  String get interfaceStyleHighContrastNote =>
      'El modo de alto contraste está activado, por lo que se muestra la interfaz estándar. Desactívelo para ver los demás estilos.';

  @override
  String get interfaceStyleReplay => 'Repetir la apertura';

  @override
  String get archiveRewindCaption => 'La lluvia vuelve a subir';

  @override
  String get archiveCoverTitle => 'Antes de que cese la lluvia';

  @override
  String get highContrastMode => 'Modo de alto contraste';

  @override
  String get highContrastDescription =>
      'Aumente el contraste para mejor visibilidad';

  @override
  String get largeTouchTargets => 'Objetivos táctiles grandes';

  @override
  String get largeTouchTargetsDescription =>
      'Aumente el tamaño de los objetivos táctiles';

  @override
  String get reduceMotion => 'Reducir movimiento';

  @override
  String get reduceMotionDescription =>
      'Reducir o desactivar animaciones de movimiento';

  @override
  String get errorNetworkConnection =>
      'No se puede conectar al servidor. Verifique su conexión a internet e intente de nuevo.';

  @override
  String get errorApiKeyMissing =>
      'Se requiere una clave API. Configúrela en Ajustes.';

  @override
  String get errorInvalidApiKey =>
      'Clave API no válida. Verifique sus credenciales en Ajustes.';

  @override
  String get errorApiRateLimit =>
      'Demasiadas solicitudes. Espere un momento e intente de nuevo.';

  @override
  String get errorApiNotFound => 'El recurso solicitado no fue encontrado.';

  @override
  String get errorApiInternalServer =>
      'El servidor encontró un error. Intente de nuevo más tarde.';

  @override
  String get errorDatabase =>
      'Ocurrió un error de base de datos. Intente de nuevo.';

  @override
  String get errorPdfParse =>
      'No se puede analizar el archivo PDF. Asegúrese de que sea un PDF válido.';

  @override
  String get errorContentGeneration =>
      'Error al generar contenido. Intente de nuevo.';

  @override
  String get errorLlmUnavailable =>
      'El servicio de IA no está disponible temporalmente. Intente de nuevo.';

  @override
  String get errorApiAuth =>
      'Error de autenticación. Verifique sus credenciales de API.';

  @override
  String get errorUnexpected =>
      'Ocurrió un error inesperado. Intente de nuevo.';

  @override
  String get retryConnection => 'Reintentar conexión';

  @override
  String get retryAfterWait => 'Reintentar después';

  @override
  String get weeklyActivity => 'Actividad semanal';

  @override
  String get totalAttempts => 'Intentos totales';

  @override
  String get accuracyNotAvailable => '–';

  @override
  String get attemptsToday => 'Intentos hoy';

  @override
  String get dailyActivity => 'Hoy';

  @override
  String get heatmapTitle => 'Actividad diaria';

  @override
  String get heatmapZeroQuestions => '0 preguntas';

  @override
  String heatmapQuestionsOrMore(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString+';
  }

  @override
  String get heatmapNoActivity => 'Sin actividad';

  @override
  String heatmapTooltip(
    String date,
    int attempts,
    String accuracy,
    String focusTime,
    int sessions,
  ) {
    return '$date: $attempts preguntas, $accuracy precisión, $focusTime enfoque, $sessions sesiones';
  }

  @override
  String get topicsLabel => 'Temas';

  @override
  String get readiness => 'Preparación';

  @override
  String get confidence => 'Confianza';

  @override
  String get forgettingRisk => 'Riesgo de olvido';

  @override
  String get reviewUrgency => 'Urgencia de repaso';

  @override
  String get lastAttempted => 'Último intento';

  @override
  String get lastUpdated => 'Última actualización';

  @override
  String get accuracyTrend => 'Tendencia de precisión';

  @override
  String accuracyTrendSummary(
    int count,
    int correct,
    String percent,
    String last,
  ) {
    return 'Tendencia de precisión en los últimos $count intentos: $correct correctos ($percent de precisión), último $last.';
  }

  @override
  String get loadingSyllabusProgress =>
      'Cargando progreso del plan de estudios...';

  @override
  String pageIndicatorAria(int count, int total) {
    return 'Página $count de $total';
  }

  @override
  String get overallMastery => 'Dominio general';

  @override
  String get avgTime => 'Tiempo Prom.';

  @override
  String get badges => 'Insignias';

  @override
  String get sessionHistoryExport => 'Historial de sesiones';

  @override
  String get progressExportedCsv => 'Progreso exportado a CSV';

  @override
  String get sessionHistoryExportedCsv =>
      'Historial de sesiones exportado a CSV';

  @override
  String get exportPdf => 'Exportar PDF';

  @override
  String get sessionHistoryExportedPdf =>
      'Historial de sesiones exportado a PDF';

  @override
  String get sessionHistoryExportedJson =>
      'Historial de sesiones exportado a JSON';

  @override
  String get labelJson => 'JSON';

  @override
  String get unsavedChanges => 'Cambios sin guardar';

  @override
  String get unsavedChangesDescription =>
      'Tiene cambios sin guardar. ¿Está seguro de que quiere descartarlos?';

  @override
  String get discard => 'Descartar';

  @override
  String get goToSettings => 'Ir a Ajustes';

  @override
  String get failedToLoadLesson =>
      'Error al cargar la lección. Verifique su conexión e intente de nuevo.';

  @override
  String get failedToStartPractice => 'Error al iniciar la sesión de práctica';

  @override
  String get aiTutor => 'Tutor IA';

  @override
  String get interactiveConversationalLessons =>
      'Lecciones conversacionales interactivas';

  @override
  String get personalStudyAssistantPlanner =>
      'Asistente personal de estudio y planificador';

  @override
  String get quickGuidePracticeSubtitle => 'Práctica adaptativa de preguntas';

  @override
  String get quickGuideLessonsSubtitle => 'Lecciones guiadas por tema';

  @override
  String get quickGuidePlannerSubtitle => 'Planifique y programe su estudio';

  @override
  String get quickGuideFocusSubtitle =>
      'Sesiones de concentración cronometradas';

  @override
  String get chooseStudyMode => 'Elija un modo de estudio';

  @override
  String get clearConversation => 'Borrar conversación';

  @override
  String get senderYou => 'Usted';

  @override
  String get senderTutor => 'Tutor';

  @override
  String get senderSystem => 'Sistema';

  @override
  String remainingMinLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count min restantes',
      one: '1 min restante',
    );
    return '$_temp0';
  }

  @override
  String correctCountLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count correctas',
      one: '1 correcta',
    );
    return '$_temp0';
  }

  @override
  String get subjectDue => 'Pendientes';

  @override
  String get subjectLastStudied => 'Último estudio';

  @override
  String get mentorAskNext => '¿Qué debo estudiar ahora?';

  @override
  String get mentorAskWeek => 'Planifica mi semana';

  @override
  String get mentorAskProgress => '¿Cómo voy?';

  @override
  String get mentorAskMove => 'Cambia una de mis lecciones';

  @override
  String get mentorAskGoal => 'Fija una meta para este trimestre';

  @override
  String get mentorAskMotivation => 'Dame ánimo';

  @override
  String get mentorWelcomeBody =>
      'Puedo ayudar con:\n• Programar y reprogramar lecciones\n• Revisar su progreso de estudio\n• Planificar objetivos de estudio a largo plazo\n• Motivación y ánimo\n• Decidir qué estudiar a continuación\n\n¿Cómo puedo ayudarle hoy?';

  @override
  String readyToLearnAbout(String topic) {
    return 'Estoy listo para aprender sobre $topic. ¡Enséñeme!';
  }

  @override
  String scheduledLessonGreeting(String topic) {
    return 'Bienvenido a mi lección programada sobre $topic. ¡Estoy listo para aprender!';
  }

  @override
  String get scheduledLessonSystemContext =>
      'Nota: Este estudiante ha programado esta sesión de lección con antelación. La sesión tiene una duración fija establecida en su plan de estudio. Reconoce adecuadamente la naturaleza programada y respeta el límite de tiempo.';

  @override
  String correctCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count correctas',
      one: '1 correcta',
    );
    return '$_temp0';
  }

  @override
  String paceLabel(int pace) {
    return '$pace % ritmo';
  }

  @override
  String get errorWithResponse =>
      'Lo siento, encontré un error. Intente de nuevo.';

  @override
  String get mentorRejectionResponse =>
      '¡No hay problema! No haré ningún cambio. Avíseme si necesita algo más.';

  @override
  String get mentorNoLessonsScheduled =>
      'Aún no tiene lecciones programadas. ¿Le gustaría que le ayude a crear un plan de estudio? Puedo ayudarle a establecer sesiones de estudio regulares para sus materias.';

  @override
  String get mentorUpcomingLessonsHeader =>
      'Aquí están sus próximas lecciones:\n';

  @override
  String mentorLessonEntry(String topic, String date, int duration) {
    return '• $topic el $date ($duration min)\n';
  }

  @override
  String get mentorReschedulePrompt =>
      '\n¿Le gustaría reprogramar alguna de estas?';

  @override
  String get mentorPlanningWhichLesson =>
      '¿A qué lección se refiere? Dígame el tema o la hora de la lección que quiere cambiar:';

  @override
  String mentorRecentSessionOnDate(String date) {
    return 'Su sesión de estudio más reciente fue el $date. ¿Le gustaría programar una nueva lección?';
  }

  @override
  String get mentorNotStarted =>
      'Parece que aún no ha empezado. ¿Le gustaría que le ayude a programar su primera lección?';

  @override
  String get mentorScheduleError =>
      'Tuve problemas al consultar su horario. Inténtelo de nuevo más tarde.';

  @override
  String get mentorProgressError =>
      'Tuve problemas al generar su informe de progreso. Inténtelo de nuevo más tarde.';

  @override
  String get mentorNotStartedStudying =>
      '¡Aún no ha empezado a estudiar! ¿Le gustaría que le ayude a crear un plan de estudio para empezar?';

  @override
  String get mentorToday => 'hoy';

  @override
  String mentorDaysAgo(int daysCount) {
    String _temp0 = intl.Intl.pluralLogic(
      daysCount,
      locale: localeName,
      other: 'hace $daysCount días',
      one: 'hace 1 día',
    );
    return '$_temp0';
  }

  @override
  String mentorInactiveDays(int daysCount) {
    return 'Noté que no ha estudiado en $daysCount días. ¿Le gustaría programar una sesión de estudio para retomar el ritmo? ¡La constancia es clave para progresar!';
  }

  @override
  String mentorGreatJobStayingActive(String daysAgo) {
    return '¡Buen trabajo manteniéndose activo! Su última sesión de estudio fue $daysAgo. ¡Siga así!';
  }

  @override
  String get mentorWelcomeStart =>
      '¡Bienvenido! Comencemos con sus estudios. ¿Le gustaría programar una lección?';

  @override
  String get mentorActivityCheckError =>
      'Tuve problemas al verificar su actividad. ¿Cómo puedo ayudarle hoy?';

  @override
  String mentorRescheduledConfirmation(String topic) {
    return 'He notado el cambio. Su lección \"$topic\" ha sido reprogramada. ¿Hay algo más en lo que pueda ayudar?';
  }

  @override
  String get mentorNewSessionAdded =>
      '¡Genial! He agregado una nueva sesión de estudio a su horario. Puede revisar los detalles en su planificador.';

  @override
  String get mentorChangesDone =>
      '¡Listo! Los cambios se han realizado en su horario.';

  @override
  String get mentorAccuracy => 'Precisión';

  @override
  String get mentorBadges => 'Insignias';

  @override
  String get mentorRecommendationsSection => 'Recomendaciones';

  @override
  String get mentorProgressReportTitle =>
      '📊 Su Informe de Progreso de Estudio\n';

  @override
  String mentorOverallAccuracy(String accuracy, String correct, String total) {
    return 'Precisión General: $accuracy% ($correct/$total correctas)';
  }

  @override
  String mentorTotalStudyTime(String hours) {
    return 'Tiempo Total de Estudio: $hours horas';
  }

  @override
  String mentorWeeklyActivity(String attempts) {
    return 'Actividad Semanal: $attempts intentos';
  }

  @override
  String mentorCompletedLessons(String count) {
    return 'Lecciones Completadas: $count';
  }

  @override
  String mentorTopicsStudied(String count) {
    return 'Temas Estudiados: $count';
  }

  @override
  String get mentorAreasNeedingAttention => '\nÁreas que necesitan atención:';

  @override
  String mentorTopicAccuracyEntry(String topic, int accuracy) {
    return '• $topic (precisión: $accuracy%)';
  }

  @override
  String get mentorBadgesEarned => '\nInsignias obtenidas:';

  @override
  String mentorBadgeEntry(String name, String description) {
    return '• $name: $description';
  }

  @override
  String get mentorRecommendations => '\nRecomendaciones:';

  @override
  String mentorRecommendationEntry(String message) {
    return '• $message';
  }

  @override
  String get mentorProgressReportError =>
      'No se pudo generar el informe de progreso. Inténtelo de nuevo más tarde.';

  @override
  String get mentorApiKeyMissing => 'Servicio de IA no configurado.';

  @override
  String get mentorFirstSteps =>
      '• Crear un plan de estudio. Pruebe con «Organiza mis estudios para 30 días».\n• Empezar con un programa estándar. Pruebe con «Sugiere un programa».\n• Subir el temario o sus apuntes.\n\n¿Qué opción prefiere?';

  @override
  String get mentorNoSubjects =>
      'Aún no ha añadido ninguna materia. ¿Le gustaría ayuda para configurar su primera materia?';

  @override
  String get mentorDoingWell =>
      '¡Lo está haciendo bien! ¿Le gustaría revisar su progreso, programar una nueva lección o practicar algunas preguntas?';

  @override
  String get roadmaps => 'Rutas de aprendizaje';

  @override
  String get createRoadmap => 'Crear ruta de aprendizaje';

  @override
  String get roadmapGoal => 'Meta de aprendizaje';

  @override
  String get roadmapGoalHint => 'p. ej., Quiero aprender Python en 90 días';

  @override
  String get generateRoadmap => 'Generar ruta de aprendizaje';

  @override
  String get milestones => 'Hitos';

  @override
  String get milestone => 'Hito';

  @override
  String milestoneShort(int order) {
    return 'H$order';
  }

  @override
  String get targetCompletion => 'Finalización prevista';

  @override
  String get noRoadmapsYet => 'Aún no hay rutas de aprendizaje';

  @override
  String get timeline => 'Cronología';

  @override
  String completionOfValue(String value) {
    return '$value Completo';
  }

  @override
  String milestoneOfWithDeadline(String title, String deadline) {
    return '$title - Vence $deadline';
  }

  @override
  String get toggleSlideControls =>
      'Mostrar u ocultar los controles de las diapositivas';

  @override
  String get noQuestionsMatchFilters =>
      'Ninguna pregunta coincide con los filtros';

  @override
  String get weakTopicAlerts => 'Recordatorios de temas débiles';

  @override
  String get weakTopicAlertsDescription =>
      'Avisos sobre los temas que menos dominas.';

  @override
  String get milestoneStatusOverdue => 'Atrasado';

  @override
  String get milestoneStatusUpcoming => 'Próximo';

  @override
  String get enableNotifications => 'Habilitar notificaciones';

  @override
  String get notificationPreferences => 'Preferencias de notificaciones';

  @override
  String get notifPlatformUnsupported =>
      'Las notificaciones del sistema no son compatibles con esta plataforma.';

  @override
  String get notifPlatformLimited =>
      'No se pueden programar recordatorios del sistema en esta plataforma; los recordatorios solo funcionan mientras la aplicación está abierta.';

  @override
  String get notifPermissionDenied =>
      'Se denegó el permiso de notificaciones. Permítalo en la configuración del dispositivo para recibir recordatorios.';

  @override
  String get dailyReminders => 'Recordatorios diarios';

  @override
  String get revisionReminders => 'Recordatorios de revisión';

  @override
  String get overworkAlerts => 'Alertas de sobrecarga';

  @override
  String get planAdjustmentNotifications => 'Alertas de ajuste de plan';

  @override
  String get quietHours => 'Horas de silencio';

  @override
  String get quietHoursStart => 'Inicio horas de silencio';

  @override
  String get quietHoursEnd => 'Fin horas de silencio';

  @override
  String get exportComprehensiveReport => 'Exportar informe completo';

  @override
  String get comprehensiveCsv => 'CSV completo';

  @override
  String get comprehensivePdf => 'PDF completo';

  @override
  String get comprehensiveJson => 'JSON completo';

  @override
  String get comprehensiveReportExported => 'Informe completo exportado';

  @override
  String get exportCsvDetail =>
      'CSV: estadísticas generales, dominio de temas, todos los intentos (uno por fila), tendencia semanal, insignias.';

  @override
  String get exportPdfDetail =>
      'PDF: informe formateado con tablas, gráficos y desgloses de dominio adecuados para impresión.';

  @override
  String get exportJsonDetail =>
      'JSON: exportación de datos estructurados para análisis programático.';

  @override
  String get exportProgressCsvDetail =>
      'CSV de estadísticas: resumen de estadísticas y visión general del progreso (más ligero que el CSV completo).';

  @override
  String get exportInstrumentationDetail =>
      'Analíticas de Progreso: métricas de adherencia al plan y mejora de dominio para análisis.';

  @override
  String get exportAction => 'Exportar';

  @override
  String get exportCsvPrompt =>
      'Exporte su informe de progreso completo como CSV.';

  @override
  String get exportPdfPrompt =>
      'Exporte su informe de progreso completo como PDF.';

  @override
  String get exportJsonPrompt =>
      'Exporte su informe de progreso completo como JSON.';

  @override
  String get exportProgressCsvPrompt =>
      'Exporte sus estadísticas de progreso como CSV.';

  @override
  String get exportInstrumentationPrompt =>
      'Exporte sus datos de análisis de progreso.';

  @override
  String get exportCancelled => 'Exportación cancelada';

  @override
  String get shareResultUnavailable =>
      'Se compartió, pero este dispositivo no puede confirmar el resultado';

  @override
  String get exportFullReportHint =>
      'Todos los intentos, dominio de temas, tendencia semanal e insignias, en PDF, CSV o JSON.';

  @override
  String get exportProgressOnlyTitle => 'Solo resumen del progreso';

  @override
  String get exportProgressOnlyHint =>
      'Estadísticas resumidas sin los intentos individuales, en CSV.';

  @override
  String get exportOtherTitle => 'Historial, estadísticas y copia de seguridad';

  @override
  String get backupRestoreHint =>
      'Para una copia de seguridad completa (materias, preguntas, configuraciones), vaya a Ajustes > Copia de seguridad y Restauración.';

  @override
  String get activeRoadmaps => 'Rutas de aprendizaje activas';

  @override
  String get completedRoadmaps => 'Rutas de aprendizaje completadas';

  @override
  String get progressBySubject => 'Progreso por materia';

  @override
  String weekNumber(int number) {
    return 'Semana $number';
  }

  @override
  String milestoneForWeek(int number) {
    return 'Hito de la semana $number';
  }

  @override
  String get markschemeUnavailable =>
      'No hay esquema de calificación disponible';

  @override
  String get answerTooShort =>
      'La respuesta es demasiado corta. Proporcione más detalles.';

  @override
  String get goodResponseLength => 'Buena longitud de respuesta.';

  @override
  String get answerTooShortForCredit =>
      'Respuesta demasiado corta para crédito completo.';

  @override
  String get noDrawingDetected =>
      'No se detectó dibujo. Por favor, dibuje algo.';

  @override
  String get invalidDrawingData =>
      'Datos de dibujo inválidos. Por favor, vuelva a dibujar.';

  @override
  String get allStepsIdentified => 'Todos los pasos requeridos identificados.';

  @override
  String get specialHandlingRequired =>
      'Este tipo de pregunta requiere manejo especial.';

  @override
  String get someAnswersIncorrect => 'Algunas respuestas son incorrectas';

  @override
  String correctAnswerIs(String answer) {
    return 'La respuesta correcta es: $answer';
  }

  @override
  String get markschemeSteps => 'Pasos de calificación';

  @override
  String allStepsFormat(int count) {
    return '¡Los $count pasos se han identificado correctamente!';
  }

  @override
  String partialStepsFormat(int matched, int total, String missing) {
    return 'Identificó $matched de $total pasos. Faltan: $missing';
  }

  @override
  String noStepsFormat(String steps) {
    return 'No se encontraron pasos requeridos en su respuesta. Pasos clave a incluir: $steps';
  }

  @override
  String get allRequiredStepsMissing => 'Faltan algunos pasos requeridos';

  @override
  String get focusMode => 'Estudio';

  @override
  String get newFocusSession => 'Nueva sesión de enfoque';

  @override
  String get refreshStats => 'Actualizar estadísticas';

  @override
  String get focusStorageUnavailable =>
      'El almacenamiento de las sesiones de enfoque no está disponible';

  @override
  String get focusStorageUnavailableBody =>
      'Sus resultados de práctica no se pueden guardar en este momento. Verifique el almacenamiento del dispositivo e inténtelo de nuevo.';

  @override
  String errorStartingSession(String error) {
    return 'Error al iniciar sesión: $error';
  }

  @override
  String get dailyLimitReached => 'Límite diario alcanzado';

  @override
  String get dailyLimitReachedBody =>
      'Ha alcanzado su límite diario de estudio. ¡Bien hecho! Descanse y vuelva mañana.';

  @override
  String get breakTime => '¡Descanso!';

  @override
  String get breakOver => 'Su descanso ha terminado';

  @override
  String sessionCompleted(int minutes) {
    return 'Sesión completada: ${minutes}m';
  }

  @override
  String get focus => 'Estudio';

  @override
  String focusForMinutes(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: 'Enfóquese por $minutes minutos',
      one: 'Enfóquese por 1 minuto',
    );
    return '$_temp0';
  }

  @override
  String get focusTime => 'Tiempo de enfoque';

  @override
  String get timerRemaining => 'restante';

  @override
  String get timerPaused => 'PAUSADO';

  @override
  String get title => 'Título';

  @override
  String get timerDone => '¡TERMINADO!';

  @override
  String get resume => 'Reanudar';

  @override
  String get resumeSessionTitle => '¿Reanudar la sesión?';

  @override
  String resumeSessionBody(int answered, int total) {
    return 'Tiene una sesión sin terminar con $answered de $total preguntas respondidas. ¿Desea continuar donde la dejó?';
  }

  @override
  String get examDraftExpiredTitle => 'Borrador de examen caducado';

  @override
  String examDraftExpiredBody(int answered, int total, int minutes) {
    return 'Este examen sin terminar es más antiguo que su límite de $minutes minutos, así que no se puede reanudar. Se respondieron $answered de $total preguntas. ¿Ver el resultado o descartar el borrador?';
  }

  @override
  String get viewResults => 'Ver resultados';

  @override
  String get pause => 'Pausar';

  @override
  String get markComplete => 'Marcar como completado';

  @override
  String get csvOverallStats => 'ESTADÍSTICAS GENERALES';

  @override
  String get csvTopicMastery => 'DOMINIO DE TEMAS';

  @override
  String get csvAllAttempts => 'TODOS LOS INTENTOS';

  @override
  String get csvWeeklyTrend => 'TENDENCIA SEMANAL';

  @override
  String get csvBadges => 'INSIGNIAS';

  @override
  String get csvColTotalAttempts => 'Intentos totales';

  @override
  String get csvColCorrect => 'Correctas';

  @override
  String get csvColAccuracy => 'Precisión (%)';

  @override
  String get csvColAvgTime => 'Tiempo Prom. (s)';

  @override
  String get csvColTotalHours => 'Horas totales';

  @override
  String get csvColWeeklyActivity => 'Actividad semanal';

  @override
  String get csvColDailyActivity => 'Actividad diaria';

  @override
  String get csvColTopicsStudied => 'Temas estudiados';

  @override
  String get csvColTopicId => 'ID del tema';

  @override
  String get csvColMasteryLevel => 'Nivel de dominio';

  @override
  String get csvColLastPracticed => 'Última práctica';

  @override
  String get csvColReviewUrgency => 'Urgencia de revisión';

  @override
  String get csvColQuestionId => 'ID de pregunta';

  @override
  String get csvColSubjectId => 'ID de materia';

  @override
  String get csvColTime => 'Tiempo (s)';

  @override
  String get csvColTimestamp => 'Marca de tiempo';

  @override
  String get csvColWeek => 'Semana';

  @override
  String get csvColAttempts => 'Intentos';

  @override
  String get csvColImprovement => 'Mejora';

  @override
  String get csvColBadgeName => 'Nombre de insignia';

  @override
  String get csvColBadgeDescription => 'Descripción';

  @override
  String get csvColDateUnlocked => 'Fecha de desbloqueo';

  @override
  String get pdfProgressReport => 'Informe de progreso StudyKing';

  @override
  String pdfGenerated(String date) {
    return 'Generado: $date';
  }

  @override
  String pdfStudentId(String id) {
    return 'ID de Estudiante: $id';
  }

  @override
  String get pdfOverallStatistics => 'Estadísticas generales';

  @override
  String get pdfMetric => 'Métrica';

  @override
  String get pdfValue => 'Valor';

  @override
  String get pdfTopicMasteryBreakdown => 'Desglose de dominio de temas';

  @override
  String get pdfTableAttempts => 'Intentos';

  @override
  String get pdfTableLevel => 'Nivel';

  @override
  String get pdfTableTopic => 'Tema';

  @override
  String get pdfBadgesEarned => 'Insignias obtenidas';

  @override
  String get pdfRecentActivitySummary => 'Resumen de actividad reciente';

  @override
  String get pdfNoMasteryData => 'Aún no hay datos de dominio.';

  @override
  String get pdfNoBadges => 'Aún no hay insignias. ¡Sigue estudiando!';

  @override
  String pdfSomeDataUnavailable(String sections) {
    return 'No se pudieron cargar algunos datos y se muestran como cero o vacíos: $sections';
  }

  @override
  String pdfTotalAttemptsRecorded(int count) {
    return 'Intentos totales registrados: $count';
  }

  @override
  String pdfDateRange(String start, String end) {
    return 'Rango de fechas: $start a $end';
  }

  @override
  String pdfCorrectFraction(int correct, int total) {
    return 'Correctas: $correct/$total';
  }

  @override
  String get gettingStarted => 'Primeros pasos';

  @override
  String get gettingStartedDesc =>
      'Complete estos pasos para aprovechar al máximo StudyKing';

  @override
  String get addSubjectDesc =>
      'Cree su primera materia para organizar su material de estudio';

  @override
  String get uploadMaterial => 'Subir material de estudio';

  @override
  String get uploadAndAnalyze => 'Subir y analizar';

  @override
  String get uploadMaterialDesc =>
      'Suba PDFs, notas y bancos de preguntas para comenzar';

  @override
  String get takePracticeQuiz => 'Realice su primer cuestionario de práctica';

  @override
  String get takePracticeQuizDesc =>
      'Ponga a prueba sus conocimientos con preguntas de práctica adaptativas';

  @override
  String get scheduleAiTutor => 'Programar una sesión con el tutor de IA';

  @override
  String get scheduleAiTutorDesc =>
      'Reciba tutoría personalizada uno a uno con IA';

  @override
  String get nextStep => 'Siguiente paso';

  @override
  String topicsAutoCreated(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count temas auto-creados del plan de estudios',
      one: '1 tema auto-creado del plan de estudios',
    );
    return '$_temp0';
  }

  @override
  String get fileSaved => 'Archivo guardado exitosamente';

  @override
  String get fileShared => 'Archivo compartido exitosamente';

  @override
  String get noBadgesYet => 'Aún no hay logros. ¡Sigue estudiando!';

  @override
  String get noOptionsAvailable => 'No hay opciones disponibles';

  @override
  String get subjectProgress => 'Progreso de la materia';

  @override
  String get pendingActions => 'Acciones pendientes';

  @override
  String get scheduledLessons => 'Lecciones programadas';

  @override
  String get regeneratePlan => 'Regenerar plan';

  @override
  String get regeneratePlanConfirm =>
      '¿Regenerar este plan? Su cronograma y ritmo actuales se reemplazarán y esto no se puede deshacer.';

  @override
  String get viewAllLessons => 'Ver todas las lecciones';

  @override
  String get change => 'Cambiar';

  @override
  String get scheduling => 'Programando...';

  @override
  String get accept => 'Aceptar';

  @override
  String get scheduleALesson => 'Programar una lección';

  @override
  String get rescheduleLesson => 'Reprogramar lección';

  @override
  String get planAdjustmentTitle => 'Ajuste de plan sugerido';

  @override
  String get createPlanActionTitle => 'Crear plan de estudio';

  @override
  String createPlanActionDetail(String course, int days) {
    return 'Un plan de $days días para $course';
  }

  @override
  String get planChangedSinceProposal =>
      'El plan activo cambió desde que se hizo esta propuesta, así que no se creó nada. Pida a su mentor que proponga el plan de nuevo.';

  @override
  String get rescheduleChangedSinceProposal =>
      'La lección cambió desde que se propuso esta reprogramación, así que no se movió. Pida a su mentor que proponga la reprogramación de nuevo.';

  @override
  String get planChangedSinceChangeProposal =>
      'El plan activo cambió desde que se hizo esta propuesta, así que no se modificó nada. Pida a su mentor que proponga el cambio de nuevo.';

  @override
  String get cancelChangedSinceProposal =>
      'La lección cambió desde que se propuso esta cancelación, así que no se canceló. Pida a su mentor que la proponga de nuevo.';

  @override
  String get cancelLessonActionTitle => 'Cancelar lección';

  @override
  String get changePlanActionTitle => 'Modificar plan de estudio';

  @override
  String changePlanPaceDetail(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: '$minutes minutos al día',
      one: '1 minuto al día',
    );
    return '$_temp0';
  }

  @override
  String changePlanQuestionsDetail(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count preguntas al día',
      one: '1 pregunta al día',
    );
    return '$_temp0';
  }

  @override
  String changePlanExtendDetail(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days días más',
      one: '1 día más',
    );
    return '$_temp0';
  }

  @override
  String changePlanCatchUpDetail(int minutes, String spread) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: '$minutes minutos pendientes',
      one: '1 minuto pendiente',
    );
    String _temp1 = intl.Intl.selectLogic(spread, {
      'all': 'a repartir entre todos los días restantes',
      'other': 'a repartir entre los próximos 3 días',
    });
    return '$_temp0, $_temp1';
  }

  @override
  String changePlanSubjectHoursDetail(String subject, int hours) {
    String _temp0 = intl.Intl.pluralLogic(
      hours,
      locale: localeName,
      other: '$hours horas al día',
      one: '1 hora al día',
    );
    return '$subject: $_temp0';
  }

  @override
  String get addSubjectActionTitle => 'Agregar materia al plan';

  @override
  String addSubjectActionDetail(String subject, int days, int hours) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days días',
      one: '1 día',
    );
    String _temp1 = intl.Intl.pluralLogic(
      hours,
      locale: localeName,
      other: '$hours horas al día',
      one: '1 hora al día',
    );
    return '$subject: $_temp0, $_temp1';
  }

  @override
  String restDayCancelsLessonsDetail(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Cancela $count lecciones reservadas',
      one: 'Cancela 1 lección reservada',
    );
    return '$_temp0';
  }

  @override
  String reminderActionDetail(String type, String time) {
    String _temp0 = intl.Intl.selectLogic(type, {
      'bedtime': 'Hora de dormir',
      'break': 'Tomar un descanso',
      'other': 'Revisar su ritmo',
    });
    return '$_temp0 a las $time';
  }

  @override
  String reminderOffActionDetail(String type) {
    String _temp0 = intl.Intl.selectLogic(type, {
      'bedtime': 'Desactivar el recordatorio de dormir',
      'break': 'Desactivar el recordatorio de descanso',
      'other': 'Desactivar el recordatorio de ritmo',
    });
    return '$_temp0';
  }

  @override
  String get switchProviderActionTitle => 'Cambiar proveedor de IA';

  @override
  String get switchFocusActionTitle => 'Cambiar enfoque de estudio';

  @override
  String get clearFocusActionDetail => 'Quitar el enfoque actual';

  @override
  String get changeRoadmapActionTitle => 'Modificar ruta de aprendizaje';

  @override
  String milestoneDoneActionDetail(String title) {
    return 'Marcar como completado: $title';
  }

  @override
  String milestoneReopenActionDetail(String title) {
    return 'Reabrir: $title';
  }

  @override
  String get pendingActionReviewHint =>
      'Es posible que este cambio ya se haya realizado, pero no se pudo confirmar. Compruébelo, por favor. Descartar solo oculta este aviso y no deshace nada.';

  @override
  String get actionNeeded => 'Acción necesaria';

  @override
  String get somethingWentWrong => 'Algo salió mal';

  @override
  String get openPlanner => 'Abrir planificador';

  @override
  String get studyPlanOverview => 'Resumen del plan de estudio';

  @override
  String moreLessonsCount(int count) {
    return '$count más...';
  }

  @override
  String get badgeFirstStepName => 'Primer paso';

  @override
  String get badgeFirstStepDesc => '¡Respondió su primera pregunta!';

  @override
  String get badgeAccuracyGoldName => 'Precisión de oro';

  @override
  String get badgeAccuracyGoldDesc => '¡Alcanzó más del 90% de precisión!';

  @override
  String get badgeDailyScholarName => 'Estudioso diario';

  @override
  String get badgeDailyScholarDesc => '¡Estudió de manera constante hoy!';

  @override
  String get badgeDedicatedLearnerName => 'Aprendiz dedicado';

  @override
  String get badgeDedicatedLearnerDesc => '¡Estudió más de 10 horas en total!';

  @override
  String get badgeWeeklyWarriorName => 'Guerrero semanal';

  @override
  String get badgeWeeklyWarriorDesc => '¡Activo durante una semana completa!';

  @override
  String get notifChannelGeneral => 'Notificaciones de StudyKing';

  @override
  String get notifChannelGeneralDesc => 'Notificaciones generales de StudyKing';

  @override
  String get notifChannelRevision => 'Recordatorios de revisión';

  @override
  String get notifChannelWellbeing => 'Alertas de bienestar';

  @override
  String get notifChannelPlanning => 'Sugerencias de planificación';

  @override
  String get notifChannelLessons => 'Notificaciones de lecciones';

  @override
  String get notifChannelMastery => 'Alertas de dominio';

  @override
  String get notifChannelBadges => 'Notificaciones de insignias';

  @override
  String get notifChannelDailyReminder => 'Recordatorios de estudio diarios';

  @override
  String get notifChannelDailyReminderDesc =>
      'Recordatorios diarios para estudiar';

  @override
  String get notifTitleTimeToReview => '¡Hora de Repasar!';

  @override
  String get notifTitleTakeBreak => 'Tome un descanso';

  @override
  String notifBodyOverwork(String hours) {
    String _temp0 = intl.Intl.selectLogic(hours, {
      '1': '1 hora',
      'other': '$hours horas',
    });
    return 'Ha estudiado $_temp0 hoy. ¡Recuerde descansar!';
  }

  @override
  String get notifTitlePlanAdjustment => 'Ajuste de plan';

  @override
  String notifBodyPlanAdjustment(int days) {
    return 'Ha tenido $days días de bajo cumplimiento. ¿Ajustamos su plan?';
  }

  @override
  String get notifTitleUpcomingLesson => 'Próxima lección';

  @override
  String get notifTitleTopicsNeedAttention => 'Temas que requieren atención';

  @override
  String notifBodyLowMastery(String topics) {
    return 'Bajo dominio detectado en: $topics';
  }

  @override
  String get notifTitleBadgeUnlocked => '¡Insignia Desbloqueada!';

  @override
  String get recommendAccuracyBelow60 =>
      'Su precisión general está por debajo del 60%. Concéntrese en repasar conceptos fundamentales.';

  @override
  String get recommendReviewBasics => 'Repase temas básicos antes de avanzar';

  @override
  String get recommendAccuracyExcellent =>
      '¡Excelente progreso! Listo para temas avanzados.';

  @override
  String get recommendChallengingQuestions =>
      'Intente preguntas de práctica desafiantes';

  @override
  String get recommendConsistency =>
      'Estudió menos de 1 hora en total. ¡La constancia es clave!';

  @override
  String get recommendSetDailyGoal =>
      'Establezca una meta diaria de 30 minutos';

  @override
  String get recommendNoActivity =>
      'Sin actividad de estudio esta semana. ¡Retome el ritmo!';

  @override
  String get recommendQuickReview =>
      'Comience con una sesión de repaso rápido de 15 minutos';

  @override
  String recommendWeakTopics(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Tiene $count temas que necesitan mejorar. Concéntrese en fortalecer estas áreas.',
      one:
          'Tiene 1 tema que necesita mejorar. Concéntrese en fortalecer esta área.',
    );
    return '$_temp0';
  }

  @override
  String get recommendAiTutor => 'Repase temas débiles con el tutor IA';

  @override
  String nudgeOverwork(String hours) {
    return 'Ha estudiado $hours horas hoy. ¡Considere tomar un descanso!';
  }

  @override
  String nudgeRevision(int days, String topic) {
    return 'Han pasado $days días desde que practicó \"$topic\". ¡Hora de repasar!';
  }

  @override
  String nudgePlanAdjustment(int days) {
    return 'Ha tenido $days días de bajo cumplimiento del plan. ¿Desea ajustar su plan de estudio?';
  }

  @override
  String get planReasonRequiredDependent => 'Requerido para temas dependientes';

  @override
  String get planReasonWeakPerformance => 'Rendimiento bajo';

  @override
  String get planReasonHighForgettingRisk => 'Alto riesgo de olvido';

  @override
  String get planReasonNewSyllabusTopic => 'Nuevo tema del plan de estudios';

  @override
  String get planReasonPartOfGoal => 'Parte del objetivo del plan de estudios';

  @override
  String get planFocusGeneralReview => 'Repaso general';

  @override
  String get planFocusWeakAreas => 'Enfoque en áreas por mejorar';

  @override
  String get planFocusPracticeReview => 'Práctica y repaso';

  @override
  String get planFocusRestAndReview => 'Descanso y repaso';

  @override
  String get adapSuggestionFundamentals => 'Repase conceptos básicos primero';

  @override
  String get adapSuggestionMorePractice =>
      'Se recomiendan más preguntas de práctica';

  @override
  String get adapSuggestionAdvancedTopics => 'Listo para temas avanzados';

  @override
  String get badgeCenturyClubName => 'Club del centenario';

  @override
  String get badgeCenturyClubDesc => '¡Respondió más de 100 preguntas!';

  @override
  String nudgeWeeklyDigest(
    int weeklyActivity,
    int accuracy,
    String totalHours,
    int weakCount,
    int badgeCount,
  ) {
    return 'Resumen semanal: $weeklyActivity preguntas respondidas, $accuracy% precisión, $totalHours horas estudiadas, $weakCount áreas por mejorar, $badgeCount insignias obtenidas.';
  }

  @override
  String get weeklyDigestTitle => 'Resumen semanal';

  @override
  String get weeklyDigest => 'Resumen semanal';

  @override
  String get weeklyDigestDescription =>
      'Un resumen semanal de su tiempo de estudio, precisión, áreas por mejorar e insignias.';

  @override
  String get foregroundDeliveryNotice =>
      'Los avisos y resúmenes se ejecutan mientras StudyKing está abierto y se ponen al día la próxima vez que lo abra. Solo el recordatorio diario y las alarmas de lecciones los programa el sistema, por lo que siguen funcionando con la aplicación cerrada.';

  @override
  String notificationTimeToReviewBody(int days, String topic) {
    return 'Han pasado $days días desde que practicó \"$topic\".';
  }

  @override
  String notificationUpcomingLessonBody(String lesson, String time) {
    return 'Su lección \"$lesson\" comienza a las $time';
  }

  @override
  String notificationBadgeUnlockedBody(String badge, String description) {
    return 'Obtuvo la insignia \"$badge\": $description';
  }

  @override
  String get notifChannelRevisionDesc =>
      'Recordatorios para repasar temas que necesitan práctica';

  @override
  String get notifChannelWellbeingDesc =>
      'Alertas sobre equilibrio estudio-vida y sobrecarga';

  @override
  String get notifChannelPlanningDesc =>
      'Sugerencias sobre ajustes al plan de estudio';

  @override
  String get notifChannelLessonsDesc =>
      'Notificaciones sobre próximas lecciones';

  @override
  String get notifChannelMasteryDesc =>
      'Alertas sobre bajo dominio de temas y áreas por mejorar';

  @override
  String get notifChannelBadgesDesc =>
      'Notificaciones sobre insignias y logros obtenidos';

  @override
  String get notifChannelMentor => 'Mensajes del mentor';

  @override
  String get notifChannelMentorDesc =>
      'Registros y sugerencias proactivas del mentor';

  @override
  String lessonReadyBody(String topicTitle) {
    return '$topicTitle tiene una lección lista';
  }

  @override
  String get planAccuracyLow =>
      'La precisión está por debajo del 60% — necesita práctica enfocada';

  @override
  String get planReviewOverdue =>
      'El repaso está vencido — el riesgo de olvido es alto';

  @override
  String get planStreakLow => 'La racha es baja — se necesita constancia';

  @override
  String get planPrerequisite =>
      'Requisito previo para temas próximos — debe dominarlo primero';

  @override
  String planBlocksDownstream(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Bloquea $count temas dependientes',
      one: 'Bloquea 1 tema dependiente',
    );
    return '$_temp0';
  }

  @override
  String get planRequiredForDependent => 'Requerido para temas dependientes';

  @override
  String get planWeakPerformance => 'Rendimiento débil';

  @override
  String get planHighForgettingRisk => 'Alto riesgo de olvido';

  @override
  String get planNewSyllabusTopic => 'Nuevo tema del temario';

  @override
  String get planPartOfSyllabusGoal => 'Parte del objetivo del temario';

  @override
  String get planHighMastery => 'Alto dominio — listo para avanzar';

  @override
  String get planGoodProgress => 'Buen progreso — mantenga la constancia';

  @override
  String get planDeveloping => 'En desarrollo — necesita más práctica';

  @override
  String get planAtRisk => 'En riesgo — repaso vencido';

  @override
  String get planNeedsAttention => 'Necesita atención — enfoque en fundamentos';

  @override
  String get planRestAndReview => 'Descanso y repaso';

  @override
  String get planGeneralReview => 'Repaso general';

  @override
  String get planPracticeAndReview => 'Práctica y repaso';

  @override
  String adherenceLowDaysAdjust(int days) {
    return 'Ha tenido $days días consecutivos de bajo cumplimiento. Considere ajustar su plan de estudio o consultar con su mentor.';
  }

  @override
  String adherenceLowDaysRegenerate(int days) {
    return 'Ha tenido $days días consecutivos de bajo cumplimiento. ¿Le gustaría regenerar su plan con objetivos ajustados?';
  }

  @override
  String get shareSessionsText => 'Sesiones de estudio';

  @override
  String get summary => 'Resumen';

  @override
  String get noLimit => 'Sin límite';

  @override
  String get focusTimerDescription => 'Inicie una sesión de estudio enfocada';

  @override
  String get dailyStudyCap => 'Límite diario de estudio';

  @override
  String get tokenUsageSummary => 'Resumen de uso de tokens';

  @override
  String get totalTokens => 'Tokens totales';

  @override
  String get totalCost => 'Costo total';

  @override
  String get failed => 'Fallidas';

  @override
  String get llmStatusQueued => 'En cola';

  @override
  String get llmStatusCancelled => 'Cancelada';

  @override
  String get subjectIdHint => 'p. ej. sub_física';

  @override
  String adherenceLowToday(int actualMinutes, int plannedMinutes) {
    return 'Ha estudiado $actualMinutes min hoy frente a los $plannedMinutes min planificados. Considere redistribuir la carga restante.';
  }

  @override
  String adherencePartialToday(int actualMinutes, int plannedMinutes) {
    return 'Ha estudiado $actualMinutes min hoy frente a los $plannedMinutes min planificados. Intente ponerse al día con los temas restantes.';
  }

  @override
  String adherenceExceededToday(int actualMinutes, int plannedMinutes) {
    return '¡Buen trabajo! Ha estudiado $actualMinutes min frente a los $plannedMinutes min planificados.';
  }

  @override
  String overtimeLabel(int minutes) {
    return '+${minutes}m';
  }

  @override
  String get correctAnswerKeywords =>
      'correcto,bien,sí,entiendo,comprendo,cierto,exactamente,así es';

  @override
  String get incorrectAnswerKeywords =>
      'incorrecto,mal,no estoy seguro,confundido,no sé,no entiendo,no comprendo,error,equivocado';

  @override
  String get exerciseKeywords =>
      'ejercicio,práctica,pregunta,examen,problema,prueba,reto,ejemplo';

  @override
  String get timeConflict => 'Conflicto de horario con una lección programada';

  @override
  String get lessonTimeInPast =>
      'Esa hora ya ha pasado. Elija una hora posterior.';

  @override
  String get planGeneratedSuccessfully => 'Plan generado exitosamente';

  @override
  String get syllabusPlanGenerated =>
      'Plan basado en el programa generado exitosamente';

  @override
  String get failedToGenerateSyllabusPlan =>
      'Error al generar el plan basado en el programa';

  @override
  String get failedToCreateRoadmap => 'Error al crear la ruta de aprendizaje';

  @override
  String get failedToUpdateMilestone => 'Error al actualizar el hito';

  @override
  String roadmapCreated(String goal) {
    return '¡Ruta de aprendizaje \"$goal\" creada!';
  }

  @override
  String get roadmapDeleted => 'Ruta de aprendizaje eliminada';

  @override
  String get roadmapDeleteConfirm => '¿Eliminar esta ruta de aprendizaje?';

  @override
  String get roadmapUpdated => 'Ruta de aprendizaje actualizada';

  @override
  String get milestoneUpdated => 'Hito actualizado';

  @override
  String get roadmapDaysRange => 'Introduzca un número de días entre 1 y 365.';

  @override
  String get enterValidNumber => 'Ingrese un número válido';

  @override
  String get actionAccepted => 'Acción aceptada';

  @override
  String get failedToExecuteAction =>
      'Error al ejecutar la acción — faltan parámetros';

  @override
  String get failedToAcceptAction => 'Error al aceptar la acción';

  @override
  String get failedToDismissAction => 'Error al descartar la acción';

  @override
  String get lessonScheduled => 'Lección programada';

  @override
  String get failedToScheduleLesson => 'Error al programar la lección';

  @override
  String get planRegeneratedFromAdherence =>
      'Plan regenerado según su cumplimiento';

  @override
  String get failedToRegeneratePlan => 'Error al regenerar el plan';

  @override
  String get missedWorkloadRedistributed =>
      'Trabajo pendiente redistribuido en los próximos 3 días';

  @override
  String get failedToRedistributeWorkload =>
      'Error al redistribuir el trabajo pendiente';

  @override
  String get nothingToRedistribute => 'Nada que redistribuir';

  @override
  String get studyPace => 'Ritmo de estudio';

  @override
  String get planAdjusted => 'Ritmo de estudio ajustado exitosamente';

  @override
  String get failedToAdjustPlan => 'Error al ajustar el ritmo de estudio';

  @override
  String get failedToAddSubjectToPlan =>
      'Error al agregar la materia al plan de estudio';

  @override
  String get progressOverview => 'Resumen de progreso';

  @override
  String get todaysProgress => 'Progreso de hoy';

  @override
  String get weekly => 'Semanal';

  @override
  String get actual => 'Real';

  @override
  String get planned => 'Planificado';

  @override
  String get noStudyPlanYet => 'Aún no hay plan de estudio';

  @override
  String get calendar => 'Calendario';

  @override
  String get calendarRestDay => 'Día de descanso';

  @override
  String get calendarMilestoneDeadline => 'Fecha límite de hito';

  @override
  String get redistribute => 'Redistribuir';

  @override
  String get redistributeConfirm =>
      '¿Redistribuir la carga de trabajo pendiente? Esto cambiará su cronograma próximo.';

  @override
  String topicCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count temas',
      one: '1 tema',
    );
    return '$_temp0';
  }

  @override
  String syllabusTopics(int count) {
    return 'Temas: $count temas del programa';
  }

  @override
  String get masteryRequirement => 'Dominio >= 80% en todos los temas del hito';

  @override
  String noTopicsFoundForSubject(String subjectId) {
    return 'No se encontraron temas para la materia $subjectId';
  }

  @override
  String failedToResolveSyllabus(String error) {
    return 'Error al resolver el programa: $error';
  }

  @override
  String failedToGetQuestionsForTopic(String error) {
    return 'Error al obtener preguntas para el tema: $error';
  }

  @override
  String failedToGetQuestionsForTopics(String error) {
    return 'Error al obtener preguntas para los temas: $error';
  }

  @override
  String filePickerError(String error) {
    return 'Error del selector de archivos: $error';
  }

  @override
  String get urlFetchSuccess => 'Contenido de URL obtenido exitosamente';

  @override
  String urlFetchFailed(String error) {
    return 'Error al obtener URL: $error';
  }

  @override
  String urlFetchError(String error) {
    return 'Error de obtención de URL: $error';
  }

  @override
  String get file => 'Archivo';

  @override
  String get fetchAndScrape => 'Obtener y extraer';

  @override
  String minutesShort(int minutes) {
    return '$minutes min';
  }

  @override
  String hoursAbbreviation(String hours) {
    return '$hours h';
  }

  @override
  String get hoursUnit => ' h';

  @override
  String tokensLabel(String count) {
    return '$count fichas';
  }

  @override
  String usageRecordFormat(String date, String cost, String costPerToken) {
    return '$date: $cost, costo/token: $costPerToken';
  }

  @override
  String usageSummary(String totalCost, String totalTokens, String avgCost) {
    return 'Uso: $totalCost de $totalTokens tokens, promedio: $avgCost por cada 1k tokens';
  }

  @override
  String get tapToExpand => 'Toque para expandir';

  @override
  String get tapToCollapse => 'Toque para colapsar';

  @override
  String get sendHint =>
      'Presione Enter para enviar, Ctrl+Enter para nueva línea';

  @override
  String get shareProgressReport => 'Informe de progreso de StudyKing';

  @override
  String get shareSessionHistory => 'Historial de sesiones de StudyKing';

  @override
  String get shareInstrumentationData =>
      'Datos de instrumentación de StudyKing';

  @override
  String get instrumentationDashboard => '=== Panel de Instrumentación ===';

  @override
  String instrumentationGenerated(String date) {
    return 'Generado: $date';
  }

  @override
  String get instrumentationPlanAdherence => '--- Cumplimiento del Plan ---';

  @override
  String get instrumentationMasteryImprovement => '--- Mejora del Dominio ---';

  @override
  String get partialLabel => 'Parcial';

  @override
  String get localeEn => 'Inglés';

  @override
  String get localeEs => 'Español';

  @override
  String get localeZh => '简体中文';

  @override
  String get localeDe => 'Deutsch';

  @override
  String get welcomeToStudyKing => 'Bienvenido a StudyKing';

  @override
  String get onboardingDescription =>
      'Su compañero de aprendizaje con IA. StudyKing le ayuda a dominar cualquier materia con planificación inteligente, práctica adaptativa y tutoría con IA.';

  @override
  String get onboardingSubjectsDesc =>
      'Agregue y organice sus materias y temas';

  @override
  String get onboardingPracticeDesc =>
      'Practique con preguntas adaptativas y repaso espaciado';

  @override
  String get onboardingMentorDesc =>
      'Recibe recomendaciones de estudio personalizadas';

  @override
  String get onboardingFocusDesc =>
      'Centro de práctica rápida con temporizador: practique preguntas y realice un seguimiento del enfoque';

  @override
  String get onboardingSettingsDesc =>
      'Configure claves API, apariencia y preferencias';

  @override
  String get dontShowAgain => 'No mostrar de nuevo';

  @override
  String get needApiKeyNotice =>
      'Nota: Las funciones de IA requieren una clave API. Configúrela en Ajustes.';

  @override
  String get getStarted => 'Comenzar';

  @override
  String get apiKeyNeeded =>
      'StudyKing necesita una clave API para usar funciones de IA. Configúrala ahora.';

  @override
  String get configureNow => 'Configurar ahora';

  @override
  String get dataStorageNotice => 'Almacenamiento local de datos';

  @override
  String get dataStorageDescription =>
      'StudyKing almacena todos sus datos localmente en este dispositivo. Para evitar la pérdida de datos, use la función de Copia de Seguridad en Ajustes (Ajustes > Copia de Seguridad y Restauración).';

  @override
  String get toggleVisibility => 'Alternar visibilidad';

  @override
  String get moreOptions => 'Más opciones';

  @override
  String get iUnderstand => 'Entiendo';

  @override
  String get tutorNeedsSubject =>
      'Por favor, cree primero una materia y un plan de estudio antes de usar el Tutor de IA. El tutor necesita el contexto de un tema para proporcionar lecciones efectivas.';

  @override
  String get aiTaskMonitor => 'Monitor de tareas de IA';

  @override
  String get viewActiveAiTasks =>
      'Ver tareas activas de inferencia de IA y uso de tokens';

  @override
  String get noActiveAiTasks => 'No hay tareas de IA activas';

  @override
  String get addSubjectFirst =>
      'Agregue una materia primero para empezar a practicar';

  @override
  String get failedToLoadSubjects => 'Error al cargar las materias';

  @override
  String get loadingSubjects => 'Cargando materias...';

  @override
  String insufficientAttemptsForWeakAreas(String subjectName, int minAttempts) {
    return 'Se necesitan al menos $minAttempts preguntas intentadas para $subjectName para identificar áreas débiles';
  }

  @override
  String get endLessonConfirmation =>
      '¿Finalizar su lección? Su progreso se guardará.';

  @override
  String get continueLesson => 'Continuar lección';

  @override
  String get backNavigationConfirm => '¿Finalizar lección y guardar progreso?';

  @override
  String get discardAndExit => 'Descartar y salir';

  @override
  String get saveAndExit => 'Guardar y salir';

  @override
  String get lessonSavedMessage => 'Su lección se ha guardado correctamente.';

  @override
  String get cancelLessonConfirmation =>
      '¿Está seguro de que desea cancelar esta lección?';

  @override
  String get orphanedSessionFound => 'Lección incompleta encontrada';

  @override
  String orphanedSessionMessage(String topicTitle, String time) {
    return 'Se encontró una lección incompleta sobre \"$topicTitle\" de $time. ¿Qué desea hacer?';
  }

  @override
  String sessionProgressLabel(int current, int total) {
    return 'Progreso de la sesión: $current de $total';
  }

  @override
  String examProgressLabel(int current, int total) {
    return 'Progreso del examen: $current de $total';
  }

  @override
  String get decreaseDuration => 'Disminuir duración';

  @override
  String get increaseDuration => 'Aumentar duración';

  @override
  String nudgeOverworkMinutes(int minutes, int cap) {
    return 'Ha estudiado $minutes minutos hoy, lo que excede su límite diario de $cap minutos. ¡Considere tomar un descanso!';
  }

  @override
  String nudgeLateNight(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Noté que tuvo $count sesiones de estudio nocturnas. ¡Recuerde que descansar es importante para aprender efectivamente!',
      one:
          'Noté que tuvo 1 sesión de estudio nocturna. ¡Recuerde que descansar es importante para aprender efectivamente!',
    );
    return '$_temp0';
  }

  @override
  String nudgeRevisionNeeded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          'Tiene $count preguntas próximas a su fecha de revisión. ¡Es hora de una sesión de repaso!',
      one:
          'Tiene 1 pregunta próxima a su fecha de revisión. ¡Es hora de una sesión de repaso!',
    );
    return '$_temp0';
  }

  @override
  String nudgeStreakDays(int count) {
    return '¡Felicidades por su racha de estudio de $count días! ¡Siga con esa consistencia tan increíble!';
  }

  @override
  String get nudgeInactive48h =>
      'Han pasado más de 48 horas desde su última sesión de estudio. ¿Se encuentra bien? ¿Le gustaría programar una revisión corta?';

  @override
  String nudgeInactive7d(int days) {
    return 'Han pasado $days días. ¡Retomemos con una sesión de repaso corta!';
  }

  @override
  String nudgeInactive14d(int days) {
    return '¡Bienvenido de nuevo! Han pasado $days días. Planeemos su reincorporación.';
  }

  @override
  String nudgeInactive30d(int days) {
    return 'Han pasado $days días desde su última sesión. ¿Le gustaría ayuda para crear un plan de regreso personalizado?';
  }

  @override
  String welcomeBackDays(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days días',
      one: '1 día',
    );
    return '¡Bienvenido de nuevo! Ha estado ausente durante $_temp0.';
  }

  @override
  String welcomeBackExtendedDays(int days) {
    return '¡Bienvenido de nuevo! Han pasado $days días. Empecemos con una sesión corta y enfocada.';
  }

  @override
  String get absenceDetectedTitle => 'Ausencia detectada';

  @override
  String absenceDetectedBody(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days días',
      one: '1 día',
    );
    return 'No ha usado StudyKing en $_temp0. ¿Cómo le gustaría proceder?';
  }

  @override
  String extendPlan(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days días',
      one: '1 día',
    );
    return 'Extender plan de estudio por $_temp0';
  }

  @override
  String get missedLessonLabel => 'Perdida';

  @override
  String get staleSessionLabel => 'No completada';

  @override
  String get catchUp => 'Ponerse al día';

  @override
  String get catchUpTitle => '¿Cómo le gustaría ponerse al día?';

  @override
  String get catchUpApply => 'Aplicar';

  @override
  String catchUpDescription(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days días',
      one: '1 día',
    );
    return 'Estuvo ausente durante $_temp0. Elija una estrategia:';
  }

  @override
  String get catchUpRedistribute => 'Redistribuir en los días restantes';

  @override
  String get catchUpRedistributeHint =>
      'Reparte el trabajo pendiente entre los días restantes. La fecha final no cambia.';

  @override
  String catchUpExtend(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days días',
      one: '1 día',
    );
    return 'Extender plan por $_temp0';
  }

  @override
  String get catchUpRegenerateHint =>
      'Crea un plan nuevo a partir de hoy y sustituye su calendario actual.';

  @override
  String catchUpExtendHint(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'Añade $days días',
      one: 'Añade 1 día',
    );
    return '$_temp0 al final de su plan para el trabajo pendiente.';
  }

  @override
  String planExtended(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days días',
      one: '1 día',
    );
    return 'Plan de estudio extendido por $_temp0';
  }

  @override
  String get failedToExtendPlan => 'Error al extender el plan de estudio';

  @override
  String get failedToCatchUp =>
      'Error al procesar la estrategia de recuperación';

  @override
  String get missedDismissed => 'Lecciones perdidas descartadas';

  @override
  String get failedToDismissMissed => 'Error al descartar lecciones perdidas';

  @override
  String get dismissAllMissed => 'Descartar todas las perdidas';

  @override
  String get dismissAllMissedConfirm =>
      '¿Descartar todas las lecciones perdidas? Se marcarán como canceladas y no se puede deshacer.';

  @override
  String get dismissSession => 'Descartar sesión';

  @override
  String get dismissStaleSessionConfirmation =>
      '¿Está seguro de que desea descartar esta sesión? Se marcará como completada con el tiempo que ha estudiado hasta ahora.';

  @override
  String get keepSession => 'Conservar sesión';

  @override
  String missedLessonsCount(int count) {
    return 'Lecciones Perdidas ($count)';
  }

  @override
  String mentorScheduleConflict(String time, String freeSlot) {
    return 'La hora propuesta ($time) entra en conflicto con una lección existente. Espacio libre sugerido: $freeSlot. ¿Lo reservo allí?';
  }

  @override
  String mentorScheduleSuccess(String topic, String time, int duration) {
    return 'Lección \"$topic\" programada para $time ($duration min). Puede revisarla o reprogramarla en cualquier momento.';
  }

  @override
  String get mentorScheduleFail =>
      'No pude programar la lección. Por favor, inténtelo de nuevo o revise su planificador.';

  @override
  String mentorScheduleFailWithReason(String reason) {
    return 'No pude programar la lección: $reason';
  }

  @override
  String mentorScheduleCapExceeded(int cap, int planned) {
    return 'No pude reservar la lección: superaría su límite diario de estudio de $cap minutos ($planned minutos ya están planificados para ese día). Pruebe con una lección más corta u otro día.';
  }

  @override
  String get mentorSchedulePickTopic => 'Tema de esta lección';

  @override
  String mentorScheduleTopicNotFound(String topic) {
    return 'No encontré un tema llamado \"$topic\", así que no he reservado nada. Por favor, elija uno de sus temas existentes e inténtelo de nuevo.';
  }

  @override
  String toolScheduleLessonResult(String topicTitle) {
    return 'Lección programada: $topicTitle';
  }

  @override
  String get toolScheduleLessonFail => 'Error al programar la lección';

  @override
  String get toolScheduleLessonInvalidTime =>
      'scheduledTime no válido. Proporciona una fecha y hora en formato ISO 8601 (p. ej. 2025-01-31T14:00:00Z).';

  @override
  String get toolScheduleLessonPastTime =>
      'scheduledTime debe estar en el futuro e incluir la hora. Proporciona una fecha y hora futuras en formato ISO 8601 (p. ej. 2025-01-31T14:00:00Z).';

  @override
  String toolScheduleRestDayResult(String date) {
    return 'Día de descanso programado para $date';
  }

  @override
  String get toolScheduleRestDayFail => 'Error al programar el día de descanso';

  @override
  String get toolScheduleRestDayInvalidDate =>
      'Fecha no válida. Proporciona una fecha en formato ISO 8601 (p. ej. 2025-01-31).';

  @override
  String toolScheduleRestDayResultWithLessons(String date, int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString lecciones canceladas',
      one: '1 lección cancelada',
    );
    return 'Día de descanso programado para $date; $_temp0.';
  }

  @override
  String get toolScheduleRestDayLessonsUnreadable =>
      'No se pudieron comprobar las lecciones reservadas para ese día, así que no se cambió nada.';

  @override
  String get toolWellbeingReminderInvalidType =>
      'Tipo de recordatorio no válido. Use uno de: bedtime, break, pacing.';

  @override
  String get toolWellbeingReminderInvalidTime =>
      'Hora no válida. Proporciona una cadena con formato HH:MM (p. ej. 22:00).';

  @override
  String toolWellbeingReminderResult(String reminderType, String time) {
    return 'He establecido un recordatorio de $reminderType para las $time. Le enviaré un recordatorio cuando sea el momento.';
  }

  @override
  String toolWellbeingReminderDisabled(String reminderType) {
    return 'He desactivado el recordatorio de $reminderType.';
  }

  @override
  String get toolWellbeingReminderFail =>
      'No se pudo establecer el recordatorio de bienestar. Por favor, inténtelo de nuevo.';

  @override
  String toolCreatePlanResult(String course, int days) {
    return 'Plan creado para $course durante $days días';
  }

  @override
  String get toolCreatePlanFail => 'Error al crear el plan';

  @override
  String get toolModifyPlanInvalidAction =>
      'Acción de modificación no válida. Las acciones compatibles son: adjust_pace, extend, redistribute, change_targets, change_syllabus_target.';

  @override
  String get toolModifyPlanError =>
      'Error al modificar el plan. Por favor, intente de nuevo.';

  @override
  String get toolModifyPlanNoPlan =>
      'No se encontró un plan activo. Por favor, cree un plan primero.';

  @override
  String toolModifyPlanMissingParam(String param) {
    return 'Falta el parámetro requerido: $param.';
  }

  @override
  String toolModifyPlanPaceAdjusted(int minutes) {
    return 'Ritmo del plan ajustado a $minutes minutos por día.';
  }

  @override
  String toolModifyPlanExtended(int added, int total) {
    return 'Plan extendido en $added días. Nueva duración total: $total días.';
  }

  @override
  String toolModifyPlanRedistributed(int minutes, String strategy) {
    return 'Se redistribuyeron $minutes minutos de trabajo perdido usando la estrategia $strategy.';
  }

  @override
  String get toolModifyPlanTargetsChanged =>
      'Objetivos diarios actualizados exitosamente.';

  @override
  String toolModifyPlanSyllabusTargetChanged(String subject, int hours) {
    return 'Horas diarias de $subject actualizadas a $hours.';
  }

  @override
  String toolModifyPlanNoSyllabusGoal(String subjectId) {
    return 'No se encontró un objetivo de temario para la asignatura \"$subjectId\" en el plan activo.';
  }

  @override
  String toolUpdateRoadmapMissingParam(String param) {
    return 'Falta el parámetro requerido: $param.';
  }

  @override
  String get toolUpdateRoadmapNothingToChange =>
      'Nada que cambiar: proporcione goal y days, o milestoneId y milestoneCompleted.';

  @override
  String get toolUpdateRoadmapError =>
      'Error al actualizar la hoja de ruta. Por favor, intente de nuevo.';

  @override
  String get toolUpdateRoadmapNoRoadmap => 'No se encontró la hoja de ruta.';

  @override
  String get toolUpdateRoadmapNoMilestone =>
      'No se encontró la hoja de ruta o el hito.';

  @override
  String toolUpdateRoadmapUpdated(String goal) {
    return 'Hoja de ruta \"$goal\" actualizada.';
  }

  @override
  String get mentorRescheduleNotFound =>
      'No se pudo encontrar la lección para reprogramar. Es posible que ya haya sido eliminada o completada.';

  @override
  String mentorRescheduleNoFreeSlot(String topic) {
    return 'No se pudo encontrar un espacio libre para reprogramar \"$topic\". Por favor, verifique su disponibilidad en el planificador.';
  }

  @override
  String get mentorRescheduleFail =>
      'No pude reprogramar la lección. Por favor, inténtelo de nuevo o revise su planificador.';

  @override
  String mentorReschedulePending(String topic, String time) {
    return 'Reprogramación sugerida de \"$topic\" para $time - confirmación pendiente almacenada en el repositorio.';
  }

  @override
  String mentorPlanDaysPrompt(int days) {
    return 'Puedo ayudar a crear un plan de estudio. ¿Le gustaría que configure una ruta de aprendizaje de $days días? Por favor, confirme y proporcione la materia o el objetivo en el que le gustaría enfocarse.';
  }

  @override
  String get lessonPlanSystemPrompt =>
      'Usted es un diseñador curricular que crea planes de lección. Responda solo con JSON válido.';

  @override
  String lessonPlanUserPrompt(
    String subjectId,
    String topicTitle,
    int durationMinutes,
  ) {
    return 'Usted es un tutor de IA experto en $subjectId. Cree un plan de lección estructurado para el tema \"$topicTitle\".\n\nLa lección debe durar $durationMinutes minutos.\n\nDevuelva un objeto JSON con claves \"goals\", \"sections\", \"checkpoints\" y \"estimatedDifficulty\".';
  }

  @override
  String tutorSystemPrompt(String subjectId, String topicTitle) {
    return 'Usted es un tutor de IA para $subjectId enseñando \"$topicTitle\". Sea conversacional, cálido y educativo.';
  }

  @override
  String tutorInstructionPrompt(String timeContext, String paceContext) {
    return 'Directrices:\n- $timeContext\n- $paceContext\n- Explique conceptos paso a paso\n- Adáptese al nivel del estudiante\n- Motive siempre al estudiante\n- Si responde correctamente, acelere; si tiene dificultades, simplifique\n- Lleve la cuenta del tiempo de la lección - sea consciente del tiempo\n- Haga preguntas para verificar la comprensión\n- Nunca dé respuestas directamente - guíe al estudiante\n- Inserte ejercicios inline de forma natural en la conversación\n- Celebre las respuestas correctas con elogios específicos\n- Para respuestas incorrectas, explique por qué y guíe hacia el razonamiento correcto\n- Al escribir expresiones matemáticas, use notación LaTeX con \$...\$ para matemáticas en línea y \$\$...\$\$ para matemáticas en bloque';
  }

  @override
  String get summarySystemPrompt =>
      'Usted es un tutor escribiendo notas de lección.';

  @override
  String summaryUserPrompt(
    String topicTitle,
    int exerciseCount,
    int correctCount,
    int confidencePercent,
    String adaptivePace,
  ) {
    return 'Resuma lo cubierto en esta lección sobre \"$topicTitle\".\nIncluya:\n1. Conceptos clave explicados\n2. Preguntas respondidas ($exerciseCount ejercicios, $correctCount correctas)\n3. Nivel de comprensión aparente del estudiante (confianza: $confidencePercent%)\n4. Ritmo adaptativo utilizado (${adaptivePace}x)\n5. Recomendaciones para la próxima lección\n\nManténgalo conciso y constructivo.';
  }

  @override
  String get recapSystemPrompt =>
      'Usted es un tutor escribiendo un resumen estructurado de fin de lección que registra cómo fue la clase.';

  @override
  String recapUserPrompt(
    String topicTitle,
    int exerciseCount,
    int correctCount,
    int confidencePercent,
    String conversation,
  ) {
    return 'Escriba un resumen estructurado de esta lección de tutoría sobre \"$topicTitle\".\nEl estudiante respondió $exerciseCount ejercicios con $correctCount correctas (confianza $confidencePercent%).\n\nTranscripción de la conversación:\n$conversation\n\nResponda con SOLO un objeto JSON (sin bloques markdown) usando estas claves exactas:\n- \"topicsCovered\": arreglo de cadenas cortas (conceptos cubiertos)\n- \"struggles\": arreglo de cadenas cortas (conceptos erróneos o dificultades observadas)\n- \"homework\": arreglo de cadenas cortas (ejercicios o práctica asignada)\n- \"summary\": una narrativa de 2 a 4 oraciones de cómo fue la clase';
  }

  @override
  String get lessonRecapTitle => 'Cómo fue la clase';

  @override
  String get recapTopicsCovered => 'Temas cubiertos';

  @override
  String get recapStruggles => 'Dificultades y conceptos erróneos';

  @override
  String get recapHomework => 'Tarea y práctica';

  @override
  String get recapPracticeCta => 'Practicar este tema';

  @override
  String get recapSummary => 'Resumen';

  @override
  String get recapAccuracy => 'Precisión';

  @override
  String get recapParticipation => 'Participación';

  @override
  String get recapConfidence => 'Confianza';

  @override
  String get recapNotAvailable =>
      'Aún no hay un resumen disponible para esta lección.';

  @override
  String get recapUnavailable => 'No se pudo cargar el resumen.';

  @override
  String languageInstruction(String localeName) {
    return 'IMPORTANTE: Responda en el mismo idioma que el estudiante (locale: $localeName). No use inglés a menos que el estudiante lo haga.';
  }

  @override
  String get evaluationSystemPrompt =>
      'Usted es un evaluador académico experto. Devuelva solo JSON válido.';

  @override
  String get evaluatorSystemPrompt =>
      'Usted es un evaluador académico experto. Evalúe la respuesta del estudiante y devuelva un objeto JSON con: score (0.0-1.0), explanation, partialCredit (opcional), conceptBreakdown (mapa opcional de concepto->puntaje). Sea justo y alentador. Considere crédito parcial para respuestas parcialmente correctas.';

  @override
  String get classifySystemPrompt =>
      'Usted es un clasificador de contenido. Responda solo con el objeto JSON de elección que pide el usuario.';

  @override
  String classifyUserPrompt(String topics, String content) {
    return 'Clasifique el siguiente contenido en uno de estos temas:\n$topics\n\nContenido:\n$content\n\nResponda con un solo objeto JSON: type debe ser \"choice\", choice debe ser una de las claves anteriores o \"unsure\", confidence un número de 0 a 1, y probabilities un objeto que contenga todas las claves asociadas a un número de 0 a 1 que sume 1. Use las claves, nunca los títulos de los temas. Elija \"unsure\" si ningún tema coincide claramente. No explique.';
  }

  @override
  String get summarizeSystemPrompt =>
      'Usted es un asistente de resumen. Proporcione resúmenes concisos.';

  @override
  String summarizeUserPrompt(String content) {
    return 'Resuma el siguiente contenido en 3-5 oraciones concisas.\n\nContenido:\n$content\n\nProporcione solo el texto del resumen.';
  }

  @override
  String get generateQuestionSystemPrompt =>
      'Usted es un generador de preguntas. Devuelva solo un array JSON válido.';

  @override
  String generateQuestionUserPrompt(String content) {
    return 'Analice el siguiente contenido y extraiga cualquier pregunta existente que contenga.\nTambién genere 3-5 nuevas preguntas de práctica basadas en el contenido.\nDevuelva SOLO un array JSON de objetos de pregunta.\nCada objeto debe tener: \"text\" (la pregunta), \"type\" (uno de: \"singleChoice\", \"multiChoice\", \"typedAnswer\", \"mathExpression\", \"essay\"), \"options\" (lista de opciones de respuesta, requerido para singleChoice y multiChoice), \"correctAnswer\" (el texto de la opción correcta), \"explanation\" (explicación breve).\nPara preguntas multiChoice, correctAnswer debe ser la primera opción correcta e incluya un array \"acceptableAnswers\" con todas las opciones correctas.\nPara typedAnswer y mathExpression, proporcione options como lista vacía y correctAnswer como la respuesta esperada.\n\nContenido:\n$content';
  }

  @override
  String get aiDefaultSystemPrompt =>
      'Usted es un asistente de estudio de IA útil llamado StudyKing. Mantenga las respuestas concisas y educativas.';

  @override
  String get transcribeSystemPrompt =>
      'Usted es un asistente de transcripción. Transcriba contenido de audio/video con precisión.';

  @override
  String transcribeUserPrompt(String content) {
    return 'Transcriba el siguiente contenido de audio/video.\nDevuelva solo el texto transcrito. Preserve el lenguaje natural y el formato.\n\nContenido: $content';
  }

  @override
  String get ocrSystemPrompt =>
      'Usted es un asistente de OCR. Extraiga texto de imágenes con precisión.';

  @override
  String ocrUserPrompt(String content) {
    return 'Extraiga todo el texto visible en el contenido de esta imagen.\nDevuelva solo el texto extraído, preservando el formato original tanto como sea posible.\nSi no hay texto visible, devuelva una cadena vacía.\n\nContenido de la imagen (base64 o referencia): $content';
  }

  @override
  String get modelNotConfigured =>
      'No hay un modelo de IA configurado. Vaya a Ajustes y seleccione un proveedor de modelo antes de generar preguntas.';

  @override
  String get uploadTopicsUnavailable =>
      'No se pudieron leer los temas de esta materia, así que no se subió nada. Inténtelo de nuevo o guarde el material sin analizarlo.';

  @override
  String get generateQuestionsFromContent =>
      'Generar preguntas desde este contenido';

  @override
  String get generateQuestionsFromContentHint =>
      'La IA creará preguntas de práctica basadas en el material subido';

  @override
  String get uploadMaterialsToCreateQuestions =>
      'Suba materiales para crear preguntas';

  @override
  String get noQuestionsPracticeHint =>
      'Aún no tiene preguntas de práctica. Suba materiales de estudio para generar preguntas.';

  @override
  String get uploadMaterials => 'Subir materiales';

  @override
  String get questionsToday => 'Preguntas hoy';

  @override
  String get currentStreak => 'Racha actual';

  @override
  String get dueForReview => 'Pendientes de repaso';

  @override
  String get practiceAtLeastTen =>
      'Practique al menos 10 preguntas para identificar áreas débiles';

  @override
  String get uploadMaterialsToGenerateTopics =>
      'Suba materiales para generar temas';

  @override
  String get confirmExitPractice => '¿Salir de la sesión de práctica?';

  @override
  String get confirmExitPracticeBody =>
      'Su progreso en esta sesión se guardará, pero saldrá antes de completar todas las preguntas.';

  @override
  String get stay => 'Quedarse';

  @override
  String get exit => 'Salir';

  @override
  String get noQuestionsForSubject =>
      'No se encontraron preguntas de práctica para esta materia. Intente subir materiales de estudio primero.';

  @override
  String get confirmExitFocus => '¿Finalizar sesión de enfoque?';

  @override
  String get confirmExitFocusBody =>
      'Tiene una sesión de enfoque activa. Al finalizarla temprano se guardará su progreso hasta ahora.';

  @override
  String get endSession => 'Finalizar sesión';

  @override
  String get sourceWithNoQuestions =>
      '0 preguntas — genere preguntas desde esta fuente';

  @override
  String get requiredField => 'Campo obligatorio';

  @override
  String get gallery => 'Galería';

  @override
  String get requiredFieldIndicator => '*';

  @override
  String get expressionLabel => 'Expresión: ';

  @override
  String get defaultLessonGoal => 'Comprender el tema';

  @override
  String get lessonPlanDefaultNotice =>
      'No pudimos adaptar este plan de clase, así que se usará un plan estándar para el tema.';

  @override
  String get sectionIntroduction => 'Introducción';

  @override
  String get sectionMainContent => 'Contenido principal';

  @override
  String get sectionPractice => 'Práctica';

  @override
  String get checkpointStarted => 'Lección iniciada';

  @override
  String get checkpointTopicCovered => 'Tema cubierto';

  @override
  String get checkpointPracticeCompleted => 'Práctica completada';

  @override
  String get sessionType => 'Tipo';

  @override
  String get sessionTypePractice => 'Práctica';

  @override
  String get sessionTypeFocus => 'Enfoque';

  @override
  String get sessionTypeTutoring => 'Tutoría';

  @override
  String get sessionTypeManual => 'Manual';

  @override
  String get addCourseSubject => 'Agregar curso/materia';

  @override
  String hoursPerDayAbbrev(String hours) {
    return '$hours h/día';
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
  String get unknownError => 'Error desconocido';

  @override
  String failedToLoadPlan(String error) {
    return 'Error al cargar el plan: $error';
  }

  @override
  String backupExportFailedWithError(String error) {
    return 'Error al exportar la copia de seguridad: $error';
  }

  @override
  String get backupExportTooLarge =>
      'No se creó la copia de seguridad: sus datos superan el tamaño que la aplicación puede restaurar. Se conservó la copia anterior.';

  @override
  String backupPartialWarning(String boxes) {
    return 'No se pudieron abrir estas secciones de datos y faltarán en esta copia: $boxes. ¿Exportar de todos modos?';
  }

  @override
  String backupUnreadableRecordsWarning(String records) {
    return 'No se pudieron leer estos registros y faltarán en esta copia: $records. ¿Exportar de todos modos?';
  }

  @override
  String backupCreatedShareFailed(String path) {
    return 'Copia de seguridad guardada, pero no se pudo compartir. Archivo: $path';
  }

  @override
  String invalidBackupFileWithError(String error) {
    return 'Archivo de copia no válido: $error';
  }

  @override
  String get backupBoxSubjects => 'Materias';

  @override
  String get backupBoxTopics => 'Temas';

  @override
  String get backupBoxQuestions => 'Preguntas';

  @override
  String get backupBoxSources => 'Fuentes';

  @override
  String get backupBoxLessons => 'Lecciones';

  @override
  String get backupBoxLessonBlocks => 'Bloques de lecciones';

  @override
  String get backupBoxSessionsTyped => 'Sesiones';

  @override
  String get backupBoxSessions => 'Sesiones (antiguas)';

  @override
  String get backupBoxMasteryStates => 'Estados de dominio';

  @override
  String get backupBoxQuestionMasteryStates => 'Dominio de preguntas';

  @override
  String get backupBoxQuestionEvaluations => 'Evaluaciones de preguntas';

  @override
  String get backupBoxLearningPlans => 'Planes de estudio';

  @override
  String get backupBoxPlanAdherence => 'Adhesión al plan';

  @override
  String get backupBoxPlanAdherenceMetrics => 'Métricas del plan';

  @override
  String get backupBoxMasteryImprovementMetrics => 'Métricas de dominio';

  @override
  String get backupBoxConversations => 'Conversaciones';

  @override
  String get backupBoxTutorSessions => 'Sesiones de tutoría';

  @override
  String get backupBoxTopicDependencies => 'Dependencias de temas';

  @override
  String get backupBoxSettings => 'Ajustes';

  @override
  String get backupBoxProfile => 'Perfil';

  @override
  String get backupBoxAnswers => 'Respuestas';

  @override
  String get backupBoxAttempts => 'Intentos';

  @override
  String get backupBoxBadges => 'Insignias';

  @override
  String get backupBoxEngagementNudges => 'Notificaciones de compromiso';

  @override
  String get backupBoxFocusSessions => 'Sesiones de enfoque';

  @override
  String get backupBoxPendingActions => 'Acciones pendientes';

  @override
  String get backupBoxProgress => 'Progreso';

  @override
  String get backupBoxTasks => 'Tareas';

  @override
  String get backupBoxStudentAvailability => 'Disponibilidad del estudiante';

  @override
  String get backupBoxRoadmaps => 'Ruta de aprendizaje';

  @override
  String get backupBoxLlmTasks => 'Tareas del LLM';

  @override
  String get backupBoxLlmUsageRecords => 'Registros de uso del LLM';

  @override
  String get backupBoxAgentMemory => 'Memoria del agente';

  @override
  String get backupBoxExamResults => 'Resultados de examen';

  @override
  String get backupBoxStudentId => 'ID del estudiante';

  @override
  String get backupBoxDashboardLayout => 'Diseño del panel';

  @override
  String get backupBoxDbVersion => 'Versión de la BD';

  @override
  String get backupBoxBulkIngestionJobs => 'Ingesta masiva';

  @override
  String get backupBoxConceptMaps => 'Mapas conceptuales';

  @override
  String get backupBoxFlashcards => 'Tarjetas de repaso';

  @override
  String get backupBoxFlashcardReviewStates => 'Progreso de repaso de tarjetas';

  @override
  String get backupBoxIdleTasks => 'Tareas en segundo plano';

  @override
  String get backupBoxLearningPreferences => 'Preferencias de aprendizaje';

  @override
  String get backupBoxLessonFeedback => 'Comentarios de lecciones';

  @override
  String get backupBoxLessonRecaps => 'Resúmenes de clases';

  @override
  String get backupBoxPlanAdvisorSuggestions =>
      'Sugerencias del asesor de planes';

  @override
  String get backupBoxPlanContext => 'Contexto del plan';

  @override
  String get backupBoxChunkEmbeddings => 'Embeddings de fragmentos';

  @override
  String get backupBoxStudyGuides => 'Guías de estudio';

  @override
  String get apiKeyPlaintextWarning =>
      'Sus claves API serán legibles como texto plano en el archivo de respaldo. Cualquier persona con acceso a este archivo puede usar sus claves API.';

  @override
  String boxCountLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count cajas',
      one: '1 caja',
    );
    return '$_temp0';
  }

  @override
  String andMoreCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count más',
      one: '1 más',
    );
    return '... y $_temp0';
  }

  @override
  String get signOutClearList => 'Lo que se borrará:';

  @override
  String get signOutClearsApiKey => 'Clave API';

  @override
  String get signOutClearsAiModel => 'Modelo de IA seleccionado';

  @override
  String get signOutPreservesStudyData =>
      'Sus datos de estudio se conservarán.';

  @override
  String get signOutClearAllData => 'Borrar todos los datos de estudio';

  @override
  String get signOutRemovesAllData =>
      'Elimina todas las materias, preguntas, intentos y el progreso';

  @override
  String get signOutBackupBeforeSignOut =>
      'Hacer copia de seguridad antes de cerrar sesión';

  @override
  String get signOutCreatesBackupFile =>
      'Crea un archivo de copia de seguridad antes de borrar los datos';

  @override
  String get importRestartHint =>
      'Es posible que se necesite un reinicio para que todos los cambios aparezcan.';

  @override
  String get studentIdMismatchTitle =>
      'Se detectó una discrepancia en la ID del estudiante';

  @override
  String studentIdMismatchBody(String currentId, String backupId) {
    return 'Actual: $currentId\nRespaldo: $backupId';
  }

  @override
  String get studentIdMismatchAction =>
      '¿Actualizar los registros del estudiante para que coincidan con la ID actual?';

  @override
  String questionsCountPlural(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count preguntas disponibles',
      one: '1 pregunta disponible',
      zero: 'No hay preguntas disponibles',
    );
    return '$_temp0';
  }

  @override
  String get mentorBulletPoint => '• ';

  @override
  String get pageNotFound => 'Página no encontrada';

  @override
  String get pageNotFoundDescription =>
      'La página que busca no existe o el enlace no es válido.';

  @override
  String get goToDashboard => 'Ir al panel';

  @override
  String get sending => 'Enviando';

  @override
  String get stopResponse => 'Detener respuesta';

  @override
  String get dailyReminderDescription =>
      'Reciba un recordatorio diario para estudiar a su hora preferida';

  @override
  String get notificationsBlockedBySystem =>
      'El sistema bloquea las notificaciones';

  @override
  String get notificationsBlockedBySystemHint =>
      'Permita las notificaciones de StudyKing en los ajustes del dispositivo para recibir recordatorios';

  @override
  String get reminderTime => 'Hora del recordatorio';

  @override
  String get dailyReminderTimeHelp => 'Hora del recordatorio diario';

  @override
  String get checkNudgesNow => 'Revisar avisos ahora';

  @override
  String get runNudgeChecks => 'Ejecutar avisos inmediatamente';

  @override
  String get nudgeCheckComplete => 'Revisión de avisos completada';

  @override
  String get nudgeCheckFailed => 'Revisión de avisos fallida';

  @override
  String get dailyCapWarningTitle => 'Advertencia de límite diario';

  @override
  String dailyCapWarningBody(int selectedMinutes, int remaining) {
    return 'Iniciar esta sesión excederá su límite diario. $selectedMinutes min seleccionados, $remaining min restantes. ¿Continuar?';
  }

  @override
  String get continueAnyway => 'Continuar de todas formas';

  @override
  String get focusFirstVisitHelp =>
      'El Modo de Enfoque tiene dos modos: Práctica (centro de estudio con sesiones de práctica integradas y completas) y Temporizador (temporizador de enfoque silencioso). Los tipos de sesión (Práctica Rápida, Repetición Espaciada, Áreas Débiles, Enfoque Libre) afectan qué preguntas aparecen en la práctica integrada. El modo Temporizador es para enfoque sin distracciones sin preguntas. Las estadísticas de sesión aparecen abajo.';

  @override
  String get focusFirstVisitShort =>
      'Estudio mide el tiempo, Práctica pregunta';

  @override
  String get contentManagement => 'Gestión de contenido';

  @override
  String get myUploads => 'Mis cargas';

  @override
  String get viewMyUploads => 'Ver sus materiales cargados';

  @override
  String get questionBank => 'Banco de preguntas';

  @override
  String get browseAndManageQuestions => 'Explorar y gestionar preguntas';

  @override
  String get failedUploads => 'Cargas fallidas';

  @override
  String sourceCountFailed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count fuentes fallaron al procesarse',
      one: '1 fuente falló al procesarse',
    );
    return '$_temp0';
  }

  @override
  String get noFailedUploads => 'Sin cargas fallidas';

  @override
  String get failedUploadsCheckError =>
      'No se pudieron revisar las cargas fallidas';

  @override
  String get breakDuration => 'Duración del descanso';

  @override
  String get sessionTracking => 'Seguimiento de sesiones';

  @override
  String get manualSessionTracker => 'Rastreador de sesiones manual';

  @override
  String get manualSessionTrackerDescription =>
      'Seguimiento manual del tiempo de estudio';

  @override
  String get sessionHistoryDescription =>
      'Revisar sesiones de estudio anteriores';

  @override
  String get exportProgressCsv => 'Exportar progreso CSV';

  @override
  String get featureLabelIngestion => 'Ingestión';

  @override
  String get featureLabelGeneral => 'General';

  @override
  String get deleteSourceTitle => 'Eliminar fuente';

  @override
  String get deleteSourceLessonsNotice =>
      'También se eliminarán las lecciones generadas a partir de esta fuente.';

  @override
  String get deleteSourceBody =>
      '¿Está seguro de que desea eliminar esta fuente?';

  @override
  String get dailyReminderNotificationTitle => 'Recordatorio de estudio diario';

  @override
  String get dailyReminderNotificationBody =>
      '¡Hora de estudiar! Tiene tareas de estudio planificadas para hoy.';

  @override
  String get wellbeingReminderNotificationTitle => 'Recordatorio de bienestar';

  @override
  String get wellbeingReminderBedtimeBody =>
      'Es hora de bajar el ritmo y descansar. El estudio de mañana será más fácil así.';

  @override
  String get wellbeingReminderBreakBody =>
      'Tome una pausa breve: estírese, hidrátese y respire.';

  @override
  String get wellbeingReminderPacingBody =>
      'Revise su ritmo. La constancia rinde más que el agotamiento.';

  @override
  String get addSubjectsForFocusHint =>
      'Agregue una materia para realizar un seguimiento del enfoque por materia.';

  @override
  String get retrying => 'Reintentando...';

  @override
  String get unableToResolveSubject =>
      'No se pudo encontrar la materia para este tema.';

  @override
  String get questionDeleted => 'Pregunta eliminada';

  @override
  String get deleteQuestion => 'Eliminar pregunta';

  @override
  String get deleteQuestionConfirm =>
      '¿Está seguro de que desea eliminar esta pregunta?';

  @override
  String get deleteQuestions => 'Eliminar preguntas';

  @override
  String deleteQuestionsConfirm(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count preguntas',
      one: '1 pregunta',
    );
    return '¿Está seguro de que desea eliminar $_temp0?';
  }

  @override
  String questionsDeleted(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count preguntas eliminadas',
      one: '1 pregunta eliminada',
    );
    return '$_temp0';
  }

  @override
  String get editQuestion => 'Editar pregunta';

  @override
  String get questionText => 'Texto de la pregunta';

  @override
  String get questionBankScreen => 'Banco de preguntas';

  @override
  String questionSubtitle(String questionType, String difficulty) {
    return '$questionType • $difficulty';
  }

  @override
  String get cancelSelection => 'Cancelar selección';

  @override
  String get deleteSelected => 'Eliminar seleccionadas';

  @override
  String get selectMultiple => 'Seleccionar múltiples';

  @override
  String get searchQuestions => 'Buscar preguntas';

  @override
  String get allSubjects => 'Todas las materias';

  @override
  String unassignedQuestionsFilter(int count) {
    return 'Sin materia ($count)';
  }

  @override
  String get allTypes => 'Todos los tipos';

  @override
  String get allModels => 'Todos los modelos';

  @override
  String get taskTypeFilterLabel => 'Filtro';

  @override
  String get sessionFilterLabel => 'Sesión';

  @override
  String get allSessions => 'Todas las sesiones';

  @override
  String get sessionUsageTitle => 'Uso de la sesión';

  @override
  String get sessionUsageEmpty =>
      'Todavía no hay uso medido registrado para esta sesión.';

  @override
  String get allSources => 'Todas las fuentes';

  @override
  String get acceleratePace =>
      'El estudiante lo está haciendo bien. Acelere el ritmo.';

  @override
  String get slowDownPace =>
      'El estudiante parece tener dificultades. Reduzca la velocidad, simplifique las explicaciones y proporcione más ejemplos.';

  @override
  String get maintainPace => 'Mantenga un ritmo de enseñanza constante.';

  @override
  String get greetingContext => 'Comience la lección calurosamente.';

  @override
  String get teachingContext =>
      'Enseñe el concepto paso a paso. Involucre al estudiante con preguntas.';

  @override
  String get exerciseContext =>
      'Dé al estudiante una pregunta de práctica para evaluar su comprensión.';

  @override
  String get feedbackContext =>
      'Proporcione retroalimentación constructiva sobre su respuesta.';

  @override
  String get adaptiveReviewContext =>
      'El estudiante necesita ayuda adicional. Vuelva a explicar el concepto de forma más sencilla. Use ejemplos diferentes.';

  @override
  String get closingContext => 'Concluya la lección. Resuma los puntos clave.';

  @override
  String evaluateStudentAnswerIntro(
    String subjectId,
    String topicTitle,
    String question,
    String studentAnswer,
  ) {
    return 'Evalúe esta respuesta del estudiante para la materia \"$subjectId\" sobre el tema \"$topicTitle\".\n\nPregunta: $question\n\nRespuesta del estudiante: $studentAnswer\n\nDevuelva un objeto JSON con:';
  }

  @override
  String get evalScoreDesc => '<0.0 a 1.0>';

  @override
  String get evalExplanationDesc =>
      '<comentario detallado explicando qué fue correcto/incorrecto>';

  @override
  String get evalPartialCreditDesc =>
      '<opcional 0.0-1.0 para partes parcialmente correctas>';

  @override
  String get evalConceptBreakdownDesc =>
      '<mapa opcional de nombre de concepto a puntuación de dominio 0.0-1.0>';

  @override
  String get evalCorrectAnswerDesc =>
      '<la respuesta correcta a la pregunta del ejercicio>';

  @override
  String get evalTypeDesc =>
      '<tipo de pregunta: typedAnswer|singleChoice|multiChoice|essay|mathExpression>';

  @override
  String get evalOptionsDesc =>
      '<para singleChoice/multiChoice, lista de opciones de respuesta; si no, vacío>';

  @override
  String minutesSemantics(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count minutos',
      one: '1 minuto',
    );
    return '$_temp0';
  }

  @override
  String breakRemainingLabel(String formattedTime) {
    return 'Quedan $formattedTime de descanso';
  }

  @override
  String get loading => 'Cargando...';

  @override
  String get pending => 'Pendiente';

  @override
  String get extracting => 'Extrayendo';

  @override
  String get processing => 'Procesando';

  @override
  String get summarizing => 'Resumiendo';

  @override
  String get generatingQuestions => 'Generando preguntas';

  @override
  String get generatingFlashcards => 'Generando tarjetas';

  @override
  String get contentLibrary => 'Biblioteca de contenido';

  @override
  String get sortOrder => 'Ordenar';

  @override
  String get sortBy => 'Ordenar por';

  @override
  String get allStatuses => 'Todos los estados';

  @override
  String get sourceDeleted => 'Fuente eliminada';

  @override
  String get alsoDeleteQuestions =>
      'Eliminar también las preguntas generadas de esta fuente';

  @override
  String get reprocess => 'Reprocesar';

  @override
  String get sourceProcessingInterrupted =>
      'El procesamiento se interrumpió por un reinicio de la aplicación. Reprocesa esta fuente para continuar.';

  @override
  String sourcesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count fuentes',
      one: '1 fuente',
    );
    return '$_temp0';
  }

  @override
  String get sourceNotFound => 'Fuente no encontrada';

  @override
  String get errorLoadingSource =>
      'Ocurrió un error al cargar la fuente. Intente de nuevo.';

  @override
  String errorLoadingSourceWithDetail(String error) {
    return 'Error al cargar la fuente: $error';
  }

  @override
  String get reprocessSource => 'Reprocesar fuente';

  @override
  String get reprocessingWarning =>
      'El reprocesamiento reemplazará las preguntas generadas existentes. ¿Continuar?';

  @override
  String get reprocessing => 'Reprocesando...';

  @override
  String get sourceDetail => 'Detalle de fuente';

  @override
  String get status => 'Estado';

  @override
  String get subject => 'Materia';

  @override
  String get id => 'ID';

  @override
  String get uploaded => 'Subido';

  @override
  String get processingFailed => 'Procesamiento fallido';

  @override
  String get topicClassification => 'Clasificación de tema';

  @override
  String get notYetClassified => 'Aún no clasificado';

  @override
  String get classifyNow => 'Clasificar ahora';

  @override
  String get summarySection => 'Resumen';

  @override
  String get noSummaryAvailable => 'No hay resumen disponible';

  @override
  String get studyGuideSection => 'Guía de estudio';

  @override
  String get noStudyGuideYet => 'Aún no hay guía de estudio.';

  @override
  String get generateStudyGuide => 'Generar guía de estudio';

  @override
  String get regenerateStudyGuide => 'Regenerar guía de estudio';

  @override
  String get studyGuideGenerating => 'Generando guía de estudio…';

  @override
  String get studyGuideReady => 'Guía de estudio lista';

  @override
  String get studyGuideGenerationFailed =>
      'No se pudo generar una guía de estudio. Inténtelo de nuevo.';

  @override
  String get studyGuideNoContent =>
      'Esta fuente aún no tiene texto extraído, así que no se puede generar una guía de estudio.';

  @override
  String get conceptMapSection => 'Mapa conceptual';

  @override
  String get noConceptMapYet => 'Aún no hay mapa conceptual.';

  @override
  String get generateConceptMap => 'Generar mapa conceptual';

  @override
  String get regenerateConceptMap => 'Regenerar mapa conceptual';

  @override
  String get conceptMapGenerating => 'Generando mapa conceptual…';

  @override
  String get conceptMapReady => 'Mapa conceptual listo';

  @override
  String get conceptMapGenerationFailed =>
      'No se pudo generar un mapa conceptual. Inténtelo de nuevo.';

  @override
  String get conceptMapNoContent =>
      'Esta fuente aún no tiene texto extraído, así que no se puede generar un mapa conceptual.';

  @override
  String get extractedText => 'Texto extraído';

  @override
  String extractedTextCount(int count) {
    return 'Texto Extraído ($count)';
  }

  @override
  String get searchInText => 'Buscar en texto';

  @override
  String get noSearchMatches =>
      'No se encontraron coincidencias en esta fuente';

  @override
  String get noExtractedText => 'No hay texto extraído disponible';

  @override
  String sourceContentCount(int count) {
    return 'Contenido de la Fuente ($count)';
  }

  @override
  String get noChunksAvailable =>
      'No hay contenido estructurado disponible para esta fuente';

  @override
  String unreadableChunks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'No se pudieron leer $count fragmentos guardados',
      one: 'No se pudo leer 1 fragmento guardado',
    );
    return '$_temp0';
  }

  @override
  String chunkLabel(int number) {
    return 'Fragmento $number';
  }

  @override
  String sourcePage(int page) {
    return 'p. $page';
  }

  @override
  String sourcePageRange(int start, int end) {
    return 'pp. $start-$end';
  }

  @override
  String figuresCount(int count) {
    return 'Figuras ($count)';
  }

  @override
  String figureLabel(int number) {
    return 'Figura $number';
  }

  @override
  String figurePageReference(int page) {
    return 'p. $page';
  }

  @override
  String get figureImageUnavailable => 'Imagen no disponible';

  @override
  String get generatedQuestions => 'Preguntas generadas';

  @override
  String generatedQuestionsCount(int count) {
    return 'Preguntas Generadas ($count)';
  }

  @override
  String get noQuestionsFromSource => 'No hay preguntas de esta fuente';

  @override
  String get difficulty => 'Dificultad';

  @override
  String get edit => 'Editar';

  @override
  String get aiGenerated => 'Generado por IA';

  @override
  String get needsReview => 'Requiere revisión';

  @override
  String get approve => 'Aprobar';

  @override
  String get questionApproved => 'Pregunta aprobada';

  @override
  String get lessonApproved => 'Lección aprobada';

  @override
  String get aiGeneratedUnverified => 'Generado por IA · aún sin revisar';

  @override
  String get manual => 'Manual';

  @override
  String get sources => 'Fuentes';

  @override
  String get viewSources => 'Ver fuentes';

  @override
  String get noSourcesForSubject => 'No hay fuentes para esta materia';

  @override
  String get remainingWorkload => 'Carga de trabajo restante';

  @override
  String get explanation => 'Explicación';

  @override
  String sourcesCountLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count fuentes',
      one: '1 fuente',
    );
    return '$_temp0';
  }

  @override
  String get difficultyDistribution => 'Distribución de dificultad';

  @override
  String get difficultyDistributionHint =>
      'Establezca el número de preguntas Fáciles, Medias y Difíciles. Deje todo en 0 para selección aleatoria equilibrada.';

  @override
  String get easyQuestions => 'Fácil';

  @override
  String get mediumQuestions => 'Media';

  @override
  String get hardQuestions => 'Difícil';

  @override
  String get totalSelected => 'Total seleccionado';

  @override
  String get practiceAction => 'Practicar';

  @override
  String get viewDetailsAction => 'Ver detalles';

  @override
  String mentorScheduleTopic(String topicTitle) {
    return 'Tema: $topicTitle';
  }

  @override
  String mentorContextLateNightWarning(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count sesiones iniciadas después de las 10 PM',
      one: '1 sesión iniciada después de las 10 PM',
    );
    return 'ADVERTENCIA: $_temp0 (estudio nocturno detectado)';
  }

  @override
  String get avgTimePerQuestion => 'Tiempo prom./pregunta';

  @override
  String examResultsSrsImpact(int count) {
    return 'Los resultados afectarán la programación de repaso espaciado de $count preguntas.';
  }

  @override
  String get questionsAtAGlance => 'Preguntas de un vistazo';

  @override
  String get noExamHistory => 'No hay historial de exámenes disponible';

  @override
  String get examHistory => 'Historial de exámenes';

  @override
  String durationMinutesSeconds(int minutes, int seconds) {
    return '${minutes}m ${seconds}s';
  }

  @override
  String get viewPastExamResults => 'Ver resultados de exámenes anteriores';

  @override
  String get mentorContextHeader => 'Contexto actual del estudiante:';

  @override
  String mentorContextTotalAttempts(int count) {
    return 'Intentos totales: $count';
  }

  @override
  String mentorContextCorrectAttempts(int count) {
    return 'Intentos correctos: $count';
  }

  @override
  String mentorContextAccuracy(String percent) {
    return 'Precisión: $percent%';
  }

  @override
  String mentorContextTopicsStudied(int count) {
    return 'Temas estudiados: $count';
  }

  @override
  String mentorContextWeeklyActivity(int count) {
    return 'Actividad semanal: $count intentos';
  }

  @override
  String mentorContextTotalStudyTime(String hours) {
    return 'Tiempo total de estudio: $hours horas';
  }

  @override
  String mentorContextPlanPhase(int currentDay, int totalDays) {
    return 'Plan existente: fase actual (día $currentDay de $totalDays)';
  }

  @override
  String mentorContextPlanAdherence(String percent) {
    return 'Adherencia al plan: $percent';
  }

  @override
  String mentorContextLowAdherence(int count) {
    return 'Baja adherencia durante $count días consecutivos';
  }

  @override
  String mentorContextDaysSinceActivity(int count) {
    return 'Días desde la última actividad: $count';
  }

  @override
  String mentorContextWelcomeBack(int count) {
    return 'IMPORTANTE: El estudiante regresa después de una ausencia de $count días. Proporcione una cálida bienvenida y sugiera pasos específicos para ponerse al día.';
  }

  @override
  String mentorContextActiveRoadmaps(int count) {
    return 'Rutas de aprendizaje activas: $count';
  }

  @override
  String mentorContextRoadmapProgress(String goal, int completed, int total) {
    return '$goal: $completed/$total hitos completados';
  }

  @override
  String mentorContextNextMilestone(String title, String dueDate) {
    return 'Próximo hito: \"$title\" vence $dueDate';
  }

  @override
  String mentorContextPendingActions(int count) {
    return 'Acciones pendientes que esperan decisión: $count';
  }

  @override
  String mentorContextPendingActionItem(String type, String topic) {
    return '$type: $topic';
  }

  @override
  String mentorContextUpcomingLessons(int count) {
    return 'Próximas lecciones (próximas $count):';
  }

  @override
  String mentorContextLessonItem(String title, String time, int duration) {
    return '\"$title\" a las $time (${duration}min)';
  }

  @override
  String get mentorContextWeakTopics => 'Temas débiles que necesitan atención:';

  @override
  String mentorContextWeakTopicItem(String topic, String accuracy) {
    return '$topic (precisión: $accuracy%)';
  }

  @override
  String mentorContextStudyTimeToday(int minutes) {
    return 'Tiempo de estudio de hoy: $minutes minutos';
  }

  @override
  String mentorContextCapExceeded(int cap, int today) {
    return 'ADVERTENCIA: Límite diario de estudio ($cap min) excedido por $today minutos';
  }

  @override
  String mentorContextCapRemaining(int cap, int remaining) {
    return 'Límite diario: $cap minutos ($remaining min restantes)';
  }

  @override
  String mentorContextStreak(int count) {
    return '¡Felicidades! Racha de $count días de estudio!';
  }

  @override
  String mentorContextStreakGood(int count) {
    return '$count días consecutivos de estudio - ¡buena consistencia!';
  }

  @override
  String mentorContextStreakAtRisk(int count) {
    return 'Su racha de $count días está en riesgo — no ha estudiado hoy. Una revisión rápida mantendrá la racha.';
  }

  @override
  String mentorContextWellbeing(String fatigueLevel) {
    return 'Bienestar autoinformado del estudiante: el nivel de fatiga es $fatigueLevel. Considere recomendar descanso y una carga de estudio más ligera.';
  }

  @override
  String mentorContextSessionsToday(int count) {
    return 'Sesiones hoy: $count';
  }

  @override
  String get createQuestion => 'Crear pregunta';

  @override
  String get questionTextHint => 'Ingrese el texto de la pregunta';

  @override
  String get answerOptions => 'Opciones de respuesta';

  @override
  String markOptionCorrect(int number) {
    return 'Marcar la opción $number como correcta';
  }

  @override
  String get addOption => 'Agregar opción';

  @override
  String get correctAnswerLabel => 'Respuesta correcta';

  @override
  String get selectCorrectAnswer => 'Seleccionar respuesta correcta';

  @override
  String get questionCreated => 'Pregunta creada exitosamente';

  @override
  String get manageQuestions => 'Gestionar preguntas';

  @override
  String get backupContainsSensitiveData =>
      'Esta copia de seguridad contiene datos sensibles (clave API, configuración del modelo). Tenga cuidado al compartir este archivo.';

  @override
  String get excludeSensitiveData => 'Excluir datos sensibles';

  @override
  String get includeSensitiveData => 'Incluir datos sensibles';

  @override
  String get sensitiveDataWillBeExcluded =>
      'Los datos sensibles serán excluidos: su clave API, perfil, memoria del mentor e historial de chat no se incluyen, por lo que restaurar esta copia no los recuperará.';

  @override
  String get selectBoxesToRestore => 'Seleccionar secciones para restaurar';

  @override
  String get selectAll => 'Seleccionar todo';

  @override
  String get deselectAll => 'Deseleccionar todo';

  @override
  String get selectedBoxesWillBeOverwritten =>
      'Las secciones seleccionadas serán completamente sobrescritas.';

  @override
  String get restoreKeepsLocalApiEndpoint =>
      'Se mantendrá su proveedor y endpoint de IA actuales: una copia de seguridad no puede reemplazar el proveedor vinculado a su clave API almacenada.';

  @override
  String get autoBackup => 'Copia de seguridad automática';

  @override
  String get autoBackupDescription =>
      'Programar copias de seguridad automáticas';

  @override
  String get backupIntervalDaily => 'Diario';

  @override
  String get backupIntervalWeekly => 'Semanal';

  @override
  String get backupIntervalNever => 'Nunca';

  @override
  String get lastBackup => 'Última copia';

  @override
  String aiTaskFailedNotification(String feature) {
    return 'Tarea de IA fallida: $feature';
  }

  @override
  String aiTaskFailedBody(String feature, String error) {
    return 'La tarea \'$feature\' falló. $error';
  }

  @override
  String get questionBankLink => 'Banco de preguntas';

  @override
  String get overwriteRestore => 'Sobrescribir todo';

  @override
  String get mergeRestore => 'Combinar (omitir existentes)';

  @override
  String get backupCompleted => 'Copia de seguridad completada automáticamente';

  @override
  String get viewInSettings => 'Abrir Ajustes';

  @override
  String get phaseGreeting => 'Saludo';

  @override
  String get phaseTeaching => 'Enseñanza';

  @override
  String get phaseExercise => 'Ejercicio';

  @override
  String get phaseFeedback => 'Retroalimentación';

  @override
  String get phaseAdaptiveReview => 'Revisión adaptativa';

  @override
  String get phaseClosing => 'Cierre';

  @override
  String examSessionTitle(String mode, String subject) {
    return '$mode – $subject';
  }

  @override
  String get signOutComplete => 'Cerrar sesión – hecho';

  @override
  String importFailedWithError(String error) {
    return 'Importación fallida: $error';
  }

  @override
  String legacyApiKeysNotPreserved(String error) {
    return 'La copia de seguridad se restauró, pero sus claves de API heredadas no se pudieron guardar: $error';
  }

  @override
  String get scheduleTimeInPast => 'Elija una hora futura.';

  @override
  String scheduleTimeLabel(String time) {
    return 'Hora: $time';
  }

  @override
  String scheduleDurationLabel(String duration) {
    return 'Duración: $duration';
  }

  @override
  String recordCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count registros',
      one: '1 registro',
    );
    return '$_temp0';
  }

  @override
  String get couldNotEvaluateAnswer => 'No se pudo evaluar la respuesta.';

  @override
  String couldNotEvaluateAnswerWithError(String error) {
    return 'No se pudo evaluar la respuesta: $error';
  }

  @override
  String tutorImageAnalysisUserPrompt(String imageData) {
    return 'El estudiante ha enviado trabajo escrito a mano / una imagen. Analiza y proporciona retroalimentación, identificando errores y sugiriendo mejoras.\n\n$imageData';
  }

  @override
  String get tutorImageAnalysisSystemPrompt =>
      'El estudiante ha enviado este trabajo. Analiza y proporciona retroalimentación.';

  @override
  String dependenciesTitle(String topic) {
    return '$topic — Dependencias';
  }

  @override
  String get prerequisites => 'Requisitos previos';

  @override
  String get noTopicsForPrerequisites =>
      'No hay otros temas disponibles como requisitos previos.';

  @override
  String get noDescription => 'Sin descripción';

  @override
  String masteryThreshold(String percent) {
    return 'Umbral de Dominio: $percent%';
  }

  @override
  String get requiredTopic => 'Tema requerido';

  @override
  String get requiredTopicOn => 'El estudiante debe dominar este tema';

  @override
  String get requiredTopicOff => 'Tema opcional — puede omitirse';

  @override
  String syllabusWeight(String weight) {
    return 'Peso del Temario: $weight';
  }

  @override
  String get parentTopic => 'Tema padre';

  @override
  String get rootTopic => 'Ninguno (tema raíz)';

  @override
  String sortOrderValue(int order) {
    return 'Orden: $order';
  }

  @override
  String topicCreated(String title) {
    return 'Tema \"$title\" creado';
  }

  @override
  String topicCreateFailed(String error) {
    return 'Error al crear tema: $error';
  }

  @override
  String get editTopicTitle => 'Editar tema';

  @override
  String topicUpdated(String title) {
    return 'Tema \"$title\" actualizado';
  }

  @override
  String topicUpdateFailed(String error) {
    return 'Error al actualizar tema: $error';
  }

  @override
  String get dependenciesUpdated => 'Dependencias actualizadas';

  @override
  String dependenciesUpdateFailed(String error) {
    return 'Error al actualizar dependencias: $error';
  }

  @override
  String get dependencyCycleBlocked =>
      'No se puede guardar: se crearía una dependencia circular.';

  @override
  String prerequisiteCycleHidden(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count temas están ocultos porque ya dependen de este tema.',
      one: '1 tema está oculto porque ya depende de este tema.',
    );
    return '$_temp0';
  }

  @override
  String get deleteTopicTitle => 'Eliminar tema';

  @override
  String deleteTopicConfirm(String topic) {
    return '¿Eliminar \"$topic\"? Esto lo eliminará de todas las listas de dependencias.';
  }

  @override
  String get topicDeleted => 'Tema eliminado';

  @override
  String topicDeleteFailed(String error) {
    return 'Error al eliminar tema: $error';
  }

  @override
  String get topicTitleLabel => 'Título del tema';

  @override
  String get topicTitleHint => 'p. ej., Estructura Atómica';

  @override
  String get topicDescriptionLabel => 'Descripción del tema';

  @override
  String get topicDescriptionHint => 'Describa el alcance del tema';

  @override
  String get syllabusTextLabel => 'Texto del plan de estudios';

  @override
  String get syllabusTextHint => 'Puntos del plan de estudios cubiertos';

  @override
  String get addTopicTitle => 'Agregar tema';

  @override
  String topicCountTemplate(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count temas',
      one: '1 tema',
    );
    return '$_temp0';
  }

  @override
  String get dependenciesNav => 'Dependencias';

  @override
  String prerequisitesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count requisitos previos',
      one: '1 requisito previo',
    );
    return '$_temp0';
  }

  @override
  String downstreamCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count dependientes',
      one: '1 dependiente',
    );
    return '$_temp0';
  }

  @override
  String get hasParent => 'Tiene padre';

  @override
  String get addTopicTooltip => 'Agregar tema';

  @override
  String downstreamTopicWarning(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count temas dependientes dependen',
      one: '1 tema dependiente depende',
    );
    return '⚠ $_temp0 de este tema y pueden necesitar actualización.';
  }

  @override
  String get prerequisitesNotMet => 'Prerrequisitos no cumplidos';

  @override
  String get practicePrerequisites => 'Practicar prerrequisitos';

  @override
  String prerequisiteMasteryRequired(String topicNames) {
    return 'Este tema requiere dominio de: $topicNames. ¿Desea practicar esos primero?';
  }

  @override
  String get inlinePracticeSubtitle =>
      'Practique directamente en modo de enfoque — el temporizador no corre durante la práctica';

  @override
  String get timerOnlyDescription =>
      'El modo temporizador es un temporizador de enfoque silencioso. Las preguntas y la práctica están disponibles en la pestaña Práctica.';

  @override
  String get resumeFocusSessionTitle => '¿Reanudar la sesión de concentración?';

  @override
  String get resumeFocusSessionBody =>
      'Una sesión de concentración anterior sigue en curso. Reanúdela para continuar o descártela para cerrarla conservando el tiempo que ya estudió.';

  @override
  String get dismissSessionKeepTime => 'Descartar y conservar el tiempo';

  @override
  String get generateLessonFromContent => 'Generar lección desde este material';

  @override
  String get generateLessonFromContentHint =>
      'Crea una lección generada por IA con diapositivas, ejercicios y bloques de resumen';

  @override
  String subjectNoTopics(String subjectName) {
    return '$subjectName no tiene temas. Agregue temas primero o suba un programa de estudios.';
  }

  @override
  String get noActivityShort => '—';

  @override
  String courseNotFound(String courseName) {
    return 'Curso \'$courseName\' no encontrado. Créelo primero en la pestaña Temas, o seleccione de las materias existentes usando el modo multi-programa.';
  }

  @override
  String get planSubjectHint =>
      'Ingrese el nombre de una materia existente para basar el plan en su programa de estudios';

  @override
  String get chat => 'Chat';

  @override
  String get slides => 'Diapositivas';

  @override
  String get connectionHealth => 'Estado de la conexión';

  @override
  String get notTested => 'No probado';

  @override
  String get mentorMessageFailed => 'No se pudo enviar su mensaje.';

  @override
  String get messageFailedRetry => 'Mensaje fallido. Toque para reintentar.';

  @override
  String get share => 'Compartir';

  @override
  String get shareFailed => 'No se pudieron compartir los resultados.';

  @override
  String backupShareText(String date) {
    return 'Copia de seguridad de StudyKing — $date';
  }

  @override
  String get backupNow => 'Hacer copia ahora';

  @override
  String get shareLastBackup => 'Compartir última copia';

  @override
  String get exportReports => 'Exportar informes';

  @override
  String get readAloud => 'Leer en voz alta';

  @override
  String get uploadFile => 'Subir archivo';

  @override
  String get fileAttached => 'Archivo adjunto';

  @override
  String get recordingComplete => 'Grabación completa';

  @override
  String get recordingInProgress => 'Grabación en curso';

  @override
  String get startRecording => 'Iniciar grabación';

  @override
  String lessonSystemPrompt(String localeName) {
    return 'Eres una IA de planificación de lecciones. Genera contenido educativo en $localeName. Tu respuesta debe ser JSON válido.';
  }

  @override
  String lessonBuildPrompt(String topicTitle, String localeName) {
    return 'Genera un plan de lección estructurado para el tema: \"$topicTitle\". Incluye diapositivas (conceptos clave), ejemplos, ejercicios y un resumen. Responde en $localeName. Formatea tu respuesta como un arreglo JSON de bloques, cada uno con campos \"type\" (slide, text, example, exercise, quiz, summary) y \"content\". Para los bloques de quiz incluye también \"answerKey\" (la respuesta correcta; usa \"||\" entre alternativas) y \"options\" (un arreglo JSON de etiquetas de opción; omítelo o usa un arreglo vacío para preguntas abiertas).';
  }

  @override
  String lessonBuildPromptFromSource(
    String sourceContent,
    String topicTitle,
    String localeName,
  ) {
    return 'Basado en el siguiente material fuente, genera una lección estructurada:\n\n$sourceContent\n\nTema: $topicTitle\nGenera diapositivas, ejemplos, ejercicios y un resumen. Responde en $localeName como un arreglo JSON de bloques.';
  }

  @override
  String get mentorCheckIn => 'Control del mentor';

  @override
  String get nextUp => 'Próximo';

  @override
  String get scheduledLesson => 'Lección programada';

  @override
  String upcomingLessonsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count lecciones próximas',
      one: '1 lección próxima',
    );
    return '$_temp0';
  }

  @override
  String reviewsDueCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count revisiones pendientes',
      one: '1 revisión pendiente',
    );
    return '$_temp0';
  }

  @override
  String get dueForReviewSubtitle =>
      'Pendiente de revisión por repaso espaciado';

  @override
  String weakTopicsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count temas débiles',
      one: '1 tema débil',
    );
    return '$_temp0';
  }

  @override
  String get practiceWeakAreas => 'Practicar áreas débiles';

  @override
  String lessonsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '~$count lecciones',
      one: '~$count lección',
    );
    return '$_temp0';
  }

  @override
  String topicsNeedAttention(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count temas necesitan atención',
      one: '1 tema necesita atención',
    );
    return '$_temp0';
  }

  @override
  String get stopRecording => 'Detener grabación';

  @override
  String get incorrectAnswer => 'Respuesta incorrecta';

  @override
  String get answerSubmittedForReview => 'Respuesta enviada para revisión';

  @override
  String get loadingWithEllipsis => 'Cargando...';

  @override
  String get whileYouWereAway => '--- Mientras estabas ausente ---';

  @override
  String get endOfPendingMessages => '--- Fin de mensajes pendientes ---';

  @override
  String get lessonPractice => 'Práctica de lección';

  @override
  String lessonPracticeWithTopic(String topic) {
    return 'Práctica de lección: $topic';
  }

  @override
  String pageIndicator(int current, int total) {
    return '$current / $total';
  }

  @override
  String get mentorMessages => 'Mensajes del mentor';

  @override
  String get readyToContinueLearning => '¿Listo para seguir aprendiendo?';

  @override
  String get graphCanvas => 'Lienzo de gráficos';

  @override
  String get drawYourGraphHere => 'Dibuje su gráfico aquí';

  @override
  String strokesCountPoints(int strokes, int points) {
    return '$strokes trazos, $points puntos';
  }

  @override
  String get toolFreehand => 'Mano alzada';

  @override
  String get toolLine => 'Línea';

  @override
  String get toolRectangle => 'Rectángulo';

  @override
  String get toolCircle => 'Círculo';

  @override
  String get toolText => 'Texto';

  @override
  String get toolPlotPoint => 'Punto';

  @override
  String get toolEraser => 'Borrador';

  @override
  String get unableToDisplayEvaluation =>
      'No se puede mostrar el resultado de la evaluación';

  @override
  String get micPermissionDenied =>
      'Acceso al micrófono denegado. Actívalo en Ajustes para usar la entrada de voz.';

  @override
  String get focusTimerLabel => '(Enfoque)';

  @override
  String get voiceListeningHint => 'Escuchando. Hable ahora.';

  @override
  String get boldText => 'Texto en negrita';

  @override
  String get boldTextDescription =>
      'Usar fuente en negrita para el texto en toda la aplicación';

  @override
  String get voiceInputNotAvailable => 'Entrada de voz no disponible';

  @override
  String get microphonePermissionRequired => 'Permiso de micrófono requerido';

  @override
  String get showOnboardingTour => 'Mostrar tour de introducción';

  @override
  String get saveOnly => 'Solo guardar';

  @override
  String get saveAndAddAnother => 'Guardar y agregar otro';

  @override
  String get proceedAnyway => 'Continuar de todos modos';

  @override
  String get modelCapabilityWarningTitle => 'Aviso de capacidad del modelo';

  @override
  String get modelCapabilityWarningBody =>
      'Es posible que su modelo seleccionado no admita el análisis de imágenes o audio. ¿Continuar de todos modos?';

  @override
  String get ocrEngineMode => 'Modo del motor OCR';

  @override
  String get ocrEngineModeDescription =>
      'Cómo se procesan las imágenes y PDF escaneados. Rápido usa OCR en el dispositivo (sin conexión, instantáneo). Preciso usa el modelo de IA. Híbrido usa primero el OCR en el dispositivo y recurre a la IA solo cuando la confianza es baja.';

  @override
  String get ocrModeFast => 'Rápido (en dispositivo)';

  @override
  String get ocrModeAccurate => 'Preciso (IA)';

  @override
  String get ocrModeHybrid => 'Híbrido (recomendado)';

  @override
  String processingElapsed(int seconds) {
    return 'Procesando... ${seconds}s transcurridos';
  }

  @override
  String progressStageLabel(int current, int total) {
    return 'Etapa $current de $total';
  }

  @override
  String get practiceAllQuestions => 'Practicar todas las preguntas';

  @override
  String get noQuestionsToPractice => 'Sin preguntas para practicar';

  @override
  String get questionsWithoutTopicWarning =>
      'Estas preguntas no están vinculadas a ningún tema. Use el clasificador de temas o edite el tema de la fuente para habilitar la práctica específica de temas.';

  @override
  String get keepOldQuestionsLabel => 'Conservar preguntas antiguas';

  @override
  String get keepOldQuestionsHint =>
      'Las preguntas antiguas se conservarán junto con las nuevas';

  @override
  String get postUploadGuidance =>
      '¡Ahora puede practicar las preguntas generadas en la pestaña de Práctica!';

  @override
  String get uploadInProgressTitle => 'Subida en progreso';

  @override
  String get uploadInProgressBody =>
      'Hay una subida en progreso. ¿Cancelar y volver atrás?';

  @override
  String get selected => 'seleccionado(s)';

  @override
  String get syllabusUploadToggle => 'Subir como plan de estudios';

  @override
  String get syllabusUploadToggleHint =>
      'Marque esta carga como un plan de estudios para la generación estructurada de temas';

  @override
  String get curriculumTopicsAvailable =>
      'Temas del plan de estudios disponibles';

  @override
  String noCurriculumTopicsFor(String name) {
    return 'No se encontraron temas del plan de estudios para \"$name\". Puede agregar temas manualmente.';
  }

  @override
  String get failedToLoadTopics => 'No se pudieron cargar los temas';

  @override
  String get undoSkippedSourceExists =>
      'Deshacer omitido: este recurso ya existe de nuevo.';

  @override
  String get backupProvider => 'Proveedor de respaldo';

  @override
  String get backupProviderDescription =>
      'Proveedor de IA secundario opcional para conmutación por error';

  @override
  String get backupApiKey => 'Clave API de respaldo';

  @override
  String get jevTopicClassification => 'Preparación de documentos con Jev';

  @override
  String get jevApiKey => 'Clave de API de TypeSafe (opcional)';

  @override
  String get jevApiKeyDescription =>
      'Al añadir una clave, se envían el texto extraído y los nombres de los temas a TypeSafe para clasificar temas, detectar texto de relleno y verificar las secciones de los documentos importados por el mentor. Su modelo de lenguaje se encarga de los casos dudosos y los errores. Borre la clave para desactivar Jev.';

  @override
  String get backupApiKeyDescription =>
      'Clave API para el proveedor de respaldo';

  @override
  String get backupBaseUrl => 'URL base de respaldo';

  @override
  String get backupModel => 'Modelo de respaldo';

  @override
  String get backupModelHint => 'p. ej., gpt-4o-mini';

  @override
  String get backupModelDescription =>
      'ID del modelo para el proveedor de respaldo';

  @override
  String providerTimedOut(String providerName) {
    return '$providerName superó el tiempo de espera. Intente de nuevo.';
  }

  @override
  String providerConnectionFailed(String providerName) {
    return 'Conexión a $providerName fallida. Verifique su red y clave API.';
  }

  @override
  String get responseInterrupted => 'Respuesta interrumpida. Intente de nuevo.';

  @override
  String get providerFailoverNotice =>
      'El proveedor principal de IA falló, por lo que esta respuesta proviene de un proveedor de respaldo.';

  @override
  String get whatIsApiKey => '¿Qué es una clave API?';

  @override
  String get whatIsApiKeyDescription =>
      'Una clave API permite a StudyKing usar servicios de IA como generar preguntas y tutoría. Puede obtener una gratis de proveedores como OpenRouter u OpenAI, o ejecutar un modelo local con Ollama.';

  @override
  String get statsAppearAfterLearning =>
      '¡Verá sus estadísticas aquí una vez que empiece a aprender!';

  @override
  String get topicsCreatedTitle => 'Temas creados';

  @override
  String get topicsCreatedDescription =>
      'Los temas se crearon automáticamente según nuestro plan de estudios estándar. Puede revisarlos y editarlos en cualquier momento.';

  @override
  String get reviewAndEdit => 'Revisar y editar';

  @override
  String topicSubtopicsCount(int count) {
    return '$count subtemas';
  }

  @override
  String get configureApiKey => 'Configurar clave API';

  @override
  String get recommended => 'Recomendado';

  @override
  String get openRouterSetupGuide =>
      'Visite openrouter.ai/keys → Cree una cuenta → Copie la clave API → Péguela aquí';

  @override
  String get ollamaSetupGuide =>
      'Descargue Ollama de ollama.ai → Ejecútelo localmente → Use la URL predeterminada';

  @override
  String get openAiSetupGuide =>
      'Visite platform.openai.com/api-keys → Cree una nueva clave → Cópiela aquí';

  @override
  String get openCodeGoSetupGuide =>
      'Visite opencode.ai/console → Suscríbase a Go → Copie la clave API → Péguela aquí';

  @override
  String get openCodeGoApiKeyDescription =>
      'Se envía a OpenCode Go. Obtenga su clave en https://opencode.ai/console';

  @override
  String get firstPracticeBanner =>
      '¿Es la primera vez que practicas? ¡Practica Rápida es un excelente lugar para comenzar!';

  @override
  String get recommendedForBeginners => 'Recomendado para principiantes';

  @override
  String get letsCreatePlanTitle => '¡Creemos su plan de estudio!';

  @override
  String get letsCreatePlanDesc =>
      'Dígame qué quiere aprender y por cuánto tiempo. Crearé un plan personalizado.';

  @override
  String get quickPlan => 'Plan rápido';

  @override
  String get startPracticing => 'Comenzar a practicar';

  @override
  String get setupCompleteTitle => '¡Gran trabajo de configuración!';

  @override
  String get setupCompleteDesc =>
      'Ya está listo para empezar a aprender. Esto es lo que puede hacer a continuación:';

  @override
  String get suggestedNextActions => 'Acciones sugeridas';

  @override
  String providerSetupGuide(String providerName) {
    return 'Cómo comenzar con $providerName:';
  }

  @override
  String get curriculumBasedTopics =>
      'Estos temas se basan en nuestro plan de estudios estándar. Puede editarlos en cualquier momento.';

  @override
  String get pleaseWait => 'Espere un momento…';

  @override
  String get difficultyRandomDistribution =>
      'Las preguntas se distribuirán aleatoriamente por dificultad';

  @override
  String questionsRemainingCount(String count) {
    return 'Restantes: $count';
  }

  @override
  String get profileDeleted => 'Perfil eliminado exitosamente';

  @override
  String get restartRequiredTitle => 'Reinicio necesario';

  @override
  String get restartRequiredBody =>
      'Los datos de su cuenta se eliminaron. Cierre y vuelva a abrir StudyKing para continuar.';

  @override
  String get closeApp => 'Cerrar la aplicación';

  @override
  String get restoreBackupPassword => 'Contraseña de la copia de seguridad';

  @override
  String get backupEncryptionPassword => 'Contraseña de cifrado (opcional)';

  @override
  String get backupEncryptionPasswordHint => 'Dejar vacío sin cifrado';

  @override
  String get backupPasswordConfirm => 'Confirmar contraseña';

  @override
  String get backupPasswordMismatch => 'Las contraseñas no coinciden';

  @override
  String backupPasswordTooShort(int minLength) {
    return 'Use al menos $minLength caracteres';
  }

  @override
  String get showPassword => 'Mostrar contraseña';

  @override
  String get hidePassword => 'Ocultar contraseña';

  @override
  String get backupUnavailableOnWeb =>
      'La copia de seguridad y la restauración no están disponibles en la versión web. Use la app móvil o de escritorio.';

  @override
  String get practiceTheseTopics => 'Practicar estos temas';

  @override
  String get practiceLessonBlocks => 'Repasar bloques de lección';

  @override
  String get tutorInitFailedGeneric =>
      'Error al iniciar el tutor. Verifique su configuración de API en Ajustes e intente de nuevo.';

  @override
  String get mentorInitFailedGeneric =>
      'Error al iniciar el mentor. Verifique su configuración de API en Ajustes e intente de nuevo.';

  @override
  String get tagline => 'Compañero de aprendizaje con IA';

  @override
  String get preparingTutorLesson => 'Preparando su lección...';

  @override
  String get mentorStartPracticing =>
      '¡Empiece una sesión de práctica para ver sus estadísticas!';

  @override
  String get mentorNoPracticeData =>
      'Aún no hay datos de práctica? ¡empieza a practicar para desbloquear información personalizada!';

  @override
  String get mentorNoPracticeDataShort => 'Aún no hay datos de práctica.';

  @override
  String get mentorHelpTitle => 'Lo que puedo hacer';

  @override
  String get mentorCapabilitiesIntro =>
      'Soy su asistente académico IA. Esto es en lo que puedo ayudarle:';

  @override
  String get mentorCapabilityProgress =>
      'Revisar su progreso de estudio y precisión';

  @override
  String get mentorCapabilitySchedule => 'Programar y reprogramar lecciones';

  @override
  String get mentorCapabilityPlan =>
      'Crear planes de estudio y hojas de ruta a largo plazo';

  @override
  String get mentorCapabilityMotivate => 'Mantenerte motivado y encaminado';

  @override
  String get mentorCapabilityTopics =>
      'Ayudarle a decidir qué estudiar a continuación';

  @override
  String get mentorCapabilityNudge =>
      'Enviar recordatorios y controles de bienestar';

  @override
  String get mentorCapabilityProgressShort => 'Ver progreso';

  @override
  String get mentorHelpScheduleHint =>
      'Ayúdame a programar una sesión de estudio';

  @override
  String get mentorHelpTopicsHint => '¿Qué debería estudiar a continuación?';

  @override
  String get srSectionTitle => 'Repetición espaciada';

  @override
  String get srMinInterval => 'Intervalo mínimo';

  @override
  String get srMaxInterval => 'Intervalo máximo';

  @override
  String get srDailyReviewLimit => 'Límite diario de repaso';

  @override
  String get selectModelWarning =>
      'Por favor seleccione un modelo antes de guardar.';

  @override
  String get providerChangedTitle => 'Proveedor cambiado';

  @override
  String get providerChangedBody =>
      'Cambiar de proveedor borra el modelo seleccionado y usa la clave API guardada para el nuevo proveedor.';

  @override
  String get practiceQuestions => 'Preguntas de práctica';

  @override
  String get startLesson => 'Comenzar lección';

  @override
  String get feedbackSectionTitle => '¿Le fue útil?';

  @override
  String get feedbackThumbsUp => 'Sí, útil';

  @override
  String get feedbackThumbsDown => 'No, no útil';

  @override
  String get feedbackStarRatingLabel => 'Califica la calidad';

  @override
  String get feedbackCommentHint => 'Agregue un comentario (opcional)';

  @override
  String get feedbackReportIncorrect => 'Reportar contenido incorrecto';

  @override
  String get feedbackReportIncorrectHint =>
      'Marque esta explicación o contenido como incorrecto para que lo revisemos.';

  @override
  String get feedbackSubmit => 'Enviar comentarios';

  @override
  String get feedbackThanks => '¡Gracias por sus comentarios!';

  @override
  String get feedbackReportedBadge => 'Reportado';

  @override
  String get feedbackTargetExplanation => 'Explicación';

  @override
  String get feedbackTargetLesson => 'Lección';

  @override
  String get feedbackTargetContent => 'Contenido';

  @override
  String get lessonsNeedingReviewTitle => 'Lecciones que necesitan revisión';

  @override
  String get lessonsNeedingReviewEmpty =>
      'No hay lecciones marcadas para revisión';

  @override
  String get mentorReportedFeedbackHeading => 'Contenido de IA reportado';

  @override
  String get mentorReportedFeedbackSubtitle =>
      'Los estudiantes marcaron estas explicaciones o lecciones como incorrectas. Revíselas y haga seguimiento.';

  @override
  String get mentorReportedFeedbackNone => 'Aún no hay contenido reportado.';

  @override
  String get lessonsToMasteryTitle => 'Lecciones para dominar';

  @override
  String remainingLessonsToMastery(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Quedan $count lecciones para alcanzar el dominio',
      one: 'Queda 1 lección para alcanzar el dominio',
      zero: 'No quedan lecciones para alcanzar el dominio',
    );
    return '$_temp0';
  }

  @override
  String get masteryProgress => 'Progreso de dominio';

  @override
  String lessonsRange(int min, int max) {
    return '~$min-$max lecciones';
  }

  @override
  String get lessonPaceAssumed =>
      'Se asume un ritmo típico: practique más para una estimación personal';

  @override
  String get activeStudyPlan => 'Plan de estudio activo';

  @override
  String get switchStudyPlan => 'Cambiar plan de estudio';

  @override
  String get planName => 'Nombre del plan';

  @override
  String get newStudyPlan => 'Nuevo plan de estudio';

  @override
  String get deleteStudyPlan => 'Eliminar plan de estudio';

  @override
  String get confirmDeleteStudyPlan =>
      '¿Eliminar este plan de estudio? No se puede deshacer.';

  @override
  String get noStudyPlanSelected => 'Ningún plan de estudio seleccionado';

  @override
  String get uploadPhotoOfWork => 'Suba una foto de su trabajo';

  @override
  String get describeYourGraphAnswer => 'Describa su gráfico con texto...';

  @override
  String get interpretingImage => 'Interpretando imagen…';

  @override
  String get visionInterpretationFailed =>
      'No se pudo leer la imagen. Inténtelo de nuevo o escriba su respuesta.';

  @override
  String get visionUnavailable =>
      'La interpretación de imágenes no está disponible. Configure un modelo de IA para activarla.';

  @override
  String recognizedFromImage(String text) {
    return 'Reconocido en la imagen: $text';
  }

  @override
  String get syllabusAll => 'Todos los planes de estudio';

  @override
  String get syllabusBreakdownTitle => 'Progreso por plan de estudio';

  @override
  String get syllabusCompletion => 'Completado';

  @override
  String get syllabusWeakCount => 'Temas débiles';

  @override
  String syllabusStudyTimeHours(String hours) {
    return 'Tiempo de estudio: $hours h';
  }

  @override
  String get mentorContextSyllabusGoals => 'Objetivos del plan de estudio';

  @override
  String get mentorContextActiveSyllabus => 'Plan de estudio activo';

  @override
  String get mentorContextNoMaterials =>
      'No se han subido materiales de estudio. Cuando el estudiante pregunte sobre un curso, sugiera subir un plan de estudios o libro de texto, o usar un currículo estándar.';

  @override
  String tutorSyllabusSwitched(String title) {
    return 'Syllabus activo cambiado a $title.';
  }

  @override
  String get tutorSyllabusSwitchedAll => 'Mostrando todos los syllabi.';

  @override
  String get learningStyleInsightsTitle =>
      'Información del estilo de aprendizaje';

  @override
  String get preferredContentLabel => 'Contenido preferido';

  @override
  String get optimalSessionLabel => 'Sesión óptima';

  @override
  String get visualLearnerLabel => 'Aprendiz visual';

  @override
  String get yesLabel => 'Sí';

  @override
  String get noLabel => 'No';

  @override
  String get highlyEffectiveLabel => 'Muy efectivo';

  @override
  String malformedRowsSkipped(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count filas malformadas omitidas',
      one: '1 fila malformada omitida',
    );
    return '$_temp0';
  }

  @override
  String duplicateRowsSkipped(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count duplicados omitidos',
      one: '1 duplicado omitido',
    );
    return '$_temp0';
  }

  @override
  String get detailsLabel => 'Detalles';

  @override
  String get drawModeLabel => 'Dibujar';

  @override
  String get textModeLabel => 'Texto';

  @override
  String get exitFullScreenTooltip => 'Salir de pantalla completa';

  @override
  String get fullScreenTooltip => 'Pantalla completa';

  @override
  String get slideAnswerCorrect => 'Respuesta correcta desde las diapositivas';

  @override
  String get slideAnswerIncorrect =>
      'Respuesta incorrecta desde las diapositivas';

  @override
  String get slideAnswerUngraded =>
      'No se pudo calificar la respuesta de la diapositiva';

  @override
  String get slideGridTooltip => 'Cuadrícula de diapositivas';

  @override
  String slideThumbnailLabel(int number) {
    return 'Diapositiva $number';
  }

  @override
  String get subjectAlreadyInPlan => 'La materia ya está en el plan';

  @override
  String get subjectAddedToPlan => 'Materia añadida al plan';

  @override
  String get noProgressYet => 'Sin progreso aún';

  @override
  String subjectNotPracticedYet(String subjectTitle) {
    return 'Aún no ha practicado $subjectTitle. Empiece subiendo materiales o programando una lección.';
  }

  @override
  String moveLessonConfirm(String topicTitle, String oldTime, String newTime) {
    return '¿Mover la lección de $topicTitle de $oldTime a $newTime?\n\nEsto actualizará su horario.';
  }

  @override
  String estimatedFinish(String date) {
    return 'Estimación de finalización: $date';
  }

  @override
  String subjectsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count materias',
      one: '1 materia',
    );
    return '$_temp0';
  }

  @override
  String get pipelineErrorTimeout =>
      'El servicio de IA superó el tiempo de espera. Compruebe su conexión a internet o pruebe con otro modelo.';

  @override
  String get pipelineErrorRateLimited =>
      'Ha superado el límite de solicitudes. Espere un momento e inténtelo de nuevo.';

  @override
  String get pipelineErrorInvalidApiKey =>
      'Su clave de API no es válida o expiró. Actualícela en Ajustes.';

  @override
  String get pipelineErrorModelNotFound =>
      'No se encontró el modelo seleccionado. Pruebe con otro modelo.';

  @override
  String get pipelineErrorMalformedResponse =>
      'La respuesta de la IA tenía un formato incorrecto. Intente reprocesarla.';

  @override
  String get pipelineErrorUnreadableFile =>
      'No se pudo leer este archivo. Asegúrese de que sea un PDF o documento válido.';

  @override
  String get pipelineErrorEncryptedFile =>
      'Este documento está protegido con contraseña o cifrado, por lo que no se puede leer su contenido. Quite la contraseña o suba una copia sin protección.';

  @override
  String get pipelineErrorNoTextFound =>
      'No se encontró texto legible en este archivo. Puede ser un documento escaneado o solo de imágenes.';

  @override
  String get pipelineErrorDuplicate =>
      'Este contenido ya se había subido. No se volvió a subir.';

  @override
  String pipelineErrorDuplicateTitle(String title) {
    return 'Este contenido ya se había subido como \"$title\". No se volvió a subir.';
  }

  @override
  String get pipelineErrorUnexpected =>
      'Algo salió mal al procesar esta carga. Intente de nuevo.';

  @override
  String get pipelineErrorCancelled => 'El procesamiento fue cancelado.';

  @override
  String get pipelineErrorSyllabusTopicExtractionFailed =>
      'La extracción de temas del programa falló; no se creó ningún tema.';

  @override
  String get pipelineErrorSyllabusTopicExtractionSkipped =>
      'No se extrajeron temas del programa porque no hay una asignatura seleccionada; es posible que las preguntas no estén vinculadas.';

  @override
  String get pipelineErrorTopicSuggestionFailed =>
      'No existen temas para esta asignatura y no se pudo proponer ninguno a partir del contenido; es posible que las preguntas no estén vinculadas.';

  @override
  String get pipelineErrorNoQuestionsGenerated =>
      'No se generaron preguntas utilizables a partir de este material. Vuelva a intentarlo o elija otro modelo de generación.';

  @override
  String pipelineErrorQuestionGenerationWithoutTopic(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count preguntas generadas se guardaron sin tema',
      one: '1 pregunta generada se guardó sin tema',
    );
    return '$_temp0; no actualizarán el dominio por tema.';
  }

  @override
  String get cancelling => 'Cancelando...';

  @override
  String get pipelineStageExtracting => 'Extrayendo texto del contenido...';

  @override
  String get pipelineStageClassifyingTopic =>
      'Clasificando el tema del contenido...';

  @override
  String get pipelineStageExtractingSyllabusTopics =>
      'Extrayendo temas del programa...';

  @override
  String get pipelineStageSummarizing => 'Generando resumen...';

  @override
  String get pipelineStageGeneratingQuestions =>
      'Generando preguntas del contenido...';

  @override
  String get pipelineStageValidatingQuestions =>
      'Validando las preguntas generadas...';

  @override
  String get pipelineStageGeneratingLesson =>
      'Generando lección del contenido...';

  @override
  String get pipelineStageGeneratingSlideDeck =>
      'Generando presentación del contenido...';

  @override
  String get pipelineStageGeneratingFlashcards =>
      'Generando tarjetas de repaso del contenido...';

  @override
  String get pipelineStageComplete => 'Proceso completado';

  @override
  String get preparationBudget => 'Presupuesto de preparación';

  @override
  String get preparationBudgetDesc =>
      'Controle dónde se gastan los tokens de preparación fuera de clase';

  @override
  String get prepareWhileAway => 'Preparar mientras estoy ausente';

  @override
  String get prepareWhileAwayDesc =>
      'Generar lecciones, variantes de preguntas y una base de conocimiento mientras está ausente';

  @override
  String get prepCategoryPdfIngestion => 'PDF → base de conocimiento';

  @override
  String get prepCategoryQuestionVariants => 'Expansión del banco de preguntas';

  @override
  String get prepCategoryLessonPrep => 'Preparación de lecciones';

  @override
  String get prepCategoryEmbeddings => 'Incrustaciones';

  @override
  String get prepCategoryBackground => 'Tareas en segundo plano';

  @override
  String prepCapPercent(int percent) {
    return '$percent%';
  }

  @override
  String prepRemainingTokens(String tokens) {
    return '$tokens restantes';
  }

  @override
  String get prepCategoryCost => 'Costo de la categoría';

  @override
  String get prepBudgetDisabled =>
      'El presupuesto de preparación está desactivado; las tareas de preparación están pausadas';

  @override
  String prepBudgetBarDetail(String cost, String remaining) {
    return '$cost · quedan $remaining tokens';
  }

  @override
  String prepBudgetLoadError(String error) {
    return 'No se pudo cargar su presupuesto de preparación: $error';
  }

  @override
  String get prepBudgetOverBudget => 'Presupuesto excedido';

  @override
  String prepBudgetTotalShare(int percent) {
    return 'Total asignado: $percent% del presupuesto de preparación';
  }

  @override
  String get prepQueuedSectionTitle => 'Preparación en cola';

  @override
  String get prepDeferredQuietHours =>
      'Esperando a que terminen las horas de silencio';

  @override
  String get prepDeferredSystemLoad =>
      'Esperando a que el dispositivo se enfríe';

  @override
  String get prepDeferredSubjectDisabled =>
      'En pausa: la preparación está desactivada para esta asignatura';

  @override
  String get prepDeferredBudget =>
      'En pausa: el presupuesto de preparación de esta categoría está agotado';

  @override
  String get prepDeferredToolRequested =>
      'En pausa: la herramienta de preparación pidió esperar';

  @override
  String get prepTryNow => 'Probar ahora';

  @override
  String get prepTryNowFailed =>
      'No se pudo iniciar esta tarea; se reintentará automáticamente';

  @override
  String get tokenAllocation => 'Distribución de tokens';

  @override
  String prepTokensAlloc(String tokens, int percent) {
    return 'Preparación $tokens ($percent%)';
  }

  @override
  String liveTokensAlloc(String tokens, int percent) {
    return 'En vivo $tokens ($percent%)';
  }

  @override
  String get prepDominant => 'Preparación predomina';

  @override
  String get liveDominant => 'En vivo predomina';

  @override
  String get quietHoursDesc =>
      'Las tareas de preparación se pausan durante estas horas para evitar interrumpir el sueño';

  @override
  String get perSubjectPrep => 'Preparación por asignatura';

  @override
  String get perSubjectPrepDesc =>
      'Elija qué asignaturas preparar durante los períodos libres';

  @override
  String get noSubjectsAdded => 'Aún no se han añadido asignaturas';

  @override
  String get clearQuietHours => 'Borrar horas de silencio';

  @override
  String get setQuietHours => 'Establecer horas de silencio';

  @override
  String bulkUploadEnqueued(int count, int total) {
    return '$count archivo(s) encolados para procesamiento en segundo plano. $total total en cola.';
  }

  @override
  String get viewQueue => 'Ver cola';

  @override
  String get backgroundQueue => 'Cola de segundo plano';

  @override
  String get bulkQueuePersistenceWarning =>
      'Los trabajos en segundo plano no se pueden guardar ahora. Los trabajos en cola no sobrevivirán a un reinicio.';

  @override
  String get clearFinishedJobs => 'Limpiar terminados';

  @override
  String get removeFile => 'Eliminar';

  @override
  String get flashcards => 'Tarjetas de repaso';

  @override
  String get flashcardsDescription =>
      'Repase las tarjetas generadas a partir de sus materiales';

  @override
  String flashcardDueCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tarjetas pendientes',
      one: '1 tarjeta pendiente',
    );
    return '$_temp0';
  }

  @override
  String get flashcardShowAnswer => 'Mostrar respuesta';

  @override
  String get flashcardAgain => 'Otra vez';

  @override
  String get flashcardHard => 'Difícil';

  @override
  String get flashcardGood => 'Bien';

  @override
  String get flashcardEasy => 'Fácil';

  @override
  String studyTimeSaved(String time) {
    return 'Se guardaron $time';
  }

  @override
  String get checkAgain => 'Buscar de nuevo';

  @override
  String get flashcardNoDue =>
      'No hay tarjetas pendientes en este momento. Suba material con la generación de tarjetas activada para crear su mazo.';

  @override
  String flashcardReviewComplete(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Todo al día: repasó $count tarjetas.',
      one: 'Todo al día: repasó 1 tarjeta.',
    );
    return '$_temp0';
  }

  @override
  String flashcardProgress(int current, int total) {
    return '$current de $total';
  }

  @override
  String get flashcardSaveFailed =>
      'No se pudo guardar este repaso. Inténtelo de nuevo.';

  @override
  String get flashcardLoadFailed => 'No se pudieron cargar las tarjetas.';

  @override
  String get generateFlashcardsFromContent =>
      'Generar tarjetas a partir del contenido';

  @override
  String get generateFlashcardsFromContentHint =>
      'Cree tarjetas de repaso espaciado';

  @override
  String get generateSlideDecksFromContent =>
      'Generar presentación de diapositivas desde este contenido';

  @override
  String get generateSlideDecksFromContentHint =>
      'Crea una presentación de diapositivas capítulo por capítulo desde este material';

  @override
  String get aiProvider => 'Proveedor de IA';

  @override
  String get apiConfigDescription =>
      'Elija el servicio que impulsa sus funciones de IA y luego introduzca sus credenciales. Se recomienda OpenRouter si no está seguro.';

  @override
  String apiKeyForProvider(String provider) {
    return 'Clave de API de $provider';
  }

  @override
  String localProviderNoKeyNeeded(String provider) {
    return '$provider se ejecuta localmente: no se necesita clave de API.';
  }

  @override
  String get providerLabelCustom => 'Personalizado';

  @override
  String get localProviderNoKeyHint => 'No se requiere para Ollama local';

  @override
  String get apiKeyHintCustom => 'su-clave-api';

  @override
  String get openAiKeyDescription =>
      'Se envía a OpenAI. Obtenga su clave en https://platform.openai.com/api-keys';

  @override
  String get customEndpointKeyDescription =>
      'Se envía como token Bearer a su endpoint personalizado.';

  @override
  String get refreshModels => 'Actualizar modelos disponibles';

  @override
  String get customModelEllipsis => 'Modelo personalizado…';

  @override
  String get enterModelId => 'Introduzca el ID del modelo';

  @override
  String get secureEndpointRequired =>
      'Introduzca un destino HTTPS. Solo se permite HTTP para Ollama en localhost o una IP privada.';

  @override
  String get acceptableAnswersLabel =>
      'Respuestas aceptables (separadas por comas, opcional)';

  @override
  String get correctAnswerRequired => 'Ingrese la respuesta correcta';

  @override
  String questionsSavedFailedCount(int saved, int failed) {
    String _temp0 = intl.Intl.pluralLogic(
      saved,
      locale: localeName,
      other: '$saved preguntas guardadas',
      one: '1 pregunta guardada',
    );
    String _temp1 = intl.Intl.pluralLogic(
      failed,
      locale: localeName,
      other: '$failed no se pudieron guardar',
      one: '1 no se pudo guardar',
    );
    return '$_temp0 — $_temp1';
  }

  @override
  String get dataFailureStorage =>
      'El almacenamiento local no está disponible. Reinicie la aplicación.';

  @override
  String get dataFailureInvalidData =>
      'Los datos guardados no son válidos o no se pudieron leer.';

  @override
  String get dataFailureFileUnreadable => 'No se pudo leer el archivo.';

  @override
  String get dataFailureInvalidFile =>
      'El formato del archivo no es compatible.';

  @override
  String get dataFailureNoText => 'No se pudo extraer texto.';

  @override
  String get dataFailureServiceUnavailable =>
      'Un servicio necesario no está disponible. Inténtelo de nuevo.';

  @override
  String get dataFailureServiceFailed =>
      'La operación falló. Inténtelo de nuevo.';

  @override
  String dataFailureNudgeCap(int cap) {
    return 'Se alcanzó el límite diario de $cap recordatorios.';
  }

  @override
  String get dataFailureBackupInvalid =>
      'El archivo de copia de seguridad no es válido.';

  @override
  String get dataFailureBackupFailed =>
      'No se pudo restaurar la copia de seguridad.';

  @override
  String get dataFailureUnknown => 'Algo salió mal.';

  @override
  String get questionTextRequired => 'El texto de la pregunta es obligatorio';

  @override
  String get optionCannotBeEmpty => 'La opción no puede estar vacía';

  @override
  String get transcriptionUnavailable =>
      'La transcripción no está disponible. Configure un modelo de reconocimiento de voz o de IA en Ajustes.';

  @override
  String get transcriptionFileUnreadable =>
      'No se pudo leer el archivo de audio.';

  @override
  String get transcriptionServiceFailed =>
      'El servicio de transcripción falló. Inténtelo de nuevo más tarde.';

  @override
  String get transcriptionVideoUnavailable =>
      'No hay transcripción disponible para este video.';

  @override
  String get transcriptionNoSpeech => 'No se detectó voz en la grabación.';

  @override
  String get transcriptionUnsupportedFormat =>
      'Formato de audio no compatible. Convierta la grabación a MP3 o WAV, o divídala en segmentos más cortos.';

  @override
  String transcriptionFileTooLarge(String limit) {
    return 'El archivo de audio es demasiado grande para transcribirlo de forma segura (límite $limit MB). Divida la grabación en segmentos más cortos o configure una clave de ASR en Ajustes.';
  }

  @override
  String transcriptionDownloadTooLarge(String limit) {
    return 'La URL de audio supera el límite de descarga de $limit MB. Descargue un segmento más corto o importe el archivo localmente.';
  }

  @override
  String get transcriptionDownloadTimeout =>
      'Se agotó el tiempo de descarga del audio. Inténtelo de nuevo, o descargue el archivo localmente e impórtelo.';

  @override
  String get mentorCheckinFrequency => 'Frecuencia de contacto del mentor';

  @override
  String mentorCheckinFrequencyDaysValue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Cada $count días',
      one: 'Cada día',
      zero: 'Desactivado',
    );
    return '$_temp0';
  }

  @override
  String get resetLocalData => 'Restablecer datos locales';

  @override
  String get resetLocalDataTitle => '¿Restablecer los datos locales?';

  @override
  String get resetLocalDataBody =>
      'Esto elimina permanentemente la clave de almacenamiento local y todos los datos de estudio locales de este dispositivo. No se puede deshacer. Si tiene una copia de seguridad, téngala lista para restaurarla después.';

  @override
  String resetLocalDataTypeToConfirm(String word) {
    return 'Escriba $word para confirmar.';
  }

  @override
  String get resetLocalDataConfirmWord => 'BORRAR';

  @override
  String get resetLocalDataFailed =>
      'No se pudieron restablecer los datos locales. Inténtelo de nuevo o reinicie la aplicación.';

  @override
  String get localDataResetRestoreHint =>
      'Los datos locales se restablecieron. Puede restaurar una copia de seguridad si tiene una.';

  @override
  String get restoreBackup => 'Restaurar copia';

  @override
  String get noLocalBackupsFound =>
      'No se encontraron copias de seguridad automáticas en este dispositivo.';

  @override
  String get latestBackupLabel => 'Más reciente';

  @override
  String get browseFiles => 'Explorar archivos';

  @override
  String get reorderTopic => 'Reordenar tema';

  @override
  String get moveTopicUp => 'Mover hacia arriba';

  @override
  String get moveTopicDown => 'Mover hacia abajo';

  @override
  String get restoreRecoveryIncomplete =>
      'No se pudo completar una restauración interrumpida. Es posible que falten algunos datos: restaure su última copia de seguridad desde Ajustes si es necesario.';

  @override
  String insertMathSymbol(String name) {
    return 'Insertar $name';
  }

  @override
  String get mathSymbolPower => 'potencia';

  @override
  String get mathSymbolSubscript => 'subíndice';

  @override
  String get mathSymbolSquareRoot => 'raíz cuadrada';

  @override
  String get mathSymbolPi => 'pi';

  @override
  String get mathSymbolTheta => 'theta';

  @override
  String get mathSymbolAlpha => 'alfa';

  @override
  String get mathSymbolBeta => 'beta';

  @override
  String get mathSymbolInfinity => 'infinito';

  @override
  String get mathSymbolSum => 'sumatoria';

  @override
  String get mathSymbolIntegral => 'integral';

  @override
  String get mathSymbolFraction => 'fracción';

  @override
  String get mathSymbolPlusMinus => 'más menos';

  @override
  String get mathSymbolTimes => 'multiplicación';

  @override
  String get mathSymbolRightArrow => 'flecha a la derecha';

  @override
  String get mathSymbolGreaterOrEqual => 'mayor o igual que';

  @override
  String get mathSymbolLessOrEqual => 'menor o igual que';

  @override
  String get mathSymbolNotEqual => 'distinto de';

  @override
  String get notificationActionOpen => 'Abrir';

  @override
  String get failedToLoadQuestions => 'No se pudieron cargar las preguntas.';

  @override
  String get unknownLlmProvider => 'El proveedor de IA guardado no se reconoce';

  @override
  String get agentErrorProcessingRequest =>
      'Se produjo un error al procesar su solicitud.';

  @override
  String agentToolNotAvailable(String toolName) {
    return 'Intenté usar la herramienta \"$toolName\", pero no está disponible.';
  }

  @override
  String agentIterationLimit(int maxIterations, int toolCallCount) {
    String _temp0 = intl.Intl.pluralLogic(
      toolCallCount,
      locale: localeName,
      other: '$toolCallCount llamadas a herramientas',
      one: '1 llamada a herramienta',
    );
    return 'Me detuve después de $maxIterations pasos de herramientas sin terminar ($_temp0 realizadas). Inténtelo de nuevo con una solicitud más sencilla.';
  }

  @override
  String get agentErrorDuringProcessing =>
      'Se produjo un error durante el procesamiento.';

  @override
  String get agentEmptyReply => 'No recibí una respuesta. Inténtelo de nuevo.';

  @override
  String get agentPrepDeferred =>
      'Prepararé esto mientras usted está ausente y lo tendré listo antes de su próxima lección.';

  @override
  String get agentMalformedReply =>
      'No pude completar su solicitud porque mi respuesta no era válida. Inténtelo de nuevo.';

  @override
  String get conversationHistoryTrimmed =>
      'Historial de conversación recortado. Los mensajes anteriores ya no son visibles para la IA.';

  @override
  String get voiceStartFailed =>
      'No se pudo iniciar la escucha. Inténtelo de nuevo.';

  @override
  String get llmApiKeyEmpty => 'La clave de API está vacía';

  @override
  String get llmNoModelSelected =>
      'Ningún modelo seleccionado. Vaya a Ajustes y elija un modelo de IA.';

  @override
  String get llmApiKeyInvalid =>
      'La clave de API no es válida o venció. Actualízala en Ajustes.';

  @override
  String get llmAccessForbidden =>
      'Acceso denegado. Revise los permisos de su clave de API.';

  @override
  String get llmModelNotFound =>
      'Modelo no encontrado. Revise el nombre del modelo en Ajustes.';

  @override
  String get llmTooManyRequests =>
      'Demasiadas solicitudes. Espere e inténtelo de nuevo.';

  @override
  String llmServerError(String provider, String code) {
    return '$provider: error del servidor (HTTP $code). Inténtelo más tarde o cambie de proveedor.';
  }

  @override
  String llmApiError(String provider, String code) {
    return 'Error de API de $provider (HTTP $code)';
  }

  @override
  String get llmRateLimitExceeded =>
      'Demasiadas solicitudes. Se superó el límite por usuario; espere un momento e inténtelo de nuevo.';

  @override
  String get llmBaseUrlRequired =>
      'Se requiere la URL base para el proveedor personalizado';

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
    return '$correct / $total correctas';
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
      other: '$count Correctas',
      one: '1 Correcta',
    );
    return '$_temp0';
  }

  @override
  String get backupNotFound =>
      'No se encontró el archivo de copia de seguridad';

  @override
  String get invalidBackupFormat =>
      'El archivo de copia de seguridad tiene un formato no válido';

  @override
  String get backupPasswordRequired =>
      'Esta copia está protegida. Ingrese su contraseña.';

  @override
  String get backupDecryptionFailed =>
      'No se pudo descifrar la copia. Revise la contraseña.';

  @override
  String get backupFromNewerSchema =>
      'Esta copia se creó con una versión más reciente de la app. Actualice StudyKing e inténtelo de nuevo.';

  @override
  String get taskModels => 'Modelos por tarea';

  @override
  String get taskModelsHint =>
      'Cada tarea usa un modelo adecuado de forma predeterminada. Elija uno aquí solo si quiere otro más barato o más potente para ese tipo de trabajo.';

  @override
  String get taskModelsDefault => 'Todas con el valor predeterminado';

  @override
  String taskModelsChanged(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tareas con modelo propio',
      one: '1 tarea con modelo propio',
    );
    return '$_temp0';
  }

  @override
  String taskModelDefault(String model) {
    return 'Predeterminado: $model';
  }

  @override
  String taskModelReplaced(String chosen, String used) {
    return '$chosen no puede hacer esto. Se usa $used en su lugar.';
  }

  @override
  String taskModelReset(String task) {
    return 'Usar el valor predeterminado para: $task';
  }

  @override
  String get taskModelTutor => 'Lecciones con el tutor';

  @override
  String get taskModelMentor => 'Mentor y plan de estudio';

  @override
  String get taskModelClassification => 'Comprender solicitudes';

  @override
  String get taskModelGeneration => 'Crear preguntas y lecciones';

  @override
  String get taskModelSummarization => 'Resúmenes';

  @override
  String get taskModelEvaluation => 'Corregir respuestas';

  @override
  String get taskModelTranscription => 'Leer imágenes y escaneos';

  @override
  String get taskModelBackground => 'Preparar en segundo plano';

  @override
  String studyWeekDays(String days) {
    return 'Días de estudio de esta semana: $days';
  }

  @override
  String get studyWeekEmpty => 'Esta semana aún no hay días de estudio';
}
