import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../models/split_models.dart';

/// Base de datos SQLite dedicada para SplitVision.
///
/// Se mantiene en un archivo separado (`split_vision.db`) para garantizar
/// cero conflictos de esquemas o migraciones al hacer merge con `main`.
class SplitVisionDb {
  SplitVisionDb._();

  static final SplitVisionDb instance = SplitVisionDb._();

  Database? _database;

  Future<Database> get database async => _database ??= await _open();

  Future<Database> _open() async {
    final path = p.join(await getDatabasesPath(), 'split_vision.db');
    return openDatabase(
      path,
      version: 1,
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
        await _seedInitialSession(db);
      },
    );
  }

  Future<void> _seedInitialSession(Database db) async {
    final now = DateTime.now();
    final sampleSession = SplitSession(
      id: 'split_demo_01',
      title: 'Cena Viernes con Amigos',
      merchant: 'La Trattoria Artesanal',
      createdAt: now.subtract(const Duration(hours: 2)),
      state: SplitReceiptState.extraido,
      tipPercent: 10.0,
      participants: const [
        SplitParticipant(
          id: 'p_host',
          name: 'Yo (Anfitrión)',
          colorValue: 0xFF2E7D32,
          isHost: true,
          isPaid: true,
          paymentMethod: 'YAPE',
          voucherRef: 'OP-849201',
        ),
        SplitParticipant(
          id: 'p_2',
          name: 'Andrés',
          colorValue: 0xFF64B5F6,
          isPaid: false,
          paymentMethod: 'YAPE',
        ),
        SplitParticipant(
          id: 'p_3',
          name: 'Valeria',
          colorValue: 0xFFBA68C8,
          isPaid: true,
          paymentMethod: 'PLIN',
          voucherRef: 'PLIN-3319',
        ),
      ],
      items: const [
        SplitItem(
          id: 'item_1',
          name: 'Pizza Pepperoni Grande',
          quantity: 1,
          unitPrice: 48.50,
          assignedParticipantIds: ['p_host', 'p_2', 'p_3'],
        ),
        SplitItem(
          id: 'item_2',
          name: 'Lasagna Bolognesa',
          quantity: 1,
          unitPrice: 34.00,
          assignedParticipantIds: ['p_host'],
        ),
        SplitItem(
          id: 'item_3',
          name: 'Fettuccine Alfredo',
          quantity: 1,
          unitPrice: 32.00,
          assignedParticipantIds: ['p_2'],
        ),
        SplitItem(
          id: 'item_4',
          name: 'Ensalada César & Bebida',
          quantity: 1,
          unitPrice: 28.00,
          assignedParticipantIds: ['p_3'],
        ),
        SplitItem(
          id: 'item_5',
          name: 'Jarra Sangría Casa 1L',
          quantity: 1,
          unitPrice: 36.00,
          assignedParticipantIds: ['p_host', 'p_2', 'p_3'],
        ),
      ],
    );

    await db.insert(
      'split_sessions',
      sampleSession.toDbMap(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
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
}
