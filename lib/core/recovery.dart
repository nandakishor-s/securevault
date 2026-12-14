import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import 'crypto.dart';

/// Questions offered when setting up account recovery. Chosen so the answer
/// rarely changes and is unlikely to be on a social profile.
const recoveryQuestions = [
  'What was the name of your first school?',
  'What was the name of your first pet?',
  'Which street did you grow up on?',
  'What was your childhood nickname?',
  'Who was your favourite teacher?',
  'What was the first film you saw in a cinema?',
  'What was the model of your first phone?',
  'What is your grandmother\'s first name?',
  'Which town did your parents meet in?',
];

/// Number of questions the user must set and answer.
const recoveryQuestionCount = 3;

/// Lets the vault key be recovered with security answers AND the phone lock.
///
/// Answers alone are easy to guess, so they never protect the vault by
/// themselves: the wrapping key also mixes in a random 256-bit secret that only
/// the phone's secure hardware holds. A copied vault file is therefore useless
/// even to someone who knows every answer.
class RecoveryData {
  RecoveryData({required this.questions, required this.kdf, required this.wrappedKey});

  factory RecoveryData.fromJson(Map<String, dynamic> j) => RecoveryData(
        questions: (j['q'] as List).cast<String>(),
        kdf: KdfParams.fromJson(j['kdf'] as Map<String, dynamic>),
        wrappedKey: EncryptedBlob.fromJson(j['key'] as Map<String, dynamic>),
      );

  final List<String> questions;
  final KdfParams kdf;
  final EncryptedBlob wrappedKey;

  static const _aad = 'securevault:v1:recovery';

  Map<String, dynamic> toJson() => {
        'q': questions,
        'kdf': kdf.toJson(),
        'key': wrappedKey.toJson(),
      };

  /// Ignores case, spaces and punctuation: "St. Mary's" equals "st marys".
  static String normalize(String answer) =>
      answer.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]', unicode: true), '');

  static Future<Uint8List> _deriveKek(
      List<String> answers, Uint8List deviceSecret, KdfParams kdf) async {
    // JSON keeps answer boundaries: ["ab","c"] and ["a","bc"] must differ.
    final slow = await VaultCrypto.deriveKey(jsonEncode(answers.map(normalize).toList()), kdf);
    try {
      final mac = await Hmac.sha256().calculateMac(slow, secretKey: SecretKey(deviceSecret));
      return Uint8List.fromList(mac.bytes);
    } finally {
      VaultCrypto.wipe(slow);
    }
  }

  static Future<RecoveryData> create({
    required List<String> questions,
    required List<String> answers,
    required Uint8List deviceSecret,
    required Uint8List vaultKey,
  }) async {
    final kdf = KdfParams.generate();
    final kek = await _deriveKek(answers, deviceSecret, kdf);
    try {
      return RecoveryData(
        questions: List.unmodifiable(questions),
        kdf: kdf,
        wrappedKey: await VaultCrypto.encrypt(kek, vaultKey, aad: _aad),
      );
    } finally {
      VaultCrypto.wipe(kek);
    }
  }

  /// Returns the vault key. Throws [DecryptionFailed] if any answer is wrong.
  Future<Uint8List> open(List<String> answers, Uint8List deviceSecret) async {
    final kek = await _deriveKek(answers, deviceSecret, kdf);
    try {
      return await VaultCrypto.decrypt(kek, wrappedKey, aad: _aad);
    } finally {
      VaultCrypto.wipe(kek);
    }
  }
}
