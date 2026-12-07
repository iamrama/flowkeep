import 'dart:io';

import '../core/codec.dart';
import '../exceptions/exceptions.dart';
import '../models/models.dart';
import '../storage/storage.dart';

/// Owns the private attachment directory of one namespace. Callers must not run
/// its mutating methods concurrently.
class AttachmentManager {
  AttachmentManager(this.storage, this.root, this.namespace);

  final FlowKeepStorage storage;
  final Directory root;
  final String namespace;

  /// Encodes the namespace so it can never escape [root].
  String get _folder => 'ns_${crc32(namespace).toRadixString(16)}_'
      '${namespace.replaceAll(RegExp(r'[^A-Za-z0-9]'), '_')}';

  File _file(String relativePath) => File('${root.path}/$relativePath');

  Future<FlowAttachment> save(
    String workflowId,
    File source, {
    required String key,
    required DateTime now,
    String? name,
    String? mimeType,
  }) async {
    if (!await source.exists()) {
      throw FlowKeepAttachmentException(
        'Source file does not exist',
        workflowId: workflowId,
      );
    }
    final original = name ?? source.uri.pathSegments.last;
    final dot = original.lastIndexOf('.');
    final extension = dot < 0
        ? ''
        : original.substring(dot).replaceAll(RegExp(r'[^A-Za-z0-9.]'), '');
    final id = newId();
    final relative = '$_folder/$id$extension';
    final target = _file(relative);
    final replaced = (await storage.listAttachments(
      namespace,
      workflowId,
    ))
        .where((a) => a.key == key)
        .toList();
    final StoredAttachment stored;
    try {
      await target.parent.create(recursive: true);
      // Copy under a temporary name so a partial file is never referenced.
      final part = await source.copy('${target.path}.part');
      await part.rename(target.path);
      stored = StoredAttachment(
        id: id,
        workflowId: workflowId,
        key: key,
        name: original,
        relativePath: relative,
        sizeBytes: await target.length(),
        mimeType: mimeType,
        createdAt: now,
      );
      await storage.putAttachment(namespace, stored);
    } catch (error) {
      for (final file in [target, File('${target.path}.part')]) {
        if (await file.exists()) await file.delete();
      }
      if (error is FlowKeepException) rethrow;
      throw FlowKeepAttachmentException(
        'Could not copy the file',
        workflowId: workflowId,
      );
    }
    // The old file goes only after the new one is recorded.
    for (final old in replaced) {
      await delete(old);
    }
    return describe(stored);
  }

  Future<FlowAttachment> describe(StoredAttachment a) async {
    final file = _file(a.relativePath);
    return FlowAttachment(
      id: a.id,
      workflowId: a.workflowId,
      key: a.key,
      name: a.name,
      path: file.path,
      sizeBytes: a.sizeBytes,
      mimeType: a.mimeType,
      createdAt: a.createdAt,
      exists: await file.exists(),
    );
  }

  Future<List<FlowAttachment>> list(String workflowId) async => [
        for (final a in await storage.listAttachments(namespace, workflowId))
          await describe(a),
      ];

  Future<void> delete(StoredAttachment attachment) async {
    await storage.deleteAttachment(namespace, attachment.id);
    await _deleteFile(_file(attachment.relativePath));
  }

  Future<void> deleteFiles(Iterable<StoredAttachment> attachments) async {
    for (final a in attachments) {
      await _deleteFile(_file(a.relativePath));
    }
  }

  /// A failed delete leaves an orphan that [removeOrphans] picks up later.
  Future<void> _deleteFile(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } on FileSystemException {
      // Retried by removeOrphans.
    }
  }

  /// Deletes files that no record references, including interrupted copies.
  Future<int> removeOrphans() async {
    final folder = Directory('${root.path}/$_folder');
    if (!await folder.exists()) return 0;
    final known = {
      for (final a in await storage.listAttachments(namespace))
        a.relativePath.split('/').last,
    };
    var removed = 0;
    await for (final entry in folder.list()) {
      if (entry is File && !known.contains(entry.uri.pathSegments.last)) {
        await _deleteFile(entry);
        removed++;
      }
    }
    return removed;
  }

  Future<int> sizeInBytes() async {
    final folder = Directory('${root.path}/$_folder');
    if (!await folder.exists()) return 0;
    var total = 0;
    await for (final entry in folder.list()) {
      if (entry is File) total += await entry.length();
    }
    return total;
  }
}
