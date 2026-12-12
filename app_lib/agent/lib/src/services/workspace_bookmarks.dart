import 'package:flutter/services.dart';

typedef PickedWorkspace = ({String path, Uint8List bookmark});

class WorkspaceReauthorizationRequired implements Exception {
  const WorkspaceReauthorizationRequired(this.path);
  final String path;

  @override
  String toString() =>
      'Select the project folder again to restore access: $path';
}

/// The macOS runner retains one active security scope per canonical root.
class WorkspaceBookmarks {
  static const _channel = MethodChannel('gsmlg/workspace-bookmarks');

  Future<PickedWorkspace?> pick() async {
    final result = await _channel.invokeMapMethod<String, dynamic>('pick');
    if (result == null) return null;
    return (
      path: result['path'] as String,
      bookmark: result['bookmark'] as Uint8List,
    );
  }

  /// Returns replacement bookmark data if the native URL bookmark was stale.
  Future<Uint8List?> activate(String path, Uint8List bookmark) async {
    try {
      return await _channel.invokeMethod<Uint8List>('activate', {
        'path': path,
        'bookmark': bookmark,
      });
    } on PlatformException catch (error) {
      if (error.code == 'reauthorization_required') {
        throw WorkspaceReauthorizationRequired(path);
      }
      rethrow;
    }
  }

  Future<void> releaseExcept(List<String> paths) =>
      _channel.invokeMethod<void>('releaseExcept', paths);
}
