// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get lessonByCall => '通话授课';

  @override
  String get callConsent =>
      '要开始计费的网络通话吗？服务商会收到音频、课程目标、主题以及最近最多六条文字消息。通话记录会加入你的课程历史。请保持 StudyKing 处于打开状态，离开应用会结束通话。';

  @override
  String get liveMute => '静音';

  @override
  String get liveUnmute => '取消静音';

  @override
  String get liveMuted => '已静音 · 通话时间仍在计费。';

  @override
  String get liveVoice => '实时语音';

  @override
  String get liveUnavailable =>
      '请使用原生应用，并在“设置”中配置拥有 GPT-Live 权限的 OpenAI 直连 API 密钥。你可以继续用文字聊天。';

  @override
  String get liveConsent =>
      '要开始计费的通话吗？服务商会收到麦克风音频、主题以及最近最多六条文字消息。你可以随时打断。这次通话不会更新你的聊天、成绩或计划。';

  @override
  String get liveConnecting => '正在连接麦克风…';

  @override
  String get liveActive => '麦克风已开启 · 准备好就可以说话。';

  @override
  String get liveFailed => '实时语音已停止。请检查麦克风权限、网络连接和 API 限额。';

  @override
  String get liveDenied => '请检查你的 API 密钥和模型权限。';

  @override
  String get liveEnd => '结束通话';

  @override
  String get liveEnded => '通话已结束';

  @override
  String get liveBusy => '请先停止录音，再开始实时语音。';

  @override
  String get lessonsLoadFailed => '无法加载课程。';

  @override
  String get topicsLoadFailed => '无法加载主题。';

  @override
  String get lessonStatusesLoadFailed => '无法加载课程进度。';

  @override
  String get roadmapsEmptyHelp => '创建学习路线图，整理目标并跟踪里程碑。';

  @override
  String get mentorShortHint => '问我吧';

  @override
  String get severalSubjectsPlan => '多个科目';

  @override
  String get oneSubjectPlan => '单个科目';

  @override
  String get roadmapsTab => '路线图';

  @override
  String get focusTab => '专注';

  @override
  String get subjectsTab => '科目';

  @override
  String get homeTab => '首页';

  @override
  String topicMasteryCount(int count, String level) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$countString 个主题',
    );
    return '$_temp0 · $level';
  }

  @override
  String get validHours => '请输入 1 到 24 小时';

  @override
  String get positiveDays => '请至少输入一天';

  @override
  String maxDays(int max) {
    return '最多输入 $max 天';
  }

  @override
  String get hoursHelper => '每天学习小时数（1‑24）';

  @override
  String get daysHelper => '学习天数';

  @override
  String feedbackStars(int count) {
    return '$count 星，满分 5 星';
  }

  @override
  String get speakerDisable => '关闭语音输出';

  @override
  String get speakerEnable => '开启语音输出';

  @override
  String get lessonUnavailable => '暂无内容';

  @override
  String get planTab => '计划';

  @override
  String get additionalModes => '更多练习方式';

  @override
  String heatmapDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 天',
    );
    return '$_temp0的活动。左右调整可逐日查看。';
  }

  @override
  String get heatMore => '多';

  @override
  String get heatLess => '少';

  @override
  String get senderMentor => '导师';

  @override
  String get tutorComposerHintShort => '消息';

  @override
  String get mentorCapabilityScheduleShort => '排课';

  @override
  String get mentorCapabilityTopicsShort => '学习主题';

  @override
  String get appTitle => 'StudyKing';

  @override
  String get subjects => '科目';

  @override
  String get practice => '练习';

  @override
  String get settings => '设置';

  @override
  String get settingsLoadFailedUsingDefaults => '无法加载您的设置。正在使用默认设置。';

  @override
  String get studyPlannerShort => '学习计划';

  @override
  String get studyPlanner => '学习计划';

  @override
  String get createStudyPlan => '创建学习计划';

  @override
  String get courseSubject => '课程/科目';

  @override
  String get courseHint => '例如：有机化学';

  @override
  String get days => '天数';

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
      other: '$daysString 天',
    );
    String _temp1 = intl.Intl.pluralLogic(
      topics,
      locale: localeName,
      other: '$topicsString 个主题',
    );
    return '$_temp0，$_temp1';
  }

  @override
  String get dailyPace => '每日节奏';

  @override
  String get hoursPerDay => '小时/天';

  @override
  String get generatePlan => '生成计划';

  @override
  String get generating => '正在生成…';

  @override
  String get generatingReport => '正在生成报告…';

  @override
  String get yourStudySchedule => '你的学习日程';

  @override
  String topicLabel(int number) {
    return '主题 $number';
  }

  @override
  String sessionDurationMinutes(int minutes) {
    return '$minutes 分钟的学习';
  }

  @override
  String get fillAllFieldsCorrectly => '请正确填写所有字段';

  @override
  String generatedPlanOverDays(String course, int days, int totalHours) {
    return '已为 $course 生成 $days 天的计划（共 $totalHours 小时）';
  }

  @override
  String planHoursExceedsDailyCap(int totalHours, int cap) {
    return '每日总时长（$totalHours 小时）超过了建议的 $cap 小时。可以考虑减轻负担；计划仍会按完整安排生成。';
  }

  @override
  String get planFeasibilityTitle => '检查您的计划';

  @override
  String planFeasibilityTooAmbitious(int percent, int days, int hours) {
    return '这个目标似乎过高：您的计划只覆盖预计学习量的约 $percent%。建议安排约 $days 天，每天 $hours 小时。';
  }

  @override
  String planFeasibilityTooLight(int percent, int days, int hours) {
    return '这个目标会留下大量空余时间：您的计划覆盖预计学习量的约 $percent%。建议安排约 $days 天，每天 $hours 小时。';
  }

  @override
  String get letMeAdjust => '我来调整';

  @override
  String get generateAnyway => '仍然生成';

  @override
  String get advisorWorkloadEstimate => '学习量估算';

  @override
  String get advisorPathwaySuggestion => '建议的学习路径';

  @override
  String get studentAvailabilityTitle => '可用学习时间';

  @override
  String get availabilityStudyDays => '学习日';

  @override
  String get availabilityPreferredHours => '偏好时段';

  @override
  String get availabilityStartHour => '开始';

  @override
  String get availabilityEndHour => '结束';

  @override
  String get decreaseDailySessionLimit => '减少每日学习次数上限';

  @override
  String get increaseDailySessionLimit => '增加每日学习次数上限';

  @override
  String get availabilityMaxSessionsPerDay => '每天最多次数';

  @override
  String get availabilitySessionDuration => '默认时长（分钟）';

  @override
  String get availabilityBlackoutDates => '不可用日期';

  @override
  String get availabilityAddBlackoutDate => '添加日期';

  @override
  String get availabilitySave => '保存可用时间';

  @override
  String get availabilitySaved => '可用时间已保存';

  @override
  String get availabilitySaveFailed => '无法保存可用时间';

  @override
  String get availabilityLoadFailed => '无法加载可用时间';

  @override
  String get availabilityEdit => '编辑';

  @override
  String get availabilityNone => '无';

  @override
  String get availabilityInvalidHours => '结束时间必须晚于开始时间';

  @override
  String availabilitySummary(String days, int start, int end, int max) {
    return '$days · $start:00–$end:00 · 每天最多 $max 次';
  }

  @override
  String availabilityOutsideHours(int start, int end) {
    return '不在您的可用时段内（$start:00–$end:00）';
  }

  @override
  String get availabilityUnavailableDay => '这一天不是您的学习日';

  @override
  String availabilityMaxSessionsReached(int max) {
    return '您当天已有 $max 次学习安排';
  }

  @override
  String mentorScheduleOutsideAvailability(String next) {
    return '该时间不在您的可用时间内。下一个可用时段：$next。';
  }

  @override
  String overDaysPlural(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '共 $count 天',
      zero: '共 0 天',
    );
    return '$_temp0';
  }

  @override
  String totalHoursPlural(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '共 $count 小时',
    );
    return '$_temp0';
  }

  @override
  String get today => '今天';

  @override
  String get yesterday => '昨天';

  @override
  String get unknown => '未知';

  @override
  String durationDays(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count天',
    );
    return '$_temp0';
  }

  @override
  String durationHours(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count小时',
    );
    return '$_temp0';
  }

  @override
  String durationMinutes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count分',
    );
    return '$_temp0';
  }

  @override
  String durationSeconds(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count秒',
    );
    return '$_temp0';
  }

  @override
  String get practiceMode => '练习模式';

  @override
  String get practiceOptions => '练习选项';

  @override
  String get noSubjects => '没有科目';

  @override
  String get noPracticeSessionsYet => '还没有练习记录';

  @override
  String get addSubjectsAndQuestionsToStartPracticing => '添加科目和题目即可开始练习';

  @override
  String get addSubjectsFromSubjectsTab => '在“科目”标签页中添加科目';

  @override
  String get addSubject => '添加科目';

  @override
  String get practiceModes => '练习模式';

  @override
  String get quickPractice => '快速练习';

  @override
  String randomQuestions(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 道随机题',
    );
    return '$_temp0';
  }

  @override
  String quickPracticeUpToQuestions(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '最多 $count 道题，已为你排好优先级',
    );
    return '$_temp0';
  }

  @override
  String get spacedRepetition => '间隔重复';

  @override
  String get topicFocus => '主题专练';

  @override
  String get practiceSpecificTopics => '练习指定主题';

  @override
  String get dashboardLoadFailed => '无法加载仪表盘。';

  @override
  String get planSwitchFailed => '无法切换学习计划。';

  @override
  String get plannerLoadFailed => '无法加载计划。';

  @override
  String get practiceLoadFailed => '无法加载练习。';

  @override
  String get tutorLoadFailed => '无法启动家教。';

  @override
  String get mentorLoadFailed => '无法启动导师。';

  @override
  String get checkApiSettingsHint => '请检查“设置”中的 API 配置，然后重试。';

  @override
  String get weakAreasLoadFailed => '无法加载薄弱环节。';

  @override
  String get chartData => '查看数据';

  @override
  String get weakAreas => '薄弱环节';

  @override
  String get focusOnMistakes => '专攻错题';

  @override
  String get yourSubjects => '你的科目';

  @override
  String get readyForPractice => '可以练习了';

  @override
  String get practiceAvailable => '可以练习';

  @override
  String get selectSubject => '选择科目';

  @override
  String get practiceModeTitle => '练习模式';

  @override
  String get autoSelect => '自动选择';

  @override
  String get aiPicksOptimalQuestions => '由 AI 挑选最合适的题目';

  @override
  String get chooseSubject => '选择科目';

  @override
  String get noCode => '没有代码';

  @override
  String get topicSelectionComingSoon => '主题选择功能即将推出！';

  @override
  String get createQuestionsFirst => '还没有题目，请先创建一些。';

  @override
  String get topicsStudied => '已学主题';

  @override
  String get noAnswersForWeakAreas => '先回答几道题，才能找出你的薄弱环节。';

  @override
  String get noWeakAreasFound => '没有发现薄弱环节，继续保持！';

  @override
  String get noMasteryDataForSyllabus => '这份大纲还没有掌握度数据。';

  @override
  String get atRiskQuestions => '高风险题目';

  @override
  String get atRiskQuestionsDescription => '练习掌握度最低的题目';

  @override
  String get noWeakAreasQuestions => '你的薄弱环节暂时没有题目。';

  @override
  String get selectSyllabusToPracticeWeakAreas => '选择一份大纲，一起练习所有薄弱环节。';

  @override
  String get noQuestionsAvailable => '没有可用的题目';

  @override
  String get noQuestionsForSelectedSubject => '所选科目或主题还没有题目，开始创建吧！';

  @override
  String get time => '时间';

  @override
  String get score => '得分';

  @override
  String get correct => '正确';

  @override
  String get yourAnswer => '你的答案';

  @override
  String get binaryAnswerPlaceholder => '绘图或图片答案';

  @override
  String yourAnswerCharacters(int count) {
    return '你的答案（$count 个字符）';
  }

  @override
  String get submitAnswer => '提交答案';

  @override
  String get gradingAnswer => '正在批改你的答案…';

  @override
  String get correctFeedback => '答对了！';

  @override
  String get incorrectFeedback => '答错了';

  @override
  String get previous => '上一题';

  @override
  String get next => '下一步';

  @override
  String get sessionResults => '练习结果';

  @override
  String get practiceComplete => '练习完成！';

  @override
  String get totalQuestions => '题目总数';

  @override
  String get correctAnswers => '答对题数';

  @override
  String questionNumber(int number) {
    return '第 $number 题';
  }

  @override
  String get accuracy => '正确率';

  @override
  String topicAccuracySemantics(String percent) {
    return '正确率 $percent';
  }

  @override
  String get examConfiguration => '考试设置';

  @override
  String get startExam => '开始考试';

  @override
  String get examDuration => '考试时长';

  @override
  String get numberOfQuestions => '题目数量';

  @override
  String get incorrectLabel => '错误';

  @override
  String get skippedLabel => '已跳过';

  @override
  String get examAutoSubmitted => '时间到，考试已自动提交。';

  @override
  String get examTimeFiveMinutesRemaining => '还剩5分钟';

  @override
  String get examTimeOneMinuteRemaining => '还剩1分钟';

  @override
  String get examTimeUpSubmitting => '时间到，正在提交考试。';

  @override
  String get examTimeCritical => '时间紧迫';

  @override
  String get topicBreakdown => '主题明细';

  @override
  String get answerSourceBreakdown => '答案来源';

  @override
  String get masteryDelta => '掌握度变化';

  @override
  String startingPractice(String mode) {
    return '正在开始$mode…';
  }

  @override
  String get backToPractice => '返回练习';

  @override
  String get swipeToDelete => '滑动删除';

  @override
  String get valueMustBePositive => '数值必须大于零';

  @override
  String get correctExceedsQuestions => '答对题数不能超过题目总数';

  @override
  String get practiceAgain => '再练一次';

  @override
  String get nextUpLessonsUnavailable => '无法加载即将开始的课程。';

  @override
  String get nextUpWeakTopicsUnavailable => '无法加载薄弱主题。';

  @override
  String get allCaughtUp => '全部完成！';

  @override
  String get noReviewsScheduled => '没有安排复习。';

  @override
  String noDueQuestionsForTopic(String topic) {
    return '$topic 没有到期的题目。';
  }

  @override
  String get practiceWholeSubject => '练习整个科目';

  @override
  String dueQuestionsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 题到期',
    );
    return '$_temp0';
  }

  @override
  String get reviewDueQuestions => '复习到期题目';

  @override
  String get selectTopic => '选择主题';

  @override
  String get noTopicsAvailable => '没有可用的主题';

  @override
  String get questionsDueForReview => '道题待复习';

  @override
  String get spacedRepetitionMode => '间隔重复';

  @override
  String get colorBlue => '蓝色';

  @override
  String get colorGreen => '绿色';

  @override
  String get colorOrange => '橙色';

  @override
  String get colorPurple => '紫色';

  @override
  String get colorPink => '粉色';

  @override
  String get colorCyan => '青色';

  @override
  String get colorAmber => '琥珀色';

  @override
  String get colorDeepOrange => '深橙色';

  @override
  String get colorBlueGrey => '蓝灰色';

  @override
  String get colorBlack => '黑色';

  @override
  String get colorRed => '红色';

  @override
  String get colorBrown => '棕色';

  @override
  String get colorGrey => '灰色';

  @override
  String get colorDefaultInk => '默认墨水';

  @override
  String get strokeWidthThin => '细笔画';

  @override
  String get strokeWidthMedium => '中等笔画';

  @override
  String get strokeWidthThick => '粗笔画';

  @override
  String get profile => '个人资料';

  @override
  String get nameIsRequired => '请填写姓名';

  @override
  String get profileSavedSuccessfully => '个人资料已保存';

  @override
  String errorSavingProfile(String error) {
    return '保存个人资料出错：$error';
  }

  @override
  String get chooseAvatar => '选择头像';

  @override
  String get confirm => '确认';

  @override
  String get cancel => '取消';

  @override
  String selectAvatar(String avatarName) {
    return '选择头像 $avatarName';
  }

  @override
  String get fullName => '姓名';

  @override
  String get enterYourName => '输入你的姓名';

  @override
  String get learningGoal => '学习目标';

  @override
  String get learningGoalHint => '例如：期末考试、资格证书';

  @override
  String get accountInformation => '账户信息';

  @override
  String get language => '语言';

  @override
  String get english => '英语';

  @override
  String get spanish => '西班牙语';

  @override
  String get notifications => '通知';

  @override
  String get deleteAccountWarning => '删除账户会永久清除所有学习数据';

  @override
  String get delete => '删除';

  @override
  String get deleteAccount => '删除账户';

  @override
  String get deleteAccountConfirmation => '确定要删除账户吗？此操作无法撤销，你的所有学习数据都会被永久删除。';

  @override
  String deleteAccountPurgeIncomplete(String deleted, String remaining) {
    return '仅部分删除。已删除：$deleted。仍保留：$remaining。请重试以删除其余内容。';
  }

  @override
  String deleteAccountPurgeFailed(String remaining) {
    return '未删除任何内容。仍保留：$remaining。';
  }

  @override
  String get purgeStepNotifications => '通知';

  @override
  String get purgeStepStudyData => '学习数据';

  @override
  String get purgeStepApiKeys => 'API 密钥';

  @override
  String get purgeStepSettings => '设置';

  @override
  String get purgeStepProfile => '个人资料';

  @override
  String get purgeStepBackupFiles => '备份文件';

  @override
  String get purgeStepStudentIdentity => '学生身份';

  @override
  String get purgeStepStorageKey => '存储密钥';

  @override
  String get save => '保存';

  @override
  String get userManagement => '用户管理';

  @override
  String get currentUser => '当前用户';

  @override
  String get manageYourProfile => '管理你的个人资料';

  @override
  String get quickAccess => '快捷入口';

  @override
  String get quickGuide => '快速指南';

  @override
  String get aiPoweredStudyAssistant => 'AI 学习助手';

  @override
  String get appearance => '外观';

  @override
  String get theme => '主题';

  @override
  String get light => '浅色';

  @override
  String get dark => '深色';

  @override
  String get system => '跟随系统';

  @override
  String get fontSize => '字体大小';

  @override
  String get small => '小';

  @override
  String get fontSizeMedium => '中';

  @override
  String get large => '大';

  @override
  String get leaveAnyway => '仍要离开';

  @override
  String get extraLarge => '特大';

  @override
  String get aiConfiguration => 'AI 配置';

  @override
  String get apiKeys => 'API 密钥';

  @override
  String get configured => '已配置';

  @override
  String get notConfigured => '未配置';

  @override
  String get aiModel => 'AI 模型';

  @override
  String get selectModelFromApi => '从 API 中选择模型';

  @override
  String get requestTimeout => '请求超时';

  @override
  String requestTimeoutOutOfRange(int min, int max) {
    return '已保存的超时时间超出支持的 $min-$max 秒范围。请拖动滑块选择新值。';
  }

  @override
  String secondsValue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 秒',
    );
    return '$_temp0';
  }

  @override
  String get studyPreferences => '学习偏好';

  @override
  String get studyReminders => '学习提醒';

  @override
  String get enableNotificationAlerts => '开启通知提醒';

  @override
  String get sessionDuration => '学习时长';

  @override
  String minutesValue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 分钟',
    );
    return '$_temp0';
  }

  @override
  String get studyAnalytics => '学习分析';

  @override
  String get totalStudySessions => '学习总次数';

  @override
  String sessionsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 次学习',
    );
    return '$_temp0';
  }

  @override
  String get totalStudyTime => '学习总时长';

  @override
  String get aboutSection => '关于';

  @override
  String get aboutStudyKing => '关于 StudyKing';

  @override
  String get versionInfo => '版本 0.1.0';

  @override
  String get signOut => '退出登录';

  @override
  String get apiKeyRequired => '需要 API 密钥';

  @override
  String get pleaseConfigureApiKey => '请先配置你的 API 密钥。';

  @override
  String get llmSetupMissingApiKey => '尚未配置 API 密钥。请在“设置”中添加密钥，以使用 AI 功能。';

  @override
  String get llmSetupMissingCustomBaseUrl =>
      '尚未配置基础 URL。请在“设置”中设置 AI 服务商，以使用 AI 功能。';

  @override
  String get ok => '好';

  @override
  String get unableToLoadModels => '暂时无法加载模型。';

  @override
  String get searchModels => '搜索模型';

  @override
  String get noModelsMatch => '没有匹配的模型';

  @override
  String get modelRequestTimedOut => '模型请求超时，请重试。';

  @override
  String get unableToLoadModelsTryAgain => '无法加载模型，请重试。';

  @override
  String modelPricePerMillion(String price) {
    return '每百万 token $price';
  }

  @override
  String mentorInitFailed(String error) {
    return '导师初始化失败：$error。请前往“设置”配置 AI 服务商，或重试。';
  }

  @override
  String get contentPipelineNotAvailable => '内容处理流程不可用';

  @override
  String get mentorInitFailedHint => '连接出现问题：请在“设置”中配置 AI 服务商';

  @override
  String get mentorNudgesUnavailable => '提醒不可用';

  @override
  String tutorInitFailed(String error) {
    return '家教初始化失败：$error。请前往“设置”配置 AI 服务商，或重试。';
  }

  @override
  String get goBack => '返回';

  @override
  String get tapToRefreshSection => '点按刷新这一部分';

  @override
  String get retry => '重试';

  @override
  String get retryNotAllowed => '无法重试此任务——只有失败的任务才能重试';

  @override
  String get signOutConfirmation => '确定要退出登录吗？';

  @override
  String get sessionsLabel => '学习次数';

  @override
  String get noActivity => '没有活动，你这周没有来学习。';

  @override
  String get questionsLabel => '题目';

  @override
  String get mySubjects => '我的科目';

  @override
  String get addNewSubject => '添加新科目';

  @override
  String get subjectName => '科目名称';

  @override
  String get subjectNameHint => '例如：物理';

  @override
  String get subjectCodeOptional => '科目代码（可选）';

  @override
  String get subjectCodeHint => '例如：BIO-101';

  @override
  String get themeColor => '主题颜色';

  @override
  String get subjectColor => '科目颜色';

  @override
  String get examDateOptional => '考试日期（可选）';

  @override
  String get backupAndRestore => '备份与恢复';

  @override
  String get storageRecoveryNeeded => '存储升级期间无法读取部分学习记录';

  @override
  String storageRecoveryDescription(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '有 $count 条记录已安全保存在加密隔离区中。',
    );
    return '$_temp0';
  }

  @override
  String get storageRecoveryComplete => '所有保留的记录均已恢复。';

  @override
  String storageRecoveryPartial(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '已恢复 $count 条记录；其余仍留在隔离区。',
      zero: '这些记录暂时无法恢复，仍留在隔离区。',
    );
    return '$_temp0';
  }

  @override
  String get backupAndRestoreTooltip => '备份与恢复';

  @override
  String get exportBackup => '导出备份';

  @override
  String get exportAllDataDescription => '导出你的所有学习数据';

  @override
  String get importBackup => '导入备份';

  @override
  String get importFromFileDescription => '从备份文件恢复';

  @override
  String get backupExported => '备份已导出';

  @override
  String get backupExportFailed => '导出备份失败';

  @override
  String get importConfirmTitle => '导入备份';

  @override
  String importPreview(int boxes, int records) {
    String _temp0 = intl.Intl.pluralLogic(
      boxes,
      locale: localeName,
      other: '$boxes 个部分',
    );
    String _temp1 = intl.Intl.pluralLogic(
      records,
      locale: localeName,
      other: '$records 条记录',
    );
    return '此备份包含 $_temp0、$_temp1。现有数据可能会被覆盖。要继续吗？';
  }

  @override
  String get importSuccess => '数据已恢复';

  @override
  String importRestoredRecords(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '已恢复 $count 条记录',
    );
    return '$_temp0';
  }

  @override
  String importSkippedRecords(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '已跳过 $count 条记录',
    );
    return '$_temp0';
  }

  @override
  String get importNothingRestored => '没有恢复任何内容：所选记录都被跳过了。';

  @override
  String importSkippedBoxes(String boxes) {
    return '因跳过记录而未改动：$boxes';
  }

  @override
  String importRestoredWithMigrationError(String error) {
    return '数据已恢复，但旧的学习记录无法迁移：$error。可能需要重新启动应用。';
  }

  @override
  String get importSectionUnavailable => '此设备不支持或不可用';

  @override
  String importNoSupportedBoxes(String boxes) {
    return '此备份中没有可恢复的内容：以下部分在此设备上不受支持或不可用：$boxes';
  }

  @override
  String clearStudyDataFailed(String error) {
    return '无法清除学习数据：$error';
  }

  @override
  String get importFailed => '恢复数据失败';

  @override
  String get invalidBackupFile => '无效的备份文件';

  @override
  String get selectBackupFile => '选择备份文件';

  @override
  String get selectDate => '选择日期';

  @override
  String get createSubject => '创建科目';

  @override
  String get subjectCreatedSuccessfully => '科目已创建';

  @override
  String get subjectCreatedApiKeyUnreadable =>
      '科目已创建，但无法读取已保存的 API 密钥。请在设置中检查。你仍可上传资料。';

  @override
  String uploadPrompt(String subject) {
    return '要为 $subject 上传学习资料吗？';
  }

  @override
  String get noThanks => '不用了';

  @override
  String errorCreatingSubject(String error) {
    return '创建科目出错：$error';
  }

  @override
  String get pleaseEnterSubjectName => '请输入科目名称';

  @override
  String get descriptionOptional => '描述（可选）';

  @override
  String get descriptionHint => '简单介绍这个科目';

  @override
  String get teacherOptional => '教师（可选）';

  @override
  String get teacherHint => '例如：王老师';

  @override
  String get syllabusScopeOptional => '大纲/范围（可选）';

  @override
  String get syllabusHint => '简单介绍教学大纲';

  @override
  String get teacherNameHint => '输入教师姓名';

  @override
  String get syllabusDescriptionHint => '输入大纲说明';

  @override
  String get noSubjectsYet => '还没有科目';

  @override
  String get addFirstSubject => '添加第一个科目，开始学习';

  @override
  String get practiceSessions => '练习记录';

  @override
  String get startPractice => '开始练习';

  @override
  String get noPracticeHistory => '没有练习历史';

  @override
  String get viewAllSessions => '查看所有记录';

  @override
  String get editSubject => '编辑科目';

  @override
  String get deleteSubject => '删除科目';

  @override
  String get deleteSubjectConfirmation => '确定要删除这个科目吗？相关的课程和题目也会一并删除。';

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
    return '要删除这个科目吗？\n\n将删除的内容：主题 $topics、课程 $lessons、题目 $questions、资料 $sources、掌握度记录 $masteryStates\n\n保留但不再关联科目的历史：学习 $sessions、作答 $attempts';
  }

  @override
  String get sessionDetails => '学习详情';

  @override
  String get close => '关闭';

  @override
  String get date => '日期';

  @override
  String get duration => '时长';

  @override
  String get questions => '题目';

  @override
  String get lessonsTab => '课程';

  @override
  String get practiceTab => '练习';

  @override
  String get historyTab => '历史';

  @override
  String get statsTab => '统计';

  @override
  String get noLessonsYet => '还没有课程';

  @override
  String get startLearningByCreatingTopics => '创建主题和题目，开始学习';

  @override
  String get addTopic => '添加主题';

  @override
  String get lesson => '课程';

  @override
  String questionsCount(int count) {
    return '题目：$count';
  }

  @override
  String variantCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 道变式题',
      zero: '没有变式题',
    );
    return '$_temp0';
  }

  @override
  String get generateVariants => '生成变式题';

  @override
  String get tryVariant => '试试变式题';

  @override
  String variantsGenerated(int count) {
    return '已生成 $count 道变式题';
  }

  @override
  String practiceQuestionsFrom(String subjectName) {
    return '练习 $subjectName 的题目';
  }

  @override
  String get practiceProgress => '练习进度';

  @override
  String get overallScore => '总得分';

  @override
  String get keepPracticing => '继续练习，提高得分！';

  @override
  String sessionNumber(int number) {
    return '第 $number 次学习';
  }

  @override
  String get selectFormat => '选择题型：';

  @override
  String get studySessionTracker => '学习记录器';

  @override
  String get start => '开始';

  @override
  String get end => '结束';

  @override
  String get sessionComplete => '学习完成';

  @override
  String get howManyQuestions => '你回答了多少道题？';

  @override
  String get questionsAnswered => '已答题数';

  @override
  String get skip => '跳过';

  @override
  String get askTutorHelp => '请家教帮忙';

  @override
  String get graphRenderer => '图表绘制';

  @override
  String get refreshGraph => '刷新图表';

  @override
  String get validateGraphType => '验证图表类型';

  @override
  String get uploadData => '上传数据';

  @override
  String get uploadDataFile => '上传数据文件';

  @override
  String get orPasteDataDirectly => '或直接粘贴数据：';

  @override
  String get pasteDataHint => '粘贴以逗号分隔的数据…';

  @override
  String get graphTypeDetection => '图表类型识别';

  @override
  String get autoDetectFromData => '根据数据自动识别：';

  @override
  String get lineGraph => '折线图';

  @override
  String get barChart => '柱状图';

  @override
  String get scatterPlot => '散点图';

  @override
  String get pieChart => '饼图';

  @override
  String get tableChart => '表格';

  @override
  String get flowchart => '流程图';

  @override
  String get noData => '没有数据';

  @override
  String get llmValidation => 'LLM 验证';

  @override
  String get useLlmToValidateGraph => '用 LLM 验证图表：';

  @override
  String get describeWhatYouSee => '描述你在图中看到的内容…';

  @override
  String get validateWithLlm => '用 LLM 验证';

  @override
  String get validating => '正在验证…';

  @override
  String get renderedGraph => '已绘制的图表';

  @override
  String get noDataUploaded => '没有上传数据';

  @override
  String get uploadOrPasteData => '上传或粘贴数据以生成图表';

  @override
  String get selectGraphType => '选择要显示的图表类型';

  @override
  String graphVisualization(String graphType) {
    return '$graphType图示';
  }

  @override
  String dataPointsCount(int count) {
    return '数据点：$count';
  }

  @override
  String graphTypeSetTo(String graphType) {
    return '图表类型已设为 $graphType';
  }

  @override
  String get uploadDataFileDialog => '上传数据文件';

  @override
  String get fileUploadImplemented => '文件上传功能将在这里实现。';

  @override
  String get graphValidation => '图表验证';

  @override
  String typeLabel(String graphType) {
    return '类型：$graphType';
  }

  @override
  String get considerUsingPieChart => '数据较少时可以考虑使用饼图';

  @override
  String get considerUsingBarChart => '数据较多时可以考虑使用柱状图';

  @override
  String get graphTypeMatchesData => '图表类型与数据结构相符';

  @override
  String get graphRefreshed => '图表已刷新';

  @override
  String get pleaseSelectGraphType => '请先选择图表类型';

  @override
  String get validationComplete => '验证完成';

  @override
  String validationFailed(String error) {
    return '验证失败：$error';
  }

  @override
  String get graphTypeDetectionError => '图表类型识别失败';

  @override
  String get imageCaptured => '图片已拍摄。你可以在上方的内容栏中添加笔记。';

  @override
  String cameraError(String error) {
    return '相机出错：$error';
  }

  @override
  String get lessonScheduler => '课程安排';

  @override
  String get upcomingLessons => '即将开始的课程';

  @override
  String get selectSubjectLabel => '选择科目';

  @override
  String get generateQuestionTypes => '生成题型';

  @override
  String get lessonProgress => '课程进度';

  @override
  String percentComplete(int percent, int completed, int total) {
    return '已完成 $percent%：已生成 $completed/$total 道题';
  }

  @override
  String get scheduleLesson => '安排课程';

  @override
  String get selectCalendarDate => '选择课程日期';

  @override
  String get done => '完成';

  @override
  String get createNewLesson => '创建新课程';

  @override
  String get editExistingLesson => '编辑现有课程';

  @override
  String get mcq => '选择题';

  @override
  String get inputLabel => '输入';

  @override
  String get graphLabel => '图表';

  @override
  String get quickGuideHelp => '快速指南帮助';

  @override
  String get help => '帮助';

  @override
  String get quickGuideIsThinking => '快速指南正在思考…';

  @override
  String get assistantResponding => '助手正在回复';

  @override
  String get assistantResponseComplete => '回复完成';

  @override
  String get suggestedPrompts => '推荐提问';

  @override
  String get askAnything => '随便问…';

  @override
  String get sendMessage => '发送消息';

  @override
  String get messageInputHint => '在这里输入你的问题';

  @override
  String get quickGuideHelpTitle => '快速指南帮助';

  @override
  String get gotIt => '知道了';

  @override
  String get addAnswerBeforeSubmitting => '提交前请添加答案。';

  @override
  String get type => '类型';

  @override
  String get pdfLabel => 'PDF';

  @override
  String get syllabusLabel => '大纲';

  @override
  String subjectSyllabus(String subject) {
    return '$subject 教学大纲';
  }

  @override
  String get textbookLabel => '教材';

  @override
  String get videoLabel => '视频';

  @override
  String get lectureNotesLabel => '课堂笔记';

  @override
  String get externalResourceLabel => '外部资源';

  @override
  String get imageLabel => '图片';

  @override
  String get webPageLabel => '网页';

  @override
  String get audioLabel => '音频';

  @override
  String get documentLabel => '文档';

  @override
  String get typeYourAnswerHere => '在这里输入你的答案…';

  @override
  String get questionTypeNotSupported => '此视图暂不支持这种题型。';

  @override
  String get multipleChoice => '单选题';

  @override
  String get multipleSelect => '多选题';

  @override
  String get textAnswer => '文字作答';

  @override
  String get math => '数学';

  @override
  String get essay => '论述题';

  @override
  String get diagram => '图示题';

  @override
  String get stepByStep => '分步作答';

  @override
  String get audioRecording => '录音';

  @override
  String get canvas => '画布';

  @override
  String get fileUpload => '文件上传';

  @override
  String get graphDrawing => '绘制图像';

  @override
  String difficultyLabel(String level) {
    return '难度：$level';
  }

  @override
  String get easy => '简单';

  @override
  String get difficultyMedium => '中等';

  @override
  String get hard => '困难';

  @override
  String get selectAsAnswer => '选为答案';

  @override
  String get selectedRightOption => '已选中正确选项';

  @override
  String get tryAgain => '再试一次';

  @override
  String get drawHere => '在这里画…';

  @override
  String get writeHere => '在这里写';

  @override
  String get undoLastStroke => '撤销上一笔';

  @override
  String get redoLastStroke => '重做上一笔';

  @override
  String get openDrawingCanvas => '打开画布';

  @override
  String get clearAllDrawings => '清除所有内容';

  @override
  String get canvasIsEmpty => '画布是空的';

  @override
  String drawingWithStrokes(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '共 $count 笔的绘图',
    );
    return '$_temp0';
  }

  @override
  String get saveDrawing => '保存绘图';

  @override
  String get submitText => '提交文字';

  @override
  String get drawingSaved => '绘图已保存。';

  @override
  String get failedToSaveDrawing => '保存绘图失败，请重试。';

  @override
  String get drawingCanvas => '绘图画布';

  @override
  String get drawYourAnswer => '用手指或触控笔在画布上作答';

  @override
  String get apiConfiguration => 'API 配置';

  @override
  String get configureApiKeys => '配置 API 密钥';

  @override
  String get configureApiKeysDescription =>
      '在下方输入你的 OpenRouter API 凭据，用于驱动 AI 功能。';

  @override
  String get openRouterApiKey => 'OpenRouter API 密钥';

  @override
  String get apiBaseUrl => 'API 基础 URL';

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
      '生成 LLM 内容需要此密钥。前往 https://openrouter.ai/keys 获取';

  @override
  String get apiBaseUrlDescription => 'AI 服务的接口地址';

  @override
  String get saveApiKeys => '保存 API 密钥';

  @override
  String get apiKeyCannotBeEmpty => 'API 密钥不能为空';

  @override
  String get customProviderBaseUrlRequired => '自定义服务商需要填写基础 URL。';

  @override
  String get customBackupProviderBaseUrlRequired => '自定义备用服务商需要填写基础 URL。';

  @override
  String get apiKeysSavedSuccessfully => 'API 密钥已保存';

  @override
  String get modelsBaseUrlRequired => '加载模型前，请先为自定义提供商填写 API 基础 URL。';

  @override
  String get modelsInsecureEndpoint =>
      '提供商端点无效或不安全。请使用 https:// 地址，Ollama 可使用 localhost 地址。';

  @override
  String get unableToSaveApiConfig => '无法保存 API 配置，请重试。';

  @override
  String get currentSession => '当前学习';

  @override
  String get noActiveSession => '没有进行中的学习';

  @override
  String get tapStartToBegin => '点按“开始”即可记录';

  @override
  String get recentSessions => '最近的学习';

  @override
  String ofLabel(int count1, int count2) {
    return '$count1 / $count2';
  }

  @override
  String get viewAll => '查看全部';

  @override
  String get noSessionsYet => '还没有学习记录';

  @override
  String get startYourFirstSession => '开始你的第一次学习！';

  @override
  String get filterByDate => '按日期筛选';

  @override
  String get filterBySubject => '按科目筛选';

  @override
  String get clearFilters => '清除筛选';

  @override
  String get clearFilterLabel => '清除';

  @override
  String get totalTime => '总时长';

  @override
  String get average => '平均';

  @override
  String get noSessionsFoundForFilters => '没有符合筛选条件的记录';

  @override
  String get tryAdjustingFilters => '试着调整筛选条件';

  @override
  String get startStudyingToTrack => '开始学习，跟踪你的进度';

  @override
  String get sessionDeleted => '学习记录已删除';

  @override
  String get sessionRunningCannotDelete => '这次学习仍在进行。请先停止计时，再删除。';

  @override
  String get undo => '撤销';

  @override
  String failedToDeleteSession(String error) {
    return '删除学习记录失败：$error';
  }

  @override
  String get deleteSession => '删除学习记录';

  @override
  String get deleteSessionConfirmation => '确定要删除这条学习记录吗？';

  @override
  String get noQuestions => '没有题目';

  @override
  String questionsCountLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 道题',
    );
    return '$_temp0';
  }

  @override
  String correctOf(int correct, int total) {
    return '答对：$correct/$total';
  }

  @override
  String get selectDateToFilter => '选择日期以筛选学习记录';

  @override
  String get filterBySubjectTitle => '按科目筛选';

  @override
  String get sessionHistory => '学习历史';

  @override
  String get dashboard => '仪表盘';

  @override
  String get studyDashboard => '学习仪表盘';

  @override
  String get studyTime => '学习时间';

  @override
  String get planAdherence => '计划执行率';

  @override
  String get masteryOverview => '掌握度概览';

  @override
  String get topicPerformance => '主题表现';

  @override
  String get achievements => '成就';

  @override
  String get exportCsv => '导出 CSV';

  @override
  String get instrumentation => '进度分析';

  @override
  String get overall => '总体';

  @override
  String get thisWeek => '本周';

  @override
  String get lowAdherenceDays => '低执行天数';

  @override
  String get adherenceWeeklyTrend => '7 天趋势';

  @override
  String get totalTopics => '主题总数';

  @override
  String get mastered => '已掌握';

  @override
  String masteredOfTotal(String mastered, String total) {
    return '已掌握 $mastered / $total';
  }

  @override
  String get topics => '主题';

  @override
  String get practiceAllWeakAreas => '练习所有薄弱环节';

  @override
  String get practiceThisTopic => '练习这个主题';

  @override
  String get noTopicDataYet => '还没有主题数据。开始学习后就能看到进度！';

  @override
  String get masteryLevelNovice => '新手';

  @override
  String get masteryLevelBrowsing => '入门';

  @override
  String get masteryLevelDeveloping => '进阶中';

  @override
  String get masteryLevelProficient => '熟练';

  @override
  String get masteryLevelExpert => '精通';

  @override
  String get masteryLevel => '掌握程度';

  @override
  String get bestStreak => '最长连续天数';

  @override
  String progressCsvGenerated(int length) {
    return '进度 CSV 已生成（$length 个字符）';
  }

  @override
  String exportFailed(String error) {
    return '导出失败：$error';
  }

  @override
  String get instrumentationDataExported => '分析数据已导出';

  @override
  String attemptsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 次作答',
    );
    return '$_temp0';
  }

  @override
  String get weakAreasAccuracy => '薄弱环节（正确率 < 70%）';

  @override
  String get uploadContent => '上传内容';

  @override
  String get addStudyMaterials => '把学习资料添加到你的资料库';

  @override
  String get titleRequired => '标题 *';

  @override
  String get titleHint => '例如：第 5 章笔记';

  @override
  String get subjectOptional => '科目（可选）';

  @override
  String get subjectAutoDetectHint => '如果不选科目，AI 会查找合适的科目。';

  @override
  String get none => '无';

  @override
  String get pasteText => '粘贴文本';

  @override
  String get urlLink => 'URL / 链接';

  @override
  String get urlRequired => 'URL *';

  @override
  String get urlHint => 'https://example.com/notes';

  @override
  String get contentRequired => '内容 *';

  @override
  String get contentHint => '在这里粘贴你的学习资料…';

  @override
  String get uploading => '正在上传…';

  @override
  String get fillRequiredFields => '请填写所有必填项。';

  @override
  String get contentUploadedSuccessfully => '内容已上传！';

  @override
  String uploadFailed(String error) {
    return '上传失败：$error';
  }

  @override
  String get studentIdUnavailable => '无法加载你的学生资料，请重试。';

  @override
  String selectedFilesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '已选择 $count 个文件',
    );
    return '$_temp0';
  }

  @override
  String get planSummary => '计划摘要';

  @override
  String get total => '总计';

  @override
  String get newTopics => '新学';

  @override
  String get reviewTopics => '复习';

  @override
  String get coverage => '覆盖率';

  @override
  String get summaryReviewTopics => '复习主题';

  @override
  String get summaryNewTopics => '新主题';

  @override
  String focusLabel(String areas) {
    return '重点：$areas';
  }

  @override
  String get studyDay => '学习日';

  @override
  String get rest => '休息';

  @override
  String get startTutoring => '开始辅导';

  @override
  String questionsAndMinutes(int questions, int minutes) {
    return '$questions 题 · $minutes 分钟';
  }

  @override
  String topicQuestionsAndMinutes(int questions, int minutes) {
    return '$questions 题 · $minutes 分钟';
  }

  @override
  String get failedToGeneratePlan => '生成计划失败';

  @override
  String get llmTaskManager => 'LLM 任务管理';

  @override
  String activeCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个进行中',
    );
    return '$_temp0';
  }

  @override
  String get noLlmTasksYet => '还没有 LLM 任务';

  @override
  String modelLabel(String modelId) {
    return '模型：$modelId';
  }

  @override
  String startedLabel(String time) {
    return '开始：$time';
  }

  @override
  String queuedAtLabel(String time) {
    return '排队时间：$time';
  }

  @override
  String endedLabel(String time) {
    return '结束：$time';
  }

  @override
  String tokensAndCost(int count, String cost) {
    return 'Token：$count（$cost）';
  }

  @override
  String get cancelTask => '取消';

  @override
  String get testConnection => '测试连接';

  @override
  String get testing => '正在测试…';

  @override
  String connectionSuccessful(int latency) {
    return '连接成功！延迟：$latency 毫秒';
  }

  @override
  String connectionFailed(String error) {
    return '连接失败：$error';
  }

  @override
  String sessionHistoryCsvGenerated(int length) {
    return '学习历史 CSV 已生成（$length 个字符）';
  }

  @override
  String dailyPlanTarget(int questions, int minutes) {
    return '今天：$questions 题，$minutes 分钟';
  }

  @override
  String get noPlanForToday => '今天没有计划';

  @override
  String planAdjustmentSuggested(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 天',
    );
    return '你已经有 $_temp0计划执行率偏低。要调整学习计划吗？';
  }

  @override
  String get adjustPlan => '调整计划';

  @override
  String get dismiss => '忽略';

  @override
  String get voiceInput => '语音输入';

  @override
  String get captureImage => '拍摄图片';

  @override
  String get camera => '相机';

  @override
  String errorSavingSubject(String error) {
    return '保存科目出错：$error';
  }

  @override
  String failedToSaveSession(String error) {
    return '保存学习记录失败：$error';
  }

  @override
  String get masteryChangesUnavailable => '本次会话无法获取掌握度变化';

  @override
  String get avgSession => '平均时长';

  @override
  String get totalSessionsLabel => '学习总次数';

  @override
  String get currentStreakLabel => '当前连续天数';

  @override
  String get sessionsByDayOfWeek => '按星期统计';

  @override
  String get performanceMetrics => '表现指标';

  @override
  String get studyTimeBySubject => '各科学习时间';

  @override
  String get noStudyTimeRecorded => '还没有学习时间记录';

  @override
  String daysCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 天',
    );
    return '$_temp0';
  }

  @override
  String get noTopicsYetAddSome => '还没有主题，添加一些吧！';

  @override
  String get noLessonsUsePlanner => '没有课程，用“学习计划”来生成吧！';

  @override
  String get mentor => '导师';

  @override
  String get startAiTutoring => '开始 AI 辅导';

  @override
  String get endLesson => '结束课程';

  @override
  String get typeYourMessage => '输入消息…';

  @override
  String get send => '发送';

  @override
  String get progressReport => '进度报告';

  @override
  String get askMentorAnything => '向导师提问…';

  @override
  String get mentorGreeting => 'AI 导师';

  @override
  String get tutorEmptyTitle => '你想学什么？';

  @override
  String get tutorEmptyHint => '请家教讲解一个概念，或带你看一个例子。';

  @override
  String get tutorEmptyAction => '提个问题';

  @override
  String get startingLesson => '正在准备你的课程…';

  @override
  String get lessonTimeEnded => '上课时间已到。点按“结束课程”即可完成。';

  @override
  String get lessonComplete => '课程完成';

  @override
  String get errorOccurred => '出错了，请重试。';

  @override
  String get remainingTopics => '剩余';

  @override
  String get inProgress => '进行中';

  @override
  String get completed => '已完成';

  @override
  String get notStarted => '未开始';

  @override
  String blocksCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个模块',
    );
    return '$_temp0';
  }

  @override
  String get blockTypeExplanation => '讲解';

  @override
  String get blockTypeExample => '示例';

  @override
  String get blockTypeExercise => '练习';

  @override
  String get blockTypeSlide => '幻灯片';

  @override
  String get blockTypeQuiz => '小测验';

  @override
  String get blockTypeSummary => '总结';

  @override
  String get blockTypeText => '文本';

  @override
  String get blockTypeVisual => '图示';

  @override
  String get blockTypeAnalogy => '类比';

  @override
  String practiceModeType(String mode, String type) {
    return '$mode - $type';
  }

  @override
  String get examMode => '考试模式';

  @override
  String get examModeDescription => '限时模拟考试';

  @override
  String get sourcePractice => '按资料练习';

  @override
  String get sourcePracticeDescription => '按资料来源练习';

  @override
  String get noSourcesAvailable => '没有可用的资料';

  @override
  String get sourcesLoadFailed => '无法加载资料';

  @override
  String get noSourcesMatchFilters => '没有符合当前筛选条件的资料';

  @override
  String get howConfident => '你有多大把握？';

  @override
  String get confidenceRatingOf => '/';

  @override
  String get notConfidentAtAll => '完全没把握';

  @override
  String get slightlyConfident => '有一点把握';

  @override
  String get moderatelyConfident => '比较有把握';

  @override
  String get quiteConfident => '很有把握';

  @override
  String get veryConfident => '非常有把握';

  @override
  String get reviewMistakes => '复习错题';

  @override
  String get reviewPendingMistakes => '复习待处理的错题';

  @override
  String get reviewPendingMistakesDescription => '重新练习之前的错题';

  @override
  String reviewMistakesDescription(int count) {
    return '复习本次的 $count 道错题';
  }

  @override
  String get noMistakesToReview => '没有需要复习的错题';

  @override
  String get redoIncorrectQuestions => '重做错题';

  @override
  String get noAnswerProvided => '未作答';

  @override
  String get correctAnswer => '正确答案';

  @override
  String get practiceBySource => '按资料练习';

  @override
  String get practiceBySourceDescription => '选择一份资料来练习其中的题目';

  @override
  String fallbackOption(int number) {
    return '选项 $number';
  }

  @override
  String get drawingSubmitted => '绘图已提交';

  @override
  String unsupportedQuestionType(String type) {
    return '不支持的题型：$type';
  }

  @override
  String get todaysPlan => '今日计划';

  @override
  String get noStudyPlanToday => '今天没有学习计划';

  @override
  String questionsCountMetric(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 道题',
    );
    return '$_temp0';
  }

  @override
  String minutesCountMetric(int count) {
    return '$count 分钟';
  }

  @override
  String get atRiskTopics => '高风险主题';

  @override
  String get noAtRiskTopics => '没有高风险主题，继续保持！';

  @override
  String get readyToAdvance => '可以进阶';

  @override
  String get keepPracticingToUnlock => '继续练习，解锁进阶主题！';

  @override
  String get totalTopicsLabel => '主题总数';

  @override
  String get masteredLabel => '已掌握';

  @override
  String get weakLabel => '薄弱';

  @override
  String courseSessionLabel(String course, int number) {
    return '$course - 第 $number 次';
  }

  @override
  String get quickGuideWelcomeMessage => '你好！我是 StudyKing 快速指南。学习上的问题都可以问我！';

  @override
  String get suggestedPromptExplain => '讲解光合作用';

  @override
  String get suggestedPromptQuiz => '考考我历史';

  @override
  String get suggestedPromptMath => '帮我解数学题';

  @override
  String get quickGuideReplyNotSaved => '回复未能保存到对话记忆中，重新打开应用后可能会缺失。';

  @override
  String get quickGuideHelpContent =>
      '快速指南是你的 AI 学习助手。你可以：\n\n• 询问任何科目的问题\n• 请它讲解概念\n• 在做练习题时求助\n\n输入问题，点按发送即可！';

  @override
  String semanticsYouSaid(String message) {
    return '你说：$message';
  }

  @override
  String semanticsQuickGuideSaid(String message) {
    return '快速指南说：$message';
  }

  @override
  String semanticsSendPrompt(String prompt) {
    return '发送提问：$prompt';
  }

  @override
  String get semanticsMessageInput => '快速指南的消息输入框';

  @override
  String get fallbackGeneralResponse => '这个问题很有意思！我来帮你更好地理解它。';

  @override
  String get quickGuideSystemPrompt =>
      '你是 StudyKing 快速指南，一位乐于助人的 AI 学习助手。请给出简洁、有教育意义的回答，帮助讲解概念、出题测验和解数学题。以自然对话的方式回答。';

  @override
  String get mentorSystemPrompt =>
      '你是一位学识渊博、善于鼓励学生的 AI 导师。你的职责是引导学生的学习之路，给予动力，并帮助他们养成有效的学习习惯。回答要简洁、有支持性，并且可以付诸行动。';

  @override
  String get mentorSystemPromptScheduling =>
      '重要：当学生询问安排课程、创建计划或改期时，你的回答应当确认收到请求，并说明你会给出一份待确认的提案。不要声称或暗示课程安排或计划变更已经提交或完成。请使用有条件的表达，例如“我可以帮你处理”“我先看看有没有空档”或“我会准备一份提案请你确认”。在你回答之后，系统会先向学生显示确认对话框，再应用任何更改。';

  @override
  String get aboutApplicationName => 'StudyKing';

  @override
  String get aboutVersion => 'v1.0.0';

  @override
  String get aboutLegalese => '© 2026 StudyKing。';

  @override
  String get activeLessonTimer => '课程计时仍在进行。仍要离开吗？';

  @override
  String get unknownModelId => '未知模型';

  @override
  String get unknownProviderName => '未知';

  @override
  String get examDateOptionalLabel => '考试日期（可选）：';

  @override
  String get lessonFallbackTitle => '课程';

  @override
  String lessonFallbackContent(String topicTitle) {
    return '学习 $topicTitle 的关键概念，重点理解核心原理。';
  }

  @override
  String get lessonPlanFallbackTitle => '本次课程的教学计划';

  @override
  String errorWithMessage(String error) {
    return '错误：$error';
  }

  @override
  String get durationSeparator => '';

  @override
  String get accessibility => '无障碍';

  @override
  String get experimentalMode => '实验模式';

  @override
  String get experimentalModeDescription => '试用仍在开发中的界面。你的学习数据不受影响。';

  @override
  String get interfaceStyle => '界面风格';

  @override
  String get interfaceStyleStandard => '标准';

  @override
  String get interfaceStyleStandardDescription => 'StudyKing 平常的样子';

  @override
  String get interfaceStyle1999 => '1999';

  @override
  String get interfaceStyle1999Description => '雨、胶片颗粒和一座钟楼';

  @override
  String get interfaceStyle2077 => '2077';

  @override
  String get interfaceStyle2077Description => '窗外是城市，桌上有光';

  @override
  String get cityArrivalCaption => '时间正向前奔去';

  @override
  String cityCoverDue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '项复习到期',
    );
    return '$_temp0';
  }

  @override
  String get cityCoverClear => '今天没有\n到期的复习';

  @override
  String get cityCoverClearNote => '练点新内容，或者重温一个你喜欢的主题。';

  @override
  String get interfaceStyleHighContrastNote =>
      '高对比度模式已开启，因此显示标准界面。关闭后即可看到其他风格。';

  @override
  String get interfaceStyleReplay => '重播开场';

  @override
  String get archiveRewindCaption => '雨正在往回升';

  @override
  String get archiveCoverTitle => '在雨停之前';

  @override
  String get highContrastMode => '高对比度模式';

  @override
  String get highContrastDescription => '提高对比度，看得更清楚';

  @override
  String get largeTouchTargets => '大触控区域';

  @override
  String get largeTouchTargetsDescription => '放大可点按的区域';

  @override
  String get reduceMotion => '减弱动态效果';

  @override
  String get reduceMotionDescription => '减少或关闭动画';

  @override
  String get errorNetworkConnection => '无法连接到服务器。请检查网络连接后重试。';

  @override
  String get errorApiKeyMissing => '需要 API 密钥。请在“设置”中配置。';

  @override
  String get errorInvalidApiKey => 'API 密钥无效。请检查“设置”中的凭据。';

  @override
  String get errorApiRateLimit => '请求过于频繁。请稍等片刻再试。';

  @override
  String get errorApiNotFound => '找不到所请求的资源。';

  @override
  String get errorApiInternalServer => '服务器出错。请稍后再试。';

  @override
  String get errorDatabase => '数据库出错，请重试。';

  @override
  String get errorPdfParse => '无法解析 PDF 文件。请确认它是有效的 PDF。';

  @override
  String get errorContentGeneration => '生成内容失败，请重试。';

  @override
  String get errorLlmUnavailable => 'AI 服务暂时不可用，请重试。';

  @override
  String get errorApiAuth => '身份验证失败。请检查你的 API 凭据。';

  @override
  String get errorUnexpected => '发生意外错误，请重试。';

  @override
  String get retryConnection => '重新连接';

  @override
  String get retryAfterWait => '稍后重试';

  @override
  String get weeklyActivity => '每周活动';

  @override
  String get totalAttempts => '作答总次数';

  @override
  String get accuracyNotAvailable => '–';

  @override
  String get attemptsToday => '今日作答';

  @override
  String get dailyActivity => '今天';

  @override
  String get heatmapTitle => '每日活动';

  @override
  String get heatmapZeroQuestions => '0 道题';

  @override
  String heatmapQuestionsOrMore(int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '$countString+';
  }

  @override
  String get heatmapNoActivity => '没有活动';

  @override
  String heatmapTooltip(
    String date,
    int attempts,
    String accuracy,
    String focusTime,
    int sessions,
  ) {
    return '$date：$attempts 道题，正确率 $accuracy，专注 $focusTime，学习 $sessions 次';
  }

  @override
  String get topicsLabel => '主题';

  @override
  String get readiness => '准备度';

  @override
  String get confidence => '把握度';

  @override
  String get forgettingRisk => '遗忘风险';

  @override
  String get reviewUrgency => '复习紧迫度';

  @override
  String get lastAttempted => '上次作答';

  @override
  String get lastUpdated => '上次更新';

  @override
  String get accuracyTrend => '正确率趋势';

  @override
  String accuracyTrendSummary(
    int count,
    int correct,
    String percent,
    String last,
  ) {
    return '最近 $count 次尝试的正确率趋势：答对 $correct 题（正确率 $percent），最近一次 $last。';
  }

  @override
  String get loadingSyllabusProgress => '正在加载大纲进度…';

  @override
  String pageIndicatorAria(int count, int total) {
    return '第 $count 页，共 $total 页';
  }

  @override
  String get overallMastery => '总体掌握度';

  @override
  String get avgTime => '平均用时';

  @override
  String get badges => '徽章';

  @override
  String get sessionHistoryExport => '学习历史';

  @override
  String get progressExportedCsv => '进度已导出为 CSV';

  @override
  String get sessionHistoryExportedCsv => '学习历史已导出为 CSV';

  @override
  String get exportPdf => '导出 PDF';

  @override
  String get sessionHistoryExportedPdf => '学习历史已导出为 PDF';

  @override
  String get sessionHistoryExportedJson => '学习历史已导出为 JSON';

  @override
  String get labelJson => 'JSON';

  @override
  String get unsavedChanges => '未保存的更改';

  @override
  String get unsavedChangesDescription => '你有未保存的更改。确定要放弃吗？';

  @override
  String get discard => '放弃';

  @override
  String get goToSettings => '前往设置';

  @override
  String get failedToLoadLesson => '加载课程失败。请检查网络连接后重试。';

  @override
  String get failedToStartPractice => '无法开始练习';

  @override
  String get aiTutor => 'AI 家教';

  @override
  String get interactiveConversationalLessons => '互动对话式课程';

  @override
  String get personalStudyAssistantPlanner => '个人学习助手与计划';

  @override
  String get quickGuidePracticeSubtitle => '自适应题目练习';

  @override
  String get quickGuideLessonsSubtitle => '按主题分的引导课程';

  @override
  String get quickGuidePlannerSubtitle => '规划和安排学习';

  @override
  String get quickGuideFocusSubtitle => '限时专注学习';

  @override
  String get chooseStudyMode => '选择学习模式';

  @override
  String get clearConversation => '清空对话';

  @override
  String get senderYou => '你';

  @override
  String get senderTutor => '家教';

  @override
  String get senderSystem => '系统';

  @override
  String remainingMinLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '剩余 $count 分钟',
    );
    return '$_temp0';
  }

  @override
  String correctCountLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '答对 $count 题',
    );
    return '$_temp0';
  }

  @override
  String get subjectDue => '到期';

  @override
  String get subjectLastStudied => '上次学习';

  @override
  String get mentorAskNext => '接下来我该学什么？';

  @override
  String get mentorAskWeek => '帮我安排这一周';

  @override
  String get mentorAskProgress => '我学得怎么样？';

  @override
  String get mentorAskMove => '调整一节课的时间';

  @override
  String get mentorAskGoal => '定一个本学期目标';

  @override
  String get mentorAskMotivation => '给我打打气';

  @override
  String get mentorWelcomeBody =>
      '我可以帮你：\n• 安排课程和改期\n• 回顾学习进度\n• 规划长期学习目标\n• 给你动力和鼓励\n• 决定接下来学什么\n\n今天想做什么？';

  @override
  String readyToLearnAbout(String topic) {
    return '我准备好学习 $topic 了，请教我吧！';
  }

  @override
  String scheduledLessonGreeting(String topic) {
    return '这是我预约的 $topic 课程。我准备好学习了！';
  }

  @override
  String get scheduledLessonSystemContext =>
      '说明：学生已提前预约本次课程。课程时长由学生的学习计划固定。请恰当地提及这是预约课程，并遵守时间限制。';

  @override
  String correctCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '答对 $count 题',
    );
    return '$_temp0';
  }

  @override
  String paceLabel(int pace) {
    return '$pace% 节奏';
  }

  @override
  String get errorWithResponse => '抱歉，出错了，请重试。';

  @override
  String get mentorRejectionResponse => '没问题！我不会做任何更改。还需要什么就告诉我。';

  @override
  String get mentorNoLessonsScheduled =>
      '你还没有安排任何课程。需要我帮你创建学习计划吗？我可以为你的科目安排固定的学习时间。';

  @override
  String get mentorUpcomingLessonsHeader => '这是你接下来的课程：\n';

  @override
  String mentorLessonEntry(String topic, String date, int duration) {
    return '• $topic，$date（$duration 分钟）\n';
  }

  @override
  String get mentorReschedulePrompt => '\n要给其中哪一节改期吗？';

  @override
  String get mentorPlanningWhichLesson => '你指的是哪一节课？请告诉我想更改的课程的主题或时间：';

  @override
  String mentorRecentSessionOnDate(String date) {
    return '你最近一次学习是在 $date。要安排一节新课吗？';
  }

  @override
  String get mentorNotStarted => '看起来你还没有开始。需要我帮你安排第一节课吗？';

  @override
  String get mentorScheduleError => '查询你的日程时出了问题，请稍后再试。';

  @override
  String get mentorProgressError => '生成进度报告时出了问题，请稍后再试。';

  @override
  String get mentorNotStartedStudying => '你还没有开始学习！需要我帮你创建学习计划吗？';

  @override
  String get mentorToday => '今天';

  @override
  String mentorDaysAgo(int daysCount) {
    String _temp0 = intl.Intl.pluralLogic(
      daysCount,
      locale: localeName,
      other: '$daysCount 天前',
    );
    return '$_temp0';
  }

  @override
  String mentorInactiveDays(int daysCount) {
    return '我注意到你已经 $daysCount 天没有学习了。要安排一次学习，重新找回状态吗？持之以恒才能进步！';
  }

  @override
  String mentorGreatJobStayingActive(String daysAgo) {
    return '你一直坚持学习，真棒！上次学习是$daysAgo。继续保持！';
  }

  @override
  String get mentorWelcomeStart => '欢迎！我们开始学习吧。要安排一节课吗？';

  @override
  String get mentorActivityCheckError => '查看你的活动时出了问题。今天我能帮你做什么？';

  @override
  String mentorRescheduledConfirmation(String topic) {
    return '已记下更改。你的课程“$topic”已改期。还需要别的帮助吗？';
  }

  @override
  String get mentorNewSessionAdded => '太好了！我已在你的日程中添加了一次新的学习。详情可以在学习计划中查看。';

  @override
  String get mentorChangesDone => '完成！你的日程已更新。';

  @override
  String get mentorAccuracy => '正确率';

  @override
  String get mentorBadges => '徽章';

  @override
  String get mentorRecommendationsSection => '建议';

  @override
  String get mentorProgressReportTitle => '📊 你的学习进度报告\n';

  @override
  String mentorOverallAccuracy(String accuracy, String correct, String total) {
    return '总体正确率：$accuracy%（答对 $correct/$total）';
  }

  @override
  String mentorTotalStudyTime(String hours) {
    return '学习总时长：$hours 小时';
  }

  @override
  String mentorWeeklyActivity(String attempts) {
    return '每周活动：$attempts 次作答';
  }

  @override
  String mentorCompletedLessons(String count) {
    return '已完成课程：$count';
  }

  @override
  String mentorTopicsStudied(String count) {
    return '已学主题：$count';
  }

  @override
  String get mentorAreasNeedingAttention => '\n需要关注的部分：';

  @override
  String mentorTopicAccuracyEntry(String topic, int accuracy) {
    return '• $topic（正确率：$accuracy%）';
  }

  @override
  String get mentorBadgesEarned => '\n获得的徽章：';

  @override
  String mentorBadgeEntry(String name, String description) {
    return '• $name：$description';
  }

  @override
  String get mentorRecommendations => '\n建议：';

  @override
  String mentorRecommendationEntry(String message) {
    return '• $message';
  }

  @override
  String get mentorProgressReportError => '无法生成进度报告，请稍后再试。';

  @override
  String get mentorApiKeyMissing => '尚未配置 AI 服务。';

  @override
  String get mentorFirstSteps =>
      '• 创建学习计划。试试说“帮我制定 30 天的学习计划”。\n• 从标准课程开始。试试说“推荐一套课程”。\n• 上传教学大纲或你的笔记。\n\n你想先试哪一个？';

  @override
  String get mentorNoSubjects => '你还没有添加任何科目。需要我帮你设置第一个科目吗？';

  @override
  String get mentorDoingWell => '你学得不错！想回顾进度、安排新课，还是练几道题？';

  @override
  String get roadmaps => '路线图';

  @override
  String get createRoadmap => '创建路线图';

  @override
  String get roadmapGoal => '学习目标';

  @override
  String get roadmapGoalHint => '例如：我想在 90 天内学会 Python';

  @override
  String get generateRoadmap => '生成路线图';

  @override
  String get milestones => '里程碑';

  @override
  String get milestone => '里程碑';

  @override
  String milestoneShort(int order) {
    return 'M$order';
  }

  @override
  String get targetCompletion => '目标完成日期';

  @override
  String get noRoadmapsYet => '还没有路线图';

  @override
  String get timeline => '时间线';

  @override
  String completionOfValue(String value) {
    return '已完成 $value';
  }

  @override
  String milestoneOfWithDeadline(String title, String deadline) {
    return '$title - 截止 $deadline';
  }

  @override
  String get toggleSlideControls => '显示或隐藏幻灯片控件';

  @override
  String get noQuestionsMatchFilters => '没有符合筛选条件的题目';

  @override
  String get weakTopicAlerts => '薄弱主题提醒';

  @override
  String get weakTopicAlertsDescription => '针对掌握度偏低的主题发出提醒。';

  @override
  String get milestoneStatusOverdue => '已逾期';

  @override
  String get milestoneStatusUpcoming => '即将到来';

  @override
  String get enableNotifications => '开启通知';

  @override
  String get notificationPreferences => '通知偏好';

  @override
  String get notifPlatformUnsupported => '此平台不支持系统通知。';

  @override
  String get notifPlatformLimited => '此平台无法预定系统提醒；仅在应用打开时提醒。';

  @override
  String get notifPermissionDenied => '通知权限被拒绝。请在设备设置中允许，以便接收提醒。';

  @override
  String get dailyReminders => '每日提醒';

  @override
  String get revisionReminders => '复习提醒';

  @override
  String get overworkAlerts => '过度学习提醒';

  @override
  String get planAdjustmentNotifications => '计划调整提醒';

  @override
  String get quietHours => '免打扰时段';

  @override
  String get quietHoursStart => '免打扰开始时间';

  @override
  String get quietHoursEnd => '免打扰结束时间';

  @override
  String get exportComprehensiveReport => '导出完整进度报告';

  @override
  String get comprehensiveCsv => '完整进度 CSV';

  @override
  String get comprehensivePdf => '完整进度 PDF';

  @override
  String get comprehensiveJson => '完整进度 JSON';

  @override
  String get comprehensiveReportExported => '完整进度报告已导出';

  @override
  String get exportCsvDetail => 'CSV：总体统计、主题掌握度、所有作答（每行一条）、每周趋势、徽章。';

  @override
  String get exportPdfDetail => 'PDF：带表格、图表和掌握度明细的排版报告，适合打印。';

  @override
  String get exportJsonDetail => 'JSON：结构化数据导出，便于程序分析。';

  @override
  String get exportProgressCsvDetail => '统计 CSV：汇总统计与进度概览（比完整 CSV 更精简）。';

  @override
  String get exportInstrumentationDetail => '进度分析：计划执行率与掌握度提升指标，用于分析。';

  @override
  String get exportAction => '导出';

  @override
  String get exportCsvPrompt => '将完整进度报告导出为 CSV。';

  @override
  String get exportPdfPrompt => '将完整进度报告导出为 PDF。';

  @override
  String get exportJsonPrompt => '将完整进度报告导出为 JSON。';

  @override
  String get exportProgressCsvPrompt => '将进度统计导出为 CSV。';

  @override
  String get exportInstrumentationPrompt => '导出你的进度分析数据。';

  @override
  String get exportCancelled => '已取消导出';

  @override
  String get shareResultUnavailable => '已分享，但此设备无法确认结果';

  @override
  String get exportFullReportHint =>
      '包含所有作答、主题掌握度、每周趋势和徽章，可导出为 PDF、CSV 或 JSON。';

  @override
  String get exportProgressOnlyTitle => '仅进度摘要';

  @override
  String get exportProgressOnlyHint => '不含逐题作答的汇总统计，CSV 格式。';

  @override
  String get exportOtherTitle => '历史、分析与备份';

  @override
  String get backupRestoreHint => '要完整备份数据（科目、题目、设置），请前往“设置”>“备份与恢复”。';

  @override
  String get activeRoadmaps => '进行中的路线图';

  @override
  String get completedRoadmaps => '已完成的路线图';

  @override
  String get progressBySubject => '各科进度';

  @override
  String weekNumber(int number) {
    return '第 $number 周';
  }

  @override
  String milestoneForWeek(int number) {
    return '第 $number 周的里程碑';
  }

  @override
  String get markschemeUnavailable => '没有评分标准';

  @override
  String get answerTooShort => '答案太短，请写得更详细一些。';

  @override
  String get goodResponseLength => '回答长度合适。';

  @override
  String get answerTooShortForCredit => '答案太短，无法得满分。';

  @override
  String get noDrawingDetected => '没有检测到绘图，请画点内容。';

  @override
  String get invalidDrawingData => '绘图数据无效，请重新绘制。';

  @override
  String get allStepsIdentified => '所有必要步骤都已写出。';

  @override
  String get specialHandlingRequired => '这种题型需要特殊处理。';

  @override
  String get someAnswersIncorrect => '部分答案不正确';

  @override
  String correctAnswerIs(String answer) {
    return '正确答案是：$answer';
  }

  @override
  String get markschemeSteps => '评分步骤';

  @override
  String allStepsFormat(int count) {
    return '全部 $count 个步骤都正确！';
  }

  @override
  String partialStepsFormat(int matched, int total, String missing) {
    return '写出了 $total 个步骤中的 $matched 个。缺少：$missing';
  }

  @override
  String noStepsFormat(String steps) {
    return '你的答案中没有找到必要步骤。应包含的关键步骤：$steps';
  }

  @override
  String get allRequiredStepsMissing => '缺少部分必要步骤';

  @override
  String get focusMode => '专注';

  @override
  String get newFocusSession => '新的专注';

  @override
  String get refreshStats => '刷新统计';

  @override
  String get focusStorageUnavailable => '专注记录存储不可用';

  @override
  String get focusStorageUnavailableBody => '目前无法保存你的练习结果。请检查设备存储空间后重试。';

  @override
  String errorStartingSession(String error) {
    return '开始专注时出错：$error';
  }

  @override
  String get dailyLimitReached => '已达到每日上限';

  @override
  String get dailyLimitReachedBody => '你已达到今天的学习上限，做得很好！休息一下，明天再来。';

  @override
  String get breakTime => '休息时间！';

  @override
  String get breakOver => '休息结束了';

  @override
  String sessionCompleted(int minutes) {
    return '本次完成：$minutes分';
  }

  @override
  String get focus => '专注';

  @override
  String focusForMinutes(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: '专注 $minutes 分钟',
    );
    return '$_temp0';
  }

  @override
  String get focusTime => '专注时间';

  @override
  String get timerRemaining => '剩余';

  @override
  String get timerPaused => '已暂停';

  @override
  String get title => '标题';

  @override
  String get timerDone => '完成！';

  @override
  String get resume => '继续';

  @override
  String get resumeSessionTitle => '继续上次的练习？';

  @override
  String resumeSessionBody(int answered, int total) {
    return '你有一次未完成的练习，已答 $total 题中的 $answered 题。要从上次的位置继续吗？';
  }

  @override
  String get examDraftExpiredTitle => '考试草稿已过期';

  @override
  String examDraftExpiredBody(int answered, int total, int minutes) {
    return '这次未完成的考试已超过 $minutes 分钟的时限，无法继续。$total 题中已答 $answered 题。要查看结果，还是放弃草稿？';
  }

  @override
  String get viewResults => '查看结果';

  @override
  String get pause => '暂停';

  @override
  String get markComplete => '标记为完成';

  @override
  String get csvOverallStats => '总体统计';

  @override
  String get csvTopicMastery => '主题掌握度';

  @override
  String get csvAllAttempts => '所有作答';

  @override
  String get csvWeeklyTrend => '每周趋势';

  @override
  String get csvBadges => '徽章';

  @override
  String get csvColTotalAttempts => '作答总次数';

  @override
  String get csvColCorrect => '正确';

  @override
  String get csvColAccuracy => '正确率 (%)';

  @override
  String get csvColAvgTime => '平均用时（秒）';

  @override
  String get csvColTotalHours => '总小时数';

  @override
  String get csvColWeeklyActivity => '每周活动';

  @override
  String get csvColDailyActivity => '每日活动';

  @override
  String get csvColTopicsStudied => '已学主题';

  @override
  String get csvColTopicId => '主题 ID';

  @override
  String get csvColMasteryLevel => '掌握程度';

  @override
  String get csvColLastPracticed => '上次练习';

  @override
  String get csvColReviewUrgency => '复习紧迫度';

  @override
  String get csvColQuestionId => '题目 ID';

  @override
  String get csvColSubjectId => '科目 ID';

  @override
  String get csvColTime => '用时（秒）';

  @override
  String get csvColTimestamp => '时间戳';

  @override
  String get csvColWeek => '周';

  @override
  String get csvColAttempts => '作答次数';

  @override
  String get csvColImprovement => '提升';

  @override
  String get csvColBadgeName => '徽章名称';

  @override
  String get csvColBadgeDescription => '描述';

  @override
  String get csvColDateUnlocked => '解锁日期';

  @override
  String get pdfProgressReport => 'StudyKing 进度报告';

  @override
  String pdfGenerated(String date) {
    return '生成日期：$date';
  }

  @override
  String pdfStudentId(String id) {
    return '学生 ID：$id';
  }

  @override
  String get pdfOverallStatistics => '总体统计';

  @override
  String get pdfMetric => '指标';

  @override
  String get pdfValue => '数值';

  @override
  String get pdfTopicMasteryBreakdown => '主题掌握度明细';

  @override
  String get pdfTableAttempts => '作答次数';

  @override
  String get pdfTableLevel => '程度';

  @override
  String get pdfTableTopic => '主题';

  @override
  String get pdfBadgesEarned => '获得的徽章';

  @override
  String get pdfRecentActivitySummary => '近期活动摘要';

  @override
  String get pdfNoMasteryData => '还没有掌握度数据。';

  @override
  String get pdfNoBadges => '还没有获得徽章，继续学习吧！';

  @override
  String pdfSomeDataUnavailable(String sections) {
    return '部分数据无法加载，显示为零或空白：$sections';
  }

  @override
  String pdfTotalAttemptsRecorded(int count) {
    return '记录的作答总次数：$count';
  }

  @override
  String pdfDateRange(String start, String end) {
    return '日期范围：$start 至 $end';
  }

  @override
  String pdfCorrectFraction(int correct, int total) {
    return '答对：$correct/$total';
  }

  @override
  String get gettingStarted => '开始使用';

  @override
  String get gettingStartedDesc => '完成以下步骤，充分利用 StudyKing';

  @override
  String get addSubjectDesc => '创建第一个科目，整理你的学习资料';

  @override
  String get uploadMaterial => '上传学习资料';

  @override
  String get uploadAndAnalyze => '上传并分析';

  @override
  String get uploadMaterialDesc => '上传 PDF、笔记和题库，开始学习';

  @override
  String get takePracticeQuiz => '完成第一次练习测验';

  @override
  String get takePracticeQuizDesc => '用自适应练习题检验你的知识';

  @override
  String get scheduleAiTutor => '预约 AI 家教课';

  @override
  String get scheduleAiTutorDesc => '获得一对一的个性化 AI 辅导';

  @override
  String get nextStep => '下一步';

  @override
  String topicsAutoCreated(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '已根据课程标准自动创建 $count 个主题',
    );
    return '$_temp0';
  }

  @override
  String get fileSaved => '文件已保存';

  @override
  String get fileShared => '文件已分享';

  @override
  String get noBadgesYet => '还没有成就，继续学习吧！';

  @override
  String get noOptionsAvailable => '没有可用的选项';

  @override
  String get subjectProgress => '科目进度';

  @override
  String get pendingActions => '待处理事项';

  @override
  String get scheduledLessons => '已安排的课程';

  @override
  String get regeneratePlan => '重新生成计划';

  @override
  String get regeneratePlanConfirm => '要重新生成这份计划吗？当前的日程和节奏会被替换，且无法撤销。';

  @override
  String get viewAllLessons => '查看所有课程';

  @override
  String get change => '更改';

  @override
  String get scheduling => '正在安排…';

  @override
  String get accept => '接受';

  @override
  String get scheduleALesson => '安排一节课';

  @override
  String get rescheduleLesson => '课程改期';

  @override
  String get planAdjustmentTitle => '建议调整计划';

  @override
  String get createPlanActionTitle => '创建学习计划';

  @override
  String createPlanActionDetail(String course, int days) {
    return '$course 的 $days 天计划';
  }

  @override
  String get planChangedSinceProposal =>
      '提出这份提案后，当前计划发生了变化，因此没有创建任何内容。请让导师重新提出计划。';

  @override
  String get rescheduleChangedSinceProposal =>
      '提出改期后，这节课发生了变化，因此没有移动。请让导师重新提出改期。';

  @override
  String get planChangedSinceChangeProposal =>
      '提出此建议后，当前计划已发生变化，因此没有做任何修改。请让导师重新提出这项更改。';

  @override
  String get cancelChangedSinceProposal => '提出取消后，这节课已发生变化，因此没有取消。请让导师重新提出取消。';

  @override
  String get cancelLessonActionTitle => '取消课程';

  @override
  String get changePlanActionTitle => '修改学习计划';

  @override
  String changePlanPaceDetail(int minutes) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: '每天 $minutes 分钟',
    );
    return '$_temp0';
  }

  @override
  String changePlanQuestionsDetail(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '每天 $count 道题',
    );
    return '$_temp0';
  }

  @override
  String changePlanExtendDetail(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '延长 $days 天',
    );
    return '$_temp0';
  }

  @override
  String changePlanCatchUpDetail(int minutes, String spread) {
    String _temp0 = intl.Intl.pluralLogic(
      minutes,
      locale: localeName,
      other: '落下的 $minutes 分钟',
    );
    String _temp1 = intl.Intl.selectLogic(spread, {
      'all': '分摊到剩余的所有日子',
      'other': '分摊到接下来 3 天',
    });
    return '$_temp0，$_temp1';
  }

  @override
  String changePlanSubjectHoursDetail(String subject, int hours) {
    String _temp0 = intl.Intl.pluralLogic(
      hours,
      locale: localeName,
      other: '每天 $hours 小时',
    );
    return '$subject：$_temp0';
  }

  @override
  String get addSubjectActionTitle => '将科目加入计划';

  @override
  String addSubjectActionDetail(String subject, int days, int hours) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days 天',
    );
    String _temp1 = intl.Intl.pluralLogic(
      hours,
      locale: localeName,
      other: '每天 $hours 小时',
    );
    return '$subject：$_temp0，$_temp1';
  }

  @override
  String restDayCancelsLessonsDetail(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '将取消 $count 节已预约的课程',
    );
    return '$_temp0';
  }

  @override
  String reminderActionDetail(String type, String time) {
    String _temp0 = intl.Intl.selectLogic(type, {
      'bedtime': '就寝',
      'break': '休息一下',
      'other': '检查学习节奏',
    });
    return '$time $_temp0';
  }

  @override
  String reminderOffActionDetail(String type) {
    String _temp0 = intl.Intl.selectLogic(type, {
      'bedtime': '关闭就寝提醒',
      'break': '关闭休息提醒',
      'other': '关闭节奏提醒',
    });
    return '$_temp0';
  }

  @override
  String get switchProviderActionTitle => '切换 AI 服务商';

  @override
  String get switchFocusActionTitle => '更改学习重点';

  @override
  String get clearFocusActionDetail => '清除当前重点';

  @override
  String get changeRoadmapActionTitle => '修改路线图';

  @override
  String milestoneDoneActionDetail(String title) {
    return '标记为已完成：$title';
  }

  @override
  String milestoneReopenActionDetail(String title) {
    return '重新打开：$title';
  }

  @override
  String get pendingActionReviewHint =>
      '这项更改可能已经生效，但未能确认。请检查一下。忽略只会隐藏此提示，不会撤销任何更改。';

  @override
  String get actionNeeded => '需要处理';

  @override
  String get somethingWentWrong => '出了点问题';

  @override
  String get openPlanner => '打开学习计划';

  @override
  String get studyPlanOverview => '学习计划概览';

  @override
  String moreLessonsCount(int count) {
    return '还有 $count 项…';
  }

  @override
  String get badgeFirstStepName => '第一步';

  @override
  String get badgeFirstStepDesc => '回答了第一道题！';

  @override
  String get badgeAccuracyGoldName => '正确率金奖';

  @override
  String get badgeAccuracyGoldDesc => '正确率达到 90% 以上！';

  @override
  String get badgeDailyScholarName => '每日学者';

  @override
  String get badgeDailyScholarDesc => '今天坚持学习了！';

  @override
  String get badgeDedicatedLearnerName => '勤学不倦';

  @override
  String get badgeDedicatedLearnerDesc => '累计学习超过 10 小时！';

  @override
  String get badgeWeeklyWarriorName => '一周勇士';

  @override
  String get badgeWeeklyWarriorDesc => '连续活跃了一整周！';

  @override
  String get notifChannelGeneral => 'StudyKing 通知';

  @override
  String get notifChannelGeneralDesc => 'StudyKing 的一般通知';

  @override
  String get notifChannelRevision => '复习提醒';

  @override
  String get notifChannelWellbeing => '身心健康提醒';

  @override
  String get notifChannelPlanning => '计划建议';

  @override
  String get notifChannelLessons => '课程通知';

  @override
  String get notifChannelMastery => '掌握度提醒';

  @override
  String get notifChannelBadges => '徽章通知';

  @override
  String get notifChannelDailyReminder => '每日学习提醒';

  @override
  String get notifChannelDailyReminderDesc => '每天提醒你学习';

  @override
  String get notifTitleTimeToReview => '该复习了！';

  @override
  String get notifTitleTakeBreak => '休息一下';

  @override
  String notifBodyOverwork(String hours) {
    String _temp0 = intl.Intl.selectLogic(hours, {'other': '$hours 小时'});
    return '你今天已经学习了 $_temp0。记得休息！';
  }

  @override
  String get notifTitlePlanAdjustment => '计划调整';

  @override
  String notifBodyPlanAdjustment(int days) {
    return '你已经有 $days 天执行率偏低。要调整计划吗？';
  }

  @override
  String get notifTitleUpcomingLesson => '即将上课';

  @override
  String get notifTitleTopicsNeedAttention => '有主题需要关注';

  @override
  String notifBodyLowMastery(String topics) {
    return '掌握度偏低：$topics';
  }

  @override
  String get notifTitleBadgeUnlocked => '徽章已解锁！';

  @override
  String get recommendAccuracyBelow60 => '你的总体正确率低于 60%，请重点复习基础概念。';

  @override
  String get recommendReviewBasics => '先复习基础主题再继续';

  @override
  String get recommendAccuracyExcellent => '进步很大！可以学习进阶主题了。';

  @override
  String get recommendChallengingQuestions => '试试有挑战性的练习题';

  @override
  String get recommendConsistency => '你总共学习不到 1 小时。持之以恒才是关键！';

  @override
  String get recommendSetDailyGoal => '设定每天学习 30 分钟的目标';

  @override
  String get recommendNoActivity => '这周没有学习活动，重新开始吧！';

  @override
  String get recommendQuickReview => '从 15 分钟的快速复习开始';

  @override
  String recommendWeakTopics(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '你有 $count 个主题需要提高，请重点加强。',
    );
    return '$_temp0';
  }

  @override
  String get recommendAiTutor => '和 AI 家教一起复习薄弱主题';

  @override
  String nudgeOverwork(String hours) {
    return '你今天已经学习了 $hours 小时，休息一下吧！';
  }

  @override
  String nudgeRevision(int days, String topic) {
    return '距离你上次练习“$topic”已经 $days 天了，该复习了！';
  }

  @override
  String nudgePlanAdjustment(int days) {
    return '你已经有 $days 天计划执行率偏低。要调整学习计划吗？';
  }

  @override
  String get planReasonRequiredDependent => '后续主题需要先掌握它';

  @override
  String get planReasonWeakPerformance => '表现较弱';

  @override
  String get planReasonHighForgettingRisk => '遗忘风险高';

  @override
  String get planReasonNewSyllabusTopic => '大纲中的新主题';

  @override
  String get planReasonPartOfGoal => '属于大纲目标';

  @override
  String get planFocusGeneralReview => '综合复习';

  @override
  String get planFocusWeakAreas => '专攻薄弱环节';

  @override
  String get planFocusPracticeReview => '练习与复习';

  @override
  String get planFocusRestAndReview => '休息与复习';

  @override
  String get adapSuggestionFundamentals => '先复习基本概念';

  @override
  String get adapSuggestionMorePractice => '建议多做练习题';

  @override
  String get adapSuggestionAdvancedTopics => '可以学习进阶主题';

  @override
  String get badgeCenturyClubName => '百题俱乐部';

  @override
  String get badgeCenturyClubDesc => '回答了 100 多道题！';

  @override
  String nudgeWeeklyDigest(
    int weeklyActivity,
    int accuracy,
    String totalHours,
    int weakCount,
    int badgeCount,
  ) {
    return '每周摘要：答题 $weeklyActivity 道，正确率 $accuracy%，学习 $totalHours 小时，薄弱环节 $weakCount 个，获得徽章 $badgeCount 枚。';
  }

  @override
  String get weeklyDigestTitle => '每周摘要';

  @override
  String get weeklyDigest => '每周摘要';

  @override
  String get weeklyDigestDescription => '每周汇总你的学习时间、正确率、薄弱环节和徽章。';

  @override
  String get foregroundDeliveryNotice =>
      '提醒和摘要只在 StudyKing 打开时运行，下次启动时会补发。只有每日提醒和课程闹钟会交给系统安排，因此应用关闭时仍会响起。';

  @override
  String notificationTimeToReviewBody(int days, String topic) {
    return '距离你上次练习“$topic”已经 $days 天了。';
  }

  @override
  String notificationUpcomingLessonBody(String lesson, String time) {
    return '你的课程“$lesson”将在 $time 开始';
  }

  @override
  String notificationBadgeUnlockedBody(String badge, String description) {
    return '你获得了“$badge”徽章：$description';
  }

  @override
  String get notifChannelRevisionDesc => '提醒你复习需要练习的主题';

  @override
  String get notifChannelWellbeingDesc => '关于学习与生活平衡、过度学习的提醒';

  @override
  String get notifChannelPlanningDesc => '关于调整学习计划的建议';

  @override
  String get notifChannelLessonsDesc => '关于即将开始的课程的通知';

  @override
  String get notifChannelMasteryDesc => '关于主题掌握度偏低和薄弱环节的提醒';

  @override
  String get notifChannelBadgesDesc => '关于获得徽章和成就的通知';

  @override
  String get notifChannelMentor => '导师消息';

  @override
  String get notifChannelMentorDesc => '导师主动发来的问候和提醒';

  @override
  String lessonReadyBody(String topicTitle) {
    return '$topicTitle 的课程已准备好';
  }

  @override
  String get planAccuracyLow => '正确率低于 60%，需要集中练习';

  @override
  String get planReviewOverdue => '复习已逾期，遗忘风险高';

  @override
  String get planStreakLow => '连续天数较少，需要坚持';

  @override
  String get planPrerequisite => '后续主题的先修内容，必须先掌握';

  @override
  String planBlocksDownstream(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '影响后续 $count 个主题',
    );
    return '$_temp0';
  }

  @override
  String get planRequiredForDependent => '后续主题需要先掌握它';

  @override
  String get planWeakPerformance => '表现较弱';

  @override
  String get planHighForgettingRisk => '遗忘风险高';

  @override
  String get planNewSyllabusTopic => '大纲中的新主题';

  @override
  String get planPartOfSyllabusGoal => '属于大纲目标';

  @override
  String get planHighMastery => '掌握度高，可以进阶';

  @override
  String get planGoodProgress => '进展良好，继续坚持';

  @override
  String get planDeveloping => '进阶中，需要更多练习';

  @override
  String get planAtRisk => '有风险，复习已逾期';

  @override
  String get planNeedsAttention => '需要关注，重点巩固基础';

  @override
  String get planRestAndReview => '休息与复习';

  @override
  String get planGeneralReview => '综合复习';

  @override
  String get planPracticeAndReview => '练习与复习';

  @override
  String adherenceLowDaysAdjust(int days) {
    return '你已连续 $days 天执行率偏低。可以考虑调整学习计划，或与导师聊聊。';
  }

  @override
  String adherenceLowDaysRegenerate(int days) {
    return '你已连续 $days 天执行率偏低。要按调整后的目标重新生成计划吗？';
  }

  @override
  String get shareSessionsText => '学习记录';

  @override
  String get summary => '摘要';

  @override
  String get noLimit => '无上限';

  @override
  String get focusTimerDescription => '开始一次专注学习';

  @override
  String get dailyStudyCap => '每日学习上限';

  @override
  String get tokenUsageSummary => 'Token 用量汇总';

  @override
  String get totalTokens => 'Token 总数';

  @override
  String get totalCost => '总费用';

  @override
  String get failed => '失败';

  @override
  String get llmStatusQueued => '排队中';

  @override
  String get llmStatusCancelled => '已取消';

  @override
  String get subjectIdHint => '例如：sub_physics';

  @override
  String adherenceLowToday(int actualMinutes, int plannedMinutes) {
    return '今天学习了 $actualMinutes 分钟，计划为 $plannedMinutes 分钟。可以考虑重新分配剩余任务。';
  }

  @override
  String adherencePartialToday(int actualMinutes, int plannedMinutes) {
    return '今天学习了 $actualMinutes 分钟，计划为 $plannedMinutes 分钟。试着把剩下的主题补上。';
  }

  @override
  String adherenceExceededToday(int actualMinutes, int plannedMinutes) {
    return '做得好！你学习了 $actualMinutes 分钟，计划为 $plannedMinutes 分钟。';
  }

  @override
  String overtimeLabel(int minutes) {
    return '+$minutes分';
  }

  @override
  String get correctAnswerKeywords => '正确,对,是的,懂了,明白了,我知道了,有道理,没错,就是这样';

  @override
  String get incorrectAnswerKeywords => '错,不正确,不确定,困惑,不知道,不明白,不,搞错了,错误';

  @override
  String get exerciseKeywords => '练习,习题,题目,问题,测验,考考我,挑战,例子';

  @override
  String get timeConflict => '与已安排的课程时间冲突';

  @override
  String get lessonTimeInPast => '该时间已经过去，请选择更晚的时间。';

  @override
  String get planGeneratedSuccessfully => '计划已生成';

  @override
  String get syllabusPlanGenerated => '已根据大纲生成计划';

  @override
  String get failedToGenerateSyllabusPlan => '根据大纲生成计划失败';

  @override
  String get failedToCreateRoadmap => '创建路线图失败';

  @override
  String get failedToUpdateMilestone => '更新里程碑失败';

  @override
  String roadmapCreated(String goal) {
    return '路线图“$goal”已创建！';
  }

  @override
  String get roadmapDeleted => '路线图已删除';

  @override
  String get roadmapDeleteConfirm => '要删除这份路线图吗？';

  @override
  String get roadmapUpdated => '路线图已更新';

  @override
  String get milestoneUpdated => '里程碑已更新';

  @override
  String get roadmapDaysRange => '请输入 1 到 365 之间的天数。';

  @override
  String get enterValidNumber => '请输入有效的数字';

  @override
  String get actionAccepted => '已接受操作';

  @override
  String get failedToExecuteAction => '操作失败：缺少参数';

  @override
  String get failedToAcceptAction => '接受操作失败';

  @override
  String get failedToDismissAction => '忽略操作失败';

  @override
  String get lessonScheduled => '课程已安排';

  @override
  String get failedToScheduleLesson => '安排课程失败';

  @override
  String get planRegeneratedFromAdherence => '已根据你的执行情况重新生成计划';

  @override
  String get failedToRegeneratePlan => '重新生成计划失败';

  @override
  String get missedWorkloadRedistributed => '落下的任务已分配到接下来 3 天';

  @override
  String get failedToRedistributeWorkload => '重新分配任务失败';

  @override
  String get nothingToRedistribute => '没有需要重新分配的任务';

  @override
  String get studyPace => '学习节奏';

  @override
  String get planAdjusted => '学习节奏已调整';

  @override
  String get failedToAdjustPlan => '调整学习节奏失败';

  @override
  String get failedToAddSubjectToPlan => '将科目加入学习计划失败';

  @override
  String get progressOverview => '进度概览';

  @override
  String get todaysProgress => '今日进度';

  @override
  String get weekly => '每周';

  @override
  String get actual => '实际';

  @override
  String get planned => '计划';

  @override
  String get noStudyPlanYet => '还没有学习计划';

  @override
  String get calendar => '日历';

  @override
  String get calendarRestDay => '休息日';

  @override
  String get calendarMilestoneDeadline => '里程碑截止日期';

  @override
  String get redistribute => '重新分配';

  @override
  String get redistributeConfirm => '要重新分配落下的任务吗？这会改变你接下来的日程。';

  @override
  String topicCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个主题',
    );
    return '$_temp0';
  }

  @override
  String syllabusTopics(int count) {
    return '主题：$count 个大纲主题';
  }

  @override
  String get masteryRequirement => '所有里程碑主题的掌握度 >= 80%';

  @override
  String noTopicsFoundForSubject(String subjectId) {
    return '没有找到科目 $subjectId 的主题';
  }

  @override
  String failedToResolveSyllabus(String error) {
    return '解析大纲失败：$error';
  }

  @override
  String failedToGetQuestionsForTopic(String error) {
    return '获取该主题的题目失败：$error';
  }

  @override
  String failedToGetQuestionsForTopics(String error) {
    return '获取这些主题的题目失败：$error';
  }

  @override
  String filePickerError(String error) {
    return '文件选择出错：$error';
  }

  @override
  String get urlFetchSuccess => '已获取 URL 内容';

  @override
  String urlFetchFailed(String error) {
    return '获取 URL 失败：$error';
  }

  @override
  String urlFetchError(String error) {
    return '获取 URL 出错：$error';
  }

  @override
  String get file => '文件';

  @override
  String get fetchAndScrape => '获取网页内容';

  @override
  String minutesShort(int minutes) {
    return '$minutes分';
  }

  @override
  String hoursAbbreviation(String hours) {
    return '$hours小时';
  }

  @override
  String get hoursUnit => '小时';

  @override
  String tokensLabel(String count) {
    return '$count 个 token';
  }

  @override
  String usageRecordFormat(String date, String cost, String costPerToken) {
    return '$date：$cost，每 token 费用：$costPerToken';
  }

  @override
  String usageSummary(String totalCost, String totalTokens, String avgCost) {
    return '用量：$totalTokens 个 token，共 $totalCost，平均每 1k token $avgCost';
  }

  @override
  String get tapToExpand => '点按展开';

  @override
  String get tapToCollapse => '点按收起';

  @override
  String get sendHint => '按 Enter 发送，Ctrl+Enter 换行';

  @override
  String get shareProgressReport => 'StudyKing 进度报告';

  @override
  String get shareSessionHistory => 'StudyKing 学习历史';

  @override
  String get shareInstrumentationData => 'StudyKing 分析数据';

  @override
  String get instrumentationDashboard => '=== 分析面板 ===';

  @override
  String instrumentationGenerated(String date) {
    return '生成日期：$date';
  }

  @override
  String get instrumentationPlanAdherence => '--- 计划执行率 ---';

  @override
  String get instrumentationMasteryImprovement => '--- 掌握度提升 ---';

  @override
  String get partialLabel => '部分';

  @override
  String get localeEn => 'English';

  @override
  String get localeEs => 'Español';

  @override
  String get localeZh => '简体中文';

  @override
  String get localeDe => 'Deutsch';

  @override
  String get welcomeToStudyKing => '欢迎使用 StudyKing';

  @override
  String get onboardingDescription =>
      '你的 AI 原生学习伙伴。StudyKing 用智能计划、自适应练习和 AI 辅导，帮你学好任何科目。';

  @override
  String get onboardingSubjectsDesc => '添加并整理你的科目和主题';

  @override
  String get onboardingPracticeDesc => '用自适应题目和间隔重复来练习';

  @override
  String get onboardingMentorDesc => '获得个性化的学习建议和提醒';

  @override
  String get onboardingFocusDesc => '带计时器的快速练习区：做题并记录专注时间';

  @override
  String get onboardingSettingsDesc => '配置 API 密钥、外观和偏好';

  @override
  String get dontShowAgain => '不再显示';

  @override
  String get needApiKeyNotice => '注意：AI 功能需要 API 密钥。请在“设置”中配置。';

  @override
  String get getStarted => '开始使用';

  @override
  String get apiKeyNeeded => 'StudyKing 需要 API 密钥才能使用 AI 功能。现在就配置一个吧。';

  @override
  String get configureNow => '现在配置';

  @override
  String get dataStorageNotice => '本地数据存储';

  @override
  String get dataStorageDescription =>
      'StudyKing 将所有数据保存在这台设备上。为避免数据丢失，请使用“设置”中的备份与恢复功能（设置 > 备份与恢复）。';

  @override
  String get toggleVisibility => '切换显示';

  @override
  String get moreOptions => '更多选项';

  @override
  String get iUnderstand => '我明白了';

  @override
  String get tutorNeedsSubject => '使用 AI 家教之前，请先创建科目和学习计划。家教需要主题背景，才能提供有效的课程。';

  @override
  String get aiTaskMonitor => 'AI 任务监视器';

  @override
  String get viewActiveAiTasks => '查看进行中的 AI 推理任务和 token 用量';

  @override
  String get noActiveAiTasks => '没有进行中的 AI 任务';

  @override
  String get addSubjectFirst => '先添加一个科目，再开始练习';

  @override
  String get failedToLoadSubjects => '加载科目失败';

  @override
  String get loadingSubjects => '正在加载科目…';

  @override
  String insufficientAttemptsForWeakAreas(String subjectName, int minAttempts) {
    return '$subjectName 至少需要作答 $minAttempts 道题，才能找出薄弱环节';
  }

  @override
  String get endLessonConfirmation => '要结束课程吗？你的进度会保存。';

  @override
  String get continueLesson => '继续课程';

  @override
  String get backNavigationConfirm => '结束课程并保存进度？';

  @override
  String get discardAndExit => '放弃并退出';

  @override
  String get saveAndExit => '保存并退出';

  @override
  String get lessonSavedMessage => '你的课程已保存。';

  @override
  String get cancelLessonConfirmation => '确定要取消这节课吗？';

  @override
  String get orphanedSessionFound => '发现未完成的课程';

  @override
  String orphanedSessionMessage(String topicTitle, String time) {
    return '发现一节未完成的课程：“$topicTitle”，时间为 $time。你想怎么处理？';
  }

  @override
  String sessionProgressLabel(int current, int total) {
    return '练习进度：$current / $total';
  }

  @override
  String examProgressLabel(int current, int total) {
    return '考试进度：$current / $total';
  }

  @override
  String get decreaseDuration => '缩短时长';

  @override
  String get increaseDuration => '延长时长';

  @override
  String nudgeOverworkMinutes(int minutes, int cap) {
    return '你今天已经学习了 $minutes 分钟，超过了每日上限 $cap 分钟。休息一下吧！';
  }

  @override
  String nudgeLateNight(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '我注意到你有 $count 次深夜学习。要记得，好好休息才能学得更好！',
    );
    return '$_temp0';
  }

  @override
  String nudgeRevisionNeeded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '你有 $count 道题快到复习日期了，该复习了！',
    );
    return '$_temp0';
  }

  @override
  String nudgeStreakDays(int count) {
    return '恭喜你连续学习 $count 天！继续保持！';
  }

  @override
  String get nudgeInactive48h => '距离你上次学习已经超过 48 小时了。一切都还好吗？要安排一次简短的复习吗？';

  @override
  String nudgeInactive7d(int days) {
    return '已经 $days 天了。从一次简短的复习重新开始吧！';
  }

  @override
  String nudgeInactive14d(int days) {
    return '欢迎回来！已经 $days 天了。我们来计划一下怎么重新开始。';
  }

  @override
  String nudgeInactive30d(int days) {
    return '距离你上次学习已经 $days 天了。需要我帮你制定一份专属的回归计划吗？';
  }

  @override
  String welcomeBackDays(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days 天',
    );
    return '欢迎回来！你离开了 $_temp0。';
  }

  @override
  String welcomeBackExtendedDays(int days) {
    return '欢迎回来！已经 $days 天了——让我们从一次简短、专注的学习开始吧。';
  }

  @override
  String get absenceDetectedTitle => '检测到学习中断';

  @override
  String absenceDetectedBody(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days 天',
    );
    return '你已经 $_temp0没有使用 StudyKing 了。你想怎么继续？';
  }

  @override
  String extendPlan(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days 天',
    );
    return '将学习计划延长 $_temp0';
  }

  @override
  String get missedLessonLabel => '已错过';

  @override
  String get staleSessionLabel => '未完成';

  @override
  String get catchUp => '补课';

  @override
  String get catchUpTitle => '你想怎么补上进度？';

  @override
  String get catchUpApply => '应用';

  @override
  String catchUpDescription(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days 天',
    );
    return '你离开了 $_temp0。选择一种补课方式：';
  }

  @override
  String get catchUpRedistribute => '分配到剩余的日子里';

  @override
  String get catchUpRedistributeHint => '将落下的任务分摊到剩余的日子里，结束日期不变。';

  @override
  String catchUpExtend(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days 天',
    );
    return '将计划延长 $_temp0';
  }

  @override
  String get catchUpRegenerateHint => '从今天起生成新计划，替换当前的日程。';

  @override
  String catchUpExtendHint(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '在计划末尾增加 $days 天',
      one: '在计划末尾增加 1 天',
    );
    return '$_temp0来完成落下的任务。';
  }

  @override
  String planExtended(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: '$days 天',
    );
    return '学习计划已延长 $_temp0';
  }

  @override
  String get failedToExtendPlan => '延长学习计划失败';

  @override
  String get failedToCatchUp => '处理补课方式失败';

  @override
  String get missedDismissed => '已忽略错过的课程';

  @override
  String get failedToDismissMissed => '忽略错过的课程失败';

  @override
  String get dismissAllMissed => '忽略所有错过的课程';

  @override
  String get dismissAllMissedConfirm => '忽略所有错过的课程？它们将被标记为已取消，且无法撤销。';

  @override
  String get dismissSession => '忽略这次学习';

  @override
  String get dismissStaleSessionConfirmation => '确定要忽略这次学习吗？它会按目前已学习的时间标记为完成。';

  @override
  String get keepSession => '保留';

  @override
  String missedLessonsCount(int count) {
    return '错过的课程（$count）';
  }

  @override
  String mentorScheduleConflict(String time, String freeSlot) {
    return '建议的时间（$time）与现有课程冲突。推荐的空档：$freeSlot。要安排在这个时间吗？';
  }

  @override
  String mentorScheduleSuccess(String topic, String time, int duration) {
    return '“$topic”的课程已安排在 $time（$duration 分钟）。你可以随时查看或改期。';
  }

  @override
  String get mentorScheduleFail => '无法安排这节课。请重试，或查看你的学习计划。';

  @override
  String mentorScheduleFailWithReason(String reason) {
    return '无法安排这节课：$reason';
  }

  @override
  String mentorScheduleCapExceeded(int cap, int planned) {
    return '无法预约这节课：它会超过你每天 $cap 分钟的学习上限（当天已计划 $planned 分钟）。试试更短的课程，或换一天。';
  }

  @override
  String get mentorSchedulePickTopic => '这节课的主题';

  @override
  String mentorScheduleTopicNotFound(String topic) {
    return '找不到名为“$topic”的主题，所以我没有预约任何内容。请选择一个现有主题再试。';
  }

  @override
  String toolScheduleLessonResult(String topicTitle) {
    return '课程已安排：$topicTitle';
  }

  @override
  String get toolScheduleLessonFail => '安排课程失败';

  @override
  String get toolScheduleLessonInvalidTime =>
      'scheduledTime 无效。请提供 ISO 8601 日期时间字符串（例如 2025-01-31T14:00:00Z）。';

  @override
  String get toolScheduleLessonPastTime =>
      'scheduledTime 必须是将来的时间，并包含具体时刻。请提供将来的 ISO 8601 日期时间（例如 2025-01-31T14:00:00Z）。';

  @override
  String toolScheduleRestDayResult(String date) {
    return '已将 $date 设为休息日';
  }

  @override
  String get toolScheduleRestDayFail => '安排休息日失败';

  @override
  String get toolScheduleRestDayInvalidDate =>
      '日期无效。请提供 ISO 8601 日期字符串（例如 2025-01-31）。';

  @override
  String toolScheduleRestDayResultWithLessons(String date, int count) {
    final intl.NumberFormat countNumberFormat =
        intl.NumberFormat.decimalPattern(localeName);
    final String countString = countNumberFormat.format(count);

    return '已将 $date 设为休息日；已取消 $countString 节课程。';
  }

  @override
  String get toolScheduleRestDayLessonsUnreadable => '无法检查当天预订的课程，因此未进行任何更改。';

  @override
  String get toolWellbeingReminderInvalidType =>
      '提醒类型无效。请使用以下之一：bedtime、break、pacing。';

  @override
  String get toolWellbeingReminderInvalidTime =>
      '时间无效。请提供 HH:MM 格式的时间（例如 22:00）。';

  @override
  String toolWellbeingReminderResult(String reminderType, String time) {
    return '我已设置 $time 的 $reminderType 提醒。到时间会轻轻提醒你。';
  }

  @override
  String toolWellbeingReminderDisabled(String reminderType) {
    return '我已关闭 $reminderType 提醒。';
  }

  @override
  String get toolWellbeingReminderFail => '设置健康提醒失败，请重试。';

  @override
  String toolCreatePlanResult(String course, int days) {
    return '已为 $course 创建 $days 天的计划';
  }

  @override
  String get toolCreatePlanFail => '创建计划失败';

  @override
  String get toolModifyPlanInvalidAction =>
      '修改操作无效。支持的操作有：adjust_pace、extend、redistribute、change_targets。';

  @override
  String get toolModifyPlanError => '修改计划失败，请重试。';

  @override
  String get toolModifyPlanNoPlan => '没有找到进行中的计划，请先创建一个。';

  @override
  String toolModifyPlanMissingParam(String param) {
    return '缺少必要参数：$param。';
  }

  @override
  String toolModifyPlanPaceAdjusted(int minutes) {
    return '计划节奏已调整为每天 $minutes 分钟。';
  }

  @override
  String toolModifyPlanExtended(int added, int total) {
    return '计划已延长 $added 天。新的总时长：$total 天。';
  }

  @override
  String toolModifyPlanRedistributed(int minutes, String strategy) {
    return '已用 $strategy 方式重新分配落下的 $minutes 分钟任务。';
  }

  @override
  String get toolModifyPlanTargetsChanged => '每日目标已更新。';

  @override
  String toolModifyPlanSyllabusTargetChanged(String subject, int hours) {
    return '$subject 的每日学习时长已更新为 $hours。';
  }

  @override
  String toolModifyPlanNoSyllabusGoal(String subjectId) {
    return '当前计划中没有科目“$subjectId”的大纲目标。';
  }

  @override
  String toolUpdateRoadmapMissingParam(String param) {
    return '缺少必需参数：$param。';
  }

  @override
  String get toolUpdateRoadmapNothingToChange =>
      '没有可更改的内容：请提供目标和天数，或 milestoneId 和 milestoneCompleted。';

  @override
  String get toolUpdateRoadmapError => '无法更新路线图，请重试。';

  @override
  String get toolUpdateRoadmapNoRoadmap => '未找到路线图。';

  @override
  String get toolUpdateRoadmapNoMilestone => '未找到路线图或里程碑。';

  @override
  String toolUpdateRoadmapUpdated(String goal) {
    return '路线图“$goal”已更新。';
  }

  @override
  String get mentorRescheduleNotFound => '找不到要改期的课程，它可能已被移除或已完成。';

  @override
  String mentorRescheduleNoFreeSlot(String topic) {
    return '找不到可以改期“$topic”的空档。请在学习计划中查看你的空闲时间。';
  }

  @override
  String get mentorRescheduleFail => '无法重新安排该课程。请重试或查看你的学习计划。';

  @override
  String mentorReschedulePending(String topic, String time) {
    return '建议将“$topic”改到 $time，正在等待确认。';
  }

  @override
  String mentorPlanDaysPrompt(int days) {
    return '我可以帮你创建学习计划。要我制定一份 $days 天的学习路线图吗？请确认，并告诉我你想专注的科目或目标。';
  }

  @override
  String get lessonPlanSystemPrompt => '你是一位编写教案的课程设计师。只用有效的 JSON 回答。';

  @override
  String lessonPlanUserPrompt(
    String subjectId,
    String topicTitle,
    int durationMinutes,
  ) {
    return '你是一位精通 $subjectId 的 AI 家教。请为主题“$topicTitle”编写一份结构化的教案。\n\n课程时长应为 $durationMinutes 分钟。\n\n返回一个 JSON 对象，键为 \"goals\"、\"sections\"、\"checkpoints\" 和 \"estimatedDifficulty\"。';
  }

  @override
  String tutorSystemPrompt(String subjectId, String topicTitle) {
    return '你是 $subjectId 的 AI 家教，正在讲授“$topicTitle”。语气要自然、亲切，并富有教育意义。';
  }

  @override
  String tutorInstructionPrompt(String timeContext, String paceContext) {
    return '准则：\n- $timeContext\n- $paceContext\n- 一步一步讲解概念\n- 根据学生的水平调整\n- 始终鼓励学生\n- 如果学生答对，就加快；如果学生吃力，就简化\n- 留意课程时间，把握好进度\n- 用提问来检查理解\n- 绝不直接给出答案，而是引导学生\n- 在对话中自然地穿插练习\n- 学生答对时，给出具体的表扬\n- 学生答错时，说明原因，并引导到正确的思路\n- 书写数学表达式时使用 LaTeX：行内公式用 \$...\$，独立公式用 \$\$...\$\$';
  }

  @override
  String get summarySystemPrompt => '你是一位编写课程笔记的家教。';

  @override
  String summaryUserPrompt(
    String topicTitle,
    int exerciseCount,
    int correctCount,
    int confidencePercent,
    String adaptivePace,
  ) {
    return '请总结这节关于“$topicTitle”的课程内容。\n包括：\n1. 讲解过的关键概念\n2. 回答过的问题（$exerciseCount 道练习，答对 $correctCount 道）\n3. 学生表现出的理解程度（把握度：$confidencePercent%）\n4. 采用的自适应节奏（${adaptivePace}x）\n5. 对下一节课的建议\n\n请保持简洁、有建设性。';
  }

  @override
  String get recapSystemPrompt => '你是一位家教，正在编写结构化的课后回顾，记录这节课的情况。';

  @override
  String recapUserPrompt(
    String topicTitle,
    int exerciseCount,
    int correctCount,
    int confidencePercent,
    String conversation,
  ) {
    return '请为这节关于“$topicTitle”的辅导课编写一份结构化回顾。\n学生回答了 $exerciseCount 道练习，答对 $correctCount 道（把握度 $confidencePercent%）。\n\n对话记录：\n$conversation\n\n只用一个 JSON 对象回答（不要用 markdown 代码块），并使用以下这些键：\n- \"topicsCovered\"：短字符串数组（讲过的概念）\n- \"struggles\"：短字符串数组（观察到的误解或困难）\n- \"homework\"：短字符串数组（布置的练习或作业）\n- \"summary\"：用 2-4 句话叙述这节课的情况';
  }

  @override
  String get lessonRecapTitle => '这节课的情况';

  @override
  String get recapTopicsCovered => '讲过的主题';

  @override
  String get recapStruggles => '困难与误解';

  @override
  String get recapHomework => '作业与练习';

  @override
  String get recapPracticeCta => '练习这个主题';

  @override
  String get recapSummary => '总结';

  @override
  String get recapAccuracy => '正确率';

  @override
  String get recapParticipation => '参与度';

  @override
  String get recapConfidence => '把握度';

  @override
  String get recapNotAvailable => '这节课还没有回顾。';

  @override
  String get recapUnavailable => '无法加载课程回顾。';

  @override
  String languageInstruction(String localeName) {
    return '重要：请使用与学生相同的语言回答（locale：$localeName）。除非学生使用英语，否则不要用英语。';
  }

  @override
  String get evaluationSystemPrompt => '你是一位专业的学业评估员。只返回有效的 JSON。';

  @override
  String get evaluatorSystemPrompt =>
      '你是一位专业的学业评估员。请评估学生的答案，并返回一个 JSON 对象，包含：score（0.0-1.0）、explanation、partialCredit（可选）、conceptBreakdown（可选，concept->score 的映射）。要公平并鼓励学生。对部分正确的答案酌情给分。';

  @override
  String get classifySystemPrompt => '你是一个内容分类器。只用用户要求的 JSON 选择对象回答。';

  @override
  String classifyUserPrompt(String topics, String content) {
    return '请将以下内容归入这些主题之一：\n$topics\n\n内容：\n$content\n\n用一个 JSON 对象回答：type 必须是 \"choice\"，choice 必须是上面的键之一或 \"unsure\"，confidence 是 0 到 1 之间的数字，probabilities 是一个对象，包含每个键及其对应的 0 到 1 之间的数字，总和为 1。请使用键，绝不要使用主题标题。如果没有明确匹配的主题，选择 \"unsure\"。不要解释。';
  }

  @override
  String get summarizeSystemPrompt => '你是一个摘要助手。请提供简洁的摘要。';

  @override
  String summarizeUserPrompt(String content) {
    return '请用 3-5 个简洁的句子总结以下内容。\n\n内容：\n$content\n\n只提供摘要文本。';
  }

  @override
  String get generateQuestionSystemPrompt => '你是一个题目生成器。只返回有效的 JSON 数组。';

  @override
  String generateQuestionUserPrompt(String content) {
    return '请分析以下内容，并提取其中已有的题目。\n另外根据内容生成 3-5 道新的练习题。\n只返回一个由题目对象组成的 JSON 数组。\n每个对象必须包含：\"text\"（题目）、\"type\"（以下之一：\"singleChoice\"、\"multiChoice\"、\"typedAnswer\"、\"mathExpression\"、\"essay\"）、\"options\"（答案字符串列表，singleChoice 和 multiChoice 必填）、\"correctAnswer\"（正确选项的文本）、\"explanation\"（简短讲解）。\n对于 multiChoice 题目，correctAnswer 应为第一个正确选项，并包含一个 \"acceptableAnswers\" 数组，列出所有正确选项。\n对于 typedAnswer 和 mathExpression，options 为空列表，correctAnswer 为预期答案。\n\n内容：\n$content';
  }

  @override
  String get aiDefaultSystemPrompt =>
      '你是一位乐于助人的 AI 学习助手，名叫 StudyKing。回答要简洁并有教育意义。';

  @override
  String get transcribeSystemPrompt => '你是一个转写助手。请准确转写音频/视频内容。';

  @override
  String transcribeUserPrompt(String content) {
    return '请转写以下音频/视频内容。\n只返回转写的文本。保留原本的语言和格式。\n\n内容：$content';
  }

  @override
  String get ocrSystemPrompt => '你是一个 OCR 助手。请准确提取图片中的文字。';

  @override
  String ocrUserPrompt(String content) {
    return '请提取这张图片中所有可见的文字。\n只返回提取的文字，并尽可能保留原有格式。\n如果没有可见的文字，请返回空字符串。\n\n图片内容（base64 或引用）：$content';
  }

  @override
  String get modelNotConfigured => '尚未配置 AI 模型。生成题目之前，请前往“设置”选择模型服务商。';

  @override
  String get uploadTopicsUnavailable =>
      '无法读取此科目的主题，因此未上传任何内容。请重试，或仅保存资料而不进行分析。';

  @override
  String get generateQuestionsFromContent => '根据此内容生成题目';

  @override
  String get generateQuestionsFromContentHint => 'AI 会根据上传的资料创建练习题';

  @override
  String get uploadMaterialsToCreateQuestions => '上传资料以创建题目';

  @override
  String get noQuestionsPracticeHint => '你还没有练习题。上传学习资料即可生成题目。';

  @override
  String get uploadMaterials => '上传资料';

  @override
  String get questionsToday => '今日答题';

  @override
  String get currentStreak => '当前连续天数';

  @override
  String get dueForReview => '待复习';

  @override
  String get practiceAtLeastTen => '至少练习 10 道题，才能找出薄弱环节';

  @override
  String get uploadMaterialsToGenerateTopics => '上传资料以生成主题';

  @override
  String get confirmExitPractice => '要退出练习吗？';

  @override
  String get confirmExitPracticeBody => '本次练习的进度会保存，但你会在答完所有题目之前离开。';

  @override
  String get stay => '留下';

  @override
  String get exit => '退出';

  @override
  String get noQuestionsForSubject => '没有找到这个科目的练习题。请先上传学习资料。';

  @override
  String get confirmExitFocus => '要结束专注吗？';

  @override
  String get confirmExitFocusBody => '专注仍在进行。提前结束会保存到目前为止的进度。';

  @override
  String get endSession => '结束本次';

  @override
  String get sourceWithNoQuestions => '0 道题：根据此资料生成题目';

  @override
  String get requiredField => '必填项';

  @override
  String get gallery => '图库';

  @override
  String get requiredFieldIndicator => '*';

  @override
  String get expressionLabel => '表达式：';

  @override
  String get defaultLessonGoal => '理解这个主题';

  @override
  String get lessonPlanDefaultNotice => '我们无法为这份课程计划进行定制，因此正在使用该主题的标准计划。';

  @override
  String get sectionIntroduction => '引入';

  @override
  String get sectionMainContent => '主要内容';

  @override
  String get sectionPractice => '练习';

  @override
  String get checkpointStarted => '课程已开始';

  @override
  String get checkpointTopicCovered => '主题已讲完';

  @override
  String get checkpointPracticeCompleted => '练习已完成';

  @override
  String get sessionType => '类型';

  @override
  String get sessionTypePractice => '练习';

  @override
  String get sessionTypeFocus => '专注';

  @override
  String get sessionTypeTutoring => '辅导';

  @override
  String get sessionTypeManual => '手动';

  @override
  String get addCourseSubject => '添加课程/科目';

  @override
  String hoursPerDayAbbrev(String hours) {
    return '$hours 小时/天';
  }

  @override
  String lessonTimeStatus(String topicId, String time, String completedSuffix) {
    return '$topicId，$time$completedSuffix';
  }

  @override
  String lessonDateTime(String date, String time) {
    return '$date，$time';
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
  String get unknownError => '未知错误';

  @override
  String failedToLoadPlan(String error) {
    return '加载计划失败：$error';
  }

  @override
  String backupExportFailedWithError(String error) {
    return '导出备份失败：$error';
  }

  @override
  String get backupExportTooLarge => '未创建备份：数据超过了应用可恢复的大小。之前的备份已保留。';

  @override
  String backupPartialWarning(String boxes) {
    return '以下数据部分无法打开，将不会包含在此备份中：$boxes。仍要导出吗？';
  }

  @override
  String backupUnreadableRecordsWarning(String records) {
    return '以下记录无法读取，将不会包含在此备份中：$records。仍要导出吗？';
  }

  @override
  String backupCreatedShareFailed(String path) {
    return '备份已保存，但无法分享。文件：$path';
  }

  @override
  String invalidBackupFileWithError(String error) {
    return '无效的备份文件：$error';
  }

  @override
  String get backupBoxSubjects => '科目';

  @override
  String get backupBoxTopics => '主题';

  @override
  String get backupBoxQuestions => '题目';

  @override
  String get backupBoxSources => '资料';

  @override
  String get backupBoxLessons => '课程';

  @override
  String get backupBoxLessonBlocks => '课程模块';

  @override
  String get backupBoxSessionsTyped => '学习记录';

  @override
  String get backupBoxSessions => '学习记录（旧）';

  @override
  String get backupBoxMasteryStates => '掌握度状态';

  @override
  String get backupBoxQuestionMasteryStates => '题目掌握度';

  @override
  String get backupBoxQuestionEvaluations => '题目评估';

  @override
  String get backupBoxLearningPlans => '学习计划';

  @override
  String get backupBoxPlanAdherence => '计划执行率';

  @override
  String get backupBoxPlanAdherenceMetrics => '计划指标';

  @override
  String get backupBoxMasteryImprovementMetrics => '掌握度指标';

  @override
  String get backupBoxConversations => '对话';

  @override
  String get backupBoxTutorSessions => '辅导记录';

  @override
  String get backupBoxTopicDependencies => '主题依赖关系';

  @override
  String get backupBoxSettings => '设置';

  @override
  String get backupBoxProfile => '个人资料';

  @override
  String get backupBoxAnswers => '答案';

  @override
  String get backupBoxAttempts => '作答记录';

  @override
  String get backupBoxBadges => '徽章';

  @override
  String get backupBoxEngagementNudges => '学习提醒';

  @override
  String get backupBoxFocusSessions => '专注记录';

  @override
  String get backupBoxPendingActions => '待处理事项';

  @override
  String get backupBoxProgress => '进度';

  @override
  String get backupBoxTasks => '任务';

  @override
  String get backupBoxStudentAvailability => '学生空闲时间';

  @override
  String get backupBoxRoadmaps => '路线图';

  @override
  String get backupBoxLlmTasks => 'LLM 任务';

  @override
  String get backupBoxLlmUsageRecords => 'LLM 用量记录';

  @override
  String get backupBoxAgentMemory => '智能体记忆';

  @override
  String get backupBoxExamResults => '考试成绩';

  @override
  String get backupBoxStudentId => '学生 ID';

  @override
  String get backupBoxDashboardLayout => '仪表盘布局';

  @override
  String get backupBoxDbVersion => '数据库版本';

  @override
  String get backupBoxBulkIngestionJobs => '批量导入';

  @override
  String get backupBoxConceptMaps => '概念图';

  @override
  String get backupBoxFlashcards => '抽认卡';

  @override
  String get backupBoxFlashcardReviewStates => '抽认卡复习进度';

  @override
  String get backupBoxIdleTasks => '空闲任务';

  @override
  String get backupBoxLearningPreferences => '学习偏好';

  @override
  String get backupBoxLessonFeedback => '课程反馈';

  @override
  String get backupBoxLessonRecaps => '课程回顾';

  @override
  String get backupBoxPlanAdvisorSuggestions => '计划顾问建议';

  @override
  String get backupBoxPlanContext => '计划上下文';

  @override
  String get backupBoxChunkEmbeddings => '分块嵌入';

  @override
  String get backupBoxStudyGuides => '学习指南';

  @override
  String get apiKeyPlaintextWarning =>
      '备份文件中的 API 密钥是明文，可以直接读取。任何能访问该文件的人都可以使用你的 API 密钥。';

  @override
  String boxCountLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个部分',
    );
    return '$_temp0';
  }

  @override
  String andMoreCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 项',
    );
    return '…另外还有 $_temp0';
  }

  @override
  String get signOutClearList => '将会清除：';

  @override
  String get signOutClearsApiKey => 'API 密钥';

  @override
  String get signOutClearsAiModel => '所选的 AI 模型';

  @override
  String get signOutPreservesStudyData => '你的学习数据会保留。';

  @override
  String get signOutClearAllData => '清除所有学习数据';

  @override
  String get signOutRemovesAllData => '移除所有科目、题目、作答记录和进度';

  @override
  String get signOutBackupBeforeSignOut => '退出登录前先备份';

  @override
  String get signOutCreatesBackupFile => '清除数据前创建一个备份文件';

  @override
  String get importRestartHint => '可能需要重新启动应用，才能显示所有更改。';

  @override
  String get studentIdMismatchTitle => '学生 ID 不一致';

  @override
  String studentIdMismatchBody(String currentId, String backupId) {
    return '当前：$currentId\n备份：$backupId';
  }

  @override
  String get studentIdMismatchAction => '要将学生记录更新为当前 ID 吗？';

  @override
  String questionsCountPlural(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 道可用的题目',
      zero: '没有可用的题目',
    );
    return '$_temp0';
  }

  @override
  String get mentorBulletPoint => '• ';

  @override
  String get pageNotFound => '找不到页面';

  @override
  String get pageNotFoundDescription => '你要找的页面不存在，或链接无效。';

  @override
  String get goToDashboard => '前往仪表盘';

  @override
  String get sending => '正在发送';

  @override
  String get stopResponse => '停止回答';

  @override
  String get dailyReminderDescription => '每天在你选定的时间提醒你学习';

  @override
  String get notificationsBlockedBySystem => '通知已被系统屏蔽';

  @override
  String get notificationsBlockedBySystemHint =>
      '请在设备设置中允许 StudyKing 发送通知，以便接收提醒';

  @override
  String get reminderTime => '提醒时间';

  @override
  String get dailyReminderTimeHelp => '每日提醒时间';

  @override
  String get checkNudgesNow => '立即检查提醒';

  @override
  String get runNudgeChecks => '马上运行提醒检查';

  @override
  String get nudgeCheckComplete => '提醒检查完成';

  @override
  String get nudgeCheckFailed => '提醒检查失败';

  @override
  String get dailyCapWarningTitle => '每日上限提醒';

  @override
  String dailyCapWarningBody(int selectedMinutes, int remaining) {
    return '开始这次学习会超过你的每日上限。已选择 $selectedMinutes 分钟，剩余 $remaining 分钟。要继续吗？';
  }

  @override
  String get continueAnyway => '仍要继续';

  @override
  String get focusFirstVisitHelp =>
      '专注模式有两种方式：“练习”（包含内嵌练习和完整练习的学习中心）和“计时器”（安静的专注计时）。学习类型（快速练习、间隔重复、薄弱环节、自由专注）决定内嵌练习出现哪些题目。计时器模式没有题目，适合不受打扰的专注。学习统计显示在下方。';

  @override
  String get focusFirstVisitShort => '“专注”计时，“练习”出题';

  @override
  String get contentManagement => '内容管理';

  @override
  String get myUploads => '我的上传';

  @override
  String get viewMyUploads => '查看你上传的资料';

  @override
  String get questionBank => '题库';

  @override
  String get browseAndManageQuestions => '浏览和管理题目';

  @override
  String get failedUploads => '上传失败的内容';

  @override
  String sourceCountFailed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 份资料处理失败',
    );
    return '$_temp0';
  }

  @override
  String get noFailedUploads => '没有失败的上传';

  @override
  String get failedUploadsCheckError => '无法检查失败的上传';

  @override
  String get breakDuration => '休息时长';

  @override
  String get sessionTracking => '学习跟踪';

  @override
  String get manualSessionTracker => '手动学习记录器';

  @override
  String get manualSessionTrackerDescription => '手动记录你的学习';

  @override
  String get sessionHistoryDescription => '查看你的学习历史';

  @override
  String get exportProgressCsv => '导出进度 CSV';

  @override
  String get featureLabelIngestion => '导入';

  @override
  String get featureLabelGeneral => '通用';

  @override
  String get deleteSourceTitle => '删除资料';

  @override
  String get deleteSourceLessonsNotice => '同时会删除由该资料生成的课程。';

  @override
  String get deleteSourceBody => '确定要删除这份资料吗？';

  @override
  String get dailyReminderNotificationTitle => '每日学习提醒';

  @override
  String get dailyReminderNotificationBody => '该学习了！今天还有计划好的学习任务。';

  @override
  String get wellbeingReminderNotificationTitle => '健康提醒';

  @override
  String get wellbeingReminderBedtimeBody => '该放松休息了。休息好，明天学习更轻松。';

  @override
  String get wellbeingReminderBreakBody => '稍作休息：伸展、喝水、深呼吸。';

  @override
  String get wellbeingReminderPacingBody => '注意节奏。稳步前进胜过过度劳累。';

  @override
  String get addSubjectsForFocusHint => '添加科目，即可按科目记录专注时间。';

  @override
  String get retrying => '正在重试…';

  @override
  String get unableToResolveSubject => '找不到这个主题所属的科目。';

  @override
  String get questionDeleted => '题目已删除';

  @override
  String get deleteQuestion => '删除题目';

  @override
  String get deleteQuestionConfirm => '确定要删除这道题吗？';

  @override
  String get deleteQuestions => '删除题目';

  @override
  String deleteQuestionsConfirm(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '道题',
    );
    return '确定要删除 $count $_temp0吗？';
  }

  @override
  String questionsDeleted(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '道题',
    );
    return '已删除 $count $_temp0';
  }

  @override
  String get editQuestion => '编辑题目';

  @override
  String get questionText => '题目内容';

  @override
  String get questionBankScreen => '题库';

  @override
  String questionSubtitle(String questionType, String difficulty) {
    return '$questionType • $difficulty';
  }

  @override
  String get cancelSelection => '取消选择';

  @override
  String get deleteSelected => '删除所选';

  @override
  String get selectMultiple => '多选';

  @override
  String get searchQuestions => '搜索题目';

  @override
  String get allSubjects => '所有科目';

  @override
  String unassignedQuestionsFilter(int count) {
    return '无科目（$count）';
  }

  @override
  String get allTypes => '所有类型';

  @override
  String get allModels => '所有模型';

  @override
  String get taskTypeFilterLabel => '筛选';

  @override
  String get sessionFilterLabel => '会话';

  @override
  String get allSessions => '所有会话';

  @override
  String get sessionUsageTitle => '会话用量';

  @override
  String get sessionUsageEmpty => '这个会话还没有计量的用量记录。';

  @override
  String get allSources => '所有资料';

  @override
  String get acceleratePace => '学生学得不错，加快节奏。';

  @override
  String get slowDownPace => '学生似乎有些吃力。放慢节奏，简化讲解，并多举例子。';

  @override
  String get maintainPace => '保持稳定的教学节奏。';

  @override
  String get greetingContext => '亲切地开始这节课。';

  @override
  String get teachingContext => '一步一步讲授概念，用提问让学生参与。';

  @override
  String get exerciseContext => '给学生一道练习题，评估理解程度。';

  @override
  String get feedbackContext => '对学生的答案给出有建设性的反馈。';

  @override
  String get adaptiveReviewContext => '学生需要更多帮助。用更简单的方式重新讲解概念，并换用不同的例子。';

  @override
  String get closingContext => '结束课程，总结要点。';

  @override
  String evaluateStudentAnswerIntro(
    String subjectId,
    String topicTitle,
    String question,
    String studentAnswer,
  ) {
    return '请评估学生对科目“$subjectId”中主题“$topicTitle”的这份答案。\n\n问题：$question\n\n学生的答案：$studentAnswer\n\n返回一个 JSON 对象，包含：';
  }

  @override
  String get evalScoreDesc => '<0.0 到 1.0>';

  @override
  String get evalExplanationDesc => '<详细反馈，说明哪些正确、哪些错误>';

  @override
  String get evalPartialCreditDesc => '<可选，部分正确的内容给 0.0-1.0 分>';

  @override
  String get evalConceptBreakdownDesc => '<可选，概念名称到掌握度分数 0.0-1.0 的映射>';

  @override
  String get evalCorrectAnswerDesc => '<练习题的正确答案>';

  @override
  String get evalTypeDesc =>
      '<题型：typedAnswer|singleChoice|multiChoice|essay|mathExpression>';

  @override
  String get evalOptionsDesc => '<singleChoice/multiChoice 时为答案选项列表，否则为空>';

  @override
  String minutesSemantics(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '分钟',
    );
    return '$count $_temp0';
  }

  @override
  String breakRemainingLabel(String formattedTime) {
    return '休息还剩 $formattedTime';
  }

  @override
  String get loading => '正在加载…';

  @override
  String get pending => '等待中';

  @override
  String get extracting => '正在提取';

  @override
  String get processing => '正在处理';

  @override
  String get summarizing => '正在总结';

  @override
  String get generatingQuestions => '正在生成题目';

  @override
  String get generatingFlashcards => '正在生成抽认卡';

  @override
  String get contentLibrary => '资料库';

  @override
  String get sortOrder => '排序方式';

  @override
  String get sortBy => '排序依据';

  @override
  String get allStatuses => '所有状态';

  @override
  String get sourceDeleted => '资料已删除';

  @override
  String get alsoDeleteQuestions => '同时删除根据这份资料生成的题目';

  @override
  String get reprocess => '重新处理';

  @override
  String get sourceProcessingInterrupted => '处理因应用重启而中断。请重新处理此来源以继续。';

  @override
  String sourcesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 份资料',
    );
    return '$_temp0';
  }

  @override
  String get sourceNotFound => '找不到资料';

  @override
  String get errorLoadingSource => '加载资料时出错，请重试。';

  @override
  String errorLoadingSourceWithDetail(String error) {
    return '加载资料时出错：$error';
  }

  @override
  String get reprocessSource => '重新处理资料';

  @override
  String get reprocessingWarning => '重新处理会替换现有的生成题目。要继续吗？';

  @override
  String get reprocessing => '正在重新处理…';

  @override
  String get sourceDetail => '资料详情';

  @override
  String get status => '状态';

  @override
  String get subject => '科目';

  @override
  String get id => 'ID';

  @override
  String get uploaded => '已上传';

  @override
  String get processingFailed => '处理失败';

  @override
  String get topicClassification => '主题分类';

  @override
  String get notYetClassified => '尚未分类';

  @override
  String get classifyNow => '立即分类';

  @override
  String get summarySection => '摘要';

  @override
  String get noSummaryAvailable => '没有摘要';

  @override
  String get studyGuideSection => '学习指南';

  @override
  String get noStudyGuideYet => '还没有学习指南。';

  @override
  String get generateStudyGuide => '生成学习指南';

  @override
  String get regenerateStudyGuide => '重新生成学习指南';

  @override
  String get studyGuideGenerating => '正在生成学习指南…';

  @override
  String get studyGuideReady => '学习指南已准备好';

  @override
  String get studyGuideGenerationFailed => '无法生成学习指南，请重试。';

  @override
  String get studyGuideNoContent => '这份资料还没有提取到文本，因此无法生成学习指南。';

  @override
  String get conceptMapSection => '概念图';

  @override
  String get noConceptMapYet => '还没有概念图。';

  @override
  String get generateConceptMap => '生成概念图';

  @override
  String get regenerateConceptMap => '重新生成概念图';

  @override
  String get conceptMapGenerating => '正在生成概念图…';

  @override
  String get conceptMapReady => '概念图已就绪';

  @override
  String get conceptMapGenerationFailed => '无法生成概念图，请重试。';

  @override
  String get conceptMapNoContent => '此资料还没有提取出的文本，无法生成概念图。';

  @override
  String get extractedText => '提取的文本';

  @override
  String extractedTextCount(int count) {
    return '提取的文本（$count）';
  }

  @override
  String get searchInText => '在文本中搜索';

  @override
  String get noSearchMatches => '这份资料中没有匹配的内容';

  @override
  String get noExtractedText => '没有提取到文本';

  @override
  String sourceContentCount(int count) {
    return '资料内容（$count）';
  }

  @override
  String get noChunksAvailable => '这份资料没有结构化内容';

  @override
  String unreadableChunks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个已保存的片段无法读取',
    );
    return '$_temp0';
  }

  @override
  String chunkLabel(int number) {
    return '片段 $number';
  }

  @override
  String sourcePage(int page) {
    return '第 $page 页';
  }

  @override
  String sourcePageRange(int start, int end) {
    return '第 $start-$end 页';
  }

  @override
  String figuresCount(int count) {
    return '插图（$count）';
  }

  @override
  String figureLabel(int number) {
    return '图 $number';
  }

  @override
  String figurePageReference(int page) {
    return '第 $page 页';
  }

  @override
  String get figureImageUnavailable => '图片不可用';

  @override
  String get generatedQuestions => '生成的题目';

  @override
  String generatedQuestionsCount(int count) {
    return '生成的题目（$count）';
  }

  @override
  String get noQuestionsFromSource => '这份资料没有题目';

  @override
  String get difficulty => '难度';

  @override
  String get edit => '编辑';

  @override
  String get aiGenerated => 'AI 生成';

  @override
  String get needsReview => '需要审核';

  @override
  String get approve => '通过';

  @override
  String get questionApproved => '题目已通过';

  @override
  String get lessonApproved => '课程已通过';

  @override
  String get aiGeneratedUnverified => 'AI 生成 · 尚未审核';

  @override
  String get manual => '手动';

  @override
  String get sources => '资料';

  @override
  String get viewSources => '查看资料';

  @override
  String get noSourcesForSubject => '这个科目没有资料';

  @override
  String get remainingWorkload => '剩余任务量';

  @override
  String get explanation => '讲解';

  @override
  String sourcesCountLabel(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 份资料',
    );
    return '$_temp0';
  }

  @override
  String get difficultyDistribution => '难度分布';

  @override
  String get difficultyDistributionHint => '设置简单、中等和困难题目的数量。全部为 0 时会均衡地随机选题。';

  @override
  String get easyQuestions => '简单';

  @override
  String get mediumQuestions => '中等';

  @override
  String get hardQuestions => '困难';

  @override
  String get totalSelected => '已选总数';

  @override
  String get practiceAction => '练习';

  @override
  String get viewDetailsAction => '查看详情';

  @override
  String mentorScheduleTopic(String topicTitle) {
    return '主题：$topicTitle';
  }

  @override
  String mentorContextLateNightWarning(int count) {
    return '警告：有 $count 次学习在晚上 10 点后开始（检测到深夜学习）';
  }

  @override
  String get avgTimePerQuestion => '每题平均用时';

  @override
  String examResultsSrsImpact(int count) {
    return '结果会影响 $count 道题的间隔重复安排。';
  }

  @override
  String get questionsAtAGlance => '题目一览';

  @override
  String get noExamHistory => '没有考试历史';

  @override
  String get examHistory => '考试历史';

  @override
  String durationMinutesSeconds(int minutes, int seconds) {
    return '$minutes分 $seconds秒';
  }

  @override
  String get viewPastExamResults => '查看以往的考试成绩';

  @override
  String get mentorContextHeader => '学生当前情况：';

  @override
  String mentorContextTotalAttempts(int count) {
    return '作答总次数：$count';
  }

  @override
  String mentorContextCorrectAttempts(int count) {
    return '答对次数：$count';
  }

  @override
  String mentorContextAccuracy(String percent) {
    return '正确率：$percent%';
  }

  @override
  String mentorContextTopicsStudied(int count) {
    return '已学主题：$count';
  }

  @override
  String mentorContextWeeklyActivity(int count) {
    return '每周活动：$count 次作答';
  }

  @override
  String mentorContextTotalStudyTime(String hours) {
    return '学习总时长：$hours 小时';
  }

  @override
  String mentorContextPlanPhase(int currentDay, int totalDays) {
    return '已有计划：当前阶段（第 $currentDay 天，共 $totalDays 天）';
  }

  @override
  String mentorContextPlanAdherence(String percent) {
    return '计划执行率：$percent';
  }

  @override
  String mentorContextLowAdherence(int count) {
    return '连续 $count 天执行率偏低';
  }

  @override
  String mentorContextDaysSinceActivity(int count) {
    return '距离上次活动的天数：$count';
  }

  @override
  String mentorContextWelcomeBack(int count) {
    return '重要：学生在离开 $count 天后回来了。请热情欢迎学生回来，并建议具体的补课步骤。';
  }

  @override
  String mentorContextActiveRoadmaps(int count) {
    return '进行中的路线图：$count';
  }

  @override
  String mentorContextRoadmapProgress(String goal, int completed, int total) {
    return '$goal：已完成 $completed/$total 个里程碑';
  }

  @override
  String mentorContextNextMilestone(String title, String dueDate) {
    return '下一个里程碑：“$title”，截止 $dueDate';
  }

  @override
  String mentorContextPendingActions(int count) {
    return '等待决定的事项：$count';
  }

  @override
  String mentorContextPendingActionItem(String type, String topic) {
    return '$type：$topic';
  }

  @override
  String mentorContextUpcomingLessons(int count) {
    return '即将开始的课程（接下来 $count 节）：';
  }

  @override
  String mentorContextLessonItem(String title, String time, int duration) {
    return '“$title”，$time（$duration 分钟）';
  }

  @override
  String get mentorContextWeakTopics => '需要关注的薄弱主题：';

  @override
  String mentorContextWeakTopicItem(String topic, String accuracy) {
    return '$topic（正确率：$accuracy%）';
  }

  @override
  String mentorContextStudyTimeToday(int minutes) {
    return '今日学习时间：$minutes 分钟';
  }

  @override
  String mentorContextCapExceeded(int cap, int today) {
    return '警告：每日学习上限（$cap 分钟）已超出 $today 分钟';
  }

  @override
  String mentorContextCapRemaining(int cap, int remaining) {
    return '每日上限：$cap 分钟（剩余 $remaining 分钟）';
  }

  @override
  String mentorContextStreak(int count) {
    return '恭喜！连续学习 $count 天！';
  }

  @override
  String mentorContextStreakGood(int count) {
    return '连续学习 $count 天，坚持得很好！';
  }

  @override
  String mentorContextStreakAtRisk(int count) {
    return '你连续 $count 天的记录可能会中断，今天还没有学习。快速复习一下就能保住它。';
  }

  @override
  String mentorContextWellbeing(String fatigueLevel) {
    return '学生自述的身心状态：疲劳程度为 $fatigueLevel。可以建议学生休息并减轻学习量。';
  }

  @override
  String mentorContextSessionsToday(int count) {
    return '今日学习次数：$count';
  }

  @override
  String get createQuestion => '创建题目';

  @override
  String get questionTextHint => '输入题目内容';

  @override
  String get answerOptions => '答案选项';

  @override
  String markOptionCorrect(int number) {
    return '将选项 $number 标记为正确';
  }

  @override
  String get addOption => '添加选项';

  @override
  String get correctAnswerLabel => '正确答案';

  @override
  String get selectCorrectAnswer => '选择正确答案';

  @override
  String get questionCreated => '题目已创建';

  @override
  String get manageQuestions => '管理题目';

  @override
  String get backupContainsSensitiveData => '此备份包含敏感数据（API 密钥、模型配置）。分享此文件时请小心。';

  @override
  String get excludeSensitiveData => '排除敏感数据';

  @override
  String get includeSensitiveData => '包含敏感数据';

  @override
  String get sensitiveDataWillBeExcluded =>
      '敏感数据将被排除：备份不包含 API 密钥、个人资料、导师记忆和聊天记录，恢复此备份不会找回它们。';

  @override
  String get selectBoxesToRestore => '选择要恢复的部分';

  @override
  String get selectAll => '全选';

  @override
  String get deselectAll => '取消全选';

  @override
  String get selectedBoxesWillBeOverwritten => '所选部分会被完全覆盖。';

  @override
  String get restoreKeepsLocalApiEndpoint =>
      '当前的 AI 提供商和端点将保留：备份不能替换与您已存 API 密钥配对的提供商。';

  @override
  String get autoBackup => '自动备份';

  @override
  String get autoBackupDescription => '安排自动备份';

  @override
  String get backupIntervalDaily => '每天';

  @override
  String get backupIntervalWeekly => '每周';

  @override
  String get backupIntervalNever => '从不';

  @override
  String get lastBackup => '上次备份';

  @override
  String aiTaskFailedNotification(String feature) {
    return 'AI 任务失败：$feature';
  }

  @override
  String aiTaskFailedBody(String feature, String error) {
    return '任务“$feature”失败。$error';
  }

  @override
  String get questionBankLink => '题库';

  @override
  String get overwriteRestore => '全部覆盖';

  @override
  String get mergeRestore => '合并（跳过已有内容）';

  @override
  String get backupCompleted => '已自动完成备份';

  @override
  String get viewInSettings => '打开设置';

  @override
  String get phaseGreeting => '问候';

  @override
  String get phaseTeaching => '讲授';

  @override
  String get phaseExercise => '练习';

  @override
  String get phaseFeedback => '反馈';

  @override
  String get phaseAdaptiveReview => '自适应复习';

  @override
  String get phaseClosing => '结束';

  @override
  String examSessionTitle(String mode, String subject) {
    return '$mode – $subject';
  }

  @override
  String get signOutComplete => '退出登录 – 完成';

  @override
  String importFailedWithError(String error) {
    return '导入失败：$error';
  }

  @override
  String legacyApiKeysNotPreserved(String error) {
    return '备份已恢复，但无法保存其中的旧版 API 密钥：$error';
  }

  @override
  String get scheduleTimeInPast => '请选择将来的时间。';

  @override
  String scheduleTimeLabel(String time) {
    return '时间：$time';
  }

  @override
  String scheduleDurationLabel(String duration) {
    return '时长：$duration';
  }

  @override
  String recordCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 条记录',
    );
    return '$_temp0';
  }

  @override
  String get couldNotEvaluateAnswer => '无法评估答案。';

  @override
  String couldNotEvaluateAnswerWithError(String error) {
    return '无法评估答案：$error';
  }

  @override
  String tutorImageAnalysisUserPrompt(String imageData) {
    return '学生提交了手写作业或图片。请分析并给出反馈，指出错误并提出改进建议。\n\n$imageData';
  }

  @override
  String get tutorImageAnalysisSystemPrompt => '学生提交了这份作业。请分析并给出反馈。';

  @override
  String dependenciesTitle(String topic) {
    return '$topic — 依赖关系';
  }

  @override
  String get prerequisites => '先修主题';

  @override
  String get noTopicsForPrerequisites => '没有其他主题可作为先修主题。';

  @override
  String get noDescription => '没有描述';

  @override
  String masteryThreshold(String percent) {
    return '掌握度门槛：$percent%';
  }

  @override
  String get requiredTopic => '必修主题';

  @override
  String get requiredTopicOn => '学生必须掌握这个主题';

  @override
  String get requiredTopicOff => '选修主题，可以跳过';

  @override
  String syllabusWeight(String weight) {
    return '大纲权重：$weight';
  }

  @override
  String get parentTopic => '上级主题';

  @override
  String get rootTopic => '无（顶级主题）';

  @override
  String sortOrderValue(int order) {
    return '排序：$order';
  }

  @override
  String topicCreated(String title) {
    return '主题“$title”已创建';
  }

  @override
  String topicCreateFailed(String error) {
    return '创建主题失败：$error';
  }

  @override
  String get editTopicTitle => '编辑主题';

  @override
  String topicUpdated(String title) {
    return '主题“$title”已更新';
  }

  @override
  String topicUpdateFailed(String error) {
    return '更新主题失败：$error';
  }

  @override
  String get dependenciesUpdated => '依赖关系已更新';

  @override
  String dependenciesUpdateFailed(String error) {
    return '更新依赖关系失败：$error';
  }

  @override
  String get dependencyCycleBlocked => '无法保存：这会形成循环依赖。';

  @override
  String prerequisiteCycleHidden(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '有 $count 个主题已隐藏，因为它们已经依赖于当前主题。',
    );
    return '$_temp0';
  }

  @override
  String get deleteTopicTitle => '删除主题';

  @override
  String deleteTopicConfirm(String topic) {
    return '要删除“$topic”吗？它会从所有依赖列表中移除。';
  }

  @override
  String get topicDeleted => '主题已删除';

  @override
  String topicDeleteFailed(String error) {
    return '删除主题失败：$error';
  }

  @override
  String get topicTitleLabel => '主题标题';

  @override
  String get topicTitleHint => '例如：原子结构';

  @override
  String get topicDescriptionLabel => '主题描述';

  @override
  String get topicDescriptionHint => '描述这个主题的范围';

  @override
  String get syllabusTextLabel => '大纲内容';

  @override
  String get syllabusTextHint => '涵盖的大纲要点';

  @override
  String get addTopicTitle => '添加主题';

  @override
  String topicCountTemplate(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个主题',
    );
    return '$_temp0';
  }

  @override
  String get dependenciesNav => '依赖关系';

  @override
  String prerequisitesCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个先修主题',
    );
    return '$_temp0';
  }

  @override
  String downstreamCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个后续主题',
    );
    return '$_temp0';
  }

  @override
  String get hasParent => '有上级主题';

  @override
  String get addTopicTooltip => '添加主题';

  @override
  String downstreamTopicWarning(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '有 $count 个后续主题依赖',
    );
    return '⚠ $_temp0这个主题，可能需要更新。';
  }

  @override
  String get prerequisitesNotMet => '先修主题未完成';

  @override
  String get practicePrerequisites => '练习先修主题';

  @override
  String prerequisiteMasteryRequired(String topicNames) {
    return '学习这个主题需要先掌握：$topicNames。要先练习这些吗？';
  }

  @override
  String get inlinePracticeSubtitle => '直接在专注模式中练习，练习时不计时';

  @override
  String get timerOnlyDescription => '计时器模式是安静的专注计时。题目和练习在“练习”标签页中。';

  @override
  String get resumeFocusSessionTitle => '继续专注学习？';

  @override
  String get resumeFocusSessionBody => '之前的专注学习仍在进行中。您可以继续，或结束它并保留已学习的时间。';

  @override
  String get dismissSessionKeepTime => '结束并保留时间';

  @override
  String get generateLessonFromContent => '根据这份资料生成课程';

  @override
  String get generateLessonFromContentHint => '由 AI 生成包含幻灯片、练习和总结模块的课程';

  @override
  String subjectNoTopics(String subjectName) {
    return '$subjectName 还没有主题。请先添加主题或上传大纲。';
  }

  @override
  String get noActivityShort => '—';

  @override
  String courseNotFound(String courseName) {
    return '找不到课程“$courseName”。请先在“科目”标签页中创建，或用多大纲模式从现有科目中选择。';
  }

  @override
  String get planSubjectHint => '输入现有科目的名称，计划就会以它的大纲为基础';

  @override
  String get chat => '聊天';

  @override
  String get slides => '幻灯片';

  @override
  String get connectionHealth => '连接状态';

  @override
  String get notTested => '未测试';

  @override
  String get mentorMessageFailed => '消息发送失败。';

  @override
  String get messageFailedRetry => '消息发送失败，点按重试。';

  @override
  String get share => '分享';

  @override
  String get shareFailed => '无法分享结果。';

  @override
  String backupShareText(String date) {
    return 'StudyKing 备份 — $date';
  }

  @override
  String get backupNow => '立即备份';

  @override
  String get shareLastBackup => '分享上次的备份';

  @override
  String get exportReports => '导出报告';

  @override
  String get readAloud => '朗读';

  @override
  String get uploadFile => '上传文件';

  @override
  String get fileAttached => '已附加文件';

  @override
  String get recordingComplete => '录音完成';

  @override
  String get recordingInProgress => '正在录音';

  @override
  String get startRecording => '开始录音';

  @override
  String lessonSystemPrompt(String localeName) {
    return '你是一个编写教案的 AI。请用简体中文（$localeName）生成教学内容。你的回答必须是有效的 JSON。';
  }

  @override
  String lessonBuildPrompt(String topicTitle, String localeName) {
    return '请为主题“$topicTitle”生成一份结构化的教案。包含幻灯片（关键概念）、示例、练习和总结。请用简体中文（$localeName）回答。将回答格式化为由模块组成的 JSON 数组，每个模块包含 \"type\"（slide、text、example、exercise、quiz、summary）和 \"content\" 字段。对于 quiz 模块，还要包含 \"answerKey\"（正确答案，多个备选之间用 \"||\" 分隔）和 \"options\"（由选项文字组成的 JSON 数组；开放式问题可省略或使用空数组）。';
  }

  @override
  String lessonBuildPromptFromSource(
    String sourceContent,
    String topicTitle,
    String localeName,
  ) {
    return '请根据以下资料生成一节结构化的课程：\n\n$sourceContent\n\n主题：$topicTitle\n生成幻灯片、示例、练习和总结。请用简体中文（$localeName）回答，格式为由模块组成的 JSON 数组。';
  }

  @override
  String get mentorCheckIn => '导师问候';

  @override
  String get nextUp => '接下来';

  @override
  String get scheduledLesson => '已安排的课程';

  @override
  String upcomingLessonsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 节即将开始的课程',
    );
    return '$_temp0';
  }

  @override
  String reviewsDueCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 项复习到期',
    );
    return '$_temp0';
  }

  @override
  String get dueForReviewSubtitle => '间隔重复复习已到期';

  @override
  String weakTopicsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个薄弱主题',
    );
    return '$_temp0';
  }

  @override
  String get practiceWeakAreas => '练习薄弱环节';

  @override
  String lessonsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '约 $count 节课',
    );
    return '$_temp0';
  }

  @override
  String topicsNeedAttention(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个主题需要关注',
    );
    return '$_temp0';
  }

  @override
  String get stopRecording => '停止录音';

  @override
  String get incorrectAnswer => '答案错误';

  @override
  String get answerSubmittedForReview => '答案已提交，等待审核';

  @override
  String get loadingWithEllipsis => '正在加载…';

  @override
  String get whileYouWereAway => '--- 你离开的这段时间 ---';

  @override
  String get endOfPendingMessages => '--- 待读消息到此结束 ---';

  @override
  String get lessonPractice => '课程练习';

  @override
  String lessonPracticeWithTopic(String topic) {
    return '课程练习：$topic';
  }

  @override
  String pageIndicator(int current, int total) {
    return '$current / $total';
  }

  @override
  String get mentorMessages => '导师消息';

  @override
  String get readyToContinueLearning => '准备好继续学习了吗？';

  @override
  String get graphCanvas => '图像画布';

  @override
  String get drawYourGraphHere => '在这里绘制图像';

  @override
  String strokesCountPoints(int strokes, int points) {
    return '$strokes 笔，$points 个点';
  }

  @override
  String get toolFreehand => '手绘';

  @override
  String get toolLine => '直线';

  @override
  String get toolRectangle => '矩形';

  @override
  String get toolCircle => '圆形';

  @override
  String get toolText => '文字';

  @override
  String get toolPlotPoint => '描点';

  @override
  String get toolEraser => '橡皮擦';

  @override
  String get unableToDisplayEvaluation => '无法显示评估结果';

  @override
  String get micPermissionDenied => '麦克风权限被拒绝。请在“设置”中开启，以使用语音输入。';

  @override
  String get focusTimerLabel => '（专注）';

  @override
  String get voiceListeningHint => '正在聆听，请说话。';

  @override
  String get boldText => '粗体文字';

  @override
  String get boldTextDescription => '在整个应用中使用粗体文字';

  @override
  String get voiceInputNotAvailable => '语音输入不可用';

  @override
  String get microphonePermissionRequired => '需要麦克风权限';

  @override
  String get showOnboardingTour => '显示入门导览';

  @override
  String get saveOnly => '仅保存';

  @override
  String get saveAndAddAnother => '保存并继续添加';

  @override
  String get proceedAnyway => '仍要继续';

  @override
  String get modelCapabilityWarningTitle => '模型能力提示';

  @override
  String get modelCapabilityWarningBody => '所选模型可能不支持图片或音频分析。仍要继续吗？';

  @override
  String get ocrEngineMode => 'OCR 引擎模式';

  @override
  String get ocrEngineModeDescription =>
      '如何处理扫描的图片和 PDF。“快速”使用设备端 OCR（离线、即时）。“精确”使用 AI 模型。“混合”先用设备端 OCR，只有置信度低时才改用 AI。';

  @override
  String get ocrModeFast => '快速（设备端）';

  @override
  String get ocrModeAccurate => '精确（AI）';

  @override
  String get ocrModeHybrid => '混合（推荐）';

  @override
  String processingElapsed(int seconds) {
    return '正在处理… 已用 $seconds 秒';
  }

  @override
  String progressStageLabel(int current, int total) {
    return '第 $current 步，共 $total 步';
  }

  @override
  String get practiceAllQuestions => '练习所有题目';

  @override
  String get noQuestionsToPractice => '没有可练习的题目';

  @override
  String get questionsWithoutTopicWarning =>
      '这些题目没有关联任何主题。请使用主题分类器，或编辑资料的主题，以便按主题练习。';

  @override
  String get keepOldQuestionsLabel => '保留旧题目';

  @override
  String get keepOldQuestionsHint => '旧题目会和新题目一起保留';

  @override
  String get postUploadGuidance => '现在可以在“练习”标签页中练习生成的题目了！';

  @override
  String get uploadInProgressTitle => '正在上传';

  @override
  String get uploadInProgressBody => '上传仍在进行。要取消并返回吗？';

  @override
  String get selected => '已选择';

  @override
  String get syllabusUploadToggle => '作为大纲上传';

  @override
  String get syllabusUploadToggleHint => '将此上传标记为大纲，用于生成结构化的主题';

  @override
  String get curriculumTopicsAvailable => '有可用的课程标准主题';

  @override
  String noCurriculumTopicsFor(String name) {
    return '没有找到“$name”的课程标准主题。你可以手动添加主题。';
  }

  @override
  String get failedToLoadTopics => '加载主题失败';

  @override
  String get undoSkippedSourceExists => '未执行撤销：这份资料已经重新存在。';

  @override
  String get backupProvider => '备用服务商';

  @override
  String get backupProviderDescription => '可选的备用 AI 服务商，用于故障切换';

  @override
  String get backupApiKey => '备用 API 密钥';

  @override
  String get jevTopicClassification => '用 Jev 预处理文档';

  @override
  String get jevApiKey => 'TypeSafe API 密钥（可选）';

  @override
  String get jevApiKeyDescription =>
      '添加密钥后，提取的文本和主题名称会发送给 TypeSafe，用于主题分类、识别样板文字，并在导师导入时检查分节位置。不确定的情况和错误由你的 LLM 处理。清除密钥即可停用 Jev。';

  @override
  String get backupApiKeyDescription => '备用服务商的 API 密钥';

  @override
  String get backupBaseUrl => '备用基础 URL';

  @override
  String get backupModel => '备用模型';

  @override
  String get backupModelHint => '例如：gpt-4o-mini';

  @override
  String get backupModelDescription => '备用服务商的模型 ID';

  @override
  String providerTimedOut(String providerName) {
    return '$providerName 超时，请重试。';
  }

  @override
  String providerConnectionFailed(String providerName) {
    return '连接 $providerName 失败。请检查网络和 API 密钥。';
  }

  @override
  String get responseInterrupted => '回答中断，请重试。';

  @override
  String get providerFailoverNotice => '主 AI 服务商出现故障，这条回复来自备用服务商。';

  @override
  String get whatIsApiKey => '什么是 API 密钥？';

  @override
  String get whatIsApiKeyDescription =>
      '有了 API 密钥，StudyKing 就能使用 AI 服务，例如生成题目和辅导。你可以从 OpenRouter 或 OpenAI 等服务商免费获取，也可以用 Ollama 运行本地模型。';

  @override
  String get statsAppearAfterLearning => '开始学习后，你的统计数据会显示在这里！';

  @override
  String get topicsCreatedTitle => '主题已创建';

  @override
  String get topicsCreatedDescription => '已根据我们的标准课程自动创建主题。你可以随时查看和编辑。';

  @override
  String get reviewAndEdit => '查看并编辑';

  @override
  String topicSubtopicsCount(int count) {
    return '$count 个子主题';
  }

  @override
  String get configureApiKey => '配置 API 密钥';

  @override
  String get recommended => '推荐';

  @override
  String get openRouterSetupGuide =>
      '访问 openrouter.ai/keys → 创建账户 → 复制 API 密钥 → 粘贴到这里';

  @override
  String get ollamaSetupGuide => '从 ollama.ai 下载 Ollama → 在本地运行 → 使用默认 URL';

  @override
  String get openAiSetupGuide =>
      '访问 platform.openai.com/api-keys → 创建新密钥 → 复制到这里';

  @override
  String get openCodeGoSetupGuide =>
      '访问 opencode.ai/console → 订阅 Go → 复制 API 密钥 → 粘贴到这里';

  @override
  String get openCodeGoApiKeyDescription =>
      '将发送给 OpenCode Go。请从 https://opencode.ai/console 获取密钥';

  @override
  String get firstPracticeBanner => '第一次练习？从“快速练习”开始就很合适！';

  @override
  String get recommendedForBeginners => '推荐新手使用';

  @override
  String get letsCreatePlanTitle => '来创建你的学习计划吧！';

  @override
  String get letsCreatePlanDesc => '告诉我你想学什么、学多久，我会为你制定个性化的计划。';

  @override
  String get quickPlan => '快速计划';

  @override
  String get startPracticing => '开始练习';

  @override
  String get setupCompleteTitle => '设置完成，做得好！';

  @override
  String get setupCompleteDesc => '你可以开始学习了。接下来可以：';

  @override
  String get suggestedNextActions => '推荐的下一步';

  @override
  String providerSetupGuide(String providerName) {
    return '如何开始使用 $providerName：';
  }

  @override
  String get curriculumBasedTopics => '这些主题基于我们的标准课程。你可以随时编辑。';

  @override
  String get pleaseWait => '请稍候…';

  @override
  String get difficultyRandomDistribution => '题目会按难度随机分布';

  @override
  String questionsRemainingCount(String count) {
    return '剩余：$count';
  }

  @override
  String get profileDeleted => '个人资料已删除';

  @override
  String get restartRequiredTitle => '需要重新启动';

  @override
  String get restartRequiredBody => '您的账户数据已删除。请关闭并重新打开 StudyKing 以继续。';

  @override
  String get closeApp => '关闭应用';

  @override
  String get restoreBackupPassword => '备份密码';

  @override
  String get backupEncryptionPassword => '加密密码（可选）';

  @override
  String get backupEncryptionPasswordHint => '留空则不加密';

  @override
  String get backupPasswordConfirm => '确认密码';

  @override
  String get backupPasswordMismatch => '两次输入的密码不一致';

  @override
  String backupPasswordTooShort(int minLength) {
    return '请至少使用 $minLength 个字符';
  }

  @override
  String get showPassword => '显示密码';

  @override
  String get hidePassword => '隐藏密码';

  @override
  String get backupUnavailableOnWeb => '网页版不支持备份与恢复，请使用移动版或桌面版应用。';

  @override
  String get practiceTheseTopics => '练习这些主题';

  @override
  String get practiceLessonBlocks => '练习课程模块';

  @override
  String get tutorInitFailedGeneric => '家教初始化失败。请检查“设置”中的 API 配置，然后重试。';

  @override
  String get mentorInitFailedGeneric => '导师初始化失败。请检查“设置”中的 API 配置，然后重试。';

  @override
  String get tagline => 'AI 原生学习伙伴';

  @override
  String get preparingTutorLesson => '正在准备你的课程…';

  @override
  String get mentorStartPracticing => '开始练习，就能看到你的统计！';

  @override
  String get mentorNoPracticeData => '还没有练习数据。开始练习，解锁个性化的分析！';

  @override
  String get mentorNoPracticeDataShort => '还没有练习数据。';

  @override
  String get mentorHelpTitle => '我能做什么';

  @override
  String get mentorCapabilitiesIntro => '我是你的 AI 学业助手，可以帮你：';

  @override
  String get mentorCapabilityProgress => '回顾学习进度和正确率';

  @override
  String get mentorCapabilitySchedule => '安排课程和改期';

  @override
  String get mentorCapabilityPlan => '制定长期学习计划和路线图';

  @override
  String get mentorCapabilityMotivate => '让你保持动力，不偏离目标';

  @override
  String get mentorCapabilityTopics => '帮你决定接下来学什么';

  @override
  String get mentorCapabilityNudge => '发送提醒，关心你的状态';

  @override
  String get mentorCapabilityProgressShort => '查看进度';

  @override
  String get mentorHelpScheduleHint => '帮我安排一次学习';

  @override
  String get mentorHelpTopicsHint => '接下来我该学什么？';

  @override
  String get srSectionTitle => '间隔重复';

  @override
  String get srMinInterval => '最短间隔';

  @override
  String get srMaxInterval => '最长间隔';

  @override
  String get srDailyReviewLimit => '每日复习上限';

  @override
  String get selectModelWarning => '保存前请先选择模型。';

  @override
  String get providerChangedTitle => '服务商已更改';

  @override
  String get providerChangedBody => '更改服务商会清除所选的模型，并将 API 密钥切换为新服务商所保存的密钥。';

  @override
  String get practiceQuestions => '练习题目';

  @override
  String get startLesson => '开始上课';

  @override
  String get feedbackSectionTitle => '这对你有帮助吗？';

  @override
  String get feedbackThumbsUp => '有帮助';

  @override
  String get feedbackThumbsDown => '没有帮助';

  @override
  String get feedbackStarRatingLabel => '为质量打分';

  @override
  String get feedbackCommentHint => '添加评论（可选）';

  @override
  String get feedbackReportIncorrect => '报告错误内容';

  @override
  String get feedbackReportIncorrectHint => '将这段讲解或内容标记为有误，以便我们审核。';

  @override
  String get feedbackSubmit => '提交反馈';

  @override
  String get feedbackThanks => '感谢你的反馈！';

  @override
  String get feedbackReportedBadge => '已报告';

  @override
  String get feedbackTargetExplanation => '讲解';

  @override
  String get feedbackTargetLesson => '课程';

  @override
  String get feedbackTargetContent => '内容';

  @override
  String get lessonsNeedingReviewTitle => '需要审核的课程';

  @override
  String get lessonsNeedingReviewEmpty => '没有被标记为需要审核的课程';

  @override
  String get mentorReportedFeedbackHeading => '被报告的 AI 内容';

  @override
  String get mentorReportedFeedbackSubtitle => '学生将这些讲解或课程标记为有误。请审核并跟进。';

  @override
  String get mentorReportedFeedbackNone => '还没有被报告的内容。';

  @override
  String get lessonsToMasteryTitle => '距离掌握还需课程';

  @override
  String remainingLessonsToMastery(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '距离掌握还需 $count 节课',
      zero: '已达到掌握，无需更多课程',
    );
    return '$_temp0';
  }

  @override
  String get masteryProgress => '掌握进度';

  @override
  String lessonsRange(int min, int max) {
    return '约 $min-$max 节课';
  }

  @override
  String get lessonPaceAssumed => '按一般节奏估算，多练习就能得到你个人的估计';

  @override
  String get activeStudyPlan => '当前学习计划';

  @override
  String get switchStudyPlan => '切换学习计划';

  @override
  String get planName => '计划名称';

  @override
  String get newStudyPlan => '新建学习计划';

  @override
  String get deleteStudyPlan => '删除学习计划';

  @override
  String get confirmDeleteStudyPlan => '要删除这份学习计划吗？此操作无法撤销。';

  @override
  String get noStudyPlanSelected => '没有选择学习计划';

  @override
  String get uploadPhotoOfWork => '上传你的作业照片';

  @override
  String get describeYourGraphAnswer => '描述你的图表答案…';

  @override
  String get interpretingImage => '正在识别图片…';

  @override
  String get visionInterpretationFailed => '无法读取图片。请重试，或直接输入答案。';

  @override
  String get visionUnavailable => '图片识别不可用。请配置 AI 模型以启用。';

  @override
  String recognizedFromImage(String text) {
    return '从图片中识别：$text';
  }

  @override
  String get syllabusAll => '所有大纲';

  @override
  String get syllabusBreakdownTitle => '按大纲查看进度';

  @override
  String get syllabusCompletion => '完成度';

  @override
  String get syllabusWeakCount => '薄弱主题';

  @override
  String syllabusStudyTimeHours(String hours) {
    return '学习时间：$hours 小时';
  }

  @override
  String get mentorContextSyllabusGoals => '大纲目标';

  @override
  String get mentorContextActiveSyllabus => '当前大纲';

  @override
  String get mentorContextNoMaterials =>
      '你还没有上传学习资料。当学生询问某门课程时，请建议上传大纲或使用标准课程。';

  @override
  String tutorSyllabusSwitched(String title) {
    return '已将当前大纲切换为 $title。';
  }

  @override
  String get tutorSyllabusSwitchedAll => '正在显示所有大纲。';

  @override
  String get learningStyleInsightsTitle => '学习风格分析';

  @override
  String get preferredContentLabel => '偏好的内容';

  @override
  String get optimalSessionLabel => '最佳学习时长';

  @override
  String get visualLearnerLabel => '视觉型学习者';

  @override
  String get yesLabel => '是';

  @override
  String get noLabel => '否';

  @override
  String get highlyEffectiveLabel => '非常有效';

  @override
  String malformedRowsSkipped(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '已跳过 $count 行格式错误的数据',
    );
    return '$_temp0';
  }

  @override
  String duplicateRowsSkipped(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '已跳过 $count 项重复内容',
    );
    return '$_temp0';
  }

  @override
  String get detailsLabel => '详情';

  @override
  String get drawModeLabel => '绘图';

  @override
  String get textModeLabel => '文字';

  @override
  String get exitFullScreenTooltip => '退出全屏';

  @override
  String get fullScreenTooltip => '全屏';

  @override
  String get slideAnswerCorrect => '幻灯片中的答案正确';

  @override
  String get slideAnswerIncorrect => '幻灯片中的答案错误';

  @override
  String get slideAnswerUngraded => '无法批改幻灯片中的答案';

  @override
  String get slideGridTooltip => '幻灯片网格';

  @override
  String slideThumbnailLabel(int number) {
    return '幻灯片 $number';
  }

  @override
  String get subjectAlreadyInPlan => '科目已在计划中';

  @override
  String get subjectAddedToPlan => '科目已加入计划';

  @override
  String get noProgressYet => '还没有进度';

  @override
  String subjectNotPracticedYet(String subjectTitle) {
    return '你还没有练习过 $subjectTitle。先上传资料或安排一节课吧。';
  }

  @override
  String moveLessonConfirm(String topicTitle, String oldTime, String newTime) {
    return '要将 $topicTitle 的课程从 $oldTime 移到 $newTime 吗？\n\n你的日程会随之更新。';
  }

  @override
  String estimatedFinish(String date) {
    return '预计完成：$date';
  }

  @override
  String subjectsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个科目',
    );
    return '$_temp0';
  }

  @override
  String get pipelineErrorTimeout => 'AI 服务超时。请检查网络连接，或换一个模型。';

  @override
  String get pipelineErrorRateLimited => '请求过于频繁，已被限制。请稍等片刻再试。';

  @override
  String get pipelineErrorInvalidApiKey => '你的 API 密钥无效或已过期。请在“设置”中更新。';

  @override
  String get pipelineErrorModelNotFound => '找不到所选模型，请换一个模型。';

  @override
  String get pipelineErrorMalformedResponse => 'AI 的回答格式有误，请重新处理。';

  @override
  String get pipelineErrorUnreadableFile => '无法读取此文件。请确认它是有效的 PDF 或文档。';

  @override
  String get pipelineErrorEncryptedFile =>
      '此文档受密码保护或已加密，无法读取内容。请移除密码，或上传未加密的副本。';

  @override
  String get pipelineErrorNoTextFound => '此文件中没有可读取的文本，可能是扫描件或纯图片文档。';

  @override
  String get pipelineErrorDuplicate => '此内容已经上传过，没有重复上传。';

  @override
  String pipelineErrorDuplicateTitle(String title) {
    return '此内容已经以“$title”上传过，没有重复上传。';
  }

  @override
  String get pipelineErrorUnexpected => '处理此上传时出了点问题，请重试。';

  @override
  String get pipelineErrorCancelled => '处理已取消。';

  @override
  String get pipelineErrorSyllabusTopicExtractionFailed =>
      '从大纲提取主题失败，没有创建任何主题。';

  @override
  String get pipelineErrorSyllabusTopicExtractionSkipped =>
      '没有选择科目，因此未提取大纲主题；题目可能没有关联主题。';

  @override
  String get pipelineErrorTopicSuggestionFailed =>
      '这个科目没有主题，也无法根据内容建议主题；题目可能没有关联主题。';

  @override
  String get pipelineErrorNoQuestionsGenerated =>
      '未能从该资料生成可用的问题。请重试，或选择其他生成模型。';

  @override
  String pipelineErrorQuestionGenerationWithoutTopic(int count) {
    return '$count 个生成的问题在保存时没有主题；这些问题不会更新主题掌握度。';
  }

  @override
  String get cancelling => '正在取消…';

  @override
  String get pipelineStageExtracting => '正在从内容中提取文本…';

  @override
  String get pipelineStageClassifyingTopic => '正在识别内容主题…';

  @override
  String get pipelineStageExtractingSyllabusTopics => '正在从大纲中提取主题…';

  @override
  String get pipelineStageSummarizing => '正在生成摘要…';

  @override
  String get pipelineStageGeneratingQuestions => '正在根据内容生成题目…';

  @override
  String get pipelineStageValidatingQuestions => '正在检查生成的题目…';

  @override
  String get pipelineStageGeneratingLesson => '正在根据内容生成课程…';

  @override
  String get pipelineStageGeneratingSlideDeck => '正在根据内容生成幻灯片…';

  @override
  String get pipelineStageGeneratingFlashcards => '正在根据内容生成抽认卡…';

  @override
  String get pipelineStageComplete => '处理完成';

  @override
  String get preparationBudget => '准备预算';

  @override
  String get preparationBudgetDesc => '控制空闲时段的准备 token 用在哪里';

  @override
  String get prepareWhileAway => '趁我不在时准备';

  @override
  String get prepareWhileAwayDesc => '在你离开时生成课程、变式题和知识库';

  @override
  String get prepCategoryPdfIngestion => 'PDF → 知识库';

  @override
  String get prepCategoryQuestionVariants => '扩充题库';

  @override
  String get prepCategoryLessonPrep => '课程准备';

  @override
  String get prepCategoryEmbeddings => '向量嵌入';

  @override
  String get prepCategoryBackground => '后台任务';

  @override
  String prepCapPercent(int percent) {
    return '$percent%';
  }

  @override
  String prepRemainingTokens(String tokens) {
    return '剩余 $tokens';
  }

  @override
  String get prepCategoryCost => '分类费用';

  @override
  String get prepBudgetDisabled => '准备预算已关闭，准备任务已暂停';

  @override
  String prepBudgetBarDetail(String cost, String remaining) {
    return '$cost · 剩余 $remaining 个 token';
  }

  @override
  String prepBudgetLoadError(String error) {
    return '无法加载您的备课预算：$error';
  }

  @override
  String get prepBudgetOverBudget => '超出预算';

  @override
  String prepBudgetTotalShare(int percent) {
    return '已分配总计：准备预算的 $percent%';
  }

  @override
  String get prepQueuedSectionTitle => '排队中的准备任务';

  @override
  String get prepDeferredQuietHours => '等待免打扰时段结束';

  @override
  String get prepDeferredSystemLoad => '等待设备降温';

  @override
  String get prepDeferredSubjectDisabled => '已暂停：这个科目的准备功能已关闭';

  @override
  String get prepDeferredBudget => '已暂停：此分类的准备预算已用完';

  @override
  String get prepDeferredToolRequested => '已暂停——备课工具要求等待';

  @override
  String get prepTryNow => '立即尝试';

  @override
  String get prepTryNowFailed => '无法启动此任务，稍后会自动重试';

  @override
  String get tokenAllocation => 'Token 分配';

  @override
  String prepTokensAlloc(String tokens, int percent) {
    return '准备 $tokens（$percent%）';
  }

  @override
  String liveTokensAlloc(String tokens, int percent) {
    return '实时 $tokens（$percent%）';
  }

  @override
  String get prepDominant => '以准备为主';

  @override
  String get liveDominant => '以实时为主';

  @override
  String get quietHoursDesc => '准备任务会在这些时段暂停，避免设备过度运行';

  @override
  String get perSubjectPrep => '按科目准备';

  @override
  String get perSubjectPrepDesc => '选择在空闲时段准备哪些科目';

  @override
  String get noSubjectsAdded => '还没有添加任何科目';

  @override
  String get clearQuietHours => '清除免打扰时段';

  @override
  String get setQuietHours => '设置免打扰时段';

  @override
  String bulkUploadEnqueued(int count, int total) {
    return '已将 $count 个文件加入后台处理队列。队列中共 $total 个。';
  }

  @override
  String get viewQueue => '查看队列';

  @override
  String get backgroundQueue => '后台队列';

  @override
  String get bulkQueuePersistenceWarning => '目前无法保存后台任务。重新启动后，排队中的任务会丢失。';

  @override
  String get clearFinishedJobs => '清除已完成';

  @override
  String get removeFile => '移除';

  @override
  String get flashcards => '抽认卡';

  @override
  String get flashcardsDescription => '复习根据你的资料生成的卡片';

  @override
  String flashcardDueCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 张卡片到期',
    );
    return '$_temp0';
  }

  @override
  String get flashcardShowAnswer => '显示答案';

  @override
  String get flashcardAgain => '重来';

  @override
  String get flashcardHard => '困难';

  @override
  String get flashcardGood => '良好';

  @override
  String get flashcardEasy => '简单';

  @override
  String studyTimeSaved(String time) {
    return '已保存 $time';
  }

  @override
  String get checkAgain => '再次检查';

  @override
  String get flashcardNoDue => '目前没有到期的抽认卡。上传资料时开启抽认卡生成，即可建立你的卡片组。';

  @override
  String flashcardReviewComplete(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '全部完成，你复习了 $count 张卡片。',
    );
    return '$_temp0';
  }

  @override
  String flashcardProgress(int current, int total) {
    return '$current / $total';
  }

  @override
  String get flashcardSaveFailed => '无法保存这次复习，请重试。';

  @override
  String get flashcardLoadFailed => '无法加载抽认卡。';

  @override
  String get generateFlashcardsFromContent => '根据内容生成抽认卡';

  @override
  String get generateFlashcardsFromContentHint => '创建用于间隔重复的翻转卡片';

  @override
  String get generateSlideDecksFromContent => '根据此内容生成幻灯片';

  @override
  String get generateSlideDecksFromContentHint => '根据这份资料创建分章节的幻灯片';

  @override
  String get aiProvider => 'AI 服务商';

  @override
  String get apiConfigDescription =>
      '选择为 AI 功能提供支持的服务，然后输入凭据。不确定的话，推荐使用 OpenRouter。';

  @override
  String apiKeyForProvider(String provider) {
    return '$provider API 密钥';
  }

  @override
  String localProviderNoKeyNeeded(String provider) {
    return '$provider 在本地运行，不需要 API 密钥。';
  }

  @override
  String get providerLabelCustom => '自定义';

  @override
  String get localProviderNoKeyHint => '本地 Ollama 不需要填写';

  @override
  String get apiKeyHintCustom => '你的 API 密钥';

  @override
  String get openAiKeyDescription =>
      '会发送给 OpenAI。前往 https://platform.openai.com/api-keys 获取密钥';

  @override
  String get customEndpointKeyDescription => '以 Bearer 令牌的形式发送到你的自定义接口。';

  @override
  String get refreshModels => '刷新可用模型';

  @override
  String get customModelEllipsis => '自定义模型…';

  @override
  String get enterModelId => '输入模型 ID';

  @override
  String get secureEndpointRequired =>
      '请输入 HTTPS 接口。只有本机（localhost）或私有 IP 地址上的 Ollama 才允许使用 HTTP。';

  @override
  String get acceptableAnswersLabel => '可接受的答案（用逗号分隔，可选）';

  @override
  String get correctAnswerRequired => '请输入正确答案';

  @override
  String questionsSavedFailedCount(int saved, int failed) {
    String _temp0 = intl.Intl.pluralLogic(
      saved,
      locale: localeName,
      other: '已保存 $saved 道题',
    );
    String _temp1 = intl.Intl.pluralLogic(
      failed,
      locale: localeName,
      other: '$failed 道保存失败',
    );
    return '$_temp0，$_temp1';
  }

  @override
  String get dataFailureStorage => '本地存储不可用，请重启应用。';

  @override
  String get dataFailureInvalidData => '保存的数据无效或无法读取。';

  @override
  String get dataFailureFileUnreadable => '无法读取该文件。';

  @override
  String get dataFailureInvalidFile => '不支持该文件格式。';

  @override
  String get dataFailureNoText => '未能提取到任何文本。';

  @override
  String get dataFailureServiceUnavailable => '所需服务不可用，请重试。';

  @override
  String get dataFailureServiceFailed => '操作失败，请重试。';

  @override
  String dataFailureNudgeCap(int cap) {
    return '已达到每日 $cap 次提醒上限。';
  }

  @override
  String get dataFailureBackupInvalid => '备份文件无效。';

  @override
  String get dataFailureBackupFailed => '无法恢复备份。';

  @override
  String get dataFailureUnknown => '出了点问题。';

  @override
  String get questionTextRequired => '请填写题目内容';

  @override
  String get optionCannotBeEmpty => '选项不能为空';

  @override
  String get transcriptionUnavailable => '转写不可用。请在“设置”中配置语音识别或 AI 模型。';

  @override
  String get transcriptionFileUnreadable => '无法读取音频文件。';

  @override
  String get transcriptionServiceFailed => '转写服务出错，请稍后重试。';

  @override
  String get transcriptionVideoUnavailable => '这个视频没有可用的文字稿。';

  @override
  String get transcriptionNoSpeech => '录音中没有检测到语音。';

  @override
  String get transcriptionUnsupportedFormat =>
      '不支持的音频格式。请将录音转换为 MP3 或 WAV，或拆分成更短的片段。';

  @override
  String transcriptionFileTooLarge(String limit) {
    return '音频文件过大，无法安全转写（上限 $limit MB）。请将录音拆分成更短的片段，或在“设置”中配置 ASR 密钥。';
  }

  @override
  String transcriptionDownloadTooLarge(String limit) {
    return '音频 URL 超过了 $limit MB 的下载上限。请下载更短的片段，或从本地导入文件。';
  }

  @override
  String get transcriptionDownloadTimeout => '下载音频超时。请重试，或先将文件下载到本地再导入。';

  @override
  String get mentorCheckinFrequency => '导师问候频率';

  @override
  String mentorCheckinFrequencyDaysValue(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '每 $count 天',
      one: '每天',
      zero: '关闭',
    );
    return '$_temp0';
  }

  @override
  String get resetLocalData => '重置本地数据';

  @override
  String get resetLocalDataTitle => '要重置本地数据吗？';

  @override
  String get resetLocalDataBody =>
      '这会永久删除本地存储密钥，以及此设备上的所有本地学习数据，且无法撤销。如果你有备份，请准备好以便之后恢复。';

  @override
  String resetLocalDataTypeToConfirm(String word) {
    return '输入 $word 以确认。';
  }

  @override
  String get resetLocalDataConfirmWord => '重置';

  @override
  String get resetLocalDataFailed => '无法重置本地数据。请重试，或重新启动应用。';

  @override
  String get localDataResetRestoreHint => '本地数据已重置。如果你有备份，可以恢复。';

  @override
  String get restoreBackup => '恢复备份';

  @override
  String get noLocalBackupsFound => '此设备上没有找到自动备份。';

  @override
  String get latestBackupLabel => '最新';

  @override
  String get browseFiles => '浏览文件';

  @override
  String get reorderTopic => '调整主题顺序';

  @override
  String get moveTopicUp => '上移';

  @override
  String get moveTopicDown => '下移';

  @override
  String get restoreRecoveryIncomplete =>
      '中断的恢复操作未能完成。部分数据可能缺失——如有需要，请在设置中恢复最新备份。';

  @override
  String insertMathSymbol(String name) {
    return '插入$name';
  }

  @override
  String get mathSymbolPower => '幂';

  @override
  String get mathSymbolSubscript => '下标';

  @override
  String get mathSymbolSquareRoot => '平方根';

  @override
  String get mathSymbolPi => '圆周率';

  @override
  String get mathSymbolTheta => 'theta';

  @override
  String get mathSymbolAlpha => 'alpha';

  @override
  String get mathSymbolBeta => 'beta';

  @override
  String get mathSymbolInfinity => '无穷大';

  @override
  String get mathSymbolSum => '求和';

  @override
  String get mathSymbolIntegral => '积分';

  @override
  String get mathSymbolFraction => '分数';

  @override
  String get mathSymbolPlusMinus => '正负号';

  @override
  String get mathSymbolTimes => '乘号';

  @override
  String get mathSymbolRightArrow => '右箭头';

  @override
  String get mathSymbolGreaterOrEqual => '大于或等于';

  @override
  String get mathSymbolLessOrEqual => '小于或等于';

  @override
  String get mathSymbolNotEqual => '不等于';

  @override
  String get notificationActionOpen => '打开';

  @override
  String get failedToLoadQuestions => '无法加载题目。';

  @override
  String get unknownLlmProvider => '无法识别已保存的 AI 提供商';

  @override
  String get agentErrorProcessingRequest => '处理您的请求时遇到错误。';

  @override
  String agentToolNotAvailable(String toolName) {
    return '我尝试使用工具\"$toolName\"，但它不可用。';
  }

  @override
  String agentIterationLimit(int maxIterations, int toolCallCount) {
    return '我已在 $maxIterations 个工具步骤后停止，未能完成（已进行 $toolCallCount 次工具调用）。请尝试更简单的请求。';
  }

  @override
  String get agentErrorDuringProcessing => '处理时发生错误。';

  @override
  String get agentEmptyReply => '我没有收到回复。请再试一次。';

  @override
  String get agentPrepDeferred => '您不在时我会准备这些内容，并在下节课前准备好。';

  @override
  String get agentMalformedReply => '由于我的回复格式不正确，我无法完成您的请求。请再试一次。';

  @override
  String get conversationHistoryTrimmed => '对话记录已截断。AI 不再可见较早的消息。';

  @override
  String get voiceStartFailed => '无法开始收听。请重试。';

  @override
  String get llmApiKeyEmpty => 'API 密钥为空';

  @override
  String get llmNoModelSelected => '未选择模型。请前往设置选择 AI 模型。';

  @override
  String get llmApiKeyInvalid => 'API 密钥无效或已过期。请在设置中更新。';

  @override
  String get llmAccessForbidden => '访问被拒绝。请检查 API 密钥权限。';

  @override
  String get llmModelNotFound => '未找到模型。请在设置中检查模型名称。';

  @override
  String get llmTooManyRequests => '请求过多。请稍候重试。';

  @override
  String llmServerError(String provider, String code) {
    return '$provider 服务器错误（HTTP $code）。请稍后重试或切换提供商。';
  }

  @override
  String llmApiError(String provider, String code) {
    return '$provider API 错误（HTTP $code）';
  }

  @override
  String get llmRateLimitExceeded => '请求过多。已超过单用户速率限制——请稍等片刻后重试。';

  @override
  String get llmBaseUrlRequired => '自定义提供商需要基础 URL';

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
    return '$correct / $total 正确';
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
      other: '$count 正确',
    );
    return '$_temp0';
  }

  @override
  String get backupNotFound => '未找到备份文件';

  @override
  String get invalidBackupFormat => '备份文件格式无效';

  @override
  String get backupPasswordRequired => '此备份已加密。请输入密码。';

  @override
  String get backupDecryptionFailed => '无法解密备份。请检查密码。';

  @override
  String get backupFromNewerSchema => '此备份由较新版本的 App 创建。请更新 StudyKing 后重试。';

  @override
  String get taskModels => '各任务的模型';

  @override
  String get taskModelsHint => '每类任务都有合适的默认模型。只有想换更便宜或更强的模型时，才需要在这里选择。';

  @override
  String get taskModelsDefault => '全部使用默认';

  @override
  String taskModelsChanged(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 类任务单独选了模型',
    );
    return '$_temp0';
  }

  @override
  String taskModelDefault(String model) {
    return '默认：$model';
  }

  @override
  String taskModelReplaced(String chosen, String used) {
    return '$chosen 做不了这类任务，改用 $used。';
  }

  @override
  String taskModelReset(String task) {
    return '恢复默认：$task';
  }

  @override
  String get taskModelTutor => '导师授课';

  @override
  String get taskModelMentor => '学习顾问与计划';

  @override
  String get taskModelClassification => '理解请求';

  @override
  String get taskModelGeneration => '生成题目与课程';

  @override
  String get taskModelSummarization => '总结';

  @override
  String get taskModelEvaluation => '批改答案';

  @override
  String get taskModelTranscription => '识别图片与扫描件';

  @override
  String get taskModelBackground => '后台准备';

  @override
  String studyWeekDays(String days) {
    return '本周学习日：$days';
  }

  @override
  String get studyWeekEmpty => '本周还没有学习记录';
}
