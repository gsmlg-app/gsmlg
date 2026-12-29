import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_ar.dart';
import 'app_localizations_cs.dart';
import 'app_localizations_de.dart';
import 'app_localizations_en.dart';
import 'app_localizations_es.dart';
import 'app_localizations_fr.dart';
import 'app_localizations_it.dart';
import 'app_localizations_ja.dart';
import 'app_localizations_ko.dart';
import 'app_localizations_ru.dart';
import 'app_localizations_uk.dart';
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
/// import 'gen_l10n/app_localizations.dart';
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
    Locale('ar'),
    Locale('cs'),
    Locale('de'),
    Locale('en'),
    Locale('es'),
    Locale('fr'),
    Locale('it'),
    Locale('ja'),
    Locale('ko'),
    Locale('ru'),
    Locale('uk'),
    Locale('zh'),
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hans'),
    Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant')
  ];

  /// User-visible state of a goal, plan step, run, request or delivery. Unrecognized states are displayed verbatim.
  ///
  /// In en, this message translates to:
  /// **'{status, select, queued{Queued} active{Active} pending{Pending} running{Running} waiting{Waiting} paused{Paused} blocked{Blocked} completed{Completed} cancelled{Cancelled} failed{Failed} interrupted{Interrupted} accepted{Accepted} applying{Applying} applied{Applied} finished{Finished} expired{Expired} denied{Denied} skipped{Skipped} attention{Needs attention} sending{Sending} delivered{Delivered} unknown{Unknown} other{{status}}}'**
  String agentStatusLabel(String status);

  /// No description provided for @agentMobileHostLimits.
  ///
  /// In en, this message translates to:
  /// **'Local work runs in the foreground. Use a desktop host for persistent shell jobs and schedules.'**
  String get agentMobileHostLimits;

  /// No description provided for @agentVerificationCommand.
  ///
  /// In en, this message translates to:
  /// **'Verification command'**
  String get agentVerificationCommand;

  /// No description provided for @agentCommandArguments.
  ///
  /// In en, this message translates to:
  /// **'Arguments (JSON array)'**
  String get agentCommandArguments;

  /// No description provided for @agentAddCheck.
  ///
  /// In en, this message translates to:
  /// **'Add check'**
  String get agentAddCheck;

  /// No description provided for @agentChildRoles.
  ///
  /// In en, this message translates to:
  /// **'Allow child role'**
  String get agentChildRoles;

  /// No description provided for @agentBudget.
  ///
  /// In en, this message translates to:
  /// **'Task budget'**
  String get agentBudget;

  /// No description provided for @agentModelSteps.
  ///
  /// In en, this message translates to:
  /// **'Model steps'**
  String get agentModelSteps;

  /// No description provided for @agentExtendBudget.
  ///
  /// In en, this message translates to:
  /// **'Add 25 steps, 100 tool calls and one hour'**
  String get agentExtendBudget;

  /// No description provided for @agentMemoryAccess.
  ///
  /// In en, this message translates to:
  /// **'Memory access'**
  String get agentMemoryAccess;

  /// No description provided for @agentMemoryRead.
  ///
  /// In en, this message translates to:
  /// **'Read'**
  String get agentMemoryRead;

  /// No description provided for @agentMemoryWrite.
  ///
  /// In en, this message translates to:
  /// **'Write'**
  String get agentMemoryWrite;

  /// No description provided for @agentGateway.
  ///
  /// In en, this message translates to:
  /// **'Agent Gateway'**
  String get agentGateway;

  /// No description provided for @agentGatewayLocal.
  ///
  /// In en, this message translates to:
  /// **'Host on this computer'**
  String get agentGatewayLocal;

  /// No description provided for @agentGatewayRemote.
  ///
  /// In en, this message translates to:
  /// **'Remote host'**
  String get agentGatewayRemote;

  /// No description provided for @agentGatewayPair.
  ///
  /// In en, this message translates to:
  /// **'Pair device'**
  String get agentGatewayPair;

  /// No description provided for @agentGatewayDevice.
  ///
  /// In en, this message translates to:
  /// **'Device name'**
  String get agentGatewayDevice;

  /// No description provided for @agentGatewayToken.
  ///
  /// In en, this message translates to:
  /// **'Device credential'**
  String get agentGatewayToken;

  /// No description provided for @agentGatewayFile.
  ///
  /// In en, this message translates to:
  /// **'Project file'**
  String get agentGatewayFile;

  /// No description provided for @agentGatewayRequests.
  ///
  /// In en, this message translates to:
  /// **'Device requests'**
  String get agentGatewayRequests;

  /// No description provided for @agentChannels.
  ///
  /// In en, this message translates to:
  /// **'Notification channels'**
  String get agentChannels;

  /// No description provided for @agentChannelEndpoint.
  ///
  /// In en, this message translates to:
  /// **'Delivery URL'**
  String get agentChannelEndpoint;

  /// No description provided for @agentChannelSecret.
  ///
  /// In en, this message translates to:
  /// **'Signing secret'**
  String get agentChannelSecret;

  /// No description provided for @agentChannelDelivery.
  ///
  /// In en, this message translates to:
  /// **'Schedule notifications'**
  String get agentChannelDelivery;

  /// No description provided for @agentAutomation.
  ///
  /// In en, this message translates to:
  /// **'Automation'**
  String get agentAutomation;

  /// No description provided for @agentScheduleTiming.
  ///
  /// In en, this message translates to:
  /// **'Schedule type'**
  String get agentScheduleTiming;

  /// No description provided for @agentScheduleOnce.
  ///
  /// In en, this message translates to:
  /// **'Once'**
  String get agentScheduleOnce;

  /// No description provided for @agentScheduleInterval.
  ///
  /// In en, this message translates to:
  /// **'Interval'**
  String get agentScheduleInterval;

  /// No description provided for @agentScheduleMinutes.
  ///
  /// In en, this message translates to:
  /// **'Interval (minutes)'**
  String get agentScheduleMinutes;

  /// No description provided for @agentScheduleFirst.
  ///
  /// In en, this message translates to:
  /// **'Start time (ISO 8601 with time zone)'**
  String get agentScheduleFirst;

  /// No description provided for @agentScheduleTimeout.
  ///
  /// In en, this message translates to:
  /// **'Timeout (minutes)'**
  String get agentScheduleTimeout;

  /// No description provided for @agentScheduleRetries.
  ///
  /// In en, this message translates to:
  /// **'Retries after inference failure'**
  String get agentScheduleRetries;

  /// No description provided for @agentScheduleStart.
  ///
  /// In en, this message translates to:
  /// **'Active from hour (0–23)'**
  String get agentScheduleStart;

  /// No description provided for @agentScheduleEnd.
  ///
  /// In en, this message translates to:
  /// **'Active until hour (0–23)'**
  String get agentScheduleEnd;

  /// No description provided for @agentScheduleOverlap.
  ///
  /// In en, this message translates to:
  /// **'Allow overlapping runs'**
  String get agentScheduleOverlap;

  /// No description provided for @agentScheduleCatchUp.
  ///
  /// In en, this message translates to:
  /// **'Run once after a missed occurrence'**
  String get agentScheduleCatchUp;

  /// No description provided for @agentScheduleReuse.
  ///
  /// In en, this message translates to:
  /// **'Reuse this conversation'**
  String get agentScheduleReuse;

  /// No description provided for @agentAutomationCron.
  ///
  /// In en, this message translates to:
  /// **'Cron expression (5 fields)'**
  String get agentAutomationCron;

  /// No description provided for @agentAutomationZone.
  ///
  /// In en, this message translates to:
  /// **'Time zone'**
  String get agentAutomationZone;

  /// No description provided for @agentNoGitChanges.
  ///
  /// In en, this message translates to:
  /// **'No tracked changes'**
  String get agentNoGitChanges;

  /// No description provided for @agentModelRetainResponse.
  ///
  /// In en, this message translates to:
  /// **'Allow the provider to store responses for recovery'**
  String get agentModelRetainResponse;

  /// No description provided for @agentModelRouting.
  ///
  /// In en, this message translates to:
  /// **'Model routing'**
  String get agentModelRouting;

  /// No description provided for @agentModelContextLimit.
  ///
  /// In en, this message translates to:
  /// **'Context window (tokens)'**
  String get agentModelContextLimit;

  /// No description provided for @agentModelFallbackAdd.
  ///
  /// In en, this message translates to:
  /// **'Add fallback model'**
  String get agentModelFallbackAdd;

  /// No description provided for @agentModelFallbackToCloud.
  ///
  /// In en, this message translates to:
  /// **'Allow local to cloud fallback'**
  String get agentModelFallbackToCloud;

  /// No description provided for @agentModelFallbackToLocal.
  ///
  /// In en, this message translates to:
  /// **'Allow cloud to local fallback'**
  String get agentModelFallbackToLocal;

  /// No description provided for @agentModelTools.
  ///
  /// In en, this message translates to:
  /// **'Tool calls'**
  String get agentModelTools;

  /// No description provided for @agentModelImages.
  ///
  /// In en, this message translates to:
  /// **'Image input'**
  String get agentModelImages;

  /// No description provided for @agentModelJson.
  ///
  /// In en, this message translates to:
  /// **'Structured output'**
  String get agentModelJson;

  /// No description provided for @agentKeepSessionJobs.
  ///
  /// In en, this message translates to:
  /// **'Keep session processes after each run'**
  String get agentKeepSessionJobs;

  /// No description provided for @agentProcessInput.
  ///
  /// In en, this message translates to:
  /// **'Process input'**
  String get agentProcessInput;

  /// No description provided for @agentSendProcessInput.
  ///
  /// In en, this message translates to:
  /// **'Send input'**
  String get agentSendProcessInput;

  /// No description provided for @agentProcessExitCode.
  ///
  /// In en, this message translates to:
  /// **'Exit code'**
  String get agentProcessExitCode;

  /// No description provided for @agentProcessStarting.
  ///
  /// In en, this message translates to:
  /// **'Starting'**
  String get agentProcessStarting;

  /// No description provided for @agentProcessRunning.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get agentProcessRunning;

  /// No description provided for @agentProcessStopping.
  ///
  /// In en, this message translates to:
  /// **'Stopping'**
  String get agentProcessStopping;

  /// No description provided for @agentProcessCompleted.
  ///
  /// In en, this message translates to:
  /// **'Completed'**
  String get agentProcessCompleted;

  /// No description provided for @agentProcessFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get agentProcessFailed;

  /// No description provided for @agentProcessUnknown.
  ///
  /// In en, this message translates to:
  /// **'Unknown'**
  String get agentProcessUnknown;

  /// No description provided for @agentPluginsTitle.
  ///
  /// In en, this message translates to:
  /// **'Plugins'**
  String get agentPluginsTitle;

  /// No description provided for @agentPluginImport.
  ///
  /// In en, this message translates to:
  /// **'Import plugin folder'**
  String get agentPluginImport;

  /// No description provided for @agentPluginUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update plugin'**
  String get agentPluginUpdate;

  /// No description provided for @agentPluginDesktopOnly.
  ///
  /// In en, this message translates to:
  /// **'Requires a desktop host'**
  String get agentPluginDesktopOnly;

  /// No description provided for @agentGoals.
  ///
  /// In en, this message translates to:
  /// **'Persistent tasks'**
  String get agentGoals;

  /// No description provided for @agentGoalOutcome.
  ///
  /// In en, this message translates to:
  /// **'Goal'**
  String get agentGoalOutcome;

  /// No description provided for @agentGoalFilePath.
  ///
  /// In en, this message translates to:
  /// **'Verification file'**
  String get agentGoalFilePath;

  /// No description provided for @agentGoalExpectedText.
  ///
  /// In en, this message translates to:
  /// **'Required text in file'**
  String get agentGoalExpectedText;

  /// No description provided for @agentGoalStart.
  ///
  /// In en, this message translates to:
  /// **'Start task'**
  String get agentGoalStart;

  /// No description provided for @agentGoalChooseWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Choose a workspace for this session first.'**
  String get agentGoalChooseWorkspace;

  /// No description provided for @agentGoalInput.
  ///
  /// In en, this message translates to:
  /// **'Task message'**
  String get agentGoalInput;

  /// No description provided for @agentGoalQueue.
  ///
  /// In en, this message translates to:
  /// **'Queue for later'**
  String get agentGoalQueue;

  /// No description provided for @agentGoalSteer.
  ///
  /// In en, this message translates to:
  /// **'Steer current task'**
  String get agentGoalSteer;

  /// No description provided for @agentApprove.
  ///
  /// In en, this message translates to:
  /// **'Approve'**
  String get agentApprove;

  /// No description provided for @agentDeny.
  ///
  /// In en, this message translates to:
  /// **'Deny'**
  String get agentDeny;

  /// No description provided for @agentApprovalRequested.
  ///
  /// In en, this message translates to:
  /// **'Approval requested'**
  String get agentApprovalRequested;

  /// No description provided for @agentWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Workspace'**
  String get agentWorkspace;

  /// No description provided for @agentWorkspaceReauthorize.
  ///
  /// In en, this message translates to:
  /// **'Select the original project folder again to restore access'**
  String get agentWorkspaceReauthorize;

  /// No description provided for @agentChooseWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Choose project folder'**
  String get agentChooseWorkspace;

  /// No description provided for @agentAppWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Use app workspace'**
  String get agentAppWorkspace;

  /// No description provided for @agentDisconnectWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Disconnect workspace'**
  String get agentDisconnectWorkspace;

  /// No description provided for @agentWorkspaceClipped.
  ///
  /// In en, this message translates to:
  /// **'Showing a limited preview'**
  String get agentWorkspaceClipped;

  /// No description provided for @agentWorkspaceArtifacts.
  ///
  /// In en, this message translates to:
  /// **'Artifacts'**
  String get agentWorkspaceArtifacts;

  /// No description provided for @agentWorkspaceConflict.
  ///
  /// In en, this message translates to:
  /// **'The file changed. Reopen it to load the current version.'**
  String get agentWorkspaceConflict;

  /// No description provided for @agentWorkspaceRoot.
  ///
  /// In en, this message translates to:
  /// **'Project root'**
  String get agentWorkspaceRoot;

  /// No description provided for @agentProjectInstructions.
  ///
  /// In en, this message translates to:
  /// **'Project instructions'**
  String get agentProjectInstructions;

  /// No description provided for @appName.
  ///
  /// In en, this message translates to:
  /// **'Flutter App Template'**
  String get appName;

  /// No description provided for @errorOccurred.
  ///
  /// In en, this message translates to:
  /// **'Error Occurred'**
  String get errorOccurred;

  /// No description provided for @backToHome.
  ///
  /// In en, this message translates to:
  /// **'Back to Home'**
  String get backToHome;

  /// No description provided for @welcomeHome.
  ///
  /// In en, this message translates to:
  /// **'Welcome to my app'**
  String get welcomeHome;

  /// No description provided for @ok.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get ok;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @loading.
  ///
  /// In en, this message translates to:
  /// **'Loading'**
  String get loading;

  /// No description provided for @success.
  ///
  /// In en, this message translates to:
  /// **'Success'**
  String get success;

  /// No description provided for @error.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get error;

  /// No description provided for @undo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get undo;

  /// No description provided for @navHome.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get navHome;

  /// No description provided for @navService.
  ///
  /// In en, this message translates to:
  /// **'Service'**
  String get navService;

  /// No description provided for @navToolbox.
  ///
  /// In en, this message translates to:
  /// **'Toolbox'**
  String get navToolbox;

  /// No description provided for @navShowcase.
  ///
  /// In en, this message translates to:
  /// **'Showcase'**
  String get navShowcase;

  /// No description provided for @navSetting.
  ///
  /// In en, this message translates to:
  /// **'Setting'**
  String get navSetting;

  /// No description provided for @settingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Setting'**
  String get settingsTitle;

  /// No description provided for @smenuTheme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get smenuTheme;

  /// No description provided for @appearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get appearance;

  /// No description provided for @accentColor.
  ///
  /// In en, this message translates to:
  /// **'Accent Color'**
  String get accentColor;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @lightTheme.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get lightTheme;

  /// No description provided for @darkTheme.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get darkTheme;

  /// No description provided for @systemTheme.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get systemTheme;

  /// No description provided for @nslookupTitle.
  ///
  /// In en, this message translates to:
  /// **'YellowDog NS Lookup'**
  String get nslookupTitle;

  /// No description provided for @bmenuNSLookup.
  ///
  /// In en, this message translates to:
  /// **'NS Lookup'**
  String get bmenuNSLookup;

  /// No description provided for @bmenuBenchmark.
  ///
  /// In en, this message translates to:
  /// **'Benchmark'**
  String get bmenuBenchmark;

  /// No description provided for @bmenuDns.
  ///
  /// In en, this message translates to:
  /// **'Server'**
  String get bmenuDns;

  /// No description provided for @bmenuMDns.
  ///
  /// In en, this message translates to:
  /// **'mDNS'**
  String get bmenuMDns;

  /// No description provided for @bmenuSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get bmenuSettings;

  /// No description provided for @textLabelRRName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get textLabelRRName;

  /// No description provided for @textHintRRName.
  ///
  /// In en, this message translates to:
  /// **'DNS Resource Record Name'**
  String get textHintRRName;

  /// No description provided for @textLabelRRType.
  ///
  /// In en, this message translates to:
  /// **'Type'**
  String get textLabelRRType;

  /// No description provided for @textHintRRType.
  ///
  /// In en, this message translates to:
  /// **'DNS Resource Record Type'**
  String get textHintRRType;

  /// No description provided for @textLabelRRClass.
  ///
  /// In en, this message translates to:
  /// **'Class'**
  String get textLabelRRClass;

  /// No description provided for @textHintRRClass.
  ///
  /// In en, this message translates to:
  /// **'DNS Class'**
  String get textHintRRClass;

  /// No description provided for @textLabelRRData.
  ///
  /// In en, this message translates to:
  /// **'Data'**
  String get textLabelRRData;

  /// No description provided for @textLabelRRTimeToLive.
  ///
  /// In en, this message translates to:
  /// **'TTL'**
  String get textLabelRRTimeToLive;

  /// No description provided for @textLabelProtocol.
  ///
  /// In en, this message translates to:
  /// **'Protocol'**
  String get textLabelProtocol;

  /// No description provided for @textHintProtocol.
  ///
  /// In en, this message translates to:
  /// **'DNS Query Protocol'**
  String get textHintProtocol;

  /// No description provided for @textLabelServer.
  ///
  /// In en, this message translates to:
  /// **'Name Server'**
  String get textLabelServer;

  /// No description provided for @textHintServer.
  ///
  /// In en, this message translates to:
  /// **'DNS Server, e.g. 8.8.8.8#53 or 2001:4860:4860::8888#53'**
  String get textHintServer;

  /// No description provided for @textLabelECS.
  ///
  /// In en, this message translates to:
  /// **'ECS'**
  String get textLabelECS;

  /// No description provided for @textHintECS.
  ///
  /// In en, this message translates to:
  /// **'EDNS Client Subnet'**
  String get textHintECS;

  /// No description provided for @textLabelDNSSEC.
  ///
  /// In en, this message translates to:
  /// **'DNSSEC'**
  String get textLabelDNSSEC;

  /// No description provided for @buttonLookup.
  ///
  /// In en, this message translates to:
  /// **'Lookup'**
  String get buttonLookup;

  /// No description provided for @labelAnswer.
  ///
  /// In en, this message translates to:
  /// **'Answer'**
  String get labelAnswer;

  /// No description provided for @buttonClearResult.
  ///
  /// In en, this message translates to:
  /// **'Clear Result'**
  String get buttonClearResult;

  /// No description provided for @benchmarkTitle.
  ///
  /// In en, this message translates to:
  /// **'YellowDog Benchmark'**
  String get benchmarkTitle;

  /// No description provided for @textLabelSourceFile.
  ///
  /// In en, this message translates to:
  /// **'SourceFile'**
  String get textLabelSourceFile;

  /// No description provided for @buttonManageSourceFile.
  ///
  /// In en, this message translates to:
  /// **'Manage File'**
  String get buttonManageSourceFile;

  /// No description provided for @textLabelConcurrencyClients.
  ///
  /// In en, this message translates to:
  /// **'Concurrency Clients'**
  String get textLabelConcurrencyClients;

  /// No description provided for @textHintConcurrencyClients.
  ///
  /// In en, this message translates to:
  /// **'eg. 10'**
  String get textHintConcurrencyClients;

  /// No description provided for @textLabelNTimes.
  ///
  /// In en, this message translates to:
  /// **'N Times'**
  String get textLabelNTimes;

  /// No description provided for @textHintNTimes.
  ///
  /// In en, this message translates to:
  /// **'eg. 10'**
  String get textHintNTimes;

  /// No description provided for @buttonBenchmark.
  ///
  /// In en, this message translates to:
  /// **'Run Benchmark'**
  String get buttonBenchmark;

  /// No description provided for @labelBenchmarkResult.
  ///
  /// In en, this message translates to:
  /// **'Benchmark Result'**
  String get labelBenchmarkResult;

  /// No description provided for @labelError.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get labelError;

  /// No description provided for @buttonAtRunning.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get buttonAtRunning;

  /// No description provided for @nameServerTitle.
  ///
  /// In en, this message translates to:
  /// **'YellowDog Name Server'**
  String get nameServerTitle;

  /// No description provided for @nameServerSecondaryTitle.
  ///
  /// In en, this message translates to:
  /// **'Realtime Log'**
  String get nameServerSecondaryTitle;

  /// No description provided for @textLabelServerPort.
  ///
  /// In en, this message translates to:
  /// **'Server Port'**
  String get textLabelServerPort;

  /// No description provided for @textHintServerPort.
  ///
  /// In en, this message translates to:
  /// **'eg. 53'**
  String get textHintServerPort;

  /// No description provided for @textLabelForwarderAddress.
  ///
  /// In en, this message translates to:
  /// **'Forwarder Address'**
  String get textLabelForwarderAddress;

  /// No description provided for @textHintForwarderAddress.
  ///
  /// In en, this message translates to:
  /// **'eg. 8.8.8.8'**
  String get textHintForwarderAddress;

  /// No description provided for @textLabelForwarderPort.
  ///
  /// In en, this message translates to:
  /// **'Forwarder Port'**
  String get textLabelForwarderPort;

  /// No description provided for @textHintForwarderPort.
  ///
  /// In en, this message translates to:
  /// **'eg. 53'**
  String get textHintForwarderPort;

  /// No description provided for @buttonStartServer.
  ///
  /// In en, this message translates to:
  /// **'Start Server'**
  String get buttonStartServer;

  /// No description provided for @buttonStopServer.
  ///
  /// In en, this message translates to:
  /// **'Stop Server'**
  String get buttonStopServer;

  /// No description provided for @smenuAppearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get smenuAppearance;

  /// No description provided for @smenuColorTheme.
  ///
  /// In en, this message translates to:
  /// **'Color Theme'**
  String get smenuColorTheme;

  /// No description provided for @smenuBenchmark.
  ///
  /// In en, this message translates to:
  /// **'Benchmark'**
  String get smenuBenchmark;

  /// No description provided for @smenuSourceFile.
  ///
  /// In en, this message translates to:
  /// **'Source File'**
  String get smenuSourceFile;

  /// No description provided for @titleSelectAppearance.
  ///
  /// In en, this message translates to:
  /// **'Select Appearance'**
  String get titleSelectAppearance;

  /// No description provided for @titleSelectColorTheme.
  ///
  /// In en, this message translates to:
  /// **'Select Color Theme'**
  String get titleSelectColorTheme;

  /// No description provided for @benchmarkSourceTitle.
  ///
  /// In en, this message translates to:
  /// **'Benchmark Source'**
  String get benchmarkSourceTitle;

  /// No description provided for @smenuAddFile.
  ///
  /// In en, this message translates to:
  /// **'Add File'**
  String get smenuAddFile;

  /// No description provided for @labelLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading'**
  String get labelLoading;

  /// No description provided for @addBenchmarkSourceTitle.
  ///
  /// In en, this message translates to:
  /// **'Add Benchmark Source'**
  String get addBenchmarkSourceTitle;

  /// No description provided for @editBenchmarkSourceTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit Benchmark Source'**
  String get editBenchmarkSourceTitle;

  /// No description provided for @showBenchmarkSourceTitle.
  ///
  /// In en, this message translates to:
  /// **'Show Benchmark Source'**
  String get showBenchmarkSourceTitle;

  /// No description provided for @textLabelSourceFileName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get textLabelSourceFileName;

  /// No description provided for @textHintSourceFileName.
  ///
  /// In en, this message translates to:
  /// **'eg. Top 10 Records'**
  String get textHintSourceFileName;

  /// No description provided for @textLabelSourceFileContent.
  ///
  /// In en, this message translates to:
  /// **'Content'**
  String get textLabelSourceFileContent;

  /// No description provided for @textHintSourceFileContent.
  ///
  /// In en, this message translates to:
  /// **'e.g.:\nwww.example.com A\nexample.com CNAME'**
  String get textHintSourceFileContent;

  /// No description provided for @buttonAddSourceFile.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get buttonAddSourceFile;

  /// No description provided for @buttonEditSourceFile.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get buttonEditSourceFile;

  /// No description provided for @buttonUpdateSourceFile.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get buttonUpdateSourceFile;

  /// No description provided for @buttonDeleteSourceFile.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get buttonDeleteSourceFile;

  /// No description provided for @mdnsTitle.
  ///
  /// In en, this message translates to:
  /// **'multicast DNS'**
  String get mdnsTitle;

  /// No description provided for @mdnsTitleSecondary.
  ///
  /// In en, this message translates to:
  /// **'mDNS Result'**
  String get mdnsTitleSecondary;

  /// No description provided for @mdnsTabTitleQuery.
  ///
  /// In en, this message translates to:
  /// **'Query'**
  String get mdnsTabTitleQuery;

  /// No description provided for @mdnsTabTitleListen.
  ///
  /// In en, this message translates to:
  /// **'Listen'**
  String get mdnsTabTitleListen;

  /// No description provided for @mdnsQueryForm.
  ///
  /// In en, this message translates to:
  /// **'Query Form'**
  String get mdnsQueryForm;

  /// No description provided for @mdnsListenForm.
  ///
  /// In en, this message translates to:
  /// **'Listen MDNS Message'**
  String get mdnsListenForm;

  /// No description provided for @required.
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get required;

  /// No description provided for @invalidAddress.
  ///
  /// In en, this message translates to:
  /// **'Invalid Address'**
  String get invalidAddress;

  /// No description provided for @invalidPort.
  ///
  /// In en, this message translates to:
  /// **'Invalid Port'**
  String get invalidPort;

  /// No description provided for @start.
  ///
  /// In en, this message translates to:
  /// **'Start'**
  String get start;

  /// No description provided for @stop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get stop;

  /// No description provided for @pause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get pause;

  /// No description provided for @resume.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get resume;

  /// No description provided for @clear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get clear;

  /// No description provided for @noData.
  ///
  /// In en, this message translates to:
  /// **'No Data'**
  String get noData;

  /// No description provided for @smenuYellowDog.
  ///
  /// In en, this message translates to:
  /// **'YellowDog'**
  String get smenuYellowDog;

  /// No description provided for @smenuSmenuYellowDog.
  ///
  /// In en, this message translates to:
  /// **'About YellowDog'**
  String get smenuSmenuYellowDog;

  /// No description provided for @titleAboutYellowDog.
  ///
  /// In en, this message translates to:
  /// **'About YellowDog'**
  String get titleAboutYellowDog;

  /// No description provided for @aboutYellowDog.
  ///
  /// In en, this message translates to:
  /// **'In memory of YellowDog, 1988 - 1990'**
  String get aboutYellowDog;

  /// No description provided for @aboutYellowDog2.
  ///
  /// In en, this message translates to:
  /// **'Your are a Strong, Clever and Loyal Dog'**
  String get aboutYellowDog2;

  /// No description provided for @deviceInfo.
  ///
  /// In en, this message translates to:
  /// **'Device Info'**
  String get deviceInfo;

  /// No description provided for @wifiInfo.
  ///
  /// In en, this message translates to:
  /// **'Wifi Info'**
  String get wifiInfo;

  /// No description provided for @account.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get account;

  /// No description provided for @accountRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh accounts'**
  String get accountRefresh;

  /// No description provided for @accountSecretMissing.
  ///
  /// In en, this message translates to:
  /// **'Account secret missing'**
  String get accountSecretMissing;

  /// No description provided for @monitorTitle.
  ///
  /// In en, this message translates to:
  /// **'Monitor'**
  String get monitorTitle;

  /// No description provided for @monitorAddHost.
  ///
  /// In en, this message translates to:
  /// **'Add Host'**
  String get monitorAddHost;

  /// No description provided for @monitorDiscovering.
  ///
  /// In en, this message translates to:
  /// **'Scanning network...'**
  String get monitorDiscovering;

  /// No description provided for @monitorNoHosts.
  ///
  /// In en, this message translates to:
  /// **'No hosts found. Add one manually or start an agent on your network.'**
  String get monitorNoHosts;

  /// No description provided for @monitorCpu.
  ///
  /// In en, this message translates to:
  /// **'CPU'**
  String get monitorCpu;

  /// No description provided for @monitorMemory.
  ///
  /// In en, this message translates to:
  /// **'Memory'**
  String get monitorMemory;

  /// No description provided for @monitorGpu.
  ///
  /// In en, this message translates to:
  /// **'GPU'**
  String get monitorGpu;

  /// No description provided for @monitorNetwork.
  ///
  /// In en, this message translates to:
  /// **'Network'**
  String get monitorNetwork;

  /// No description provided for @monitorDisk.
  ///
  /// In en, this message translates to:
  /// **'Disk'**
  String get monitorDisk;

  /// No description provided for @monitorConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting...'**
  String get monitorConnecting;

  /// No description provided for @monitorConnected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get monitorConnected;

  /// No description provided for @monitorDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Disconnected'**
  String get monitorDisconnected;

  /// No description provided for @monitorError.
  ///
  /// In en, this message translates to:
  /// **'Unreachable'**
  String get monitorError;

  /// No description provided for @monitorLoadAvg.
  ///
  /// In en, this message translates to:
  /// **'Load: {one}, {five}, {fifteen}'**
  String monitorLoadAvg(String one, String five, String fifteen);

  /// No description provided for @monitorSwap.
  ///
  /// In en, this message translates to:
  /// **'Swap: {percent}%'**
  String monitorSwap(String percent);

  /// No description provided for @monitorGpuTemp.
  ///
  /// In en, this message translates to:
  /// **'{temp}°C'**
  String monitorGpuTemp(String temp);

  /// No description provided for @monitorHostIp.
  ///
  /// In en, this message translates to:
  /// **'IP Address'**
  String get monitorHostIp;

  /// No description provided for @monitorHostPort.
  ///
  /// In en, this message translates to:
  /// **'Port'**
  String get monitorHostPort;

  /// No description provided for @monitorHostPortDefault.
  ///
  /// In en, this message translates to:
  /// **'Default: 9723'**
  String get monitorHostPortDefault;

  /// No description provided for @monitorRemoveHost.
  ///
  /// In en, this message translates to:
  /// **'Remove Host'**
  String get monitorRemoveHost;

  /// No description provided for @monitorRemoveHostConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove {hostname} from the list?'**
  String monitorRemoveHostConfirm(String hostname);

  /// No description provided for @monitorTrustTitle.
  ///
  /// In en, this message translates to:
  /// **'Trust this agent?'**
  String get monitorTrustTitle;

  /// No description provided for @monitorTrustBody.
  ///
  /// In en, this message translates to:
  /// **'Verify this fingerprint matches the agent\'s terminal output.'**
  String get monitorTrustBody;

  /// No description provided for @monitorTrustAction.
  ///
  /// In en, this message translates to:
  /// **'Trust'**
  String get monitorTrustAction;

  /// No description provided for @monitorCertMismatchTitle.
  ///
  /// In en, this message translates to:
  /// **'Certificate changed!'**
  String get monitorCertMismatchTitle;

  /// No description provided for @monitorCertMismatchBody.
  ///
  /// In en, this message translates to:
  /// **'The agent\'s certificate has changed since you last connected. This could indicate a security issue.'**
  String get monitorCertMismatchBody;

  /// No description provided for @monitorReTrust.
  ///
  /// In en, this message translates to:
  /// **'Trust Anyway'**
  String get monitorReTrust;

  /// No description provided for @monitorVersionWarning.
  ///
  /// In en, this message translates to:
  /// **'Agent v{version} — update available'**
  String monitorVersionWarning(String version);

  /// No description provided for @ttsDatasetTitle.
  ///
  /// In en, this message translates to:
  /// **'TTS Dataset'**
  String get ttsDatasetTitle;

  /// No description provided for @ttsDatasetRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get ttsDatasetRefresh;

  /// No description provided for @ttsDatasetProjectName.
  ///
  /// In en, this message translates to:
  /// **'Project name'**
  String get ttsDatasetProjectName;

  /// No description provided for @ttsDatasetSpeaker.
  ///
  /// In en, this message translates to:
  /// **'Speaker'**
  String get ttsDatasetSpeaker;

  /// No description provided for @ttsDatasetLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get ttsDatasetLanguage;

  /// No description provided for @ttsDatasetLicense.
  ///
  /// In en, this message translates to:
  /// **'License'**
  String get ttsDatasetLicense;

  /// No description provided for @ttsDatasetCreateProject.
  ///
  /// In en, this message translates to:
  /// **'Create project'**
  String get ttsDatasetCreateProject;

  /// No description provided for @ttsDatasetEnglishUs.
  ///
  /// In en, this message translates to:
  /// **'English (US)'**
  String get ttsDatasetEnglishUs;

  /// No description provided for @ttsDatasetChineseMandarin.
  ///
  /// In en, this message translates to:
  /// **'Chinese (Mandarin)'**
  String get ttsDatasetChineseMandarin;

  /// No description provided for @ttsDatasetCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get ttsDatasetCancel;

  /// No description provided for @ttsDatasetNoProjects.
  ///
  /// In en, this message translates to:
  /// **'No projects yet'**
  String get ttsDatasetNoProjects;

  /// No description provided for @ttsDatasetProjectNotFound.
  ///
  /// In en, this message translates to:
  /// **'Project not found'**
  String get ttsDatasetProjectNotFound;

  /// No description provided for @ttsDatasetRemoveProject.
  ///
  /// In en, this message translates to:
  /// **'Remove project'**
  String get ttsDatasetRemoveProject;

  /// No description provided for @ttsDatasetRemoveProjectConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove {name} from the TTS dataset projects?'**
  String ttsDatasetRemoveProjectConfirm(String name);

  /// No description provided for @ttsDatasetNoProjectSelected.
  ///
  /// In en, this message translates to:
  /// **'No project selected'**
  String get ttsDatasetNoProjectSelected;

  /// No description provided for @ttsDatasetNotValidated.
  ///
  /// In en, this message translates to:
  /// **'Not validated'**
  String get ttsDatasetNotValidated;

  /// No description provided for @ttsDatasetValidationBlocking.
  ///
  /// In en, this message translates to:
  /// **'{count} blocking'**
  String ttsDatasetValidationBlocking(int count);

  /// No description provided for @ttsDatasetReady.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get ttsDatasetReady;

  /// No description provided for @ttsDatasetProjects.
  ///
  /// In en, this message translates to:
  /// **'Projects'**
  String get ttsDatasetProjects;

  /// No description provided for @ttsDatasetPrompts.
  ///
  /// In en, this message translates to:
  /// **'Prompts'**
  String get ttsDatasetPrompts;

  /// No description provided for @ttsDatasetAcceptedClips.
  ///
  /// In en, this message translates to:
  /// **'Accepted clips'**
  String get ttsDatasetAcceptedClips;

  /// No description provided for @ttsDatasetValidation.
  ///
  /// In en, this message translates to:
  /// **'Validation'**
  String get ttsDatasetValidation;

  /// No description provided for @ttsDatasetValidate.
  ///
  /// In en, this message translates to:
  /// **'Validate'**
  String get ttsDatasetValidate;

  /// No description provided for @ttsDatasetExportZip.
  ///
  /// In en, this message translates to:
  /// **'Export ZIP'**
  String get ttsDatasetExportZip;

  /// No description provided for @ttsDatasetTrainingText.
  ///
  /// In en, this message translates to:
  /// **'Training text'**
  String get ttsDatasetTrainingText;

  /// No description provided for @ttsDatasetSelectedText.
  ///
  /// In en, this message translates to:
  /// **'Selected text'**
  String get ttsDatasetSelectedText;

  /// No description provided for @ttsDatasetRecordAudio.
  ///
  /// In en, this message translates to:
  /// **'Record audio'**
  String get ttsDatasetRecordAudio;

  /// No description provided for @ttsDatasetClearRecording.
  ///
  /// In en, this message translates to:
  /// **'Clear recording'**
  String get ttsDatasetClearRecording;

  /// No description provided for @ttsDatasetPlayRecording.
  ///
  /// In en, this message translates to:
  /// **'Play recording'**
  String get ttsDatasetPlayRecording;

  /// No description provided for @ttsDatasetStopRecording.
  ///
  /// In en, this message translates to:
  /// **'Stop recording'**
  String get ttsDatasetStopRecording;

  /// No description provided for @ttsDatasetRecorded.
  ///
  /// In en, this message translates to:
  /// **'Recorded'**
  String get ttsDatasetRecorded;

  /// No description provided for @ttsDatasetNeedsAudio.
  ///
  /// In en, this message translates to:
  /// **'Need audio'**
  String get ttsDatasetNeedsAudio;

  /// No description provided for @ttsDatasetMicrophoneDenied.
  ///
  /// In en, this message translates to:
  /// **'Microphone permission denied'**
  String get ttsDatasetMicrophoneDenied;

  /// No description provided for @ttsDatasetNoRecordingToPlay.
  ///
  /// In en, this message translates to:
  /// **'No recording to play'**
  String get ttsDatasetNoRecordingToPlay;

  /// No description provided for @ttsDatasetPlaybackUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Could not play recording'**
  String get ttsDatasetPlaybackUnavailable;

  /// No description provided for @backplaneTitle.
  ///
  /// In en, this message translates to:
  /// **'Backplane'**
  String get backplaneTitle;

  /// No description provided for @settingsChatGroup.
  ///
  /// In en, this message translates to:
  /// **'Chat'**
  String get settingsChatGroup;

  /// No description provided for @settingsAgentMenu.
  ///
  /// In en, this message translates to:
  /// **'Agent'**
  String get settingsAgentMenu;

  /// No description provided for @backplaneServiceUrl.
  ///
  /// In en, this message translates to:
  /// **'Service URL'**
  String get backplaneServiceUrl;

  /// No description provided for @backplaneAccount.
  ///
  /// In en, this message translates to:
  /// **'Service account token'**
  String get backplaneAccount;

  /// No description provided for @backplaneSelectAccount.
  ///
  /// In en, this message translates to:
  /// **'Select an account'**
  String get backplaneSelectAccount;

  /// No description provided for @backplaneMissingAccount.
  ///
  /// In en, this message translates to:
  /// **'The selected account is unavailable. Manage Service Accounts.'**
  String get backplaneMissingAccount;

  /// No description provided for @backplaneManageAccounts.
  ///
  /// In en, this message translates to:
  /// **'Manage Service Accounts'**
  String get backplaneManageAccounts;

  /// No description provided for @backplaneProtocol.
  ///
  /// In en, this message translates to:
  /// **'LLM protocol'**
  String get backplaneProtocol;

  /// No description provided for @backplaneResponses.
  ///
  /// In en, this message translates to:
  /// **'OpenAI Responses'**
  String get backplaneResponses;

  /// No description provided for @backplaneCompletions.
  ///
  /// In en, this message translates to:
  /// **'Chat Completions'**
  String get backplaneCompletions;

  /// No description provided for @backplaneMcpEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enable MCP tools'**
  String get backplaneMcpEnabled;

  /// No description provided for @backplaneSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get backplaneSave;

  /// No description provided for @backplaneLoadModels.
  ///
  /// In en, this message translates to:
  /// **'Load Models'**
  String get backplaneLoadModels;

  /// No description provided for @backplaneRefreshTools.
  ///
  /// In en, this message translates to:
  /// **'Refresh Tools'**
  String get backplaneRefreshTools;

  /// No description provided for @backplaneModels.
  ///
  /// In en, this message translates to:
  /// **'Discovered models'**
  String get backplaneModels;

  /// No description provided for @backplaneTools.
  ///
  /// In en, this message translates to:
  /// **'Discovered tools'**
  String get backplaneTools;

  /// No description provided for @backplaneNoModels.
  ///
  /// In en, this message translates to:
  /// **'No models discovered'**
  String get backplaneNoModels;

  /// No description provided for @backplaneNoTools.
  ///
  /// In en, this message translates to:
  /// **'No tools discovered'**
  String get backplaneNoTools;

  /// No description provided for @backplaneSaveBeforeDiscovery.
  ///
  /// In en, this message translates to:
  /// **'Save changes before discovery.'**
  String get backplaneSaveBeforeDiscovery;

  /// No description provided for @backplaneInvalidUrl.
  ///
  /// In en, this message translates to:
  /// **'Enter an HTTP or HTTPS service URL without credentials, query, or fragment.'**
  String get backplaneInvalidUrl;

  /// No description provided for @backplaneManagedConnection.
  ///
  /// In en, this message translates to:
  /// **'Managed Backplane connection'**
  String get backplaneManagedConnection;

  /// No description provided for @backplaneManagedTools.
  ///
  /// In en, this message translates to:
  /// **'Managed Backplane tools'**
  String get backplaneManagedTools;

  /// No description provided for @backplaneManagedBy.
  ///
  /// In en, this message translates to:
  /// **'Managed by Backplane'**
  String get backplaneManagedBy;

  /// No description provided for @backplaneEnabled.
  ///
  /// In en, this message translates to:
  /// **'Enabled'**
  String get backplaneEnabled;

  /// No description provided for @backplaneDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get backplaneDisabled;

  /// No description provided for @backplaneModelsLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not load Backplane models'**
  String get backplaneModelsLoadFailed;

  /// No description provided for @backplaneToolsRefreshFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not refresh Backplane tools'**
  String get backplaneToolsRefreshFailed;

  /// No description provided for @compassTitle.
  ///
  /// In en, this message translates to:
  /// **'Compass'**
  String get compassTitle;

  /// No description provided for @compassMagneticNorth.
  ///
  /// In en, this message translates to:
  /// **'Magnetic north'**
  String get compassMagneticNorth;

  /// No description provided for @compassWaitingForSensor.
  ///
  /// In en, this message translates to:
  /// **'Waiting for compass readings…'**
  String get compassWaitingForSensor;

  /// No description provided for @compassUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This device does not have the required compass sensors.'**
  String get compassUnavailable;

  /// No description provided for @compassUnsupportedPlatform.
  ///
  /// In en, this message translates to:
  /// **'Compass is available on Android and iOS.'**
  String get compassUnsupportedPlatform;

  /// No description provided for @compassSensorError.
  ///
  /// In en, this message translates to:
  /// **'Unable to read the compass. Try again.'**
  String get compassSensorError;

  /// No description provided for @compassCalibrationNeeded.
  ///
  /// In en, this message translates to:
  /// **'Calibration recommended'**
  String get compassCalibrationNeeded;

  /// No description provided for @compassHelpTitle.
  ///
  /// In en, this message translates to:
  /// **'Using and calibrating the compass'**
  String get compassHelpTitle;

  /// No description provided for @compassHelpBody.
  ///
  /// In en, this message translates to:
  /// **'Hold your phone flat and keep it away from metal and magnetic accessories. If calibration is recommended, slowly move your phone in a figure-eight pattern. Readings use magnetic north.'**
  String get compassHelpBody;

  /// No description provided for @compassDirectionNorth.
  ///
  /// In en, this message translates to:
  /// **'North'**
  String get compassDirectionNorth;

  /// No description provided for @compassDirectionNorthEast.
  ///
  /// In en, this message translates to:
  /// **'Northeast'**
  String get compassDirectionNorthEast;

  /// No description provided for @compassDirectionEast.
  ///
  /// In en, this message translates to:
  /// **'East'**
  String get compassDirectionEast;

  /// No description provided for @compassDirectionSouthEast.
  ///
  /// In en, this message translates to:
  /// **'Southeast'**
  String get compassDirectionSouthEast;

  /// No description provided for @compassDirectionSouth.
  ///
  /// In en, this message translates to:
  /// **'South'**
  String get compassDirectionSouth;

  /// No description provided for @compassDirectionSouthWest.
  ///
  /// In en, this message translates to:
  /// **'Southwest'**
  String get compassDirectionSouthWest;

  /// No description provided for @compassDirectionWest.
  ///
  /// In en, this message translates to:
  /// **'West'**
  String get compassDirectionWest;

  /// No description provided for @compassDirectionNorthWest.
  ///
  /// In en, this message translates to:
  /// **'Northwest'**
  String get compassDirectionNorthWest;

  /// No description provided for @compassHeadingReadout.
  ///
  /// In en, this message translates to:
  /// **'{degrees}° · {direction}'**
  String compassHeadingReadout(int degrees, String direction);

  /// No description provided for @audioServiceTitle.
  ///
  /// In en, this message translates to:
  /// **'Audio'**
  String get audioServiceTitle;

  /// No description provided for @audioServiceDescription.
  ///
  /// In en, this message translates to:
  /// **'ASR speech recognition and TTS speech synthesis'**
  String get audioServiceDescription;

  /// No description provided for @audioTtsTab.
  ///
  /// In en, this message translates to:
  /// **'Text to Speech (TTS)'**
  String get audioTtsTab;

  /// No description provided for @audioAsrTab.
  ///
  /// In en, this message translates to:
  /// **'Speech to Text (ASR)'**
  String get audioAsrTab;

  /// No description provided for @audioTextInputHint.
  ///
  /// In en, this message translates to:
  /// **'Enter text to convert to speech…'**
  String get audioTextInputHint;

  /// No description provided for @audioSynthesizeButton.
  ///
  /// In en, this message translates to:
  /// **'Synthesize'**
  String get audioSynthesizeButton;

  /// No description provided for @audioSynthesizing.
  ///
  /// In en, this message translates to:
  /// **'Synthesizing audio…'**
  String get audioSynthesizing;

  /// No description provided for @audioVoiceLabel.
  ///
  /// In en, this message translates to:
  /// **'Voice'**
  String get audioVoiceLabel;

  /// No description provided for @audioModelLabel.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get audioModelLabel;

  /// No description provided for @audioPlayButton.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get audioPlayButton;

  /// No description provided for @audioPauseButton.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get audioPauseButton;

  /// No description provided for @audioStopButton.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get audioStopButton;

  /// No description provided for @audioSaveButton.
  ///
  /// In en, this message translates to:
  /// **'Export Audio'**
  String get audioSaveButton;

  /// No description provided for @audioRecordButton.
  ///
  /// In en, this message translates to:
  /// **'Record'**
  String get audioRecordButton;

  /// No description provided for @audioStopRecordButton.
  ///
  /// In en, this message translates to:
  /// **'Stop & Transcribe'**
  String get audioStopRecordButton;

  /// No description provided for @audioUploadButton.
  ///
  /// In en, this message translates to:
  /// **'Pick Audio File'**
  String get audioUploadButton;

  /// No description provided for @audioTranscribing.
  ///
  /// In en, this message translates to:
  /// **'Transcribing audio…'**
  String get audioTranscribing;

  /// No description provided for @audioTranscriptionResult.
  ///
  /// In en, this message translates to:
  /// **'Transcription Result'**
  String get audioTranscriptionResult;

  /// No description provided for @audioCopySuccess.
  ///
  /// In en, this message translates to:
  /// **'Copied to clipboard'**
  String get audioCopySuccess;

  /// No description provided for @audioClear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get audioClear;

  /// No description provided for @audioSettingsTitle.
  ///
  /// In en, this message translates to:
  /// **'Audio Settings'**
  String get audioSettingsTitle;

  /// No description provided for @audioSettingsProvider.
  ///
  /// In en, this message translates to:
  /// **'Provider'**
  String get audioSettingsProvider;

  /// No description provided for @audioSettingsBackplanePreset.
  ///
  /// In en, this message translates to:
  /// **'Backplane (Default)'**
  String get audioSettingsBackplanePreset;

  /// No description provided for @audioSettingsCustomOpenAi.
  ///
  /// In en, this message translates to:
  /// **'Custom OpenAI-Compatible'**
  String get audioSettingsCustomOpenAi;

  /// No description provided for @audioSettingsBaseUrl.
  ///
  /// In en, this message translates to:
  /// **'Base URL'**
  String get audioSettingsBaseUrl;

  /// No description provided for @audioSettingsAccount.
  ///
  /// In en, this message translates to:
  /// **'Service Account'**
  String get audioSettingsAccount;

  /// No description provided for @audioSettingsUseDummyToken.
  ///
  /// In en, this message translates to:
  /// **'Use dummy token (for unauthenticated local APIs)'**
  String get audioSettingsUseDummyToken;

  /// No description provided for @audioSettingsTtsModel.
  ///
  /// In en, this message translates to:
  /// **'Default TTS Model'**
  String get audioSettingsTtsModel;

  /// No description provided for @audioSettingsTtsVoice.
  ///
  /// In en, this message translates to:
  /// **'Default TTS Voice'**
  String get audioSettingsTtsVoice;

  /// No description provided for @audioSettingsTtsSpeed.
  ///
  /// In en, this message translates to:
  /// **'Speech Speed'**
  String get audioSettingsTtsSpeed;

  /// No description provided for @audioSettingsTtsFormat.
  ///
  /// In en, this message translates to:
  /// **'Audio Format'**
  String get audioSettingsTtsFormat;

  /// No description provided for @audioSettingsAsrModel.
  ///
  /// In en, this message translates to:
  /// **'Default ASR Model'**
  String get audioSettingsAsrModel;

  /// No description provided for @audioSettingsAsrLanguage.
  ///
  /// In en, this message translates to:
  /// **'Language Code (e.g. en, zh)'**
  String get audioSettingsAsrLanguage;

  /// No description provided for @audioSettingsResetButton.
  ///
  /// In en, this message translates to:
  /// **'Reset to Backplane Defaults'**
  String get audioSettingsResetButton;

  /// No description provided for @audioSettingsSaveButton.
  ///
  /// In en, this message translates to:
  /// **'Save Settings'**
  String get audioSettingsSaveButton;

  /// No description provided for @cameraTitle.
  ///
  /// In en, this message translates to:
  /// **'Camera'**
  String get cameraTitle;

  /// No description provided for @cameraNoHardwareTitle.
  ///
  /// In en, this message translates to:
  /// **'No Camera Available'**
  String get cameraNoHardwareTitle;

  /// No description provided for @cameraNoHardwareDescription.
  ///
  /// In en, this message translates to:
  /// **'No camera hardware was detected on this device or the camera is currently unavailable.'**
  String get cameraNoHardwareDescription;

  /// No description provided for @cameraBackToToolbox.
  ///
  /// In en, this message translates to:
  /// **'Back to Toolbox'**
  String get cameraBackToToolbox;

  /// No description provided for @cameraErrorTitle.
  ///
  /// In en, this message translates to:
  /// **'Camera Error'**
  String get cameraErrorTitle;

  /// No description provided for @editorTitle.
  ///
  /// In en, this message translates to:
  /// **'Editor'**
  String get editorTitle;

  /// No description provided for @editorNew.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get editorNew;

  /// No description provided for @editorOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get editorOpen;

  /// No description provided for @editorSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get editorSave;

  /// No description provided for @editorSaveAs.
  ///
  /// In en, this message translates to:
  /// **'Save As'**
  String get editorSaveAs;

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

  /// No description provided for @editorUnsaved.
  ///
  /// In en, this message translates to:
  /// **'Unsaved changes'**
  String get editorUnsaved;

  /// No description provided for @editorConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Save changes?'**
  String get editorConfirmTitle;

  /// No description provided for @editorConfirmMessage.
  ///
  /// In en, this message translates to:
  /// **'Your changes will be lost if you continue without saving.'**
  String get editorConfirmMessage;

  /// No description provided for @editorDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get editorDiscard;

  /// No description provided for @editorCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get editorCancel;

  /// No description provided for @editorUnsupportedEncoding.
  ///
  /// In en, this message translates to:
  /// **'This file is not valid UTF-8 text.'**
  String get editorUnsupportedEncoding;

  /// No description provided for @editorBinaryFile.
  ///
  /// In en, this message translates to:
  /// **'This file contains binary data and cannot be edited.'**
  String get editorBinaryFile;

  /// No description provided for @editorTooLarge.
  ///
  /// In en, this message translates to:
  /// **'This file is too large. Open a file smaller than 16 MiB.'**
  String get editorTooLarge;

  /// No description provided for @editorReadFailed.
  ///
  /// In en, this message translates to:
  /// **'The file could not be opened. Your document has been kept.'**
  String get editorReadFailed;

  /// No description provided for @editorWriteFailed.
  ///
  /// In en, this message translates to:
  /// **'The file could not be saved. Your changes have been kept.'**
  String get editorWriteFailed;

  /// No description provided for @activityMonitorTitle.
  ///
  /// In en, this message translates to:
  /// **'Activity Monitor'**
  String get activityMonitorTitle;

  /// No description provided for @activityMonitorUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Activity Monitor currently supports macOS on Intel and Apple Silicon, and Linux on x86_64 and ARM64.'**
  String get activityMonitorUnsupported;

  /// No description provided for @activityMonitorLoading.
  ///
  /// In en, this message translates to:
  /// **'Collecting device activity…'**
  String get activityMonitorLoading;

  /// No description provided for @activityMonitorFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not read device activity. Try again.'**
  String get activityMonitorFailed;

  /// No description provided for @activityMonitorSampling.
  ///
  /// In en, this message translates to:
  /// **'Live · refreshes every second'**
  String get activityMonitorSampling;

  /// No description provided for @activityMonitorPaused.
  ///
  /// In en, this message translates to:
  /// **'Sampling paused'**
  String get activityMonitorPaused;

  /// No description provided for @activityMonitorUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get activityMonitorUnavailable;

  /// No description provided for @activityMonitorWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for next sample'**
  String get activityMonitorWaiting;

  /// No description provided for @activityMonitorCpu.
  ///
  /// In en, this message translates to:
  /// **'CPU'**
  String get activityMonitorCpu;

  /// No description provided for @activityMonitorMemory.
  ///
  /// In en, this message translates to:
  /// **'Memory'**
  String get activityMonitorMemory;

  /// No description provided for @activityMonitorDisk.
  ///
  /// In en, this message translates to:
  /// **'Disk Activity'**
  String get activityMonitorDisk;

  /// No description provided for @activityMonitorNetwork.
  ///
  /// In en, this message translates to:
  /// **'Network Activity'**
  String get activityMonitorNetwork;

  /// No description provided for @activityMonitorGpu.
  ///
  /// In en, this message translates to:
  /// **'GPU'**
  String get activityMonitorGpu;

  /// No description provided for @activityMonitorProcesses.
  ///
  /// In en, this message translates to:
  /// **'Processes & Threads'**
  String get activityMonitorProcesses;

  /// No description provided for @activityMonitorUsed.
  ///
  /// In en, this message translates to:
  /// **'Used'**
  String get activityMonitorUsed;

  /// No description provided for @activityMonitorTotal.
  ///
  /// In en, this message translates to:
  /// **'Physical memory'**
  String get activityMonitorTotal;

  /// No description provided for @activityMonitorWired.
  ///
  /// In en, this message translates to:
  /// **'Wired'**
  String get activityMonitorWired;

  /// No description provided for @activityMonitorCompressed.
  ///
  /// In en, this message translates to:
  /// **'Compressed'**
  String get activityMonitorCompressed;

  /// No description provided for @activityMonitorSwap.
  ///
  /// In en, this message translates to:
  /// **'Swap used / total'**
  String get activityMonitorSwap;

  /// No description provided for @activityMonitorPressure.
  ///
  /// In en, this message translates to:
  /// **'Memory pressure'**
  String get activityMonitorPressure;

  /// No description provided for @activityMonitorPressureNormal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get activityMonitorPressureNormal;

  /// No description provided for @activityMonitorPressureWarning.
  ///
  /// In en, this message translates to:
  /// **'Warning'**
  String get activityMonitorPressureWarning;

  /// No description provided for @activityMonitorPressureCritical.
  ///
  /// In en, this message translates to:
  /// **'Critical'**
  String get activityMonitorPressureCritical;

  /// No description provided for @activityMonitorRead.
  ///
  /// In en, this message translates to:
  /// **'Read'**
  String get activityMonitorRead;

  /// No description provided for @activityMonitorWrite.
  ///
  /// In en, this message translates to:
  /// **'Write'**
  String get activityMonitorWrite;

  /// No description provided for @activityMonitorReceived.
  ///
  /// In en, this message translates to:
  /// **'Received'**
  String get activityMonitorReceived;

  /// No description provided for @activityMonitorSent.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get activityMonitorSent;

  /// No description provided for @activityMonitorProcessCount.
  ///
  /// In en, this message translates to:
  /// **'Processes'**
  String get activityMonitorProcessCount;

  /// No description provided for @activityMonitorThreadCount.
  ///
  /// In en, this message translates to:
  /// **'Threads'**
  String get activityMonitorThreadCount;

  /// No description provided for @activityMonitorPartialThreads.
  ///
  /// In en, this message translates to:
  /// **'Thread count includes readable processes only.'**
  String get activityMonitorPartialThreads;

  /// No description provided for @activityMonitorPerformanceCore.
  ///
  /// In en, this message translates to:
  /// **'Performance P{id}'**
  String activityMonitorPerformanceCore(int id);

  /// No description provided for @activityMonitorEfficiencyCore.
  ///
  /// In en, this message translates to:
  /// **'Efficiency E{id}'**
  String activityMonitorEfficiencyCore(int id);

  /// No description provided for @activityMonitorCore.
  ///
  /// In en, this message translates to:
  /// **'Core {id}'**
  String activityMonitorCore(int id);

  /// No description provided for @activityMonitorHistory.
  ///
  /// In en, this message translates to:
  /// **'Recent samples'**
  String get activityMonitorHistory;

  /// No description provided for @activityMonitorUpdated.
  ///
  /// In en, this message translates to:
  /// **'Updated {time}'**
  String activityMonitorUpdated(String time);

  /// No description provided for @activityMonitorGpuUnavailable.
  ///
  /// In en, this message translates to:
  /// **'GPU activity is not exposed by this device.'**
  String get activityMonitorGpuUnavailable;

  /// No description provided for @activityMonitorTelemetry.
  ///
  /// In en, this message translates to:
  /// **'System telemetry'**
  String get activityMonitorTelemetry;

  /// No description provided for @activityMonitorThisDevice.
  ///
  /// In en, this message translates to:
  /// **'This device'**
  String get activityMonitorThisDevice;

  /// No description provided for @activityMonitorLogicalCores.
  ///
  /// In en, this message translates to:
  /// **'Logical cores'**
  String get activityMonitorLogicalCores;

  /// No description provided for @activityMonitorSamples.
  ///
  /// In en, this message translates to:
  /// **'Samples'**
  String get activityMonitorSamples;

  /// No description provided for @activityMonitorCpuHistory.
  ///
  /// In en, this message translates to:
  /// **'CPU history'**
  String get activityMonitorCpuHistory;

  /// No description provided for @activityMonitorCoreLoad.
  ///
  /// In en, this message translates to:
  /// **'Core load'**
  String get activityMonitorCoreLoad;

  /// No description provided for @activityMonitorGpuHistory.
  ///
  /// In en, this message translates to:
  /// **'GPU history'**
  String get activityMonitorGpuHistory;

  /// No description provided for @activityMonitorUser.
  ///
  /// In en, this message translates to:
  /// **'User'**
  String get activityMonitorUser;

  /// No description provided for @activityMonitorSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get activityMonitorSystem;

  /// No description provided for @activityMonitorIdle.
  ///
  /// In en, this message translates to:
  /// **'Idle'**
  String get activityMonitorIdle;

  /// No description provided for @activityMonitorAppMemory.
  ///
  /// In en, this message translates to:
  /// **'Application memory'**
  String get activityMonitorAppMemory;

  /// No description provided for @activityMonitorCachedFiles.
  ///
  /// In en, this message translates to:
  /// **'Cached files'**
  String get activityMonitorCachedFiles;

  /// No description provided for @activityMonitorSwapUsed.
  ///
  /// In en, this message translates to:
  /// **'Swap used'**
  String get activityMonitorSwapUsed;

  /// No description provided for @activityMonitorSwapTotal.
  ///
  /// In en, this message translates to:
  /// **'Swap total'**
  String get activityMonitorSwapTotal;

  /// No description provided for @activityMonitorBytes.
  ///
  /// In en, this message translates to:
  /// **'Bytes'**
  String get activityMonitorBytes;

  /// No description provided for @activityMonitorOperations.
  ///
  /// In en, this message translates to:
  /// **'Operations'**
  String get activityMonitorOperations;

  /// No description provided for @activityMonitorPackets.
  ///
  /// In en, this message translates to:
  /// **'Packets'**
  String get activityMonitorPackets;

  /// No description provided for @activityMonitorEarlier.
  ///
  /// In en, this message translates to:
  /// **'Earlier'**
  String get activityMonitorEarlier;

  /// No description provided for @activityMonitorNow.
  ///
  /// In en, this message translates to:
  /// **'Now'**
  String get activityMonitorNow;

  /// No description provided for @activityMonitorPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get activityMonitorPause;

  /// No description provided for @activityMonitorResume.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get activityMonitorResume;

  /// No description provided for @activityMonitorDataSources.
  ///
  /// In en, this message translates to:
  /// **'Data sources and measurement notes'**
  String get activityMonitorDataSources;

  /// No description provided for @activityMonitorDataNotes.
  ///
  /// In en, this message translates to:
  /// **'Metrics come from native OS counters. CPU and I/O rates use differences between consecutive samples and a monotonic clock. The first sample establishes a baseline; unavailable readings remain unavailable. Histories keep the latest 60 samples and restart after missing data or counter resets. Core types are shown only when reported by the OS. Pausing or leaving this page stops sampling.'**
  String get activityMonitorDataNotes;

  /// No description provided for @activityMonitorMemoryNotes.
  ///
  /// In en, this message translates to:
  /// **'Application and cached memory use native VM counters and may differ from other monitors. Memory pressure shows an OS-reported level, not a percentage.'**
  String get activityMonitorMemoryNotes;

  /// No description provided for @activityMonitorCumulative.
  ///
  /// In en, this message translates to:
  /// **'Cumulative'**
  String get activityMonitorCumulative;

  /// No description provided for @activityMonitorRate.
  ///
  /// In en, this message translates to:
  /// **'Rate'**
  String get activityMonitorRate;

  /// No description provided for @activityMonitorHistoryWindow.
  ///
  /// In en, this message translates to:
  /// **'{count} / 60 samples · 1 s cadence'**
  String activityMonitorHistoryWindow(int count);

  /// No description provided for @show.
  ///
  /// In en, this message translates to:
  /// **'Show'**
  String get show;

  /// No description provided for @hide.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get hide;

  /// No description provided for @exit.
  ///
  /// In en, this message translates to:
  /// **'Exit'**
  String get exit;

  /// No description provided for @add.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get add;

  /// No description provided for @edit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get edit;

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

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @reload.
  ///
  /// In en, this message translates to:
  /// **'Reload'**
  String get reload;

  /// No description provided for @copy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get copy;

  /// No description provided for @destinationTerminal.
  ///
  /// In en, this message translates to:
  /// **'Terminal'**
  String get destinationTerminal;

  /// No description provided for @destinationWebTerminal.
  ///
  /// In en, this message translates to:
  /// **'Web Terminal'**
  String get destinationWebTerminal;

  /// No description provided for @destinationSetting.
  ///
  /// In en, this message translates to:
  /// **'Setting'**
  String get destinationSetting;

  /// No description provided for @smenuSSH.
  ///
  /// In en, this message translates to:
  /// **'SSH'**
  String get smenuSSH;

  /// No description provided for @sshHost.
  ///
  /// In en, this message translates to:
  /// **'Host'**
  String get sshHost;

  /// No description provided for @titleSSHHost.
  ///
  /// In en, this message translates to:
  /// **'SSH Host'**
  String get titleSSHHost;

  /// No description provided for @addSshHost.
  ///
  /// In en, this message translates to:
  /// **'Add SSH Host'**
  String get addSshHost;

  /// No description provided for @editSshHost.
  ///
  /// In en, this message translates to:
  /// **'Edit SSH Host'**
  String get editSshHost;

  /// No description provided for @sshKey.
  ///
  /// In en, this message translates to:
  /// **'SSH Key'**
  String get sshKey;

  /// No description provided for @titleSSHKey.
  ///
  /// In en, this message translates to:
  /// **'SSH Key'**
  String get titleSSHKey;

  /// No description provided for @addSshKey.
  ///
  /// In en, this message translates to:
  /// **'Add SSH Key'**
  String get addSshKey;

  /// No description provided for @showPublicKey.
  ///
  /// In en, this message translates to:
  /// **'Show Public Key'**
  String get showPublicKey;

  /// No description provided for @sshKeyNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get sshKeyNameLabel;

  /// No description provided for @sshKeyNameHint.
  ///
  /// In en, this message translates to:
  /// **'Name of your SSH Key'**
  String get sshKeyNameHint;

  /// No description provided for @sshKeyContentLabel.
  ///
  /// In en, this message translates to:
  /// **'Key Content'**
  String get sshKeyContentLabel;

  /// No description provided for @sshKeyGenerate.
  ///
  /// In en, this message translates to:
  /// **'Generate SSH Key'**
  String get sshKeyGenerate;

  /// No description provided for @sshKeyImport.
  ///
  /// In en, this message translates to:
  /// **'Import from file'**
  String get sshKeyImport;

  /// No description provided for @sshKeyImportError.
  ///
  /// In en, this message translates to:
  /// **'Unable to read the private key file. Choose a non-empty UTF-8 text file.'**
  String get sshKeyImportError;

  /// No description provided for @deleteSshKeyMessage.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete this SSH Key?'**
  String get deleteSshKeyMessage;

  /// No description provided for @publicKey.
  ///
  /// In en, this message translates to:
  /// **'Public Key'**
  String get publicKey;

  /// No description provided for @sshHostHostLabel.
  ///
  /// In en, this message translates to:
  /// **'Host'**
  String get sshHostHostLabel;

  /// No description provided for @sshHostHostnameLabel.
  ///
  /// In en, this message translates to:
  /// **'Hostname'**
  String get sshHostHostnameLabel;

  /// No description provided for @sshHostPortLabel.
  ///
  /// In en, this message translates to:
  /// **'Port'**
  String get sshHostPortLabel;

  /// No description provided for @sshHostUsernameLabel.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get sshHostUsernameLabel;

  /// No description provided for @sshHostIdentifyTypeLabel.
  ///
  /// In en, this message translates to:
  /// **'Identify Type'**
  String get sshHostIdentifyTypeLabel;

  /// No description provided for @sshHostIdentityTypePassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get sshHostIdentityTypePassword;

  /// No description provided for @sshHostIdentityTypePrivateKey.
  ///
  /// In en, this message translates to:
  /// **'Private Key'**
  String get sshHostIdentityTypePrivateKey;

  /// No description provided for @sshHostPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get sshHostPasswordLabel;

  /// No description provided for @sshHostPrivateKeyLabel.
  ///
  /// In en, this message translates to:
  /// **'Private Key'**
  String get sshHostPrivateKeyLabel;

  /// No description provided for @deleteSshHostMessage.
  ///
  /// In en, this message translates to:
  /// **'Are you sure you want to delete this SSH Host?'**
  String get deleteSshHostMessage;

  /// No description provided for @sshHostKeyTitle.
  ///
  /// In en, this message translates to:
  /// **'Trust SSH host key?'**
  String get sshHostKeyTitle;

  /// No description provided for @sshHostKeyTrust.
  ///
  /// In en, this message translates to:
  /// **'Trust and connect'**
  String get sshHostKeyTrust;

  /// First connection requires explicitly accepting the server host key.
  ///
  /// In en, this message translates to:
  /// **'The identity of {hostname}:{port} is not yet trusted.\n\n{type}\n{fingerprint}\n\nCompare this fingerprint with the server administrator before trusting it.'**
  String sshHostKeyPrompt(
      String hostname, int port, String type, String fingerprint);

  /// No description provided for @terminalTitle.
  ///
  /// In en, this message translates to:
  /// **'Terminal'**
  String get terminalTitle;

  /// No description provided for @terminalConfigurationTitle.
  ///
  /// In en, this message translates to:
  /// **'Terminal Configuration'**
  String get terminalConfigurationTitle;

  /// No description provided for @terminalPreferencesTitle.
  ///
  /// In en, this message translates to:
  /// **'Terminal Preferences'**
  String get terminalPreferencesTitle;

  /// No description provided for @terminalEnvironmentTitle.
  ///
  /// In en, this message translates to:
  /// **'Environment Variables'**
  String get terminalEnvironmentTitle;

  /// No description provided for @shellProfilesTitle.
  ///
  /// In en, this message translates to:
  /// **'Shell Profiles'**
  String get shellProfilesTitle;

  /// No description provided for @terminalBrowserUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Terminal is available in the Android, iOS, macOS, Linux, and Windows apps.'**
  String get terminalBrowserUnsupported;

  /// No description provided for @jsonLogInspectorTitle.
  ///
  /// In en, this message translates to:
  /// **'JSON Log Inspector'**
  String get jsonLogInspectorTitle;

  /// No description provided for @optionKeyBehavior.
  ///
  /// In en, this message translates to:
  /// **'Option Key Behavior'**
  String get optionKeyBehavior;

  /// No description provided for @optionKeyBehaviorLeftMeta.
  ///
  /// In en, this message translates to:
  /// **'Left Meta'**
  String get optionKeyBehaviorLeftMeta;

  /// No description provided for @optionKeyBehaviorBothMeta.
  ///
  /// In en, this message translates to:
  /// **'Both Meta'**
  String get optionKeyBehaviorBothMeta;

  /// No description provided for @optionKeyBehaviorNormal.
  ///
  /// In en, this message translates to:
  /// **'Normal'**
  String get optionKeyBehaviorNormal;

  /// No description provided for @optionKeyBehaviorDescription.
  ///
  /// In en, this message translates to:
  /// **'Meta sends Esc + key. Normal types special characters.'**
  String get optionKeyBehaviorDescription;

  /// No description provided for @closeTabConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Close Tab?'**
  String get closeTabConfirmTitle;

  /// Shown before closing a tab whose shell has a foreground program running.
  ///
  /// In en, this message translates to:
  /// **'\"{title}\" has a running program. Closing the tab will terminate it.'**
  String closeTabConfirmMessage(String title);

  /// No description provided for @quitConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Quit GSMLG?'**
  String get quitConfirmTitle;

  /// Shown before quitting or closing the window while tabs have foreground programs running.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 tab has a running program:} other{{count} tabs have running programs:}}\n{titles}\n\nQuitting will terminate them.'**
  String quitConfirmMessage(int count, String titles);

  /// No description provided for @quit.
  ///
  /// In en, this message translates to:
  /// **'Quit'**
  String get quit;

  /// No description provided for @logCenterTitle.
  ///
  /// In en, this message translates to:
  /// **'Log Center'**
  String get logCenterTitle;

  /// No description provided for @logCenterAllLogs.
  ///
  /// In en, this message translates to:
  /// **'All Logs'**
  String get logCenterAllLogs;

  /// No description provided for @logCenterSystemLogs.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get logCenterSystemLogs;

  /// No description provided for @logCenterRefresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get logCenterRefresh;

  /// No description provided for @logCenterMaintenance.
  ///
  /// In en, this message translates to:
  /// **'Log Maintenance'**
  String get logCenterMaintenance;

  /// No description provided for @logCenterPruneAction.
  ///
  /// In en, this message translates to:
  /// **'Delete Old Data…'**
  String get logCenterPruneAction;

  /// No description provided for @logCenterPruneTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete Old Data'**
  String get logCenterPruneTitle;

  /// No description provided for @logCenterPruneMessage.
  ///
  /// In en, this message translates to:
  /// **'Delete records older than the given number of days. This cannot be undone.'**
  String get logCenterPruneMessage;

  /// No description provided for @logCenterPruneDone.
  ///
  /// In en, this message translates to:
  /// **'Log cleanup completed'**
  String get logCenterPruneDone;

  /// No description provided for @logCenterPruneFailed.
  ///
  /// In en, this message translates to:
  /// **'Cleanup failed: {error}'**
  String logCenterPruneFailed(String error);

  /// No description provided for @logCenterApiLogs.
  ///
  /// In en, this message translates to:
  /// **'API'**
  String get logCenterApiLogs;

  /// No description provided for @logCenterAgentLogs.
  ///
  /// In en, this message translates to:
  /// **'Agent'**
  String get logCenterAgentLogs;

  /// No description provided for @logCenterUsageLogs.
  ///
  /// In en, this message translates to:
  /// **'Usage'**
  String get logCenterUsageLogs;

  /// No description provided for @logCenterPruneDaysLabel.
  ///
  /// In en, this message translates to:
  /// **'Older than (days)'**
  String get logCenterPruneDaysLabel;

  /// No description provided for @logCenterPruneDaysInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter a whole number of days, 1 or more'**
  String get logCenterPruneDaysInvalid;

  /// No description provided for @logCenterPruneScopeCurrent.
  ///
  /// In en, this message translates to:
  /// **'Current tab only'**
  String get logCenterPruneScopeCurrent;

  /// No description provided for @logCenterPruneScopeAll.
  ///
  /// In en, this message translates to:
  /// **'All log types'**
  String get logCenterPruneScopeAll;

  /// No description provided for @logCenterPruneConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get logCenterPruneConfirm;

  /// No description provided for @logCenterExportAction.
  ///
  /// In en, this message translates to:
  /// **'Export JSONL…'**
  String get logCenterExportAction;

  /// No description provided for @logCenterExportDone.
  ///
  /// In en, this message translates to:
  /// **'Exported to {path}'**
  String logCenterExportDone(String path);

  /// No description provided for @logCenterExportFailed.
  ///
  /// In en, this message translates to:
  /// **'Export failed: {error}'**
  String logCenterExportFailed(String error);

  /// No description provided for @logFilterCategoryAll.
  ///
  /// In en, this message translates to:
  /// **'Category: All'**
  String get logFilterCategoryAll;

  /// No description provided for @logFilterErrorsOnly.
  ///
  /// In en, this message translates to:
  /// **'Errors only'**
  String get logFilterErrorsOnly;

  /// No description provided for @logFilterMethodAll.
  ///
  /// In en, this message translates to:
  /// **'Method: All'**
  String get logFilterMethodAll;

  /// No description provided for @logApiRequest.
  ///
  /// In en, this message translates to:
  /// **'Request'**
  String get logApiRequest;

  /// No description provided for @logApiResponse.
  ///
  /// In en, this message translates to:
  /// **'Response'**
  String get logApiResponse;

  /// No description provided for @logApiHeaders.
  ///
  /// In en, this message translates to:
  /// **'Headers'**
  String get logApiHeaders;

  /// No description provided for @logApiBody.
  ///
  /// In en, this message translates to:
  /// **'Body'**
  String get logApiBody;

  /// No description provided for @logApiNoBody.
  ///
  /// In en, this message translates to:
  /// **'No body'**
  String get logApiNoBody;

  /// No description provided for @logApiNoResponse.
  ///
  /// In en, this message translates to:
  /// **'No response recorded'**
  String get logApiNoResponse;

  /// No description provided for @logApiBodyBase64.
  ///
  /// In en, this message translates to:
  /// **'Binary body (base64)'**
  String get logApiBodyBase64;

  /// No description provided for @logApiBodyTruncated.
  ///
  /// In en, this message translates to:
  /// **'Truncated to the first 1 MiB'**
  String get logApiBodyTruncated;

  /// No description provided for @logApiError.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get logApiError;

  /// No description provided for @logApiAborted.
  ///
  /// In en, this message translates to:
  /// **'Aborted'**
  String get logApiAborted;

  /// No description provided for @logApiCopyJsonl.
  ///
  /// In en, this message translates to:
  /// **'Copy JSONL'**
  String get logApiCopyJsonl;

  /// No description provided for @logApiCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied to clipboard'**
  String get logApiCopied;

  /// No description provided for @logAgentRunTitle.
  ///
  /// In en, this message translates to:
  /// **'Agent Run'**
  String get logAgentRunTitle;

  /// No description provided for @logAgentRunEmpty.
  ///
  /// In en, this message translates to:
  /// **'No events recorded for this run'**
  String get logAgentRunEmpty;

  /// No description provided for @logDetailLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load: {error}'**
  String logDetailLoadFailed(String error);

  /// No description provided for @logAgentConversation.
  ///
  /// In en, this message translates to:
  /// **'Conversation {id}'**
  String logAgentConversation(String id);

  /// No description provided for @logAgentEventCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 event} other{{count} events}}'**
  String logAgentEventCount(int count);

  /// No description provided for @agentsTitle.
  ///
  /// In en, this message translates to:
  /// **'Agents'**
  String get agentsTitle;

  /// No description provided for @agentsNewAgent.
  ///
  /// In en, this message translates to:
  /// **'New agent'**
  String get agentsNewAgent;

  /// No description provided for @agentsOtherChats.
  ///
  /// In en, this message translates to:
  /// **'Other chats'**
  String get agentsOtherChats;

  /// No description provided for @agentsHistory.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get agentsHistory;

  /// No description provided for @agentsMore.
  ///
  /// In en, this message translates to:
  /// **'More'**
  String get agentsMore;

  /// No description provided for @agentsDeleteTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete agent?'**
  String get agentsDeleteTitle;

  /// No description provided for @agentsDeleteMessage.
  ///
  /// In en, this message translates to:
  /// **'Delete \"{name}\"? Its chats move to Other chats.'**
  String agentsDeleteMessage(String name);

  /// No description provided for @agentsNewChat.
  ///
  /// In en, this message translates to:
  /// **'New chat'**
  String get agentsNewChat;

  /// No description provided for @agentsNoSessions.
  ///
  /// In en, this message translates to:
  /// **'No chats with this agent yet'**
  String get agentsNoSessions;

  /// No description provided for @agentsNotFound.
  ///
  /// In en, this message translates to:
  /// **'Agent not found'**
  String get agentsNotFound;

  /// No description provided for @agentsSessionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Chats'**
  String get agentsSessionsTitle;

  /// No description provided for @agentEditorCreateTitle.
  ///
  /// In en, this message translates to:
  /// **'New agent'**
  String get agentEditorCreateTitle;

  /// No description provided for @agentEditorEditTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit agent'**
  String get agentEditorEditTitle;

  /// No description provided for @agentEditorProfile.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get agentEditorProfile;

  /// No description provided for @agentEditorName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get agentEditorName;

  /// No description provided for @agentEditorNameRequired.
  ///
  /// In en, this message translates to:
  /// **'Name is required'**
  String get agentEditorNameRequired;

  /// No description provided for @agentEditorAvatar.
  ///
  /// In en, this message translates to:
  /// **'Avatar'**
  String get agentEditorAvatar;

  /// No description provided for @agentEditorAvatarHint.
  ///
  /// In en, this message translates to:
  /// **'One emoji'**
  String get agentEditorAvatarHint;

  /// No description provided for @agentEditorDescription.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get agentEditorDescription;

  /// No description provided for @agentEditorInstructions.
  ///
  /// In en, this message translates to:
  /// **'Instructions'**
  String get agentEditorInstructions;

  /// No description provided for @agentEditorInstructionsHint.
  ///
  /// In en, this message translates to:
  /// **'You are a helpful assistant...'**
  String get agentEditorInstructionsHint;

  /// No description provided for @agentEditorModelSettings.
  ///
  /// In en, this message translates to:
  /// **'Model settings'**
  String get agentEditorModelSettings;

  /// No description provided for @agentEditorThinking.
  ///
  /// In en, this message translates to:
  /// **'Thinking'**
  String get agentEditorThinking;

  /// No description provided for @agentEditorThinkingDescription.
  ///
  /// In en, this message translates to:
  /// **'Show the model\'s reasoning'**
  String get agentEditorThinkingDescription;

  /// No description provided for @agentEditorTools.
  ///
  /// In en, this message translates to:
  /// **'Tools'**
  String get agentEditorTools;

  /// No description provided for @agentEditorAllTools.
  ///
  /// In en, this message translates to:
  /// **'All tools'**
  String get agentEditorAllTools;

  /// No description provided for @agentEditorAllToolsDescription.
  ///
  /// In en, this message translates to:
  /// **'The agent can call every available tool'**
  String get agentEditorAllToolsDescription;

  /// No description provided for @agentModelTitle.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get agentModelTitle;

  /// No description provided for @agentModelSelectLocal.
  ///
  /// In en, this message translates to:
  /// **'Select a local model'**
  String get agentModelSelectLocal;

  /// No description provided for @agentModelLocal.
  ///
  /// In en, this message translates to:
  /// **'Local model'**
  String get agentModelLocal;

  /// No description provided for @agentModelNone.
  ///
  /// In en, this message translates to:
  /// **'No configured models'**
  String get agentModelNone;

  /// No description provided for @agentModelNoneDescription.
  ///
  /// In en, this message translates to:
  /// **'Configure local or remote models in Settings.'**
  String get agentModelNoneDescription;

  /// No description provided for @agentModelTemperature.
  ///
  /// In en, this message translates to:
  /// **'Temperature'**
  String get agentModelTemperature;

  /// No description provided for @agentModelTemperatureDescription.
  ///
  /// In en, this message translates to:
  /// **'Higher = more creative'**
  String get agentModelTemperatureDescription;

  /// No description provided for @agentModelTemperatureHelp.
  ///
  /// In en, this message translates to:
  /// **'0 = deterministic, 2 = very creative'**
  String get agentModelTemperatureHelp;

  /// No description provided for @agentModelTopK.
  ///
  /// In en, this message translates to:
  /// **'Top-K'**
  String get agentModelTopK;

  /// No description provided for @agentModelTopKDescription.
  ///
  /// In en, this message translates to:
  /// **'Sampling diversity'**
  String get agentModelTopKDescription;

  /// No description provided for @agentModelTopKHelp.
  ///
  /// In en, this message translates to:
  /// **'Lower = more focused, Higher = more diverse'**
  String get agentModelTopKHelp;

  /// No description provided for @agentEditorSaveFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the agent. Try again.'**
  String get agentEditorSaveFailed;

  /// No description provided for @secrethubAgentTitle.
  ///
  /// In en, this message translates to:
  /// **'SecretHub Agent'**
  String get secrethubAgentTitle;

  /// No description provided for @secrethubAgentSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Connect this device to a SecretHub Core service'**
  String get secrethubAgentSubtitle;

  /// No description provided for @secrethubCoreUrl.
  ///
  /// In en, this message translates to:
  /// **'Core URL'**
  String get secrethubCoreUrl;

  /// No description provided for @secrethubTrust.
  ///
  /// In en, this message translates to:
  /// **'Server trust'**
  String get secrethubTrust;

  /// No description provided for @secrethubTrustSystem.
  ///
  /// In en, this message translates to:
  /// **'System certificates'**
  String get secrethubTrustSystem;

  /// No description provided for @secrethubTrustPinned.
  ///
  /// In en, this message translates to:
  /// **'Pinned CA certificate'**
  String get secrethubTrustPinned;

  /// No description provided for @secrethubPinnedCa.
  ///
  /// In en, this message translates to:
  /// **'CA certificate (PEM)'**
  String get secrethubPinnedCa;

  /// No description provided for @secrethubSecrets.
  ///
  /// In en, this message translates to:
  /// **'Secrets'**
  String get secrethubSecrets;

  /// No description provided for @secrethubSecretsHint.
  ///
  /// In en, this message translates to:
  /// **'Map an app alias to a secret path in SecretHub.'**
  String get secrethubSecretsHint;

  /// No description provided for @secrethubAlias.
  ///
  /// In en, this message translates to:
  /// **'Alias'**
  String get secrethubAlias;

  /// No description provided for @secrethubPath.
  ///
  /// In en, this message translates to:
  /// **'Secret path'**
  String get secrethubPath;

  /// No description provided for @secrethubAllowOffline.
  ///
  /// In en, this message translates to:
  /// **'Allow offline access'**
  String get secrethubAllowOffline;

  /// No description provided for @secrethubAddSecret.
  ///
  /// In en, this message translates to:
  /// **'Add secret'**
  String get secrethubAddSecret;

  /// No description provided for @secrethubSaved.
  ///
  /// In en, this message translates to:
  /// **'SecretHub Agent settings saved'**
  String get secrethubSaved;

  /// No description provided for @secrethubErrorCoreUrl.
  ///
  /// In en, this message translates to:
  /// **'Enter an https:// Core URL with a host.'**
  String get secrethubErrorCoreUrl;

  /// No description provided for @secrethubErrorPinnedCa.
  ///
  /// In en, this message translates to:
  /// **'Paste a PEM certificate (-----BEGIN CERTIFICATE-----).'**
  String get secrethubErrorPinnedCa;

  /// No description provided for @secrethubErrorBinding.
  ///
  /// In en, this message translates to:
  /// **'Every secret needs an alias and a path.'**
  String get secrethubErrorBinding;

  /// No description provided for @secrethubErrorDuplicate.
  ///
  /// In en, this message translates to:
  /// **'Aliases must be unique.'**
  String get secrethubErrorDuplicate;

  /// No description provided for @secrethubStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get secrethubStatus;

  /// No description provided for @secrethubNativePlugin.
  ///
  /// In en, this message translates to:
  /// **'Native plugin'**
  String get secrethubNativePlugin;

  /// No description provided for @secrethubNativeUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Not available'**
  String get secrethubNativeUnavailable;

  /// No description provided for @secrethubConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect to SecretHub'**
  String get secrethubConnect;

  /// No description provided for @secrethubFetch.
  ///
  /// In en, this message translates to:
  /// **'Fetch secrets'**
  String get secrethubFetch;

  /// No description provided for @secrethubPendingPlugin.
  ///
  /// In en, this message translates to:
  /// **'Waiting for plugin support (gsmlg-app/secrethub_agent#1)'**
  String get secrethubPendingPlugin;

  /// Tab switcher section label for tabs not in any group.
  ///
  /// In en, this message translates to:
  /// **'Ungrouped'**
  String get tabGroupUngrouped;

  /// Tab card menu item: submenu listing groups to move the tab into.
  ///
  /// In en, this message translates to:
  /// **'Move to group'**
  String get tabGroupMoveTo;

  /// Tab card menu item: create a new group containing this tab.
  ///
  /// In en, this message translates to:
  /// **'New group…'**
  String get tabGroupNew;

  /// Tab card menu item: remove the tab from its group.
  ///
  /// In en, this message translates to:
  /// **'Remove from group'**
  String get tabGroupRemove;

  /// Group header menu item and dialog title for renaming a group.
  ///
  /// In en, this message translates to:
  /// **'Rename group…'**
  String get tabGroupRename;

  /// Group header menu item that closes every tab in the group.
  ///
  /// In en, this message translates to:
  /// **'Close group'**
  String get tabGroupClose;

  /// Hint text for the group name input.
  ///
  /// In en, this message translates to:
  /// **'Group name'**
  String get tabGroupNameHint;

  /// Tab card menu item for renaming the tab.
  ///
  /// In en, this message translates to:
  /// **'Rename…'**
  String get tabRename;

  /// Title of the confirmation shown before closing a group with running programs.
  ///
  /// In en, this message translates to:
  /// **'Close Group?'**
  String get tabGroupCloseConfirmTitle;

  /// Shown before closing a tab group whose tabs have foreground programs running.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 tab in this group has a running program:} other{{count} tabs in this group have running programs:}}\n{titles}\n\nClosing the group will terminate them.'**
  String tabGroupCloseConfirmMessage(int count, String titles);

  /// Settings tile title for ZMODEM (sz) download options.
  ///
  /// In en, this message translates to:
  /// **'Downloads (sz)'**
  String get zmodemDownloads;

  /// Download mode: save into the download folder without asking.
  ///
  /// In en, this message translates to:
  /// **'Save to folder'**
  String get zmodemDownloadModeFolder;

  /// Download mode: ask for a folder each time.
  ///
  /// In en, this message translates to:
  /// **'Ask where to save'**
  String get zmodemDownloadModeAsk;

  /// Settings tile title for the sz download folder.
  ///
  /// In en, this message translates to:
  /// **'Download folder'**
  String get zmodemDownloadFolder;

  /// Shown when the download folder is the system Downloads folder.
  ///
  /// In en, this message translates to:
  /// **'System Downloads'**
  String get zmodemSystemDownloads;

  /// Button that opens a folder chooser for the download folder.
  ///
  /// In en, this message translates to:
  /// **'Choose…'**
  String get zmodemChooseFolder;

  /// Button that resets the download folder to the system Downloads folder.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get zmodemReset;

  /// Button that cancels a running file transfer.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get zmodemCancel;

  /// Snackbar after a single file was downloaded.
  ///
  /// In en, this message translates to:
  /// **'Saved to {path}'**
  String zmodemSavedTo(String path);

  /// Snackbar after several files were downloaded.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Saved 1 file to {folder}} other{Saved {count} files to {folder}}}'**
  String zmodemSavedFiles(int count, String folder);

  /// Snackbar after files were uploaded with rz.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Uploaded 1 file} other{Uploaded {count} files}}'**
  String zmodemUploaded(int count);

  /// Snackbar when rz declined uploaded files because they already exist.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{name} already exists on the remote and was skipped (run rz -y to overwrite)} other{{count} files already exist on the remote and were skipped (run rz -y to overwrite)}}'**
  String zmodemSkippedExisting(int count, String name);

  /// Snackbar after a file transfer was cancelled.
  ///
  /// In en, this message translates to:
  /// **'Transfer cancelled'**
  String get zmodemCancelled;

  /// Snackbar after a file transfer failed.
  ///
  /// In en, this message translates to:
  /// **'Transfer failed: {reason}'**
  String zmodemFailed(String reason);

  /// Snackbar action that reveals the downloaded file.
  ///
  /// In en, this message translates to:
  /// **'Show in Finder'**
  String get zmodemShowInFinder;

  /// Transfer progress: which file of how many.
  ///
  /// In en, this message translates to:
  /// **'{index} of {count}'**
  String zmodemFileOf(int index, int count);

  /// Tab switcher select-mode button that groups the selected tabs.
  ///
  /// In en, this message translates to:
  /// **'Group selected tabs'**
  String get tabGroupSelected;

  /// No description provided for @sessionSnapshots.
  ///
  /// In en, this message translates to:
  /// **'Saved Tabs and History'**
  String get sessionSnapshots;

  /// No description provided for @sessionSaveWorkspace.
  ///
  /// In en, this message translates to:
  /// **'Save Workspace'**
  String get sessionSaveWorkspace;

  /// No description provided for @sessionSaveGroup.
  ///
  /// In en, this message translates to:
  /// **'Save Group'**
  String get sessionSaveGroup;

  /// No description provided for @sessionRestore.
  ///
  /// In en, this message translates to:
  /// **'Restore'**
  String get sessionRestore;

  /// No description provided for @sessionReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace'**
  String get sessionReplace;

  /// No description provided for @sessionAppend.
  ///
  /// In en, this message translates to:
  /// **'Append'**
  String get sessionAppend;

  /// No description provided for @sessionRestorePrompt.
  ///
  /// In en, this message translates to:
  /// **'Restore tabs from your last session?'**
  String get sessionRestorePrompt;

  /// No description provided for @sessionLater.
  ///
  /// In en, this message translates to:
  /// **'Later'**
  String get sessionLater;

  /// No description provided for @sessionExitHistory.
  ///
  /// In en, this message translates to:
  /// **'Recent Exits'**
  String get sessionExitHistory;

  /// No description provided for @sessionRecovery.
  ///
  /// In en, this message translates to:
  /// **'Crash Recovery'**
  String get sessionRecovery;

  /// No description provided for @sessionManualSaved.
  ///
  /// In en, this message translates to:
  /// **'Manually Saved'**
  String get sessionManualSaved;

  /// No description provided for @sessionNoSnapshots.
  ///
  /// In en, this message translates to:
  /// **'No saved sessions yet.'**
  String get sessionNoSnapshots;

  /// No description provided for @sessionSnapshotName.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get sessionSnapshotName;

  /// No description provided for @sessionTargetGroup.
  ///
  /// In en, this message translates to:
  /// **'Target group'**
  String get sessionTargetGroup;

  /// No description provided for @sessionNewGroup.
  ///
  /// In en, this message translates to:
  /// **'New group'**
  String get sessionNewGroup;

  /// No description provided for @sessionRestoreDescription.
  ///
  /// In en, this message translates to:
  /// **'Restoration opens new sessions without previous output. Replace closes the selected group, or all tabs for a workspace.'**
  String get sessionRestoreDescription;

  /// No description provided for @sessionUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This tab could not be restored. Its configuration is preserved.'**
  String get sessionUnavailable;

  /// No description provided for @sessionDirectory.
  ///
  /// In en, this message translates to:
  /// **'Working directory'**
  String get sessionDirectory;

  /// No description provided for @sessionProfile.
  ///
  /// In en, this message translates to:
  /// **'Shell profile'**
  String get sessionProfile;

  /// No description provided for @sessionHost.
  ///
  /// In en, this message translates to:
  /// **'SSH host'**
  String get sessionHost;

  /// No description provided for @sessionPersistenceError.
  ///
  /// In en, this message translates to:
  /// **'Tabs could not be saved. Check storage access and retry.'**
  String get sessionPersistenceError;

  /// No description provided for @sessionDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this saved session?'**
  String get sessionDeleteConfirm;

  /// No description provided for @sessionSaved.
  ///
  /// In en, this message translates to:
  /// **'Session saved'**
  String get sessionSaved;

  /// No description provided for @sessionStorageUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Session storage could not be opened. Existing files have been preserved.'**
  String get sessionStorageUnavailable;

  /// No description provided for @sessionSecureStorageUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Credentials could not be read. Unlock or repair secure storage, then retry.'**
  String get sessionSecureStorageUnavailable;

  /// No description provided for @sessionRestoreFailed.
  ///
  /// In en, this message translates to:
  /// **'Restore failed'**
  String get sessionRestoreFailed;

  /// No description provided for @sessionDetails.
  ///
  /// In en, this message translates to:
  /// **'{tabs} tabs · {groups} groups'**
  String sessionDetails(int tabs, int groups);

  /// No description provided for @sessionMissingProfile.
  ///
  /// In en, this message translates to:
  /// **'The saved shell profile is unavailable.'**
  String get sessionMissingProfile;

  /// No description provided for @sessionMissingHost.
  ///
  /// In en, this message translates to:
  /// **'The saved SSH host is unavailable.'**
  String get sessionMissingHost;

  /// No description provided for @sessionMissingDirectory.
  ///
  /// In en, this message translates to:
  /// **'The saved working directory does not exist.'**
  String get sessionMissingDirectory;

  /// No description provided for @sessionSaveEmpty.
  ///
  /// In en, this message translates to:
  /// **'There are no tabs to save.'**
  String get sessionSaveEmpty;

  /// No description provided for @sessionPreferenceError.
  ///
  /// In en, this message translates to:
  /// **'Settings could not be saved. Check storage access and retry.'**
  String get sessionPreferenceError;

  /// No description provided for @remoteClipboardAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow remote clipboard writes'**
  String get remoteClipboardAllow;

  /// No description provided for @remoteClipboardDescription.
  ///
  /// In en, this message translates to:
  /// **'Allow terminal sessions to replace your clipboard. Sessions are trusted by default; you can revoke access in each session\'s clipboard menu. Remote clipboard reads are always denied.'**
  String get remoteClipboardDescription;

  /// No description provided for @remoteClipboardTrust.
  ///
  /// In en, this message translates to:
  /// **'Trust this session for clipboard writes'**
  String get remoteClipboardTrust;

  /// No description provided for @remoteClipboardRevoke.
  ///
  /// In en, this message translates to:
  /// **'Revoke this session\'s clipboard access'**
  String get remoteClipboardRevoke;

  /// No description provided for @remoteClipboardEnableFirst.
  ///
  /// In en, this message translates to:
  /// **'Enable remote clipboard writes in Terminal settings first.'**
  String get remoteClipboardEnableFirst;

  /// No description provided for @terminalClipboardActions.
  ///
  /// In en, this message translates to:
  /// **'Terminal clipboard and selection'**
  String get terminalClipboardActions;

  /// No description provided for @terminalSelectText.
  ///
  /// In en, this message translates to:
  /// **'Select text (pause mouse reporting)'**
  String get terminalSelectText;

  /// No description provided for @terminalMouseInteraction.
  ///
  /// In en, this message translates to:
  /// **'Resume application mouse interaction'**
  String get terminalMouseInteraction;

  /// No description provided for @vncTitle.
  ///
  /// In en, this message translates to:
  /// **'VNC'**
  String get vncTitle;

  /// No description provided for @vncBrowserUnsupported.
  ///
  /// In en, this message translates to:
  /// **'VNC client is not supported in the browser.'**
  String get vncBrowserUnsupported;

  /// No description provided for @vncQuickConnect.
  ///
  /// In en, this message translates to:
  /// **'Quick Connect'**
  String get vncQuickConnect;

  /// No description provided for @vncAddHost.
  ///
  /// In en, this message translates to:
  /// **'Add Host'**
  String get vncAddHost;

  /// No description provided for @vncEditHost.
  ///
  /// In en, this message translates to:
  /// **'Edit Host'**
  String get vncEditHost;

  /// No description provided for @vncDeleteHost.
  ///
  /// In en, this message translates to:
  /// **'Delete Host'**
  String get vncDeleteHost;

  /// No description provided for @vncDeleteHostConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete saved VNC host \"{name}\"?'**
  String vncDeleteHostConfirm(String name);

  /// No description provided for @vncSavedHosts.
  ///
  /// In en, this message translates to:
  /// **'Saved Hosts'**
  String get vncSavedHosts;

  /// No description provided for @vncLanDiscovery.
  ///
  /// In en, this message translates to:
  /// **'LAN Discovery (Bonjour)'**
  String get vncLanDiscovery;

  /// No description provided for @vncRefreshLan.
  ///
  /// In en, this message translates to:
  /// **'Refresh LAN'**
  String get vncRefreshLan;

  /// No description provided for @vncScanningLan.
  ///
  /// In en, this message translates to:
  /// **'Scanning local network...'**
  String get vncScanningLan;

  /// No description provided for @vncNoSavedHosts.
  ///
  /// In en, this message translates to:
  /// **'No saved VNC hosts yet'**
  String get vncNoSavedHosts;

  /// No description provided for @vncNoDiscoveredHosts.
  ///
  /// In en, this message translates to:
  /// **'No VNC or macOS Screen Sharing hosts found on LAN'**
  String get vncNoDiscoveredHosts;

  /// No description provided for @vncNameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get vncNameLabel;

  /// No description provided for @vncHostLabel.
  ///
  /// In en, this message translates to:
  /// **'Host'**
  String get vncHostLabel;

  /// No description provided for @vncPortLabel.
  ///
  /// In en, this message translates to:
  /// **'Port'**
  String get vncPortLabel;

  /// No description provided for @vncAuthTypeLabel.
  ///
  /// In en, this message translates to:
  /// **'Authentication'**
  String get vncAuthTypeLabel;

  /// No description provided for @vncAuthAuto.
  ///
  /// In en, this message translates to:
  /// **'Auto'**
  String get vncAuthAuto;

  /// No description provided for @vncAuthAppleArd.
  ///
  /// In en, this message translates to:
  /// **'macOS (ARD)'**
  String get vncAuthAppleArd;

  /// No description provided for @vncAuthPassword.
  ///
  /// In en, this message translates to:
  /// **'VNC Password'**
  String get vncAuthPassword;

  /// No description provided for @vncAuthNone.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get vncAuthNone;

  /// No description provided for @vncUsernameLabel.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get vncUsernameLabel;

  /// No description provided for @vncPasswordLabel.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get vncPasswordLabel;

  /// No description provided for @vncPasswordKeepHint.
  ///
  /// In en, this message translates to:
  /// **'Leave blank to keep existing password'**
  String get vncPasswordKeepHint;

  /// No description provided for @vncClearPassword.
  ///
  /// In en, this message translates to:
  /// **'Clear saved password'**
  String get vncClearPassword;

  /// No description provided for @vncSshTunnelLabel.
  ///
  /// In en, this message translates to:
  /// **'SSH Tunnel'**
  String get vncSshTunnelLabel;

  /// No description provided for @vncSshTunnelNone.
  ///
  /// In en, this message translates to:
  /// **'Direct (No Tunnel)'**
  String get vncSshTunnelNone;

  /// No description provided for @vncViewOnlyLabel.
  ///
  /// In en, this message translates to:
  /// **'View Only'**
  String get vncViewOnlyLabel;

  /// No description provided for @vncSaveHost.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get vncSaveHost;

  /// No description provided for @vncConnect.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get vncConnect;

  /// No description provided for @vncDisconnect.
  ///
  /// In en, this message translates to:
  /// **'Disconnect'**
  String get vncDisconnect;

  /// No description provided for @vncReconnect.
  ///
  /// In en, this message translates to:
  /// **'Reconnect'**
  String get vncReconnect;

  /// No description provided for @vncConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting...'**
  String get vncConnecting;

  /// No description provided for @vncDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Disconnected'**
  String get vncDisconnected;

  /// No description provided for @vncFitScreen.
  ///
  /// In en, this message translates to:
  /// **'Fit Screen'**
  String get vncFitScreen;

  /// No description provided for @vncActualSize.
  ///
  /// In en, this message translates to:
  /// **'1:1 Actual Size'**
  String get vncActualSize;

  /// No description provided for @vncSyncClipboard.
  ///
  /// In en, this message translates to:
  /// **'Send Clipboard'**
  String get vncSyncClipboard;

  /// No description provided for @vncClipboardCopied.
  ///
  /// In en, this message translates to:
  /// **'Remote clipboard copied'**
  String get vncClipboardCopied;

  /// No description provided for @vncClipboardSent.
  ///
  /// In en, this message translates to:
  /// **'Clipboard sent to remote host'**
  String get vncClipboardSent;

  /// No description provided for @vncClipboardTextUnsupported.
  ///
  /// In en, this message translates to:
  /// **'The remote clipboard cannot accept this text.'**
  String get vncClipboardTextUnsupported;

  /// No description provided for @vncTrackpadMode.
  ///
  /// In en, this message translates to:
  /// **'Trackpad Mode'**
  String get vncTrackpadMode;

  /// No description provided for @vncDirectTouchMode.
  ///
  /// In en, this message translates to:
  /// **'Direct Touch'**
  String get vncDirectTouchMode;

  /// No description provided for @vncFullscreen.
  ///
  /// In en, this message translates to:
  /// **'Fullscreen'**
  String get vncFullscreen;

  /// No description provided for @vncAuthPromptTitle.
  ///
  /// In en, this message translates to:
  /// **'VNC Authentication Required'**
  String get vncAuthPromptTitle;

  /// No description provided for @vncMacosSharingHint.
  ///
  /// In en, this message translates to:
  /// **'Tip: On macOS, open System Settings → General → Sharing → Screen Sharing (or Remote Management) and ensure access is enabled for your user account.'**
  String get vncMacosSharingHint;

  /// No description provided for @vncSelectDisplay.
  ///
  /// In en, this message translates to:
  /// **'Select Display'**
  String get vncSelectDisplay;

  /// No description provided for @vncDisplayAll.
  ///
  /// In en, this message translates to:
  /// **'All Displays'**
  String get vncDisplayAll;

  /// No description provided for @vncDisplayNumber.
  ///
  /// In en, this message translates to:
  /// **'Display {index}'**
  String vncDisplayNumber(int index);

  /// No description provided for @vncDisplayLeftHalf.
  ///
  /// In en, this message translates to:
  /// **'Left Half'**
  String get vncDisplayLeftHalf;

  /// No description provided for @vncDisplayRightHalf.
  ///
  /// In en, this message translates to:
  /// **'Right Half'**
  String get vncDisplayRightHalf;

  /// No description provided for @vncDisplayAllShort.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get vncDisplayAllShort;

  /// No description provided for @vncDisplayPrimary.
  ///
  /// In en, this message translates to:
  /// **'Main'**
  String get vncDisplayPrimary;

  /// No description provided for @vncHideToolbar.
  ///
  /// In en, this message translates to:
  /// **'Hide toolbar'**
  String get vncHideToolbar;

  /// No description provided for @vncShortcuts.
  ///
  /// In en, this message translates to:
  /// **'Shortcuts'**
  String get vncShortcuts;

  /// No description provided for @vncSoftKeyboard.
  ///
  /// In en, this message translates to:
  /// **'Soft keyboard'**
  String get vncSoftKeyboard;

  /// No description provided for @vncSoftKeyboardHint.
  ///
  /// In en, this message translates to:
  /// **'Type text to send...'**
  String get vncSoftKeyboardHint;

  /// No description provided for @vncCloseKeyboardInput.
  ///
  /// In en, this message translates to:
  /// **'Close keyboard input'**
  String get vncCloseKeyboardInput;

  /// No description provided for @vncLaunchpad.
  ///
  /// In en, this message translates to:
  /// **'Launchpad'**
  String get vncLaunchpad;

  /// No description provided for @vncMissionControl.
  ///
  /// In en, this message translates to:
  /// **'Mission Control'**
  String get vncMissionControl;

  /// No description provided for @vncShowDesktop.
  ///
  /// In en, this message translates to:
  /// **'Show Desktop'**
  String get vncShowDesktop;

  /// No description provided for @memoryInspectorTitle.
  ///
  /// In en, this message translates to:
  /// **'Memory inspector'**
  String get memoryInspectorTitle;

  /// No description provided for @memoryInspectorBackfill.
  ///
  /// In en, this message translates to:
  /// **'Index missing memories'**
  String get memoryInspectorBackfill;

  /// No description provided for @memoryInspectorEmpty.
  ///
  /// In en, this message translates to:
  /// **'No memories in this scope.'**
  String get memoryInspectorEmpty;

  /// No description provided for @memoryInspectorEnable.
  ///
  /// In en, this message translates to:
  /// **'Enable'**
  String get memoryInspectorEnable;

  /// No description provided for @memoryInspectorDisable.
  ///
  /// In en, this message translates to:
  /// **'Disable'**
  String get memoryInspectorDisable;

  /// No description provided for @memoryInspectorDeleteConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this memory and suppress it during future learning?'**
  String get memoryInspectorDeleteConfirm;

  /// No description provided for @memoryInspectorConflict.
  ///
  /// In en, this message translates to:
  /// **'This memory has changed. Review its latest revision before editing.'**
  String get memoryInspectorConflict;

  /// No description provided for @memoryInspectorUnavailable.
  ///
  /// In en, this message translates to:
  /// **'No embedding model is available.'**
  String get memoryInspectorUnavailable;

  /// No description provided for @memoryInspectorIndexed.
  ///
  /// In en, this message translates to:
  /// **'Indexed'**
  String get memoryInspectorIndexed;

  /// No description provided for @memoryInspectorPending.
  ///
  /// In en, this message translates to:
  /// **'Pending indexing'**
  String get memoryInspectorPending;

  /// No description provided for @memoryInspectorDisabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get memoryInspectorDisabled;

  /// No description provided for @memoryInspectorDeleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted memory'**
  String get memoryInspectorDeleted;

  /// No description provided for @memoryInspectorIndexProgress.
  ///
  /// In en, this message translates to:
  /// **'Indexed {indexed} of {total}. Failed: {failed}.'**
  String memoryInspectorIndexProgress(int indexed, int total, int failed);

  /// No description provided for @memoryInspectorRevision.
  ///
  /// In en, this message translates to:
  /// **'Revision {revision}'**
  String memoryInspectorRevision(int revision);

  /// No description provided for @memoryInspectorSource.
  ///
  /// In en, this message translates to:
  /// **'Source: {source}'**
  String memoryInspectorSource(String source);

  /// No description provided for @agentLearningTitle.
  ///
  /// In en, this message translates to:
  /// **'Learning and skills'**
  String get agentLearningTitle;

  /// No description provided for @agentLearningOff.
  ///
  /// In en, this message translates to:
  /// **'Learning off'**
  String get agentLearningOff;

  /// No description provided for @agentLearningSuggest.
  ///
  /// In en, this message translates to:
  /// **'Suggest changes'**
  String get agentLearningSuggest;

  /// No description provided for @agentLearningAuto.
  ///
  /// In en, this message translates to:
  /// **'Apply verified scoped changes'**
  String get agentLearningAuto;

  /// No description provided for @agentLearningCollect.
  ///
  /// In en, this message translates to:
  /// **'Learn from a conversation'**
  String get agentLearningCollect;

  /// No description provided for @agentLearningApply.
  ///
  /// In en, this message translates to:
  /// **'Apply change'**
  String get agentLearningApply;

  /// No description provided for @agentLearningDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get agentLearningDismiss;

  /// No description provided for @agentLearningLock.
  ///
  /// In en, this message translates to:
  /// **'Lock'**
  String get agentLearningLock;

  /// No description provided for @agentLearningUnlock.
  ///
  /// In en, this message translates to:
  /// **'Unlock'**
  String get agentLearningUnlock;

  /// No description provided for @agentLearningRollback.
  ///
  /// In en, this message translates to:
  /// **'Restore version'**
  String get agentLearningRollback;

  /// No description provided for @knowledgeTitle.
  ///
  /// In en, this message translates to:
  /// **'GaoKnowledge'**
  String get knowledgeTitle;

  /// No description provided for @knowledgeIntro.
  ///
  /// In en, this message translates to:
  /// **'Connect a bundle to download all its files, edit them offline and sync changes across devices.'**
  String get knowledgeIntro;

  /// No description provided for @knowledgeAdd.
  ///
  /// In en, this message translates to:
  /// **'Add connection'**
  String get knowledgeAdd;

  /// No description provided for @knowledgeName.
  ///
  /// In en, this message translates to:
  /// **'Connection name'**
  String get knowledgeName;

  /// No description provided for @knowledgeBundle.
  ///
  /// In en, this message translates to:
  /// **'Bundle ID'**
  String get knowledgeBundle;

  /// No description provided for @knowledgeAdmin.
  ///
  /// In en, this message translates to:
  /// **'Admin URL'**
  String get knowledgeAdmin;

  /// No description provided for @knowledgeS3.
  ///
  /// In en, this message translates to:
  /// **'S3 endpoint'**
  String get knowledgeS3;

  /// No description provided for @knowledgeToken.
  ///
  /// In en, this message translates to:
  /// **'Sync token'**
  String get knowledgeToken;

  /// No description provided for @knowledgeAccess.
  ///
  /// In en, this message translates to:
  /// **'S3 access key ID'**
  String get knowledgeAccess;

  /// No description provided for @knowledgeSecret.
  ///
  /// In en, this message translates to:
  /// **'S3 secret key'**
  String get knowledgeSecret;

  /// No description provided for @knowledgeAdvanced.
  ///
  /// In en, this message translates to:
  /// **'Fallback endpoints and mTLS'**
  String get knowledgeAdvanced;

  /// No description provided for @knowledgeFallbackAdmin.
  ///
  /// In en, this message translates to:
  /// **'Fallback Admin URL'**
  String get knowledgeFallbackAdmin;

  /// No description provided for @knowledgeFallbackS3.
  ///
  /// In en, this message translates to:
  /// **'Fallback S3 endpoint'**
  String get knowledgeFallbackS3;

  /// No description provided for @knowledgeCertificate.
  ///
  /// In en, this message translates to:
  /// **'Client certificate (PEM)'**
  String get knowledgeCertificate;

  /// No description provided for @knowledgePrivateKey.
  ///
  /// In en, this message translates to:
  /// **'Client private key (PEM)'**
  String get knowledgePrivateKey;

  /// No description provided for @knowledgePair.
  ///
  /// In en, this message translates to:
  /// **'Provide both endpoints or both certificate files together.'**
  String get knowledgePair;

  /// No description provided for @knowledgeRequired.
  ///
  /// In en, this message translates to:
  /// **'This field is required.'**
  String get knowledgeRequired;

  /// No description provided for @knowledgeCredentials.
  ///
  /// In en, this message translates to:
  /// **'Update credentials'**
  String get knowledgeCredentials;

  /// No description provided for @knowledgeDisconnect.
  ///
  /// In en, this message translates to:
  /// **'Disconnect'**
  String get knowledgeDisconnect;

  /// No description provided for @knowledgeDisconnectHint.
  ///
  /// In en, this message translates to:
  /// **'Remove the credentials and stop syncing? Local files and pending changes will stay on this device.'**
  String get knowledgeDisconnectHint;

  /// No description provided for @knowledgeDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Disconnected'**
  String get knowledgeDisconnected;

  /// No description provided for @knowledgeSync.
  ///
  /// In en, this message translates to:
  /// **'Sync now'**
  String get knowledgeSync;

  /// No description provided for @knowledgeSyncing.
  ///
  /// In en, this message translates to:
  /// **'Syncing…'**
  String get knowledgeSyncing;

  /// No description provided for @knowledgePaused.
  ///
  /// In en, this message translates to:
  /// **'Paused'**
  String get knowledgePaused;

  /// No description provided for @knowledgeReady.
  ///
  /// In en, this message translates to:
  /// **'Available offline'**
  String get knowledgeReady;

  /// No description provided for @knowledgeSynced.
  ///
  /// In en, this message translates to:
  /// **'Synced at last check'**
  String get knowledgeSynced;

  /// No description provided for @knowledgeLast.
  ///
  /// In en, this message translates to:
  /// **'Last check · {time}'**
  String knowledgeLast(String time);

  /// No description provided for @knowledgeInventory.
  ///
  /// In en, this message translates to:
  /// **'Inventory'**
  String get knowledgeInventory;

  /// No description provided for @knowledgeVerified.
  ///
  /// In en, this message translates to:
  /// **'Verified'**
  String get knowledgeVerified;

  /// No description provided for @knowledgeUnverified.
  ///
  /// In en, this message translates to:
  /// **'Not verified'**
  String get knowledgeUnverified;

  /// No description provided for @knowledgePages.
  ///
  /// In en, this message translates to:
  /// **'Reading inventory · {count} pages'**
  String knowledgePages(int count);

  /// No description provided for @knowledgeFiles.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get knowledgeFiles;

  /// No description provided for @knowledgePending.
  ///
  /// In en, this message translates to:
  /// **'Pending uploads'**
  String get knowledgePending;

  /// No description provided for @knowledgeUncertain.
  ///
  /// In en, this message translates to:
  /// **'Awaiting confirmation'**
  String get knowledgeUncertain;

  /// No description provided for @knowledgeConflicts.
  ///
  /// In en, this message translates to:
  /// **'Conflicts'**
  String get knowledgeConflicts;

  /// No description provided for @knowledgeWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for download'**
  String get knowledgeWaiting;

  /// No description provided for @knowledgeEmpty.
  ///
  /// In en, this message translates to:
  /// **'No files here yet.'**
  String get knowledgeEmpty;

  /// No description provided for @knowledgeNew.
  ///
  /// In en, this message translates to:
  /// **'New text file'**
  String get knowledgeNew;

  /// No description provided for @knowledgePath.
  ///
  /// In en, this message translates to:
  /// **'Bundle-relative path'**
  String get knowledgePath;

  /// No description provided for @knowledgeImport.
  ///
  /// In en, this message translates to:
  /// **'Import file'**
  String get knowledgeImport;

  /// No description provided for @knowledgeReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace from file'**
  String get knowledgeReplace;

  /// No description provided for @knowledgeExport.
  ///
  /// In en, this message translates to:
  /// **'Export file'**
  String get knowledgeExport;

  /// No description provided for @knowledgeRename.
  ///
  /// In en, this message translates to:
  /// **'Rename or move'**
  String get knowledgeRename;

  /// No description provided for @knowledgeConfirmDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete {path}? This change will sync to other devices.'**
  String knowledgeConfirmDelete(String path);

  /// No description provided for @knowledgeConfirmReplace.
  ///
  /// In en, this message translates to:
  /// **'Replace {path} with the selected file?'**
  String knowledgeConfirmReplace(String path);

  /// No description provided for @knowledgeDeleted.
  ///
  /// In en, this message translates to:
  /// **'Deleted'**
  String get knowledgeDeleted;

  /// No description provided for @knowledgeCompare.
  ///
  /// In en, this message translates to:
  /// **'Review conflict'**
  String get knowledgeCompare;

  /// No description provided for @knowledgeLocal.
  ///
  /// In en, this message translates to:
  /// **'On this device'**
  String get knowledgeLocal;

  /// No description provided for @knowledgeRemote.
  ///
  /// In en, this message translates to:
  /// **'On the server'**
  String get knowledgeRemote;

  /// No description provided for @knowledgeKeepLocal.
  ///
  /// In en, this message translates to:
  /// **'Keep local'**
  String get knowledgeKeepLocal;

  /// No description provided for @knowledgeKeepRemote.
  ///
  /// In en, this message translates to:
  /// **'Use remote'**
  String get knowledgeKeepRemote;

  /// No description provided for @knowledgeKeepBoth.
  ///
  /// In en, this message translates to:
  /// **'Keep both'**
  String get knowledgeKeepBoth;

  /// No description provided for @knowledgeBinary.
  ///
  /// In en, this message translates to:
  /// **'Preview unavailable. Export this file to open it in another app.'**
  String get knowledgeBinary;

  /// No description provided for @knowledgeError.
  ///
  /// In en, this message translates to:
  /// **'The operation failed. Check your connection and local storage, then try again.'**
  String get knowledgeError;

  /// No description provided for @knowledgeErrorCode.
  ///
  /// In en, this message translates to:
  /// **'Sync needs attention · {code}'**
  String knowledgeErrorCode(String code);

  /// No description provided for @knowledgeStale.
  ///
  /// In en, this message translates to:
  /// **'The file changed. Reopen it or save your edits under another name.'**
  String get knowledgeStale;

  /// No description provided for @knowledgeInvalidPath.
  ///
  /// In en, this message translates to:
  /// **'Choose an unused relative path without hidden names or empty segments.'**
  String get knowledgeInvalidPath;

  /// No description provided for @knowledgeInvalidConnection.
  ///
  /// In en, this message translates to:
  /// **'Check the bundle ID, credentials and endpoint URLs. Use HTTPS for remote connections.'**
  String get knowledgeInvalidConnection;

  /// No description provided for @knowledgeOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline · local changes are kept'**
  String get knowledgeOffline;

  /// No description provided for @knowledgeScopeChanged.
  ///
  /// In en, this message translates to:
  /// **'Account or storage changed. Verify the original credentials or create a separate connection.'**
  String get knowledgeScopeChanged;

  /// No description provided for @backendAccount.
  ///
  /// In en, this message translates to:
  /// **'Account and cloud services'**
  String get backendAccount;

  /// No description provided for @backendIntro.
  ///
  /// In en, this message translates to:
  /// **'Connect a trusted GSMLG server for AI models and optional WHOIS lookups. Local tools work without signing in.'**
  String get backendIntro;

  /// No description provided for @backendEmail.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get backendEmail;

  /// No description provided for @backendPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get backendPassword;

  /// No description provided for @backendDevice.
  ///
  /// In en, this message translates to:
  /// **'Device name'**
  String get backendDevice;

  /// No description provided for @backendLogin.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get backendLogin;

  /// No description provided for @backendRegister.
  ///
  /// In en, this message translates to:
  /// **'Create account'**
  String get backendRegister;

  /// No description provided for @backendLogout.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get backendLogout;

  /// No description provided for @backendShowPassword.
  ///
  /// In en, this message translates to:
  /// **'Toggle password visibility'**
  String get backendShowPassword;

  /// No description provided for @backendUnauthorized.
  ///
  /// In en, this message translates to:
  /// **'Check your email and password or sign in again.'**
  String get backendUnauthorized;

  /// No description provided for @backendInvalid.
  ///
  /// In en, this message translates to:
  /// **'Check the details and try again.'**
  String get backendInvalid;

  /// No description provided for @backendRegistrationDisabled.
  ///
  /// In en, this message translates to:
  /// **'This server does not allow new accounts. Sign in with an existing account.'**
  String get backendRegistrationDisabled;

  /// No description provided for @backendRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many requests. Try again later.'**
  String get backendRateLimited;

  /// No description provided for @backendUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unable to load this account. Check the server and network, then retry.'**
  String get backendUnavailable;

  /// No description provided for @backendLogoutFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not confirm sign-out on the server. Revoke this device from another session if needed.'**
  String get backendLogoutFailed;

  /// No description provided for @backendOrigin.
  ///
  /// In en, this message translates to:
  /// **'Enter the server HTTPS URL without a path.'**
  String get backendOrigin;

  /// No description provided for @backendPasswordRule.
  ///
  /// In en, this message translates to:
  /// **'Use at least 8 characters and at most 72 UTF-8 bytes.'**
  String get backendPasswordRule;

  /// No description provided for @backendIncomplete.
  ///
  /// In en, this message translates to:
  /// **'Some data could not be refreshed. Try again later.'**
  String get backendIncomplete;

  /// No description provided for @backendServices.
  ///
  /// In en, this message translates to:
  /// **'Available services'**
  String get backendServices;

  /// No description provided for @backendWhois.
  ///
  /// In en, this message translates to:
  /// **'Cloud WHOIS'**
  String get backendWhois;

  /// No description provided for @backendWhoisHelp.
  ///
  /// In en, this message translates to:
  /// **'Send toolbox queries to this server. Turn off for direct TCP lookups.'**
  String get backendWhoisHelp;

  /// No description provided for @backendRequests.
  ///
  /// In en, this message translates to:
  /// **'Total requests'**
  String get backendRequests;

  /// No description provided for @backendTokens.
  ///
  /// In en, this message translates to:
  /// **'Total tokens'**
  String get backendTokens;

  /// No description provided for @backendRpm.
  ///
  /// In en, this message translates to:
  /// **'Requests per minute'**
  String get backendRpm;

  /// No description provided for @backendRpd.
  ///
  /// In en, this message translates to:
  /// **'Requests per day'**
  String get backendRpd;

  /// No description provided for @backendModelsHelp.
  ///
  /// In en, this message translates to:
  /// **'Open Agents to select a model for each agent.'**
  String get backendModelsHelp;

  /// No description provided for @backendDevices.
  ///
  /// In en, this message translates to:
  /// **'Signed-in devices'**
  String get backendDevices;

  /// No description provided for @backendRevoke.
  ///
  /// In en, this message translates to:
  /// **'Revoke device'**
  String get backendRevoke;

  /// No description provided for @backendRevokeConfirm.
  ///
  /// In en, this message translates to:
  /// **'This device will lose access and must sign in again.'**
  String get backendRevokeConfirm;

  /// No description provided for @backendDeviceFailure.
  ///
  /// In en, this message translates to:
  /// **'Device request failed. Refresh and try again.'**
  String get backendDeviceFailure;

  /// No description provided for @backendDns.
  ///
  /// In en, this message translates to:
  /// **'DNS records'**
  String get backendDns;

  /// No description provided for @backendIP.
  ///
  /// In en, this message translates to:
  /// **'IP location'**
  String get backendIP;

  /// No description provided for @backendOcr.
  ///
  /// In en, this message translates to:
  /// **'Extract image text'**
  String get backendOcr;

  /// No description provided for @backendSend.
  ///
  /// In en, this message translates to:
  /// **'Send to server'**
  String get backendSend;

  /// No description provided for @backendImage.
  ///
  /// In en, this message translates to:
  /// **'Select PNG or JPEG · up to 3 MiB'**
  String get backendImage;

  /// No description provided for @backendUploadNotice.
  ///
  /// In en, this message translates to:
  /// **'The selected image, including its metadata, goes to this server and its AI provider only when you press Send.'**
  String get backendUploadNotice;

  /// No description provided for @backendEmpty.
  ///
  /// In en, this message translates to:
  /// **'No results'**
  String get backendEmpty;

  /// No description provided for @backendToolFailure.
  ///
  /// In en, this message translates to:
  /// **'Request failed. Check the input, permissions and connection.'**
  String get backendToolFailure;

  /// No description provided for @backendRecordType.
  ///
  /// In en, this message translates to:
  /// **'Record type'**
  String get backendRecordType;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) => <String>[
        'ar',
        'cs',
        'de',
        'en',
        'es',
        'fr',
        'it',
        'ja',
        'ko',
        'ru',
        'uk',
        'zh'
      ].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when language+script codes are specified.
  switch (locale.languageCode) {
    case 'zh':
      {
        switch (locale.scriptCode) {
          case 'Hans':
            return AppLocalizationsZhHans();
          case 'Hant':
            return AppLocalizationsZhHant();
        }
        break;
      }
  }

  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return AppLocalizationsAr();
    case 'cs':
      return AppLocalizationsCs();
    case 'de':
      return AppLocalizationsDe();
    case 'en':
      return AppLocalizationsEn();
    case 'es':
      return AppLocalizationsEs();
    case 'fr':
      return AppLocalizationsFr();
    case 'it':
      return AppLocalizationsIt();
    case 'ja':
      return AppLocalizationsJa();
    case 'ko':
      return AppLocalizationsKo();
    case 'ru':
      return AppLocalizationsRu();
    case 'uk':
      return AppLocalizationsUk();
    case 'zh':
      return AppLocalizationsZh();
  }

  throw FlutterError(
      'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}
