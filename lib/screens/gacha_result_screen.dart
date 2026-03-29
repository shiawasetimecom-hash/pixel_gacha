import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:uuid/uuid.dart';
import '../data/database_helper.dart';
import '../models/pixel_art_item.dart';
import '../models/gacha_mode.dart';
import '../services/gacha_limit_service.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../widgets/pixel_art_widget.dart';
import 'collection_screen.dart';
import 'detail_screen.dart';
import 'gacha_reveal_screen.dart';

class GachaResultScreen extends StatefulWidget {
  final List<PixelArtItem> items;

  const GachaResultScreen({super.key, required this.items});

  @override
  State<GachaResultScreen> createState() => _GachaResultScreenState();
}

class _GachaResultScreenState extends State<GachaResultScreen> {
  final _db        = DatabaseHelper();
  final _uuid      = const Uuid();
  final _auth      = AuthService();
  final _firestore = FirestoreService();

  late final GachaMode _mode;
  late final GachaLimitService? _limit;

  int  _remainingPulls = 0;
  int  _dailyUsed      = 0;
  bool _isGenerating   = false;

  bool get _isDailyLimitReached => _dailyUsed >= (_limit?.dailyMax ?? 0);
  bool get _canPlay => !_isDailyLimitReached && _remainingPulls >= 1 && !_isGenerating;

  @override
  void initState() {
    super.initState();
    _mode  = GachaModes.fromId(widget.items.first.modeId);
    final uid = _auth.currentUser?.uid;
    _limit = uid != null ? GachaLimitService(_mode, uid) : null;
    _refreshPulls();
  }

  Future<void> _refreshPulls() async {
    final pulls     = await _limit?.getRemainingPulls() ?? 0;
    final dailyUsed = await _limit?.getDailyUsed() ?? 0;
    if (mounted) setState(() {
      _remainingPulls = pulls;
      _dailyUsed      = dailyUsed;
    });
  }

  Future<String> _claimUuid(String userId) async {
    for (int i = 0; i < 10; i++) {
      final id = _uuid.v4();
      if (await _db.uuidExists(id)) continue;
      final serialNo = await _firestore.claimPattern(
        uuid: id,
        modeId: _mode.id,
        userId: userId,
        rarity: 'common',
      );
      if (serialNo != -1) return id;
    }
    throw Exception('Failed to generate unique pattern');
  }

  Future<void> _pull(int count) async {
    if (_isGenerating) return;
    final user = _auth.currentUser;
    if (user == null) return;

    final ok = await _limit?.consumePulls(count) ?? false;
    if (!ok) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(_isDailyLimitReached
            ? 'Daily limit reached. Resets at midnight.'
            : 'Not enough plays.'),
      ));
      return;
    }
    setState(() => _isGenerating = true);
    try {
      final uuids = [for (int i = 0; i < count; i++) await _claimUuid(user.uid)];
      final uid = _auth.currentUser?.uid ?? '';
      final items = count == 1
          ? [await _db.insertImage(uuids[0], modeId: _mode.id, ownerId: uid)]
          : await _db.insertImages(uuids, modeId: _mode.id, ownerId: uid);
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => GachaRevealScreen(items: items)),
      );
    } on FirebaseException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No internet connection. Please try again.')),
        );
        setState(() => _isGenerating = false);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e')));
        setState(() => _isGenerating = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final multiCount = _limit?.multiPullCount(_remainingPulls) ?? 0;

    return Scaffold(
      backgroundColor: const Color(0xFF1a1c2c),
      appBar: AppBar(
        title: Text(
          '×${widget.items.length} Result',
          style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.white, letterSpacing: 1),
        ),
        backgroundColor: const Color(0xFF0d1b2a),
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Column(
        children: [
          // 結果グリッド
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.all(8),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 4,
                crossAxisSpacing: 6,
                mainAxisSpacing: 6,
                childAspectRatio: 0.9,
              ),
              itemCount: widget.items.length,
              itemBuilder: (context, index) {
                final item = widget.items[index];
                return GestureDetector(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => DetailScreen(item: item)),
                  ),
                  child: Column(
                    children: [
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            border: Border.all(color: const Color(0xFF555568), width: 1),
                          ),
                          child: PixelArtWidget(
                            uuid: item.uuid,
                            size: double.infinity,
                            modeId: item.modeId,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '#${item.serialNo.toString().padLeft(4, '0')}',
                        style: const TextStyle(color: Color(0xFF94b0c2), fontSize: 8),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),

          // ボトム操作エリア
          Container(
            color: const Color(0xFF0d1b2a),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            child: Column(
              children: [
                // 残りプレイ数
                if (_isDailyLimitReached)
                  const Text(
                    'Daily limit reached. Resets at 00:00.',
                    style: TextStyle(color: Color(0xFFac3232), fontSize: 11),
                  )
                else
                  Text(
                    'Plays: $_remainingPulls / ${_limit?.naturalMax ?? 0}'
                    '   $_dailyUsed / ${_limit?.dailyMax ?? 0} today',
                    style: const TextStyle(color: Color(0xFF555568), fontSize: 11, letterSpacing: 0.5),
                  ),
                const SizedBox(height: 10),

                // ガチャボタン
                if (_isGenerating)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: CircularProgressIndicator(color: Color(0xFFfbf236)),
                  )
                else
                  Row(
                    children: [
                      Expanded(
                        child: _PullButton(
                          label: '×1',
                          enabled: _canPlay,
                          onTap: () => _pull(1),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _PullButton(
                          label: '×$multiCount',
                          enabled: _canPlay && multiCount > 1,
                          onTap: () => _pull(multiCount),
                        ),
                      ),
                    ],
                  ),
                const SizedBox(height: 8),

                // コレクションへ
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).pushAndRemoveUntil(
                      MaterialPageRoute(builder: (_) => const CollectionScreen()),
                      (route) => route.isFirst,
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF333333),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
                    ),
                    child: const Text('Go to Collection', style: TextStyle(fontSize: 15)),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PullButton extends StatelessWidget {
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  const _PullButton({required this.label, required this.enabled, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: enabled ? onTap : null,
      style: ElevatedButton.styleFrom(
        backgroundColor: enabled ? const Color(0xFFfbf236) : const Color(0xFF333333),
        foregroundColor: enabled ? const Color(0xFF1a1c2c) : const Color(0xFF555568),
        padding: const EdgeInsets.symmetric(vertical: 12),
        textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, letterSpacing: 1),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      ),
      child: Text(label),
    );
  }
}
