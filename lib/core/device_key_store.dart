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

/// Keeps a copy of the vault key inside the phone's secure hardware
/// (Android Keystore / iOS Keychain). The hardware only releases it after the
/// user passes the phone's own lock: fingerprint, face, PIN, pattern or password.
class DeviceKeyStore {
  static const _name = 'securevault_key_v1';

  static const _prompt = PromptInfo(
    androidPromptInfo: AndroidPromptInfo(
      title: 'Unlock SecureVault',
      subtitle: 'Use your phone lock',
      negativeButton: 'Cancel',
      confirmationRequired: false,
    ),
    iosPromptInfo: IosPromptInfo(
      saveTitle: 'Enable phone-lock unlock for SecureVault',
      accessTitle: 'Unlock SecureVault',
    ),
  );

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

  Future<BiometricStorageFile> _file() => BiometricStorage().getStorage(
        _name,
        options: StorageFileInitOptions(
          // Key usable only for 5 s right after a successful phone-lock check.
          authenticationValidityDurationSeconds: 5,
          androidBiometricOnly: false,
          darwinBiometricOnly: false,
        ),
        promptInfo: _prompt,
      );

  Future<void> store(Uint8List key) => _guard(() async {
        await (await _file()).write(base64Encode(key));
      });

  Future<Uint8List> load() => _guard(() async {
        final v = await (await _file()).read();
        if (v == null) throw const DeviceUnlockException(DeviceUnlockError.keyInvalidated);
        return base64Decode(v);
      });

  Future<void> remove() async {
    try {
      await (await _file()).delete();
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
