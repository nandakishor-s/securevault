import 'package:flutter/material.dart';

import '../../core/password_tools.dart';
import '../../core/platform_bridge.dart';
import '../../core/vault_controller.dart';
import '../widgets/common.dart';

/// Opens the password generator. With [selectable], returns the chosen password.
Future<String?> showGeneratorSheet(BuildContext context, {bool selectable = false}) =>
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (_) => _GeneratorSheet(selectable: selectable),
    );

class _GeneratorSheet extends StatefulWidget {
  const _GeneratorSheet({required this.selectable});
  final bool selectable;

  @override
  State<_GeneratorSheet> createState() => _GeneratorSheetState();
}

class _GeneratorSheetState extends State<_GeneratorSheet> {
  var _opts = const GeneratorOptions();
  late String _pw = PasswordGenerator.generate(_opts);

  void _update(GeneratorOptions o) {
    if (o.enabledSets == 0) return; // keep at least one group
    setState(() {
      _opts = o;
      _pw = PasswordGenerator.generate(o);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final c = VaultScope.read(context);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Password generator', style: t.textTheme.titleLarge),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.fromLTRB(18, 16, 8, 16),
            decoration: BoxDecoration(
              color: t.colorScheme.surfaceContainerHighest.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(children: [
              Expanded(
                child: Text(
                  _pw,
                  style: const TextStyle(fontFamily: 'monospace', fontSize: 18, letterSpacing: 0.6),
                ),
              ),
              IconButton(
                tooltip: 'Regenerate',
                icon: const Icon(Icons.refresh_rounded),
                onPressed: () => _update(_opts),
              ),
              IconButton(
                tooltip: 'Copy',
                icon: const Icon(Icons.copy_rounded),
                onPressed: () {
                  PlatformBridge.copySecret(_pw, Duration(seconds: c.settings.clipboardClearSeconds));
                  showToast(context, 'Copied. Clears in ${c.settings.clipboardClearSeconds}s');
                },
              ),
            ]),
          ),
          const SizedBox(height: 12),
          StrengthBar(password: _pw),
          const SizedBox(height: 16),
          Row(children: [
            Text('Length', style: t.textTheme.titleSmall),
            const Spacer(),
            Text('${_opts.length}', style: t.textTheme.titleSmall?.copyWith(color: t.colorScheme.primary)),
          ]),
          Slider(
            value: _opts.length.toDouble(),
            min: 8,
            max: 64,
            divisions: 56,
            label: '${_opts.length}',
            onChanged: (v) => _update(_opts.copyWith(length: v.round())),
          ),
          _toggle('Uppercase (A–Z)', _opts.upper, (v) => _update(_opts.copyWith(upper: v))),
          _toggle('Lowercase (a–z)', _opts.lower, (v) => _update(_opts.copyWith(lower: v))),
          _toggle('Numbers (0–9)', _opts.digits, (v) => _update(_opts.copyWith(digits: v))),
          _toggle('Symbols (!@#…)', _opts.symbols, (v) => _update(_opts.copyWith(symbols: v))),
          _toggle('Avoid look-alikes (l, 1, O, 0)', _opts.avoidAmbiguous,
              (v) => _update(_opts.copyWith(avoidAmbiguous: v))),
          if (widget.selectable) ...[
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => Navigator.pop(context, _pw),
              icon: const Icon(Icons.check_rounded),
              label: const Text('Use this password'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _toggle(String label, bool value, ValueChanged<bool> onChanged) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        dense: true,
        title: Text(label, style: Theme.of(context).textTheme.bodyLarge),
        value: value,
        onChanged: onChanged,
      );
}
