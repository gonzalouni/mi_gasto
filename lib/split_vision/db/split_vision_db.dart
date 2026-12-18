import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/split_models.dart';

/// Base de datos SQLite dedicada para SplitVision (`split_vision.db`).
///
/// Arranca limpia sin datos simulados y almacena también la configuración
/// de conexión al servidor backend (URL de Render/Railway/Ngrok).
class SplitVisionDb {
  SplitVisionDb._();

  static final SplitVisionDb instance = SplitVisionDb._();

  Database? _database;

  Future<Database> get database async => _database ??= await _open();

  Future<Database> _open() async {
    final path = p.join(await getDatabasesPath(), 'split_vision.db');
    return openDatabase(
      path,
      version: 2,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE split_sessions (
            id TEXT PRIMARY KEY,
            title TEXT NOT NULL,
            merchant TEXT NOT NULL DEFAULT '',
            created_at INTEGER NOT NULL,
            state TEXT NOT NULL,
            tip_percent REAL NOT NULL DEFAULT 10.0,
            participants_json TEXT NOT NULL,
            items_json TEXT NOT NULL,
            receipt_path TEXT
          )
        ''');
        await db.execute('''
          CREATE TABLE split_config (
            key TEXT PRIMARY KEY,
            value TEXT NOT NULL
          )
        ''');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('''
            CREATE TABLE IF NOT EXISTS split_config (
              key TEXT PRIMARY KEY,
              value TEXT NOT NULL
            )
          ''');
          // Limpiar la sesión demo si existía de la versión inicial
          await db.delete(
            'split_sessions',
            where: 'id = ?',
            whereArgs: ['split_demo_01'],
          );
        }
      },
    );
  }

  Future<List<SplitSession>> getSessions() async {
    final rows = await (await database).query(
      'split_sessions',
      orderBy: 'created_at DESC',
    );
    return rows.map(SplitSession.fromDbMap).toList();
  }

  Future<void> upsertSession(SplitSession session) async {
    await (await database).insert(
      'split_sessions',
      session.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteSession(String id) async {
    await (await database).delete(
      'split_sessions',
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> clearAllSessions() async {
    await (await database).delete('split_sessions');
  }

  Future<String?> getConfig(String key) async {
    final rows = await (await database).query(
      'split_config',
      where: 'key = ?',
      whereArgs: [key],
    );
    if (rows.isEmpty) return null;
    return rows.first['value'] as String?;
  }

  Future<void> setConfig(String key, String value) async {
    await (await database).insert(
      'split_config',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }
}
