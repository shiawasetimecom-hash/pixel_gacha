import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'dart:io';
import 'dart:typed_data';

class ShareService {
  Future<void> sharePixelArt(
    GlobalKey repaintKey,
    int serialNo, {
    String watermarkText = '',
  }) async {
    try {
      final boundary =
          repaintKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) return;

      final image = await boundary.toImage(pixelRatio: 4.0);
      final bytes = await _applyWatermark(image, watermarkText);

      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/pixel_art_${serialNo.toString().padLeft(4, '0')}.png');
      await file.writeAsBytes(bytes);

      await Share.shareXFiles(
        [XFile(file.path)],
        text: 'Check out my Pixel Art #${serialNo.toString().padLeft(4, '0')}! 🎨\n#PixelGacha',
      );
    } catch (_) {}
  }

  Future<Uint8List> _applyWatermark(ui.Image image, String text) async {
    final w = image.width.toDouble();
    final h = image.height.toDouble();

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, w, h));

    // 元画像を描画
    canvas.drawImage(image, Offset.zero, Paint());

    // ウォーターマーク描画
    if (text.isNotEmpty) {
      final textStyle = TextStyle(
        color: Colors.white.withOpacity(0.25),
        fontSize: w * 0.065,
        fontWeight: FontWeight.bold,
        letterSpacing: 1.5,
      );
      final textPainter = TextPainter(
        text: TextSpan(text: text, style: textStyle),
        textDirection: TextDirection.ltr,
      );
      textPainter.layout();

      final tw = textPainter.width;
      final th = textPainter.height;

      canvas.save();
      canvas.translate(w / 2, h / 2);
      canvas.rotate(-0.45); // 約-26度

      // タイル状に繰り返し配置
      for (double y = -h * 1.5; y < h * 1.5; y += th * 3.5) {
        for (double x = -w * 1.5; x < w * 1.5; x += tw + w * 0.12) {
          textPainter.paint(canvas, Offset(x, y));
        }
      }
      canvas.restore();
    }

    final picture = recorder.endRecording();
    final watermarked = await picture.toImage(image.width, image.height);
    final byteData = await watermarked.toByteData(format: ui.ImageByteFormat.png);
    return byteData!.buffer.asUint8List();
  }
}
