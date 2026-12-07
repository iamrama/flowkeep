import 'package:flow_keep/flow_keep.dart';
import 'package:flutter/material.dart';

import '../../app/services.dart';
import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../app/workflows.dart';
import 'draft_details_screen.dart';

class DraftsScreen extends StatefulWidget {
  const DraftsScreen({super.key, this.onBack});

  final VoidCallback? onBack;

  @override
  State<DraftsScreen> createState() => _DraftsScreenState();
}

class _DraftsScreenState extends State<DraftsScreen> {
  late Future<List<FlowRecovery>> _drafts = _load();

  Future<List<FlowRecovery>> _load() =>
      AppScope.of(context).flowKeep.getRecoverableWorkflows();

  Future<void> _open(FlowRecovery draft) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DraftDetailsScreen(workflowId: draft.workflowId),
      ),
    );
    if (mounted) {
      setState(() {
        _drafts = _load();
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          leading: widget.onBack == null
              ? null
              : BackButton(onPressed: widget.onBack),
          title: const Text('Saved Drafts'),
        ),
        body: FutureBuilder<List<FlowRecovery>>(
          future: _drafts,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return const Center(child: Text('Could not read drafts'));
            }
            final drafts = snapshot.data;
            if (drafts == null) {
              return const Center(child: CircularProgressIndicator());
            }
            if (drafts.isEmpty) {
              return const Center(child: Text('No saved drafts'));
            }
            return ListView(
              padding: const EdgeInsets.all(16),
              children: [
                for (final draft in drafts)
                  DraftCard(draft: draft, onTap: () => _open(draft)),
              ],
            );
          },
        ),
      );
}

class DraftCard extends StatelessWidget {
  const DraftCard({super.key, required this.draft, this.onTap});

  final FlowRecovery draft;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final checkpoint = draft.checkpoint;
    return AppCard(
      onTap: onTap,
      child: Row(
        children: [
          IconTile(definitionFor(draft.type).icon),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  draft.title,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                Text(
                  checkpoint == null
                      ? 'Needs attention'
                      : 'Step ${checkpoint.stepNumber} of '
                          '${checkpoint.steps.length} • '
                          '${(checkpoint.stepProgress * 100).round()}%',
                  style: const TextStyle(fontSize: 12, color: AppColors.muted),
                ),
                Text(
                  'Last saved: ${friendlyTime(draft.updatedAt)}',
                  style: const TextStyle(fontSize: 12),
                ),
                const SizedBox(height: 8),
                ProgressLine(checkpoint?.stepProgress ?? 0),
              ],
            ),
          ),
          const Icon(Icons.chevron_right),
        ],
      ),
    );
  }
}
