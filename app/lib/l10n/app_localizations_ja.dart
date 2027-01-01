// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Japanese (`ja`).
class AppLocalizationsJa extends AppLocalizations {
  AppLocalizationsJa([String locale = 'ja']) : super(locale);

  @override
  String get dropSearchOrCreate => 'Dropを探す・作る';

  @override
  String createDropWithTitle(String title) {
    return '「$title」を作成';
  }

  @override
  String get openExistingDrop => '既存のDropを開く';

  @override
  String get duplicateDropTitle => '同名のDropがあります。';

  @override
  String get reservedDropName => '「fogdrop-」で始まる名前は Fogdrop が使うので、付けられません。';

  @override
  String get appTitle => 'FogDrop';

  @override
  String get fogsTab => 'Fog';

  @override
  String get dropsTab => 'Drop';

  @override
  String get settingsTab => 'Settings';

  @override
  String get appearance => '外観';

  @override
  String get appearanceMode => '表示モード';

  @override
  String get appearanceModeLight => 'ライト';

  @override
  String get appearanceModeSystem => '自動';

  @override
  String get appearanceModeDark => 'ダーク';

  @override
  String get appearancePalette => '配色';

  @override
  String get appearancePaletteStandard => '標準';

  @override
  String get appearancePaletteCoffee => 'コーヒー';

  @override
  String get searchHint => 'Fog・Dropを検索...';

  @override
  String get composeHint => '何か入力してください...';

  @override
  String get saveDrop => '保存';

  @override
  String get saveDropChanges => '変更を保存';

  @override
  String get dropSaved => '保存済み';

  @override
  String get dropEditorPlaceholder => 'Dropを記述しましょう...';

  @override
  String get untitledDrop => '無題のDrop';

  @override
  String get confirmDelete => '削除する';

  @override
  String get cancel => 'キャンセル';

  @override
  String get timelineGroupToday => '今日';

  @override
  String get timelineGroupYesterday => '昨日';

  @override
  String get timelineGroupThisWeek => '今週';

  @override
  String get timelineGroupThisMonth => '今月';

  @override
  String get timelineGroupOlder => 'それ以前';

  @override
  String get clearSettingsTitle => '全データを消去';

  @override
  String get clearSettingsWarning => 'すべてのDropとFogを削除してもよろしいですか？この操作は取り消せません。';

  @override
  String get newDrop => '新規Drop';

  @override
  String get timeline => 'Timeline';

  @override
  String get jumpToDate => '日付へジャンプ';

  @override
  String get bookmarkedDrops => 'ブックマークしたDrop';

  @override
  String get latestDrops => '最近のDrop';

  @override
  String get error => 'エラー';

  @override
  String get editDrop => 'Dropを編集';

  @override
  String get changeTimeLocation => '時間・場所を変更';

  @override
  String get removeBookmark => 'ブックマークを解除';

  @override
  String get addBookmark => 'ブックマークに追加';

  @override
  String get changeTime => '時間を変更';

  @override
  String get confirm => '決定';

  @override
  String get dropTitlePlaceholder => 'Dropのタイトル';

  @override
  String get failedToSaveDrop => 'Dropの保存に失敗しました: ';

  @override
  String get allDrops => 'すべてのDrop';

  @override
  String get totalDrops => '合計 Drop数';

  @override
  String get loading => '読込中...';

  @override
  String get searchDrops => 'Dropを検索...';

  @override
  String get createdNewest => '作成日時 (新しい順)';

  @override
  String get updatedNewest => '更新日時 (新しい順)';

  @override
  String get titleAZ => 'タイトル (昇順)';

  @override
  String get delete => '削除';

  @override
  String get deleteDrops => 'Dropを削除';

  @override
  String deleteConfirmContent(int count) {
    return '選択した $count 件のDropを削除してもよろしいですか？';
  }

  @override
  String get deleteDropConfirmContent => 'このDropを削除してもよろしいですか？';

  @override
  String get edit => '編集';

  @override
  String get untitled => '無題';

  @override
  String get created => '作成';

  @override
  String get updated => '更新';

  @override
  String get displayLanguage => '表示言語';

  @override
  String get systemDefault => 'システムデフォルト';

  @override
  String get japanese => '日本語';

  @override
  String get english => '英語';

  @override
  String get chinese => '中国語';

  @override
  String get privacyPolicy => 'プライバシーポリシー';

  @override
  String get titleRequired => 'タイトルを入力してください';

  @override
  String get fogDraftHint => 'ひとこと残す…';

  @override
  String get fogComposerTitle => 'Fog';

  @override
  String get writeFog => 'Fogを書く';

  @override
  String get postFog => '投稿';

  @override
  String get editFog => 'Fogを編集';

  @override
  String get saveFogEdit => '変更を保存';

  @override
  String get fogSaveFailed => '保存できませんでした。下書きは残っています。もう一度お試しください。';

  @override
  String get fogSaveSignIn => 'Fogdropにログインし直してから再試行してください。下書きは残っています。';

  @override
  String get fogSaveConflict => '別の場所でこのFogが更新されました。下書きをコピーしてから最新版を開き直してください。';

  @override
  String get discardFogTitle => 'この下書きを破棄しますか？';

  @override
  String get discardFog => '破棄する';

  @override
  String get attachFogImage => '画像を添付';

  @override
  String get fogSaveTooLong => 'Fogの本文が長すぎます。下書きを短くしてから再試行してください。';

  @override
  String get fogSaveMissing => 'このFogは削除されています。下書きをコピーしてから閉じ、タイムラインを更新してください。';

  @override
  String get fogBacklinks => 'バックリンク';

  @override
  String fogBacklinksTitle(String title) {
    return '「$title」へのバックリンク';
  }

  @override
  String get fogReferenceLoadFailed => 'Fogを読み込めませんでした。';

  @override
  String get fogReferenceNoLoadedMatches => '読み込み済みのFogには一致するものがありません。';

  @override
  String get fogReferenceNoMatches => '一致するFogはありません。';

  @override
  String get fogReferenceLoadOlder => '以前のFogを読み込む';

  @override
  String get fogTaskEditInSource => 'このタスクはFogのMarkdown編集画面で変更してください。';

  @override
  String get fogTaskSaveConflict =>
      'このFogは別の端末などで変更されました。タイムラインを更新してからお試しください。';

  @override
  String get fogTaskSaveFailed => 'タスクの状態を保存できませんでした。もう一度お試しください。';

  @override
  String get refreshDrops => 'Dropを更新';

  @override
  String get dropSyncConflict =>
      '別の端末でこのDropが更新されました。編集中の内容はそのままです。コピーしてから最新版を開き直してください。';

  @override
  String get dropSyncMissing => 'このDropは削除されています。編集中の内容はそのままです。';

  @override
  String get dropSyncFailed => 'Dropを同期できませんでした。もう一度お試しください。';

  @override
  String get dropStreamSearchHint => 'Stream内を検索';

  @override
  String get dropTabNote => '本文';

  @override
  String get dropInsertTodo => 'チェック項目を追加';

  @override
  String get dropInsertLink => 'Dropへのリンクを挿入';

  @override
  String get dropFormatting => '書式';

  @override
  String dropListCount(int count) {
    return '$count件';
  }

  @override
  String dropListSelectedCount(int count) {
    return '$count件を選択中';
  }

  @override
  String get dropListSort => '並べ替え';

  @override
  String get dropListSelect => 'Dropを選択';

  @override
  String get dropListEmpty => '最初のDropを作ってみましょう。';

  @override
  String get dropListNoResults => '条件に合うDropはありません。';

  @override
  String get dropDraftConflictTitle => '保存済みのDropを確認';

  @override
  String get dropDraftConflictBody =>
      '下書きを作成した後にDropが更新されました。以下の保存済みの内容を、下書きで上書きしてよいか確認してください。';

  @override
  String get dropDraftSaveAnyway => '下書きで上書き';

  @override
  String get dropDraftUnavailable => '端末に下書きを保存できません。変更を残すには「保存」を押してください。';

  @override
  String get dropDraftStale => '端末の下書きを復元しました。保存済みのDropには別の変更があります。';

  @override
  String get dropDraftCleanupFailed => 'Dropは保存できましたが、端末の下書きを削除できませんでした。';

  @override
  String get dropDraftRestored => '端末の下書きを復元しました。';

  @override
  String get dropDraftDiscard => '下書きを破棄';

  @override
  String get dropDraftDiscardBody => '端末の下書きを破棄し、保存済みの内容に戻しますか？';

  @override
  String get officialPluginsSection => '公式プラグイン';

  @override
  String get weekdayPluginName => '曜日の表示';

  @override
  String get weekdayPluginDescription =>
      'タイムラインの日付のそばに曜日を表示します。外部サービスには接続しません。';

  @override
  String get pluginPreferencesUnavailable => 'この端末のプラグイン設定を読み込み・保存できませんでした。';

  @override
  String get pluginPreferencesRetry => 'プラグイン設定を読み込み直す';

  @override
  String get weatherPluginTitle => '天気';

  @override
  String get weatherPluginDescription =>
      '開いた日の天気を選んだ都市で取得・保存します。端末の位置情報は使いません。';

  @override
  String get weatherChooseRegion => '予報を見る都市';

  @override
  String get weatherSaveFailed => '天気の設定を読み込み・保存できませんでした。';

  @override
  String get weatherRefreshFailed => '設定は保存しました。現在、天気を取得できません。';

  @override
  String get weatherClear => '晴れ';

  @override
  String get timelineBeginning => 'ここが、最初のFogです。';

  @override
  String timelineJumpNoItems(String date) {
    return '$date の項目はないので、その前の日を表示しています。';
  }

  @override
  String get weatherPartlyCloudy => '晴れ時々くもり';

  @override
  String get weatherCloudy => 'くもり';

  @override
  String get weatherFog => '霧';

  @override
  String get weatherSnow => '雪';

  @override
  String get weatherStorm => '雷雨';

  @override
  String get weatherRain => '雨';

  @override
  String get weatherOther => '天気';

  @override
  String get weatherForecast => '予報';

  @override
  String get weatherEstimate => '過去の天気（推定）';

  @override
  String weatherCardLabel(String city, String kind) {
    return '天気 · $city · $kind';
  }

  @override
  String weatherTemperatures(int high, int low) {
    return '最高 $high℃ / 最低 $low℃';
  }

  @override
  String get dailyNotesPluginName => 'デイリーノート';

  @override
  String get dailyNotesPluginDescription => '日付ごとのノートを開けます。';

  @override
  String get dailyNoteToday => '今日のノート';

  @override
  String get timelineCalendar => 'カレンダー';

  @override
  String get timelineCalendarJump => 'この日のタイムラインへ移動';

  @override
  String get timelineCalendarNote => 'デイリーノートを開く・作成';

  @override
  String get dailyNoteChooseDate => '日付でノートを開く';

  @override
  String get dailyNoteEmpty => 'この日の Fog はありません。';

  @override
  String get dailyNoteWriteToday => '今日のノートを書く';

  @override
  String dailyNoteTodayFogCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '今日の Fog $count 件',
      zero: '今日の Fog はまだありません',
    );
    return '$_temp0';
  }

  @override
  String get dailyNoteRowTitle => 'デイリーノート';

  @override
  String get dailyNoteWrittenElsewhere =>
      'この日のノートは別の端末で書かれました。編集中の内容はそのままです。コピーしてから、そのノートを開いてください。';

  @override
  String get dailyNoteOpenWritten => 'ノートを開く';

  @override
  String get dailyNoteLinkDisabled => '日付リンクを開くには、設定でデイリーノートをオンにしてください。';

  @override
  String get dropActivityTitle => 'Drop アクティビティ';

  @override
  String get dropActivityDescription => 'Drop の作成や内容を変更した保存をタイムラインに記録します。';

  @override
  String get dropActivitySaveFailed => 'Drop アクティビティの設定を変更できませんでした。';

  @override
  String get dropActivityLoadFailed => 'Drop アクティビティの設定を読み込めませんでした。';

  @override
  String get dropActivityOpenFailed => 'この Drop を開けませんでした。';

  @override
  String dropActivityCreated(String value) {
    return 'Drop「$value」を作成しました';
  }

  @override
  String dropActivityUpdated(String value) {
    return 'Drop「$value」を更新しました';
  }

  @override
  String dropActivityDailyCreated(String value) {
    return 'デイリーノート $value を作成しました';
  }

  @override
  String dropActivityDailyUpdated(String value) {
    return 'デイリーノート $value を更新しました';
  }

  @override
  String get dropActivityLoadOlder => '以前の Drop アクティビティを読み込む';

  @override
  String get editorBold => '太字';

  @override
  String get editorItalic => '斜体';

  @override
  String get editorBullets => '箇条書き';

  @override
  String get editorHeading => '見出し';

  @override
  String get editorIndent => '字下げ';

  @override
  String get editorOutdent => '字下げを戻す';

  @override
  String get editorUndo => '元に戻す';

  @override
  String get editorRedo => 'やり直す';

  @override
  String get editorAddTask => 'タスクを追加';

  @override
  String get editorOpenMarkdown => 'Markdownで編集';

  @override
  String get editorOpenVisual => 'ビジュアル編集';

  @override
  String get editorMarkdownReadOnly => 'Markdown（読み取り専用）';

  @override
  String get editorMarkdownSource => 'Markdownソース';

  @override
  String get editorSourcePreserves => 'このMarkdownはソース表示でそのまま保持されます。';

  @override
  String get editorAddCheckbox => 'チェックボックスを追加';

  @override
  String get editorMarkdownMenu => 'Markdown';

  @override
  String get editorPasteMarkdown => 'Markdownとして貼り付け';

  @override
  String get editorViewMarkdown => 'Markdownで見る・コピー';

  @override
  String get editorPasteMarkdownHint => 'ここにMarkdownを貼り付けます';

  @override
  String get editorInsert => '挿入';

  @override
  String get cardCopyText => 'テキストをコピー';

  @override
  String get cardCopyLink => 'リンクをコピー';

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
  String get dropActivityCopyFailed => 'この Drop をコピーできませんでした。';

  @override
  String get editorCopy => 'コピー';

  @override
  String get editorCopied => 'コピーしました';

  @override
  String get editorClose => '閉じる';

  @override
  String get dropStreamSearchPrompt => 'キーワードやタグでStreamを検索できます。';

  @override
  String get dropStreamSearchFailed => 'Streamを検索できませんでした。';

  @override
  String get dropStreamAdvancedFilters => '詳細フィルター';

  @override
  String get dropStreamCloseFilters => 'フィルターを閉じる';

  @override
  String get timelineDropCreated => 'Drop を作成';

  @override
  String get timelineDropUpdated => 'Drop を更新';

  @override
  String get dropStreamBacklinks => 'このDropへのリンク';

  @override
  String get dropStreamSameTags => '同じタグ';

  @override
  String dropStreamMentions(String title) {
    return '「$title」を含むFog';
  }

  @override
  String get dropStreamNoRelated =>
      'このDropへのリンクや同じタグはまだありません。上の検索欄でキーワードや#タグを探せます。';

  @override
  String get dropStreamNoLoadedRelated => '読み込み済みのFogには関連するものがありません。';

  @override
  String get dropStreamReasonLink => 'リンク';

  @override
  String get dropStreamReasonTag => 'タグ';

  @override
  String get dropStreamReasonTitle => 'タイトル';

  @override
  String dropStreamShowMore(int count) {
    return 'もっと見る（あと$count件）';
  }

  @override
  String get dropStreamShowLess => 'たたむ';

  @override
  String get dropStreamGrouped => '区切って表示';

  @override
  String get dropStreamTimeline => '1本にまとめて表示';

  @override
  String get dropAliases => 'エイリアス';

  @override
  String dropAliasesLine(String names) {
    return '$names';
  }

  @override
  String dropAliasesSpoken(String names) {
    return 'エイリアス: $names';
  }

  @override
  String get dropAliasSeparator => ' / ';

  @override
  String get dropAliasesHelp =>
      'この Drop のほかの名前です。どの名前の #タグ や [[リンク]] からも、この Drop が開きます。';

  @override
  String get dropAliasAddHint => 'エイリアスを足す';

  @override
  String get dropAliasAdd => '足す';

  @override
  String dropAliasRemove(String name) {
    return '$name を外す';
  }

  @override
  String get dropAliasAlreadyName => 'この Drop にもうある名前です。';

  @override
  String get dropAliasTaken => 'その名前は、ほかの Drop の題かエイリアスです。';

  @override
  String dropRenameTitle(String old, String name) {
    return '「$old」を「$name」に改名';
  }

  @override
  String dropRenameBody(String old, int fogs, int drops) {
    return '「$old」を参照している Fog が $fogs 件、Drop が $drops 件あります。新しい名前に書き換えますか？書き換えない場合は旧名をエイリアスに残し、古い参照からもこの Drop が開くようにします。';
  }

  @override
  String get dropRenameIncomplete =>
      'Mastodon の投稿など書き換えられない参照もあるため、旧名はエイリアスにも残します。';

  @override
  String get dropRenameRewrite => '書き換える';

  @override
  String get dropRenameKeep => '書き換えない';

  @override
  String dropRenameRewritten(int count) {
    return '$count 件の参照を書き換えました。';
  }

  @override
  String dropRenameAliasKept(String old) {
    return '旧名「$old」をエイリアスに残しました。';
  }

  @override
  String dropRenameSomeFailed(int count) {
    return '$count 件は書き換えられませんでした。';
  }
}
