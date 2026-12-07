import 'dart:convert';

import 'package:cryptography/cryptography.dart';
import 'package:flow_keep/flow_keep.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// AES-256-GCM. The key lives in the Android Keystore / iOS Keychain, never
/// next to the database.
class AesGcmCipher implements FlowKeepCipher {
  static const _keyName = 'flow_keep_example_key';
  static const _store = FlutterSecureStorage();
  final AesGcm _algorithm = AesGcm.with256bits();
  Future<SecretKey>? _key;

  Future<SecretKey> _loadKey() async {
    final saved = await _store.read(key: _keyName);
    if (saved != null) return SecretKey(base64Decode(saved));
    final key = await _algorithm.newSecretKey();
    await _store.write(
      key: _keyName,
      value: base64Encode(await key.extractBytes()),
    );
    return key;
  }

  Future<SecretKey> get _secretKey =>
      _key ??= _loadKey().onError((Object error, StackTrace stack) {
        _key = null; // Allow a later retry.
        Error.throwWithStackTrace(error, stack);
      });

  @override
  Future<String> encrypt(String plainText) async {
    final box = await _algorithm.encrypt(
      utf8.encode(plainText),
      secretKey: await _secretKey,
    );
    return base64Encode(box.concatenation());
  }

  @override
  Future<String> decrypt(String cipherText) async {
    final box = SecretBox.fromConcatenation(
      base64Decode(cipherText),
      nonceLength: 12,
      macLength: 16,
    );
    return utf8.decode(
      await _algorithm.decrypt(box, secretKey: await _secretKey),
    );
  }
}
