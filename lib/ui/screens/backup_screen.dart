import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../core/backup.dart';
import '../../core/crypto.dart';
import '../../core/vault_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';

String formatDate(DateTime d) {
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${m[d.month - 1]} ${d.year}, '
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

/// Lets the user pick a .svbackup file and unlock it with its password.
/// Returns null if cancelled.
Future<BackupContents?> pickAndOpenBackup(BuildContext context) async {
  final c = VaultScope.read(context);
  final FilePickerResult? picked;
  try {
    // The system picker sends the app to the background: don't auto-lock.
    picked = await c.withExternalActivity(
      () => FilePicker.pickFiles(dialogTitle: 'Choose backup file', withData: true),
    );
  } catch (_) {
    if (context.mounted) {
      showToast(context, 'Could not open the file', icon: Icons.error_outline_rounded);
    }
    return null;
  }
  final bytes = picked?.files.single.bytes;
  if (bytes == null || !context.mounted) return null;
  try {
    VaultBackup.parse(bytes);
  } on BackupFormatException {
    showToast(context, 'This is not a SecureVault backup file', icon: Icons.error_outline_rounded);
    return null;
  }
  return showDialog<BackupContents>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _UnlockBackupDialog(bytes: bytes),
  );
}

class _UnlockBackupDialog extends StatefulWidget {
  const _UnlockBackupDialog({required this.bytes});
  final Uint8List bytes;

  @override
  State<_UnlockBackupDialog> createState() => _UnlockBackupDialogState();
}

class _UnlockBackupDialogState extends State<_UnlockBackupDialog> {
  final _pw = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _pw.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    if (_pw.text.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final b = await VaultBackup.open(widget.bytes, _pw.text);
      if (mounted) Navigator.pop(context, b);
    } on DecryptionFailed {
      setState(() => _error = 'Wrong backup password');
    } on BackupFormatException {
      setState(() => _error = 'The backup file is damaged');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        icon: const Icon(Icons.lock_open_rounded),
        title: const Text('Unlock backup'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('Enter the password you used when creating this backup.'),
          const SizedBox(height: 16),
          PasswordField(
            controller: _pw,
            label: 'Backup password',
            autofocus: true,
            enabled: !_busy,
            errorText: _error,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _open(),
          ),
        ]),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(96, 44)),
            onPressed: _busy ? null : _open,
            child: _busy
                ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Text('Unlock'),
          ),
        ],
      );
}

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _pw = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _pw.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _backup() async {
    if (!_formKey.currentState!.validate() || _busy) return;
    final c = VaultScope.read(context);
    setState(() => _busy = true);
    try {
      final bytes = await c.exportBackup(_pw.text);
      final d = DateTime.now();
      final name = 'securevault-backup-${d.year}-${d.month.toString().padLeft(2, '0')}'
          '-${d.day.toString().padLeft(2, '0')}.svbackup';
      final saved = await c.withExternalActivity(() => FilePicker.saveFile(
            dialogTitle: 'Save backup',
            fileName: name,
            bytes: bytes,
          ));
      if (!mounted) return;
      if (saved == null) {
        showToast(context, 'Backup not saved', icon: Icons.info_outline_rounded);
        return;
      }
      await c.markBackedUp();
      _pw.clear();
      _confirm.clear();
      if (mounted) showToast(context, 'Encrypted backup saved');
    } catch (_) {
      if (mounted) showToast(context, 'Could not save the backup', icon: Icons.error_outline_rounded);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    final c = VaultScope.read(context);
    final b = await pickAndOpenBackup(context);
    if (b == null || !mounted) return;
    final replace = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.restore_rounded),
        title: Text('Restore ${b.entries.length} item${b.entries.length == 1 ? '' : 's'}?'),
        content: Text(
          'Backup from ${formatDate(b.created)}.\n\n'
          'Merge adds the backup to your current items (the newer copy wins).\n'
          'Replace deletes your current ${c.entries.length} items first.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Replace'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size(88, 44)),
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Merge'),
          ),
        ],
      ),
    );
    if (replace == null || !mounted) return;
    final r = await c.importBackup(b, replace: replace);
    if (!mounted) return;
    showToast(
      context,
      replace
          ? 'Restored ${r.added} items'
          : 'Added ${r.added} new, updated ${r.updated} items',
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final c = VaultScope.of(context);
    final last = c.settings.lastBackup;

    return Scaffold(
      appBar: AppBar(title: const Text('Backup & restore')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          child: Constrained(
            maxWidth: 560,
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(children: [
                        Icon(
                          last == null ? Icons.cloud_off_rounded : Icons.verified_user_outlined,
                          color: last == null ? t.colorScheme.error : t.colorScheme.primary,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Text(
                            last == null
                                ? 'No backup yet. If this phone is lost or reset, your passwords are gone.'
                                : 'Last backup: ${formatDate(last)}',
                            style: t.textTheme.bodyMedium,
                          ),
                        ),
                      ]),
                    ),
                  ),
                  const SectionLabel('Create backup'),
                  Text(
                    'All ${c.entries.length} items are encrypted with AES-256 into one '
                    '.svbackup file. Save it somewhere safe off this phone, like Google '
                    'Drive or your computer. Without the backup password the file is useless.',
                    style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 16),
                  PasswordField(
                    controller: _pw,
                    label: 'Backup password',
                    textInputAction: TextInputAction.next,
                    onChanged: (_) => setState(() {}),
                    validator: (v) => (v == null || v.length < 8) ? 'Use at least 8 characters' : null,
                  ),
                  const SizedBox(height: 10),
                  StrengthBar(password: _pw.text),
                  const SizedBox(height: 14),
                  PasswordField(
                    controller: _confirm,
                    label: 'Confirm backup password',
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _backup(),
                    validator: (v) => v != _pw.text ? 'Passwords do not match' : null,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Tip: you can reuse your master password. Write it down. It cannot be recovered.',
                    style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    onPressed: _busy || c.entries.isEmpty ? null : _backup,
                    icon: _busy
                        ? const SizedBox.square(
                            dimension: 20, child: CircularProgressIndicator(strokeWidth: 2.2))
                        : const Icon(Icons.save_alt_rounded),
                    label: const Text('Save encrypted backup'),
                  ),
                  const SectionLabel('Restore'),
                  Text(
                    'Bring items back from a .svbackup file. You can merge them with your '
                    'current items or replace everything.',
                    style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _restore,
                    icon: const Icon(Icons.restore_rounded),
                    label: const Text('Restore from backup file'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
