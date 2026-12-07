part of 'flow_keep.dart';

/// Handle to one workflow. Operations on the same workflow run one at a time,
/// in call order, across all handles of a [FlowKeep] instance.
class FlowWorkflow {
  FlowWorkflow._(this._keep, this.id, this.type, this.title, this.steps);

  final FlowKeep _keep;
  final String id;
  final String type;
  final String title;
  final List<String> steps;

  /// Commits a new revision and returns it once storage has confirmed.
  ///
  /// [data] and [metadata] are merged by top-level key; use [removeData] to
  /// delete keys. [completedSteps] replaces the set. Sensitive keys are
  /// dropped. A save that changes nothing returns the current revision.
  /// With [expectedRevision], a newer stored revision throws
  /// [FlowKeepConflictException].
  Future<FlowCheckpoint> saveCheckpoint({
    String? currentStep,
    Set<String>? completedSteps,
    Map<String, Object?>? data,
    Set<String>? removeData,
    Map<String, Object?>? metadata,
    int? expectedRevision,
    FlowSaveSource source = FlowSaveSource.manual,
  }) {
    for (final step in [
      if (currentStep != null) currentStep,
      ...?completedSteps,
    ]) {
      if (!steps.contains(step)) {
        throw ArgumentError.value(
          step,
          'step',
          'is not a step of this workflow',
        );
      }
    }
    // Copy now: the caller may mutate its maps before the write is queued.
    final newData = data == null ? null : _keep._sanitizer.clean(data);
    final newMeta = metadata == null ? null : _keep._sanitizer.clean(metadata);
    final newCompleted = completedSteps == null ? null : {...completedSteps};
    final removed = removeData == null ? null : {...removeData};

    return _keep._locked(id, () async {
      final header = await _keep._requireActive(id);
      if (expectedRevision != null && expectedRevision != header.revision) {
        throw FlowKeepConflictException(
          'Expected revision $expectedRevision, found ${header.revision}',
          workflowId: id,
        );
      }
      final loaded = await _keep._loadMigrated(header);
      final base = loaded.header;
      final merged = <String, Object?>{...loaded.state.data, ...?newData}
        ..removeWhere((key, _) => removed?.contains(key) ?? false);
      final state = _State(
        currentStep ?? loaded.state.step,
        newCompleted ?? loaded.state.completed,
        _keep._sanitizer.clean(merged),
        _keep._sanitizer.clean({...loaded.state.metadata, ...?newMeta}),
      );
      if (!loaded.recovered &&
          loaded.encrypted == _keep._config.encrypt &&
          state.toJson() == loaded.state.toJson()) {
        if (!base.sessionOpen) {
          await _keep._storage.updateWorkflow(base.copyWith(sessionOpen: true));
        }
        return loaded.checkpoint;
      }
      final now = _keep._clock();
      final expiry = _keep._config.expiry;
      final next = base.copyWith(
        revision: base.revision + 1,
        updatedAt: now,
        expiresAt: expiry == null ? null : now.add(expiry),
        clearExpiry: expiry == null,
        sessionOpen: true,
      );
      await _keep._storage.writeCheckpoint(
        next,
        await _keep._encode(
          state,
          next.revision,
          loaded.schemaVersion,
          now,
          id,
        ),
        expectedRevision: base.revision,
        keep: _keep._config.historyLimit,
      );
      final saved = _Loaded(
        next,
        state,
        next.revision,
        loaded.schemaVersion,
        now,
        _keep._config.encrypt,
        false,
      ).checkpoint;
      await _keep._log(
        next,
        source == FlowSaveSource.autosave
            ? FlowRecoveryEventType.autoSaved
            : FlowRecoveryEventType.checkpointSaved,
        state.step,
      );
      if (!_keep._changes.isClosed) _keep._changes.add(saved);
      return saved;
    });
  }

  /// The last committed checkpoint, migrated to the current schema.
  Future<FlowCheckpoint> restore() => _keep._locked(id, () async {
        final header = await _keep._requireActive(id);
        return (await _keep._loadMigrated(header)).checkpoint;
      });

  /// Emits the current checkpoint and then every committed change.
  Stream<FlowCheckpoint> watch() => Stream<FlowCheckpoint>.multi((listener) {
        var latest = 0;
        void emit(FlowCheckpoint c) {
          if (c.revision <= latest) return;
          latest = c.revision;
          listener.add(c);
        }

        final subscription = _keep._changes.stream
            .where((c) => c.workflowId == id)
            .listen(emit, onDone: listener.close);
        restore().then(emit, onError: listener.addError);
        listener.onCancel = subscription.cancel;
      });

  /// Debounced saving bound to this workflow. Dispose it with the screen.
  FlowAutosave autosave({
    void Function(FlowCheckpoint)? onSaved,
    void Function(Object error)? onError,
  }) {
    _keep._checkOpen();
    final autosave = FlowAutosave._(this, onSaved, onError);
    _keep._autosaves.add(autosave);
    return autosave;
  }

  /// Call when the user navigates away on purpose, so the next launch does not
  /// report an interruption.
  Future<void> leave() => _keep._locked(id, () async {
        final header = await _keep._storage.readWorkflow(_keep._ns, id);
        if (header != null) {
          await _keep._storage
              .updateWorkflow(header.copyWith(sessionOpen: false));
        }
      });

  /// Writes pending autosaves and marks the workflow completed.
  Future<void> complete() async {
    for (final autosave in _keep._autosaves.toList()) {
      if (autosave.workflow.id == id) await autosave.flush();
    }
    _keep._cancelAutosaves(id);
    await _finish(
      FlowStatus.completed,
      FlowRecoveryEventType.completed,
      purge: _keep._config.purgeDataOnComplete,
    );
  }

  /// Abandons the workflow and deletes its data and attachments.
  Future<void> discard() {
    _keep._cancelAutosaves(id);
    return _finish(
      FlowStatus.discarded,
      FlowRecoveryEventType.discarded,
      purge: true,
    );
  }

  Future<void> _finish(
    FlowStatus status,
    FlowRecoveryEventType event, {
    required bool purge,
  }) =>
      _keep._locked(id, () async {
        final header = await _keep._require(id);
        if (header.status == status) return;
        // Discarding an expired draft is fine; completing one is not.
        if (header.status != FlowStatus.active &&
            !(status == FlowStatus.discarded &&
                header.status == FlowStatus.expired)) {
          throw FlowKeepStateException(
            'Workflow is ${header.status.name}',
            workflowId: id,
          );
        }
        if (status == FlowStatus.completed) await _keep._requireActive(id);
        final done = header.copyWith(
          status: status,
          sessionOpen: false,
          updatedAt: _keep._clock(),
          clearExpiry: true,
        );
        await _keep._storage.updateWorkflow(done);
        if (purge) await _keep._purge(id);
        await _keep._log(done, event, null);
      });

  /// Copies [file] into private storage. Saving to an existing [key] replaces
  /// that attachment.
  Future<FlowAttachment> saveAttachment(
    File file, {
    required String key,
    String? name,
    String? mimeType,
  }) =>
      _keep._locked(id, () async {
        await _keep._requireActive(id);
        return _keep._locked(
          FlowKeep._filesLock,
          () => _keep._files.save(
            id,
            file,
            key: key,
            name: name,
            mimeType: mimeType,
            now: _keep._clock(),
          ),
        );
      });

  /// Check [FlowAttachment.exists] before using a path.
  Future<List<FlowAttachment>> getAttachments() => _keep.getAttachments(id);

  Future<void> removeAttachment(String attachmentId) =>
      _keep._locked(id, () async {
        final found = (await _keep._storage.listAttachments(
          _keep._ns,
          id,
        ))
            .where((a) => a.id == attachmentId);
        for (final attachment in found) {
          await _keep._locked(
            FlowKeep._filesLock,
            () => _keep._files.delete(attachment),
          );
        }
      });
}
