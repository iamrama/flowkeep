/// Base class of every error thrown by FlowKeep.
///
/// Messages never contain saved values, so they are safe to log.
sealed class FlowKeepException implements Exception {
  const FlowKeepException(this.message, {this.workflowId});

  final String message;
  final String? workflowId;

  @override
  String toString() =>
      '$runtimeType: $message${workflowId == null ? '' : ' (workflow $workflowId)'}';
}

/// The storage layer could not complete an operation. Nothing was reported as
/// saved.
final class FlowKeepStorageException extends FlowKeepException {
  const FlowKeepStorageException(super.message, {super.workflowId, this.cause});

  /// The underlying error. It is deliberately left out of [toString] because
  /// database errors can echo bound values.
  final Object? cause;
}

final class FlowKeepNotFoundException extends FlowKeepException {
  const FlowKeepNotFoundException(super.message, {super.workflowId});
}

/// The workflow was changed by someone else since it was read.
final class FlowKeepConflictException extends FlowKeepException {
  const FlowKeepConflictException(super.message, {super.workflowId});
}

/// The operation is not allowed in the workflow's current state.
final class FlowKeepStateException extends FlowKeepException {
  const FlowKeepStateException(super.message, {super.workflowId});
}

final class FlowKeepSerializationException extends FlowKeepException {
  const FlowKeepSerializationException(super.message, {super.workflowId});
}

/// No stored revision passed validation. The rows are left in place.
final class FlowKeepCorruptedDataException extends FlowKeepException {
  const FlowKeepCorruptedDataException(super.message, {super.workflowId});
}

/// A schema migration is missing or failed. Stored data is left unchanged.
final class FlowKeepMigrationException extends FlowKeepException {
  const FlowKeepMigrationException(super.message, {super.workflowId});
}

final class FlowKeepAttachmentException extends FlowKeepException {
  const FlowKeepAttachmentException(super.message, {super.workflowId});
}
