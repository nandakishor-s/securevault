import 'dart:async';

import 'package:flutter/services.dart';

/// Small native bridge (Android): sensitive clipboard + device-lock status.
class PlatformBridge {
  PlatformBridge._();

  static const _ch = MethodChannel('securevault/platform');
  static Timer? _clipTimer;

  /// Copies [text] marked as sensitive (hidden from clipboard previews on
  /// Android 13+) and wipes it after [clearAfter].
  static Future<void> copySecret(String text, Duration clearAfter) async {
    try {
      await _ch.invokeMethod('copySensitive', {'text': text});
    } on MissingPluginException {
      await Clipboard.setData(ClipboardData(text: text));
    }
    _clipTimer?.cancel();
    _clipTimer = Timer(clearAfter, clearClipboard);
  }

  static Future<void> clearClipboard() async {
    _clipTimer?.cancel();
    _clipTimer = null;
    try {
      await _ch.invokeMethod('clearClipboard');
    } on MissingPluginException {
      await Clipboard.setData(const ClipboardData(text: ''));
    }
  }

  static bool get hasPendingClip => _clipTimer != null;

  /// Whether the phone has a screen lock (PIN / pattern / password) set,
  /// and whether it can be used to protect app keys (Android 11+, iOS).
  static Future<({bool secure, bool credentialAllowed})> deviceLockStatus() async {
    try {
      final r = await _ch.invokeMapMethod<String, dynamic>('deviceLockStatus');
      return (
        secure: r?['secure'] as bool? ?? false,
        credentialAllowed: r?['credentialAllowed'] as bool? ?? false,
      );
    } on MissingPluginException {
      return (secure: true, credentialAllowed: true); // iOS: passcode via Keychain
    }
  }
}
