import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'screens/gacha_screen.dart';
import 'screens/collection_screen.dart';
import 'screens/account_screen.dart';
import 'services/auth_service.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'services/firestore_service.dart';
import 'data/database_helper.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp();
  await MobileAds.instance.initialize();
  runApp(const PixelRandomArtApp());
}

class PixelRandomArtApp extends StatelessWidget {
  const PixelRandomArtApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Pixel Random Art',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFfbf236),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const MainShell(),
    );
  }
}

class MainShell extends StatefulWidget {
  const MainShell({super.key});

  @override
  State<MainShell> createState() => _MainShellState();
}

class _MainShellState extends State<MainShell> {
  final _auth = AuthService();
  StreamSubscription<User?>? _authSub;

  final _collectionRefresh  = ValueNotifier<int>(0);
  final _isRestoringNotifier = ValueNotifier<bool>(false);

  bool _isSignedIn = false;
  int _currentIndex = 2;

  late final List<Widget> _screens;

  @override
  void initState() {
    super.initState();
    _screens = [
      const GachaScreen(),
      CollectionScreen(
        refreshSignal: _collectionRefresh,
        isRestoringNotifier: _isRestoringNotifier,
      ),
      const AccountScreen(),
    ];

    final current = _auth.currentUser;
    if (current != null) {
      _isSignedIn = true;
      _currentIndex = 0;
      _restoreCollection(current.uid);
    }

    _authSub = _auth.authStateChanges.listen(_onAuthChanged);
  }


  void _onAuthChanged(User? user) {
    final signedIn = user != null;
    if (signedIn == _isSignedIn) return;

    if (signedIn) {
      _restoreCollection(user!.uid);
    }

    setState(() {
      _isSignedIn = signedIn;
      _currentIndex = signedIn ? 0 : 2;
    });
  }

  Future<void> _restoreCollection(String uid) async {
    _isRestoringNotifier.value = true;
    try {
      final items = await FirestoreService().getUserPatterns(uid);
      if (items.isNotEmpty) {
        await DatabaseHelper().restoreItems(items);
        _collectionRefresh.value++;
      }
    } catch (_) {
      // 復元失敗は無視（次回サインイン時に再試行）
    } finally {
      _isRestoringNotifier.value = false;
    }
  }

  @override
  void dispose() {
    _authSub?.cancel();
    _collectionRefresh.dispose();
    _isRestoringNotifier.dispose();
    super.dispose();
  }

  void _onTabTap(int index) {
    if (!_isSignedIn && index != 2) return;
    setState(() => _currentIndex = index);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _screens[_currentIndex],
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _currentIndex,
        onTap: _onTabTap,
        backgroundColor: const Color(0xFF0d1b2a),
        selectedItemColor: const Color(0xFFfbf236),
        unselectedItemColor: const Color(0xFF555568),
        items: [
          BottomNavigationBarItem(
            icon: Icon(_isSignedIn ? Icons.image : Icons.lock_outline),
            label: 'Gacha',
          ),
          BottomNavigationBarItem(
            icon: Icon(_isSignedIn ? Icons.grid_view : Icons.lock_outline),
            label: 'Collection',
          ),
          const BottomNavigationBarItem(
            icon: Icon(Icons.person),
            label: 'Account',
          ),
        ],
      ),
    );
  }
}
