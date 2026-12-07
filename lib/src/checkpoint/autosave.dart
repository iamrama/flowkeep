part of '../api/flow_keep.dart';

class _Pending {
  String? step;
  Set<String>? completed;
  final Map<String, Object?> data = {};
  final Map<String, Object?> metadata = {};

  /// Applies [newer] on top of this.
  void apply(_Pending newer) {
    step = newer.step ?? step;
    completed = newer.completed ?? completed;
    data.addAll(newer.data);
    metadata.addAll(newer.metadata);
  }
}

/// Coalesces rapid changes into debounced checkpoints.
///
/// Changes still waiting are lost if the process is killed. Call
/// `saveCheckpoint` directly for step transitions that must not be lost.
class FlowAutosave {
  FlowAutosave._(this.workflow, this.onSaved, this.onError);

  final FlowWorkflow workflow;
  final void Function(FlowCheckpoint)? onSaved;
  final void Function(Object error)? onError;

  _Pending? _pending;
  Timer? _debounce;
  Timer? _maxWait;
  Future<void> _chain = Future<void>.value();
  bool _disposed = false;

  bool get hasPending => _pending != null;

  void update({
    String? currentStep,
    Set<String>? completedSteps,
    Map<String, Object?>? data,
    Map<String, Object?>? metadata,
  }) {
    if (_disposed) return;
    final change = _Pending()
      ..step = currentStep
      ..completed = completedSteps == null ? null : {...completedSteps};
    change.data.addAll(data ?? const {});
    change.metadata.addAll(metadata ?? const {});
    (_pending ??= _Pending()).apply(change);

    final config = workflow._keep.config;
    if (!config.autosaveEnabled) return;
    _debounce?.cancel();
    _debounce = Timer(config.autosaveDebounce, _flushQuietly);
    _maxWait ??= Timer(config.autosaveMaxWait, _flushQuietly);
  }

  /// Writes pending changes now. Completes after earlier writes; on failure the
  /// changes stay pending and the error is thrown.
  Future<void> flush() {
    _stopTimers();
    final result = _chain.then((_) => _write());
    _chain = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  Future<void> _write() async {
    final batch = _pending;
    if (batch == null) return;
    _pending = null;
    try {
      final saved = await workflow.saveCheckpoint(
        currentStep: batch.step,
        completedSteps: batch.completed,
        data: batch.data,
        metadata: batch.metadata,
        source: FlowSaveSource.autosave,
      );
      onSaved?.call(saved);
    } catch (_) {
      final newer = _pending;
      if (newer != null) batch.apply(newer);
      _pending = batch;
      rethrow;
    }
  }

  Future<void> _flushQuietly() async {
    try {
      await flush();
    } catch (error) {
      onError?.call(error);
    }
  }

  void _stopTimers() {
    _debounce?.cancel();
    _maxWait?.cancel();
    _debounce = null;
    _maxWait = null;
  }

  /// Drops pending changes.
  void cancel() {
    _stopTimers();
    _pending = null;
  }

  /// Flushes what is pending and detaches from the workflow.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _flushQuietly();
    workflow._keep._autosaves.remove(this);
  }
}
