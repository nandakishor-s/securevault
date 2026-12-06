import 'package:flutter/material.dart';

import '../../core/backup.dart';
import '../../core/device_key_store.dart';
import '../../core/vault_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'backup_screen.dart';

class SetupScreen extends StatefulWidget {
  const SetupScreen({super.key});

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

class _SetupScreenState extends State<SetupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _pw = TextEditingController();
  final _confirm = TextEditingController();
  bool _useDevice = true;
  bool _ack = false;
  bool _busy = false;
  BackupContents? _restore;

  @override
  void dispose() {
    _pw.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (!_formKey.currentState!.validate()) return;
    if (!_ack) {
      showToast(context, 'Please confirm you understand the recovery warning',
          icon: Icons.info_outline_rounded);
      return;
    }
    setState(() => _busy = true);
    final c = VaultScope.read(context);
    try {
      await c.createVault(
        _pw.text,
        useDeviceLock: _useDevice && c.deviceAvailable,
        restoreFrom: _restore,
      );
    } on DeviceUnlockException {
      // Vault is created; phone-lock can be enabled later in Settings.
    } finally {
      _pw.clear();
      _confirm.clear();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickBackup() async {
    final b = await pickAndOpenBackup(context);
    if (b != null && mounted) setState(() => _restore = b);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final c = VaultScope.of(context);
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
          child: Constrained(
            maxWidth: 480,
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: 12),
                  const Center(child: BrandMark()),
                  const SizedBox(height: 24),
                  Text('Create your vault',
                      textAlign: TextAlign.center,
                      style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Text(
                    'Your passwords are encrypted on this device with AES-256. '
                    'Nothing ever leaves your phone.',
                    textAlign: TextAlign.center,
                    style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 24),
                  if (_restore == null)
                    Center(
                      child: TextButton.icon(
                        onPressed: _busy ? null : _pickBackup,
                        icon: const Icon(Icons.restore_rounded),
                        label: const Text('Restore from a backup'),
                      ),
                    )
                  else
                    Card(
                      color: t.colorScheme.primaryContainer,
                      child: ListTile(
                        leading: Icon(Icons.restore_rounded, color: t.colorScheme.onPrimaryContainer),
                        title: Text('${_restore!.entries.length} items ready to restore',
                            style: TextStyle(color: t.colorScheme.onPrimaryContainer)),
                        subtitle: Text('Now set a master password for this phone',
                            style: TextStyle(color: t.colorScheme.onPrimaryContainer)),
                        trailing: IconButton(
                          tooltip: 'Remove',
                          icon: const Icon(Icons.close_rounded),
                          onPressed: () => setState(() => _restore = null),
                        ),
                      ),
                    ),
                  const SizedBox(height: 16),
                  PasswordField(
                    controller: _pw,
                    label: 'Master password',
                    textInputAction: TextInputAction.next,
                    onChanged: (_) => setState(() {}),
                    validator: (v) {
                      if (v == null || v.length < 8) return 'Use at least 8 characters';
                      return null;
                    },
                  ),
                  const SizedBox(height: 10),
                  StrengthBar(password: _pw.text),
                  const SizedBox(height: 16),
                  PasswordField(
                    controller: _confirm,
                    label: 'Confirm master password',
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _create(),
                    validator: (v) => v != _pw.text ? 'Passwords do not match' : null,
                  ),
                  const SizedBox(height: 20),
                  Card(
                    child: Column(
                      children: [
                        SwitchListTile(
                          value: _useDevice && c.deviceAvailable,
                          onChanged: c.deviceAvailable ? (v) => setState(() => _useDevice = v) : null,
                          secondary: const Icon(Icons.fingerprint_rounded),
                          title: const Text('Unlock with phone lock'),
                          subtitle: Text(c.deviceAvailable
                              ? 'Fingerprint, face, PIN or pattern'
                              : 'Set a screen lock on your phone to enable'),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                        ),
                        const Divider(height: 1, indent: 16, endIndent: 16),
                        CheckboxListTile(
                          value: _ack,
                          onChanged: (v) => setState(() => _ack = v ?? false),
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text(
                            'I understand my master password cannot be recovered if I forget it.',
                            style: t.textTheme.bodyMedium,
                          ),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 28),
                  FilledButton(
                    onPressed: _busy ? null : _create,
                    child: _busy
                        ? const SizedBox.square(
                            dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.4))
                        : Text(_restore == null ? 'Create vault' : 'Create vault & restore'),
                  ),
                  const SizedBox(height: 20),
                  const _Features(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Features extends StatelessWidget {
  const _Features();

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    Widget item(IconData i, String s) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(children: [
            Icon(i, size: 18, color: t.colorScheme.primary),
            const SizedBox(width: 10),
            Expanded(
              child: Text(s,
                  style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
            ),
          ]),
        );
    return Column(children: [
      item(Icons.enhanced_encryption_outlined, 'AES-256-GCM encryption at rest'),
      item(Icons.memory_rounded, 'Argon2id key derivation against brute force'),
      item(Icons.wifi_off_rounded, 'Offline only, no internet permission'),
      item(Icons.screenshot_monitor_outlined, 'Screenshots and screen recording blocked'),
    ]);
  }
}
