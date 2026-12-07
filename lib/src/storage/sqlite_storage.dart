import 'dart:convert';
import 'dart:io';

import 'package:sqflite_common/sqlite_api.dart';

import '../exceptions/exceptions.dart';
import '../models/models.dart';
import 'storage.dart';

/// SQLite adapter. The [DatabaseFactory] is injected, so it runs on devices
/// with `sqflite` and in tests with `sqflite_common_ffi`.
class SqliteFlowKeepStorage implements FlowKeepStorage {
  SqliteFlowKeepStorage({required this.factory, required this.path});

  final DatabaseFactory factory;
  final String path;
  Database? _db;

  Database get _database =>
      _db ?? (throw const FlowKeepStorageException('Storage is not open'));

  @override
  Future<void> open() => _guard('open the database', () async {
        _db ??= await factory.openDatabase(
          path,
          options: OpenDatabaseOptions(
            version: 1,
            singleInstance: false,
            onConfigure: (db) async {
              await db.execute('PRAGMA foreign_keys = ON');
              // These pragmas return a row, so Android requires rawQuery.
              await db.rawQuery('PRAGMA secure_delete = ON');
            },
            onCreate: _create,
          ),
        );
        final check = await _database.rawQuery('PRAGMA quick_check');
        if (check.first.values.first != 'ok') {
          throw const FlowKeepCorruptedDataException(
            'Database failed its integrity check',
          );
        }
      });

  static Future<void> _create(Database db, int version) async {
    final batch = db.batch()
      ..execute('''
CREATE TABLE workflows (
  namespace TEXT NOT NULL, id TEXT NOT NULL, type TEXT NOT NULL,
  title TEXT NOT NULL, steps TEXT NOT NULL, status TEXT NOT NULL,
  revision INTEGER NOT NULL, created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL, expires_at INTEGER,
  session_open INTEGER NOT NULL,
  PRIMARY KEY (namespace, id))''')
      ..execute('''
CREATE TABLE checkpoints (
  namespace TEXT NOT NULL, workflow_id TEXT NOT NULL,
  revision INTEGER NOT NULL, schema_version INTEGER NOT NULL,
  payload TEXT NOT NULL, encrypted INTEGER NOT NULL,
  checksum INTEGER NOT NULL, saved_at INTEGER NOT NULL,
  PRIMARY KEY (namespace, workflow_id, revision),
  FOREIGN KEY (namespace, workflow_id)
    REFERENCES workflows (namespace, id) ON DELETE CASCADE)''')
      ..execute('''
CREATE TABLE attachments (
  namespace TEXT NOT NULL, id TEXT NOT NULL, workflow_id TEXT NOT NULL,
  slot TEXT NOT NULL, name TEXT NOT NULL, relative_path TEXT NOT NULL,
  size_bytes INTEGER NOT NULL, mime_type TEXT, created_at INTEGER NOT NULL,
  PRIMARY KEY (namespace, id),
  FOREIGN KEY (namespace, workflow_id)
    REFERENCES workflows (namespace, id) ON DELETE CASCADE)''')
      ..execute('''
CREATE TABLE events (
  seq INTEGER PRIMARY KEY AUTOINCREMENT, namespace TEXT NOT NULL,
  workflow_id TEXT NOT NULL, title TEXT NOT NULL, type TEXT NOT NULL,
  step TEXT, at INTEGER NOT NULL)''')
      ..execute(
        'CREATE INDEX idx_workflows_list '
        'ON workflows (namespace, status, type, updated_at)',
      )
      ..execute(
        'CREATE INDEX idx_attachments_workflow '
        'ON attachments (namespace, workflow_id)',
      )
      ..execute(
        'CREATE INDEX idx_events ON events (namespace, workflow_id, seq)',
      );
    await batch.commit(noResult: true);
  }

  @override
  Future<void> close() async {
    await _db?.close();
    _db = null;
  }

  Future<T> _guard<T>(String action, Future<T> Function() body) async {
    try {
      return await body();
    } on FlowKeepException {
      rethrow;
    } catch (error) {
      throw FlowKeepStorageException('Could not $action', cause: error);
    }
  }

  @override
  Future<void> insertWorkflow(
    StoredWorkflow workflow,
    StoredCheckpoint first,
  ) =>
      _guard('create the workflow', () {
        return _database.transaction((txn) async {
          final existing = await txn.query(
            'workflows',
            columns: ['id'],
            where: 'namespace = ? AND id = ?',
            whereArgs: [workflow.namespace, workflow.id],
          );
          if (existing.isNotEmpty) {
            throw FlowKeepConflictException(
              'Workflow already exists',
              workflowId: workflow.id,
            );
          }
          await txn.insert('workflows', _workflowRow(workflow));
          await txn.insert('checkpoints', _checkpointRow(workflow, first));
        });
      });

  @override
  Future<void> writeCheckpoint(
    StoredWorkflow workflow,
    StoredCheckpoint checkpoint, {
    required int expectedRevision,
    required int keep,
  }) =>
      _guard('save the checkpoint', () {
        return _database.transaction((txn) async {
          final changed = await txn.update(
            'workflows',
            _workflowRow(workflow),
            where: 'namespace = ? AND id = ? AND revision = ?',
            whereArgs: [workflow.namespace, workflow.id, expectedRevision],
          );
          if (changed != 1) {
            throw FlowKeepConflictException(
              'Stored revision changed',
              workflowId: workflow.id,
            );
          }
          await txn.insert('checkpoints', _checkpointRow(workflow, checkpoint));
          await txn.delete(
            'checkpoints',
            where: 'namespace = ? AND workflow_id = ? AND revision <= ?',
            whereArgs: [
              workflow.namespace,
              workflow.id,
              checkpoint.revision - keep,
            ],
          );
        });
      });

  @override
  Future<void> updateWorkflow(StoredWorkflow workflow) =>
      _guard('update the workflow', () async {
        await _database.update(
          'workflows',
          {
            'status': workflow.status.name,
            'session_open': workflow.sessionOpen ? 1 : 0,
            'expires_at': workflow.expiresAt?.millisecondsSinceEpoch,
            'updated_at': workflow.updatedAt.millisecondsSinceEpoch,
          },
          where: 'namespace = ? AND id = ?',
          whereArgs: [workflow.namespace, workflow.id],
        );
      });

  @override
  Future<StoredWorkflow?> readWorkflow(String namespace, String id) =>
      _guard('read the workflow', () async {
        final rows = await _database.query(
          'workflows',
          where: 'namespace = ? AND id = ?',
          whereArgs: [namespace, id],
        );
        return rows.isEmpty ? null : _workflow(rows.first);
      });

  @override
  Future<List<StoredWorkflow>> listWorkflows(
    String namespace, {
    FlowStatus? status,
    String? type,
  }) =>
      _guard('list workflows', () async {
        final rows = await _database.query(
          'workflows',
          where: [
            'namespace = ?',
            if (status != null) 'status = ?',
            if (type != null) 'type = ?',
          ].join(' AND '),
          whereArgs: [
            namespace,
            if (status != null) status.name,
            if (type != null) type,
          ],
          orderBy: 'updated_at DESC',
        );
        return rows.map(_workflow).toList();
      });

  @override
  Future<List<StoredCheckpoint>> readCheckpoints(String namespace, String id) =>
      _guard('read checkpoints', () async {
        final rows = await _database.query(
          'checkpoints',
          where: 'namespace = ? AND workflow_id = ?',
          whereArgs: [namespace, id],
          orderBy: 'revision DESC',
        );
        return [
          for (final r in rows)
            StoredCheckpoint(
              revision: r['revision']! as int,
              schemaVersion: r['schema_version']! as int,
              payload: r['payload']! as String,
              encrypted: r['encrypted'] == 1,
              checksum: r['checksum']! as int,
              savedAt: _time(r['saved_at']! as int),
            ),
        ];
      });

  @override
  Future<void> purgeData(String namespace, String id) =>
      _guard('delete workflow data', () {
        return _database.transaction((txn) async {
          for (final table in ['checkpoints', 'attachments']) {
            await txn.delete(
              table,
              where: 'namespace = ? AND workflow_id = ?',
              whereArgs: [namespace, id],
            );
          }
        });
      });

  @override
  Future<void> deleteWorkflow(String namespace, String id) =>
      _guard('delete the workflow', () async {
        await _database.delete(
          'workflows',
          where: 'namespace = ? AND id = ?',
          whereArgs: [namespace, id],
        );
      });

  @override
  Future<void> putAttachment(String namespace, StoredAttachment attachment) =>
      _guard('record the attachment', () async {
        await _database.insert('attachments', {
          'namespace': namespace,
          'id': attachment.id,
          'workflow_id': attachment.workflowId,
          'slot': attachment.key,
          'name': attachment.name,
          'relative_path': attachment.relativePath,
          'size_bytes': attachment.sizeBytes,
          'mime_type': attachment.mimeType,
          'created_at': attachment.createdAt.millisecondsSinceEpoch,
        });
      });

  @override
  Future<void> deleteAttachment(String namespace, String attachmentId) =>
      _guard('delete the attachment record', () async {
        await _database.delete(
          'attachments',
          where: 'namespace = ? AND id = ?',
          whereArgs: [namespace, attachmentId],
        );
      });

  @override
  Future<List<StoredAttachment>> listAttachments(
    String namespace, [
    String? workflowId,
  ]) =>
      _guard('list attachments', () async {
        final rows = await _database.query(
          'attachments',
          where: workflowId == null
              ? 'namespace = ?'
              : 'namespace = ? AND workflow_id = ?',
          whereArgs: [namespace, if (workflowId != null) workflowId],
          orderBy: 'created_at',
        );
        return [
          for (final r in rows)
            StoredAttachment(
              id: r['id']! as String,
              workflowId: r['workflow_id']! as String,
              key: r['slot']! as String,
              name: r['name']! as String,
              relativePath: r['relative_path']! as String,
              sizeBytes: r['size_bytes']! as int,
              mimeType: r['mime_type'] as String?,
              createdAt: _time(r['created_at']! as int),
            ),
        ];
      });

  @override
  Future<void> addEvent(
    String namespace,
    FlowRecoveryEvent event, {
    required int limit,
  }) =>
      _guard('record history', () {
        return _database.transaction((txn) async {
          await txn.insert('events', {
            'namespace': namespace,
            'workflow_id': event.workflowId,
            'title': event.workflowTitle,
            'type': event.type.name,
            'step': event.step,
            'at': event.timestamp.millisecondsSinceEpoch,
          });
          await txn.rawDelete(
            'DELETE FROM events WHERE namespace = ? AND seq NOT IN '
            '(SELECT seq FROM events WHERE namespace = ? '
            'ORDER BY seq DESC LIMIT ?)',
            [namespace, namespace, limit],
          );
        });
      });

  @override
  Future<List<FlowRecoveryEvent>> listEvents(
    String namespace, {
    String? workflowId,
    int? limit,
  }) =>
      _guard('read history', () async {
        final rows = await _database.query(
          'events',
          where: workflowId == null
              ? 'namespace = ?'
              : 'namespace = ? AND workflow_id = ?',
          whereArgs: [namespace, if (workflowId != null) workflowId],
          orderBy: 'seq DESC',
          limit: limit,
        );
        return [
          for (final r in rows)
            // Skip event types written by a newer version.
            if (FlowRecoveryEventType.values.asNameMap()[r['type']]
                case final type?)
              FlowRecoveryEvent(
                workflowId: r['workflow_id']! as String,
                workflowTitle: r['title']! as String,
                type: type,
                step: r['step'] as String?,
                timestamp: _time(r['at']! as int),
              ),
        ];
      });

  @override
  Future<void> deleteEvents(String namespace, {String? workflowId}) =>
      _guard('clear history', () async {
        await _database.delete(
          'events',
          where: workflowId == null
              ? 'namespace = ?'
              : 'namespace = ? AND workflow_id = ?',
          whereArgs: [namespace, if (workflowId != null) workflowId],
        );
      });

  @override
  Future<int> sizeInBytes() async {
    var total = 0;
    for (final file in [File(path), File('$path-wal'), File('$path-journal')]) {
      if (await file.exists()) total += await file.length();
    }
    return total;
  }

  static DateTime _time(int ms) => DateTime.fromMillisecondsSinceEpoch(ms);

  static Map<String, Object?> _workflowRow(StoredWorkflow w) => {
        'namespace': w.namespace,
        'id': w.id,
        'type': w.type,
        'title': w.title,
        'steps': jsonEncode(w.steps),
        'status': w.status.name,
        'revision': w.revision,
        'created_at': w.createdAt.millisecondsSinceEpoch,
        'updated_at': w.updatedAt.millisecondsSinceEpoch,
        'expires_at': w.expiresAt?.millisecondsSinceEpoch,
        'session_open': w.sessionOpen ? 1 : 0,
      };

  static Map<String, Object?> _checkpointRow(
    StoredWorkflow w,
    StoredCheckpoint c,
  ) =>
      {
        'namespace': w.namespace,
        'workflow_id': w.id,
        'revision': c.revision,
        'schema_version': c.schemaVersion,
        'payload': c.payload,
        'encrypted': c.encrypted ? 1 : 0,
        'checksum': c.checksum,
        'saved_at': c.savedAt.millisecondsSinceEpoch,
      };

  static StoredWorkflow _workflow(Map<String, Object?> r) {
    List<String> steps;
    try {
      steps =
          (jsonDecode(r['steps']! as String) as List).cast<String>().toList();
    } catch (_) {
      steps = const []; // Reported as corrupted when the checkpoint is decoded.
    }
    final expires = r['expires_at'] as int?;
    return StoredWorkflow(
      namespace: r['namespace']! as String,
      id: r['id']! as String,
      type: r['type']! as String,
      title: r['title']! as String,
      steps: steps,
      status: FlowStatus.values.byName(r['status']! as String),
      revision: r['revision']! as int,
      createdAt: _time(r['created_at']! as int),
      updatedAt: _time(r['updated_at']! as int),
      expiresAt: expires == null ? null : _time(expires),
      sessionOpen: r['session_open'] == 1,
    );
  }
}
