import 'dart:math';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// インストール済みデバイスが別アカウントにロックされている
class AccountLockedToAnotherUserException implements Exception {
  const AccountLockedToAnotherUserException();
}

class AuthService {
  static final AuthService _instance = AuthService._internal();
  factory AuthService() => _instance;
  AuthService._internal();

  final _auth = FirebaseAuth.instance;
  final _googleSignIn = GoogleSignIn();

  static const _keyLockedUid = 'locked_uid';

  User? get currentUser => _auth.currentUser;
  Stream<User?> get authStateChanges => _auth.authStateChanges();

  /// アプリ起動時にサインイン済みユーザーのロックを確保（既存ユーザー移行用）
  Future<void> ensureAccountLocked(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    if (!prefs.containsKey(_keyLockedUid)) {
      await prefs.setString(_keyLockedUid, uid);
    }
  }

  Future<User?> signInWithGoogle() async {
    final googleUser = await _googleSignIn.signIn();
    if (googleUser == null) return null;

    final googleAuth = await googleUser.authentication;
    final credential = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    );

    final userCredential = await _auth.signInWithCredential(credential);
    final user = userCredential.user!;

    // アカウントロックチェック（初回以外）
    final prefs = await SharedPreferences.getInstance();
    final lockedUid = prefs.getString(_keyLockedUid);
    if (lockedUid != null && lockedUid != user.uid) {
      await _googleSignIn.signOut();
      await _auth.signOut();
      throw const AccountLockedToAnotherUserException();
    }

    // 初回サインイン時にUIDをロック
    if (lockedUid == null) {
      await prefs.setString(_keyLockedUid, user.uid);
    }

    final userRef = FirebaseFirestore.instance.collection('users').doc(user.uid);
    final snap = await userRef.get();

    final shortId = snap.data()?['shortId'] as String? ?? _generateShortId();

    await userRef.set({
      'email': user.email,
      'displayName': user.displayName,
      'photoUrl': user.photoURL,
      'shortId': shortId,
      'lastSignInAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    return user;
  }

  Future<String?> getShortId() async {
    final user = currentUser;
    if (user == null) return null;
    final snap = await FirebaseFirestore.instance
        .collection('users')
        .doc(user.uid)
        .get();
    return snap.data()?['shortId'] as String?;
  }

  String _generateShortId() {
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final random = Random.secure();
    final id = List.generate(8, (_) => chars[random.nextInt(chars.length)]).join();
    return 'PG-$id';
  }
}
