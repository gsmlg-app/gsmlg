// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Spanish Castilian (`es`).
class AppLocalizationsEs extends AppLocalizations {
  AppLocalizationsEs([String locale = 'es']) : super(locale);

  @override
  String agentStatusLabel(String status) {
    String _temp0 = intl.Intl.selectLogic(
      status,
      {
        'queued': 'En cola',
        'active': 'Activo',
        'pending': 'Pendiente',
        'running': 'En ejecución',
        'waiting': 'En espera',
        'paused': 'En pausa',
        'blocked': 'Bloqueado',
        'completed': 'Completado',
        'cancelled': 'Cancelado',
        'failed': 'Fallido',
        'interrupted': 'Interrumpido',
        'accepted': 'Aceptado',
        'applying': 'Aplicando',
        'applied': 'Aplicado',
        'finished': 'Finalizado',
        'expired': 'Caducado',
        'denied': 'Denegado',
        'skipped': 'Omitido',
        'attention': 'Requiere atención',
        'sending': 'Enviando',
        'delivered': 'Entregado',
        'unknown': 'Desconocido',
        'other': '$status',
      },
    );
    return '$_temp0';
  }

  @override
  String get agentMobileHostLimits =>
      'Las tareas locales se ejecutan en primer plano. Use un equipo de escritorio para procesos de shell persistentes y tareas programadas.';

  @override
  String get agentVerificationCommand => 'Comando de verificación';

  @override
  String get agentCommandArguments => 'Argumentos (matriz JSON)';

  @override
  String get agentAddCheck => 'Añadir comprobación';

  @override
  String get agentChildRoles => 'Permitir rol del subagente';

  @override
  String get agentBudget => 'Presupuesto de tarea';

  @override
  String get agentModelSteps => 'Pasos del modelo';

  @override
  String get agentExtendBudget => 'Añadir 25 pasos, 100 llamadas y una hora';

  @override
  String get agentMemoryAccess => 'Acceso a la memoria';

  @override
  String get agentMemoryRead => 'Leer';

  @override
  String get agentMemoryWrite => 'Escribir';

  @override
  String get agentGateway => 'Pasarela de agentes';

  @override
  String get agentGatewayLocal => 'Servidor en este equipo';

  @override
  String get agentGatewayRemote => 'Servidor remoto';

  @override
  String get agentGatewayPair => 'Vincular dispositivo';

  @override
  String get agentGatewayDevice => 'Nombre del dispositivo';

  @override
  String get agentGatewayToken => 'Credencial del dispositivo';

  @override
  String get agentGatewayFile => 'Archivo del proyecto';

  @override
  String get agentGatewayRequests => 'Solicitudes del dispositivo';

  @override
  String get agentChannels => 'Canales de notificación';

  @override
  String get agentChannelEndpoint => 'URL de entrega';

  @override
  String get agentChannelSecret => 'Clave de firma';

  @override
  String get agentChannelDelivery => 'Notificaciones de la programación';

  @override
  String get agentAutomation => 'Automatización';

  @override
  String get agentScheduleTiming => 'Tipo de programación';

  @override
  String get agentScheduleOnce => 'Una vez';

  @override
  String get agentScheduleInterval => 'Intervalo';

  @override
  String get agentScheduleMinutes => 'Intervalo (minutos)';

  @override
  String get agentScheduleFirst => 'Inicio (ISO 8601 con zona horaria)';

  @override
  String get agentScheduleTimeout => 'Tiempo límite (minutos)';

  @override
  String get agentScheduleRetries => 'Reintentos tras un fallo de inferencia';

  @override
  String get agentScheduleStart => 'Hora de inicio (0–23)';

  @override
  String get agentScheduleEnd => 'Hora de fin (0–23)';

  @override
  String get agentScheduleOverlap => 'Permitir ejecuciones simultáneas';

  @override
  String get agentScheduleCatchUp => 'Recuperar una ejecución omitida';

  @override
  String get agentScheduleReuse => 'Reutilizar esta conversación';

  @override
  String get agentAutomationCron => 'Expresión cron (5 campos)';

  @override
  String get agentAutomationZone => 'Zona horaria';

  @override
  String get agentNoGitChanges => 'Sin cambios en archivos rastreados';

  @override
  String get agentModelRetainResponse =>
      'Permitir que el proveedor guarde respuestas para recuperarlas';

  @override
  String get agentModelRouting => 'Enrutamiento de modelos';

  @override
  String get agentModelContextLimit => 'Ventana de contexto (tokens)';

  @override
  String get agentModelFallbackAdd => 'Añadir modelo alternativo';

  @override
  String get agentModelFallbackToCloud =>
      'Permitir pasar del dispositivo a la nube';

  @override
  String get agentModelFallbackToLocal =>
      'Permitir pasar de la nube al dispositivo';

  @override
  String get agentModelTools => 'Llamadas a herramientas';

  @override
  String get agentModelImages => 'Entrada de imágenes';

  @override
  String get agentModelJson => 'Salida estructurada';

  @override
  String get agentKeepSessionJobs =>
      'Conservar los procesos de sesión después de cada ejecución';

  @override
  String get agentProcessInput => 'Entrada del proceso';

  @override
  String get agentSendProcessInput => 'Enviar entrada';

  @override
  String get agentProcessExitCode => 'Código de salida';

  @override
  String get agentProcessStarting => 'Iniciando';

  @override
  String get agentProcessRunning => 'En ejecución';

  @override
  String get agentProcessStopping => 'Deteniéndose';

  @override
  String get agentProcessCompleted => 'Completado';

  @override
  String get agentProcessFailed => 'Fallido';

  @override
  String get agentProcessUnknown => 'Desconocido';

  @override
  String get agentPluginsTitle => 'Complementos';

  @override
  String get agentPluginImport => 'Importar carpeta de complemento';

  @override
  String get agentPluginUpdate => 'Actualizar complemento';

  @override
  String get agentPluginDesktopOnly => 'Requiere un equipo de escritorio';

  @override
  String get agentGoals => 'Tareas persistentes';

  @override
  String get agentGoalOutcome => 'Objetivo';

  @override
  String get agentGoalFilePath => 'Archivo de verificación';

  @override
  String get agentGoalExpectedText => 'Texto requerido en el archivo';

  @override
  String get agentGoalStart => 'Iniciar tarea';

  @override
  String get agentGoalChooseWorkspace =>
      'Primero elige un espacio de trabajo para esta sesión.';

  @override
  String get agentGoalInput => 'Mensaje de tarea';

  @override
  String get agentGoalQueue => 'Poner en cola';

  @override
  String get agentGoalSteer => 'Ajustar tarea actual';

  @override
  String get agentApprove => 'Aprobar';

  @override
  String get agentDeny => 'Denegar';

  @override
  String get agentApprovalRequested => 'Se solicita aprobación';

  @override
  String get agentWorkspace => 'Espacio de trabajo';

  @override
  String get agentWorkspaceReauthorize =>
      'Selecciona de nuevo la carpeta original del proyecto para recuperar el acceso';

  @override
  String get agentChooseWorkspace => 'Elegir carpeta del proyecto';

  @override
  String get agentAppWorkspace => 'Usar el espacio de la aplicación';

  @override
  String get agentDisconnectWorkspace => 'Desconectar espacio de trabajo';

  @override
  String get agentWorkspaceClipped => 'Vista previa parcial';

  @override
  String get agentWorkspaceArtifacts => 'Artefactos';

  @override
  String get agentWorkspaceConflict =>
      'El archivo ha cambiado. Vuelve a abrirlo para cargar la versión actual.';

  @override
  String get agentWorkspaceRoot => 'Directorio raíz';

  @override
  String get agentProjectInstructions => 'Instrucciones del proyecto';

  @override
  String get appName => 'Plantilla de aplicación Flutter';

  @override
  String get errorOccurred => 'Se produjo un error';

  @override
  String get backToHome => 'Volver al inicio';

  @override
  String get welcomeHome => 'Bienvenido a mi aplicación';

  @override
  String get ok => 'Aceptar';

  @override
  String get cancel => 'Cancelar';

  @override
  String get loading => 'Cargando';

  @override
  String get success => 'Éxito';

  @override
  String get error => 'Error';

  @override
  String get undo => 'Deshacer';

  @override
  String get navHome => 'Inicio';

  @override
  String get navService => 'Service';

  @override
  String get navToolbox => 'Toolbox';

  @override
  String get navShowcase => 'Escaparate';

  @override
  String get navSetting => 'Ajustes';

  @override
  String get settingsTitle => 'Ajustes de YellowDog';

  @override
  String get smenuTheme => 'Tema';

  @override
  String get appearance => 'Apariencia';

  @override
  String get accentColor => 'Color de acento';

  @override
  String get language => 'Idioma';

  @override
  String get retry => 'Reintentar';

  @override
  String get lightTheme => 'Claro';

  @override
  String get darkTheme => 'Oscuro';

  @override
  String get systemTheme => 'Sistema';

  @override
  String get nslookupTitle => 'Búsqueda NS YellowDog';

  @override
  String get bmenuNSLookup => 'Búsqueda NS';

  @override
  String get bmenuBenchmark => 'Benchmark';

  @override
  String get bmenuDns => 'Servidor';

  @override
  String get bmenuMDns => 'mDNS';

  @override
  String get bmenuSettings => 'Ajustes';

  @override
  String get textLabelRRName => 'Nombre';

  @override
  String get textHintRRName => 'Nombre del registro de recurso DNS';

  @override
  String get textLabelRRType => 'Tipo';

  @override
  String get textHintRRType => 'Tipo de registro de recurso DNS';

  @override
  String get textLabelRRClass => 'Clase';

  @override
  String get textHintRRClass => 'Clase DNS';

  @override
  String get textLabelRRData => 'Datos';

  @override
  String get textLabelRRTimeToLive => 'TTL';

  @override
  String get textLabelProtocol => 'Protocolo';

  @override
  String get textHintProtocol => 'Protocolo de consulta DNS';

  @override
  String get textLabelServer => 'Servidor de nombres';

  @override
  String get textHintServer =>
      'Servidor DNS, p. ej. 8.8.8.8#53 o 2001:4860:4860::8888#53';

  @override
  String get textLabelECS => 'ECS';

  @override
  String get textHintECS => 'Subred de cliente EDNS';

  @override
  String get textLabelDNSSEC => 'DNSSEC';

  @override
  String get buttonLookup => 'Buscar';

  @override
  String get labelAnswer => 'Respuesta';

  @override
  String get buttonClearResult => 'Limpiar resultado';

  @override
  String get benchmarkTitle => 'Benchmark YellowDog';

  @override
  String get textLabelSourceFile => 'Archivo fuente';

  @override
  String get buttonManageSourceFile => 'Administrar archivo';

  @override
  String get textLabelConcurrencyClients => 'Clientes simultáneos';

  @override
  String get textHintConcurrencyClients => 'por ejemplo, 10';

  @override
  String get textLabelNTimes => 'N veces';

  @override
  String get textHintNTimes => 'por ejemplo, 10';

  @override
  String get buttonBenchmark => 'Ejecutar benchmark';

  @override
  String get labelBenchmarkResult => 'Resultado del benchmark';

  @override
  String get labelError => 'Error';

  @override
  String get buttonAtRunning => 'En ejecución';

  @override
  String get nameServerTitle => 'Servidor de nombres YellowDog';

  @override
  String get nameServerSecondaryTitle => 'Registro en tiempo real';

  @override
  String get textLabelServerPort => 'Puerto del servidor';

  @override
  String get textHintServerPort => 'por ejemplo, 53';

  @override
  String get textLabelForwarderAddress => 'Dirección del reenviador';

  @override
  String get textHintForwarderAddress => 'por ejemplo, 8.8.8.8';

  @override
  String get textLabelForwarderPort => 'Puerto del reenviador';

  @override
  String get textHintForwarderPort => 'por ejemplo, 53';

  @override
  String get buttonStartServer => 'Iniciar servidor';

  @override
  String get buttonStopServer => 'Detener servidor';

  @override
  String get smenuAppearance => 'Apariencia';

  @override
  String get smenuColorTheme => 'Tema de color';

  @override
  String get smenuBenchmark => 'Benchmark';

  @override
  String get smenuSourceFile => 'Archivo fuente';

  @override
  String get titleSelectAppearance => 'Seleccionar apariencia';

  @override
  String get titleSelectColorTheme => 'Seleccionar tema de color';

  @override
  String get benchmarkSourceTitle => 'Fuente de benchmark';

  @override
  String get smenuAddFile => 'Agregar archivo';

  @override
  String get labelLoading => 'Cargando';

  @override
  String get addBenchmarkSourceTitle => 'Agregar fuente de benchmark';

  @override
  String get editBenchmarkSourceTitle => 'Editar fuente de benchmark';

  @override
  String get showBenchmarkSourceTitle => 'Mostrar fuente de benchmark';

  @override
  String get textLabelSourceFileName => 'Nombre';

  @override
  String get textHintSourceFileName => 'por ejemplo, 10 registros principales';

  @override
  String get textLabelSourceFileContent => 'Contenido';

  @override
  String get textHintSourceFileContent =>
      'por ejemplo:\nwww.example.com A\nexample.com CNAME';

  @override
  String get buttonAddSourceFile => 'Agregar';

  @override
  String get buttonEditSourceFile => 'Editar';

  @override
  String get buttonUpdateSourceFile => 'Actualizar';

  @override
  String get buttonDeleteSourceFile => 'Eliminar';

  @override
  String get mdnsTitle => 'DNS multidifusión';

  @override
  String get mdnsTitleSecondary => 'Resultado de mDNS';

  @override
  String get mdnsTabTitleQuery => 'Consulta';

  @override
  String get mdnsTabTitleListen => 'Escuchar';

  @override
  String get mdnsQueryForm => 'Formulario de consulta';

  @override
  String get mdnsListenForm => 'Escuchar mensaje mDNS';

  @override
  String get required => 'Obligatorio';

  @override
  String get invalidAddress => 'Dirección no válida';

  @override
  String get invalidPort => 'Puerto no válido';

  @override
  String get start => 'Iniciar';

  @override
  String get stop => 'Detener';

  @override
  String get pause => 'Pausar';

  @override
  String get resume => 'Reanudar';

  @override
  String get clear => 'Limpiar';

  @override
  String get noData => 'Sin datos';

  @override
  String get smenuYellowDog => 'YellowDog';

  @override
  String get smenuSmenuYellowDog => 'Acerca de YellowDog';

  @override
  String get titleAboutYellowDog => 'Acerca de YellowDog';

  @override
  String get aboutYellowDog => 'En memoria de YellowDog, 1988-1990';

  @override
  String get aboutYellowDog2 => 'Eres un perro fuerte, inteligente y leal';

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
  String get show => 'Mostrar';

  @override
  String get hide => 'Ocultar';

  @override
  String get exit => 'Salir';

  @override
  String get add => 'Add';

  @override
  String get edit => 'Editar';

  @override
  String get delete => 'Eliminar';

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
  String get destinationSetting => 'Configuración';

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
  String get sshKeyImport => 'Importar desde un archivo';

  @override
  String get sshKeyImportError =>
      'No se pudo leer el archivo de la clave privada. Elige un archivo de texto UTF-8 que no esté vacío.';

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
  String get memoryInspectorTitle => 'Inspector de memoria';

  @override
  String get memoryInspectorBackfill => 'Indexar recuerdos pendientes';

  @override
  String get memoryInspectorEmpty => 'No hay recuerdos en este ámbito.';

  @override
  String get memoryInspectorEnable => 'Activar';

  @override
  String get memoryInspectorDisable => 'Desactivar';

  @override
  String get memoryInspectorDeleteConfirm =>
      '¿Eliminar este recuerdo e impedir que vuelva a guardarse en futuros aprendizajes?';

  @override
  String get memoryInspectorConflict =>
      'Este recuerdo ha cambiado. Revisa la última revisión antes de editarlo.';

  @override
  String get memoryInspectorUnavailable =>
      'No hay ningún modelo de representaciones vectoriales disponible.';

  @override
  String get memoryInspectorIndexed => 'Indexado';

  @override
  String get memoryInspectorPending => 'Pendiente de indexación';

  @override
  String get memoryInspectorDisabled => 'Desactivado';

  @override
  String get memoryInspectorDeleted => 'Recuerdo eliminado';

  @override
  String memoryInspectorIndexProgress(int indexed, int total, int failed) {
    return 'Indexados $indexed de $total. Fallidos: $failed.';
  }

  @override
  String memoryInspectorRevision(int revision) {
    return 'Revisión $revision';
  }

  @override
  String memoryInspectorSource(String source) {
    return 'Origen: $source';
  }

  @override
  String get agentLearningTitle => 'Aprendizaje y habilidades';

  @override
  String get agentLearningOff => 'Desactivar el aprendizaje';

  @override
  String get agentLearningSuggest => 'Sugerir cambios';

  @override
  String get agentLearningAuto =>
      'Aplicar cambios verificados en el ámbito permitido';

  @override
  String get agentLearningCollect => 'Aprender de una conversación';

  @override
  String get agentLearningApply => 'Aplicar cambio';

  @override
  String get agentLearningDismiss => 'Descartar';

  @override
  String get agentLearningLock => 'Bloquear';

  @override
  String get agentLearningUnlock => 'Desbloquear';

  @override
  String get agentLearningRollback => 'Restaurar versión';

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
