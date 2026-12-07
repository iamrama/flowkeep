import 'package:flow_keep/flow_keep.dart';
import 'package:flutter/material.dart';

import '../../app/services.dart';
import '../../app/theme.dart';
import '../../app/widgets.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key, this.onBack});

  final VoidCallback? onBack;

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late final Future<List<FlowRecoveryEvent>> _events =
      AppScope.of(context).flowKeep.getRecoveryHistory(limit: 100);

  static (IconData, Color, String) _style(FlowRecoveryEventType type) =>
      switch (type) {
        FlowRecoveryEventType.created => (Icons.add, AppColors.info, 'Started'),
        FlowRecoveryEventType.checkpointSaved => (
            Icons.check,
            AppColors.success,
            'Checkpoint Saved',
          ),
        FlowRecoveryEventType.autoSaved => (
            Icons.cloud_upload_outlined,
            AppColors.info,
            'Auto-saved',
          ),
        FlowRecoveryEventType.resumed => (
            Icons.play_arrow,
            AppColors.primary,
            'Resumed',
          ),
        FlowRecoveryEventType.interrupted => (
            Icons.warning_amber,
            AppColors.warning,
            'Interruption detected',
          ),
        FlowRecoveryEventType.completed => (
            Icons.done_all,
            AppColors.success,
            'Completed',
          ),
        FlowRecoveryEventType.discarded => (
            Icons.delete_outline,
            AppColors.muted,
            'Discarded',
          ),
        FlowRecoveryEventType.expired => (
            Icons.timer_off_outlined,
            AppColors.muted,
            'Expired',
          ),
        FlowRecoveryEventType.migrated => (
            Icons.upgrade,
            AppColors.info,
            'Data migrated',
          ),
        FlowRecoveryEventType.migrationFailed => (
            Icons.error_outline,
            AppColors.warning,
            'Migration failed',
          ),
        FlowRecoveryEventType.corruptionRecovered => (
            Icons.healing,
            AppColors.warning,
            'Recovered earlier save',
          ),
      };

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          leading: widget.onBack == null
              ? null
              : BackButton(onPressed: widget.onBack),
          title: const Text('Recovery History'),
        ),
        body: FutureBuilder<List<FlowRecoveryEvent>>(
          future: _events,
          builder: (context, snapshot) {
            final events = snapshot.data;
            if (events == null) {
              return Center(
                child: snapshot.hasError
                    ? const Text('Could not read history')
                    : const CircularProgressIndicator(),
              );
            }
            if (events.isEmpty) {
              return const Center(child: Text('Nothing yet'));
            }
            return ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: events.length,
              itemBuilder: (context, i) =>
                  _item(events[i], i == events.length - 1),
            );
          },
        ),
      );

  Widget _item(FlowRecoveryEvent event, bool last) {
    final (icon, color, label) = _style(event.type);
    final step = event.step;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Column(
            children: [
              CircleAvatar(
                radius: 17,
                backgroundColor: color,
                child: Icon(icon, size: 18, color: Colors.white),
              ),
              if (!last)
                Expanded(child: Container(width: 2, color: AppColors.border)),
            ],
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    label,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  Text(
                    step == null
                        ? event.workflowTitle
                        : '${event.workflowTitle} • $step',
                  ),
                  Text(
                    friendlyTime(event.timestamp),
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
