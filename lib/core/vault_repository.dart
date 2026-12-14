import 'dart:convert';
import 'dart:io';

import 'crypto.dart';
import 'recovery.dart';

/// The on-disk vault. Everything sensitive is inside [data] (AES-256-GCM);
/// the data key itself is only stored wrapped by the master-password key.
class VaultFile {
  VaultFile({
    required this.kdf,
    required this.wrappedKey,
    required this.data,
    required this.deviceUnlock,
    this.recovery,
  });

  factory VaultFile.fromJson(Map<String, dynamic> j) {
    if (j['format'] != 'securevault' || j['version'] != 1) {
      throw const FormatException('Unsupported vault file');
    }
    return VaultFile(
      kdf: KdfParams.fromJson(j['kdf'] as Map<String, dynamic>),
      wrappedKey: EncryptedBlob.fromJson(j['key'] as Map<String, dynamic>),
      data: EncryptedBlob.fromJson(j['data'] as Map<String, dynamic>),
      deviceUnlock: j['device'] as bool? ?? false,
      recovery: j['recovery'] == null
          ? null
          : RecoveryData.fromJson(j['recovery'] as Map<String, dynamic>),
    );
  }

  KdfParams kdf;
  EncryptedBlob wrappedKey;
  EncryptedBlob data;
  bool deviceUnlock;

  /// Null until the user sets up security questions.
  RecoveryData? recovery;

  Map<String, dynamic> toJson() => {
        'format': 'securevault',
        'version': 1,
        'kdf': kdf.toJson(),
        'key': wrappedKey.toJson(),
        'data': data.toJson(),
        'device': deviceUnlock,
        if (recovery != null) 'recovery': recovery!.toJson(),
      };
}

/// Failed-attempt counter used to slow down guessing.
class UnlockGuard {
  const UnlockGuard({this.failed = 0, this.lockedUntil});
  final int failed;
  final DateTime? lockedUntil;

  /// Wrong master passwords allowed before delays start.
  static const passwordTries = 5;

  /// Security answers are easier to guess, so fewer tries.
  static const recoveryTries = 3;

  /// After [tries] failures: 30 s doubling each time, capped at 1 hour.
  UnlockGuard registerFailure(DateTime now, {int tries = passwordTries}) {
    final f = failed + 1;
    if (f < tries) return UnlockGuard(failed: f);
    final secs = (30 * (1 << (f - tries).clamp(0, 7))).clamp(30, 3600);
    return UnlockGuard(failed: f, lockedUntil: now.add(Duration(seconds: secs)));
  }
}

class VaultRepository {
  VaultRepository(this.dir);

  final Directory dir;

  static const aadKey = 'securevault:v1:key';
  static const aadData = 'securevault:v1:data';

  File get _vault => File('${dir.path}/vault.svault');
  File get _guard => File('${dir.path}/guard.json');
  File get _recoveryGuard => File('${dir.path}/recovery_guard.json');

  Future<bool> exists() => _vault.exists();

  Future<VaultFile> read() async =>
      VaultFile.fromJson(jsonDecode(await _vault.readAsString()) as Map<String, dynamic>);

  /// Atomic write: a crash mid-save can never leave a half-written vault.
  Future<void> write(VaultFile file) async {
    final tmp = File('${_vault.path}.tmp');
    await tmp.writeAsString(jsonEncode(file.toJson()), flush: true);
    await tmp.rename(_vault.path);
  }

  Future<UnlockGuard> readGuard({bool recovery = false}) async {
    try {
      final j = jsonDecode(await (recovery ? _recoveryGuard : _guard).readAsString()) as Map<String, dynamic>;
      final until = j['until'] as int?;
      return UnlockGuard(
        failed: j['failed'] as int? ?? 0,
        lockedUntil: until == null ? null : DateTime.fromMillisecondsSinceEpoch(until),
      );
    } catch (_) {
      return const UnlockGuard();
    }
  }

  Future<void> writeGuard(UnlockGuard g, {bool recovery = false}) =>
      (recovery ? _recoveryGuard : _guard).writeAsString(
        jsonEncode({'failed': g.failed, 'until': g.lockedUntil?.millisecondsSinceEpoch}),
        flush: true,
      );

  Future<void> erase() async {
    for (final f in [_vault, _guard, _recoveryGuard, File('${_vault.path}.tmp')]) {
      if (await f.exists()) {
        // Overwrite before deleting (best effort on flash storage).
        final len = await f.length();
        await f.writeAsBytes(List.filled(len, 0), flush: true);
        await f.delete();
      }
    }
  }
}
