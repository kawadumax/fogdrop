// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get dropSearchOrCreate => 'Find or create a Drop';

  @override
  String createDropWithTitle(String title) {
    return 'Create “$title”';
  }

  @override
  String get openExistingDrop => 'Open existing Drop';

  @override
  String get duplicateDropTitle => 'A Drop with this title already exists.';

  @override
  String get reservedDropName =>
      'Names starting with \"fogdrop-\" are kept for Fogdrop.';

  @override
  String get appTitle => 'FogDrop';

  @override
  String get fogsTab => 'Fog';

  @override
  String get dropsTab => 'Drop';

  @override
  String get settingsTab => '设置';

  @override
  String get appearance => '外观';

  @override
  String get appearanceMode => '显示模式';

  @override
  String get appearanceModeLight => '浅色';

  @override
  String get appearanceModeSystem => '跟随系统';

  @override
  String get appearanceModeDark => '深色';

  @override
  String get appearancePalette => '配色';

  @override
  String get appearancePaletteStandard => '标准';

  @override
  String get appearancePaletteCoffee => '咖啡';

  @override
  String get searchHint => '搜索 Fog 和 Drop...';

  @override
  String get composeHint => '输入内容...';

  @override
  String get saveDrop => '保存';

  @override
  String get saveDropChanges => '保存更改';

  @override
  String get dropSaved => '已保存';

  @override
  String get dropEditorPlaceholder => '开始编写您的 Drop...';

  @override
  String get untitledDrop => '无标题 Drop';

  @override
  String get confirmDelete => '删除';

  @override
  String get cancel => '取消';

  @override
  String get timelineGroupToday => '今天';

  @override
  String get timelineGroupYesterday => '昨天';

  @override
  String get timelineGroupThisWeek => '本周';

  @override
  String get timelineGroupThisMonth => '本月';

  @override
  String get timelineGroupOlder => '更早';

  @override
  String get clearSettingsTitle => '清除所有数据';

  @override
  String get clearSettingsWarning => '您确定要删除所有 Drop 和 Fog 吗？此操作无法撤销。';

  @override
  String get newDrop => '新建Drop';

  @override
  String get timeline => '时间线';

  @override
  String get jumpToDate => '跳转到日期';

  @override
  String get bookmarkedDrops => '书签的Drop';

  @override
  String get latestDrops => '最新的Drop';

  @override
  String get error => '错误';

  @override
  String get editDrop => '编辑 Drop';

  @override
  String get changeTimeLocation => '更改时间/地点';

  @override
  String get removeBookmark => '取消书签';

  @override
  String get addBookmark => '添加书签';

  @override
  String get changeTime => '更改时间';

  @override
  String get confirm => '确认';

  @override
  String get dropTitlePlaceholder => 'Drop 标题';

  @override
  String get failedToSaveDrop => '保存 Drop 失败: ';

  @override
  String get allDrops => '所有 Drop';

  @override
  String get totalDrops => 'Drop 总数';

  @override
  String get loading => '加载中...';

  @override
  String get searchDrops => '搜索 Drop...';

  @override
  String get createdNewest => '创建时间 (最新)';

  @override
  String get updatedNewest => '更新时间 (最新)';

  @override
  String get titleAZ => '标题 (A-Z)';

  @override
  String get delete => '删除';

  @override
  String get deleteDrops => '删除 Drop';

  @override
  String deleteConfirmContent(int count) {
    return '您确定要删除选中的 $count 个 Drop 吗？';
  }

  @override
  String get deleteDropConfirmContent => '您确定要删除这个 Drop 吗？';

  @override
  String get edit => '编辑';

  @override
  String get untitled => '无标题';

  @override
  String get created => '创建';

  @override
  String get updated => '更新';

  @override
  String get displayLanguage => '显示语言';

  @override
  String get systemDefault => '系统默认';

  @override
  String get japanese => '日语';

  @override
  String get english => '英语';

  @override
  String get chinese => '中文';

  @override
  String get privacyPolicy => '隐私政策';

  @override
  String get titleRequired => '请输入标题';

  @override
  String get fogDraftHint => 'Jot something down…';

  @override
  String get fogComposerTitle => 'Fog';

  @override
  String get writeFog => '写 Fog';

  @override
  String get postFog => '发布';

  @override
  String get editFog => '编辑 Fog';

  @override
  String get saveFogEdit => '保存修改';

  @override
  String get fogSaveFailed => '保存失败。草稿仍在，请重试。';

  @override
  String get fogSaveSignIn => '请重新登录 Fogdrop 后再试。草稿仍在。';

  @override
  String get fogSaveConflict => '此 Fog 已在其他地方更新。请先复制草稿，再打开最新版本。';

  @override
  String get discardFogTitle => '丢弃此草稿吗？';

  @override
  String get discardFog => '丢弃';

  @override
  String get attachFogImage => '添加图片';

  @override
  String get fogSaveTooLong => 'Fog 内容过长。请缩短草稿后重试。';

  @override
  String get fogSaveMissing => '此 Fog 已不存在。请先复制草稿，再关闭并刷新时间线。';

  @override
  String get fogBacklinks => 'Backlinks';

  @override
  String fogBacklinksTitle(String title) {
    return 'Backlinks to $title';
  }

  @override
  String get fogReferenceLoadFailed => 'Could not load Fogs.';

  @override
  String get fogReferenceNoLoadedMatches =>
      'No matches in the Fogs loaded so far.';

  @override
  String get fogReferenceNoMatches => 'No matching Fogs.';

  @override
  String get fogReferenceLoadOlder => 'Load older Fogs';

  @override
  String get fogTaskEditInSource =>
      'Open this Fog in Markdown to change this task safely.';

  @override
  String get fogTaskSaveConflict =>
      'This Fog changed elsewhere. Refresh the timeline before trying again.';

  @override
  String get fogTaskSaveFailed =>
      'Task status was not saved. Please try again.';

  @override
  String get refreshDrops => 'Refresh Drops';

  @override
  String get dropSyncConflict =>
      'This Drop changed on another device. Your draft is still here. Copy it before reopening the current version.';

  @override
  String get dropSyncMissing =>
      'This Drop no longer exists. Your draft is still here.';

  @override
  String get dropSyncFailed => 'Could not sync the Drop. Please try again.';

  @override
  String get dropStreamSearchHint => 'Find related Fogs by keyword or #tag';

  @override
  String get dropTabNote => '正文';

  @override
  String get dropInsertTodo => 'Insert checklist item';

  @override
  String get dropInsertLink => 'Insert Drop link';

  @override
  String get dropFormatting => 'Formatting';

  @override
  String dropListCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Drops',
      one: '1 Drop',
    );
    return '$_temp0';
  }

  @override
  String dropListSelectedCount(int count) {
    return '$count selected';
  }

  @override
  String get dropListSort => 'Sort Drops';

  @override
  String get dropListSelect => 'Select Drops';

  @override
  String get dropListEmpty => 'Create your first Drop.';

  @override
  String get dropListNoResults => 'No Drops match your filters.';

  @override
  String get dropDraftConflictTitle => 'Review the saved Drop';

  @override
  String get dropDraftConflictBody =>
      'This Drop changed after the draft was written. The saved version is shown below. Save your draft only if you want to replace it.';

  @override
  String get dropDraftSaveAnyway => 'Replace with draft';

  @override
  String get dropDraftUnavailable =>
      'Could not save a draft on this device. Use Save to keep your changes.';

  @override
  String get dropDraftStale =>
      'Local draft restored. The saved Drop changed on another screen or device.';

  @override
  String get dropDraftCleanupFailed =>
      'Drop saved, but the local draft could not be cleared.';

  @override
  String get dropDraftRestored => 'Draft restored from this device.';

  @override
  String get dropDraftDiscard => 'Discard draft';

  @override
  String get dropDraftDiscardBody =>
      'Discard the local draft and return to the saved text?';

  @override
  String get officialPluginsSection => 'Official plugins';

  @override
  String get weekdayPluginName => 'Weekday labels';

  @override
  String get weekdayPluginDescription =>
      'Show the weekday beside dates on the Timeline. No external connection.';

  @override
  String get pluginPreferencesUnavailable =>
      'Could not load or save plugin settings on this device.';

  @override
  String get pluginPreferencesRetry => 'Reload plugin settings';

  @override
  String get weatherPluginTitle => 'Weather';

  @override
  String get weatherPluginDescription =>
      'Save weather for a selected city when you open a day. Device location is not used.';

  @override
  String get weatherChooseRegion => 'Forecast city';

  @override
  String get weatherSaveFailed => 'Could not load or save weather settings.';

  @override
  String get weatherRefreshFailed =>
      'Settings saved. Weather is temporarily unavailable.';

  @override
  String get weatherClear => 'Clear';

  @override
  String get timelineBeginning => 'This is the first Fog.';

  @override
  String timelineJumpNoItems(String date) {
    return 'Nothing on $date, so this is the nearest earlier day.';
  }

  @override
  String get weatherPartlyCloudy => 'Partly cloudy';

  @override
  String get weatherCloudy => 'Cloudy';

  @override
  String get weatherFog => 'Fog';

  @override
  String get weatherSnow => 'Snow';

  @override
  String get weatherStorm => 'Thunderstorms';

  @override
  String get weatherRain => 'Rain';

  @override
  String get weatherOther => 'Weather';

  @override
  String get weatherForecast => 'Forecast';

  @override
  String get weatherEstimate => 'Past weather estimate';

  @override
  String weatherCardLabel(String city, String kind) {
    return 'Weather · $city · $kind';
  }

  @override
  String weatherTemperatures(int high, int low) {
    return 'High $high°C / Low $low°C';
  }

  @override
  String get dailyNotesPluginName => 'Daily Notes';

  @override
  String get dailyNotesPluginDescription =>
      'Open a note for any calendar date.';

  @override
  String get dailyNoteToday => 'Today’s Note';

  @override
  String get timelineCalendar => 'Calendar';

  @override
  String get timelineCalendarJump => 'Go to this day in the Timeline';

  @override
  String get timelineCalendarNote => 'Open or create Daily Note';

  @override
  String get dailyNoteChooseDate => 'Open Note by Date';

  @override
  String get dailyNoteEmpty => 'There are no Fogs on this day.';

  @override
  String get dailyNoteWriteToday => 'Write today’s note';

  @override
  String dailyNoteTodayFogCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count Fogs today',
      one: '1 Fog today',
      zero: 'No Fogs today',
    );
    return '$_temp0';
  }

  @override
  String get dailyNoteRowTitle => 'Daily Note';

  @override
  String get dailyNoteWrittenElsewhere =>
      'This day’s note was written on another device. Your draft is still here. Copy it before opening that note.';

  @override
  String get dailyNoteOpenWritten => 'Open the note';

  @override
  String get dailyNoteLinkDisabled =>
      'Enable Daily Notes in Settings to open this date link.';

  @override
  String get dropActivityTitle => 'Drop Activity';

  @override
  String get dropActivityDescription =>
      'Record new Drops and saved content changes in the timeline.';

  @override
  String get dropActivitySaveFailed =>
      'Could not change Drop Activity settings.';

  @override
  String get dropActivityLoadFailed => 'Could not load Drop Activity settings.';

  @override
  String get dropActivityOpenFailed => 'Could not open this Drop.';

  @override
  String dropActivityCreated(String value) {
    return 'Created Drop “$value”';
  }

  @override
  String dropActivityUpdated(String value) {
    return 'Updated Drop “$value”';
  }

  @override
  String dropActivityDailyCreated(String value) {
    return 'Created daily note $value';
  }

  @override
  String dropActivityDailyUpdated(String value) {
    return 'Updated daily note $value';
  }

  @override
  String get dropActivityLoadOlder => 'Load older Drop activity';

  @override
  String get editorBold => 'Bold';

  @override
  String get editorItalic => 'Italic';

  @override
  String get editorBullets => 'Bullet list';

  @override
  String get editorHeading => 'Heading';

  @override
  String get editorIndent => 'Indent';

  @override
  String get editorOutdent => 'Outdent';

  @override
  String get editorUndo => 'Undo';

  @override
  String get editorRedo => 'Redo';

  @override
  String get editorAddTask => 'Add task';

  @override
  String get editorOpenMarkdown => 'Markdown';

  @override
  String get editorOpenVisual => 'Visual editor';

  @override
  String get editorMarkdownReadOnly => 'Markdown (read only)';

  @override
  String get editorMarkdownSource => 'Markdown source';

  @override
  String get editorSourcePreserves =>
      'Source mode preserves this Markdown unchanged.';

  @override
  String get editorAddCheckbox => 'Add checkbox';

  @override
  String get editorMarkdownMenu => 'Markdown';

  @override
  String get editorPasteMarkdown => 'Paste as Markdown';

  @override
  String get editorViewMarkdown => 'View and copy as Markdown';

  @override
  String get editorPasteMarkdownHint => 'Paste Markdown here';

  @override
  String get editorInsert => 'Insert';

  @override
  String get cardCopyText => '复制文本';

  @override
  String get cardCopyLink => '复制链接';

  @override
  String weatherCopyLine(
    String date,
    String city,
    String condition,
    String temperatures,
    String kind,
  ) {
    return '$date $city $condition $temperatures · $kind';
  }

  @override
  String get dropActivityCopyFailed => 'Could not copy this Drop.';

  @override
  String get editorCopy => 'Copy';

  @override
  String get editorCopied => 'Copied';

  @override
  String get editorClose => 'Close';

  @override
  String get dropStreamSearchPrompt => 'Search this Stream by keyword or tag.';

  @override
  String get dropStreamSearchFailed => 'Could not search this Stream.';

  @override
  String get dropStreamAdvancedFilters => 'Advanced filters';

  @override
  String get dropStreamCloseFilters => 'Hide filters';

  @override
  String get timelineDropCreated => 'Drop created';

  @override
  String get timelineDropUpdated => 'Drop updated';

  @override
  String get dropStreamBacklinks => '链接到此Drop的Drop';

  @override
  String get dropStreamSameTags => '相同标签';

  @override
  String dropStreamMentions(String title) {
    return '包含「$title」的Fog';
  }

  @override
  String get dropStreamNoRelated => '还没有链接到此Drop或使用相同标签的内容。可以在上方按关键词或#标签搜索。';

  @override
  String get dropStreamNoLoadedRelated => '已加载的Fog中没有相关内容。';

  @override
  String get dropStreamReasonLink => '链接';

  @override
  String get dropStreamReasonTag => '标签';

  @override
  String get dropStreamReasonTitle => '标题';

  @override
  String dropStreamShowMore(int count) {
    return '显示更多（还有$count条）';
  }

  @override
  String get dropStreamShowLess => '收起';

  @override
  String get dropStreamGrouped => '分组显示';

  @override
  String get dropStreamTimeline => '合并为一列';

  @override
  String get dropAliases => 'Aliases';

  @override
  String dropAliasesLine(String names) {
    return '$names';
  }

  @override
  String dropAliasesSpoken(String names) {
    return 'Also called $names';
  }

  @override
  String get dropAliasSeparator => ' / ';

  @override
  String get dropAliasesHelp =>
      'Other names for this Drop. #name and [[name]] with any of them lead here too.';

  @override
  String get dropAliasAddHint => 'Add an alias';

  @override
  String get dropAliasAdd => 'Add';

  @override
  String dropAliasRemove(String name) {
    return 'Remove $name';
  }

  @override
  String get dropAliasAlreadyName => 'This Drop already has that name.';

  @override
  String get dropAliasTaken =>
      'That name is already the title or an alias of another Drop.';

  @override
  String dropRenameTitle(String old, String name) {
    return 'Rename “$old” to “$name”';
  }

  @override
  String dropRenameBody(String old, int fogs, int drops) {
    return '$fogs Fogs and $drops Drops refer to “$old”. Rewrite them to the new name? If not, the old name stays as an alias, so they still lead to this Drop.';
  }

  @override
  String get dropRenameIncomplete =>
      'Some references can\'t be rewritten, such as Mastodon posts, so the old name also stays as an alias.';

  @override
  String get dropRenameRewrite => 'Rewrite';

  @override
  String get dropRenameKeep => 'Don\'t rewrite';

  @override
  String dropRenameRewritten(int count) {
    return 'Rewrote $count references.';
  }

  @override
  String dropRenameAliasKept(String old) {
    return 'Kept “$old” as an alias.';
  }

  @override
  String dropRenameSomeFailed(int count) {
    return '$count couldn\'t be rewritten.';
  }
}
