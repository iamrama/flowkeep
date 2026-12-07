import 'dart:io';

import 'package:flow_keep/flow_keep.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support.dart';

void main() {
  late Harness h;
  setUp(() => h = Harness());
  tearDown(() => h.dispose());

  test('runs migrations in order on resume', () async {
    final v1 = await h.launch();
    final workflow = await h.kyc(v1, id: 'w');
    await workflow.saveCheckpoint(data: {'name': 'Asha Rao'});
    await v1.close();

    final v3 = await h.launch()
      ..registerMigration('kyc', 2, (d) => {...d, 'trail': '${d['trail']}>3'})
      ..registerMigration('kyc', 1, (d) => {...d, 'trail': '1>2'});
    final checkpoint = await (await v3.resume('w')).restore();
    expect(checkpoint.schemaVersion, 3);
    expect(checkpoint.data['trail'], '1>2>3');
    expect(checkpoint.data['name'], 'Asha Rao');
  });

  test('a failing migration leaves the data unchanged', () async {
    final v1 = await h.launch();
    await (await h.kyc(v1, id: 'w')).saveCheckpoint(data: {'name': 'Asha'});
    await v1.close();

    final v2 = await h.launch()
      ..registerMigration('kyc', 1, (d) {
        d.clear();
        throw StateError('boom');
      });
    await expectLater(
      v2.resume('w'),
      throwsA(isA<FlowKeepMigrationException>()),
    );
    final recovery = (await v2.getRecovery('w'))!;
    expect(recovery.checkpoint!.schemaVersion, 1);
    expect(recovery.checkpoint!.data['name'], 'Asha');
  });

  test('refuses data from a newer schema without discarding it', () async {
    final v2 = await h.launch()
      ..registerMigration('kyc', 1, (d) => d);
    await h.kyc(v2, id: 'w');
    await v2.close();
    final old = await h.launch();
    await expectLater(
      old.resume('w'),
      throwsA(isA<FlowKeepMigrationException>()),
    );
    expect(await old.getRecoverableWorkflows(), hasLength(1));
  });

  test('falls back to the last valid revision', () async {
    final keep = await h.launch();
    final workflow = await h.kyc(keep, id: 'w');
    await workflow.saveCheckpoint(data: {'a': 1});
    await workflow.saveCheckpoint(data: {'a': 2});
    await keep.close();
    await h.rawSql(
      "UPDATE checkpoints SET payload = '{broken' WHERE revision = 3",
    );

    final next = await h.launch();
    final resumed = await next.resume('w');
    expect((await resumed.restore()).data['a'], 1);
    final events = await next.getRecoveryHistory(workflowId: 'w');
    expect(
      events.map((e) => e.type).toList(),
      contains(FlowRecoveryEventType.corruptionRecovered),
    );
    // Saving continues from the stored revision number.
    expect((await resumed.saveCheckpoint(data: {'a': 3})).revision, 4);
  });

  test('reports fully corrupted data instead of hiding it', () async {
    final keep = await h.launch();
    await h.kyc(keep, id: 'w');
    await keep.close();
    await h.rawSql('UPDATE checkpoints SET checksum = 0');
    final next = await h.launch();
    final found = await next.getRecoverableWorkflows();
    expect(found.single.canResume, isFalse);
    expect(found.single.problem, isNotNull);
    await expectLater(
      next.resume('w'),
      throwsA(isA<FlowKeepCorruptedDataException>()),
    );
  });

  test('encrypts when enabled and rewrites old plaintext', () async {
    final keep = await h.launch(
      config: FlowKeepConfig(cipher: TestCipher(), encrypt: false),
    );
    final workflow = await h.kyc(keep, id: 'w');
    await workflow.saveCheckpoint(data: {'name': 'PLAINTEXT-MARKER'});

    keep.updateConfig((c) => c.copyWith(encrypt: true));
    await keep.rewriteStoredData();
    final storage = h.sqlite();
    await storage.open();
    final rows = await storage.readCheckpoints('default', 'w');
    await storage.close();
    expect(rows, hasLength(1));
    expect(rows.single.encrypted, isTrue);
    expect(rows.single.payload, isNot(contains('PLAINTEXT-MARKER')));
    expect((await workflow.restore()).data['name'], 'PLAINTEXT-MARKER');
    await keep.close();
    expect(
      String.fromCharCodes(File(h.dbPath).readAsBytesSync()),
      isNot(contains('PLAINTEXT-MARKER')),
    );
  });

  test('error text never contains saved values', () async {
    const error = FlowKeepStorageException(
      'Could not save',
      cause: 'INSERT ... SECRET-VALUE',
    );
    expect(error.toString(), isNot(contains('SECRET-VALUE')));
  });
}
