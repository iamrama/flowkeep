import 'dart:convert';
import 'dart:io';

import 'package:flow_keep/flow_keep.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// A real SQLite database and attachment folder in a temporary directory.
class Harness {
  Harness() {
    sqfliteFfiInit();
  }

  final Directory dir = Directory.systemTemp.createTempSync('flow_keep_test');
  DateTime now = DateTime(2026, 1, 1, 9);
  final List<FlowKeep> _open = [];

  String get dbPath => '${dir.path}/flow.db';
  Directory get files => Directory('${dir.path}/files');

  SqliteFlowKeepStorage sqlite() =>
      SqliteFlowKeepStorage(factory: databaseFactoryFfi, path: dbPath);

  /// Calling this again simulates a new app launch on the same data.
  Future<FlowKeep> launch({
    FlowKeepConfig config = const FlowKeepConfig(),
    FlowKeepStorage? storage,
  }) async {
    final keep = await FlowKeep.initialize(
      config: config,
      storage: storage ?? sqlite(),
      attachmentDirectory: files,
      clock: () => now,
    );
    _open.add(keep);
    return keep;
  }

  Future<FlowWorkflow> kyc(FlowKeep keep, {String? id}) => keep.create(
        id: id,
        type: 'kyc',
        title: 'KYC Application',
        steps: ['personal', 'document', 'selfie', 'review'],
      );

  File source(String name, [String contents = 'bytes']) =>
      File('${dir.path}/$name')..writeAsStringSync(contents);

  Future<void> rawSql(String sql) async {
    final db = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    await db.execute(sql);
    await db.close();
  }

  Future<void> dispose() async {
    for (final keep in _open) {
      await keep.close();
    }
    dir.deleteSync(recursive: true);
  }
}

/// Reversible, deliberately trivial cipher. For tests only.
class TestCipher implements FlowKeepCipher {
  @override
  Future<String> encrypt(String plainText) async =>
      'enc:${base64Encode(utf8.encode(plainText).reversed.toList())}';

  @override
  Future<String> decrypt(String cipherText) async =>
      utf8.decode(base64Decode(cipherText.substring(4)).reversed.toList());
}
