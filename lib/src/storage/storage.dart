import '../models/models.dart';

/// Workflow header row.
final class StoredWorkflow {
  const StoredWorkflow({
    required this.namespace,
    required this.id,
    required this.type,
    required this.title,
    required this.steps,
    required this.status,
    required this.revision,
    required this.createdAt,
    required this.updatedAt,
    required this.sessionOpen,
    this.expiresAt,
  });

  final String namespace;
  final String id;
  final String type;
  final String title;
  final List<String> steps;
  final FlowStatus status;

  /// Revision of the newest checkpoint.
  final int revision;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? expiresAt;

  /// True while the user is inside the workflow. Still true at startup means
  /// the previous session ended without leaving it.
  final bool sessionOpen;

  StoredWorkflow copyWith({
    FlowStatus? status,
    int? revision,
    DateTime? updatedAt,
    DateTime? expiresAt,
    bool clearExpiry = false,
    bool? sessionOpen,
  }) =>
      StoredWorkflow(
        namespace: namespace,
        id: id,
        type: type,
        title: title,
        steps: steps,
        status: status ?? this.status,
        revision: revision ?? this.revision,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
        expiresAt: clearExpiry ? null : (expiresAt ?? this.expiresAt),
        sessionOpen: sessionOpen ?? this.sessionOpen,
      );
}

/// One committed revision.
final class StoredCheckpoint {
  const StoredCheckpoint({
    required this.revision,
    required this.schemaVersion,
    required this.payload,
    required this.encrypted,
    required this.checksum,
    required this.savedAt,
  });

  final int revision;
  final int schemaVersion;

  /// JSON (or ciphertext) holding step state, data and metadata.
  final String payload;
  final bool encrypted;
  final int checksum;
  final DateTime savedAt;
}

final class StoredAttachment {
  const StoredAttachment({
    required this.id,
    required this.workflowId,
    required this.key,
    required this.name,
    required this.relativePath,
    required this.sizeBytes,
    required this.createdAt,
    this.mimeType,
  });

  final String id;
  final String workflowId;
  final String key;
  final String name;

  /// Relative to the attachment root, because app container paths can change.
  final String relativePath;
  final int sizeBytes;
  final String? mimeType;
  final DateTime createdAt;
}

/// Persistence contract. Each method must be atomic and durable when its future
/// completes.
abstract interface class FlowKeepStorage {
  Future<void> open();
  Future<void> close();

  /// Inserts header and first checkpoint together. Throws
  /// `FlowKeepConflictException` if the id exists.
  Future<void> insertWorkflow(StoredWorkflow workflow, StoredCheckpoint first);

  /// Updates the header and appends [checkpoint] in one transaction, only if
  /// the stored revision equals [expectedRevision]; otherwise throws
  /// `FlowKeepConflictException`. Keeps at most [keep] revisions.
  Future<void> writeCheckpoint(
    StoredWorkflow workflow,
    StoredCheckpoint checkpoint, {
    required int expectedRevision,
    required int keep,
  });

  /// Updates status, session and expiry fields only.
  Future<void> updateWorkflow(StoredWorkflow workflow);

  Future<StoredWorkflow?> readWorkflow(String namespace, String id);

  /// Newest first.
  Future<List<StoredWorkflow>> listWorkflows(
    String namespace, {
    FlowStatus? status,
    String? type,
  });

  /// Newest revision first.
  Future<List<StoredCheckpoint>> readCheckpoints(String namespace, String id);

  /// Removes checkpoints and attachment rows but keeps the header.
  Future<void> purgeData(String namespace, String id);

  /// Removes header, checkpoints and attachment rows. History events stay.
  Future<void> deleteWorkflow(String namespace, String id);

  Future<void> putAttachment(String namespace, StoredAttachment attachment);
  Future<void> deleteAttachment(String namespace, String attachmentId);

  /// All attachments of the namespace when [workflowId] is null.
  Future<List<StoredAttachment>> listAttachments(
    String namespace, [
    String? workflowId,
  ]);

  Future<void> addEvent(
    String namespace,
    FlowRecoveryEvent event, {
    required int limit,
  });

  /// Newest first.
  Future<List<FlowRecoveryEvent>> listEvents(
    String namespace, {
    String? workflowId,
    int? limit,
  });

  Future<void> deleteEvents(String namespace, {String? workflowId});

  Future<int> sizeInBytes();
}
