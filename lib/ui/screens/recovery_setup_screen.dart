import 'package:flutter/material.dart';

import '../../core/device_key_store.dart';
import '../../core/recovery.dart';
import '../../core/vault_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Choose security questions for resetting a forgotten master password.
class RecoverySetupScreen extends StatefulWidget {
  const RecoverySetupScreen({super.key});

  @override
  State<RecoverySetupScreen> createState() => _RecoverySetupScreenState();
}

class _RecoverySetupScreenState extends State<RecoverySetupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _questions = recoveryQuestions.take(recoveryQuestionCount).toList();
  final _answers = List.generate(recoveryQuestionCount, (_) => TextEditingController());
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final a in _answers) {
      a.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await VaultScope.read(context).setUpRecovery(_questions, [for (final a in _answers) a.text]);
      if (!mounted) return;
      showToast(context, 'Account recovery is on');
      Navigator.of(context).pop(true);
    } on DeviceUnlockException catch (e) {
      if (e.error != DeviceUnlockError.cancelled) {
        _error = 'Could not verify your phone lock. Try again.';
      }
    } catch (_) {
      _error = 'Could not save your answers. Try again.';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String? _validate(int i, String? v) {
    final a = RecoveryData.normalize(v ?? '');
    if (a.length < 2) return 'Enter an answer';
    for (var j = 0; j < i; j++) {
      if (RecoveryData.normalize(_answers[j].text) == a) return 'Use a different answer';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Account recovery')),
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
                  Text(
                    'If you forget your master password, these answers and your phone lock '
                    'together let you set a new one. Pick answers other people can\'t guess.',
                    style:
                        t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 24),
                  for (var i = 0; i < recoveryQuestionCount; i++) ...[
                    DropdownButtonFormField<String>(
                      value: _questions[i],
                      isExpanded: true,
                      borderRadius: BorderRadius.circular(14),
                      decoration: InputDecoration(labelText: 'Question ${i + 1}'),
                      items: [
                        for (final q in recoveryQuestions)
                          if (q == _questions[i] || !_questions.contains(q))
                            DropdownMenuItem(
                              value: q,
                              child: Text(q, overflow: TextOverflow.ellipsis),
                            ),
                      ],
                      onChanged: _busy ? null : (q) => setState(() {
                            _questions[i] = q!;
                            _answers[i].clear();
                          }),
                    ),
                    const SizedBox(height: 10),
                    AnswerField(
                      controller: _answers[i],
                      enabled: !_busy,
                      validator: (v) => _validate(i, v),
                    ),
                    const SizedBox(height: 24),
                  ],
                  if (_error != null) ...[ErrorNotice(_error!), const SizedBox(height: 18)],
                  BusyButton(label: 'Save', busy: _busy, onPressed: _save),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
