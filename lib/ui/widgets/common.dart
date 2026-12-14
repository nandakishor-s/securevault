import 'package:flutter/material.dart';

import '../../core/models.dart';
import '../../core/password_tools.dart';

/// App logo: shield in a tonal rounded square.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 72});
  final double size;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [cs.primary, cs.tertiary],
        ),
        borderRadius: BorderRadius.circular(size * 0.3),
        boxShadow: [
          BoxShadow(
            color: cs.primary.withValues(alpha: 0.28),
            blurRadius: size * 0.35,
            offset: Offset(0, size * 0.12),
          ),
        ],
      ),
      child: Icon(Icons.shield_rounded, color: cs.onPrimary, size: size * 0.52),
    );
  }
}

/// Animated 5-segment strength meter with label.
class StrengthBar extends StatelessWidget {
  const StrengthBar({super.key, required this.password});
  final String password;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final s = StrengthMeter.evaluate(password);
    final color = s.color(cs);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (var i = 1; i <= 5; i++) ...[
              Expanded(
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  height: 5,
                  decoration: BoxDecoration(
                    color: i <= s.level ? color : cs.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              if (i < 5) const SizedBox(width: 4),
            ],
          ],
        ),
        if (s != Strength.empty) ...[
          const SizedBox(height: 6),
          Text(
            s.label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color),
          ),
        ],
      ],
    );
  }
}

/// Password input with show/hide toggle.
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    required this.label,
    this.autofocus = false,
    this.onSubmitted,
    this.onChanged,
    this.errorText,
    this.validator,
    this.textInputAction,
    this.suffix,
    this.enabled = true,
  });

  final TextEditingController controller;
  final String label;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final String? errorText;
  final FormFieldValidator<String>? validator;
  final TextInputAction? textInputAction;
  final Widget? suffix;
  final bool enabled;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool _visible = false;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: widget.controller,
      enabled: widget.enabled,
      obscureText: !_visible,
      autofocus: widget.autofocus,
      autocorrect: false,
      enableSuggestions: false,
      enableIMEPersonalizedLearning: false, // keep keyboards from learning it
      keyboardType: TextInputType.visiblePassword,
      textInputAction: widget.textInputAction,
      onFieldSubmitted: widget.onSubmitted,
      onChanged: widget.onChanged,
      validator: widget.validator,
      style: _visible ? const TextStyle(fontFamily: 'monospace', letterSpacing: 0.5) : null,
      decoration: InputDecoration(
        labelText: widget.label,
        errorText: widget.errorText,
        prefixIcon: const Icon(Icons.lock_outline_rounded),
        suffixIcon: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.suffix != null) widget.suffix!,
            IconButton(
              tooltip: _visible ? 'Hide' : 'Show',
              icon: Icon(_visible ? Icons.visibility_off_outlined : Icons.visibility_outlined),
              onPressed: () => setState(() => _visible = !_visible),
            ),
            const SizedBox(width: 4),
          ],
        ),
      ),
    );
  }
}

/// Colored initial / category badge for an entry.
class EntryAvatar extends StatelessWidget {
  const EntryAvatar({super.key, required this.entry, this.size = 44});
  final VaultEntry entry;
  final double size;

  static const _palette = [
    Color(0xFF3D5AFE), Color(0xFF00897B), Color(0xFFD81B60), Color(0xFF8E24AA),
    Color(0xFFF4511E), Color(0xFF3949AB), Color(0xFF00ACC1), Color(0xFF7CB342),
    Color(0xFF6D4C41), Color(0xFF5E35B1),
  ];

  @override
  Widget build(BuildContext context) {
    final title = entry.title.trim();
    final base = _palette[title.hashCode.abs() % _palette.length];
    final dark = Theme.of(context).brightness == Brightness.dark;
    final useIcon = entry.category != EntryCategory.login || title.isEmpty;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: base.withValues(alpha: dark ? 0.28 : 0.14),
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: useIcon
          ? Icon(entry.category.icon, size: size * 0.5, color: dark ? base.withValues(alpha: 1) : base)
          : Text(
              title.characters.first.toUpperCase(),
              style: TextStyle(
                fontSize: size * 0.42,
                fontWeight: FontWeight.w700,
                color: dark ? Color.lerp(base, Colors.white, 0.35) : base,
              ),
            ),
    );
  }
}

/// Friendly empty-state block.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.message, this.action});
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: t.colorScheme.primaryContainer.withValues(alpha: 0.5),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 40, color: t.colorScheme.primary),
            ),
            const SizedBox(height: 20),
            Text(title, style: t.textTheme.titleMedium, textAlign: TextAlign.center),
            if (message != null) ...[
              const SizedBox(height: 8),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
              ),
            ],
            if (action != null) ...[const SizedBox(height: 20), action!],
          ],
        ),
      ),
    );
  }
}

/// Section header used in lists and settings.
class SectionLabel extends StatelessWidget {
  const SectionLabel(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
      child: Text(
        text.toUpperCase(),
        style: t.textTheme.labelMedium?.copyWith(
          color: t.colorScheme.primary,
          letterSpacing: 1.1,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

void showToast(BuildContext context, String msg, {IconData icon = Icons.check_circle_rounded}) {
  final m = ScaffoldMessenger.of(context);
  m.hideCurrentSnackBar();
  m.showSnackBar(SnackBar(
    duration: const Duration(seconds: 2),
    content: Row(children: [
      Icon(icon, size: 20, color: Theme.of(context).colorScheme.inversePrimary),
      const SizedBox(width: 12),
      Expanded(child: Text(msg)),
    ]),
  ));
}

/// New password + confirmation with a strength meter. Wrap in a [Form].
class NewPasswordFields extends StatefulWidget {
  const NewPasswordFields({
    super.key,
    required this.password,
    required this.confirm,
    required this.onSubmitted,
    this.label = 'New master password',
    this.confirmLabel = 'Confirm new password',
  });

  final TextEditingController password;
  final TextEditingController confirm;
  final VoidCallback onSubmitted;
  final String label;
  final String confirmLabel;

  @override
  State<NewPasswordFields> createState() => _NewPasswordFieldsState();
}

class _NewPasswordFieldsState extends State<NewPasswordFields> {
  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PasswordField(
            controller: widget.password,
            label: widget.label,
            textInputAction: TextInputAction.next,
            onChanged: (_) => setState(() {}),
            validator: (v) => (v == null || v.length < 8) ? 'Use at least 8 characters' : null,
          ),
          const SizedBox(height: 10),
          StrengthBar(password: widget.password.text),
          const SizedBox(height: 16),
          PasswordField(
            controller: widget.confirm,
            label: widget.confirmLabel,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => widget.onSubmitted(),
            validator: (v) => v != widget.password.text ? 'Passwords do not match' : null,
          ),
        ],
      );
}

/// Full-width primary button that shows a spinner while [busy].
class BusyButton extends StatelessWidget {
  const BusyButton({super.key, required this.label, required this.busy, required this.onPressed});
  final String label;
  final bool busy;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
        onPressed: busy ? null : onPressed,
        child: busy
            ? const SizedBox.square(
                dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.4))
            : Text(label),
      );
}

/// Inline error message.
class ErrorNotice extends StatelessWidget {
  const ErrorNotice(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cs.errorContainer.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(children: [
        Icon(Icons.error_outline_rounded, color: cs.onErrorContainer, size: 20),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: TextStyle(color: cs.onErrorContainer))),
      ]),
    );
  }
}

/// "1m 05s" style countdown text.
String formatWait(DateTime until) {
  final d = until.difference(DateTime.now());
  final m = d.inMinutes, s = d.inSeconds % 60;
  return m > 0 ? '${m}m ${s.toString().padLeft(2, '0')}s' : '${s}s';
}

/// Input for a security answer. Visible, so typos are easy to spot, but kept
/// out of keyboard suggestions.
class AnswerField extends StatelessWidget {
  const AnswerField({super.key, required this.controller, this.enabled = true, this.validator});
  final TextEditingController controller;
  final bool enabled;
  final FormFieldValidator<String>? validator;

  @override
  Widget build(BuildContext context) => TextFormField(
        controller: controller,
        enabled: enabled,
        autocorrect: false,
        enableSuggestions: false,
        enableIMEPersonalizedLearning: false,
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(hintText: 'Answer'),
        validator:
            validator ?? (v) => (v == null || v.trim().isEmpty) ? 'Enter your answer' : null,
      );
}
