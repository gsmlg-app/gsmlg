import 'tool_executor.dart' show ChatToolDefinition;

typedef WorkspaceToolCaller =
    Future<Map<String, dynamic>> Function(
      String name,
      Map<String, dynamic> arguments,
      String invocationId,
    );

const _string = {'type': 'string'};
const _integer = {'type': 'integer'};

final readArtifactTool = _tool(
  'read_artifact',
  'Read original artifact bytes from this session. Offsets count bytes. Set base64 for exact binary or UTF-8 boundary handling. Maximum 1024 bytes per call.',
  {
    'id': _string,
    'offset': _integer,
    'limit': _integer,
    'base64': {'type': 'boolean'},
  },
  ['id'],
);

final workspaceToolDefinitions = [
  _tool(
    'list_files',
    'List a granted workspace directory without following links.',
    {'path': _string, 'limit': _integer},
    [],
  ),
  _tool(
    'read_file',
    'Read a bounded line range. Returns the file revision or an artifact.',
    {'path': _string, 'startLine': _integer, 'lines': _integer},
    ['path'],
  ),
  _tool(
    'write_file',
    'Create or replace UTF-8 content. Use expectedRevision "absent" for new files; otherwise use the revision from read_file.',
    {
      'path': _string,
      'content': _string,
      'expectedRevision': _string,
      'preview': {'type': 'boolean'},
    },
    ['path', 'content', 'expectedRevision'],
  ),
  _tool(
    'edit_file',
    'Replace one exact occurrence at the specified file revision.',
    {
      'path': _string,
      'find': _string,
      'replacement': _string,
      'expectedRevision': _string,
      'preview': {'type': 'boolean'},
    },
    ['path', 'find', 'replacement', 'expectedRevision'],
  ),
  _tool(
    'search_files',
    'Search for literal text in bounded workspace files. Reports paths and line numbers.',
    {'path': _string, 'query': _string, 'limit': _integer},
    ['query'],
  ),
];

ChatToolDefinition _tool(
  String name,
  String description,
  Map<String, dynamic> properties,
  List<String> required,
) => ChatToolDefinition(
  name: name,
  description: description,
  parameters: {
    'type': 'object',
    'properties': properties,
    'required': required,
    'additionalProperties': false,
  },
);

final workspaceToolNames = Set.unmodifiable(
  workspaceToolDefinitions.map((t) => t.name),
);
