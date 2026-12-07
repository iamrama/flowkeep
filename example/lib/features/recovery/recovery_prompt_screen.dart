import 'package:flow_keep/flow_keep.dart';
import 'package:flutter/material.dart';

import '../../app/services.dart';
import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../app/workflows.dart';
import '../kyc/kyc_intro_screen.dart';

/// Presentation only, so apps can restyle or relabel it.
class RecoveryPrompt extends StatelessWidget {
  const RecoveryPrompt({
    super.key,
    required this.recovery,
    required this.onContinue,
    required this.onStartOver,
    this.stepTitle,
    this.icon = Icons.person_outline,
    this.heading = 'Resume Your Progress?',
    this.startOverLabel = 'Start Over',
  });

  final FlowRecovery recovery;
  final VoidCallback onContinue;
  final VoidCallback onStartOver;
  final String? stepTitle;
  final IconData icon;
  final String heading;
  final String startOverLabel;

  @override
  Widget build(BuildContext context) {
    final checkpoint = recovery.checkpoint;
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Icon(Icons.restore, size: 90, color: AppColors.primary),
        const SizedBox(height: 16),
        Text(
          heading,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 8),
        Text(
          'We found a saved ${recovery.title} from your last session.',
          textAlign: TextAlign.center,
          style: const TextStyle(color: AppColors.muted),
        ),
        const SizedBox(height: 20),
        AppCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconTile(icon),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      recovery.title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    if (checkpoint == null)
                      Text('Cannot be restored: ${recovery.problem}')
                    else ...[
                      Text(
                        'Step ${checkpoint.stepNumber} of '
                        '${checkpoint.steps.length} • '
                        '${stepTitle ?? checkpoint.currentStep}',
                      ),
                      Text('Last saved: ${friendlyTime(checkpoint.savedAt)}'),
                      Text(
                        'Progress: '
                        '${(checkpoint.stepProgress * 100).round()}%',
                      ),
                      const SizedBox(height: 8),
                      ProgressLine(checkpoint.stepProgress),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (recovery.canResume)
          FilledButton.icon(
            icon: const Icon(Icons.play_arrow),
            label: Text('Continue from Step ${checkpoint!.stepNumber}'),
            onPressed: onContinue,
          ),
        const SizedBox(height: 10),
        OutlinedButton(onPressed: onStartOver, child: Text(startOverLabel)),
      ],
    );
  }
}

class RecoveryPromptScreen extends StatelessWidget {
  const RecoveryPromptScreen({super.key, required this.recovery});

  final FlowRecovery recovery;

  Future<void> _startOver(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Start over?'),
        content: const Text('The saved draft and its files will be deleted.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('Delete draft'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await AppScope.of(context).flowKeep.deleteWorkflow(recovery.workflowId);
    } on FlowKeepException catch (error) {
      if (context.mounted) showMessage(context, error.message);
      return;
    }
    if (!context.mounted) return;
    final definition = definitionFor(recovery.type);
    if (definition == kycWorkflow) {
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(builder: (_) => const KycIntroScreen()),
      );
    } else {
      await startWorkflow(context, definition, replace: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final definition = definitionFor(recovery.type);
    final step = recovery.checkpoint?.currentStep;
    return Scaffold(
      appBar: AppBar(leading: const CloseButton()),
      body: SafeArea(
        child: RecoveryPrompt(
          recovery: recovery,
          icon: definition.icon,
          stepTitle: step == null ? null : definition.stepTitle(step),
          onContinue: () =>
              continueWorkflow(context, recovery.workflowId, replace: true),
          onStartOver: () => _startOver(context),
        ),
      ),
    );
  }
}
