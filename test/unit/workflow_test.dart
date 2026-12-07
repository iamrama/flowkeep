import 'package:flow_keep/flow_keep.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support.dart';

/// Delegates to memory storage and fails writes on demand.
class FailingStorage extends InMemoryFlowKeepStorage {
  bool fail = false;

  @override
  Future<void> writeCheckpoint(
    StoredWorkflow workflow,
    StoredCheckpoint c, {
    required int expectedRevision,
    required int keep,
  }) {
    if (fail) throw const FlowKeepStorageException('disk full');
    return super.writeCheckpoint(
      workflow,
      c,
      expectedRevision: expectedRevision,
      keep: keep,
    );
  }
}

void main() {
  late Harness h;
  late FlowKeep keep;

  setUp(() async {
    h = Harness();
    keep = await h.launch();
  });
  tearDown(() => h.dispose());

  test('creates a workflow at the first step, revision 1', () async {
    final workflow = await h.kyc(keep);
    final checkpoint = await workflow.restore();
    expect(checkpoint.revision, 1);
    expect(checkpoint.currentStep, 'personal');
    expect(checkpoint.completedSteps, isEmpty);
  });

  test('rejects duplicate ids and unknown steps', () async {
    final workflow = await h.kyc(keep, id: 'a');
    await expectLater(
      h.kyc(keep, id: 'a'),
      throwsA(isA<FlowKeepConflictException>()),
    );
    await expectLater(
      () => workflow.saveCheckpoint(currentStep: 'nope'),
      throwsArgumentError,
    );
  });

  test('merges data, tracks revisions and computes progress', () async {
    final workflow = await h.kyc(keep);
    await workflow.saveCheckpoint(data: {'name': 'Asha'});
    final saved = await workflow.saveCheckpoint(
      currentStep: 'selfie',
      completedSteps: {'personal', 'document'},
      data: {'doc': 'passport'},
    );
    expect(saved.revision, 3);
    expect(saved.data, equals({'name': 'Asha', 'doc': 'passport'}));
    expect(saved.stepProgress, 0.75);
    expect(saved.progress, 0.5);
    final removed = await workflow.saveCheckpoint(removeData: {'doc'});
    expect(removed.data, equals({'name': 'Asha'}));
  });

  test('skips writes that change nothing', () async {
    final workflow = await h.kyc(keep);
    final first = await workflow.saveCheckpoint(data: {'a': 1, 'b': 2});
    final again = await workflow.saveCheckpoint(data: {'b': 2, 'a': 1});
    expect(again.revision, first.revision);
  });

  test('serialises concurrent saves without losing any', () async {
    final workflow = await h.kyc(keep);
    await Future.wait([
      for (var i = 0; i < 25; i++) workflow.saveCheckpoint(data: {'k$i': i}),
    ]);
    final checkpoint = await workflow.restore();
    expect(checkpoint.data.length, 25);
    expect(checkpoint.revision, 26);
  });

  test('detects a stale expected revision', () async {
    final workflow = await h.kyc(keep);
    await workflow.saveCheckpoint(data: {'a': 1});
    await expectLater(
      workflow.saveCheckpoint(data: {'a': 2}, expectedRevision: 1),
      throwsA(isA<FlowKeepConflictException>()),
    );
  });

  test('drops sensitive keys at any depth', () async {
    final workflow = await h.kyc(keep);
    final saved = await workflow.saveCheckpoint(
      data: {
        'name': 'Asha',
        'Password': 'x',
        'card': {'card_number': '4111', 'CVV': '1', 'holder': 'A'},
        'list': [
          {'access-token': 't', 'ok': true},
        ],
      },
    );
    expect(
      saved.data,
      equals({
        'name': 'Asha',
        'card': {'holder': 'A'},
        'list': [
          {'ok': true},
        ],
      }),
    );
  });

  test('rejects values that are not JSON compatible', () async {
    final workflow = await h.kyc(keep);
    await expectLater(
      () => workflow.saveCheckpoint(data: {'d': DateTime(1)}),
      throwsA(isA<FlowKeepSerializationException>()),
    );
    await expectLater(
      () => workflow.saveCheckpoint(data: {'d': double.nan}),
      throwsA(isA<FlowKeepSerializationException>()),
    );
  });

  test('checkpoints are immutable', () async {
    final workflow = await h.kyc(keep);
    final saved = await workflow.saveCheckpoint(
      data: {
        'list': [1],
      },
    );
    await expectLater(
      () async => (saved.data['list'] as List).add(2),
      throwsA(isA<UnsupportedError>()),
    );
  });

  test('keeps multiple workflows and namespaces apart', () async {
    final kyc = await h.kyc(keep, id: 'same');
    h.now = h.now.add(const Duration(minutes: 1));
    await keep.create(type: 'checkout', title: 'Checkout', steps: ['cart']);
    await kyc.saveCheckpoint(data: {'a': 1});
    expect(await keep.getRecoverableWorkflows(), hasLength(2));
    expect((await keep.findRecoverable('kyc'))!.workflowId, 'same');

    final other = await h.launch(
      config: const FlowKeepConfig(namespace: 'user-2'),
    );
    expect(await other.getRecoverableWorkflows(), isEmpty);
    await h.kyc(other, id: 'same');
    expect((await keep.getRecovery('same'))!.checkpoint!.data['a'], 1);
  });

  test('expires drafts and clears them', () async {
    final workflow = await h.kyc(keep);
    h.now = h.now.add(const Duration(days: 8));
    expect(await keep.getRecoverableWorkflows(), isEmpty);
    await expectLater(
      workflow.saveCheckpoint(data: {'a': 1}),
      throwsA(isA<FlowKeepStateException>()),
    );
    expect(await keep.clearExpired(), 1);
    expect(await keep.getRecovery(workflow.id), isNull);
  });

  test('complete purges data and blocks further saves', () async {
    final workflow = await h.kyc(keep);
    await workflow.saveCheckpoint(data: {'a': 1});
    await workflow.complete();
    final recovery = (await keep.getRecovery(workflow.id))!;
    expect(recovery.status, FlowStatus.completed);
    expect(recovery.checkpoint, isNull);
    expect(await keep.getRecoverableWorkflows(), isEmpty);
    await expectLater(
      workflow.saveCheckpoint(data: {'a': 2}),
      throwsA(isA<FlowKeepStateException>()),
    );
  });

  test('discard and delete remove the draft', () async {
    final a = await h.kyc(keep);
    final b = await h.kyc(keep);
    await a.discard();
    await keep.deleteWorkflow(b.id);
    expect(await keep.getRecoverableWorkflows(), isEmpty);
    final types =
        (await keep.getRecoveryHistory(workflowId: a.id)).map((e) => e.type);
    expect(types.toList().first, FlowRecoveryEventType.discarded);
  });

  test('watch emits the current state and later saves', () async {
    final workflow = await h.kyc(keep);
    final seen = <int>[];
    final subscription = workflow.watch().listen((c) => seen.add(c.revision));
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await workflow.saveCheckpoint(data: {'a': 1});
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await subscription.cancel();
    expect(seen, equals([1, 2]));
  });

  test('autosave debounces and flushes', () async {
    final quick = await h.launch(
      config: const FlowKeepConfig(
        namespace: 'auto',
        autosaveDebounce: Duration(milliseconds: 50),
        autosaveMaxWait: Duration(seconds: 1),
      ),
    );
    final workflow = await h.kyc(quick);
    final autosave = workflow.autosave();
    for (final text in ['A', 'As', 'Ash', 'Asha']) {
      autosave.update(data: {'name': text});
    }
    await Future<void>.delayed(const Duration(milliseconds: 300));
    var checkpoint = await workflow.restore();
    expect(checkpoint.revision, 2);
    expect(checkpoint.data['name'], 'Asha');

    autosave.update(data: {'name': 'Asha R'});
    await quick.flushPending();
    checkpoint = await workflow.restore();
    expect(checkpoint.data['name'], 'Asha R');
    await autosave.dispose();
  });

  test('a failed save is reported and keeps the previous checkpoint', () async {
    final storage = FailingStorage();
    final flaky = await h.launch(storage: storage);
    final workflow = await h.kyc(flaky);
    final autosave = workflow.autosave();
    storage.fail = true;
    await expectLater(
      workflow.saveCheckpoint(data: {'a': 1}),
      throwsA(isA<FlowKeepStorageException>()),
    );
    autosave.update(data: {'b': 2});
    await expectLater(
      autosave.flush(),
      throwsA(isA<FlowKeepStorageException>()),
    );
    expect(autosave.hasPending, isTrue);
    storage.fail = false;
    expect((await workflow.restore()).revision, 1);
    await autosave.flush();
    expect((await workflow.restore()).data, equals({'b': 2}));
  });
}
