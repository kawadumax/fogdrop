import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_ja.dart';
import 'app_localizations_zh.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('ja'),
    Locale('zh'),
  ];

  /// No description provided for @dropSearchOrCreate.
  ///
  /// In en, this message translates to:
  /// **'Find or create a Drop'**
  String get dropSearchOrCreate;

  /// No description provided for @createDropWithTitle.
  ///
  /// In en, this message translates to:
  /// **'Create “{title}”'**
  String createDropWithTitle(String title);

  /// No description provided for @openExistingDrop.
  ///
  /// In en, this message translates to:
  /// **'Open existing Drop'**
  String get openExistingDrop;

  /// No description provided for @duplicateDropTitle.
  ///
  /// In en, this message translates to:
  /// **'A Drop with this title already exists.'**
  String get duplicateDropTitle;

  /// No description provided for @reservedDropName.
  ///
  /// In en, this message translates to:
  /// **'Names starting with \"fogdrop-\" are kept for Fogdrop.'**
  String get reservedDropName;

  /// The title of the application
  ///
  /// In en, this message translates to:
  /// **'FogDrop'**
  String get appTitle;

  /// No description provided for @fogsTab.
  ///
  /// In en, this message translates to:
  /// **'Fogs'**
  String get fogsTab;

  /// No description provided for @dropsTab.
  ///
  /// In en, this message translates to:
  /// **'Drops'**
  String get dropsTab;

  /// No description provided for @settingsTab.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settingsTab;

  /// No description provided for @appearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get appearance;

  /// No description provided for @appearanceMode.
  ///
  /// In en, this message translates to:
  /// **'Display mode'**
  String get appearanceMode;

  /// No description provided for @appearanceModeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get appearanceModeLight;

  /// No description provided for @appearanceModeSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get appearanceModeSystem;

  /// No description provided for @appearanceModeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get appearanceModeDark;

  /// No description provided for @appearancePalette.
  ///
  /// In en, this message translates to:
  /// **'Color palette'**
  String get appearancePalette;

  /// No description provided for @appearancePaletteStandard.
  ///
  /// In en, this message translates to:
  /// **'Standard'**
  String get appearancePaletteStandard;

  /// No description provided for @appearancePaletteCoffee.
  ///
  /// In en, this message translates to:
  /// **'Coffee'**
  String get appearancePaletteCoffee;

  /// No description provided for @searchHint.
  ///
  /// In en, this message translates to:
  /// **'Search Fogs and Drops...'**
  String get searchHint;

  /// No description provided for @composeHint.
  ///
  /// In en, this message translates to:
  /// **'Type something...'**
  String get composeHint;

  /// No description provided for @saveDrop.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get saveDrop;

  /// No description provided for @saveDropChanges.
  ///
  /// In en, this message translates to:
  /// **'Save changes'**
  String get saveDropChanges;

  /// No description provided for @dropSaved.
  ///
  /// In en, this message translates to:
  /// **'Saved'**
  String get dropSaved;

  /// No description provided for @dropEditorPlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Start writing your drop here...'**
  String get dropEditorPlaceholder;

  /// No description provided for @untitledDrop.
  ///
  /// In en, this message translates to:
  /// **'Untitled Drop'**
  String get untitledDrop;

  /// No description provided for @confirmDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get confirmDelete;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @timelineGroupToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get timelineGroupToday;

  /// No description provided for @timelineGroupYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get timelineGroupYesterday;

  /// No description provided for @timelineGroupThisWeek.
  ///
  /// In en, this message translates to:
  /// **'This Week'**
  String get timelineGroupThisWeek;

  /// No description provided for @timelineGroupThisMonth.
  ///
  /// In en, this message translates to:
  /// **'This Month'**
  String get timelineGroupThisMonth;

  /// No description provided for @timelineGroupOlder.
  ///
  /// In en, this message translates to:
  /// **'Older'**
  String get timelineGroupOlder;

  /// No description provided for @clearSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Clear All Data'**
  String get clearSettingsTitle;

  /// No description provided for @clearSettingsWarning.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete all drops and fogs? This action cannot be undone.'**
  String get clearSettingsWarning;

  /// No description provided for @newDrop.
  ///
  /// In en, this message translates to:
  /// **'New Drop'**
  String get newDrop;

  /// No description provided for @timeline.
  ///
  /// In en, this message translates to:
  /// **'Timeline'**
  String get timeline;

  /// No description provided for @jumpToDate.
  ///
  /// In en, this message translates to:
  /// **'Jump to Date'**
  String get jumpToDate;

  /// No description provided for @bookmarkedDrops.
  ///
  /// In en, this message translates to:
  /// **'Bookmarked Drops'**
  String get bookmarkedDrops;

  /// No description provided for @latestDrops.
  ///
  /// In en, this message translates to:
  /// **'Latest Drops'**
  String get latestDrops;

  /// No description provided for @error.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get error;

  /// No description provided for @editDrop.
  ///
  /// In en, this message translates to:
  /// **'Edit Drop'**
  String get editDrop;

  /// No description provided for @changeTimeLocation.
  ///
  /// In en, this message translates to:
  /// **'Change Time/Location'**
  String get changeTimeLocation;

  /// No description provided for @removeBookmark.
  ///
  /// In en, this message translates to:
  /// **'Remove Bookmark'**
  String get removeBookmark;

  /// No description provided for @addBookmark.
  ///
  /// In en, this message translates to:
  /// **'Add Bookmark'**
  String get addBookmark;

  /// No description provided for @changeTime.
  ///
  /// In en, this message translates to:
  /// **'Change Time'**
  String get changeTime;

  /// No description provided for @confirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get confirm;

  /// No description provided for @dropTitlePlaceholder.
  ///
  /// In en, this message translates to:
  /// **'Drop Title'**
  String get dropTitlePlaceholder;

  /// No description provided for @failedToSaveDrop.
  ///
  /// In en, this message translates to:
  /// **'Failed to save drop: '**
  String get failedToSaveDrop;

  /// No description provided for @allDrops.
  ///
  /// In en, this message translates to:
  /// **'All Drops'**
  String get allDrops;

  /// No description provided for @totalDrops.
  ///
  /// In en, this message translates to:
  /// **'Total drops'**
  String get totalDrops;

  /// No description provided for @loading.
  ///
  /// In en, this message translates to:
  /// **'Loading...'**
  String get loading;

  /// No description provided for @searchDrops.
  ///
  /// In en, this message translates to:
  /// **'Search drops...'**
  String get searchDrops;

  /// No description provided for @createdNewest.
  ///
  /// In en, this message translates to:
  /// **'Created (Newest)'**
  String get createdNewest;

  /// No description provided for @updatedNewest.
  ///
  /// In en, this message translates to:
  /// **'Updated (Newest)'**
  String get updatedNewest;

  /// No description provided for @titleAZ.
  ///
  /// In en, this message translates to:
  /// **'Title (A-Z)'**
  String get titleAZ;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @deleteDrops.
  ///
  /// In en, this message translates to:
  /// **'Delete Drops'**
  String get deleteDrops;

  /// No description provided for @deleteConfirmContent.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete the {count} selected drops?'**
  String deleteConfirmContent(int count);

  /// No description provided for @deleteDropConfirmContent.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete this drop?'**
  String get deleteDropConfirmContent;

  /// No description provided for @edit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get edit;

  /// No description provided for @untitled.
  ///
  /// In en, this message translates to:
  /// **'Untitled'**
  String get untitled;

  /// No description provided for @created.
  ///
  /// In en, this message translates to:
  /// **'Created'**
  String get created;

  /// No description provided for @updated.
  ///
  /// In en, this message translates to:
  /// **'Updated'**
  String get updated;

  /// No description provided for @displayLanguage.
  ///
  /// In en, this message translates to:
  /// **'Display Language'**
  String get displayLanguage;

  /// No description provided for @systemDefault.
  ///
  /// In en, this message translates to:
  /// **'System Default'**
  String get systemDefault;

  /// No description provided for @japanese.
  ///
  /// In en, this message translates to:
  /// **'Japanese'**
  String get japanese;

  /// No description provided for @english.
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get english;

  /// No description provided for @chinese.
  ///
  /// In en, this message translates to:
  /// **'Chinese'**
  String get chinese;

  /// No description provided for @privacyPolicy.
  ///
  /// In en, this message translates to:
  /// **'Privacy Policy'**
  String get privacyPolicy;

  /// No description provided for @titleRequired.
  ///
  /// In en, this message translates to:
  /// **'Please enter a title'**
  String get titleRequired;

  /// No description provided for @fogDraftHint.
  ///
  /// In en, this message translates to:
  /// **'Jot something down…'**
  String get fogDraftHint;

  /// No description provided for @fogComposerTitle.
  ///
  /// In en, this message translates to:
  /// **'Fog'**
  String get fogComposerTitle;

  /// No description provided for @writeFog.
  ///
  /// In en, this message translates to:
  /// **'New Fog'**
  String get writeFog;

  /// No description provided for @postFog.
  ///
  /// In en, this message translates to:
  /// **'Post'**
  String get postFog;

  /// No description provided for @editFog.
  ///
  /// In en, this message translates to:
  /// **'Edit Fog'**
  String get editFog;

  /// No description provided for @saveFogEdit.
  ///
  /// In en, this message translates to:
  /// **'Save Edit'**
  String get saveFogEdit;

  /// No description provided for @fogSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Not saved. Your draft is still here. Please try again.'**
  String get fogSaveFailed;

  /// No description provided for @fogSaveSignIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in to Fogdrop again before retrying. Your draft is still here.'**
  String get fogSaveSignIn;

  /// No description provided for @fogSaveConflict.
  ///
  /// In en, this message translates to:
  /// **'This Fog changed elsewhere. Copy your draft before reopening the latest version.'**
  String get fogSaveConflict;

  /// No description provided for @discardFogTitle.
  ///
  /// In en, this message translates to:
  /// **'Discard this draft?'**
  String get discardFogTitle;

  /// No description provided for @discardFog.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get discardFog;

  /// No description provided for @attachFogImage.
  ///
  /// In en, this message translates to:
  /// **'Attach image'**
  String get attachFogImage;

  /// No description provided for @fogSaveTooLong.
  ///
  /// In en, this message translates to:
  /// **'This Fog is too long. Shorten the draft and try again.'**
  String get fogSaveTooLong;

  /// No description provided for @fogSaveMissing.
  ///
  /// In en, this message translates to:
  /// **'This Fog no longer exists. Copy your draft before closing and refresh the timeline.'**
  String get fogSaveMissing;

  /// No description provided for @fogBacklinks.
  ///
  /// In en, this message translates to:
  /// **'Backlinks'**
  String get fogBacklinks;

  /// No description provided for @fogBacklinksTitle.
  ///
  /// In en, this message translates to:
  /// **'Backlinks to {title}'**
  String fogBacklinksTitle(String title);

  /// No description provided for @fogReferenceLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load Fogs.'**
  String get fogReferenceLoadFailed;

  /// No description provided for @fogReferenceNoLoadedMatches.
  ///
  /// In en, this message translates to:
  /// **'No matches in the Fogs loaded so far.'**
  String get fogReferenceNoLoadedMatches;

  /// No description provided for @fogReferenceNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No matching Fogs.'**
  String get fogReferenceNoMatches;

  /// No description provided for @fogReferenceLoadOlder.
  ///
  /// In en, this message translates to:
  /// **'Load older Fogs'**
  String get fogReferenceLoadOlder;

  /// No description provided for @fogTaskEditInSource.
  ///
  /// In en, this message translates to:
  /// **'Open this Fog in Markdown to change this task safely.'**
  String get fogTaskEditInSource;

  /// No description provided for @fogTaskSaveConflict.
  ///
  /// In en, this message translates to:
  /// **'This Fog changed elsewhere. Refresh the timeline before trying again.'**
  String get fogTaskSaveConflict;

  /// No description provided for @fogTaskSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Task status was not saved. Please try again.'**
  String get fogTaskSaveFailed;

  /// No description provided for @refreshDrops.
  ///
  /// In en, this message translates to:
  /// **'Refresh Drops'**
  String get refreshDrops;

  /// No description provided for @dropSyncConflict.
  ///
  /// In en, this message translates to:
  /// **'This Drop changed on another device. Your draft is still here. Copy it before reopening the current version.'**
  String get dropSyncConflict;

  /// No description provided for @dropSyncMissing.
  ///
  /// In en, this message translates to:
  /// **'This Drop no longer exists. Your draft is still here.'**
  String get dropSyncMissing;

  /// No description provided for @dropSyncFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not sync the Drop. Please try again.'**
  String get dropSyncFailed;

  /// No description provided for @dropStreamSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Find related Fogs by keyword or #tag'**
  String get dropStreamSearchHint;

  /// No description provided for @dropTabNote.
  ///
  /// In en, this message translates to:
  /// **'Note'**
  String get dropTabNote;

  /// No description provided for @dropInsertTodo.
  ///
  /// In en, this message translates to:
  /// **'Insert checklist item'**
  String get dropInsertTodo;

  /// No description provided for @dropInsertLink.
  ///
  /// In en, this message translates to:
  /// **'Insert Drop link'**
  String get dropInsertLink;

  /// No description provided for @dropFormatting.
  ///
  /// In en, this message translates to:
  /// **'Formatting'**
  String get dropFormatting;

  /// No description provided for @dropListCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, one{1 Drop} other{{count} Drops}}'**
  String dropListCount(int count);

  /// No description provided for @dropListSelectedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String dropListSelectedCount(int count);

  /// No description provided for @dropListSort.
  ///
  /// In en, this message translates to:
  /// **'Sort Drops'**
  String get dropListSort;

  /// No description provided for @dropListSelect.
  ///
  /// In en, this message translates to:
  /// **'Select Drops'**
  String get dropListSelect;

  /// No description provided for @dropListEmpty.
  ///
  /// In en, this message translates to:
  /// **'Create your first Drop.'**
  String get dropListEmpty;

  /// No description provided for @dropListNoResults.
  ///
  /// In en, this message translates to:
  /// **'No Drops match your filters.'**
  String get dropListNoResults;

  /// No description provided for @dropDraftConflictTitle.
  ///
  /// In en, this message translates to:
  /// **'Review the saved Drop'**
  String get dropDraftConflictTitle;

  /// No description provided for @dropDraftConflictBody.
  ///
  /// In en, this message translates to:
  /// **'This Drop changed after the draft was written. The saved version is shown below. Save your draft only if you want to replace it.'**
  String get dropDraftConflictBody;

  /// No description provided for @dropDraftSaveAnyway.
  ///
  /// In en, this message translates to:
  /// **'Replace with draft'**
  String get dropDraftSaveAnyway;

  /// No description provided for @dropDraftUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Could not save a draft on this device. Use Save to keep your changes.'**
  String get dropDraftUnavailable;

  /// No description provided for @dropDraftStale.
  ///
  /// In en, this message translates to:
  /// **'Local draft restored. The saved Drop changed on another screen or device.'**
  String get dropDraftStale;

  /// No description provided for @dropDraftCleanupFailed.
  ///
  /// In en, this message translates to:
  /// **'Drop saved, but the local draft could not be cleared.'**
  String get dropDraftCleanupFailed;

  /// No description provided for @dropDraftRestored.
  ///
  /// In en, this message translates to:
  /// **'Draft restored from this device.'**
  String get dropDraftRestored;

  /// No description provided for @dropDraftDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard draft'**
  String get dropDraftDiscard;

  /// No description provided for @dropDraftDiscardBody.
  ///
  /// In en, this message translates to:
  /// **'Discard the local draft and return to the saved text?'**
  String get dropDraftDiscardBody;

  /// No description provided for @officialPluginsSection.
  ///
  /// In en, this message translates to:
  /// **'Official plugins'**
  String get officialPluginsSection;

  /// No description provided for @weekdayPluginName.
  ///
  /// In en, this message translates to:
  /// **'Weekday labels'**
  String get weekdayPluginName;

  /// No description provided for @weekdayPluginDescription.
  ///
  /// In en, this message translates to:
  /// **'Show the weekday beside dates on the Timeline. No external connection.'**
  String get weekdayPluginDescription;

  /// No description provided for @pluginPreferencesUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Could not load or save plugin settings on this device.'**
  String get pluginPreferencesUnavailable;

  /// No description provided for @pluginPreferencesRetry.
  ///
  /// In en, this message translates to:
  /// **'Reload plugin settings'**
  String get pluginPreferencesRetry;

  /// No description provided for @weatherPluginTitle.
  ///
  /// In en, this message translates to:
  /// **'Weather'**
  String get weatherPluginTitle;

  /// No description provided for @weatherPluginDescription.
  ///
  /// In en, this message translates to:
  /// **'Save weather for a selected city when you open a day. Device location is not used.'**
  String get weatherPluginDescription;

  /// No description provided for @weatherChooseRegion.
  ///
  /// In en, this message translates to:
  /// **'Forecast city'**
  String get weatherChooseRegion;

  /// No description provided for @weatherSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load or save weather settings.'**
  String get weatherSaveFailed;

  /// No description provided for @weatherRefreshFailed.
  ///
  /// In en, this message translates to:
  /// **'Settings saved. Weather is temporarily unavailable.'**
  String get weatherRefreshFailed;

  /// No description provided for @weatherClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get weatherClear;

  /// No description provided for @timelineBeginning.
  ///
  /// In en, this message translates to:
  /// **'This is the first Fog.'**
  String get timelineBeginning;

  /// No description provided for @timelineJumpNoItems.
  ///
  /// In en, this message translates to:
  /// **'Nothing on {date}, so this is the nearest earlier day.'**
  String timelineJumpNoItems(String date);

  /// No description provided for @weatherPartlyCloudy.
  ///
  /// In en, this message translates to:
  /// **'Partly cloudy'**
  String get weatherPartlyCloudy;

  /// No description provided for @weatherCloudy.
  ///
  /// In en, this message translates to:
  /// **'Cloudy'**
  String get weatherCloudy;

  /// No description provided for @weatherFog.
  ///
  /// In en, this message translates to:
  /// **'Fog'**
  String get weatherFog;

  /// No description provided for @weatherSnow.
  ///
  /// In en, this message translates to:
  /// **'Snow'**
  String get weatherSnow;

  /// No description provided for @weatherStorm.
  ///
  /// In en, this message translates to:
  /// **'Thunderstorms'**
  String get weatherStorm;

  /// No description provided for @weatherRain.
  ///
  /// In en, this message translates to:
  /// **'Rain'**
  String get weatherRain;

  /// No description provided for @weatherOther.
  ///
  /// In en, this message translates to:
  /// **'Weather'**
  String get weatherOther;

  /// No description provided for @weatherForecast.
  ///
  /// In en, this message translates to:
  /// **'Forecast'**
  String get weatherForecast;

  /// No description provided for @weatherEstimate.
  ///
  /// In en, this message translates to:
  /// **'Past weather estimate'**
  String get weatherEstimate;

  /// No description provided for @weatherCardLabel.
  ///
  /// In en, this message translates to:
  /// **'Weather · {city} · {kind}'**
  String weatherCardLabel(String city, String kind);

  /// No description provided for @weatherTemperatures.
  ///
  /// In en, this message translates to:
  /// **'High {high}°C / Low {low}°C'**
  String weatherTemperatures(int high, int low);

  /// No description provided for @dailyNotesPluginName.
  ///
  /// In en, this message translates to:
  /// **'Daily Notes'**
  String get dailyNotesPluginName;

  /// No description provided for @dailyNotesPluginDescription.
  ///
  /// In en, this message translates to:
  /// **'Open a note for any calendar date.'**
  String get dailyNotesPluginDescription;

  /// No description provided for @dailyNoteToday.
  ///
  /// In en, this message translates to:
  /// **'Today’s Note'**
  String get dailyNoteToday;

  /// No description provided for @timelineCalendar.
  ///
  /// In en, this message translates to:
  /// **'Calendar'**
  String get timelineCalendar;

  /// No description provided for @timelineCalendarJump.
  ///
  /// In en, this message translates to:
  /// **'Go to this day in the Timeline'**
  String get timelineCalendarJump;

  /// No description provided for @timelineCalendarNote.
  ///
  /// In en, this message translates to:
  /// **'Open or create Daily Note'**
  String get timelineCalendarNote;

  /// No description provided for @dailyNoteChooseDate.
  ///
  /// In en, this message translates to:
  /// **'Open Note by Date'**
  String get dailyNoteChooseDate;

  /// No description provided for @dailyNoteEmpty.
  ///
  /// In en, this message translates to:
  /// **'There are no Fogs on this day.'**
  String get dailyNoteEmpty;

  /// No description provided for @dailyNoteWriteToday.
  ///
  /// In en, this message translates to:
  /// **'Write today’s note'**
  String get dailyNoteWriteToday;

  /// No description provided for @dailyNoteTodayFogCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =0{No Fogs today} =1{1 Fog today} other{{count} Fogs today}}'**
  String dailyNoteTodayFogCount(int count);

  /// No description provided for @dailyNoteRowTitle.
  ///
  /// In en, this message translates to:
  /// **'Daily Note'**
  String get dailyNoteRowTitle;

  /// No description provided for @dailyNoteWrittenElsewhere.
  ///
  /// In en, this message translates to:
  /// **'This day’s note was written on another device. Your draft is still here. Copy it before opening that note.'**
  String get dailyNoteWrittenElsewhere;

  /// No description provided for @dailyNoteOpenWritten.
  ///
  /// In en, this message translates to:
  /// **'Open the note'**
  String get dailyNoteOpenWritten;

  /// No description provided for @dailyNoteLinkDisabled.
  ///
  /// In en, this message translates to:
  /// **'Enable Daily Notes in Settings to open this date link.'**
  String get dailyNoteLinkDisabled;

  /// No description provided for @dropActivityTitle.
  ///
  /// In en, this message translates to:
  /// **'Drop Activity'**
  String get dropActivityTitle;

  /// No description provided for @dropActivityDescription.
  ///
  /// In en, this message translates to:
  /// **'Record new Drops and saved content changes in the timeline.'**
  String get dropActivityDescription;

  /// No description provided for @dropActivitySaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not change Drop Activity settings.'**
  String get dropActivitySaveFailed;

  /// No description provided for @dropActivityLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load Drop Activity settings.'**
  String get dropActivityLoadFailed;

  /// No description provided for @dropActivityOpenFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not open this Drop.'**
  String get dropActivityOpenFailed;

  /// No description provided for @dropActivityCreated.
  ///
  /// In en, this message translates to:
  /// **'Created Drop “{value}”'**
  String dropActivityCreated(String value);

  /// No description provided for @dropActivityUpdated.
  ///
  /// In en, this message translates to:
  /// **'Updated Drop “{value}”'**
  String dropActivityUpdated(String value);

  /// No description provided for @dropActivityDailyCreated.
  ///
  /// In en, this message translates to:
  /// **'Created daily note {value}'**
  String dropActivityDailyCreated(String value);

  /// No description provided for @dropActivityDailyUpdated.
  ///
  /// In en, this message translates to:
  /// **'Updated daily note {value}'**
  String dropActivityDailyUpdated(String value);

  /// No description provided for @dropActivityLoadOlder.
  ///
  /// In en, this message translates to:
  /// **'Load older Drop activity'**
  String get dropActivityLoadOlder;

  /// No description provided for @editorBold.
  ///
  /// In en, this message translates to:
  /// **'Bold'**
  String get editorBold;

  /// No description provided for @editorItalic.
  ///
  /// In en, this message translates to:
  /// **'Italic'**
  String get editorItalic;

  /// No description provided for @editorBullets.
  ///
  /// In en, this message translates to:
  /// **'Bullet list'**
  String get editorBullets;

  /// No description provided for @editorHeading.
  ///
  /// In en, this message translates to:
  /// **'Heading'**
  String get editorHeading;

  /// No description provided for @editorIndent.
  ///
  /// In en, this message translates to:
  /// **'Indent'**
  String get editorIndent;

  /// No description provided for @editorOutdent.
  ///
  /// In en, this message translates to:
  /// **'Outdent'**
  String get editorOutdent;

  /// No description provided for @editorUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get editorUndo;

  /// No description provided for @editorRedo.
  ///
  /// In en, this message translates to:
  /// **'Redo'**
  String get editorRedo;

  /// No description provided for @editorAddTask.
  ///
  /// In en, this message translates to:
  /// **'Add task'**
  String get editorAddTask;

  /// No description provided for @editorOpenMarkdown.
  ///
  /// In en, this message translates to:
  /// **'Markdown'**
  String get editorOpenMarkdown;

  /// No description provided for @editorOpenVisual.
  ///
  /// In en, this message translates to:
  /// **'Visual editor'**
  String get editorOpenVisual;

  /// No description provided for @editorMarkdownReadOnly.
  ///
  /// In en, this message translates to:
  /// **'Markdown (read only)'**
  String get editorMarkdownReadOnly;

  /// No description provided for @editorMarkdownSource.
  ///
  /// In en, this message translates to:
  /// **'Markdown source'**
  String get editorMarkdownSource;

  /// No description provided for @editorSourcePreserves.
  ///
  /// In en, this message translates to:
  /// **'Source mode preserves this Markdown unchanged.'**
  String get editorSourcePreserves;

  /// No description provided for @editorAddCheckbox.
  ///
  /// In en, this message translates to:
  /// **'Add checkbox'**
  String get editorAddCheckbox;

  /// No description provided for @editorMarkdownMenu.
  ///
  /// In en, this message translates to:
  /// **'Markdown'**
  String get editorMarkdownMenu;

  /// No description provided for @editorPasteMarkdown.
  ///
  /// In en, this message translates to:
  /// **'Paste as Markdown'**
  String get editorPasteMarkdown;

  /// No description provided for @editorViewMarkdown.
  ///
  /// In en, this message translates to:
  /// **'View and copy as Markdown'**
  String get editorViewMarkdown;

  /// No description provided for @editorPasteMarkdownHint.
  ///
  /// In en, this message translates to:
  /// **'Paste Markdown here'**
  String get editorPasteMarkdownHint;

  /// No description provided for @editorInsert.
  ///
  /// In en, this message translates to:
  /// **'Insert'**
  String get editorInsert;

  /// No description provided for @cardCopyText.
  ///
  /// In en, this message translates to:
  /// **'Copy text'**
  String get cardCopyText;

  /// No description provided for @cardCopyLink.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get cardCopyLink;

  /// One line of a weather card copied as text, e.g. 'Dec 26, 2026 Fukuoka Clear High 12°C / Low 5°C · Forecast'.
  ///
  /// In en, this message translates to:
  /// **'{date} {city} {condition} {temperatures} · {kind}'**
  String weatherCopyLine(
    String date,
    String city,
    String condition,
    String temperatures,
    String kind,
  );

  /// No description provided for @dropActivityCopyFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not copy this Drop.'**
  String get dropActivityCopyFailed;

  /// No description provided for @editorCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get editorCopy;

  /// No description provided for @editorCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get editorCopied;

  /// No description provided for @editorClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get editorClose;

  /// No description provided for @dropStreamSearchPrompt.
  ///
  /// In en, this message translates to:
  /// **'Search this Stream by keyword or tag.'**
  String get dropStreamSearchPrompt;

  /// No description provided for @dropStreamSearchFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not search this Stream.'**
  String get dropStreamSearchFailed;

  /// No description provided for @dropStreamAdvancedFilters.
  ///
  /// In en, this message translates to:
  /// **'Advanced filters'**
  String get dropStreamAdvancedFilters;

  /// No description provided for @dropStreamCloseFilters.
  ///
  /// In en, this message translates to:
  /// **'Hide filters'**
  String get dropStreamCloseFilters;

  /// No description provided for @timelineDropCreated.
  ///
  /// In en, this message translates to:
  /// **'Drop created'**
  String get timelineDropCreated;

  /// No description provided for @timelineDropUpdated.
  ///
  /// In en, this message translates to:
  /// **'Drop updated'**
  String get timelineDropUpdated;

  /// No description provided for @dropStreamBacklinks.
  ///
  /// In en, this message translates to:
  /// **'Drops that link here'**
  String get dropStreamBacklinks;

  /// No description provided for @dropStreamSameTags.
  ///
  /// In en, this message translates to:
  /// **'Same tags'**
  String get dropStreamSameTags;

  /// No description provided for @dropStreamMentions.
  ///
  /// In en, this message translates to:
  /// **'Fogs that mention {title}'**
  String dropStreamMentions(String title);

  /// No description provided for @dropStreamNoRelated.
  ///
  /// In en, this message translates to:
  /// **'Nothing links to this Drop or shares its tags yet. Search by keyword or #tag above.'**
  String get dropStreamNoRelated;

  /// No description provided for @dropStreamNoLoadedRelated.
  ///
  /// In en, this message translates to:
  /// **'Nothing related in the Fogs loaded so far.'**
  String get dropStreamNoLoadedRelated;

  /// No description provided for @dropStreamReasonLink.
  ///
  /// In en, this message translates to:
  /// **'Link'**
  String get dropStreamReasonLink;

  /// No description provided for @dropStreamReasonTag.
  ///
  /// In en, this message translates to:
  /// **'Tag'**
  String get dropStreamReasonTag;

  /// No description provided for @dropStreamReasonTitle.
  ///
  /// In en, this message translates to:
  /// **'Title'**
  String get dropStreamReasonTitle;

  /// No description provided for @dropStreamShowMore.
  ///
  /// In en, this message translates to:
  /// **'Show {count} more'**
  String dropStreamShowMore(int count);

  /// No description provided for @dropStreamShowLess.
  ///
  /// In en, this message translates to:
  /// **'Show less'**
  String get dropStreamShowLess;

  /// No description provided for @dropStreamGrouped.
  ///
  /// In en, this message translates to:
  /// **'In parts'**
  String get dropStreamGrouped;

  /// No description provided for @dropStreamTimeline.
  ///
  /// In en, this message translates to:
  /// **'One list'**
  String get dropStreamTimeline;

  /// No description provided for @dropAliases.
  ///
  /// In en, this message translates to:
  /// **'Aliases'**
  String get dropAliases;

  /// No description provided for @dropAliasesLine.
  ///
  /// In en, this message translates to:
  /// **'{names}'**
  String dropAliasesLine(String names);

  /// No description provided for @dropAliasesSpoken.
  ///
  /// In en, this message translates to:
  /// **'Also called {names}'**
  String dropAliasesSpoken(String names);

  /// No description provided for @dropAliasSeparator.
  ///
  /// In en, this message translates to:
  /// **' / '**
  String get dropAliasSeparator;

  /// No description provided for @dropAliasesHelp.
  ///
  /// In en, this message translates to:
  /// **'Other names for this Drop. #name and [[name]] with any of them lead here too.'**
  String get dropAliasesHelp;

  /// No description provided for @dropAliasAddHint.
  ///
  /// In en, this message translates to:
  /// **'Add an alias'**
  String get dropAliasAddHint;

  /// No description provided for @dropAliasAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get dropAliasAdd;

  /// No description provided for @dropAliasRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}'**
  String dropAliasRemove(String name);

  /// No description provided for @dropAliasAlreadyName.
  ///
  /// In en, this message translates to:
  /// **'This Drop already has that name.'**
  String get dropAliasAlreadyName;

  /// No description provided for @dropAliasTaken.
  ///
  /// In en, this message translates to:
  /// **'That name is already the title or an alias of another Drop.'**
  String get dropAliasTaken;

  /// No description provided for @dropRenameTitle.
  ///
  /// In en, this message translates to:
  /// **'Rename “{old}” to “{name}”'**
  String dropRenameTitle(String old, String name);

  /// No description provided for @dropRenameBody.
  ///
  /// In en, this message translates to:
  /// **'{fogs} Fogs and {drops} Drops refer to “{old}”. Rewrite them to the new name? If not, the old name stays as an alias, so they still lead to this Drop.'**
  String dropRenameBody(String old, int fogs, int drops);

  /// No description provided for @dropRenameIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Some references can\'t be rewritten, such as Mastodon posts, so the old name also stays as an alias.'**
  String get dropRenameIncomplete;

  /// No description provided for @dropRenameRewrite.
  ///
  /// In en, this message translates to:
  /// **'Rewrite'**
  String get dropRenameRewrite;

  /// No description provided for @dropRenameKeep.
  ///
  /// In en, this message translates to:
  /// **'Don\'t rewrite'**
  String get dropRenameKeep;

  /// No description provided for @dropRenameRewritten.
  ///
  /// In en, this message translates to:
  /// **'Rewrote {count} references.'**
  String dropRenameRewritten(int count);

  /// No description provided for @dropRenameAliasKept.
  ///
  /// In en, this message translates to:
  /// **'Kept “{old}” as an alias.'**
  String dropRenameAliasKept(String old);

  /// No description provided for @dropRenameSomeFailed.
  ///
  /// In en, this message translates to:
  /// **'{count} couldn\'t be rewritten.'**
  String dropRenameSomeFailed(int count);
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'ja', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'ja':
      return AppLocalizationsJa();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
