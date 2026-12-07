/// Immutable public models.
library;

enum FlowStatus { active, completed, discarded, expired }

enum FlowRecoveryEventType {
  created,
  checkpointSaved,
  autoSaved,
  resumed,
  interrupted,
  completed,
  discarded,
  expired,
  migrated,
  migrationFailed,
  corruptionRecovered,
}

/// How a checkpoint was triggered. Only affects the history label.
enum FlowSaveSource { manual, autosave }

/// Deep-copies a JSON value into unmodifiable collections.
Object? freezeJson(Object? value) => switch (value) {
      Map<dynamic, dynamic> map => Map<String, Object?>.unmodifiable({
          for (final e in map.entries) e.key as String: freezeJson(e.value),
        }),
      List<dynamic> list => List<Object?>.unmodifiable(list.map(freezeJson)),
      _ => value,
    };

Map<String, Object?> freezeMap(Map<String, Object?> map) =>
    freezeJson(map)! as Map<String, Object?>;

/// The last committed state of a workflow.
final class FlowCheckpoint {
  FlowCheckpoint({
    required this.workflowId,
    required this.revision,
    required List<String> steps,
    required this.currentStep,
    required Set<String> completedSteps,
    required Map<String, Object?> data,
    required Map<String, Object?> metadata,
    required this.savedAt,
    required this.schemaVersion,
  })  : steps = List.unmodifiable(steps),
        completedSteps = Set.unmodifiable(completedSteps),
        data = freezeMap(data),
        metadata = freezeMap(metadata);

  final String workflowId;

  /// Increases by one on every committed change.
  final int revision;
  final List<String> steps;
  final String currentStep;
  final Set<String> completedSteps;
  final Map<String, Object?> data;
  final Map<String, Object?> metadata;
  final DateTime savedAt;
  final int schemaVersion;

  /// One-based position of [currentStep].
  int get stepNumber => steps.indexOf(currentStep) + 1;

  /// Fraction of steps marked complete, 0 to 1.
  double get progress => steps.isEmpty
      ? 0
      : completedSteps.where(steps.contains).length / steps.length;

  /// Position of the current step, 0 to 1 ("step 3 of 4" is 0.75).
  double get stepProgress => steps.isEmpty ? 0 : stepNumber / steps.length;
}

/// A file copied into FlowKeep's private directory.
final class FlowAttachment {
  const FlowAttachment({
    required this.id,
    required this.workflowId,
    required this.key,
    required this.name,
    required this.path,
    required this.sizeBytes,
    required this.createdAt,
    required this.exists,
    this.mimeType,
  });

  final String id;
  final String workflowId;

  /// Slot name such as `id_document`. Saving to the same key replaces the file.
  final String key;

  /// Original file name.
  final String name;

  /// Current absolute path. Resolve it again after a restart; do not store it.
  final String path;
  final int sizeBytes;
  final String? mimeType;
  final DateTime createdAt;

  /// False when the managed copy is no longer on disk.
  final bool exists;
}

/// One entry of the recovery history.
final class FlowRecoveryEvent {
  const FlowRecoveryEvent({
    required this.workflowId,
    required this.workflowTitle,
    required this.type,
    required this.timestamp,
    this.step,
  });

  final String workflowId;
  final String workflowTitle;
  final FlowRecoveryEventType type;
  final DateTime timestamp;
  final String? step;
}

/// Description of a workflow that can be offered to the user.
///
/// It does not navigate or change anything. Call `FlowKeep.resume` to continue.
final class FlowRecovery {
  FlowRecovery({
    required this.workflowId,
    required this.type,
    required this.title,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    required this.checkpoint,
    this.expiresAt,
    this.problem,
  });

  final String workflowId;
  final String type;
  final String title;
  final FlowStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? expiresAt;

  /// Null when the stored state cannot be read; see [problem].
  final FlowCheckpoint? checkpoint;

  /// Why [checkpoint] could not be read.
  final String? problem;

  bool get canResume => checkpoint != null && status == FlowStatus.active;
}

/// Converts an application type to and from a JSON-compatible map.
abstract interface class FlowSerializer<T> {
  Map<String, Object?> encode(T value);
  T decode(Map<String, Object?> json);
}

extension FlowCheckpointRead on FlowCheckpoint {
  /// Decodes the map stored under [key], or returns null if there is none.
  T? read<T>(String key, FlowSerializer<T> serializer) {
    final value = data[key];
    return value is Map<String, Object?> ? serializer.decode(value) : null;
  }
}
