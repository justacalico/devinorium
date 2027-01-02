// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String get appTitle => 'Devinorium';

  @override
  String get about => '关于';

  @override
  String get aboutDescription => '让智能体伴你同行';

  @override
  String get aboutVersion => '版本';

  @override
  String get aboutLicense => '许可证';

  @override
  String get aboutSourceCode => '源代码';

  @override
  String get aboutSupport => '支持';

  @override
  String get aboutPrivacyPolicy => '隐私政策';

  @override
  String aboutOpenLinkFailed(String url) {
    return '无法打开 $url';
  }

  @override
  String get aboutReleases => '发布';

  @override
  String appUpdateAvailable(String version) {
    return '可用更新：$version';
  }

  @override
  String get connectionFailed => '连接失败';

  @override
  String get importFailed => '导入失败';

  @override
  String get totpPrompt => '输入你的 6 位 TOTP 验证码。';

  @override
  String get selectProjectFirst => '请先选择项目';

  @override
  String get newThread => '新会话';

  @override
  String invalidPermissionRequest(String error) {
    return '无效的权限请求：$error';
  }

  @override
  String get failedToDecodePermissionRequest => '无法解码权限请求';

  @override
  String get invalidAskRequest => '无效的询问请求';

  @override
  String get failedToDecodeAskRequest => '无法解码询问请求';

  @override
  String get serverUrlNotConfigured => '未配置服务器 URL';

  @override
  String get authenticationTokenNotSet => '未设置认证令牌';

  @override
  String httpErrorStatus(int statusCode) {
    return 'HTTP $statusCode';
  }

  @override
  String httpErrorWithText(int statusCode, String text) {
    return 'HTTP $statusCode：$text';
  }

  @override
  String get unexpectedResponseShape => '意外的响应格式';

  @override
  String get expectedAList => '应为列表';

  @override
  String get requestTimedOut => '请求超时';

  @override
  String get sseOnlySupportedOnWeb => 'SSE 流式仅支持网页端';

  @override
  String get noResponseBody => '无响应体';

  @override
  String get unexpectedStreamChunkType => '意外的流块类型';

  @override
  String genericRequestError(String error) {
    return '$error';
  }

  @override
  String get signInToYourAccount => '登录您的账户';

  @override
  String get totpCode => 'TOTP 验证码';

  @override
  String get totpHint => '000000';

  @override
  String get recoverOwnerAccess => '恢复所有者访问权限';

  @override
  String get ownerRecoveryCode => '所有者恢复代码';

  @override
  String get ownerRecoveryCodeHelp => '读取服务器数据目录中的 owner-recovery-code 文件。';

  @override
  String get resetPasswordAndSignIn => '重置密码并登录';

  @override
  String get backToSignIn => '返回登录';

  @override
  String get atLeast12Characters => '至少 12 个字符';

  @override
  String get createUser => '创建用户';

  @override
  String get cancel => '取消';

  @override
  String get create => '创建';

  @override
  String get delete => '删除';

  @override
  String get ok => '确定';

  @override
  String get back => '返回';

  @override
  String get close => '关闭';

  @override
  String get windowClose => '关闭';

  @override
  String get windowMinimize => '最小化';

  @override
  String get windowZoom => '缩放';

  @override
  String get clear => '清除';

  @override
  String get required => '必填';

  @override
  String get invalidNumber => '必须是有效数字';

  @override
  String get otherOption => '其他（输入自定义）';

  @override
  String get otherHint => '输入你的答案';

  @override
  String get username => '用户名';

  @override
  String get password => '密码';

  @override
  String get changePassword => '修改密码';

  @override
  String get currentPassword => '当前密码';

  @override
  String get newPassword => '新密码';

  @override
  String get confirmNewPassword => '确认新密码';

  @override
  String get passwordsDoNotMatch => '两次输入的密码不一致';

  @override
  String get resetPassword => '重置密码';

  @override
  String resetPasswordHint(String name) {
    return '为 \"$name\" 设置新密码，其所有会话将失效。';
  }

  @override
  String get test => '测试';

  @override
  String get error => '错误';

  @override
  String get on => '开';

  @override
  String get off => '关';

  @override
  String get enabled => '已启用';

  @override
  String get disabled => '已禁用';

  @override
  String get light => '浅色';

  @override
  String get dark => '深色';

  @override
  String get system => '系统';

  @override
  String get save => '保存';

  @override
  String get signIn => '登录';

  @override
  String get signOut => '退出';

  @override
  String get settings => '设置';

  @override
  String get account => '账户';

  @override
  String get providers => '提供商';

  @override
  String get provider => '提供商';

  @override
  String get providersDescription => '管理此服务器上可用的编程代理。';

  @override
  String get noProvidersConfigured => '尚未配置提供商';

  @override
  String get noProvidersDescription => '添加提供商实例后即可使用其他编程代理。';

  @override
  String get personalization => '个性化';

  @override
  String get manage => '管理';

  @override
  String get projects => '项目';

  @override
  String get threads => '会话';

  @override
  String get groups => '分组';

  @override
  String get groupFilterAll => '全部';

  @override
  String get groupFilterUncategorized => '未分组';

  @override
  String get newGroup => '新建分组';

  @override
  String get manageGroups => '管理分组';

  @override
  String get groupNameHint => '分组名称';

  @override
  String get renameGroup => '重命名分组';

  @override
  String get deleteGroup => '删除分组';

  @override
  String deleteGroupConfirm(String name) {
    return '删除分组“$name”？其中的项目会保留在列表中，但不再属于任何分组。';
  }

  @override
  String get noGroup => '无分组';

  @override
  String get groupEmpty => '此分组中没有项目';

  @override
  String get uncategorizedEmpty => '没有未分组的项目';

  @override
  String get projectGroupMenu => '分组';

  @override
  String groupProjectsCount(int count) {
    return '$count 个项目';
  }

  @override
  String get language => '语言';

  @override
  String get theme => '主题';

  @override
  String get root => '根';

  @override
  String get home => '主页';

  @override
  String get up => '上级';

  @override
  String get newProject => '新建项目';

  @override
  String get addProject => '添加项目';

  @override
  String get addProjectLocalTitle => '本地文件夹';

  @override
  String get addProjectLocalDescription => '浏览磁盘上的文件夹';

  @override
  String get addProjectCreateTitle => '新建空白项目';

  @override
  String get addProjectCreateDescription => '新建一个空文件夹并添加为项目';

  @override
  String get addProjectCloneDescription => '从远程 URL 克隆';

  @override
  String get createProjectTitle => '创建项目';

  @override
  String createProjectDestination(String path) {
    return '将在 $path 中创建';
  }

  @override
  String get cloneRepo => '克隆存储库';

  @override
  String get cloneRepoDescription => '将远程仓库克隆到配置的克隆根目录';

  @override
  String get cloneRepoUrlLabel => '远程 URL';

  @override
  String get cloneRepoButton => '克隆';

  @override
  String get cloneRepoOpenProject => '打开项目';

  @override
  String get newFolder => '新建文件夹';

  @override
  String get rename => '重命名';

  @override
  String get renameProject => '重命名项目';

  @override
  String get renameThread => '重命名会话';

  @override
  String get pin => '置顶';

  @override
  String get unpin => '取消置顶';

  @override
  String get pinned => '已置顶';

  @override
  String get newName => '新名称';

  @override
  String get options => '选项';

  @override
  String get ownerBadge => '所有者';

  @override
  String get enable2fa => '启用 2FA';

  @override
  String get totpSetupInstructions => '在您的身份验证器应用程序中扫描此密码，然后输入当前代码。';

  @override
  String get verify => '验证';

  @override
  String get name => '名称';

  @override
  String get myProjectHint => '我的项目';

  @override
  String get path => '路径';

  @override
  String get projectPathHint => 'relative/path or /absolute/project/path';

  @override
  String get browseToThisPath => '浏览到此路径';

  @override
  String get selectCurrentFolder => '选择当前文件夹';

  @override
  String get pathTraversalNotAllowed => '不允许路径遍历';

  @override
  String get nameAndPathRequired => '名称和路径必填';

  @override
  String get noSubfoldersHere => '此处无子文件夹';

  @override
  String get permissionRequest => '权限请求';

  @override
  String get askRequest => '智能体问题';

  @override
  String get allowThisAction => '允许此操作？';

  @override
  String get allowOnce => '允许一次';

  @override
  String get allowAlways => '始终允许';

  @override
  String get rejectOnce => '拒绝一次';

  @override
  String get rejectAlways => '始终拒绝';

  @override
  String dropZoneFileTooLarge(String name) {
    return '$name 太大（最大 8 MB）';
  }

  @override
  String dropZoneReadFileFailed(String error) {
    return '读取文件失败：$error';
  }

  @override
  String dropZoneAttachFilesFailed(String error) {
    return '附加文件失败：$error';
  }

  @override
  String dropZonePickFilesFailed(String error) {
    return '选择文件失败：$error';
  }

  @override
  String get dropZoneDropHere => '拖放文件到此处以附加';

  @override
  String get attachSourcePhotoLibrary => '照片图库';

  @override
  String get attachSourceTakePhotoOrVideo => '拍照或录像';

  @override
  String get attachSourceTakePhoto => '拍照';

  @override
  String get attachSourceRecordVideo => '录像';

  @override
  String get attachSourceBrowse => '浏览';

  @override
  String issueUrlUnsupported(String provider) {
    return '不支持的 $provider 议题链接';
  }

  @override
  String mergeRequestUrlUnsupported(String provider) {
    return '不支持的 $provider 合并请求链接';
  }

  @override
  String pullRequestUrlUnsupported(String provider) {
    return '不支持的 $provider 拉取请求链接';
  }

  @override
  String get untitledIssue => '未命名议题';

  @override
  String get untitledMergeRequest => '未命名合并请求';

  @override
  String get untitledPullRequest => '未命名拉取请求';

  @override
  String get attachFiles => '添加附件';

  @override
  String get removeAttachment => '移除附件';

  @override
  String get files => '文件';

  @override
  String get emptyFolder => '空文件夹';

  @override
  String get folderNameHint => '文件夹名称';

  @override
  String deleteName(String name) {
    return '删除 $name？';
  }

  @override
  String get searchModels => '搜索模型…';

  @override
  String get noModelsFound => '未找到模型';

  @override
  String get favorites => '收藏';

  @override
  String get noFavoritesYet => '还没有收藏';

  @override
  String get addToFavorites => '添加到收藏';

  @override
  String get removeFromFavorites => '取消收藏';

  @override
  String get newLabel => '新';

  @override
  String get beta => '测试';

  @override
  String get noModelSelected => '未选择模型';

  @override
  String get model => '模型';

  @override
  String get reasoning => '推理';

  @override
  String get reasoningDefault => '默认';

  @override
  String get selected => '已选择';

  @override
  String get selectModel => '选择模型';

  @override
  String get modelContextLabel => '上下文';

  @override
  String get modelOutputLabel => '输出';

  @override
  String get costTierLabel => '成本等级';

  @override
  String get pricingLabel => '定价';

  @override
  String contextWithTokens(String count) {
    return '$count 上下文长度';
  }

  @override
  String get otherFamily => '其他';

  @override
  String get serverUrl => '服务器 URL';

  @override
  String get serverUrlHint => 'example.com';

  @override
  String get serverUrlInvalid => '服务器地址中请勿包含 http:// 或 https://';

  @override
  String get disable2faTitle => '禁用 2FA？';

  @override
  String get disable2faConfirmation => '这将移除基于 TOTP 的双因素认证。确定吗？';

  @override
  String get disable2fa => '禁用 2FA';

  @override
  String get totpProofPrompt => '请输入当前密码或 2FA 验证码以继续。';

  @override
  String get passwordOrTotpCode => '密码或 2FA 验证码';

  @override
  String get twoFactorAuthentication => '双因素认证';

  @override
  String get twoFactorShort => '2FA';

  @override
  String get user => '用户';

  @override
  String get active => '活动';

  @override
  String get noUsersYet => '还没有用户。';

  @override
  String get command => '命令';

  @override
  String get providerVersion => '版本';

  @override
  String get providerUpToDate => '最新';

  @override
  String providerUpdateAvailable(String version) {
    return '可用更新：$version';
  }

  @override
  String get providerIsReachable => '提供商可访问';

  @override
  String get providerUnavailable => '不可用';

  @override
  String get providerCommandHint => 'devin';

  @override
  String providerTestFailed(String error) {
    return '提供商测试失败：$error';
  }

  @override
  String get addProviderInstance => '添加提供方实例';

  @override
  String get editProviderInstance => '编辑提供方实例';

  @override
  String get providerDriver => '驱动';

  @override
  String get providerArguments => '参数';

  @override
  String get providerArgumentsHint => '每一行都会按原样传递，包括空格。';

  @override
  String get addProviderArgument => '添加参数';

  @override
  String get providerArgument => '参数';

  @override
  String get providerEnvironment => '环境变量';

  @override
  String get providerCustomModels => '自定义模型';

  @override
  String get addEnvironmentVariable => '添加变量';

  @override
  String get addCustomModel => '添加模型';

  @override
  String get environmentVariableName => '变量名';

  @override
  String get environmentVariableValue => '值';

  @override
  String get secretEnvironmentVariable => '保密';

  @override
  String get secretValueUnchanged => '留空则保留已保存的密钥';

  @override
  String get modelId => '模型 ID';

  @override
  String get modelLabel => '标签';

  @override
  String get probeProvider => '探测';

  @override
  String deleteProviderInstanceConfirm(String name) {
    return '删除提供方实例“$name”？使用它的会话将变为只读。';
  }

  @override
  String get providerInstanceMissing => '此提供方实例已不存在，会话为只读。';

  @override
  String get languageEnglish => 'English';

  @override
  String get languageSimplifiedChinese => '简体中文';

  @override
  String get menu => '菜单';

  @override
  String newThreadIn(String projectName) {
    return '在 $projectName 中新建会话';
  }

  @override
  String get noProjectsYet => '还没有项目。\n创建一个以开始使用。';

  @override
  String get noThreadsYet => '还没有会话';

  @override
  String get deleteThreadConfirm => '删除此会话？此操作无法撤销。';

  @override
  String deleteProjectConfirm(String name) {
    return '从 Devinorium 移除“$name”？这将删除项目及其所有会话，但不会删除磁盘上的文件夹。';
  }

  @override
  String get deleteProject => '删除项目';

  @override
  String get deleteThread => '删除会话';

  @override
  String get connected => '已连接';

  @override
  String get disconnected => '已断开';

  @override
  String get checkingConnection => '检查连接中…';

  @override
  String get serverVersion => '服务器版本';

  @override
  String get serverUpdate => '服务器更新';

  @override
  String get serverUpdateHint => '检查发布版本，下载并安装新的服务器程序。';

  @override
  String get serverAutoUpdate => '自动更新';

  @override
  String get serverAutoUpdateHint => '没有线程运行时自动安装新的服务器版本。';

  @override
  String get serverAutoUpdateFailed => '无法保存自动更新设置';

  @override
  String get serverUpdateCheck => '检查更新';

  @override
  String get serverUpdateApply => '更新并重启';

  @override
  String get serverUpdateApplying => '正在下载更新并重启服务器…';

  @override
  String serverUpdateAvailable(String version) {
    return '新版本 $version 可用';
  }

  @override
  String get serverUpdateUpToDate => '服务器已是最新版本';

  @override
  String get serverUpdateCheckFailed => '无法检查服务器更新';

  @override
  String serverUpdateFailed(String error) {
    return '服务器更新失败：$error';
  }

  @override
  String serverUpdateRestarting(String version) {
    return '服务器正在重启到版本 $version';
  }

  @override
  String get serverUpdateLocalMode => '内置服务器随应用一起更新';

  @override
  String get serverUpdateDevMode => '开发实例无法通过此方式更新';

  @override
  String get serverUpdateUnsupported => '此平台没有预构建的服务器版本';

  @override
  String get serverUpdateUnwritableExeDir => '自更新无法写入可执行文件目录，请改用软件包更新';

  @override
  String get topics => '主题';

  @override
  String get timeAgoJustNow => '刚刚';

  @override
  String timeAgoMinutes(int count) {
    return '$count 分钟前';
  }

  @override
  String timeAgoHours(int count) {
    return '$count 小时前';
  }

  @override
  String timeAgoDays(int count) {
    return '$count 天前';
  }

  @override
  String timeAgoMonths(int count) {
    return '$count 个月前';
  }

  @override
  String timeAgoYears(int count) {
    return '$count 年前';
  }

  @override
  String get selectOrCreateThread => '选择或创建会话';

  @override
  String get terminal => '终端';

  @override
  String get selectOrCreateThreadToChat => '选择或创建会话以开始聊天';

  @override
  String get startConversationHint => '在下方发送消息以开始对话';

  @override
  String get messageRoleYou => '你';

  @override
  String get messageRoleAssistant => '助手';

  @override
  String get messageRoleError => '错误';

  @override
  String get messageRoleSystem => '系统';

  @override
  String get copyMessage => '复制消息';

  @override
  String get regenerate => '重新生成';

  @override
  String get editMessageTitle => '编辑消息';

  @override
  String get editAndResend => '编辑并重新发送';

  @override
  String get resend => '重新发送';

  @override
  String get today => '今天';

  @override
  String get yesterday => '昨天';

  @override
  String get thinking => '思考中';

  @override
  String get thought => '思考';

  @override
  String get hideThinking => '隐藏思考';

  @override
  String get showThinking => '显示思考';

  @override
  String get waitingForShell => '等待命令';

  @override
  String get waitingForApproval => '等待批准';

  @override
  String get waitingForAnswer => '等待回答';

  @override
  String get activityEdited => '已编辑';

  @override
  String get activityRan => '已运行';

  @override
  String get activityRead => '已读取';

  @override
  String get activityUsed => '已使用';

  @override
  String get activityExplored => '已探索';

  @override
  String activityFiles(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个文件',
      one: '$count 个文件',
    );
    return '$_temp0';
  }

  @override
  String activitySearches(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 次搜索',
      one: '$count 次搜索',
    );
    return '$_temp0';
  }

  @override
  String activityCommands(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 条命令',
      one: '$count 条命令',
    );
    return '$_temp0';
  }

  @override
  String activityTools(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个工具',
      one: '$count 个工具',
    );
    return '$_temp0';
  }

  @override
  String toolGroupReadFiles(num count) {
    return '读取了 $count 个文件';
  }

  @override
  String toolGroupChangedFiles(num count) {
    return '修改了 $count 个文件';
  }

  @override
  String toolGroupRanCommands(num count) {
    return '运行了 $count 条命令';
  }

  @override
  String toolGroupSearched(num count) {
    return '搜索了 $count 次';
  }

  @override
  String toolGroupUsedTools(num count) {
    return '使用了 $count 个工具';
  }

  @override
  String get composerHint => '在此提问或拖放文件';

  @override
  String get permissionModeNormal => '每次都询问';

  @override
  String get permissionModeAcceptEdits => '确认编辑';

  @override
  String get permissionModeSmart => '智能确认';

  @override
  String get permissionModeBypass => '自动运行';

  @override
  String get defaultPermissionLevel => '默认权限级别';

  @override
  String get defaultPermissionLevelHint => '应用于新会话';

  @override
  String get preview => '预览';

  @override
  String get output => '输出';

  @override
  String get changed => '已更改';

  @override
  String get tagNeedsApproval => '需审批';

  @override
  String get tagRunning => '运行中';

  @override
  String get tagWorking => '处理中';

  @override
  String get tagFailed => '失败';

  @override
  String get tagDone => '完成';

  @override
  String get tagStopped => '已停止';

  @override
  String get tagRateLimited => '限流中';

  @override
  String rateLimitedRetryingIn(String time) {
    return '已触发限流，$time 后重试';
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
    return '读取 $fileName';
  }

  @override
  String readFileLineCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 行',
      one: '1 行',
    );
    return '$_temp0';
  }

  @override
  String readFileLineRange(int start, int end) {
    return '$start-$end';
  }

  @override
  String get readFileNoContent => '无内容';

  @override
  String get editFileNoDiff => '尚无差异内容';

  @override
  String get editFileOpenInFiles => '在文件中打开';

  @override
  String get gitBranches => '分支';

  @override
  String get pull => '拉取';

  @override
  String get push => '推送';

  @override
  String get refresh => '刷新';

  @override
  String get commit => '提交';

  @override
  String get commitMessageHint => '提交信息';

  @override
  String get stage => '暂存';

  @override
  String get unstage => '取消暂存';

  @override
  String get stageAll => '全部暂存';

  @override
  String get unstageAll => '全部取消暂存';

  @override
  String get stagedChanges => '已暂存的更改';

  @override
  String get notGitRepo => '不是 git 仓库';

  @override
  String get changesUnsupportedBackend => '当前服务器版本过旧，不支持更改面板。请更新后端并重启应用。';

  @override
  String get gitUnsupportedBackend => '当前服务器版本过旧，不支持 Git 面板。请更新后端并重启应用。';

  @override
  String get gitCommitAllConfirm => '没有已暂存的更改。是否暂存全部更改并提交？';

  @override
  String get discard => '丢弃';

  @override
  String get discardAll => '丢弃全部';

  @override
  String discardFileConfirm(String path) {
    return '丢弃对 $path 的全部更改？此操作无法撤销。';
  }

  @override
  String discardUntrackedConfirm(String path) {
    return '永久删除 $path？此操作无法撤销。';
  }

  @override
  String discardAllConfirm(int count) {
    return '丢弃全部 $count 个已更改的文件？此操作无法撤销。';
  }

  @override
  String get history => '历史记录';

  @override
  String get noCommits => '还没有提交';

  @override
  String get mergeRequests => '合并请求';

  @override
  String get noMergeRequests => '没有打开的合并请求';

  @override
  String get pullRequests => '拉取请求';

  @override
  String get noPullRequests => '没有打开的拉取请求';

  @override
  String get issues => '议题';

  @override
  String get noIssues => '没有打开的议题';

  @override
  String get reviewNoRemote => '此仓库没有 GitHub 或 GitLab 远程';

  @override
  String get noDiffAvailable => '无可用差异预览';

  @override
  String get openFile => '打开文件';

  @override
  String get copySha => '复制提交 SHA';

  @override
  String get createBranch => '创建分支';

  @override
  String get branchName => '分支名称';

  @override
  String get baseBranchOptional => '基础分支（可选）';

  @override
  String get worktreeBranchLocked => '此会话在工作树上，无法切换主检出分支';

  @override
  String get git => 'Git';

  @override
  String get gitConnections => '连接';

  @override
  String get gitlab => 'GitLab';

  @override
  String get github => 'GitHub';

  @override
  String get comingSoon => '即将推出';

  @override
  String get connect => '连接';

  @override
  String get disconnect => '断开';

  @override
  String get notConnected => '未连接';

  @override
  String connectedAs(String account) {
    return '以 $account 身份连接';
  }

  @override
  String get token => '令牌';

  @override
  String get hostname => '主机名';

  @override
  String get gitlabComHint => 'gitlab.com';

  @override
  String gitlabConnectFailed(String error) {
    return 'GitLab 连接失败：$error';
  }

  @override
  String gitlabDisconnectFailed(String error) {
    return 'GitLab 断开失败：$error';
  }

  @override
  String get loading => '加载中…';

  @override
  String get gitlabNotInstalled => '未安装 GitLab CLI（glab）。';

  @override
  String get gitlabConnectHint => '在终端中运行 glab auth login，然后点击连接。';

  @override
  String get githubNotInstalled => '未安装 GitHub CLI（gh）。';

  @override
  String get githubConnectHint => '在终端中运行 gh auth login，然后点击连接。';

  @override
  String githubConnectFailed(String error) {
    return 'GitHub 连接失败：$error';
  }

  @override
  String githubDisconnectFailed(String error) {
    return 'GitHub 断开失败：$error';
  }

  @override
  String get none => '无';

  @override
  String get createAndSwitchBranch => '创建并切换';

  @override
  String get send => '发送';

  @override
  String get next => '下一步';

  @override
  String get previous => '上一步';

  @override
  String get stopGenerating => '停止生成';

  @override
  String get notifications => '通知';

  @override
  String get completionNotifications => '会话事件通知';

  @override
  String get completionNotificationsDescription => '当运行完成、失败、停止或需要输入时显示通知';

  @override
  String get pushNotifications => '后台通知';

  @override
  String get pushNotificationsDescription => '即使应用关闭也将通知送达此设备';

  @override
  String get pushNotificationsUnsupported => '此浏览器或服务器不支持后台推送';

  @override
  String get notificationPermissionDenied => '通知已被阻止。请在浏览器或系统设置中允许通知后再开启。';

  @override
  String get notificationPermissionRequest => '通知已开启，但需要您的授权才能显示。';

  @override
  String get notificationPermissionAllow => '允许';

  @override
  String get sendTestNotification => '发送测试通知';

  @override
  String get testNotificationSent => '测试通知已发送。';

  @override
  String get multipleWindows => '多窗口';

  @override
  String get multipleWindowsDescription =>
      '再次启动 Devinorium 时打开新窗口，而不是聚焦已有窗口。所有窗口共享内置服务器。';

  @override
  String get testNotificationFailed => '没有推送订阅接收测试通知。';

  @override
  String get notificationChannelRuns => '会话运行';

  @override
  String get notificationChannelAlerts => '需要处理';

  @override
  String get threadCompletedTitle => '会话完成';

  @override
  String threadCompletedBody(String title) {
    return '$title 已运行完成';
  }

  @override
  String get threadFailedTitle => '会话失败';

  @override
  String threadFailedBody(String title) {
    return '$title 遇到错误';
  }

  @override
  String get threadStoppedTitle => '会话已停止';

  @override
  String threadStoppedBody(String title) {
    return '$title 已被停止';
  }

  @override
  String get threadNeedsPermissionTitle => '需要审批';

  @override
  String threadNeedsPermissionBody(String title) {
    return '$title 正在等待权限确认';
  }

  @override
  String get threadAskTitle => '代理在提问';

  @override
  String threadAskBody(String title) {
    return '$title 正在等待回答';
  }

  @override
  String get copy => '复制';

  @override
  String get copied => '已复制';

  @override
  String get copiedToClipboard => '已复制到剪贴板';

  @override
  String get mergeRequest => '合并请求';

  @override
  String get linkMergeRequest => '关联合并请求';

  @override
  String get unlinkMergeRequest => '取消关联合并请求';

  @override
  String get share => '分享';

  @override
  String get copyShareLink => '复制分享链接';

  @override
  String get stopSharing => '停止分享';

  @override
  String get shareStopped => '已停止分享';

  @override
  String get shareLinkCopied => '分享链接已复制到剪贴板';

  @override
  String get mergeRequestUrlHint => 'GitLab 合并请求或 GitHub 拉取请求 URL';

  @override
  String get invalidMergeRequestUrl => '请输入有效的 GitLab 或 GitHub 合并请求 URL';

  @override
  String get overview => '概览';

  @override
  String get changes => '更改';

  @override
  String get comments => '评论';

  @override
  String get pipelines => '流水线';

  @override
  String get noDescription => '未提供描述';

  @override
  String get noChanges => '没有已更改的文件';

  @override
  String changesFileCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个文件',
      one: '1 个文件',
    );
    return '$_temp0';
  }

  @override
  String get noComments => '暂无评论';

  @override
  String get noPipelines => '暂无流水线';

  @override
  String get noJobs => '暂无作业';

  @override
  String get noJobLog => '暂无作业日志';

  @override
  String get jobLogLive => '实时';

  @override
  String get diffImageBefore => '修改前';

  @override
  String get diffImageAfter => '修改后';

  @override
  String get diffImageUnavailable => '图片加载失败';

  @override
  String get openInBrowser => '在浏览器中打开';

  @override
  String openInEditor(String editor) {
    return '在 $editor 中打开';
  }

  @override
  String get openInMenu => '打开方式…';

  @override
  String openInFailed(String editor) {
    return '无法在 $editor 中打开';
  }

  @override
  String get openLink => '打开链接';

  @override
  String get copyLink => '复制链接';

  @override
  String get linkToThread => '关联到会话';

  @override
  String get unlinkFromThread => '取消关联会话';

  @override
  String get draft => '草稿';

  @override
  String get retry => '重试';

  @override
  String get mergeMergeRequestConfirm => '确定要合并此合并请求吗？此操作无法撤销。';

  @override
  String get closeMergeRequestConfirm => '确定要关闭此合并请求而不合并吗？';

  @override
  String get merge => '合并';

  @override
  String get mergeWhenPipelineSucceeds => '流水线成功后合并';

  @override
  String get cancelAutoMerge => '取消自动合并';

  @override
  String get cancelPipeline => '取消流水线';

  @override
  String get closeMergeRequest => '关闭合并请求';

  @override
  String get reopenMergeRequest => '重新打开合并请求';

  @override
  String get mergeRequestDraftBlocked => '合并前请将合并请求标记为可合并';

  @override
  String get mergeRequestConflictsBlocked => '合并前请解决冲突';

  @override
  String get mergeRequestAutoMergeSet => '此合并请求将在流水线成功后自动合并';

  @override
  String get mergeRequestWorking => '处理中…';

  @override
  String get issue => '议题';

  @override
  String get issueOpen => '打开';

  @override
  String get issueClosed => '已关闭';

  @override
  String get issueLabels => '标签';

  @override
  String get issueNoDescription => '未提供描述';

  @override
  String get issueComments => '评论';

  @override
  String get issueLoadFailed => '加载议题失败';

  @override
  String get issueOpenInBrowser => '在浏览器中打开';

  @override
  String get closeIssueConfirm => '确定要关闭此议题吗？之后可以重新打开。';

  @override
  String get closeIssue => '关闭议题';

  @override
  String get reopenIssue => '重新打开议题';

  @override
  String get working => '处理中…';

  @override
  String get cloneRoot => '克隆根目录';

  @override
  String get cloneRootDescription => '克隆仓库所在的目录';

  @override
  String get cloneRootNotSet => '尚未设置';

  @override
  String get cloneRootSave => '保存';

  @override
  String get cloneRootBrowse => '浏览…';

  @override
  String get cloneRootOnlyOwner => '只有所有者可以更改克隆根目录';

  @override
  String get worktreeRoot => '工作树根目录';

  @override
  String get worktreeRootDescription => '工作树所在的父目录，默认为主目录。';

  @override
  String get worktreeRootNotSet => '尚未设置';

  @override
  String get worktreeRootSave => '保存';

  @override
  String get worktreeRootBrowse => '浏览…';

  @override
  String get worktreeRootOnlyOwner => '只有所有者可以更改工作树根目录';

  @override
  String get projectRoot => '项目根目录';

  @override
  String get projectRootDescription => '新建项目文件夹所在的父目录，默认为主目录。';

  @override
  String get projectRootNotSet => '尚未设置';

  @override
  String get projectRootSave => '保存';

  @override
  String get projectRootBrowse => '浏览…';

  @override
  String get projectRootOnlyOwner => '只有所有者可以更改项目根目录';

  @override
  String get directories => '目录';

  @override
  String get workspace => '工作区';

  @override
  String get workspaceDescription => '此服务器的目录、Git 连接和用户。';

  @override
  String get extensions => '扩展';

  @override
  String get extensionsDescription => 'MCP 服务器、插件和语音输入。';

  @override
  String get appearance => '外观';

  @override
  String get settingsDefaults => '默认';

  @override
  String get settingsYou => '个人';

  @override
  String get settingsWork => '工作';

  @override
  String get settingsSystem => '系统';

  @override
  String get search => '搜索';

  @override
  String get searchHint => '搜索会话…';

  @override
  String get searchKeyboardShortcut => '⌘K';

  @override
  String get searchKeyboardShortcutNonMac => 'Ctrl+H';

  @override
  String get noSearchResults => '未找到会话';

  @override
  String get statusFilterAll => '全部';

  @override
  String get threadStatusWorking => '进行中';

  @override
  String get threadStatusDone => '完成';

  @override
  String get threadStatusFailed => '失败';

  @override
  String get threadStatusApproval => '审批';

  @override
  String get threadStatusInput => '等待输入';

  @override
  String get threadSectionNeedsReview => '待审阅';

  @override
  String get threadSectionRecent => '最近';

  @override
  String get threadBranchUnassigned => '未分配';

  @override
  String showMoreThreads(int count) {
    return '显示另外 $count 个';
  }

  @override
  String get loadMore => '加载更多';

  @override
  String get servers => '服务器';

  @override
  String get manageServers => '管理服务器';

  @override
  String get switchServer => '切换服务器';

  @override
  String get noServersConfigured => '未配置服务器';

  @override
  String get serverSwitchNotAvailableWeb => '网页版不支持服务器切换';

  @override
  String get thisDevice => '本机';

  @override
  String get bundledServer => '内置服务器';

  @override
  String get web => '网页';

  @override
  String get addServer => '添加服务器';

  @override
  String get addServerFromSettingsPrompt => '未配置服务器。\n在设置中添加服务器以开始使用。';

  @override
  String get serverUnreachableTitle => '无法连接到服务器';

  @override
  String serverUnreachableDetail(String server) {
    return '无法连接到 $server。请确认服务器正在运行且网络连接正常，应用会在后台继续重试。';
  }

  @override
  String get switchServerLabel => '切换';

  @override
  String deleteServerConfirm(String name) {
    return '从 Devinorium 移除“$name”？这将删除保存的连接。';
  }

  @override
  String get federationNodes => '机器';

  @override
  String get federationNodesHint =>
      '与此服务器配对的机器。在机器上创建的项目会使用它运行智能体，并处理文件、Git 和终端。';

  @override
  String get noNodesRegistered => '尚未配对任何机器';

  @override
  String get nodeOnline => '在线';

  @override
  String get nodeOffline => '离线';

  @override
  String get nodeOfflineHint => '请检查机器是否处于唤醒状态，以及 Devinorium 是否正在运行。';

  @override
  String get nodeUpdateRecommended => '建议更新：这台机器运行的是不同版本。';

  @override
  String get updateNode => '更新机器';

  @override
  String updateNodeConfirm(String name) {
    return '更新“$name”并重启其上的 Devinorium？正在运行的智能体将停止。';
  }

  @override
  String nodeUpdateRestarting(String name, String version) {
    return '$name正在重启到版本 $version';
  }

  @override
  String get removeNode => '移除机器';

  @override
  String removeNodeConfirm(String name) {
    return '移除“$name”？该机器上的项目将停止工作，直到重新配对。';
  }

  @override
  String get renameNode => '重命名机器';

  @override
  String get renameNodeHint => '显示在机器列表里，用来区分每台电脑。';

  @override
  String get tailscaleDescription => '从同一 Tailnet 中的其他设备访问此服务器';

  @override
  String get tailscaleBundledHint =>
      '内置服务器不支持 Tailscale。请运行独立服务器以通过 Tailnet 共享。';

  @override
  String get tailscaleNotInstalled => '此服务器未安装 tailscale 命令行工具';

  @override
  String get tailscaleNotConnected =>
      'Tailscale 已安装但未连接。请在服务器上运行 \"tailscale up\"。';

  @override
  String get tailscaleHttps => 'Tailscale HTTPS';

  @override
  String get tailscaleHttpsHint =>
      '通过 tailscale serve 将此服务器发布为 Tailnet 上的 HTTPS 端点，设置会被保存并在服务器重启后自动恢复';

  @override
  String get tailscaleServePort => 'Tailnet HTTPS 端口';

  @override
  String get tailscaleInvalidPort => '请输入 1 到 65535 之间的端口';

  @override
  String get tailscaleOnlyOwner => '只有所有者可以更改 Tailscale 设置';

  @override
  String get tailscaleUnreachable => '不可达';

  @override
  String get machines => '受控机器';

  @override
  String get machinesHint =>
      '此服务器可交给 AI 的机器：VNC 用于屏幕控制，SSH 用于远程命令行。在输入框中输入 @ 即可引用一台机器。';

  @override
  String get machinesEmpty => '未配置机器';

  @override
  String get machineAdd => '添加机器';

  @override
  String get machineEdit => '编辑机器';

  @override
  String get machineName => '名称';

  @override
  String get machineHost => '主机';

  @override
  String get machineHostHint => '192.168.1.10 或 vnc://host';

  @override
  String get machinePort => '端口';

  @override
  String get machinePassword => '密码';

  @override
  String get machinePasswordKeep => '留空则保留已保存的密码';

  @override
  String get machinePasswordClear => '清除已保存的密码';

  @override
  String get machineHasPassword => '已保存密码';

  @override
  String get machineTest => '测试连接';

  @override
  String machineTestOk(String name, int width, int height) {
    return '已连接 $name（${width}x$height）';
  }

  @override
  String machineTestFailed(String error) {
    return '连接失败：$error';
  }

  @override
  String machineDeleteConfirm(String name) {
    return '删除 \"$name\"？线程将无法再远程控制它。';
  }

  @override
  String get machineKind => '范围';

  @override
  String get machineUser => '用户名';

  @override
  String get machineHostSshHint => '192.168.1.10 或 ssh://user@host';

  @override
  String get machineSshKey => '私钥（可选）';

  @override
  String get machineSshKeyKeep => '留空则保留已保存的私钥';

  @override
  String get machineSshKeyClear => '清除已保存的私钥';

  @override
  String get machineHasSshKey => '已保存私钥';

  @override
  String machinePinnedKey(String fp) {
    return '已固定主机密钥 $fp';
  }

  @override
  String get machineResetFingerprint => '重置已固定的主机密钥';

  @override
  String machineTestOkSsh(String name) {
    return '已连接 $name';
  }

  @override
  String get machinePickerHint => '选择一台机器';

  @override
  String get machinePickerEmpty => '没有匹配的机器';

  @override
  String get serverUrlWithSchemeHint => 'http://localhost:7878';

  @override
  String get serverUrlMustIncludeScheme => 'URL 必须以 http:// 或 https:// 开头';

  @override
  String get oledTheme => 'OLED';

  @override
  String get fileViewerContent => '内容';

  @override
  String get fileViewerDiff => '差异';

  @override
  String get fileViewerBinaryFile => '二进制文件';

  @override
  String get fileViewerLoadError => '加载文件失败';

  @override
  String get agentsMode => '智能体';

  @override
  String get editorMode => '编辑器';

  @override
  String get chat => '聊天';

  @override
  String get editorSelectFile => '从树中选择一个文件以编辑';

  @override
  String get editorUnsavedChanges => '未保存更改';

  @override
  String editorSaveBeforeClose(String name) {
    return '保存对 $name 的更改？';
  }

  @override
  String get editorReload => '重新加载';

  @override
  String binaryFileNotEditable(String name) {
    return '$name 是二进制文件，无法编辑';
  }

  @override
  String get editorDiscard => '放弃';

  @override
  String diffViewMoreLines(int count) {
    return '… 还有 $count 行未显示';
  }

  @override
  String contentViewMoreLines(int count) {
    return '… 还有 $count 行未显示';
  }

  @override
  String get contentViewShowAll => '显示全部';

  @override
  String get showMore => '显示更多';

  @override
  String get loadingMore => '加载更多…';

  @override
  String get terminalNoSessions => '没有终端会话';

  @override
  String terminalTab(int index) {
    return '标签页 $index';
  }

  @override
  String get terminalNewTab => '新建标签页';

  @override
  String get terminalCloseTab => '关闭标签页';

  @override
  String get terminalRenameTab => '重命名标签页';

  @override
  String get terminalClose => '关闭终端';

  @override
  String get terminalLocal => '本地终端（Shift+点击打开新标签页）';

  @override
  String get terminalRemote => '远程终端（Shift+点击打开新标签页）';

  @override
  String get terminalHide => '隐藏终端';

  @override
  String terminalStartFailed(String error) {
    return '无法启动终端：$error';
  }

  @override
  String get terminalCloseTitle => '关闭终端？';

  @override
  String get terminalCloseBody => '此终端正在运行进程或输出。仍然关闭？';

  @override
  String get terminalTabCloseTitle => '关闭标签页？';

  @override
  String terminalTabCloseBody(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '此标签页包含 $count 个活动终端。仍要关闭吗？',
      one: '此标签页包含 1 个活动终端。仍要关闭吗？',
    );
    return '$_temp0';
  }

  @override
  String get planHide => '隐藏计划';

  @override
  String get planShow => '显示计划';

  @override
  String get planCollapse => '收起计划';

  @override
  String get planExpand => '展开计划';

  @override
  String get planTitle => '计划';

  @override
  String planProgress(int completed, int total, int percent) {
    String _temp0 = intl.Intl.pluralLogic(
      total,
      locale: localeName,
      other: '步',
      one: '步',
    );
    return '$completed / $total $_temp0 · $percent%';
  }

  @override
  String get composerModeCode => '代码';

  @override
  String get composerModePlan => '计划';

  @override
  String get composerModeAsk => '提问';

  @override
  String get terminalLocalOnlyDesktop => '本地终端仅适用于桌面端';

  @override
  String terminalConnectionError(String error) {
    return '[连接错误：$error]';
  }

  @override
  String terminalSessionExited(String code) {
    return '[会话已退出，代码 $code]';
  }

  @override
  String terminalPtyError(String error) {
    return '[PTY 错误：$error]';
  }

  @override
  String get terminalPtyClosed => '[PTY 已关闭]';

  @override
  String terminalProcessExited(String code) {
    return '[进程已退出，代码 $code]';
  }

  @override
  String terminalShellStartFailed(String shell, String error) {
    return '[无法启动 $shell：$error]';
  }

  @override
  String get usage => '用量';

  @override
  String get usageDescription => '由提供商报告的令牌用量，由本服务器追踪';

  @override
  String usageLastDays(int count) {
    return '最近 $count 天';
  }

  @override
  String get usageTotalTokens => '总令牌数';

  @override
  String get usageInput => '输入';

  @override
  String get usageOutput => '输出';

  @override
  String get usageCached => '缓存';

  @override
  String get usageReasoning => '推理';

  @override
  String get usageTurns => '轮次';

  @override
  String get usageCost => '费用';

  @override
  String get usageByDay => '按天';

  @override
  String get usageByProvider => '按提供商';

  @override
  String get usageByModel => '按模型';

  @override
  String get usageEmpty => '暂无使用记录';

  @override
  String get usageLoadFailed => '加载用量失败';

  @override
  String get auditLog => '审计日志';

  @override
  String get auditLogDescription => '本服务器记录的安全相关操作，按时间倒序排列。';

  @override
  String get auditLogEmpty => '还没有审计记录。';

  @override
  String get auditLogLoadFailed => '加载审计日志失败';

  @override
  String get auditLogLoadMore => '加载更多';

  @override
  String get auditLogSystem => '系统';

  @override
  String get devMergeRequestTitle => '开发合并请求';

  @override
  String devMergeRequestBody(String id, String url) {
    return '你正在一个开发合并请求 (#$id) 上。在此处反馈问题：\n\n$url';
  }

  @override
  String devMergeRequestBodyNoUrl(String id) {
    return '你正在一个开发合并请求 (#$id) 上。此构建中没有合并请求 URL。';
  }

  @override
  String get devMergeRequestOpen => '打开';

  @override
  String get devMergeRequestCopy => '复制';

  @override
  String get devMergeRequestClose => '关闭';

  @override
  String threadUsage(String input, String output) {
    return '输入 $input · 输出 $output';
  }

  @override
  String get resetContext => '重置上下文';

  @override
  String get resetContextTooltip => '丢弃当前会话并以全新上下文继续。历史消息仍然可见,但不会再发送给模型。';

  @override
  String get editorUnsavedSwitchProjects => '编辑器有未保存的更改。请先保存或放弃更改，然后再切换项目。';

  @override
  String get editorUnsavedNewProject => '编辑器有未保存的更改。请先保存或放弃更改，然后再创建新项目。';

  @override
  String get editorUnsavedDeleteProject => '编辑器有未保存的更改。请先保存或放弃更改，然后再删除此项目。';

  @override
  String get editorUnsavedSignOut => '编辑器有未保存的更改。请先保存或放弃更改，然后再退出登录。';

  @override
  String get editorUnsavedRemoveServer => '编辑器有未保存的更改。请先保存或放弃更改，然后再移除此服务器。';

  @override
  String get editorUnsavedSwitch => '编辑器有未保存的更改。请先保存或放弃更改，然后再切换。';

  @override
  String get projectNotFoundAfterClone => '克隆后未找到项目。';

  @override
  String get threadTitleFallback => '线程';

  @override
  String get webSocketClosed => 'WebSocket 已关闭';

  @override
  String get mcpServers => 'MCP 服务器';

  @override
  String get plugins => '插件';

  @override
  String get pluginsHint =>
      '插件可以打包技能、斜杠命令、MCP 服务器和 Shell 钩子。支持从 Git 地址或本地目录安装。插件会在本服务器上执行 Shell 命令，请只安装可信来源。';

  @override
  String get pluginsEmpty => '尚未安装任何插件。';

  @override
  String get pluginInstallField => 'Git 地址或本地目录';

  @override
  String get install => '安装';

  @override
  String get uninstall => '卸载';

  @override
  String get pluginUpdate => '更新';

  @override
  String pluginUninstallConfirm(String name) {
    return '卸载「$name」？其技能、命令、MCP 服务器和钩子将停止工作。';
  }

  @override
  String pluginSkills(int count) {
    return '$count 个技能';
  }

  @override
  String pluginCommands(int count) {
    return '$count 个命令';
  }

  @override
  String pluginMcpServers(int count) {
    return '$count 个 MCP 服务器';
  }

  @override
  String pluginHooks(int count) {
    return '$count 个钩子';
  }

  @override
  String get mcpServersHint =>
      '运行开始时代理连接的工具服务器。stdio 运行本地命令，HTTP 和 SSE 连接远程地址。已启用的服务器对所有提供方生效。';

  @override
  String get mcpServersEmpty => '未配置 MCP 服务器。';

  @override
  String get mcpServerAdd => '添加服务器';

  @override
  String get mcpServerEdit => '编辑服务器';

  @override
  String mcpServerDeleteConfirm(String name) {
    return '删除 \"$name\"？代理将无法再连接它。';
  }

  @override
  String get mcpServerName => '名称';

  @override
  String get mcpServerNameInvalid => '使用 1-64 个字母、数字、-、_ 或 .，且以字母或数字开头';

  @override
  String get mcpServerNameTaken => '已存在同名服务器';

  @override
  String get mcpServerCommand => '命令';

  @override
  String get mcpServerArgs => '参数';

  @override
  String get mcpServerArgsHint => '每行一个参数';

  @override
  String get mcpServerEnv => '环境变量';

  @override
  String get mcpServerUrl => 'URL';

  @override
  String get mcpServerUrlInvalid => 'URL 必须以 http:// 或 https:// 开头';

  @override
  String get mcpServerHeaders => '请求头';

  @override
  String get mcpServerPairsHint => '每行一个 KEY=VALUE';

  @override
  String get mcpServerEnabled => '启用';

  @override
  String get mcpServerDisabled => '已禁用';

  @override
  String get mcpBundleInstall => '安装 .mcpb';

  @override
  String mcpBundlePickFailed(String error) {
    return '无法读取包：$error';
  }

  @override
  String get mcpBundleWarnings => '警告';

  @override
  String get mcpBundleConfig => '配置';

  @override
  String get mcpBundleMultipleHint => '每行一个值';

  @override
  String get mcpBundleNumberInvalid => '请输入数字';

  @override
  String get mcpBundleInstallAction => '安装';

  @override
  String get skillPickerHint => '选择技能';

  @override
  String get skillsEmpty => '此线程没有可用的技能。';

  @override
  String get skillPickerEmpty => '没有匹配的技能。';

  @override
  String get pairNode => '配对机器';

  @override
  String get pairNodeTitle => '配对机器';

  @override
  String get pairNodeHint => '选择附近发现的机器，然后输入机器上显示的配对码。';

  @override
  String get nodeUrl => '机器地址';

  @override
  String get pairingCode => '配对码';

  @override
  String get nodeNameOptional => '名称（可选）';

  @override
  String get pair => '配对';

  @override
  String get nodePairFieldsRequired => '请选择机器并输入配对码';

  @override
  String get machinesNearby => '附近的机器';

  @override
  String get scanPairingQrCode => '扫描配对二维码';

  @override
  String get invalidPairingQrCode => '此二维码不是 Devinorium 配对码';

  @override
  String get pairingCameraUnavailable => '相机不可用。请检查相机权限，然后重试。';

  @override
  String get scanningMachines => '正在查找机器...';

  @override
  String get noMachinesFound => '附近没有找到未配对的机器。';

  @override
  String get machineAlreadyPaired => '已配对';

  @override
  String get advancedPairing => '手动配对';

  @override
  String get machineDiscoveryFailed => '机器发现失败。';

  @override
  String get projectTargetMachine => '机器';

  @override
  String get thisServer => '本服务器';

  @override
  String createProjectDestinationNode(Object name, Object node) {
    return '将在 $node 的 ~/.devinorium/projects/$name 下创建';
  }

  @override
  String get browser => '浏览器';

  @override
  String get browserEmpty => '在这里打开任意网站。代理可以打开或关闭标签页，但不能读取页面内容。';

  @override
  String get browserHide => '隐藏浏览器';

  @override
  String get browserNewTab => '新标签页';

  @override
  String get browserAddTab => '新建标签页';

  @override
  String get browserCloseTab => '关闭标签页';

  @override
  String get browserBack => '后退';

  @override
  String get browserForward => '前进';

  @override
  String get browserReload => '重新加载';

  @override
  String get browserStop => '停止加载';

  @override
  String get browserAddressHint => '搜索或输入网址';

  @override
  String get browserOpenExternal => '在系统浏览器中打开';

  @override
  String get browserUnavailable => '这台设备上的原生浏览器不可用。';

  @override
  String get browserConnectionFailed => '无法连接到浏览器同步服务。';

  @override
  String get panelLayout => '面板布局';

  @override
  String get panelLayoutHint => '布局只保存在这台设备上，不会同步到其他设备。';

  @override
  String get threadsPanel => '会话';

  @override
  String get agentPanel => '助手';

  @override
  String get floatPanel => '浮动';

  @override
  String get dockPanel => '停靠';

  @override
  String get resetLayout => '重置布局';

  @override
  String get saveLayout => '保存布局';

  @override
  String get savedLayouts => '已保存的布局';

  @override
  String get noSavedLayouts => '还没有保存的布局。';

  @override
  String get layoutName => '布局名称';

  @override
  String get loadLayout => '载入';

  @override
  String get emptyPanels => '所有面板都已隐藏。';

  @override
  String get providerIcon => '图标';

  @override
  String get providerIconDriver => '驱动默认';

  @override
  String get providerIconRobot => '机器人';

  @override
  String get providerIconTerminal => '终端';

  @override
  String get providerIconCode => '代码';

  @override
  String get providerIconBolt => '闪电';

  @override
  String get providerIconCloud => '云';

  @override
  String get providerAccentColor => '强调色';

  @override
  String get providerColorDefault => '默认';

  @override
  String get providerColorBlue => '蓝色';

  @override
  String get providerColorGreen => '绿色';

  @override
  String get providerColorOrange => '橙色';

  @override
  String get providerColorPurple => '紫色';

  @override
  String get providerColorRed => '红色';

  @override
  String get modelFamily => '系列';

  @override
  String get defaultReasoningEffort => '默认推理强度';

  @override
  String get supportedReasoningEfforts => '支持的推理强度';

  @override
  String get commaSeparatedHint => '使用逗号分隔多个值';

  @override
  String get speechDictation => '语音输入';

  @override
  String get startDictation => '开始语音输入';

  @override
  String get stopDictation => '停止并转写';

  @override
  String get cancelDictation => '取消语音输入';

  @override
  String get preparingVoiceInput => '正在准备语音输入';

  @override
  String get dictating => '正在录音';

  @override
  String get transcribing => '正在转写';

  @override
  String get cleaningUpTranscript => '正在整理转写';

  @override
  String get downloadSpeechModelTitle => '下载语音模型';

  @override
  String get downloadSpeechModelBody => '语音输入在服务器上运行。开始听写前需要先下载一个模型。';

  @override
  String get noSpeechModelInstalled => '服务器尚未安装语音模型。';

  @override
  String get speechModel => '语音模型';

  @override
  String get speechModelSettingsDescription => '选择服务器端语音输入使用的模型和转写行为。';

  @override
  String get download => '下载';

  @override
  String get downloading => '正在下载';

  @override
  String get verifyingDownload => '正在校验下载';

  @override
  String get installed => '已安装';

  @override
  String get select => '选择';

  @override
  String get speechLanguage => '听写语言';

  @override
  String get speechLanguageAuto => '自动';

  @override
  String get removeFillerWords => '移除语气词';

  @override
  String get removeFillerWordsHint => '从最终转写中移除 um、uh 等犹豫词。';

  @override
  String get customVocabulary => '自定义词汇';

  @override
  String get customVocabularyHint => '用逗号分隔希望转写模型识别的名称和术语。';

  @override
  String get cleanupTranscriptsWithAi => '使用 AI 整理转写';

  @override
  String get cleanupTranscriptsWithAiHint => '插入前使用已配置的代理修正标点、大小写和明显识别错误。';

  @override
  String get microphonePermissionRequired => '语音输入需要麦克风权限。';

  @override
  String get anotherVoiceRecordingActive => '已有另一个录音正在进行。';

  @override
  String get noSpeechRecognized => '没有识别到语音。';

  @override
  String get draftChangedWhileDictating => '语音输入期间草稿已变化，未插入转写内容。';

  @override
  String get couldNotTranscribe => '无法转写这段录音。';

  @override
  String modelSizeGigabytes(Object size) {
    return '$size GB';
  }

  @override
  String get speechModelDownloadedAutomaticallySelected => '第一个下载完成的模型会自动选中。';

  @override
  String get speechLanguages => '语言';

  @override
  String get speechStreaming => '流式转写';

  @override
  String get speechBatch => '批量转写';

  @override
  String get setupTitle => '设置 Devinorium';

  @override
  String get setupAccountTitle => '创建所有者账户';

  @override
  String get setupAccountBody => '此账户用于管理服务器。请选择用户名和密码。';

  @override
  String get setupNetworkTitle => '服务器设置';

  @override
  String get setupNetworkBody => '默认设置适合大多数安装。只有服务器需要不同网络设置时才需要修改。';

  @override
  String get setupLegacyDetected => '已找到并导入旧服务器设置。';

  @override
  String setupLegacyDatabaseCopied(String path) {
    return '已从 $path 导入现有数据库。';
  }

  @override
  String get setupHost => '监听地址';

  @override
  String get setupPort => '端口';

  @override
  String get setupSecureCookie => '使用安全 Cookie';

  @override
  String get setupTrustProxy => '信任反向代理请求头';

  @override
  String get setupAllowedOrigin => '允许的浏览器来源';

  @override
  String get setupPushContact => '推送通知联系方式';

  @override
  String get setupAdvanced => '高级设置';

  @override
  String get setupCreateAccountAndContinue => '创建账户并继续';

  @override
  String get setupFinish => '完成设置';

  @override
  String get setupRestartRequired => '设置已完成。重启服务器后新的网络设置才会生效。';

  @override
  String get setupInvalidPort => '请输入 1 到 65535 之间的端口。';

  @override
  String get serverConfiguration => '服务器配置';

  @override
  String get serverConfigHint => '此服务器的网络设置。主机和端口修改会在重启后生效。';

  @override
  String get serverConfigSaved => '服务器设置已保存。';

  @override
  String get serverConfigSavedRestart => '服务器设置已保存。重启服务器后网络修改才会生效。';

  @override
  String get delegatedThread => '委派任务';

  @override
  String get setupMaxBodyBytes => '最大请求体字节数';

  @override
  String get setupInvalidMaxBodyBytes => '请输入 1048576 到 1073741824 之间的字节数。';

  @override
  String get localWebuiTitle => 'Web 界面';

  @override
  String get localWebuiHint =>
      '让网络中的浏览器在应用运行时使用此设备的内置服务器。流量不会加密，请只在受信任的网络中启用。它不能替代独立服务器。';

  @override
  String get localWebuiEnable => '启用 Web 界面';

  @override
  String get localWebuiPort => 'Web 界面端口';

  @override
  String get localWebuiPasswordNeeded => '启用 Web 界面前请先设置密码并启用两步验证。';

  @override
  String localWebuiRunningAt(int port) {
    return '此应用运行时，浏览器可在 http://<本机 IP>:$port 登录。';
  }

  @override
  String get computerUseTitle => '电脑控制';

  @override
  String get computerUseHint => '允许智能体查看并控制每个对话所在机器的桌面。同一时间只有一个对话可以控制一台机器。';

  @override
  String get computerUseEnabled => '允许智能体控制桌面';

  @override
  String get machineSharingTitle => '这台电脑';

  @override
  String get machineSharingHint =>
      '让另一台 Devinorium 服务器使用这台电脑运行智能体。配对后，服务器无需直接访问这台电脑的网络。';

  @override
  String get machineSharingEnable => '让这台电脑运行智能体';

  @override
  String get machineSharingStartup => '登录时自动启动机器共享';

  @override
  String get machineSharingRepair => '修复';

  @override
  String get machineSharingLogs => '共享日志';

  @override
  String get setPassword => '设置密码';

  @override
  String get apply => '应用';

  @override
  String get machinePairingReady => '在需要使用这台电脑的服务器上输入此配对码。';

  @override
  String get machinePairingNewCode => '新配对码';

  @override
  String get machinePairingShowCode => '显示配对码';

  @override
  String get machineSharingReadyToPair => '等待配对';

  @override
  String get stop => '停止';

  @override
  String get sshSetupTitle => '通过 SSH 设置';

  @override
  String get sshSetupHint => '在你要使用的 Linux 或 Mac 上安装或更新 Devinorium，然后回到这里完成配对。';

  @override
  String get sshHost => '机器地址';

  @override
  String get sshUsername => '用户名';

  @override
  String get sshPassword => '密码';

  @override
  String get sshPrivateKey => '私钥（可选）';

  @override
  String get sshCheckMachine => '检查机器';

  @override
  String get sshFingerprintHelp => '确认此主机密钥属于这台机器，然后安装并配对。';

  @override
  String get sshInstallPair => '安装并配对';

  @override
  String get thisComputer => '这台电脑';

  @override
  String get threadMachine => '机器';

  @override
  String get threadMachineLocked => '对话开始后无法更改机器';

  @override
  String get machineOffline => '离线';

  @override
  String get worktreeCleanupTitle => '工作树清理';

  @override
  String get worktreeCleanupDescription =>
      '自动删除不再使用的受管工作树。会话和分支会保留，继续会话时会重新创建工作树。';

  @override
  String get worktreeCleanupMerge => '合并请求合并后删除工作树';

  @override
  String get worktreeCleanupMergeDays => '合并后保留天数';

  @override
  String get worktreeCleanupIdle => '长时间未活动后删除工作树';

  @override
  String get worktreeCleanupIdleDays => '空闲天数';

  @override
  String get worktreeCleanupDisk => '磁盘空间不足时删除工作树';

  @override
  String get worktreeCleanupDiskThreshold => '达到此磁盘占用百分比开始清理';

  @override
  String get worktreeCleanupDiskTarget => '降至此磁盘占用百分比停止清理';

  @override
  String get worktreeCleanupInvalid => '请输入有效的清理设置。磁盘目标值必须低于阈值。';

  @override
  String get worktreeRemoved => '工作树已删除';

  @override
  String get worktreeDirtyWarning => '工作树有未提交的更改';

  @override
  String get worktreeUnpushedWarning => '工作树有未推送的提交';

  @override
  String get deleteWorktree => '删除工作树';

  @override
  String get deleteWorktreeConfirm => '删除此工作树？会话和分支会保留，继续会话时会重新创建工作树。';

  @override
  String get deleteWorktreeUnsafeConfirm => '此工作树有未保存或未推送的内容。仍要删除吗？';

  @override
  String get isolatedWorkspaces => '隔离工作区';

  @override
  String get isolatedWorkspacesDescription => '每个新会话都可以获得一个带独立屏幕的私有 Linux 容器。';

  @override
  String get isolationThisMachine => '本机';

  @override
  String get isolationIsolated => '隔离';

  @override
  String get isolationNeedsLinux => '需要一台装有 Incus 的 Linux 机器。';

  @override
  String get isolationPinnedMachine => '容器运行在会话所固定的 Linux 机器上。';

  @override
  String get isolationCannotRun => '本机无法运行隔离工作区。';

  @override
  String get isolationStartNewThread => '请在一台 Linux 机器上新建会话。';

  @override
  String get screenFailed => '这部分界面加载失败';
}
