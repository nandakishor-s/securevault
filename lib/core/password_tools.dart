import 'dart:math';

import 'package:flutter/material.dart';

class GeneratorOptions {
  const GeneratorOptions({
    this.length = 20,
    this.upper = true,
    this.lower = true,
    this.digits = true,
    this.symbols = true,
    this.avoidAmbiguous = true,
  });

  final int length;
  final bool upper, lower, digits, symbols, avoidAmbiguous;

  GeneratorOptions copyWith({
    int? length,
    bool? upper,
    bool? lower,
    bool? digits,
    bool? symbols,
    bool? avoidAmbiguous,
  }) =>
      GeneratorOptions(
        length: length ?? this.length,
        upper: upper ?? this.upper,
        lower: lower ?? this.lower,
        digits: digits ?? this.digits,
        symbols: symbols ?? this.symbols,
        avoidAmbiguous: avoidAmbiguous ?? this.avoidAmbiguous,
      );

  int get enabledSets => [upper, lower, digits, symbols].where((b) => b).length;
}

class PasswordGenerator {
  PasswordGenerator._();
  static final Random _rng = Random.secure();

  static const _upper = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  static const _lower = 'abcdefghijklmnopqrstuvwxyz';
  static const _digits = '0123456789';
  static const _symbols = r'!@#$%^&*()-_=+[]{};:,.?/~';
  static const _ambiguous = 'Il1O0o|';

  /// Cryptographically random password with at least one character from
  /// every selected group.
  static String generate(GeneratorOptions o) {
    String clean(String s) => o.avoidAmbiguous
        ? s.split('').where((c) => !_ambiguous.contains(c)).join()
        : s;
    final sets = <String>[
      if (o.upper) clean(_upper),
      if (o.lower) clean(_lower),
      if (o.digits) clean(_digits),
      if (o.symbols) _symbols,
    ];
    if (sets.isEmpty) sets.add(clean(_lower));
    final all = sets.join();
    final len = max(o.length, sets.length);
    final chars = <String>[
      for (final s in sets) s[_rng.nextInt(s.length)],
      for (var i = sets.length; i < len; i++) all[_rng.nextInt(all.length)],
    ];
    for (var i = chars.length - 1; i > 0; i--) {
      final j = _rng.nextInt(i + 1);
      final t = chars[i];
      chars[i] = chars[j];
      chars[j] = t;
    }
    return chars.join();
  }
}

enum Strength {
  empty('', 0),
  veryWeak('Very weak', 1),
  weak('Weak', 2),
  fair('Fair', 3),
  strong('Strong', 4),
  excellent('Excellent', 5);

  const Strength(this.label, this.level);
  final String label;
  final int level;

  Color color(ColorScheme cs) => switch (this) {
        Strength.empty => cs.outlineVariant,
        Strength.veryWeak || Strength.weak => cs.error,
        Strength.fair => const Color(0xFFE0A100),
        Strength.strong => const Color(0xFF2E9E5B),
        Strength.excellent => const Color(0xFF1B8A4C),
      };
}

class StrengthMeter {
  StrengthMeter._();

  static const _common = [
    'password', 'qwerty', '123456', 'letmein', 'welcome', 'admin', 'iloveyou',
    'monkey', 'dragon', 'abc123', 'football', 'master', 'login', 'secret',
  ];

  /// Rough entropy estimate (bits) with penalties for common patterns.
  static double entropy(String p) {
    if (p.isEmpty) return 0;
    var pool = 0;
    if (RegExp('[a-z]').hasMatch(p)) pool += 26;
    if (RegExp('[A-Z]').hasMatch(p)) pool += 26;
    if (RegExp('[0-9]').hasMatch(p)) pool += 10;
    if (RegExp('[^a-zA-Z0-9]').hasMatch(p)) pool += 33;
    final unique = p.split('').toSet().length;
    // Repeated characters add little; count them at reduced weight.
    final effLen = unique + (p.length - unique) * 0.35;
    var bits = effLen * (log(pool) / ln2);
    final lower = p.toLowerCase();
    if (_common.any(lower.contains)) bits *= 0.45;
    if (RegExp(r'(0123|1234|2345|3456|4567|5678|6789|abcd|bcde|cdef|qwer|asdf)')
        .hasMatch(lower)) {
      bits *= 0.75;
    }
    return bits;
  }

  static Strength evaluate(String p) {
    if (p.isEmpty) return Strength.empty;
    final b = entropy(p);
    if (b < 28) return Strength.veryWeak;
    if (b < 45) return Strength.weak;
    if (b < 60) return Strength.fair;
    if (b < 90) return Strength.strong;
    return Strength.excellent;
  }
}
