import 'package:flutter/material.dart';

import '../../app/services.dart';
import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../kyc/kyc_flow_screen.dart' show formatBytes;

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  int? _usage;
  bool _busy = false;

  AppServices get _services => AppScope.of(context);

  @override
  void initState() {
    super.initState();
    _refreshUsage();
  }

  Future<void> _refreshUsage() async {
    final usage = await _services.flowKeep.getStorageUsage();
    if (mounted) setState(() => _usage = usage);
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      await _refreshUsage();
    } catch (_) {
      if (mounted) showMessage(context, 'That change could not be applied');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _update(AppSettings next) => _run(() => _services.updateSettings(next));

  Future<void> _choose(
    String title,
    Map<int, String> options,
    void Function(int) onChosen,
  ) async {
    final value = await showDialog<int>(
      context: context,
      builder: (dialog) => SimpleDialog(
        title: Text(title),
        children: [
          for (final option in options.entries)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialog, option.key),
              child: Text(option.value),
            ),
        ],
      ),
    );
    if (value != null) onChosen(value);
  }

  @override
  Widget build(BuildContext context) {
    final settings = _services.settings;
    String days(int d) => d == 0 ? 'Never' : '$d day${d == 1 ? '' : 's'}';
    String seconds(int s) => '$s second${s == 1 ? '' : 's'}';
    Widget value(String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(text, style: const TextStyle(color: AppColors.muted)),
            const Icon(Icons.chevron_right),
          ],
        );
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AppCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.save_outlined),
                  title: const Text('Auto Save'),
                  subtitle: const Text('Save progress while typing'),
                  value: settings.autoSave,
                  onChanged: (v) => _update(settings.copyWith(autoSave: v)),
                ),
                ListTile(
                  leading: const Icon(Icons.schedule),
                  title: const Text('Save Delay'),
                  trailing: value(seconds(settings.saveDelaySeconds)),
                  onTap: () => _choose(
                      'Save after typing stops for',
                      {
                        for (final s in [1, 5, 15, 30]) s: seconds(s),
                      },
                      (s) => _update(settings.copyWith(saveDelaySeconds: s))),
                ),
                ListTile(
                  leading: const Icon(Icons.timer_outlined),
                  title: const Text('Draft Expiry'),
                  trailing: value(days(settings.expiryDays)),
                  onTap: () => _choose(
                      'Drafts expire after',
                      {
                        for (final d in [1, 7, 30, 0]) d: days(d),
                      },
                      (d) => _update(settings.copyWith(expiryDays: d))),
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.lock_outline),
                  title: const Text('Encryption'),
                  subtitle: const Text('Encrypts saved form data, not files'),
                  value: settings.encryption,
                  onChanged: (v) => _update(settings.copyWith(encryption: v)),
                ),
                ListTile(
                  leading: const Icon(Icons.storage_outlined),
                  title: const Text('Storage Usage'),
                  trailing: Text(_usage == null ? '…' : formatBytes(_usage!)),
                ),
                ListTile(
                  leading: const Icon(Icons.delete_outline),
                  title: const Text('Clear Expired Drafts'),
                  onTap: () => _run(() async {
                    final count = await _services.flowKeep.clearExpired();
                    if (context.mounted) {
                      showMessage(context, 'Removed $count expired draft(s)');
                    }
                  }),
                ),
              ],
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          const Text(
            'Expiry changes apply from the next save of each draft.',
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}
