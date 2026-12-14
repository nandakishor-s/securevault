import 'package:flutter/material.dart';

import 'crypto.dart';

enum EntryCategory {
  login('Login', Icons.person_outline_rounded),
  card('Card', Icons.credit_card_rounded),
  wifi('Wi-Fi', Icons.wifi_rounded),
  note('Secure note', Icons.sticky_note_2_outlined),
  other('Other', Icons.key_rounded);

  const EntryCategory(this.label, this.icon);
  final String label;
  final IconData icon;

  static EntryCategory parse(String? name) =>
      values.firstWhere((c) => c.name == name, orElse: () => login);
}

@immutable
class VaultEntry {
  const VaultEntry({
    required this.id,
    required this.title,
    this.username = '',
    this.password = '',
    this.url = '',
    this.notes = '',
    this.category = EntryCategory.login,
    this.favorite = false,
    required this.created,
    required this.updated,
  });

  factory VaultEntry.create() {
    final now = DateTime.now();
    final id = VaultCrypto.randomBytes(12)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    return VaultEntry(id: id, title: '', created: now, updated: now);
  }

  factory VaultEntry.fromJson(Map<String, dynamic> j) => VaultEntry(
        id: j['id'] as String,
        title: j['title'] as String? ?? '',
        username: j['user'] as String? ?? '',
        password: j['pass'] as String? ?? '',
        url: j['url'] as String? ?? '',
        notes: j['notes'] as String? ?? '',
        category: EntryCategory.parse(j['cat'] as String?),
        favorite: j['fav'] as bool? ?? false,
        created: DateTime.fromMillisecondsSinceEpoch(j['c'] as int),
        updated: DateTime.fromMillisecondsSinceEpoch(j['u'] as int),
      );

  final String id;
  final String title;
  final String username;
  final String password;
  final String url;
  final String notes;
  final EntryCategory category;
  final bool favorite;
  final DateTime created;
  final DateTime updated;

  VaultEntry copyWith({
    String? title,
    String? username,
    String? password,
    String? url,
    String? notes,
    EntryCategory? category,
    bool? favorite,
    DateTime? updated,
  }) =>
      VaultEntry(
        id: id,
        title: title ?? this.title,
        username: username ?? this.username,
        password: password ?? this.password,
        url: url ?? this.url,
        notes: notes ?? this.notes,
        category: category ?? this.category,
        favorite: favorite ?? this.favorite,
        created: created,
        updated: updated ?? this.updated,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'user': username,
        'pass': password,
        'url': url,
        'notes': notes,
        'cat': category.name,
        'fav': favorite,
        'c': created.millisecondsSinceEpoch,
        'u': updated.millisecondsSinceEpoch,
      };
}

@immutable
class VaultSettings {
  const VaultSettings({
    this.autoLockSeconds = 0,
    this.clipboardClearSeconds = 30,
    this.lastBackup,
    this.recoveryTipHidden = false,
  });

  factory VaultSettings.fromJson(Map<String, dynamic>? j) {
    final lb = j?['lastBackup'] as int?;
    return VaultSettings(
      autoLockSeconds: j?['autoLock'] as int? ?? 0,
      clipboardClearSeconds: j?['clip'] as int? ?? 30,
      lastBackup: lb == null ? null : DateTime.fromMillisecondsSinceEpoch(lb),
      recoveryTipHidden: j?['noRecoveryTip'] as bool? ?? false,
    );
  }

  /// How long the app may stay in the background before locking (0 = at once).
  final int autoLockSeconds;
  final int clipboardClearSeconds;
  final DateTime? lastBackup;

  /// The user dismissed the "set up recovery" card on the home screen.
  final bool recoveryTipHidden;

  VaultSettings copyWith({
    int? autoLockSeconds,
    int? clipboardClearSeconds,
    DateTime? lastBackup,
    bool? recoveryTipHidden,
  }) =>
      VaultSettings(
        autoLockSeconds: autoLockSeconds ?? this.autoLockSeconds,
        clipboardClearSeconds: clipboardClearSeconds ?? this.clipboardClearSeconds,
        lastBackup: lastBackup ?? this.lastBackup,
        recoveryTipHidden: recoveryTipHidden ?? this.recoveryTipHidden,
      );

  Map<String, dynamic> toJson() => {
        'autoLock': autoLockSeconds,
        'clip': clipboardClearSeconds,
        if (recoveryTipHidden) 'noRecoveryTip': true,
        if (lastBackup != null) 'lastBackup': lastBackup!.millisecondsSinceEpoch,
      };
}
