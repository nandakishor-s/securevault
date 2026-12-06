import 'package:flutter/material.dart';

import '../../core/vault_controller.dart';
import 'common.dart';

/// Covers the app while it is in the app switcher so no secrets are visible.
/// (Android additionally blocks screenshots/recents via FLAG_SECURE.)
class PrivacyShield extends StatelessWidget {
  const PrivacyShield({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final hidden = VaultScope.of(context).obscured;
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        if (hidden)
          ColoredBox(
            color: Theme.of(context).colorScheme.surface,
            child: const Center(child: BrandMark(size: 84)),
          ),
      ],
    );
  }
}
