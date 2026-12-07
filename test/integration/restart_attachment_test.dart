// Runs the SDK against real SQLite and real files, reopening it to stand in for
// an app restart. This does not exercise Android or iOS process death.
import 'dart:io';

import 'package:flow_keep/flow_keep.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support.dart';

void main() {
  late Harness h;
  setUp(() => h = Harness());
  tearDown(() => h.dispose());

  test('restores a journey and its attachment after relaunch', () async {
    final first = await h.launch();
    final workflow = await h.kyc(first, id: 'w');
    final source = h.source('picked.jpg', 'image-data');
    await workflow.saveAttachment(source, key: 'id_document');
    await workflow.saveCheckpoint(
      currentStep: 'selfie',
      completedSteps: {'personal', 'document'},
      data: {'name': 'Asha'},
    );
    source.deleteSync(); // The picker's temporary file disappears.
    // No leave() and no close(): the process "dies" here.

    final second = await h.launch();
    final events = await second.getRecoveryHistory(workflowId: 'w');
    expect(events.first.type, FlowRecoveryEventType.interrupted);
    expect(events.first.step, 'selfie');

    final resumed = await second.resume('w');
    final checkpoint = await resumed.restore();
    expect(checkpoint.currentStep, 'selfie');
    expect(checkpoint.data['name'], 'Asha');
    final attachment = (await resumed.getAttachments()).single;
    expect(attachment.exists, isTrue);
    expect(attachment.name, 'picked.jpg');
    expect(File(attachment.path).readAsStringSync(), 'image-data');
  });

  test('leaving on purpose is not reported as an interruption', () async {
    final first = await h.launch();
    final workflow = await h.kyc(first, id: 'w');
    await workflow.leave();
    await first.close();
    final second = await h.launch();
    final types = (await second.getRecoveryHistory()).map((e) => e.type);
    expect(types.toList(), isNot(contains(FlowRecoveryEventType.interrupted)));
  });

  test('replaces, reports missing and cleans up attachments', () async {
    final keep = await h.launch();
    final workflow = await h.kyc(keep);
    final first = await workflow.saveAttachment(h.source('a.jpg'), key: 'doc');
    final second = await workflow.saveAttachment(h.source('b.jpg'), key: 'doc');
    expect(File(first.path).existsSync(), isFalse);
    expect(await workflow.getAttachments(), hasLength(1));

    File(second.path).deleteSync();
    expect((await workflow.getAttachments()).single.exists, isFalse);

    // A copy interrupted before it was recorded.
    final stray = File('${File(second.path).parent.path}/stray.part')
      ..writeAsStringSync('half');
    expect(await keep.cleanupOrphanedAttachments(), 1);
    expect(stray.existsSync(), isFalse);

    final third = await workflow.saveAttachment(h.source('c.jpg'), key: 'doc');
    await workflow.discard();
    expect(File(third.path).existsSync(), isFalse);
    await expectLater(
      workflow.saveAttachment(h.source('d.jpg'), key: 'doc'),
      throwsA(isA<FlowKeepStateException>()),
    );
  });

  test('missing source file is an error', () async {
    final keep = await h.launch();
    final workflow = await h.kyc(keep);
    await expectLater(
      workflow.saveAttachment(File('${h.dir.path}/none'), key: 'doc'),
      throwsA(isA<FlowKeepAttachmentException>()),
    );
  });

  test('keeps a bounded revision history', () async {
    final keep = await h.launch(config: const FlowKeepConfig(historyLimit: 3));
    final workflow = await h.kyc(keep, id: 'w');
    for (var i = 0; i < 10; i++) {
      await workflow.saveCheckpoint(data: {'i': i});
    }
    final storage = h.sqlite();
    await storage.open();
    final rows = await storage.readCheckpoints('default', 'w');
    await storage.close();
    expect(rows.map((r) => r.revision).toList(), equals([11, 10, 9]));
  });
}
