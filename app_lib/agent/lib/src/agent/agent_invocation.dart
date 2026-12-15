import 'dart:convert';

import 'package:equatable/equatable.dart';

import '../models/agent_metadata.dart';
import '../models/message.dart';

enum InvocationStatus {
  prepared,
  started,
  succeeded,
  failed,
  cancelled,
  unknown,
}

/// Represents an audited execution receipt for a tool call.
class ToolInvocationReceipt extends Equatable {
  const ToolInvocationReceipt({
    required this.runId,
    required this.callId,
    required this.invocationId,
    required this.toolName,
    required this.arguments,
    required this.status,
    this.result,
    this.isError = false,
    required this.timestamp,
    this.backend,
    this.durationMs,
    this.errorType,
    this.stackTrace,
  });

  final String runId;
  final String callId;
  final String invocationId;
  final String toolName;
  final String arguments;
  final InvocationStatus status;
  final dynamic result;
  final bool isError;
  final DateTime timestamp;

  /// `shell|sub_agent|memory|skill|tool_executor|none`.
  final String? backend;
  final int? durationMs;
  final String? errorType;
  final String? stackTrace;

  static String messageId(String runId, String invocationId) =>
      '$runId:tool:$invocationId';

  /// The same stable projection is used during dispatch and crash recovery.
  ToolResponseMessage toMessage(String sessionId) => ToolResponseMessage(
    id: messageId(runId, invocationId),
    toolName: toolName,
    toolCallId: callId,
    content: result is String ? result as String : jsonEncode(result),
    isError: isError,
    conversationId: sessionId,
    timestamp: timestamp,
    agentMetadata: AgentMessageMetadata(
      version: 1,
      toolCallId: callId,
      toolName: toolName,
      toolArguments: arguments,
      isError: isError,
      receiptId: messageId(runId, invocationId),
      receiptStatus: status.name,
      microsecondTimestamp: timestamp.microsecondsSinceEpoch,
    ).encode(),
  );

  Map<String, dynamic> toJson() => {
    'runId': runId,
    'callId': callId,
    'invocationId': invocationId,
    'toolName': toolName,
    'arguments': arguments,
    'status': status.name,
    'result': result,
    'isError': isError,
    'timestamp': timestamp.toIso8601String(),
    'backend': backend,
    'durationMs': durationMs,
    'errorType': errorType,
    'stackTrace': stackTrace,
  };

  factory ToolInvocationReceipt.fromJson(Map<String, dynamic> json) {
    return ToolInvocationReceipt(
      runId: json['runId'] as String,
      callId: json['callId'] as String,
      invocationId: json['invocationId'] as String? ?? json['callId'] as String,
      toolName: json['toolName'] as String,
      arguments: json['arguments'] as String? ?? '',
      status: InvocationStatus.values.firstWhere(
        (e) => e.name == json['status'],
        orElse: () => InvocationStatus.unknown,
      ),
      result: json['result'],
      isError: json['isError'] as bool? ?? false,
      timestamp: json['timestamp'] != null
          ? DateTime.tryParse(json['timestamp'] as String) ?? DateTime.now()
          : DateTime.now(),
      backend: json['backend'] as String?,
      durationMs: json['durationMs'] as int?,
      errorType: json['errorType'] as String?,
      stackTrace: json['stackTrace'] as String?,
    );
  }

  @override
  List<Object?> get props => [
    runId,
    callId,
    invocationId,
    toolName,
    arguments,
    status,
    result,
    isError,
    timestamp,
    backend,
    durationMs,
    errorType,
    stackTrace,
  ];
}
