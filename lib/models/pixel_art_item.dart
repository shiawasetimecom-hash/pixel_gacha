import '../services/image_generator.dart';

class PixelArtItem {
  final int? id;
  final String uuid;
  final String modeId;
  final String ownerId;
  final int serialNo;
  final String createdAt;
  final Rarity rarity;
  final bool isFavorite;
  final bool isDeleted;

  PixelArtItem({
    this.id,
    required this.uuid,
    this.modeId = 'color_64',
    this.ownerId = '',
    required this.serialNo,
    required this.createdAt,
    required this.rarity,
    this.isFavorite = false,
    this.isDeleted = false,
  });

  PixelArtItem copyWith({bool? isFavorite, bool? isDeleted}) => PixelArtItem(
        id: id,
        uuid: uuid,
        modeId: modeId,
        ownerId: ownerId,
        serialNo: serialNo,
        createdAt: createdAt,
        rarity: rarity,
        isFavorite: isFavorite ?? this.isFavorite,
        isDeleted: isDeleted ?? this.isDeleted,
      );

  Map<String, dynamic> toMap() => {
        'uuid': uuid,
        'mode_id': modeId,
        'owner_id': ownerId,
        'serial_no': serialNo,
        'created_at': createdAt,
        'rarity': rarity.name,
        'is_favorite': isFavorite ? 1 : 0,
        'is_deleted': isDeleted ? 1 : 0,
      };

  factory PixelArtItem.fromMap(Map<String, dynamic> map) => PixelArtItem(
        id: map['id'] as int?,
        uuid: map['uuid'] as String,
        modeId: map['mode_id'] as String? ?? 'color_64',
        ownerId: map['owner_id'] as String? ?? '',
        serialNo: map['serial_no'] as int,
        createdAt: map['created_at'] as String,
        rarity: Rarity.fromString(map['rarity'] as String? ?? 'common'),
        isFavorite: (map['is_favorite'] as int? ?? 0) == 1,
        isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
      );
}
