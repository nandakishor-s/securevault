import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/password_tools.dart';
import '../../core/platform_bridge.dart';
import '../../core/vault_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'entry_edit_screen.dart';

/// Full-screen detail page used on phones.
class EntryDetailScreen extends StatelessWidget {
  const EntryDetailScreen({super.key, required this.entryId});
  final String entryId;

  @override
  Widget build(BuildContext context) {
    final entry = VaultScope.of(context).byId(entryId);
    if (entry == null) return const Scaffold(); // deleted
    return Scaffold(
      appBar: AppBar(),
      body: EntryDetailView(
        entry: entry,
        showHeaderActions: false,
        onDeleted: () => Navigator.of(context).pop(),
      ),
    );
  }
}

/// Detail content, reused in the tablet two-pane layout.
class EntryDetailView extends StatefulWidget {
  const EntryDetailView({
    super.key,
    required this.entry,
    this.onDeleted,
    this.showHeaderActions = true,
  });

  final VaultEntry entry;
  final VoidCallback? onDeleted;
  final bool showHeaderActions;

  @override
  State<EntryDetailView> createState() => _EntryDetailViewState();
}

class _EntryDetailViewState extends State<EntryDetailView> {
  bool _reveal = false;

  void _copy(String label, String value, {bool secret = false}) {
    final c = VaultScope.read(context);
    final secs = c.settings.clipboardClearSeconds;
    PlatformBridge.copySecret(value, Duration(seconds: secs));
    showToast(context, '$label copied${secret ? '. Clears in ${secs}s' : ''}');
  }

  Future<void> _edit() => Navigator.of(context).push(MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => EntryEditScreen(existing: widget.entry),
      ));

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.delete_outline_rounded),
        title: const Text('Delete item?'),
        content: Text('"${widget.entry.title}" will be permanently removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              minimumSize: const Size(88, 44),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await VaultScope.read(context).deleteEntry(widget.entry.id);
    widget.onDeleted?.call();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final e = widget.entry;
    final c = VaultScope.read(context);

    final actionsRow = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _RoundAction(
          icon: e.favorite ? Icons.star_rounded : Icons.star_outline_rounded,
          label: 'Favorite',
          color: e.favorite ? Colors.amber.shade600 : null,
          onTap: () => c.toggleFavorite(e),
        ),
        const SizedBox(width: 12),
        _RoundAction(icon: Icons.edit_outlined, label: 'Edit', onTap: _edit),
        const SizedBox(width: 12),
        _RoundAction(
          icon: Icons.delete_outline_rounded,
          label: 'Delete',
          color: t.colorScheme.error,
          onTap: _delete,
        ),
      ],
    );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      child: Constrained(
        maxWidth: 640,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 8),
            Center(child: EntryAvatar(entry: e, size: 72)),
            const SizedBox(height: 14),
            Text(e.title.isEmpty ? 'Untitled' : e.title,
                textAlign: TextAlign.center,
                style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(e.category.label,
                textAlign: TextAlign.center,
                style:
                    t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 16),
            actionsRow,
            const SizedBox(height: 24),
            Card(
              child: Column(children: [
                if (e.username.isNotEmpty)
                  _FieldRow(
                    label: 'Username',
                    value: e.username,
                    icon: Icons.person_outline_rounded,
                    onCopy: () => _copy('Username', e.username),
                  ),
                if (e.password.isNotEmpty) ...[
                  if (e.username.isNotEmpty) const Divider(height: 1, indent: 56),
                  _FieldRow(
                    label: 'Password',
                    value: _reveal ? e.password : '•' * 12,
                    mono: _reveal,
                    icon: Icons.key_rounded,
                    extra: IconButton(
                      tooltip: _reveal ? 'Hide' : 'Show',
                      icon: Icon(_reveal ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                      onPressed: () => setState(() => _reveal = !_reveal),
                    ),
                    onCopy: () => _copy('Password', e.password, secret: true),
                    // Short PINs are always "weak", so only logins are flagged.
                    footer: e.category == EntryCategory.login && _isWeak(e.password)
                        ? Text('Weak password',
                            style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.error))
                        : null,
                  ),
                ],
                if (e.url.isNotEmpty) ...[
                  const Divider(height: 1, indent: 56),
                  _FieldRow(
                    label: 'Website',
                    value: e.url,
                    icon: Icons.language_rounded,
                    onCopy: () => _copy('Website', e.url),
                  ),
                ],
                if (e.username.isEmpty && e.password.isEmpty && e.url.isEmpty)
                  const ListTile(title: Text('No login details')),
              ]),
            ),
            if (e.notes.isNotEmpty) ...[
              const SizedBox(height: 14),
              Card(
                child: _FieldRow(
                  label: 'Notes',
                  value: e.notes,
                  icon: Icons.notes_rounded,
                  multiline: true,
                  onCopy: () => _copy('Notes', e.notes, secret: true),
                ),
              ),
            ],
            const SizedBox(height: 18),
            Text(
              'Last changed ${_date(e.updated)}',
              textAlign: TextAlign.center,
              style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  static bool _isWeak(String p) =>
      StrengthMeter.evaluate(p).level <= Strength.weak.level;

  static String _date(DateTime d) {
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    return '${d.day} ${m[d.month - 1]} ${d.year}';
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({required this.icon, required this.label, required this.onTap, this.color});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return SizedBox(
      width: context.isMedium ? 96 : 84,
      child: Column(children: [
        IconButton.filledTonal(
          onPressed: onTap,
          iconSize: 22,
          style: IconButton.styleFrom(minimumSize: const Size(52, 52)),
          icon: Icon(icon, color: color),
        ),
        const SizedBox(height: 4),
        Text(label, style: t.textTheme.labelMedium),
      ]),
    );
  }
}

class _FieldRow extends StatelessWidget {
  const _FieldRow({
    required this.label,
    required this.value,
    required this.icon,
    required this.onCopy,
    this.extra,
    this.footer,
    this.mono = false,
    this.multiline = false,
  });

  final String label;
  final String value;
  final IconData icon;
  final VoidCallback onCopy;
  final Widget? extra;
  final Widget? footer;
  final bool mono;
  final bool multiline;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 6, 12),
      child: Row(
        crossAxisAlignment: multiline ? CrossAxisAlignment.start : CrossAxisAlignment.center,
        children: [
          Icon(icon, color: t.colorScheme.onSurfaceVariant),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: t.textTheme.labelMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: t.textTheme.bodyLarge?.copyWith(
                    fontFamily: mono ? 'monospace' : null,
                    letterSpacing: mono ? 0.4 : null,
                  ),
                ),
                if (footer != null) footer!,
              ],
            ),
          ),
          if (extra != null) extra!,
          IconButton(tooltip: 'Copy', icon: const Icon(Icons.copy_rounded, size: 20), onPressed: onCopy),
        ],
      ),
    );
  }
}
