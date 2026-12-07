import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../attachments/attachment_manager.dart';
import '../config/config.dart';
import '../core/codec.dart';
import '../exceptions/exceptions.dart';
import '../migration/migration.dart';
import '../models/models.dart';
import '../storage/storage.dart';
import 'platform_defaults.dart';

part '../checkpoint/autosave.dart';
part '../engine/checkpoint_engine.dart';
part 'flow_workflow.dart';

/// Entry point of the SDK. Create one with [initialize] and pass it around;
/// there is no global instance.
class FlowKeep {
  FlowKeep._(this._config, this._storage, Directory attachments, this._clock)
      : _files = AttachmentManager(_storage, attachments, _config.namespace),
        _sanitizer = _sanitizerFor(_config),
        _ns = _config.namespace;

  FlowKeepConfig _config;
  final FlowKeepStorage _storage;
  final DateTime Function() _clock;
  final AttachmentManager _files;
  final Sanitizer _sanitizer;
  final MigrationRegistry _migrations = MigrationRegistry();
  final Map<String, Future<void>> _locks = {};
  final Set<FlowAutosave> _autosaves = {};
  final StreamController<FlowCheckpoint> _changes =
      StreamController<FlowCheckpoint>.broadcast();
  bool _closed = false;

  static const String _filesLock = '\u0000files';

  FlowKeepConfig get config => _config;

  /// Fixed for the lifetime of the instance.
  final String _ns;

  static Sanitizer _sanitizerFor(FlowKeepConfig config) => Sanitizer({
        ...kDefaultSensitiveKeys,
        ...config.additionalSensitiveKeys,
      }, config.persistSensitiveKeys);

  /// Opens storage and records any session that ended without being closed.
  ///
  /// With no [storage] or [attachmentDirectory], SQLite and a private folder in
  /// the application support directory are used.
  static Future<FlowKeep> initialize({
    FlowKeepConfig config = const FlowKeepConfig(),
    FlowKeepStorage? storage,
    Directory? attachmentDirectory,
    DateTime Function()? clock,
  }) async {
    final (resolvedStorage, directory) = await resolveDefaults(
      storage,
      attachmentDirectory,
    );
    await resolvedStorage.open();
    final keep = FlowKeep._(
      config,
      resolvedStorage,
      directory,
      clock ?? DateTime.now,
    );
    await keep._recoverFromLastSession();
    return keep;
  }

  /// Changes expiry, autosave or encryption settings for later operations.
  /// Namespace, sensitive keys and history limits cannot change.
  void updateConfig(FlowKeepConfig Function(FlowKeepConfig) change) {
    _config = change(_config);
  }

  /// Registers a step from [fromVersion] to `fromVersion + 1` for workflows of
  /// [type]. Register before resuming workflows.
  void registerMigration(
    String type,
    int fromVersion,
    FlowMigration migration,
  ) =>
      _migrations.register(type, fromVersion, migration);

  /// Creates and persists a new workflow.
  Future<FlowWorkflow> create({
    required String type,
    required String title,
    required List<String> steps,
    String? id,
    Map<String, Object?> data = const {},
    Map<String, Object?> metadata = const {},
  }) {
    if (steps.isEmpty || steps.toSet().length != steps.length) {
      throw ArgumentError.value(steps, 'steps', 'must be non-empty and unique');
    }
    final workflowId = id ?? newId();
    return _locked(workflowId, () async {
      final now = _clock();
      final expiry = _config.expiry;
      final header = StoredWorkflow(
        namespace: _ns,
        id: workflowId,
        type: type,
        title: title,
        steps: List.unmodifiable(steps),
        status: FlowStatus.active,
        revision: 1,
        createdAt: now,
        updatedAt: now,
        expiresAt: expiry == null ? null : now.add(expiry),
        sessionOpen: true,
      );
      final state = _State(
        steps.first,
        const {},
        _sanitizer.clean(data),
        _sanitizer.clean(metadata),
      );
      await _storage.insertWorkflow(
        header,
        await _encode(
          state,
          1,
          _migrations.latestVersion(type),
          now,
          workflowId,
        ),
      );
      await _log(header, FlowRecoveryEventType.created, steps.first);
      return FlowWorkflow._(this, workflowId, type, title, header.steps);
    });
  }

  /// The most recently saved unfinished workflow of [type].
  Future<FlowRecovery?> findRecoverable(String type) async {
    final found = await getRecoverableWorkflows(type: type);
    return found.isEmpty ? null : found.first;
  }

  /// Unfinished, unexpired workflows, newest first. Unreadable ones are
  /// included with [FlowRecovery.problem] set, never silently dropped.
  Future<List<FlowRecovery>> getRecoverableWorkflows({String? type}) async {
    _checkOpen();
    final result = <FlowRecovery>[];
    for (final header in await _storage.listWorkflows(
      _ns,
      status: FlowStatus.active,
      type: type,
    )) {
      final current = await _expireIfDue(header);
      if (current.status == FlowStatus.active) {
        result.add(await _describe(current));
      }
    }
    return result;
  }

  /// Any workflow by id, whatever its status.
  Future<FlowRecovery?> getRecovery(String workflowId) async {
    _checkOpen();
    final header = await _storage.readWorkflow(_ns, workflowId);
    return header == null ? null : _describe(await _expireIfDue(header));
  }

  /// Attachments of a workflow, without resuming it.
  Future<List<FlowAttachment>> getAttachments(String workflowId) {
    _checkOpen();
    return _files.list(workflowId);
  }

  /// Continues an unfinished workflow, migrating its data first if needed.
  /// Navigation stays entirely with the caller.
  Future<FlowWorkflow> resume(String workflowId) =>
      _locked(workflowId, () async {
        var header = await _requireActive(workflowId);
        final loaded = await _loadMigrated(header);
        header = loaded.header.copyWith(sessionOpen: true);
        await _storage.updateWorkflow(header);
        if (loaded.recovered) {
          await _log(
            header,
            FlowRecoveryEventType.corruptionRecovered,
            loaded.state.step,
          );
        }
        await _log(header, FlowRecoveryEventType.resumed, loaded.state.step);
        return FlowWorkflow._(
          this,
          workflowId,
          header.type,
          header.title,
          header.steps,
        );
      });

  /// Permanently removes a workflow, its checkpoints and attachment files.
  /// Does nothing if it does not exist.
  Future<void> deleteWorkflow(String workflowId) {
    _cancelAutosaves(workflowId);
    return _locked(workflowId, () async {
      final header = await _storage.readWorkflow(_ns, workflowId);
      await _delete(workflowId);
      if (header?.status == FlowStatus.active) {
        await _log(header!, FlowRecoveryEventType.discarded, null);
      }
    });
  }

  /// Deletes every expired workflow and returns how many were removed.
  Future<int> clearExpired() async {
    _checkOpen();
    for (final w in await _storage.listWorkflows(
      _ns,
      status: FlowStatus.active,
    )) {
      await _expireIfDue(w);
    }
    final expired = await _storage.listWorkflows(
      _ns,
      status: FlowStatus.expired,
    );
    for (final w in expired) {
      await _locked(w.id, () => _delete(w.id));
    }
    await cleanupOrphanedAttachments();
    return expired.length;
  }

  /// Newest first. Events hold titles and step names, never form data.
  Future<List<FlowRecoveryEvent>> getRecoveryHistory({
    String? workflowId,
    int? limit,
  }) {
    _checkOpen();
    return _storage.listEvents(_ns, workflowId: workflowId, limit: limit);
  }

  Future<void> clearRecoveryHistory() {
    _checkOpen();
    return _storage.deleteEvents(_ns);
  }

  /// Removes managed files that no workflow references.
  Future<int> cleanupOrphanedAttachments() =>
      _locked(_filesLock, _files.removeOrphans);

  /// Bytes used by the database and this namespace's attachments.
  Future<int> getStorageUsage() async {
    _checkOpen();
    return await _storage.sizeInBytes() + await _files.sizeInBytes();
  }

  /// Re-writes stored data with the current encryption setting and drops older
  /// revisions. Attachment files are not encrypted.
  Future<void> rewriteStoredData() async {
    _checkOpen();
    for (final w in await _storage.listWorkflows(_ns)) {
      await _locked(w.id, () async {
        final header = await _storage.readWorkflow(_ns, w.id);
        if (header == null) return;
        if ((await _storage.readCheckpoints(_ns, w.id)).isEmpty) return;
        final loaded = await _load(header);
        final next = header.copyWith(revision: header.revision + 1);
        await _storage.writeCheckpoint(
          next,
          await _encode(
            loaded.state,
            next.revision,
            loaded.schemaVersion,
            loaded.savedAt,
            w.id,
          ),
          expectedRevision: header.revision,
          keep: 1,
        );
      });
    }
  }

  /// Writes every pending autosave. Failures go to each autosave's `onError`.
  Future<void> flushPending() => Future.wait([
        for (final autosave in _autosaves.toList()) autosave._flushQuietly(),
      ]);

  /// Flushes and releases storage. The instance cannot be used afterwards.
  Future<void> close() async {
    if (_closed) return;
    await flushPending();
    for (final autosave in _autosaves.toList()) {
      autosave.cancel();
    }
    _autosaves.clear();
    while (_locks.isNotEmpty) {
      await Future.wait(_locks.values.toList());
    }
    _closed = true;
    await _changes.close();
    await _storage.close();
  }
}
