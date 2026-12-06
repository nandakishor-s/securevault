import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'core/device_key_store.dart';
import 'core/vault_controller.dart';
import 'core/vault_repository.dart';
import 'ui/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  // App-private storage: sandboxed, excluded from backups (see manifest).
  final dir = await getApplicationSupportDirectory();
  final controller = VaultController(VaultRepository(dir), DeviceKeyStore());
  runApp(SecureVaultApp(controller: controller));
  await controller.init();
}
