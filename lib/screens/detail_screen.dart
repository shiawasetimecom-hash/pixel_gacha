import 'package:flutter/material.dart';
import '../data/database_helper.dart';
import '../models/pixel_art_item.dart';
import '../services/share_service.dart';
import '../services/auth_service.dart';
import '../services/firestore_service.dart';
import '../widgets/pixel_art_widget.dart';

class DetailScreen extends StatefulWidget {
  final PixelArtItem item;
  final VoidCallback? onFavoriteChanged;

  const DetailScreen({super.key, required this.item, this.onFavoriteChanged});

  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<DetailScreen> {
  final _db        = DatabaseHelper();
  final _share     = ShareService();
  final _auth      = AuthService();
  final _firestore = FirestoreService();
  final _repaintKey = GlobalKey();
  late PixelArtItem _item;
  String? _shortId;

  @override
  void initState() {
    super.initState();
    _item = widget.item;
    _loadShortId();
  }

  Future<void> _loadShortId() async {
    final id = await _auth.getShortId();
    if (mounted) setState(() => _shortId = id);
  }

  Future<void> _toggleFavorite() async {
    final updated = await _db.toggleFavorite(_item);
    _firestore.updateFavorite(_item.uuid, _item.modeId, updated.isFavorite);
    setState(() => _item = updated);
    widget.onFavoriteChanged?.call();
  }

  Future<void> _confirmDelete() async {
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
    if (confirmed == true && mounted) {
      await _db.deleteImage(_item.uuid);
      widget.onFavoriteChanged?.call();
      Navigator.pop(context);
    }
  }

  String _formatDate(String iso) {
    final dt = DateTime.parse(iso).toLocal();
    return '${dt.year}/${dt.month.toString().padLeft(2, '0')}/${dt.day.toString().padLeft(2, '0')}  '
        '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final imageSize = MediaQuery.of(context).size.width - 48;

    return Scaffold(
      backgroundColor: const Color(0xFF1a1c2c),
      appBar: AppBar(
        title: Text(
          '#${_item.serialNo.toString().padLeft(4, '0')}',
          style: const TextStyle(fontWeight: FontWeight.bold, letterSpacing: 2, color: Color(0xFFfbf236)),
        ),
        backgroundColor: const Color(0xFF0d1b2a),
        iconTheme: const IconThemeData(color: Colors.white),
        actions: [
          IconButton(
            icon: Icon(
              _item.isFavorite ? Icons.favorite : Icons.favorite_border,
              color: _item.isFavorite ? const Color(0xFFd95763) : Colors.white,
            ),
            onPressed: _toggleFavorite,
          ),
          IconButton(
            icon: const Icon(Icons.share, color: Colors.white),
            onPressed: () => _share.sharePixelArt(
              _repaintKey,
              _item.serialNo,
              watermarkText: _shortId ?? '',
            ),
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline, color: Colors.white),
            onPressed: _confirmDelete,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Container(
              decoration: BoxDecoration(
                border: Border.all(color: const Color(0xFFfbf236), width: 2),
              ),
              child: PixelArtWidget(
                uuid: _item.uuid,
                size: imageSize,
                modeId: _item.modeId,
                repaintKey: _repaintKey,
              ),
            ),
            const SizedBox(height: 24),
            _InfoRow(label: 'No.', value: '#${_item.serialNo.toString().padLeft(4, '0')}'),
            const SizedBox(height: 8),
            _InfoRow(label: 'Created', value: _formatDate(_item.createdAt)),
            const SizedBox(height: 8),
            // ショートID表示
            _InfoRow(
              label: 'Owner ID',
              value: _shortId ?? '...',
              valueColor: const Color(0xFFfbf236),
            ),
            const SizedBox(height: 16),
            Align(
              alignment: Alignment.centerLeft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Art ID', style: TextStyle(color: Color(0xFF94b0c2), fontSize: 12)),
                  const SizedBox(height: 4),
                  SelectableText(
                    _item.uuid,
                    style: const TextStyle(color: Colors.white54, fontSize: 11, letterSpacing: 1),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;
  const _InfoRow({required this.label, required this.value, this.valueColor});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: const TextStyle(color: Color(0xFF94b0c2), fontSize: 14)),
        Text(
          value,
          style: TextStyle(
            color: valueColor ?? Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}
