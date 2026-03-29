import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/gacha_mode.dart';

class FirestoreService {
  static final FirestoreService _instance = FirestoreService._internal();
  factory FirestoreService() => _instance;
  FirestoreService._internal();

  final _db = FirebaseFirestore.instance;

  // パターンをアトミックに確保する。
  // 返り値: 成功=割り当てられたserialNo、失敗（重複）=-1
  Future<int> claimPattern({
    required String uuid,
    required String modeId,
    required String userId,
    required String rarity,
  }) async {
    final patternRef = _db.collection('patterns').doc(modeId).collection('items').doc(uuid);
    final counterRef = _db.collection('counters').doc(modeId);

    try {
      int serialNo = -1;
      await _db.runTransaction((transaction) async {
        final patternSnap = await transaction.get(patternRef);
        if (patternSnap.exists) {
          throw _AlreadyClaimedException();
        }

        final counterSnap = await transaction.get(counterRef);
        serialNo = ((counterSnap.data()?['totalGenerated'] ?? 0) as int) + 1;

        transaction.set(patternRef, {
          'ownerId': userId,
          'modeId': modeId,
          'serialNo': serialNo,
          'rarity': rarity,
          'isFavorite': false,
          'createdAt': FieldValue.serverTimestamp(),
          'isDeleted': false,
        });

        transaction.set(counterRef, {
          'totalGenerated': serialNo,
        }, SetOptions(merge: true));
      });
      return serialNo;
    } on _AlreadyClaimedException {
      return -1;
    }
  }

  // ユーザーが削除したパターンをサーバー上でisDeleted=trueに更新
  Future<void> markPatternDeleted(String uuid, String modeId) async {
    await _db
        .collection('patterns')
        .doc(modeId)
        .collection('items')
        .doc(uuid)
        .update({'isDeleted': true});
  }

  // グローバル累計生成数を取得（モード別）
  Future<int> getGlobalCount(String modeId) async {
    final snap = await _db.collection('counters').doc(modeId).get();
    return (snap.data()?['totalGenerated'] ?? 0) as int;
  }

  // グローバル累計生成数をリアルタイム監視（モード別）
  Stream<int> globalCountStream(String modeId) {
    return _db
        .collection('counters')
        .doc(modeId)
        .snapshots()
        .map((snap) => (snap.data()?['totalGenerated'] ?? 0) as int);
  }

  // ──────────────────────────────────────────
  // 日次制限管理（users/{uid}/dailyLimits/{modeId}）
  // ──────────────────────────────────────────

  Future<Map<String, dynamic>?> getDailyLimitData(String uid, String modeId) async {
    try {
      final snap = await _db
          .collection('users').doc(uid)
          .collection('dailyLimits').doc(modeId)
          .get();
      return snap.data();
    } catch (_) {
      return null;
    }
  }

  Future<void> saveDailyLimitData({
    required String uid,
    required String modeId,
    required int dailyUsed,
    required int dailyAdCount,
    required String dateJst,
  }) async {
    try {
      await _db
          .collection('users').doc(uid)
          .collection('dailyLimits').doc(modeId)
          .set({
        'dailyUsed': dailyUsed,
        'dailyAdCount': dailyAdCount,
        'dateJst': dateJst,
        'lastUpdated': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      // オフライン時などは無視
    }
  }

  // ──────────────────────────────────────────
  // コレクション引き継ぎ
  // ──────────────────────────────────────────

  /// ユーザーの全パターンをFirestoreから取得（再インストール後の復元用）
  /// モード別に個別クエリ（collectionGroup インデックス不要）
  Future<List<Map<String, dynamic>>> getUserPatterns(String uid) async {
    final results = <Map<String, dynamic>>[];
    for (final mode in GachaModes.all) {
      try {
        final snap = await _db
            .collection('patterns').doc(mode.id)
            .collection('items')
            .where('ownerId', isEqualTo: uid)
            .get();

        for (final doc in snap.docs) {
          final data = doc.data();
          if (data['isDeleted'] == true) continue;

          final ts = data['createdAt'];
          final createdAt = ts is Timestamp
              ? ts.toDate().toIso8601String()
              : DateTime.now().toIso8601String();

          results.add({
            'uuid':       doc.id,
            'modeId':     mode.id,
            'ownerId':    data['ownerId'] as String? ?? uid,
            'serialNo':   data['serialNo'] as int? ?? 0,
            'rarity':     data['rarity'] as String? ?? 'common',
            'createdAt':  createdAt,
            'isFavorite': data['isFavorite'] as bool? ?? false,
          });
        }
      } catch (_) {
        // 1モード失敗しても他のモードは続行
      }
    }
    return results;
  }

  /// お気に入りフラグをFirestoreに同期（fire-and-forget）
  Future<void> updateFavorite(String uuid, String modeId, bool isFavorite) async {
    try {
      await _db
          .collection('patterns').doc(modeId)
          .collection('items').doc(uuid)
          .update({'isFavorite': isFavorite});
    } catch (_) {
      // オフライン時などは無視
    }
  }
}

class _AlreadyClaimedException implements Exception {}
