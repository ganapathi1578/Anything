import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show GlobalMaterialLocalizations;
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_hi.dart';
import 'app_localizations_te.dart';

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

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations)!;
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegates.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        ...GlobalMaterialLocalizations.delegates,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('hi'),
    Locale('te'),
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'Anything'**
  String get appTitle;

  /// No description provided for @navHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get navHome;

  /// No description provided for @navIndex.
  ///
  /// In en, this message translates to:
  /// **'Index'**
  String get navIndex;

  /// No description provided for @navCapture.
  ///
  /// In en, this message translates to:
  /// **'Capture'**
  String get navCapture;

  /// No description provided for @navSearch.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get navSearch;

  /// No description provided for @navSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get navSettings;

  /// No description provided for @emptyTitle.
  ///
  /// In en, this message translates to:
  /// **'Give it information.'**
  String get emptyTitle;

  /// No description provided for @emptySubtitle.
  ///
  /// In en, this message translates to:
  /// **'Paste text, import a CSV, capture a photo, or speak. Anything turns it into an interactive workspace — offline first.'**
  String get emptySubtitle;

  /// No description provided for @emptyCta.
  ///
  /// In en, this message translates to:
  /// **'Capture Information'**
  String get emptyCta;

  /// No description provided for @trySamples.
  ///
  /// In en, this message translates to:
  /// **'Try optional sample data'**
  String get trySamples;

  /// No description provided for @sampleBadge.
  ///
  /// In en, this message translates to:
  /// **'Sample'**
  String get sampleBadge;

  /// No description provided for @recentWorkspaces.
  ///
  /// In en, this message translates to:
  /// **'Workspaces'**
  String get recentWorkspaces;

  /// No description provided for @pinnedComponents.
  ///
  /// In en, this message translates to:
  /// **'Pinned'**
  String get pinnedComponents;

  /// No description provided for @upcomingEvents.
  ///
  /// In en, this message translates to:
  /// **'Upcoming'**
  String get upcomingEvents;

  /// No description provided for @importantTasks.
  ///
  /// In en, this message translates to:
  /// **'Tasks'**
  String get importantTasks;

  /// No description provided for @captureSheetTitle.
  ///
  /// In en, this message translates to:
  /// **'Add Information'**
  String get captureSheetTitle;

  /// No description provided for @captureTakePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take photograph'**
  String get captureTakePhoto;

  /// No description provided for @captureSelectPhoto.
  ///
  /// In en, this message translates to:
  /// **'Select photograph'**
  String get captureSelectPhoto;

  /// No description provided for @captureSelectDocument.
  ///
  /// In en, this message translates to:
  /// **'Select document / PDF'**
  String get captureSelectDocument;

  /// No description provided for @captureRecordVoice.
  ///
  /// In en, this message translates to:
  /// **'Record voice'**
  String get captureRecordVoice;

  /// No description provided for @capturePasteText.
  ///
  /// In en, this message translates to:
  /// **'Paste text'**
  String get capturePasteText;

  /// No description provided for @captureImportCsv.
  ///
  /// In en, this message translates to:
  /// **'Import CSV'**
  String get captureImportCsv;

  /// No description provided for @captureAddManual.
  ///
  /// In en, this message translates to:
  /// **'Add manually'**
  String get captureAddManual;

  /// No description provided for @captureHint.
  ///
  /// In en, this message translates to:
  /// **'Paste a receipt, timetable, syllabus, shop register, or any notes...'**
  String get captureHint;

  /// No description provided for @organizeAction.
  ///
  /// In en, this message translates to:
  /// **'Organize'**
  String get organizeAction;

  /// No description provided for @searchHint.
  ///
  /// In en, this message translates to:
  /// **'Search records, workspaces, or ask...'**
  String get searchHint;

  /// No description provided for @saveSearchView.
  ///
  /// In en, this message translates to:
  /// **'Save view'**
  String get saveSearchView;

  /// No description provided for @noResults.
  ///
  /// In en, this message translates to:
  /// **'No matching records yet.'**
  String get noResults;

  /// No description provided for @modeLocal.
  ///
  /// In en, this message translates to:
  /// **'LOCAL MODE'**
  String get modeLocal;

  /// No description provided for @modeSarvam.
  ///
  /// In en, this message translates to:
  /// **'SARVAM MODE'**
  String get modeSarvam;

  /// No description provided for @modeOfflineHint.
  ///
  /// In en, this message translates to:
  /// **'Zero API credits used. Runs deterministically on-device.'**
  String get modeOfflineHint;

  /// No description provided for @settingsAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get settingsAppearance;

  /// No description provided for @settingsLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get settingsLanguage;

  /// No description provided for @settingsAiBudget.
  ///
  /// In en, this message translates to:
  /// **'AI & Credit Budget'**
  String get settingsAiBudget;

  /// No description provided for @settingsData.
  ///
  /// In en, this message translates to:
  /// **'Data & Samples'**
  String get settingsData;

  /// No description provided for @settingsThemeMode.
  ///
  /// In en, this message translates to:
  /// **'Theme Mode'**
  String get settingsThemeMode;

  /// No description provided for @themeSystem.
  ///
  /// In en, this message translates to:
  /// **'Follow System'**
  String get themeSystem;

  /// No description provided for @themeLight.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get themeLight;

  /// No description provided for @themeDark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get themeDark;

  /// No description provided for @themeAmoled.
  ///
  /// In en, this message translates to:
  /// **'AMOLED Black'**
  String get themeAmoled;

  /// No description provided for @accentColor.
  ///
  /// In en, this message translates to:
  /// **'Accent Color'**
  String get accentColor;

  /// No description provided for @density.
  ///
  /// In en, this message translates to:
  /// **'Density'**
  String get density;

  /// No description provided for @densityCompact.
  ///
  /// In en, this message translates to:
  /// **'Compact'**
  String get densityCompact;

  /// No description provided for @densityNormal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get densityNormal;

  /// No description provided for @densityComfortable.
  ///
  /// In en, this message translates to:
  /// **'Comfortable'**
  String get densityComfortable;

  /// No description provided for @fontScale.
  ///
  /// In en, this message translates to:
  /// **'Text Size'**
  String get fontScale;

  /// No description provided for @cardRadius.
  ///
  /// In en, this message translates to:
  /// **'Corner Radius'**
  String get cardRadius;

  /// No description provided for @menuComment.
  ///
  /// In en, this message translates to:
  /// **'Comment'**
  String get menuComment;

  /// No description provided for @menuEdit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get menuEdit;

  /// No description provided for @menuPin.
  ///
  /// In en, this message translates to:
  /// **'Pin'**
  String get menuPin;

  /// No description provided for @menuUnpin.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
  String get menuUnpin;

  /// No description provided for @menuChangeViz.
  ///
  /// In en, this message translates to:
  /// **'Change visualization'**
  String get menuChangeViz;

  /// No description provided for @menuViewSource.
  ///
  /// In en, this message translates to:
  /// **'View source'**
  String get menuViewSource;

  /// No description provided for @menuRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore previous version'**
  String get menuRestore;

  /// No description provided for @menuRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get menuRemove;

  /// No description provided for @menuReadAloud.
  ///
  /// In en, this message translates to:
  /// **'Read aloud'**
  String get menuReadAloud;

  /// No description provided for @confirmDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete workspace?'**
  String get confirmDeleteTitle;

  /// No description provided for @confirmDeleteBody.
  ///
  /// In en, this message translates to:
  /// **'This removes the workspace and its structured records from this device.'**
  String get confirmDeleteBody;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @undo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get undo;

  /// No description provided for @addRecord.
  ///
  /// In en, this message translates to:
  /// **'Add record'**
  String get addRecord;

  /// No description provided for @duplicateWarning.
  ///
  /// In en, this message translates to:
  /// **'Exact duplicate detected — skipped creating duplicate records.'**
  String get duplicateWarning;

  /// No description provided for @removeSamples.
  ///
  /// In en, this message translates to:
  /// **'Remove sample data'**
  String get removeSamples;

  /// No description provided for @backendUrl.
  ///
  /// In en, this message translates to:
  /// **'Backend URL'**
  String get backendUrl;

  /// No description provided for @nlCustomizeHint.
  ///
  /// In en, this message translates to:
  /// **'Try: \"Make everything dark\" or \"Use teal accent\"'**
  String get nlCustomizeHint;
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
      <String>['en', 'hi', 'te'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'hi':
      return AppLocalizationsHi();
    case 'te':
      return AppLocalizationsTe();
  }

  throw FlutterError(
    'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
