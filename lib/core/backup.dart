import 'dart:convert';
import 'dart:typed_data';

import 'crypto.dart';
import 'models.dart';

class BackupFormatException implements Exception {
  const BackupFormatException();
}

/// Decrypted backup content.
class BackupContents {
  const BackupContents({required this.entries, required this.settings, required this.created});
  final List<VaultEntry> entries;
  final VaultSettings settings;
  final DateTime created;
}

/// Encrypted, portable backup file (.svbackup).
///
/// Self-contained: protected only by the backup password (Argon2id + AES-256-GCM
/// with a fresh salt and nonce), so it can be restored on any phone. The header
/// reveals nothing about the contents — not even how many items it holds.
class VaultBackup {
  VaultBackup._();

  static const _aad = 'securevault:v1:backup';
  static const maxSize = 20 * 1024 * 1024;

  static Future<Uint8List> create({
    required List<VaultEntry> entries,
    required VaultSettings settings,
    required String password,
  }) async {
    final kdf = KdfParams.generate();
    final key = await VaultCrypto.deriveKey(password, kdf);
    final plain = utf8.encode(jsonEncode({
      'created': DateTime.now().millisecondsSinceEpoch,
      'entries': entries.map((e) => e.toJson()).toList(),
      'settings': settings.toJson(),
    }));
    try {
      final blob = await VaultCrypto.encrypt(key, plain, aad: _aad);
      return utf8.encode(jsonEncode({
        'format': 'securevault-backup',
        'version': 1,
        'kdf': kdf.toJson(),
        'data': blob.toJson(),
      }));
    } finally {
      plain.fillRange(0, plain.length, 0);
      VaultCrypto.wipe(key);
    }
  }

  /// Parses just the header; throws [BackupFormatException] if not a backup.
  static ({KdfParams kdf, EncryptedBlob data}) parse(Uint8List bytes) {
    try {
      if (bytes.length > maxSize) throw const BackupFormatException();
      final j = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      if (j['format'] != 'securevault-backup' || j['version'] != 1) {
        throw const BackupFormatException();
      }
      return (
        kdf: KdfParams.fromJson(j['kdf'] as Map<String, dynamic>),
        data: EncryptedBlob.fromJson(j['data'] as Map<String, dynamic>),
      );
    } on BackupFormatException {
      rethrow;
    } catch (_) {
      throw const BackupFormatException();
    }
  }

  /// Throws [DecryptionFailed] on a wrong password or a tampered file.
  static Future<BackupContents> open(Uint8List bytes, String password) async {
    final h = parse(bytes);
    final key = await VaultCrypto.deriveKey(password, h.kdf);
    try {
      final plain = await VaultCrypto.decrypt(key, h.data, aad: _aad);
      final j = jsonDecode(utf8.decode(plain)) as Map<String, dynamic>;
      plain.fillRange(0, plain.length, 0);
      return BackupContents(
        entries: (j['entries'] as List)
            .map((e) => VaultEntry.fromJson(e as Map<String, dynamic>))
            .toList(),
        settings: VaultSettings.fromJson(j['settings'] as Map<String, dynamic>?),
        created: DateTime.fromMillisecondsSinceEpoch(j['created'] as int),
      );
    } on DecryptionFailed {
      rethrow;
    } on FormatException {
      throw const BackupFormatException();
    } finally {
      VaultCrypto.wipe(key);
    }
  }
}
