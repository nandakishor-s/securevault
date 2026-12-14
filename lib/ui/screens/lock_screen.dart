import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/device_key_store.dart';
import '../../core/vault_controller.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'reset_password_screen.dart';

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

  Future<void> _forgot() async {
    final c = VaultScope.read(context);
    if (c.recoveryEnabled) {
      await Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const ResetPasswordScreen()));
      return;
    }
    final unlock = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Forgot master password?'),
        content: Text(c.deviceUnlockEnabled
            ? 'Unlock with your phone lock, then go to Settings > Change master password. '
                'You will set security questions first, then choose a new password.'
            : 'Account recovery was not set up on this phone, so the password cannot be reset. '
                'If you have a backup file, reinstall the app and restore it.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(c.deviceUnlockEnabled ? 'Cancel' : 'OK'),
          ),
          if (c.deviceUnlockEnabled)
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(88, 44)),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Use phone lock'),
            ),
        ],
      ),
    );
    if (unlock == true && mounted) await _unlockDevice();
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
                            child: ErrorNotice(throttled
                                ? 'Too many wrong attempts. Try again in ${formatWait(until)}.'
                                : _error!),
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
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _busy ? null : _forgot,
                    child: const Text('Forgot password?'),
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
