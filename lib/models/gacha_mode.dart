import 'package:flutter/material.dart';
import '../data/palette.dart';

class GachaLimits {
  final int dailyMax;
  final int naturalMax;
  final int rechargeMinutes;
  final int adPullsPerAd;
  final int maxDailyAds;
  final int multiPullSize;

  const GachaLimits({
    required this.dailyMax,
    required this.naturalMax,
    required this.rechargeMinutes,
    required this.adPullsPerAd,
    required this.maxDailyAds,
    required this.multiPullSize,
  });
}

class GachaMode {
  final String id;
  final String displayName;
  final List<Color> palette;
  final int pixelSize;
  final GachaLimits limits;

  const GachaMode({
    required this.id,
    required this.displayName,
    required this.palette,
    required this.pixelSize,
    required this.limits,
  });
}

class GachaModes {
  static const mono = GachaMode(
    id: 'mono_3',
    displayName: 'MONO',
    palette: [
      Color(0xFF000000),
      Color(0xFF888888),
      Color(0xFFFFFFFF),
    ],
    pixelSize: 32,
    limits: GachaLimits(
      dailyMax: 10,
      naturalMax: 3,
      rechargeMinutes: 480,
      adPullsPerAd: 1,
      maxDailyAds: 10,
      multiPullSize: 3,
    ),
  );

  static const color64 = GachaMode(
    id: 'color_64',
    displayName: '64 COLOR',
    palette: palette64,
    pixelSize: 32,
    limits: GachaLimits(
      dailyMax: 300,
      naturalMax: 48,
      rechargeMinutes: 30,
      adPullsPerAd: 10,
      maxDailyAds: 25,
      multiPullSize: 10,
    ),
  );

  static const List<GachaMode> all = [mono, color64];

  static GachaMode fromId(String id) =>
      all.firstWhere((m) => m.id == id, orElse: () => color64);
}
