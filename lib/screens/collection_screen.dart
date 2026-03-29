import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../data/database_helper.dart';
import '../models/pixel_art_item.dart';
import '../models/gacha_mode.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../widgets/pixel_art_widget.dart';
import 'detail_screen.dart';

class CollectionScreen extends StatefulWidget {
  final ValueNotifier<int>?  refreshSignal;
  final ValueNotifier<bool>? isRestoringNotifier;

  const CollectionScreen({super.key, this.refreshSignal, this.isRestoringNotifier});

  @override
  State<CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends State<CollectionScreen>
    with SingleTickerProviderStateMixin {
  final _db        = DatabaseHelper();
  final _auth      = AuthService();
  final _firestore = FirestoreService();
  late TabController _tabController;

  // タブ: [ALL, ...各モード]
  static const _allTab = 'ALL';
  final _tabs = [_allTab, ...GachaModes.all.map((m) => m.displayName)];

  List<PixelArtItem> _items = [];
  bool _showFavoritesOnly = false;

  String? get _currentModeId {
    final index = _tabController.index;
    if (index == 0) return null; // ALL
    return GachaModes.all[index - 1].id;
  }

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: _tabs.length, vsync: this);
    _tabController.addListener(() {
      if (!_tabController.indexIsChanging) _load();
    });
    widget.refreshSignal?.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.refreshSignal?.removeListener(_load);
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final uid = _auth.currentUser?.uid;
    final items = _showFavoritesOnly
        ? await _db.getFavorites(modeId: _currentModeId, ownerId: uid)
        : await _db.getAllImages(modeId: _currentModeId, ownerId: uid);
    if (mounted) setState(() => _items = items);
  }

  Future<void> _toggleFavorite(PixelArtItem item) async {
    final updated = await _db.toggleFavorite(item);
    _firestore.updateFavorite(item.uuid, item.modeId, updated.isFavorite);
    setState(() {
      final i = _items.indexWhere((e) => e.uuid == item.uuid);
      if (i >= 0) {
        if (_showFavoritesOnly && !updated.isFavorite) {
          _items.removeAt(i);
        } else {
          _items[i] = updated;
        }
      }
    });
  }

  Future<void> _confirmDelete(PixelArtItem item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF222034),
        title: const Text('Delete this art?', style: TextStyle(color: Colors.white)),
        content: const Text(
          'This art will be removed from your collection.\n\n'
          '⚠️ The Art ID will remain registered — it will never appear again in future gacha pulls.\n\n'
          'This action cannot be undone.',
          style: TextStyle(color: Color(0xFF94b0c2), fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel', style: TextStyle(color: Color(0xFF94b0c2))),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete', style: TextStyle(color: Color(0xFFd95763))),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await _db.deleteImage(item.uuid);
      _firestore.markPatternDeleted(item.uuid, item.modeId);
      setState(() => _items.removeWhere((e) => e.uuid == item.uuid));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF1a1c2c),
      appBar: AppBar(
        title: Text(
          _showFavoritesOnly ? 'Favorites (${_items.length})' : 'Collection (${_items.length})',
          style: const TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1, color: Colors.white),
        ),
        backgroundColor: const Color(0xFF0d1b2a),
        actions: [
          IconButton(
            icon: Icon(
              _showFavoritesOnly ? Icons.favorite : Icons.favorite_border,
              color: _showFavoritesOnly ? const Color(0xFFd95763) : const Color(0xFF94b0c2),
            ),
            onPressed: () {
              setState(() => _showFavoritesOnly = !_showFavoritesOnly);
              _load();
            },
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: const Color(0xFFfbf236),
          labelColor: const Color(0xFFfbf236),
          unselectedLabelColor: const Color(0xFF555568),
          labelStyle: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, letterSpacing: 1),
          tabs: _tabs.map((t) => Tab(text: t)).toList(),
        ),
      ),
      body: _items.isEmpty
          ? Center(
              child: ValueListenableBuilder<bool>(
                valueListenable: widget.isRestoringNotifier ?? ValueNotifier(false),
                builder: (_, isRestoring, __) {
                  if (isRestoring) {
                    return const Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(color: Color(0xFFfbf236)),
                        SizedBox(height: 16),
                        Text(
                          'Restoring your collection...',
                          style: TextStyle(color: Color(0xFF94b0c2), fontSize: 14),
                        ),
                      ],
                    );
                  }
                  return Text(
                    _showFavoritesOnly
                        ? 'No favorites yet.\nTap ♡ on any art to save.'
                        : 'No art yet.\nPull the gacha!',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFF94b0c2), fontSize: 16),
                  );
                },
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: GridView.builder(
                padding: const EdgeInsets.all(8),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 6,
                  mainAxisSpacing: 6,
                ),
                itemCount: _items.length,
                itemBuilder: (context, index) {
                  final item = _items[index];
                  return GestureDetector(
                    onTap: () async {
                      await Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => DetailScreen(item: item, onFavoriteChanged: _load),
                        ),
                      );
                      _load();
                    },
                    child: Stack(
                      children: [
                        PixelArtWidget(uuid: item.uuid, size: double.infinity, modeId: item.modeId),
                        // No. ラベル（左上）
                        Positioned(
                          top: 2, left: 2,
                          child: Container(
                            color: Colors.black54,
                            padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 1),
                            child: Text(
                              '#${item.serialNo.toString().padLeft(4, '0')}',
                              style: const TextStyle(color: Color(0xFFfbf236), fontSize: 7, fontWeight: FontWeight.bold),
                            ),
                          ),
                        ),
                        // 削除ボタン（右上）
                        Positioned(
                          top: 1, right: 1,
                          child: GestureDetector(
                            onTap: () => _confirmDelete(item),
                            child: Container(
                              color: Colors.black45,
                              padding: const EdgeInsets.all(2),
                              child: const Icon(Icons.delete_outline, color: Colors.white54, size: 14),
                            ),
                          ),
                        ),
                        // お気に入り（右下）
                        Positioned(
                          bottom: 2, right: 2,
                          child: GestureDetector(
                            onTap: () => _toggleFavorite(item),
                            child: Icon(
                              item.isFavorite ? Icons.favorite : Icons.favorite_border,
                              color: item.isFavorite ? const Color(0xFFd95763) : Colors.white54,
                              size: 18,
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
    );
  }
}
