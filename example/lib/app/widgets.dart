import 'package:flutter/material.dart';

import 'theme.dart';

class AppCard extends StatelessWidget {
  const AppCard({
    super.key,
    required this.child,
    this.onTap,
    this.highlighted = false,
    this.padding = const EdgeInsets.all(14),
  });

  final Widget child;
  final VoidCallback? onTap;
  final bool highlighted;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Material(
          color: AppColors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: highlighted ? AppColors.primary : AppColors.border,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(padding: padding, child: child),
          ),
        ),
      );
}

class IconTile extends StatelessWidget {
  const IconTile(this.icon, {super.key, this.size = 44, this.filled = true});

  final IconData icon;
  final double size;
  final bool filled;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: filled ? AppColors.primary : AppColors.border,
          borderRadius: BorderRadius.circular(size * 0.28),
        ),
        child: Icon(icon, size: size * 0.55, color: Colors.white),
      );
}

class ProgressLine extends StatelessWidget {
  const ProgressLine(this.value, {super.key});

  final double value;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: LinearProgressIndicator(
          value: value,
          minHeight: 7,
          color: AppColors.primary,
          backgroundColor: AppColors.border,
        ),
      );
}

/// Numbered circles: green when done, purple when current.
class StepHeader extends StatelessWidget {
  const StepHeader({
    super.key,
    required this.labels,
    required this.current,
    required this.completed,
  });

  final List<String> labels;
  final int current;
  final Set<int> completed;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            for (var i = 0; i < labels.length; i++) Expanded(child: _step(i)),
          ],
        ),
      );

  Widget _step(int i) {
    final isCurrent = i == current;
    final done = completed.contains(i) && !isCurrent;
    Widget line(bool visible) => Expanded(
          child: Container(
            height: 1,
            color: visible ? AppColors.muted : Colors.transparent,
          ),
        );
    return Column(
      children: [
        Row(
          children: [
            line(i > 0),
            CircleAvatar(
              radius: 14,
              backgroundColor: done
                  ? AppColors.success
                  : isCurrent
                      ? AppColors.primary
                      : AppColors.surface,
              child: done
                  ? const Icon(Icons.check, size: 16, color: Colors.white)
                  : Text(
                      '${i + 1}',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
            ),
            line(i < labels.length - 1),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          labels[i],
          style: TextStyle(
            fontSize: 11,
            fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w400,
            color: isCurrent ? Colors.white : AppColors.muted,
          ),
        ),
      ],
    );
  }
}

/// Reflects confirmed writes only.
class SaveStatus extends StatelessWidget {
  const SaveStatus({super.key, this.savedAt, this.failed = false, this.label});

  final DateTime? savedAt;
  final bool failed;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final text = failed
        ? 'Could not save - will retry'
        : label ??
            (savedAt == null ? 'Not saved yet' : 'Saved ${ago(savedAt!)}');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            failed ? Icons.error_outline : Icons.check_circle,
            size: 15,
            color: failed ? AppColors.warning : AppColors.success,
          ),
          const SizedBox(width: 6),
          Text(
            text,
            style: const TextStyle(fontSize: 12, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}

String ago(DateTime time) {
  final difference = DateTime.now().difference(time);
  if (difference.inSeconds < 45) return 'just now';
  if (difference.inMinutes < 60) {
    return '${difference.inMinutes.clamp(1, 59)} min ago';
  }
  return friendlyTime(time);
}

/// "Today, 9:32 AM", "Yesterday, 6:15 PM" or "Dec 2, 10:20 AM".
String friendlyTime(DateTime time, {DateTime? now}) {
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  final today = DateUtils.dateOnly(now ?? DateTime.now());
  final day = DateUtils.dateOnly(time);
  final hour = time.hour % 12 == 0 ? 12 : time.hour % 12;
  final clock = '$hour:${time.minute.toString().padLeft(2, '0')} '
      '${time.hour < 12 ? 'AM' : 'PM'}';
  final label = day == today
      ? 'Today'
      : day == DateUtils.addDaysToDate(today, -1)
          ? 'Yesterday'
          : '${months[time.month - 1]} ${time.day}';
  return '$label, $clock';
}

void showMessage(BuildContext context, String message) =>
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
