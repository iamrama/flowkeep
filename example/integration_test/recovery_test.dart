// Run on a device or emulator:  flutter test integration_test
//
// Closing and reopening the SDK stands in for a restart. Real process death
// has to be checked by hand; see the README.
import 'dart:io';

import 'package:flow_keep/flow_keep.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const config = FlowKeepConfig(namespace: 'integration-test');

  testWidgets('journey and attachment survive a reopen', (_) async {
    var flowKeep = await FlowKeep.initialize(config: config);
    final workflow = await flowKeep.create(
      type: 'it',
      title: 'Integration',
      steps: ['one', 'two'],
    );
    final temp = await getTemporaryDirectory();
    final source = await File('${temp.path}/it.txt').writeAsString('hello');
    await workflow.saveAttachment(source, key: 'file');
    await workflow.saveCheckpoint(currentStep: 'two', data: {'a': 1});
    await source.delete();
    await flowKeep.close();

    flowKeep = await FlowKeep.initialize(config: config);
    final resumed = await flowKeep.resume(workflow.id);
    final checkpoint = await resumed.restore();
    expect(checkpoint.currentStep, 'two');
    expect(checkpoint.data['a'], 1);
    final attachment = (await resumed.getAttachments()).single;
    expect(attachment.exists, isTrue);

    await File(attachment.path).delete();
    expect((await resumed.getAttachments()).single.exists, isFalse);

    await flowKeep.deleteWorkflow(workflow.id);
    await flowKeep.close();
  });
}
