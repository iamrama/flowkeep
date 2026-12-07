import 'package:flow_keep/flow_keep.dart';
import 'package:flutter/material.dart';

import '../../app/services.dart';
import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../app/workflows.dart';
import '../kyc/kyc_flow_screen.dart' show formatBytes;

class DraftDetailsScreen extends StatefulWidget {
  const DraftDetailsScreen({super.key, required this.workflowId});

  final String workflowId;

  @override
  State<DraftDetailsScreen> createState() => _DraftDetailsScreenState();
}

class _DraftDetailsScreenState extends State<DraftDetailsScreen> {
  late final Future<(FlowRecovery?, List<FlowRecoveryEvent>)> _details =
      _load();

  Future<(FlowRecovery?, List<FlowRecoveryEvent>)> _load() async {
    final flowKeep = AppScope.of(context).flowKeep;
    return (
      await flowKeep.getRecovery(widget.workflowId),
      await flowKeep.getRecoveryHistory(
        workflowId: widget.workflowId,
        limit: 5,
      ),
    );
  }

  Future<void> _delete() async {
    final navigator = Navigator.of(context);
    try {
      await AppScope.of(context).flowKeep.deleteWorkflow(widget.workflowId);
      navigator.pop();
    } on FlowKeepException catch (error) {
      if (mounted) showMessage(context, error.message);
    }
  }

  Future<void> _continue() async {
    final navigator = Navigator.of(context);
    await continueWorkflow(context, widget.workflowId);
    // Close this page too if the user simply came back from the flow.
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Draft Details')),
        body: FutureBuilder(
          future: _details,
          builder: (context, snapshot) {
            final data = snapshot.data;
            if (data == null) {
              return Center(
                child: snapshot.hasError
                    ? const Text('Could not read this draft')
                    : const CircularProgressIndicator(),
              );
            }
            final (draft, events) = data;
            if (draft == null) {
              return const Center(child: Text('This draft no longer exists'));
            }
            return _body(draft, events);
          },
        ),
      );

  Widget _body(FlowRecovery draft, List<FlowRecoveryEvent> events) {
    final definition = definitionFor(draft.type);
    final checkpoint = draft.checkpoint;
    Widget line(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Text(label, style: const TextStyle(color: AppColors.muted)),
              const SizedBox(width: 12),
              Expanded(child: Text(value, textAlign: TextAlign.end)),
            ],
          ),
        );
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        AppCard(
          child: Column(
            children: [
              line('Workflow', draft.title),
              line('Status', draft.status.name),
              if (checkpoint != null) ...[
                line(
                  'Current step',
                  definition.stepTitle(checkpoint.currentStep),
                ),
                line('Revision', '${checkpoint.revision}'),
                line('Last saved', friendlyTime(checkpoint.savedAt)),
              ],
              line(
                'Expires',
                draft.expiresAt == null
                    ? 'Never'
                    : friendlyTime(draft.expiresAt!),
              ),
              if (draft.problem != null) line('Problem', draft.problem!),
            ],
          ),
        ),
        if (checkpoint != null && checkpoint.data.isNotEmpty)
          AppCard(
            child: Column(
              children: [
                // Names only: values may be personal.
                line('Saved fields', checkpoint.data.keys.join(', ')),
              ],
            ),
          ),
        _Attachments(draft: draft),
        if (events.isNotEmpty)
          AppCard(
            child: Column(
              children: [
                for (final e in events)
                  line(e.type.name, friendlyTime(e.timestamp)),
              ],
            ),
          ),
        const SizedBox(height: 8),
        if (draft.canResume)
          FilledButton(onPressed: _continue, child: const Text('Continue')),
        const SizedBox(height: 10),
        OutlinedButton(onPressed: _delete, child: const Text('Delete draft')),
      ],
    );
  }
}

/// Lists attachments without resuming the workflow.
class _Attachments extends StatelessWidget {
  const _Attachments({required this.draft});

  final FlowRecovery draft;

  @override
  Widget build(BuildContext context) => FutureBuilder<List<FlowAttachment>>(
        future: AppScope.of(context).flowKeep.getAttachments(draft.workflowId),
        builder: (context, snapshot) {
          final files = snapshot.data ?? const <FlowAttachment>[];
          if (files.isEmpty) return const SizedBox.shrink();
          return AppCard(
            child: Column(
              children: [
                for (final file in files)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      file.exists ? Icons.attach_file : Icons.warning_amber,
                    ),
                    title: Text(file.name),
                    subtitle: Text(
                      file.exists
                          ? formatBytes(file.sizeBytes)
                          : 'File is missing',
                    ),
                  ),
              ],
            ),
          );
        },
      );
}
