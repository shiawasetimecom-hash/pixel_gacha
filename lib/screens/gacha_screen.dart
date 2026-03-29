import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:uuid/uuid.dart';
import '../data/database_helper.dart';
import '../models/gacha_mode.dart';
import '../services/gacha_limit_service.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import '../services/auth_service.dart'
    show AuthService, AccountLockedToAnotherUserException;
import '../services/firestore_service.dart';
import 'gacha_reveal_screen.dart';

class GachaScreen extends StatefulWidget {
  const GachaScreen({super.key});

  @override
  State<GachaScreen> createState() => _GachaScreenState();
}

class _GachaScreenState extends State<GachaScreen> {
  final _db        = DatabaseHelper();
  final _uuid      = const Uuid();
  final _auth      = AuthService();
  final _firestore = FirestoreService();

  GachaMode _selectedMode = GachaModes.color64;
  GachaLimitService? _limit;
  StreamSubscription<User?>? _authSub;

  // テスト用リワード広告ユニットID（本番時は実際のIDに差し替える）
  static const _rewardedAdUnitId = 'ca-app-pub-3940256099942544/5224354917';

  RewardedAd? _rewardedAd;
  bool _isAdLoading    = false;
  bool _isGenerating   = false;
  int  _remainingPulls = 0;
  int  _dailyUsed      = 0;
  int  _dailyAdCount   = 0;
  Duration _nextRecharge = Duration.zero;
  int _totalGenerated  = 0;
  Timer? _timer;

  bool get _isDailyLimitReached => _dailyUsed >= (_limit?.dailyMax ?? 0);
  bool get _canWatchAd => _dailyAdCount < (_limit?.maxDailyAds ?? 0) && _rewardedAd != null;

  @override
  void initState() {
    super.initState();
    _authSub = _auth.authStateChanges.listen(_onAuthChanged);
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => _refresh());
    _loadRewardedAd();
  }

  void _loadRewardedAd() {
    setState(() => _isAdLoading = true);
    RewardedAd.load(
      adUnitId: _rewardedAdUnitId,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) => setState(() { _rewardedAd = ad; _isAdLoading = false; }),
        onAdFailedToLoad: (_) => setState(() { _rewardedAd = null; _isAdLoading = false; }),
      ),
    );
  }

  void _onAuthChanged(User? user) {
    if (user != null) {
      _auth.ensureAccountLocked(user.uid);
    }
    _rebuildLimit(user?.uid);
  }

  void _rebuildLimit(String? uid) {
    final newLimit = uid != null
        ? GachaLimitService(_selectedMode, uid, _firestore)
        : null;
    setState(() => _limit = newLimit);
    if (newLimit != null) {
      newLimit.syncFromServer().then((_) => _refresh());
    } else {
      _refresh();
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _timer?.cancel();
    _rewardedAd?.dispose();
    super.dispose();
  }

  void _switchMode(GachaMode mode) {
    if (_selectedMode.id == mode.id) return;
    final uid = _auth.currentUser?.uid;
    final newLimit = uid != null
        ? GachaLimitService(mode, uid, _firestore)
        : null;
    setState(() {
      _selectedMode   = mode;
      _limit          = newLimit;
      _remainingPulls = 0;
      _dailyUsed      = 0;
      _dailyAdCount   = 0;
      _totalGenerated = 0;
    });
    if (newLimit != null) {
      newLimit.syncFromServer().then((_) => _refresh());
    } else {
      _refresh();
    }
  }

  Future<void> _refresh() async {
    final limit = _limit;
    if (limit == null) return;
    final pulls     = await limit.getRemainingPulls();
    final next      = await limit.timeUntilNextPull();
    final dailyUsed = await limit.getDailyUsed();
    final adCount   = await limit.getDailyAdCount();
    int count;
    try {
      count = await _firestore.getGlobalCount(_selectedMode.id);
    } catch (_) {
      count = await _db.getTotalCount(modeId: _selectedMode.id);
    }
    if (mounted) setState(() {
      _remainingPulls = pulls;
      _nextRecharge   = next;
      _dailyUsed      = dailyUsed;
      _dailyAdCount   = adCount;
      _totalGenerated = count;
    });
  }

  // FirestoreでUUIDをアトミックに確保（重複なら再試行）
  Future<String> _claimUuid(String userId) async {
    for (int i = 0; i < 10; i++) {
      final id = _uuid.v4();
      if (await _db.uuidExists(id)) continue;
      final serialNo = await _firestore.claimPattern(
        uuid: id,
        modeId: _selectedMode.id,
        userId: userId,
        rarity: 'common',
      );
      if (serialNo != -1) return id;
    }
    throw Exception('Failed to generate unique pattern');
  }

  Future<void> _generateOne() async {
    if (_isGenerating) return;
    final user = _auth.currentUser;
    final limit = _limit;
    if (user == null || limit == null) return;

    final ok = await limit.consumePulls(1);
    if (!ok) { _showNoPlays(); return; }
    setState(() => _isGenerating = true);
    try {
      final uuid = await _claimUuid(user.uid);
      final item = await _db.insertImage(uuid, modeId: _selectedMode.id, ownerId: user.uid);
      if (!mounted) return;
      setState(() => _isGenerating = false);
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => GachaRevealScreen(items: [item])),
      );
    } on FirebaseException {
      _showError('No internet connection. Please try again.');
      setState(() => _isGenerating = false);
    } catch (e) {
      _showError(e);
      setState(() => _isGenerating = false);
    } finally {
      await _refresh();
    }
  }

  Future<void> _generateMulti(int count) async {
    if (_isGenerating) return;
    final user = _auth.currentUser;
    final limit = _limit;
    if (user == null || limit == null) return;

    final ok = await limit.consumePulls(count);
    if (!ok) { _showNoPlays(); return; }
    setState(() => _isGenerating = true);
    try {
      final uuids = [for (int i = 0; i < count; i++) await _claimUuid(user.uid)];
      final items = await _db.insertImages(uuids, modeId: _selectedMode.id, ownerId: user.uid);
      if (!mounted) return;
      setState(() => _isGenerating = false);
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => GachaRevealScreen(items: items)),
      );
    } on FirebaseException {
      _showError('No internet connection. Please try again.');
      setState(() => _isGenerating = false);
    } catch (e) {
      _showError(e);
      setState(() => _isGenerating = false);
    } finally {
      await _refresh();
    }
  }

  Future<void> _watchAd() async {
    final ad = _rewardedAd;
    if (ad == null) return;
    _rewardedAd = null; // 表示中は再タップ防止

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (a) { a.dispose(); _loadRewardedAd(); },
      onAdFailedToShowFullScreenContent: (a, _) { a.dispose(); _loadRewardedAd(); },
    );

    await ad.show(
      onUserEarnedReward: (_, __) async {
        final ok = await _limit?.addAdPulls() ?? false;
        if (!ok || !mounted) return;
        await _refresh();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('+${_limit?.adPullsPerAd ?? 0} play${(_limit?.adPullsPerAd ?? 0) > 1 ? 's' : ''} added!')),
        );
      },
    );
  }

  void _showNoPlays() {
    final msg = _isDailyLimitReached
        ? 'Daily limit reached. Resets at midnight.'
        : 'No plays remaining. Watch an ad or wait for recharge.';
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  void _showError(Object e) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Error: $e')));
  }

  String _formatDuration(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes % 60;
    final s = d.inSeconds % 60;
    if (h > 0) return '${h}h ${m}m';
    if (m > 0) return '${m}m';
    return '${s}s';
  }

  @override
  Widget build(BuildContext context) {
    final canPlay = !_isDailyLimitReached && _remainingPulls >= 1 && !_isGenerating;

    return Scaffold(
      backgroundColor: const Color(0xFF1a1c2c),
      appBar: AppBar(
        title: const Text(
          'PIXEL GACHA',
          style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 2, color: Colors.white),
        ),
        backgroundColor: const Color(0xFF0d1b2a),
      ),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // タグライン
            const SizedBox(
              width: 260, height: 160,
              child: Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      'Claim it before anyone else ever sees it!',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFF94b0c2), fontSize: 16, letterSpacing: 0.5),
                    ),
                    SizedBox(height: 8),
                    Text(
                      'Every piece is born only once.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFF94b0c2), fontSize: 16, letterSpacing: 0.5),
                    ),
                  ],
                ),
              ),
            ),

            // モードセレクター
            _ModeSelector(
              selectedMode: _selectedMode,
              onModeSelected: _switchMode,
            ),
            const SizedBox(height: 20),

            // TOTAL LOST ART
            _TotalLostArt(minted: _totalGenerated),
            const SizedBox(height: 20),

            // PLAYS REMAINING
            _PlaysCounter(
              remaining:      _remainingPulls,
              dailyUsed:      _dailyUsed,
              dailyMax:       _limit?.dailyMax ?? 0,
              naturalMax:     _limit?.naturalMax ?? 0,
              nextRecharge:   _nextRecharge,
              formatDuration: _formatDuration,
            ),
            const SizedBox(height: 20),

            // ガチャボタン（認証チェック込み）
            StreamBuilder<User?>(
              stream: _auth.authStateChanges,
              builder: (context, snapshot) {
                final isSignedIn = snapshot.data != null;

                if (!isSignedIn) {
                  return Column(
                    children: [
                      const Text(
                        'Sign in to start playing',
                        style: TextStyle(color: Color(0xFF94b0c2), fontSize: 14),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: () async {
                          try {
                            await _auth.signInWithGoogle();
                          } on AccountLockedToAnotherUserException {
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'This device is registered to another account. Reinstall to switch accounts.',
                                  ),
                                ),
                              );
                            }
                          } catch (e) {
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text('Sign in failed: $e')),
                              );
                            }
                          }
                        },
                        icon: const Icon(Icons.login, size: 18),
                        label: const Text('Sign in with Google'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Color(0xFF555568)),
                          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                        ),
                      ),
                    ],
                  );
                }

                if (_isGenerating) {
                  return const CircularProgressIndicator(color: Color(0xFFfbf236));
                }

                return Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _GachaButton(
                          label: '×1',
                          enabled: canPlay,
                          onTap: _generateOne,
                        ),
                        const SizedBox(width: 12),
                        _GachaButton(
                          label: '×${_limit?.multiPullCount(_remainingPulls) ?? 0}',
                          enabled: canPlay && (_limit?.multiPullCount(_remainingPulls) ?? 0) > 1,
                          onTap: () => _generateMulti(_limit?.multiPullCount(_remainingPulls) ?? 0),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: _canWatchAd ? _watchAd : null,
                      icon: Icon(
                        Icons.play_circle_outline,
                        color: _canWatchAd ? const Color(0xFF6abe30) : const Color(0xFF555568),
                        size: 18,
                      ),
                      label: Text(
                        _canWatchAd
                            ? 'Watch Ad  +${_limit?.adPullsPerAd ?? 0}  (${(_limit?.maxDailyAds ?? 0) - _dailyAdCount} left)'
                            : 'Ad limit reached for today',
                        style: TextStyle(
                          color: _canWatchAd ? const Color(0xFF6abe30) : const Color(0xFF555568),
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────
// モードセレクター
// ─────────────────────────────────────────────
class _ModeSelector extends StatelessWidget {
  final GachaMode selectedMode;
  final void Function(GachaMode) onModeSelected;

  const _ModeSelector({required this.selectedMode, required this.onModeSelected});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: GachaModes.all.map((mode) {
        final isSelected = selectedMode.id == mode.id;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: GestureDetector(
            onTap: () => onModeSelected(mode),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: isSelected ? const Color(0xFFfbf236) : const Color(0xFF0d1b2a),
                border: Border.all(
                  color: isSelected ? const Color(0xFFfbf236) : const Color(0xFF555568),
                ),
              ),
              child: Text(
                mode.displayName,
                style: TextStyle(
                  color: isSelected ? const Color(0xFF1a1c2c) : const Color(0xFF555568),
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1,
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

// ─────────────────────────────────────────────
// TOTAL LOST ART (GLOBAL)
// ─────────────────────────────────────────────
class _TotalLostArt extends StatelessWidget {
  final int minted;
  const _TotalLostArt({required this.minted});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        const Text(
          'TOTAL LOST ART (GLOBAL)',
          style: TextStyle(color: Color(0xFF555568), fontSize: 10, letterSpacing: 2),
        ),
        const SizedBox(height: 4),
        Text(
          '$minted',
          style: const TextStyle(
            color: Color(0xFFfbf236), fontSize: 32,
            fontWeight: FontWeight.bold, letterSpacing: 2,
          ),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────
// PLAYS REMAINING
// ─────────────────────────────────────────────
class _PlaysCounter extends StatelessWidget {
  final int remaining;
  final int dailyUsed;
  final int dailyMax;
  final int naturalMax;
  final Duration nextRecharge;
  final String Function(Duration) formatDuration;

  const _PlaysCounter({
    required this.remaining,
    required this.dailyUsed,
    required this.dailyMax,
    required this.naturalMax,
    required this.nextRecharge,
    required this.formatDuration,
  });

  @override
  Widget build(BuildContext context) {
    final isDailyLimitReached = dailyUsed >= dailyMax;
    final bonus               = remaining - naturalMax;
    final hasBonus            = bonus > 0;
    final isNaturalFull       = remaining >= naturalMax;

    return Column(
      children: [
        Text(
          isDailyLimitReached ? 'DAILY LIMIT REACHED' : 'PLAYS REMAINING',
          style: TextStyle(
            color: isDailyLimitReached ? const Color(0xFFac3232) : const Color(0xFF555568),
            fontSize: 10,
            letterSpacing: 2,
          ),
        ),
        const SizedBox(height: 4),

        if (isDailyLimitReached) ...[
          const Text(
            '0',
            style: TextStyle(color: Color(0xFF555568), fontSize: 40, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 2),
          Builder(builder: (_) {
            final until = GachaLimitService.timeUntilMidnight();
            final h = until.inHours;
            final m = until.inMinutes % 60;
            final countdown = h > 0 ? '${h}h ${m}m' : '${m}m';
            return Text(
              'Resets at 00:00  ($countdown)',
              style: const TextStyle(color: Color(0xFF555568), fontSize: 12),
            );
          }),
        ] else ...[
          RichText(
            text: TextSpan(
              children: [
                TextSpan(
                  text: '$remaining',
                  style: const TextStyle(
                    color: Colors.white, fontSize: 40,
                    fontWeight: FontWeight.bold, letterSpacing: 1,
                  ),
                ),
                TextSpan(
                  text: ' / $naturalMax',
                  style: const TextStyle(color: Color(0xFF555568), fontSize: 18),
                ),
                if (hasBonus)
                  TextSpan(
                    text: '  +$bonus bonus',
                    style: const TextStyle(color: Color(0xFF6abe30), fontSize: 14),
                  ),
              ],
            ),
          ),
          if (!isNaturalFull && !hasBonus && nextRecharge > Duration.zero)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                '+1 in ${formatDuration(nextRecharge)}',
                style: const TextStyle(color: Color(0xFF555568), fontSize: 11, letterSpacing: 1),
              ),
            ),
        ],

        const SizedBox(height: 6),
        Text(
          '$dailyUsed / $dailyMax today',
          style: const TextStyle(color: Color(0xFF333355), fontSize: 11, letterSpacing: 1),
        ),
      ],
    );
  }
}

// ─────────────────────────────────────────────
// ガチャボタン
// ─────────────────────────────────────────────
class _GachaButton extends StatelessWidget {
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  const _GachaButton({required this.label, required this.enabled, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: enabled ? onTap : null,
      style: ElevatedButton.styleFrom(
        backgroundColor: enabled ? const Color(0xFFfbf236) : const Color(0xFF333333),
        foregroundColor: enabled ? const Color(0xFF1a1c2c) : const Color(0xFF555568),
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
        textStyle: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, letterSpacing: 1),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      ),
      child: Text(label),
    );
  }
}
