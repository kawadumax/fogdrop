// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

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
  String get fogsTab => 'Fogs';

  @override
  String get dropsTab => 'Drops';

  @override
  String get settingsTab => 'Settings';

  @override
  String get appearance => 'Appearance';

  @override
  String get appearanceMode => 'Display mode';

  @override
  String get appearanceModeLight => 'Light';

  @override
  String get appearanceModeSystem => 'System';

  @override
  String get appearanceModeDark => 'Dark';

  @override
  String get appearancePalette => 'Color palette';

  @override
  String get appearancePaletteStandard => 'Standard';

  @override
  String get appearancePaletteCoffee => 'Coffee';

  @override
  String get searchHint => 'Search Fogs and Drops...';

  @override
  String get composeHint => 'Type something...';

  @override
  String get saveDrop => 'Save';

  @override
  String get saveDropChanges => 'Save changes';

  @override
  String get dropSaved => 'Saved';

  @override
  String get dropEditorPlaceholder => 'Start writing your drop here...';

  @override
  String get untitledDrop => 'Untitled Drop';

  @override
  String get confirmDelete => 'Delete';

  @override
  String get cancel => 'Cancel';

  @override
  String get timelineGroupToday => 'Today';

  @override
  String get timelineGroupYesterday => 'Yesterday';

  @override
  String get timelineGroupThisWeek => 'This Week';

  @override
  String get timelineGroupThisMonth => 'This Month';

  @override
  String get timelineGroupOlder => 'Older';

  @override
  String get clearSettingsTitle => 'Clear All Data';

  @override
  String get clearSettingsWarning =>
      'Are you sure you want to delete all drops and fogs? This action cannot be undone.';

  @override
  String get newDrop => 'New Drop';

  @override
  String get timeline => 'Timeline';

  @override
  String get jumpToDate => 'Jump to Date';

  @override
  String get bookmarkedDrops => 'Bookmarked Drops';

  @override
  String get latestDrops => 'Latest Drops';

  @override
  String get error => 'Error';

  @override
  String get editDrop => 'Edit Drop';

  @override
  String get changeTimeLocation => 'Change Time/Location';

  @override
  String get removeBookmark => 'Remove Bookmark';

  @override
  String get addBookmark => 'Add Bookmark';

  @override
  String get changeTime => 'Change Time';

  @override
  String get confirm => 'Confirm';

  @override
  String get dropTitlePlaceholder => 'Drop Title';

  @override
  String get failedToSaveDrop => 'Failed to save drop: ';

  @override
  String get allDrops => 'All Drops';

  @override
  String get totalDrops => 'Total drops';

  @override
  String get loading => 'Loading...';

  @override
  String get searchDrops => 'Search drops...';

  @override
  String get createdNewest => 'Created (Newest)';

  @override
  String get updatedNewest => 'Updated (Newest)';

  @override
  String get titleAZ => 'Title (A-Z)';

  @override
  String get delete => 'Delete';

  @override
  String get deleteDrops => 'Delete Drops';

  @override
  String deleteConfirmContent(int count) {
    return 'Are you sure you want to delete the $count selected drops?';
  }

  @override
  String get deleteDropConfirmContent =>
      'Are you sure you want to delete this drop?';

  @override
  String get edit => 'Edit';

  @override
  String get untitled => 'Untitled';

  @override
  String get created => 'Created';

  @override
  String get updated => 'Updated';

  @override
  String get displayLanguage => 'Display Language';

  @override
  String get systemDefault => 'System Default';

  @override
  String get japanese => 'Japanese';

  @override
  String get english => 'English';

  @override
  String get chinese => 'Chinese';

  @override
  String get privacyPolicy => 'Privacy Policy';

  @override
  String get titleRequired => 'Please enter a title';

  @override
  String get fogDraftHint => 'Jot something down…';

  @override
  String get fogComposerTitle => 'Fog';

  @override
  String get writeFog => 'New Fog';

  @override
  String get postFog => 'Post';

  @override
  String get editFog => 'Edit Fog';

  @override
  String get saveFogEdit => 'Save Edit';

  @override
  String get fogSaveFailed =>
      'Not saved. Your draft is still here. Please try again.';

  @override
  String get fogSaveSignIn =>
      'Sign in to Fogdrop again before retrying. Your draft is still here.';

  @override
  String get fogSaveConflict =>
      'This Fog changed elsewhere. Copy your draft before reopening the latest version.';

  @override
  String get discardFogTitle => 'Discard this draft?';

  @override
  String get discardFog => 'Discard';

  @override
  String get attachFogImage => 'Attach image';

  @override
  String get fogSaveTooLong =>
      'This Fog is too long. Shorten the draft and try again.';

  @override
  String get fogSaveMissing =>
      'This Fog no longer exists. Copy your draft before closing and refresh the timeline.';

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
  String get dropTabNote => 'Note';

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
  String get cardCopyText => 'Copy text';

  @override
  String get cardCopyLink => 'Copy link';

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
  String get dropStreamBacklinks => 'Drops that link here';

  @override
  String get dropStreamSameTags => 'Same tags';

  @override
  String dropStreamMentions(String title) {
    return 'Fogs that mention $title';
  }

  @override
  String get dropStreamNoRelated =>
      'Nothing links to this Drop or shares its tags yet. Search by keyword or #tag above.';

  @override
  String get dropStreamNoLoadedRelated =>
      'Nothing related in the Fogs loaded so far.';

  @override
  String get dropStreamReasonLink => 'Link';

  @override
  String get dropStreamReasonTag => 'Tag';

  @override
  String get dropStreamReasonTitle => 'Title';

  @override
  String dropStreamShowMore(int count) {
    return 'Show $count more';
  }

  @override
  String get dropStreamShowLess => 'Show less';

  @override
  String get dropStreamGrouped => 'In parts';

  @override
  String get dropStreamTimeline => 'One list';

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
