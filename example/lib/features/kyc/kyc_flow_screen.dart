import 'dart:io';

import 'package:flow_keep/flow_keep.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../../app/flow_controller.dart';
import '../../app/theme.dart';
import '../../app/widgets.dart';
import '../../app/workflows.dart';
import '../completion/completion_screen.dart';
import 'sample_image.dart';

const _documentKey = 'id_document';
const _selfieKey = 'selfie';

/// The four KYC steps. Everything shown here is read back from FlowKeep.
class KycFlowScreen extends StatefulWidget {
  const KycFlowScreen({
    super.key,
    required this.workflow,
    required this.initial,
    this.restored = false,
  });

  final FlowWorkflow workflow;
  final FlowCheckpoint initial;
  final bool restored;

  @override
  State<KycFlowScreen> createState() => _KycFlowScreenState();
}

class _KycFlowScreenState extends State<KycFlowScreen>
    with FlowStepsMixin<KycFlowScreen> {
  @override
  FlowWorkflow get workflow => widget.workflow;
  @override
  FlowCheckpoint get initialCheckpoint => widget.initial;

  final _form = GlobalKey<FormState>();
  late final _name = _controller('name');
  late final _mobile = _controller('mobile');
  late final _email = _controller('email');
  Map<String, FlowAttachment> _files = {};

  TextEditingController _controller(String key) =>
      TextEditingController(text: widget.initial.data[key] as String? ?? '');

  Map<String, Object?> get _personal => {
        'name': _name.text,
        'mobile': _mobile.text,
        'email': _email.text,
      };

  @override
  void initState() {
    super.initState();
    _loadFiles().then((_) => _recoverLostPick());
  }

  @override
  void dispose() {
    _name.dispose();
    _mobile.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _loadFiles() async {
    final list = await workflow.getAttachments();
    if (mounted) setState(() => _files = {for (final a in list) a.key: a});
  }

  /// Android may destroy the activity while the camera is open.
  Future<void> _recoverLostPick() async {
    final slot = widget.initial.metadata['pendingPick'];
    if (slot is! String || !Platform.isAndroid) return;
    final lost = await ImagePicker().retrieveLostData();
    final file = lost.file;
    if (file != null) await _store(slot, File(file.path), file.name);
  }

  Future<void> _store(String slot, File file, String name) async {
    await workflow.saveAttachment(file, key: slot, name: name);
    await workflow.saveCheckpoint(metadata: {'pendingPick': null});
    await _loadFiles();
    if (mounted) setState(() => savedAt = DateTime.now());
  }

  Future<void> _pick(String slot, ImageSource source) => guarded(() async {
        // Committed first, so a kill during the picker can be recovered.
        await workflow.saveCheckpoint(metadata: {'pendingPick': slot});
        try {
          final picked = await ImagePicker().pickImage(
            source: source,
            maxWidth: 1600,
            imageQuality: 85,
            preferredCameraDevice: CameraDevice.front,
          );
          if (picked != null) {
            await _store(slot, File(picked.path), picked.name);
          }
        } on PlatformException {
          if (mounted) {
            showMessage(
              context,
              'Camera or photos unavailable. Use the sample instead.',
            );
          }
        }
      });

  Future<void> _useSample(String slot) => guarded(() async {
        final file = await createSampleImage(selfie: slot == _selfieKey);
        await _store(slot, file, file.uri.pathSegments.last);
      });

  Future<void> _remove(FlowAttachment attachment) => guarded(() async {
        await workflow.removeAttachment(attachment.id);
        await _loadFiles();
      });

  bool _hasFile(String slot) => _files[slot]?.exists ?? false;

  Future<void> _continue() => guarded(() async {
        if (step == 'personal' && !_form.currentState!.validate()) return;
        if (step == 'document' && !_hasFile(_documentKey)) {
          showMessage(context, 'Add an identity document to continue');
          return;
        }
        if (step == 'selfie' && !_hasFile(_selfieKey)) {
          showMessage(context, 'Add a selfie to continue');
          return;
        }
        await goTo(
          workflow.steps[stepIndex + 1],
          completeCurrent: true,
          data: step == 'personal' ? _personal : null,
        );
      });

  Future<void> _submit() => guarded(() async {
        // Files can vanish between steps; never submit without them.
        await _loadFiles();
        if (!_hasFile(_documentKey) || !_hasFile(_selfieKey)) {
          if (mounted) {
            showMessage(context, 'A file is missing. Please add it again.');
          }
          return;
        }
        // A real app would upload here, before completing.
        await workflow.complete();
        if (!mounted) return;
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(
            builder: (_) => const CompletionScreen(
              title: 'Application submitted',
              message: 'Demo only: nothing was sent anywhere. The saved draft '
                  'and its files have been deleted from this device.',
            ),
          ),
        );
      });

  @override
  Widget build(BuildContext context) {
    final ids = workflow.steps;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) back();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: back),
          title: const Text('KYC Application'),
          actions: [
            IconButton(
              tooltip: 'Save and exit',
              icon: const Icon(Icons.close),
              onPressed: exitFlow,
            ),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              StepHeader(
                labels: [for (final s in kycWorkflow.steps.values) s.$1],
                current: stepIndex,
                completed: {for (final s in completed) ids.indexOf(s)},
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(
                      kycWorkflow.stepTitle(step),
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (widget.restored &&
                        step == initialCheckpoint.currentStep)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 12),
                        child: Text(
                          'Your previous progress has been restored.',
                          style: TextStyle(color: AppColors.accent),
                        ),
                      ),
                    ...switch (step) {
                      'personal' => [_personalStep()],
                      'document' => _documentStep(),
                      'selfie' => _selfieStep(),
                      _ => _reviewStep(),
                    },
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                child: Column(
                  children: [
                    SaveStatus(savedAt: savedAt, failed: saveFailed),
                    if (step == 'review')
                      FilledButton.icon(
                        icon: const Icon(Icons.check),
                        label: const Text('Submit Application'),
                        onPressed: busy ? null : _submit,
                      )
                    else
                      FilledButton(
                        onPressed: busy ? null : _continue,
                        child: const Text('Save & Continue'),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _personalStep() {
    Widget field(
      String key,
      TextEditingController controller,
      String label,
      IconData icon,
      String? Function(String) validate, [
      TextInputType? keyboard,
    ]) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 14),
          child: TextFormField(
            key: ValueKey(key),
            controller: controller,
            keyboardType: keyboard,
            decoration:
                InputDecoration(labelText: label, prefixIcon: Icon(icon)),
            onChanged: (value) => autosave.update(data: {key: value}),
            validator: (value) => validate(value?.trim() ?? ''),
          ),
        );
    return Form(
      key: _form,
      child: Column(
        children: [
          field(
            'name',
            _name,
            'Full Name',
            Icons.person_outline,
            (v) => v.isEmpty ? 'Enter your name' : null,
          ),
          field(
            'mobile',
            _mobile,
            'Mobile Number',
            Icons.phone_outlined,
            (v) => v.length < 8 ? 'Enter a valid number' : null,
            TextInputType.phone,
          ),
          field(
            'email',
            _email,
            'Email',
            Icons.mail_outline,
            (v) => v.contains('@') ? null : 'Enter a valid email',
            TextInputType.emailAddress,
          ),
        ],
      ),
    );
  }

  Widget _preview(String slot, IconData icon, {double height = 190}) {
    final file = _files[slot];
    final missing = file != null && !file.exists;
    return Container(
      height: height,
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: file != null && file.exists
          ? Image.file(
              File(file.path),
              fit: BoxFit.cover,
              errorBuilder: (context, error, stack) =>
                  const Icon(Icons.broken_image_outlined, size: 56),
            )
          : Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  missing ? Icons.warning_amber : icon,
                  size: 56,
                  color: AppColors.muted,
                ),
                if (missing) const Text('The saved file is missing'),
              ],
            ),
    );
  }

  List<Widget> _documentStep() {
    final file = _files[_documentKey];
    return [
      const Text(
        'Upload a valid identity document.',
        style: TextStyle(color: AppColors.muted),
      ),
      const SizedBox(height: 12),
      _preview(_documentKey, Icons.badge_outlined),
      if (file != null)
        ListTile(
          leading: const Icon(Icons.insert_drive_file_outlined),
          title: Text(file.name, overflow: TextOverflow.ellipsis),
          subtitle: Text(formatBytes(file.sizeBytes)),
          trailing: IconButton(
            tooltip: 'Remove',
            icon: const Icon(Icons.close),
            onPressed: () => _remove(file),
          ),
        ),
      const SizedBox(height: 8),
      OutlinedButton.icon(
        icon: const Icon(Icons.cloud_upload_outlined),
        label: Text(file == null ? 'Choose Document' : 'Change Document'),
        onPressed: () => _pick(_documentKey, ImageSource.gallery),
      ),
      TextButton(
        onPressed: () => _useSample(_documentKey),
        child: const Text('Use sample document'),
      ),
    ];
  }

  List<Widget> _selfieStep() => [
        const Text(
          'Take a clear selfie for verification.',
          style: TextStyle(color: AppColors.muted),
        ),
        const SizedBox(height: 12),
        _preview(_selfieKey, Icons.face_outlined, height: 280),
        const SizedBox(height: 8),
        TextButton.icon(
          icon: Icon(
            _files[_selfieKey] == null ? Icons.photo_camera : Icons.refresh,
          ),
          label: Text(_files[_selfieKey] == null ? 'Take Selfie' : 'Retake'),
          onPressed: () => _pick(_selfieKey, ImageSource.camera),
        ),
        TextButton(
          onPressed: () => _useSample(_selfieKey),
          child: const Text('Use sample selfie'),
        ),
      ];

  List<Widget> _reviewStep() {
    Widget row(String title, String value, IconData icon, String target) =>
        AppCard(
          child: Row(
            children: [
              Icon(icon),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      value,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                onPressed: () => guarded(() => goTo(target)),
                child: const Text('Edit'),
              ),
            ],
          ),
        );
    return [
      const Text(
        'Verify your details before submission.',
        style: TextStyle(color: AppColors.muted),
      ),
      const SizedBox(height: 12),
      row(
        'Personal Details',
        '${_name.text} • ${_mobile.text}',
        Icons.person_outline,
        'personal',
      ),
      row(
        'ID Proof',
        _hasFile(_documentKey) ? _files[_documentKey]!.name : 'Missing',
        Icons.badge_outlined,
        'document',
      ),
      row(
        'Selfie',
        _hasFile(_selfieKey) ? 'Captured' : 'Missing',
        Icons.face_outlined,
        'selfie',
      ),
    ];
  }
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
