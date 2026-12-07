# FlowKeep

[![pub package](https://img.shields.io/pub/v/flow_keep.svg)](https://pub.dev/packages/flow_keep)
[![License: Apache 2.0](https://img.shields.io/badge/license-Apache%202.0-blue.svg)](https://github.com/iamrama/flowkeep/blob/main/LICENSE)

**Never lose a user's progress.**

FlowKeep (`flow_keep`) saves and restores whole multi-step journeys in Flutter
apps on Android and iOS: the current step, completed steps, form values,
selections, attached files and metadata. It is local-first, needs no backend and
contains no native code of its own.

Website: <https://iamrama.co.in/>

## Screenshots

From the example app on Android.

| Home | Recovery prompt |
|:---:|:---:|
| <img src="https://raw.githubusercontent.com/iamrama/flowkeep/main/doc/screenshots/home.png" width="270" alt="Example app home screen listing KYC and checkout workflows"> | <img src="https://raw.githubusercontent.com/iamrama/flowkeep/main/doc/screenshots/recovery_prompt.png" width="270" alt="Recovery prompt offering to continue a saved KYC application"> |

## Features

- Resume a multi-step journey at the saved step, with its data and files.
- Atomic, revisioned checkpoints in SQLite, plus debounced autosave.
- Interruption detection, expiry and a recovery history.
- Managed attachments and schema migrations.
- Sensitive-key exclusion and optional encryption through your own cipher.
- Works with any state management or navigation. No backend.

It differs from a form-autosave helper by treating the *journey* as the unit:
steps, attachments, schema migration, expiry and a recovery history.

Only data **committed to storage** can be recovered. Changes still waiting in an
autosave delay are lost if the process is killed.

## Installation

```sh
flutter pub add flow_keep
```

Or add it to `pubspec.yaml`:

```yaml
dependencies:
  flow_keep: ^0.1.0
```

## Quick start

```dart
import 'package:flow_keep/flow_keep.dart';
import 'package:flutter/material.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final flowKeep = await FlowKeep.initialize();
  FlowKeepLifecycleObserver(flowKeep).attach();

  final recovery = await flowKeep.findRecoverable('onboarding');
  final workflow = recovery != null && recovery.canResume
      ? await flowKeep.resume(recovery.workflowId)
      : await flowKeep.create(
          type: 'onboarding',
          title: 'Onboarding',
          steps: ['profile', 'preferences', 'review'],
        );

  final checkpoint = await workflow.restore();
  debugPrint('Resume at ${checkpoint.currentStep}');
  runApp(const MaterialApp(home: Scaffold()));
}
```

`FlowKeep` is an ordinary object. Pass it with constructors, `InheritedWidget`,
Provider, Riverpod, Bloc or whatever you use; there is no global instance.
FlowKeep never changes your navigation stack, so Navigator and GoRouter work the
same way: read `currentStep` and open the matching route.

## Workflow creation

```dart
final workflow = await flowKeep.create(
  type: 'kyc', // used for discovery and migrations
  title: 'KYC Application',
  steps: ['personal', 'document', 'selfie', 'review'],
  metadata: {'locale': 'en_IN'},
);
```

Ids are random unless you pass `id`.

## Saving checkpoints

```dart
// Step transition: commit immediately.
await workflow.saveCheckpoint(
  currentStep: 'document',
  completedSteps: {'personal'},
  data: {'name': 'Asha'},
);
```

The future completes only after storage confirms the write. `data` and
`metadata` merge by top-level key; `removeData` deletes keys. Unchanged saves
are skipped. Saves to one workflow run in call order. Pass `expectedRevision`
to detect that something else wrote first.

Autosave while the user types:

```dart
final autosave = workflow.autosave(
  onSaved: (c) => debugPrint('revision ${c.revision}'),
  onError: (e) => debugPrint('$e'), // changes stay pending
);
autosave.update(data: {'name': 'Ash'});
await autosave.flush(); // optional: write now
await autosave.dispose(); // with the screen
```

By default it writes 1 second after typing stops, and at least every 5 seconds.
`FlowKeepLifecycleObserver` flushes on inactivity as a best effort only.

Call `workflow.leave()` when the user exits on purpose. A workflow still open at
the next launch is recorded as `interrupted`.

`workflow.watch()` is a stream of committed checkpoints.

### Custom types

Values must be JSON-compatible. Convert your own types with a `FlowSerializer`:

```dart
class Address {
  Address(this.city);
  final String city;
}

class AddressSerializer implements FlowSerializer<Address> {
  @override
  Map<String, Object?> encode(Address value) => {'city': value.city};
  @override
  Address decode(Map<String, Object?> json) => Address(json['city'] as String);
}

final serializer = AddressSerializer();
final saved = await workflow
    .saveCheckpoint(data: {'address': serializer.encode(Address('Pune'))});
final address = saved.read('address', serializer);
```

## Recovery

```dart
for (final draft in await flowKeep.getRecoverableWorkflows()) {
  if (!draft.canResume) {
    debugPrint('${draft.title}: ${draft.problem}');
    continue;
  }
  final c = draft.checkpoint!;
  debugPrint('${draft.title}: step ${c.stepNumber} of ${c.steps.length}');
}
```

`progress` is the fraction of completed steps; `stepProgress` is the position of
the current step. Finish with `workflow.complete()` or `workflow.discard()`.

## Multiple workflows

Any number can be active, of the same or different types. Use
`FlowKeepConfig(namespace: userId)` to keep users apart.

## Attachments

```dart
final attachment = await workflow.saveAttachment(file, key: 'id_document');
final files = await workflow.getAttachments();
if (!files.first.exists) {
  // Ask the user to attach it again.
}
```

Files are copied into app-private storage only when you call `saveAttachment`.
Saving to the same `key` replaces the file. Do not store `attachment.path`; app
container paths can change, so read it again after a restart. Unreferenced files
are removed by `cleanupOrphanedAttachments()` and `clearExpired()`.

## Schema migration

```dart
flowKeep.registerMigration('kyc', 1, (data) {
  data['fullName'] = data.remove('name'); // version 1 -> 2
  return data;
});
```

Register before resuming. Steps run in order and the result is committed as a
new revision. A missing or failing step, or data from a newer version, throws
`FlowKeepMigrationException` and leaves the stored data as it was. Migrations
change data only, not the list of steps.

## Expiration

Drafts expire 7 days after their last save (`FlowKeepConfig.expiry`; `null`
disables). Expired drafts cannot be resumed. `clearExpired()` deletes them and
their files. Call it yourself, for example at startup; there is no background
job.

## Security

- Keys such as `password`, `token`, `otp`, `cvv` and `cardNumber` are removed at
  any depth before writing (`kDefaultSensitiveKeys`; extend with
  `additionalSensitiveKeys`). Matching is by **key name**. A secret stored under
  another name, or inside free text, is saved.
- Encryption is off by default. Provide a `FlowKeepCipher` and set
  `encrypt: true`. It covers data and metadata. It does **not** cover attachment
  files, titles, step names, ids or history.
- Keep the key in the Keystore or Keychain, never beside the database. The
  example shows AES-256-GCM. If the key is lost, encrypted drafts are unreadable.
- After changing the setting, call `rewriteStoredData()`.
- Without encryption, anyone with access to the app sandbox (rooted or
  jailbroken device, some backups) can read drafts.
- Android and iOS may include app files in device backups. Configure backup
  rules for your app; the example disables Android backup.
- SQLite `secure_delete` is on, but flash storage cannot guarantee erasure.
- Checksums detect damaged rows, not deliberate tampering.
- Completed workflows have their data and files deleted by default.

## Error handling

All errors extend the sealed class `FlowKeepException`, and their text never
includes saved values.

| Exception | Meaning |
|---|---|
| `FlowKeepStorageException` | The write or read failed; nothing was reported saved |
| `FlowKeepNotFoundException` | No such workflow |
| `FlowKeepConflictException` | Duplicate id or stale revision |
| `FlowKeepStateException` | Completed, expired, closed, or missing cipher |
| `FlowKeepSerializationException` | Value is not JSON-compatible |
| `FlowKeepCorruptedDataException` | No readable revision; rows are kept |
| `FlowKeepMigrationException` | Migration missing or failed |
| `FlowKeepAttachmentException` | File could not be copied |

If the newest revision is damaged, the previous valid one is restored and a
`corruptionRecovered` event is recorded.

## API reference

**FlowKeep**: `initialize`, `create`, `resume`, `findRecoverable`,
`getRecoverableWorkflows`, `getRecovery`, `getAttachments`, `deleteWorkflow`,
`clearExpired`, `getRecoveryHistory`, `clearRecoveryHistory`,
`registerMigration`, `updateConfig`, `rewriteStoredData`, `flushPending`,
`cleanupOrphanedAttachments`, `getStorageUsage`, `close`.

**FlowWorkflow**: `saveCheckpoint`, `restore`, `watch`, `autosave`, `leave`,
`complete`, `discard`, `saveAttachment`, `getAttachments`, `removeAttachment`.

**Types**: `FlowKeepConfig`, `FlowCheckpoint`, `FlowRecovery`, `FlowAttachment`,
`FlowRecoveryEvent`, `FlowStatus`, `FlowKeepStorage`, `SqliteFlowKeepStorage`,
`InMemoryFlowKeepStorage`, `FlowKeepCipher`, `FlowSerializer`.

Implement `FlowKeepStorage` to use another database.

## Example application

The [example app](https://github.com/iamrama/flowkeep/tree/main/example) contains a dark KYC journey and a checkout journey, recovery prompt,
drafts, history and settings, all built on the public API. "Use sample"
buttons let you try KYC without a camera or a real document.

```sh
git clone https://github.com/iamrama/flowkeep.git
cd flowkeep/example
flutter run
```

## Testing

```sh
flutter test                         # SDK
cd example && flutter test           # widgets
cd example && flutter test integration_test   # on a device or emulator
```

Process death must be checked by hand:

- **Android:** reach step 3, press Home, then run
  `adb shell am kill com.example.flowkeep_example` and reopen the app.
- **iOS:** reach step 3, go to the home screen, stop the app from Xcode or
  `xcrun simctl terminate booted <bundle-id>`, and reopen.

Expected: "App was closed", then the recovery prompt at step 3.

## Limitations

- Android and iOS only.
- One `FlowKeep` instance per database and namespace. Operations are not
  coordinated across instances or isolates, beyond revision conflict checks.
- JSON encoding runs on the calling isolate; keep large binaries in attachments.
- Attachments are not encrypted.
- The step list of a workflow is fixed when it is created.
- Lifecycle callbacks are not guaranteed by either OS.

## Contributing

Issues and pull requests: <https://github.com/iamrama/flowkeep>. Run
`dart format .`, `flutter analyze` and `flutter test` before sending changes.

## License

Apache 2.0
