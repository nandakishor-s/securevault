import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:secure_vault/core/device_key_store.dart';
import 'package:secure_vault/core/models.dart';
import 'package:secure_vault/core/vault_controller.dart';
import 'package:secure_vault/core/vault_repository.dart';
import 'package:secure_vault/ui/app.dart';

/// Renders every main screen at small-phone, phone, foldable and tablet sizes
/// and fails on any layout overflow.
void main() {
  const sizes = {
    'small phone': Size(320, 568),
    'phone': Size(393, 852),
    'foldable': Size(673, 841),
    'tablet': Size(1280, 800),
  };

  for (final MapEntry(key: name, value: size) in sizes.entries) {
    testWidgets('all screens fit on $name', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final dir = Directory.systemTemp.createTempSync('layout');
      addTearDown(() => dir.deleteSync(recursive: true));
      final c = VaultController(VaultRepository(dir), DeviceKeyStore());

      await tester.runAsync(c.init);
      await tester.pumpWidget(SecureVaultApp(controller: c));
      await tester.pumpAndSettle();
      expect(find.text('Create your vault'), findsOneWidget);

      await tester.runAsync(() => c.createVault('master password', useDeviceLock: false));
      await tester.pumpAndSettle();
      expect(find.text('Your vault is empty'), findsOneWidget);

      await tester.runAsync(() async {
        for (var i = 0; i < 6; i++) {
          await c.saveEntry(VaultEntry.create().copyWith(
            title: 'A very long account name number $i for testing',
            username: 'someone.with.a.long.email$i@example.com',
            password: 'Pw!$i-abcdefghijklmnop',
            url: 'example$i.com',
            favorite: i.isEven,
            category: EntryCategory.values[i % EntryCategory.values.length],
          ));
        }
      });
      await tester.pumpAndSettle();
      expect(find.text('FAVORITES'), findsOneWidget);

      await tester.tap(find.textContaining('number 1 ').first);
      await tester.pumpAndSettle();
      expect(find.text('Password'), findsWidgets);

      await tester.tap(find.byIcon(Icons.edit_outlined).first);
      await tester.pumpAndSettle();
      expect(find.text('Edit item'), findsOneWidget);
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();

      c.lock();
      await tester.pumpAndSettle();
      expect(find.text('Your vault is locked'), findsOneWidget);
      expect(find.text('Edit item'), findsNothing);

      c.dispose();
    });
  }
}
