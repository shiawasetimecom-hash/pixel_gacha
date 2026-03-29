import 'dart:math';
import 'package:flutter/material.dart';
import '../models/pixel_art_item.dart';
import '../models/gacha_mode.dart';
import '../services/image_generator.dart';
import '../services/sound_service.dart';
import 'gacha_result_screen.dart';

class GachaRevealScreen extends StatefulWidget {
  final List<PixelArtItem> items;

  const GachaRevealScreen({super.key, required this.items});

  @override
  State<GachaRevealScreen> createState() => _GachaRevealScreenState();
}

class _GachaRevealScreenState extends State<GachaRevealScreen>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;
  final _sound = SoundService();

  int _currentIndex = 0;
  late List<Color> _pixels;
  late List<int> _shuffledIndices;
  bool _itemFullyRevealed = false;

  bool get _isMulti => widget.items.length > 1;

  @override
  void initState() {
    super.initState();
    _sound.init(); // WAVファイルを事前生成

    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: _isMulti ? 1000 : 2200),
    );
    _animation = CurvedAnimation(parent: _controller, curve: Curves.easeInCubic);

    // サウンドをアニメーションに同期
    _animation.addListener(() {
      _sound.playTick(_animation.value);
    });

    _prepareItem(_currentIndex);
    _controller.addStatusListener(_onStatus);
    _controller.forward();
  }

  void _prepareItem(int index) {
    final item = widget.items[index];
    final mode = GachaModes.fromId(item.modeId);
    _pixels = generatePixelsForMode(item.uuid, mode.palette);
    final rng = Random(uuidToSeed(item.uuid) ^ 0xDEADBEEF);
    _shuffledIndices = List.generate(gridSize * gridSize, (i) => i)..shuffle(rng);
    _itemFullyRevealed = false;
    _sound.reset(); // 音程レベルをリセット
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) {
      setState(() => _itemFullyRevealed = true);
      _sound.playComplete(); // じゃーん！
      Future.delayed(Duration(milliseconds: _isMulti ? 500 : 800), _advance);
    }
  }

  void _advance() {
    if (!mounted) return;
    if (_currentIndex < widget.items.length - 1) {
      setState(() {
        _currentIndex++;
        _prepareItem(_currentIndex);
      });
      _controller.reset();
      _controller.forward();
    } else {
      _finish();
    }
  }

  void _skipCurrent() {
    _controller.stop();
    setState(() => _itemFullyRevealed = true);
    Future.delayed(const Duration(milliseconds: 200), _advance);
  }

  void _skipAll() {
    _controller.stop();
    _finish();
  }

  void _finish() {
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      PageRouteBuilder(
        pageBuilder: (_, __, ___) => GachaResultScreen(items: widget.items),
        transitionDuration: const Duration(milliseconds: 300),
        transitionsBuilder: (_, anim, __, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
  }

  @override
  void dispose() {
    _controller.removeStatusListener(_onStatus);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final imageSize = MediaQuery.of(context).size.width - 64;

    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            // ヘッダー（ミュートボタン）
            Padding(
              padding: const EdgeInsets.only(top: 8, right: 8),
              child: Align(
                alignment: Alignment.topRight,
                child: StatefulBuilder(
                  builder: (_, setBtn) => IconButton(
                    icon: Icon(
                      _sound.muted ? Icons.volume_off : Icons.volume_up,
                      color: const Color(0xFF555568),
                      size: 20,
                    ),
                    onPressed: () {
                      _sound.setMuted(!_sound.muted);
                      setBtn(() {});
                    },
                  ),
                ),
              ),
            ),

            // プログレスバー（連ガチャのみ）
            if (_isMulti) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Column(
                  children: [
                    Text(
                      '${_currentIndex + 1} / ${widget.items.length}',
                      style: const TextStyle(color: Color(0xFF94b0c2), fontSize: 13, letterSpacing: 2),
                    ),
                    const SizedBox(height: 6),
                    AnimatedBuilder(
                      animation: _controller,
                      builder: (_, __) => LinearProgressIndicator(
                        value: (_currentIndex + _controller.value) / widget.items.length,
                        backgroundColor: const Color(0xFF333333),
                        valueColor: const AlwaysStoppedAnimation(Color(0xFFfbf236)),
                        minHeight: 3,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
            ],

            const Spacer(),

            // ピクセルアート出現アニメーション
            AnimatedBuilder(
              animation: _animation,
              builder: (_, __) {
                final revealedCount = _itemFullyRevealed
                    ? gridSize * gridSize
                    : (_animation.value * gridSize * gridSize).round();
                return AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  decoration: BoxDecoration(
                    boxShadow: _itemFullyRevealed
                        ? [BoxShadow(
                            color: const Color(0xFFfbf236).withOpacity(0.4),
                            blurRadius: 28,
                            spreadRadius: 6,
                          )]
                        : [],
                  ),
                  child: SizedBox(
                    width: imageSize,
                    height: imageSize,
                    child: CustomPaint(
                      painter: _RevealPainter(
                        pixels: _pixels,
                        shuffledIndices: _shuffledIndices,
                        revealedCount: revealedCount,
                      ),
                    ),
                  ),
                );
              },
            ),

            const SizedBox(height: 20),

            // シリアル番号（完成時にフェードイン）
            AnimatedOpacity(
              opacity: _itemFullyRevealed ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 500),
              child: Text(
                '#${widget.items[_currentIndex].serialNo.toString().padLeft(4, '0')}',
                style: const TextStyle(
                  color: Color(0xFFfbf236),
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 2,
                ),
              ),
            ),

            const Spacer(),

            // スキップボタン
            Padding(
              padding: const EdgeInsets.only(bottom: 32, left: 24, right: 24),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  TextButton(
                    onPressed: _skipCurrent,
                    child: Text(
                      _isMulti ? 'Skip This' : 'Skip',
                      style: const TextStyle(color: Color(0xFF94b0c2), fontSize: 15),
                    ),
                  ),
                  if (_isMulti) ...[
                    const SizedBox(width: 32),
                    TextButton(
                      onPressed: _skipAll,
                      child: const Text(
                        'Skip All',
                        style: TextStyle(color: Color(0xFF94b0c2), fontSize: 15),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RevealPainter extends CustomPainter {
  final List<Color> pixels;
  final List<int> shuffledIndices;
  final int revealedCount;

  _RevealPainter({
    required this.pixels,
    required this.shuffledIndices,
    required this.revealedCount,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final pixelSize = size.width / gridSize;
    final paint = Paint()..isAntiAlias = false;

    paint.color = const Color(0xFF0d1b2a);
    canvas.drawRect(Offset.zero & size, paint);

    for (int i = 0; i < revealedCount && i < shuffledIndices.length; i++) {
      final idx = shuffledIndices[i];
      paint.color = pixels[idx];
      canvas.drawRect(
        Rect.fromLTWH(
          (idx % gridSize) * pixelSize,
          (idx ~/ gridSize) * pixelSize,
          pixelSize,
          pixelSize,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_RevealPainter old) =>
      revealedCount != old.revealedCount || shuffledIndices != old.shuffledIndices;
}
