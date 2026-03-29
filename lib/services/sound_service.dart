import 'dart:io';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';

/// チップチューン音をDartで生成してリアルタイム再生するサービス
class SoundService {
  static final SoundService _instance = SoundService._();
  factory SoundService() => _instance;
  SoundService._();

  bool _initialized = false;
  bool _muted = false;
  int _lastLevel = -1;

  // ドレミファソラシド（C4〜C5）の周波数
  static const List<double> _scale = [
    261.6, 293.7, 329.6, 349.2, 392.0, 440.0, 493.9, 523.3,
  ];

  // ファンファーレ: C5 → E5 → G5
  static const List<double> _fanfare = [523.3, 659.3, 784.0];

  // 各音程ごとに専用プレイヤーを用意（同時発音対応）
  late final List<AudioPlayer> _tickPlayers;
  late final List<AudioPlayer> _fanfarePlayers;
  final List<String> _tickPaths = [];
  final List<String> _fanfarePaths = [];

  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;

    _tickPlayers = List.generate(_scale.length, (_) => AudioPlayer());
    _fanfarePlayers = List.generate(_fanfare.length, (_) => AudioPlayer());

    final dir = await getTemporaryDirectory();

    // ビープ音を事前生成（ドレミファソラシド）
    for (int i = 0; i < _scale.length; i++) {
      final path = '${dir.path}/tick_$i.wav';
      await File(path).writeAsBytes(_makeSquareWave(_scale[i], 0.08));
      _tickPaths.add(path);
    }

    // ファンファーレ音を事前生成
    for (int i = 0; i < _fanfare.length; i++) {
      final path = '${dir.path}/fanfare_$i.wav';
      final dur = (i == _fanfare.length - 1) ? 0.55 : 0.14;
      await File(path).writeAsBytes(_makeSquareWave(_fanfare[i], dur, amplitude: 0.35));
      _fanfarePaths.add(path);
    }
  }

  void reset() => _lastLevel = -1;
  void setMuted(bool v) => _muted = v;
  bool get muted => _muted;

  /// アニメーション進行度（0.0〜1.0）に応じてビープ音を鳴らす
  Future<void> playTick(double progress) async {
    if (_muted || !_initialized) return;
    final level = (progress * _scale.length).floor().clamp(0, _scale.length - 1);
    if (level <= _lastLevel) return;
    _lastLevel = level;
    try {
      await _tickPlayers[level].stop();
      await _tickPlayers[level].play(DeviceFileSource(_tickPaths[level]));
    } catch (_) {}
  }

  /// 完成時のファンファーレ（ドミソ上昇アルペジオ）
  Future<void> playComplete() async {
    if (_muted || !_initialized) return;
    for (int i = 0; i < _fanfarePaths.length; i++) {
      try {
        await _fanfarePlayers[i].play(DeviceFileSource(_fanfarePaths[i]));
      } catch (_) {}
      if (i < _fanfarePaths.length - 1) {
        await Future.delayed(const Duration(milliseconds: 110));
      }
    }
  }

  // ========== WAV生成 ==========

  /// スクエアウェーブ（ファミコン風）のWAVバイト列を生成
  static Uint8List _makeSquareWave(
    double frequency,
    double durationSec, {
    double amplitude = 0.28,
  }) {
    const sampleRate = 22050;
    final numSamples = (sampleRate * durationSec).round();
    final bd = ByteData(44 + numSamples * 2);

    _str(bd, 0, 'RIFF');
    bd.setUint32(4, 36 + numSamples * 2, Endian.little);
    _str(bd, 8, 'WAVE');
    _str(bd, 12, 'fmt ');
    bd.setUint32(16, 16, Endian.little); // fmt chunk size
    bd.setUint16(20, 1, Endian.little);  // PCM
    bd.setUint16(22, 1, Endian.little);  // mono
    bd.setUint32(24, sampleRate, Endian.little);
    bd.setUint32(28, sampleRate * 2, Endian.little); // byte rate
    bd.setUint16(32, 2, Endian.little);  // block align
    bd.setUint16(34, 16, Endian.little); // bits per sample
    _str(bd, 36, 'data');
    bd.setUint32(40, numSamples * 2, Endian.little);

    for (int i = 0; i < numSamples; i++) {
      final t = i / sampleRate;
      // スクエアウェーブ（50%デューティ）
      final wave = ((t * frequency) % 1.0) < 0.5 ? 1.0 : -1.0;
      // フェードアウト（クリックノイズ防止）
      final fade = i > numSamples * 0.75
          ? (numSamples - i) / (numSamples * 0.25)
          : 1.0;
      final sample = (wave * amplitude * fade * 32767)
          .round()
          .clamp(-32768, 32767);
      bd.setInt16(44 + i * 2, sample, Endian.little);
    }

    return bd.buffer.asUint8List();
  }

  static void _str(ByteData bd, int offset, String s) {
    for (int i = 0; i < s.length; i++) {
      bd.setUint8(offset + i, s.codeUnitAt(i));
    }
  }
}
