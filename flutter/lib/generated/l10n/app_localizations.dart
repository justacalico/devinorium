import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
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
    Locale('zh'),
  ];

  /// Application title shown in the sidebar
  ///
  /// In en, this message translates to:
  /// **'Devinorium'**
  String get appTitle;

  /// About section title in settings
  ///
  /// In en, this message translates to:
  /// **'About'**
  String get about;

  /// Short description shown on the About page
  ///
  /// In en, this message translates to:
  /// **'Bring your agents anywhere'**
  String get aboutDescription;

  /// Version label on the About page
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get aboutVersion;

  /// License label on the About page
  ///
  /// In en, this message translates to:
  /// **'License'**
  String get aboutLicense;

  /// Source code link label on the About page
  ///
  /// In en, this message translates to:
  /// **'Source code'**
  String get aboutSourceCode;

  /// Support link label on the About page
  ///
  /// In en, this message translates to:
  /// **'Support'**
  String get aboutSupport;

  /// Privacy policy link label on the About page
  ///
  /// In en, this message translates to:
  /// **'Privacy policy'**
  String get aboutPrivacyPolicy;

  /// Error shown when an About page link cannot be opened
  ///
  /// In en, this message translates to:
  /// **'Could not open {url}'**
  String aboutOpenLinkFailed(String url);

  /// Releases link label on the About page
  ///
  /// In en, this message translates to:
  /// **'Releases'**
  String get aboutReleases;

  /// Chip shown on the About page when a newer release exists
  ///
  /// In en, this message translates to:
  /// **'Update available: {version}'**
  String appUpdateAvailable(String version);

  /// No description provided for @connectionFailed.
  ///
  /// In en, this message translates to:
  /// **'connection failed'**
  String get connectionFailed;

  /// No description provided for @importFailed.
  ///
  /// In en, this message translates to:
  /// **'import failed'**
  String get importFailed;

  /// No description provided for @totpPrompt.
  ///
  /// In en, this message translates to:
  /// **'Enter your 6-digit TOTP code.'**
  String get totpPrompt;

  /// No description provided for @selectProjectFirst.
  ///
  /// In en, this message translates to:
  /// **'Select a project first'**
  String get selectProjectFirst;

  /// No description provided for @newThread.
  ///
  /// In en, this message translates to:
  /// **'New thread'**
  String get newThread;

  /// No description provided for @invalidPermissionRequest.
  ///
  /// In en, this message translates to:
  /// **'Invalid permission request: {error}'**
  String invalidPermissionRequest(String error);

  /// No description provided for @failedToDecodePermissionRequest.
  ///
  /// In en, this message translates to:
  /// **'Failed to decode permission request'**
  String get failedToDecodePermissionRequest;

  /// No description provided for @invalidAskRequest.
  ///
  /// In en, this message translates to:
  /// **'Invalid ask request'**
  String get invalidAskRequest;

  /// No description provided for @failedToDecodeAskRequest.
  ///
  /// In en, this message translates to:
  /// **'Failed to decode ask request'**
  String get failedToDecodeAskRequest;

  /// No description provided for @serverUrlNotConfigured.
  ///
  /// In en, this message translates to:
  /// **'server URL not configured'**
  String get serverUrlNotConfigured;

  /// No description provided for @authenticationTokenNotSet.
  ///
  /// In en, this message translates to:
  /// **'authentication token not set'**
  String get authenticationTokenNotSet;

  /// No description provided for @httpErrorStatus.
  ///
  /// In en, this message translates to:
  /// **'HTTP {statusCode}'**
  String httpErrorStatus(int statusCode);

  /// No description provided for @httpErrorWithText.
  ///
  /// In en, this message translates to:
  /// **'HTTP {statusCode}: {text}'**
  String httpErrorWithText(int statusCode, String text);

  /// No description provided for @unexpectedResponseShape.
  ///
  /// In en, this message translates to:
  /// **'unexpected response shape'**
  String get unexpectedResponseShape;

  /// No description provided for @expectedAList.
  ///
  /// In en, this message translates to:
  /// **'expected a list'**
  String get expectedAList;

  /// No description provided for @requestTimedOut.
  ///
  /// In en, this message translates to:
  /// **'Request timed out'**
  String get requestTimedOut;

  /// No description provided for @sseOnlySupportedOnWeb.
  ///
  /// In en, this message translates to:
  /// **'SSE streaming is only supported on the web'**
  String get sseOnlySupportedOnWeb;

  /// No description provided for @noResponseBody.
  ///
  /// In en, this message translates to:
  /// **'no response body'**
  String get noResponseBody;

  /// No description provided for @unexpectedStreamChunkType.
  ///
  /// In en, this message translates to:
  /// **'Unexpected stream chunk type'**
  String get unexpectedStreamChunkType;

  /// No description provided for @genericRequestError.
  ///
  /// In en, this message translates to:
  /// **'{error}'**
  String genericRequestError(String error);

  /// No description provided for @signInToYourAccount.
  ///
  /// In en, this message translates to:
  /// **'Sign in to your account'**
  String get signInToYourAccount;

  /// No description provided for @totpCode.
  ///
  /// In en, this message translates to:
  /// **'TOTP code'**
  String get totpCode;

  /// No description provided for @totpHint.
  ///
  /// In en, this message translates to:
  /// **'000000'**
  String get totpHint;

  /// No description provided for @recoverOwnerAccess.
  ///
  /// In en, this message translates to:
  /// **'Recover owner access'**
  String get recoverOwnerAccess;

  /// No description provided for @ownerRecoveryCode.
  ///
  /// In en, this message translates to:
  /// **'Owner recovery code'**
  String get ownerRecoveryCode;

  /// No description provided for @ownerRecoveryCodeHelp.
  ///
  /// In en, this message translates to:
  /// **'Read the owner-recovery-code file in the server data directory.'**
  String get ownerRecoveryCodeHelp;

  /// No description provided for @resetPasswordAndSignIn.
  ///
  /// In en, this message translates to:
  /// **'Reset password and sign in'**
  String get resetPasswordAndSignIn;

  /// No description provided for @backToSignIn.
  ///
  /// In en, this message translates to:
  /// **'Back to sign in'**
  String get backToSignIn;

  /// No description provided for @atLeast12Characters.
  ///
  /// In en, this message translates to:
  /// **'At least 12 characters'**
  String get atLeast12Characters;

  /// No description provided for @createUser.
  ///
  /// In en, this message translates to:
  /// **'Create user'**
  String get createUser;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @create.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get create;

  /// No description provided for @delete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get delete;

  /// No description provided for @ok.
  ///
  /// In en, this message translates to:
  /// **'OK'**
  String get ok;

  /// No description provided for @back.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get back;

  /// No description provided for @close.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get close;

  /// No description provided for @windowClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get windowClose;

  /// No description provided for @windowMinimize.
  ///
  /// In en, this message translates to:
  /// **'Minimize'**
  String get windowMinimize;

  /// No description provided for @windowZoom.
  ///
  /// In en, this message translates to:
  /// **'Zoom'**
  String get windowZoom;

  /// No description provided for @clear.
  ///
  /// In en, this message translates to:
  /// **'Clear'**
  String get clear;

  /// No description provided for @required.
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get required;

  /// No description provided for @invalidNumber.
  ///
  /// In en, this message translates to:
  /// **'Must be a valid number'**
  String get invalidNumber;

  /// No description provided for @otherOption.
  ///
  /// In en, this message translates to:
  /// **'Other (type your own)'**
  String get otherOption;

  /// No description provided for @otherHint.
  ///
  /// In en, this message translates to:
  /// **'Type your answer'**
  String get otherHint;

  /// No description provided for @username.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get username;

  /// No description provided for @password.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get password;

  /// No description provided for @changePassword.
  ///
  /// In en, this message translates to:
  /// **'Change password'**
  String get changePassword;

  /// No description provided for @currentPassword.
  ///
  /// In en, this message translates to:
  /// **'Current password'**
  String get currentPassword;

  /// No description provided for @newPassword.
  ///
  /// In en, this message translates to:
  /// **'New password'**
  String get newPassword;

  /// No description provided for @confirmNewPassword.
  ///
  /// In en, this message translates to:
  /// **'Confirm new password'**
  String get confirmNewPassword;

  /// No description provided for @passwordsDoNotMatch.
  ///
  /// In en, this message translates to:
  /// **'Passwords do not match'**
  String get passwordsDoNotMatch;

  /// No description provided for @resetPassword.
  ///
  /// In en, this message translates to:
  /// **'Reset password'**
  String get resetPassword;

  /// Hint above the owner password reset field
  ///
  /// In en, this message translates to:
  /// **'Set a new password for \"{name}\". All of their sessions are revoked.'**
  String resetPasswordHint(String name);

  /// No description provided for @test.
  ///
  /// In en, this message translates to:
  /// **'Test'**
  String get test;

  /// No description provided for @error.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get error;

  /// No description provided for @on.
  ///
  /// In en, this message translates to:
  /// **'On'**
  String get on;

  /// No description provided for @off.
  ///
  /// In en, this message translates to:
  /// **'Off'**
  String get off;

  /// No description provided for @enabled.
  ///
  /// In en, this message translates to:
  /// **'Enabled'**
  String get enabled;

  /// No description provided for @disabled.
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get disabled;

  /// No description provided for @light.
  ///
  /// In en, this message translates to:
  /// **'Light'**
  String get light;

  /// No description provided for @dark.
  ///
  /// In en, this message translates to:
  /// **'Dark'**
  String get dark;

  /// No description provided for @system.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get system;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @signIn.
  ///
  /// In en, this message translates to:
  /// **'Sign in'**
  String get signIn;

  /// No description provided for @signOut.
  ///
  /// In en, this message translates to:
  /// **'Sign out'**
  String get signOut;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @account.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get account;

  /// No description provided for @providers.
  ///
  /// In en, this message translates to:
  /// **'Providers'**
  String get providers;

  /// No description provided for @provider.
  ///
  /// In en, this message translates to:
  /// **'Provider'**
  String get provider;

  /// No description provided for @providersDescription.
  ///
  /// In en, this message translates to:
  /// **'Manage the coding agents available on this server.'**
  String get providersDescription;

  /// No description provided for @noProvidersConfigured.
  ///
  /// In en, this message translates to:
  /// **'No providers configured'**
  String get noProvidersConfigured;

  /// No description provided for @noProvidersDescription.
  ///
  /// In en, this message translates to:
  /// **'Add a provider instance to use another coding agent.'**
  String get noProvidersDescription;

  /// No description provided for @personalization.
  ///
  /// In en, this message translates to:
  /// **'Personalization'**
  String get personalization;

  /// No description provided for @manage.
  ///
  /// In en, this message translates to:
  /// **'Manage'**
  String get manage;

  /// No description provided for @projects.
  ///
  /// In en, this message translates to:
  /// **'Projects'**
  String get projects;

  /// Sidebar section title for the open project's threads
  ///
  /// In en, this message translates to:
  /// **'Threads'**
  String get threads;

  /// Project groups feature label
  ///
  /// In en, this message translates to:
  /// **'Groups'**
  String get groups;

  /// Sidebar group filter showing every project
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get groupFilterAll;

  /// Sidebar group filter showing only projects with no group
  ///
  /// In en, this message translates to:
  /// **'Uncategorized'**
  String get groupFilterUncategorized;

  /// No description provided for @newGroup.
  ///
  /// In en, this message translates to:
  /// **'New group'**
  String get newGroup;

  /// No description provided for @manageGroups.
  ///
  /// In en, this message translates to:
  /// **'Manage groups'**
  String get manageGroups;

  /// No description provided for @groupNameHint.
  ///
  /// In en, this message translates to:
  /// **'Group name'**
  String get groupNameHint;

  /// No description provided for @renameGroup.
  ///
  /// In en, this message translates to:
  /// **'Rename group'**
  String get renameGroup;

  /// No description provided for @deleteGroup.
  ///
  /// In en, this message translates to:
  /// **'Delete group'**
  String get deleteGroup;

  /// No description provided for @deleteGroupConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete group \"{name}\"? Its projects stay in the list, ungrouped.'**
  String deleteGroupConfirm(String name);

  /// Menu item that removes a project from its group
  ///
  /// In en, this message translates to:
  /// **'No group'**
  String get noGroup;

  /// No description provided for @groupEmpty.
  ///
  /// In en, this message translates to:
  /// **'No projects in this group.'**
  String get groupEmpty;

  /// No description provided for @uncategorizedEmpty.
  ///
  /// In en, this message translates to:
  /// **'No uncategorized projects.'**
  String get uncategorizedEmpty;

  /// Submenu label for assigning a project to a group
  ///
  /// In en, this message translates to:
  /// **'Group'**
  String get projectGroupMenu;

  /// No description provided for @groupProjectsCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 project} other{{count} projects}}'**
  String groupProjectsCount(int count);

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @theme.
  ///
  /// In en, this message translates to:
  /// **'Theme'**
  String get theme;

  /// No description provided for @root.
  ///
  /// In en, this message translates to:
  /// **'root'**
  String get root;

  /// No description provided for @home.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get home;

  /// No description provided for @up.
  ///
  /// In en, this message translates to:
  /// **'Up'**
  String get up;

  /// No description provided for @newProject.
  ///
  /// In en, this message translates to:
  /// **'New project'**
  String get newProject;

  /// No description provided for @addProject.
  ///
  /// In en, this message translates to:
  /// **'Add project'**
  String get addProject;

  /// No description provided for @addProjectLocalTitle.
  ///
  /// In en, this message translates to:
  /// **'Local folder'**
  String get addProjectLocalTitle;

  /// No description provided for @addProjectLocalDescription.
  ///
  /// In en, this message translates to:
  /// **'Browse a folder on disk'**
  String get addProjectLocalDescription;

  /// No description provided for @addProjectCreateTitle.
  ///
  /// In en, this message translates to:
  /// **'Create new'**
  String get addProjectCreateTitle;

  /// No description provided for @addProjectCreateDescription.
  ///
  /// In en, this message translates to:
  /// **'Create an empty folder and add it as a project'**
  String get addProjectCreateDescription;

  /// No description provided for @addProjectCloneDescription.
  ///
  /// In en, this message translates to:
  /// **'Clone from a remote URL'**
  String get addProjectCloneDescription;

  /// No description provided for @createProjectTitle.
  ///
  /// In en, this message translates to:
  /// **'Create project'**
  String get createProjectTitle;

  /// No description provided for @createProjectDestination.
  ///
  /// In en, this message translates to:
  /// **'Will be created at {path}'**
  String createProjectDestination(String path);

  /// No description provided for @cloneRepo.
  ///
  /// In en, this message translates to:
  /// **'Clone repository'**
  String get cloneRepo;

  /// No description provided for @cloneRepoDescription.
  ///
  /// In en, this message translates to:
  /// **'Clone a remote repository into the configured clone root.'**
  String get cloneRepoDescription;

  /// No description provided for @cloneRepoUrlLabel.
  ///
  /// In en, this message translates to:
  /// **'Remote URL'**
  String get cloneRepoUrlLabel;

  /// No description provided for @cloneRepoButton.
  ///
  /// In en, this message translates to:
  /// **'Clone'**
  String get cloneRepoButton;

  /// No description provided for @cloneRepoOpenProject.
  ///
  /// In en, this message translates to:
  /// **'Open project'**
  String get cloneRepoOpenProject;

  /// No description provided for @newFolder.
  ///
  /// In en, this message translates to:
  /// **'New folder'**
  String get newFolder;

  /// No description provided for @rename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get rename;

  /// No description provided for @renameProject.
  ///
  /// In en, this message translates to:
  /// **'Rename project'**
  String get renameProject;

  /// No description provided for @renameThread.
  ///
  /// In en, this message translates to:
  /// **'Rename thread'**
  String get renameThread;

  /// No description provided for @pin.
  ///
  /// In en, this message translates to:
  /// **'Pin'**
  String get pin;

  /// No description provided for @unpin.
  ///
  /// In en, this message translates to:
  /// **'Unpin'**
  String get unpin;

  /// No description provided for @pinned.
  ///
  /// In en, this message translates to:
  /// **'Pinned'**
  String get pinned;

  /// No description provided for @newName.
  ///
  /// In en, this message translates to:
  /// **'New name'**
  String get newName;

  /// No description provided for @options.
  ///
  /// In en, this message translates to:
  /// **'Options'**
  String get options;

  /// No description provided for @ownerBadge.
  ///
  /// In en, this message translates to:
  /// **'Owner'**
  String get ownerBadge;

  /// No description provided for @enable2fa.
  ///
  /// In en, this message translates to:
  /// **'Enable 2FA'**
  String get enable2fa;

  /// No description provided for @totpSetupInstructions.
  ///
  /// In en, this message translates to:
  /// **'Scan this secret in your authenticator app, then enter the current code.'**
  String get totpSetupInstructions;

  /// No description provided for @verify.
  ///
  /// In en, this message translates to:
  /// **'Verify'**
  String get verify;

  /// No description provided for @name.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get name;

  /// No description provided for @myProjectHint.
  ///
  /// In en, this message translates to:
  /// **'My project'**
  String get myProjectHint;

  /// No description provided for @path.
  ///
  /// In en, this message translates to:
  /// **'Path'**
  String get path;

  /// No description provided for @projectPathHint.
  ///
  /// In en, this message translates to:
  /// **'relative/path or /absolute/project/path'**
  String get projectPathHint;

  /// No description provided for @browseToThisPath.
  ///
  /// In en, this message translates to:
  /// **'Browse to this path'**
  String get browseToThisPath;

  /// No description provided for @selectCurrentFolder.
  ///
  /// In en, this message translates to:
  /// **'Select current folder'**
  String get selectCurrentFolder;

  /// No description provided for @pathTraversalNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'Path traversal is not allowed'**
  String get pathTraversalNotAllowed;

  /// No description provided for @nameAndPathRequired.
  ///
  /// In en, this message translates to:
  /// **'Name and path are required'**
  String get nameAndPathRequired;

  /// No description provided for @noSubfoldersHere.
  ///
  /// In en, this message translates to:
  /// **'No subfolders here'**
  String get noSubfoldersHere;

  /// No description provided for @permissionRequest.
  ///
  /// In en, this message translates to:
  /// **'Permission request'**
  String get permissionRequest;

  /// No description provided for @askRequest.
  ///
  /// In en, this message translates to:
  /// **'Agent question'**
  String get askRequest;

  /// No description provided for @allowThisAction.
  ///
  /// In en, this message translates to:
  /// **'Allow this action?'**
  String get allowThisAction;

  /// No description provided for @allowOnce.
  ///
  /// In en, this message translates to:
  /// **'Allow once'**
  String get allowOnce;

  /// No description provided for @allowAlways.
  ///
  /// In en, this message translates to:
  /// **'Allow always'**
  String get allowAlways;

  /// No description provided for @rejectOnce.
  ///
  /// In en, this message translates to:
  /// **'Reject once'**
  String get rejectOnce;

  /// No description provided for @rejectAlways.
  ///
  /// In en, this message translates to:
  /// **'Reject always'**
  String get rejectAlways;

  /// No description provided for @dropZoneFileTooLarge.
  ///
  /// In en, this message translates to:
  /// **'{name} is too large (max 8 MB)'**
  String dropZoneFileTooLarge(String name);

  /// No description provided for @dropZoneReadFileFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to read file: {error}'**
  String dropZoneReadFileFailed(String error);

  /// No description provided for @dropZoneAttachFilesFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to attach files: {error}'**
  String dropZoneAttachFilesFailed(String error);

  /// No description provided for @dropZonePickFilesFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to pick files: {error}'**
  String dropZonePickFilesFailed(String error);

  /// No description provided for @dropZoneDropHere.
  ///
  /// In en, this message translates to:
  /// **'Drop files here to attach'**
  String get dropZoneDropHere;

  /// No description provided for @attachSourcePhotoLibrary.
  ///
  /// In en, this message translates to:
  /// **'Photo Library'**
  String get attachSourcePhotoLibrary;

  /// No description provided for @attachSourceTakePhotoOrVideo.
  ///
  /// In en, this message translates to:
  /// **'Take Photo or Video'**
  String get attachSourceTakePhotoOrVideo;

  /// No description provided for @attachSourceTakePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take Photo'**
  String get attachSourceTakePhoto;

  /// No description provided for @attachSourceRecordVideo.
  ///
  /// In en, this message translates to:
  /// **'Record Video'**
  String get attachSourceRecordVideo;

  /// No description provided for @attachSourceBrowse.
  ///
  /// In en, this message translates to:
  /// **'Browse'**
  String get attachSourceBrowse;

  /// No description provided for @issueUrlUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Not a supported {provider} issue URL'**
  String issueUrlUnsupported(String provider);

  /// No description provided for @mergeRequestUrlUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Not a supported {provider} merge request URL'**
  String mergeRequestUrlUnsupported(String provider);

  /// No description provided for @pullRequestUrlUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Not a supported {provider} pull request URL'**
  String pullRequestUrlUnsupported(String provider);

  /// No description provided for @untitledIssue.
  ///
  /// In en, this message translates to:
  /// **'Untitled issue'**
  String get untitledIssue;

  /// No description provided for @untitledMergeRequest.
  ///
  /// In en, this message translates to:
  /// **'Untitled merge request'**
  String get untitledMergeRequest;

  /// No description provided for @untitledPullRequest.
  ///
  /// In en, this message translates to:
  /// **'Untitled pull request'**
  String get untitledPullRequest;

  /// No description provided for @attachFiles.
  ///
  /// In en, this message translates to:
  /// **'Attach files'**
  String get attachFiles;

  /// No description provided for @removeAttachment.
  ///
  /// In en, this message translates to:
  /// **'Remove attachment'**
  String get removeAttachment;

  /// No description provided for @files.
  ///
  /// In en, this message translates to:
  /// **'Files'**
  String get files;

  /// No description provided for @emptyFolder.
  ///
  /// In en, this message translates to:
  /// **'Empty folder'**
  String get emptyFolder;

  /// No description provided for @folderNameHint.
  ///
  /// In en, this message translates to:
  /// **'Folder name'**
  String get folderNameHint;

  /// No description provided for @deleteName.
  ///
  /// In en, this message translates to:
  /// **'Delete {name}?'**
  String deleteName(String name);

  /// No description provided for @searchModels.
  ///
  /// In en, this message translates to:
  /// **'Search models...'**
  String get searchModels;

  /// No description provided for @noModelsFound.
  ///
  /// In en, this message translates to:
  /// **'No models found'**
  String get noModelsFound;

  /// No description provided for @favorites.
  ///
  /// In en, this message translates to:
  /// **'Favorites'**
  String get favorites;

  /// No description provided for @noFavoritesYet.
  ///
  /// In en, this message translates to:
  /// **'No favorites yet'**
  String get noFavoritesYet;

  /// No description provided for @addToFavorites.
  ///
  /// In en, this message translates to:
  /// **'Add to favorites'**
  String get addToFavorites;

  /// No description provided for @removeFromFavorites.
  ///
  /// In en, this message translates to:
  /// **'Remove from favorites'**
  String get removeFromFavorites;

  /// No description provided for @newLabel.
  ///
  /// In en, this message translates to:
  /// **'New'**
  String get newLabel;

  /// No description provided for @beta.
  ///
  /// In en, this message translates to:
  /// **'Beta'**
  String get beta;

  /// No description provided for @noModelSelected.
  ///
  /// In en, this message translates to:
  /// **'No model selected'**
  String get noModelSelected;

  /// No description provided for @model.
  ///
  /// In en, this message translates to:
  /// **'Model'**
  String get model;

  /// Label for the reasoning effort dropdown
  ///
  /// In en, this message translates to:
  /// **'Reasoning'**
  String get reasoning;

  /// Badge shown next to the provider's default reasoning level
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get reasoningDefault;

  /// No description provided for @selected.
  ///
  /// In en, this message translates to:
  /// **'Selected'**
  String get selected;

  /// No description provided for @selectModel.
  ///
  /// In en, this message translates to:
  /// **'Select model'**
  String get selectModel;

  /// No description provided for @modelContextLabel.
  ///
  /// In en, this message translates to:
  /// **'Context'**
  String get modelContextLabel;

  /// No description provided for @modelOutputLabel.
  ///
  /// In en, this message translates to:
  /// **'Output'**
  String get modelOutputLabel;

  /// No description provided for @costTierLabel.
  ///
  /// In en, this message translates to:
  /// **'Cost tier'**
  String get costTierLabel;

  /// No description provided for @pricingLabel.
  ///
  /// In en, this message translates to:
  /// **'Pricing'**
  String get pricingLabel;

  /// No description provided for @contextWithTokens.
  ///
  /// In en, this message translates to:
  /// **'{count} context'**
  String contextWithTokens(String count);

  /// No description provided for @otherFamily.
  ///
  /// In en, this message translates to:
  /// **'Other'**
  String get otherFamily;

  /// No description provided for @serverUrl.
  ///
  /// In en, this message translates to:
  /// **'Server URL'**
  String get serverUrl;

  /// No description provided for @serverUrlHint.
  ///
  /// In en, this message translates to:
  /// **'example.com'**
  String get serverUrlHint;

  /// No description provided for @serverUrlInvalid.
  ///
  /// In en, this message translates to:
  /// **'Do not include http:// or https:// in the server address'**
  String get serverUrlInvalid;

  /// No description provided for @disable2faTitle.
  ///
  /// In en, this message translates to:
  /// **'Disable 2FA?'**
  String get disable2faTitle;

  /// No description provided for @disable2faConfirmation.
  ///
  /// In en, this message translates to:
  /// **'This will remove TOTP-based two-factor authentication from your account. Are you sure?'**
  String get disable2faConfirmation;

  /// No description provided for @disable2fa.
  ///
  /// In en, this message translates to:
  /// **'Disable 2FA'**
  String get disable2fa;

  /// No description provided for @totpProofPrompt.
  ///
  /// In en, this message translates to:
  /// **'Enter your current password or 2FA code to continue.'**
  String get totpProofPrompt;

  /// No description provided for @passwordOrTotpCode.
  ///
  /// In en, this message translates to:
  /// **'Password or 2FA code'**
  String get passwordOrTotpCode;

  /// No description provided for @twoFactorAuthentication.
  ///
  /// In en, this message translates to:
  /// **'Two-factor authentication'**
  String get twoFactorAuthentication;

  /// No description provided for @twoFactorShort.
  ///
  /// In en, this message translates to:
  /// **'2FA'**
  String get twoFactorShort;

  /// No description provided for @user.
  ///
  /// In en, this message translates to:
  /// **'User'**
  String get user;

  /// No description provided for @active.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get active;

  /// No description provided for @noUsersYet.
  ///
  /// In en, this message translates to:
  /// **'No users yet.'**
  String get noUsersYet;

  /// No description provided for @command.
  ///
  /// In en, this message translates to:
  /// **'Command'**
  String get command;

  /// No description provided for @providerVersion.
  ///
  /// In en, this message translates to:
  /// **'Version'**
  String get providerVersion;

  /// No description provided for @providerUpToDate.
  ///
  /// In en, this message translates to:
  /// **'Up to date'**
  String get providerUpToDate;

  /// No description provided for @providerUpdateAvailable.
  ///
  /// In en, this message translates to:
  /// **'Update available: {version}'**
  String providerUpdateAvailable(String version);

  /// No description provided for @providerIsReachable.
  ///
  /// In en, this message translates to:
  /// **'Provider is reachable'**
  String get providerIsReachable;

  /// No description provided for @providerUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get providerUnavailable;

  /// No description provided for @providerCommandHint.
  ///
  /// In en, this message translates to:
  /// **'devin'**
  String get providerCommandHint;

  /// No description provided for @providerTestFailed.
  ///
  /// In en, this message translates to:
  /// **'Provider test failed: {error}'**
  String providerTestFailed(String error);

  /// No description provided for @addProviderInstance.
  ///
  /// In en, this message translates to:
  /// **'Add provider instance'**
  String get addProviderInstance;

  /// No description provided for @editProviderInstance.
  ///
  /// In en, this message translates to:
  /// **'Edit provider instance'**
  String get editProviderInstance;

  /// No description provided for @providerDriver.
  ///
  /// In en, this message translates to:
  /// **'Driver'**
  String get providerDriver;

  /// No description provided for @providerArguments.
  ///
  /// In en, this message translates to:
  /// **'Arguments'**
  String get providerArguments;

  /// No description provided for @providerArgumentsHint.
  ///
  /// In en, this message translates to:
  /// **'Each row is passed exactly as written, including spaces.'**
  String get providerArgumentsHint;

  /// No description provided for @addProviderArgument.
  ///
  /// In en, this message translates to:
  /// **'Add argument'**
  String get addProviderArgument;

  /// No description provided for @providerArgument.
  ///
  /// In en, this message translates to:
  /// **'Argument'**
  String get providerArgument;

  /// No description provided for @providerEnvironment.
  ///
  /// In en, this message translates to:
  /// **'Environment'**
  String get providerEnvironment;

  /// No description provided for @providerCustomModels.
  ///
  /// In en, this message translates to:
  /// **'Custom models'**
  String get providerCustomModels;

  /// No description provided for @addEnvironmentVariable.
  ///
  /// In en, this message translates to:
  /// **'Add variable'**
  String get addEnvironmentVariable;

  /// No description provided for @addCustomModel.
  ///
  /// In en, this message translates to:
  /// **'Add model'**
  String get addCustomModel;

  /// No description provided for @environmentVariableName.
  ///
  /// In en, this message translates to:
  /// **'Variable'**
  String get environmentVariableName;

  /// No description provided for @environmentVariableValue.
  ///
  /// In en, this message translates to:
  /// **'Value'**
  String get environmentVariableValue;

  /// No description provided for @secretEnvironmentVariable.
  ///
  /// In en, this message translates to:
  /// **'Secret'**
  String get secretEnvironmentVariable;

  /// No description provided for @secretValueUnchanged.
  ///
  /// In en, this message translates to:
  /// **'Leave empty to keep the saved secret'**
  String get secretValueUnchanged;

  /// No description provided for @modelId.
  ///
  /// In en, this message translates to:
  /// **'Model ID'**
  String get modelId;

  /// No description provided for @modelLabel.
  ///
  /// In en, this message translates to:
  /// **'Label'**
  String get modelLabel;

  /// No description provided for @probeProvider.
  ///
  /// In en, this message translates to:
  /// **'Probe'**
  String get probeProvider;

  /// No description provided for @deleteProviderInstanceConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete provider instance \"{name}\"? Threads that used it become read-only.'**
  String deleteProviderInstanceConfirm(String name);

  /// No description provided for @providerInstanceMissing.
  ///
  /// In en, this message translates to:
  /// **'This provider instance no longer exists. The thread is read-only.'**
  String get providerInstanceMissing;

  /// Label for the English language option in settings
  ///
  /// In en, this message translates to:
  /// **'English'**
  String get languageEnglish;

  /// Label for the Simplified Chinese language option in settings
  ///
  /// In en, this message translates to:
  /// **'Simplified Chinese'**
  String get languageSimplifiedChinese;

  /// No description provided for @menu.
  ///
  /// In en, this message translates to:
  /// **'Menu'**
  String get menu;

  /// No description provided for @newThreadIn.
  ///
  /// In en, this message translates to:
  /// **'New thread in {projectName}'**
  String newThreadIn(String projectName);

  /// No description provided for @noProjectsYet.
  ///
  /// In en, this message translates to:
  /// **'No projects yet.\nCreate one to get started.'**
  String get noProjectsYet;

  /// No description provided for @noThreadsYet.
  ///
  /// In en, this message translates to:
  /// **'No threads yet'**
  String get noThreadsYet;

  /// No description provided for @deleteThreadConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this thread? This cannot be undone.'**
  String get deleteThreadConfirm;

  /// No description provided for @deleteProjectConfirm.
  ///
  /// In en, this message translates to:
  /// **'Remove \"{name}\" from Devinorium? This deletes the project and all its threads from the database. The folder on disk is not touched.'**
  String deleteProjectConfirm(String name);

  /// No description provided for @deleteProject.
  ///
  /// In en, this message translates to:
  /// **'Delete project'**
  String get deleteProject;

  /// No description provided for @deleteThread.
  ///
  /// In en, this message translates to:
  /// **'Delete thread'**
  String get deleteThread;

  /// No description provided for @connected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get connected;

  /// No description provided for @disconnected.
  ///
  /// In en, this message translates to:
  /// **'Disconnected'**
  String get disconnected;

  /// No description provided for @checkingConnection.
  ///
  /// In en, this message translates to:
  /// **'Checking connection…'**
  String get checkingConnection;

  /// Label for the connected server version row in settings
  ///
  /// In en, this message translates to:
  /// **'Server version'**
  String get serverVersion;

  /// Title of the server self-update card in settings
  ///
  /// In en, this message translates to:
  /// **'Server update'**
  String get serverUpdate;

  /// No description provided for @serverUpdateHint.
  ///
  /// In en, this message translates to:
  /// **'Check releases for a newer server build and install it.'**
  String get serverUpdateHint;

  /// No description provided for @serverAutoUpdate.
  ///
  /// In en, this message translates to:
  /// **'Automatic updates'**
  String get serverAutoUpdate;

  /// No description provided for @serverAutoUpdateHint.
  ///
  /// In en, this message translates to:
  /// **'Install new server versions automatically when no threads are running.'**
  String get serverAutoUpdateHint;

  /// No description provided for @serverAutoUpdateFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not save the automatic update setting'**
  String get serverAutoUpdateFailed;

  /// No description provided for @serverUpdateCheck.
  ///
  /// In en, this message translates to:
  /// **'Check for updates'**
  String get serverUpdateCheck;

  /// No description provided for @serverUpdateApply.
  ///
  /// In en, this message translates to:
  /// **'Update and restart'**
  String get serverUpdateApply;

  /// No description provided for @serverUpdateApplying.
  ///
  /// In en, this message translates to:
  /// **'Downloading the update and restarting the server…'**
  String get serverUpdateApplying;

  /// No description provided for @serverUpdateAvailable.
  ///
  /// In en, this message translates to:
  /// **'Version {version} is available'**
  String serverUpdateAvailable(String version);

  /// No description provided for @serverUpdateUpToDate.
  ///
  /// In en, this message translates to:
  /// **'The server is up to date'**
  String get serverUpdateUpToDate;

  /// No description provided for @serverUpdateCheckFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not check for server updates'**
  String get serverUpdateCheckFailed;

  /// No description provided for @serverUpdateFailed.
  ///
  /// In en, this message translates to:
  /// **'The server update failed: {error}'**
  String serverUpdateFailed(String error);

  /// No description provided for @serverUpdateRestarting.
  ///
  /// In en, this message translates to:
  /// **'The server is restarting into version {version}'**
  String serverUpdateRestarting(String version);

  /// No description provided for @serverUpdateLocalMode.
  ///
  /// In en, this message translates to:
  /// **'The bundled server is updated together with the app'**
  String get serverUpdateLocalMode;

  /// No description provided for @serverUpdateDevMode.
  ///
  /// In en, this message translates to:
  /// **'Development instances cannot be updated this way'**
  String get serverUpdateDevMode;

  /// No description provided for @serverUpdateUnsupported.
  ///
  /// In en, this message translates to:
  /// **'No prebuilt server release exists for this platform'**
  String get serverUpdateUnsupported;

  /// No description provided for @serverUpdateUnwritableExeDir.
  ///
  /// In en, this message translates to:
  /// **'Self-update cannot write to the executable directory; update the package instead'**
  String get serverUpdateUnwritableExeDir;

  /// No description provided for @topics.
  ///
  /// In en, this message translates to:
  /// **'Topics'**
  String get topics;

  /// No description provided for @timeAgoJustNow.
  ///
  /// In en, this message translates to:
  /// **'just now'**
  String get timeAgoJustNow;

  /// No description provided for @timeAgoMinutes.
  ///
  /// In en, this message translates to:
  /// **'{count}m ago'**
  String timeAgoMinutes(int count);

  /// No description provided for @timeAgoHours.
  ///
  /// In en, this message translates to:
  /// **'{count}h ago'**
  String timeAgoHours(int count);

  /// No description provided for @timeAgoDays.
  ///
  /// In en, this message translates to:
  /// **'{count}d ago'**
  String timeAgoDays(int count);

  /// No description provided for @timeAgoMonths.
  ///
  /// In en, this message translates to:
  /// **'{count}mo ago'**
  String timeAgoMonths(int count);

  /// No description provided for @timeAgoYears.
  ///
  /// In en, this message translates to:
  /// **'{count}y ago'**
  String timeAgoYears(int count);

  /// No description provided for @selectOrCreateThread.
  ///
  /// In en, this message translates to:
  /// **'Select or create a thread'**
  String get selectOrCreateThread;

  /// No description provided for @terminal.
  ///
  /// In en, this message translates to:
  /// **'Terminal'**
  String get terminal;

  /// No description provided for @selectOrCreateThreadToChat.
  ///
  /// In en, this message translates to:
  /// **'Select or create a thread to start chatting.'**
  String get selectOrCreateThreadToChat;

  /// No description provided for @startConversationHint.
  ///
  /// In en, this message translates to:
  /// **'Start the conversation by sending a message below.'**
  String get startConversationHint;

  /// No description provided for @messageRoleYou.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get messageRoleYou;

  /// No description provided for @messageRoleAssistant.
  ///
  /// In en, this message translates to:
  /// **'Assistant'**
  String get messageRoleAssistant;

  /// No description provided for @messageRoleError.
  ///
  /// In en, this message translates to:
  /// **'Error'**
  String get messageRoleError;

  /// No description provided for @messageRoleSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get messageRoleSystem;

  /// No description provided for @copyMessage.
  ///
  /// In en, this message translates to:
  /// **'Copy message'**
  String get copyMessage;

  /// No description provided for @regenerate.
  ///
  /// In en, this message translates to:
  /// **'Regenerate'**
  String get regenerate;

  /// No description provided for @editMessageTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit message'**
  String get editMessageTitle;

  /// No description provided for @editAndResend.
  ///
  /// In en, this message translates to:
  /// **'Edit and resend'**
  String get editAndResend;

  /// No description provided for @resend.
  ///
  /// In en, this message translates to:
  /// **'Resend'**
  String get resend;

  /// No description provided for @today.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get today;

  /// No description provided for @yesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get yesterday;

  /// No description provided for @thinking.
  ///
  /// In en, this message translates to:
  /// **'Thinking'**
  String get thinking;

  /// No description provided for @thought.
  ///
  /// In en, this message translates to:
  /// **'Thought'**
  String get thought;

  /// No description provided for @hideThinking.
  ///
  /// In en, this message translates to:
  /// **'Hide thinking'**
  String get hideThinking;

  /// No description provided for @showThinking.
  ///
  /// In en, this message translates to:
  /// **'Show thinking'**
  String get showThinking;

  /// No description provided for @waitingForShell.
  ///
  /// In en, this message translates to:
  /// **'Waiting for shell'**
  String get waitingForShell;

  /// No description provided for @waitingForApproval.
  ///
  /// In en, this message translates to:
  /// **'Waiting for approval'**
  String get waitingForApproval;

  /// No description provided for @waitingForAnswer.
  ///
  /// In en, this message translates to:
  /// **'Waiting for answer'**
  String get waitingForAnswer;

  /// No description provided for @activityEdited.
  ///
  /// In en, this message translates to:
  /// **'Edited'**
  String get activityEdited;

  /// No description provided for @activityRan.
  ///
  /// In en, this message translates to:
  /// **'Ran'**
  String get activityRan;

  /// No description provided for @activityRead.
  ///
  /// In en, this message translates to:
  /// **'Read'**
  String get activityRead;

  /// No description provided for @activityUsed.
  ///
  /// In en, this message translates to:
  /// **'Used'**
  String get activityUsed;

  /// No description provided for @activityExplored.
  ///
  /// In en, this message translates to:
  /// **'Explored'**
  String get activityExplored;

  /// No description provided for @activityFiles.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} file} other{{count} files}}'**
  String activityFiles(int count);

  /// No description provided for @activitySearches.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} search} other{{count} searches}}'**
  String activitySearches(int count);

  /// No description provided for @activityCommands.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} command} other{{count} commands}}'**
  String activityCommands(int count);

  /// No description provided for @activityTools.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{{count} tool} other{{count} tools}}'**
  String activityTools(int count);

  /// No description provided for @toolGroupReadFiles.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Read {count} file} other{Read {count} files}}'**
  String toolGroupReadFiles(num count);

  /// No description provided for @toolGroupChangedFiles.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Changed {count} file} other{Changed {count} files}}'**
  String toolGroupChangedFiles(num count);

  /// No description provided for @toolGroupRanCommands.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Ran {count} command} other{Ran {count} commands}}'**
  String toolGroupRanCommands(num count);

  /// No description provided for @toolGroupSearched.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Searched {count} time} other{Searched {count} times}}'**
  String toolGroupSearched(num count);

  /// No description provided for @toolGroupUsedTools.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{Used {count} tool} other{Used {count} tools}}'**
  String toolGroupUsedTools(num count);

  /// No description provided for @composerHint.
  ///
  /// In en, this message translates to:
  /// **'Ask a question or drop files here'**
  String get composerHint;

  /// No description provided for @permissionModeNormal.
  ///
  /// In en, this message translates to:
  /// **'Ask every time'**
  String get permissionModeNormal;

  /// No description provided for @permissionModeAcceptEdits.
  ///
  /// In en, this message translates to:
  /// **'Confirm edits'**
  String get permissionModeAcceptEdits;

  /// No description provided for @permissionModeSmart.
  ///
  /// In en, this message translates to:
  /// **'Smart confirm'**
  String get permissionModeSmart;

  /// No description provided for @permissionModeBypass.
  ///
  /// In en, this message translates to:
  /// **'Auto-run'**
  String get permissionModeBypass;

  /// Label for the settings dropdown picking the permission level new threads start with
  ///
  /// In en, this message translates to:
  /// **'Default permission level'**
  String get defaultPermissionLevel;

  /// Hint under the default permission level setting clarifying it does not change the open thread
  ///
  /// In en, this message translates to:
  /// **'Applied to new threads'**
  String get defaultPermissionLevelHint;

  /// No description provided for @preview.
  ///
  /// In en, this message translates to:
  /// **'Preview'**
  String get preview;

  /// No description provided for @output.
  ///
  /// In en, this message translates to:
  /// **'Output'**
  String get output;

  /// No description provided for @changed.
  ///
  /// In en, this message translates to:
  /// **'Changed'**
  String get changed;

  /// No description provided for @tagNeedsApproval.
  ///
  /// In en, this message translates to:
  /// **'Needs approval'**
  String get tagNeedsApproval;

  /// No description provided for @tagRunning.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get tagRunning;

  /// No description provided for @tagWorking.
  ///
  /// In en, this message translates to:
  /// **'Working'**
  String get tagWorking;

  /// No description provided for @tagFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get tagFailed;

  /// No description provided for @tagDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get tagDone;

  /// No description provided for @tagStopped.
  ///
  /// In en, this message translates to:
  /// **'Stopped'**
  String get tagStopped;

  /// No description provided for @tagRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Rate limited'**
  String get tagRateLimited;

  /// Countdown banner shown while a run waits out a provider rate limit
  ///
  /// In en, this message translates to:
  /// **'Rate limited, retrying in {time}'**
  String rateLimitedRetryingIn(String time);

  /// No description provided for @noValue.
  ///
  /// In en, this message translates to:
  /// **'—'**
  String get noValue;

  /// No description provided for @tokensMillionSuffix.
  ///
  /// In en, this message translates to:
  /// **'{count}M'**
  String tokensMillionSuffix(String count);

  /// No description provided for @tokensThousandSuffix.
  ///
  /// In en, this message translates to:
  /// **'{count}K'**
  String tokensThousandSuffix(String count);

  /// No description provided for @tokensCount.
  ///
  /// In en, this message translates to:
  /// **'{count}'**
  String tokensCount(String count);

  /// No description provided for @sizeBytes.
  ///
  /// In en, this message translates to:
  /// **'{count} B'**
  String sizeBytes(String count);

  /// No description provided for @sizeKilobytes.
  ///
  /// In en, this message translates to:
  /// **'{count} KB'**
  String sizeKilobytes(String count);

  /// No description provided for @sizeMegabytes.
  ///
  /// In en, this message translates to:
  /// **'{count} MB'**
  String sizeMegabytes(String count);

  /// No description provided for @sizeGigabytes.
  ///
  /// In en, this message translates to:
  /// **'{count} GB'**
  String sizeGigabytes(String count);

  /// No description provided for @breadcrumbSeparator.
  ///
  /// In en, this message translates to:
  /// **' / '**
  String get breadcrumbSeparator;

  /// No description provided for @messageLoading.
  ///
  /// In en, this message translates to:
  /// **'...'**
  String get messageLoading;

  /// No description provided for @readFileTitle.
  ///
  /// In en, this message translates to:
  /// **'Read {fileName}'**
  String readFileTitle(String fileName);

  /// No description provided for @readFileLineCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 line} other{{count} lines}}'**
  String readFileLineCount(int count);

  /// No description provided for @readFileLineRange.
  ///
  /// In en, this message translates to:
  /// **'{start}-{end}'**
  String readFileLineRange(int start, int end);

  /// No description provided for @readFileNoContent.
  ///
  /// In en, this message translates to:
  /// **'No content'**
  String get readFileNoContent;

  /// No description provided for @editFileNoDiff.
  ///
  /// In en, this message translates to:
  /// **'No diff content yet'**
  String get editFileNoDiff;

  /// No description provided for @editFileOpenInFiles.
  ///
  /// In en, this message translates to:
  /// **'Open in files'**
  String get editFileOpenInFiles;

  /// No description provided for @gitBranches.
  ///
  /// In en, this message translates to:
  /// **'Branches'**
  String get gitBranches;

  /// No description provided for @pull.
  ///
  /// In en, this message translates to:
  /// **'Pull'**
  String get pull;

  /// No description provided for @push.
  ///
  /// In en, this message translates to:
  /// **'Push'**
  String get push;

  /// No description provided for @refresh.
  ///
  /// In en, this message translates to:
  /// **'Refresh'**
  String get refresh;

  /// No description provided for @commit.
  ///
  /// In en, this message translates to:
  /// **'Commit'**
  String get commit;

  /// No description provided for @commitMessageHint.
  ///
  /// In en, this message translates to:
  /// **'Commit message'**
  String get commitMessageHint;

  /// No description provided for @stage.
  ///
  /// In en, this message translates to:
  /// **'Stage'**
  String get stage;

  /// No description provided for @unstage.
  ///
  /// In en, this message translates to:
  /// **'Unstage'**
  String get unstage;

  /// No description provided for @stageAll.
  ///
  /// In en, this message translates to:
  /// **'Stage all'**
  String get stageAll;

  /// No description provided for @unstageAll.
  ///
  /// In en, this message translates to:
  /// **'Unstage all'**
  String get unstageAll;

  /// No description provided for @stagedChanges.
  ///
  /// In en, this message translates to:
  /// **'Staged changes'**
  String get stagedChanges;

  /// No description provided for @notGitRepo.
  ///
  /// In en, this message translates to:
  /// **'Not a git repository'**
  String get notGitRepo;

  /// No description provided for @changesUnsupportedBackend.
  ///
  /// In en, this message translates to:
  /// **'This server is too old for the Changes panel. Update the backend and restart the app.'**
  String get changesUnsupportedBackend;

  /// No description provided for @gitUnsupportedBackend.
  ///
  /// In en, this message translates to:
  /// **'This server is too old for the Git panel. Update the backend and restart the app.'**
  String get gitUnsupportedBackend;

  /// No description provided for @gitCommitAllConfirm.
  ///
  /// In en, this message translates to:
  /// **'There are no staged changes. Stage all changes and commit?'**
  String get gitCommitAllConfirm;

  /// No description provided for @discard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get discard;

  /// No description provided for @discardAll.
  ///
  /// In en, this message translates to:
  /// **'Discard all'**
  String get discardAll;

  /// No description provided for @discardFileConfirm.
  ///
  /// In en, this message translates to:
  /// **'Discard all changes to {path}? This cannot be undone.'**
  String discardFileConfirm(String path);

  /// No description provided for @discardUntrackedConfirm.
  ///
  /// In en, this message translates to:
  /// **'Permanently delete {path}? This cannot be undone.'**
  String discardUntrackedConfirm(String path);

  /// No description provided for @discardAllConfirm.
  ///
  /// In en, this message translates to:
  /// **'Discard all {count} changed files? This cannot be undone.'**
  String discardAllConfirm(int count);

  /// No description provided for @history.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get history;

  /// No description provided for @noCommits.
  ///
  /// In en, this message translates to:
  /// **'No commits yet'**
  String get noCommits;

  /// No description provided for @mergeRequests.
  ///
  /// In en, this message translates to:
  /// **'Merge requests'**
  String get mergeRequests;

  /// No description provided for @noMergeRequests.
  ///
  /// In en, this message translates to:
  /// **'No open merge requests'**
  String get noMergeRequests;

  /// No description provided for @pullRequests.
  ///
  /// In en, this message translates to:
  /// **'Pull requests'**
  String get pullRequests;

  /// No description provided for @noPullRequests.
  ///
  /// In en, this message translates to:
  /// **'No open pull requests'**
  String get noPullRequests;

  /// No description provided for @issues.
  ///
  /// In en, this message translates to:
  /// **'Issues'**
  String get issues;

  /// No description provided for @noIssues.
  ///
  /// In en, this message translates to:
  /// **'No open issues'**
  String get noIssues;

  /// No description provided for @reviewNoRemote.
  ///
  /// In en, this message translates to:
  /// **'This repository has no GitHub or GitLab remote'**
  String get reviewNoRemote;

  /// No description provided for @noDiffAvailable.
  ///
  /// In en, this message translates to:
  /// **'No diff preview available'**
  String get noDiffAvailable;

  /// No description provided for @openFile.
  ///
  /// In en, this message translates to:
  /// **'Open file'**
  String get openFile;

  /// No description provided for @copySha.
  ///
  /// In en, this message translates to:
  /// **'Copy commit SHA'**
  String get copySha;

  /// No description provided for @createBranch.
  ///
  /// In en, this message translates to:
  /// **'Create branch'**
  String get createBranch;

  /// No description provided for @branchName.
  ///
  /// In en, this message translates to:
  /// **'Branch name'**
  String get branchName;

  /// No description provided for @baseBranchOptional.
  ///
  /// In en, this message translates to:
  /// **'Base branch (optional)'**
  String get baseBranchOptional;

  /// No description provided for @worktreeBranchLocked.
  ///
  /// In en, this message translates to:
  /// **'This thread is on a worktree, so the main checkout cannot be switched'**
  String get worktreeBranchLocked;

  /// No description provided for @git.
  ///
  /// In en, this message translates to:
  /// **'Git'**
  String get git;

  /// No description provided for @gitConnections.
  ///
  /// In en, this message translates to:
  /// **'Connections'**
  String get gitConnections;

  /// No description provided for @gitlab.
  ///
  /// In en, this message translates to:
  /// **'GitLab'**
  String get gitlab;

  /// No description provided for @github.
  ///
  /// In en, this message translates to:
  /// **'GitHub'**
  String get github;

  /// No description provided for @comingSoon.
  ///
  /// In en, this message translates to:
  /// **'Coming soon'**
  String get comingSoon;

  /// No description provided for @connect.
  ///
  /// In en, this message translates to:
  /// **'Connect'**
  String get connect;

  /// No description provided for @disconnect.
  ///
  /// In en, this message translates to:
  /// **'Disconnect'**
  String get disconnect;

  /// No description provided for @notConnected.
  ///
  /// In en, this message translates to:
  /// **'Not connected'**
  String get notConnected;

  /// No description provided for @connectedAs.
  ///
  /// In en, this message translates to:
  /// **'Connected as {account}'**
  String connectedAs(String account);

  /// No description provided for @token.
  ///
  /// In en, this message translates to:
  /// **'Token'**
  String get token;

  /// No description provided for @hostname.
  ///
  /// In en, this message translates to:
  /// **'Hostname'**
  String get hostname;

  /// No description provided for @gitlabComHint.
  ///
  /// In en, this message translates to:
  /// **'gitlab.com'**
  String get gitlabComHint;

  /// No description provided for @gitlabConnectFailed.
  ///
  /// In en, this message translates to:
  /// **'GitLab connect failed: {error}'**
  String gitlabConnectFailed(String error);

  /// No description provided for @gitlabDisconnectFailed.
  ///
  /// In en, this message translates to:
  /// **'GitLab disconnect failed: {error}'**
  String gitlabDisconnectFailed(String error);

  /// No description provided for @loading.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get loading;

  /// No description provided for @gitlabNotInstalled.
  ///
  /// In en, this message translates to:
  /// **'GitLab CLI (glab) is not installed'**
  String get gitlabNotInstalled;

  /// No description provided for @gitlabConnectHint.
  ///
  /// In en, this message translates to:
  /// **'Run glab auth login in your terminal, then tap Connect.'**
  String get gitlabConnectHint;

  /// No description provided for @githubNotInstalled.
  ///
  /// In en, this message translates to:
  /// **'GitHub CLI (gh) is not installed'**
  String get githubNotInstalled;

  /// No description provided for @githubConnectHint.
  ///
  /// In en, this message translates to:
  /// **'Run gh auth login in your terminal, then tap Connect.'**
  String get githubConnectHint;

  /// No description provided for @githubConnectFailed.
  ///
  /// In en, this message translates to:
  /// **'GitHub connect failed: {error}'**
  String githubConnectFailed(String error);

  /// No description provided for @githubDisconnectFailed.
  ///
  /// In en, this message translates to:
  /// **'GitHub disconnect failed: {error}'**
  String githubDisconnectFailed(String error);

  /// No description provided for @none.
  ///
  /// In en, this message translates to:
  /// **'None'**
  String get none;

  /// No description provided for @createAndSwitchBranch.
  ///
  /// In en, this message translates to:
  /// **'Create and switch'**
  String get createAndSwitchBranch;

  /// No description provided for @send.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get send;

  /// No description provided for @next.
  ///
  /// In en, this message translates to:
  /// **'Next'**
  String get next;

  /// No description provided for @previous.
  ///
  /// In en, this message translates to:
  /// **'Previous'**
  String get previous;

  /// No description provided for @stopGenerating.
  ///
  /// In en, this message translates to:
  /// **'Stop generating'**
  String get stopGenerating;

  /// No description provided for @notifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get notifications;

  /// No description provided for @completionNotifications.
  ///
  /// In en, this message translates to:
  /// **'Notify on thread events'**
  String get completionNotifications;

  /// No description provided for @completionNotificationsDescription.
  ///
  /// In en, this message translates to:
  /// **'Show a notification when a run finishes, fails, stops, or needs your input.'**
  String get completionNotificationsDescription;

  /// No description provided for @pushNotifications.
  ///
  /// In en, this message translates to:
  /// **'Background notifications'**
  String get pushNotifications;

  /// No description provided for @pushNotificationsDescription.
  ///
  /// In en, this message translates to:
  /// **'Deliver notifications to this device even when the app is closed.'**
  String get pushNotificationsDescription;

  /// No description provided for @pushNotificationsUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Background push is not supported by this browser or server.'**
  String get pushNotificationsUnsupported;

  /// No description provided for @notificationPermissionDenied.
  ///
  /// In en, this message translates to:
  /// **'Notifications are blocked. Allow them in your browser or system settings to enable them.'**
  String get notificationPermissionDenied;

  /// No description provided for @notificationPermissionRequest.
  ///
  /// In en, this message translates to:
  /// **'Notifications are on but need your permission to appear.'**
  String get notificationPermissionRequest;

  /// No description provided for @notificationPermissionAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get notificationPermissionAllow;

  /// No description provided for @sendTestNotification.
  ///
  /// In en, this message translates to:
  /// **'Send test notification'**
  String get sendTestNotification;

  /// No description provided for @testNotificationSent.
  ///
  /// In en, this message translates to:
  /// **'Test notification sent.'**
  String get testNotificationSent;

  /// No description provided for @multipleWindows.
  ///
  /// In en, this message translates to:
  /// **'Multiple windows'**
  String get multipleWindows;

  /// No description provided for @multipleWindowsDescription.
  ///
  /// In en, this message translates to:
  /// **'Launching Devinorium again opens a new window instead of focusing the existing one. All windows share the bundled server.'**
  String get multipleWindowsDescription;

  /// No description provided for @testNotificationFailed.
  ///
  /// In en, this message translates to:
  /// **'No push subscription accepted the test notification.'**
  String get testNotificationFailed;

  /// No description provided for @notificationChannelRuns.
  ///
  /// In en, this message translates to:
  /// **'Thread runs'**
  String get notificationChannelRuns;

  /// No description provided for @notificationChannelAlerts.
  ///
  /// In en, this message translates to:
  /// **'Attention requests'**
  String get notificationChannelAlerts;

  /// No description provided for @threadCompletedTitle.
  ///
  /// In en, this message translates to:
  /// **'Thread completed'**
  String get threadCompletedTitle;

  /// No description provided for @threadCompletedBody.
  ///
  /// In en, this message translates to:
  /// **'{title} has finished running.'**
  String threadCompletedBody(String title);

  /// No description provided for @threadFailedTitle.
  ///
  /// In en, this message translates to:
  /// **'Thread failed'**
  String get threadFailedTitle;

  /// No description provided for @threadFailedBody.
  ///
  /// In en, this message translates to:
  /// **'{title} encountered an error.'**
  String threadFailedBody(String title);

  /// No description provided for @threadStoppedTitle.
  ///
  /// In en, this message translates to:
  /// **'Thread stopped'**
  String get threadStoppedTitle;

  /// No description provided for @threadStoppedBody.
  ///
  /// In en, this message translates to:
  /// **'{title} was stopped.'**
  String threadStoppedBody(String title);

  /// No description provided for @threadNeedsPermissionTitle.
  ///
  /// In en, this message translates to:
  /// **'Approval needed'**
  String get threadNeedsPermissionTitle;

  /// No description provided for @threadNeedsPermissionBody.
  ///
  /// In en, this message translates to:
  /// **'{title} is waiting for a permission decision.'**
  String threadNeedsPermissionBody(String title);

  /// No description provided for @threadAskTitle.
  ///
  /// In en, this message translates to:
  /// **'Question from agent'**
  String get threadAskTitle;

  /// No description provided for @threadAskBody.
  ///
  /// In en, this message translates to:
  /// **'{title} is waiting for answers.'**
  String threadAskBody(String title);

  /// No description provided for @copy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get copy;

  /// No description provided for @copied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get copied;

  /// No description provided for @copiedToClipboard.
  ///
  /// In en, this message translates to:
  /// **'Copied to clipboard'**
  String get copiedToClipboard;

  /// No description provided for @mergeRequest.
  ///
  /// In en, this message translates to:
  /// **'Merge request'**
  String get mergeRequest;

  /// No description provided for @linkMergeRequest.
  ///
  /// In en, this message translates to:
  /// **'Link merge request'**
  String get linkMergeRequest;

  /// No description provided for @unlinkMergeRequest.
  ///
  /// In en, this message translates to:
  /// **'Unlink merge request'**
  String get unlinkMergeRequest;

  /// No description provided for @share.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get share;

  /// No description provided for @copyShareLink.
  ///
  /// In en, this message translates to:
  /// **'Copy share link'**
  String get copyShareLink;

  /// No description provided for @stopSharing.
  ///
  /// In en, this message translates to:
  /// **'Stop sharing'**
  String get stopSharing;

  /// No description provided for @shareStopped.
  ///
  /// In en, this message translates to:
  /// **'Sharing stopped'**
  String get shareStopped;

  /// No description provided for @shareLinkCopied.
  ///
  /// In en, this message translates to:
  /// **'Share link copied to clipboard'**
  String get shareLinkCopied;

  /// No description provided for @mergeRequestUrlHint.
  ///
  /// In en, this message translates to:
  /// **'GitLab merge request or GitHub pull request URL'**
  String get mergeRequestUrlHint;

  /// No description provided for @invalidMergeRequestUrl.
  ///
  /// In en, this message translates to:
  /// **'Enter a valid GitLab or GitHub merge request URL'**
  String get invalidMergeRequestUrl;

  /// No description provided for @overview.
  ///
  /// In en, this message translates to:
  /// **'Overview'**
  String get overview;

  /// No description provided for @changes.
  ///
  /// In en, this message translates to:
  /// **'Changes'**
  String get changes;

  /// No description provided for @comments.
  ///
  /// In en, this message translates to:
  /// **'Comments'**
  String get comments;

  /// No description provided for @pipelines.
  ///
  /// In en, this message translates to:
  /// **'Pipelines'**
  String get pipelines;

  /// No description provided for @noDescription.
  ///
  /// In en, this message translates to:
  /// **'No description provided.'**
  String get noDescription;

  /// No description provided for @noChanges.
  ///
  /// In en, this message translates to:
  /// **'No changed files.'**
  String get noChanges;

  /// No description provided for @changesFileCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 file} other{{count} files}}'**
  String changesFileCount(int count);

  /// No description provided for @noComments.
  ///
  /// In en, this message translates to:
  /// **'No comments yet.'**
  String get noComments;

  /// No description provided for @noPipelines.
  ///
  /// In en, this message translates to:
  /// **'No pipelines yet.'**
  String get noPipelines;

  /// No description provided for @noJobs.
  ///
  /// In en, this message translates to:
  /// **'No jobs yet.'**
  String get noJobs;

  /// No description provided for @noJobLog.
  ///
  /// In en, this message translates to:
  /// **'No log output yet.'**
  String get noJobLog;

  /// No description provided for @jobLogLive.
  ///
  /// In en, this message translates to:
  /// **'LIVE'**
  String get jobLogLive;

  /// No description provided for @diffImageBefore.
  ///
  /// In en, this message translates to:
  /// **'Before'**
  String get diffImageBefore;

  /// No description provided for @diffImageAfter.
  ///
  /// In en, this message translates to:
  /// **'After'**
  String get diffImageAfter;

  /// No description provided for @diffImageUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Image could not be loaded.'**
  String get diffImageUnavailable;

  /// No description provided for @openInBrowser.
  ///
  /// In en, this message translates to:
  /// **'Open in browser'**
  String get openInBrowser;

  /// Tooltip for the button that opens the thread's folder in the preferred editor
  ///
  /// In en, this message translates to:
  /// **'Open in {editor}'**
  String openInEditor(String editor);

  /// Tooltip for the menu that lists detected editors
  ///
  /// In en, this message translates to:
  /// **'Open in…'**
  String get openInMenu;

  /// Error shown when launching an editor fails
  ///
  /// In en, this message translates to:
  /// **'Could not open in {editor}'**
  String openInFailed(String editor);

  /// No description provided for @openLink.
  ///
  /// In en, this message translates to:
  /// **'Open link'**
  String get openLink;

  /// No description provided for @copyLink.
  ///
  /// In en, this message translates to:
  /// **'Copy link'**
  String get copyLink;

  /// No description provided for @linkToThread.
  ///
  /// In en, this message translates to:
  /// **'Link to thread'**
  String get linkToThread;

  /// No description provided for @unlinkFromThread.
  ///
  /// In en, this message translates to:
  /// **'Unlink from thread'**
  String get unlinkFromThread;

  /// No description provided for @draft.
  ///
  /// In en, this message translates to:
  /// **'Draft'**
  String get draft;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @mergeMergeRequestConfirm.
  ///
  /// In en, this message translates to:
  /// **'Merge this merge request? This cannot be undone.'**
  String get mergeMergeRequestConfirm;

  /// No description provided for @closeMergeRequestConfirm.
  ///
  /// In en, this message translates to:
  /// **'Close this merge request without merging?'**
  String get closeMergeRequestConfirm;

  /// No description provided for @merge.
  ///
  /// In en, this message translates to:
  /// **'Merge'**
  String get merge;

  /// No description provided for @mergeWhenPipelineSucceeds.
  ///
  /// In en, this message translates to:
  /// **'Merge when pipeline succeeds'**
  String get mergeWhenPipelineSucceeds;

  /// No description provided for @cancelAutoMerge.
  ///
  /// In en, this message translates to:
  /// **'Cancel auto merge'**
  String get cancelAutoMerge;

  /// No description provided for @cancelPipeline.
  ///
  /// In en, this message translates to:
  /// **'Cancel pipeline'**
  String get cancelPipeline;

  /// No description provided for @closeMergeRequest.
  ///
  /// In en, this message translates to:
  /// **'Close merge request'**
  String get closeMergeRequest;

  /// No description provided for @reopenMergeRequest.
  ///
  /// In en, this message translates to:
  /// **'Reopen merge request'**
  String get reopenMergeRequest;

  /// No description provided for @mergeRequestDraftBlocked.
  ///
  /// In en, this message translates to:
  /// **'Mark the merge request ready before merging.'**
  String get mergeRequestDraftBlocked;

  /// No description provided for @mergeRequestConflictsBlocked.
  ///
  /// In en, this message translates to:
  /// **'Resolve the conflicts before merging.'**
  String get mergeRequestConflictsBlocked;

  /// No description provided for @mergeRequestAutoMergeSet.
  ///
  /// In en, this message translates to:
  /// **'This merge request will merge once the pipeline succeeds.'**
  String get mergeRequestAutoMergeSet;

  /// No description provided for @mergeRequestWorking.
  ///
  /// In en, this message translates to:
  /// **'Working...'**
  String get mergeRequestWorking;

  /// No description provided for @issue.
  ///
  /// In en, this message translates to:
  /// **'Issue'**
  String get issue;

  /// No description provided for @issueOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get issueOpen;

  /// No description provided for @issueClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get issueClosed;

  /// No description provided for @issueLabels.
  ///
  /// In en, this message translates to:
  /// **'Labels'**
  String get issueLabels;

  /// No description provided for @issueNoDescription.
  ///
  /// In en, this message translates to:
  /// **'No description provided.'**
  String get issueNoDescription;

  /// No description provided for @issueComments.
  ///
  /// In en, this message translates to:
  /// **'Comments'**
  String get issueComments;

  /// No description provided for @issueLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load issue'**
  String get issueLoadFailed;

  /// No description provided for @issueOpenInBrowser.
  ///
  /// In en, this message translates to:
  /// **'Open in browser'**
  String get issueOpenInBrowser;

  /// No description provided for @closeIssueConfirm.
  ///
  /// In en, this message translates to:
  /// **'Close this issue? You can reopen it later.'**
  String get closeIssueConfirm;

  /// No description provided for @closeIssue.
  ///
  /// In en, this message translates to:
  /// **'Close issue'**
  String get closeIssue;

  /// No description provided for @reopenIssue.
  ///
  /// In en, this message translates to:
  /// **'Reopen issue'**
  String get reopenIssue;

  /// No description provided for @working.
  ///
  /// In en, this message translates to:
  /// **'Working...'**
  String get working;

  /// No description provided for @cloneRoot.
  ///
  /// In en, this message translates to:
  /// **'Clone root'**
  String get cloneRoot;

  /// No description provided for @cloneRootDescription.
  ///
  /// In en, this message translates to:
  /// **'Directory where cloned repositories are placed.'**
  String get cloneRootDescription;

  /// No description provided for @cloneRootNotSet.
  ///
  /// In en, this message translates to:
  /// **'Not set yet'**
  String get cloneRootNotSet;

  /// No description provided for @cloneRootSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get cloneRootSave;

  /// No description provided for @cloneRootBrowse.
  ///
  /// In en, this message translates to:
  /// **'Browse...'**
  String get cloneRootBrowse;

  /// No description provided for @cloneRootOnlyOwner.
  ///
  /// In en, this message translates to:
  /// **'Only the owner can change the clone root.'**
  String get cloneRootOnlyOwner;

  /// No description provided for @worktreeRoot.
  ///
  /// In en, this message translates to:
  /// **'Worktree root'**
  String get worktreeRoot;

  /// No description provided for @worktreeRootDescription.
  ///
  /// In en, this message translates to:
  /// **'Parent directory where worktrees are created. Defaults to the home directory.'**
  String get worktreeRootDescription;

  /// No description provided for @worktreeRootNotSet.
  ///
  /// In en, this message translates to:
  /// **'Not set yet'**
  String get worktreeRootNotSet;

  /// No description provided for @worktreeRootSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get worktreeRootSave;

  /// No description provided for @worktreeRootBrowse.
  ///
  /// In en, this message translates to:
  /// **'Browse...'**
  String get worktreeRootBrowse;

  /// No description provided for @worktreeRootOnlyOwner.
  ///
  /// In en, this message translates to:
  /// **'Only the owner can change the worktree root.'**
  String get worktreeRootOnlyOwner;

  /// No description provided for @projectRoot.
  ///
  /// In en, this message translates to:
  /// **'Project root'**
  String get projectRoot;

  /// No description provided for @projectRootDescription.
  ///
  /// In en, this message translates to:
  /// **'Parent directory where new project folders are created. Defaults to the home directory.'**
  String get projectRootDescription;

  /// No description provided for @projectRootNotSet.
  ///
  /// In en, this message translates to:
  /// **'Not set yet'**
  String get projectRootNotSet;

  /// No description provided for @projectRootSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get projectRootSave;

  /// No description provided for @projectRootBrowse.
  ///
  /// In en, this message translates to:
  /// **'Browse...'**
  String get projectRootBrowse;

  /// No description provided for @projectRootOnlyOwner.
  ///
  /// In en, this message translates to:
  /// **'Only the owner can change the project root.'**
  String get projectRootOnlyOwner;

  /// No description provided for @directories.
  ///
  /// In en, this message translates to:
  /// **'Directories'**
  String get directories;

  /// No description provided for @workspace.
  ///
  /// In en, this message translates to:
  /// **'Workspace'**
  String get workspace;

  /// No description provided for @workspaceDescription.
  ///
  /// In en, this message translates to:
  /// **'Directories, Git connections, and people for this server.'**
  String get workspaceDescription;

  /// No description provided for @extensions.
  ///
  /// In en, this message translates to:
  /// **'Extensions'**
  String get extensions;

  /// No description provided for @extensionsDescription.
  ///
  /// In en, this message translates to:
  /// **'MCP servers, plugins, and voice input.'**
  String get extensionsDescription;

  /// No description provided for @appearance.
  ///
  /// In en, this message translates to:
  /// **'Appearance'**
  String get appearance;

  /// No description provided for @settingsDefaults.
  ///
  /// In en, this message translates to:
  /// **'Defaults'**
  String get settingsDefaults;

  /// No description provided for @settingsYou.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get settingsYou;

  /// No description provided for @settingsWork.
  ///
  /// In en, this message translates to:
  /// **'Work'**
  String get settingsWork;

  /// No description provided for @settingsSystem.
  ///
  /// In en, this message translates to:
  /// **'System'**
  String get settingsSystem;

  /// No description provided for @search.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get search;

  /// No description provided for @searchHint.
  ///
  /// In en, this message translates to:
  /// **'Search threads...'**
  String get searchHint;

  /// No description provided for @searchKeyboardShortcut.
  ///
  /// In en, this message translates to:
  /// **'⌘K'**
  String get searchKeyboardShortcut;

  /// No description provided for @searchKeyboardShortcutNonMac.
  ///
  /// In en, this message translates to:
  /// **'Ctrl+H'**
  String get searchKeyboardShortcutNonMac;

  /// No description provided for @noSearchResults.
  ///
  /// In en, this message translates to:
  /// **'No threads found.'**
  String get noSearchResults;

  /// Default sidebar status filter showing every thread
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get statusFilterAll;

  /// No description provided for @threadStatusWorking.
  ///
  /// In en, this message translates to:
  /// **'Working'**
  String get threadStatusWorking;

  /// No description provided for @threadStatusDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get threadStatusDone;

  /// No description provided for @threadStatusFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get threadStatusFailed;

  /// No description provided for @threadStatusApproval.
  ///
  /// In en, this message translates to:
  /// **'Approval'**
  String get threadStatusApproval;

  /// No description provided for @threadStatusInput.
  ///
  /// In en, this message translates to:
  /// **'Awaiting Input'**
  String get threadStatusInput;

  /// No description provided for @threadSectionNeedsReview.
  ///
  /// In en, this message translates to:
  /// **'Needs review'**
  String get threadSectionNeedsReview;

  /// No description provided for @threadSectionRecent.
  ///
  /// In en, this message translates to:
  /// **'Recent'**
  String get threadSectionRecent;

  /// No description provided for @threadBranchUnassigned.
  ///
  /// In en, this message translates to:
  /// **'Unassigned'**
  String get threadBranchUnassigned;

  /// No description provided for @showMoreThreads.
  ///
  /// In en, this message translates to:
  /// **'Show {count} more'**
  String showMoreThreads(int count);

  /// No description provided for @loadMore.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get loadMore;

  /// Servers section title in settings and the sidebar switcher
  ///
  /// In en, this message translates to:
  /// **'Servers'**
  String get servers;

  /// Menu item to open the server settings
  ///
  /// In en, this message translates to:
  /// **'Manage servers'**
  String get manageServers;

  /// Tooltip for the quick server switcher
  ///
  /// In en, this message translates to:
  /// **'Switch server'**
  String get switchServer;

  /// Empty state shown when no servers are saved
  ///
  /// In en, this message translates to:
  /// **'No servers configured.'**
  String get noServersConfigured;

  /// Message shown in settings when running as a web app
  ///
  /// In en, this message translates to:
  /// **'Server switching is not available in the web build.'**
  String get serverSwitchNotAvailableWeb;

  /// Label for the bundled local server profile
  ///
  /// In en, this message translates to:
  /// **'This device'**
  String get thisDevice;

  /// Subtitle for the bundled local server entry in the server list
  ///
  /// In en, this message translates to:
  /// **'Bundled server'**
  String get bundledServer;

  /// Fallback label for the implicit web server profile
  ///
  /// In en, this message translates to:
  /// **'web'**
  String get web;

  /// Button and dialog title for adding a new server
  ///
  /// In en, this message translates to:
  /// **'Add server'**
  String get addServer;

  /// Empty state in the thread page when no server is connected
  ///
  /// In en, this message translates to:
  /// **'No server configured.\nAdd a server in Settings to get started.'**
  String get addServerFromSettingsPrompt;

  /// Empty state title when the configured server is unreachable
  ///
  /// In en, this message translates to:
  /// **'Can\'t reach the server'**
  String get serverUnreachableTitle;

  /// Empty state body naming the unreachable server
  ///
  /// In en, this message translates to:
  /// **'Could not reach {server}. Check that the server is running and the network is up. It keeps retrying in the background.'**
  String serverUnreachableDetail(String server);

  /// Button text to activate a different server profile
  ///
  /// In en, this message translates to:
  /// **'Switch'**
  String get switchServerLabel;

  /// Confirmation before removing a saved server profile
  ///
  /// In en, this message translates to:
  /// **'Remove \"{name}\" from Devinorium? This will delete the saved connection.'**
  String deleteServerConfirm(String name);

  /// Federation satellites section title in settings
  ///
  /// In en, this message translates to:
  /// **'Machines'**
  String get federationNodes;

  /// Hint text under the nodes section title
  ///
  /// In en, this message translates to:
  /// **'Machines paired with this server. Projects created on a machine use it for agents, files, Git, and terminals.'**
  String get federationNodesHint;

  /// No machines paired yet.
  ///
  /// In en, this message translates to:
  /// **'No machines paired yet.'**
  String get noNodesRegistered;

  /// Badge for a federation node that heartbeats normally
  ///
  /// In en, this message translates to:
  /// **'online'**
  String get nodeOnline;

  /// Badge for a federation node whose heartbeat has lapsed
  ///
  /// In en, this message translates to:
  /// **'offline'**
  String get nodeOffline;

  /// Actionable hint shown for an offline paired machine
  ///
  /// In en, this message translates to:
  /// **'Check that the machine is awake and Devinorium is running.'**
  String get nodeOfflineHint;

  /// Actionable hint shown when a paired machine has an incompatible version
  ///
  /// In en, this message translates to:
  /// **'Update recommended: this machine runs a different version.'**
  String get nodeUpdateRecommended;

  /// Button to update Devinorium on a paired machine
  ///
  /// In en, this message translates to:
  /// **'Update machine'**
  String get updateNode;

  /// Confirmation before updating a paired machine
  ///
  /// In en, this message translates to:
  /// **'Update \"{name}\" and restart Devinorium on it? Agents running there will stop.'**
  String updateNodeConfirm(String name);

  /// Shown after a paired machine accepts an update
  ///
  /// In en, this message translates to:
  /// **'{name} is restarting into version {version}'**
  String nodeUpdateRestarting(String name, String version);

  /// Button to deregister a federation satellite
  ///
  /// In en, this message translates to:
  /// **'Remove machine'**
  String get removeNode;

  /// Confirmation before deregistering a federation satellite
  ///
  /// In en, this message translates to:
  /// **'Remove \"{name}\"? Projects on this machine will stop working until it is paired again.'**
  String removeNodeConfirm(String name);

  /// Button and dialog title for renaming a paired machine
  ///
  /// In en, this message translates to:
  /// **'Rename machine'**
  String get renameNode;

  /// Help text in the rename machine dialog
  ///
  /// In en, this message translates to:
  /// **'Shown in the machine list so you can tell computers apart.'**
  String get renameNodeHint;

  /// Help text in the Tailscale settings card
  ///
  /// In en, this message translates to:
  /// **'Access this server from other devices on your Tailnet.'**
  String get tailscaleDescription;

  /// Explanation shown when the active server is the bundled desktop server
  ///
  /// In en, this message translates to:
  /// **'Tailscale is not available on the bundled server. Run a standalone server to share it over your Tailnet.'**
  String get tailscaleBundledHint;

  /// Shown when the server has no tailscale binary
  ///
  /// In en, this message translates to:
  /// **'The tailscale CLI is not installed on this server.'**
  String get tailscaleNotInstalled;

  /// Shown when tailscale reports no tailnet identity
  ///
  /// In en, this message translates to:
  /// **'Tailscale is installed but not connected. Run \"tailscale up\" on the server.'**
  String get tailscaleNotConnected;

  /// Label for the tailscale serve toggle
  ///
  /// In en, this message translates to:
  /// **'Tailscale HTTPS'**
  String get tailscaleHttps;

  /// Description under the tailscale serve toggle
  ///
  /// In en, this message translates to:
  /// **'Serve this server as a HTTPS endpoint on your Tailnet. The choice is remembered and re-applied when the server restarts.'**
  String get tailscaleHttpsHint;

  /// Label for the tailscale serve port field
  ///
  /// In en, this message translates to:
  /// **'Tailnet HTTPS port'**
  String get tailscaleServePort;

  /// Error shown when the serve port field is not a valid port
  ///
  /// In en, this message translates to:
  /// **'Enter a port between 1 and 65535.'**
  String get tailscaleInvalidPort;

  /// Hint shown to non-owner users
  ///
  /// In en, this message translates to:
  /// **'Only the owner can change Tailscale settings.'**
  String get tailscaleOnlyOwner;

  /// Badge shown next to an endpoint that did not answer
  ///
  /// In en, this message translates to:
  /// **'unreachable'**
  String get tailscaleUnreachable;

  /// Machines section title under server settings
  ///
  /// In en, this message translates to:
  /// **'Controlled machines'**
  String get machines;

  /// Description under the Machines settings title
  ///
  /// In en, this message translates to:
  /// **'Machines this server can hand to an agent: VNC for screen control, SSH for a remote shell. Type @ in the composer to reference one.'**
  String get machinesHint;

  /// Shown when the server has no machines
  ///
  /// In en, this message translates to:
  /// **'No machines configured.'**
  String get machinesEmpty;

  /// Button and dialog title for adding a machine
  ///
  /// In en, this message translates to:
  /// **'Add machine'**
  String get machineAdd;

  /// Dialog title for editing a machine
  ///
  /// In en, this message translates to:
  /// **'Edit machine'**
  String get machineEdit;

  /// Label for the machine name field
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get machineName;

  /// Label for the machine host field
  ///
  /// In en, this message translates to:
  /// **'Host'**
  String get machineHost;

  /// Placeholder for the machine host field
  ///
  /// In en, this message translates to:
  /// **'192.168.1.10 or vnc://host'**
  String get machineHostHint;

  /// Label for the machine port field
  ///
  /// In en, this message translates to:
  /// **'Port'**
  String get machinePort;

  /// Label for the machine password field
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get machinePassword;

  /// Helper under the password field when editing a machine
  ///
  /// In en, this message translates to:
  /// **'Leave blank to keep the stored password.'**
  String get machinePasswordKeep;

  /// Checkbox that removes the stored VNC password
  ///
  /// In en, this message translates to:
  /// **'Clear stored password'**
  String get machinePasswordClear;

  /// Badge shown on a machine that has a stored password
  ///
  /// In en, this message translates to:
  /// **'Password saved'**
  String get machineHasPassword;

  /// Button that probes a machine's endpoint
  ///
  /// In en, this message translates to:
  /// **'Test connection'**
  String get machineTest;

  /// Result of a successful machine connection probe
  ///
  /// In en, this message translates to:
  /// **'Connected to {name} ({width}x{height})'**
  String machineTestOk(String name, int width, int height);

  /// Result of a failed machine connection probe
  ///
  /// In en, this message translates to:
  /// **'Connection failed: {error}'**
  String machineTestFailed(String error);

  /// Confirmation before deleting a machine
  ///
  /// In en, this message translates to:
  /// **'Delete \"{name}\"? Threads can no longer remote-control it.'**
  String machineDeleteConfirm(String name);

  /// Label for the machine scope (VNC or SSH) selector
  ///
  /// In en, this message translates to:
  /// **'Scope'**
  String get machineKind;

  /// Label for the SSH username field
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get machineUser;

  /// Placeholder for the machine host field on ssh machines
  ///
  /// In en, this message translates to:
  /// **'192.168.1.10 or ssh://user@host'**
  String get machineHostSshHint;

  /// Label for the SSH private key field
  ///
  /// In en, this message translates to:
  /// **'Private key (optional)'**
  String get machineSshKey;

  /// Helper under the key field when editing a machine
  ///
  /// In en, this message translates to:
  /// **'Leave blank to keep the stored key.'**
  String get machineSshKeyKeep;

  /// Checkbox that removes the stored SSH private key
  ///
  /// In en, this message translates to:
  /// **'Clear stored key'**
  String get machineSshKeyClear;

  /// Badge shown on a machine that has a stored SSH key
  ///
  /// In en, this message translates to:
  /// **'Private key saved'**
  String get machineHasSshKey;

  /// Fingerprint of the pinned SSH host key
  ///
  /// In en, this message translates to:
  /// **'Pinned host key {fp}'**
  String machinePinnedKey(String fp);

  /// Checkbox that clears the pinned SSH host key so the next connection re-learns it
  ///
  /// In en, this message translates to:
  /// **'Reset pinned host key'**
  String get machineResetFingerprint;

  /// Result of a successful ssh machine connection probe
  ///
  /// In en, this message translates to:
  /// **'Connected to {name}'**
  String machineTestOkSsh(String name);

  /// Header of the @ machine picker in the composer
  ///
  /// In en, this message translates to:
  /// **'Select a machine'**
  String get machinePickerHint;

  /// Shown in the @ picker when nothing matches the query
  ///
  /// In en, this message translates to:
  /// **'No matching machines.'**
  String get machinePickerEmpty;

  /// Hint for the add-server URL field, which requires a scheme
  ///
  /// In en, this message translates to:
  /// **'http://localhost:7878'**
  String get serverUrlWithSchemeHint;

  /// Validation error when the add-server URL is missing a scheme
  ///
  /// In en, this message translates to:
  /// **'URL must start with http:// or https://'**
  String get serverUrlMustIncludeScheme;

  /// OLED built-in theme option
  ///
  /// In en, this message translates to:
  /// **'OLED'**
  String get oledTheme;

  /// Label for the content tab in the file viewer
  ///
  /// In en, this message translates to:
  /// **'Content'**
  String get fileViewerContent;

  /// Label for the diff tab in the file viewer
  ///
  /// In en, this message translates to:
  /// **'Diff'**
  String get fileViewerDiff;

  /// Label shown when a file cannot be previewed as text
  ///
  /// In en, this message translates to:
  /// **'Binary file'**
  String get fileViewerBinaryFile;

  /// Error shown when the file viewer fails to load a file
  ///
  /// In en, this message translates to:
  /// **'Failed to load file'**
  String get fileViewerLoadError;

  /// No description provided for @agentsMode.
  ///
  /// In en, this message translates to:
  /// **'Agents'**
  String get agentsMode;

  /// No description provided for @editorMode.
  ///
  /// In en, this message translates to:
  /// **'Editor'**
  String get editorMode;

  /// No description provided for @chat.
  ///
  /// In en, this message translates to:
  /// **'Chat'**
  String get chat;

  /// No description provided for @editorSelectFile.
  ///
  /// In en, this message translates to:
  /// **'Select a file from the tree to edit'**
  String get editorSelectFile;

  /// No description provided for @editorUnsavedChanges.
  ///
  /// In en, this message translates to:
  /// **'Unsaved changes'**
  String get editorUnsavedChanges;

  /// No description provided for @editorSaveBeforeClose.
  ///
  /// In en, this message translates to:
  /// **'Save changes to {name}?'**
  String editorSaveBeforeClose(String name);

  /// No description provided for @editorReload.
  ///
  /// In en, this message translates to:
  /// **'Reload'**
  String get editorReload;

  /// No description provided for @binaryFileNotEditable.
  ///
  /// In en, this message translates to:
  /// **'{name} is a binary file and cannot be edited'**
  String binaryFileNotEditable(String name);

  /// No description provided for @editorDiscard.
  ///
  /// In en, this message translates to:
  /// **'Discard'**
  String get editorDiscard;

  /// Note shown when a diff is truncated
  ///
  /// In en, this message translates to:
  /// **'… {count} more lines not shown'**
  String diffViewMoreLines(int count);

  /// Note shown when a file's content is truncated
  ///
  /// In en, this message translates to:
  /// **'… {count} more lines not shown'**
  String contentViewMoreLines(int count);

  /// Button label to show the rest of a truncated file
  ///
  /// In en, this message translates to:
  /// **'Show all'**
  String get contentViewShowAll;

  /// Button that expands a truncated message
  ///
  /// In en, this message translates to:
  /// **'Show more'**
  String get showMore;

  /// Label shown while additional message content is loading
  ///
  /// In en, this message translates to:
  /// **'Loading more…'**
  String get loadingMore;

  /// Empty state shown when no terminal sessions exist
  ///
  /// In en, this message translates to:
  /// **'No terminal sessions'**
  String get terminalNoSessions;

  /// Label for a terminal tab
  ///
  /// In en, this message translates to:
  /// **'Tab {index}'**
  String terminalTab(int index);

  /// Tooltip for the button that opens a new terminal tab
  ///
  /// In en, this message translates to:
  /// **'New tab'**
  String get terminalNewTab;

  /// Tooltip for closing a terminal tab
  ///
  /// In en, this message translates to:
  /// **'Close tab'**
  String get terminalCloseTab;

  /// Title of the dialog for renaming a terminal tab
  ///
  /// In en, this message translates to:
  /// **'Rename tab'**
  String get terminalRenameTab;

  /// Tooltip for closing a terminal session
  ///
  /// In en, this message translates to:
  /// **'Close terminal'**
  String get terminalClose;

  /// Tooltip for adding a local terminal
  ///
  /// In en, this message translates to:
  /// **'Local terminal (Shift+click opens a new tab)'**
  String get terminalLocal;

  /// Tooltip for adding a remote terminal
  ///
  /// In en, this message translates to:
  /// **'Remote terminal (Shift+click opens a new tab)'**
  String get terminalRemote;

  /// Tooltip for hiding the terminal panel
  ///
  /// In en, this message translates to:
  /// **'Hide terminal'**
  String get terminalHide;

  /// Error shown when a terminal session cannot be started
  ///
  /// In en, this message translates to:
  /// **'Failed to start terminal: {error}'**
  String terminalStartFailed(String error);

  /// Title of the confirmation dialog before closing a terminal
  ///
  /// In en, this message translates to:
  /// **'Close terminal?'**
  String get terminalCloseTitle;

  /// Body of the confirmation dialog before closing a terminal
  ///
  /// In en, this message translates to:
  /// **'This terminal has running processes or output. Close it anyway?'**
  String get terminalCloseBody;

  /// Title of the confirmation dialog before closing a terminal tab
  ///
  /// In en, this message translates to:
  /// **'Close tab?'**
  String get terminalTabCloseTitle;

  /// Body of the confirmation dialog before closing a terminal tab
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{This tab contains 1 active terminal. Close it anyway?} other{This tab contains {count} active terminals. Close it anyway?}}'**
  String terminalTabCloseBody(int count);

  /// Tooltip for hiding the plan overlay
  ///
  /// In en, this message translates to:
  /// **'Hide plan'**
  String get planHide;

  /// Tooltip for showing the plan overlay
  ///
  /// In en, this message translates to:
  /// **'Show plan'**
  String get planShow;

  /// Tooltip for collapsing the plan overlay
  ///
  /// In en, this message translates to:
  /// **'Collapse plan'**
  String get planCollapse;

  /// Tooltip for expanding the plan overlay
  ///
  /// In en, this message translates to:
  /// **'Expand plan'**
  String get planExpand;

  /// Fallback title for the plan overlay
  ///
  /// In en, this message translates to:
  /// **'Plan'**
  String get planTitle;

  /// Progress line in the plan overlay
  ///
  /// In en, this message translates to:
  /// **'{completed} / {total} {total, plural, =1{step} other{steps}} · {percent}%'**
  String planProgress(int completed, int total, int percent);

  /// Label for the code composer mode
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get composerModeCode;

  /// Label for the plan composer mode
  ///
  /// In en, this message translates to:
  /// **'Plan'**
  String get composerModePlan;

  /// Label for the ask composer mode
  ///
  /// In en, this message translates to:
  /// **'Ask'**
  String get composerModeAsk;

  /// Message written to a terminal when the local backend is unavailable
  ///
  /// In en, this message translates to:
  /// **'Local terminal is only available on desktop.'**
  String get terminalLocalOnlyDesktop;

  /// Message written to a terminal when the connection fails
  ///
  /// In en, this message translates to:
  /// **'[connection error: {error}]'**
  String terminalConnectionError(String error);

  /// Message written to a terminal when the remote session exits
  ///
  /// In en, this message translates to:
  /// **'[session exited with code {code}]'**
  String terminalSessionExited(String code);

  /// Message written to a terminal when the local PTY errors
  ///
  /// In en, this message translates to:
  /// **'[pty error: {error}]'**
  String terminalPtyError(String error);

  /// Message written to a terminal when the local PTY closes
  ///
  /// In en, this message translates to:
  /// **'[pty closed]'**
  String get terminalPtyClosed;

  /// Message written to a terminal when the local process exits
  ///
  /// In en, this message translates to:
  /// **'[process exited with code {code}]'**
  String terminalProcessExited(String code);

  /// Message written to a terminal when the local shell cannot start
  ///
  /// In en, this message translates to:
  /// **'[failed to start {shell}: {error}]'**
  String terminalShellStartFailed(String shell, String error);

  /// Usage section title in settings
  ///
  /// In en, this message translates to:
  /// **'Usage'**
  String get usage;

  /// Short description shown under the Usage section title
  ///
  /// In en, this message translates to:
  /// **'Token usage reported by providers, tracked on this server.'**
  String get usageDescription;

  /// Usage window selector label
  ///
  /// In en, this message translates to:
  /// **'Last {count} days'**
  String usageLastDays(int count);

  /// No description provided for @usageTotalTokens.
  ///
  /// In en, this message translates to:
  /// **'Total tokens'**
  String get usageTotalTokens;

  /// No description provided for @usageInput.
  ///
  /// In en, this message translates to:
  /// **'Input'**
  String get usageInput;

  /// No description provided for @usageOutput.
  ///
  /// In en, this message translates to:
  /// **'Output'**
  String get usageOutput;

  /// No description provided for @usageCached.
  ///
  /// In en, this message translates to:
  /// **'Cached'**
  String get usageCached;

  /// No description provided for @usageReasoning.
  ///
  /// In en, this message translates to:
  /// **'Reasoning'**
  String get usageReasoning;

  /// No description provided for @usageTurns.
  ///
  /// In en, this message translates to:
  /// **'Turns'**
  String get usageTurns;

  /// No description provided for @usageCost.
  ///
  /// In en, this message translates to:
  /// **'Cost'**
  String get usageCost;

  /// No description provided for @usageByDay.
  ///
  /// In en, this message translates to:
  /// **'Usage by day'**
  String get usageByDay;

  /// No description provided for @usageByProvider.
  ///
  /// In en, this message translates to:
  /// **'By provider'**
  String get usageByProvider;

  /// No description provided for @usageByModel.
  ///
  /// In en, this message translates to:
  /// **'By model'**
  String get usageByModel;

  /// No description provided for @usageEmpty.
  ///
  /// In en, this message translates to:
  /// **'No usage recorded yet.'**
  String get usageEmpty;

  /// No description provided for @usageLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load usage'**
  String get usageLoadFailed;

  /// Audit log section title in settings
  ///
  /// In en, this message translates to:
  /// **'Audit log'**
  String get auditLog;

  /// Short description shown under the Audit log section title
  ///
  /// In en, this message translates to:
  /// **'Security-relevant actions recorded by this server, newest first.'**
  String get auditLogDescription;

  /// No description provided for @auditLogEmpty.
  ///
  /// In en, this message translates to:
  /// **'No audit entries yet.'**
  String get auditLogEmpty;

  /// No description provided for @auditLogLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed to load the audit log'**
  String get auditLogLoadFailed;

  /// No description provided for @auditLogLoadMore.
  ///
  /// In en, this message translates to:
  /// **'Load more'**
  String get auditLogLoadMore;

  /// Shown as the actor for audit entries that have no user
  ///
  /// In en, this message translates to:
  /// **'system'**
  String get auditLogSystem;

  /// Title of the dialog shown on builds from a merge request
  ///
  /// In en, this message translates to:
  /// **'Development merge request'**
  String get devMergeRequestTitle;

  /// Body of the dialog shown on builds from a merge request
  ///
  /// In en, this message translates to:
  /// **'You are on a development merge request (#{id}). Report issues here:\n\n{url}'**
  String devMergeRequestBody(String id, String url);

  /// Body shown when a merge request ID is known but the URL is missing or invalid
  ///
  /// In en, this message translates to:
  /// **'You are on a development merge request (#{id}). The merge request URL is not available in this build.'**
  String devMergeRequestBodyNoUrl(String id);

  /// Button to open the merge request URL
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get devMergeRequestOpen;

  /// Button to copy the merge request URL
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get devMergeRequestCopy;

  /// Button to dismiss the merge request dialog
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get devMergeRequestClose;

  /// Recorded token usage for the active thread shown under the composer
  ///
  /// In en, this message translates to:
  /// **'{input} in · {output} out'**
  String threadUsage(String input, String output);

  /// Button that drops the provider session so the next message starts fresh
  ///
  /// In en, this message translates to:
  /// **'Reset context'**
  String get resetContext;

  /// Tooltip on the context reset button
  ///
  /// In en, this message translates to:
  /// **'Drop the provider session and start fresh. History stays visible but is no longer sent to the model.'**
  String get resetContextTooltip;

  /// Error shown when switching projects while the editor has unsaved changes
  ///
  /// In en, this message translates to:
  /// **'Editor has unsaved changes. Save or discard them before switching projects.'**
  String get editorUnsavedSwitchProjects;

  /// Error shown when creating a project while the editor has unsaved changes
  ///
  /// In en, this message translates to:
  /// **'Editor has unsaved changes. Save or discard them before creating a new project.'**
  String get editorUnsavedNewProject;

  /// Error shown when deleting a project while the editor has unsaved changes
  ///
  /// In en, this message translates to:
  /// **'Editor has unsaved changes. Save or discard them before deleting this project.'**
  String get editorUnsavedDeleteProject;

  /// Error shown when signing out while the editor has unsaved changes
  ///
  /// In en, this message translates to:
  /// **'Editor has unsaved changes. Save or discard them before signing out.'**
  String get editorUnsavedSignOut;

  /// Error shown when removing the active server while the editor has unsaved changes
  ///
  /// In en, this message translates to:
  /// **'Editor has unsaved changes. Save or discard them before removing this server.'**
  String get editorUnsavedRemoveServer;

  /// Error shown when switching servers or nodes while the editor has unsaved changes
  ///
  /// In en, this message translates to:
  /// **'Editor has unsaved changes. Save or discard them before switching.'**
  String get editorUnsavedSwitch;

  /// Error shown when a cloned project cannot be loaded
  ///
  /// In en, this message translates to:
  /// **'Project not found after clone.'**
  String get projectNotFoundAfterClone;

  /// Notification title used when a thread has no title
  ///
  /// In en, this message translates to:
  /// **'Thread'**
  String get threadTitleFallback;

  /// Terminal error recorded when the socket closes unexpectedly
  ///
  /// In en, this message translates to:
  /// **'WebSocket closed'**
  String get webSocketClosed;

  /// Settings topic and section title for MCP servers
  ///
  /// In en, this message translates to:
  /// **'MCP servers'**
  String get mcpServers;

  /// Settings topic and section title for plugins
  ///
  /// In en, this message translates to:
  /// **'Plugins'**
  String get plugins;

  /// Explanation shown above the plugin list
  ///
  /// In en, this message translates to:
  /// **'Plugins bundle skills, slash commands, MCP servers, and shell hooks. Install from a git URL or a local directory. Plugins run shell commands on this server, so only install sources you trust.'**
  String get pluginsHint;

  /// Shown when no plugins exist
  ///
  /// In en, this message translates to:
  /// **'No plugins installed.'**
  String get pluginsEmpty;

  /// Hint in the plugin install source field
  ///
  /// In en, this message translates to:
  /// **'Git URL or local directory'**
  String get pluginInstallField;

  /// Button label for installing a plugin
  ///
  /// In en, this message translates to:
  /// **'Install'**
  String get install;

  /// Button label for uninstalling a plugin
  ///
  /// In en, this message translates to:
  /// **'Uninstall'**
  String get uninstall;

  /// Tooltip for the plugin update button
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get pluginUpdate;

  /// Confirmation before uninstalling a plugin
  ///
  /// In en, this message translates to:
  /// **'Uninstall \"{name}\"? Its skills, commands, MCP servers, and hooks will stop working.'**
  String pluginUninstallConfirm(String name);

  /// Skill count in a plugin summary line
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 skill} other{{count} skills}}'**
  String pluginSkills(int count);

  /// Command count in a plugin summary line
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 command} other{{count} commands}}'**
  String pluginCommands(int count);

  /// MCP server count in a plugin summary line
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 MCP server} other{{count} MCP servers}}'**
  String pluginMcpServers(int count);

  /// Hook count in a plugin summary line
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 hook} other{{count} hooks}}'**
  String pluginHooks(int count);

  /// Explanation shown above the MCP server list
  ///
  /// In en, this message translates to:
  /// **'Tool servers agents connect to when a run starts. stdio runs a command; HTTP and SSE connect to a URL. Enabled servers apply to every provider.'**
  String get mcpServersHint;

  /// Shown when no MCP servers exist
  ///
  /// In en, this message translates to:
  /// **'No MCP servers configured.'**
  String get mcpServersEmpty;

  /// Button and dialog title for adding an MCP server
  ///
  /// In en, this message translates to:
  /// **'Add server'**
  String get mcpServerAdd;

  /// Dialog title for editing an MCP server
  ///
  /// In en, this message translates to:
  /// **'Edit server'**
  String get mcpServerEdit;

  /// Confirmation before deleting an MCP server
  ///
  /// In en, this message translates to:
  /// **'Delete \"{name}\"? Agents will no longer connect to it.'**
  String mcpServerDeleteConfirm(String name);

  /// MCP server name field
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get mcpServerName;

  /// Error for an invalid MCP server name
  ///
  /// In en, this message translates to:
  /// **'Use 1-64 letters, digits, -, _ or ., starting with a letter or digit'**
  String get mcpServerNameInvalid;

  /// Error when the server name is already in use
  ///
  /// In en, this message translates to:
  /// **'A server with this name already exists'**
  String get mcpServerNameTaken;

  /// MCP stdio command field
  ///
  /// In en, this message translates to:
  /// **'Command'**
  String get mcpServerCommand;

  /// MCP stdio arguments field
  ///
  /// In en, this message translates to:
  /// **'Arguments'**
  String get mcpServerArgs;

  /// Helper under the args field
  ///
  /// In en, this message translates to:
  /// **'One argument per line'**
  String get mcpServerArgsHint;

  /// MCP env vars field
  ///
  /// In en, this message translates to:
  /// **'Environment'**
  String get mcpServerEnv;

  /// MCP remote endpoint field
  ///
  /// In en, this message translates to:
  /// **'URL'**
  String get mcpServerUrl;

  /// Error for an invalid MCP server URL
  ///
  /// In en, this message translates to:
  /// **'URL must start with http:// or https://'**
  String get mcpServerUrlInvalid;

  /// MCP request headers field
  ///
  /// In en, this message translates to:
  /// **'Headers'**
  String get mcpServerHeaders;

  /// Helper under env/headers fields
  ///
  /// In en, this message translates to:
  /// **'One KEY=VALUE pair per line'**
  String get mcpServerPairsHint;

  /// Switch label for an MCP server
  ///
  /// In en, this message translates to:
  /// **'Enabled'**
  String get mcpServerEnabled;

  /// Badge on a disabled MCP server
  ///
  /// In en, this message translates to:
  /// **'Disabled'**
  String get mcpServerDisabled;

  /// Button that installs an MCP server from an .mcpb bundle file
  ///
  /// In en, this message translates to:
  /// **'Install .mcpb'**
  String get mcpBundleInstall;

  /// Error when picking or inspecting an .mcpb bundle fails
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t read the bundle: {error}'**
  String mcpBundlePickFailed(String error);

  /// Header above bundle warnings in the install dialog
  ///
  /// In en, this message translates to:
  /// **'Warnings'**
  String get mcpBundleWarnings;

  /// Header above the bundle's user_config fields
  ///
  /// In en, this message translates to:
  /// **'Configuration'**
  String get mcpBundleConfig;

  /// Helper under bundle config fields that take a list
  ///
  /// In en, this message translates to:
  /// **'One value per line'**
  String get mcpBundleMultipleHint;

  /// Error for a bundle config field that needs a number
  ///
  /// In en, this message translates to:
  /// **'Enter a number'**
  String get mcpBundleNumberInvalid;

  /// Button that confirms the .mcpb bundle install
  ///
  /// In en, this message translates to:
  /// **'Install'**
  String get mcpBundleInstallAction;

  /// Header of the / skill picker in the composer
  ///
  /// In en, this message translates to:
  /// **'Select a skill'**
  String get skillPickerHint;

  /// Shown in the / picker when the thread has no skills
  ///
  /// In en, this message translates to:
  /// **'No skills found for this thread.'**
  String get skillsEmpty;

  /// Shown in the / picker when nothing matches the query
  ///
  /// In en, this message translates to:
  /// **'No matching skills.'**
  String get skillPickerEmpty;

  /// Pair a machine
  ///
  /// In en, this message translates to:
  /// **'Pair machine'**
  String get pairNode;

  /// Pair a machine
  ///
  /// In en, this message translates to:
  /// **'Pair machine'**
  String get pairNodeTitle;

  /// Explains where the pairing code comes from
  ///
  /// In en, this message translates to:
  /// **'Select a nearby machine and enter the pairing code shown on it.'**
  String get pairNodeHint;

  /// Server URL
  ///
  /// In en, this message translates to:
  /// **'Machine URL'**
  String get nodeUrl;

  /// Pairing code
  ///
  /// In en, this message translates to:
  /// **'Pairing code'**
  String get pairingCode;

  /// Name (optional)
  ///
  /// In en, this message translates to:
  /// **'Name (optional)'**
  String get nodeNameOptional;

  /// Pair
  ///
  /// In en, this message translates to:
  /// **'Pair'**
  String get pair;

  /// URL and pairing code are required.
  ///
  /// In en, this message translates to:
  /// **'Choose a machine and enter its pairing code.'**
  String get nodePairFieldsRequired;

  /// Label for machines found by local network discovery
  ///
  /// In en, this message translates to:
  /// **'Machines nearby'**
  String get machinesNearby;

  /// No description provided for @scanPairingQrCode.
  ///
  /// In en, this message translates to:
  /// **'Scan pairing QR code'**
  String get scanPairingQrCode;

  /// No description provided for @invalidPairingQrCode.
  ///
  /// In en, this message translates to:
  /// **'This QR code is not a Devinorium pairing code'**
  String get invalidPairingQrCode;

  /// No description provided for @pairingCameraUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The camera is unavailable. Check camera permission, then try again.'**
  String get pairingCameraUnavailable;

  /// Shown while scanning the local network for machines
  ///
  /// In en, this message translates to:
  /// **'Looking for machines...'**
  String get scanningMachines;

  /// Shown when local machine discovery finds nothing new
  ///
  /// In en, this message translates to:
  /// **'No unpaired machines found nearby.'**
  String get noMachinesFound;

  /// Label for a discovered machine that is already paired
  ///
  /// In en, this message translates to:
  /// **'Already paired'**
  String get machineAlreadyPaired;

  /// Disclosure control for entering a machine address manually
  ///
  /// In en, this message translates to:
  /// **'Manual pairing'**
  String get advancedPairing;

  /// Shown when local machine discovery cannot complete
  ///
  /// In en, this message translates to:
  /// **'Machine discovery failed.'**
  String get machineDiscoveryFailed;

  /// Label for the dropdown choosing which machine a project lives on
  ///
  /// In en, this message translates to:
  /// **'Machine'**
  String get projectTargetMachine;

  /// This server
  ///
  /// In en, this message translates to:
  /// **'This server'**
  String get thisServer;

  /// Shown in the new-project dialog when a node is picked
  ///
  /// In en, this message translates to:
  /// **'Will be created under ~/.devinorium/projects/{name} on {node}'**
  String createProjectDestinationNode(Object name, Object node);

  /// Title of the browser panel
  ///
  /// In en, this message translates to:
  /// **'Browser'**
  String get browser;

  /// Home page copy in the human browser panel
  ///
  /// In en, this message translates to:
  /// **'Open any website here. Agents can open or close tabs, but they cannot read what is on the page.'**
  String get browserEmpty;

  /// Tooltip for hiding the browser panel
  ///
  /// In en, this message translates to:
  /// **'Hide browser'**
  String get browserHide;

  /// No description provided for @browserNewTab.
  ///
  /// In en, this message translates to:
  /// **'New Tab'**
  String get browserNewTab;

  /// No description provided for @browserAddTab.
  ///
  /// In en, this message translates to:
  /// **'New tab'**
  String get browserAddTab;

  /// No description provided for @browserCloseTab.
  ///
  /// In en, this message translates to:
  /// **'Close tab'**
  String get browserCloseTab;

  /// No description provided for @browserBack.
  ///
  /// In en, this message translates to:
  /// **'Back'**
  String get browserBack;

  /// No description provided for @browserForward.
  ///
  /// In en, this message translates to:
  /// **'Forward'**
  String get browserForward;

  /// No description provided for @browserReload.
  ///
  /// In en, this message translates to:
  /// **'Reload'**
  String get browserReload;

  /// No description provided for @browserStop.
  ///
  /// In en, this message translates to:
  /// **'Stop loading'**
  String get browserStop;

  /// No description provided for @browserAddressHint.
  ///
  /// In en, this message translates to:
  /// **'Search or enter address'**
  String get browserAddressHint;

  /// No description provided for @browserOpenExternal.
  ///
  /// In en, this message translates to:
  /// **'Open in system browser'**
  String get browserOpenExternal;

  /// No description provided for @browserUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The native browser is not available on this device.'**
  String get browserUnavailable;

  /// No description provided for @browserConnectionFailed.
  ///
  /// In en, this message translates to:
  /// **'Could not connect to browser synchronization.'**
  String get browserConnectionFailed;

  /// Title for the movable panel layout controls
  ///
  /// In en, this message translates to:
  /// **'Panel layout'**
  String get panelLayout;

  /// Explains that panel positions are local to this client
  ///
  /// In en, this message translates to:
  /// **'Layouts stay on this device. They are not synced.'**
  String get panelLayoutHint;

  /// Title of the threads and projects panel
  ///
  /// In en, this message translates to:
  /// **'Threads'**
  String get threadsPanel;

  /// Title of the editor agent panel
  ///
  /// In en, this message translates to:
  /// **'Agent'**
  String get agentPanel;

  /// Tooltip for detaching a panel into a floating window
  ///
  /// In en, this message translates to:
  /// **'Float'**
  String get floatPanel;

  /// Tooltip for docking a floating panel back into the layout
  ///
  /// In en, this message translates to:
  /// **'Dock'**
  String get dockPanel;

  /// Restores the default panel arrangement
  ///
  /// In en, this message translates to:
  /// **'Reset layout'**
  String get resetLayout;

  /// Saves the current panel arrangement under a name
  ///
  /// In en, this message translates to:
  /// **'Save layout'**
  String get saveLayout;

  /// Heading for the list of saved panel layouts
  ///
  /// In en, this message translates to:
  /// **'Saved layouts'**
  String get savedLayouts;

  /// Empty state for the saved panel layouts list
  ///
  /// In en, this message translates to:
  /// **'No saved layouts yet.'**
  String get noSavedLayouts;

  /// Text field label when saving a panel layout
  ///
  /// In en, this message translates to:
  /// **'Layout name'**
  String get layoutName;

  /// Loads a saved panel layout
  ///
  /// In en, this message translates to:
  /// **'Load'**
  String get loadLayout;

  /// Shown when the user has closed every panel
  ///
  /// In en, this message translates to:
  /// **'Every panel is hidden.'**
  String get emptyPanels;

  /// Provider instance editor label
  ///
  /// In en, this message translates to:
  /// **'Icon'**
  String get providerIcon;

  /// Provider instance editor label
  ///
  /// In en, this message translates to:
  /// **'Driver default'**
  String get providerIconDriver;

  /// Provider instance editor label
  ///
  /// In en, this message translates to:
  /// **'Robot'**
  String get providerIconRobot;

  /// Provider instance editor label
  ///
  /// In en, this message translates to:
  /// **'Terminal'**
  String get providerIconTerminal;

  /// Provider instance editor label
  ///
  /// In en, this message translates to:
  /// **'Code'**
  String get providerIconCode;

  /// Provider instance editor label
  ///
  /// In en, this message translates to:
  /// **'Bolt'**
  String get providerIconBolt;

  /// Provider instance editor label
  ///
  /// In en, this message translates to:
  /// **'Cloud'**
  String get providerIconCloud;

  /// Provider instance editor label
  ///
  /// In en, this message translates to:
  /// **'Accent color'**
  String get providerAccentColor;

  /// Provider instance editor label
  ///
  /// In en, this message translates to:
  /// **'Default'**
  String get providerColorDefault;

  /// Provider instance editor label
  ///
  /// In en, this message translates to:
  /// **'Blue'**
  String get providerColorBlue;

  /// Provider instance editor label
  ///
  /// In en, this message translates to:
  /// **'Green'**
  String get providerColorGreen;

  /// Provider instance editor label
  ///
  /// In en, this message translates to:
  /// **'Orange'**
  String get providerColorOrange;

  /// Provider instance editor label
  ///
  /// In en, this message translates to:
  /// **'Purple'**
  String get providerColorPurple;

  /// Provider instance editor label
  ///
  /// In en, this message translates to:
  /// **'Red'**
  String get providerColorRed;

  /// Provider custom model editor label
  ///
  /// In en, this message translates to:
  /// **'Family'**
  String get modelFamily;

  /// Provider custom model editor label
  ///
  /// In en, this message translates to:
  /// **'Default reasoning effort'**
  String get defaultReasoningEffort;

  /// Provider custom model editor label
  ///
  /// In en, this message translates to:
  /// **'Supported reasoning efforts'**
  String get supportedReasoningEfforts;

  /// Provider custom model editor label
  ///
  /// In en, this message translates to:
  /// **'Separate values with commas'**
  String get commaSeparatedHint;

  /// No description provided for @speechDictation.
  ///
  /// In en, this message translates to:
  /// **'Voice input'**
  String get speechDictation;

  /// No description provided for @startDictation.
  ///
  /// In en, this message translates to:
  /// **'Start voice input'**
  String get startDictation;

  /// No description provided for @stopDictation.
  ///
  /// In en, this message translates to:
  /// **'Stop and transcribe'**
  String get stopDictation;

  /// No description provided for @cancelDictation.
  ///
  /// In en, this message translates to:
  /// **'Cancel voice input'**
  String get cancelDictation;

  /// No description provided for @preparingVoiceInput.
  ///
  /// In en, this message translates to:
  /// **'Preparing voice input'**
  String get preparingVoiceInput;

  /// No description provided for @dictating.
  ///
  /// In en, this message translates to:
  /// **'Recording'**
  String get dictating;

  /// No description provided for @transcribing.
  ///
  /// In en, this message translates to:
  /// **'Transcribing'**
  String get transcribing;

  /// No description provided for @cleaningUpTranscript.
  ///
  /// In en, this message translates to:
  /// **'Cleaning up transcript'**
  String get cleaningUpTranscript;

  /// No description provided for @downloadSpeechModelTitle.
  ///
  /// In en, this message translates to:
  /// **'Download a speech model'**
  String get downloadSpeechModelTitle;

  /// No description provided for @downloadSpeechModelBody.
  ///
  /// In en, this message translates to:
  /// **'Voice input runs on the server. Download a model once before dictating.'**
  String get downloadSpeechModelBody;

  /// No description provided for @noSpeechModelInstalled.
  ///
  /// In en, this message translates to:
  /// **'No speech model is installed on the server.'**
  String get noSpeechModelInstalled;

  /// No description provided for @speechModel.
  ///
  /// In en, this message translates to:
  /// **'Speech model'**
  String get speechModel;

  /// No description provided for @speechModelSettingsDescription.
  ///
  /// In en, this message translates to:
  /// **'Choose the server-side model and transcription behavior used for voice input.'**
  String get speechModelSettingsDescription;

  /// No description provided for @download.
  ///
  /// In en, this message translates to:
  /// **'Download'**
  String get download;

  /// No description provided for @downloading.
  ///
  /// In en, this message translates to:
  /// **'Downloading'**
  String get downloading;

  /// No description provided for @verifyingDownload.
  ///
  /// In en, this message translates to:
  /// **'Verifying download'**
  String get verifyingDownload;

  /// No description provided for @installed.
  ///
  /// In en, this message translates to:
  /// **'Installed'**
  String get installed;

  /// No description provided for @select.
  ///
  /// In en, this message translates to:
  /// **'Select'**
  String get select;

  /// No description provided for @speechLanguage.
  ///
  /// In en, this message translates to:
  /// **'Dictation language'**
  String get speechLanguage;

  /// No description provided for @speechLanguageAuto.
  ///
  /// In en, this message translates to:
  /// **'Automatic'**
  String get speechLanguageAuto;

  /// No description provided for @removeFillerWords.
  ///
  /// In en, this message translates to:
  /// **'Remove filler words'**
  String get removeFillerWords;

  /// No description provided for @removeFillerWordsHint.
  ///
  /// In en, this message translates to:
  /// **'Remove hesitation sounds such as um and uh from final transcripts.'**
  String get removeFillerWordsHint;

  /// No description provided for @customVocabulary.
  ///
  /// In en, this message translates to:
  /// **'Custom vocabulary'**
  String get customVocabulary;

  /// No description provided for @customVocabularyHint.
  ///
  /// In en, this message translates to:
  /// **'Comma-separated names and terms the transcription model should recognize.'**
  String get customVocabularyHint;

  /// No description provided for @cleanupTranscriptsWithAi.
  ///
  /// In en, this message translates to:
  /// **'Clean up transcripts with AI'**
  String get cleanupTranscriptsWithAi;

  /// No description provided for @cleanupTranscriptsWithAiHint.
  ///
  /// In en, this message translates to:
  /// **'Uses your configured agent to fix punctuation and obvious recognition errors before insertion.'**
  String get cleanupTranscriptsWithAiHint;

  /// No description provided for @microphonePermissionRequired.
  ///
  /// In en, this message translates to:
  /// **'Microphone access is required for voice input.'**
  String get microphonePermissionRequired;

  /// No description provided for @anotherVoiceRecordingActive.
  ///
  /// In en, this message translates to:
  /// **'Another voice recording is already active.'**
  String get anotherVoiceRecordingActive;

  /// No description provided for @noSpeechRecognized.
  ///
  /// In en, this message translates to:
  /// **'No speech was recognized.'**
  String get noSpeechRecognized;

  /// No description provided for @draftChangedWhileDictating.
  ///
  /// In en, this message translates to:
  /// **'The draft changed while voice input was running. The transcript was not added.'**
  String get draftChangedWhileDictating;

  /// No description provided for @couldNotTranscribe.
  ///
  /// In en, this message translates to:
  /// **'Could not transcribe this recording.'**
  String get couldNotTranscribe;

  /// No description provided for @modelSizeGigabytes.
  ///
  /// In en, this message translates to:
  /// **'{size} GB'**
  String modelSizeGigabytes(Object size);

  /// No description provided for @speechModelDownloadedAutomaticallySelected.
  ///
  /// In en, this message translates to:
  /// **'The first downloaded model is selected automatically.'**
  String get speechModelDownloadedAutomaticallySelected;

  /// No description provided for @speechLanguages.
  ///
  /// In en, this message translates to:
  /// **'Languages'**
  String get speechLanguages;

  /// No description provided for @speechStreaming.
  ///
  /// In en, this message translates to:
  /// **'Streaming'**
  String get speechStreaming;

  /// No description provided for @speechBatch.
  ///
  /// In en, this message translates to:
  /// **'Batch transcription'**
  String get speechBatch;

  /// No description provided for @setupTitle.
  ///
  /// In en, this message translates to:
  /// **'Set up Devinorium'**
  String get setupTitle;

  /// No description provided for @setupAccountTitle.
  ///
  /// In en, this message translates to:
  /// **'Create the owner account'**
  String get setupAccountTitle;

  /// No description provided for @setupAccountBody.
  ///
  /// In en, this message translates to:
  /// **'This account controls the server. Choose a username and password.'**
  String get setupAccountBody;

  /// No description provided for @setupNetworkTitle.
  ///
  /// In en, this message translates to:
  /// **'Server settings'**
  String get setupNetworkTitle;

  /// No description provided for @setupNetworkBody.
  ///
  /// In en, this message translates to:
  /// **'The defaults are ready for most installs. Change them only if this server needs different network settings.'**
  String get setupNetworkBody;

  /// No description provided for @setupLegacyDetected.
  ///
  /// In en, this message translates to:
  /// **'Legacy server settings were found and imported.'**
  String get setupLegacyDetected;

  /// No description provided for @setupLegacyDatabaseCopied.
  ///
  /// In en, this message translates to:
  /// **'Your existing database was imported from {path}.'**
  String setupLegacyDatabaseCopied(String path);

  /// No description provided for @setupHost.
  ///
  /// In en, this message translates to:
  /// **'Listen address'**
  String get setupHost;

  /// No description provided for @setupPort.
  ///
  /// In en, this message translates to:
  /// **'Port'**
  String get setupPort;

  /// No description provided for @setupSecureCookie.
  ///
  /// In en, this message translates to:
  /// **'Use secure cookies'**
  String get setupSecureCookie;

  /// No description provided for @setupTrustProxy.
  ///
  /// In en, this message translates to:
  /// **'Trust reverse proxy headers'**
  String get setupTrustProxy;

  /// No description provided for @setupAllowedOrigin.
  ///
  /// In en, this message translates to:
  /// **'Allowed browser origin'**
  String get setupAllowedOrigin;

  /// No description provided for @setupPushContact.
  ///
  /// In en, this message translates to:
  /// **'Push notification contact'**
  String get setupPushContact;

  /// No description provided for @setupAdvanced.
  ///
  /// In en, this message translates to:
  /// **'Advanced settings'**
  String get setupAdvanced;

  /// No description provided for @setupCreateAccountAndContinue.
  ///
  /// In en, this message translates to:
  /// **'Create account and continue'**
  String get setupCreateAccountAndContinue;

  /// No description provided for @setupFinish.
  ///
  /// In en, this message translates to:
  /// **'Finish setup'**
  String get setupFinish;

  /// No description provided for @setupRestartRequired.
  ///
  /// In en, this message translates to:
  /// **'Setup is complete. Restart the server for the new network settings to take effect.'**
  String get setupRestartRequired;

  /// No description provided for @setupInvalidPort.
  ///
  /// In en, this message translates to:
  /// **'Enter a port from 1 to 65535.'**
  String get setupInvalidPort;

  /// No description provided for @serverConfiguration.
  ///
  /// In en, this message translates to:
  /// **'Server configuration'**
  String get serverConfiguration;

  /// No description provided for @serverConfigHint.
  ///
  /// In en, this message translates to:
  /// **'Network settings for this server. Host and port changes apply after restart.'**
  String get serverConfigHint;

  /// No description provided for @serverConfigSaved.
  ///
  /// In en, this message translates to:
  /// **'Server settings saved.'**
  String get serverConfigSaved;

  /// No description provided for @serverConfigSavedRestart.
  ///
  /// In en, this message translates to:
  /// **'Server settings saved. Restart the server for network changes to take effect.'**
  String get serverConfigSavedRestart;

  /// No description provided for @delegatedThread.
  ///
  /// In en, this message translates to:
  /// **'Delegated task'**
  String get delegatedThread;

  /// No description provided for @setupMaxBodyBytes.
  ///
  /// In en, this message translates to:
  /// **'Maximum request body bytes'**
  String get setupMaxBodyBytes;

  /// No description provided for @setupInvalidMaxBodyBytes.
  ///
  /// In en, this message translates to:
  /// **'Enter a size from 1048576 to 1073741824 bytes.'**
  String get setupInvalidMaxBodyBytes;

  /// No description provided for @localWebuiTitle.
  ///
  /// In en, this message translates to:
  /// **'Web UI'**
  String get localWebuiTitle;

  /// No description provided for @localWebuiHint.
  ///
  /// In en, this message translates to:
  /// **'Let browsers on your network use this device\'s bundled server while the app is running. Traffic is not encrypted, so enable it only on trusted networks. It does not replace a standalone server.'**
  String get localWebuiHint;

  /// No description provided for @localWebuiEnable.
  ///
  /// In en, this message translates to:
  /// **'Enable web UI'**
  String get localWebuiEnable;

  /// No description provided for @localWebuiPort.
  ///
  /// In en, this message translates to:
  /// **'Web UI port'**
  String get localWebuiPort;

  /// No description provided for @localWebuiPasswordNeeded.
  ///
  /// In en, this message translates to:
  /// **'Set a password and enable two-factor authentication before enabling the web UI.'**
  String get localWebuiPasswordNeeded;

  /// No description provided for @localWebuiRunningAt.
  ///
  /// In en, this message translates to:
  /// **'Browsers can sign in at http://<this-device-ip>:{port} while this app is running.'**
  String localWebuiRunningAt(int port);

  /// No description provided for @computerUseTitle.
  ///
  /// In en, this message translates to:
  /// **'Computer use'**
  String get computerUseTitle;

  /// No description provided for @computerUseHint.
  ///
  /// In en, this message translates to:
  /// **'Let agents see and control the desktop on the machine running each thread. Only one thread can control a machine at a time.'**
  String get computerUseHint;

  /// No description provided for @computerUseEnabled.
  ///
  /// In en, this message translates to:
  /// **'Allow agents to control desktops'**
  String get computerUseEnabled;

  /// No description provided for @machineSharingTitle.
  ///
  /// In en, this message translates to:
  /// **'This computer'**
  String get machineSharingTitle;

  /// No description provided for @machineSharingHint.
  ///
  /// In en, this message translates to:
  /// **'Let another Devinorium server use this computer to run agents. After pairing, the server does not need direct network access to this computer.'**
  String get machineSharingHint;

  /// No description provided for @machineSharingEnable.
  ///
  /// In en, this message translates to:
  /// **'Let this computer run agents'**
  String get machineSharingEnable;

  /// No description provided for @machineSharingStartup.
  ///
  /// In en, this message translates to:
  /// **'Start machine sharing when I sign in'**
  String get machineSharingStartup;

  /// No description provided for @machineSharingRepair.
  ///
  /// In en, this message translates to:
  /// **'Repair'**
  String get machineSharingRepair;

  /// No description provided for @machineSharingLogs.
  ///
  /// In en, this message translates to:
  /// **'Sharing logs'**
  String get machineSharingLogs;

  /// No description provided for @setPassword.
  ///
  /// In en, this message translates to:
  /// **'Set password'**
  String get setPassword;

  /// No description provided for @apply.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get apply;

  /// No description provided for @machinePairingReady.
  ///
  /// In en, this message translates to:
  /// **'Enter this code on the server that should use this computer.'**
  String get machinePairingReady;

  /// No description provided for @machinePairingNewCode.
  ///
  /// In en, this message translates to:
  /// **'New code'**
  String get machinePairingNewCode;

  /// No description provided for @machinePairingShowCode.
  ///
  /// In en, this message translates to:
  /// **'Show pairing code'**
  String get machinePairingShowCode;

  /// No description provided for @machineSharingReadyToPair.
  ///
  /// In en, this message translates to:
  /// **'Ready to pair'**
  String get machineSharingReadyToPair;

  /// No description provided for @stop.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get stop;

  /// No description provided for @sshSetupTitle.
  ///
  /// In en, this message translates to:
  /// **'Set up with SSH'**
  String get sshSetupTitle;

  /// No description provided for @sshSetupHint.
  ///
  /// In en, this message translates to:
  /// **'Install or update Devinorium on a Linux or Mac you control, then pair it here.'**
  String get sshSetupHint;

  /// No description provided for @sshHost.
  ///
  /// In en, this message translates to:
  /// **'Machine address'**
  String get sshHost;

  /// No description provided for @sshUsername.
  ///
  /// In en, this message translates to:
  /// **'Username'**
  String get sshUsername;

  /// No description provided for @sshPassword.
  ///
  /// In en, this message translates to:
  /// **'Password'**
  String get sshPassword;

  /// No description provided for @sshPrivateKey.
  ///
  /// In en, this message translates to:
  /// **'Private key (optional)'**
  String get sshPrivateKey;

  /// No description provided for @sshCheckMachine.
  ///
  /// In en, this message translates to:
  /// **'Check machine'**
  String get sshCheckMachine;

  /// No description provided for @sshFingerprintHelp.
  ///
  /// In en, this message translates to:
  /// **'Confirm this host key belongs to the machine, then install and pair.'**
  String get sshFingerprintHelp;

  /// No description provided for @sshInstallPair.
  ///
  /// In en, this message translates to:
  /// **'Install and pair'**
  String get sshInstallPair;

  /// No description provided for @thisComputer.
  ///
  /// In en, this message translates to:
  /// **'This computer'**
  String get thisComputer;

  /// No description provided for @threadMachine.
  ///
  /// In en, this message translates to:
  /// **'Machine'**
  String get threadMachine;

  /// No description provided for @threadMachineLocked.
  ///
  /// In en, this message translates to:
  /// **'Machine cannot be changed after the conversation starts'**
  String get threadMachineLocked;

  /// No description provided for @machineOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get machineOffline;

  /// No description provided for @worktreeCleanupTitle.
  ///
  /// In en, this message translates to:
  /// **'Worktree cleanup'**
  String get worktreeCleanupTitle;

  /// No description provided for @worktreeCleanupDescription.
  ///
  /// In en, this message translates to:
  /// **'Automatically remove unused managed worktrees. Conversations and branches are kept, and a removed worktree is recreated when you continue the thread.'**
  String get worktreeCleanupDescription;

  /// No description provided for @worktreeCleanupMerge.
  ///
  /// In en, this message translates to:
  /// **'Remove worktrees after their merge request is merged'**
  String get worktreeCleanupMerge;

  /// No description provided for @worktreeCleanupMergeDays.
  ///
  /// In en, this message translates to:
  /// **'Days after merge'**
  String get worktreeCleanupMergeDays;

  /// No description provided for @worktreeCleanupIdle.
  ///
  /// In en, this message translates to:
  /// **'Remove worktrees after inactivity'**
  String get worktreeCleanupIdle;

  /// No description provided for @worktreeCleanupIdleDays.
  ///
  /// In en, this message translates to:
  /// **'Idle days'**
  String get worktreeCleanupIdleDays;

  /// No description provided for @worktreeCleanupDisk.
  ///
  /// In en, this message translates to:
  /// **'Remove worktrees when disk space is low'**
  String get worktreeCleanupDisk;

  /// No description provided for @worktreeCleanupDiskThreshold.
  ///
  /// In en, this message translates to:
  /// **'Start cleanup at percent full'**
  String get worktreeCleanupDiskThreshold;

  /// No description provided for @worktreeCleanupDiskTarget.
  ///
  /// In en, this message translates to:
  /// **'Stop cleanup at percent full'**
  String get worktreeCleanupDiskTarget;

  /// No description provided for @worktreeCleanupInvalid.
  ///
  /// In en, this message translates to:
  /// **'Enter valid cleanup values. The disk target must be below the threshold.'**
  String get worktreeCleanupInvalid;

  /// No description provided for @worktreeRemoved.
  ///
  /// In en, this message translates to:
  /// **'Worktree removed'**
  String get worktreeRemoved;

  /// No description provided for @worktreeDirtyWarning.
  ///
  /// In en, this message translates to:
  /// **'Worktree has uncommitted changes'**
  String get worktreeDirtyWarning;

  /// No description provided for @worktreeUnpushedWarning.
  ///
  /// In en, this message translates to:
  /// **'Worktree has unpushed commits'**
  String get worktreeUnpushedWarning;

  /// No description provided for @deleteWorktree.
  ///
  /// In en, this message translates to:
  /// **'Delete worktree'**
  String get deleteWorktree;

  /// No description provided for @deleteWorktreeConfirm.
  ///
  /// In en, this message translates to:
  /// **'Delete this worktree? The conversation and branch stay intact, and the worktree is recreated when you continue the thread.'**
  String get deleteWorktreeConfirm;

  /// No description provided for @deleteWorktreeUnsafeConfirm.
  ///
  /// In en, this message translates to:
  /// **'This worktree has unsaved or unpushed work. Delete it anyway?'**
  String get deleteWorktreeUnsafeConfirm;

  /// Settings switch for private Linux containers
  ///
  /// In en, this message translates to:
  /// **'Isolated workspaces'**
  String get isolatedWorkspaces;

  /// Subtitle under the isolated workspaces switch
  ///
  /// In en, this message translates to:
  /// **'Each new thread can get a private Linux container with its own screen.'**
  String get isolatedWorkspacesDescription;

  /// Host isolation option
  ///
  /// In en, this message translates to:
  /// **'This machine'**
  String get isolationThisMachine;

  /// Isolated workspace option
  ///
  /// In en, this message translates to:
  /// **'Isolated'**
  String get isolationIsolated;

  /// Error when no Linux machine can run a container
  ///
  /// In en, this message translates to:
  /// **'Needs a Linux machine with Incus.'**
  String get isolationNeedsLinux;

  /// Hint for where an isolated workspace runs
  ///
  /// In en, this message translates to:
  /// **'Containers run on the Linux machine the thread is pinned to.'**
  String get isolationPinnedMachine;

  /// Error when the pinned machine cannot run a container
  ///
  /// In en, this message translates to:
  /// **'This machine cannot run isolated workspaces.'**
  String get isolationCannotRun;

  /// Error when an existing thread cannot switch to a container
  ///
  /// In en, this message translates to:
  /// **'Start a new thread on a Linux machine.'**
  String get isolationStartNewThread;

  /// No description provided for @screenFailed.
  ///
  /// In en, this message translates to:
  /// **'This part of the screen failed to load'**
  String get screenFailed;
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
      <String>['en', 'zh'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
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
