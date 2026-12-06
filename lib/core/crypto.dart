import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Thrown when a key is wrong or encrypted data was tampered with.
class DecryptionFailed implements Exception {
  const DecryptionFailed();
  @override
  String toString() => 'DecryptionFailed';
}

/// Argon2id parameters, stored next to the vault so they can be raised later.
class KdfParams {
  KdfParams({
    required this.memoryKiB,
    required this.iterations,
    required this.parallelism,
    required this.salt,
  });

  /// OWASP-aligned defaults, tuned to stay around a second on mid-range phones.
  factory KdfParams.generate() => KdfParams(
        memoryKiB: 32768,
        iterations: 2,
        parallelism: 1,
        salt: VaultCrypto.randomBytes(16),
      );

  factory KdfParams.fromJson(Map<String, dynamic> j) {
    if (j['alg'] != 'argon2id') throw const FormatException('Unknown KDF');
    return KdfParams(
      memoryKiB: j['m'] as int,
      iterations: j['t'] as int,
      parallelism: j['p'] as int,
      salt: base64Decode(j['salt'] as String),
    );
  }

  final int memoryKiB;
  final int iterations;
  final int parallelism;
  final Uint8List salt;

  Map<String, dynamic> toJson() => {
        'alg': 'argon2id',
        'm': memoryKiB,
        't': iterations,
        'p': parallelism,
        'salt': base64Encode(salt),
      };
}

/// AES-256-GCM output: nonce + ciphertext + 128-bit authentication tag.
class EncryptedBlob {
  EncryptedBlob(this.nonce, this.cipherText, this.mac);

  factory EncryptedBlob.fromJson(Map<String, dynamic> j) => EncryptedBlob(
        base64Decode(j['n'] as String),
        base64Decode(j['c'] as String),
        base64Decode(j['t'] as String),
      );

  final Uint8List nonce;
  final Uint8List cipherText;
  final Uint8List mac;

  Map<String, dynamic> toJson() => {
        'n': base64Encode(nonce),
        'c': base64Encode(cipherText),
        't': base64Encode(mac),
      };
}

class VaultCrypto {
  VaultCrypto._();

  static final AesGcm _aes = AesGcm.with256bits();
  static final Random _rng = Random.secure();

  static Uint8List randomBytes(int length) {
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      out[i] = _rng.nextInt(256);
    }
    return out;
  }

  /// Fresh 256-bit data-encryption key for the vault.
  static Uint8List newKey() => randomBytes(32);

  /// Derives a 256-bit key-encryption key from the master password.
  /// Runs in a background isolate so the UI stays smooth.
  static Future<Uint8List> deriveKey(String password, KdfParams p) {
    final pw = utf8.encode(password);
    final salt = p.salt;
    final m = p.memoryKiB, t = p.iterations, par = p.parallelism;
    return Isolate.run(() async {
      final algo = Argon2id(
        parallelism: par,
        memory: m,
        iterations: t,
        hashLength: 32,
      );
      final key = await algo.deriveKey(secretKey: SecretKey(pw), nonce: salt);
      return Uint8List.fromList(await key.extractBytes());
    });
  }

  static Future<EncryptedBlob> encrypt(
    List<int> key,
    List<int> plain, {
    required String aad,
  }) async {
    final box = await _aes.encrypt(
      plain,
      secretKey: SecretKey(key),
      nonce: randomBytes(12),
      aad: utf8.encode(aad),
    );
    return EncryptedBlob(
      Uint8List.fromList(box.nonce),
      Uint8List.fromList(box.cipherText),
      Uint8List.fromList(box.mac.bytes),
    );
  }

  static Future<Uint8List> decrypt(
    List<int> key,
    EncryptedBlob blob, {
    required String aad,
  }) async {
    try {
      final out = await _aes.decrypt(
        SecretBox(blob.cipherText, nonce: blob.nonce, mac: Mac(blob.mac)),
        secretKey: SecretKey(key),
        aad: utf8.encode(aad),
      );
      return Uint8List.fromList(out);
    } on SecretBoxAuthenticationError {
      throw const DecryptionFailed();
    }
  }

  /// Best-effort removal of key material from memory.
  static void wipe(Uint8List? bytes) => bytes?.fillRange(0, bytes.length, 0);
}
