import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/vault_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'generator_sheet.dart';

class EntryEditScreen extends StatefulWidget {
  const EntryEditScreen({super.key, this.existing});
  final VaultEntry? existing;

  @override
  State<EntryEditScreen> createState() => _EntryEditScreenState();
}

class _EntryEditScreenState extends State<EntryEditScreen> {
  final _formKey = GlobalKey<FormState>();
  late final VaultEntry _base = widget.existing ?? VaultEntry.create();
  late final _title = TextEditingController(text: _base.title);
  late final _user = TextEditingController(text: _base.username);
  late final _pass = TextEditingController(text: _base.password);
  late final _url = TextEditingController(text: _base.url);
  late final _notes = TextEditingController(text: _base.notes);
  late EntryCategory _category = _base.category;
  late bool _favorite = _base.favorite;
  bool _saving = false;

  bool get _isNew => widget.existing == null;

  bool get _dirty =>
      _title.text != _base.title ||
      _user.text != _base.username ||
      _pass.text != _base.password ||
      _url.text != _base.url ||
      _notes.text != _base.notes ||
      _category != _base.category ||
      _favorite != _base.favorite;

  @override
  void dispose() {
    for (final c in [_title, _user, _pass, _url, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate() || _saving) return;
    setState(() => _saving = true);
    final entry = _base.copyWith(
      title: _title.text.trim(),
      username: _user.text.trim(),
      password: _pass.text,
      url: _url.text.trim(),
      notes: _notes.text,
      category: _category,
      favorite: _favorite,
    );
    await VaultScope.read(context).saveEntry(entry);
    if (!mounted) return;
    Navigator.of(context).pop(entry);
    showToast(context, _isNew ? 'Saved to vault' : 'Changes saved');
  }

  Future<void> _generate() async {
    final pw = await showGeneratorSheet(context, selectable: true);
    if (pw != null) setState(() => _pass.text = pw);
  }

  Future<bool> _confirmDiscard() async {
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('Your unsaved changes will be lost.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep editing')),
          TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Discard')),
        ],
      ),
    );
    return r ?? false;
  }

  InputDecoration _dec(String label, IconData icon, {String? hint}) =>
      InputDecoration(labelText: label, hintText: hint, prefixIcon: Icon(icon));

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard() && context.mounted) Navigator.of(context).pop();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: const CloseButton(),
          title: Text(_isNew ? 'New item' : 'Edit item'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size(84, 40)),
                onPressed: _saving ? null : _save,
                child: const Text('Save'),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: Form(
            key: _formKey,
            onChanged: () => setState(() {}),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                Constrained(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Type', style: t.textTheme.labelLarge),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final c in EntryCategory.values)
                            ChoiceChip(
                              avatar: Icon(c.icon, size: 18),
                              label: Text(c.label),
                              selected: _category == c,
                              showCheckmark: false,
                              onSelected: (_) => setState(() => _category = c),
                            ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      TextFormField(
                        controller: _title,
                        autofocus: _isNew,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.next,
                        decoration: _dec('Title', Icons.label_outline_rounded, hint: 'e.g. Gmail'),
                        validator: (v) => (v == null || v.trim().isEmpty) ? 'Title is required' : null,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _user,
                        autocorrect: false,
                        enableSuggestions: false,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.next,
                        decoration: _dec(
                          _category == EntryCategory.wifi ? 'Network name' : 'Username or email',
                          Icons.person_outline_rounded,
                        ),
                      ),
                      const SizedBox(height: 14),
                      PasswordField(
                        controller: _pass,
                        label: _category == EntryCategory.card ? 'PIN / CVV' : 'Password',
                        textInputAction: TextInputAction.next,
                        suffix: IconButton(
                          tooltip: 'Generate password',
                          icon: const Icon(Icons.auto_awesome_rounded),
                          onPressed: _generate,
                        ),
                      ),
                      const SizedBox(height: 10),
                      StrengthBar(password: _pass.text),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _url,
                        autocorrect: false,
                        keyboardType: TextInputType.url,
                        textInputAction: TextInputAction.next,
                        decoration: _dec('Website', Icons.language_rounded, hint: 'example.com'),
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _notes,
                        minLines: 3,
                        maxLines: 8,
                        enableIMEPersonalizedLearning: false,
                        textCapitalization: TextCapitalization.sentences,
                        decoration: _dec('Notes', Icons.notes_rounded).copyWith(alignLabelWithHint: true),
                      ),
                      const SizedBox(height: 14),
                      Card(
                        child: SwitchListTile(
                          value: _favorite,
                          onChanged: (v) => setState(() => _favorite = v),
                          secondary: Icon(Icons.star_rounded, color: Colors.amber.shade600),
                          title: const Text('Add to favorites'),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
