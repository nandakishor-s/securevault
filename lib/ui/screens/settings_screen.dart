import 'package:flutter/material.dart';

import '../../core/device_key_store.dart';
import '../../core/vault_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'backup_screen.dart';
import 'recovery_setup_screen.dart';
import 'reset_password_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  static const _autoLock = {0: 'Immediately', 30: 'After 30 seconds', 60: 'After 1 minute', 300: 'After 5 minutes'};
  static const _clip = {15: '15 seconds', 30: '30 seconds', 60: '1 minute', 120: '2 minutes'};

  @override
  Widget build(BuildContext context) {
    final c = VaultScope.of(context);
    final t = Theme.of(context);

    Future<void> toggleDevice(bool v) async {
      try {
        await c.setDeviceUnlock(v);
        if (context.mounted) {
          showToast(context, v ? 'Phone-lock unlock enabled' : 'Phone-lock unlock disabled');
        }
      } on DeviceUnlockException catch (e) {
        if (context.mounted && e.error != DeviceUnlockError.cancelled) {
          showToast(context, 'Could not verify phone lock', icon: Icons.error_outline_rounded);
        }
      }
    }

    Future<void> pick(String title, Map<int, String> options, int current, ValueChanged<int> onPick) async {
      final v = await showDialog<int>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text(title),
          children: [
            for (final e in options.entries)
              RadioListTile<int>(
                value: e.key,
                groupValue: current,
                title: Text(e.value),
                onChanged: (v) => Navigator.pop(ctx, v),
              ),
          ],
        ),
      );
      if (v != null) onPick(v);
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          Constrained(
            maxWidth: 640,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SectionLabel('Unlock'),
                _Group(children: [
                  SwitchListTile(
                    secondary: const Icon(Icons.fingerprint_rounded),
                    title: const Text('Unlock with phone lock'),
                    subtitle: Text(c.deviceAvailable
                        ? 'Fingerprint, face, PIN or pattern'
                        : 'Set a screen lock on your phone first'),
                    value: c.deviceUnlockEnabled,
                    onChanged: c.deviceAvailable ? toggleDevice : null,
                  ),
                  ListTile(
                    leading: const Icon(Icons.password_rounded),
                    title: const Text('Change master password'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => _changePassword(context),
                  ),
                  ListTile(
                    enabled: c.deviceAvailable || c.recoveryEnabled,
                    leading: const Icon(Icons.help_outline_rounded),
                    title: const Text('Account recovery'),
                    subtitle: Text(c.recoveryEnabled
                        ? 'On'
                        : c.deviceAvailable
                            ? 'Reset a forgotten master password'
                            : 'Set a screen lock on your phone first'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => _recovery(context),
                  ),
                ]),
                const SectionLabel('Privacy'),
                _Group(children: [
                  ListTile(
                    leading: const Icon(Icons.timer_outlined),
                    title: const Text('Auto-lock when leaving app'),
                    subtitle: Text(_autoLock[c.settings.autoLockSeconds] ?? 'Immediately'),
                    onTap: () => pick('Auto-lock', _autoLock, c.settings.autoLockSeconds,
                        (v) => c.updateSettings(c.settings.copyWith(autoLockSeconds: v))),
                  ),
                  ListTile(
                    leading: const Icon(Icons.content_paste_off_rounded),
                    title: const Text('Clear clipboard after'),
                    subtitle: Text(_clip[c.settings.clipboardClearSeconds] ?? '30 seconds'),
                    onTap: () => pick('Clear clipboard', _clip, c.settings.clipboardClearSeconds,
                        (v) => c.updateSettings(c.settings.copyWith(clipboardClearSeconds: v))),
                  ),
                ]),
                const SectionLabel('Data'),
                _Group(children: [
                  ListTile(
                    leading: const Icon(Icons.backup_outlined),
                    title: const Text('Backup & restore'),
                    subtitle: Text(c.settings.lastBackup == null
                        ? 'No backup yet'
                        : 'Last backup ${formatDate(c.settings.lastBackup!)}'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context)
                        .push(MaterialPageRoute(builder: (_) => const BackupScreen())),
                  ),
                  ListTile(
                    leading: Icon(Icons.delete_forever_outlined, color: t.colorScheme.error),
                    title: Text('Erase vault', style: TextStyle(color: t.colorScheme.error)),
                    onTap: () => _erase(context),
                  ),
                ]),
                const SizedBox(height: 24),
                Text('SecureVault 1.1',
                    textAlign: TextAlign.center,
                    style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Phone lock, then security questions, then the new password.
  Future<void> _changePassword(BuildContext context) async {
    final c = VaultScope.read(context);
    final nav = Navigator.of(context);
    if (!c.deviceAvailable) {
      // No screen lock on this phone, so the old password is the only proof.
      await nav.push(MaterialPageRoute(builder: (_) => const ChangePasswordScreen()));
      return;
    }
    if (!c.recoveryEnabled) {
      final saved = await nav
          .push<bool>(MaterialPageRoute(builder: (_) => const RecoverySetupScreen()));
      if (saved != true || !context.mounted) return;
    }
    await nav.push(MaterialPageRoute(
        builder: (_) => const ResetPasswordScreen(title: 'Change master password')));
  }

  Future<void> _recovery(BuildContext context) async {
    final c = VaultScope.read(context);
    void setUp() => Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const RecoverySetupScreen()));
    if (!c.recoveryEnabled) return setUp();
    final change = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Account recovery is on'),
        content: const Text(
            'Your phone lock and security answers can reset a forgotten master password.'),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Turn off'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Change questions'),
          ),
        ],
      ),
    );
    if (change == null || !context.mounted) return;
    if (change) return setUp();
    await c.removeRecovery();
    if (context.mounted) showToast(context, 'Account recovery is off');
  }

  Future<void> _erase(BuildContext context) async {
    final ctrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setState) => AlertDialog(
          icon: Icon(Icons.warning_amber_rounded, color: Theme.of(ctx).colorScheme.error),
          title: const Text('Erase everything?'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('All saved passwords will be destroyed. This cannot be undone.\n\nType ERASE to confirm.'),
            const SizedBox(height: 14),
            TextField(controller: ctrl, autofocus: true, onChanged: (_) => setState(() {})),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(ctx).colorScheme.error,
                minimumSize: const Size(88, 44),
              ),
              onPressed: ctrl.text == 'ERASE' ? () => Navigator.pop(ctx, true) : null,
              child: const Text('Erase'),
            ),
          ],
        ),
      ),
    );
    ctrl.dispose();
    if (ok == true && context.mounted) await VaultScope.read(context).eraseVault();
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Card(
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0) const Divider(height: 1, indent: 56),
              children[i],
            ],
          ]),
        ),
      );
}

class ChangePasswordScreen extends StatefulWidget {
  const ChangePasswordScreen({super.key});

  @override
  State<ChangePasswordScreen> createState() => _ChangePasswordScreenState();
}

class _ChangePasswordScreenState extends State<ChangePasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _old = TextEditingController();
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  String? _oldError;
  bool _busy = false;

  @override
  void dispose() {
    _old.dispose();
    _new.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _oldError = null);
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    final ok = await VaultScope.read(context).changeMasterPassword(_old.text, _new.text);
    if (!mounted) return;
    setState(() => _busy = false);
    if (!ok) {
      setState(() => _oldError = 'Current password is incorrect');
      return;
    }
    Navigator.of(context).pop();
    showToast(context, 'Master password changed');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Change master password')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Constrained(
            maxWidth: 480,
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PasswordField(
                    controller: _old,
                    label: 'Current password',
                    errorText: _oldError,
                    textInputAction: TextInputAction.next,
                  ),
                  const SizedBox(height: 16),
                  NewPasswordFields(password: _new, confirm: _confirm, onSubmitted: _submit),
                  const SizedBox(height: 28),
                  BusyButton(label: 'Change password', busy: _busy, onPressed: _submit),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
