import '../exceptions/exceptions.dart';
import '../models/models.dart';
import 'storage.dart';

/// Non-persistent adapter for tests and previews. Nothing survives a restart.
class InMemoryFlowKeepStorage implements FlowKeepStorage {
  final Map<(String, String), StoredWorkflow> _workflows = {};
  final Map<(String, String), List<StoredCheckpoint>> _checkpoints = {};
  final Map<(String, String), StoredAttachment> _attachments = {};
  final List<(String, FlowRecoveryEvent)> _events = [];

  @override
  Future<void> open() async {}

  @override
  Future<void> close() async {}

  @override
  Future<void> insertWorkflow(
    StoredWorkflow workflow,
    StoredCheckpoint first,
  ) async {
    final key = (workflow.namespace, workflow.id);
    if (_workflows.containsKey(key)) {
      throw FlowKeepConflictException(
        'Workflow already exists',
        workflowId: workflow.id,
      );
    }
    _workflows[key] = workflow;
    _checkpoints[key] = [first];
  }

  @override
  Future<void> writeCheckpoint(
    StoredWorkflow workflow,
    StoredCheckpoint checkpoint, {
    required int expectedRevision,
    required int keep,
  }) async {
    final key = (workflow.namespace, workflow.id);
    if (_workflows[key]?.revision != expectedRevision) {
      throw FlowKeepConflictException(
        'Stored revision changed',
        workflowId: workflow.id,
      );
    }
    _workflows[key] = workflow;
    final list = _checkpoints.putIfAbsent(key, () => [])..insert(0, checkpoint);
    if (list.length > keep) list.removeRange(keep, list.length);
  }

  @override
  Future<void> updateWorkflow(StoredWorkflow workflow) async {
    final key = (workflow.namespace, workflow.id);
    if (_workflows.containsKey(key)) _workflows[key] = workflow;
  }

  @override
  Future<StoredWorkflow?> readWorkflow(String namespace, String id) async =>
      _workflows[(namespace, id)];

  @override
  Future<List<StoredWorkflow>> listWorkflows(
    String namespace, {
    FlowStatus? status,
    String? type,
  }) async =>
      _workflows.values
          .where(
            (w) =>
                w.namespace == namespace &&
                (status == null || w.status == status) &&
                (type == null || w.type == type),
          )
          .toList()
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  @override
  Future<List<StoredCheckpoint>> readCheckpoints(
    String namespace,
    String id,
  ) async =>
      List.of(_checkpoints[(namespace, id)] ?? const []);

  @override
  Future<void> purgeData(String namespace, String id) async {
    _checkpoints.remove((namespace, id));
    _attachments.removeWhere((k, a) => k.$1 == namespace && a.workflowId == id);
  }

  @override
  Future<void> deleteWorkflow(String namespace, String id) async {
    await purgeData(namespace, id);
    _workflows.remove((namespace, id));
  }

  @override
  Future<void> putAttachment(
    String namespace,
    StoredAttachment attachment,
  ) async {
    _attachments[(namespace, attachment.id)] = attachment;
  }

  @override
  Future<void> deleteAttachment(String namespace, String attachmentId) async {
    _attachments.remove((namespace, attachmentId));
  }

  @override
  Future<List<StoredAttachment>> listAttachments(
    String namespace, [
    String? workflowId,
  ]) async =>
      [
        for (final e in _attachments.entries)
          if (e.key.$1 == namespace &&
              (workflowId == null || e.value.workflowId == workflowId))
            e.value,
      ];

  @override
  Future<void> addEvent(
    String namespace,
    FlowRecoveryEvent event, {
    required int limit,
  }) async {
    _events.insert(0, (namespace, event));
    var count = 0;
    _events.removeWhere((e) => e.$1 == namespace && ++count > limit);
  }

  @override
  Future<List<FlowRecoveryEvent>> listEvents(
    String namespace, {
    String? workflowId,
    int? limit,
  }) async {
    final found = _events
        .where(
          (e) =>
              e.$1 == namespace &&
              (workflowId == null || e.$2.workflowId == workflowId),
        )
        .map((e) => e.$2);
    return (limit == null ? found : found.take(limit)).toList();
  }

  @override
  Future<void> deleteEvents(String namespace, {String? workflowId}) async {
    _events.removeWhere(
      (e) =>
          e.$1 == namespace &&
          (workflowId == null || e.$2.workflowId == workflowId),
    );
  }

  @override
  Future<int> sizeInBytes() async => _checkpoints.values
      .expand((l) => l)
      .fold<int>(0, (sum, c) => sum + c.payload.length);
}
