import 'dart:async';

import '../exceptions/exceptions.dart';

/// Converts data from one schema version to the next. It receives a mutable
/// copy and returns the new data.
typedef FlowMigration = FutureOr<Map<String, Object?>> Function(
  Map<String, Object?> data,
);

class MigrationRegistry {
  final Map<String, Map<int, FlowMigration>> _steps = {};

  void register(String type, int fromVersion, FlowMigration migration) {
    if (fromVersion < 1) {
      throw ArgumentError.value(fromVersion, 'fromVersion', 'must be >= 1');
    }
    final steps = _steps.putIfAbsent(type, () => {});
    if (steps.containsKey(fromVersion)) {
      throw FlowKeepMigrationException(
        'A migration from version $fromVersion of "$type" already exists',
      );
    }
    steps[fromVersion] = migration;
  }

  /// Highest version reachable through registered migrations, at least 1.
  int latestVersion(String type) {
    final versions = _steps[type]?.keys ?? const <int>[];
    return versions.fold(1, (max, from) => from + 1 > max ? from + 1 : max);
  }

  /// Runs every step from [from] to the latest version, in order.
  Future<Map<String, Object?>> migrate(
    String type,
    int from,
    Map<String, Object?> data,
    String workflowId,
  ) async {
    final target = latestVersion(type);
    var current = data;
    for (var version = from; version < target; version++) {
      final step = _steps[type]?[version];
      if (step == null) {
        throw FlowKeepMigrationException(
          'No migration registered from version $version of "$type"',
          workflowId: workflowId,
        );
      }
      try {
        current = await step(current);
      } catch (error) {
        throw FlowKeepMigrationException(
          'Migration from version $version of "$type" threw '
          '${error.runtimeType}',
          workflowId: workflowId,
        );
      }
    }
    return current;
  }
}
