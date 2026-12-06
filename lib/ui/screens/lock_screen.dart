import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/device_key_store.dart';
import '../../core/vault_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';

class LockScreen extends StatefulWidget {
  const LockScreen({super.key});

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final _pw = TextEditingController();
  final _focus = FocusNode();
  bool _busy = false;
  String? _error;
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    // Offer phone-lock unlock straight away when it's enabled.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final c = VaultScope.read(context);
      if (c.deviceUnlockEnabled) _unlockDevice();
      _startTickerIfThrottled();
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _pw.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _startTickerIfThrottled() {
    _ticker?.cancel();
    if (VaultScope.read(context).lockedUntil == null) return;
    _ticker = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      if (VaultScope.read(context).lockedUntil == null) {
        t.cancel();
        _error = null;
      }
      setState(() {});
    });
  }

  Future<void> _unlockPassword() async {
    if (_pw.text.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final r = await VaultScope.read(context).unlockWithPassword(_pw.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      switch (r) {
        case UnlockOk():
          _pw.clear();
        case UnlockWrongPassword(:final attemptsBeforeDelay):
          _pw.clear();
          _error = attemptsBeforeDelay > 0 && attemptsBeforeDelay <= 3
              ? 'Wrong password. $attemptsBeforeDelay attempt${attemptsBeforeDelay == 1 ? '' : 's'} left before a delay.'
              : 'Wrong password';
          _focus.requestFocus();
        case UnlockThrottled():
          _pw.clear();
          _error = null;
          _startTickerIfThrottled();
        case UnlockDeviceFailed():
          break;
      }
    });
  }

  Future<void> _unlockDevice() async {
    if (_busy) return;
    setState(() => _busy = true);
    final r = await VaultScope.read(context).unlockWithDevice();
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (r case UnlockDeviceFailed(:final error)) {
        _error = switch (error) {
          DeviceUnlockError.cancelled => null,
          DeviceUnlockError.keyInvalidated =>
            'Your phone lock changed. Unlock with your master password, then turn phone-lock unlock on again in Settings.',
          _ => 'Phone-lock unlock failed. Use your master password.',
        };
      }
    });
  }

  String _fmt(Duration d) {
    final m = d.inMinutes, s = d.inSeconds % 60;
    return m > 0 ? '${m}m ${s.toString().padLeft(2, '0')}s' : '${s}s';
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final c = VaultScope.of(context);
    final until = c.lockedUntil;
    final throttled = until != null;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Constrained(
              maxWidth: 420,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: BrandMark(size: 80)),
                  const SizedBox(height: 28),
                  Text('SecureVault',
                      textAlign: TextAlign.center,
                      style: t.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text('Your vault is locked',
                      textAlign: TextAlign.center,
                      style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 36),
                  PasswordField(
                    controller: _pw,
                    label: 'Master password',
                    enabled: !throttled && !_busy,
                    textInputAction: TextInputAction.go,
                    onSubmitted: (_) => _unlockPassword(),
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    child: (throttled || _error != null)
                        ? Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: _Notice(
                              text: throttled
                                  ? 'Too many wrong attempts. Try again in ${_fmt(until.difference(DateTime.now()))}.'
                                  : _error!,
                            ),
                          )
                        : const SizedBox(width: double.infinity),
                  ),
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: (_busy || throttled) ? null : _unlockPassword,
                    child: _busy
                        ? const SizedBox.square(
                            dimension: 22, child: CircularProgressIndicator(strokeWidth: 2.4))
                        : const Text('Unlock'),
                  ),
                  if (c.deviceUnlockEnabled) ...[
                    const SizedBox(height: 14),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _unlockDevice,
                      icon: const Icon(Icons.fingerprint_rounded),
                      label: const Text('Use phone lock'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text});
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
