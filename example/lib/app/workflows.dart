import 'package:flow_keep/flow_keep.dart';
import 'package:flutter/material.dart';

import '../features/checkout/checkout_flow_screen.dart';
import '../features/kyc/kyc_flow_screen.dart';
import '../features/kyc/kyc_intro_screen.dart';
import '../features/recovery/recovery_prompt_screen.dart';
import 'services.dart';
import 'widgets.dart';

/// Presentation details of a workflow type. Step ids are what FlowKeep stores.
class WorkflowDefinition {
  const WorkflowDefinition({
    required this.type,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.steps,
  });

  final String type;
  final String title;
  final String subtitle;
  final IconData icon;

  /// Step id to (short label, full title).
  final Map<String, (String, String)> steps;

  List<String> get stepIds => steps.keys.toList();
  String stepTitle(String id) => steps[id]?.$2 ?? id;
}

const kycWorkflow = WorkflowDefinition(
  type: 'kyc',
  title: 'KYC Application',
  subtitle: 'Identity verification (4 steps)',
  icon: Icons.person_outline,
  steps: {
    'personal': ('Personal', 'Personal Details'),
    'document': ('ID Proof', 'ID Proof'),
    'selfie': ('Selfie', 'Selfie Verification'),
    'review': ('Review', 'Review & Submit'),
  },
);

const checkoutWorkflow = WorkflowDefinition(
  type: 'checkout',
  title: 'Checkout Flow',
  subtitle: 'Complete your order (3 steps)',
  icon: Icons.shopping_cart_outlined,
  steps: {
    'cart': ('Cart', 'Your Cart'),
    'delivery': ('Delivery', 'Delivery'),
    'payment': ('Payment', 'Payment & Review'),
  },
);

WorkflowDefinition definitionFor(String type) =>
    type == checkoutWorkflow.type ? checkoutWorkflow : kycWorkflow;

Widget _flowScreen(
  FlowWorkflow workflow,
  FlowCheckpoint checkpoint,
  bool restored,
) =>
    workflow.type == checkoutWorkflow.type
        ? CheckoutFlowScreen(
            workflow: workflow,
            initial: checkpoint,
            restored: restored,
          )
        : KycFlowScreen(
            workflow: workflow,
            initial: checkpoint,
            restored: restored,
          );

/// Offers recovery when there is an unfinished draft, otherwise starts fresh.
/// All navigation is decided here, by the app.
Future<void> openWorkflow(
  BuildContext context,
  WorkflowDefinition definition,
) async {
  final flowKeep = AppScope.of(context).flowKeep;
  try {
    final recovery = await flowKeep.findRecoverable(definition.type);
    if (!context.mounted) return;
    if (recovery != null) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => RecoveryPromptScreen(recovery: recovery),
        ),
      );
    } else if (definition.type == kycWorkflow.type) {
      await Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const KycIntroScreen()));
    } else {
      await startWorkflow(context, definition);
    }
  } on FlowKeepException catch (error) {
    if (context.mounted) showMessage(context, error.message);
  }
}

Future<void> startWorkflow(
  BuildContext context,
  WorkflowDefinition definition, {
  bool replace = false,
}) async {
  final navigator = Navigator.of(context);
  try {
    final workflow = await AppScope.of(context).flowKeep.create(
          type: definition.type,
          title: definition.title,
          steps: definition.stepIds,
        );
    final checkpoint = await workflow.restore();
    final route = MaterialPageRoute<void>(
      builder: (_) => _flowScreen(workflow, checkpoint, false),
    );
    await (replace ? navigator.pushReplacement(route) : navigator.push(route));
  } on FlowKeepException catch (error) {
    if (context.mounted) showMessage(context, error.message);
  }
}

Future<void> continueWorkflow(
  BuildContext context,
  String workflowId, {
  bool replace = false,
}) async {
  final navigator = Navigator.of(context);
  try {
    final workflow = await AppScope.of(context).flowKeep.resume(workflowId);
    final checkpoint = await workflow.restore();
    final route = MaterialPageRoute<void>(
      builder: (_) => _flowScreen(workflow, checkpoint, true),
    );
    await (replace ? navigator.pushReplacement(route) : navigator.push(route));
  } on FlowKeepException catch (error) {
    if (context.mounted) showMessage(context, error.message);
  }
}
