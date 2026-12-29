// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Chinese (`zh`).
class AppLocalizationsZh extends AppLocalizations {
  AppLocalizationsZh([String locale = 'zh']) : super(locale);

  @override
  String agentStatusLabel(String status) {
    String _temp0 = intl.Intl.selectLogic(
      status,
      {
        'queued': '已排队',
        'active': '进行中',
        'pending': '待处理',
        'running': '运行中',
        'waiting': '等待中',
        'paused': '已暂停',
        'blocked': '受阻',
        'completed': '已完成',
        'cancelled': '已取消',
        'failed': '失败',
        'interrupted': '已中断',
        'accepted': '已接受',
        'applying': '正在应用',
        'applied': '已应用',
        'finished': '已结束',
        'expired': '已过期',
        'denied': '已拒绝',
        'skipped': '已跳过',
        'attention': '需要关注',
        'sending': '发送中',
        'delivered': '已送达',
        'unknown': '未知',
        'other': '$status',
      },
    );
    return '$_temp0';
  }

  @override
  String get agentMobileHostLimits => '本地任务在前台运行。持续 Shell 作业和定时任务需要桌面宿主。';

  @override
  String get agentVerificationCommand => '验证命令';

  @override
  String get agentCommandArguments => '参数（JSON 数组）';

  @override
  String get agentAddCheck => '添加检查';

  @override
  String get agentChildRoles => '允许子 Agent 角色';

  @override
  String get agentBudget => '任务预算';

  @override
  String get agentModelSteps => '模型步数';

  @override
  String get agentExtendBudget => '增加 25 步、100 次工具调用和一小时';

  @override
  String get agentMemoryAccess => '记忆访问权限';

  @override
  String get agentMemoryRead => '读取';

  @override
  String get agentMemoryWrite => '写入';

  @override
  String get agentGateway => 'Agent 网关';

  @override
  String get agentGatewayLocal => '本机宿主';

  @override
  String get agentGatewayRemote => '远程宿主';

  @override
  String get agentGatewayPair => '配对设备';

  @override
  String get agentGatewayDevice => '设备名称';

  @override
  String get agentGatewayToken => '设备凭据';

  @override
  String get agentGatewayFile => '项目文件';

  @override
  String get agentGatewayRequests => '设备请求';

  @override
  String get agentChannels => '通知渠道';

  @override
  String get agentChannelEndpoint => '投递 URL';

  @override
  String get agentChannelSecret => '签名密钥';

  @override
  String get agentChannelDelivery => '定时任务通知';

  @override
  String get agentAutomation => '自动化';

  @override
  String get agentScheduleTiming => '计划类型';

  @override
  String get agentScheduleOnce => '单次';

  @override
  String get agentScheduleInterval => '固定间隔';

  @override
  String get agentScheduleMinutes => '间隔（分钟）';

  @override
  String get agentScheduleFirst => '开始时间（含时区的 ISO 8601）';

  @override
  String get agentScheduleTimeout => '超时（分钟）';

  @override
  String get agentScheduleRetries => '推理失败后重试次数';

  @override
  String get agentScheduleStart => '活跃起始小时（0–23）';

  @override
  String get agentScheduleEnd => '活跃结束小时（0–23）';

  @override
  String get agentScheduleOverlap => '允许任务重叠';

  @override
  String get agentScheduleCatchUp => '错过执行后补跑一次';

  @override
  String get agentScheduleReuse => '复用此会话';

  @override
  String get agentAutomationCron => 'Cron 表达式（5 个字段）';

  @override
  String get agentAutomationZone => '时区';

  @override
  String get agentNoGitChanges => '已跟踪文件无改动';

  @override
  String get agentModelRetainResponse => '允许服务提供方保存回复以供恢复';

  @override
  String get agentModelRouting => '模型路由';

  @override
  String get agentModelContextLimit => '上下文窗口（token）';

  @override
  String get agentModelFallbackAdd => '添加备用模型';

  @override
  String get agentModelFallbackToCloud => '允许本地模型切换到云端';

  @override
  String get agentModelFallbackToLocal => '允许云端模型切换到本地';

  @override
  String get agentModelTools => '工具调用';

  @override
  String get agentModelImages => '图像输入';

  @override
  String get agentModelJson => '结构化输出';

  @override
  String get agentKeepSessionJobs => '运行结束后保留会话进程';

  @override
  String get agentProcessInput => '进程输入';

  @override
  String get agentSendProcessInput => '发送输入';

  @override
  String get agentProcessExitCode => '退出码';

  @override
  String get agentProcessStarting => '启动中';

  @override
  String get agentProcessRunning => '运行中';

  @override
  String get agentProcessStopping => '正在停止';

  @override
  String get agentProcessCompleted => '已完成';

  @override
  String get agentProcessFailed => '失败';

  @override
  String get agentProcessUnknown => '未知';

  @override
  String get agentPluginsTitle => '插件';

  @override
  String get agentPluginImport => '导入插件文件夹';

  @override
  String get agentPluginUpdate => '更新插件';

  @override
  String get agentPluginDesktopOnly => '需要桌面宿主';

  @override
  String get agentGoals => '持续任务';

  @override
  String get agentGoalOutcome => '目标';

  @override
  String get agentGoalFilePath => '验证文件';

  @override
  String get agentGoalExpectedText => '文件必须包含的文本';

  @override
  String get agentGoalStart => '开始任务';

  @override
  String get agentGoalChooseWorkspace => '请先为当前会话选择工作区。';

  @override
  String get agentGoalInput => '任务消息';

  @override
  String get agentGoalQueue => '排队';

  @override
  String get agentGoalSteer => '纠偏当前任务';

  @override
  String get agentApprove => '批准';

  @override
  String get agentDeny => '拒绝';

  @override
  String get agentApprovalRequested => '等待审批';

  @override
  String get agentWorkspace => '工作区';

  @override
  String get agentWorkspaceReauthorize => '重新选择原项目文件夹以恢复访问权限';

  @override
  String get agentChooseWorkspace => '选择项目文件夹';

  @override
  String get agentAppWorkspace => '使用应用工作区';

  @override
  String get agentDisconnectWorkspace => '断开工作区';

  @override
  String get agentWorkspaceClipped => '当前仅显示部分内容';

  @override
  String get agentWorkspaceArtifacts => '产物';

  @override
  String get agentWorkspaceConflict => '文件已更改。请重新打开以载入最新版本。';

  @override
  String get agentWorkspaceRoot => '项目根目录';

  @override
  String get agentProjectInstructions => '项目指令';

  @override
  String get appName => 'Flutter 应用模板';

  @override
  String get errorOccurred => '发生错误';

  @override
  String get backToHome => '返回首页';

  @override
  String get welcomeHome => '欢迎使用我的应用';

  @override
  String get ok => '确定';

  @override
  String get cancel => '取消';

  @override
  String get loading => '加载中';

  @override
  String get success => '成功';

  @override
  String get error => '错误';

  @override
  String get undo => '撤销';

  @override
  String get navHome => '首页';

  @override
  String get navService => '服务';

  @override
  String get navToolbox => '工具箱';

  @override
  String get navShowcase => '展示';

  @override
  String get navSetting => '设置';

  @override
  String get settingsTitle => 'YellowDog设置';

  @override
  String get smenuTheme => '主题';

  @override
  String get appearance => '外观';

  @override
  String get accentColor => '强调色';

  @override
  String get language => '语言';

  @override
  String get retry => '重试';

  @override
  String get lightTheme => '浅色';

  @override
  String get darkTheme => '深色';

  @override
  String get systemTheme => '系统';

  @override
  String get nslookupTitle => 'YellowDog NS查询';

  @override
  String get bmenuNSLookup => 'NS查询';

  @override
  String get bmenuBenchmark => '基准测试';

  @override
  String get bmenuDns => '服务器';

  @override
  String get bmenuMDns => 'mDNS';

  @override
  String get bmenuSettings => '设置';

  @override
  String get textLabelRRName => '名称';

  @override
  String get textHintRRName => 'DNS资源记录名称';

  @override
  String get textLabelRRType => '类型';

  @override
  String get textHintRRType => 'DNS资源记录类型';

  @override
  String get textLabelRRClass => '类别';

  @override
  String get textHintRRClass => 'DNS类别';

  @override
  String get textLabelRRData => '数据';

  @override
  String get textLabelRRTimeToLive => 'TTL';

  @override
  String get textLabelProtocol => '协议';

  @override
  String get textHintProtocol => 'DNS查询协议';

  @override
  String get textLabelServer => '域名服务器';

  @override
  String get textHintServer => 'DNS服务器，例如 8.8.8.8#53 或 2001:4860:4860::8888#53';

  @override
  String get textLabelECS => 'ECS';

  @override
  String get textHintECS => 'EDNS客户端子网';

  @override
  String get textLabelDNSSEC => 'DNSSEC';

  @override
  String get buttonLookup => '查询';

  @override
  String get labelAnswer => '回答';

  @override
  String get buttonClearResult => '清除结果';

  @override
  String get benchmarkTitle => 'YellowDog基准测试';

  @override
  String get textLabelSourceFile => '源文件';

  @override
  String get buttonManageSourceFile => '管理文件';

  @override
  String get textLabelConcurrencyClients => '并发客户端';

  @override
  String get textHintConcurrencyClients => '例如10';

  @override
  String get textLabelNTimes => 'N次';

  @override
  String get textHintNTimes => '例如10';

  @override
  String get buttonBenchmark => '运行基准测试';

  @override
  String get labelBenchmarkResult => '基准测试结果';

  @override
  String get labelError => '错误';

  @override
  String get buttonAtRunning => '运行中';

  @override
  String get nameServerTitle => 'YellowDog名称服务器';

  @override
  String get nameServerSecondaryTitle => '实时日志';

  @override
  String get textLabelServerPort => '服务器端口';

  @override
  String get textHintServerPort => '例如53';

  @override
  String get textLabelForwarderAddress => '转发地址';

  @override
  String get textHintForwarderAddress => '例如8.8.8.8';

  @override
  String get textLabelForwarderPort => '转发端口';

  @override
  String get textHintForwarderPort => '例如53';

  @override
  String get buttonStartServer => '启动服务器';

  @override
  String get buttonStopServer => '停止服务器';

  @override
  String get smenuAppearance => '外观';

  @override
  String get smenuColorTheme => '颜色主题';

  @override
  String get smenuBenchmark => '基准测试';

  @override
  String get smenuSourceFile => '源文件';

  @override
  String get titleSelectAppearance => '选择外观';

  @override
  String get titleSelectColorTheme => '选择颜色主题';

  @override
  String get benchmarkSourceTitle => '基准测试来源';

  @override
  String get smenuAddFile => '添加文件';

  @override
  String get labelLoading => '加载中';

  @override
  String get addBenchmarkSourceTitle => '添加基准测试来源';

  @override
  String get editBenchmarkSourceTitle => '编辑基准测试来源';

  @override
  String get showBenchmarkSourceTitle => '显示基准测试来源';

  @override
  String get textLabelSourceFileName => '名称';

  @override
  String get textHintSourceFileName => '例如：前10条记录';

  @override
  String get textLabelSourceFileContent => '内容';

  @override
  String get textHintSourceFileContent =>
      '例如：\nwww.example.com A\nexample.com CNAME';

  @override
  String get buttonAddSourceFile => '添加';

  @override
  String get buttonEditSourceFile => '编辑';

  @override
  String get buttonUpdateSourceFile => '更新';

  @override
  String get buttonDeleteSourceFile => '删除';

  @override
  String get mdnsTitle => '多播DNS';

  @override
  String get mdnsTitleSecondary => 'mDNS结果';

  @override
  String get mdnsTabTitleQuery => '查询';

  @override
  String get mdnsTabTitleListen => '监听';

  @override
  String get mdnsQueryForm => '查询表单';

  @override
  String get mdnsListenForm => '监听MDNS消息';

  @override
  String get required => '必填';

  @override
  String get invalidAddress => '无效的地址';

  @override
  String get invalidPort => '无效的端口';

  @override
  String get start => '开始';

  @override
  String get stop => '停止';

  @override
  String get pause => '暂停';

  @override
  String get resume => '继续';

  @override
  String get clear => '清除';

  @override
  String get noData => '无数据';

  @override
  String get smenuYellowDog => 'YellowDog';

  @override
  String get smenuSmenuYellowDog => '关于YellowDog';

  @override
  String get titleAboutYellowDog => '关于YellowDog';

  @override
  String get aboutYellowDog => '纪念YellowDog，1988 - 1990';

  @override
  String get aboutYellowDog2 => '你是一只强壮、聪明、忠诚的狗';

  @override
  String get deviceInfo => 'Device Info';

  @override
  String get wifiInfo => 'Wifi Info';

  @override
  String get account => 'Account';

  @override
  String get accountRefresh => 'Refresh accounts';

  @override
  String get accountSecretMissing => 'Account secret missing';

  @override
  String get monitorTitle => 'Monitor';

  @override
  String get monitorAddHost => 'Add Host';

  @override
  String get monitorDiscovering => 'Scanning network...';

  @override
  String get monitorNoHosts =>
      'No hosts found. Add one manually or start an agent on your network.';

  @override
  String get monitorCpu => 'CPU';

  @override
  String get monitorMemory => 'Memory';

  @override
  String get monitorGpu => 'GPU';

  @override
  String get monitorNetwork => 'Network';

  @override
  String get monitorDisk => 'Disk';

  @override
  String get monitorConnecting => 'Connecting...';

  @override
  String get monitorConnected => 'Connected';

  @override
  String get monitorDisconnected => 'Disconnected';

  @override
  String get monitorError => 'Unreachable';

  @override
  String monitorLoadAvg(String one, String five, String fifteen) {
    return 'Load: $one, $five, $fifteen';
  }

  @override
  String monitorSwap(String percent) {
    return 'Swap: $percent%';
  }

  @override
  String monitorGpuTemp(String temp) {
    return '$temp°C';
  }

  @override
  String get monitorHostIp => 'IP Address';

  @override
  String get monitorHostPort => 'Port';

  @override
  String get monitorHostPortDefault => 'Default: 9723';

  @override
  String get monitorRemoveHost => 'Remove Host';

  @override
  String monitorRemoveHostConfirm(String hostname) {
    return 'Remove $hostname from the list?';
  }

  @override
  String get monitorTrustTitle => 'Trust this agent?';

  @override
  String get monitorTrustBody =>
      'Verify this fingerprint matches the agent\'s terminal output.';

  @override
  String get monitorTrustAction => 'Trust';

  @override
  String get monitorCertMismatchTitle => 'Certificate changed!';

  @override
  String get monitorCertMismatchBody =>
      'The agent\'s certificate has changed since you last connected. This could indicate a security issue.';

  @override
  String get monitorReTrust => 'Trust Anyway';

  @override
  String monitorVersionWarning(String version) {
    return 'Agent v$version — update available';
  }

  @override
  String get ttsDatasetTitle => 'TTS Dataset';

  @override
  String get ttsDatasetRefresh => 'Refresh';

  @override
  String get ttsDatasetProjectName => 'Project name';

  @override
  String get ttsDatasetSpeaker => 'Speaker';

  @override
  String get ttsDatasetLanguage => 'Language';

  @override
  String get ttsDatasetLicense => 'License';

  @override
  String get ttsDatasetCreateProject => 'Create project';

  @override
  String get ttsDatasetEnglishUs => 'English (US)';

  @override
  String get ttsDatasetChineseMandarin => 'Chinese (Mandarin)';

  @override
  String get ttsDatasetCancel => 'Cancel';

  @override
  String get ttsDatasetNoProjects => 'No projects yet';

  @override
  String get ttsDatasetProjectNotFound => 'Project not found';

  @override
  String get ttsDatasetRemoveProject => 'Remove project';

  @override
  String ttsDatasetRemoveProjectConfirm(String name) {
    return 'Remove $name from the TTS dataset projects?';
  }

  @override
  String get ttsDatasetNoProjectSelected => 'No project selected';

  @override
  String get ttsDatasetNotValidated => 'Not validated';

  @override
  String ttsDatasetValidationBlocking(int count) {
    return '$count blocking';
  }

  @override
  String get ttsDatasetReady => 'Ready';

  @override
  String get ttsDatasetProjects => 'Projects';

  @override
  String get ttsDatasetPrompts => 'Prompts';

  @override
  String get ttsDatasetAcceptedClips => 'Accepted clips';

  @override
  String get ttsDatasetValidation => 'Validation';

  @override
  String get ttsDatasetValidate => 'Validate';

  @override
  String get ttsDatasetExportZip => 'Export ZIP';

  @override
  String get ttsDatasetTrainingText => 'Training text';

  @override
  String get ttsDatasetSelectedText => 'Selected text';

  @override
  String get ttsDatasetRecordAudio => 'Record audio';

  @override
  String get ttsDatasetClearRecording => 'Clear recording';

  @override
  String get ttsDatasetPlayRecording => 'Play recording';

  @override
  String get ttsDatasetStopRecording => 'Stop recording';

  @override
  String get ttsDatasetRecorded => 'Recorded';

  @override
  String get ttsDatasetNeedsAudio => 'Need audio';

  @override
  String get ttsDatasetMicrophoneDenied => 'Microphone permission denied';

  @override
  String get ttsDatasetNoRecordingToPlay => 'No recording to play';

  @override
  String get ttsDatasetPlaybackUnavailable => 'Could not play recording';

  @override
  String get backplaneTitle => 'Backplane';

  @override
  String get settingsChatGroup => 'Chat';

  @override
  String get settingsAgentMenu => 'Agent';

  @override
  String get backplaneServiceUrl => 'Service URL';

  @override
  String get backplaneAccount => 'Service account token';

  @override
  String get backplaneSelectAccount => 'Select an account';

  @override
  String get backplaneMissingAccount =>
      'The selected account is unavailable. Manage Service Accounts.';

  @override
  String get backplaneManageAccounts => 'Manage Service Accounts';

  @override
  String get backplaneProtocol => 'LLM protocol';

  @override
  String get backplaneResponses => 'OpenAI Responses';

  @override
  String get backplaneCompletions => 'Chat Completions';

  @override
  String get backplaneMcpEnabled => 'Enable MCP tools';

  @override
  String get backplaneSave => 'Save';

  @override
  String get backplaneLoadModels => 'Load Models';

  @override
  String get backplaneRefreshTools => 'Refresh Tools';

  @override
  String get backplaneModels => 'Discovered models';

  @override
  String get backplaneTools => 'Discovered tools';

  @override
  String get backplaneNoModels => 'No models discovered';

  @override
  String get backplaneNoTools => 'No tools discovered';

  @override
  String get backplaneSaveBeforeDiscovery => 'Save changes before discovery.';

  @override
  String get backplaneInvalidUrl =>
      'Enter an HTTP or HTTPS service URL without credentials, query, or fragment.';

  @override
  String get backplaneManagedConnection => 'Managed Backplane connection';

  @override
  String get backplaneManagedTools => 'Managed Backplane tools';

  @override
  String get backplaneManagedBy => 'Managed by Backplane';

  @override
  String get backplaneEnabled => 'Enabled';

  @override
  String get backplaneDisabled => 'Disabled';

  @override
  String get backplaneModelsLoadFailed => 'Could not load Backplane models';

  @override
  String get backplaneToolsRefreshFailed => 'Could not refresh Backplane tools';

  @override
  String get compassTitle => '指南针';

  @override
  String get compassMagneticNorth => '磁北';

  @override
  String get compassWaitingForSensor => '正在等待指南针读数…';

  @override
  String get compassUnavailable => '此设备没有指南针所需的传感器。';

  @override
  String get compassUnsupportedPlatform => '指南针仅在 Android 和 iOS 上可用。';

  @override
  String get compassSensorError => '无法读取指南针，请重试。';

  @override
  String get compassCalibrationNeeded => '建议校准';

  @override
  String get compassHelpTitle => '指南针使用与校准';

  @override
  String get compassHelpBody => '请将手机平放，并远离金属和磁性配件。提示校准时，缓慢移动手机画“8”字。读数以磁北为基准。';

  @override
  String get compassDirectionNorth => '北';

  @override
  String get compassDirectionNorthEast => '东北';

  @override
  String get compassDirectionEast => '东';

  @override
  String get compassDirectionSouthEast => '东南';

  @override
  String get compassDirectionSouth => '南';

  @override
  String get compassDirectionSouthWest => '西南';

  @override
  String get compassDirectionWest => '西';

  @override
  String get compassDirectionNorthWest => '西北';

  @override
  String compassHeadingReadout(int degrees, String direction) {
    return '$degrees° · $direction';
  }

  @override
  String get audioServiceTitle => 'Audio';

  @override
  String get audioServiceDescription =>
      'ASR speech recognition and TTS speech synthesis';

  @override
  String get audioTtsTab => 'Text to Speech (TTS)';

  @override
  String get audioAsrTab => 'Speech to Text (ASR)';

  @override
  String get audioTextInputHint => 'Enter text to convert to speech…';

  @override
  String get audioSynthesizeButton => 'Synthesize';

  @override
  String get audioSynthesizing => 'Synthesizing audio…';

  @override
  String get audioVoiceLabel => 'Voice';

  @override
  String get audioModelLabel => 'Model';

  @override
  String get audioPlayButton => 'Play';

  @override
  String get audioPauseButton => 'Pause';

  @override
  String get audioStopButton => 'Stop';

  @override
  String get audioSaveButton => 'Export Audio';

  @override
  String get audioRecordButton => 'Record';

  @override
  String get audioStopRecordButton => 'Stop & Transcribe';

  @override
  String get audioUploadButton => 'Pick Audio File';

  @override
  String get audioTranscribing => 'Transcribing audio…';

  @override
  String get audioTranscriptionResult => 'Transcription Result';

  @override
  String get audioCopySuccess => 'Copied to clipboard';

  @override
  String get audioClear => 'Clear';

  @override
  String get audioSettingsTitle => 'Audio Settings';

  @override
  String get audioSettingsProvider => 'Provider';

  @override
  String get audioSettingsBackplanePreset => 'Backplane (Default)';

  @override
  String get audioSettingsCustomOpenAi => 'Custom OpenAI-Compatible';

  @override
  String get audioSettingsBaseUrl => 'Base URL';

  @override
  String get audioSettingsAccount => 'Service Account';

  @override
  String get audioSettingsUseDummyToken =>
      'Use dummy token (for unauthenticated local APIs)';

  @override
  String get audioSettingsTtsModel => 'Default TTS Model';

  @override
  String get audioSettingsTtsVoice => 'Default TTS Voice';

  @override
  String get audioSettingsTtsSpeed => 'Speech Speed';

  @override
  String get audioSettingsTtsFormat => 'Audio Format';

  @override
  String get audioSettingsAsrModel => 'Default ASR Model';

  @override
  String get audioSettingsAsrLanguage => 'Language Code (e.g. en, zh)';

  @override
  String get audioSettingsResetButton => 'Reset to Backplane Defaults';

  @override
  String get audioSettingsSaveButton => 'Save Settings';

  @override
  String get cameraTitle => '相机';

  @override
  String get cameraNoHardwareTitle => '没有可用相机';

  @override
  String get cameraNoHardwareDescription => '当前设备未检测到相机硬件，或相机暂时不可用。';

  @override
  String get cameraBackToToolbox => '返回工具箱';

  @override
  String get cameraErrorTitle => '相机错误';

  @override
  String get editorTitle => '编辑器';

  @override
  String get editorNew => '新建';

  @override
  String get editorOpen => '打开';

  @override
  String get editorSave => '保存';

  @override
  String get editorSaveAs => '另存为';

  @override
  String get editorUndo => '撤销';

  @override
  String get editorRedo => '重做';

  @override
  String get editorUnsaved => '未保存的修改';

  @override
  String get editorConfirmTitle => '保存修改？';

  @override
  String get editorConfirmMessage => '继续而不保存将丢失当前修改。';

  @override
  String get editorDiscard => '放弃';

  @override
  String get editorCancel => '取消';

  @override
  String get editorUnsupportedEncoding => '此文件不是有效的 UTF-8 文本。';

  @override
  String get editorBinaryFile => '此文件包含二进制数据，无法编辑。';

  @override
  String get editorTooLarge => '文件过大。请选择小于 16 MiB 的文件。';

  @override
  String get editorReadFailed => '无法打开文件，已保留当前文档。';

  @override
  String get editorWriteFailed => '无法保存文件，已保留当前修改。';

  @override
  String get activityMonitorTitle => '活动监视器';

  @override
  String get activityMonitorUnsupported =>
      '活动监视器目前支持 Intel 和 Apple Silicon 的 macOS 设备，以及 x86_64 和 ARM64 的 Linux 设备。';

  @override
  String get activityMonitorLoading => '正在采集设备活动…';

  @override
  String get activityMonitorFailed => '无法读取设备活动，请重试。';

  @override
  String get activityMonitorSampling => '实时 · 每秒刷新';

  @override
  String get activityMonitorPaused => '采样已暂停';

  @override
  String get activityMonitorUnavailable => '不可用';

  @override
  String get activityMonitorWaiting => '等待下一次采样';

  @override
  String get activityMonitorCpu => 'CPU';

  @override
  String get activityMonitorMemory => '内存';

  @override
  String get activityMonitorDisk => '磁盘活动';

  @override
  String get activityMonitorNetwork => '网络活动';

  @override
  String get activityMonitorGpu => 'GPU';

  @override
  String get activityMonitorProcesses => '进程与线程';

  @override
  String get activityMonitorUsed => '已用';

  @override
  String get activityMonitorTotal => '物理内存';

  @override
  String get activityMonitorWired => '不可分页内存';

  @override
  String get activityMonitorCompressed => '压缩内存';

  @override
  String get activityMonitorSwap => '交换空间 已用 / 总量';

  @override
  String get activityMonitorPressure => '内存压力';

  @override
  String get activityMonitorPressureNormal => '正常';

  @override
  String get activityMonitorPressureWarning => '警告';

  @override
  String get activityMonitorPressureCritical => '严重';

  @override
  String get activityMonitorRead => '读取';

  @override
  String get activityMonitorWrite => '写入';

  @override
  String get activityMonitorReceived => '接收';

  @override
  String get activityMonitorSent => '发送';

  @override
  String get activityMonitorProcessCount => '进程数';

  @override
  String get activityMonitorThreadCount => '线程数';

  @override
  String get activityMonitorPartialThreads => '线程数仅包含可读取的进程。';

  @override
  String activityMonitorPerformanceCore(int id) {
    return '性能核心 P$id';
  }

  @override
  String activityMonitorEfficiencyCore(int id) {
    return '能效核心 E$id';
  }

  @override
  String activityMonitorCore(int id) {
    return '核心 $id';
  }

  @override
  String get activityMonitorHistory => '最近采样';

  @override
  String activityMonitorUpdated(String time) {
    return '更新于 $time';
  }

  @override
  String get activityMonitorGpuUnavailable => '此设备未提供 GPU 活动数据。';

  @override
  String get activityMonitorTelemetry => '系统遥测';

  @override
  String get activityMonitorThisDevice => '当前设备';

  @override
  String get activityMonitorLogicalCores => '逻辑核心';

  @override
  String get activityMonitorSamples => '采样数';

  @override
  String get activityMonitorCpuHistory => 'CPU 历史';

  @override
  String get activityMonitorCoreLoad => '核心负载';

  @override
  String get activityMonitorGpuHistory => 'GPU 历史';

  @override
  String get activityMonitorUser => '用户';

  @override
  String get activityMonitorSystem => '系统';

  @override
  String get activityMonitorIdle => '空闲';

  @override
  String get activityMonitorAppMemory => '应用内存';

  @override
  String get activityMonitorCachedFiles => '缓存文件';

  @override
  String get activityMonitorSwapUsed => '已用交换空间';

  @override
  String get activityMonitorSwapTotal => '交换空间总量';

  @override
  String get activityMonitorBytes => '字节';

  @override
  String get activityMonitorOperations => '次数';

  @override
  String get activityMonitorPackets => '数据包';

  @override
  String get activityMonitorEarlier => '较早';

  @override
  String get activityMonitorNow => '现在';

  @override
  String get activityMonitorPause => '暂停';

  @override
  String get activityMonitorResume => '继续';

  @override
  String get activityMonitorDataSources => '数据来源与统计口径';

  @override
  String get activityMonitorDataNotes =>
      '数据来自操作系统原生计数器。CPU 使用率与 I/O 速率根据相邻采样差值和单调时钟计算。首个样本仅建立基线，未知值保持不可用。曲线保留最近 60 个样本，缺失数据或计数器重置后重新开始。核心类型仅在系统提供时显示。暂停或离开此页面会停止采样。';

  @override
  String get activityMonitorMemoryNotes =>
      '应用内存与缓存文件按原生 VM 计数估算，可能与其他监视器存在差异。内存压力展示系统报告的等级，并非百分比。';

  @override
  String get activityMonitorCumulative => '累计';

  @override
  String get activityMonitorRate => '速率';

  @override
  String activityMonitorHistoryWindow(int count) {
    return '最近 $count / 60 个样本 · 每秒采样';
  }

  @override
  String get show => '显示';

  @override
  String get hide => '隐藏';

  @override
  String get exit => '退出';

  @override
  String get add => 'Add';

  @override
  String get edit => '编辑';

  @override
  String get delete => '删除';

  @override
  String get save => 'Save';

  @override
  String get close => 'Close';

  @override
  String get reload => 'Reload';

  @override
  String get copy => 'Copy';

  @override
  String get destinationTerminal => 'Terminal';

  @override
  String get destinationWebTerminal => 'Web Terminal';

  @override
  String get destinationSetting => '设置';

  @override
  String get smenuSSH => 'SSH';

  @override
  String get sshHost => 'Host';

  @override
  String get titleSSHHost => 'SSH Host';

  @override
  String get addSshHost => 'Add SSH Host';

  @override
  String get editSshHost => 'Edit SSH Host';

  @override
  String get sshKey => 'SSH Key';

  @override
  String get titleSSHKey => 'SSH Key';

  @override
  String get addSshKey => 'Add SSH Key';

  @override
  String get showPublicKey => 'Show Public Key';

  @override
  String get sshKeyNameLabel => 'Name';

  @override
  String get sshKeyNameHint => 'Name of your SSH Key';

  @override
  String get sshKeyContentLabel => 'Key Content';

  @override
  String get sshKeyGenerate => 'Generate SSH Key';

  @override
  String get sshKeyImport => '从文件导入';

  @override
  String get sshKeyImportError => '无法读取私钥文件。请选择非空的 UTF-8 文本文件。';

  @override
  String get deleteSshKeyMessage =>
      'Are you sure you want to delete this SSH Key?';

  @override
  String get publicKey => 'Public Key';

  @override
  String get sshHostHostLabel => 'Host';

  @override
  String get sshHostHostnameLabel => 'Hostname';

  @override
  String get sshHostPortLabel => 'Port';

  @override
  String get sshHostUsernameLabel => 'Username';

  @override
  String get sshHostIdentifyTypeLabel => 'Identify Type';

  @override
  String get sshHostIdentityTypePassword => 'Password';

  @override
  String get sshHostIdentityTypePrivateKey => 'Private Key';

  @override
  String get sshHostPasswordLabel => 'Password';

  @override
  String get sshHostPrivateKeyLabel => 'Private Key';

  @override
  String get deleteSshHostMessage =>
      'Are you sure you want to delete this SSH Host?';

  @override
  String get sshHostKeyTitle => '信任 SSH 主机密钥？';

  @override
  String get sshHostKeyTrust => '信任并连接';

  @override
  String sshHostKeyPrompt(
      String hostname, int port, String type, String fingerprint) {
    return '尚未信任 $hostname:$port 的身份。\n\n$type\n$fingerprint\n\n请先与服务器管理员核对指纹，再确认信任。';
  }

  @override
  String get terminalTitle => '终端';

  @override
  String get terminalConfigurationTitle => '终端配置';

  @override
  String get terminalPreferencesTitle => '终端偏好';

  @override
  String get terminalEnvironmentTitle => '环境变量';

  @override
  String get shellProfilesTitle => 'Shell 配置';

  @override
  String get terminalBrowserUnsupported =>
      '请使用 Android、iOS、macOS、Linux 或 Windows 应用中的终端。';

  @override
  String get jsonLogInspectorTitle => 'JSON 日志检查器';

  @override
  String get optionKeyBehavior => 'Option 键行为';

  @override
  String get optionKeyBehaviorLeftMeta => '左侧 Meta';

  @override
  String get optionKeyBehaviorBothMeta => '两侧 Meta';

  @override
  String get optionKeyBehaviorNormal => '正常';

  @override
  String get optionKeyBehaviorDescription => 'Meta 发送 Esc + 按键；正常模式输入特殊字符。';

  @override
  String get closeTabConfirmTitle => '关闭标签页？';

  @override
  String closeTabConfirmMessage(String title) {
    return '“$title” 中有正在运行的程序。关闭标签页将终止它。';
  }

  @override
  String get quitConfirmTitle => '退出 GSMLG？';

  @override
  String quitConfirmMessage(int count, String titles) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个标签页中有正在运行的程序：',
      one: '1 个标签页中有正在运行的程序：',
    );
    return '$_temp0\n$titles\n\n退出将终止这些程序。';
  }

  @override
  String get quit => '退出';

  @override
  String get logCenterTitle => '日志中心';

  @override
  String get logCenterAllLogs => '全部日志';

  @override
  String get logCenterSystemLogs => '系统';

  @override
  String get logCenterRefresh => '刷新';

  @override
  String get logCenterMaintenance => '日志维护';

  @override
  String get logCenterPruneAction => '删除旧数据…';

  @override
  String get logCenterPruneTitle => '删除旧数据';

  @override
  String get logCenterPruneMessage => '删除早于指定天数的记录，此操作无法撤销。';

  @override
  String get logCenterPruneDone => '日志清理完成';

  @override
  String logCenterPruneFailed(String error) {
    return '清理失败：$error';
  }

  @override
  String get logCenterApiLogs => 'API';

  @override
  String get logCenterAgentLogs => '智能体';

  @override
  String get logCenterUsageLogs => '使用情况';

  @override
  String get logCenterPruneDaysLabel => '早于（天）';

  @override
  String get logCenterPruneDaysInvalid => '请输入不小于 1 的整数天数';

  @override
  String get logCenterPruneScopeCurrent => '仅当前标签页';

  @override
  String get logCenterPruneScopeAll => '全部日志类型';

  @override
  String get logCenterPruneConfirm => '删除';

  @override
  String get logCenterExportAction => '导出 JSONL…';

  @override
  String logCenterExportDone(String path) {
    return '已导出到 $path';
  }

  @override
  String logCenterExportFailed(String error) {
    return '导出失败：$error';
  }

  @override
  String get logFilterCategoryAll => '分类：全部';

  @override
  String get logFilterErrorsOnly => '仅错误';

  @override
  String get logFilterMethodAll => '方法：全部';

  @override
  String get logApiRequest => '请求';

  @override
  String get logApiResponse => '响应';

  @override
  String get logApiHeaders => '请求头';

  @override
  String get logApiBody => '正文';

  @override
  String get logApiNoBody => '无正文';

  @override
  String get logApiNoResponse => '未记录响应';

  @override
  String get logApiBodyBase64 => '二进制正文（base64）';

  @override
  String get logApiBodyTruncated => '已截断为前 1 MiB';

  @override
  String get logApiError => '错误';

  @override
  String get logApiAborted => '已中止';

  @override
  String get logApiCopyJsonl => '复制 JSONL';

  @override
  String get logApiCopied => '已复制到剪贴板';

  @override
  String get logAgentRunTitle => '智能体运行';

  @override
  String get logAgentRunEmpty => '此运行没有记录的事件';

  @override
  String logDetailLoadFailed(String error) {
    return '加载失败：$error';
  }

  @override
  String logAgentConversation(String id) {
    return '会话 $id';
  }

  @override
  String logAgentEventCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个事件',
    );
    return '$_temp0';
  }

  @override
  String get agentsTitle => '智能体';

  @override
  String get agentsNewAgent => '新建智能体';

  @override
  String get agentsOtherChats => '其他对话';

  @override
  String get agentsHistory => '历史';

  @override
  String get agentsMore => '更多';

  @override
  String get agentsDeleteTitle => '删除智能体？';

  @override
  String agentsDeleteMessage(String name) {
    return '删除“$name”？它的对话将移到其他对话。';
  }

  @override
  String get agentsNewChat => '新对话';

  @override
  String get agentsNoSessions => '还没有与此智能体的对话';

  @override
  String get agentsNotFound => '未找到智能体';

  @override
  String get agentsSessionsTitle => '对话';

  @override
  String get agentEditorCreateTitle => '新建智能体';

  @override
  String get agentEditorEditTitle => '编辑智能体';

  @override
  String get agentEditorProfile => '资料';

  @override
  String get agentEditorName => '名称';

  @override
  String get agentEditorNameRequired => '名称为必填项';

  @override
  String get agentEditorAvatar => '头像';

  @override
  String get agentEditorAvatarHint => '一个表情符号';

  @override
  String get agentEditorDescription => '描述';

  @override
  String get agentEditorInstructions => '指令';

  @override
  String get agentEditorInstructionsHint => '你是一个乐于助人的助手……';

  @override
  String get agentEditorModelSettings => '模型设置';

  @override
  String get agentEditorThinking => '思考';

  @override
  String get agentEditorThinkingDescription => '显示模型的推理过程';

  @override
  String get agentEditorTools => '工具';

  @override
  String get agentEditorAllTools => '全部工具';

  @override
  String get agentEditorAllToolsDescription => '智能体可以调用所有可用工具';

  @override
  String get agentModelTitle => '模型';

  @override
  String get agentModelSelectLocal => '选择本地模型';

  @override
  String get agentModelLocal => '本地模型';

  @override
  String get agentModelNone => '没有已配置的模型';

  @override
  String get agentModelNoneDescription => '请在设置中配置本地或远程模型。';

  @override
  String get agentModelTemperature => '温度';

  @override
  String get agentModelTemperatureDescription => '越高越有创意';

  @override
  String get agentModelTemperatureHelp => '0 = 确定性，2 = 非常有创意';

  @override
  String get agentModelTopK => 'Top-K';

  @override
  String get agentModelTopKDescription => '采样多样性';

  @override
  String get agentModelTopKHelp => '越低越集中，越高越多样';

  @override
  String get agentEditorSaveFailed => '无法保存智能体，请重试。';

  @override
  String get secrethubAgentTitle => 'SecretHub 代理';

  @override
  String get secrethubAgentSubtitle => '将此设备连接到 SecretHub Core 服务';

  @override
  String get secrethubCoreUrl => 'Core 地址';

  @override
  String get secrethubTrust => '服务器信任';

  @override
  String get secrethubTrustSystem => '系统证书';

  @override
  String get secrethubTrustPinned => '固定 CA 证书';

  @override
  String get secrethubPinnedCa => 'CA 证书（PEM）';

  @override
  String get secrethubSecrets => '密钥';

  @override
  String get secrethubSecretsHint => '将应用内别名映射到 SecretHub 中的密钥路径。';

  @override
  String get secrethubAlias => '别名';

  @override
  String get secrethubPath => '密钥路径';

  @override
  String get secrethubAllowOffline => '允许离线访问';

  @override
  String get secrethubAddSecret => '添加密钥';

  @override
  String get secrethubSaved => '已保存 SecretHub 代理设置';

  @override
  String get secrethubErrorCoreUrl => '请输入带主机名的 https:// Core 地址。';

  @override
  String get secrethubErrorPinnedCa =>
      '请粘贴 PEM 证书（-----BEGIN CERTIFICATE-----）。';

  @override
  String get secrethubErrorBinding => '每个密钥都需要别名和路径。';

  @override
  String get secrethubErrorDuplicate => '别名不能重复。';

  @override
  String get secrethubStatus => '状态';

  @override
  String get secrethubNativePlugin => '原生插件';

  @override
  String get secrethubNativeUnavailable => '不可用';

  @override
  String get secrethubConnect => '连接 SecretHub';

  @override
  String get secrethubFetch => '获取密钥';

  @override
  String get secrethubPendingPlugin => '等待插件支持（gsmlg-app/secrethub_agent#1）';

  @override
  String get tabGroupUngrouped => '未分组';

  @override
  String get tabGroupMoveTo => '移到分组';

  @override
  String get tabGroupNew => '新建分组…';

  @override
  String get tabGroupRemove => '移出分组';

  @override
  String get tabGroupRename => '重命名分组…';

  @override
  String get tabGroupClose => '关闭分组';

  @override
  String get tabGroupNameHint => '分组名称';

  @override
  String get tabRename => '重命名…';

  @override
  String get tabGroupCloseConfirmTitle => '关闭分组？';

  @override
  String tabGroupCloseConfirmMessage(int count, String titles) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '该分组中有 $count 个标签页正在运行程序：',
    );
    return '$_temp0\n$titles\n\n关闭分组将终止这些程序。';
  }

  @override
  String get zmodemDownloads => '下载 (sz)';

  @override
  String get zmodemDownloadModeFolder => '保存到文件夹';

  @override
  String get zmodemDownloadModeAsk => '每次询问保存位置';

  @override
  String get zmodemDownloadFolder => '下载文件夹';

  @override
  String get zmodemSystemDownloads => '系统下载文件夹';

  @override
  String get zmodemChooseFolder => '选择…';

  @override
  String get zmodemReset => '重置';

  @override
  String get zmodemCancel => '取消';

  @override
  String zmodemSavedTo(String path) {
    return '已保存到 $path';
  }

  @override
  String zmodemSavedFiles(int count, String folder) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '已保存 $count 个文件到 $folder',
    );
    return '$_temp0';
  }

  @override
  String zmodemUploaded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '已上传 $count 个文件',
    );
    return '$_temp0';
  }

  @override
  String zmodemSkippedExisting(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '远端已存在 $count 个文件，已跳过（使用 rz -y 覆盖）',
      one: '远端已存在 $name，已跳过（使用 rz -y 覆盖）',
    );
    return '$_temp0';
  }

  @override
  String get zmodemCancelled => '传输已取消';

  @override
  String zmodemFailed(String reason) {
    return '传输失败：$reason';
  }

  @override
  String get zmodemShowInFinder => '在访达中显示';

  @override
  String zmodemFileOf(int index, int count) {
    return '第 $index/$count 个';
  }

  @override
  String get tabGroupSelected => '分组所选标签页';

  @override
  String get sessionSnapshots => '已保存标签页与历史';

  @override
  String get sessionSaveWorkspace => '保存整个工作区';

  @override
  String get sessionSaveGroup => '保存分组';

  @override
  String get sessionRestore => '恢复';

  @override
  String get sessionReplace => '替换';

  @override
  String get sessionAppend => '追加';

  @override
  String get sessionRestorePrompt => '是否恢复上次打开的标签页？';

  @override
  String get sessionLater => '稍后';

  @override
  String get sessionExitHistory => '最近退出快照';

  @override
  String get sessionRecovery => '崩溃恢复';

  @override
  String get sessionManualSaved => '手动保存';

  @override
  String get sessionNoSnapshots => '暂无保存的会话。';

  @override
  String get sessionSnapshotName => '名称';

  @override
  String get sessionTargetGroup => '目标分组';

  @override
  String get sessionNewGroup => '新建分组';

  @override
  String get sessionRestoreDescription =>
      '恢复会新建会话，不包含历史输出。替换分组仅关闭目标分组，替换工作区会关闭全部标签页。';

  @override
  String get sessionUnavailable => '此标签页暂时无法恢复，原配置已保留。';

  @override
  String get sessionDirectory => '工作目录';

  @override
  String get sessionProfile => 'Shell 配置';

  @override
  String get sessionHost => 'SSH 主机';

  @override
  String get sessionPersistenceError => '无法保存标签页，请检查存储权限并重试。';

  @override
  String get sessionDeleteConfirm => '删除此手动保存的会话？';

  @override
  String get sessionSaved => '会话已保存';

  @override
  String get sessionStorageUnavailable => '无法打开会话存储，已有文件已保留。';

  @override
  String get sessionSecureStorageUnavailable => '无法读取凭据，请解锁或修复安全存储后重试。';

  @override
  String get sessionRestoreFailed => '恢复失败';

  @override
  String sessionDetails(int tabs, int groups) {
    return '$tabs 个标签页 · $groups 个分组';
  }

  @override
  String get sessionMissingProfile => '已保存的 Shell 配置不存在。';

  @override
  String get sessionMissingHost => '已保存的 SSH 主机不存在。';

  @override
  String get sessionMissingDirectory => '已保存的工作目录不存在。';

  @override
  String get sessionSaveEmpty => '没有可保存的标签页。';

  @override
  String get sessionPreferenceError => '无法保存配置，请检查存储权限并重试。';

  @override
  String get remoteClipboardAllow => '允许远端写入剪贴板';

  @override
  String get remoteClipboardDescription =>
      '允许终端会话替换剪贴板内容。会话默认受信任，可在每个会话的剪贴板菜单中撤销权限。远端读取剪贴板始终被拒绝。';

  @override
  String get remoteClipboardTrust => '信任此会话写入剪贴板';

  @override
  String get remoteClipboardRevoke => '撤销此会话的剪贴板权限';

  @override
  String get remoteClipboardEnableFirst => '请先在终端设置中启用允许远端写入剪贴板。';

  @override
  String get terminalClipboardActions => '终端剪贴板与文本选择';

  @override
  String get terminalSelectText => '选择文本（暂停鼠标上报）';

  @override
  String get terminalMouseInteraction => '恢复应用鼠标交互';

  @override
  String get vncTitle => 'VNC';

  @override
  String get vncBrowserUnsupported => '浏览器暂不支持 VNC 客户端。';

  @override
  String get vncQuickConnect => '快速连接';

  @override
  String get vncAddHost => '添加主机';

  @override
  String get vncEditHost => '编辑主机';

  @override
  String get vncDeleteHost => '删除主机';

  @override
  String vncDeleteHostConfirm(String name) {
    return '确认删除已保存的 VNC 主机“$name”？';
  }

  @override
  String get vncSavedHosts => '已保存主机';

  @override
  String get vncLanDiscovery => '局域网发现 (Bonjour)';

  @override
  String get vncRefreshLan => '刷新局域网';

  @override
  String get vncScanningLan => '正在扫描局域网...';

  @override
  String get vncNoSavedHosts => '暂无已保存的 VNC 主机';

  @override
  String get vncNoDiscoveredHosts => '局域网内未发现 VNC 或 macOS 屏幕共享主机';

  @override
  String get vncNameLabel => '名称';

  @override
  String get vncHostLabel => '主机地址';

  @override
  String get vncPortLabel => '端口';

  @override
  String get vncAuthTypeLabel => '认证方式';

  @override
  String get vncAuthAuto => '自动协商';

  @override
  String get vncAuthAppleArd => 'macOS (ARD 账号密码)';

  @override
  String get vncAuthPassword => 'VNC 密码';

  @override
  String get vncAuthNone => '无密码';

  @override
  String get vncUsernameLabel => '用户名';

  @override
  String get vncPasswordLabel => '密码';

  @override
  String get vncPasswordKeepHint => '留空以保留原密码';

  @override
  String get vncClearPassword => '清除已保存密码';

  @override
  String get vncSshTunnelLabel => 'SSH 隧道';

  @override
  String get vncSshTunnelNone => '直连（不使用隧道）';

  @override
  String get vncViewOnlyLabel => '只读模式';

  @override
  String get vncSaveHost => '保存';

  @override
  String get vncConnect => '连接';

  @override
  String get vncDisconnect => '断开';

  @override
  String get vncReconnect => '重连';

  @override
  String get vncConnecting => '正在连接...';

  @override
  String get vncDisconnected => '已断开连接';

  @override
  String get vncFitScreen => '适应屏幕';

  @override
  String get vncActualSize => '1:1 原始尺寸';

  @override
  String get vncSyncClipboard => '同步剪贴板';

  @override
  String get vncClipboardCopied => '已复制远端剪贴板';

  @override
  String get vncClipboardSent => '已发送剪贴板到远端主机';

  @override
  String get vncClipboardTextUnsupported => '远端剪贴板无法接收这段文本。';

  @override
  String get vncTrackpadMode => '触控板模式';

  @override
  String get vncDirectTouchMode => '直接触控';

  @override
  String get vncFullscreen => '全屏';

  @override
  String get vncAuthPromptTitle => '需要 VNC 认证';

  @override
  String get vncMacosSharingHint =>
      '提示：在 macOS 上请打开「系统设置 → 通用 → 共享 → 屏幕共享（或远程管理）」并确认已允许当前用户访问。';

  @override
  String get vncSelectDisplay => '切换显示器';

  @override
  String get vncDisplayAll => '全部显示器';

  @override
  String vncDisplayNumber(int index) {
    return '显示器 $index';
  }

  @override
  String get vncDisplayLeftHalf => '左半屏';

  @override
  String get vncDisplayRightHalf => '右半屏';

  @override
  String get vncDisplayAllShort => '全部';

  @override
  String get vncDisplayPrimary => '主屏';

  @override
  String get vncHideToolbar => '隐藏工具栏';

  @override
  String get vncShortcuts => '快捷键';

  @override
  String get vncSoftKeyboard => '软键盘';

  @override
  String get vncSoftKeyboardHint => '输入要发送的文本...';

  @override
  String get vncCloseKeyboardInput => '关闭键盘输入';

  @override
  String get vncLaunchpad => '启动台';

  @override
  String get vncMissionControl => '调度中心';

  @override
  String get vncShowDesktop => '显示桌面';

  @override
  String get memoryInspectorTitle => '记忆检查器';

  @override
  String get memoryInspectorBackfill => '补建缺失的记忆索引';

  @override
  String get memoryInspectorEmpty => '当前范围没有记忆。';

  @override
  String get memoryInspectorEnable => '启用';

  @override
  String get memoryInspectorDisable => '禁用';

  @override
  String get memoryInspectorDeleteConfirm => '删除这条记忆并阻止后续学习再次添加？';

  @override
  String get memoryInspectorConflict => '记忆已更改。请先查看最新修订，再编辑。';

  @override
  String get memoryInspectorUnavailable => '没有可用的嵌入模型。';

  @override
  String get memoryInspectorIndexed => '已建立索引';

  @override
  String get memoryInspectorPending => '等待建立索引';

  @override
  String get memoryInspectorDisabled => '已禁用';

  @override
  String get memoryInspectorDeleted => '已删除的记忆';

  @override
  String memoryInspectorIndexProgress(int indexed, int total, int failed) {
    return '已建立索引 $indexed/$total 条，失败 $failed 条。';
  }

  @override
  String memoryInspectorRevision(int revision) {
    return '修订 $revision';
  }

  @override
  String memoryInspectorSource(String source) {
    return '来源：$source';
  }

  @override
  String get agentLearningTitle => '学习与技能';

  @override
  String get agentLearningOff => '关闭学习';

  @override
  String get agentLearningSuggest => '建议更改';

  @override
  String get agentLearningAuto => '应用已验证的范围内更改';

  @override
  String get agentLearningCollect => '从会话中学习';

  @override
  String get agentLearningApply => '应用更改';

  @override
  String get agentLearningDismiss => '忽略';

  @override
  String get agentLearningLock => '锁定';

  @override
  String get agentLearningUnlock => '解锁';

  @override
  String get agentLearningRollback => '恢复版本';

  @override
  String get knowledgeTitle => 'GaoKnowledge';

  @override
  String get knowledgeIntro => '连接知识库，下载全部文件，离线编辑并在设备间同步更改。';

  @override
  String get knowledgeAdd => '添加连接';

  @override
  String get knowledgeName => '连接名称';

  @override
  String get knowledgeBundle => 'Bundle ID';

  @override
  String get knowledgeAdmin => 'Admin 地址';

  @override
  String get knowledgeS3 => 'S3 端点';

  @override
  String get knowledgeToken => '同步令牌';

  @override
  String get knowledgeAccess => 'S3 访问密钥 ID';

  @override
  String get knowledgeSecret => 'S3 私有密钥';

  @override
  String get knowledgeAdvanced => '备用端点和 mTLS';

  @override
  String get knowledgeFallbackAdmin => '备用 Admin 地址';

  @override
  String get knowledgeFallbackS3 => '备用 S3 端点';

  @override
  String get knowledgeCertificate => '客户端证书 (PEM)';

  @override
  String get knowledgePrivateKey => '客户端私钥 (PEM)';

  @override
  String get knowledgePair => '请成对提供备用端点或证书和私钥。';

  @override
  String get knowledgeRequired => '此项必填。';

  @override
  String get knowledgeCredentials => '更新凭据';

  @override
  String get knowledgeDisconnect => '断开连接';

  @override
  String get knowledgeDisconnectHint => '移除凭据并停止同步？本地文件和未同步的更改仍保留在此设备。';

  @override
  String get knowledgeDisconnected => '已断开';

  @override
  String get knowledgeSync => '立即同步';

  @override
  String get knowledgeSyncing => '正在同步…';

  @override
  String get knowledgePaused => '已暂停';

  @override
  String get knowledgeReady => '可离线使用';

  @override
  String get knowledgeSynced => '上次检查已同步';

  @override
  String knowledgeLast(String time) {
    return '上次检查 · $time';
  }

  @override
  String get knowledgeInventory => '清单';

  @override
  String get knowledgeVerified => '已验证';

  @override
  String get knowledgeUnverified => '未验证';

  @override
  String knowledgePages(int count) {
    return '正在读取清单 · $count 页';
  }

  @override
  String get knowledgeFiles => '文件';

  @override
  String get knowledgePending => '待上传';

  @override
  String get knowledgeUncertain => '待确认';

  @override
  String get knowledgeConflicts => '冲突';

  @override
  String get knowledgeWaiting => '待下载';

  @override
  String get knowledgeEmpty => '此目录暂无文件。';

  @override
  String get knowledgeNew => '新建文本文件';

  @override
  String get knowledgePath => '知识库相对路径';

  @override
  String get knowledgeImport => '导入文件';

  @override
  String get knowledgeReplace => '用文件替换';

  @override
  String get knowledgeExport => '导出文件';

  @override
  String get knowledgeRename => '重命名或移动';

  @override
  String knowledgeConfirmDelete(String path) {
    return '删除 $path？此更改将同步到其他设备。';
  }

  @override
  String knowledgeConfirmReplace(String path) {
    return '用所选文件替换 $path？';
  }

  @override
  String get knowledgeDeleted => '已删除';

  @override
  String get knowledgeCompare => '查看冲突';

  @override
  String get knowledgeLocal => '本地版本';

  @override
  String get knowledgeRemote => '远端版本';

  @override
  String get knowledgeKeepLocal => '保留本地';

  @override
  String get knowledgeKeepRemote => '采用远端';

  @override
  String get knowledgeKeepBoth => '两份都留';

  @override
  String get knowledgeBinary => '无法预览。请导出文件并用其他应用打开。';

  @override
  String get knowledgeError => '操作失败，请检查连接和本地存储后重试。';

  @override
  String knowledgeErrorCode(String code) {
    return '同步需要处理 · $code';
  }

  @override
  String get knowledgeStale => '文件已更改，请重新打开或将更改另存为其他文件。';

  @override
  String get knowledgeInvalidPath => '请选择未占用的相对路径，不能包含隐藏名称或空路径段。';

  @override
  String get knowledgeInvalidConnection =>
      '请检查 Bundle ID、凭据和端点地址。远程连接需使用 HTTPS。';

  @override
  String get knowledgeOffline => '离线 · 本地更改已保留';

  @override
  String get knowledgeScopeChanged => '账号或存储已变更。请核对原凭据，或另建连接。';

  @override
  String get backendAccount => '账户与云服务';

  @override
  String get backendIntro =>
      '连接可信的 GSMLG 服务器即可使用云端模型，并可选择云端 WHOIS 查询。本地工具无需登录。';

  @override
  String get backendEmail => '电子邮箱';

  @override
  String get backendPassword => '密码';

  @override
  String get backendDevice => '设备名称';

  @override
  String get backendLogin => '登录';

  @override
  String get backendRegister => '注册账户';

  @override
  String get backendLogout => '退出登录';

  @override
  String get backendShowPassword => '切换密码可见性';

  @override
  String get backendUnauthorized => '请检查邮箱和密码，或重新登录。';

  @override
  String get backendInvalid => '请检查填写的信息后重试。';

  @override
  String get backendRegistrationDisabled => '此服务器未开放注册，请使用已有账户登录。';

  @override
  String get backendRateLimited => '请求过于频繁，请稍后重试。';

  @override
  String get backendUnavailable => '无法加载账户。请检查服务器和网络后重试。';

  @override
  String get backendLogoutFailed => '未能确认服务器已注销此会话。如有需要，请从其他会话撤销该设备。';

  @override
  String get backendOrigin => '请输入服务器的 HTTPS 地址，不含路径。';

  @override
  String get backendPasswordRule => '至少 8 个字符，最多 72 个 UTF-8 字节。';

  @override
  String get backendIncomplete => '部分数据未能刷新，请稍后重试。';

  @override
  String get backendServices => '可用服务';

  @override
  String get backendWhois => '云端 WHOIS';

  @override
  String get backendWhoisHelp => '将工具箱的查询发送至此服务器。关闭后直接使用 TCP 查询。';

  @override
  String get backendRequests => '累计请求';

  @override
  String get backendTokens => '累计 Token';

  @override
  String get backendRpm => '每分钟请求上限';

  @override
  String get backendRpd => '每日请求上限';

  @override
  String get backendModelsHelp => '打开 Agent 设置，为每个 Agent 选择模型。';

  @override
  String get backendDevices => '已登录设备';

  @override
  String get backendRevoke => '撤销设备授权';

  @override
  String get backendRevokeConfirm => '该设备将失去访问权限，需重新登录。';

  @override
  String get backendDeviceFailure => '设备操作失败，请刷新后重试。';

  @override
  String get backendDns => 'DNS 记录';

  @override
  String get backendIP => 'IP 地理位置';

  @override
  String get backendOcr => '图片文字识别';

  @override
  String get backendSend => '发送至服务器';

  @override
  String get backendImage => '选择 PNG 或 JPEG 图片，最大 3 MiB';

  @override
  String get backendUploadNotice => '点击发送后，图片及其元数据将提交给此服务器和上游 AI 服务。';

  @override
  String get backendEmpty => '未找到结果';

  @override
  String get backendToolFailure => '请求失败，请检查输入、权限和网络连接。';

  @override
  String get backendRecordType => '记录类型';
}

/// The translations for Chinese, using the Han script (`zh_Hans`).
class AppLocalizationsZhHans extends AppLocalizationsZh {
  AppLocalizationsZhHans() : super('zh_Hans');

  @override
  String agentStatusLabel(String status) {
    String _temp0 = intl.Intl.selectLogic(
      status,
      {
        'queued': '已排队',
        'active': '进行中',
        'pending': '待处理',
        'running': '运行中',
        'waiting': '等待中',
        'paused': '已暂停',
        'blocked': '受阻',
        'completed': '已完成',
        'cancelled': '已取消',
        'failed': '失败',
        'interrupted': '已中断',
        'accepted': '已接受',
        'applying': '正在应用',
        'applied': '已应用',
        'finished': '已结束',
        'expired': '已过期',
        'denied': '已拒绝',
        'skipped': '已跳过',
        'attention': '需要关注',
        'sending': '发送中',
        'delivered': '已送达',
        'unknown': '未知',
        'other': '$status',
      },
    );
    return '$_temp0';
  }

  @override
  String get agentMobileHostLimits => '本地任务在前台运行。持续 Shell 作业和定时任务需要桌面宿主。';

  @override
  String get agentVerificationCommand => '验证命令';

  @override
  String get agentCommandArguments => '参数（JSON 数组）';

  @override
  String get agentAddCheck => '添加检查';

  @override
  String get agentChildRoles => '允许子 Agent 角色';

  @override
  String get agentBudget => '任务预算';

  @override
  String get agentModelSteps => '模型步数';

  @override
  String get agentExtendBudget => '增加 25 步、100 次工具调用和一小时';

  @override
  String get agentMemoryAccess => '记忆访问权限';

  @override
  String get agentMemoryRead => '读取';

  @override
  String get agentMemoryWrite => '写入';

  @override
  String get agentGateway => 'Agent 网关';

  @override
  String get agentGatewayLocal => '本机宿主';

  @override
  String get agentGatewayRemote => '远程宿主';

  @override
  String get agentGatewayPair => '配对设备';

  @override
  String get agentGatewayDevice => '设备名称';

  @override
  String get agentGatewayToken => '设备凭据';

  @override
  String get agentGatewayFile => '项目文件';

  @override
  String get agentGatewayRequests => '设备请求';

  @override
  String get agentChannels => '通知渠道';

  @override
  String get agentChannelEndpoint => '投递 URL';

  @override
  String get agentChannelSecret => '签名密钥';

  @override
  String get agentChannelDelivery => '定时任务通知';

  @override
  String get agentAutomation => '自动化';

  @override
  String get agentScheduleTiming => '计划类型';

  @override
  String get agentScheduleOnce => '单次';

  @override
  String get agentScheduleInterval => '固定间隔';

  @override
  String get agentScheduleMinutes => '间隔（分钟）';

  @override
  String get agentScheduleFirst => '开始时间（含时区的 ISO 8601）';

  @override
  String get agentScheduleTimeout => '超时（分钟）';

  @override
  String get agentScheduleRetries => '推理失败后重试次数';

  @override
  String get agentScheduleStart => '活跃起始小时（0–23）';

  @override
  String get agentScheduleEnd => '活跃结束小时（0–23）';

  @override
  String get agentScheduleOverlap => '允许任务重叠';

  @override
  String get agentScheduleCatchUp => '错过执行后补跑一次';

  @override
  String get agentScheduleReuse => '复用此会话';

  @override
  String get agentAutomationCron => 'Cron 表达式（5 个字段）';

  @override
  String get agentAutomationZone => '时区';

  @override
  String get agentNoGitChanges => '已跟踪文件无改动';

  @override
  String get agentModelRetainResponse => '允许服务提供方保存回复以供恢复';

  @override
  String get agentModelRouting => '模型路由';

  @override
  String get agentModelContextLimit => '上下文窗口（token）';

  @override
  String get agentModelFallbackAdd => '添加备用模型';

  @override
  String get agentModelFallbackToCloud => '允许本地模型切换到云端';

  @override
  String get agentModelFallbackToLocal => '允许云端模型切换到本地';

  @override
  String get agentModelTools => '工具调用';

  @override
  String get agentModelImages => '图像输入';

  @override
  String get agentModelJson => '结构化输出';

  @override
  String get agentKeepSessionJobs => '运行结束后保留会话进程';

  @override
  String get agentProcessInput => '进程输入';

  @override
  String get agentSendProcessInput => '发送输入';

  @override
  String get agentProcessExitCode => '退出码';

  @override
  String get agentProcessStarting => '启动中';

  @override
  String get agentProcessRunning => '运行中';

  @override
  String get agentProcessStopping => '正在停止';

  @override
  String get agentProcessCompleted => '已完成';

  @override
  String get agentProcessFailed => '失败';

  @override
  String get agentProcessUnknown => '未知';

  @override
  String get agentPluginsTitle => '插件';

  @override
  String get agentPluginImport => '导入插件文件夹';

  @override
  String get agentPluginUpdate => '更新插件';

  @override
  String get agentPluginDesktopOnly => '需要桌面宿主';

  @override
  String get agentGoals => '持续任务';

  @override
  String get agentGoalOutcome => '目标';

  @override
  String get agentGoalFilePath => '验证文件';

  @override
  String get agentGoalExpectedText => '文件必须包含的文本';

  @override
  String get agentGoalStart => '开始任务';

  @override
  String get agentGoalChooseWorkspace => '请先为当前会话选择工作区。';

  @override
  String get agentGoalInput => '任务消息';

  @override
  String get agentGoalQueue => '排队';

  @override
  String get agentGoalSteer => '纠偏当前任务';

  @override
  String get agentApprove => '批准';

  @override
  String get agentDeny => '拒绝';

  @override
  String get agentApprovalRequested => '等待审批';

  @override
  String get agentWorkspace => '工作区';

  @override
  String get agentWorkspaceReauthorize => '重新选择原项目文件夹以恢复访问权限';

  @override
  String get agentChooseWorkspace => '选择项目文件夹';

  @override
  String get agentAppWorkspace => '使用应用工作区';

  @override
  String get agentDisconnectWorkspace => '断开工作区';

  @override
  String get agentWorkspaceClipped => '当前仅显示部分内容';

  @override
  String get agentWorkspaceArtifacts => '产物';

  @override
  String get agentWorkspaceConflict => '文件已更改。请重新打开以载入最新版本。';

  @override
  String get agentWorkspaceRoot => '项目根目录';

  @override
  String get agentProjectInstructions => '项目指令';

  @override
  String get appName => 'Flutter 应用模板';

  @override
  String get errorOccurred => '发生错误';

  @override
  String get backToHome => '返回首页';

  @override
  String get welcomeHome => '欢迎使用我的应用';

  @override
  String get ok => '确定';

  @override
  String get cancel => '取消';

  @override
  String get loading => '加载中';

  @override
  String get success => '成功';

  @override
  String get error => '错误';

  @override
  String get undo => '撤销';

  @override
  String get navHome => '首页';

  @override
  String get navService => '服务';

  @override
  String get navToolbox => '工具箱';

  @override
  String get navShowcase => '展示';

  @override
  String get navSetting => '设置';

  @override
  String get settingsTitle => 'YellowDog设置';

  @override
  String get smenuTheme => '主题';

  @override
  String get appearance => '外观';

  @override
  String get accentColor => '强调色';

  @override
  String get language => '语言';

  @override
  String get retry => '重试';

  @override
  String get lightTheme => '浅色';

  @override
  String get darkTheme => '深色';

  @override
  String get systemTheme => '系统';

  @override
  String get nslookupTitle => 'YellowDog NS查询';

  @override
  String get bmenuNSLookup => 'NS查询';

  @override
  String get bmenuBenchmark => '基准测试';

  @override
  String get bmenuDns => '服务器';

  @override
  String get bmenuMDns => 'mDNS';

  @override
  String get bmenuSettings => '设置';

  @override
  String get textLabelRRName => '名称';

  @override
  String get textHintRRName => 'DNS资源记录名称';

  @override
  String get textLabelRRType => '类型';

  @override
  String get textHintRRType => 'DNS资源记录类型';

  @override
  String get textLabelRRClass => '类别';

  @override
  String get textHintRRClass => 'DNS类别';

  @override
  String get textLabelRRData => '数据';

  @override
  String get textLabelRRTimeToLive => 'TTL';

  @override
  String get textLabelProtocol => '协议';

  @override
  String get textHintProtocol => 'DNS查询协议';

  @override
  String get textLabelServer => '域名服务器';

  @override
  String get textHintServer => 'DNS服务器，例如 8.8.8.8#53 或 2001:4860:4860::8888#53';

  @override
  String get textLabelECS => 'ECS';

  @override
  String get textHintECS => 'EDNS客户端子网';

  @override
  String get textLabelDNSSEC => 'DNSSEC';

  @override
  String get buttonLookup => '查询';

  @override
  String get labelAnswer => '回答';

  @override
  String get buttonClearResult => '清除结果';

  @override
  String get benchmarkTitle => 'YellowDog基准测试';

  @override
  String get textLabelSourceFile => '源文件';

  @override
  String get buttonManageSourceFile => '管理文件';

  @override
  String get textLabelConcurrencyClients => '并发客户端';

  @override
  String get textHintConcurrencyClients => '例如10';

  @override
  String get textLabelNTimes => 'N次';

  @override
  String get textHintNTimes => '例如10';

  @override
  String get buttonBenchmark => '运行基准测试';

  @override
  String get labelBenchmarkResult => '基准测试结果';

  @override
  String get labelError => '错误';

  @override
  String get buttonAtRunning => '运行中';

  @override
  String get nameServerTitle => 'YellowDog名称服务器';

  @override
  String get nameServerSecondaryTitle => '实时日志';

  @override
  String get textLabelServerPort => '服务器端口';

  @override
  String get textHintServerPort => '例如53';

  @override
  String get textLabelForwarderAddress => '转发地址';

  @override
  String get textHintForwarderAddress => '例如8.8.8.8';

  @override
  String get textLabelForwarderPort => '转发端口';

  @override
  String get textHintForwarderPort => '例如53';

  @override
  String get buttonStartServer => '启动服务器';

  @override
  String get buttonStopServer => '停止服务器';

  @override
  String get smenuAppearance => '外观';

  @override
  String get smenuColorTheme => '颜色主题';

  @override
  String get smenuBenchmark => '基准测试';

  @override
  String get smenuSourceFile => '源文件';

  @override
  String get titleSelectAppearance => '选择外观';

  @override
  String get titleSelectColorTheme => '选择颜色主题';

  @override
  String get benchmarkSourceTitle => '基准测试来源';

  @override
  String get smenuAddFile => '添加文件';

  @override
  String get labelLoading => '加载中';

  @override
  String get addBenchmarkSourceTitle => '添加基准测试来源';

  @override
  String get editBenchmarkSourceTitle => '编辑基准测试来源';

  @override
  String get showBenchmarkSourceTitle => '显示基准测试来源';

  @override
  String get textLabelSourceFileName => '名称';

  @override
  String get textHintSourceFileName => '例如：前10条记录';

  @override
  String get textLabelSourceFileContent => '内容';

  @override
  String get textHintSourceFileContent =>
      '例如：\nwww.example.com A\nexample.com CNAME';

  @override
  String get buttonAddSourceFile => '添加';

  @override
  String get buttonEditSourceFile => '编辑';

  @override
  String get buttonUpdateSourceFile => '更新';

  @override
  String get buttonDeleteSourceFile => '删除';

  @override
  String get mdnsTitle => '多播DNS';

  @override
  String get mdnsTitleSecondary => 'mDNS结果';

  @override
  String get mdnsTabTitleQuery => '查询';

  @override
  String get mdnsTabTitleListen => '监听';

  @override
  String get mdnsQueryForm => '查询表单';

  @override
  String get mdnsListenForm => '监听MDNS消息';

  @override
  String get required => '必填';

  @override
  String get invalidAddress => '无效的地址';

  @override
  String get invalidPort => '无效的端口';

  @override
  String get start => '开始';

  @override
  String get stop => '停止';

  @override
  String get pause => '暂停';

  @override
  String get resume => '继续';

  @override
  String get clear => '清除';

  @override
  String get noData => '无数据';

  @override
  String get smenuYellowDog => 'YellowDog';

  @override
  String get smenuSmenuYellowDog => '关于YellowDog';

  @override
  String get titleAboutYellowDog => '关于YellowDog';

  @override
  String get aboutYellowDog => '纪念YellowDog，1988 - 1990';

  @override
  String get aboutYellowDog2 => '你是一只强壮、聪明、忠诚的狗';

  @override
  String get cameraTitle => '相机';

  @override
  String get cameraNoHardwareTitle => '没有可用相机';

  @override
  String get cameraNoHardwareDescription => '当前设备未检测到相机硬件，或相机暂时不可用。';

  @override
  String get cameraBackToToolbox => '返回工具箱';

  @override
  String get cameraErrorTitle => '相机错误';

  @override
  String get editorTitle => '编辑器';

  @override
  String get editorNew => '新建';

  @override
  String get editorOpen => '打开';

  @override
  String get editorSave => '保存';

  @override
  String get editorSaveAs => '另存为';

  @override
  String get editorUndo => '撤销';

  @override
  String get editorRedo => '重做';

  @override
  String get editorUnsaved => '未保存的修改';

  @override
  String get editorConfirmTitle => '保存修改？';

  @override
  String get editorConfirmMessage => '继续而不保存将丢失当前修改。';

  @override
  String get editorDiscard => '放弃';

  @override
  String get editorCancel => '取消';

  @override
  String get editorUnsupportedEncoding => '此文件不是有效的 UTF-8 文本。';

  @override
  String get editorBinaryFile => '此文件包含二进制数据，无法编辑。';

  @override
  String get editorTooLarge => '文件过大。请选择小于 16 MiB 的文件。';

  @override
  String get editorReadFailed => '无法打开文件，已保留当前文档。';

  @override
  String get editorWriteFailed => '无法保存文件，已保留当前修改。';

  @override
  String get activityMonitorTitle => '活动监视器';

  @override
  String get activityMonitorUnsupported =>
      '活动监视器目前支持 Intel 和 Apple Silicon 的 macOS 设备，以及 x86_64 和 ARM64 的 Linux 设备。';

  @override
  String get activityMonitorLoading => '正在采集设备活动…';

  @override
  String get activityMonitorFailed => '无法读取设备活动，请重试。';

  @override
  String get activityMonitorSampling => '实时 · 每秒刷新';

  @override
  String get activityMonitorPaused => '采样已暂停';

  @override
  String get activityMonitorUnavailable => '不可用';

  @override
  String get activityMonitorWaiting => '等待下一次采样';

  @override
  String get activityMonitorCpu => 'CPU';

  @override
  String get activityMonitorMemory => '内存';

  @override
  String get activityMonitorDisk => '磁盘活动';

  @override
  String get activityMonitorNetwork => '网络活动';

  @override
  String get activityMonitorGpu => 'GPU';

  @override
  String get activityMonitorProcesses => '进程与线程';

  @override
  String get activityMonitorUsed => '已用';

  @override
  String get activityMonitorTotal => '物理内存';

  @override
  String get activityMonitorWired => '不可分页内存';

  @override
  String get activityMonitorCompressed => '压缩内存';

  @override
  String get activityMonitorSwap => '交换空间 已用 / 总量';

  @override
  String get activityMonitorPressure => '内存压力';

  @override
  String get activityMonitorPressureNormal => '正常';

  @override
  String get activityMonitorPressureWarning => '警告';

  @override
  String get activityMonitorPressureCritical => '严重';

  @override
  String get activityMonitorRead => '读取';

  @override
  String get activityMonitorWrite => '写入';

  @override
  String get activityMonitorReceived => '接收';

  @override
  String get activityMonitorSent => '发送';

  @override
  String get activityMonitorProcessCount => '进程数';

  @override
  String get activityMonitorThreadCount => '线程数';

  @override
  String get activityMonitorPartialThreads => '线程数仅包含可读取的进程。';

  @override
  String activityMonitorPerformanceCore(int id) {
    return '性能核心 P$id';
  }

  @override
  String activityMonitorEfficiencyCore(int id) {
    return '能效核心 E$id';
  }

  @override
  String activityMonitorCore(int id) {
    return '核心 $id';
  }

  @override
  String get activityMonitorHistory => '最近采样';

  @override
  String activityMonitorUpdated(String time) {
    return '更新于 $time';
  }

  @override
  String get activityMonitorGpuUnavailable => '此设备未提供 GPU 活动数据。';

  @override
  String get activityMonitorTelemetry => '系统遥测';

  @override
  String get activityMonitorThisDevice => '当前设备';

  @override
  String get activityMonitorLogicalCores => '逻辑核心';

  @override
  String get activityMonitorSamples => '采样数';

  @override
  String get activityMonitorCpuHistory => 'CPU 历史';

  @override
  String get activityMonitorCoreLoad => '核心负载';

  @override
  String get activityMonitorGpuHistory => 'GPU 历史';

  @override
  String get activityMonitorUser => '用户';

  @override
  String get activityMonitorSystem => '系统';

  @override
  String get activityMonitorIdle => '空闲';

  @override
  String get activityMonitorAppMemory => '应用内存';

  @override
  String get activityMonitorCachedFiles => '缓存文件';

  @override
  String get activityMonitorSwapUsed => '已用交换空间';

  @override
  String get activityMonitorSwapTotal => '交换空间总量';

  @override
  String get activityMonitorBytes => '字节';

  @override
  String get activityMonitorOperations => '次数';

  @override
  String get activityMonitorPackets => '数据包';

  @override
  String get activityMonitorEarlier => '较早';

  @override
  String get activityMonitorNow => '现在';

  @override
  String get activityMonitorPause => '暂停';

  @override
  String get activityMonitorResume => '继续';

  @override
  String get activityMonitorDataSources => '数据来源与统计口径';

  @override
  String get activityMonitorDataNotes =>
      '数据来自操作系统原生计数器。CPU 使用率与 I/O 速率根据相邻采样差值和单调时钟计算。首个样本仅建立基线，未知值保持不可用。曲线保留最近 60 个样本，缺失数据或计数器重置后重新开始。核心类型仅在系统提供时显示。暂停或离开此页面会停止采样。';

  @override
  String get activityMonitorMemoryNotes =>
      '应用内存与缓存文件按原生 VM 计数估算，可能与其他监视器存在差异。内存压力展示系统报告的等级，并非百分比。';

  @override
  String get activityMonitorCumulative => '累计';

  @override
  String get activityMonitorRate => '速率';

  @override
  String activityMonitorHistoryWindow(int count) {
    return '最近 $count / 60 个样本 · 每秒采样';
  }

  @override
  String get show => '显示';

  @override
  String get hide => '隐藏';

  @override
  String get exit => '退出';

  @override
  String get edit => '编辑';

  @override
  String get delete => '删除';

  @override
  String get destinationSetting => '设置';

  @override
  String get sshKeyImport => '从文件导入';

  @override
  String get sshKeyImportError => '无法读取私钥文件。请选择非空的 UTF-8 文本文件。';

  @override
  String get sshHostKeyTitle => '信任 SSH 主机密钥？';

  @override
  String get sshHostKeyTrust => '信任并连接';

  @override
  String sshHostKeyPrompt(
      String hostname, int port, String type, String fingerprint) {
    return '尚未信任 $hostname:$port 的身份。\n\n$type\n$fingerprint\n\n请先与服务器管理员核对指纹，再确认信任。';
  }

  @override
  String get terminalTitle => '终端';

  @override
  String get terminalConfigurationTitle => '终端配置';

  @override
  String get terminalPreferencesTitle => '终端偏好';

  @override
  String get terminalEnvironmentTitle => '环境变量';

  @override
  String get shellProfilesTitle => 'Shell 配置';

  @override
  String get terminalBrowserUnsupported =>
      '请使用 Android、iOS、macOS、Linux 或 Windows 应用中的终端。';

  @override
  String get jsonLogInspectorTitle => 'JSON 日志检查器';

  @override
  String get optionKeyBehavior => 'Option 键行为';

  @override
  String get optionKeyBehaviorLeftMeta => '左侧 Meta';

  @override
  String get optionKeyBehaviorBothMeta => '两侧 Meta';

  @override
  String get optionKeyBehaviorNormal => '正常';

  @override
  String get optionKeyBehaviorDescription => 'Meta 发送 Esc + 按键；正常模式输入特殊字符。';

  @override
  String get closeTabConfirmTitle => '关闭标签页？';

  @override
  String closeTabConfirmMessage(String title) {
    return '“$title” 中有正在运行的程序。关闭标签页将终止它。';
  }

  @override
  String get quitConfirmTitle => '退出 GSMLG？';

  @override
  String quitConfirmMessage(int count, String titles) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 个标签页中有正在运行的程序：',
      one: '1 个标签页中有正在运行的程序：',
    );
    return '$_temp0\n$titles\n\n退出将终止这些程序。';
  }

  @override
  String get quit => '退出';

  @override
  String get tabGroupUngrouped => '未分组';

  @override
  String get tabGroupMoveTo => '移到分组';

  @override
  String get tabGroupNew => '新建分组…';

  @override
  String get tabGroupRemove => '移出分组';

  @override
  String get tabGroupRename => '重命名分组…';

  @override
  String get tabGroupClose => '关闭分组';

  @override
  String get tabGroupNameHint => '分组名称';

  @override
  String get tabRename => '重命名…';

  @override
  String get tabGroupCloseConfirmTitle => '关闭分组？';

  @override
  String tabGroupCloseConfirmMessage(int count, String titles) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '该分组中有 $count 个标签页正在运行程序：',
    );
    return '$_temp0\n$titles\n\n关闭分组将终止这些程序。';
  }

  @override
  String get zmodemDownloads => '下载 (sz)';

  @override
  String get zmodemDownloadModeFolder => '保存到文件夹';

  @override
  String get zmodemDownloadModeAsk => '每次询问保存位置';

  @override
  String get zmodemDownloadFolder => '下载文件夹';

  @override
  String get zmodemSystemDownloads => '系统下载文件夹';

  @override
  String get zmodemChooseFolder => '选择…';

  @override
  String get zmodemReset => '重置';

  @override
  String get zmodemCancel => '取消';

  @override
  String zmodemSavedTo(String path) {
    return '已保存到 $path';
  }

  @override
  String zmodemSavedFiles(int count, String folder) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '已保存 $count 个文件到 $folder',
    );
    return '$_temp0';
  }

  @override
  String zmodemUploaded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '已上传 $count 个文件',
    );
    return '$_temp0';
  }

  @override
  String zmodemSkippedExisting(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '远端已存在 $count 个文件，已跳过（使用 rz -y 覆盖）',
      one: '远端已存在 $name，已跳过（使用 rz -y 覆盖）',
    );
    return '$_temp0';
  }

  @override
  String get zmodemCancelled => '传输已取消';

  @override
  String zmodemFailed(String reason) {
    return '传输失败：$reason';
  }

  @override
  String get zmodemShowInFinder => '在访达中显示';

  @override
  String zmodemFileOf(int index, int count) {
    return '第 $index/$count 个';
  }

  @override
  String get tabGroupSelected => '分组所选标签页';

  @override
  String get sessionSnapshots => '已保存标签页与历史';

  @override
  String get sessionSaveWorkspace => '保存整个工作区';

  @override
  String get sessionSaveGroup => '保存分组';

  @override
  String get sessionRestore => '恢复';

  @override
  String get sessionReplace => '替换';

  @override
  String get sessionAppend => '追加';

  @override
  String get sessionRestorePrompt => '是否恢复上次打开的标签页？';

  @override
  String get sessionLater => '稍后';

  @override
  String get sessionExitHistory => '最近退出快照';

  @override
  String get sessionRecovery => '崩溃恢复';

  @override
  String get sessionManualSaved => '手动保存';

  @override
  String get sessionNoSnapshots => '暂无保存的会话。';

  @override
  String get sessionSnapshotName => '名称';

  @override
  String get sessionTargetGroup => '目标分组';

  @override
  String get sessionNewGroup => '新建分组';

  @override
  String get sessionRestoreDescription =>
      '恢复会新建会话，不包含历史输出。替换分组仅关闭目标分组，替换工作区会关闭全部标签页。';

  @override
  String get sessionUnavailable => '此标签页暂时无法恢复，原配置已保留。';

  @override
  String get sessionDirectory => '工作目录';

  @override
  String get sessionProfile => 'Shell 配置';

  @override
  String get sessionHost => 'SSH 主机';

  @override
  String get sessionPersistenceError => '无法保存标签页，请检查存储权限并重试。';

  @override
  String get sessionDeleteConfirm => '删除此手动保存的会话？';

  @override
  String get sessionSaved => '会话已保存';

  @override
  String get sessionStorageUnavailable => '无法打开会话存储，已有文件已保留。';

  @override
  String get sessionSecureStorageUnavailable => '无法读取凭据，请解锁或修复安全存储后重试。';

  @override
  String get sessionRestoreFailed => '恢复失败';

  @override
  String sessionDetails(int tabs, int groups) {
    return '$tabs 个标签页 · $groups 个分组';
  }

  @override
  String get sessionMissingProfile => '已保存的 Shell 配置不存在。';

  @override
  String get sessionMissingHost => '已保存的 SSH 主机不存在。';

  @override
  String get sessionMissingDirectory => '已保存的工作目录不存在。';

  @override
  String get sessionSaveEmpty => '没有可保存的标签页。';

  @override
  String get sessionPreferenceError => '无法保存配置，请检查存储权限并重试。';

  @override
  String get remoteClipboardAllow => '允许远端写入剪贴板';

  @override
  String get remoteClipboardDescription =>
      '允许终端会话替换剪贴板内容。会话默认受信任，可在每个会话的剪贴板菜单中撤销权限。远端读取剪贴板始终被拒绝。';

  @override
  String get remoteClipboardTrust => '信任此会话写入剪贴板';

  @override
  String get remoteClipboardRevoke => '撤销此会话的剪贴板权限';

  @override
  String get remoteClipboardEnableFirst => '请先在终端设置中启用允许远端写入剪贴板。';

  @override
  String get terminalClipboardActions => '终端剪贴板与文本选择';

  @override
  String get terminalSelectText => '选择文本（暂停鼠标上报）';

  @override
  String get terminalMouseInteraction => '恢复应用鼠标交互';

  @override
  String get vncTitle => 'VNC';

  @override
  String get vncBrowserUnsupported => '浏览器暂不支持 VNC 客户端。';

  @override
  String get vncQuickConnect => '快速连接';

  @override
  String get vncAddHost => '添加主机';

  @override
  String get vncEditHost => '编辑主机';

  @override
  String get vncDeleteHost => '删除主机';

  @override
  String vncDeleteHostConfirm(String name) {
    return '确认删除已保存的 VNC 主机“$name”？';
  }

  @override
  String get vncSavedHosts => '已保存主机';

  @override
  String get vncLanDiscovery => '局域网发现 (Bonjour)';

  @override
  String get vncRefreshLan => '刷新局域网';

  @override
  String get vncScanningLan => '正在扫描局域网...';

  @override
  String get vncNoSavedHosts => '暂无已保存的 VNC 主机';

  @override
  String get vncNoDiscoveredHosts => '局域网内未发现 VNC 或 macOS 屏幕共享主机';

  @override
  String get vncNameLabel => '名称';

  @override
  String get vncHostLabel => '主机地址';

  @override
  String get vncPortLabel => '端口';

  @override
  String get vncAuthTypeLabel => '认证方式';

  @override
  String get vncAuthAuto => '自动协商';

  @override
  String get vncAuthAppleArd => 'macOS (ARD 账号密码)';

  @override
  String get vncAuthPassword => 'VNC 密码';

  @override
  String get vncAuthNone => '无密码';

  @override
  String get vncUsernameLabel => '用户名';

  @override
  String get vncPasswordLabel => '密码';

  @override
  String get vncPasswordKeepHint => '留空以保留原密码';

  @override
  String get vncClearPassword => '清除已保存密码';

  @override
  String get vncSshTunnelLabel => 'SSH 隧道';

  @override
  String get vncSshTunnelNone => '直连（不使用隧道）';

  @override
  String get vncViewOnlyLabel => '只读模式';

  @override
  String get vncSaveHost => '保存';

  @override
  String get vncConnect => '连接';

  @override
  String get vncDisconnect => '断开';

  @override
  String get vncReconnect => '重连';

  @override
  String get vncConnecting => '正在连接...';

  @override
  String get vncDisconnected => '已断开连接';

  @override
  String get vncFitScreen => '适应屏幕';

  @override
  String get vncActualSize => '1:1 原始尺寸';

  @override
  String get vncSyncClipboard => '同步剪贴板';

  @override
  String get vncClipboardCopied => '已复制远端剪贴板';

  @override
  String get vncClipboardSent => '已发送剪贴板到远端主机';

  @override
  String get vncClipboardTextUnsupported => '远端剪贴板无法接收这段文本。';

  @override
  String get vncTrackpadMode => '触控板模式';

  @override
  String get vncDirectTouchMode => '直接触控';

  @override
  String get vncFullscreen => '全屏';

  @override
  String get vncAuthPromptTitle => '需要 VNC 认证';

  @override
  String get vncMacosSharingHint =>
      '提示：在 macOS 上请打开「系统设置 → 通用 → 共享 → 屏幕共享（或远程管理）」并确认已允许当前用户访问。';

  @override
  String get vncSelectDisplay => '切换显示器';

  @override
  String get vncDisplayAll => '全部显示器';

  @override
  String vncDisplayNumber(int index) {
    return '显示器 $index';
  }

  @override
  String get vncDisplayLeftHalf => '左半屏';

  @override
  String get vncDisplayRightHalf => '右半屏';

  @override
  String get vncDisplayAllShort => '全部';

  @override
  String get vncDisplayPrimary => '主屏';

  @override
  String get vncHideToolbar => '隐藏工具栏';

  @override
  String get vncShortcuts => '快捷键';

  @override
  String get vncSoftKeyboard => '软键盘';

  @override
  String get vncSoftKeyboardHint => '输入要发送的文本...';

  @override
  String get vncCloseKeyboardInput => '关闭键盘输入';

  @override
  String get vncLaunchpad => '启动台';

  @override
  String get vncMissionControl => '调度中心';

  @override
  String get vncShowDesktop => '显示桌面';

  @override
  String get memoryInspectorTitle => '记忆检查器';

  @override
  String get memoryInspectorBackfill => '补建缺失的记忆索引';

  @override
  String get memoryInspectorEmpty => '当前范围没有记忆。';

  @override
  String get memoryInspectorEnable => '启用';

  @override
  String get memoryInspectorDisable => '禁用';

  @override
  String get memoryInspectorDeleteConfirm => '删除这条记忆并阻止后续学习再次添加？';

  @override
  String get memoryInspectorConflict => '记忆已更改。请先查看最新修订，再编辑。';

  @override
  String get memoryInspectorUnavailable => '没有可用的嵌入模型。';

  @override
  String get memoryInspectorIndexed => '已建立索引';

  @override
  String get memoryInspectorPending => '等待建立索引';

  @override
  String get memoryInspectorDisabled => '已禁用';

  @override
  String get memoryInspectorDeleted => '已删除的记忆';

  @override
  String memoryInspectorIndexProgress(int indexed, int total, int failed) {
    return '已建立索引 $indexed/$total 条，失败 $failed 条。';
  }

  @override
  String memoryInspectorRevision(int revision) {
    return '修订 $revision';
  }

  @override
  String memoryInspectorSource(String source) {
    return '来源：$source';
  }

  @override
  String get agentLearningTitle => '学习与技能';

  @override
  String get agentLearningOff => '关闭学习';

  @override
  String get agentLearningSuggest => '建议更改';

  @override
  String get agentLearningAuto => '应用已验证的范围内更改';

  @override
  String get agentLearningCollect => '从会话中学习';

  @override
  String get agentLearningApply => '应用更改';

  @override
  String get agentLearningDismiss => '忽略';

  @override
  String get agentLearningLock => '锁定';

  @override
  String get agentLearningUnlock => '解锁';

  @override
  String get agentLearningRollback => '恢复版本';

  @override
  String get knowledgeTitle => 'GaoKnowledge';

  @override
  String get knowledgeIntro => '连接知识库，下载全部文件，离线编辑并在设备间同步更改。';

  @override
  String get knowledgeAdd => '添加连接';

  @override
  String get knowledgeName => '连接名称';

  @override
  String get knowledgeBundle => 'Bundle ID';

  @override
  String get knowledgeAdmin => 'Admin 地址';

  @override
  String get knowledgeS3 => 'S3 端点';

  @override
  String get knowledgeToken => '同步令牌';

  @override
  String get knowledgeAccess => 'S3 访问密钥 ID';

  @override
  String get knowledgeSecret => 'S3 私有密钥';

  @override
  String get knowledgeAdvanced => '备用端点和 mTLS';

  @override
  String get knowledgeFallbackAdmin => '备用 Admin 地址';

  @override
  String get knowledgeFallbackS3 => '备用 S3 端点';

  @override
  String get knowledgeCertificate => '客户端证书 (PEM)';

  @override
  String get knowledgePrivateKey => '客户端私钥 (PEM)';

  @override
  String get knowledgePair => '请成对提供备用端点或证书和私钥。';

  @override
  String get knowledgeRequired => '此项必填。';

  @override
  String get knowledgeCredentials => '更新凭据';

  @override
  String get knowledgeDisconnect => '断开连接';

  @override
  String get knowledgeDisconnectHint => '移除凭据并停止同步？本地文件和未同步的更改仍保留在此设备。';

  @override
  String get knowledgeDisconnected => '已断开';

  @override
  String get knowledgeSync => '立即同步';

  @override
  String get knowledgeSyncing => '正在同步…';

  @override
  String get knowledgePaused => '已暂停';

  @override
  String get knowledgeReady => '可离线使用';

  @override
  String get knowledgeSynced => '上次检查已同步';

  @override
  String knowledgeLast(String time) {
    return '上次检查 · $time';
  }

  @override
  String get knowledgeInventory => '清单';

  @override
  String get knowledgeVerified => '已验证';

  @override
  String get knowledgeUnverified => '未验证';

  @override
  String knowledgePages(int count) {
    return '正在读取清单 · $count 页';
  }

  @override
  String get knowledgeFiles => '文件';

  @override
  String get knowledgePending => '待上传';

  @override
  String get knowledgeUncertain => '待确认';

  @override
  String get knowledgeConflicts => '冲突';

  @override
  String get knowledgeWaiting => '待下载';

  @override
  String get knowledgeEmpty => '此目录暂无文件。';

  @override
  String get knowledgeNew => '新建文本文件';

  @override
  String get knowledgePath => '知识库相对路径';

  @override
  String get knowledgeImport => '导入文件';

  @override
  String get knowledgeReplace => '用文件替换';

  @override
  String get knowledgeExport => '导出文件';

  @override
  String get knowledgeRename => '重命名或移动';

  @override
  String knowledgeConfirmDelete(String path) {
    return '删除 $path？此更改将同步到其他设备。';
  }

  @override
  String knowledgeConfirmReplace(String path) {
    return '用所选文件替换 $path？';
  }

  @override
  String get knowledgeDeleted => '已删除';

  @override
  String get knowledgeCompare => '查看冲突';

  @override
  String get knowledgeLocal => '本地版本';

  @override
  String get knowledgeRemote => '远端版本';

  @override
  String get knowledgeKeepLocal => '保留本地';

  @override
  String get knowledgeKeepRemote => '采用远端';

  @override
  String get knowledgeKeepBoth => '两份都留';

  @override
  String get knowledgeBinary => '无法预览。请导出文件并用其他应用打开。';

  @override
  String get knowledgeError => '操作失败，请检查连接和本地存储后重试。';

  @override
  String knowledgeErrorCode(String code) {
    return '同步需要处理 · $code';
  }

  @override
  String get knowledgeStale => '文件已更改，请重新打开或将更改另存为其他文件。';

  @override
  String get knowledgeInvalidPath => '请选择未占用的相对路径，不能包含隐藏名称或空路径段。';

  @override
  String get knowledgeInvalidConnection =>
      '请检查 Bundle ID、凭据和端点地址。远程连接需使用 HTTPS。';

  @override
  String get knowledgeOffline => '离线 · 本地更改已保留';

  @override
  String get knowledgeScopeChanged => '账号或存储已变更。请核对原凭据，或另建连接。';

  @override
  String get backendAccount => '账户与云服务';

  @override
  String get backendIntro =>
      '连接可信的 GSMLG 服务器即可使用云端模型，并可选择云端 WHOIS 查询。本地工具无需登录。';

  @override
  String get backendEmail => '电子邮箱';

  @override
  String get backendPassword => '密码';

  @override
  String get backendDevice => '设备名称';

  @override
  String get backendLogin => '登录';

  @override
  String get backendRegister => '注册账户';

  @override
  String get backendLogout => '退出登录';

  @override
  String get backendShowPassword => '切换密码可见性';

  @override
  String get backendUnauthorized => '请检查邮箱和密码，或重新登录。';

  @override
  String get backendInvalid => '请检查填写的信息后重试。';

  @override
  String get backendRegistrationDisabled => '此服务器未开放注册，请使用已有账户登录。';

  @override
  String get backendRateLimited => '请求过于频繁，请稍后重试。';

  @override
  String get backendUnavailable => '无法加载账户。请检查服务器和网络后重试。';

  @override
  String get backendLogoutFailed => '未能确认服务器已注销此会话。如有需要，请从其他会话撤销该设备。';

  @override
  String get backendOrigin => '请输入服务器的 HTTPS 地址，不含路径。';

  @override
  String get backendPasswordRule => '至少 8 个字符，最多 72 个 UTF-8 字节。';

  @override
  String get backendIncomplete => '部分数据未能刷新，请稍后重试。';

  @override
  String get backendServices => '可用服务';

  @override
  String get backendWhois => '云端 WHOIS';

  @override
  String get backendWhoisHelp => '将工具箱的查询发送至此服务器。关闭后直接使用 TCP 查询。';

  @override
  String get backendRequests => '累计请求';

  @override
  String get backendTokens => '累计 Token';

  @override
  String get backendRpm => '每分钟请求上限';

  @override
  String get backendRpd => '每日请求上限';

  @override
  String get backendModelsHelp => '打开 Agent 设置，为每个 Agent 选择模型。';

  @override
  String get backendDevices => '已登录设备';

  @override
  String get backendRevoke => '撤销设备授权';

  @override
  String get backendRevokeConfirm => '该设备将失去访问权限，需重新登录。';

  @override
  String get backendDeviceFailure => '设备操作失败，请刷新后重试。';

  @override
  String get backendDns => 'DNS 记录';

  @override
  String get backendIP => 'IP 地理位置';

  @override
  String get backendOcr => '图片文字识别';

  @override
  String get backendSend => '发送至服务器';

  @override
  String get backendImage => '选择 PNG 或 JPEG 图片，最大 3 MiB';

  @override
  String get backendUploadNotice => '点击发送后，图片及其元数据将提交给此服务器和上游 AI 服务。';

  @override
  String get backendEmpty => '未找到结果';

  @override
  String get backendToolFailure => '请求失败，请检查输入、权限和网络连接。';

  @override
  String get backendRecordType => '记录类型';
}

/// The translations for Chinese, using the Han script (`zh_Hant`).
class AppLocalizationsZhHant extends AppLocalizationsZh {
  AppLocalizationsZhHant() : super('zh_Hant');

  @override
  String agentStatusLabel(String status) {
    String _temp0 = intl.Intl.selectLogic(
      status,
      {
        'queued': '已排入佇列',
        'active': '進行中',
        'pending': '待處理',
        'running': '執行中',
        'waiting': '等待中',
        'paused': '已暫停',
        'blocked': '受阻',
        'completed': '已完成',
        'cancelled': '已取消',
        'failed': '失敗',
        'interrupted': '已中斷',
        'accepted': '已接受',
        'applying': '正在套用',
        'applied': '已套用',
        'finished': '已結束',
        'expired': '已過期',
        'denied': '已拒絕',
        'skipped': '已略過',
        'attention': '需要關注',
        'sending': '傳送中',
        'delivered': '已送達',
        'unknown': '未知',
        'other': '$status',
      },
    );
    return '$_temp0';
  }

  @override
  String get agentMobileHostLimits => '本機工作在前景執行。持續的 Shell 工作與排程需要桌面主機。';

  @override
  String get agentVerificationCommand => '驗證命令';

  @override
  String get agentCommandArguments => '參數（JSON 陣列）';

  @override
  String get agentAddCheck => '新增檢查';

  @override
  String get agentChildRoles => '允許子 Agent 角色';

  @override
  String get agentBudget => '任務預算';

  @override
  String get agentModelSteps => '模型步數';

  @override
  String get agentExtendBudget => '增加 25 步、100 次工具呼叫和一小時';

  @override
  String get agentMemoryAccess => '記憶存取權限';

  @override
  String get agentMemoryRead => '讀取';

  @override
  String get agentMemoryWrite => '寫入';

  @override
  String get agentGateway => 'Agent 閘道';

  @override
  String get agentGatewayLocal => '本機主機';

  @override
  String get agentGatewayRemote => '遠端主機';

  @override
  String get agentGatewayPair => '配對裝置';

  @override
  String get agentGatewayDevice => '裝置名稱';

  @override
  String get agentGatewayToken => '裝置憑證';

  @override
  String get agentGatewayFile => '專案檔案';

  @override
  String get agentGatewayRequests => '裝置請求';

  @override
  String get agentChannels => '通知管道';

  @override
  String get agentChannelEndpoint => '傳送 URL';

  @override
  String get agentChannelSecret => '簽章密鑰';

  @override
  String get agentChannelDelivery => '排程通知';

  @override
  String get agentAutomation => '自動化';

  @override
  String get agentScheduleTiming => '排程類型';

  @override
  String get agentScheduleOnce => '單次';

  @override
  String get agentScheduleInterval => '固定間隔';

  @override
  String get agentScheduleMinutes => '間隔（分鐘）';

  @override
  String get agentScheduleFirst => '開始時間（含時區的 ISO 8601）';

  @override
  String get agentScheduleTimeout => '逾時（分鐘）';

  @override
  String get agentScheduleRetries => '推論失敗後重試次數';

  @override
  String get agentScheduleStart => '啟用起始小時（0–23）';

  @override
  String get agentScheduleEnd => '啟用結束小時（0–23）';

  @override
  String get agentScheduleOverlap => '允許工作重疊';

  @override
  String get agentScheduleCatchUp => '錯過執行後補跑一次';

  @override
  String get agentScheduleReuse => '重用此對話';

  @override
  String get agentAutomationCron => 'Cron 表達式（5 個欄位）';

  @override
  String get agentAutomationZone => '時區';

  @override
  String get agentNoGitChanges => '已追蹤檔案無變更';

  @override
  String get agentModelRetainResponse => '允許服務提供者儲存回覆以供復原';

  @override
  String get agentModelRouting => '模型路由';

  @override
  String get agentModelContextLimit => '上下文視窗（token）';

  @override
  String get agentModelFallbackAdd => '新增備用模型';

  @override
  String get agentModelFallbackToCloud => '允許本機模型切換至雲端';

  @override
  String get agentModelFallbackToLocal => '允許雲端模型切換至本機';

  @override
  String get agentModelTools => '工具呼叫';

  @override
  String get agentModelImages => '影像輸入';

  @override
  String get agentModelJson => '結構化輸出';

  @override
  String get agentKeepSessionJobs => '執行結束後保留工作階段程序';

  @override
  String get agentProcessInput => '程序輸入';

  @override
  String get agentSendProcessInput => '傳送輸入';

  @override
  String get agentProcessExitCode => '結束代碼';

  @override
  String get agentProcessStarting => '啟動中';

  @override
  String get agentProcessRunning => '執行中';

  @override
  String get agentProcessStopping => '正在停止';

  @override
  String get agentProcessCompleted => '已完成';

  @override
  String get agentProcessFailed => '失敗';

  @override
  String get agentProcessUnknown => '未知';

  @override
  String get agentPluginsTitle => '外掛程式';

  @override
  String get agentPluginImport => '匯入外掛程式資料夾';

  @override
  String get agentPluginUpdate => '更新外掛程式';

  @override
  String get agentPluginDesktopOnly => '需要桌面主機';

  @override
  String get agentGoals => '持續任務';

  @override
  String get agentGoalOutcome => '目標';

  @override
  String get agentGoalFilePath => '驗證檔案';

  @override
  String get agentGoalExpectedText => '檔案必須包含的文字';

  @override
  String get agentGoalStart => '開始任務';

  @override
  String get agentGoalChooseWorkspace => '請先為目前的對話選取工作區。';

  @override
  String get agentGoalInput => '任務訊息';

  @override
  String get agentGoalQueue => '排入佇列';

  @override
  String get agentGoalSteer => '調整目前任務';

  @override
  String get agentApprove => '核准';

  @override
  String get agentDeny => '拒絕';

  @override
  String get agentApprovalRequested => '等待核准';

  @override
  String get agentWorkspace => '工作區';

  @override
  String get agentWorkspaceReauthorize => '重新選擇原專案資料夾以恢復存取權限';

  @override
  String get agentChooseWorkspace => '選擇專案資料夾';

  @override
  String get agentAppWorkspace => '使用應用程式工作區';

  @override
  String get agentDisconnectWorkspace => '中斷工作區連線';

  @override
  String get agentWorkspaceClipped => '目前僅顯示部分內容';

  @override
  String get agentWorkspaceArtifacts => '產物';

  @override
  String get agentWorkspaceConflict => '檔案已變更。請重新開啟以載入最新版本。';

  @override
  String get agentWorkspaceRoot => '專案根目錄';

  @override
  String get agentProjectInstructions => '專案指示';

  @override
  String get appName => 'Flutter 應用範本';

  @override
  String get errorOccurred => '發生錯誤';

  @override
  String get backToHome => '返回首頁';

  @override
  String get welcomeHome => '歡迎使用我的應用';

  @override
  String get ok => '確定';

  @override
  String get cancel => '取消';

  @override
  String get loading => '載入中';

  @override
  String get success => '成功';

  @override
  String get error => '錯誤';

  @override
  String get undo => '復原';

  @override
  String get navHome => '首頁';

  @override
  String get navService => '服務';

  @override
  String get navToolbox => '工具箱';

  @override
  String get navShowcase => '展示';

  @override
  String get navSetting => '設定';

  @override
  String get settingsTitle => 'YellowDog 設定';

  @override
  String get smenuTheme => '主題';

  @override
  String get appearance => '外觀';

  @override
  String get accentColor => '強調色';

  @override
  String get language => '語言';

  @override
  String get retry => '重試';

  @override
  String get lightTheme => '淺色';

  @override
  String get darkTheme => '深色';

  @override
  String get systemTheme => '系統';

  @override
  String get nslookupTitle => 'YellowDog NS 查詢';

  @override
  String get bmenuNSLookup => 'NS 查詢';

  @override
  String get bmenuBenchmark => '基準測試';

  @override
  String get bmenuDns => '伺服器';

  @override
  String get bmenuMDns => 'mDNS';

  @override
  String get bmenuSettings => '設定';

  @override
  String get textLabelRRName => '名稱';

  @override
  String get textHintRRName => 'DNS 資源紀錄名稱';

  @override
  String get textLabelRRType => '類型';

  @override
  String get textHintRRType => 'DNS 資源紀錄類型';

  @override
  String get textLabelRRClass => '類別';

  @override
  String get textHintRRClass => 'DNS 類別';

  @override
  String get textLabelRRData => '資料';

  @override
  String get textLabelRRTimeToLive => 'TTL';

  @override
  String get textLabelProtocol => '協定';

  @override
  String get textHintProtocol => 'DNS 查詢協定';

  @override
  String get textLabelServer => '名稱伺服器';

  @override
  String get textHintServer =>
      'DNS 伺服器，例如 8.8.8.8#53 或 2001:4860:4860::8888#53';

  @override
  String get textLabelECS => 'ECS';

  @override
  String get textHintECS => 'EDNS 客戶端子網';

  @override
  String get textLabelDNSSEC => 'DNSSEC';

  @override
  String get buttonLookup => '查詢';

  @override
  String get labelAnswer => '回答';

  @override
  String get buttonClearResult => '清除結果';

  @override
  String get benchmarkTitle => 'YellowDog 基準測試';

  @override
  String get textLabelSourceFile => '來源檔案';

  @override
  String get buttonManageSourceFile => '管理檔案';

  @override
  String get textLabelConcurrencyClients => '並行客戶端';

  @override
  String get textHintConcurrencyClients => '例如 10';

  @override
  String get textLabelNTimes => 'N 次';

  @override
  String get textHintNTimes => '例如 10';

  @override
  String get buttonBenchmark => '運行基準測試';

  @override
  String get labelBenchmarkResult => '基準測試結果';

  @override
  String get labelError => '錯誤';

  @override
  String get buttonAtRunning => '運行中';

  @override
  String get nameServerTitle => 'YellowDog 名稱伺服器';

  @override
  String get nameServerSecondaryTitle => '即時日誌';

  @override
  String get textLabelServerPort => '伺服器埠';

  @override
  String get textHintServerPort => '例如 53';

  @override
  String get textLabelForwarderAddress => '轉寄地址';

  @override
  String get textHintForwarderAddress => '例如 8.8.8.8';

  @override
  String get textLabelForwarderPort => '轉寄埠';

  @override
  String get textHintForwarderPort => '例如 53';

  @override
  String get buttonStartServer => '啟動伺服器';

  @override
  String get buttonStopServer => '停止伺服器';

  @override
  String get smenuAppearance => '外觀';

  @override
  String get smenuColorTheme => '顏色主題';

  @override
  String get smenuBenchmark => '基準測試';

  @override
  String get smenuSourceFile => '來源檔案';

  @override
  String get titleSelectAppearance => '選擇外觀';

  @override
  String get titleSelectColorTheme => '選擇顏色主題';

  @override
  String get benchmarkSourceTitle => '基準測試來源';

  @override
  String get smenuAddFile => '添加檔案';

  @override
  String get labelLoading => '載入中';

  @override
  String get addBenchmarkSourceTitle => '添加基準測試來源';

  @override
  String get editBenchmarkSourceTitle => '編輯基準測試來源';

  @override
  String get showBenchmarkSourceTitle => '顯示基準測試來源';

  @override
  String get textLabelSourceFileName => '名稱';

  @override
  String get textHintSourceFileName => '例如：前10名紀錄';

  @override
  String get textLabelSourceFileContent => '內容';

  @override
  String get textHintSourceFileContent =>
      '例如：\nwww.example.com A\nexample.com CNAME';

  @override
  String get buttonAddSourceFile => '添加';

  @override
  String get buttonEditSourceFile => '編輯';

  @override
  String get buttonUpdateSourceFile => '更新';

  @override
  String get buttonDeleteSourceFile => '刪除';

  @override
  String get mdnsTitle => '多播DNS';

  @override
  String get mdnsTitleSecondary => 'mDNS 結果';

  @override
  String get mdnsTabTitleQuery => '查詢';

  @override
  String get mdnsTabTitleListen => '監聽';

  @override
  String get mdnsQueryForm => '查詢表單';

  @override
  String get mdnsListenForm => '監聽MDNS訊息';

  @override
  String get required => '必填';

  @override
  String get invalidAddress => '無效的地址';

  @override
  String get invalidPort => '無效的端口';

  @override
  String get start => '開始';

  @override
  String get stop => '停止';

  @override
  String get pause => '暫停';

  @override
  String get resume => '繼續';

  @override
  String get clear => '清除';

  @override
  String get noData => '無資料';

  @override
  String get smenuYellowDog => 'YellowDog';

  @override
  String get smenuSmenuYellowDog => '關於 YellowDog';

  @override
  String get titleAboutYellowDog => '關於 YellowDog';

  @override
  String get aboutYellowDog => '紀念 YellowDog，1988 - 1990';

  @override
  String get aboutYellowDog2 => '你是一隻強壯、聰明、忠誠的狗';

  @override
  String get cameraTitle => '相機';

  @override
  String get cameraNoHardwareTitle => '沒有可用相機';

  @override
  String get cameraNoHardwareDescription => '目前裝置未偵測到相機硬體，或相機暫時無法使用。';

  @override
  String get cameraBackToToolbox => '返回工具箱';

  @override
  String get cameraErrorTitle => '相機錯誤';

  @override
  String get activityMonitorTelemetry => '系統遙測';

  @override
  String get activityMonitorThisDevice => '目前裝置';

  @override
  String get activityMonitorLogicalCores => '邏輯核心';

  @override
  String get activityMonitorSamples => '取樣數';

  @override
  String get activityMonitorCpuHistory => 'CPU 歷史';

  @override
  String get activityMonitorCoreLoad => '核心負載';

  @override
  String get activityMonitorGpuHistory => 'GPU 歷史';

  @override
  String get activityMonitorUser => '使用者';

  @override
  String get activityMonitorSystem => '系統';

  @override
  String get activityMonitorIdle => '閒置';

  @override
  String get activityMonitorAppMemory => '應用程式記憶體';

  @override
  String get activityMonitorCachedFiles => '快取檔案';

  @override
  String get activityMonitorSwapUsed => '已用交換空間';

  @override
  String get activityMonitorSwapTotal => '交換空間總量';

  @override
  String get activityMonitorBytes => '位元組';

  @override
  String get activityMonitorOperations => '次數';

  @override
  String get activityMonitorPackets => '封包';

  @override
  String get activityMonitorEarlier => '較早';

  @override
  String get activityMonitorNow => '現在';

  @override
  String get activityMonitorPause => '暫停';

  @override
  String get activityMonitorResume => '繼續';

  @override
  String get activityMonitorDataSources => '資料來源與統計方式';

  @override
  String get activityMonitorDataNotes =>
      '資料來自作業系統原生計數器。CPU 使用率與 I/O 速率根據相鄰取樣差值和單調時鐘計算。首個樣本僅建立基準，未知值維持無法使用。曲線保留最近 60 個樣本，資料缺失或計數器重設後重新開始。核心類型僅在系統提供時顯示。暫停或離開此頁面會停止取樣。';

  @override
  String get activityMonitorMemoryNotes =>
      '應用程式記憶體與快取檔案按原生 VM 計數估算，可能與其他監視器存在差異。記憶體壓力顯示系統回報的等級，並非百分比。';

  @override
  String get activityMonitorCumulative => '累計';

  @override
  String get activityMonitorRate => '速率';

  @override
  String activityMonitorHistoryWindow(int count) {
    return '最近 $count / 60 個樣本 · 每秒取樣';
  }

  @override
  String get show => '顯示';

  @override
  String get hide => '隱藏';

  @override
  String get exit => '退出';

  @override
  String get edit => '編輯';

  @override
  String get delete => '刪除';

  @override
  String get destinationSetting => '設定';

  @override
  String get sshKeyImport => '從檔案匯入';

  @override
  String get sshKeyImportError => '無法讀取私鑰檔案。請選擇非空白的 UTF-8 文字檔案。';

  @override
  String get sshHostKeyTitle => '信任 SSH 主機金鑰？';

  @override
  String get sshHostKeyTrust => '信任並連線';

  @override
  String sshHostKeyPrompt(
      String hostname, int port, String type, String fingerprint) {
    return '尚未信任 $hostname:$port 的身分。\n\n$type\n$fingerprint\n\n請先與伺服器管理員核對指紋，再確認信任。';
  }

  @override
  String get terminalTitle => '终端';

  @override
  String get terminalConfigurationTitle => '终端配置';

  @override
  String get terminalPreferencesTitle => '终端偏好';

  @override
  String get terminalEnvironmentTitle => '环境变量';

  @override
  String get shellProfilesTitle => 'Shell 配置';

  @override
  String get terminalBrowserUnsupported =>
      '请使用 Android、iOS、macOS、Linux 或 Windows 应用中的终端。';

  @override
  String get jsonLogInspectorTitle => 'JSON 日誌檢查器';

  @override
  String get optionKeyBehavior => 'Option 鍵行為';

  @override
  String get optionKeyBehaviorLeftMeta => '左側 Meta';

  @override
  String get optionKeyBehaviorBothMeta => '兩側 Meta';

  @override
  String get optionKeyBehaviorNormal => '正常';

  @override
  String get optionKeyBehaviorDescription => 'Meta 傳送 Esc + 按鍵；正常模式輸入特殊字元。';

  @override
  String get closeTabConfirmTitle => '關閉分頁？';

  @override
  String closeTabConfirmMessage(String title) {
    return '「$title」中有正在執行的程式。關閉分頁將終止該程式。';
  }

  @override
  String get quitConfirmTitle => '結束 GSMLG？';

  @override
  String quitConfirmMessage(int count, String titles) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count 個分頁中有正在執行的程式：',
      one: '1 個分頁中有正在執行的程式：',
    );
    return '$_temp0\n$titles\n\n結束將終止這些程式。';
  }

  @override
  String get quit => '結束';

  @override
  String get tabGroupUngrouped => '未分組';

  @override
  String get tabGroupMoveTo => '移到分組';

  @override
  String get tabGroupNew => '新增分組…';

  @override
  String get tabGroupRemove => '移出分組';

  @override
  String get tabGroupRename => '重新命名分組…';

  @override
  String get tabGroupClose => '關閉分組';

  @override
  String get tabGroupNameHint => '分組名稱';

  @override
  String get tabRename => '重新命名…';

  @override
  String get tabGroupCloseConfirmTitle => '關閉分組？';

  @override
  String tabGroupCloseConfirmMessage(int count, String titles) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '此分組中有 $count 個分頁正在執行程式：',
    );
    return '$_temp0\n$titles\n\n關閉分組將終止這些程式。';
  }

  @override
  String get zmodemDownloads => '下載 (sz)';

  @override
  String get zmodemDownloadModeFolder => '儲存到資料夾';

  @override
  String get zmodemDownloadModeAsk => '每次詢問儲存位置';

  @override
  String get zmodemDownloadFolder => '下載資料夾';

  @override
  String get zmodemSystemDownloads => '系統下載資料夾';

  @override
  String get zmodemChooseFolder => '選擇…';

  @override
  String get zmodemReset => '重設';

  @override
  String get zmodemCancel => '取消';

  @override
  String zmodemSavedTo(String path) {
    return '已儲存到 $path';
  }

  @override
  String zmodemSavedFiles(int count, String folder) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '已儲存 $count 個檔案到 $folder',
    );
    return '$_temp0';
  }

  @override
  String zmodemUploaded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '已上傳 $count 個檔案',
    );
    return '$_temp0';
  }

  @override
  String zmodemSkippedExisting(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '遠端已存在 $count 個檔案，已略過（使用 rz -y 覆寫）',
      one: '遠端已存在 $name，已略過（使用 rz -y 覆寫）',
    );
    return '$_temp0';
  }

  @override
  String get zmodemCancelled => '傳輸已取消';

  @override
  String zmodemFailed(String reason) {
    return '傳輸失敗：$reason';
  }

  @override
  String get zmodemShowInFinder => '在 Finder 中顯示';

  @override
  String zmodemFileOf(int index, int count) {
    return '第 $index/$count 個';
  }

  @override
  String get tabGroupSelected => '分組所選分頁';

  @override
  String get sessionSnapshots => '已儲存分頁與歷史';

  @override
  String get sessionSaveWorkspace => '儲存整個工作區';

  @override
  String get sessionSaveGroup => '儲存分組';

  @override
  String get sessionRestore => '還原';

  @override
  String get sessionReplace => '取代';

  @override
  String get sessionAppend => '附加';

  @override
  String get sessionRestorePrompt => '是否還原上次開啟的分頁？';

  @override
  String get sessionLater => '稍後';

  @override
  String get sessionExitHistory => '最近離開快照';

  @override
  String get sessionRecovery => '當機復原';

  @override
  String get sessionManualSaved => '手動儲存';

  @override
  String get sessionNoSnapshots => '尚無已儲存的工作階段。';

  @override
  String get sessionSnapshotName => '名稱';

  @override
  String get sessionTargetGroup => '目標分組';

  @override
  String get sessionNewGroup => '新增分組';

  @override
  String get sessionRestoreDescription =>
      '還原會建立新的工作階段，不包含先前輸出。取代分組僅關閉目標分組，取代工作區會關閉所有分頁。';

  @override
  String get sessionUnavailable => '此分頁暫時無法還原，原始設定已保留。';

  @override
  String get sessionDirectory => '工作目錄';

  @override
  String get sessionProfile => 'Shell 設定檔';

  @override
  String get sessionHost => 'SSH 主機';

  @override
  String get sessionPersistenceError => '無法儲存分頁，請檢查儲存權限並重試。';

  @override
  String get sessionDeleteConfirm => '刪除此手動儲存的工作階段？';

  @override
  String get sessionSaved => '工作階段已儲存';

  @override
  String get sessionStorageUnavailable => '無法開啟工作階段儲存，現有檔案已保留。';

  @override
  String get sessionSecureStorageUnavailable => '無法讀取憑證，請解鎖或修復安全儲存後重試。';

  @override
  String get sessionRestoreFailed => '還原失敗';

  @override
  String sessionDetails(int tabs, int groups) {
    return '$tabs 個分頁 · $groups 個分組';
  }

  @override
  String get sessionMissingProfile => '已儲存的 Shell 設定檔不存在。';

  @override
  String get sessionMissingHost => '已儲存的 SSH 主機不存在。';

  @override
  String get sessionMissingDirectory => '已儲存的工作目錄不存在。';

  @override
  String get sessionSaveEmpty => '沒有可儲存的分頁。';

  @override
  String get sessionPreferenceError => '無法儲存設定，請檢查儲存權限後重試。';

  @override
  String get remoteClipboardAllow => '允許遠端寫入剪貼簿';

  @override
  String get remoteClipboardDescription =>
      '允許終端機工作階段覆寫剪貼簿內容。工作階段預設受信任，可在每個工作階段的剪貼簿選單中撤銷權限。遠端讀取剪貼簿一律拒絕。';

  @override
  String get remoteClipboardTrust => '信任此工作階段寫入剪貼簿';

  @override
  String get remoteClipboardRevoke => '撤銷此工作階段的剪貼簿權限';

  @override
  String get remoteClipboardEnableFirst => '請先在終端機設定中啟用允許遠端寫入剪貼簿。';

  @override
  String get terminalClipboardActions => '終端機剪貼簿與選取文字';

  @override
  String get terminalSelectText => '選取文字（暫停滑鼠回報）';

  @override
  String get terminalMouseInteraction => '恢復應用程式滑鼠互動';

  @override
  String get vncTitle => 'VNC';

  @override
  String get vncBrowserUnsupported => '瀏覽器暫不支援 VNC 用戶端。';

  @override
  String get vncQuickConnect => '快速連線';

  @override
  String get vncAddHost => '新增主機';

  @override
  String get vncEditHost => '編輯主機';

  @override
  String get vncDeleteHost => '刪除主機';

  @override
  String vncDeleteHostConfirm(String name) {
    return '確認刪除已儲存的 VNC 主機「$name」？';
  }

  @override
  String get vncSavedHosts => '已儲存主機';

  @override
  String get vncLanDiscovery => '區域網路探索 (Bonjour)';

  @override
  String get vncRefreshLan => '重新整理區域網路';

  @override
  String get vncScanningLan => '正在掃描區域網路...';

  @override
  String get vncNoSavedHosts => '尚無已儲存的 VNC 主機';

  @override
  String get vncNoDiscoveredHosts => '區域網路內未發現 VNC 或 macOS 螢幕共享主機';

  @override
  String get vncNameLabel => '名稱';

  @override
  String get vncHostLabel => '主機位址';

  @override
  String get vncPortLabel => '連接埠';

  @override
  String get vncAuthTypeLabel => '驗證方式';

  @override
  String get vncAuthAuto => '自動協商';

  @override
  String get vncAuthAppleArd => 'macOS (ARD 帳號密碼)';

  @override
  String get vncAuthPassword => 'VNC 密碼';

  @override
  String get vncAuthNone => '無密碼';

  @override
  String get vncUsernameLabel => '使用者名稱';

  @override
  String get vncPasswordLabel => '密碼';

  @override
  String get vncPasswordKeepHint => '留空以保留原密碼';

  @override
  String get vncClearPassword => '清除已儲存密碼';

  @override
  String get vncSshTunnelLabel => 'SSH 通道';

  @override
  String get vncSshTunnelNone => '直連（不使用通道）';

  @override
  String get vncViewOnlyLabel => '唯讀模式';

  @override
  String get vncSaveHost => '儲存';

  @override
  String get vncConnect => '連線';

  @override
  String get vncDisconnect => '中斷連線';

  @override
  String get vncReconnect => '重新連線';

  @override
  String get vncConnecting => '正在連線...';

  @override
  String get vncDisconnected => '已中斷連線';

  @override
  String get vncFitScreen => '符合螢幕';

  @override
  String get vncActualSize => '1:1 原始尺寸';

  @override
  String get vncSyncClipboard => '同步剪貼簿';

  @override
  String get vncClipboardCopied => '已複製遠端剪貼簿';

  @override
  String get vncClipboardSent => '已傳送剪貼簿至遠端主機';

  @override
  String get vncClipboardTextUnsupported => '遠端剪貼簿無法接收這段文字。';

  @override
  String get vncTrackpadMode => '觸控板模式';

  @override
  String get vncDirectTouchMode => '直接觸控';

  @override
  String get vncFullscreen => '全螢幕';

  @override
  String get vncAuthPromptTitle => '需要 VNC 驗證';

  @override
  String get vncMacosSharingHint =>
      '提示：在 macOS 上請開啟「系統設定 → 一般 → 共享 → 螢幕共享（或遠端管理）」並確認已允許目前使用者存取。';

  @override
  String get vncSelectDisplay => '切換顯示器';

  @override
  String get vncDisplayAll => '全部顯示器';

  @override
  String vncDisplayNumber(int index) {
    return '顯示器 $index';
  }

  @override
  String get vncDisplayLeftHalf => '左半螢幕';

  @override
  String get vncDisplayRightHalf => '右半螢幕';

  @override
  String get vncDisplayAllShort => '全部';

  @override
  String get vncDisplayPrimary => '主螢幕';

  @override
  String get vncHideToolbar => '隱藏工具列';

  @override
  String get vncShortcuts => '快速鍵';

  @override
  String get vncSoftKeyboard => '軟鍵盤';

  @override
  String get vncSoftKeyboardHint => '輸入要傳送的文字...';

  @override
  String get vncCloseKeyboardInput => '關閉鍵盤輸入';

  @override
  String get vncLaunchpad => '啟動台';

  @override
  String get vncMissionControl => '指揮中心';

  @override
  String get vncShowDesktop => '顯示桌面';

  @override
  String get memoryInspectorTitle => '記憶檢查器';

  @override
  String get memoryInspectorBackfill => '補建缺少的記憶索引';

  @override
  String get memoryInspectorEmpty => '目前範圍沒有記憶。';

  @override
  String get memoryInspectorEnable => '啟用';

  @override
  String get memoryInspectorDisable => '停用';

  @override
  String get memoryInspectorDeleteConfirm => '刪除這條記憶並防止後續學習再次新增？';

  @override
  String get memoryInspectorConflict => '記憶已變更。請先查看最新修訂，再編輯。';

  @override
  String get memoryInspectorUnavailable => '沒有可用的嵌入模型。';

  @override
  String get memoryInspectorIndexed => '已建立索引';

  @override
  String get memoryInspectorPending => '等待建立索引';

  @override
  String get memoryInspectorDisabled => '已停用';

  @override
  String get memoryInspectorDeleted => '已刪除的記憶';

  @override
  String memoryInspectorIndexProgress(int indexed, int total, int failed) {
    return '已建立索引 $indexed/$total 條，失敗 $failed 條。';
  }

  @override
  String memoryInspectorRevision(int revision) {
    return '修訂 $revision';
  }

  @override
  String memoryInspectorSource(String source) {
    return '來源：$source';
  }

  @override
  String get agentLearningTitle => '學習與技能';

  @override
  String get agentLearningOff => '關閉學習';

  @override
  String get agentLearningSuggest => '建議變更';

  @override
  String get agentLearningAuto => '套用範圍內已驗證的變更';

  @override
  String get agentLearningCollect => '從對話中學習';

  @override
  String get agentLearningApply => '套用變更';

  @override
  String get agentLearningDismiss => '忽略';

  @override
  String get agentLearningLock => '鎖定';

  @override
  String get agentLearningUnlock => '解鎖';

  @override
  String get agentLearningRollback => '還原版本';

  @override
  String get knowledgeTitle => 'GaoKnowledge';

  @override
  String get knowledgeIntro => '連接知識庫，下載全部檔案，離線編輯並在裝置間同步變更。';

  @override
  String get knowledgeAdd => '新增連線';

  @override
  String get knowledgeName => '連線名稱';

  @override
  String get knowledgeBundle => 'Bundle ID';

  @override
  String get knowledgeAdmin => 'Admin 位址';

  @override
  String get knowledgeS3 => 'S3 端點';

  @override
  String get knowledgeToken => '同步權杖';

  @override
  String get knowledgeAccess => 'S3 存取金鑰 ID';

  @override
  String get knowledgeSecret => 'S3 私密金鑰';

  @override
  String get knowledgeAdvanced => '備用端點與 mTLS';

  @override
  String get knowledgeFallbackAdmin => '備用 Admin 位址';

  @override
  String get knowledgeFallbackS3 => '備用 S3 端點';

  @override
  String get knowledgeCertificate => '用戶端憑證 (PEM)';

  @override
  String get knowledgePrivateKey => '用戶端私密金鑰 (PEM)';

  @override
  String get knowledgePair => '請成對提供備用端點或憑證與私密金鑰。';

  @override
  String get knowledgeRequired => '此欄位必填。';

  @override
  String get knowledgeCredentials => '更新認證資料';

  @override
  String get knowledgeDisconnect => '中斷連線';

  @override
  String get knowledgeDisconnectHint => '移除認證資料並停止同步？本機檔案和未同步的變更仍保留在此裝置。';

  @override
  String get knowledgeDisconnected => '已中斷';

  @override
  String get knowledgeSync => '立即同步';

  @override
  String get knowledgeSyncing => '正在同步…';

  @override
  String get knowledgePaused => '已暫停';

  @override
  String get knowledgeReady => '可離線使用';

  @override
  String get knowledgeSynced => '上次檢查已同步';

  @override
  String knowledgeLast(String time) {
    return '上次檢查 · $time';
  }

  @override
  String get knowledgeInventory => '清單';

  @override
  String get knowledgeVerified => '已驗證';

  @override
  String get knowledgeUnverified => '未驗證';

  @override
  String knowledgePages(int count) {
    return '正在讀取清單 · $count 頁';
  }

  @override
  String get knowledgeFiles => '檔案';

  @override
  String get knowledgePending => '待上傳';

  @override
  String get knowledgeUncertain => '待確認';

  @override
  String get knowledgeConflicts => '衝突';

  @override
  String get knowledgeWaiting => '待下載';

  @override
  String get knowledgeEmpty => '此目錄尚無檔案。';

  @override
  String get knowledgeNew => '新增文字檔';

  @override
  String get knowledgePath => '知識庫相對路徑';

  @override
  String get knowledgeImport => '匯入檔案';

  @override
  String get knowledgeReplace => '以檔案取代';

  @override
  String get knowledgeExport => '匯出檔案';

  @override
  String get knowledgeRename => '重新命名或移動';

  @override
  String knowledgeConfirmDelete(String path) {
    return '刪除 $path？此變更將同步到其他裝置。';
  }

  @override
  String knowledgeConfirmReplace(String path) {
    return '以所選檔案取代 $path？';
  }

  @override
  String get knowledgeDeleted => '已刪除';

  @override
  String get knowledgeCompare => '檢視衝突';

  @override
  String get knowledgeLocal => '本機版本';

  @override
  String get knowledgeRemote => '遠端版本';

  @override
  String get knowledgeKeepLocal => '保留本機版本';

  @override
  String get knowledgeKeepRemote => '採用遠端版本';

  @override
  String get knowledgeKeepBoth => '兩份都留';

  @override
  String get knowledgeBinary => '無法預覽。請匯出檔案並以其他應用程式開啟。';

  @override
  String get knowledgeError => '操作失敗，請檢查連線與本機儲存空間後重試。';

  @override
  String knowledgeErrorCode(String code) {
    return '同步需要處理 · $code';
  }

  @override
  String get knowledgeStale => '檔案已變更，請重新開啟或將變更另存成其他檔案。';

  @override
  String get knowledgeInvalidPath => '請選擇未使用的相對路徑，不能包含隱藏名稱或空路徑段。';

  @override
  String get knowledgeInvalidConnection =>
      '請檢查 Bundle ID、認證資料與端點位址。遠端連線需使用 HTTPS。';

  @override
  String get knowledgeOffline => '離線 · 本機變更已保留';

  @override
  String get knowledgeScopeChanged => '帳號或儲存位置已變更。請核對原認證資料，或另建連線。';

  @override
  String get backendAccount => '帳號與雲端服務';

  @override
  String get backendIntro =>
      '連線到可信任的 GSMLG 伺服器即可使用雲端模型，並可選擇雲端 WHOIS 查詢。本機工具無需登入。';

  @override
  String get backendEmail => '電子郵件';

  @override
  String get backendPassword => '密碼';

  @override
  String get backendDevice => '裝置名稱';

  @override
  String get backendLogin => '登入';

  @override
  String get backendRegister => '建立帳號';

  @override
  String get backendLogout => '登出';

  @override
  String get backendShowPassword => '切換密碼可見性';

  @override
  String get backendUnauthorized => '請檢查信箱和密碼，或重新登入。';

  @override
  String get backendInvalid => '請檢查填寫的資訊後重試。';

  @override
  String get backendRegistrationDisabled => '此伺服器未開放註冊，請使用現有帳號登入。';

  @override
  String get backendRateLimited => '請求過於頻繁，請稍後重試。';

  @override
  String get backendUnavailable => '無法載入帳號。請檢查伺服器和網路後重試。';

  @override
  String get backendLogoutFailed => '未能確認伺服器已登出此工作階段。如有需要，請從其他工作階段撤銷此裝置。';

  @override
  String get backendOrigin => '請輸入伺服器的 HTTPS 網址，不含路徑。';

  @override
  String get backendPasswordRule => '至少 8 個字元，最多 72 個 UTF-8 位元組。';

  @override
  String get backendIncomplete => '部分資料未能重新整理，請稍後重試。';

  @override
  String get backendServices => '可用服務';

  @override
  String get backendWhois => '雲端 WHOIS';

  @override
  String get backendWhoisHelp => '將工具箱的查詢傳送至此伺服器。關閉後直接使用 TCP 查詢。';

  @override
  String get backendRequests => '累計請求';

  @override
  String get backendTokens => '累計 Token';

  @override
  String get backendRpm => '每分鐘請求上限';

  @override
  String get backendRpd => '每日請求上限';

  @override
  String get backendModelsHelp => '開啟 Agent 設定，為每個 Agent 選擇模型。';

  @override
  String get backendDevices => '已登入裝置';

  @override
  String get backendRevoke => '撤銷裝置授權';

  @override
  String get backendRevokeConfirm => '此裝置將失去存取權限，需重新登入。';

  @override
  String get backendDeviceFailure => '裝置操作失敗，請重新整理後再試。';

  @override
  String get backendDns => 'DNS 記錄';

  @override
  String get backendIP => 'IP 地理位置';

  @override
  String get backendOcr => '圖片文字辨識';

  @override
  String get backendSend => '傳送至伺服器';

  @override
  String get backendImage => '選取 PNG 或 JPEG 圖片，最大 3 MiB';

  @override
  String get backendUploadNotice => '按下傳送後，圖片及其中繼資料將提交給此伺服器及上游 AI 服務。';

  @override
  String get backendEmpty => '找不到結果';

  @override
  String get backendToolFailure => '請求失敗，請檢查輸入、權限和網路連線。';

  @override
  String get backendRecordType => '記錄類型';
}
