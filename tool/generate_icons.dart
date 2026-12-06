// Generates the launcher icons from the same shield + gradient used by the
// in-app BrandMark. Run with:  flutter test tool/generate_icons.dart
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:secure_vault/ui/theme.dart';

enum Shape { tile, circle, fullSquare, foreground, background }

final _cs = ColorScheme.fromSeed(seedColor: AppTheme.seed);
const _shield = Icons.shield_rounded;

Future<void> _render(String path, int size, Shape shape) async {
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec);
  final s = size.toDouble();
  final rect = Offset.zero & Size(s, s);
  final gradient = Paint()
    ..shader = ui.Gradient.linear(Offset.zero, Offset(s, s), [_cs.primary, _cs.tertiary]);

  switch (shape) {
    case Shape.tile: // exactly like BrandMark: rounded square, radius 30%
      canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(s * 0.3)), gradient);
    case Shape.circle:
      canvas.drawOval(rect, gradient);
    case Shape.fullSquare: // iOS masks the corners itself
    case Shape.background:
      canvas.drawRect(rect, gradient);
    case Shape.foreground:
      break;
  }

  if (shape != Shape.background) {
    // BrandMark uses a shield at 52% of the tile. Adaptive icons show only the
    // middle 72 of 108 dp, so scale the glyph to the visible area.
    final glyph = shape == Shape.foreground ? s * 0.52 * 72 / 108 : s * 0.52;
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(_shield.codePoint),
        style: TextStyle(fontFamily: 'MaterialIcons', fontSize: glyph, color: Colors.white, height: 1),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset((s - tp.width) / 2, (s - tp.height) / 2));
  }

  final img = await rec.endRecording().toImage(size, size);
  final png = await img.toByteData(format: ui.ImageByteFormat.png);
  File(path)
    ..createSync(recursive: true)
    ..writeAsBytesSync(png!.buffer.asUint8List());
}

void main() {
  testWidgets('generate launcher icons', (tester) async {
    await tester.runAsync(() async {
      final flutterRoot = Platform.environment['FLUTTER_ROOT']!;
      final font = File('$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(font.readAsBytesSync())))).load();

      const res = 'android/app/src/main/res';
      const dens = {'mdpi': 1.0, 'hdpi': 1.5, 'xhdpi': 2.0, 'xxhdpi': 3.0, 'xxxhdpi': 4.0};
      for (final MapEntry(key: d, value: f) in dens.entries) {
        await _render('$res/mipmap-$d/ic_launcher.png', (48 * f).round(), Shape.tile);
        await _render('$res/mipmap-$d/ic_launcher_round.png', (48 * f).round(), Shape.circle);
        await _render('$res/mipmap-$d/ic_launcher_foreground.png', (108 * f).round(), Shape.foreground);
        await _render('$res/mipmap-$d/ic_launcher_background.png', (108 * f).round(), Shape.background);
      }

      const ios = 'ios/Runner/Assets.xcassets/AppIcon.appiconset';
      const iosIcons = {
        '20x20@1x': 20, '20x20@2x': 40, '20x20@3x': 60, '29x29@1x': 29, '29x29@2x': 58,
        '29x29@3x': 87, '40x40@1x': 40, '40x40@2x': 80, '40x40@3x': 120, '60x60@2x': 120,
        '60x60@3x': 180, '76x76@1x': 76, '76x76@2x': 152, '83.5x83.5@2x': 167, '1024x1024@1x': 1024,
      };
      for (final MapEntry(key: n, value: px) in iosIcons.entries) {
        await _render('$ios/Icon-App-$n.png', px, Shape.fullSquare);
      }
      await _render('build/icon_preview.png', 512, Shape.tile);
    });
  });
}
