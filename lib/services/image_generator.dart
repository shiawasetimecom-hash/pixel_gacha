import 'dart:math';
import 'package:flutter/material.dart';
import '../data/palette.dart';

const int gridSize = 32;

// レアリティ定義
enum Rarity {
  common,
  uncommon,
  rare,
  epic,
  legendary;

  String get label {
    switch (this) {
      case Rarity.common:    return 'COMMON';
      case Rarity.uncommon:  return 'UNCOMMON';
      case Rarity.rare:      return 'RARE';
      case Rarity.epic:      return 'EPIC';
      case Rarity.legendary: return 'LEGENDARY';
    }
  }

  String get stars {
    switch (this) {
      case Rarity.common:    return '★';
      case Rarity.uncommon:  return '★★';
      case Rarity.rare:      return '★★★';
      case Rarity.epic:      return '★★★★';
      case Rarity.legendary: return '★★★★★';
    }
  }

  Color get color {
    switch (this) {
      case Rarity.common:    return const Color(0xFF94b0c2);
      case Rarity.uncommon:  return const Color(0xFF6abe30);
      case Rarity.rare:      return const Color(0xFF5b6ee1);
      case Rarity.epic:      return const Color(0xFF9e4dc0);
      case Rarity.legendary: return const Color(0xFFfbf236);
    }
  }

  static Rarity fromString(String s) =>
      Rarity.values.firstWhere((r) => r.name == s, orElse: () => Rarity.common);
}

// UUID文字列を決定論的なint seedに変換
int uuidToSeed(String uuid) {
  final cleaned = uuid.replaceAll('-', '');
  int seed = 0;
  for (int i = 0; i < cleaned.length; i++) {
    seed = (seed * 31 + cleaned.codeUnitAt(i)) & 0x7FFFFFFF;
  }
  return seed;
}

// UUIDからレアリティを決定（確率: C70% UC20% R7% E2.5% L0.5%）
Rarity getRarity(String uuid) {
  final value = uuidToSeed(uuid) % 1000;
  if (value < 700) return Rarity.common;
  if (value < 900) return Rarity.uncommon;
  if (value < 970) return Rarity.rare;
  if (value < 995) return Rarity.epic;
  return Rarity.legendary;
}

// N色をパレットから選ぶ
List<Color> _pickColors(Random random, int count) {
  final shuffled = List<Color>.from(palette64)..shuffle(random);
  return shuffled.take(count).toList();
}

// Common: 完全ランダム64色
List<Color> _generateNoise(Random random) {
  return List.generate(
    gridSize * gridSize,
    (_) => palette64[random.nextInt(palette64.length)],
  );
}

// Uncommon: 4色限定ランダム
List<Color> _generateLimitedPalette(Random random, int colorCount) {
  final colors = _pickColors(random, colorCount);
  return List.generate(
    gridSize * gridSize,
    (_) => colors[random.nextInt(colors.length)],
  );
}

// Rare: 左右対称
List<Color> _generateHorizontalSymmetry(Random random) {
  final pixels = List<Color>.filled(gridSize * gridSize, Colors.black);
  for (int y = 0; y < gridSize; y++) {
    for (int x = 0; x < gridSize ~/ 2; x++) {
      final color = palette64[random.nextInt(palette64.length)];
      pixels[y * gridSize + x] = color;
      pixels[y * gridSize + (gridSize - 1 - x)] = color;
    }
  }
  return pixels;
}

// Epic / Legendary: 4方向対称 + 色数制限
List<Color> _generateFullSymmetry(Random random, int colorCount) {
  final colors = _pickColors(random, colorCount);
  final pixels = List<Color>.filled(gridSize * gridSize, Colors.black);
  final half = gridSize ~/ 2;
  for (int y = 0; y < half; y++) {
    for (int x = 0; x < half; x++) {
      final color = colors[random.nextInt(colors.length)];
      pixels[y * gridSize + x] = color;
      pixels[y * gridSize + (gridSize - 1 - x)] = color;
      pixels[(gridSize - 1 - y) * gridSize + x] = color;
      pixels[(gridSize - 1 - y) * gridSize + (gridSize - 1 - x)] = color;
    }
  }
  return pixels;
}

// UUID → 32×32 ピクセルカラーリスト（同じUUIDは常に同じ結果・完全ランダム）
List<Color> generatePixels(String uuid) {
  return _generateNoise(Random(uuidToSeed(uuid)));
}

// モード対応版：指定パレットからランダム生成
List<Color> generatePixelsForMode(String uuid, List<Color> palette) {
  final random = Random(uuidToSeed(uuid));
  return List.generate(
    gridSize * gridSize,
    (_) => palette[random.nextInt(palette.length)],
  );
}
