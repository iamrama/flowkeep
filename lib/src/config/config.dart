/// Optional encryption of saved data and metadata.
///
/// FlowKeep ships no cipher and never stores keys. Implement this with a vetted
/// library and keep the key in the Android Keystore or iOS Keychain.
abstract interface class FlowKeepCipher {
  /// Returns a text-safe (for example base64) ciphertext.
  Future<String> encrypt(String plainText);
  Future<String> decrypt(String cipherText);
}

/// Key names that are never persisted. Compared ignoring case, `_` and `-`.
const Set<String> kDefaultSensitiveKeys = {
  'password',
  'passcode',
  'pin',
  'otp',
  'cvv',
  'cvc',
  'cardnumber',
  'cardexpiry',
  'securitycode',
  'token',
  'accesstoken',
  'refreshtoken',
  'idtoken',
  'authtoken',
  'secret',
  'clientsecret',
  'apikey',
};

final class FlowKeepConfig {
  const FlowKeepConfig({
    this.namespace = 'default',
    this.expiry = const Duration(days: 7),
    this.historyLimit = 5,
    this.eventLimit = 200,
    this.autosaveDebounce = const Duration(seconds: 1),
    this.autosaveMaxWait = const Duration(seconds: 5),
    this.autosaveEnabled = true,
    this.additionalSensitiveKeys = const {},
    this.persistSensitiveKeys = const {},
    this.cipher,
    this.encrypt = false,
    this.purgeDataOnComplete = true,
  })  : assert(historyLimit >= 1),
        assert(eventLimit >= 1),
        assert(!encrypt || cipher != null, 'encrypt requires a cipher');

  /// Separates users or tenants sharing one database.
  final String namespace;

  /// Time after the last save before a draft expires. Null keeps it forever.
  final Duration? expiry;

  /// Revisions kept per workflow, including the current one.
  final int historyLimit;
  final int eventLimit;

  /// Quiet period before an autosave is written.
  final Duration autosaveDebounce;

  /// Longest an autosave waits while changes keep arriving.
  final Duration autosaveMaxWait;

  /// When false, autosave only writes on an explicit or lifecycle flush.
  final bool autosaveEnabled;

  final Set<String> additionalSensitiveKeys;

  /// Defaults from [kDefaultSensitiveKeys] you deliberately want to keep.
  final Set<String> persistSensitiveKeys;

  /// Needed to read encrypted rows, even after [encrypt] is turned off.
  final FlowKeepCipher? cipher;

  /// Encrypt new writes.
  final bool encrypt;

  /// Delete data and attachments once a workflow is completed.
  final bool purgeDataOnComplete;

  FlowKeepConfig copyWith({
    Duration? expiry,
    bool clearExpiry = false,
    Duration? autosaveDebounce,
    Duration? autosaveMaxWait,
    bool? autosaveEnabled,
    bool? encrypt,
  }) =>
      FlowKeepConfig(
        namespace: namespace,
        expiry: clearExpiry ? null : (expiry ?? this.expiry),
        historyLimit: historyLimit,
        eventLimit: eventLimit,
        autosaveDebounce: autosaveDebounce ?? this.autosaveDebounce,
        autosaveMaxWait: autosaveMaxWait ?? this.autosaveMaxWait,
        autosaveEnabled: autosaveEnabled ?? this.autosaveEnabled,
        additionalSensitiveKeys: additionalSensitiveKeys,
        persistSensitiveKeys: persistSensitiveKeys,
        cipher: cipher,
        encrypt: encrypt ?? this.encrypt,
        purgeDataOnComplete: purgeDataOnComplete,
      );
}
