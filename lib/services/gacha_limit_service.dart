import 'package:shared_preferences/shared_preferences.dart';
import '../models/gacha_mode.dart';
import 'firestore_service.dart';

class GachaLimitService {
  final GachaMode mode;
  final String uid;
  final FirestoreService? _firestore;

  GachaLimitService(this.mode, this.uid, [this._firestore]);

  // ユーザー・モードごとに独立したキー
  String get _keyPulls        => 'pulls_remaining_${uid}_${mode.id}';
  String get _keyLastCheck    => 'last_recharge_check_${uid}_${mode.id}';
  String get _keyDailyUsed    => 'daily_used_${uid}_${mode.id}';
  String get _keyDailyAdCount => 'daily_ad_count_${uid}_${mode.id}';
  String get _keyDailyDate    => 'daily_date_${uid}_${mode.id}';

  int get naturalMax       => mode.limits.naturalMax;
  int get dailyMax         => mode.limits.dailyMax;
  int get rechargeMinutes  => mode.limits.rechargeMinutes;
  int get maxDailyAds      => mode.limits.maxDailyAds;
  int get adPullsPerAd     => mode.limits.adPullsPerAd;
  int get multiPullSize    => mode.limits.multiPullSize;

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  // JST (UTC+9) の日付文字列
  String _todayJst() {
    final now = DateTime.now().toUtc().add(const Duration(hours: 9));
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  // ──────────────────────────────────────────
  // Firestoreからの同期（サインイン時・起動時に呼ぶ）
  // ──────────────────────────────────────────
  Future<void> syncFromServer() async {
    final fs = _firestore;
    if (fs == null) return;
    try {
      final data = await fs.getDailyLimitData(uid, mode.id);
      if (data == null) return;

      final serverDate    = data['dateJst'] as String? ?? '';
      final today         = _todayJst();
      if (serverDate != today) return; // 別日付なら同期不要（ローカルリセットに任せる）

      final serverUsed    = data['dailyUsed']    as int? ?? 0;
      final serverAdCount = data['dailyAdCount'] as int? ?? 0;

      final prefs      = await _prefs;
      final localUsed  = prefs.getInt(_keyDailyUsed)    ?? 0;
      final localAds   = prefs.getInt(_keyDailyAdCount) ?? 0;

      // サーバーが多い場合はサーバー値で上書き
      if (serverUsed > localUsed) {
        await prefs.setInt(_keyDailyUsed, serverUsed);
        await prefs.setString(_keyDailyDate, today);
        // 自然回復プールもサーバー使用量に合わせて補正
        final naturalRemaining = (naturalMax - serverUsed).clamp(0, naturalMax);
        await prefs.setInt(_keyPulls, naturalRemaining);
      }
      if (serverAdCount > localAds) {
        await prefs.setInt(_keyDailyAdCount, serverAdCount);
      }
    } catch (_) {
      // Firestore取得失敗時はローカルデータで継続
    }
  }

  // ──────────────────────────────────────────
  // 日次リセット（JST 00:00 基準）
  // ──────────────────────────────────────────
  Future<void> _applyDailyReset() async {
    final prefs  = await _prefs;
    final today  = _todayJst();
    final stored = prefs.getString(_keyDailyDate) ?? today;
    if (stored != today) {
      await prefs.setInt(_keyDailyUsed,    0);
      await prefs.setInt(_keyDailyAdCount, 0);
      await prefs.setString(_keyDailyDate, today);
    }
  }

  // ──────────────────────────────────────────
  // 残りプレイ数・日次カウンター取得
  // ──────────────────────────────────────────
  Future<int> getRemainingPulls() async {
    await _applyRecharge();
    await _applyDailyReset();
    final prefs = await _prefs;
    return prefs.getInt(_keyPulls) ?? naturalMax;
  }

  Future<int> getDailyUsed() async {
    await _applyDailyReset();
    final prefs = await _prefs;
    return prefs.getInt(_keyDailyUsed) ?? 0;
  }

  Future<int> getDailyAdCount() async {
    await _applyDailyReset();
    final prefs = await _prefs;
    return prefs.getInt(_keyDailyAdCount) ?? 0;
  }

  int multiPullCount(int remaining) => remaining.clamp(0, multiPullSize);

  // ──────────────────────────────────────────
  // プレイ消費
  // ──────────────────────────────────────────
  Future<bool> consumePulls(int count) async {
    await _applyRecharge();
    await _applyDailyReset();
    final prefs      = await _prefs;
    final current    = prefs.getInt(_keyPulls)     ?? naturalMax;
    final dailyUsed  = prefs.getInt(_keyDailyUsed) ?? 0;
    if (current < count)              return false;
    if (dailyUsed + count > dailyMax) return false;

    final newDailyUsed = dailyUsed + count;
    await prefs.setInt(_keyPulls,     current - count);
    await prefs.setInt(_keyDailyUsed, newDailyUsed);

    // Firestoreへ非同期書き込み（失敗しても継続）
    _firestore?.saveDailyLimitData(
      uid: uid,
      modeId: mode.id,
      dailyUsed: newDailyUsed,
      dailyAdCount: prefs.getInt(_keyDailyAdCount) ?? 0,
      dateJst: _todayJst(),
    );
    return true;
  }

  // ──────────────────────────────────────────
  // 広告報酬
  // ──────────────────────────────────────────
  Future<bool> addAdPulls() async {
    await _applyRecharge();
    await _applyDailyReset();
    final prefs   = await _prefs;
    final adCount = prefs.getInt(_keyDailyAdCount) ?? 0;
    if (adCount >= maxDailyAds) return false;

    final current   = prefs.getInt(_keyPulls) ?? 0;
    final newPulls  = (current + adPullsPerAd).clamp(0, dailyMax);
    final newAds    = adCount + 1;
    await prefs.setInt(_keyPulls,        newPulls);
    await prefs.setInt(_keyDailyAdCount, newAds);

    // Firestoreへ非同期書き込み
    _firestore?.saveDailyLimitData(
      uid: uid,
      modeId: mode.id,
      dailyUsed: prefs.getInt(_keyDailyUsed) ?? 0,
      dailyAdCount: newAds,
      dateJst: _todayJst(),
    );
    return true;
  }

  // ──────────────────────────────────────────
  // タイマー用
  // ──────────────────────────────────────────
  Future<Duration> timeUntilNextPull() async {
    final prefs     = await _prefs;
    final remaining = prefs.getInt(_keyPulls) ?? naturalMax;
    if (remaining >= naturalMax) return Duration.zero;
    final lastCheck  = prefs.getInt(_keyLastCheck) ?? DateTime.now().millisecondsSinceEpoch;
    final rechargeMs = rechargeMinutes * 60 * 1000;
    final nextMs     = lastCheck + rechargeMs;
    final nowMs      = DateTime.now().millisecondsSinceEpoch;
    if (nextMs <= nowMs) return Duration.zero;
    return Duration(milliseconds: nextMs - nowMs);
  }

  static Duration timeUntilMidnight() {
    // JST 00:00 までの時間
    final nowUtc  = DateTime.now().toUtc();
    final nowJst  = nowUtc.add(const Duration(hours: 9));
    final midJst  = DateTime(nowJst.year, nowJst.month, nowJst.day + 1);
    return midJst.difference(nowJst);
  }

  // ──────────────────────────────────────────
  // 時間回復（naturalMax を上限に蓄積）
  // ──────────────────────────────────────────
  Future<void> _applyRecharge() async {
    final prefs      = await _prefs;
    final now        = DateTime.now().millisecondsSinceEpoch;
    final lastCheck  = prefs.getInt(_keyLastCheck) ?? now;
    final rechargeMs = rechargeMinutes * 60 * 1000;
    final pullsToAdd = (now - lastCheck) ~/ rechargeMs;
    if (pullsToAdd > 0) {
      final current  = prefs.getInt(_keyPulls) ?? naturalMax;
      final newPulls = (current + pullsToAdd).clamp(0, naturalMax);
      await prefs.setInt(_keyPulls,     newPulls);
      await prefs.setInt(_keyLastCheck, lastCheck + pullsToAdd * rechargeMs);
    } else if (!prefs.containsKey(_keyLastCheck)) {
      await prefs.setInt(_keyLastCheck, now);
    }
  }
}
