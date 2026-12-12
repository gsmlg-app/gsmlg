/// Core chat library with models and repositories for on-device LLM chat.
library;

// Models
export 'src/models/agent_definition.dart';
export 'src/models/message.dart';
export 'src/models/conversation.dart';
export 'src/models/model_config.dart';
export 'src/models/backplane_settings.dart';
export 'src/models/inference.dart';
export 'src/models/agent_metadata.dart';
export 'src/models/wire_codecs.dart';
export 'src/isolate/wire.dart';
export 'src/isolate/services_client.dart';
export 'src/isolate/services_server.dart';
export 'src/isolate/agent_host.dart';
export 'src/isolate/agent_worker.dart' show agentEntryPoint;

// Agent Runtime
export 'src/agent/agent_event.dart';
export 'src/agent/agent_event_logger.dart';
export 'src/agent/agent_invocation.dart';
export 'src/agent/agent_runner.dart';
export 'src/agent/run_coordinator.dart';
export 'src/agent/goal_coordinator.dart';
export 'src/agent/child_run_service.dart';
export 'src/services/invocation_journal.dart';
export 'src/services/agent_channels.dart';
export 'src/agent/chat_agent_runtime.dart';
export 'src/agent/agent_learning_service.dart';
export 'src/agent/memory_provider.dart';
export 'src/agent/memory_semantic_index.dart';
export 'src/agent/plugin_consumer.dart';
export 'src/agent/agent_plugin_repository.dart';
export 'src/agent/repository_agent_llm_client.dart';
export 'src/agent/context_engine.dart';
export 'src/agent/shell_service.dart';
export 'src/agent/skill_registry.dart';
export 'src/agent/sub_agent_supervisor.dart';
export 'src/agent/tool_gateway.dart';

export 'package:dio/dio.dart' show CancelToken;
export 'package:app_logging/app_logging.dart' show LogContext;
export 'package:agent_runtime/agent_runtime.dart'
    show AgentException, AgentExceptionCode;

// Repositories
export 'src/repositories/gemma_repository.dart';
export 'src/repositories/local_model_access.dart';
export 'src/repositories/agent_repository.dart';
export 'src/repositories/chat_storage_repository.dart';
export 'src/repositories/remote_llm_repository.dart';
export 'src/repositories/backplane_service_repository.dart';

// Services
export 'src/services/dart_mcp_tool_client.dart';
export 'src/services/tool_executor.dart';
export 'src/services/secret_reader.dart';
export 'src/services/tool_data_source.dart';
export 'src/services/agent_keep_alive.dart';
export 'src/services/agent_session_store.dart';
export 'src/services/local_llm_gateway.dart';

export 'src/services/conversation_title_generator.dart';
export 'src/services/minicpm_title_backend.dart';

export 'src/services/agent_artifact_store.dart' show AgentArtifactStore;
export 'src/services/agent_workspace_repository.dart';
export 'src/services/workspace_bookmarks.dart';
export 'src/services/workspace_service.dart';
export 'src/services/agent_shell_jobs.dart';

export 'src/services/agent_scheduler.dart';
export 'src/services/workspace_tools.dart'
    show scheduleToolDefinitions, workspaceToolDefinitions, readArtifactTool;

export 'src/services/agent_gateway.dart';
export 'src/services/remote_gateway_client.dart';

export 'src/agent/agent_control_plane.dart';
