// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for English (`en`).
class AppLocalizationsEn extends AppLocalizations {
  AppLocalizationsEn([String locale = 'en']) : super(locale);

  @override
  String get appTitle => 'Devinorium';

  @override
  String get about => 'About';

  @override
  String get aboutDescription => 'Bring your agents anywhere';

  @override
  String get aboutVersion => 'Version';

  @override
  String get aboutLicense => 'License';

  @override
  String get aboutSourceCode => 'Source code';

  @override
  String get aboutSupport => 'Support';

  @override
  String get aboutPrivacyPolicy => 'Privacy policy';

  @override
  String aboutOpenLinkFailed(String url) {
    return 'Could not open $url';
  }

  @override
  String get aboutReleases => 'Releases';

  @override
  String appUpdateAvailable(String version) {
    return 'Update available: $version';
  }

  @override
  String get connectionFailed => 'connection failed';

  @override
  String get importFailed => 'import failed';

  @override
  String get totpPrompt => 'Enter your 6-digit TOTP code.';

  @override
  String get selectProjectFirst => 'Select a project first';

  @override
  String get newThread => 'New thread';

  @override
  String invalidPermissionRequest(String error) {
    return 'Invalid permission request: $error';
  }

  @override
  String get failedToDecodePermissionRequest =>
      'Failed to decode permission request';

  @override
  String get invalidAskRequest => 'Invalid ask request';

  @override
  String get failedToDecodeAskRequest => 'Failed to decode ask request';

  @override
  String get serverUrlNotConfigured => 'server URL not configured';

  @override
  String get authenticationTokenNotSet => 'authentication token not set';

  @override
  String httpErrorStatus(int statusCode) {
    return 'HTTP $statusCode';
  }

  @override
  String httpErrorWithText(int statusCode, String text) {
    return 'HTTP $statusCode: $text';
  }

  @override
  String get unexpectedResponseShape => 'unexpected response shape';

  @override
  String get expectedAList => 'expected a list';

  @override
  String get requestTimedOut => 'Request timed out';

  @override
  String get sseOnlySupportedOnWeb =>
      'SSE streaming is only supported on the web';

  @override
  String get noResponseBody => 'no response body';

  @override
  String get unexpectedStreamChunkType => 'Unexpected stream chunk type';

  @override
  String genericRequestError(String error) {
    return '$error';
  }

  @override
  String get signInToYourAccount => 'Sign in to your account';

  @override
  String get totpCode => 'TOTP code';

  @override
  String get totpHint => '000000';

  @override
  String get recoverOwnerAccess => 'Recover owner access';

  @override
  String get ownerRecoveryCode => 'Owner recovery code';

  @override
  String get ownerRecoveryCodeHelp =>
      'Read the owner-recovery-code file in the server data directory.';

  @override
  String get resetPasswordAndSignIn => 'Reset password and sign in';

  @override
  String get backToSignIn => 'Back to sign in';

  @override
  String get atLeast12Characters => 'At least 12 characters';

  @override
  String get createUser => 'Create user';

  @override
  String get cancel => 'Cancel';

  @override
  String get create => 'Create';

  @override
  String get delete => 'Delete';

  @override
  String get ok => 'OK';

  @override
  String get back => 'Back';

  @override
  String get close => 'Close';

  @override
  String get windowClose => 'Close';

  @override
  String get windowMinimize => 'Minimize';

  @override
  String get windowZoom => 'Zoom';

  @override
  String get clear => 'Clear';

  @override
  String get required => 'Required';

  @override
  String get invalidNumber => 'Must be a valid number';

  @override
  String get otherOption => 'Other (type your own)';

  @override
  String get otherHint => 'Type your answer';

  @override
  String get username => 'Username';

  @override
  String get password => 'Password';

  @override
  String get changePassword => 'Change password';

  @override
  String get currentPassword => 'Current password';

  @override
  String get newPassword => 'New password';

  @override
  String get confirmNewPassword => 'Confirm new password';

  @override
  String get passwordsDoNotMatch => 'Passwords do not match';

  @override
  String get resetPassword => 'Reset password';

  @override
  String resetPasswordHint(String name) {
    return 'Set a new password for \"$name\". All of their sessions are revoked.';
  }

  @override
  String get test => 'Test';

  @override
  String get error => 'Error';

  @override
  String get on => 'On';

  @override
  String get off => 'Off';

  @override
  String get enabled => 'Enabled';

  @override
  String get disabled => 'Disabled';

  @override
  String get light => 'Light';

  @override
  String get dark => 'Dark';

  @override
  String get system => 'System';

  @override
  String get save => 'Save';

  @override
  String get signIn => 'Sign in';

  @override
  String get signOut => 'Sign out';

  @override
  String get settings => 'Settings';

  @override
  String get account => 'Account';

  @override
  String get providers => 'Providers';

  @override
  String get provider => 'Provider';

  @override
  String get providersDescription =>
      'Manage the coding agents available on this server.';

  @override
  String get noProvidersConfigured => 'No providers configured';

  @override
  String get noProvidersDescription =>
      'Add a provider instance to use another coding agent.';

  @override
  String get personalization => 'Personalization';

  @override
  String get manage => 'Manage';

  @override
  String get projects => 'Projects';

  @override
  String get threads => 'Threads';

  @override
  String get groups => 'Groups';

  @override
  String get groupFilterAll => 'All';

  @override
  String get groupFilterUncategorized => 'Uncategorized';

  @override
  String get newGroup => 'New group';

  @override
  String get manageGroups => 'Manage groups';

  @override
  String get groupNameHint => 'Group name';

  @override
  String get renameGroup => 'Rename group';

  @override
  String get deleteGroup => 'Delete group';

  @override
  String deleteGroupConfirm(String name) {
    return 'Delete group \"$name\"? Its projects stay in the list, ungrouped.';
  }

  @override
  String get noGroup => 'No group';

  @override
  String get groupEmpty => 'No projects in this group.';

  @override
  String get uncategorizedEmpty => 'No uncategorized projects.';

  @override
  String get projectGroupMenu => 'Group';

  @override
  String groupProjectsCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count projects',
      one: '1 project',
    );
    return '$_temp0';
  }

  @override
  String get language => 'Language';

  @override
  String get theme => 'Theme';

  @override
  String get root => 'root';

  @override
  String get home => 'Home';

  @override
  String get up => 'Up';

  @override
  String get newProject => 'New project';

  @override
  String get addProject => 'Add project';

  @override
  String get addProjectLocalTitle => 'Local folder';

  @override
  String get addProjectLocalDescription => 'Browse a folder on disk';

  @override
  String get addProjectCreateTitle => 'Create new';

  @override
  String get addProjectCreateDescription =>
      'Create an empty folder and add it as a project';

  @override
  String get addProjectCloneDescription => 'Clone from a remote URL';

  @override
  String get createProjectTitle => 'Create project';

  @override
  String createProjectDestination(String path) {
    return 'Will be created at $path';
  }

  @override
  String get cloneRepo => 'Clone repository';

  @override
  String get cloneRepoDescription =>
      'Clone a remote repository into the configured clone root.';

  @override
  String get cloneRepoUrlLabel => 'Remote URL';

  @override
  String get cloneRepoButton => 'Clone';

  @override
  String get cloneRepoOpenProject => 'Open project';

  @override
  String get newFolder => 'New folder';

  @override
  String get rename => 'Rename';

  @override
  String get renameProject => 'Rename project';

  @override
  String get renameThread => 'Rename thread';

  @override
  String get pin => 'Pin';

  @override
  String get unpin => 'Unpin';

  @override
  String get pinned => 'Pinned';

  @override
  String get newName => 'New name';

  @override
  String get options => 'Options';

  @override
  String get ownerBadge => 'Owner';

  @override
  String get enable2fa => 'Enable 2FA';

  @override
  String get totpSetupInstructions =>
      'Scan this secret in your authenticator app, then enter the current code.';

  @override
  String get verify => 'Verify';

  @override
  String get name => 'Name';

  @override
  String get myProjectHint => 'My project';

  @override
  String get path => 'Path';

  @override
  String get projectPathHint => 'relative/path or /absolute/project/path';

  @override
  String get browseToThisPath => 'Browse to this path';

  @override
  String get selectCurrentFolder => 'Select current folder';

  @override
  String get pathTraversalNotAllowed => 'Path traversal is not allowed';

  @override
  String get nameAndPathRequired => 'Name and path are required';

  @override
  String get noSubfoldersHere => 'No subfolders here';

  @override
  String get permissionRequest => 'Permission request';

  @override
  String get askRequest => 'Agent question';

  @override
  String get allowThisAction => 'Allow this action?';

  @override
  String get allowOnce => 'Allow once';

  @override
  String get allowAlways => 'Allow always';

  @override
  String get rejectOnce => 'Reject once';

  @override
  String get rejectAlways => 'Reject always';

  @override
  String dropZoneFileTooLarge(String name) {
    return '$name is too large (max 8 MB)';
  }

  @override
  String dropZoneReadFileFailed(String error) {
    return 'Failed to read file: $error';
  }

  @override
  String dropZoneAttachFilesFailed(String error) {
    return 'Failed to attach files: $error';
  }

  @override
  String dropZonePickFilesFailed(String error) {
    return 'Failed to pick files: $error';
  }

  @override
  String get dropZoneDropHere => 'Drop files here to attach';

  @override
  String get attachSourcePhotoLibrary => 'Photo Library';

  @override
  String get attachSourceTakePhotoOrVideo => 'Take Photo or Video';

  @override
  String get attachSourceTakePhoto => 'Take Photo';

  @override
  String get attachSourceRecordVideo => 'Record Video';

  @override
  String get attachSourceBrowse => 'Browse';

  @override
  String issueUrlUnsupported(String provider) {
    return 'Not a supported $provider issue URL';
  }

  @override
  String mergeRequestUrlUnsupported(String provider) {
    return 'Not a supported $provider merge request URL';
  }

  @override
  String pullRequestUrlUnsupported(String provider) {
    return 'Not a supported $provider pull request URL';
  }

  @override
  String get untitledIssue => 'Untitled issue';

  @override
  String get untitledMergeRequest => 'Untitled merge request';

  @override
  String get untitledPullRequest => 'Untitled pull request';

  @override
  String get attachFiles => 'Attach files';

  @override
  String get removeAttachment => 'Remove attachment';

  @override
  String get files => 'Files';

  @override
  String get emptyFolder => 'Empty folder';

  @override
  String get folderNameHint => 'Folder name';

  @override
  String deleteName(String name) {
    return 'Delete $name?';
  }

  @override
  String get searchModels => 'Search models...';

  @override
  String get noModelsFound => 'No models found';

  @override
  String get favorites => 'Favorites';

  @override
  String get noFavoritesYet => 'No favorites yet';

  @override
  String get addToFavorites => 'Add to favorites';

  @override
  String get removeFromFavorites => 'Remove from favorites';

  @override
  String get newLabel => 'New';

  @override
  String get beta => 'Beta';

  @override
  String get noModelSelected => 'No model selected';

  @override
  String get model => 'Model';

  @override
  String get reasoning => 'Reasoning';

  @override
  String get reasoningDefault => 'Default';

  @override
  String get selected => 'Selected';

  @override
  String get selectModel => 'Select model';

  @override
  String get modelContextLabel => 'Context';

  @override
  String get modelOutputLabel => 'Output';

  @override
  String get costTierLabel => 'Cost tier';

  @override
  String get pricingLabel => 'Pricing';

  @override
  String contextWithTokens(String count) {
    return '$count context';
  }

  @override
  String get otherFamily => 'Other';

  @override
  String get serverUrl => 'Server URL';

  @override
  String get serverUrlHint => 'example.com';

  @override
  String get serverUrlInvalid =>
      'Do not include http:// or https:// in the server address';

  @override
  String get disable2faTitle => 'Disable 2FA?';

  @override
  String get disable2faConfirmation =>
      'This will remove TOTP-based two-factor authentication from your account. Are you sure?';

  @override
  String get disable2fa => 'Disable 2FA';

  @override
  String get totpProofPrompt =>
      'Enter your current password or 2FA code to continue.';

  @override
  String get passwordOrTotpCode => 'Password or 2FA code';

  @override
  String get twoFactorAuthentication => 'Two-factor authentication';

  @override
  String get twoFactorShort => '2FA';

  @override
  String get user => 'User';

  @override
  String get active => 'Active';

  @override
  String get noUsersYet => 'No users yet.';

  @override
  String get command => 'Command';

  @override
  String get providerVersion => 'Version';

  @override
  String get providerUpToDate => 'Up to date';

  @override
  String providerUpdateAvailable(String version) {
    return 'Update available: $version';
  }

  @override
  String get providerIsReachable => 'Provider is reachable';

  @override
  String get providerUnavailable => 'Unavailable';

  @override
  String get providerCommandHint => 'devin';

  @override
  String providerTestFailed(String error) {
    return 'Provider test failed: $error';
  }

  @override
  String get addProviderInstance => 'Add provider instance';

  @override
  String get editProviderInstance => 'Edit provider instance';

  @override
  String get providerDriver => 'Driver';

  @override
  String get providerArguments => 'Arguments';

  @override
  String get providerArgumentsHint =>
      'Each row is passed exactly as written, including spaces.';

  @override
  String get addProviderArgument => 'Add argument';

  @override
  String get providerArgument => 'Argument';

  @override
  String get providerEnvironment => 'Environment';

  @override
  String get providerCustomModels => 'Custom models';

  @override
  String get addEnvironmentVariable => 'Add variable';

  @override
  String get addCustomModel => 'Add model';

  @override
  String get environmentVariableName => 'Variable';

  @override
  String get environmentVariableValue => 'Value';

  @override
  String get secretEnvironmentVariable => 'Secret';

  @override
  String get secretValueUnchanged => 'Leave empty to keep the saved secret';

  @override
  String get modelId => 'Model ID';

  @override
  String get modelLabel => 'Label';

  @override
  String get probeProvider => 'Probe';

  @override
  String deleteProviderInstanceConfirm(String name) {
    return 'Delete provider instance \"$name\"? Threads that used it become read-only.';
  }

  @override
  String get providerInstanceMissing =>
      'This provider instance no longer exists. The thread is read-only.';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageSimplifiedChinese => 'Simplified Chinese';

  @override
  String get menu => 'Menu';

  @override
  String newThreadIn(String projectName) {
    return 'New thread in $projectName';
  }

  @override
  String get noProjectsYet => 'No projects yet.\nCreate one to get started.';

  @override
  String get noThreadsYet => 'No threads yet';

  @override
  String get deleteThreadConfirm =>
      'Delete this thread? This cannot be undone.';

  @override
  String deleteProjectConfirm(String name) {
    return 'Remove \"$name\" from Devinorium? This deletes the project and all its threads from the database. The folder on disk is not touched.';
  }

  @override
  String get deleteProject => 'Delete project';

  @override
  String get deleteThread => 'Delete thread';

  @override
  String get connected => 'Connected';

  @override
  String get disconnected => 'Disconnected';

  @override
  String get checkingConnection => 'Checking connection…';

  @override
  String get serverVersion => 'Server version';

  @override
  String get serverUpdate => 'Server update';

  @override
  String get serverUpdateHint =>
      'Check releases for a newer server build and install it.';

  @override
  String get serverAutoUpdate => 'Automatic updates';

  @override
  String get serverAutoUpdateHint =>
      'Install new server versions automatically when no threads are running.';

  @override
  String get serverAutoUpdateFailed =>
      'Could not save the automatic update setting';

  @override
  String get serverUpdateCheck => 'Check for updates';

  @override
  String get serverUpdateApply => 'Update and restart';

  @override
  String get serverUpdateApplying =>
      'Downloading the update and restarting the server…';

  @override
  String serverUpdateAvailable(String version) {
    return 'Version $version is available';
  }

  @override
  String get serverUpdateUpToDate => 'The server is up to date';

  @override
  String get serverUpdateCheckFailed => 'Could not check for server updates';

  @override
  String serverUpdateFailed(String error) {
    return 'The server update failed: $error';
  }

  @override
  String serverUpdateRestarting(String version) {
    return 'The server is restarting into version $version';
  }

  @override
  String get serverUpdateLocalMode =>
      'The bundled server is updated together with the app';

  @override
  String get serverUpdateDevMode =>
      'Development instances cannot be updated this way';

  @override
  String get serverUpdateUnsupported =>
      'No prebuilt server release exists for this platform';

  @override
  String get serverUpdateUnwritableExeDir =>
      'Self-update cannot write to the executable directory; update the package instead';

  @override
  String get topics => 'Topics';

  @override
  String get timeAgoJustNow => 'just now';

  @override
  String timeAgoMinutes(int count) {
    return '${count}m ago';
  }

  @override
  String timeAgoHours(int count) {
    return '${count}h ago';
  }

  @override
  String timeAgoDays(int count) {
    return '${count}d ago';
  }

  @override
  String timeAgoMonths(int count) {
    return '${count}mo ago';
  }

  @override
  String timeAgoYears(int count) {
    return '${count}y ago';
  }

  @override
  String get selectOrCreateThread => 'Select or create a thread';

  @override
  String get terminal => 'Terminal';

  @override
  String get selectOrCreateThreadToChat =>
      'Select or create a thread to start chatting.';

  @override
  String get startConversationHint =>
      'Start the conversation by sending a message below.';

  @override
  String get messageRoleYou => 'You';

  @override
  String get messageRoleAssistant => 'Assistant';

  @override
  String get messageRoleError => 'Error';

  @override
  String get messageRoleSystem => 'System';

  @override
  String get copyMessage => 'Copy message';

  @override
  String get regenerate => 'Regenerate';

  @override
  String get editMessageTitle => 'Edit message';

  @override
  String get editAndResend => 'Edit and resend';

  @override
  String get resend => 'Resend';

  @override
  String get today => 'Today';

  @override
  String get yesterday => 'Yesterday';

  @override
  String get thinking => 'Thinking';

  @override
  String get thought => 'Thought';

  @override
  String get hideThinking => 'Hide thinking';

  @override
  String get showThinking => 'Show thinking';

  @override
  String get waitingForShell => 'Waiting for shell';

  @override
  String get waitingForApproval => 'Waiting for approval';

  @override
  String get waitingForAnswer => 'Waiting for answer';

  @override
  String get activityEdited => 'Edited';

  @override
  String get activityRan => 'Ran';

  @override
  String get activityRead => 'Read';

  @override
  String get activityUsed => 'Used';

  @override
  String get activityExplored => 'Explored';

  @override
  String activityFiles(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '$count file',
    );
    return '$_temp0';
  }

  @override
  String activitySearches(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count searches',
      one: '$count search',
    );
    return '$_temp0';
  }

  @override
  String activityCommands(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count commands',
      one: '$count command',
    );
    return '$_temp0';
  }

  @override
  String activityTools(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tools',
      one: '$count tool',
    );
    return '$_temp0';
  }

  @override
  String toolGroupReadFiles(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Read $count files',
      one: 'Read $count file',
    );
    return '$_temp0';
  }

  @override
  String toolGroupChangedFiles(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Changed $count files',
      one: 'Changed $count file',
    );
    return '$_temp0';
  }

  @override
  String toolGroupRanCommands(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Ran $count commands',
      one: 'Ran $count command',
    );
    return '$_temp0';
  }

  @override
  String toolGroupSearched(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Searched $count times',
      one: 'Searched $count time',
    );
    return '$_temp0';
  }

  @override
  String toolGroupUsedTools(num count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Used $count tools',
      one: 'Used $count tool',
    );
    return '$_temp0';
  }

  @override
  String get composerHint => 'Ask a question or drop files here';

  @override
  String get permissionModeNormal => 'Ask every time';

  @override
  String get permissionModeAcceptEdits => 'Confirm edits';

  @override
  String get permissionModeSmart => 'Smart confirm';

  @override
  String get permissionModeBypass => 'Auto-run';

  @override
  String get defaultPermissionLevel => 'Default permission level';

  @override
  String get defaultPermissionLevelHint => 'Applied to new threads';

  @override
  String get preview => 'Preview';

  @override
  String get output => 'Output';

  @override
  String get changed => 'Changed';

  @override
  String get tagNeedsApproval => 'Needs approval';

  @override
  String get tagRunning => 'Running';

  @override
  String get tagWorking => 'Working';

  @override
  String get tagFailed => 'Failed';

  @override
  String get tagDone => 'Done';

  @override
  String get tagStopped => 'Stopped';

  @override
  String get tagRateLimited => 'Rate limited';

  @override
  String rateLimitedRetryingIn(String time) {
    return 'Rate limited, retrying in $time';
  }

  @override
  String get noValue => '—';

  @override
  String tokensMillionSuffix(String count) {
    return '${count}M';
  }

  @override
  String tokensThousandSuffix(String count) {
    return '${count}K';
  }

  @override
  String tokensCount(String count) {
    return '$count';
  }

  @override
  String sizeBytes(String count) {
    return '$count B';
  }

  @override
  String sizeKilobytes(String count) {
    return '$count KB';
  }

  @override
  String sizeMegabytes(String count) {
    return '$count MB';
  }

  @override
  String sizeGigabytes(String count) {
    return '$count GB';
  }

  @override
  String get breadcrumbSeparator => ' / ';

  @override
  String get messageLoading => '...';

  @override
  String readFileTitle(String fileName) {
    return 'Read $fileName';
  }

  @override
  String readFileLineCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count lines',
      one: '1 line',
    );
    return '$_temp0';
  }

  @override
  String readFileLineRange(int start, int end) {
    return '$start-$end';
  }

  @override
  String get readFileNoContent => 'No content';

  @override
  String get editFileNoDiff => 'No diff content yet';

  @override
  String get editFileOpenInFiles => 'Open in files';

  @override
  String get gitBranches => 'Branches';

  @override
  String get pull => 'Pull';

  @override
  String get push => 'Push';

  @override
  String get refresh => 'Refresh';

  @override
  String get commit => 'Commit';

  @override
  String get commitMessageHint => 'Commit message';

  @override
  String get stage => 'Stage';

  @override
  String get unstage => 'Unstage';

  @override
  String get stageAll => 'Stage all';

  @override
  String get unstageAll => 'Unstage all';

  @override
  String get stagedChanges => 'Staged changes';

  @override
  String get notGitRepo => 'Not a git repository';

  @override
  String get changesUnsupportedBackend =>
      'This server is too old for the Changes panel. Update the backend and restart the app.';

  @override
  String get gitUnsupportedBackend =>
      'This server is too old for the Git panel. Update the backend and restart the app.';

  @override
  String get gitCommitAllConfirm =>
      'There are no staged changes. Stage all changes and commit?';

  @override
  String get discard => 'Discard';

  @override
  String get discardAll => 'Discard all';

  @override
  String discardFileConfirm(String path) {
    return 'Discard all changes to $path? This cannot be undone.';
  }

  @override
  String discardUntrackedConfirm(String path) {
    return 'Permanently delete $path? This cannot be undone.';
  }

  @override
  String discardAllConfirm(int count) {
    return 'Discard all $count changed files? This cannot be undone.';
  }

  @override
  String get history => 'History';

  @override
  String get noCommits => 'No commits yet';

  @override
  String get mergeRequests => 'Merge requests';

  @override
  String get noMergeRequests => 'No open merge requests';

  @override
  String get pullRequests => 'Pull requests';

  @override
  String get noPullRequests => 'No open pull requests';

  @override
  String get issues => 'Issues';

  @override
  String get noIssues => 'No open issues';

  @override
  String get reviewNoRemote => 'This repository has no GitHub or GitLab remote';

  @override
  String get noDiffAvailable => 'No diff preview available';

  @override
  String get openFile => 'Open file';

  @override
  String get copySha => 'Copy commit SHA';

  @override
  String get createBranch => 'Create branch';

  @override
  String get branchName => 'Branch name';

  @override
  String get baseBranchOptional => 'Base branch (optional)';

  @override
  String get worktreeBranchLocked =>
      'This thread is on a worktree, so the main checkout cannot be switched';

  @override
  String get git => 'Git';

  @override
  String get gitConnections => 'Connections';

  @override
  String get gitlab => 'GitLab';

  @override
  String get github => 'GitHub';

  @override
  String get comingSoon => 'Coming soon';

  @override
  String get connect => 'Connect';

  @override
  String get disconnect => 'Disconnect';

  @override
  String get notConnected => 'Not connected';

  @override
  String connectedAs(String account) {
    return 'Connected as $account';
  }

  @override
  String get token => 'Token';

  @override
  String get hostname => 'Hostname';

  @override
  String get gitlabComHint => 'gitlab.com';

  @override
  String gitlabConnectFailed(String error) {
    return 'GitLab connect failed: $error';
  }

  @override
  String gitlabDisconnectFailed(String error) {
    return 'GitLab disconnect failed: $error';
  }

  @override
  String get loading => 'Loading…';

  @override
  String get gitlabNotInstalled => 'GitLab CLI (glab) is not installed';

  @override
  String get gitlabConnectHint =>
      'Run glab auth login in your terminal, then tap Connect.';

  @override
  String get githubNotInstalled => 'GitHub CLI (gh) is not installed';

  @override
  String get githubConnectHint =>
      'Run gh auth login in your terminal, then tap Connect.';

  @override
  String githubConnectFailed(String error) {
    return 'GitHub connect failed: $error';
  }

  @override
  String githubDisconnectFailed(String error) {
    return 'GitHub disconnect failed: $error';
  }

  @override
  String get none => 'None';

  @override
  String get createAndSwitchBranch => 'Create and switch';

  @override
  String get send => 'Send';

  @override
  String get next => 'Next';

  @override
  String get previous => 'Previous';

  @override
  String get stopGenerating => 'Stop generating';

  @override
  String get notifications => 'Notifications';

  @override
  String get completionNotifications => 'Notify on thread events';

  @override
  String get completionNotificationsDescription =>
      'Show a notification when a run finishes, fails, stops, or needs your input.';

  @override
  String get pushNotifications => 'Background notifications';

  @override
  String get pushNotificationsDescription =>
      'Deliver notifications to this device even when the app is closed.';

  @override
  String get pushNotificationsUnsupported =>
      'Background push is not supported by this browser or server.';

  @override
  String get notificationPermissionDenied =>
      'Notifications are blocked. Allow them in your browser or system settings to enable them.';

  @override
  String get notificationPermissionRequest =>
      'Notifications are on but need your permission to appear.';

  @override
  String get notificationPermissionAllow => 'Allow';

  @override
  String get sendTestNotification => 'Send test notification';

  @override
  String get testNotificationSent => 'Test notification sent.';

  @override
  String get multipleWindows => 'Multiple windows';

  @override
  String get multipleWindowsDescription =>
      'Launching Devinorium again opens a new window instead of focusing the existing one. All windows share the bundled server.';

  @override
  String get testNotificationFailed =>
      'No push subscription accepted the test notification.';

  @override
  String get notificationChannelRuns => 'Thread runs';

  @override
  String get notificationChannelAlerts => 'Attention requests';

  @override
  String get threadCompletedTitle => 'Thread completed';

  @override
  String threadCompletedBody(String title) {
    return '$title has finished running.';
  }

  @override
  String get threadFailedTitle => 'Thread failed';

  @override
  String threadFailedBody(String title) {
    return '$title encountered an error.';
  }

  @override
  String get threadStoppedTitle => 'Thread stopped';

  @override
  String threadStoppedBody(String title) {
    return '$title was stopped.';
  }

  @override
  String get threadNeedsPermissionTitle => 'Approval needed';

  @override
  String threadNeedsPermissionBody(String title) {
    return '$title is waiting for a permission decision.';
  }

  @override
  String get threadAskTitle => 'Question from agent';

  @override
  String threadAskBody(String title) {
    return '$title is waiting for answers.';
  }

  @override
  String get copy => 'Copy';

  @override
  String get copied => 'Copied';

  @override
  String get copiedToClipboard => 'Copied to clipboard';

  @override
  String get mergeRequest => 'Merge request';

  @override
  String get linkMergeRequest => 'Link merge request';

  @override
  String get unlinkMergeRequest => 'Unlink merge request';

  @override
  String get share => 'Share';

  @override
  String get copyShareLink => 'Copy share link';

  @override
  String get stopSharing => 'Stop sharing';

  @override
  String get shareStopped => 'Sharing stopped';

  @override
  String get shareLinkCopied => 'Share link copied to clipboard';

  @override
  String get mergeRequestUrlHint =>
      'GitLab merge request or GitHub pull request URL';

  @override
  String get invalidMergeRequestUrl =>
      'Enter a valid GitLab or GitHub merge request URL';

  @override
  String get overview => 'Overview';

  @override
  String get changes => 'Changes';

  @override
  String get comments => 'Comments';

  @override
  String get pipelines => 'Pipelines';

  @override
  String get noDescription => 'No description provided.';

  @override
  String get noChanges => 'No changed files.';

  @override
  String changesFileCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count files',
      one: '1 file',
    );
    return '$_temp0';
  }

  @override
  String get noComments => 'No comments yet.';

  @override
  String get noPipelines => 'No pipelines yet.';

  @override
  String get noJobs => 'No jobs yet.';

  @override
  String get noJobLog => 'No log output yet.';

  @override
  String get jobLogLive => 'LIVE';

  @override
  String get diffImageBefore => 'Before';

  @override
  String get diffImageAfter => 'After';

  @override
  String get diffImageUnavailable => 'Image could not be loaded.';

  @override
  String get openInBrowser => 'Open in browser';

  @override
  String openInEditor(String editor) {
    return 'Open in $editor';
  }

  @override
  String get openInMenu => 'Open in…';

  @override
  String openInFailed(String editor) {
    return 'Could not open in $editor';
  }

  @override
  String get openLink => 'Open link';

  @override
  String get copyLink => 'Copy link';

  @override
  String get linkToThread => 'Link to thread';

  @override
  String get unlinkFromThread => 'Unlink from thread';

  @override
  String get draft => 'Draft';

  @override
  String get retry => 'Retry';

  @override
  String get mergeMergeRequestConfirm =>
      'Merge this merge request? This cannot be undone.';

  @override
  String get closeMergeRequestConfirm =>
      'Close this merge request without merging?';

  @override
  String get merge => 'Merge';

  @override
  String get mergeWhenPipelineSucceeds => 'Merge when pipeline succeeds';

  @override
  String get cancelAutoMerge => 'Cancel auto merge';

  @override
  String get cancelPipeline => 'Cancel pipeline';

  @override
  String get closeMergeRequest => 'Close merge request';

  @override
  String get reopenMergeRequest => 'Reopen merge request';

  @override
  String get mergeRequestDraftBlocked =>
      'Mark the merge request ready before merging.';

  @override
  String get mergeRequestConflictsBlocked =>
      'Resolve the conflicts before merging.';

  @override
  String get mergeRequestAutoMergeSet =>
      'This merge request will merge once the pipeline succeeds.';

  @override
  String get mergeRequestWorking => 'Working...';

  @override
  String get issue => 'Issue';

  @override
  String get issueOpen => 'Open';

  @override
  String get issueClosed => 'Closed';

  @override
  String get issueLabels => 'Labels';

  @override
  String get issueNoDescription => 'No description provided.';

  @override
  String get issueComments => 'Comments';

  @override
  String get issueLoadFailed => 'Failed to load issue';

  @override
  String get issueOpenInBrowser => 'Open in browser';

  @override
  String get closeIssueConfirm => 'Close this issue? You can reopen it later.';

  @override
  String get closeIssue => 'Close issue';

  @override
  String get reopenIssue => 'Reopen issue';

  @override
  String get working => 'Working...';

  @override
  String get cloneRoot => 'Clone root';

  @override
  String get cloneRootDescription =>
      'Directory where cloned repositories are placed.';

  @override
  String get cloneRootNotSet => 'Not set yet';

  @override
  String get cloneRootSave => 'Save';

  @override
  String get cloneRootBrowse => 'Browse...';

  @override
  String get cloneRootOnlyOwner => 'Only the owner can change the clone root.';

  @override
  String get worktreeRoot => 'Worktree root';

  @override
  String get worktreeRootDescription =>
      'Parent directory where worktrees are created. Defaults to the home directory.';

  @override
  String get worktreeRootNotSet => 'Not set yet';

  @override
  String get worktreeRootSave => 'Save';

  @override
  String get worktreeRootBrowse => 'Browse...';

  @override
  String get worktreeRootOnlyOwner =>
      'Only the owner can change the worktree root.';

  @override
  String get projectRoot => 'Project root';

  @override
  String get projectRootDescription =>
      'Parent directory where new project folders are created. Defaults to the home directory.';

  @override
  String get projectRootNotSet => 'Not set yet';

  @override
  String get projectRootSave => 'Save';

  @override
  String get projectRootBrowse => 'Browse...';

  @override
  String get projectRootOnlyOwner =>
      'Only the owner can change the project root.';

  @override
  String get directories => 'Directories';

  @override
  String get workspace => 'Workspace';

  @override
  String get workspaceDescription =>
      'Directories, Git connections, and people for this server.';

  @override
  String get extensions => 'Extensions';

  @override
  String get extensionsDescription => 'MCP servers, plugins, and voice input.';

  @override
  String get appearance => 'Appearance';

  @override
  String get settingsDefaults => 'Defaults';

  @override
  String get settingsYou => 'You';

  @override
  String get settingsWork => 'Work';

  @override
  String get settingsSystem => 'System';

  @override
  String get search => 'Search';

  @override
  String get searchHint => 'Search threads...';

  @override
  String get searchKeyboardShortcut => '⌘K';

  @override
  String get searchKeyboardShortcutNonMac => 'Ctrl+H';

  @override
  String get noSearchResults => 'No threads found.';

  @override
  String get statusFilterAll => 'All';

  @override
  String get threadStatusWorking => 'Working';

  @override
  String get threadStatusDone => 'Done';

  @override
  String get threadStatusFailed => 'Failed';

  @override
  String get threadStatusApproval => 'Approval';

  @override
  String get threadStatusInput => 'Awaiting Input';

  @override
  String get threadSectionNeedsReview => 'Needs review';

  @override
  String get threadSectionRecent => 'Recent';

  @override
  String get threadBranchUnassigned => 'Unassigned';

  @override
  String showMoreThreads(int count) {
    return 'Show $count more';
  }

  @override
  String get loadMore => 'Load more';

  @override
  String get servers => 'Servers';

  @override
  String get manageServers => 'Manage servers';

  @override
  String get switchServer => 'Switch server';

  @override
  String get noServersConfigured => 'No servers configured.';

  @override
  String get serverSwitchNotAvailableWeb =>
      'Server switching is not available in the web build.';

  @override
  String get thisDevice => 'This device';

  @override
  String get bundledServer => 'Bundled server';

  @override
  String get web => 'web';

  @override
  String get addServer => 'Add server';

  @override
  String get addServerFromSettingsPrompt =>
      'No server configured.\nAdd a server in Settings to get started.';

  @override
  String get serverUnreachableTitle => 'Can\'t reach the server';

  @override
  String serverUnreachableDetail(String server) {
    return 'Could not reach $server. Check that the server is running and the network is up. It keeps retrying in the background.';
  }

  @override
  String get switchServerLabel => 'Switch';

  @override
  String deleteServerConfirm(String name) {
    return 'Remove \"$name\" from Devinorium? This will delete the saved connection.';
  }

  @override
  String get federationNodes => 'Machines';

  @override
  String get federationNodesHint =>
      'Machines paired with this server. Projects created on a machine use it for agents, files, Git, and terminals.';

  @override
  String get noNodesRegistered => 'No machines paired yet.';

  @override
  String get nodeOnline => 'online';

  @override
  String get nodeOffline => 'offline';

  @override
  String get nodeOfflineHint =>
      'Check that the machine is awake and Devinorium is running.';

  @override
  String get nodeUpdateRecommended =>
      'Update recommended: this machine runs a different version.';

  @override
  String get updateNode => 'Update machine';

  @override
  String updateNodeConfirm(String name) {
    return 'Update \"$name\" and restart Devinorium on it? Agents running there will stop.';
  }

  @override
  String nodeUpdateRestarting(String name, String version) {
    return '$name is restarting into version $version';
  }

  @override
  String get removeNode => 'Remove machine';

  @override
  String removeNodeConfirm(String name) {
    return 'Remove \"$name\"? Projects on this machine will stop working until it is paired again.';
  }

  @override
  String get renameNode => 'Rename machine';

  @override
  String get renameNodeHint =>
      'Shown in the machine list so you can tell computers apart.';

  @override
  String get tailscaleDescription =>
      'Access this server from other devices on your Tailnet.';

  @override
  String get tailscaleBundledHint =>
      'Tailscale is not available on the bundled server. Run a standalone server to share it over your Tailnet.';

  @override
  String get tailscaleNotInstalled =>
      'The tailscale CLI is not installed on this server.';

  @override
  String get tailscaleNotConnected =>
      'Tailscale is installed but not connected. Run \"tailscale up\" on the server.';

  @override
  String get tailscaleHttps => 'Tailscale HTTPS';

  @override
  String get tailscaleHttpsHint =>
      'Serve this server as a HTTPS endpoint on your Tailnet. The choice is remembered and re-applied when the server restarts.';

  @override
  String get tailscaleServePort => 'Tailnet HTTPS port';

  @override
  String get tailscaleInvalidPort => 'Enter a port between 1 and 65535.';

  @override
  String get tailscaleOnlyOwner =>
      'Only the owner can change Tailscale settings.';

  @override
  String get tailscaleUnreachable => 'unreachable';

  @override
  String get machines => 'Controlled machines';

  @override
  String get machinesHint =>
      'Machines this server can hand to an agent: VNC for screen control, SSH for a remote shell. Type @ in the composer to reference one.';

  @override
  String get machinesEmpty => 'No machines configured.';

  @override
  String get machineAdd => 'Add machine';

  @override
  String get machineEdit => 'Edit machine';

  @override
  String get machineName => 'Name';

  @override
  String get machineHost => 'Host';

  @override
  String get machineHostHint => '192.168.1.10 or vnc://host';

  @override
  String get machinePort => 'Port';

  @override
  String get machinePassword => 'Password';

  @override
  String get machinePasswordKeep => 'Leave blank to keep the stored password.';

  @override
  String get machinePasswordClear => 'Clear stored password';

  @override
  String get machineHasPassword => 'Password saved';

  @override
  String get machineTest => 'Test connection';

  @override
  String machineTestOk(String name, int width, int height) {
    return 'Connected to $name (${width}x$height)';
  }

  @override
  String machineTestFailed(String error) {
    return 'Connection failed: $error';
  }

  @override
  String machineDeleteConfirm(String name) {
    return 'Delete \"$name\"? Threads can no longer remote-control it.';
  }

  @override
  String get machineKind => 'Scope';

  @override
  String get machineUser => 'Username';

  @override
  String get machineHostSshHint => '192.168.1.10 or ssh://user@host';

  @override
  String get machineSshKey => 'Private key (optional)';

  @override
  String get machineSshKeyKeep => 'Leave blank to keep the stored key.';

  @override
  String get machineSshKeyClear => 'Clear stored key';

  @override
  String get machineHasSshKey => 'Private key saved';

  @override
  String machinePinnedKey(String fp) {
    return 'Pinned host key $fp';
  }

  @override
  String get machineResetFingerprint => 'Reset pinned host key';

  @override
  String machineTestOkSsh(String name) {
    return 'Connected to $name';
  }

  @override
  String get machinePickerHint => 'Select a machine';

  @override
  String get machinePickerEmpty => 'No matching machines.';

  @override
  String get serverUrlWithSchemeHint => 'http://localhost:7878';

  @override
  String get serverUrlMustIncludeScheme =>
      'URL must start with http:// or https://';

  @override
  String get oledTheme => 'OLED';

  @override
  String get fileViewerContent => 'Content';

  @override
  String get fileViewerDiff => 'Diff';

  @override
  String get fileViewerBinaryFile => 'Binary file';

  @override
  String get fileViewerLoadError => 'Failed to load file';

  @override
  String get agentsMode => 'Agents';

  @override
  String get editorMode => 'Editor';

  @override
  String get chat => 'Chat';

  @override
  String get editorSelectFile => 'Select a file from the tree to edit';

  @override
  String get editorUnsavedChanges => 'Unsaved changes';

  @override
  String editorSaveBeforeClose(String name) {
    return 'Save changes to $name?';
  }

  @override
  String get editorReload => 'Reload';

  @override
  String binaryFileNotEditable(String name) {
    return '$name is a binary file and cannot be edited';
  }

  @override
  String get editorDiscard => 'Discard';

  @override
  String diffViewMoreLines(int count) {
    return '… $count more lines not shown';
  }

  @override
  String contentViewMoreLines(int count) {
    return '… $count more lines not shown';
  }

  @override
  String get contentViewShowAll => 'Show all';

  @override
  String get showMore => 'Show more';

  @override
  String get loadingMore => 'Loading more…';

  @override
  String get terminalNoSessions => 'No terminal sessions';

  @override
  String terminalTab(int index) {
    return 'Tab $index';
  }

  @override
  String get terminalNewTab => 'New tab';

  @override
  String get terminalCloseTab => 'Close tab';

  @override
  String get terminalRenameTab => 'Rename tab';

  @override
  String get terminalClose => 'Close terminal';

  @override
  String get terminalLocal => 'Local terminal (Shift+click opens a new tab)';

  @override
  String get terminalRemote => 'Remote terminal (Shift+click opens a new tab)';

  @override
  String get terminalHide => 'Hide terminal';

  @override
  String terminalStartFailed(String error) {
    return 'Failed to start terminal: $error';
  }

  @override
  String get terminalCloseTitle => 'Close terminal?';

  @override
  String get terminalCloseBody =>
      'This terminal has running processes or output. Close it anyway?';

  @override
  String get terminalTabCloseTitle => 'Close tab?';

  @override
  String terminalTabCloseBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'This tab contains $count active terminals. Close it anyway?',
      one: 'This tab contains 1 active terminal. Close it anyway?',
    );
    return '$_temp0';
  }

  @override
  String get planHide => 'Hide plan';

  @override
  String get planShow => 'Show plan';

  @override
  String get planCollapse => 'Collapse plan';

  @override
  String get planExpand => 'Expand plan';

  @override
  String get planTitle => 'Plan';

  @override
  String planProgress(int completed, int total, int percent) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: 'steps',
      one: 'step',
    );
    return '$completed / $total $_temp0 · $percent%';
  }

  @override
  String get composerModeCode => 'Code';

  @override
  String get composerModePlan => 'Plan';

  @override
  String get composerModeAsk => 'Ask';

  @override
  String get terminalLocalOnlyDesktop =>
      'Local terminal is only available on desktop.';

  @override
  String terminalConnectionError(String error) {
    return '[connection error: $error]';
  }

  @override
  String terminalSessionExited(String code) {
    return '[session exited with code $code]';
  }

  @override
  String terminalPtyError(String error) {
    return '[pty error: $error]';
  }

  @override
  String get terminalPtyClosed => '[pty closed]';

  @override
  String terminalProcessExited(String code) {
    return '[process exited with code $code]';
  }

  @override
  String terminalShellStartFailed(String shell, String error) {
    return '[failed to start $shell: $error]';
  }

  @override
  String get usage => 'Usage';

  @override
  String get usageDescription =>
      'Token usage reported by providers, tracked on this server.';

  @override
  String usageLastDays(int count) {
    return 'Last $count days';
  }

  @override
  String get usageTotalTokens => 'Total tokens';

  @override
  String get usageInput => 'Input';

  @override
  String get usageOutput => 'Output';

  @override
  String get usageCached => 'Cached';

  @override
  String get usageReasoning => 'Reasoning';

  @override
  String get usageTurns => 'Turns';

  @override
  String get usageCost => 'Cost';

  @override
  String get usageByDay => 'Usage by day';

  @override
  String get usageByProvider => 'By provider';

  @override
  String get usageByModel => 'By model';

  @override
  String get usageEmpty => 'No usage recorded yet.';

  @override
  String get usageLoadFailed => 'Failed to load usage';

  @override
  String get auditLog => 'Audit log';

  @override
  String get auditLogDescription =>
      'Security-relevant actions recorded by this server, newest first.';

  @override
  String get auditLogEmpty => 'No audit entries yet.';

  @override
  String get auditLogLoadFailed => 'Failed to load the audit log';

  @override
  String get auditLogLoadMore => 'Load more';

  @override
  String get auditLogSystem => 'system';

  @override
  String get devMergeRequestTitle => 'Development merge request';

  @override
  String devMergeRequestBody(String id, String url) {
    return 'You are on a development merge request (#$id). Report issues here:\n\n$url';
  }

  @override
  String devMergeRequestBodyNoUrl(String id) {
    return 'You are on a development merge request (#$id). The merge request URL is not available in this build.';
  }

  @override
  String get devMergeRequestOpen => 'Open';

  @override
  String get devMergeRequestCopy => 'Copy';

  @override
  String get devMergeRequestClose => 'Close';

  @override
  String threadUsage(String input, String output) {
    return '$input in · $output out';
  }

  @override
  String get resetContext => 'Reset context';

  @override
  String get resetContextTooltip =>
      'Drop the provider session and start fresh. History stays visible but is no longer sent to the model.';

  @override
  String get editorUnsavedSwitchProjects =>
      'Editor has unsaved changes. Save or discard them before switching projects.';

  @override
  String get editorUnsavedNewProject =>
      'Editor has unsaved changes. Save or discard them before creating a new project.';

  @override
  String get editorUnsavedDeleteProject =>
      'Editor has unsaved changes. Save or discard them before deleting this project.';

  @override
  String get editorUnsavedSignOut =>
      'Editor has unsaved changes. Save or discard them before signing out.';

  @override
  String get editorUnsavedRemoveServer =>
      'Editor has unsaved changes. Save or discard them before removing this server.';

  @override
  String get editorUnsavedSwitch =>
      'Editor has unsaved changes. Save or discard them before switching.';

  @override
  String get projectNotFoundAfterClone => 'Project not found after clone.';

  @override
  String get threadTitleFallback => 'Thread';

  @override
  String get webSocketClosed => 'WebSocket closed';

  @override
  String get mcpServers => 'MCP servers';

  @override
  String get plugins => 'Plugins';

  @override
  String get pluginsHint =>
      'Plugins bundle skills, slash commands, MCP servers, and shell hooks. Install from a git URL or a local directory. Plugins run shell commands on this server, so only install sources you trust.';

  @override
  String get pluginsEmpty => 'No plugins installed.';

  @override
  String get pluginInstallField => 'Git URL or local directory';

  @override
  String get install => 'Install';

  @override
  String get uninstall => 'Uninstall';

  @override
  String get pluginUpdate => 'Update';

  @override
  String pluginUninstallConfirm(String name) {
    return 'Uninstall \"$name\"? Its skills, commands, MCP servers, and hooks will stop working.';
  }

  @override
  String pluginSkills(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count skills',
      one: '1 skill',
    );
    return '$_temp0';
  }

  @override
  String pluginCommands(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count commands',
      one: '1 command',
    );
    return '$_temp0';
  }

  @override
  String pluginMcpServers(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count MCP servers',
      one: '1 MCP server',
    );
    return '$_temp0';
  }

  @override
  String pluginHooks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count hooks',
      one: '1 hook',
    );
    return '$_temp0';
  }

  @override
  String get mcpServersHint =>
      'Tool servers agents connect to when a run starts. stdio runs a command; HTTP and SSE connect to a URL. Enabled servers apply to every provider.';

  @override
  String get mcpServersEmpty => 'No MCP servers configured.';

  @override
  String get mcpServerAdd => 'Add server';

  @override
  String get mcpServerEdit => 'Edit server';

  @override
  String mcpServerDeleteConfirm(String name) {
    return 'Delete \"$name\"? Agents will no longer connect to it.';
  }

  @override
  String get mcpServerName => 'Name';

  @override
  String get mcpServerNameInvalid =>
      'Use 1-64 letters, digits, -, _ or ., starting with a letter or digit';

  @override
  String get mcpServerNameTaken => 'A server with this name already exists';

  @override
  String get mcpServerCommand => 'Command';

  @override
  String get mcpServerArgs => 'Arguments';

  @override
  String get mcpServerArgsHint => 'One argument per line';

  @override
  String get mcpServerEnv => 'Environment';

  @override
  String get mcpServerUrl => 'URL';

  @override
  String get mcpServerUrlInvalid => 'URL must start with http:// or https://';

  @override
  String get mcpServerHeaders => 'Headers';

  @override
  String get mcpServerPairsHint => 'One KEY=VALUE pair per line';

  @override
  String get mcpServerEnabled => 'Enabled';

  @override
  String get mcpServerDisabled => 'Disabled';

  @override
  String get mcpBundleInstall => 'Install .mcpb';

  @override
  String mcpBundlePickFailed(String error) {
    return 'Couldn\'t read the bundle: $error';
  }

  @override
  String get mcpBundleWarnings => 'Warnings';

  @override
  String get mcpBundleConfig => 'Configuration';

  @override
  String get mcpBundleMultipleHint => 'One value per line';

  @override
  String get mcpBundleNumberInvalid => 'Enter a number';

  @override
  String get mcpBundleInstallAction => 'Install';

  @override
  String get skillPickerHint => 'Select a skill';

  @override
  String get skillsEmpty => 'No skills found for this thread.';

  @override
  String get skillPickerEmpty => 'No matching skills.';

  @override
  String get pairNode => 'Pair machine';

  @override
  String get pairNodeTitle => 'Pair machine';

  @override
  String get pairNodeHint =>
      'Select a nearby machine and enter the pairing code shown on it.';

  @override
  String get nodeUrl => 'Machine URL';

  @override
  String get pairingCode => 'Pairing code';

  @override
  String get nodeNameOptional => 'Name (optional)';

  @override
  String get pair => 'Pair';

  @override
  String get nodePairFieldsRequired =>
      'Choose a machine and enter its pairing code.';

  @override
  String get machinesNearby => 'Machines nearby';

  @override
  String get scanPairingQrCode => 'Scan pairing QR code';

  @override
  String get invalidPairingQrCode =>
      'This QR code is not a Devinorium pairing code';

  @override
  String get pairingCameraUnavailable =>
      'The camera is unavailable. Check camera permission, then try again.';

  @override
  String get scanningMachines => 'Looking for machines...';

  @override
  String get noMachinesFound => 'No unpaired machines found nearby.';

  @override
  String get machineAlreadyPaired => 'Already paired';

  @override
  String get advancedPairing => 'Manual pairing';

  @override
  String get machineDiscoveryFailed => 'Machine discovery failed.';

  @override
  String get projectTargetMachine => 'Machine';

  @override
  String get thisServer => 'This server';

  @override
  String createProjectDestinationNode(Object name, Object node) {
    return 'Will be created under ~/.devinorium/projects/$name on $node';
  }

  @override
  String get browser => 'Browser';

  @override
  String get browserEmpty =>
      'Open any website here. Agents can open or close tabs, but they cannot read what is on the page.';

  @override
  String get browserHide => 'Hide browser';

  @override
  String get browserNewTab => 'New Tab';

  @override
  String get browserAddTab => 'New tab';

  @override
  String get browserCloseTab => 'Close tab';

  @override
  String get browserBack => 'Back';

  @override
  String get browserForward => 'Forward';

  @override
  String get browserReload => 'Reload';

  @override
  String get browserStop => 'Stop loading';

  @override
  String get browserAddressHint => 'Search or enter address';

  @override
  String get browserOpenExternal => 'Open in system browser';

  @override
  String get browserUnavailable =>
      'The native browser is not available on this device.';

  @override
  String get browserConnectionFailed =>
      'Could not connect to browser synchronization.';

  @override
  String get panelLayout => 'Panel layout';

  @override
  String get panelLayoutHint =>
      'Layouts stay on this device. They are not synced.';

  @override
  String get threadsPanel => 'Threads';

  @override
  String get agentPanel => 'Agent';

  @override
  String get floatPanel => 'Float';

  @override
  String get dockPanel => 'Dock';

  @override
  String get resetLayout => 'Reset layout';

  @override
  String get saveLayout => 'Save layout';

  @override
  String get savedLayouts => 'Saved layouts';

  @override
  String get noSavedLayouts => 'No saved layouts yet.';

  @override
  String get layoutName => 'Layout name';

  @override
  String get loadLayout => 'Load';

  @override
  String get emptyPanels => 'Every panel is hidden.';

  @override
  String get providerIcon => 'Icon';

  @override
  String get providerIconDriver => 'Driver default';

  @override
  String get providerIconRobot => 'Robot';

  @override
  String get providerIconTerminal => 'Terminal';

  @override
  String get providerIconCode => 'Code';

  @override
  String get providerIconBolt => 'Bolt';

  @override
  String get providerIconCloud => 'Cloud';

  @override
  String get providerAccentColor => 'Accent color';

  @override
  String get providerColorDefault => 'Default';

  @override
  String get providerColorBlue => 'Blue';

  @override
  String get providerColorGreen => 'Green';

  @override
  String get providerColorOrange => 'Orange';

  @override
  String get providerColorPurple => 'Purple';

  @override
  String get providerColorRed => 'Red';

  @override
  String get modelFamily => 'Family';

  @override
  String get defaultReasoningEffort => 'Default reasoning effort';

  @override
  String get supportedReasoningEfforts => 'Supported reasoning efforts';

  @override
  String get commaSeparatedHint => 'Separate values with commas';

  @override
  String get speechDictation => 'Voice input';

  @override
  String get startDictation => 'Start voice input';

  @override
  String get stopDictation => 'Stop and transcribe';

  @override
  String get cancelDictation => 'Cancel voice input';

  @override
  String get preparingVoiceInput => 'Preparing voice input';

  @override
  String get dictating => 'Recording';

  @override
  String get transcribing => 'Transcribing';

  @override
  String get cleaningUpTranscript => 'Cleaning up transcript';

  @override
  String get downloadSpeechModelTitle => 'Download a speech model';

  @override
  String get downloadSpeechModelBody =>
      'Voice input runs on the server. Download a model once before dictating.';

  @override
  String get noSpeechModelInstalled =>
      'No speech model is installed on the server.';

  @override
  String get speechModel => 'Speech model';

  @override
  String get speechModelSettingsDescription =>
      'Choose the server-side model and transcription behavior used for voice input.';

  @override
  String get download => 'Download';

  @override
  String get downloading => 'Downloading';

  @override
  String get verifyingDownload => 'Verifying download';

  @override
  String get installed => 'Installed';

  @override
  String get select => 'Select';

  @override
  String get speechLanguage => 'Dictation language';

  @override
  String get speechLanguageAuto => 'Automatic';

  @override
  String get removeFillerWords => 'Remove filler words';

  @override
  String get removeFillerWordsHint =>
      'Remove hesitation sounds such as um and uh from final transcripts.';

  @override
  String get customVocabulary => 'Custom vocabulary';

  @override
  String get customVocabularyHint =>
      'Comma-separated names and terms the transcription model should recognize.';

  @override
  String get cleanupTranscriptsWithAi => 'Clean up transcripts with AI';

  @override
  String get cleanupTranscriptsWithAiHint =>
      'Uses your configured agent to fix punctuation and obvious recognition errors before insertion.';

  @override
  String get microphonePermissionRequired =>
      'Microphone access is required for voice input.';

  @override
  String get anotherVoiceRecordingActive =>
      'Another voice recording is already active.';

  @override
  String get noSpeechRecognized => 'No speech was recognized.';

  @override
  String get draftChangedWhileDictating =>
      'The draft changed while voice input was running. The transcript was not added.';

  @override
  String get couldNotTranscribe => 'Could not transcribe this recording.';

  @override
  String modelSizeGigabytes(Object size) {
    return '$size GB';
  }

  @override
  String get speechModelDownloadedAutomaticallySelected =>
      'The first downloaded model is selected automatically.';

  @override
  String get speechLanguages => 'Languages';

  @override
  String get speechStreaming => 'Streaming';

  @override
  String get speechBatch => 'Batch transcription';

  @override
  String get setupTitle => 'Set up Devinorium';

  @override
  String get setupAccountTitle => 'Create the owner account';

  @override
  String get setupAccountBody =>
      'This account controls the server. Choose a username and password.';

  @override
  String get setupNetworkTitle => 'Server settings';

  @override
  String get setupNetworkBody =>
      'The defaults are ready for most installs. Change them only if this server needs different network settings.';

  @override
  String get setupLegacyDetected =>
      'Legacy server settings were found and imported.';

  @override
  String setupLegacyDatabaseCopied(String path) {
    return 'Your existing database was imported from $path.';
  }

  @override
  String get setupHost => 'Listen address';

  @override
  String get setupPort => 'Port';

  @override
  String get setupSecureCookie => 'Use secure cookies';

  @override
  String get setupTrustProxy => 'Trust reverse proxy headers';

  @override
  String get setupAllowedOrigin => 'Allowed browser origin';

  @override
  String get setupPushContact => 'Push notification contact';

  @override
  String get setupAdvanced => 'Advanced settings';

  @override
  String get setupCreateAccountAndContinue => 'Create account and continue';

  @override
  String get setupFinish => 'Finish setup';

  @override
  String get setupRestartRequired =>
      'Setup is complete. Restart the server for the new network settings to take effect.';

  @override
  String get setupInvalidPort => 'Enter a port from 1 to 65535.';

  @override
  String get serverConfiguration => 'Server configuration';

  @override
  String get serverConfigHint =>
      'Network settings for this server. Host and port changes apply after restart.';

  @override
  String get serverConfigSaved => 'Server settings saved.';

  @override
  String get serverConfigSavedRestart =>
      'Server settings saved. Restart the server for network changes to take effect.';

  @override
  String get delegatedThread => 'Delegated task';

  @override
  String get setupMaxBodyBytes => 'Maximum request body bytes';

  @override
  String get setupInvalidMaxBodyBytes =>
      'Enter a size from 1048576 to 1073741824 bytes.';

  @override
  String get localWebuiTitle => 'Web UI';

  @override
  String get localWebuiHint =>
      'Let browsers on your network use this device\'s bundled server while the app is running. Traffic is not encrypted, so enable it only on trusted networks. It does not replace a standalone server.';

  @override
  String get localWebuiEnable => 'Enable web UI';

  @override
  String get localWebuiPort => 'Web UI port';

  @override
  String get localWebuiPasswordNeeded =>
      'Set a password and enable two-factor authentication before enabling the web UI.';

  @override
  String localWebuiRunningAt(int port) {
    return 'Browsers can sign in at http://<this-device-ip>:$port while this app is running.';
  }

  @override
  String get computerUseTitle => 'Computer use';

  @override
  String get computerUseHint =>
      'Let agents see and control the desktop on the machine running each thread. Only one thread can control a machine at a time.';

  @override
  String get computerUseEnabled => 'Allow agents to control desktops';

  @override
  String get machineSharingTitle => 'This computer';

  @override
  String get machineSharingHint =>
      'Let another Devinorium server use this computer to run agents. After pairing, the server does not need direct network access to this computer.';

  @override
  String get machineSharingEnable => 'Let this computer run agents';

  @override
  String get machineSharingStartup => 'Start machine sharing when I sign in';

  @override
  String get machineSharingRepair => 'Repair';

  @override
  String get machineSharingLogs => 'Sharing logs';

  @override
  String get setPassword => 'Set password';

  @override
  String get apply => 'Apply';

  @override
  String get machinePairingReady =>
      'Enter this code on the server that should use this computer.';

  @override
  String get machinePairingNewCode => 'New code';

  @override
  String get machinePairingShowCode => 'Show pairing code';

  @override
  String get machineSharingReadyToPair => 'Ready to pair';

  @override
  String get stop => 'Stop';

  @override
  String get sshSetupTitle => 'Set up with SSH';

  @override
  String get sshSetupHint =>
      'Install or update Devinorium on a Linux or Mac you control, then pair it here.';

  @override
  String get sshHost => 'Machine address';

  @override
  String get sshUsername => 'Username';

  @override
  String get sshPassword => 'Password';

  @override
  String get sshPrivateKey => 'Private key (optional)';

  @override
  String get sshCheckMachine => 'Check machine';

  @override
  String get sshFingerprintHelp =>
      'Confirm this host key belongs to the machine, then install and pair.';

  @override
  String get sshInstallPair => 'Install and pair';

  @override
  String get thisComputer => 'This computer';

  @override
  String get threadMachine => 'Machine';

  @override
  String get threadMachineLocked =>
      'Machine cannot be changed after the conversation starts';

  @override
  String get machineOffline => 'Offline';

  @override
  String get worktreeCleanupTitle => 'Worktree cleanup';

  @override
  String get worktreeCleanupDescription =>
      'Automatically remove unused managed worktrees. Conversations and branches are kept, and a removed worktree is recreated when you continue the thread.';

  @override
  String get worktreeCleanupMerge =>
      'Remove worktrees after their merge request is merged';

  @override
  String get worktreeCleanupMergeDays => 'Days after merge';

  @override
  String get worktreeCleanupIdle => 'Remove worktrees after inactivity';

  @override
  String get worktreeCleanupIdleDays => 'Idle days';

  @override
  String get worktreeCleanupDisk => 'Remove worktrees when disk space is low';

  @override
  String get worktreeCleanupDiskThreshold => 'Start cleanup at percent full';

  @override
  String get worktreeCleanupDiskTarget => 'Stop cleanup at percent full';

  @override
  String get worktreeCleanupInvalid =>
      'Enter valid cleanup values. The disk target must be below the threshold.';

  @override
  String get worktreeRemoved => 'Worktree removed';

  @override
  String get worktreeDirtyWarning => 'Worktree has uncommitted changes';

  @override
  String get worktreeUnpushedWarning => 'Worktree has unpushed commits';

  @override
  String get deleteWorktree => 'Delete worktree';

  @override
  String get deleteWorktreeConfirm =>
      'Delete this worktree? The conversation and branch stay intact, and the worktree is recreated when you continue the thread.';

  @override
  String get deleteWorktreeUnsafeConfirm =>
      'This worktree has unsaved or unpushed work. Delete it anyway?';

  @override
  String get isolatedWorkspaces => 'Isolated workspaces';

  @override
  String get isolatedWorkspacesDescription =>
      'Each new thread can get a private Linux container with its own screen.';

  @override
  String get isolationThisMachine => 'This machine';

  @override
  String get isolationIsolated => 'Isolated';

  @override
  String get isolationNeedsLinux => 'Needs a Linux machine with Incus.';

  @override
  String get isolationPinnedMachine =>
      'Containers run on the Linux machine the thread is pinned to.';

  @override
  String get isolationCannotRun =>
      'This machine cannot run isolated workspaces.';

  @override
  String get isolationStartNewThread =>
      'Start a new thread on a Linux machine.';

  @override
  String get screenFailed => 'This part of the screen failed to load';
}
