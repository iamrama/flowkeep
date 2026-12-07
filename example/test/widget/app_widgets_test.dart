import 'dart:io';

import 'package:flow_keep/flow_keep.dart';
import 'package:flowkeep_example/app/services.dart';
import 'package:flowkeep_example/app/theme.dart';
import 'package:flowkeep_example/app/workflows.dart';
import 'package:flowkeep_example/features/checkout/checkout_flow_screen.dart';
import 'package:flowkeep_example/features/drafts/drafts_screen.dart';
import 'package:flowkeep_example/features/kyc/kyc_flow_screen.dart';
import 'package:flowkeep_example/features/recovery/recovery_prompt_screen.dart';
import 'package:flowkeep_example/features/settings/settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<AppServices> services() async => AppServices(
      flowKeep: await FlowKeep.initialize(
        storage: InMemoryFlowKeepStorage(),
        attachmentDirectory:
            Directory('${Directory.systemTemp.path}/fk_widget'),
      ),
    );

Future<void> show(WidgetTester tester, AppServices app, Widget screen) async {
  tester.view
    ..physicalSize = const Size(420, 1000)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    AppScope(
      services: app,
      child: MaterialApp(theme: buildTheme(), home: screen),
    ),
  );
}

/// Creates a workflow positioned at [step].
Future<(FlowWorkflow, FlowCheckpoint)> at(
  AppServices app,
  WorkflowDefinition definition,
  String step,
  Map<String, Object?> data,
) async {
  final workflow = await app.flowKeep.create(
    type: definition.type,
    title: definition.title,
    steps: definition.stepIds,
  );
  final checkpoint = await workflow.saveCheckpoint(
    currentStep: step,
    completedSteps:
        definition.stepIds.take(definition.stepIds.indexOf(step)).toSet(),
    data: data,
  );
  return (workflow, checkpoint);
}

void main() {
  testWidgets('recovery prompt shows saved position and actions', (
    tester,
  ) async {
    final app = await services();
    await at(app, kycWorkflow, 'selfie', {'name': 'Asha'});
    final recovery = (await app.flowKeep.findRecoverable('kyc'))!;
    var continued = 0;
    var restarted = 0;
    await show(
      tester,
      app,
      Scaffold(
        body: RecoveryPrompt(
          recovery: recovery,
          stepTitle: 'Selfie Verification',
          onContinue: () => continued++,
          onStartOver: () => restarted++,
        ),
      ),
    );
    expect(find.text('KYC Application'), findsOneWidget);
    expect(find.text('Step 3 of 4 • Selfie Verification'), findsOneWidget);
    expect(find.text('Progress: 75%'), findsOneWidget);
    expect(find.textContaining('Last saved:'), findsOneWidget);
    await tester.tap(find.text('Continue from Step 3'));
    await tester.tap(find.text('Start Over'));
    expect((continued, restarted), (1, 1));
  });

  testWidgets('saved drafts lists unfinished workflows', (tester) async {
    final app = await services();
    await at(app, kycWorkflow, 'document', {});
    await at(app, checkoutWorkflow, 'delivery', {});
    await show(tester, app, const DraftsScreen());
    await tester.pumpAndSettle();
    expect(find.byType(DraftCard), findsNWidgets(2));
    expect(find.text('Step 2 of 4 • 50%'), findsOneWidget);
    expect(find.text('Step 2 of 3 • 67%'), findsOneWidget);
  });

  testWidgets('restores step and field values', (tester) async {
    final app = await services();
    final (workflow, checkpoint) = await at(app, kycWorkflow, 'personal', {
      'name': 'Asha Rao',
    });
    await show(
      tester,
      app,
      KycFlowScreen(workflow: workflow, initial: checkpoint, restored: true),
    );
    await tester.pumpAndSettle();
    expect(find.text('Asha Rao'), findsOneWidget);
    expect(
      find.text('Your previous progress has been restored.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('completing a checkout shows confirmation', (tester) async {
    final app = await services();
    final (workflow, checkpoint) = await at(app, checkoutWorkflow, 'payment', {
      'cart': {'stand': 1},
      'address': '12 Sample Street',
    });
    await show(
      tester,
      app,
      CheckoutFlowScreen(workflow: workflow, initial: checkpoint),
    );
    await tester.tap(find.text('Place Order • ₹1299'));
    await tester.pumpAndSettle();
    expect(find.text('Order placed'), findsOneWidget);
    expect(await app.flowKeep.getRecoverableWorkflows(), isEmpty);
  });

  testWidgets('settings update the SDK configuration', (tester) async {
    final app = await services();
    await show(tester, app, const SettingsScreen());
    await tester.tap(find.text('Auto Save'));
    await tester.pump();
    expect(app.settings.autoSave, isFalse);
    expect(app.flowKeep.config.autosaveEnabled, isFalse);
  });
}
