import 'dart:convert';
import 'dart:io';

import 'package:flow_keep/flow_keep.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import 'aes_cipher.dart';

/// User-adjustable settings. Draft data itself is owned by FlowKeep.
class AppSettings {
  const AppSettings({
    this.autoSave = true,
    this.saveDelaySeconds = 1,
    this.expiryDays = 7,
    this.encryption = false,
  });

  final bool autoSave;
  final int saveDelaySeconds;

  /// 0 means drafts never expire.
  final int expiryDays;
  final bool encryption;

  AppSettings copyWith({
    bool? autoSave,
    int? saveDelaySeconds,
    int? expiryDays,
    bool? encryption,
  }) =>
      AppSettings(
        autoSave: autoSave ?? this.autoSave,
        saveDelaySeconds: saveDelaySeconds ?? this.saveDelaySeconds,
        expiryDays: expiryDays ?? this.expiryDays,
        encryption: encryption ?? this.encryption,
      );

  Map<String, Object?> toJson() => {
        'autoSave': autoSave,
        'saveDelaySeconds': saveDelaySeconds,
        'expiryDays': expiryDays,
        'encryption': encryption,
      };

  static AppSettings fromJson(Map<String, dynamic> json) => AppSettings(
        autoSave: json['autoSave'] as bool? ?? true,
        saveDelaySeconds: json['saveDelaySeconds'] as int? ?? 1,
        expiryDays: json['expiryDays'] as int? ?? 7,
        encryption: json['encryption'] as bool? ?? false,
      );

  /// Applies these settings on top of an SDK configuration.
  FlowKeepConfig applyTo(FlowKeepConfig config) {
    final delay = Duration(seconds: saveDelaySeconds);
    return config.copyWith(
      autosaveEnabled: autoSave,
      autosaveDebounce: delay,
      autosaveMaxWait:
          saveDelaySeconds < 5 ? const Duration(seconds: 5) : delay,
      expiry: expiryDays == 0 ? null : Duration(days: expiryDays),
      clearExpiry: expiryDays == 0,
      encrypt: encryption,
    );
  }
}

class AppServices {
  AppServices({
    required this.flowKeep,
    this.settings = const AppSettings(),
    this.interrupted,
    this.settingsFile,
  });

  final FlowKeep flowKeep;
  AppSettings settings;

  /// Workflow that was cut off in the previous session, if any.
  final String? interrupted;

  /// Null keeps settings in memory only.
  final File? settingsFile;

  static Future<AppServices> create() async {
    final directory = await getApplicationSupportDirectory();
    final file = File('${directory.path}/example_settings.json');
    var settings = const AppSettings();
    try {
      if (await file.exists()) {
        settings = AppSettings.fromJson(
          jsonDecode(await file.readAsString()) as Map<String, dynamic>,
        );
      }
    } on FormatException {
      // Fall back to defaults.
    }

    // The cipher is always supplied so encrypted rows stay readable after the
    // setting is switched off.
    final config = settings.applyTo(FlowKeepConfig(cipher: AesGcmCipher()));
    final launchedAt = DateTime.now().subtract(const Duration(seconds: 1));
    final flowKeep = await FlowKeep.initialize(config: config);
    registerExampleMigrations(flowKeep);

    String? interrupted;
    for (final event in await flowKeep.getRecoveryHistory(limit: 20)) {
      if (event.type == FlowRecoveryEventType.interrupted &&
          event.timestamp.isAfter(launchedAt)) {
        interrupted = event.workflowId;
        break;
      }
    }
    return AppServices(
      flowKeep: flowKeep,
      settings: settings,
      interrupted: interrupted,
      settingsFile: file,
    );
  }

  Future<void> updateSettings(AppSettings next) async {
    final encryptionChanged = next.encryption != settings.encryption;
    flowKeep.updateConfig(next.applyTo);
    if (encryptionChanged) await flowKeep.rewriteStoredData();
    settings = next;
    await settingsFile?.writeAsString(jsonEncode(next.toJson()), flush: true);
  }
}

/// Add a step here whenever a workflow's data layout changes. For example:
///
/// ```dart
/// flowKeep.registerMigration('kyc', 1, (data) {
///   data['fullName'] = data.remove('name');
///   return data;
/// });
/// ```
void registerExampleMigrations(FlowKeep flowKeep) {}

class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.services, required super.child});

  final AppServices services;

  static AppServices of(BuildContext context) =>
      context.getInheritedWidgetOfExactType<AppScope>()!.services;

  @override
  bool updateShouldNotify(AppScope oldWidget) => services != oldWidget.services;
}
