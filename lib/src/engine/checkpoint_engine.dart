part of '../api/flow_keep.dart';

/// Decoded contents of a checkpoint payload.
class _State {
  const _State(this.step, this.completed, this.data, this.metadata);

  final String step;
  final Set<String> completed;
  final Map<String, Object?> data;
  final Map<String, Object?> metadata;

  /// Canonical form: equal states give equal strings.
  String toJson() => jsonEncode({
        'step': step,
        'completed': completed.toList()..sort(),
        'data': data,
        'meta': metadata,
      });
}

class _Loaded {
  const _Loaded(
    this.header,
    this.state,
    this.revision,
    this.schemaVersion,
    this.savedAt,
    this.encrypted,
    this.recovered,
  );

  final StoredWorkflow header;
  final _State state;
  final int revision;
  final int schemaVersion;
  final DateTime savedAt;
  final bool encrypted;

  /// True when the newest revision was unreadable and an older one was used.
  final bool recovered;

  FlowCheckpoint get checkpoint => FlowCheckpoint(
        workflowId: header.id,
        revision: revision,
        steps: header.steps,
        currentStep: state.step,
        completedSteps: state.completed,
        data: state.data,
        metadata: state.metadata,
        savedAt: savedAt,
        schemaVersion: schemaVersion,
      );
}

extension _Engine on FlowKeep {
  void _checkOpen() {
    if (_closed) throw const FlowKeepStateException('FlowKeep is closed');
  }

  /// Runs [body] after every earlier operation on the same [key].
  Future<T> _locked<T>(String key, Future<T> Function() body) {
    _checkOpen();
    final previous = _locks[key] ?? Future<void>.value();
    final result = previous.then((_) => body());
    late final Future<void> tail;
    tail = result.then<void>((_) {}, onError: (_) {}).whenComplete(() {
      if (identical(_locks[key], tail)) _locks.remove(key);
    });
    _locks[key] = tail;
    return result;
  }

  Future<StoredCheckpoint> _encode(
    _State state,
    int revision,
    int schemaVersion,
    DateTime savedAt,
    String workflowId,
  ) async {
    var payload = state.toJson();
    final encrypt = _config.encrypt;
    if (encrypt) {
      final cipher = _config.cipher;
      if (cipher == null) {
        throw FlowKeepStateException(
          'encrypt is on but there is no cipher',
          workflowId: workflowId,
        );
      }
      try {
        payload = await cipher.encrypt(payload);
      } catch (_) {
        throw FlowKeepStorageException(
          'Encryption failed',
          workflowId: workflowId,
        );
      }
    }
    return StoredCheckpoint(
      revision: revision,
      schemaVersion: schemaVersion,
      payload: payload,
      encrypted: encrypt,
      checksum: crc32(payload),
      savedAt: savedAt,
    );
  }

  /// Newest revision that passes validation.
  Future<_Loaded> _load(StoredWorkflow header) async {
    final revisions = await _storage.readCheckpoints(_ns, header.id);
    for (var i = 0; i < revisions.length; i++) {
      final row = revisions[i];
      if (crc32(row.payload) != row.checksum) continue;
      if (row.encrypted && _config.cipher == null) {
        throw FlowKeepStateException(
          'Data is encrypted but no cipher is configured',
          workflowId: header.id,
        );
      }
      try {
        final text = row.encrypted
            ? await _config.cipher!.decrypt(row.payload)
            : row.payload;
        final json = jsonDecode(text) as Map<String, dynamic>;
        final state = _State(
          json['step'] as String,
          (json['completed'] as List).cast<String>().toSet(),
          (json['data'] as Map).cast<String, Object?>(),
          (json['meta'] as Map).cast<String, Object?>(),
        );
        if (!header.steps.contains(state.step)) continue;
        return _Loaded(
          header,
          state,
          row.revision,
          row.schemaVersion,
          row.savedAt,
          row.encrypted,
          i > 0,
        );
      } catch (_) {
        continue;
      }
    }
    throw FlowKeepCorruptedDataException(
      'No readable checkpoint',
      workflowId: header.id,
    );
  }

  /// [_load] followed by any pending migrations, committed as a new revision.
  /// Call only while holding the workflow lock.
  Future<_Loaded> _loadMigrated(StoredWorkflow header) async {
    final loaded = await _load(header);
    final target = _migrations.latestVersion(header.type);
    if (loaded.schemaVersion == target) return loaded;
    if (loaded.schemaVersion > target) {
      throw FlowKeepMigrationException(
        'Data uses schema ${loaded.schemaVersion}, newer than $target',
        workflowId: header.id,
      );
    }
    final Map<String, Object?> data;
    try {
      data = _sanitizer.clean(
        await _migrations.migrate(
          header.type,
          loaded.schemaVersion,
          // A decoded copy, so a failing migration cannot touch the original.
          (jsonDecode(jsonEncode(loaded.state.data)) as Map)
              .cast<String, Object?>(),
          header.id,
        ),
      );
    } on FlowKeepException {
      await _log(
        header,
        FlowRecoveryEventType.migrationFailed,
        loaded.state.step,
      );
      rethrow;
    }
    final state = _State(
      loaded.state.step,
      loaded.state.completed,
      data,
      loaded.state.metadata,
    );
    final next = header.copyWith(revision: header.revision + 1);
    await _storage.writeCheckpoint(
      next,
      await _encode(state, next.revision, target, loaded.savedAt, header.id),
      expectedRevision: header.revision,
      // Keep the pre-migration revision even when historyLimit is 1.
      keep: _config.historyLimit < 2 ? 2 : _config.historyLimit,
    );
    await _log(next, FlowRecoveryEventType.migrated, state.step);
    return _Loaded(
      next,
      state,
      next.revision,
      target,
      loaded.savedAt,
      _config.encrypt,
      loaded.recovered,
    );
  }

  Future<FlowRecovery> _describe(StoredWorkflow header) async {
    FlowCheckpoint? checkpoint;
    String? problem;
    if (header.status == FlowStatus.active ||
        header.status == FlowStatus.expired) {
      try {
        checkpoint = (await _load(header)).checkpoint;
      } on FlowKeepException catch (error) {
        problem = error.message;
      }
    }
    return FlowRecovery(
      workflowId: header.id,
      type: header.type,
      title: header.title,
      status: header.status,
      createdAt: header.createdAt,
      updatedAt: header.updatedAt,
      expiresAt: header.expiresAt,
      checkpoint: checkpoint,
      problem: problem,
    );
  }

  Future<StoredWorkflow> _expireIfDue(StoredWorkflow header) async {
    final expires = header.expiresAt;
    if (header.status != FlowStatus.active ||
        expires == null ||
        _clock().isBefore(expires)) {
      return header;
    }
    final expired = header.copyWith(
      status: FlowStatus.expired,
      sessionOpen: false,
    );
    await _storage.updateWorkflow(expired);
    await _log(expired, FlowRecoveryEventType.expired, null);
    return expired;
  }

  Future<StoredWorkflow> _require(String workflowId) async {
    final header = await _storage.readWorkflow(_ns, workflowId);
    if (header == null) {
      throw FlowKeepNotFoundException(
        'Workflow not found',
        workflowId: workflowId,
      );
    }
    return header;
  }

  Future<StoredWorkflow> _requireActive(String workflowId) async {
    final header = await _expireIfDue(await _require(workflowId));
    if (header.status != FlowStatus.active) {
      throw FlowKeepStateException(
        'Workflow is ${header.status.name}',
        workflowId: workflowId,
      );
    }
    return header;
  }

  /// History is secondary: a failure here must not turn a committed save into a
  /// reported failure.
  Future<void> _log(
    StoredWorkflow w,
    FlowRecoveryEventType type,
    String? step,
  ) async {
    try {
      if (type == FlowRecoveryEventType.autoSaved) {
        final last = await _storage.listEvents(_ns, workflowId: w.id, limit: 1);
        if (last.isNotEmpty &&
            last.first.type == type &&
            last.first.step == step) {
          return;
        }
      }
      await _storage.addEvent(
        _ns,
        FlowRecoveryEvent(
          workflowId: w.id,
          workflowTitle: w.title,
          type: type,
          step: step,
          timestamp: _clock(),
        ),
        limit: _config.eventLimit,
      );
    } on FlowKeepException {
      // Ignored on purpose.
    }
  }

  Future<void> _recoverFromLastSession() async {
    for (final w in await _storage.listWorkflows(_ns)) {
      final finished =
          w.status == FlowStatus.completed || w.status == FlowStatus.discarded;
      // Finishes a purge that was interrupted.
      if (finished &&
          (w.status == FlowStatus.discarded || _config.purgeDataOnComplete)) {
        await _purge(w.id);
      }
      if (w.status == FlowStatus.active && w.sessionOpen) {
        await _storage.updateWorkflow(w.copyWith(sessionOpen: false));
        String? step;
        try {
          step = (await _load(w)).state.step;
        } on FlowKeepException {
          step = null;
        }
        await _log(w, FlowRecoveryEventType.interrupted, step);
      }
    }
  }

  Future<void> _purge(String workflowId) async {
    final files = await _storage.listAttachments(_ns, workflowId);
    await _storage.purgeData(_ns, workflowId);
    await _locked(FlowKeep._filesLock, () => _files.deleteFiles(files));
  }

  Future<void> _delete(String workflowId) async {
    final files = await _storage.listAttachments(_ns, workflowId);
    await _storage.deleteWorkflow(_ns, workflowId);
    await _locked(FlowKeep._filesLock, () => _files.deleteFiles(files));
  }

  void _cancelAutosaves(String workflowId) {
    for (final autosave in _autosaves.toList()) {
      if (autosave.workflow.id == workflowId) autosave.cancel();
    }
  }
}
