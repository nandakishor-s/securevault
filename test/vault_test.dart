import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:secure_vault/core/backup.dart';
import 'package:secure_vault/core/crypto.dart';
import 'package:secure_vault/core/device_key_store.dart';
import 'package:secure_vault/core/models.dart';
import 'package:secure_vault/core/password_tools.dart';
import 'package:secure_vault/core/vault_controller.dart';
import 'package:secure_vault/core/vault_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('vault_test'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<VaultController> fresh() async {
    final c = VaultController(VaultRepository(dir), DeviceKeyStore());
    await c.init();
    return c;
  }

  group('crypto', () {
    test('encrypt/decrypt round trip and tamper detection', () async {
      final key = VaultCrypto.newKey();
      final blob = await VaultCrypto.encrypt(key, utf8.encode('hello'), aad: 'a');
      expect(utf8.decode(await VaultCrypto.decrypt(key, blob, aad: 'a')), 'hello');

      blob.cipherText[0] ^= 1;
      expect(() => VaultCrypto.decrypt(key, blob, aad: 'a'), throwsA(isA<DecryptionFailed>()));
    });

    test('wrong key or wrong AAD fails', () async {
      final blob = await VaultCrypto.encrypt(VaultCrypto.newKey(), [1, 2, 3], aad: 'a');
      expect(() => VaultCrypto.decrypt(VaultCrypto.newKey(), blob, aad: 'a'),
          throwsA(isA<DecryptionFailed>()));
    });

    test('Argon2id derivation is deterministic per salt', () async {
      final p = KdfParams.generate();
      final a = await VaultCrypto.deriveKey('pw', p);
      final b = await VaultCrypto.deriveKey('pw', p);
      final c = await VaultCrypto.deriveKey('pw', KdfParams.generate());
      expect(a, b);
      expect(a, isNot(c));
    });
  });

  group('vault', () {
    test('create, store, lock, unlock, wrong password', () async {
      final c = await fresh();
      expect(c.status, VaultStatus.needsSetup);
      await c.createVault('correct horse battery', useDeviceLock: false);
      expect(c.status, VaultStatus.unlocked);

      await c.saveEntry(VaultEntry.create().copyWith(
          title: 'Gmail', username: 'me@x.com', password: 'S3cret!pw'));
      c.lock();
      expect(c.status, VaultStatus.locked);
      expect(c.entries, isEmpty);

      // Nothing sensitive is readable in the file on disk.
      final raw = File('${dir.path}/vault.svault').readAsStringSync();
      expect(raw.contains('Gmail'), isFalse);
      expect(raw.contains('S3cret'), isFalse);

      expect(await c.unlockWithPassword('nope'), isA<UnlockWrongPassword>());
      expect(c.status, VaultStatus.locked);

      // Re-open from disk with a new controller.
      final c2 = await fresh();
      expect(c2.status, VaultStatus.locked);
      expect(await c2.unlockWithPassword('correct horse battery'), isA<UnlockOk>());
      expect(c2.entries.single.password, 'S3cret!pw');
    });

    test('change master password', () async {
      final c = await fresh();
      await c.createVault('old password 1', useDeviceLock: false);
      expect(await c.changeMasterPassword('wrong', 'new password 2'), isFalse);
      expect(await c.changeMasterPassword('old password 1', 'new password 2'), isTrue);
      c.lock();
      expect(await c.unlockWithPassword('old password 1'), isA<UnlockWrongPassword>());
      expect(await c.unlockWithPassword('new password 2'), isA<UnlockOk>());
    });

    test('throttles after 5 wrong attempts', () async {
      final c = await fresh();
      await c.createVault('master pass', useDeviceLock: false);
      c.lock();
      UnlockResult? r;
      for (var i = 0; i < 5; i++) {
        r = await c.unlockWithPassword('bad');
      }
      expect(r, isA<UnlockThrottled>());
      // Even the right password is refused while throttled.
      expect(await c.unlockWithPassword('master pass'), isA<UnlockThrottled>());
    });

    test('erase removes everything', () async {
      final c = await fresh();
      await c.createVault('master pass', useDeviceLock: false);
      await c.eraseVault();
      expect(c.status, VaultStatus.needsSetup);
      expect(File('${dir.path}/vault.svault').existsSync(), isFalse);
    });
  });

  group('backup', () {
    test('export, wrong password, tamper, restore on a new phone', () async {
      final c = await fresh();
      await c.createVault('master pass', useDeviceLock: false);
      await c.saveEntry(VaultEntry.create().copyWith(title: 'Bank', password: 'TopSecret#1'));
      final bytes = await c.exportBackup('backup pass');

      final text = String.fromCharCodes(bytes);
      expect(text.contains('Bank'), isFalse);
      expect(text.contains('TopSecret'), isFalse);

      expect(() => VaultBackup.open(bytes, 'wrong'), throwsA(isA<DecryptionFailed>()));
      expect(() => VaultBackup.parse(Uint8List.fromList([1, 2, 3])),
          throwsA(isA<BackupFormatException>()));

      // Flip one byte of the ciphertext: must be rejected.
      final tampered = Uint8List.fromList(bytes);
      final i = text.indexOf('"c":"') + 10;
      tampered[i] = tampered[i] == 65 ? 66 : 65;
      expect(() => VaultBackup.open(tampered, 'backup pass'), throwsA(isA<DecryptionFailed>()));

      // New phone: different directory, different master password.
      final b = await VaultBackup.open(bytes, 'backup pass');
      final dir2 = Directory.systemTemp.createTempSync('vault_test2');
      addTearDown(() => dir2.deleteSync(recursive: true));
      final c2 = VaultController(VaultRepository(dir2), DeviceKeyStore());
      await c2.init();
      await c2.createVault('new phone pass', useDeviceLock: false, restoreFrom: b);
      c2.lock();
      expect(await c2.unlockWithPassword('new phone pass'), isA<UnlockOk>());
      expect(c2.entries.single.password, 'TopSecret#1');
    });

    test('merge keeps newer copies, replace swaps everything', () async {
      final c = await fresh();
      await c.createVault('master pass', useDeviceLock: false);
      await c.saveEntry(VaultEntry.create().copyWith(title: 'A'));
      final a = c.entries.single;
      final b = await VaultBackup.open(await c.exportBackup('backup pass'), 'backup pass');

      await Future<void>.delayed(const Duration(milliseconds: 5));
      await c.saveEntry(a.copyWith(title: 'A edited later'));
      await c.saveEntry(VaultEntry.create().copyWith(title: 'B'));

      final r = await c.importBackup(b, replace: false);
      expect((r.added, r.updated), (0, 0));
      expect(c.entries.map((e) => e.title), containsAll(['A edited later', 'B']));

      await c.importBackup(b, replace: true);
      expect(c.entries.map((e) => e.title), ['A']);
    });
  });

  group('password tools', () {
    test('generator honours options', () {
      for (var i = 0; i < 200; i++) {
        final p = PasswordGenerator.generate(const GeneratorOptions(length: 16));
        expect(p.length, 16);
        expect(p, matches(RegExp('[A-Z]')));
        expect(p, matches(RegExp('[a-z]')));
        expect(p, matches(RegExp('[0-9]')));
        expect(p, matches(RegExp('[^A-Za-z0-9]')));
        expect(p, isNot(matches(RegExp('[Il1O0o|]'))));
      }
      final digits = PasswordGenerator.generate(
          const GeneratorOptions(length: 10, upper: false, lower: false, symbols: false));
      expect(digits, matches(RegExp(r'^[2-9]{10}$')));
    });

    test('strength meter ranks sensibly', () {
      expect(StrengthMeter.evaluate('password'), Strength.veryWeak);
      expect(StrengthMeter.evaluate('123456'), Strength.veryWeak);
      expect(StrengthMeter.evaluate(PasswordGenerator.generate(const GeneratorOptions(length: 24))),
          Strength.excellent);
    });
  });
}
