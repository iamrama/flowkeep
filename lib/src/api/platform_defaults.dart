import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' show databaseFactory;

import '../storage/sqlite_storage.dart';
import '../storage/storage.dart';

/// Device defaults. Kept apart so the rest of the SDK is pure Dart.
Future<(FlowKeepStorage, Directory)> resolveDefaults(
  FlowKeepStorage? storage,
  Directory? attachments,
) async {
  if (storage != null && attachments != null) return (storage, attachments);
  final support = await getApplicationSupportDirectory();
  final root = Directory('${support.path}/flow_keep');
  await root.create(recursive: true);
  return (
    storage ??
        SqliteFlowKeepStorage(
          factory: databaseFactory,
          path: '${root.path}/flow_keep.db',
        ),
    attachments ?? Directory('${root.path}/attachments'),
  );
}
