/// Op names and helpers shared by the agent services server and client.
///
/// Request: `{id, op, args, reply}`; unary reply: `{id, ok, value|error}`;
/// stream reply: `{id, started}` then `{id, chunk}`* then `{id, done}` or `{id, error}`;
/// cancel: `{id, op: 'cancel', reply}`; server shutdown: `{closed: true}`.
library;

import 'dart:convert';
import 'package:agent_runtime/agent_runtime.dart'
    show AgentException, AgentExceptionCode;
import 'package:crypto/crypto.dart';

String? agentStateRevision(String? state) =>
    state == null ? null : sha256.convert(utf8.encode(state)).toString();

const opMcpDiscover = 'mcp.discover';
const opMcpCall = 'mcp.call';
const opReadSkill = 'skills.read';
const opWorkspaceContext = 'workspace.context';
const opWorkspaceExecute = 'workspace.execute';
const opSecretsRead = 'secrets.read';
const opListDnsZones = 'data.listDnsZones';
const opFindDnsZones = 'data.findDnsZones';
const opServiceAccountById = 'data.serviceAccountById';
const opServiceAccountsByProvider = 'data.serviceAccountsByProvider';
const opLocalLlmGenerate = 'localLlm.generate';
const opLocalLlmStop = 'localLlm.stop';
const opMemoryExecute = 'memory.execute';
const opShellExecute = 'shell.execute';
const opShellCleanupRun = 'shell.cleanupRun';
const opSessionLoadState = 'session.loadState';
const opSessionSaveState = 'session.saveState';
const opSessionDeleteState = 'session.deleteState';
const opSessionSaveMessage = 'session.saveMessage';
const opSessionSaveCancelledPartial = 'session.saveCancelledPartial';
const opSessionDeleteMessage = 'session.deleteMessage';
const opSessionLoadMessages = 'session.loadMessages';
const opPrepareInvocation = 'invocation.prepare';
const opSteerForTurn = 'goal.steerForTurn';
const opReserveGeneration = 'goal.reserveGeneration';
const opBeginInvocation = 'invocation.begin';
const opFinishInvocation = 'invocation.finish';
const opChildOperation = 'child.operation';
const opCancel = 'cancel';

/// [RemoteAgentError.type] reported when the bridge is closed.
const servicesClosedType = 'AgentServicesClosed';

/// [RemoteAgentError.type] reported when a generation is never acknowledged.
const servicesTimeoutType = 'AgentServicesTimeout';

Map<String, Object?> errorToWire(Object e) => {
  'type': e.runtimeType.toString(),
  'message': e is AgentException ? e.message : e.toString(),
  if (e is AgentException && e.code == AgentExceptionCode.cancelled)
    'cancelled': true,
};

const opArchiveContext = 'context.archive';
const opScheduleOperation = 'schedule.operation';
const opReadArtifact = 'artifact.read';
