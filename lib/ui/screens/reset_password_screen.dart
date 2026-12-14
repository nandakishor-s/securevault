import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/device_key_store.dart';
import '../../core/vault_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Changing or resetting the master password: phone lock, then security questions, then a new
/// password. The step shown always follows [VaultController.recoveryStage], so
/// leaving the app drops back to the start.
class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({super.key, this.title = 'Reset password'});
  final String title;

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _answers = <TextEditingController>[];
  final _new = TextEditingController();
  final _confirm = TextEditingController();
  late final VaultController _c = VaultScope.read(context);
  Timer? _ticker;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _c.addListener(_onController);
    // Keeps the countdown moving after too many wrong answers.
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_c.recoveryLockedUntil != null) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _c.removeListener(_onController);
    // Not during the build phase: cancelling notifies the widget tree.
    scheduleMicrotask(_c.cancelRecovery);
    for (final a in _answers) {
      a.dispose();
    }
    _new.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _onController() {
    if (_c.recoveryStage != RecoveryStage.idle) return;
    for (final a in _answers) {
      a.clear();
    }
    _new.clear();
    _confirm.clear();
  }

  Future<void> _run(Future<void> Function() step) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await step();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verifyPhone() => _run(() async {
        try {
          await _c.startRecovery();
          while (_answers.length < _c.recoveryQuestionList.length) {
            _answers.add(TextEditingController());
          }
        } on DeviceUnlockException catch (e) {
          _error = switch (e.error) {
            DeviceUnlockError.cancelled => null,
            DeviceUnlockError.keyInvalidated =>
              'Your phone lock was removed or changed. Unlock the vault, then set up account '
                  'recovery again in Settings.',
            _ => 'Could not verify your phone lock. Try again.',
          };
        }
      });

  Future<void> _checkAnswers() => _run(() async {
        if (!_formKey.currentState!.validate()) return;
        final r = await _c.answerRecovery([for (final a in _answers) a.text]);
        _error = switch (r) {
          RecoveryWrongAnswers(:final attemptsBeforeDelay) =>
            'One or more answers are wrong. $attemptsBeforeDelay '
                'attempt${attemptsBeforeDelay == 1 ? '' : 's'} left.',
          RecoveryExpired() => 'This took too long. Please start again.',
          _ => null,
        };
      });

  Future<void> _save() => _run(() async {
        if (!_formKey.currentState!.validate()) return;
        final nav = Navigator.of(context);
        final wasUnlocked = _c.status == VaultStatus.unlocked;
        final r = await _c.finishRecovery(_new.text);
        if (!mounted) return;
        if (r is RecoveryOk) {
          // From the lock screen, the vault opening is confirmation enough.
          if (wasUnlocked) showToast(context, 'Master password changed');
          nav.pop();
        } else {
          _error = 'This took too long. Please start again.';
        }
      });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final c = VaultScope.of(context);
    final stage = c.recoveryStage;
    final until = stage == RecoveryStage.questions ? c.recoveryLockedUntil : null;
    final error = until != null
        ? 'Too many wrong answers. Try again in ${formatWait(until)}.'
        : _error;

    final (title, body, fields, label, action) = switch (stage) {
      RecoveryStage.idle => (
          'Confirm it\'s you',
          'Use your fingerprint or phone password. Then answer your security questions.',
          const <Widget>[],
          'Continue',
          _verifyPhone,
        ),
      RecoveryStage.questions => (
          'Security questions',
          'Capital letters, spaces and punctuation don\'t matter.',
          [
            for (final (i, q) in c.recoveryQuestionList.indexed)
              if (i < _answers.length) ...[
                Text(q, style: t.textTheme.titleSmall),
                const SizedBox(height: 8),
                AnswerField(controller: _answers[i], enabled: !_busy && until == null),
                const SizedBox(height: 18),
              ],
          ],
          'Continue',
          _checkAnswers,
        ),
      RecoveryStage.newPassword => (
          'New master password',
          'Your saved items stay as they are.',
          [
            NewPasswordFields(password: _new, confirm: _confirm, onSubmitted: _save),
            const SizedBox(height: 24),
          ],
          c.status == VaultStatus.unlocked ? 'Save' : 'Save and unlock',
          _save,
        ),
    };

    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          child: Constrained(
            maxWidth: 480,
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Progress(step: stage.index + 1, total: RecoveryStage.values.length),
                  const SizedBox(height: 24),
                  Text(title,
                      style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Text(body,
                      style: t.textTheme.bodyMedium
                          ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 24),
                  ...fields,
                  if (error != null) ...[ErrorNotice(error), const SizedBox(height: 18)],
                  BusyButton(
                    label: label,
                    busy: _busy,
                    onPressed: until != null ? null : action,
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

class _Progress extends StatelessWidget {
  const _Progress({required this.step, required this.total});
  final int step;
  final int total;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Step $step of $total',
      child: Row(children: [
        for (var i = 1; i <= total; i++) ...[
          if (i > 1) const SizedBox(width: 6),
          Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              height: 4,
              decoration: BoxDecoration(
                color: i <= step ? cs.primary : cs.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ],
      ]),
    );
  }
}
