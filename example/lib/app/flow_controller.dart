import 'dart:async';

import 'package:flow_keep/flow_keep.dart';
import 'package:flutter/material.dart';

import 'widgets.dart';

/// Shared saving and step navigation for a multi-step screen.
mixin FlowStepsMixin<T extends StatefulWidget> on State<T> {
  FlowWorkflow get workflow;
  FlowCheckpoint get initialCheckpoint;

  late final FlowAutosave autosave;
  late String step = initialCheckpoint.currentStep;
  late Set<String> completed = {...initialCheckpoint.completedSteps};
  late DateTime savedAt = initialCheckpoint.savedAt;
  bool saveFailed = false;
  bool busy = false;
  Timer? _clock;

  int get stepIndex => workflow.steps.indexOf(step);

  @override
  void initState() {
    super.initState();
    autosave = workflow.autosave(
      onSaved: (checkpoint) => _saved(checkpoint),
      onError: (_) {
        if (mounted) setState(() => saveFailed = true);
      },
    );
    // Keeps the "Saved x min ago" label current.
    _clock = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    unawaited(autosave.dispose());
    super.dispose();
  }

  void _saved(FlowCheckpoint checkpoint) {
    if (!mounted) return;
    setState(() {
      savedAt = checkpoint.savedAt;
      saveFailed = false;
    });
  }

  /// Runs [action] once at a time and reports failures.
  Future<void> guarded(Future<void> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await action();
    } on FlowKeepException catch (error) {
      if (mounted) showMessage(context, error.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// Commits [data] and moves to [next] immediately, without debouncing.
  Future<void> goTo(
    String next, {
    bool completeCurrent = false,
    Map<String, Object?>? data,
  }) async {
    await autosave.flush();
    final done = {...completed, if (completeCurrent) step};
    final checkpoint = await workflow.saveCheckpoint(
      currentStep: next,
      completedSteps: done,
      data: data,
    );
    if (!mounted) return;
    setState(() {
      step = next;
      completed = done;
    });
    _saved(checkpoint);
  }

  /// Leaves on purpose: the draft stays and is not reported as interrupted.
  Future<void> exitFlow() => guarded(() async {
        await autosave.flush();
        await workflow.leave();
        if (mounted) Navigator.of(context).pop();
      });

  Future<void> back() async {
    if (stepIndex <= 0) return exitFlow();
    await guarded(() => goTo(workflow.steps[stepIndex - 1]));
  }
}
