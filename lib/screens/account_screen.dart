import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../data/database_helper.dart';
import 'package:url_launcher/url_launcher.dart';
import '../services/auth_service.dart'
    show AuthService, AccountLockedToAnotherUserException;

class AccountScreen extends StatefulWidget {
  const AccountScreen({super.key});

  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  final _db = DatabaseHelper();
  final _auth = AuthService();
  int _totalArts = 0;
  String? _shortId;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final uid = _auth.currentUser?.uid;
    final count = await _db.getTotalCount(ownerId: uid);
    final id = await _auth.getShortId();
    if (mounted) setState(() { _totalArts = count; _shortId = id; });
  }

  Future<void> _handleSignIn() async {
    setState(() => _isLoading = true);
    try {
      await _auth.signInWithGoogle();
    } on AccountLockedToAnotherUserException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'This device is registered to another account. Reinstall to switch accounts.',
            ),
            backgroundColor: Color(0xFFac3232),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Sign in failed: $e'), backgroundColor: const Color(0xFFac3232)),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1a1c2c),
      appBar: AppBar(
        title: const Text(
          'ACCOUNT',
          style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 2, color: Colors.white),
        ),
        backgroundColor: const Color(0xFF0d1b2a),
      ),
      body: StreamBuilder<User?>(
        stream: _auth.authStateChanges,
        builder: (context, snapshot) {
          final user = snapshot.data;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const SizedBox(height: 16),
              Center(
                child: Column(
                  children: [
                    // アバター
                    Container(
                      width: 80, height: 80,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: const Color(0xFFfbf236), width: 2),
                        color: const Color(0xFF0d1b2a),
                      ),
                      child: user?.photoURL != null
                          ? ClipOval(child: Image.network(user!.photoURL!, fit: BoxFit.cover))
                          : const Icon(Icons.person, color: Color(0xFF94b0c2), size: 48),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      user?.displayName ?? 'Guest Player',
                      style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      user?.email ?? 'Not signed in',
                      style: const TextStyle(color: Color(0xFF555568), fontSize: 12),
                    ),
                    if (user != null && _shortId != null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        decoration: BoxDecoration(
                          border: Border.all(color: const Color(0xFFfbf236)),
                          color: const Color(0xFF0d1b2a),
                        ),
                        child: Text(
                          _shortId!,
                          style: const TextStyle(
                            color: Color(0xFFfbf236),
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 2,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 24),

              // サインイン or ロック説明
              if (user == null)
                _isLoading
                    ? const Center(child: CircularProgressIndicator(color: Color(0xFFfbf236)))
                    : OutlinedButton.icon(
                        onPressed: _handleSignIn,
                        icon: const Icon(Icons.login, size: 18),
                        label: const Text('Sign in with Google'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Color(0xFF555568)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                        ),
                      )
              else
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  color: const Color(0xFF0d1b2a),
                  child: const Row(
                    children: [
                      Icon(Icons.lock_outline, color: Color(0xFF555568), size: 16),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Account locked to this device. To switch accounts, reinstall the app.',
                          style: TextStyle(color: Color(0xFF555568), fontSize: 12),
                        ),
                      ),
                    ],
                  ),
                ),

              const SizedBox(height: 32),

              // 統計
              _SectionHeader('Stats'),
              _StatRow(label: 'Total Arts', value: _totalArts.toString()),
              const SizedBox(height: 24),

              // アプリ情報
              _SectionHeader('About'),
              _PlaceholderTile(icon: Icons.info_outline, label: 'Version', subtitle: '1.0.0 (Beta)'),
              _LinkTile(
                icon: Icons.privacy_tip_outlined,
                label: 'Privacy Policy',
                url: 'https://github.com/shiawasetimecom-hash/pixel_gacha/blob/main/PRIVACY_POLICY.md',
              ),
              _PlaceholderTile(icon: Icons.description_outlined, label: 'Terms of Service', subtitle: 'Coming soon'),
            ],
          );
        },
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader(this.title);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        title.toUpperCase(),
        style: const TextStyle(color: Color(0xFF555568), fontSize: 11, letterSpacing: 2, fontWeight: FontWeight.bold),
      ),
    );
  }
}

class _StatRow extends StatelessWidget {
  final String label;
  final String value;
  const _StatRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 1),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      color: const Color(0xFF0d1b2a),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(color: Color(0xFF94b0c2), fontSize: 14)),
          Text(value, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}

class _LinkTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String url;
  const _LinkTile({required this.icon, required this.label, required this.url});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 1),
      color: const Color(0xFF0d1b2a),
      child: ListTile(
        leading: Icon(icon, color: const Color(0xFF94b0c2), size: 20),
        title: Text(label, style: const TextStyle(color: Colors.white, fontSize: 14)),
        trailing: const Icon(Icons.open_in_new, color: Color(0xFF555568), size: 16),
        onTap: () => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
      ),
    );
  }
}

class _PlaceholderTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String subtitle;
  const _PlaceholderTile({required this.icon, required this.label, required this.subtitle});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 1),
      color: const Color(0xFF0d1b2a),
      child: ListTile(
        leading: Icon(icon, color: const Color(0xFF94b0c2), size: 20),
        title: Text(label, style: const TextStyle(color: Colors.white, fontSize: 14)),
        subtitle: Text(subtitle, style: const TextStyle(color: Color(0xFF555568), fontSize: 11)),
        trailing: const Icon(Icons.chevron_right, color: Color(0xFF555568), size: 18),
      ),
    );
  }
}
