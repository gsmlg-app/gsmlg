// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Korean (`ko`).
class AppLocalizationsKo extends AppLocalizations {
  AppLocalizationsKo([String locale = 'ko']) : super(locale);

  @override
  String agentStatusLabel(String status) {
    String _temp0 = intl.Intl.selectLogic(
      status,
      {
        'queued': '대기열에 추가됨',
        'active': '활성',
        'pending': '처리 대기 중',
        'running': '실행 중',
        'waiting': '대기 중',
        'paused': '일시 중지됨',
        'blocked': '진행이 막힘',
        'completed': '완료됨',
        'cancelled': '취소됨',
        'failed': '실패',
        'interrupted': '중단됨',
        'accepted': '접수됨',
        'applying': '적용 중',
        'applied': '적용됨',
        'finished': '종료됨',
        'expired': '만료됨',
        'denied': '거부됨',
        'skipped': '건너뜀',
        'attention': '확인 필요',
        'sending': '전송 중',
        'delivered': '전달됨',
        'unknown': '알 수 없음',
        'other': '$status',
      },
    );
    return '$_temp0';
  }

  @override
  String get agentMobileHostLimits =>
      '로컬 작업은 포그라운드에서 실행됩니다. 지속적인 셸 작업과 일정에는 데스크톱 호스트를 사용하세요.';

  @override
  String get agentVerificationCommand => '검증 명령';

  @override
  String get agentCommandArguments => '인수(JSON 배열)';

  @override
  String get agentAddCheck => '검사 추가';

  @override
  String get agentChildRoles => '하위 에이전트 역할 허용';

  @override
  String get agentBudget => '작업 예산';

  @override
  String get agentModelSteps => '모델 단계';

  @override
  String get agentExtendBudget => '25단계, 도구 호출 100회, 1시간 추가';

  @override
  String get agentMemoryAccess => '메모리 접근';

  @override
  String get agentMemoryRead => '읽기';

  @override
  String get agentMemoryWrite => '쓰기';

  @override
  String get agentGateway => '에이전트 게이트웨이';

  @override
  String get agentGatewayLocal => '이 컴퓨터에서 호스팅';

  @override
  String get agentGatewayRemote => '원격 호스트';

  @override
  String get agentGatewayPair => '기기 페어링';

  @override
  String get agentGatewayDevice => '기기 이름';

  @override
  String get agentGatewayToken => '기기 인증 정보';

  @override
  String get agentGatewayFile => '프로젝트 파일';

  @override
  String get agentGatewayRequests => '기기 요청';

  @override
  String get agentChannels => '알림 채널';

  @override
  String get agentChannelEndpoint => '전송 URL';

  @override
  String get agentChannelSecret => '서명 키';

  @override
  String get agentChannelDelivery => '일정 알림';

  @override
  String get agentAutomation => '자동화';

  @override
  String get agentScheduleTiming => '예약 유형';

  @override
  String get agentScheduleOnce => '한 번';

  @override
  String get agentScheduleInterval => '주기';

  @override
  String get agentScheduleMinutes => '주기(분)';

  @override
  String get agentScheduleFirst => '시작 시간(시간대 포함 ISO 8601)';

  @override
  String get agentScheduleTimeout => '시간 제한(분)';

  @override
  String get agentScheduleRetries => '추론 실패 시 재시도 횟수';

  @override
  String get agentScheduleStart => '활성 시작 시각(0~23)';

  @override
  String get agentScheduleEnd => '활성 종료 시각(0~23)';

  @override
  String get agentScheduleOverlap => '중복 실행 허용';

  @override
  String get agentScheduleCatchUp => '놓친 작업 한 번 실행';

  @override
  String get agentScheduleReuse => '이 대화 재사용';

  @override
  String get agentAutomationCron => 'Cron 표현식(필드 5개)';

  @override
  String get agentAutomationZone => '시간대';

  @override
  String get agentNoGitChanges => '추적 파일 변경 없음';

  @override
  String get agentModelRetainResponse => '복구를 위해 제공자가 응답을 저장하도록 허용';

  @override
  String get agentModelRouting => '모델 라우팅';

  @override
  String get agentModelContextLimit => '컨텍스트 크기(토큰)';

  @override
  String get agentModelFallbackAdd => '대체 모델 추가';

  @override
  String get agentModelFallbackToCloud => '로컬에서 클라우드로 전환 허용';

  @override
  String get agentModelFallbackToLocal => '클라우드에서 로컬로 전환 허용';

  @override
  String get agentModelTools => '도구 호출';

  @override
  String get agentModelImages => '이미지 입력';

  @override
  String get agentModelJson => '구조화된 출력';

  @override
  String get agentKeepSessionJobs => '실행 후 세션 프로세스 유지';

  @override
  String get agentProcessInput => '프로세스 입력';

  @override
  String get agentSendProcessInput => '입력 보내기';

  @override
  String get agentProcessExitCode => '종료 코드';

  @override
  String get agentProcessStarting => '시작 중';

  @override
  String get agentProcessRunning => '실행 중';

  @override
  String get agentProcessStopping => '중지 중';

  @override
  String get agentProcessCompleted => '완료';

  @override
  String get agentProcessFailed => '실패';

  @override
  String get agentProcessUnknown => '알 수 없음';

  @override
  String get agentPluginsTitle => '플러그인';

  @override
  String get agentPluginImport => '플러그인 폴더 가져오기';

  @override
  String get agentPluginUpdate => '플러그인 업데이트';

  @override
  String get agentPluginDesktopOnly => '데스크톱 호스트 필요';

  @override
  String get agentGoals => '지속 작업';

  @override
  String get agentGoalOutcome => '목표';

  @override
  String get agentGoalFilePath => '검증 파일';

  @override
  String get agentGoalExpectedText => '파일에 필요한 텍스트';

  @override
  String get agentGoalStart => '작업 시작';

  @override
  String get agentGoalChooseWorkspace => '먼저 이 세션의 작업 공간을 선택하세요.';

  @override
  String get agentGoalInput => '작업 메시지';

  @override
  String get agentGoalQueue => '대기열에 추가';

  @override
  String get agentGoalSteer => '현재 작업 조정';

  @override
  String get agentApprove => '승인';

  @override
  String get agentDeny => '거부';

  @override
  String get agentApprovalRequested => '승인 요청';

  @override
  String get agentWorkspace => '작업 공간';

  @override
  String get agentWorkspaceReauthorize => '액세스를 복원하려면 원래 프로젝트 폴더를 다시 선택하세요';

  @override
  String get agentChooseWorkspace => '프로젝트 폴더 선택';

  @override
  String get agentAppWorkspace => '앱 작업 공간 사용';

  @override
  String get agentDisconnectWorkspace => '작업 공간 연결 해제';

  @override
  String get agentWorkspaceClipped => '일부 내용만 표시됩니다';

  @override
  String get agentWorkspaceArtifacts => '산출물';

  @override
  String get agentWorkspaceConflict => '파일이 변경되었습니다. 다시 열어 최신 버전을 확인하세요.';

  @override
  String get agentWorkspaceRoot => '프로젝트 루트';

  @override
  String get agentProjectInstructions => '프로젝트 지침';

  @override
  String get appName => 'Flutter 앱 템플릿';

  @override
  String get errorOccurred => '오류가 발생했습니다';

  @override
  String get backToHome => '홈으로 돌아가기';

  @override
  String get welcomeHome => '내 앱에 오신 것을 환영합니다';

  @override
  String get ok => '확인';

  @override
  String get cancel => '취소';

  @override
  String get loading => '로드 중';

  @override
  String get success => '성공';

  @override
  String get error => '오류';

  @override
  String get undo => '실행 취소';

  @override
  String get navHome => '홈';

  @override
  String get navService => 'Service';

  @override
  String get navToolbox => 'Toolbox';

  @override
  String get navShowcase => '쇼케이스';

  @override
  String get navSetting => '설정';

  @override
  String get settingsTitle => 'YellowDog 설정';

  @override
  String get smenuTheme => '테마';

  @override
  String get appearance => '모양';

  @override
  String get accentColor => '강조 색상';

  @override
  String get language => '언어';

  @override
  String get retry => '재시도';

  @override
  String get lightTheme => '라이트';

  @override
  String get darkTheme => '다크';

  @override
  String get systemTheme => '시스템';

  @override
  String get nslookupTitle => 'YellowDog NS 조회';

  @override
  String get bmenuNSLookup => 'NS 조회';

  @override
  String get bmenuBenchmark => '벤치마크';

  @override
  String get bmenuDns => '서버';

  @override
  String get bmenuMDns => 'mDNS';

  @override
  String get bmenuSettings => '설정';

  @override
  String get textLabelRRName => '이름';

  @override
  String get textHintRRName => 'DNS 리소스 레코드 이름';

  @override
  String get textLabelRRType => '유형';

  @override
  String get textHintRRType => 'DNS 리소스 레코드 유형';

  @override
  String get textLabelRRClass => '클래스';

  @override
  String get textHintRRClass => 'DNS 클래스';

  @override
  String get textLabelRRData => '데이터';

  @override
  String get textLabelRRTimeToLive => 'TTL';

  @override
  String get textLabelProtocol => '프로토콜';

  @override
  String get textHintProtocol => 'DNS 질의 프로토콜';

  @override
  String get textLabelServer => '네임 서버';

  @override
  String get textHintServer =>
      'DNS 서버, 예: 8.8.8.8#53 또는 2001:4860:4860::8888#53';

  @override
  String get textLabelECS => 'ECS';

  @override
  String get textHintECS => 'EDNS 클라이언트 서브넷';

  @override
  String get textLabelDNSSEC => 'DNSSEC';

  @override
  String get buttonLookup => '조회';

  @override
  String get labelAnswer => '응답';

  @override
  String get buttonClearResult => '결과 지우기';

  @override
  String get benchmarkTitle => 'YellowDog 벤치마크';

  @override
  String get textLabelSourceFile => '소스 파일';

  @override
  String get buttonManageSourceFile => '파일 관리';

  @override
  String get textLabelConcurrencyClients => '동시성 클라이언트';

  @override
  String get textHintConcurrencyClients => '예: 10';

  @override
  String get textLabelNTimes => 'N 회';

  @override
  String get textHintNTimes => '예: 10';

  @override
  String get buttonBenchmark => '벤치마크 실행';

  @override
  String get labelBenchmarkResult => '벤치마크 결과';

  @override
  String get labelError => '오류';

  @override
  String get buttonAtRunning => '실행 중';

  @override
  String get nameServerTitle => 'YellowDog 네임 서버';

  @override
  String get nameServerSecondaryTitle => '실시간 로그';

  @override
  String get textLabelServerPort => '서버 포트';

  @override
  String get textHintServerPort => '예: 53';

  @override
  String get textLabelForwarderAddress => '포워더 주소';

  @override
  String get textHintForwarderAddress => '예: 8.8.8.8';

  @override
  String get textLabelForwarderPort => '포워더 포트';

  @override
  String get textHintForwarderPort => '예: 53';

  @override
  String get buttonStartServer => '서버 시작';

  @override
  String get buttonStopServer => '서버 중지';

  @override
  String get smenuAppearance => '모양';

  @override
  String get smenuColorTheme => '색상 테마';

  @override
  String get smenuBenchmark => '벤치마크';

  @override
  String get smenuSourceFile => '소스 파일';

  @override
  String get titleSelectAppearance => '모양 선택';

  @override
  String get titleSelectColorTheme => '색상 테마 선택';

  @override
  String get benchmarkSourceTitle => '벤치마크 소스';

  @override
  String get smenuAddFile => '파일 추가';

  @override
  String get labelLoading => '로드 중';

  @override
  String get addBenchmarkSourceTitle => '벤치마크 소스 추가';

  @override
  String get editBenchmarkSourceTitle => '벤치마크 소스 편집';

  @override
  String get showBenchmarkSourceTitle => '벤치마크 소스 보기';

  @override
  String get textLabelSourceFileName => '이름';

  @override
  String get textHintSourceFileName => '예: 상위 10개 레코드';

  @override
  String get textLabelSourceFileContent => '내용';

  @override
  String get textHintSourceFileContent =>
      '예:\nwww.example.com A\nexample.com CNAME';

  @override
  String get buttonAddSourceFile => '추가';

  @override
  String get buttonEditSourceFile => '편집';

  @override
  String get buttonUpdateSourceFile => '업데이트';

  @override
  String get buttonDeleteSourceFile => '삭제';

  @override
  String get mdnsTitle => '멀티캐스트 DNS';

  @override
  String get mdnsTitleSecondary => 'mDNS 결과';

  @override
  String get mdnsTabTitleQuery => '질의';

  @override
  String get mdnsTabTitleListen => '수신';

  @override
  String get mdnsQueryForm => '질의 양식';

  @override
  String get mdnsListenForm => 'MDNS 메시지 수신';

  @override
  String get required => '필수';

  @override
  String get invalidAddress => '유효하지 않은 주소';

  @override
  String get invalidPort => '유효하지 않은 포트';

  @override
  String get start => '시작';

  @override
  String get stop => '중지';

  @override
  String get pause => '일시 중지';

  @override
  String get resume => '재개';

  @override
  String get clear => '지우기';

  @override
  String get noData => '데이터 없음';

  @override
  String get smenuYellowDog => 'YellowDog';

  @override
  String get smenuSmenuYellowDog => 'YellowDog 정보';

  @override
  String get titleAboutYellowDog => 'YellowDog 정보';

  @override
  String get aboutYellowDog => 'YellowDog, 1988 - 1990';

  @override
  String get aboutYellowDog2 => '당신은 강하고 똑똑하며 충성스러운 개입니다.';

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
  String get compassTitle => 'Compass';

  @override
  String get compassMagneticNorth => 'Magnetic north';

  @override
  String get compassWaitingForSensor => 'Waiting for compass readings…';

  @override
  String get compassUnavailable =>
      'This device does not have the required compass sensors.';

  @override
  String get compassUnsupportedPlatform =>
      'Compass is available on Android and iOS.';

  @override
  String get compassSensorError => 'Unable to read the compass. Try again.';

  @override
  String get compassCalibrationNeeded => 'Calibration recommended';

  @override
  String get compassHelpTitle => 'Using and calibrating the compass';

  @override
  String get compassHelpBody =>
      'Hold your phone flat and keep it away from metal and magnetic accessories. If calibration is recommended, slowly move your phone in a figure-eight pattern. Readings use magnetic north.';

  @override
  String get compassDirectionNorth => 'North';

  @override
  String get compassDirectionNorthEast => 'Northeast';

  @override
  String get compassDirectionEast => 'East';

  @override
  String get compassDirectionSouthEast => 'Southeast';

  @override
  String get compassDirectionSouth => 'South';

  @override
  String get compassDirectionSouthWest => 'Southwest';

  @override
  String get compassDirectionWest => 'West';

  @override
  String get compassDirectionNorthWest => 'Northwest';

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
  String get cameraTitle => 'Camera';

  @override
  String get cameraNoHardwareTitle => 'No Camera Available';

  @override
  String get cameraNoHardwareDescription =>
      'No camera hardware was detected on this device or the camera is currently unavailable.';

  @override
  String get cameraBackToToolbox => 'Back to Toolbox';

  @override
  String get cameraErrorTitle => 'Camera Error';

  @override
  String get editorTitle => 'Editor';

  @override
  String get editorNew => 'New';

  @override
  String get editorOpen => 'Open';

  @override
  String get editorSave => 'Save';

  @override
  String get editorSaveAs => 'Save As';

  @override
  String get editorUndo => 'Undo';

  @override
  String get editorRedo => 'Redo';

  @override
  String get editorUnsaved => 'Unsaved changes';

  @override
  String get editorConfirmTitle => 'Save changes?';

  @override
  String get editorConfirmMessage =>
      'Your changes will be lost if you continue without saving.';

  @override
  String get editorDiscard => 'Discard';

  @override
  String get editorCancel => 'Cancel';

  @override
  String get editorUnsupportedEncoding => 'This file is not valid UTF-8 text.';

  @override
  String get editorBinaryFile =>
      'This file contains binary data and cannot be edited.';

  @override
  String get editorTooLarge =>
      'This file is too large. Open a file smaller than 16 MiB.';

  @override
  String get editorReadFailed =>
      'The file could not be opened. Your document has been kept.';

  @override
  String get editorWriteFailed =>
      'The file could not be saved. Your changes have been kept.';

  @override
  String get activityMonitorTitle => 'Activity Monitor';

  @override
  String get activityMonitorUnsupported =>
      'Activity Monitor currently supports macOS on Intel and Apple Silicon, and Linux on x86_64 and ARM64.';

  @override
  String get activityMonitorLoading => 'Collecting device activity…';

  @override
  String get activityMonitorFailed =>
      'Could not read device activity. Try again.';

  @override
  String get activityMonitorSampling => 'Live · refreshes every second';

  @override
  String get activityMonitorPaused => 'Sampling paused';

  @override
  String get activityMonitorUnavailable => 'Unavailable';

  @override
  String get activityMonitorWaiting => 'Waiting for next sample';

  @override
  String get activityMonitorCpu => 'CPU';

  @override
  String get activityMonitorMemory => 'Memory';

  @override
  String get activityMonitorDisk => 'Disk Activity';

  @override
  String get activityMonitorNetwork => 'Network Activity';

  @override
  String get activityMonitorGpu => 'GPU';

  @override
  String get activityMonitorProcesses => 'Processes & Threads';

  @override
  String get activityMonitorUsed => 'Used';

  @override
  String get activityMonitorTotal => 'Physical memory';

  @override
  String get activityMonitorWired => 'Wired';

  @override
  String get activityMonitorCompressed => 'Compressed';

  @override
  String get activityMonitorSwap => 'Swap used / total';

  @override
  String get activityMonitorPressure => 'Memory pressure';

  @override
  String get activityMonitorPressureNormal => 'Normal';

  @override
  String get activityMonitorPressureWarning => 'Warning';

  @override
  String get activityMonitorPressureCritical => 'Critical';

  @override
  String get activityMonitorRead => 'Read';

  @override
  String get activityMonitorWrite => 'Write';

  @override
  String get activityMonitorReceived => 'Received';

  @override
  String get activityMonitorSent => 'Sent';

  @override
  String get activityMonitorProcessCount => 'Processes';

  @override
  String get activityMonitorThreadCount => 'Threads';

  @override
  String get activityMonitorPartialThreads =>
      'Thread count includes readable processes only.';

  @override
  String activityMonitorPerformanceCore(int id) {
    return 'Performance P$id';
  }

  @override
  String activityMonitorEfficiencyCore(int id) {
    return 'Efficiency E$id';
  }

  @override
  String activityMonitorCore(int id) {
    return 'Core $id';
  }

  @override
  String get activityMonitorHistory => 'Recent samples';

  @override
  String activityMonitorUpdated(String time) {
    return 'Updated $time';
  }

  @override
  String get activityMonitorGpuUnavailable =>
      'GPU activity is not exposed by this device.';

  @override
  String get activityMonitorTelemetry => 'System telemetry';

  @override
  String get activityMonitorThisDevice => 'This device';

  @override
  String get activityMonitorLogicalCores => 'Logical cores';

  @override
  String get activityMonitorSamples => 'Samples';

  @override
  String get activityMonitorCpuHistory => 'CPU history';

  @override
  String get activityMonitorCoreLoad => 'Core load';

  @override
  String get activityMonitorGpuHistory => 'GPU history';

  @override
  String get activityMonitorUser => 'User';

  @override
  String get activityMonitorSystem => 'System';

  @override
  String get activityMonitorIdle => 'Idle';

  @override
  String get activityMonitorAppMemory => 'Application memory';

  @override
  String get activityMonitorCachedFiles => 'Cached files';

  @override
  String get activityMonitorSwapUsed => 'Swap used';

  @override
  String get activityMonitorSwapTotal => 'Swap total';

  @override
  String get activityMonitorBytes => 'Bytes';

  @override
  String get activityMonitorOperations => 'Operations';

  @override
  String get activityMonitorPackets => 'Packets';

  @override
  String get activityMonitorEarlier => 'Earlier';

  @override
  String get activityMonitorNow => 'Now';

  @override
  String get activityMonitorPause => 'Pause';

  @override
  String get activityMonitorResume => 'Resume';

  @override
  String get activityMonitorDataSources => 'Data sources and measurement notes';

  @override
  String get activityMonitorDataNotes =>
      'Metrics come from native OS counters. CPU and I/O rates use differences between consecutive samples and a monotonic clock. The first sample establishes a baseline; unavailable readings remain unavailable. Histories keep the latest 60 samples and restart after missing data or counter resets. Core types are shown only when reported by the OS. Pausing or leaving this page stops sampling.';

  @override
  String get activityMonitorMemoryNotes =>
      'Application and cached memory use native VM counters and may differ from other monitors. Memory pressure shows an OS-reported level, not a percentage.';

  @override
  String get activityMonitorCumulative => 'Cumulative';

  @override
  String get activityMonitorRate => 'Rate';

  @override
  String activityMonitorHistoryWindow(int count) {
    return '$count / 60 samples · 1 s cadence';
  }

  @override
  String get show => '보이기';

  @override
  String get hide => '숨기기';

  @override
  String get exit => '종료';

  @override
  String get add => 'Add';

  @override
  String get edit => '편집';

  @override
  String get delete => '삭제';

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
  String get destinationSetting => '설정';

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
  String get sshKeyImport => '파일에서 가져오기';

  @override
  String get sshKeyImportError =>
      '개인 키 파일을 읽을 수 없습니다. 비어 있지 않은 UTF-8 텍스트 파일을 선택하세요.';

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
  String get sshHostKeyTitle => 'Trust SSH host key?';

  @override
  String get sshHostKeyTrust => 'Trust and connect';

  @override
  String sshHostKeyPrompt(
      String hostname, int port, String type, String fingerprint) {
    return 'The identity of $hostname:$port is not yet trusted.\n\n$type\n$fingerprint\n\nCompare this fingerprint with the server administrator before trusting it.';
  }

  @override
  String get terminalTitle => 'Terminal';

  @override
  String get terminalConfigurationTitle => 'Terminal Configuration';

  @override
  String get terminalPreferencesTitle => 'Terminal Preferences';

  @override
  String get terminalEnvironmentTitle => 'Environment Variables';

  @override
  String get shellProfilesTitle => 'Shell Profiles';

  @override
  String get terminalBrowserUnsupported =>
      'Terminal is available in the Android, iOS, macOS, Linux, and Windows apps.';

  @override
  String get jsonLogInspectorTitle => 'JSON Log Inspector';

  @override
  String get optionKeyBehavior => 'Option Key Behavior';

  @override
  String get optionKeyBehaviorLeftMeta => 'Left Meta';

  @override
  String get optionKeyBehaviorBothMeta => 'Both Meta';

  @override
  String get optionKeyBehaviorNormal => 'Normal';

  @override
  String get optionKeyBehaviorDescription =>
      'Meta sends Esc + key. Normal types special characters.';

  @override
  String get closeTabConfirmTitle => 'Close Tab?';

  @override
  String closeTabConfirmMessage(String title) {
    return '\"$title\" has a running program. Closing the tab will terminate it.';
  }

  @override
  String get quitConfirmTitle => 'Quit GSMLG?';

  @override
  String quitConfirmMessage(int count, String titles) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tabs have running programs:',
      one: '1 tab has a running program:',
    );
    return '$_temp0\n$titles\n\nQuitting will terminate them.';
  }

  @override
  String get quit => 'Quit';

  @override
  String get logCenterTitle => 'Log Center';

  @override
  String get logCenterAllLogs => 'All Logs';

  @override
  String get logCenterSystemLogs => 'System';

  @override
  String get logCenterRefresh => 'Refresh';

  @override
  String get logCenterMaintenance => 'Log Maintenance';

  @override
  String get logCenterPruneAction => 'Delete Old Data…';

  @override
  String get logCenterPruneTitle => 'Delete Old Data';

  @override
  String get logCenterPruneMessage =>
      'Delete records older than the given number of days. This cannot be undone.';

  @override
  String get logCenterPruneDone => 'Log cleanup completed';

  @override
  String logCenterPruneFailed(String error) {
    return 'Cleanup failed: $error';
  }

  @override
  String get logCenterApiLogs => 'API';

  @override
  String get logCenterAgentLogs => 'Agent';

  @override
  String get logCenterUsageLogs => 'Usage';

  @override
  String get logCenterPruneDaysLabel => 'Older than (days)';

  @override
  String get logCenterPruneDaysInvalid =>
      'Enter a whole number of days, 1 or more';

  @override
  String get logCenterPruneScopeCurrent => 'Current tab only';

  @override
  String get logCenterPruneScopeAll => 'All log types';

  @override
  String get logCenterPruneConfirm => 'Delete';

  @override
  String get logCenterExportAction => 'Export JSONL…';

  @override
  String logCenterExportDone(String path) {
    return 'Exported to $path';
  }

  @override
  String logCenterExportFailed(String error) {
    return 'Export failed: $error';
  }

  @override
  String get logFilterCategoryAll => 'Category: All';

  @override
  String get logFilterErrorsOnly => 'Errors only';

  @override
  String get logFilterMethodAll => 'Method: All';

  @override
  String get logApiRequest => 'Request';

  @override
  String get logApiResponse => 'Response';

  @override
  String get logApiHeaders => 'Headers';

  @override
  String get logApiBody => 'Body';

  @override
  String get logApiNoBody => 'No body';

  @override
  String get logApiNoResponse => 'No response recorded';

  @override
  String get logApiBodyBase64 => 'Binary body (base64)';

  @override
  String get logApiBodyTruncated => 'Truncated to the first 1 MiB';

  @override
  String get logApiError => 'Error';

  @override
  String get logApiAborted => 'Aborted';

  @override
  String get logApiCopyJsonl => 'Copy JSONL';

  @override
  String get logApiCopied => 'Copied to clipboard';

  @override
  String get logAgentRunTitle => 'Agent Run';

  @override
  String get logAgentRunEmpty => 'No events recorded for this run';

  @override
  String logDetailLoadFailed(String error) {
    return 'Failed to load: $error';
  }

  @override
  String logAgentConversation(String id) {
    return 'Conversation $id';
  }

  @override
  String logAgentEventCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count events',
      one: '1 event',
    );
    return '$_temp0';
  }

  @override
  String get agentsTitle => 'Agents';

  @override
  String get agentsNewAgent => 'New agent';

  @override
  String get agentsOtherChats => 'Other chats';

  @override
  String get agentsHistory => 'History';

  @override
  String get agentsMore => 'More';

  @override
  String get agentsDeleteTitle => 'Delete agent?';

  @override
  String agentsDeleteMessage(String name) {
    return 'Delete \"$name\"? Its chats move to Other chats.';
  }

  @override
  String get agentsNewChat => 'New chat';

  @override
  String get agentsNoSessions => 'No chats with this agent yet';

  @override
  String get agentsNotFound => 'Agent not found';

  @override
  String get agentsSessionsTitle => 'Chats';

  @override
  String get agentEditorCreateTitle => 'New agent';

  @override
  String get agentEditorEditTitle => 'Edit agent';

  @override
  String get agentEditorProfile => 'Profile';

  @override
  String get agentEditorName => 'Name';

  @override
  String get agentEditorNameRequired => 'Name is required';

  @override
  String get agentEditorAvatar => 'Avatar';

  @override
  String get agentEditorAvatarHint => 'One emoji';

  @override
  String get agentEditorDescription => 'Description';

  @override
  String get agentEditorInstructions => 'Instructions';

  @override
  String get agentEditorInstructionsHint => 'You are a helpful assistant...';

  @override
  String get agentEditorModelSettings => 'Model settings';

  @override
  String get agentEditorThinking => 'Thinking';

  @override
  String get agentEditorThinkingDescription => 'Show the model\'s reasoning';

  @override
  String get agentEditorTools => 'Tools';

  @override
  String get agentEditorAllTools => 'All tools';

  @override
  String get agentEditorAllToolsDescription =>
      'The agent can call every available tool';

  @override
  String get agentModelTitle => 'Model';

  @override
  String get agentModelSelectLocal => 'Select a local model';

  @override
  String get agentModelLocal => 'Local model';

  @override
  String get agentModelNone => 'No configured models';

  @override
  String get agentModelNoneDescription =>
      'Configure local or remote models in Settings.';

  @override
  String get agentModelTemperature => 'Temperature';

  @override
  String get agentModelTemperatureDescription => 'Higher = more creative';

  @override
  String get agentModelTemperatureHelp =>
      '0 = deterministic, 2 = very creative';

  @override
  String get agentModelTopK => 'Top-K';

  @override
  String get agentModelTopKDescription => 'Sampling diversity';

  @override
  String get agentModelTopKHelp =>
      'Lower = more focused, Higher = more diverse';

  @override
  String get agentEditorSaveFailed => 'Could not save the agent. Try again.';

  @override
  String get secrethubAgentTitle => 'SecretHub Agent';

  @override
  String get secrethubAgentSubtitle =>
      'Connect this device to a SecretHub Core service';

  @override
  String get secrethubCoreUrl => 'Core URL';

  @override
  String get secrethubTrust => 'Server trust';

  @override
  String get secrethubTrustSystem => 'System certificates';

  @override
  String get secrethubTrustPinned => 'Pinned CA certificate';

  @override
  String get secrethubPinnedCa => 'CA certificate (PEM)';

  @override
  String get secrethubSecrets => 'Secrets';

  @override
  String get secrethubSecretsHint =>
      'Map an app alias to a secret path in SecretHub.';

  @override
  String get secrethubAlias => 'Alias';

  @override
  String get secrethubPath => 'Secret path';

  @override
  String get secrethubAllowOffline => 'Allow offline access';

  @override
  String get secrethubAddSecret => 'Add secret';

  @override
  String get secrethubSaved => 'SecretHub Agent settings saved';

  @override
  String get secrethubErrorCoreUrl => 'Enter an https:// Core URL with a host.';

  @override
  String get secrethubErrorPinnedCa =>
      'Paste a PEM certificate (-----BEGIN CERTIFICATE-----).';

  @override
  String get secrethubErrorBinding => 'Every secret needs an alias and a path.';

  @override
  String get secrethubErrorDuplicate => 'Aliases must be unique.';

  @override
  String get secrethubStatus => 'Status';

  @override
  String get secrethubNativePlugin => 'Native plugin';

  @override
  String get secrethubNativeUnavailable => 'Not available';

  @override
  String get secrethubConnect => 'Connect to SecretHub';

  @override
  String get secrethubFetch => 'Fetch secrets';

  @override
  String get secrethubPendingPlugin =>
      'Waiting for plugin support (gsmlg-app/secrethub_agent#1)';

  @override
  String get tabGroupUngrouped => 'Ungrouped';

  @override
  String get tabGroupMoveTo => 'Move to group';

  @override
  String get tabGroupNew => 'New group…';

  @override
  String get tabGroupRemove => 'Remove from group';

  @override
  String get tabGroupRename => 'Rename group…';

  @override
  String get tabGroupClose => 'Close group';

  @override
  String get tabGroupNameHint => 'Group name';

  @override
  String get tabRename => 'Rename…';

  @override
  String get tabGroupCloseConfirmTitle => 'Close Group?';

  @override
  String tabGroupCloseConfirmMessage(int count, String titles) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count tabs in this group have running programs:',
      one: '1 tab in this group has a running program:',
    );
    return '$_temp0\n$titles\n\nClosing the group will terminate them.';
  }

  @override
  String get zmodemDownloads => 'Downloads (sz)';

  @override
  String get zmodemDownloadModeFolder => 'Save to folder';

  @override
  String get zmodemDownloadModeAsk => 'Ask where to save';

  @override
  String get zmodemDownloadFolder => 'Download folder';

  @override
  String get zmodemSystemDownloads => 'System Downloads';

  @override
  String get zmodemChooseFolder => 'Choose…';

  @override
  String get zmodemReset => 'Reset';

  @override
  String get zmodemCancel => 'Cancel';

  @override
  String zmodemSavedTo(String path) {
    return 'Saved to $path';
  }

  @override
  String zmodemSavedFiles(int count, String folder) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Saved $count files to $folder',
      one: 'Saved 1 file to $folder',
    );
    return '$_temp0';
  }

  @override
  String zmodemUploaded(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'Uploaded $count files',
      one: 'Uploaded 1 file',
    );
    return '$_temp0';
  }

  @override
  String zmodemSkippedExisting(int count, String name) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count files already exist on the remote and were skipped (run rz -y to overwrite)',
      one:
          '$name already exists on the remote and was skipped (run rz -y to overwrite)',
    );
    return '$_temp0';
  }

  @override
  String get zmodemCancelled => 'Transfer cancelled';

  @override
  String zmodemFailed(String reason) {
    return 'Transfer failed: $reason';
  }

  @override
  String get zmodemShowInFinder => 'Show in Finder';

  @override
  String zmodemFileOf(int index, int count) {
    return '$index of $count';
  }

  @override
  String get tabGroupSelected => 'Group selected tabs';

  @override
  String get sessionSnapshots => 'Saved Tabs and History';

  @override
  String get sessionSaveWorkspace => 'Save Workspace';

  @override
  String get sessionSaveGroup => 'Save Group';

  @override
  String get sessionRestore => 'Restore';

  @override
  String get sessionReplace => 'Replace';

  @override
  String get sessionAppend => 'Append';

  @override
  String get sessionRestorePrompt => 'Restore tabs from your last session?';

  @override
  String get sessionLater => 'Later';

  @override
  String get sessionExitHistory => 'Recent Exits';

  @override
  String get sessionRecovery => 'Crash Recovery';

  @override
  String get sessionManualSaved => 'Manually Saved';

  @override
  String get sessionNoSnapshots => 'No saved sessions yet.';

  @override
  String get sessionSnapshotName => 'Name';

  @override
  String get sessionTargetGroup => 'Target group';

  @override
  String get sessionNewGroup => 'New group';

  @override
  String get sessionRestoreDescription =>
      'Restoration opens new sessions without previous output. Replace closes the selected group, or all tabs for a workspace.';

  @override
  String get sessionUnavailable =>
      'This tab could not be restored. Its configuration is preserved.';

  @override
  String get sessionDirectory => 'Working directory';

  @override
  String get sessionProfile => 'Shell profile';

  @override
  String get sessionHost => 'SSH host';

  @override
  String get sessionPersistenceError =>
      'Tabs could not be saved. Check storage access and retry.';

  @override
  String get sessionDeleteConfirm => 'Delete this saved session?';

  @override
  String get sessionSaved => 'Session saved';

  @override
  String get sessionStorageUnavailable =>
      'Session storage could not be opened. Existing files have been preserved.';

  @override
  String get sessionSecureStorageUnavailable =>
      'Credentials could not be read. Unlock or repair secure storage, then retry.';

  @override
  String get sessionRestoreFailed => 'Restore failed';

  @override
  String sessionDetails(int tabs, int groups) {
    return '$tabs tabs · $groups groups';
  }

  @override
  String get sessionMissingProfile => 'The saved shell profile is unavailable.';

  @override
  String get sessionMissingHost => 'The saved SSH host is unavailable.';

  @override
  String get sessionMissingDirectory =>
      'The saved working directory does not exist.';

  @override
  String get sessionSaveEmpty => 'There are no tabs to save.';

  @override
  String get sessionPreferenceError =>
      'Settings could not be saved. Check storage access and retry.';

  @override
  String get remoteClipboardAllow => 'Allow remote clipboard writes';

  @override
  String get remoteClipboardDescription =>
      'Allow terminal sessions to replace your clipboard. Sessions are trusted by default; you can revoke access in each session\'s clipboard menu. Remote clipboard reads are always denied.';

  @override
  String get remoteClipboardTrust => 'Trust this session for clipboard writes';

  @override
  String get remoteClipboardRevoke => 'Revoke this session\'s clipboard access';

  @override
  String get remoteClipboardEnableFirst =>
      'Enable remote clipboard writes in Terminal settings first.';

  @override
  String get terminalClipboardActions => 'Terminal clipboard and selection';

  @override
  String get terminalSelectText => 'Select text (pause mouse reporting)';

  @override
  String get terminalMouseInteraction => 'Resume application mouse interaction';

  @override
  String get vncTitle => 'VNC';

  @override
  String get vncBrowserUnsupported =>
      'VNC client is not supported in the browser.';

  @override
  String get vncQuickConnect => 'Quick Connect';

  @override
  String get vncAddHost => 'Add Host';

  @override
  String get vncEditHost => 'Edit Host';

  @override
  String get vncDeleteHost => 'Delete Host';

  @override
  String vncDeleteHostConfirm(String name) {
    return 'Delete saved VNC host \"$name\"?';
  }

  @override
  String get vncSavedHosts => 'Saved Hosts';

  @override
  String get vncLanDiscovery => 'LAN Discovery (Bonjour)';

  @override
  String get vncRefreshLan => 'Refresh LAN';

  @override
  String get vncScanningLan => 'Scanning local network...';

  @override
  String get vncNoSavedHosts => 'No saved VNC hosts yet';

  @override
  String get vncNoDiscoveredHosts =>
      'No VNC or macOS Screen Sharing hosts found on LAN';

  @override
  String get vncNameLabel => 'Name';

  @override
  String get vncHostLabel => 'Host';

  @override
  String get vncPortLabel => 'Port';

  @override
  String get vncAuthTypeLabel => 'Authentication';

  @override
  String get vncAuthAuto => 'Auto';

  @override
  String get vncAuthAppleArd => 'macOS (ARD)';

  @override
  String get vncAuthPassword => 'VNC Password';

  @override
  String get vncAuthNone => 'None';

  @override
  String get vncUsernameLabel => 'Username';

  @override
  String get vncPasswordLabel => 'Password';

  @override
  String get vncPasswordKeepHint => 'Leave blank to keep existing password';

  @override
  String get vncClearPassword => 'Clear saved password';

  @override
  String get vncSshTunnelLabel => 'SSH Tunnel';

  @override
  String get vncSshTunnelNone => 'Direct (No Tunnel)';

  @override
  String get vncViewOnlyLabel => 'View Only';

  @override
  String get vncSaveHost => 'Save';

  @override
  String get vncConnect => 'Connect';

  @override
  String get vncDisconnect => 'Disconnect';

  @override
  String get vncReconnect => 'Reconnect';

  @override
  String get vncConnecting => 'Connecting...';

  @override
  String get vncDisconnected => 'Disconnected';

  @override
  String get vncFitScreen => 'Fit Screen';

  @override
  String get vncActualSize => '1:1 Actual Size';

  @override
  String get vncSyncClipboard => 'Send Clipboard';

  @override
  String get vncClipboardCopied => 'Remote clipboard copied';

  @override
  String get vncClipboardSent => 'Clipboard sent to remote host';

  @override
  String get vncClipboardTextUnsupported =>
      'The remote clipboard cannot accept this text.';

  @override
  String get vncTrackpadMode => 'Trackpad Mode';

  @override
  String get vncDirectTouchMode => 'Direct Touch';

  @override
  String get vncFullscreen => 'Fullscreen';

  @override
  String get vncAuthPromptTitle => 'VNC Authentication Required';

  @override
  String get vncMacosSharingHint =>
      'Tip: On macOS, open System Settings → General → Sharing → Screen Sharing (or Remote Management) and ensure access is enabled for your user account.';

  @override
  String get vncSelectDisplay => 'Select Display';

  @override
  String get vncDisplayAll => 'All Displays';

  @override
  String vncDisplayNumber(int index) {
    return 'Display $index';
  }

  @override
  String get vncDisplayLeftHalf => 'Left Half';

  @override
  String get vncDisplayRightHalf => 'Right Half';

  @override
  String get vncDisplayAllShort => 'All';

  @override
  String get vncDisplayPrimary => 'Main';

  @override
  String get vncHideToolbar => 'Hide toolbar';

  @override
  String get vncShortcuts => 'Shortcuts';

  @override
  String get vncSoftKeyboard => 'Soft keyboard';

  @override
  String get vncSoftKeyboardHint => 'Type text to send...';

  @override
  String get vncCloseKeyboardInput => 'Close keyboard input';

  @override
  String get vncLaunchpad => 'Launchpad';

  @override
  String get vncMissionControl => 'Mission Control';

  @override
  String get vncShowDesktop => 'Show Desktop';

  @override
  String get memoryInspectorTitle => '메모리 검사기';

  @override
  String get memoryInspectorBackfill => '색인되지 않은 메모리 색인 생성';

  @override
  String get memoryInspectorEmpty => '이 범위에 메모리가 없습니다.';

  @override
  String get memoryInspectorEnable => '활성화';

  @override
  String get memoryInspectorDisable => '비활성화';

  @override
  String get memoryInspectorDeleteConfirm =>
      '이 메모리를 삭제하고 이후 학습에서 다시 저장되지 않도록 할까요?';

  @override
  String get memoryInspectorConflict =>
      '이 메모리가 변경되었습니다. 편집하기 전에 최신 수정본을 확인하세요.';

  @override
  String get memoryInspectorUnavailable => '사용 가능한 임베딩 모델이 없습니다.';

  @override
  String get memoryInspectorIndexed => '색인 생성됨';

  @override
  String get memoryInspectorPending => '색인 대기 중';

  @override
  String get memoryInspectorDisabled => '비활성화됨';

  @override
  String get memoryInspectorDeleted => '삭제된 메모리';

  @override
  String memoryInspectorIndexProgress(int indexed, int total, int failed) {
    return '$total개 중 $indexed개의 색인을 생성했습니다. 실패: $failed개.';
  }

  @override
  String memoryInspectorRevision(int revision) {
    return '수정본 $revision';
  }

  @override
  String memoryInspectorSource(String source) {
    return '출처: $source';
  }

  @override
  String get agentLearningTitle => '학습 및 스킬';

  @override
  String get agentLearningOff => '학습 끄기';

  @override
  String get agentLearningSuggest => '변경 사항 제안';

  @override
  String get agentLearningAuto => '허용된 범위에서 검증된 변경 사항 적용';

  @override
  String get agentLearningCollect => '대화에서 학습';

  @override
  String get agentLearningApply => '변경 사항 적용';

  @override
  String get agentLearningDismiss => '제안 닫기';

  @override
  String get agentLearningLock => '잠금';

  @override
  String get agentLearningUnlock => '잠금 해제';

  @override
  String get agentLearningRollback => '버전 복원';

  @override
  String get knowledgeTitle => 'GaoKnowledge';

  @override
  String get knowledgeIntro =>
      'Connect a bundle to download all its files, edit them offline and sync changes across devices.';

  @override
  String get knowledgeAdd => 'Add connection';

  @override
  String get knowledgeName => 'Connection name';

  @override
  String get knowledgeBundle => 'Bundle ID';

  @override
  String get knowledgeAdmin => 'Admin URL';

  @override
  String get knowledgeS3 => 'S3 endpoint';

  @override
  String get knowledgeToken => 'Sync token';

  @override
  String get knowledgeAccess => 'S3 access key ID';

  @override
  String get knowledgeSecret => 'S3 secret key';

  @override
  String get knowledgeAdvanced => 'Fallback endpoints and mTLS';

  @override
  String get knowledgeFallbackAdmin => 'Fallback Admin URL';

  @override
  String get knowledgeFallbackS3 => 'Fallback S3 endpoint';

  @override
  String get knowledgeCertificate => 'Client certificate (PEM)';

  @override
  String get knowledgePrivateKey => 'Client private key (PEM)';

  @override
  String get knowledgePair =>
      'Provide both endpoints or both certificate files together.';

  @override
  String get knowledgeRequired => 'This field is required.';

  @override
  String get knowledgeCredentials => 'Update credentials';

  @override
  String get knowledgeDisconnect => 'Disconnect';

  @override
  String get knowledgeDisconnectHint =>
      'Remove the credentials and stop syncing? Local files and pending changes will stay on this device.';

  @override
  String get knowledgeDisconnected => 'Disconnected';

  @override
  String get knowledgeSync => 'Sync now';

  @override
  String get knowledgeSyncing => 'Syncing…';

  @override
  String get knowledgePaused => 'Paused';

  @override
  String get knowledgeReady => 'Available offline';

  @override
  String get knowledgeSynced => 'Synced at last check';

  @override
  String knowledgeLast(String time) {
    return 'Last check · $time';
  }

  @override
  String get knowledgeInventory => 'Inventory';

  @override
  String get knowledgeVerified => 'Verified';

  @override
  String get knowledgeUnverified => 'Not verified';

  @override
  String knowledgePages(int count) {
    return 'Reading inventory · $count pages';
  }

  @override
  String get knowledgeFiles => 'Files';

  @override
  String get knowledgePending => 'Pending uploads';

  @override
  String get knowledgeUncertain => 'Awaiting confirmation';

  @override
  String get knowledgeConflicts => 'Conflicts';

  @override
  String get knowledgeWaiting => 'Waiting for download';

  @override
  String get knowledgeEmpty => 'No files here yet.';

  @override
  String get knowledgeNew => 'New text file';

  @override
  String get knowledgePath => 'Bundle-relative path';

  @override
  String get knowledgeImport => 'Import file';

  @override
  String get knowledgeReplace => 'Replace from file';

  @override
  String get knowledgeExport => 'Export file';

  @override
  String get knowledgeRename => 'Rename or move';

  @override
  String knowledgeConfirmDelete(String path) {
    return 'Delete $path? This change will sync to other devices.';
  }

  @override
  String knowledgeConfirmReplace(String path) {
    return 'Replace $path with the selected file?';
  }

  @override
  String get knowledgeDeleted => 'Deleted';

  @override
  String get knowledgeCompare => 'Review conflict';

  @override
  String get knowledgeLocal => 'On this device';

  @override
  String get knowledgeRemote => 'On the server';

  @override
  String get knowledgeKeepLocal => 'Keep local';

  @override
  String get knowledgeKeepRemote => 'Use remote';

  @override
  String get knowledgeKeepBoth => 'Keep both';

  @override
  String get knowledgeBinary =>
      'Preview unavailable. Export this file to open it in another app.';

  @override
  String get knowledgeError =>
      'The operation failed. Check your connection and local storage, then try again.';

  @override
  String knowledgeErrorCode(String code) {
    return 'Sync needs attention · $code';
  }

  @override
  String get knowledgeStale =>
      'The file changed. Reopen it or save your edits under another name.';

  @override
  String get knowledgeInvalidPath =>
      'Choose an unused relative path without hidden names or empty segments.';

  @override
  String get knowledgeInvalidConnection =>
      'Check the bundle ID, credentials and endpoint URLs. Use HTTPS for remote connections.';

  @override
  String get knowledgeOffline => 'Offline · local changes are kept';

  @override
  String get knowledgeScopeChanged =>
      'Account or storage changed. Verify the original credentials or create a separate connection.';

  @override
  String get backendAccount => 'Account and cloud services';

  @override
  String get backendIntro =>
      'Connect a trusted GSMLG server for AI models and optional WHOIS lookups. Local tools work without signing in.';

  @override
  String get backendEmail => 'Email';

  @override
  String get backendPassword => 'Password';

  @override
  String get backendDevice => 'Device name';

  @override
  String get backendLogin => 'Sign in';

  @override
  String get backendRegister => 'Create account';

  @override
  String get backendLogout => 'Sign out';

  @override
  String get backendShowPassword => 'Toggle password visibility';

  @override
  String get backendUnauthorized =>
      'Check your email and password or sign in again.';

  @override
  String get backendInvalid => 'Check the details and try again.';

  @override
  String get backendRegistrationDisabled =>
      'This server does not allow new accounts. Sign in with an existing account.';

  @override
  String get backendRateLimited => 'Too many requests. Try again later.';

  @override
  String get backendUnavailable =>
      'Unable to load this account. Check the server and network, then retry.';

  @override
  String get backendLogoutFailed =>
      'Could not confirm sign-out on the server. Revoke this device from another session if needed.';

  @override
  String get backendOrigin => 'Enter the server HTTPS URL without a path.';

  @override
  String get backendPasswordRule =>
      'Use at least 8 characters and at most 72 UTF-8 bytes.';

  @override
  String get backendIncomplete =>
      'Some data could not be refreshed. Try again later.';

  @override
  String get backendServices => 'Available services';

  @override
  String get backendWhois => 'Cloud WHOIS';

  @override
  String get backendWhoisHelp =>
      'Send toolbox queries to this server. Turn off for direct TCP lookups.';

  @override
  String get backendRequests => 'Total requests';

  @override
  String get backendTokens => 'Total tokens';

  @override
  String get backendRpm => 'Requests per minute';

  @override
  String get backendRpd => 'Requests per day';

  @override
  String get backendModelsHelp =>
      'Open Agents to select a model for each agent.';

  @override
  String get backendDevices => 'Signed-in devices';

  @override
  String get backendRevoke => 'Revoke device';

  @override
  String get backendRevokeConfirm =>
      'This device will lose access and must sign in again.';

  @override
  String get backendDeviceFailure =>
      'Device request failed. Refresh and try again.';

  @override
  String get backendDns => 'DNS records';

  @override
  String get backendIP => 'IP location';

  @override
  String get backendOcr => 'Extract image text';

  @override
  String get backendSend => 'Send to server';

  @override
  String get backendImage => 'Select PNG or JPEG · up to 3 MiB';

  @override
  String get backendUploadNotice =>
      'The selected image, including its metadata, goes to this server and its AI provider only when you press Send.';

  @override
  String get backendEmpty => 'No results';

  @override
  String get backendToolFailure =>
      'Request failed. Check the input, permissions and connection.';

  @override
  String get backendRecordType => 'Record type';
}
