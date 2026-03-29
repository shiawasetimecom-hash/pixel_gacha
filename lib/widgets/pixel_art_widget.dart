import 'package:flutter/material.dart';
import '../services/image_generator.dart';
import '../models/gacha_mode.dart';

class PixelArtWidget extends StatelessWidget {
  final String uuid;
  final double size;
  final GlobalKey? repaintKey;
  final String modeId;

  const PixelArtWidget({
    super.key,
    required this.uuid,
    this.size = 300,
    this.repaintKey,
    this.modeId = 'color_64',
  });

  @override
  Widget build(BuildContext context) {
    final mode = GachaModes.fromId(modeId);
    final pixels = generatePixelsForMode(uuid, mode.palette);
    final child = SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _PixelArtPainter(pixels)),
    );

    if (repaintKey != null) {
      return RepaintBoundary(key: repaintKey, child: child);
    }
    return child;
  }
}

class _PixelArtPainter extends CustomPainter {
  final List<Color> pixels;

  _PixelArtPainter(this.pixels);

  @override
  void paint(Canvas canvas, Size size) {
    final pixelSize = size.width / gridSize;
    final paint = Paint()..isAntiAlias = false;

    for (int y = 0; y < gridSize; y++) {
      for (int x = 0; x < gridSize; x++) {
        paint.color = pixels[y * gridSize + x];
        canvas.drawRect(
          Rect.fromLTWH(x * pixelSize, y * pixelSize, pixelSize, pixelSize),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_PixelArtPainter oldDelegate) =>
      pixels != oldDelegate.pixels;
}
