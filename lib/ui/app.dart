import 'package:flutter/material.dart';

import '../core/vault_controller.dart';
import 'screens/home_screen.dart';
import 'screens/lock_screen.dart';
import 'screens/setup_screen.dart';
import 'theme.dart';
import 'widgets/privacy_shield.dart';

class SecureVaultApp extends StatefulWidget {
  const SecureVaultApp({super.key, required this.controller});
  final VaultController controller;

  @override
  State<SecureVaultApp> createState() => _SecureVaultAppState();
}

class _SecureVaultAppState extends State<SecureVaultApp> {
  final _navKey = GlobalKey<NavigatorState>();
  VaultStatus? _last;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onStatus);
  }

  /// When the vault locks, close every open page/dialog so nothing sensitive
  /// stays on screen behind the lock.
  void _onStatus() {
    final s = widget.controller.status;
    if (_last == VaultStatus.unlocked && s != VaultStatus.unlocked) {
      _navKey.currentState?.popUntil((r) => r.isFirst);
    }
    _last = s;
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onStatus);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return VaultScope(
      controller: c,
      child: MaterialApp(
        title: 'SecureVault',
        debugShowCheckedModeBanner: false,
        navigatorKey: _navKey,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        builder: (context, child) => Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (_) => c.userActivity(),
          child: PrivacyShield(child: child!),
        ),
        home: const _Gate(),
      ),
    );
  }
}

class _Gate extends StatelessWidget {
  const _Gate();

  @override
  Widget build(BuildContext context) {
    final status = VaultScope.of(context).status;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      child: switch (status) {
        VaultStatus.loading => const Scaffold(key: ValueKey('loading')),
        VaultStatus.needsSetup => const SetupScreen(key: ValueKey('setup')),
        VaultStatus.locked => const LockScreen(key: ValueKey('lock')),
        VaultStatus.unlocked => const HomeScreen(key: ValueKey('home')),
      },
    );
  }
}
