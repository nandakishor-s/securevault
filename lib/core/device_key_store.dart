import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:biometric_storage/biometric_storage.dart';

import 'platform_bridge.dart';

enum DeviceUnlockError { cancelled, keyInvalidated, unavailable, failed }

class DeviceUnlockException implements Exception {
  const DeviceUnlockException(this.error);
  final DeviceUnlockError error;
}

/// What is being kept in secure hardware. Each slot has its own hardware key.
enum DeviceSlot {
  /// Copy of the vault key, for phone-lock unlock.
  vaultKey('securevault_key_v1', 'Unlock SecureVault', 'Use your phone lock'),

  /// Random half of the recovery key; useless without the security answers.
  recovery('securevault_recovery_v1', 'Confirm it\'s you', 'Account recovery needs your phone lock');

  const DeviceSlot(this.storageName, this.title, this.subtitle);
  final String storageName;
  final String title;
  final String subtitle;

  PromptInfo get prompt => PromptInfo(
        androidPromptInfo: AndroidPromptInfo(
          title: title,
          subtitle: subtitle,
          negativeButton: 'Cancel',
          confirmationRequired: false,
        ),
        iosPromptInfo: IosPromptInfo(saveTitle: title, accessTitle: title),
      );
}

/// Keeps secrets (a copy of the vault key, the recovery secret) inside the phone's secure hardware
/// (Android Keystore / iOS Keychain). The hardware only releases it after the
/// user passes the phone's own lock: fingerprint, face, PIN, pattern or password.
class DeviceKeyStore {
  Future<bool> isAvailable() async {
    if (!(Platform.isAndroid || Platform.isIOS)) return false;
    try {
      final lock = await PlatformBridge.deviceLockStatus();
      if (!lock.secure) return false;
      final r = await BiometricStorage().canAuthenticate();
      if (r == CanAuthenticateResponse.success) return true;
      // Phone has a PIN/pattern but no fingerprint: still fine where the
      // keystore accepts the device credential.
      return r == CanAuthenticateResponse.errorNoBiometricEnrolled && lock.credentialAllowed;
    } catch (_) {
      return false;
    }
  }

  Future<BiometricStorageFile> _file(DeviceSlot slot) => BiometricStorage().getStorage(
        slot.storageName,
        options: StorageFileInitOptions(
          // Key usable only for 5 s right after a successful phone-lock check.
          authenticationValidityDurationSeconds: 5,
          androidBiometricOnly: false,
          darwinBiometricOnly: false,
        ),
        promptInfo: slot.prompt,
      );

  Future<void> store(Uint8List key, {DeviceSlot slot = DeviceSlot.vaultKey}) => _guard(() async {
        await (await _file(slot)).write(base64Encode(key));
      });

  Future<Uint8List> load({DeviceSlot slot = DeviceSlot.vaultKey}) => _guard(() async {
        final v = await (await _file(slot)).read();
        if (v == null) throw const DeviceUnlockException(DeviceUnlockError.keyInvalidated);
        return base64Decode(v);
      });

  Future<void> remove({DeviceSlot slot = DeviceSlot.vaultKey}) async {
    try {
      await (await _file(slot)).delete();
    } catch (_) {/* already gone */}
  }

  Future<T> _guard<T>(Future<T> Function() fn) async {
    try {
      return await fn();
    } on DeviceUnlockException {
      rethrow;
    } on AuthException catch (e) {
      if (e.code == AuthExceptionCode.userCanceled ||
          e.code == AuthExceptionCode.canceled ||
          e.code == AuthExceptionCode.timeout) {
        throw const DeviceUnlockException(DeviceUnlockError.cancelled);
      }
      if (e.message.contains('invalidated')) {
        throw const DeviceUnlockException(DeviceUnlockError.keyInvalidated);
      }
      throw const DeviceUnlockException(DeviceUnlockError.failed);
    } catch (e) {
      final s = e.toString();
      if (s.contains('KeyPermanentlyInvalidated') || s.contains('invalidated')) {
        throw const DeviceUnlockException(DeviceUnlockError.keyInvalidated);
      }
      throw const DeviceUnlockException(DeviceUnlockError.failed);
    }
  }
}
