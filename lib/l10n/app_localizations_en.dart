// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Muvakkit';

  @override
  String get nextPrayer => 'Next prayer';

  @override
  String get remainingTime => 'Time remaining';

  @override
  String get currentPrayer => 'Current prayer';

  @override
  String get today => 'Today';

  @override
  String get tomorrow => 'Tomorrow';

  @override
  String get settings => 'Settings';

  @override
  String get close => 'Close';

  @override
  String get retry => 'Retry';

  @override
  String get cancel => 'Cancel';

  @override
  String get done => 'Done';

  @override
  String get theme => 'Theme';

  @override
  String get themeSystem => 'Same as phone';

  @override
  String get themeLight => 'Light';

  @override
  String get themeDark => 'Dark';

  @override
  String get language => 'Language';

  @override
  String get languageSystem => 'Same as phone';

  @override
  String get languageTurkish => 'Türkçe';

  @override
  String get languageEnglish => 'English';

  @override
  String get location => 'Location';

  @override
  String get changeCity => 'Change city';

  @override
  String get citySearchTitle => 'Search city';

  @override
  String get citySearchHint => 'Type a city name';

  @override
  String get citySearchEmpty => 'Type a city name to search';

  @override
  String get citySearchNoResult => 'No results found';

  @override
  String cityCount(int count) {
    return '$count cities';
  }

  @override
  String get visiblePrayersTitle => 'Visible times';

  @override
  String get visiblePrayersSubtitle =>
      'Which times appear on the home screen and widgets';

  @override
  String get selectAll => 'Select all';

  @override
  String get clearAll => 'Clear all';

  @override
  String get notificationsTitle => 'Notifications';

  @override
  String get prayerNotifications => 'Prayer alerts';

  @override
  String get prayerNotificationsSubtitle =>
      'Notify when a selected prayer time begins';

  @override
  String get notifyPrayersTitle => 'Times to be notified for';

  @override
  String get persistentNotification => 'Persistent notification';

  @override
  String get persistentNotificationSubtitle =>
      'Times and countdown in the status bar';

  @override
  String get showSeconds => 'Show seconds in countdown';

  @override
  String get monthlyTitle => 'Monthly times';

  @override
  String get downloadMonth => 'Download this month';

  @override
  String downloading(int done, int total) {
    return 'Downloading… $done/$total';
  }

  @override
  String monthDownloaded(int count) {
    return '$count days downloaded and stored on your phone';
  }

  @override
  String monthPartial(int failed) {
    return '$failed days could not be downloaded, you can try again';
  }

  @override
  String monthCached(int cached, int total) {
    return '$cached of $total days available offline';
  }

  @override
  String get previousMonth => 'Previous month';

  @override
  String get nextMonth => 'Next month';

  @override
  String get errorOffline => 'No internet connection. Showing saved times.';

  @override
  String get errorNoData =>
      'No saved times for this day. Connect and download.';

  @override
  String get errorNotPublished =>
      'The calendar has not published times for these days yet.';

  @override
  String errorServer(String name) {
    return 'The $name server is not giving times right now. Try again later, or choose another calendar in settings.';
  }

  @override
  String get errorCityNotSupported =>
      'No times are available for this city. On days when the sun does not rise or set the times are undefined; please pick a nearby city.';

  @override
  String errorGeneric(String message) {
    return 'Something went wrong: $message';
  }

  @override
  String get calendarSourceTitle => 'Calendar';

  @override
  String get calendarSourceSubtitle =>
      'Times come from the calendar you pick. If Fazilet Takvimi gives no times, Osmanlı Takvimi takes over by itself. Switching between Türkiye Takvimi and Fazilet asks for the city again.';

  @override
  String sourceFull(int count) {
    return '$count times · a month can be downloaded';
  }

  @override
  String sourceLimited(int count) {
    return '$count times · yesterday, today and tomorrow only';
  }

  @override
  String sourceChangeTitle(String name) {
    return 'Switch to $name?';
  }

  @override
  String get sourceChangeBody =>
      'All times downloaded from the previous calendar will be deleted and you will need to pick your city again. The two calendars use different city lists.';

  @override
  String monthUnsupported(String name) {
    return '$name only serves yesterday, today and tomorrow, so a month cannot be downloaded. These three days refresh every time you open the app.';
  }

  @override
  String get holyDayToday => 'TODAY IS A HOLY DAY';

  @override
  String get holyDaysUpcoming => 'Upcoming holy days';

  @override
  String daysAway(int days) {
    String _temp0 = intl.Intl.pluralLogic(
      days,
      locale: localeName,
      other: 'in $days days',
      one: 'tomorrow',
      zero: 'today',
    );
    return '$_temp0';
  }

  @override
  String updateAvailable(String version) {
    return 'Update $version is available';
  }

  @override
  String get updateNow => 'Update';

  @override
  String get updateDownloading => 'Downloading…';

  @override
  String updateDownloadingPercent(int percent) {
    return 'Downloading… $percent%';
  }

  @override
  String get updateFailed => 'The update could not be installed';

  @override
  String updateCurrentVersion(String version) {
    return 'Installed version $version';
  }

  @override
  String get updateCheck => 'Check for updates';

  @override
  String get updateUpToDate => 'You are on the latest version';

  @override
  String get sourceTitle => 'Source';

  @override
  String sourceNote(String name) {
    return 'All prayer times are calculated by $name.';
  }

  @override
  String openSource(String host) {
    return 'Open $host';
  }

  @override
  String get hijriDate => 'Hijri';

  @override
  String get qiblaHourNote =>
      'At the Qibla Hour, facing the sun means facing the qibla.';

  @override
  String get permissionNotificationTitle => 'Notification permission needed';

  @override
  String get permissionNotificationBody =>
      'Prayer alerts require notification permission.';

  @override
  String get permissionExactAlarmTitle => 'Exact alarm permission';

  @override
  String get permissionExactAlarmBody =>
      'Grant the \'alarms and reminders\' permission so alerts arrive on time.';

  @override
  String get permissionBatteryTitle => 'Battery optimisation';

  @override
  String get permissionBatteryBody =>
      'If the phone puts the app to sleep, alerts may be delayed. Excluding it from battery optimisation is recommended.';

  @override
  String get grantPermission => 'Grant';

  @override
  String get later => 'Later';

  @override
  String get updateInstalling => 'Installing…';

  @override
  String get updateCheckFailed => 'Could not check for updates';

  @override
  String get reliabilityTitle => 'Keep notifications running';

  @override
  String get autostartTitle => 'Autostart';

  @override
  String get autostartSubtitle =>
      'Some phones close the app and remove the notification. Allow Muvakkit on the screen that opens.';

  @override
  String get diagnosticsTitle => 'Diagnostics';

  @override
  String get diagnosticsSubtitle =>
      'Permissions and why the app was last closed';

  @override
  String get diagnosticsCopy => 'Copy';

  @override
  String get diagnosticsCopied => 'Diagnostics copied';

  @override
  String get computedToday =>
      'Türkiye Takvimi has no times for today; these are calculated.';

  @override
  String get computedMonth =>
      '* Türkiye Takvimi has not published these days yet; times are calculated.';

  @override
  String get computedOwn =>
      'Times are calculated on the phone: imsak 19°, isha 17°, with temkin (pre-1983 method).';

  @override
  String get computedRules =>
      'The sun\'s position is NASA/JPL data. Temkin was measured from Fazilet Takvimi times. In northern cities where the sun does not sink low enough in summer, some times cannot be calculated.';

  @override
  String get sourceOwn => '18 times · pre-1983 method, calculated offline';

  @override
  String get sectionTimes => 'Times';

  @override
  String get sectionNotification => 'Notification';

  @override
  String get sectionAppearance => 'Appearance';

  @override
  String get sectionApp => 'App';

  @override
  String get city => 'City';

  @override
  String get on => 'On';

  @override
  String get off => 'Off';

  @override
  String selectedCount(int count) {
    return '$count times selected';
  }

  @override
  String onWithCount(int count) {
    return 'On · $count times';
  }

  @override
  String remainingUntil(String name) {
    return 'Until $name';
  }

  @override
  String nowTag(String name) {
    return '$name (now)';
  }

  @override
  String get reserveToday =>
      'Today\'s times could not be fetched from Fazilet Takvimi. Osmanlı Takvimi is shown instead; it switches back by itself when Fazilet returns.';

  @override
  String get reserveMonth =>
      '* Days Fazilet does not provide are shown from Osmanlı Takvimi.';

  @override
  String withReserve(String name, String reserve) {
    return '$name · backup: $reserve';
  }
}
