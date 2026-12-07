import 'package:flutter/material.dart';

import '../../app/services.dart';
import '../../app/theme.dart';
import '../home/home_shell.dart';
import 'recovery_prompt_screen.dart';

/// Shown on the launch after a journey was cut off.
class InterruptionScreen extends StatelessWidget {
  const InterruptionScreen({super.key, required this.workflowId});

  final String workflowId;

  Future<void> _next(BuildContext context) async {
    final navigator = Navigator.of(context);
    final recovery =
        await AppScope.of(context).flowKeep.getRecovery(workflowId);
    navigator.pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const HomeShell()),
    );
    if (recovery != null && recovery.canResume) {
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => RecoveryPromptScreen(recovery: recovery),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                const Spacer(),
                const Icon(
                  Icons.phonelink_erase,
                  size: 120,
                  color: AppColors.primary,
                ),
                const SizedBox(height: 24),
                const Text(
                  'App was closed',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Your last saved progress is still here, kept by FlowKeep.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.muted),
                ),
                const SizedBox(height: 20),
                const Chip(
                  avatar: Icon(Icons.check_circle, color: AppColors.accent),
                  label: Text('Progress saved'),
                ),
                const Spacer(),
                FilledButton(
                  onPressed: () => _next(context),
                  child: const Text('Continue'),
                ),
              ],
            ),
          ),
        ),
      );
}
