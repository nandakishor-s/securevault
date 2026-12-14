import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:secure_vault/core/crypto.dart';
import 'package:secure_vault/core/device_key_store.dart';
import 'package:secure_vault/core/models.dart';
import 'package:secure_vault/core/recovery.dart';
import 'package:secure_vault/core/vault_controller.dart';
import 'package:secure_vault/core/vault_repository.dart';
import 'package:secure_vault/ui/app.dart';

/// Stands in for the phone's secure hardware.
class FakeDevice extends DeviceKeyStore {
  final slots = <DeviceSlot, Uint8List>{};
  DeviceUnlockError? fail;

  void _check() {
    if (fail != null) throw DeviceUnlockException(fail!);
  }

  @override
  Future<bool> isAvailable() async => true;

  @override
  Future<void> store(Uint8List key, {DeviceSlot slot = DeviceSlot.vaultKey}) async {
    _check();
    slots[slot] = Uint8List.fromList(key);
  }

  @override
  Future<Uint8List> load({DeviceSlot slot = DeviceSlot.vaultKey}) async {
    _check();
    final v = slots[slot];
    if (v == null) throw const DeviceUnlockException(DeviceUnlockError.keyInvalidated);
    return Uint8List.fromList(v);
  }

  @override
  Future<void> remove({DeviceSlot slot = DeviceSlot.vaultKey}) async => slots.remove(slot);
}

const questions = ['Q one?', 'Q two?', 'Q three?'];
const answers = ['St. Mary\'s School', 'Rex', 'Lake Road'];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late FakeDevice device;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('recovery_test');
    device = FakeDevice();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<VaultController> open() async {
    final c = VaultController(VaultRepository(dir), device);
    await c.init();
    return c;
  }

  Future<VaultController> withRecovery() async {
    final c = await open();
    await c.createVault('old password 1', useDeviceLock: false);
    await c.saveEntry(VaultEntry.create().copyWith(title: 'Gmail', password: 'S3cret!pw'));
    await c.setUpRecovery(questions, answers);
    c.lock();
    return c;
  }

  test('phone lock + answers set a new password and keep the items', () async {
    await withRecovery();
    final c = await open(); // app restarted
    expect(c.recoveryQuestionList, isEmpty, reason: 'hidden before the phone lock');

    await c.startRecovery();
    expect(c.recoveryQuestionList, questions);
    expect(await c.answerRecovery(['st marys school', ' REX ', 'lake road']), isA<RecoveryOk>());
    expect(c.status, VaultStatus.locked);
    expect(await c.finishRecovery('new password 2'), isA<RecoveryOk>());
    expect(c.status, VaultStatus.unlocked);
    expect(c.entries.single.password, 'S3cret!pw');

    final again = await open();
    expect(await again.unlockWithPassword('old password 1'), isA<UnlockWrongPassword>());
    expect(await again.unlockWithPassword('new password 2'), isA<UnlockOk>());
    expect(again.entries.single.password, 'S3cret!pw');
    expect(again.recoveryEnabled, isTrue, reason: 'can be used again');
  });

  test('right answers are useless without the hardware secret', () async {
    await withRecovery();
    final file = await VaultRepository(dir).read();
    expect(() => file.recovery!.open(answers, VaultCrypto.randomBytes(32)),
        throwsA(isA<DecryptionFailed>()));
  });

  test('answers are not stored, and cannot be given before the phone lock', () async {
    final c = await withRecovery();
    // Long strings only: three letters can appear in base64 by chance.
    final raw = File('${dir.path}/vault.svault').readAsStringSync().toLowerCase();
    for (final a in answers.where((a) => a.length > 8)) {
      expect(raw, isNot(contains(a.toLowerCase())));
      expect(raw, isNot(contains(RecoveryData.normalize(a))));
    }
    expect(raw, isNot(contains(base64Encode(device.slots[DeviceSlot.recovery]!).toLowerCase())));

    expect(await c.answerRecovery(answers), isA<RecoveryExpired>());
    expect(await c.finishRecovery('new password 2'), isA<RecoveryExpired>());
    device.fail = DeviceUnlockError.cancelled;
    await expectLater(c.startRecovery(), throwsA(isA<DeviceUnlockException>()));
    expect(c.recoveryStage, RecoveryStage.idle);
  });

  test('3 wrong tries cause a delay that survives a restart', () async {
    await withRecovery();
    var c = await open();
    await c.startRecovery();
    final wrong = [answers[0], answers[1], 'nope'];
    expect(await c.answerRecovery(wrong), isA<RecoveryWrongAnswers>());
    expect(await c.answerRecovery(wrong), isA<RecoveryWrongAnswers>());
    expect(await c.answerRecovery(wrong), isA<RecoveryThrottled>());

    c = await open();
    await c.startRecovery();
    expect(await c.answerRecovery(answers), isA<RecoveryThrottled>());
    // The master password still works meanwhile, and clears the delay.
    expect(await c.unlockWithPassword('old password 1'), isA<UnlockOk>());
    expect(c.recoveryLockedUntil, isNull);
  });

  test('leaving the app cancels the reset, even halfway through', () async {
    final c = await withRecovery();
    await c.startRecovery();
    await c.answerRecovery(answers);
    expect(c.recoveryStage, RecoveryStage.newPassword);
    c.didChangeAppLifecycleState(AppLifecycleState.paused);
    expect(c.recoveryStage, RecoveryStage.idle);
    expect(await c.finishRecovery('new password 2'), isA<RecoveryExpired>());

    // Left while the new password is being saved: saved correctly, still locked.
    await c.startRecovery();
    await c.answerRecovery(answers);
    final saving = c.finishRecovery('new password 2');
    c.didChangeAppLifecycleState(AppLifecycleState.paused);
    await saving;
    expect(c.status, VaultStatus.locked);
    expect(await c.unlockWithPassword('new password 2'), isA<UnlockOk>());
    expect(c.entries.single.password, 'S3cret!pw');
  });

  test('locking while the password changes never damages the key', () async {
    final c = await open();
    await c.createVault('old password 1', useDeviceLock: true);
    await c.saveEntry(VaultEntry.create().copyWith(title: 'Gmail', password: 'S3cret!pw'));
    final changing = c.changeMasterPassword('old password 1', 'new password 2');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    c.lock();
    final changed = await changing.then((ok) => ok, onError: (_) => false);
    expect(await c.unlockWithPassword(changed ? 'new password 2' : 'old password 1'),
        isA<UnlockOk>());
    expect(c.entries.single.password, 'S3cret!pw');
  });

  testWidgets('changing it in Settings: phone lock, questions, then password', (tester) async {
    final c = (await tester.runAsync(() async {
      final c = await open();
      await c.createVault('old password 1', useDeviceLock: true);
      return c;
    }))!;
    await tester.pumpWidget(SecureVaultApp(controller: c));
    await tester.pumpAndSettle();
    expect(find.text('Wi-Fi'), findsOneWidget, reason: 'all filters are always shown');

    Future<void> wait(Finder f) async {
      for (var i = 0; i < 200 && f.evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(seconds: 1));
      expect(f, findsOneWidget);
    }

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Change master password'));
    await tester.pumpAndSettle();

    // No questions yet: they have to be set first.
    expect(find.text('Account recovery'), findsOneWidget);
    for (var i = 0; i < 3; i++) {
      await tester.enterText(find.byType(TextField).at(i), answers[i]);
    }
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await wait(find.text('Confirm it\'s you'));
    expect(find.byType(TextField), findsNothing);

    // Without the phone lock nothing moves on.
    device.fail = DeviceUnlockError.cancelled;
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Confirm it\'s you'), findsOneWidget);
    device.fail = null;

    await tester.tap(find.text('Continue'));
    await wait(find.text('Security questions'));
    for (var i = 0; i < 3; i++) {
      await tester.enterText(find.byType(TextField).at(i), answers[i]);
    }
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Continue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue'));
    await wait(find.text('Your saved items stay as they are.'));
    await tester.enterText(find.byType(TextField).at(0), 'new password 2');
    await tester.enterText(find.byType(TextField).at(1), 'new password 2');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save'));
    await wait(find.text('Settings'));

    device.fail = DeviceUnlockError.cancelled;
    await tester.runAsync(() async {
      c.lock();
      expect(await c.unlockWithPassword('old password 1'), isA<UnlockWrongPassword>());
      expect(await c.unlockWithPassword('new password 2'), isA<UnlockOk>());
    });
    await tester.pumpAndSettle();
    c.dispose();
  });

  test('cancelled set-up keeps the earlier questions; turning off removes all', () async {
    final c = await withRecovery();
    await c.unlockWithPassword('old password 1');
    device.fail = DeviceUnlockError.cancelled;
    await expectLater(c.setUpRecovery(['X?', 'Y?', 'Z?'], ['aa', 'bb', 'cc']),
        throwsA(isA<DeviceUnlockException>()));
    device.fail = null;
    await c.startRecovery();
    expect(await c.answerRecovery(answers), isA<RecoveryOk>());
    c.cancelRecovery();

    await c.removeRecovery();
    expect(device.slots.containsKey(DeviceSlot.recovery), isFalse);
    expect((await open()).recoveryEnabled, isFalse);
  });

  test('vault files from version 1.0 still open', () async {
    final c = await open();
    await c.createVault('old password 1', useDeviceLock: false);
    final raw = jsonDecode(File('${dir.path}/vault.svault').readAsStringSync()) as Map;
    expect(raw.containsKey('recovery'), isFalse);
    final c2 = await open();
    expect(c2.recoveryEnabled, isFalse);
    expect(await c2.unlockWithPassword('old password 1'), isA<UnlockOk>());
  });

  test('normalize ignores case, spaces and punctuation, keeps other scripts', () {
    expect(RecoveryData.normalize(' St. Mary\'s '), 'stmarys');
    expect(RecoveryData.normalize('சென்னை'), 'சென்னை');
  });

  for (final size in const [Size(320, 568), Size(393, 852), Size(1280, 800)]) {
    testWidgets('set up and reset through the screens at ${size.width.toInt()}', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      // Argon2 runs in a real isolate, so wait in real time between frames.
      Future<void> settleUntil(Finder f) async {
        for (var i = 0; i < 200 && f.evaluate().isEmpty; i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(f, findsWidgets);
        await tester.pump(const Duration(seconds: 1));
      }

      Future<void> press(String label) async {
        final b = find.widgetWithText(FilledButton, label);
        await tester.pumpAndSettle();
        await tester.ensureVisible(b);
        await tester.pump();
        await tester.tap(b);
        await tester.pump();
      }

      final c = (await tester.runAsync(() async {
        final c = await open();
        await c.createVault('old password 1', useDeviceLock: false);
        return c;
      }))!;
      await tester.pumpWidget(SecureVaultApp(controller: c));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Set up'));
      await tester.pumpAndSettle();
      await press('Save');
      expect(find.text('Enter an answer'), findsNWidgets(3));
      for (var i = 0; i < 3; i++) {
        await tester.enterText(find.byType(TextField).at(i), answers[i]);
      }
      await press('Save');
      await settleUntil(find.text('Your vault is empty'));
      expect(find.text('Set up account recovery'), findsNothing);

      c.lock();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Forgot password?'));
      await tester.tap(find.text('Forgot password?'));
      await tester.pumpAndSettle();
      await press('Continue');
      await settleUntil(find.text('Security questions'));
      for (var i = 0; i < 3; i++) {
        await tester.enterText(find.byType(TextField).at(i), i == 2 ? 'wrong' : answers[i]);
      }
      await press('Continue');
      await settleUntil(find.textContaining('2 attempts left'));
      await tester.enterText(find.byType(TextField).at(2), answers[2]);
      await press('Continue');
      await settleUntil(find.text('Save and unlock'));
      await tester.enterText(find.byType(TextField).at(0), 'new password 2');
      await tester.enterText(find.byType(TextField).at(1), 'new password 2');
      await press('Save and unlock');
      await settleUntil(find.text('Your vault is empty'));
      expect(c.status, VaultStatus.unlocked);

      c.dispose();
    });
  }
}
