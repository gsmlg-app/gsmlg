import 'dart:io';

import 'package:app_agent/app_agent.dart';
import 'package:app_database/app_database.dart';
import 'package:app_editor/app_editor.dart';
import 'package:editor_bloc/editor_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  test(
    'Toolbox editor preserves its draft when a workspace tool writes a newer revision',
    () async {
      final temp = await Directory.systemTemp.createTemp('gsmlg-editor-');
      addTearDown(() => temp.delete(recursive: true));
      final db = AppDatabase.forTesting();
      addTearDown(db.close);
      final repository = AgentWorkspaceRepository(
        db,
        applicationSupport: () async =>
            Directory(p.join(temp.path, 'support')).create(),
      );
      final root = await Directory(p.join(temp.path, 'project')).create();
      final workspace = await repository.bind(
        agentId: 'a',
        sessionId: 's',
        root: root.path,
      );
      final files = EditorFileService(
        nativeDocuments: false,
        workspaceWrite: (uri, original, bytes) async {
          final result = await repository.writeFromEditor(uri, original, bytes);
          if (result == WorkspaceEditorWrite.conflict) {
            throw const EditorFileException(EditorFailure.revisionConflict);
          }
          return result == WorkspaceEditorWrite.committed;
        },
      );
      final editor = EditorCubit(files);
      addTearDown(editor.close);
      addTearDown(files.dispose);
      final file = await File(
        p.join(root.path, 'notes'),
      ).writeAsString('saved');
      expect(await editor.openFile(file.uri.toString()), true);
      for (final text in ['first edit', 'second edit']) {
        editor.updateText(text);
        expect(await editor.save(), true);
      }
      final original = await repository.execute(
        agentId: 'a',
        sessionId: 's',
        runId: 'run',
        invocationId: 'read',
        workspaceId: workspace.id,
        revision: workspace.revision,
        name: 'read_file',
        arguments: {'path': 'notes'},
      );
      await repository.execute(
        agentId: 'a',
        sessionId: 's',
        runId: 'run',
        invocationId: 'write',
        workspaceId: workspace.id,
        revision: workspace.revision,
        name: 'write_file',
        arguments: {
          'path': 'notes',
          'expectedRevision': original['revision'],
          'content': 'newer tool edit',
        },
      );
      editor.updateText('stale editor draft');
      expect(await editor.save(), false);
      expect(editor.state.isDirty, true);
      expect(editor.state.text, 'stale editor draft');
      expect(editor.state.failure, EditorFailure.revisionConflict);
      expect(await file.readAsString(), 'newer tool edit');
      if (!Platform.isWindows) {
        final external = await File(
          p.join(temp.path, 'other'),
        ).writeAsString('outside');
        final link = await Link(
          p.join(root.path, 'link'),
        ).create(external.path);
        expect(await editor.openFile(link.uri.toString()), true);
        editor.updateText('different');
        expect(await editor.save(), false);
        expect(await external.readAsString(), 'outside');
      }
    },
  );
}
