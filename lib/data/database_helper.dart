import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../models/pixel_art_item.dart';
import '../services/image_generator.dart';

class DatabaseHelper {
  static final DatabaseHelper _instance = DatabaseHelper._internal();
  factory DatabaseHelper() => _instance;
  DatabaseHelper._internal();

  static Database? _db;

  Future<Database> get database async {
    _db ??= await _initDb();
    return _db!;
  }

  Future<Database> _initDb() async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, 'pixel_art.db');
    return openDatabase(
      path,
      version: 6,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE images (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            uuid TEXT UNIQUE NOT NULL,
            mode_id TEXT NOT NULL DEFAULT 'color_64',
            owner_id TEXT NOT NULL DEFAULT '',
            serial_no INTEGER NOT NULL,
            created_at TEXT NOT NULL,
            rarity TEXT NOT NULL DEFAULT 'common',
            is_favorite INTEGER NOT NULL DEFAULT 0,
            is_deleted INTEGER NOT NULL DEFAULT 0
          )
        ''');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute("ALTER TABLE images ADD COLUMN rarity TEXT NOT NULL DEFAULT 'common'");
        }
        if (oldVersion < 3) {
          await db.execute("ALTER TABLE images ADD COLUMN is_favorite INTEGER NOT NULL DEFAULT 0");
        }
        if (oldVersion < 4) {
          await db.execute("ALTER TABLE images ADD COLUMN is_deleted INTEGER NOT NULL DEFAULT 0");
        }
        if (oldVersion < 5) {
          await db.execute("ALTER TABLE images ADD COLUMN mode_id TEXT NOT NULL DEFAULT 'color_64'");
        }
        if (oldVersion < 6) {
          await db.execute("ALTER TABLE images ADD COLUMN owner_id TEXT NOT NULL DEFAULT ''");
        }
      },
    );
  }

  Future<PixelArtItem> insertImage(String uuid, {String modeId = 'color_64', String ownerId = ''}) async {
    final db = await database;
    final count = Sqflite.firstIntValue(
            await db.rawQuery(
                'SELECT COUNT(*) FROM images WHERE is_deleted = 0 AND mode_id = ? AND owner_id = ?',
                [modeId, ownerId])) ??
        0;
    final item = PixelArtItem(
      uuid: uuid,
      modeId: modeId,
      ownerId: ownerId,
      serialNo: count + 1,
      createdAt: DateTime.now().toIso8601String(),
      rarity: getRarity(uuid),
    );
    await db.insert('images', item.toMap(), conflictAlgorithm: ConflictAlgorithm.abort);
    return item;
  }

  Future<List<PixelArtItem>> insertImages(List<String> uuids, {String modeId = 'color_64', String ownerId = ''}) async {
    final db = await database;
    final results = <PixelArtItem>[];
    await db.transaction((txn) async {
      for (final uuid in uuids) {
        final count = Sqflite.firstIntValue(
                await txn.rawQuery(
                    'SELECT COUNT(*) FROM images WHERE is_deleted = 0 AND mode_id = ? AND owner_id = ?',
                    [modeId, ownerId])) ??
            0;
        final item = PixelArtItem(
          uuid: uuid,
          modeId: modeId,
          ownerId: ownerId,
          serialNo: count + 1,
          createdAt: DateTime.now().toIso8601String(),
          rarity: getRarity(uuid),
        );
        final id = await txn.insert('images', item.toMap(),
            conflictAlgorithm: ConflictAlgorithm.abort);
        results.add(PixelArtItem(
          id: id,
          uuid: item.uuid,
          modeId: item.modeId,
          ownerId: item.ownerId,
          serialNo: item.serialNo,
          createdAt: item.createdAt,
          rarity: item.rarity,
        ));
      }
    });
    return results;
  }

  Future<List<PixelArtItem>> getAllImages({String? modeId, String? ownerId}) async {
    final db = await database;
    final where = <String>['is_deleted = 0'];
    final args = <dynamic>[];
    if (modeId != null) { where.add('mode_id = ?'); args.add(modeId); }
    if (ownerId != null) { where.add('owner_id = ?'); args.add(ownerId); }
    final maps = await db.query('images',
        where: where.join(' AND '),
        whereArgs: args.isEmpty ? null : args,
        orderBy: 'serial_no DESC');
    return maps.map(PixelArtItem.fromMap).toList();
  }

  Future<List<PixelArtItem>> getFavorites({String? modeId, String? ownerId}) async {
    final db = await database;
    final where = <String>['is_favorite = 1', 'is_deleted = 0'];
    final args = <dynamic>[];
    if (modeId != null) { where.add('mode_id = ?'); args.add(modeId); }
    if (ownerId != null) { where.add('owner_id = ?'); args.add(ownerId); }
    final maps = await db.query('images',
        where: where.join(' AND '),
        whereArgs: args.isEmpty ? null : args,
        orderBy: 'serial_no DESC');
    return maps.map(PixelArtItem.fromMap).toList();
  }

  Future<PixelArtItem> toggleFavorite(PixelArtItem item) async {
    final db = await database;
    final newVal = item.isFavorite ? 0 : 1;
    await db.update('images', {'is_favorite': newVal},
        where: 'uuid = ?', whereArgs: [item.uuid]);
    return item.copyWith(isFavorite: newVal == 1);
  }

  /// Firestoreから取得したパターンをローカルに復元（INSERT OR IGNORE で差分のみ挿入）
  Future<void> restoreItems(List<Map<String, dynamic>> items) async {
    if (items.isEmpty) return;
    final db = await database;
    await db.transaction((txn) async {
      for (final item in items) {
        await txn.insert(
          'images',
          {
            'uuid':        item['uuid'],
            'mode_id':     item['modeId'],
            'owner_id':    item['ownerId'],
            'serial_no':   item['serialNo'],
            'created_at':  item['createdAt'],
            'rarity':      item['rarity'],
            'is_favorite': (item['isFavorite'] == true) ? 1 : 0,
            'is_deleted':  0,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore,
        );
      }
    });
  }

  Future<void> deleteImage(String uuid) async {
    final db = await database;
    await db.update('images', {'is_deleted': 1, 'is_favorite': 0},
        where: 'uuid = ?', whereArgs: [uuid]);
  }

  // 削除済み含めてUUID存在チェック（グローバル・ガチャ重複防止）
  Future<bool> uuidExists(String uuid) async {
    final db = await database;
    final result = await db.query('images', where: 'uuid = ?', whereArgs: [uuid]);
    return result.isNotEmpty;
  }

  Future<int> getTotalCount({String? modeId, String? ownerId}) async {
    final db = await database;
    final where = <String>['is_deleted = 0'];
    final args = <dynamic>[];
    if (modeId != null) { where.add('mode_id = ?'); args.add(modeId); }
    if (ownerId != null) { where.add('owner_id = ?'); args.add(ownerId); }
    return Sqflite.firstIntValue(await db.rawQuery(
            'SELECT COUNT(*) FROM images WHERE ${where.join(' AND ')}',
            args.isEmpty ? null : args)) ??
        0;
  }
}
