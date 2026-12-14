import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import 'backup.dart';
import 'crypto.dart';
import 'device_key_store.dart';
import 'models.dart';
import 'platform_bridge.dart';
import 'recovery.dart';
import 'vault_repository.dart';

enum VaultStatus { loading, needsSetup, locked, unlocked }

sealed class UnlockResult {
  const UnlockResult();
}

class UnlockOk extends UnlockResult {
  const UnlockOk();
}

class UnlockWrongPassword extends UnlockResult {
  const UnlockWrongPassword(this.attemptsBeforeDelay);
  final int attemptsBeforeDelay;
}

class UnlockThrottled extends UnlockResult {
  const UnlockThrottled(this.until);
  final DateTime until;
}

class UnlockDeviceFailed extends UnlockResult {
  const UnlockDeviceFailed(this.error);
  final DeviceUnlockError error;
}

/// Steps of resetting a forgotten master password.
enum RecoveryStage {
  /// Nothing verified yet: the phone lock comes first.
  idle,

  /// Phone lock passed; waiting for the security answers.
  questions,

  /// Both factors passed; the user may choose a new master password.
  newPassword,
}

sealed class RecoveryResult {
  const RecoveryResult();
}

class RecoveryOk extends RecoveryResult {
  const RecoveryOk();
}

class RecoveryWrongAnswers extends RecoveryResult {
  const RecoveryWrongAnswers(this.attemptsBeforeDelay);
  final int attemptsBeforeDelay;
}

class RecoveryThrottled extends RecoveryResult {
  const RecoveryThrottled();
}

/// The session ended meanwhile (app left or timed out); start again.
class RecoveryExpired extends RecoveryResult {
  const RecoveryExpired();
}

/// Holds the vault state. Decrypted data only exists in memory while unlocked
/// and is dropped (keys zeroed) on lock.
class VaultController extends ChangeNotifier with WidgetsBindingObserver {
  VaultController(this._repo, this._device);

  final VaultRepository _repo;
  final DeviceKeyStore _device;

  static const idleTimeout = Duration(minutes: 5);

  VaultStatus _status = VaultStatus.loading;
  VaultStatus get status => _status;

  VaultFile? _file;
  Uint8List? _key;
  List<VaultEntry> _entries = const [];
  VaultSettings _settings = const VaultSettings();
  UnlockGuard _guard = const UnlockGuard();
  UnlockGuard _recoveryGuard = const UnlockGuard();

  /// Only set while a password reset is in progress.
  Uint8List? _recoverySecret;
  Uint8List? _recoveredKey;

  bool _deviceAvailable = false;
  bool get deviceAvailable => _deviceAvailable;
  bool get deviceUnlockEnabled => _file?.deviceUnlock ?? false;

  /// True while the app is not in the foreground — UI hides its content.
  bool _obscured = false;
  bool get obscured => _obscured && _status == VaultStatus.unlocked;

  /// Native auth sheets pause the app; don't auto-lock during them.
  bool _authInProgress = false;
  DateTime? _backgroundedAt;
  Timer? _idleTimer;
  Future<void> _saveChain = Future.value();

  List<VaultEntry> get entries => _entries;
  VaultSettings get settings => _settings;
  DateTime? get lockedUntil => _active(_guard);
  DateTime? get recoveryLockedUntil => _active(_recoveryGuard);

  static DateTime? _active(UnlockGuard g) {
    final u = g.lockedUntil;
    return u != null && u.isAfter(DateTime.now()) ? u : null;
  }

  bool get recoveryEnabled => _file?.recovery != null;
  RecoveryStage get recoveryStage => _recoveredKey != null
      ? RecoveryStage.newPassword
      : _recoverySecret != null
          ? RecoveryStage.questions
          : RecoveryStage.idle;

  /// Hidden until the phone lock is passed, so a stranger can't read them.
  List<String> get recoveryQuestionList =>
      _recoverySecret == null ? const [] : _file?.recovery?.questions ?? const [];

  Future<void> init() async {
    WidgetsBinding.instance.addObserver(this);
    _deviceAvailable = await _device.isAvailable();
    _guard = await _repo.readGuard();
    _recoveryGuard = await _repo.readGuard(recovery: true);
    if (await _repo.exists()) {
      _file = await _repo.read();
      _status = VaultStatus.locked;
    } else {
      _status = VaultStatus.needsSetup;
    }
    notifyListeners();
  }

  // ---------------------------------------------------------------- setup

  Future<void> createVault(
    String masterPassword, {
    required bool useDeviceLock,
    BackupContents? restoreFrom,
  }) async {
    final kdf = KdfParams.generate();
    final key = VaultCrypto.newKey();
    final kek = await VaultCrypto.deriveKey(masterPassword, kdf);
    final wrapped = await VaultCrypto.encrypt(kek, key, aad: VaultRepository.aadKey);
    VaultCrypto.wipe(kek);
    _key = key;
    _entries = [...?restoreFrom?.entries];
    _settings = restoreFrom?.settings ?? const VaultSettings();
    _file = VaultFile(
      kdf: kdf,
      wrappedKey: wrapped,
      data: await _encryptPayload(),
      deviceUnlock: false,
    );
    await _repo.write(_file!);
    _setUnlocked();
    if (useDeviceLock && _deviceAvailable) {
      await setDeviceUnlock(true);
    }
  }

  // --------------------------------------------------------------- unlock

  Future<UnlockResult> unlockWithPassword(String password) async {
    final until = lockedUntil;
    if (until != null) return UnlockThrottled(until);
    final file = _file!;
    final kek = await VaultCrypto.deriveKey(password, file.kdf);
    try {
      final key = await VaultCrypto.decrypt(kek, file.wrappedKey, aad: VaultRepository.aadKey);
      await _open(key);
      return const UnlockOk();
    } on DecryptionFailed {
      _guard = _guard.registerFailure(DateTime.now());
      await _repo.writeGuard(_guard);
      notifyListeners();
      final u = lockedUntil;
      if (u != null) return UnlockThrottled(u);
      return UnlockWrongPassword(5 - _guard.failed);
    } finally {
      VaultCrypto.wipe(kek);
    }
  }

  Future<UnlockResult> unlockWithDevice() async {
    if (!deviceUnlockEnabled) {
      return const UnlockDeviceFailed(DeviceUnlockError.unavailable);
    }
    _authInProgress = true;
    try {
      final key = await _device.load();
      await _open(key);
      return const UnlockOk();
    } on DeviceUnlockException catch (e) {
      return UnlockDeviceFailed(e.error);
    } on DecryptionFailed {
      return const UnlockDeviceFailed(DeviceUnlockError.keyInvalidated);
    } finally {
      _authInProgress = false;
    }
  }

  Future<void> _open(Uint8List key) async {
    final plain = await VaultCrypto.decrypt(key, _file!.data, aad: VaultRepository.aadData);
    final j = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
    plain.fillRange(0, plain.length, 0);
    _entries = (j['entries'] as List)
        .map((e) => VaultEntry.fromJson(e as Map<String, dynamic>))
        .toList();
    _settings = VaultSettings.fromJson(j['settings'] as Map<String, dynamic>?);
    _key = key;
    if (_guard.failed > 0) {
      _guard = const UnlockGuard();
      await _repo.writeGuard(_guard);
    }
    if (_recoveryGuard.failed > 0) {
      _recoveryGuard = const UnlockGuard();
      await _repo.writeGuard(_recoveryGuard, recovery: true);
    }
    _setUnlocked();
  }

  void _setUnlocked() {
    _status = VaultStatus.unlocked;
    _obscured = false;
    _resetIdle();
    notifyListeners();
  }

  void lock() {
    cancelRecovery();
    if (_status != VaultStatus.unlocked) return;
    VaultCrypto.wipe(_key);
    _key = null;
    _entries = const [];
    _idleTimer?.cancel();
    if (PlatformBridge.hasPendingClip) PlatformBridge.clearClipboard();
    _status = VaultStatus.locked;
    notifyListeners();
  }

  // -------------------------------------------------------------- entries

  Future<void> saveEntry(VaultEntry entry) async {
    final list = [..._entries];
    final i = list.indexWhere((e) => e.id == entry.id);
    final updated = entry.copyWith(updated: DateTime.now());
    i >= 0 ? list[i] = updated : list.add(updated);
    _entries = list;
    notifyListeners();
    await _persist();
  }

  Future<void> deleteEntry(String id) async {
    _entries = _entries.where((e) => e.id != id).toList();
    notifyListeners();
    await _persist();
  }

  Future<void> toggleFavorite(VaultEntry e) =>
      saveEntry(e.copyWith(favorite: !e.favorite));

  VaultEntry? byId(String? id) {
    for (final e in _entries) {
      if (e.id == id) return e;
    }
    return null;
  }

  // --------------------------------------------------------------- backup

  /// Encrypted backup of every item, protected by [password].
  Future<Uint8List> exportBackup(String password) =>
      VaultBackup.create(entries: _entries, settings: _settings, password: password);

  Future<void> markBackedUp() =>
      updateSettings(_settings.copyWith(lastBackup: DateTime.now()));

  /// Merge keeps the newer copy of items present in both; replace swaps the
  /// whole list. Returns how many items were added and updated.
  Future<({int added, int updated})> importBackup(BackupContents b, {required bool replace}) async {
    if (replace) {
      _entries = [...b.entries];
      notifyListeners();
      await _persist();
      return (added: b.entries.length, updated: 0);
    }
    final byId = {for (final e in _entries) e.id: e};
    var added = 0, updated = 0;
    for (final e in b.entries) {
      final mine = byId[e.id];
      if (mine == null) {
        added++;
        byId[e.id] = e;
      } else if (e.updated.isAfter(mine.updated)) {
        updated++;
        byId[e.id] = e;
      }
    }
    _entries = byId.values.toList();
    notifyListeners();
    await _persist();
    return (added: added, updated: updated);
  }

  // ------------------------------------------------------------- settings

  Future<void> updateSettings(VaultSettings s) async {
    _settings = s;
    notifyListeners();
    await _persist();
  }

  /// Returns false if the old password is wrong.
  Future<bool> changeMasterPassword(String oldPw, String newPw) async {
    final file = _file!;
    final oldKek = await VaultCrypto.deriveKey(oldPw, file.kdf);
    try {
      await VaultCrypto.decrypt(oldKek, file.wrappedKey, aad: VaultRepository.aadKey);
    } on DecryptionFailed {
      return false;
    } finally {
      VaultCrypto.wipe(oldKek);
    }
    await _setMasterPassword(newPw);
    return true;
  }

  Future<void> _setMasterPassword(String newPw) async {
    final current = _key;
    if (current == null) throw StateError('Vault is locked');
    // Own copy: auto-lock zeroes [_key], which must never end up in the wrapper.
    final key = Uint8List.fromList(current);
    try {
      await _wrapKey(key, newPw);
      await _writeFile();
    } finally {
      VaultCrypto.wipe(key);
    }
  }

  Future<void> _wrapKey(Uint8List key, String password) async {
    final kdf = KdfParams.generate();
    final kek = await VaultCrypto.deriveKey(password, kdf);
    try {
      final wrapped = await VaultCrypto.encrypt(kek, key, aad: VaultRepository.aadKey);
      _file!
        ..kdf = kdf
        ..wrappedKey = wrapped;
    } finally {
      VaultCrypto.wipe(kek);
    }
  }

  // ------------------------------------------------------------- recovery

  /// Saves the security questions. Asks for the phone lock.
  /// Throws [DeviceUnlockException] if that check fails.
  Future<void> setUpRecovery(List<String> questions, List<String> answers) async {
    final key = Uint8List.fromList(_key!);
    final secret = VaultCrypto.randomBytes(32);
    try {
      final data = await RecoveryData.create(
        questions: questions,
        answers: answers,
        deviceSecret: secret,
        vaultKey: key,
      );
      _authInProgress = true;
      try {
        await _device.store(secret, slot: DeviceSlot.recovery);
      } on DeviceUnlockException catch (e) {
        if (e.error != DeviceUnlockError.keyInvalidated) rethrow;
        // Left over from a phone lock that was since removed: start clean.
        await _device.remove(slot: DeviceSlot.recovery);
        await _device.store(secret, slot: DeviceSlot.recovery);
      } finally {
        _authInProgress = false;
      }
      _file!.recovery = data;
      await _writeFile();
      notifyListeners();
    } finally {
      VaultCrypto.wipe(key);
      VaultCrypto.wipe(secret);
    }
  }

  Future<void> removeRecovery() async {
    _file!.recovery = null;
    await _writeFile();
    await _device.remove(slot: DeviceSlot.recovery);
    notifyListeners();
  }

  /// Step 1: phone lock. Throws [DeviceUnlockException] if it fails.
  Future<void> startRecovery() async {
    cancelRecovery();
    _authInProgress = true;
    try {
      _recoverySecret = await _device.load(slot: DeviceSlot.recovery);
    } finally {
      _authInProgress = false;
    }
    _resetIdle();
    notifyListeners();
  }

  /// Step 2: security answers, in the order of [recoveryQuestionList].
  Future<RecoveryResult> answerRecovery(List<String> answers) async {
    if (recoveryLockedUntil != null) return const RecoveryThrottled();
    final session = _recoverySecret;
    final recovery = _file?.recovery;
    if (session == null || recovery == null) return const RecoveryExpired();
    final secret = Uint8List.fromList(session);
    try {
      final key = await recovery.open(answers, secret);
      if (!identical(session, _recoverySecret)) {
        VaultCrypto.wipe(key);
        return const RecoveryExpired();
      }
      _recoveredKey = key;
      notifyListeners();
      return const RecoveryOk();
    } on DecryptionFailed {
      _recoveryGuard =
          _recoveryGuard.registerFailure(DateTime.now(), tries: UnlockGuard.recoveryTries);
      await _repo.writeGuard(_recoveryGuard, recovery: true);
      notifyListeners();
      if (recoveryLockedUntil != null) return const RecoveryThrottled();
      return RecoveryWrongAnswers(UnlockGuard.recoveryTries - _recoveryGuard.failed);
    } finally {
      VaultCrypto.wipe(secret);
    }
  }

  /// Step 3: replaces the master password and opens the vault.
  Future<RecoveryResult> finishRecovery(String newPassword) async {
    final session = _recoveredKey;
    if (session == null) return const RecoveryExpired();
    final key = Uint8List.fromList(session);
    await _wrapKey(key, newPassword);
    await _writeFile();
    if (!identical(session, _recoveredKey)) {
      // App was left meanwhile. The new password is saved, but stay locked.
      VaultCrypto.wipe(key);
      return const RecoveryOk();
    }
    cancelRecovery();
    if (_status == VaultStatus.unlocked) {
      VaultCrypto.wipe(key);
      _resetIdle();
    } else {
      await _open(key);
    }
    return const RecoveryOk();
  }

  /// Forgets any half-finished reset and wipes its keys.
  void cancelRecovery() {
    if (_recoverySecret == null && _recoveredKey == null) return;
    VaultCrypto.wipe(_recoverySecret);
    VaultCrypto.wipe(_recoveredKey);
    _recoverySecret = null;
    _recoveredKey = null;
    notifyListeners();
  }

  /// Throws [DeviceUnlockException] if the phone lock check fails.
  Future<void> setDeviceUnlock(bool enabled) async {
    final file = _file!;
    _authInProgress = true;
    try {
      await _device.remove();
      if (enabled) await _device.store(_key!);
    } on DeviceUnlockException {
      // Any old hardware key is gone now, so the flag must reflect that.
      file.deviceUnlock = false;
      await _persist();
      notifyListeners();
      rethrow;
    } finally {
      _authInProgress = false;
    }
    file.deviceUnlock = enabled;
    await _persist();
    notifyListeners();
  }

  Future<void> eraseVault() async {
    lock();
    await _device.remove();
    await _device.remove(slot: DeviceSlot.recovery);
    await _repo.erase();
    _file = null;
    _guard = const UnlockGuard();
    _recoveryGuard = const UnlockGuard();
    _status = VaultStatus.needsSetup;
    notifyListeners();
  }

  // ---------------------------------------------------------- persistence

  Future<EncryptedBlob> _encryptPayload() {
    final payload = utf8.encode(jsonEncode({
      'entries': _entries.map((e) => e.toJson()).toList(),
      'settings': _settings.toJson(),
    }));
    return VaultCrypto.encrypt(_key!, payload, aad: VaultRepository.aadData)
        .whenComplete(() => payload.fillRange(0, payload.length, 0));
  }

  /// Saves are serialized so concurrent edits can't interleave writes.
  Future<void> _persist() {
    final done = _saveChain.then((_) async {
      if (_key == null || _file == null) return;
      _file!.data = await _encryptPayload();
      await _repo.write(_file!);
    });
    // One failed save must not block the ones after it.
    _saveChain = done.catchError((_) {});
    return done;
  }

  /// Saves header changes (password, recovery) without touching the entries.
  Future<void> _writeFile() {
    final done = _saveChain.then((_) async {
      if (_file != null) await _repo.write(_file!);
    });
    _saveChain = done.catchError((_) {});
    return done;
  }

  // ------------------------------------------------------------ auto-lock

  /// Called on every touch while unlocked.
  void userActivity() {
    if (_status == VaultStatus.unlocked || recoveryStage != RecoveryStage.idle) _resetIdle();
  }

  void _resetIdle() {
    _idleTimer?.cancel();
    _idleTimer = Timer(idleTimeout, lock);
  }

  /// Wraps calls that open native screens (e.g. system auth) so leaving the
  /// app for them doesn't trigger auto-lock.
  Future<T> withExternalActivity<T>(Future<T> Function() fn) async {
    _authInProgress = true;
    try {
      return await fn();
    } finally {
      _authInProgress = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        final since = _backgroundedAt;
        _backgroundedAt = null;
        if (since != null &&
            DateTime.now().difference(since).inSeconds >= _settings.autoLockSeconds) {
          lock();
        }
        _obscured = false;
        notifyListeners();
      case AppLifecycleState.inactive:
        if (!_authInProgress) {
          _obscured = true;
          notifyListeners();
        }
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        if (_authInProgress) return;
        cancelRecovery();
        _obscured = true;
        _backgroundedAt ??= DateTime.now();
        if (_settings.autoLockSeconds == 0) lock();
        notifyListeners();
      case AppLifecycleState.detached:
        lock();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _idleTimer?.cancel();
    super.dispose();
  }
}

/// Makes the controller available to the widget tree without extra packages.
class VaultScope extends InheritedNotifier<VaultController> {
  const VaultScope({super.key, required VaultController controller, required super.child})
      : super(notifier: controller);

  static VaultController of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<VaultScope>()!.notifier!;

  static VaultController read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<VaultScope>()!.notifier!;
}
