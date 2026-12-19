import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:agent_runtime/agent_runtime.dart' as rt;
import 'package:crypto/crypto.dart';

import '../models/model_config.dart';

class ContextWindowExceeded implements Exception {
  const ContextWindowExceeded(this.message);
  final String message;
  @override
  String toString() => message;
}

typedef ArchiveContextPart =
    Future<Map<String, dynamic>> Function(
      String sourceId,
      String name,
      String mediaType,
      List<int> bytes,
    );

/// Projects the canonical transcript immediately before the provider call.
/// The checkpoint covers complete messages. Original calls and results remain
/// in the session store for history search and replay.
class AgentContextEngine extends rt.AgentHook {
  AgentContextEngine({
    required this.window,
    this.archive,
    this.imageTokenReserve = ModelConfig.defaultImageTokenReserve,
    this.maxImageInputBytes = ModelConfig.defaultMaxImageInputBytes,
    required this.modelIdentity,
    required this.summarize,
    required this.persist,
    required this.checkCancelled,
  });

  // Version 1 could omit whole messages from the middle of a clipped prefix.
  static const _promptVersion = 2;

  final int window;
  final int imageTokenReserve;
  final int maxImageInputBytes;
  final ArchiveContextPart? archive;
  final String modelIdentity;
  final Future<String> Function(String source, int outputLimit) summarize;
  final Future<void> Function(Map<String, dynamic> checkpoint) persist;
  final void Function() checkCancelled;

  static int _bytes(Object value) => utf8.encode(jsonEncode(value)).length;

  // Only cache model-independent numeric sizes. Weak keys allow the provider
  // admission calculation to reuse the count without retaining transcripts.
  static final _sizes = Expando<({int textBytes, int images})>();

  /// Count transport-free text separately from the model's visual input.
  static ({int textBytes, int images}) messageSize(rt.LLMMessage message) =>
      _sizes[message] ??= _measure(message);

  static ({int textBytes, int images}) _measure(rt.LLMMessage message) {
    if (message is rt.UserMessage) {
      final text = message.contents.whereType<rt.TextPart>().toList();
      return (
        textBytes: _bytes(
          rt.UserMessage(text, timestamp: message.timestamp).toJson(),
        ),
        images: message.contents.whereType<rt.ImagePart>().length,
      );
    }
    return (textBytes: _bytes(message.toJson()), images: 0);
  }

  // Run- and target-local caches. Runtime messages are immutable; a replaced
  // entry invalidates its suffix, including summaries that cover the edit.
  final _source = <rt.LLMMessage>[];
  final _history = <rt.LLMMessage>[];
  final _prefixCost = <int>[0];
  final _costs = Expando<int>();
  final _schemas = Expando<int>();
  int _hashed = 0;
  String? _digest;
  rt.UserMessage? _lastUser;
  String? _session;

  int _cost(rt.LLMMessage message) {
    final cached = _costs[message];
    if (cached != null) return cached;
    final size = messageSize(message);
    return _costs[message] =
        8 + size.textBytes + size.images * imageTokenReserve;
  }

  // Base64 length represents transport bytes, independent of visual tokens.
  static int _imageBytes(rt.ImagePart image) {
    final data = image.base64Data;
    final padding = data.endsWith('==')
        ? 2
        : data.endsWith('=')
        ? 1
        : 0;
    return data.length * 3 ~/ 4 - padding;
  }

  bool _archiveImage(rt.ImagePart image, int historyLimit) =>
      image.base64Data.length > historyLimit ||
      _imageBytes(image) > maxImageInputBytes;

  void _checkImageLimits(Iterable<rt.UserMessage> users) {
    for (final user in users) {
      for (final image in user.contents.whereType<rt.ImagePart>()) {
        if (_imageBytes(image) > maxImageInputBytes) {
          throw ContextWindowExceeded(
            'Image exceeds the selected model’s input limit of $maxImageInputBytes bytes',
          );
        }
      }
    }
  }

  int _schema(rt.Tool t) => _schemas[t] ??=
      8 +
      _bytes({
        'name': t.name,
        'description': t.description,
        'parameters': t.parameters,
      });
  static int _sum<T>(Iterable<T> items, int Function(T) cost) =>
      items.fold(0, (sum, item) => sum + cost(item));

  @override
  FutureOr<rt.ModelCallHookResult> beforeModelCall(
    rt.ModelCallHookContext context,
  ) {
    final watch = Stopwatch()..start();
    void record() => context.agent.metrics.record('context', watch);
    try {
      final result = _prepare(context);
      if (result is Future<rt.ModelCallHookResult>) {
        return result.whenComplete(record);
      }
      record();
      return result;
    } catch (_) {
      record();
      rethrow;
    }
  }

  FutureOr<rt.ModelCallHookResult> _prepare(rt.ModelCallHookContext context) {
    final metrics = context.agent.metrics;
    checkCancelled();
    final session = context.agent.state.sessionId;
    final history = context.request.messages
        .where((m) => m is! rt.SystemMessage)
        .toList();
    final latestUser = history.whereType<rt.UserMessage>().lastOrNull;
    if (latestUser != null) _checkImageLimits([latestUser]);
    var prefix = 0;
    if (session == _session) {
      while (prefix < history.length &&
          prefix < _source.length &&
          identical(history[prefix], _source[prefix])) {
        // A formerly protected latest user image can now be archived.
        if (!identical(latestUser, _lastUser) &&
            (identical(history[prefix], _lastUser) ||
                identical(history[prefix], latestUser))) {
          break;
        }
        prefix++;
      }
    }
    _session = session;
    _lastUser = latestUser;
    _source.length = prefix;
    _history.length = prefix;
    _prefixCost.length = prefix + 1;
    if (prefix < _hashed) _digest = null;
    metrics.add('context_reused', prefix);
    metrics.add('context_projected', history.length - prefix);
    final limit = math.max<int>(512, window ~/ 4);
    final save = archive;

    void append(rt.LLMMessage original, rt.LLMMessage projected) {
      final cost = _cost(projected);
      _source.add(original);
      _history.add(projected);
      _prefixCost.add(_prefixCost.last + cost);
    }

    FutureOr<rt.ModelCallHookResult> finish() {
      checkCancelled();
      return _project(context);
    }

    for (final m in history.skip(prefix)) {
      if (save != null && _requiresArchive(m, limit, latestUser)) {
        return () async {
          for (final item in history.skip(_source.length)) {
            checkCancelled();
            final projected = _requiresArchive(item, limit, latestUser)
                ? await _archive(item, _source.length, limit, save)
                : item;
            append(item, projected);
          }
          return finish();
        }();
      }
      append(m, m);
    }
    return finish();
  }

  bool _requiresArchive(
    rt.LLMMessage m,
    int limit,
    rt.UserMessage? latestUser,
  ) => switch (m) {
    rt.UserMessage(:final contents) =>
      !identical(m, latestUser) &&
          contents.whereType<rt.ImagePart>().any(
            (i) => _archiveImage(i, limit),
          ),
    rt.FunctionExecutionResultMessage(:final results) => results.any(
      (r) => _bytes(r.toJson()) > limit,
    ),
    _ => false,
  };

  Future<rt.LLMMessage> _archive(
    rt.LLMMessage m,
    int index,
    int limit,
    ArchiveContextPart save,
  ) async {
    switch (m) {
      case rt.UserMessage(:final contents):
        final parts = <rt.UserContentPart>[];
        for (final part in contents) {
          if (part is rt.ImagePart && _archiveImage(part, limit)) {
            final ref = await save(
              'media:$index:${parts.length}',
              'image',
              part.mimeType,
              base64Decode(part.base64Data),
            );
            parts.add(
              rt.TextPart(
                'Image retained as artifact; original pixels are outside the current model budget. ${jsonEncode(ref)}',
              ),
            );
          } else {
            parts.add(part);
          }
        }
        return rt.UserMessage(parts, timestamp: m.timestamp);
      case rt.FunctionExecutionResultMessage(:final results):
        final projected = <rt.FunctionExecutionResult>[];
        for (final r in results) {
          if (_bytes(r.toJson()) <= limit) {
            projected.add(r);
            continue;
          }
          final raw = jsonEncode([for (final part in r.content) part.toJson()]);
          final ref = await save(
            'tool:${r.id}:$index',
            '${r.name}.json',
            'application/json',
            utf8.encode(raw),
          );
          final preview = _clip(
            r.content.whereType<rt.TextPart>().map((p) => p.text).join('\n'),
            math.min<int>(512, limit ~/ 4),
          );
          projected.add(
            rt.FunctionExecutionResult(
              id: r.id,
              name: r.name,
              arguments: r.arguments,
              isError: r.isError,
              content: [rt.TextPart('${jsonEncode(ref)}\n$preview')],
            ),
          );
        }
        return rt.FunctionExecutionResultMessage(
          results: projected,
          timestamp: m.timestamp,
        );
      default:
        return m;
    }
  }

  FutureOr<rt.ModelCallHookResult> _project(rt.ModelCallHookContext context) {
    final request = context.request;
    final outputLimit = math.min<int>(
      request.modelConfig.maxTokens ?? 2048,
      window ~/ 2,
    );
    final budget = window - outputLimit - math.max<int>(64, window ~/ 32);
    if (budget < 1) {
      throw const ContextWindowExceeded(
        'The model has no input context budget',
      );
    }
    final all = request.messages;
    final system = all.whereType<rt.SystemMessage>().toList();
    final history = _history;
    final instructionCost = _sum(system, _cost);
    final latestUser = _lastUser;
    final latestUserIndex = history.lastIndexWhere(
      (m) => identical(m, latestUser),
    );
    final protectedCost =
        instructionCost + (latestUser == null ? 0 : _cost(latestUser));
    if (protectedCost > budget) {
      throw ContextWindowExceeded(
        'The current instructions and user input exceed the model context window ($window tokens)',
      );
    }
    var tools = request.tools;
    final bodySize = _prefixCost.last;
    if (instructionCost + bodySize + _sum(tools, _schema) > budget) {
      tools = _selectTools(
        tools,
        latestUser,
        math.min(budget ~/ 3, budget - protectedCost),
      );
    }
    final remaining = budget - instructionCost - _sum(tools, _schema);
    final model = rt.ModelConfig(
      model: request.modelConfig.model,
      temperature: request.modelConfig.temperature,
      maxTokens: outputLimit,
    );
    rt.ModelCallHookResult build(List<rt.LLMMessage> messages) {
      _checkImageLimits(messages.whereType<rt.UserMessage>());
      return rt.ModelCallHookResult.proceed(
        request: request.copyWith(
          messages: [...system, ...messages],
          tools: tools,
          modelConfig: model,
        ),
      );
    }

    final checkpoint = context.agent.state.metadata['contextCheckpoint'];
    int priorCount = 0;
    String? priorSummary;
    if (checkpoint is Map &&
        checkpoint['schemaVersion'] == 1 &&
        checkpoint['promptVersion'] == _promptVersion &&
        checkpoint['modelIdentity'] == modelIdentity &&
        checkpoint['summary'] is String) {
      final covered = checkpoint['coveredMessages'];
      if (covered is int &&
          covered > 0 &&
          covered <= history.length &&
          checkpoint['prefixHash'] == _hash(covered)) {
        priorCount = covered;
        priorSummary = checkpoint['summary'] as String;
      }
    }
    List<rt.LLMMessage> project(int covered, String summary) => [
      rt.UserMessage([
        rt.TextPart(
          'Historical session summary (source messages 1–$covered):\n$summary',
        ),
      ]),
      if (latestUser != null && latestUserIndex < covered) latestUser,
      ...history.skip(covered),
    ];
    if (priorSummary != null) {
      final previous = project(priorCount, priorSummary);
      if (_sum(previous, _cost) <= remaining) return build(previous);
    } else if (bodySize <= remaining) {
      return build(history);
    }

    // Keep the newest completed batch intact, along with current user input.
    // A cut immediately before a tool result would split the protocol pair.
    final summaryReserve = math.min(2048, math.max(128, remaining ~/ 4));
    int cut = history.length;
    int tailCost = 0;
    while (cut > priorCount) {
      var start = cut - 1;
      if (history[start] is rt.FunctionExecutionResultMessage) start--;
      if (start < priorCount) break;
      final groupCost = _prefixCost[cut] - _prefixCost[start];
      final pinnedUser = latestUser != null && latestUserIndex < start
          ? _cost(latestUser)
          : 0;
      if (tailCost + groupCost + summaryReserve + pinnedUser > remaining) break;
      tailCost += groupCost;
      cut = start;
    }
    if (cut <= priorCount ||
        cut == history.length &&
            history.lastOrNull is rt.FunctionExecutionResultMessage) {
      throw const ContextWindowExceeded(
        'The current tool batch and protected context exceed the model input budget',
      );
    }
    return _compact(
      history,
      cut,
      priorCount,
      priorSummary,
      remaining,
      summaryReserve,
      context,
      project,
      build,
    );
  }

  Future<rt.ModelCallHookResult> _compact(
    List<rt.LLMMessage> history,
    int covered,
    int priorCount,
    String? previous,
    int remaining,
    int reserve,
    rt.ModelCallHookContext context,
    List<rt.LLMMessage> Function(int, String) project,
    rt.ModelCallHookResult Function(List<rt.LLMMessage>) build,
  ) async {
    final maxSource = math.min(24576, window - reserve - 512);
    if (maxSource < 128) {
      throw const ContextWindowExceeded(
        'Insufficient budget to summarize context',
      );
    }
    var summary = previous ?? '';
    var next = priorCount;
    var inputBytes = 0;
    // Fold contiguous batches into a running summary. Clipping the joined
    // source would silently drop messages while advancing the checkpoint.
    while (next < covered) {
      checkCancelled();
      final prefix = summary.isEmpty ? '' : 'Previous summary: $summary\n';
      final source = StringBuffer(prefix);
      var bytes = utf8.encode(prefix).length;
      final start = next;
      while (next < covered) {
        final paired =
            next + 1 < covered &&
            history[next + 1] is rt.FunctionExecutionResultMessage;
        final count = paired ? 2 : 1;
        // Only shorten individual excerpts when even one whole group would
        // not fit in a fresh pass. A call and its results stay together.
        final limit = next == start
            ? (maxSource - bytes) ~/ count - 1
            : maxSource;
        final group = [
          for (var i = next; i < next + count; i++)
            _excerpt(history[i], i + 1, limit),
        ].join('\n');
        final groupBytes = utf8.encode(group).length + 1;
        if (bytes + groupBytes > maxSource) break;
        source.writeln(group);
        bytes += groupBytes;
        next += count;
      }
      if (next == start) {
        throw const ContextWindowExceeded(
          'Insufficient budget for a history batch',
        );
      }
      inputBytes += bytes;
      summary = (await context.agent.metrics.measure(
        'context_summary',
        () => summarize(source.toString(), math.min(512, reserve ~/ 2)),
      )).trim();
      checkCancelled();
      if (summary.isEmpty) {
        throw StateError('The context summarizer returned no text');
      }
    }
    final projected = project(covered, summary);
    if (_sum(projected, _cost) > remaining) {
      throw StateError('Context summary exceeded the remaining model budget');
    }
    final checkpoint = {
      'schemaVersion': 1,
      'modelIdentity': modelIdentity,
      'window': window,
      'estimator': 'utf8-plus-vision-v2',
      'promptVersion': _promptVersion,
      'coveredMessages': covered,
      'prefixHash': _hash(covered),
      'summary': summary,
      'inputEstimate': _sum(projected, _cost),
      'summaryInputBytes': inputBytes,
      'summaryOutputBytes': utf8.encode(summary).length,
    };
    await persist(checkpoint);
    context.agent.state.metadata['contextCheckpoint'] = checkpoint;
    checkCancelled();
    return build(projected);
  }

  List<rt.Tool> _selectTools(
    List<rt.Tool> tools,
    rt.UserMessage? user,
    int budget,
  ) {
    final query =
        user?.contents
            .whereType<rt.TextPart>()
            .map((p) => p.text.toLowerCase())
            .join(' ') ??
        '';
    int score(rt.Tool tool) => tool.name
        .toLowerCase()
        .split('_')
        .where((w) => w.length > 2 && query.contains(w))
        .length;
    final ordered = [...tools.asMap().entries]
      ..sort((a, b) {
        final byRelevance = score(b.value).compareTo(score(a.value));
        return byRelevance == 0 ? a.key.compareTo(b.key) : byRelevance;
      });
    final selected = <rt.Tool>[];
    for (final item in ordered) {
      final cost = _schema(item.value);
      if (cost > budget) continue;
      budget -= cost;
      selected.add(item.value);
    }
    return selected;
  }

  String _hash(int covered) {
    if (_hashed != covered || _digest == null) {
      _digest = sha256
          .convert(
            utf8.encode(
              jsonEncode([for (final m in _history.take(covered)) m.toJson()]),
            ),
          )
          .toString();
      _hashed = covered;
    }
    return _digest!;
  }

  static String _excerpt(rt.LLMMessage m, int index, int budget) {
    final prefix = '#$index ${m.role} ';
    final limit = math.min(768, budget - utf8.encode(prefix).length);
    if (limit < 16) {
      throw const ContextWindowExceeded(
        'Insufficient budget for a history excerpt',
      );
    }
    final text = switch (m) {
      rt.UserMessage(:final contents) =>
        contents.map((p) => p is rt.TextPart ? p.text : '[image]').join(' '),
      rt.ModelMessage(:final textOutput, :final functionCalls) => [
        textOutput ?? '',
        for (final call in functionCalls) '${call.name}(${call.id})',
      ].join(' '),
      rt.FunctionExecutionResultMessage(:final results) =>
        results
            .map(
              (r) =>
                  '${r.name}(${r.id}) error=${r.isError}: ${r.content.whereType<rt.TextPart>().map((p) => p.text).join(' ')}',
            )
            .join('\n'),
      rt.SystemMessage(:final content) => content,
    };
    return '$prefix${_clip(text, limit)}';
  }

  static String _clip(String value, int maxBytes) {
    final bytes = utf8.encode(value);
    if (bytes.length <= maxBytes) return value;
    final side = (maxBytes - 12) ~/ 2;
    return '${utf8.decode(bytes.take(side).toList(), allowMalformed: true)} … '
        '${utf8.decode(bytes.sublist(bytes.length - side), allowMalformed: true)}';
  }
}
